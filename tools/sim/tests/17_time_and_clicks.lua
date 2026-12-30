-- Version 0.3.23 against Blizzard's real code: the time left written on an icon in figures, a
-- right click that takes one of the player's own buffs off, and a right click on a debuff that
-- casts the spell which removes it. All three rest on parts of the game's aura container that
-- this addon had not used before, and here the game's own code for them runs: its text binding
-- writes the time, its button takes the click, and its containers size themselves by what they
-- hold, with the simulator's layout working out where everything pinned to them comes to lie.
--
-- What is stood in for: the player's buffs and debuffs are the simulator's (A_Admin.AddBuff,
-- AddDebuff); which spells the player knows is answered by the test, as in the files before
-- this one; and the click comes from the simulator's side (SimInput), as a click of the mouse
-- comes from the game's. What the game seals in a fight the simulator does not, so what the
-- game wrote can be read back here, through securecallfunction, as it never can in the addon.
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

-- What the game set on one of its buttons or on a part of one, read the only way a test may.
local function Read(object, method, ...)
	return securecallfunction(object[method], object, ...)
end

-- The parts of the player's icons that have an aura on them, of one kind, in the order they stand.
local function Icons(kind)
	local shown = {}
	local there = PugUnitFrames_player.auras.sides.above
	for _, part in ipairs(there and there.parts or {}) do
		if part.kind == kind and Read(part.button, "IsShown") then
			shown[#shown + 1] = part
		end
	end
	table.sort(shown, function(a, b)
		return Read(a.button, "GetLeft") < Read(b.button, "GetLeft")
	end)
	return shown
end

-- The player's frame with icons over it, and back.
local function WithIcons(buffs, debuffs)
	local cfg = ns.db.units.player
	cfg.buffs, cfg.debuffs, cfg.auraTime, cfg.cure, cfg.auraSize = buffs, debuffs, true, true, 22
	A_Admin.ClearBuffs()
	ns.Refresh()
	Tick()
end

test("the game writes the time left on each of the player's buff icons in short words, with the stacks out of its way", function()
	WithIcons(8, 0)
	A_Admin.AddBuff(1459, "Arcane Intellect", 135932, 1800, 1)
	A_Admin.AddBuff(588, "Inner Fire", 135926, 45, 3)
	A_Admin.AddBuff(465, "Devotion Aura", 135893, 0, 1)
	Tick()
	local icons = Icons("buffs")
	assertEquals(3, #icons)
	local byText = {}
	for _, part in ipairs(icons) do
		assertTrue(Read(part.time, "IsShown"), "the text for the time is up")
		byText[Read(part.time, "GetText") or ""] = part
	end
	local half, short, endless = byText["29m"] or byText["30m"], byText["44s"] or byText["45s"], byText[""]
	assertNotNil(half, "half an hour, in minutes")
	assertNotNil(short, "under a minute and a half, in seconds, with no gap before the letter")
	assertNotNil(endless, "nothing for a buff that does not run out")
	assertEquals("3", Read(short.count, "GetText"), "the stacks")
	assertEquals("TOPRIGHT", (Read(short.count, "GetPoint", 1)), "in the top right corner")
	assertEquals("BOTTOM", (Read(short.time, "GetPoint", 1)), "the time along the foot of the icon")
	assertTrue(Read(short.time, "GetBottom") >= Read(short.button, "GetBottom") - 0.01, "inside the icon")
	assertTrue(Read(short.time, "GetTop") <= Read(short.button, "GetTop") + 0.01)
	assertTrue(Read(short.cooldown, "GetHideCountdownNumbers"), "the sweep writes none of its own under it")

	-- The game keeps it written.
	Tick(10)
	local later = Read(short.time, "GetText")
	assertTrue(later == "34s" or later == "35s", "ten seconds on: " .. tostring(later))
	assertEquals("Icons: the time left is written by the game, in short words; a right click takes one of your buffs off.", StatusLine("Icons"))

	-- A frame may go without, and an icon too small to read figures on has none.
	local cfg = ns.db.units.player
	cfg.auraTime = false
	ns.Refresh()
	Tick()
	assertFalse(Read(short.time, "IsShown"), "switched off for this frame")
	assertEquals("BOTTOMRIGHT", (Read(short.count, "GetPoint", 1)), "and the count back in its corner")
	cfg.auraTime, cfg.auraSize = true, 15
	ns.Refresh()
	Tick()
	assertFalse(Read(short.time, "IsShown"), "fifteen is too small")
	WithIcons(0, 0)
	NoProblems()
end)

test("a right click on one of the player's own buffs takes it off, and a floor under the icons keeps the click from the world", function()
	WithIcons(8, 0)
	A_Admin.AddBuff(1459, "Arcane Intellect", 135932, 1800, 1)
	A_Admin.AddBuff(588, "Inner Fire", 135926, 45, 3)
	Tick()
	local icons = Icons("buffs")
	assertEquals(2, #icons)
	assertTrue(icons[1].cancels and icons[2].cancels, "both were told which click to take")

	-- The floor: pinned to the container, so exactly as large as the icons, and under them.
	local there = PugUnitFrames_player.auras.sides.above
	local floor = there.floor
	assertNotNil(floor)
	assertTrue(floor:IsVisible())
	assertTrue(floor:IsMouseEnabled(), "it takes the click the icons pass on")
	assertAlmostEquals(Read(there.container, "GetLeft"), Read(floor, "GetLeft"), 0.01)
	assertAlmostEquals(Read(there.container, "GetWidth"), Read(floor, "GetWidth"), 0.01)
	assertAlmostEquals(Read(there.container, "GetHeight"), Read(floor, "GetHeight"), 0.01)
	assertAlmostEquals(2 * 22 + 2, Read(floor, "GetWidth"), 0.01, "two icons wide")
	assertTrue(floor:GetFrameLevel() < Read(icons[1].button, "GetFrameLevel"), "under the icons")

	-- The click, from the game's side as a click of the mouse is: Blizzard's own handler on the
	-- button takes the buff off.
	local gone = icons[2]
	SimInput.Click(gone.button, "RightButton", false)
	Tick()
	assertEquals(1, #Icons("buffs"), "one buff left")
	SimInput.Click(Icons("buffs")[1].button, "LeftButton", false)
	Tick()
	assertEquals(1, #Icons("buffs"), "a left click takes nothing off")
	assertAlmostEquals(22, Read(floor, "GetWidth"), 0.01, "and the floor is one icon wide now")
	WithIcons(0, 0)
	NoProblems()
end)

-- A mage who knows Remove Lesser Curse, as the test says.
local REMOVE_LESSER_CURSE = 475

test("a right click on a debuff: the button for a spell is under the debuff icons while there is something for it to remove, and has no size while there is not", function()
	local realKnown = C_SpellBook.IsSpellKnown
	C_SpellBook.IsSpellKnown = function(spell, bank)
		return spell == REMOVE_LESSER_CURSE or realKnown(spell, bank)
	end
	A_Admin.SetPlayerClass(8)
	local _, class = UnitClass("player")
	assertEquals("MAGE", class)
	A_Admin.FireEvent("SPELLS_CHANGED")
	WithIcons(8, 4)
	A_Admin.AddBuff(1459, "Arcane Intellect", 135932, 1800, 1)
	Tick()

	local frame = PugUnitFrames_player
	local cures = frame.cures
	assertEquals(1, #cures.armed, "one spell in place")
	assertEquals(REMOVE_LESSER_CURSE, cures.armed[1].spell)
	local click, shape, sensor = cures.clicks[1], cures.shape, cures.sensors[1]
	assertTrue((click:IsProtected()), "one of the game's secure buttons")
	assertEquals("spell", click:GetAttribute("*type-cure"))
	assertEquals(REMOVE_LESSER_CURSE, click:GetAttribute("*spell-cure"))
	assertEquals("cure", click:GetAttribute("*helpbutton2"), "a right click on someone the player can help")
	assertTrue(click:GetAttribute("useparent-unit"), "on whoever the frame shows")
	assertEquals(frame, click:GetParent())
	assertNil(click:GetAttribute("*type2"), "and nothing else: no menu, no target")
	assertNil(click:GetScript("PreClick"), "with no script of the addon's on it")
	assertNil(click:GetScript("PostClick"))

	-- No debuff: nothing to click. (A frame of no size is a pixel here, and nothing in the game.)
	assertTrue(Read(click, "GetWidth") <= 1, "no debuff: the button has no width")

	-- A debuff that is no curse: the shape is as large as its icon, the sensor is empty.
	A_Admin.AddDebuff(589, "Shadow Word: Pain", 136207, 18, 1)
	Tick()
	local debuffs = Icons("debuffs")
	assertEquals(1, #debuffs)
	assertAlmostEquals(22, Read(shape, "GetWidth"), 0.01, "the shape is the row of debuff icons")
	assertAlmostEquals(22, Read(shape, "GetHeight"), 0.01)
	assertAlmostEquals(Read(debuffs[1].button, "GetLeft"), Read(shape, "GetLeft"), 0.01, "where they stand")
	assertAlmostEquals(Read(debuffs[1].button, "GetBottom"), Read(shape, "GetBottom"), 0.01)
	assertTrue(Read(sensor, "GetWidth") <= 1, "nothing of a mage's to remove")
	assertTrue(Read(click, "GetWidth") <= 1, "so the button still has no width")

	-- A curse as well: the sensor is a row wide, and the button lies under both icons.
	A_Admin.AddDebuff(980, "Curse of Agony", 136139, 24, 1, "Curse")
	Tick()
	debuffs = Icons("debuffs")
	assertEquals(2, #debuffs)
	local row = 9 * (22 + 2) - 2 + 0.5
	assertAlmostEquals(row, Read(sensor, "GetWidth"), 0.01, "a curse is there: a whole row wide")
	assertAlmostEquals(row, Read(click, "GetWidth"), 0.01, "the button as wide as the sensor")
	assertAlmostEquals(22, Read(click, "GetHeight"), 0.01, "and as high as the rows of debuffs")
	for index, part in ipairs(debuffs) do
		assertTrue(Read(part.button, "GetLeft") >= Read(click, "GetLeft") - 0.01, "icon " .. index .. " lies over it")
		assertTrue(Read(part.button, "GetRight") <= Read(click, "GetRight") + 0.01)
		assertAlmostEquals(Read(part.button, "GetBottom"), Read(click, "GetBottom"), 0.01)
		assertAlmostEquals(Read(part.button, "GetTop"), Read(click, "GetTop"), 0.01)
		assertTrue(click:GetFrameLevel() < Read(part.button, "GetFrameLevel"), "under the icon")
	end
	-- The buffs stand in the row over the debuffs: out of its reach.
	local buffs = Icons("buffs")
	assertEquals(1, #buffs)
	assertTrue(Read(buffs[1].button, "GetBottom") >= Read(click, "GetTop") - 0.01, "the buff's row is over the button, not on it")
	-- And over the floor that the buffs' right click needs: a debuff's click stops at the button.
	local floor = frame.auras.sides.above.floor
	assertNotNil(floor)
	assertTrue(floor:GetFrameLevel() < click:GetFrameLevel(), "the floor lies under the button")

	-- A click on it, from the game's side: Blizzard's secure handler runs it without a word.
	SimInput.Click(click, "RightButton", true)
	SimInput.Click(click, "RightButton", false)
	Tick()

	-- The debuffs gone: no size again.
	A_Admin.ClearBuffs()
	Tick()
	assertTrue(Read(click, "GetWidth") <= 1, "nothing left: nothing to click")
	assertEquals("Right click on a debuff: " .. (C_Spell.GetSpellName(REMOVE_LESSER_CURSE) or tostring(REMOVE_LESSER_CURSE)) .. " (Curse); on: " .. (function()
		local on = {}
		for _, kind in ipairs(ns.Defaults.KINDS) do
			local cfg = ns.db.units[kind]
			if cfg.enabled and cfg.cure and cfg.debuffs > 0 and cfg.debuffSide ~= "inside" then
				on[#on + 1] = kind
			end
		end
		return table.concat(on, ", ")
	end)() .. ".", StatusLine("Right click on a debuff"))

	-- Switched off for the frame: put away.
	ns.db.units.player.cure = false
	ns.Refresh()
	Tick()
	assertFalse(click:IsShown())
	assertFalse(shape:IsShown())

	C_SpellBook.IsSpellKnown = realKnown
	A_Admin.SetPlayerClass(2)
	A_Admin.FireEvent("SPELLS_CHANGED")
	WithIcons(0, 0)
	NoProblems()
end)

test("the Icons page has both switches, on every frame", function()
	Settings.OpenToCategory(ns.Options.framesCategory:GetID())
	Tick()
	local page = ns.Options.pages.frames
	for _, kind in ipairs({ "player", "target", "party" }) do
		page.tabs[kind]:Click()
		page.sections.icons:Click()
		Tick()
		for _, key in ipairs({ "auraTime", "cure" }) do
			local box = page.controls[key]
			assertNotNil(box, kind .. " " .. key)
			assertTrue(box:IsVisible(), kind .. " has " .. key)
		end
		assertEquals(ns.L["Time left as a number on icons"], page.controls.auraTime.Text:GetText())
		assertEquals(ns.L["Right-click a debuff to remove it"], page.controls.cure.Text:GetText())
	end
	page.tabs.player:Click()
	page.sections.frame:Click()
	HideUIPanel(SettingsPanel)
	Tick()
	NoProblems()
end)
