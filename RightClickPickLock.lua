-- Right-Click Pick Lock
-- When a rogue hovers a locked lockbox in their bags, a secure button is laid
-- over that bag slot. Right-clicking it runs "/cast Pick Lock" + "/use bag slot",
-- which casts Pick Lock on the box. Left-clicks (drag, move) pass through.
-- Works with the default bags and Bagnon (both use GameTooltip:SetBagItem).
--
-- The overlay is only re-parented, moved, shown or hidden from its own OnUpdate
-- driver, never from inside a tooltip hook, OnEnter/OnLeave or a bag update.
-- Changing its parent from inside those callbacks (they can run while the game
-- is still hiding or rebuilding the bag slot) corrupted the client's frame lists
-- and froze the game in a native loop (1.0.0). It has to be a child of the slot,
-- though: parented to UIParent it never got the right-clicks (1.1.0).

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

-- /rcpl toggles chat messages explaining what the addon decides.
local debug = false
local function Debug(fmt, ...)
	if debug then print("|cffffd200RCPL:|r " .. format(fmt, ...)) end
end

local function IsLockedText(text)
	if text == nil or (issecretvalue and issecretvalue(text)) then return false end
	return text == LOCKED_TEXT
end

local function TooltipSaysLocked(tip)
	local name = tip:GetName()
	for i = 2, tip:NumLines() do
		local line = _G[name .. "TextLeft" .. i]
		if line and IsLockedText(line:GetText()) then
			return true
		end
	end
	return false
end

-- Hidden tooltip used to re-check a lock after bag updates and while waiting to
-- auto-open. Only used from events and timers, never from inside a tooltip hook.
local scanner = CreateFrame("GameTooltip", "RightClickPickLockScanner", nil, "GameTooltipTemplate")
scanner:SetOwner(WorldFrame, "ANCHOR_NONE")

local function ScanLocked(method, ...)
	scanner:SetOwner(WorldFrame, "ANCHOR_NONE")
	scanner:ClearLines()
	scanner[method](scanner, ...)
	local locked = TooltipSaysLocked(scanner)
	scanner:Hide()
	return locked
end

local function SlotIsLocked(bag, slot)
	if not GetItemLink(bag, slot) then return false end
	return ScanLocked("SetBagItem", bag, slot)
end

-- The "Will not be traded" slot on the other player's side of the trade window.
local TRADE_SLOT = TRADE_ENCHANT_SLOT or 7

local function TradeSlotIsLocked()
	if not GetTradeTargetItemLink or not GetTradeTargetItemLink(TRADE_SLOT) then return false end
	return ScanLocked("SetTradeTargetItem", TRADE_SLOT)
end

-- The secure overlay button. PlaceOverlay makes it a child of the hovered slot.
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

-- What the overlay should change to on the next frame:
-- nil = no change, false = hide, { owner, bag, slot, trade } = cover that slot.
local want

local function RequestShow(owner, bag, slot, trade)
	want = { owner = owner, bag = bag, slot = slot, trade = trade }
end

local function RequestHide()
	want = false
end

-- These two run only from the driver below (or PLAYER_REGEN_DISABLED), never nested
-- inside another frame's script.
local function ClearOverlay(why)
	if InCombatLockdown() then return end
	if overlay:IsShown() then
		Debug("hidden (%s) after %.1fs", why or "?", GetTime() - (overlay.shownAt or GetTime()))
	end
	if GameTooltip:IsOwned(overlay) then GameTooltip:Hide() end
	overlay:Hide()
	overlay:ClearAllPoints()
	overlay.owner, overlay.bag, overlay.slot, overlay.trade = nil, nil, nil, nil
end

local function PlaceOverlay(w)
	if InCombatLockdown() then return end
	local owner = w.owner
	if not (owner:IsVisible() and owner:IsMouseOver()) then -- mouse already moved on
		Debug("not shown: mouse already left %s", owner:GetName() or "the slot")
		return
	end
	local spell = PickLockName()
	if not spell then Debug("not shown: no Pick Lock spell name") return end
	local target
	if w.trade then
		local name = owner:GetName()
		if not name then return end
		target = "/click " .. name -- puts the spell on the item in that trade slot
	else
		target = "/use " .. w.bag .. " " .. w.slot
	end
	if GameTooltip:IsOwned(overlay) then GameTooltip:Hide() end
	overlay.owner, overlay.bag, overlay.slot, overlay.trade = owner, w.bag, w.slot, w.trade
	overlay.focusReported = nil
	-- Safe here: the driver runs on its own, not inside the slot's scripts. Clearing
	-- doesn't re-parent; a hidden overlay just stays under its last slot.
	overlay:SetParent(owner)
	overlay:ClearAllPoints()
	overlay:SetAllPoints(owner)
	overlay:SetFrameStrata(owner:GetFrameStrata())
	overlay:SetFrameLevel(owner:GetFrameLevel() + 10)
	overlay:SetAttribute("macrotext2", "/cast " .. spell .. "\n" .. target)
	if not overlay.SetPassThroughButtons then
		overlay:SetAttribute("clickbutton", owner)
	end
	overlay:Show()
	overlay.shownAt = GetTime()
	Debug("shown on %s (%s, level %d)", owner:GetName() or "?", overlay:GetFrameStrata(), overlay:GetFrameLevel())
end

local driver = CreateFrame("Frame")
driver:SetScript("OnUpdate", function()
	if want == nil and not overlay:IsShown() then return end
	if InCombatLockdown() then return end
	if want ~= nil then
		local w = want
		want = nil
		if w then PlaceOverlay(w) else ClearOverlay(w == false and "requested" or nil) end
	end
	-- Drop the overlay once the mouse leaves it or its slot goes away
	-- (bag closed, Bagnon rebuilt the slot, trade window closed).
	if overlay:IsShown() then
		local owner = overlay.owner -- the overlay covers it exactly, and its rect is already laid out
		if not (owner and owner:IsVisible()) then
			ClearOverlay("slot went away")
		elseif not owner:IsMouseOver() then
			ClearOverlay("mouse left")
		elseif debug and not overlay.focusReported and GetTime() - (overlay.shownAt or 0) > 0.3 then
			-- Who gets the clicks: should be us, not the slot underneath.
			overlay.focusReported = true
			local foci = GetMouseFoci and GetMouseFoci()
			local f = foci and foci[1] or (GetMouseFocus and GetMouseFocus())
			Debug("mouse is on %s", f == overlay and "the Pick Lock button (good)"
				or (type(f) == "table" and f.GetName and f:GetName() or tostring(f)))
		end
	end
end)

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

-- OnLeave also fires while the game is hiding the slot under us (bag update, box
-- looted), so it only records the wish; the driver hides us and our tooltip next frame.
overlay:SetScript("OnLeave", function()
	RequestHide()
end)

-- Whenever a bag item tooltip is shown, decide whether to cover the slot.
-- Only records the wish; the driver moves the overlay on the next frame.
hooksecurefunc(GameTooltip, "SetBagItem", function(tip, bag, slot)
	if InCombatLockdown() then return end
	local owner = tip:GetOwner()
	if not owner or owner == overlay then return end
	if overlay:IsShown() and overlay.owner == owner then return end
	if not KnowsPickLock() then return end
	if MerchantFrame and MerchantFrame:IsShown() then return end -- keep right-click = sell
	-- Read the lines this tooltip just got; no other frame is touched here.
	if not TooltipSaysLocked(tip) then return end
	Debug("bag %s slot %s is locked", tostring(bag), tostring(slot))
	RequestShow(owner, bag, slot)
end)

-- Same for a locked box someone put in the "Will not be traded" slot.
hooksecurefunc(GameTooltip, "SetTradeTargetItem", function(tip, index)
	if index ~= TRADE_SLOT or InCombatLockdown() then return end
	local owner = tip:GetOwner()
	if not owner or owner == overlay then return end
	if overlay:IsShown() and overlay.owner == owner then return end
	if not KnowsPickLock() then return end
	if not TooltipSaysLocked(tip) then return end
	Debug("trade slot is locked")
	RequestShow(owner, nil, nil, true)
end)

-- Auto-open: remember which box we started picking, and once Pick Lock
-- succeeds and the box shows as unlocked, open it.
local UseItem = (C_Container and C_Container.UseContainerItem) or UseContainerItem
local pending -- { bag, slot, link, time }
local MAX_TRIES = 25 -- x 0.2s

overlay:SetScript("PostClick", function(self, button)
	Debug("%s click ran: %s", tostring(button), (tostring(self:GetAttribute("macrotext2")):gsub("\n", " + ")))
	if button == "RightButton" and self.bag then
		pending = { bag = self.bag, slot = self.slot, link = GetItemLink(self.bag, self.slot), time = GetTime() }
	end
end)

local function UnsafeToOpen()
	if InCombatLockdown() then return true end
	for _, name in ipairs({ "MerchantFrame", "BankFrame", "TradeFrame", "SendMailFrame", "AuctionFrame" }) do
		local f = _G[name]
		if f and f:IsShown() then return true end -- right-click would sell/move it instead
	end
end

-- Wait (don't give up) while the player is busy: a spell waiting for a target
-- (e.g. a poison) would be put on the box, and an open loot window would be replaced.
local function Busy()
	if CursorHasItem() or (SpellIsTargeting and SpellIsTargeting()) then return true end
	if (UnitCastingInfo and UnitCastingInfo("player")) or (UnitChannelInfo and UnitChannelInfo("player")) then return true end
	if LootFrame and LootFrame:IsShown() then return true end
end

local function TryOpen(tries)
	local p = pending
	if not p then return end
	if GetItemLink(p.bag, p.slot) ~= p.link then pending = nil return end -- box moved/gone
	if SlotIsLocked(p.bag, p.slot) or Busy() then
		if tries < MAX_TRIES then
			C_Timer.After(0.2, function() if pending == p then TryOpen(tries + 1) end end)
		elseif pending == p then
			pending = nil
		end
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
		local p = pending
		C_Timer.After(0.2, function() if pending == p then TryOpen(0) end end)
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
	if event == "PLAYER_REGEN_DISABLED" then
		-- Last chance before combat lockdown freezes the secure button in place.
		want = nil
		ClearOverlay("entering combat")
		return
	end
	if not overlay:IsShown() then return end
	if event == "TRADE_CLOSED" or event == "MERCHANT_SHOW" then
		RequestHide()
	elseif overlay.trade then
		-- Trade slot: hide once the box there is unlocked or swapped out.
		if event == "TRADE_TARGET_ITEM_CHANGED" and not TradeSlotIsLocked() then RequestHide() end
	elseif event:find("^BAG_UPDATE") and overlay.bag and not SlotIsLocked(overlay.bag, overlay.slot) then
		RequestHide()
	end
end)

SLASH_RIGHTCLICKPICKLOCK1 = "/rcpl"
SLASH_RIGHTCLICKPICKLOCK2 = "/rcp1" -- easy to mistype the L as a 1
SlashCmdList.RIGHTCLICKPICKLOCK = function()
	debug = not debug
	print("|cffffd200Right-Click Pick Lock:|r debug messages " .. (debug and "on" or "off"))
end
