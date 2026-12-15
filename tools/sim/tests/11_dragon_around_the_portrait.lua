-- Version 0.3.14 against Blizzard's real code and the game's own sheets of pictures: the dragon
-- of the game's target frame around the face of an elite or a rare creature. The simulator knows
-- where each picture lies on its sheet (it draws none of them); of the two gold dragons it has
-- the smaller drawing, the stand-in client of tools/tests the larger, so both are laid here and
-- there. The settings these files are written against (00_start.lua) have the dragon switched
-- off: each test here chooses, and puts that back.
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

local SILVER = "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Rare-Silver-Winged"
local GOLD = "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Gold"
local GOLD_WINGED = "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Gold-Winged"
-- The middle of the game's round face on each picture, by the picture's width.
local MIDDLE = { [SILVER] = { [110] = { 47, 41 } }, [GOLD] = { [100] = { 45, 49 }, [80] = { 36, 40 } }, [GOLD_WINGED] = { [110] = { 44, 44 }, [99] = { 36, 40 } } }

-- Checks that the dragon on `frame` is this picture of the game's, laid around the face.
local function IsDragon(frame, name, turned)
	local dragon, face = frame.dragon, frame.portrait
	local info = C_Texture.GetAtlasInfo(name)
	assertNotNil(info, "the game has the picture " .. name)
	local middle = MIDDLE[name][info.width]
	assertNotNil(middle, "at a size the addon knows: " .. tostring(info.width))
	assertTrue(dragon:IsShown(), name)
	assertEquals("OVERLAY", (dragon:GetDrawLayer()))
	assertEquals(frame.body, dragon:GetParent())
	local ulX, ulY, llX, llY, urX, urY = dragon:GetTexCoord()
	local left, right = info.leftTexCoord, info.rightTexCoord
	if turned then
		left, right = right, left
	end
	assertAlmostEquals(left, ulX, 0.0001, "the picture's place on its sheet")
	assertAlmostEquals(right, urX, 0.0001)
	assertAlmostEquals(info.topTexCoord, ulY, 0.0001)
	assertAlmostEquals(info.bottomTexCoord, llY, 0.0001)
	local scale = (frame.cfg.height - 2 * frame.pixel) / 58 * 1.06
	assertAlmostEquals(info.width * scale, dragon:GetWidth(), 0.01, "its own shape, at the size of this plate's face")
	assertAlmostEquals(info.height * scale, dragon:GetHeight(), 0.01)
	local x, y = face:GetCenter()
	if turned then
		assertAlmostEquals(x + middle[1] * scale, dragon:GetRight(), 0.05, "the middle of the game's face on the middle of ours")
	else
		assertAlmostEquals(x - middle[1] * scale, dragon:GetLeft(), 0.05, "the middle of the game's face on the middle of ours")
	end
	assertAlmostEquals(y + middle[2] * scale, dragon:GetTop(), 0.05)
	-- Around the face: the picture reaches past the plate above, below and on the outer side.
	assertTrue(dragon:GetTop() > frame:GetTop() and dragon:GetBottom() < frame:GetBottom(), "over the top edge and under the bottom one")
	if turned then
		assertTrue(dragon:GetLeft() < frame:GetLeft(), "and past the plate's left end")
	else
		assertTrue(dragon:GetRight() > frame:GetRight(), "and past the plate's right end")
	end
end

test("chosen for rares, a rare target has the game's silver dragon around its face and an elite keeps the small gold one", function()
	local frame, cfg = PugUnitFrames_target, ns.db.units.target
	local texts = frame.texts
	cfg.portraitDragon = "rare"
	ns.Refresh()
	A_Admin.SetTarget("Narg the Taskmaster", 11, 1, true)
	for classification, level in pairs({ rare = "11R", rareelite = "11R+" }) do
		A_Admin.SetTargetType(classification, "Humanoid", 2)
		Tick()
		ns.Frame.Refresh(frame)
		assertEquals(classification, UnitClassification("target"))
		IsDragon(frame, SILVER)
		assertFalse(texts.rank:IsShown(), "no small dragon as well")
		assertEquals(level, texts.level:GetText())
	end
	A_Admin.SetTargetType("elite", "Humanoid", 2)
	Tick()
	ns.Frame.Refresh(frame)
	assertFalse(frame.dragon:IsShown(), "an elite is no rare")
	assertTrue(texts.rank:IsShown())
	assertEquals("nameplates-icon-elite-gold", texts.rank:GetAtlas())
	assertEquals("Dragon around the portrait: the game has its three pictures.", StatusLine("Dragon around the portrait"))
	cfg.portraitDragon = "never"
	ns.Refresh()
	NoProblems()
end)

test("chosen for elites as well, as it starts, an elite and a boss have the gold dragons, and switched off nobody has one", function()
	local frame, cfg = PugUnitFrames_target, ns.db.units.target
	local texts = frame.texts
	cfg.portraitDragon = "all"
	ns.Refresh()
	A_Admin.SetTarget("Hogger", 11, 1, true)
	A_Admin.SetTargetType("elite", "Humanoid", 2)
	Tick()
	ns.Frame.Refresh(frame)
	IsDragon(frame, GOLD)
	assertFalse(texts.rank:IsShown())
	assertEquals("11+", texts.level:GetText())
	A_Admin.SetTargetType("worldboss", "Humanoid", 2)
	Tick()
	ns.Frame.Refresh(frame)
	assertEquals("worldboss", UnitClassification("target"))
	IsDragon(frame, GOLD_WINGED)
	A_Admin.SetTargetType("normal", "Humanoid", 2)
	Tick()
	ns.Frame.Refresh(frame)
	assertFalse(frame.dragon:IsShown(), "an ordinary creature has none")

	cfg.portraitDragon = "never"
	ns.Refresh()
	A_Admin.SetTargetType("rare", "Humanoid", 2)
	Tick()
	ns.Frame.Refresh(frame)
	assertFalse(frame.dragon:IsShown(), "switched off")
	assertTrue(texts.rank:IsShown(), "the small dragon beside the level instead")
	assertEquals("nameplates-icon-elite-silver", texts.rank:GetAtlas())
	A_Admin.SetTargetType("normal", "Humanoid", 2)
	A_Admin.ClearTarget()
	Tick()
	NoProblems()
end)

test("on the focus, whose portrait is at the left, the dragon is turned round; the frames of someone's target lie over it", function()
	local frame, cfg = PugUnitFrames_focus, ns.db.units.focus
	assertEquals("left", cfg.portrait)
	cfg.portraitDragon = "all"
	ns.Refresh()
	A_Admin.SetFocus("Narg the Taskmaster", 12, 1)
	A_Admin.SetFocusType("rare", "Humanoid", 2)
	Tick()
	ns.Frame.Refresh(frame)
	assertEquals("rare", UnitClassification("focus"))
	IsDragon(frame, SILVER, true)
	cfg.portrait = "right"
	ns.Refresh()
	Tick()
	IsDragon(frame, SILVER)
	cfg.portrait = "left"
	ns.Refresh()
	Tick()
	IsDragon(frame, SILVER, true)
	A_Admin.SetFocusType("normal", "Humanoid", 2)
	A_Admin.ClearFocus()
	cfg.portraitDragon = "never"
	ns.Refresh()
	Tick()

	for _, pair in ipairs({ { PugUnitFrames_target, PugUnitFrames_targettarget }, { PugUnitFrames_focus, PugUnitFrames_focustarget } }) do
		local big, small = pair[1], pair[2]
		assertTrue(small:GetFrameLevel() > big:GetFrameLevel())
		assertTrue(small.body:GetFrameLevel() > big.body:GetFrameLevel(), "the small frame's plate is drawn over the plate that carries the dragon")
		assertEquals(big:GetFrameStrata(), small:GetFrameStrata())
	end
	local target = PugUnitFrames_target
	assertTrue(target.texts.holder:GetFrameLevel() > target.body:GetFrameLevel(), "and on its own frame the words are drawn over it")
	NoProblems()
end)

test("the options offer the dragon around the portrait on the pages of the four frames that can show a creature", function()
	Settings.OpenToCategory(ns.Options.framesCategory:GetID())
	Tick()
	local page = ns.Options.pages.frames
	page.sections.marks:Click()
	local choice = page.controls.portraitDragon
	for _, kind in ipairs({ "target", "targettarget", "focus", "focustarget" }) do
		page.tabs[kind]:Click()
		Tick()
		assertTrue(choice:IsVisible(), "on the page of " .. kind)
	end
	for _, kind in ipairs({ "player", "pet", "party", "partypet", "raid" }) do
		page.tabs[kind]:Click()
		Tick()
		assertFalse(choice:IsVisible(), "and not on the page of " .. kind)
	end
	page.tabs.player:Click()
	Tick()
	page.sections.frame:Click()
	HideUIPanel(SettingsPanel)
	Tick()
	NoProblems()
end)
