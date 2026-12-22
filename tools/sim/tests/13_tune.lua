-- Version 0.3.17 against Blizzard's real code: the hidden tune, entered on a controller, on the
-- keyboard and on the two mixed, and /pug tune.
--
-- The simulator has no keys that are held down and no sound device. So the two questions the
-- addon asks the game are answered here, "is this key down" and "play this file", and what is
-- checked is what the addon makes of the answers while Blizzard's whole interface runs beside
-- it: which file it asks for, on which channel, how often, and that nothing is refused or goes
-- wrong on the way. Whether the game's sound engine then plays that file only the game can show.
local ns = PugUnitFrames

if not PUGUF_SIM_CLOCK then -- the test files share one simulator, and its clock is switched over once
	A_Admin.SetManualClock(GetTime())
	PUGUF_SIM_CLOCK = true
end
local function Tick(seconds)
	A_Admin.AdvanceTime(seconds or 0.05)
end

local function NoProblems()
	local texts = {}
	for _, problem in ipairs(ns.GetProblems()) do
		texts[#texts + 1] = problem.text
	end
	assertEquals("", table.concat(texts, " | "))
end

local TUNE_FILE = "Interface\\AddOns\\PugUnitFrames\\Art\\Feather.ogg"
local ON_THE_PAD = { "PADDUP", "PADDUP", "PADDDOWN", "PADDDOWN", "PADDLEFT", "PADDRIGHT", "PADDLEFT", "PADDRIGHT", "PAD2", "PAD1" }
local ON_THE_KEYBOARD = { "UP", "UP", "DOWN", "DOWN", "LEFT", "RIGHT", "LEFT", "RIGHT", "B", "A" }

-- Runs fn with the game's two answers stood in for. fn is handed Press(key), which holds a key
-- down over two frames and lets it go, and the list of sounds asked for so far.
local function WithKeysAndSound(fn)
	local isDown, play = IsKeyDown, PlaySoundFile
	local current, sounds = nil, {}
	IsKeyDown = function(key)
		return current == key
	end
	PlaySoundFile = function(file, channel)
		sounds[#sounds + 1] = { file = file, channel = channel }
		return true, #sounds
	end
	local function Press(key)
		current = key
		Tick()
		Tick()
		current = nil
		Tick()
	end
	local ran, problem = pcall(fn, Press, sounds)
	IsKeyDown, PlaySoundFile = isDown, play
	if not ran then
		error(problem, 0)
	end
end

-- A tune an earlier test started is over, and so is any count of presses.
local function StartAfresh()
	FeatherTunePlayingUntil = nil
	Tick(2.5)
end

test("ten presses on a controller ask the game for the tune, once, on the main channel", function()
	StartAfresh()
	WithKeysAndSound(function(Press, sounds)
		for index, key in ipairs(ON_THE_PAD) do
			assertEquals(0, #sounds, "not before the last press (press " .. index .. ")")
			Press(key)
		end
		assertEquals(1, #sounds)
		assertEquals(TUNE_FILE, sounds[1].file)
		assertEquals("Master", sounds[1].channel)
		assertTrue(FeatherTunePlayingUntil > GetTime() + 11, "FreeControl is told for how long it plays")
		for _, key in ipairs(ON_THE_PAD) do
			Press(key)
		end
		assertEquals(1, #sounds, "no second copy over the first")
	end)
	NoProblems()
end)

test("the same ten presses on the keyboard's arrow keys, B and A ask for it too", function()
	StartAfresh()
	WithKeysAndSound(function(Press, sounds)
		for _, key in ipairs(ON_THE_KEYBOARD) do
			Press(key)
		end
		assertEquals(1, #sounds)
		assertEquals(TUNE_FILE, sounds[1].file)
		assertEquals("Master", sounds[1].channel)
	end)
	NoProblems()
end)

test("the presses may be mixed between controller and keyboard, and a wrong one starts them over", function()
	StartAfresh()
	WithKeysAndSound(function(Press, sounds)
		for _, key in ipairs({ "PADDUP", "UP", "DOWN", "PADDDOWN", "PADDLEFT", "RIGHT", "LEFT", "PADDRIGHT", "B", "PAD1" }) do
			Press(key)
		end
		assertEquals(1, #sounds, "mixed")
		StartAfresh()
		for _, key in ipairs({ "UP", "UP", "DOWN", "DOWN", "LEFT", "RIGHT", "LEFT", "RIGHT", "A", "B" }) do
			Press(key)
		end
		assertEquals(1, #sounds, "A then B is not the end of it")
		for _, key in ipairs({ "UP", "UP", "DOWN", "DOWN", "LEFT", "RIGHT", "LEFT", "RIGHT", "PAD4", "B", "A" }) do
			Press(key)
		end
		assertEquals(1, #sounds, "nor is it with another button in between")
	end)
	NoProblems()
end)

test("/pug tune asks for the tune without the presses and says in one line what the game answered", function()
	StartAfresh()
	local lines = {}
	local print = ns.Print
	WithKeysAndSound(function(Press, sounds)
		for index = 1, 4 do
			Press(ON_THE_KEYBOARD[index])
		end
		ns.Print = function(text)
			lines[#lines + 1] = text
		end
		local ran, problem = pcall(SlashCmdList.PUGUNITFRAMES, "tune")
		ns.Print = print
		assertTrue(ran, tostring(problem))
		assertEquals(1, #sounds)
		assertEquals(TUNE_FILE, sounds[1].file)
		assertEquals("Master", sounds[1].channel)
	end)
	assertEquals(1, #lines, "one line to send along")
	local line = lines[1]
	assertTrue(line:find("Feather.ogg on Master; the game said true (sound 1)", 1, true) ~= nil, line)
	-- The most presses of the code made in a row since the addon was loaded (the tests above made
	-- all ten), and the last key seen.
	assertTrue(line:find("presses 10 of 10, last DOWN", 1, true) ~= nil, line)
	NoProblems()

	-- And it is in no list of commands.
	lines = {}
	ns.Print = function(text)
		lines[#lines + 1] = text
	end
	SlashCmdList.PUGUNITFRAMES("help")
	ns.Print = print
	assertTrue(#lines > 3, "the list of commands is printed")
	for _, text in ipairs(lines) do
		assertTrue(text:find("tune", 1, true) == nil, text)
	end
	StartAfresh()
end)
