local ADDON, ns = ...

-- A right click on a debuff casts the player's own spell that takes it off, on whoever has it: a
-- mage's Remove Lesser Curse for a curse, a druid's Remove Curse or Abolish Poison, a paladin's
-- Cleanse. On the player's own frame, the target's, the focus's, a pet's and each group
-- member's, wherever the debuff icons stand beside the plate.
--
-- Two things stand in the way of doing that the plain way. In a fight an addon may not know what
-- debuffs anyone has, so it cannot choose the spell; and only one of the game's secure buttons
-- may cast, and nothing about such a button can be changed in a fight. So nothing is chosen by
-- this addon while it happens. Everything is put in place beforehand, out of a fight, and the
-- game's own parts do the rest:
--
--   * For each spell the player has for it, a secure button that casts it at a right click on
--     the frame's unit, if that unit can be helped.
--   * Aura containers of the game's, which size themselves to what they hold. One holds the
--     unit's debuffs exactly as the icons show them, with nothing to see on it: it is as large
--     as the rows of debuff icons (the "shape"). And for each spell one holds a single debuff
--     of the kinds that spell removes: a row wide while the unit has one, nothing while it has
--     not (a "sensor"). The game lets a container be told apart by a debuff's kind on anyone,
--     which it does not for a spell.
--   * Each button is pinned between the two: as high as the shape, as wide as its sensor. So a
--     spell's button lies under the debuff icons while there is something for that spell to
--     remove, and has no size at all while there is not.
--
-- A click on one of the game's aura icons always goes on to what lies under it, and that is the
-- button. Where two spells both have something to remove, the one named first lies on top.
--
-- The addon never learns where a click landed, what was removed or how large any of these parts
-- is: no script of its own runs on the buttons and nothing is read back from them. What a click
-- does is the game's doing, from what the game knows. (That it is done this way was the
-- author's decision, taken with the game's rules to hand, on 2026-12-29.)
--
-- None of this has been seen at work in the game. /pug status has a line for it.
local Frame, Sealed = ns.Frame, ns.Sealed
local L = ns.L

local Cures = { name = "Cures" }

-- What the player knows changes with a level or a talent. What could not be put in place in a
-- fight is put in place when it ends.
Cures.worldEvents = { "SPELLS_CHANGED", "LEARNED_SPELL_IN_SKILL_LINE", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED" }
local KNOWLEDGE = { SPELLS_CHANGED = true, LEARNED_SPELL_IN_SKILL_LINE = true, PLAYER_ENTERING_WORLD = true }

local LOOK_AFRESH = 1 -- seconds between fresh looks at the debuffs of a unit the game sends no news of

-- BEGIN class cures (written by tools/class_cures.py from the game's tables, build 1.60.1.71619)
local CLASS_CURES = {
	PALADIN = {
		{ kinds = { "Magic", "Disease", "Poison" }, spells = { 4987 } }, -- Cleanse
		{ kinds = { "Disease", "Poison" }, spells = { 1152 } }, -- Purify
	},
	PRIEST = {
		{ kinds = { "Magic" }, spells = { 988, 527 } }, -- Dispel Magic
		{ kinds = { "Disease" }, spells = { 552 } }, -- Abolish Disease
		{ kinds = { "Disease" }, spells = { 528 } }, -- Cure Disease
	},
	SHAMAN = {
		{ kinds = { "Poison" }, spells = { 526 } }, -- Cure Poison
		{ kinds = { "Disease" }, spells = { 2870 } }, -- Cure Disease
	},
	MAGE = {
		{ kinds = { "Curse" }, spells = { 475 } }, -- Remove Lesser Curse
	},
	DRUID = {
		{ kinds = { "Curse" }, spells = { 2782 } }, -- Remove Curse
		{ kinds = { "Poison" }, spells = { 2893 } }, -- Abolish Poison
		{ kinds = { "Poison" }, spells = { 8946 } }, -- Cure Poison
	},
	WARLOCK = {
		{ kinds = { "Magic" }, spells = { 19736, 19734, 19731, 19505 }, pet = true }, -- Devour Magic, the pet's
	},
}
-- Everybody's of a people, cast on oneself alone.
local OWN_CURES = {
	{ kinds = { "Curse" }, spells = { 1299026 } }, -- Shatter Curse
	{ kinds = { "Disease", "Poison" }, spells = { 20594 } }, -- Stoneform
}
-- END class cures

Cures.byClass, Cures.own = CLASS_CURES, OWN_CURES -- for the test suite

function Cures.Wanted(cfg)
	return (cfg.cure and math.floor(cfg.debuffs) > 0 and cfg.debuffSide ~= "inside") or false
end

---------------------------------------------------------------------------
-- Which spells
---------------------------------------------------------------------------
-- The spells the player has for it right now, best first, each with the kinds it is to remove.
-- A kind goes to the first spell that has it: a paladin who knows Cleanse casts that for all
-- three of its kinds, and Purify, which comes after it, is left with none. `own` is for the
-- player's own frame, where a spell of one's people counts too, for a kind still untaken.
local function Armed(own)
	local armed, taken = {}, {}
	local function Take(cure)
		local spell
		for _, id in ipairs(cure.spells) do
			if cure.pet then
				-- A pet's spell is cast by its name, which the game has whether or not the pet
				-- is out: with no such pet about, the click does nothing.
				spell = C_Spell.GetSpellName(id)
			elseif C_SpellBook.IsSpellKnown(id) then
				spell = id
			end
			if spell then
				break
			end
		end
		if not spell then
			return
		end
		local kinds = {}
		for _, kind in ipairs(cure.kinds) do
			if not taken[kind] then
				kinds[#kinds + 1] = kind
				taken[kind] = true
			end
		end
		if #kinds > 0 then
			armed[#armed + 1] = { spell = spell, kinds = kinds }
		end
	end
	for _, cure in ipairs(CLASS_CURES[Sealed.PlayerClassFile() or ""] or {}) do
		Take(cure)
	end
	if own then
		for _, cure in ipairs(OWN_CURES) do
			Take(cure)
		end
	end
	return armed
end

-- What is put in place for a frame, in a word: the same word, nothing to do.
local function Signature(rows, armed)
	if not rows or #armed == 0 then
		return ""
	end
	local parts = { rows.side, rows.point, rows.to, rows.x, rows.y, rows.gap, rows.line, rows.count, rows.size, rows.filter }
	for _, cure in ipairs(armed) do
		parts[#parts + 1] = tostring(cure.spell) .. "=" .. table.concat(cure.kinds, "+")
	end
	return table.concat(parts, "|")
end

---------------------------------------------------------------------------
-- The parts
---------------------------------------------------------------------------
-- A button of one of these containers has nothing on it and takes no mouse: the icon the player
-- sees and points at is the one the icons' own container shows.
local function Blank(button)
	button:EnableMouse(false)
end

-- One of the game's aura containers with nothing to see on it. It hangs on the unit button
-- itself and is placed against it, as the secure buttons are: what a secure button is pinned to
-- can itself not be moved in a fight, and the plate and the icons are to stay free of that.
local function NewContainer(frame)
	local container = CreateFrame("AuraContainer", nil, frame, "CustomAuraContainerTemplate")
	container:Hide()
	return container
end

-- Hangs a container where the rows of debuff icons hang, running the way they run.
local function HangLike(frame, container, rows)
	container:ClearAllPoints()
	container:SetPoint(rows.point, frame, rows.to, rows.x, rows.y)
	ns.Elements.Auras.Flow(container, rows)
end

-- The secure button for one spell. It runs no layout scripts, so that the game lets it be
-- pinned to the containers, and no script of this addon's at all.
local function NewClick(frame)
	local click = CreateFrame("Button", nil, frame, "SecureActionButtonTemplate, DisableUntrustedLayoutScriptsTemplate")
	click:Hide()
	-- The game acts on the press or on the release of a click, as its "cast on key down"
	-- setting says, and passes over the other: the button takes both.
	click:RegisterForClicks("RightButtonDown", "RightButtonUp")
	-- Whoever the frame shows, now and later: the unit is the unit button's.
	click:SetAttribute("useparent-unit", true)
	-- A right click on someone the player can help is called "cure", with or without a key held,
	-- and "cure" casts a spell. On anyone else a right click here does nothing.
	click:SetAttribute("*helpbutton2", "cure")
	click:SetAttribute("*type-cure", "spell")
	return click
end

-- Puts everything in place for a frame, or away. Only out of a fight.
local function Arrange(frame, cfg, on)
	local cures = frame.cures
	local rows = on and ns.Elements.Auras.DebuffRows(frame, cfg) or nil
	local armed = rows and Armed(frame.kind == "player") or {}
	cures.armed, cures.signature = armed, Signature(rows, armed)
	local wanted = #armed > 0

	-- The shape: the unit's debuffs as the icons show them, as many at most, in the same rows.
	if wanted then
		local layout = { elementSpacing = rows.gap, lineSpacing = rows.gap, elementWidth = rows.size, elementHeight = rows.size }
		if not cures.shape then
			cures.shape = NewContainer(frame)
			cures.shape:AddAuraGroup("shape", rows.filter, { maxFrameCount = rows.count, layout = layout, initializeFrame = Blank })
		else
			cures.shape:SetAuraGroupMaxFrameCount("shape", rows.count)
			cures.shape:SetAuraGroupFilterString("shape", rows.filter)
			cures.shape:SetAuraGroupLayout("shape", layout)
		end
		HangLike(frame, cures.shape, rows)
	end
	if cures.shape then
		cures.shape:SetShown(wanted)
	end

	-- The corners a button is pinned by: the far end of the rows at the side they start from,
	-- on the shape, and the near end at the side they run to, on its sensor.
	local far, near, start, finish
	if wanted then
		local flow = AnchorUtil.FlowDirection
		far, near = rows.along == flow.Up and "TOP" or "BOTTOM", rows.along == flow.Up and "BOTTOM" or "TOP"
		start, finish = rows.across == flow.Right and "LEFT" or "RIGHT", rows.across == flow.Right and "RIGHT" or "LEFT"
	end
	local level = frame.auras.holder:GetFrameLevel()
	for index = 1, math.max(#armed, #cures.sensors) do
		local cure, sensor, click = armed[index], cures.sensors[index], cures.clicks[index]
		if cure then
			local kinds = {}
			for _, kind in ipairs(cure.kinds) do
				kinds[kind] = true
			end
			-- A whole row wide and a pixel high: its width is all that counts.
			local layout = { elementWidth = rows.line, elementHeight = frame.pixel }
			if not sensor then
				sensor = NewContainer(frame)
				sensor:AddAuraGroup("kind", rows.filter, {
					maxFrameCount = 1, layout = layout, initializeFrame = Blank,
					candidateFilters = { includeDispelTypes = kinds },
				})
				cures.sensors[index] = sensor
			else
				sensor:SetAuraGroupFilterString("kind", rows.filter)
				sensor:SetAuraGroupCandidateFilters("kind", { includeDispelTypes = kinds })
				sensor:SetAuraGroupLayout("kind", layout)
			end
			HangLike(frame, sensor, rows)
			sensor:Show()

			if not click then
				click = NewClick(frame)
				cures.clicks[index] = click
			end
			click:SetAttribute("*spell-cure", cure.spell)
			click:ClearAllPoints()
			click:SetPoint(far .. start, cures.shape, far .. start)
			click:SetPoint(near .. finish, sensor, near .. finish)
			-- Under the icons, the first spell on top.
			click:SetFrameLevel(math.max(0, level - (index - 1)))
			click:Show()
		else
			sensor:Hide()
			click:Hide()
		end
	end

	if wanted and frame.unit then
		cures.shape:SetUnit(frame.unit)
		for index = 1, #armed do
			cures.sensors[index]:SetUnit(frame.unit)
		end
	end
end

---------------------------------------------------------------------------
-- The element
---------------------------------------------------------------------------
-- Frames that could not be arranged because a fight was on: for /pug status.
local waiting = setmetatable({}, { __mode = "k" })

function Cures.Create(frame)
	frame.cures = { sensors = {}, clicks = {}, armed = {}, signature = "" }
end

-- A secure button can be neither made nor changed in a fight: what is asked for then is done
-- when the fight ends, from the frame's settings as they are by then.
local function ArrangeLater(frame)
	waiting[frame] = true
	ns.RunOutOfCombat(frame.cures, function()
		waiting[frame] = nil
		Arrange(frame, frame.cfg, frame.active.Cures or false)
	end)
end

function Cures.Layout(frame, cfg, on)
	if InCombatLockdown() then
		ArrangeLater(frame)
		return
	end
	waiting[frame] = nil
	Arrange(frame, cfg, on)
end

function Cures.Update(frame, unit, event)
	local cures = frame.cures
	if KNOWLEDGE[event] then
		-- A spell learnt, or the reminders beside the plate taking more room or less.
		local rows = ns.Elements.Auras.DebuffRows(frame, frame.cfg)
		if Signature(rows, rows and Armed(frame.kind == "player") or {}) ~= cures.signature then
			if InCombatLockdown() then
				ArrangeLater(frame)
			else
				Arrange(frame, frame.cfg, true)
			end
		end
		return
	end
	if event == "PLAYER_REGEN_ENABLED" or #cures.armed == 0 or not cures.shape then
		return
	end
	-- The game tells a container when its unit's auras change, not that the unit now stands for
	-- someone else: a fresh look, as the icons have (and as seldom, for a frame that is drawn
	-- four times a second because the game sends no news of its unit).
	local now = GetTime()
	if frame.pollEvery and cures.unit == unit and now - (cures.looked or 0) < LOOK_AFRESH then
		return
	end
	cures.unit, cures.looked = unit, now
	cures.shape:SetUnit(unit)
	cures.shape:UpdateAllAuras()
	for index = 1, #cures.armed do
		cures.sensors[index]:SetUnit(unit)
		cures.sensors[index]:UpdateAllAuras()
	end
end

---------------------------------------------------------------------------
-- /pug status
---------------------------------------------------------------------------
-- Which spells a right click on a debuff casts for this player and what kinds each is for, and
-- on which frames that is in place. The kinds are in the game's own words for them, and the
-- frames by the names /pug reset knows them by. Whether a click then does what it should can
-- only be seen in the game: with this line in a report, what was set up for it is known.
function Cures.Status()
	local armed = Armed(true)
	if #armed == 0 then
		return L["no spell of yours takes a debuff off"]
	end
	local spells = {}
	for index, cure in ipairs(armed) do
		local name = type(cure.spell) == "number" and (C_Spell.GetSpellName(cure.spell) or tostring(cure.spell)) or cure.spell
		spells[index] = name .. " (" .. table.concat(cure.kinds, ", ") .. ")"
	end
	local on = {}
	for _, kind in ipairs(ns.Defaults.KINDS) do
		local cfg = ns.db.units[kind]
		if cfg.enabled and Cures.Wanted(cfg) then
			on[#on + 1] = kind
		end
	end
	local said = table.concat(spells, ", ") .. "; " .. L["on:"] .. " " .. (#on > 0 and table.concat(on, ", ") or "-")
	if next(waiting) then
		said = said .. "; " .. L["some frames wait for the fight to end"]
	end
	return said
end

-- After the icons: this is laid out from where they stand.
Frame.Register(Cures)
