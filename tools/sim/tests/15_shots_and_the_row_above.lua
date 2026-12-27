-- Version 0.3.21 against Blizzard's real code: the row of totems and hawks over the player's
-- plate for whoever chooses that, and a hunter measured by the shots and the blade, not by the
-- hawk. As in 14_hawks_and_range.lua, what the game answers about a slot or a spell is stood in
-- for, so that what the addon makes of it is drawn on real widgets and placed by the real layout.
local ns = PugUnitFrames

if not PUGUF_SIM_CLOCK then -- the test files share one simulator, and its clock is switched over once
	A_Admin.SetManualClock(GetTime())
	PUGUF_SIM_CLOCK = true
end
local function Tick(seconds)
	A_Admin.AdvanceTime(seconds or 0.5)
end
-- A second, in which a target's frame is looked at again four times: someone who steps out of
-- reach fades once that has lasted a moment.
local function Second()
	for _ = 1, 4 do
		Tick(0.25)
	end
end

local function NoProblems()
	local texts = {}
	for _, problem in ipairs(ns.GetProblems()) do
		texts[#texts + 1] = problem.text
	end
	assertEquals("", table.concat(texts, " | "))
end

local function StatusLine(words)
	local lines = {}
	local print = ns.Print
	ns.Print = function(text)
		lines[#lines + 1] = text
	end
	SlashCmdList.PUGUNITFRAMES("status")
	ns.Print = print
	for _, line in ipairs(lines) do
		if line:find(words, 1, true) then
			return line
		end
	end
	return nil
end

test("a hunter's row stands over the plate when that is chosen, above the marks on its edge, and under it again when not", function()
	A_Admin.SetPlayerClass(3)
	local _, class = UnitClass("player")
	assertEquals("HUNTER", class)
	local cfg = ns.db.units.player
	assertEquals("below", cfg.totemSide, "it starts under the plate")
	ns.Refresh()
	Tick()
	local frame = PugUnitFrames_player
	local faces = frame.totems.buttons
	assertTrue(frame.active.Totems)
	assertTrue(faces[2]:GetTop() < frame.body:GetBottom(), "under the plate")

	cfg.totemSide = "above"
	ns.Refresh()
	Tick()
	assertTrue(frame.totems.holder:IsVisible())
	-- A row keeps three from the plate; where marks ride the left end of the top edge it starts
	-- a pixel above them (they stand half over the edge).
	local gap = math.max(3, frame.edgeLeft + 1)
	assertAlmostEquals(frame.body:GetTop() + gap, faces[2]:GetBottom(), 0.01, "over the plate, clear of what rides its edge")
	assertAlmostEquals(frame.body:GetLeft(), faces[2]:GetLeft(), 0.01, "slot 2 at the plate's left end")
	assertAlmostEquals(faces[2]:GetRight() + 3, faces[3]:GetLeft(), 0.01, "slot 3 beside it")
	assertAlmostEquals(22, faces[2]:GetHeight(), 0.01)
	if frame.marks and frame.marks.state and frame.edgeLeft > 0 then
		assertTrue(faces[2]:GetBottom() > frame.body:GetTop() + frame.edgeLeft, "above the mark of a fight")
	end

	-- A hawk in the second slot, drawn up there with its sweep.
	local real = GetTotemInfo
	local started = GetTime()
	GetTotemInfo = function(slot)
		if slot == 2 then
			return true, "Hawk", started, 18, 132172
		end
		return real(slot)
	end
	frame:GetScript("OnEvent")(frame, "PLAYER_TOTEM_UPDATE")
	assertAlmostEquals(1, faces[2]:GetAlpha(), 0.001, "the hawk's icon")
	assertTrue(faces[2]:IsVisible())
	local _, length = faces[2].cooldown:GetCooldownTimes()
	assertAlmostEquals(18000, length, 1)
	GetTotemInfo = real
	frame:GetScript("OnEvent")(frame, "PLAYER_TOTEM_UPDATE")
	assertAlmostEquals(0, faces[2]:GetAlpha(), 0.001)

	cfg.totemSide = "below"
	ns.Refresh()
	Tick()
	assertTrue(faces[2]:GetTop() < frame.body:GetBottom(), "and under the plate again")

	A_Admin.SetPlayerClass(2)
	ns.Refresh()
	Tick()
	assertFalse(frame.active.Totems, "a paladin has no row")
	NoProblems()
end)

test("the options have the row's side on the player's Bars page, under the row's own switch", function()
	A_Admin.SetPlayerClass(3)
	ns.Refresh()
	Settings.OpenToCategory(ns.Options.framesCategory:GetID())
	Tick()
	local page = ns.Options.pages.frames
	page.tabs.player:Click()
	page.sections.bars:Click()
	Tick()
	local choice = page.controls.totemSide
	assertNotNil(choice, "the control")
	assertTrue(choice:IsVisible(), "on the player's page")
	assertTrue(page.controls.totems:IsVisible())
	assertTrue(choice:GetTop() <= page.controls.totems:GetBottom() + 0.01, "under the switch for the row")
	page.tabs.target:Click()
	Tick()
	assertFalse(choice:IsVisible(), "no other frame has the row")
	page.tabs.player:Click()
	HideUIPanel(SettingsPanel)
	A_Admin.SetPlayerClass(2)
	ns.Refresh()
	Tick()
	NoProblems()
end)

-- A hunter who knows Arcane Shot, Raptor Strike and Summon Hawk, and a game that answers for the
-- hawk as far as a hundred yards: what a hunter reported of 0.3.20 ("it currently seems to use
-- the range of Hunter's Mark"). Auto Shot is left to the simulator: Blizzard's own controller
-- bar asks whether the player knows that one, and goes on from a yes to a function the
-- simulator does not have.
local ARCANE_SHOT, RAPTOR_STRIKE, SUMMON_HAWK = 3044, 2973, 1293241

local function Name(spell)
	return C_Spell.GetSpellName(spell) or tostring(spell)
end

test("a hunter's target fades beyond the bow though a hawk could be sent further, and the hawk is not asked about", function()
	local realKnown, realReach = C_SpellBook.IsSpellKnown, C_Spell.IsSpellInRange
	local asked = {}
	local yards = 20
	C_SpellBook.IsSpellKnown = function(spell)
		return spell == ARCANE_SHOT or spell == RAPTOR_STRIKE or spell == SUMMON_HAWK
	end
	C_Spell.IsSpellInRange = function(spell)
		asked[spell] = (asked[spell] or 0) + 1
		if spell == ARCANE_SHOT then
			return yards >= 8 and yards <= 35
		elseif spell == RAPTOR_STRIKE then
			return yards <= 5
		elseif spell == SUMMON_HAWK then
			return yards <= 100
		end
		return nil
	end
	A_Admin.SetPlayerClass(3)
	A_Admin.FireEvent("SPELLS_CHANGED")
	local cfg = ns.db.units.target
	cfg.range = true
	A_Admin.SetTarget("Hogger", 11, 1, true)
	ns.Refresh()
	Tick()
	local frame = PugUnitFrames_target
	assertTrue(frame.active.Range)
	assertAlmostEquals(1, frame.body:GetAlpha(), 0.001, "twenty yards: in bow range")
	yards = 60
	Tick(0.25)
	assertAlmostEquals(1, frame.body:GetAlpha(), 0.001, "only just out of reach: not yet faded")
	Second()
	assertAlmostEquals(ns.db.farAlpha, frame.body:GetAlpha(), 0.001, "sixty yards: beyond the bow")
	assertEquals(("Range of target and focus: %s no, %s no."):format(Name(ARCANE_SHOT), Name(RAPTOR_STRIKE)), StatusLine("Range of target and focus"),
		"the shot and the blade are what is asked about, and both say no")
	yards = 30
	Tick(0.25)
	assertAlmostEquals(1, frame.body:GetAlpha(), 0.001, "thirty: in range again")
	yards = 6
	Tick(0.25)
	yards = 4
	Tick(0.25)
	assertAlmostEquals(1, frame.body:GetAlpha(), 0.001, "through the gap to the blade's reach: no blink")
	assertNil(asked[SUMMON_HAWK], "the hawk is not asked about")
	assertTrue(asked[ARCANE_SHOT] > 0)

	cfg.range = false
	C_SpellBook.IsSpellKnown, C_Spell.IsSpellInRange = realKnown, realReach
	A_Admin.ClearTarget()
	A_Admin.SetPlayerClass(2)
	A_Admin.FireEvent("SPELLS_CHANGED")
	ns.Refresh()
	Tick()
	NoProblems()
end)
