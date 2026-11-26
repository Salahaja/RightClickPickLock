# Right-Click Pick Lock

A WoW Forever addon for rogues: right-click a locked lockbox in your bags to cast Pick Lock on it, and the box opens by itself once the lock is picked.

## How it works

- Hover over a locked lockbox. The slot lights up gold and the tooltip says "Right-click: Pick Lock".
- Right-click to start Pick Lock. Left-click and dragging still work as normal.
- When the cast finishes and the box is unlocked, the addon opens it. It waits while you are casting, looting, or have a spell waiting for a target (such as a poison). If the game blocks the open, you get a one-time chat message, and a normal right-click opens the box.
- **Trade window:** when someone puts a locked box in their "Will not be traded" slot, hover over it and right-click to pick it. You can't open a box that's still theirs, so the addon doesn't try. Once it's unlocked they can trade it back to you.
- It works with the default bags and with Bagnon.
- It does nothing on other classes or in combat. It also doesn't open boxes while a vendor, bank, trade, mail or auction window is open, so right-click still sells or moves the box there.

## Install

Download the latest `RightClickPickLock-<version>.zip` from the [Releases](https://github.com/Salahaja/RightClickPickLock/releases) page and extract it into `World of Warcraft\_forever_\Interface\AddOns\`. You should end up with `Interface\AddOns\RightClickPickLock\RightClickPickLock.toc`. Then restart the game fully: a new addon isn't picked up by `/reload`.
