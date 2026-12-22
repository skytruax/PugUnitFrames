-- Versions 0.3.17 and 0.3.18 against Blizzard's real code: the hidden tune, entered on a
-- controller (read either of two ways), on the keyboard and on the two mixed, and /pug tune.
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

-- A controller that reports its own buttons, for a game that will not answer for them as keys.
-- The game numbers the buttons from 0 where it names them and lists their state from 1.
local REPORTED = { "PADDUP", "PADDRIGHT", "PADDDOWN", "PADDLEFT", "PAD1", "PAD2", "PAD3", "PAD4", "PADLSHOULDER", "PADRSHOULDER" }

-- This one comes first: once the game has answered for a controller button as a key, the addon
-- stops asking the controller itself about it, for as long as the simulator runs.
test("a controller the game does not answer for as keys is read from its own report of its buttons", function()
	StartAfresh()
	local isDown, play = IsKeyDown, PlaySoundFile
	local state, toIndex, toBinding = C_GamePad.GetDeviceMappedState, C_GamePad.ButtonBindingToIndex, C_GamePad.ButtonIndexToBinding
	local current, sounds, askedOfKeys = nil, {}, 0
	IsKeyDown = function(key)
		if key:find("^PAD") then
			askedOfKeys = askedOfKeys + 1
			return false -- the keyboard alone is seen this way
		end
		return current == key
	end
	PlaySoundFile = function(file, channel)
		sounds[#sounds + 1] = { file = file, channel = channel }
		return true, #sounds
	end
	C_GamePad.GetDeviceMappedState = function()
		local buttons = {}
		for place, name in ipairs(REPORTED) do
			buttons[place] = name == current
		end
		return { name = "A stand-in controller", labelStyle = "Letters", buttonCount = #REPORTED, axisCount = 0, stickCount = 0, buttons = buttons, axes = {}, sticks = {} }
	end
	C_GamePad.ButtonBindingToIndex = function(name)
		for place, button in ipairs(REPORTED) do
			if button == name then
				return place - 1
			end
		end
		return nil
	end
	C_GamePad.ButtonIndexToBinding = function(number)
		return REPORTED[number + 1]
	end
	local function Press(key)
		current = key
		Tick()
		Tick()
		current = nil
		Tick()
	end
	local ran, problem = pcall(function()
		for index, key in ipairs(ON_THE_PAD) do
			assertEquals(0, #sounds, "not before the last press (press " .. index .. ")")
			Press(key)
		end
		assertEquals(1, #sounds, "the controller's own report was enough")
		assertEquals(TUNE_FILE, sounds[1].file)
		assertEquals("Master", sounds[1].channel)
		assertTrue(askedOfKeys > 0, "the game was asked about the buttons as keys as well, and said no")
		StartAfresh()
		for _, key in ipairs({ "PADDUP", "PADDUP", "PADDDOWN", "PADDDOWN", "PADDLEFT", "PADDRIGHT", "PADDLEFT", "PADDRIGHT", "PAD1", "PAD2" }) do
			Press(key)
		end
		assertEquals(2, #sounds, "its B and A the other way round")
		StartAfresh()
		for _, key in ipairs({ "PADDUP", "UP", "PADDDOWN", "DOWN", "LEFT", "PADDRIGHT", "PADDLEFT", "RIGHT", "PAD2", "A" }) do
			Press(key)
		end
		assertEquals(3, #sounds, "and mixed with the keyboard")
		StartAfresh()
		for _, key in ipairs({ "PADDUP", "PADDUP", "PAD3", "PADDDOWN", "PADDDOWN", "PADLSHOULDER", "PADDLEFT", "PADDRIGHT", "PADDLEFT", "PADDRIGHT", "PAD4", "PAD2", "PAD1" }) do
			Press(key)
		end
		assertEquals(4, #sounds, "other buttons in between do not get in the way")
		StartAfresh()
		for _, key in ipairs({ "PADDUP", "PADDDOWN", "PADDDOWN", "PADDLEFT", "PADDRIGHT", "PADDLEFT", "PADDRIGHT", "PAD2", "PAD1" }) do
			Press(key)
		end
		assertEquals(4, #sounds, "an Up short is not the code")
	end)
	IsKeyDown, PlaySoundFile = isDown, play
	C_GamePad.GetDeviceMappedState, C_GamePad.ButtonBindingToIndex, C_GamePad.ButtonIndexToBinding = state, toIndex, toBinding
	if not ran then
		error(problem, 0)
	end
	NoProblems()
end)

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
		StartAfresh()
		for _, key in ipairs({ "PADDUP", "PADDUP", "PADDDOWN", "PADDDOWN", "PADDLEFT", "PADDRIGHT", "PADDLEFT", "PADDRIGHT", "PAD1", "PAD2" }) do
			Press(key)
		end
		assertEquals(2, #sounds, "the controller's B and A may come either way round")
		StartAfresh()
		for _, key in ipairs({ "PADDUP", "PADDUP", "PADDDOWN", "PADDDOWN", "PADDLEFT", "PADDRIGHT", "PADDLEFT", "PADDRIGHT", "PAD1", "PAD1" }) do
			Press(key)
		end
		assertEquals(2, #sounds, "but one of them twice is not the two")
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
		for _, key in ipairs({ "UP", "UP", "DOWN", "DOWN", "LEFT", "RIGHT", "LEFT", "RIGHT", "DOWN", "B", "A" }) do
			Press(key)
		end
		assertEquals(1, #sounds, "nor is it with a Down too many")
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
	-- How the controller's buttons were read (the tests above did it both ways), the most presses
	-- of the code made in a row since the addon was loaded, and the last presses seen.
	assertTrue(line:find("its buttons answered for by the game 6 of 6", 1, true) ~= nil, line)
	assertTrue(line:find("most presses in a row 10 of 10", 1, true) ~= nil, line)
	assertTrue(line:find("UP UP DOWN DOWN.", 1, true) ~= nil, line)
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
