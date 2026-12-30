-- Version 0.3.8 against Blizzard's real code: the reminders of the player's own class buffs.
-- Each is a frame of the addon's with one of the game's aura buttons over it, a "slot" of the
-- game's aura container set to the buff's spells. The container, its slots and its filter by
-- spell are Blizzard's own Lua here, and the simulator can give the player a buff by its spell.
-- What it does not do is seal anything, so a fight changes nothing in it (tools/tests has that).
local ns = PugUnitFrames

if not PUGUF_SIM_CLOCK then -- the test files share one simulator, and its clock is switched over once
	A_Admin.SetManualClock(GetTime())
	PUGUF_SIM_CLOCK = true
end
local function Tick(seconds)
	A_Admin.AdvanceTime(seconds or 0.5)
end

local function NoProblems()
	local texts = {}
	for _, problem in ipairs(ns.GetProblems()) do
		texts[#texts + 1] = problem.text
	end
	assertEquals("", table.concat(texts, " | "))
end

-- What the game has put on one of its own aura buttons is closed to addon code. The simulator
-- lets a test ask as the game's own code would.
local function Seen(object, method, ...)
	return securecallfunction(object[method], object, ...)
end

local INTELLECT_1, INTELLECT, BRILLIANCE, ICE_ARMOR, FORTITUDE = 1459, 10157, 23028, 10220, 1243
local ICON = 135932

-- The simulator's player knows no spell of the list. For these tests the game's answer is stood
-- in for: a mage who knows Arcane Intellect and Ice Armor.
local known = { [INTELLECT_1] = true, [INTELLECT] = true, [ICE_ARMOR] = true }
local IsSpellKnown = C_SpellBook.IsSpellKnown
local function BeAMage()
	C_SpellBook.IsSpellKnown = function(spell)
		return known[spell] == true
	end
	A_Admin.ClearBuffs()
	A_Admin.SetPlayerClass(8)
	ns.Refresh()
	Tick()
end
local function BeAsBefore()
	A_Admin.ClearBuffs()
	C_SpellBook.IsSpellKnown = IsSpellKnown
	A_Admin.SetPlayerClass(2)
	ns.Refresh()
	Tick()
end

local function Buff(spell, name)
	A_Admin.AddBuff(spell, name, ICON, 1800, 1)
	Tick()
end

test("a mage's missing buffs blink beside the player's plate, each under a slot of Blizzard's aura container", function()
	BeAMage()
	local _, class = UnitClass("player")
	assertEquals("MAGE", class)
	local frame, cfg = PugUnitFrames_player, ns.db.units.player
	local reminders = frame.reminders
	assertNotNil(reminders, "the player's frame has reminders")
	local intellect, armor = reminders.placed[1], reminders.placed[2]
	assertNotNil(intellect, "Arcane Intellect")
	assertNotNil(armor, "an armor")
	assertEquals(2, #reminders.placed)
	for key, spot in pairs(reminders.spots) do
		if not key:find("^MAGE") then
			assertFalse(spot:IsVisible(), "a place made while the simulator's player was of another class is put away: " .. key)
		end
	end
	assertTrue(intellect:IsVisible())
	assertTrue(armor:IsVisible())
	assertTrue(intellect.icon:IsDesaturated(), "in gray")
	assertTrue(intellect.pulse:IsPlaying(), "and blinking")
	assertTrue(intellect:IsMouseEnabled(), "it takes the mouse: a click on it is not a click on the world behind it")

	-- Beside the right end of the plate, one under the other.
	assertAlmostEquals(frame.body:GetRight() + 4, intellect:GetLeft(), 0.01)
	assertAlmostEquals(frame.body:GetTop(), intellect:GetTop(), 0.01)
	assertAlmostEquals(cfg.auraSize, intellect:GetWidth(), 0.01)
	assertAlmostEquals(cfg.auraSize, intellect:GetHeight(), 0.01)
	assertAlmostEquals(intellect:GetLeft(), armor:GetLeft(), 0.01)
	assertAlmostEquals(intellect:GetBottom() - 2, armor:GetTop(), 0.01)

	-- The game's buttons: one for each, exactly over its reminder and above it, unseen for now.
	local host = reminders.host
	assertEquals("player", host:GetUnit())
	local cover, other = host:GetAuraSlotFrame("MAGE1"), host:GetAuraSlotFrame("MAGE2")
	assertNotNil(cover, "Blizzard's container made the slot's button")
	assertNotNil(other)
	assertTrue(host:IsAuraSlotEnabled("MAGE1"))
	assertFalse(Seen(cover, "IsShown"), "no buff, no button")
	assertFalse(Seen(other, "IsShown"))
	assertTrue(Seen(cover, "GetFrameLevel") > intellect:GetFrameLevel(), "the button is above the reminder")
	NoProblems()
end)

test("Blizzard's slot shows its button over the reminder while the buff is on, whoever cast it and at any rank", function()
	local frame = PugUnitFrames_player
	local reminders = frame.reminders
	local intellect, armor = reminders.placed[1], reminders.placed[2]
	local cover, other = reminders.host:GetAuraSlotFrame("MAGE1"), reminders.host:GetAuraSlotFrame("MAGE2")

	Buff(INTELLECT, "Arcane Intellect")
	assertTrue(Seen(cover, "IsVisible"), "Arcane Intellect is on: its button is shown")
	assertFalse(Seen(other, "IsVisible"), "the armor is still missing")
	local left, bottom, width, height = Seen(cover, "GetRect")
	assertAlmostEquals(intellect:GetLeft(), left, 0.01)
	assertAlmostEquals(intellect:GetBottom(), bottom, 0.01)
	assertAlmostEquals(intellect:GetWidth(), width, 0.01)
	assertAlmostEquals(intellect:GetHeight(), height, 0.01)
	assertTrue(intellect:IsShown(), "the reminder stays where it is, covered")
	local part
	for _, candidate in ipairs(reminders.parts) do
		if candidate.button == cover then
			part = candidate
		end
	end
	assertNotNil(part, "the addon gave the button its parts")
	assertNotNil(Seen(part.icon, "GetTexture"), "and the game put the buff's picture on them")

	A_Admin.RemoveBuff(INTELLECT)
	Tick()
	assertFalse(Seen(cover, "IsVisible"), "gone: the reminder is uncovered")

	Buff(INTELLECT_1, "Arcane Intellect")
	assertTrue(Seen(cover, "IsVisible"), "rank 1 counts")
	A_Admin.RemoveBuff(INTELLECT_1)
	Buff(BRILLIANCE, "Arcane Brilliance")
	assertTrue(Seen(cover, "IsVisible"), "and so does the group's version")
	A_Admin.RemoveBuff(BRILLIANCE)
	Buff(FORTITUDE, "Power Word: Fortitude")
	assertFalse(Seen(cover, "IsVisible"), "another buff is not this one")
	assertFalse(Seen(other, "IsVisible"))

	Buff(ICE_ARMOR, "Ice Armor")
	assertTrue(Seen(other, "IsVisible"), "the armor's button, over the armor's reminder")
	local armorLeft, armorBottom = Seen(other, "GetRect")
	assertAlmostEquals(armor:GetLeft(), armorLeft, 0.01)
	assertAlmostEquals(armor:GetBottom(), armorBottom, 0.01)
	A_Admin.ClearBuffs()
	Tick()
	assertFalse(Seen(other, "IsVisible"))
	NoProblems()
end)

test("the reminders are drawn in full beside a see-through frame, and go when they are switched off", function()
	local frame, cfg = PugUnitFrames_player, ns.db.units.player
	local reminders = frame.reminders
	local was = ns.db.alpha
	ns.db.alpha = 0.5
	ns.Refresh()
	Tick()
	assertAlmostEquals(0.5, frame:GetAlpha(), 0.001)
	assertTrue(reminders.holder:IsIgnoringParentAlpha())
	assertAlmostEquals(0.5, frame.body:GetEffectiveAlpha(), 0.001, "the plate at half")
	assertAlmostEquals(1, reminders.under:GetEffectiveAlpha(), 0.001, "the reminders in full")
	Buff(INTELLECT, "Arcane Intellect")
	assertAlmostEquals(1, Seen(reminders.host:GetAuraSlotFrame("MAGE1"), "GetEffectiveAlpha"), 0.001, "and the game's button over one that is on")
	A_Admin.ClearBuffs()
	Tick()
	ns.db.alpha = was

	cfg.reminders = false
	ns.Refresh()
	Tick()
	assertFalse(reminders.spots.MAGE1:IsVisible(), "switched off")
	Buff(INTELLECT, "Arcane Intellect")
	assertFalse(Seen(reminders.host:GetAuraSlotFrame("MAGE1"), "IsVisible"), "and no button either")
	cfg.reminders = true
	ns.Refresh()
	Tick()
	assertTrue(reminders.spots.MAGE1:IsVisible())
	assertTrue(Seen(reminders.host:GetAuraSlotFrame("MAGE1"), "IsVisible"), "on again, with the buff covered")
	NoProblems()
end)

test("a buff learned in a fight gets its reminder and its slot, and one unlearned gives them up", function()
	local frame = PugUnitFrames_player
	local reminders = frame.reminders
	A_Admin.ClearBuffs()
	known[ICE_ARMOR] = nil
	A_Admin.FireEvent("SPELLS_CHANGED")
	Tick()
	assertFalse(reminders.spots.MAGE2:IsVisible(), "the armor is no longer known")
	assertFalse(reminders.host:IsAuraSlotEnabled("MAGE2"), "and its slot is switched off")
	A_Admin.SetInCombat(true)
	Tick()
	known[ICE_ARMOR] = true
	A_Admin.FireEvent("SPELLS_CHANGED")
	Tick()
	assertTrue(reminders.spots.MAGE2:IsVisible(), "known again, in the middle of a fight")
	assertTrue(reminders.host:IsAuraSlotEnabled("MAGE2"))
	A_Admin.SetInCombat(false)
	Tick()
	NoProblems()
end)

test("/pug status names the reminders by the game's own names for the spells", function()
	local lines = {}
	local print = ns.Print
	ns.Print = function(text)
		lines[#lines + 1] = text
	end
	SlashCmdList.PUGUNITFRAMES("status")
	ns.Print = print
	local found
	for _, line in ipairs(lines) do
		if line:find("Buff reminders", 1, true) then
			found = line
		end
	end
	assertNotNil(found, "the status has a line for them")
	assertNil(found:find("switched off", 1, true))
	assertNil(found:find("none for this class", 1, true))
	BeAsBefore()
	NoProblems()
end)
