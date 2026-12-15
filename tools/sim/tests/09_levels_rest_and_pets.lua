-- Version 0.3.12 against Blizzard's real code: the level's color by the game's own word on how
-- hard a fight would be, the game's rising Zs as the resting icon, and the frames of the party's
-- pets on the game's own header for pets. The simulator has no party pets and seals nothing
-- (tools/tests has both).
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

-- The lines /pug status prints, and the one that has `words` in it.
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

test("the level of an enemy is in the tone of the game's own answer about how hard the fight would be", function()
	local kinds = Enum.RelativeContentDifficulty
	assertNotNil(kinds, "the client has the list of answers")
	local names = {
		[kinds.Trivial] = "trivial", [kinds.Easy] = "easy", [kinds.Fair] = "fair",
		[kinds.Difficult] = "hard", [kinds.Impossible] = "deadly",
	}
	local own = UnitLevel("player")
	local texts = PugUnitFrames_target.texts
	local function Shows(name, what)
		local tone = ns.Style.DIFFICULTY[name]
		local r, g, b = texts.level:GetTextColor()
		assertAlmostEquals(tone[1], r, 0.01, what)
		assertAlmostEquals(tone[2], g, 0.01, what)
		assertAlmostEquals(tone[3], b, 0.01, what)
	end
	-- What the simulator itself answers (the same for every level, as it turns out): the addon
	-- asks the client's own function and takes its word.
	for _, level in ipairs({ 1, own, own + 10 }) do
		A_Admin.SetTarget("Hogger", level, 1, true)
		ns.Refresh()
		Tick()
		local answer = C_PlayerInfo.GetContentDifficultyCreatureForPlayer("target")
		assertNotNil(names[answer], "an answer the addon knows, for level " .. level .. ": " .. tostring(answer))
		Shows(names[answer], "the simulator's answer at level " .. level)
	end
	-- And each of the five answers the game can give, stood in for.
	local AskBefore = C_PlayerInfo.GetContentDifficultyCreatureForPlayer
	local asked
	for answer, name in pairs(names) do
		C_PlayerInfo.GetContentDifficultyCreatureForPlayer = function(unit)
			asked = unit
			return answer
		end
		ns.Refresh()
		Tick()
		assertEquals("target", asked, "asked about the unit on the frame")
		Shows(name, name)
	end
	C_PlayerInfo.GetContentDifficultyCreatureForPlayer = AskBefore
	A_Admin.ClearTarget()
	ns.Refresh()
	Tick()
	NoProblems()
end)

test("the game's own Zs can be chosen as the resting icon, and they play while they are seen", function()
	local frame, cfg = PugUnitFrames_player, ns.db.units.player
	local marks = frame.marks
	assertEquals("moon", cfg.restIcon, "the moon to begin with")
	assertNil(marks.rest, "and nothing of the game's picture is made")
	-- The simulator's player is not in an inn: one who is, is stood in for.
	local IsRestingBefore = IsResting
	IsResting = function()
		return true
	end
	ns.Refresh()
	Tick()
	assertTrue(marks.state:IsShown(), "resting, under the moon")

	cfg.restIcon = "zzz"
	ns.Refresh()
	Tick()
	local rest, loop = marks.rest, marks.restLoop
	assertNotNil(rest, "made when it is chosen")
	assertTrue(rest:IsVisible())
	assertFalse(marks.state:IsShown(), "in the moon's place")
	assertEquals("ui-hud-unitframe-player-rest-flipbook", rest.zs:GetAtlas():lower(), "the game's own sheet")
	assertTrue(loop:IsPlaying(), "played, not shown as a sheet")
	assertEquals("REPEAT", loop:GetLooping())
	local flip = loop:GetAnimations()
	assertEquals(7, flip:GetFlipBookRows())
	assertEquals(6, flip:GetFlipBookColumns())
	assertEquals(42, flip:GetFlipBookFrames())
	assertAlmostEquals(1.5, flip:GetDuration(), 0.001)
	assertTrue(rest:GetWidth() > marks.state:GetWidth(), "larger than the moon")

	-- Out of sight and back: playing again.
	frame.body:Hide()
	assertFalse(rest:IsVisible())
	frame.body:Show()
	Tick()
	assertTrue(rest:IsVisible())
	assertTrue(loop:IsPlaying(), "it starts again when it comes back into view")

	IsResting = function()
		return false
	end
	ns.Refresh()
	Tick()
	assertFalse(rest:IsShown(), "no longer resting")
	assertFalse(loop:IsPlaying())

	IsResting = IsRestingBefore
	cfg.restIcon = "moon"
	ns.Refresh()
	Tick()
	NoProblems()
end)

test("the party's pets have the game's own header for pets, and a pet gets a frame from it", function()
	local header, cfg = PugUnitFrames_partypet, ns.db.units.partypet
	assertNotNil(header, "a third group beside the party's and the raid's")
	assertEquals(header, ns.Group.Get("partypet"))
	assertTrue(header:GetAttribute("showParty"))
	assertFalse(header:GetAttribute("showPlayer"), "the player's own pet has its frame")
	assertFalse(header:GetAttribute("showSolo"))
	assertEquals("PugUnitFramesGroupButtonTemplate", header:GetAttribute("template"))
	assertTrue(cfg.enabled, "switched on as it starts")
	assertEquals("TOP", header:GetAttribute("point"))
	assertAlmostEquals(-cfg.spacing, header:GetAttribute("yOffset"), 0.01)

	A_Admin.SetPartySize(2)
	ns.Refresh()
	Tick()
	assertTrue(header:IsShown(), "up while in a party")
	assertEquals("Party pets: 0 on screen.", StatusLine("Party pets"), "nobody has a pet out")

	-- The simulator's party has no pets, and standing one in would mean replacing a function the
	-- game's own code calls (it then refuses things in the addon's name). What can be seen here is
	-- that the game's header code has run: it makes its first button from the addon's template
	-- whether or not there is a pet for it, sizes it by the addon's snippet, and keeps it out of
	-- sight until it has a pet to show. The stand-in client of tools/tests has pets come and go.
	local button = header:GetAttribute("child1")
	assertNotNil(button, "the game made a button from the addon's template")
	assertEquals("partypet", button.kind, "and the addon dressed it as a pet's frame")
	assertAlmostEquals(cfg.width, button:GetWidth(), 0.01, "at the size its settings say")
	assertAlmostEquals(cfg.height, button:GetHeight(), 0.01)
	assertEquals("target", button:GetAttribute("type1"), "a click will target the pet")
	assertEquals("togglemenu", button:GetAttribute("*type2"))
	assertTrue(ClickCastFrames[button])
	assertNil(button:GetAttribute("unit"), "no pet, no unit")
	assertFalse(button:IsShown(), "and nothing on the screen")
	assertNil(header:GetAttribute("child2"))

	-- Switched off, the header is away.
	cfg.enabled = false
	ns.Refresh()
	Tick()
	assertFalse(header:IsShown())
	assertEquals("Party pets: switched off.", StatusLine("Party pets"))
	cfg.enabled = true
	A_Admin.SetPartySize(0)
	ns.Refresh()
	Tick()
	NoProblems()
end)

test("the options have a page for the party's pets and a choice of resting icon", function()
	Settings.OpenToCategory(ns.Options.framesCategory:GetID())
	Tick()
	local page = ns.Options.pages.frames
	local tab = page.tabs.partypet
	assertNotNil(tab)
	assertEquals("Party pets", tab:GetText())
	assertTrue(tab:IsVisible())
	-- Nine frames since 0.3.13: the row takes a second line in English too, and this tab starts it.
	assertAlmostEquals(page.tabs.party:GetTop() - 26, tab:GetTop(), 0.01, "on the second line")
	assertAlmostEquals(page.tabs.player:GetLeft(), tab:GetLeft(), 0.01, "at its start")
	assertTrue(page.tabs.party:GetRight() <= page.panel:GetRight(), "the first line ends on the page")
	assertTrue(page.tabs.raid:GetRight() <= page.panel:GetRight(), "and so does the second")
	tab:Click()
	Tick()
	assertEquals("partypet", page.kind)
	assertTrue(page.controls.width:IsVisible())
	assertFalse(page.controls.showPlayer:IsVisible())

	page.tabs.player:Click()
	page.sections.marks:Click()
	Tick()
	assertTrue(page.controls.restIcon:IsVisible(), "on the player's page")
	page.tabs.target:Click()
	Tick()
	assertFalse(page.controls.restIcon:IsVisible(), "and on no other")
	page.tabs.player:Click()
	page.sections.frame:Click()
	HideUIPanel(SettingsPanel)
	Tick()
	NoProblems()
end)
