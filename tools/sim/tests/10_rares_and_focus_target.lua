-- Version 0.3.13 against Blizzard's real code: the silver dragon on every rare creature, and the
-- frame of the focus's target. The simulator can make someone the focus but gives a focus no
-- target of its own, and standing one in would mean replacing a function the game's own code
-- calls (it then refuses things in the addon's name): the stand-in client of tools/tests has a
-- focus pick a target and drop it.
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

test("a rare creature has the game's silver dragon before its level, elite or not", function()
	local texts = PugUnitFrames_target.texts
	-- The small dragon is the subject here. (The large one around the portrait, 0.3.14, is the
	-- next test file's; the settings these files are written against have it switched off.)
	assertEquals("never", ns.db.units.target.portraitDragon)
	A_Admin.SetTarget("Hogger", 11, 1, true)
	for classification, level in pairs({ rare = "11R", rareelite = "11R+" }) do
		A_Admin.SetTargetType(classification, "Humanoid", 2)
		Tick()
		ns.Frame.Refresh(PugUnitFrames_target)
		assertEquals(classification, UnitClassification("target"))
		assertTrue(texts.rank:IsShown(), classification)
		assertEquals("nameplates-icon-elite-silver", texts.rank:GetAtlas(), classification)
		assertTrue(texts.rank:GetRight() <= texts.level:GetLeft(), "the level stands after it")
		assertEquals(level, texts.level:GetText(), "and says which of the two it is")
	end
	-- An elite keeps the gold one.
	A_Admin.SetTargetType("elite", "Humanoid", 2)
	Tick()
	ns.Frame.Refresh(PugUnitFrames_target)
	assertEquals("nameplates-icon-elite-gold", texts.rank:GetAtlas())
	A_Admin.SetTargetType("normal", "Humanoid", 2)
	A_Admin.ClearTarget()
	Tick()
	NoProblems()
end)

test("the focus's target has a frame beside the focus frame, which the game shows and hides by itself", function()
	local frame, cfg, focus = PugUnitFrames_focustarget, ns.db.units.focustarget, ns.db.units.focus
	assertNotNil(frame)
	assertEquals(frame, ns.Units.Get("focustarget"))
	assertTrue(cfg.enabled, "switched on as it starts")
	assertEquals("focustarget", frame:GetAttribute("unit"))
	assertEquals("focustarget", frame.unit)
	assertEquals("focustarget", frame.kind)

	-- Put back where it starts, it stands beside the focus frame as that stands now: whole on the
	-- screen and on none of the other single frames.
	ns.Defaults.Reset(ns.db, "focustarget")
	ns.Refresh()
	Tick()
	cfg = ns.db.units.focustarget
	local middleX, middleY = UIParent:GetCenter()
	local x, y = frame:GetCenter()
	assertAlmostEquals(cfg.x, x - middleX, 0.5, "built where the settings say")
	assertAlmostEquals(cfg.y, y - middleY, 0.5)
	assertAlmostEquals(cfg.width, frame:GetWidth(), 0.01)
	assertAlmostEquals(cfg.height, frame:GetHeight(), 0.01)
	local left, right = cfg.x - cfg.width / 2, cfg.x + cfg.width / 2
	local bottom, top = cfg.y - cfg.height / 2, cfg.y + cfg.height / 2
	assertTrue(left >= -UIParent:GetWidth() / 2 + 12 and right <= UIParent:GetWidth() / 2 - 12, "on the screen")
	for _, kind in ipairs({ "player", "target", "targettarget", "focus", "pet" }) do
		local other = ns.db.units[kind]
		local halfWidth, halfHeight = other.width * other.scale / 2, other.height * other.scale / 2
		assertTrue(right <= other.x - halfWidth or left >= other.x + halfWidth or top <= other.y - halfHeight or bottom >= other.y + halfHeight,
			"clear of the " .. kind .. " frame")
	end
	local focusLeft, focusRight = focus.x - focus.width * focus.scale / 2, focus.x + focus.width * focus.scale / 2
	local focusBottom, focusTop = focus.y - focus.height * focus.scale / 2, focus.y + focus.height * focus.scale / 2
	local reach = 10 + (focus.castHeight + 3 + 3 + focus.auraSize) * focus.scale -- a gap, and what stands out of the focus frame
	assertTrue(right >= focusLeft - reach and left <= focusRight + reach and top >= focusBottom - reach and bottom <= focusTop + reach,
		"and next to the focus frame")

	-- The game's own watch on the unit shows the frame while the focus has a target and hides it
	-- while it has none. Nobody is the focus: nothing to show.
	A_Admin.ClearFocus()
	Tick()
	assertFalse(frame:IsShown(), "no focus, no frame")
	assertEquals(("Target of focus: at %d, %d, not on screen: you have no focus."):format(cfg.x, cfg.y), StatusLine("Target of focus"))
	A_Admin.SetFocus("Morgash", 12, 9)
	Tick()
	assertTrue(PugUnitFrames_focus:IsShown(), "the focus has its frame")
	assertEquals(UnitExists("focustarget") and true or false, frame:IsShown(), "and its target's frame is up exactly while it has one")
	A_Admin.ClearFocus()
	Tick()

	-- Switched off it is away, and says so.
	cfg.enabled = false
	ns.Refresh()
	Tick()
	assertFalse(frame:IsShown())
	assertEquals("Target of focus: frame switched off.", StatusLine("Target of focus"))
	cfg.enabled = true
	ns.Refresh()
	Tick()
	NoProblems()
end)

test("the options have a page for the focus's target, next to the focus's", function()
	Settings.OpenToCategory(ns.Options.framesCategory:GetID())
	Tick()
	local page = ns.Options.pages.frames
	local tab = page.tabs.focustarget
	assertNotNil(tab)
	assertEquals("Target of focus", tab:GetText())
	assertTrue(tab:IsVisible())
	assertAlmostEquals(page.tabs.focus:GetTop(), tab:GetTop(), 0.01, "on the focus's line")
	assertAlmostEquals(page.tabs.focus:GetRight() + 4, tab:GetLeft(), 0.01, "right after it")
	tab:Click()
	Tick()
	assertEquals("focustarget", page.kind)
	assertTrue(page.controls.enabled:IsVisible())
	assertTrue(page.controls.width:IsVisible())
	assertFalse(page.controls.castbar:IsVisible(), "it has the settings of the target's target: no cast bar")
	page.sections.marks:Click()
	Tick()
	assertTrue(page.controls.elite:IsVisible(), "the dragon on elites and rares")
	page.tabs.player:Click()
	page.sections.frame:Click()
	HideUIPanel(SettingsPanel)
	Tick()
	NoProblems()
end)
