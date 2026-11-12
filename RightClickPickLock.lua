-- Right-Click Pick Lock
-- When a rogue hovers a locked lockbox in their bags, a secure button is laid
-- over that bag slot. Right-clicking it runs "/cast Pick Lock" + "/use bag slot",
-- which casts Pick Lock on the box. Left-clicks (drag, move) pass through.
-- Works with the default bags and Bagnon (both use GameTooltip:SetBagItem).

local _, class = UnitClass("player")
if class ~= "ROGUE" then return end

local PICK_LOCK_ID = 1804
local LOCKED_TEXT = LOCKED or "Locked"

local function PickLockName()
	if C_Spell and C_Spell.GetSpellName then
		return C_Spell.GetSpellName(PICK_LOCK_ID)
	end
	return (GetSpellInfo(PICK_LOCK_ID))
end

local function KnowsPickLock()
	if IsPlayerSpell then return IsPlayerSpell(PICK_LOCK_ID) end
	return IsSpellKnown and IsSpellKnown(PICK_LOCK_ID)
end

local GetItemLink = (C_Container and C_Container.GetContainerItemLink) or GetContainerItemLink

-- Hidden tooltip used to re-check a slot's lock state after bag updates.
local scanner = CreateFrame("GameTooltip", "RightClickPickLockScanner", nil, "GameTooltipTemplate")
scanner:SetOwner(WorldFrame, "ANCHOR_NONE")

local function TooltipSaysLocked(tip)
	local name = tip:GetName()
	for i = 2, tip:NumLines() do
		local line = _G[name .. "TextLeft" .. i]
		if line and line:GetText() == LOCKED_TEXT then
			return true
		end
	end
	return false
end

local function SlotIsLocked(bag, slot)
	if not GetItemLink(bag, slot) then return false end
	scanner:SetOwner(WorldFrame, "ANCHOR_NONE")
	scanner:ClearLines()
	scanner:SetBagItem(bag, slot)
	local locked = TooltipSaysLocked(scanner)
	scanner:Hide()
	return locked
end

-- The secure overlay button
local overlay = CreateFrame("Button", "RightClickPickLockButton", UIParent, "SecureActionButtonTemplate")
overlay:Hide()
overlay:SetAttribute("type2", "macro")

-- Register for whichever edge the client's secure buttons fire on.
local keyDown = GetCVarBool and GetCVarBool("ActionButtonUseKeyDown")
overlay:RegisterForClicks(keyDown and "RightButtonDown" or "RightButtonUp")

-- Let left clicks/drags reach the real bag button underneath.
if overlay.SetPassThroughButtons then
	pcall(overlay.SetPassThroughButtons, overlay, "LeftButton")
else
	overlay:SetAttribute("type1", "click")
end

local hl = overlay:CreateTexture(nil, "OVERLAY")
hl:SetAllPoints()
hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
hl:SetBlendMode("ADD")
hl:SetVertexColor(1, 0.85, 0.2, 0.8)

-- The "Will not be traded" slot on the other player's side of the trade window.
local TRADE_SLOT = TRADE_ENCHANT_SLOT or 7

local function TradeSlotIsLocked()
	if not GetTradeTargetItemLink or not GetTradeTargetItemLink(TRADE_SLOT) then return false end
	scanner:SetOwner(WorldFrame, "ANCHOR_NONE")
	scanner:ClearLines()
	scanner:SetTradeTargetItem(TRADE_SLOT)
	local locked = TooltipSaysLocked(scanner)
	scanner:Hide()
	return locked
end

local function HideOverlay()
	if InCombatLockdown() then return end
	overlay:Hide()
	overlay:ClearAllPoints()
	overlay:SetParent(UIParent)
	overlay.bag, overlay.slot, overlay.trade = nil, nil, nil
end

-- bag/slot for a bag item, or trade = true for the trade window slot.
local function ShowOverlay(owner, bag, slot, trade)
	if InCombatLockdown() then return end
	local spell = PickLockName()
	if not spell then return end
	local target
	if trade then
		local name = owner:GetName()
		if not name then return end
		target = "/click " .. name -- puts the spell on the item in that trade slot
	else
		target = "/use " .. bag .. " " .. slot
	end
	overlay.bag, overlay.slot, overlay.trade = bag, slot, trade
	overlay:SetParent(owner) -- hides automatically when the bag/trade window closes
	overlay:ClearAllPoints()
	overlay:SetAllPoints(owner)
	overlay:SetFrameStrata(owner:GetFrameStrata())
	overlay:SetFrameLevel(owner:GetFrameLevel() + 10)
	overlay:SetAttribute("macrotext2", "/cast " .. spell .. "\n" .. target)
	if not overlay.SetPassThroughButtons then
		overlay:SetAttribute("clickbutton", owner)
	end
	overlay:Show()
end

overlay:SetScript("OnEnter", function(self)
	if not (self.bag or self.trade) then return end
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	if self.trade then
		GameTooltip:SetTradeTargetItem(TRADE_SLOT)
	else
		GameTooltip:SetBagItem(self.bag, self.slot)
	end
	GameTooltip:AddLine("Right-click: " .. (PickLockName() or "Pick Lock"), 1, 0.82, 0)
	GameTooltip:Show()
end)

overlay:SetScript("OnLeave", function()
	GameTooltip:Hide()
	HideOverlay()
end)

-- Whenever a bag item tooltip is shown, decide whether to cover the slot.
hooksecurefunc(GameTooltip, "SetBagItem", function(tip, bag, slot)
	if InCombatLockdown() then return end
	local owner = tip:GetOwner()
	if not owner or owner == overlay or overlay:IsShown() then return end
	if not KnowsPickLock() then return end
	if MerchantFrame and MerchantFrame:IsShown() then return end -- keep right-click = sell
	if not TooltipSaysLocked(tip) then return end
	ShowOverlay(owner, bag, slot)
end)

-- Same for a locked box someone put in the "Will not be traded" slot.
hooksecurefunc(GameTooltip, "SetTradeTargetItem", function(tip, index)
	if index ~= TRADE_SLOT or InCombatLockdown() then return end
	local owner = tip:GetOwner()
	if not owner or owner == overlay or overlay:IsShown() then return end
	if not KnowsPickLock() then return end
	if not TooltipSaysLocked(tip) then return end
	ShowOverlay(owner, nil, nil, true)
end)

-- Auto-open: remember which box we started picking, and once Pick Lock
-- succeeds and the box shows as unlocked, open it.
local UseItem = (C_Container and C_Container.UseContainerItem) or UseContainerItem
local pending -- { bag, slot, link, time, succeeded }

overlay:SetScript("PostClick", function(self, button)
	if button == "RightButton" and self.bag then
		pending = { bag = self.bag, slot = self.slot, link = GetItemLink(self.bag, self.slot), time = GetTime() }
	end
end)

local function UnsafeToOpen()
	if InCombatLockdown() or CursorHasItem() then return true end
	for _, name in ipairs({ "MerchantFrame", "BankFrame", "TradeFrame", "SendMailFrame", "AuctionFrame" }) do
		local f = _G[name]
		if f and f:IsShown() then return true end -- right-click would sell/move it instead
	end
end

local function TryOpen(tries)
	local p = pending
	if not p then return end
	if GetItemLink(p.bag, p.slot) ~= p.link then pending = nil return end -- box moved/gone
	if SlotIsLocked(p.bag, p.slot) then
		if tries < 15 then C_Timer.After(0.2, function() TryOpen(tries + 1) end) else pending = nil end
		return
	end
	pending = nil
	if UnsafeToOpen() then return end
	UseItem(p.bag, p.slot)
end

local castWatch = CreateFrame("Frame")
castWatch:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
castWatch:RegisterEvent("UNIT_SPELLCAST_FAILED")
castWatch:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
castWatch:RegisterEvent("ADDON_ACTION_BLOCKED")
castWatch:SetScript("OnEvent", function(_, event, unit, _, spellID)
	if event == "ADDON_ACTION_BLOCKED" then
		if unit == "RightClickPickLock" and not castWatch.warned then
			castWatch.warned = true
			print("|cffffd200Right-Click Pick Lock:|r the game blocked auto-opening; right-click the box to open it.")
		end
		return
	end
	if unit ~= "player" or spellID ~= PICK_LOCK_ID or not pending then return end
	if GetTime() - pending.time > 15 then pending = nil return end
	if event == "UNIT_SPELLCAST_SUCCEEDED" then
		C_Timer.After(0.2, function() TryOpen(0) end)
	elseif not (UnitCastingInfo and select(9, UnitCastingInfo("player")) == PICK_LOCK_ID) then
		pending = nil -- real failure, not a double-click while already casting
	end
end)

-- Once the box is picked (or moved), drop the overlay so right-click opens it normally.
local events = CreateFrame("Frame")
if not pcall(events.RegisterEvent, events, "BAG_UPDATE_DELAYED") then
	events:RegisterEvent("BAG_UPDATE")
end
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("MERCHANT_SHOW")
events:RegisterEvent("TRADE_TARGET_ITEM_CHANGED")
events:RegisterEvent("TRADE_CLOSED")
events:SetScript("OnEvent", function(_, event)
	if not overlay:IsShown() then return end
	if event == "PLAYER_REGEN_DISABLED" or event == "TRADE_CLOSED" then
		HideOverlay()
	elseif overlay.trade then
		-- Trade slot: hide once the box there is unlocked or swapped out.
		if event == "TRADE_TARGET_ITEM_CHANGED" and not TradeSlotIsLocked() then HideOverlay() end
	elseif event == "MERCHANT_SHOW" then
		HideOverlay()
	elseif event:find("^BAG_UPDATE") and overlay.bag and not SlotIsLocked(overlay.bag, overlay.slot) then
		HideOverlay()
	end
end)
