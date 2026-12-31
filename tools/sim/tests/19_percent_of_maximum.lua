-- Against Blizzard's own interface code: what 0.3.25 added to the numbers. The health and the
-- power number written as the share that is left and the maximum, "percent / maximum"; and a
-- frame's switch that writes its power number as large as its health number.
local ns = PugUnitFrames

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

-- The frames page of the options, at the player's texts.
local function TextsPage()
	Settings.OpenToCategory(ns.Options.framesCategory:GetID())
	Tick()
	local page = ns.Options.pages.frames
	page.tabs.player:Click()
	page.sections.text:Click()
	Tick()
	return page
end

test("the health and the power number can be written percent / maximum", function()
	local frame, cfg = PugUnitFrames_player, ns.db.units.player
	local health, power = cfg.healthText, cfg.powerText
	A_Admin.SetPlayerHealth(4321, 5000)
	cfg.healthText, cfg.powerText = "percentMax", "percentMax"
	ns.Refresh()
	Tick()
	NoProblems()
	-- The simulator's short numbers are plainer than the game's, so the maximum is read by its figures.
	local written = frame.texts.health:GetText()
	assertEquals("86% / ", written:sub(1, 6), written)
	assertEquals("5000", (written:sub(7):gsub("%D", "")), written)
	assertTrue(frame.texts.power:IsShown())
	local powerWritten = frame.texts.power:GetText()
	assertNotNil(powerWritten:match("^%d+%% / %S+$"), powerWritten)
	-- It follows the health.
	A_Admin.SetPlayerHealth(2500, 5000)
	Tick()
	assertEquals("50% / ", frame.texts.health:GetText():sub(1, 6))
	A_Admin.SetPlayerHealth(5000, 5000)
	Tick()

	-- The options name it, and it is the style after "Short / maximum".
	local page = TextsPage()
	for _, key in ipairs({ "healthText", "powerText" }) do
		local button = select(1, page.controls[key]:GetChildren())
		assertEquals(ns.L["Percent / maximum"], button:GetText(), key)
		button:Click("RightButton")
		assertEquals("max", cfg[key], key)
		assertEquals(ns.L["Short / maximum"], button:GetText(), key)
		button:Click("LeftButton")
		assertEquals("percentMax", cfg[key], key)
	end
	page.sections.frame:Click()
	HideUIPanel(SettingsPanel)
	cfg.healthText, cfg.powerText = health, power
	ns.Refresh()
	Tick()
	NoProblems()
end)

test("a frame can write its power number as large as its health number", function()
	local frame, cfg = PugUnitFrames_player, ns.db.units.player
	local style, height, large = cfg.powerText, cfg.powerHeight, cfg.powerLarge
	local function Sizes()
		local _, healthSize = frame.texts.health:GetFont()
		local _, powerSize = frame.texts.power:GetFont()
		return healthSize, powerSize
	end
	-- What the power number is tied to: its bar, where the bar is tall enough to hold it.
	local function Holder()
		local _, holder = frame.texts.power:GetPoint(1)
		return holder
	end
	cfg.powerText, cfg.powerHeight, cfg.powerLarge = "value", 12, false
	ns.Refresh()
	Tick()
	local healthSize, powerSize = Sizes()
	assertAlmostEquals(healthSize - 2, powerSize, 0.01)
	assertTrue(Holder() == frame.power, "the small number is on its bar")

	cfg.powerLarge = true
	ns.Refresh()
	Tick()
	healthSize, powerSize = Sizes()
	assertAlmostEquals(healthSize, powerSize, 0.01)
	assertTrue(Holder() == frame.power, "and so is the large one, on a bar of twelve")
	NoProblems()

	-- A bar too low for the large number: it stands on the line under the name instead.
	cfg.powerHeight = 10
	ns.Refresh()
	Tick()
	assertTrue(Holder() ~= frame.power, "off the bar")
	assertTrue(frame.texts.power:IsShown())
	cfg.powerLarge = false
	ns.Refresh()
	Tick()
	assertTrue(Holder() == frame.power, "the small one fits it")
	cfg.powerHeight = 12
	ns.Refresh()
	Tick()

	-- The switch on the options page, after the power number's style.
	local page = TextsPage()
	local box = page.controls.powerLarge
	assertTrue(box:IsShown())
	assertEquals(ns.L["Power text as large as health text"], box.Text:GetText())
	assertFalse(box:GetChecked())
	box:Click()
	assertTrue(cfg.powerLarge)
	healthSize, powerSize = Sizes()
	assertAlmostEquals(healthSize, powerSize, 0.01)
	box:Click()
	assertFalse(cfg.powerLarge)
	healthSize, powerSize = Sizes()
	assertAlmostEquals(healthSize - 2, powerSize, 0.01)
	page.sections.frame:Click()
	HideUIPanel(SettingsPanel)

	cfg.powerText, cfg.powerHeight, cfg.powerLarge = style, height, large
	ns.Refresh()
	Tick()
	NoProblems()
end)
