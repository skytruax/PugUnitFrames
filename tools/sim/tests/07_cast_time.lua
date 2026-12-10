-- The cast's time in numbers, against the simulator's widgets: the game's seconds formatter and
-- its duration text binding, which writes a cast's time on a text and keeps it written. What
-- the simulator does not do is seal anything (tools/tests has someone else's cast, whose time
-- is sealed), and how its formatter words a time is its own affair: these tests only ask that
-- there are numbers, and that they move.
--
-- The simulator's binding does not fill a pattern's places ("{} / {}" comes out as it went in),
-- so it is a client on which the addon's trial of the pattern fails: where the time left and
-- the whole are asked for, the time left alone is written, and never the pattern. On a client
-- that does fill them, both numbers are there (tools/tests has that one too).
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

local FIREBALL = "Interface\\Icons\\Spell_Fire_FlameBolt"

-- The simulator starts and stops a cast without announcing it; the game sends these events.
local function StartCast(length)
	A_Admin.SetCasting(133, "Fireball", FIREBALL, length or 2.5)
	A_Admin.FireEvent("UNIT_SPELLCAST_START", "player")
end
local function StopCast()
	A_Admin.StopCasting()
	A_Admin.FireEvent("UNIT_SPELLCAST_STOP", "player")
end

test("the game writes the cast's time on the bar, what is left and the whole, and keeps it written", function()
	local cast, cfg = PugUnitFrames_player.cast, ns.db.units.player
	assertEquals("both", cfg.castTime)
	assertFalse(cast.time:IsVisible(), "no cast, no numbers")
	StartCast(2.5)
	assertTrue(cast:IsShown())
	assertNotNil(cast.clock, "the game made a text binding for the bar")
	assertTrue(cast.clock:IsEnabled(), "and is writing")
	assertTrue(cast.time:IsVisible())
	Tick(0.1)
	local first = cast.time:GetText()
	assertNotNil(first, "there is a time on the bar")
	assertNotNil(first:find("%d"), "in numbers: " .. first)
	assertNil(first:find("{", 1, true), "and never the pattern itself: " .. first)
	Tick(1)
	local later = cast.time:GetText()
	assertTrue(later ~= first, "a second later the time left has moved on: " .. tostring(first) .. ", then " .. tostring(later))
	assertEquals("Fireball", cast.text:GetText(), "the spell's name is still there")

	-- The numbers end before the shield's place, and the name ends before the numbers.
	assertTrue(cast.time:GetRight() <= cast.bar:GetRight() + 0.01)
	assertTrue(cast.text:GetRight() <= cast.time:GetLeft() + 0.01, "the name does not run under the numbers")

	StopCast()
	assertFalse(cast:IsShown())
	assertFalse(cast.clock:IsEnabled(), "a bar that is put away has the game write nothing")
	NoProblems()
end)

test("the numbers follow the cast bar's setting: the time left alone, or none", function()
	local cast, cfg = PugUnitFrames_player.cast, ns.db.units.player
	cfg.castTime = "left"
	ns.Refresh()
	StartCast(2.5)
	Tick(0.1)
	local text = cast.time:GetText()
	assertNotNil(text)
	assertNotNil(text:find("%d"), "a number: " .. text)
	assertNil(text:find("/", 1, true), "and only one: " .. text)
	StopCast()

	cfg.castTime = "none"
	ns.Refresh()
	StartCast(2.5)
	assertTrue(cast:IsShown(), "the bar")
	assertFalse(cast.time:IsVisible(), "without numbers")
	assertNil(cast.clock, "no binding is in use")
	for _, clock in pairs(cast.clocks) do
		assertFalse(clock:IsEnabled(), "and none is writing")
	end
	StopCast()

	cfg.castTime = "both"
	ns.Refresh()
	StartCast(2.5)
	assertTrue(cast.time:IsVisible(), "switched on again")
	Tick(0.1)
	assertNotNil(cast.time:GetText():find("%d"))
	assertNil(cast.time:GetText():find("{", 1, true))
	StopCast()
	NoProblems()
end)

test("an interrupted cast has no numbers beside the word, and the next cast has them again", function()
	local cast = PugUnitFrames_player.cast
	StartCast(2.5)
	A_Admin.StopCasting()
	A_Admin.FireEvent("UNIT_SPELLCAST_INTERRUPTED", "player")
	A_Admin.FireEvent("UNIT_SPELLCAST_STOP", "player")
	assertTrue(cast:IsShown(), "held")
	assertFalse(cast.time:IsVisible())
	Tick(1)
	assertFalse(cast:IsShown())
	StartCast(2.5)
	assertTrue(cast.time:IsVisible())
	StopCast()
	NoProblems()
end)

test("/pug status shows the numbers as this client's formatter writes them", function()
	local lines = {}
	local print = ns.Print
	ns.Print = function(text)
		lines[#lines + 1] = text
	end
	SlashCmdList.PUGUNITFRAMES("status")
	ns.Print = print
	local found
	for _, line in ipairs(lines) do
		if line:find("Time on the cast bar", 1, true) then
			found = line
		end
	end
	assertNotNil(found, "the status has a line for them")
	assertNil(found:find("not available", 1, true), found)
	assertNotNil(found:find("%d"), found)
	NoProblems()
end)
