local ADDON, ns = ...

-- What stands in the player's totem slots: four small icons under the plate, or over it for
-- whoever chooses that (the setting totemSide; a hunter asked for it the day the hawks got their
-- icons), each with the sweep of its time left. The game's own row of them is part of its player
-- frame, and gone with it.
--
-- The game has four such slots, and they are not only a shaman's. Whatever it summons into one
-- has an icon and a time there, for any class: on this client a shaman's totems, and the hawks a
-- hunter calls with Summon Hawk, which take the second and the third slot for eighteen seconds
-- each. (The game's tables say which: a summon with a slot from 1 to 4, in SummonProperties.)
--
-- A shaman's slot is two things, one over the other. What is seen (icon, rim, sweep) is an
-- ordinary frame, drawn and redrawn in a fight like everything else on the plate. What is
-- clicked is one of the game's secure buttons, with nothing drawn on it: a right click on it
-- sends that totem away and the mouse over it says what it is, as on the game's own row. Only
-- such a button may send a totem away, and in a fight addon code may change nothing about one.
-- Keeping the two apart also keeps the sweep off the secure button, where the game refuses to
-- have it set during a fight. A hunter's slots are only seen: nobody sends a hawk away, and a
-- button would be four squares under the plate that take clicks meant for the world.
local Frame, Style, Sealed = ns.Frame, ns.Style, ns.Sealed
local L = ns.L

local Totems = { name = "Totems" }

Totems.worldEvents = { "PLAYER_TOTEM_UPDATE", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }

local SLOTS = 4
local SIZE = 22
local GAP = 3
local LOOK_AGAIN = 0.5 -- seconds between looks at the slots while a fight is on

-- The classes the game gives a totem slot to on this client (build 1.60.1.71619).
local USERS = { SHAMAN = true, HUNTER = true }
-- Whose slots can be clicked: a right click sends a totem away.
local SENDS_AWAY = { SHAMAN = true }
-- Which slot stands at each place of the row, from the plate's left end. A hunter's hawks are
-- in the second and the third slot: those come first, so that the row starts at the plate's end.
local PLACES = { HUNTER = { 2, 3, 1, 4 } }
local IN_ORDER = { 1, 2, 3, 4 }

local function PlayerClass()
	return Sealed.PlayerClassFile() or ""
end

function Totems.Wanted(cfg, kind)
	return cfg.totems and kind == "player" and USERS[PlayerClass()] or false
end

-- Whether the row stands over the plate. The marks keep clear of it there (Marks.lua).
function Totems.Above(cfg, kind)
	return (Totems.Wanted(cfg, kind) and cfg.totemSide == "above") or false
end

local function OnEnter(self)
	GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
	GameTooltip:SetTotem(self.slot)
end

local function OnLeave()
	GameTooltip:Hide()
end

-- In a fight the game does not say when a slot's time is up in a way this addon may read, and
-- does not always announce it either: the slots are simply looked at again twice a second, and
-- each is drawn or not by the time it has left (Sealed.TotemToButton). Should a look ever go
-- wrong, that is said once, like any error, and the looking ends: the game's word of a change
-- still draws the row afresh.
local function OnUpdate(self, elapsed)
	self.since = self.since + elapsed
	if self.since >= LOOK_AGAIN then
		self.since = 0
		if InCombatLockdown() and not ns.Try(Totems.Update, self.frame) then
			self:SetScript("OnUpdate", nil)
		end
	end
end

function Totems.Create(frame)
	local holder = CreateFrame("Frame", nil, frame.body)
	holder.frame = frame
	holder.since = 0
	holder:SetScript("OnUpdate", OnUpdate)

	local buttons = {}
	for slot = 1, SLOTS do
		local button = CreateFrame("Frame", nil, holder)
		button.icon = button:CreateTexture(nil, "ARTWORK")
		button.icon:SetAllPoints(button)
		button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) -- trims the icon's own border
		button.edge = Frame.MakeEdge(button, "OVERLAY")
		button.cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
		button.cooldown:SetAllPoints(button)
		button.cooldown:SetReverse(true)
		button.cooldown:SetDrawEdge(false)
		button:SetAlpha(0)
		buttons[slot] = button
	end
	frame.totems = { holder = holder, buttons = buttons, clicks = {} }
end

-- What is clicked, for a class whose slots can be sent away. Only possible out of combat, like
-- everything else that makes or places a secure button.
local function MakeClicks(frame)
	local totems = frame.totems
	-- The secure buttons hang on the unit button itself and are placed against it: whatever a
	-- secure button sits on or is pinned to can itself not be shown, hidden or moved in a fight,
	-- and the plate should stay free of that.
	local clickHolder = CreateFrame("Frame", nil, frame)
	clickHolder:SetAllPoints(frame)
	clickHolder:SetFrameLevel(frame.body:GetFrameLevel() + 10)
	for slot = 1, SLOTS do
		-- The game's "destroytotem" action sends the totem in a slot away, in a fight too.
		local click = CreateFrame("Button", nil, clickHolder, "SecureActionButtonTemplate")
		click.slot = slot
		click:SetAttribute("*type2", "destroytotem")
		click:SetAttribute("totem-slot", slot)
		-- The game acts on the press or on the release of a click, as its "cast on key down"
		-- setting says, and passes over the other. A button that only took one of the two would
		-- do nothing for half the players, so it takes both.
		click:RegisterForClicks("RightButtonDown", "RightButtonUp")
		click:HookScript("OnEnter", OnEnter)
		click:HookScript("OnLeave", OnLeave)
		-- After the scripts: giving a frame a script for the mouse switches its mouse on.
		click:EnableMouse(false)
		click.mouseOn = false
		totems.clicks[slot] = click
	end
	totems.clickHolder = clickHolder
end

function Totems.Layout(frame, cfg, on)
	local totems = frame.totems
	local clicked = on and SENDS_AWAY[PlayerClass()] or false
	if clicked and not totems.clickHolder then
		MakeClicks(frame)
	end
	totems.holder:SetShown(on)
	if totems.clickHolder then
		-- Put away with the row, and for a class whose slots are only seen: unseen, the buttons
		-- take no click.
		totems.clickHolder:SetShown(clicked)
	end
	if not on then
		return
	end
	-- Under the plate, or over it. Over it the row starts above the marks that ride the left
	-- end of the plate's top edge and reach half their height over it (Marks.lua says how far):
	-- the mark of a fight stands there, and a fight is when a hawk is out.
	local above = cfg.totemSide == "above"
	local offset
	if above then
		local lift = math.max(0, frame.edgeLeft + 1 - (frame.above + 3))
		offset = Frame.TakeAbove(frame, SIZE + lift) + lift
	else
		offset = Frame.TakeBelow(frame, SIZE)
	end
	totems.holder:ClearAllPoints()
	if above then
		totems.holder:SetPoint("BOTTOMLEFT", frame.body, "TOPLEFT", 0, offset)
	else
		totems.holder:SetPoint("TOPLEFT", frame.body, "BOTTOMLEFT", 0, -offset)
	end
	totems.holder:SetSize(SLOTS * (SIZE + GAP) - GAP, SIZE)
	for place, slot in ipairs(PLACES[PlayerClass()] or IN_ORDER) do
		local along = (place - 1) * (SIZE + GAP)
		local button = totems.buttons[slot]
		button:ClearAllPoints()
		button:SetPoint("TOPLEFT", totems.holder, "TOPLEFT", along, 0)
		button:SetSize(SIZE, SIZE)
		Frame.LayoutEdge(button.edge, button, frame.pixel, Style.theme.edge)
		local click = totems.clicks[slot]
		if click then
			click:ClearAllPoints()
			if above then
				click:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", along, offset)
			else
				click:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", along, -offset)
			end
			click:SetSize(SIZE, SIZE)
		end
	end
end

-- Whether a slot takes the mouse. An empty slot does not, or it would be an unseen square under
-- the plate that swallows clicks meant for the world. Being secure, the buttons can only be
-- changed out of combat.
local function Mouse(click, on)
	if click and click.mouseOn ~= on and not InCombatLockdown() then
		click:EnableMouse(on)
		click.mouseOn = on
	end
end

function Totems.Update(frame, _, event)
	local totems = frame.totems
	for slot, button in ipairs(totems.buttons) do
		local standing = Sealed.TotemToButton(button, slot)
		if event == "PLAYER_REGEN_DISABLED" then
			-- A fight is starting. Until it ends the game says nothing readable about the slots
			-- and lets no button be changed, so all four take the mouse now: a totem set down in
			-- the fight can then be sent away with a right click. (The game announces a fight a
			-- moment before it locks the frames. Were it ever the other way round, the slots
			-- would simply stay as they were: Mouse() changes nothing once frames are locked.)
			Mouse(totems.clicks[slot], true)
		elseif standing ~= nil then
			Mouse(totems.clicks[slot], standing)
		end
	end
end

-- For /pug status, on a class that has the row: what the game says of each slot right now, and
-- the slots it hands back a span of time for (what the sweep is drawn from in a fight, and all
-- there is to tell a slot with something in it from an empty one by then). Nil for every other
-- class: no line.
function Totems.Status()
	if not USERS[PlayerClass()] then
		return nil
	end
	local cfg = ns.db.units.player
	if not (cfg.enabled and cfg.totems) then
		return L["switched off"]
	end
	local words = { nothing = L["no answer"], sealed = L["sealed"], empty = L["empty"], standing = L["standing"] }
	local said, timed = {}, {}
	for slot = 1, SLOTS do
		local state, seconds, span = Sealed.TotemSlotAnswers(slot)
		said[slot] = ("%d %s%s"):format(slot, words[state], seconds and (" %.0fs"):format(seconds) or "")
		if span then
			timed[#timed + 1] = slot
		end
	end
	return ("%s (GetTotemDuration: %s)"):format(table.concat(said, ", "), #timed > 0 and table.concat(timed, " ") or "-")
end

Frame.Register(Totems)
