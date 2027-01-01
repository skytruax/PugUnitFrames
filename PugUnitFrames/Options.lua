local ADDON, ns = ...

-- The options: a page for the look and the profile, a page for the frames, one at a time, and
-- a page for the toolbox (Toolbox.lua). The controls are drawn from the description of the
-- settings in Defaults.lua, so a setting added there appears here by itself, checked the same
-- way wherever it comes from.
local Options = {}
ns.Options = Options

local L = ns.L
local Defaults = ns.Defaults

local ROW = 28
local LABEL_WIDTH = 190
local COLUMN = 330

---------------------------------------------------------------------------
-- What the settings are called
---------------------------------------------------------------------------
local SETTING_LABELS = {
	theme = "Theme", texture = "Bar texture", font = "Font", fontSize = "Text size", outline = "Outlined text",
	shadows = "Shadows under frames",
	smooth = "Bars glide to a new value", farAlpha = "Out-of-range members fade to", tooltips = "Tooltips on frames",
	alpha = "Opacity of all frames",
	enabled = "Show this frame", width = "Width", height = "Height", scale = "Scale",
	calm = "Out of combat with no target, fade to", hideInGroup = "Hide while in a group",
	powerHeight = "Power bar height", hideNoPower = "Hide an empty power bar",
	color = "Health color", invert = "Dark bar, color where health is missing", fill = "Bars fill",
	roleColor = "Color tanks and healers by role", ownPlace = "My place among them",
	healthText = "Health text", powerText = "Power text", powerLarge = "Power text as large as health text",
	name = "Name", surname = "Surname", level = "Level", levelBadge = "Level as a badge (on the portrait)",
	portrait = "Portrait", mirror = "Mirror the portrait",
	buffs = "Buffs shown", debuffs = "Debuffs shown", myBuffs = "Only my buffs", myDebuffs = "Only my debuffs",
	auraTime = "Time left as a number on icons", cure = "Right-click a debuff to remove it",
	auraSize = "Icon size", auraPerRow = "Icons per row", buffSide = "Buffs go", debuffSide = "Debuffs go",
	reminders = "Remind me of missing class buffs", reminderSide = "Reminders go",
	castbar = "Cast bar", castHeight = "Cast bar height",
	castLocked = "Green if interruptible, else red", castTime = "Time on the cast bar",
	threat = "Outline when attacked", range = "Fade when out of range", heals = "Healing on its way",
	absorbs = "Shields on the health bar",
	marks = "Marks (raid icon, ready check)", combat = "Combat and resting mark", dispel = "Light up debuffs I can remove",
	restIcon = "Resting icon",
	leader = "Leader's mark", role = "Role mark (tank, healer, damage)", pvp = "PvP flag",
	elite = "Dragon on elites and rares", portraitDragon = "Dragon around the portrait",
	quest = "Questie's icon on quest creatures",
	happiness = "Pet's mood", highlight = "Outline the one I have targeted",
	points = "Combo points", totems = "Totems and hawks", totemSide = "Totems and hawks go",
	growth = "Members go", spacing = "Gap between members", showPlayer = "Include me", showSolo = "Show when alone",
	byRole = "Tanks first, then healers",
	perColumn = "Members per column", columnGrowth = "Columns go", columnSpacing = "Gap between columns",
	scaleSmall = "Size with up to 10 players", scaleMid = "Size with up to 20 players",
	hideParty = "Hide the party frames in a raid",
	mountZoom = "Zoom out while mounted", mountZoomPercent = "Zoom out by",
}

-- The sections a frame's settings are shown in (Defaults.UNIT_SECTIONS).
local SECTION_LABELS = { frame = "Frame", bars = "Bars", text = "Text and portrait", marks = "Marks", icons = "Icons" }

local CHOICE_LABELS = {
	theme = { slate = "Slate", night = "Night", hearth = "Hearth" },
	texture = { smooth = "Smooth", flat = "Flat", glass = "Glass" },
	font = { inter = "Inter", game = "The game's font" },
	tooltips = { always = "Always", calm = "Out of combat", never = "Never" },
	color = { class = "Class", reaction = "Friend or foe", health = "By health", plain = "Plain" },
	fill = { right = "To the right", left = "To the left", up = "Upwards" },
	healthText = { none = "None", value = "Exact (1,234,567)", short = "Short (1234K)", percent = "Percent (87%)", both = "Short and percent", percentShort = "Percent and short", max = "Short / maximum", percentMax = "Percent / maximum", deficit = "What is missing" },
	powerText = { none = "None", value = "Exact (1,234,567)", short = "Short (1234K)", percent = "Percent (87%)", both = "Short and percent", percentShort = "Percent and short", max = "Short / maximum", percentMax = "Percent / maximum" },
	portrait = { none = "None", left = "Left", right = "Right" },
	buffSide = { below = "Below", above = "Above", right = "Right", left = "Left", inside = "On the frame" },
	debuffSide = { below = "Below", above = "Above", right = "Right", left = "Left", inside = "On the frame" },
	growth = { down = "Down", up = "Up", right = "Right", left = "Left" },
	columnGrowth = { down = "Down", up = "Up", right = "Right", left = "Left" },
	ownPlace = { first = "First", last = "Last" },
	castTime = { none = "None", left = "Time left", both = "Left / total" },
	reminderSide = { right = "Right", left = "Left" },
	totemSide = { below = "Below", above = "Above" },
	restIcon = { moon = "Moon", zzz = "The game's Zzz" },
	portraitDragon = { never = "Never", rare = "Rares", all = "Elites and rares" },
}

-- Numbers that are a share of something are shown as a percentage.
local AS_PERCENT = { scale = true, scaleSmall = true, scaleMid = true, farAlpha = true, alpha = true, calm = true }
-- And the ones that are kept as a percentage get its sign.
local IN_PERCENT = { mountZoomPercent = true }

local function SettingLabel(key)
	return L[SETTING_LABELS[key]]
end

local function ChoiceLabel(key, value)
	return L[CHOICE_LABELS[key][value]]
end

local function NumberText(key, value)
	if AS_PERCENT[key] then
		return ("%d%%"):format(value * 100 + 0.5)
	elseif IN_PERCENT[key] then
		return ("%d%%"):format(math.floor(value + 0.5))
	end
	return ("%d"):format(value)
end

---------------------------------------------------------------------------
-- Controls
---------------------------------------------------------------------------
-- Every control has :Sync(), which shows the setting's current value, and :Place(x, y).
-- `get` returns the value, `set` stores it and brings the frames up to date.

local function PlaceAt(self, x, y)
	self:ClearAllPoints()
	self:SetPoint("TOPLEFT", self:GetParent(), "TOPLEFT", x, y)
end

local function MakeCheck(panel, key, get, set)
	local check = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
	check:SetSize(24, 24)
	check.Text:SetFontObject("GameFontHighlight")
	check.Text:SetText(SettingLabel(key))
	check:SetScript("OnClick", function(self)
		ns.Try(set, self:GetChecked() and true or false)
	end)
	check.Sync = function(self)
		self:SetChecked(get())
	end
	check.Place = PlaceAt
	return check
end

-- A label, then - and + around the value.
local function MakeStepper(panel, key, spec, get, set)
	local row = CreateFrame("Frame", nil, panel)
	row:SetSize(COLUMN - 10, ROW - 4)
	local label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	label:SetPoint("LEFT", 4, 0)
	label:SetText(SettingLabel(key))
	local value = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	value:SetPoint("CENTER", row, "LEFT", LABEL_WIDTH + 62, 0)

	local function Step(direction)
		-- Onto the step's grid, so 46 + 2 is 48 and not 47.999.
		local stepped = math.floor((get() + direction * spec.step) / spec.step + 0.5) * spec.step
		set(math.max(spec.low, math.min(spec.high, stepped)))
	end
	local minus = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
	minus:SetSize(24, 22)
	minus:SetPoint("LEFT", row, "LEFT", LABEL_WIDTH, 0)
	minus:SetText("-")
	minus:SetScript("OnClick", function() ns.Try(Step, -1) end)
	local plus = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
	plus:SetSize(24, 22)
	plus:SetPoint("LEFT", row, "LEFT", LABEL_WIDTH + 100, 0)
	plus:SetText("+")
	plus:SetScript("OnClick", function() ns.Try(Step, 1) end)

	row.Sync = function()
		value:SetText(NumberText(key, get()))
	end
	row.Place = PlaceAt
	return row
end

-- A label, then a button that shows the choice and moves to the next one when clicked
-- (the previous one with the right mouse button).
local function MakeChoice(panel, key, spec, get, set)
	local row = CreateFrame("Frame", nil, panel)
	row:SetSize(COLUMN - 10, ROW - 4)
	local label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	label:SetPoint("LEFT", 4, 0)
	label:SetText(SettingLabel(key))

	local button = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
	button:SetSize(134, 22)
	button:SetPoint("LEFT", row, "LEFT", LABEL_WIDTH, 0)
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	button:SetScript("OnClick", function(_, mouseButton)
		ns.Try(function()
			local choices, current = spec.choices, get()
			local index = 1
			for i, choice in ipairs(choices) do
				if choice == current then
					index = i
				end
			end
			local step = mouseButton == "RightButton" and -1 or 1
			set(choices[(index - 1 + step) % #choices + 1])
		end)
	end)

	row.Sync = function()
		button:SetText(ChoiceLabel(key, get()))
	end
	row.Place = PlaceAt
	return row
end

-- A label, then the game's own slider, with a stepper at each end and the value after it. A
-- game without that slider gets the - and + of MakeStepper for the setting.
local SLIDER_ROW = 40
local function MakeSlider(panel, key, spec, get, set)
	local Game = MinimalSliderWithSteppersMixin
	if not (Game and Game.Event and Game.Label) then
		return MakeStepper(panel, key, spec, get, set)
	end
	local row = CreateFrame("Frame", nil, panel)
	row:SetSize(2 * COLUMN - 10, SLIDER_ROW)
	local label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	label:SetPoint("LEFT", 4, 0)
	label:SetText(SettingLabel(key))

	-- Onto the step's grid and inside the range: a slider answers with whatever lies under the
	-- pointer.
	local function OnGrid(value)
		local stepped = math.floor((value - spec.low) / spec.step + 0.5) * spec.step + spec.low
		return math.max(spec.low, math.min(spec.high, stepped))
	end
	local slider = CreateFrame("Frame", nil, row, "MinimalSliderWithSteppersTemplate")
	slider:SetPoint("LEFT", row, "LEFT", LABEL_WIDTH, 0)
	slider:Init(get(), spec.low, spec.high, (spec.high - spec.low) / spec.step, {
		[Game.Label.Right] = function(value)
			return NumberText(key, OnGrid(value))
		end,
	})
	-- The game calls this with whoever registered it first, then the value. A setting that
	-- lies between two steps (a percent taken from the camera, say) is shown at the nearer one
	-- and left as it is: only a move to another step sets it.
	slider:RegisterCallback(Game.Event.OnValueChanged, function(_, value)
		value = OnGrid(value)
		if value ~= OnGrid(get()) then
			ns.Try(set, value)
		end
	end, row)
	row.slider = slider

	row.Sync = function()
		slider:SetValue(get())
	end
	row.Place = PlaceAt
	return row
end

local function MakeControl(panel, key, spec, get, set)
	if spec.type == "bool" then
		return MakeCheck(panel, key, get, set)
	elseif spec.type == "number" then
		return MakeStepper(panel, key, spec, get, set)
	end
	return MakeChoice(panel, key, spec, get, set)
end

local function MakeButton(panel, text, width, onClick)
	local button = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	button:SetSize(width, 22)
	button:SetText(text)
	button:SetScript("OnClick", function()
		ns.Try(onClick)
	end)
	button.Place = PlaceAt
	return button
end

local function MakeHeading(panel, text, x, y)
	local heading = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	heading:SetPoint("TOPLEFT", x, y)
	heading:SetText(text)
	return heading
end

---------------------------------------------------------------------------
-- The general page
---------------------------------------------------------------------------
local general = { controls = {} }

local function SyncGeneral()
	if not general.panel then
		return
	end
	for _, control in ipairs(general.controls) do
		control:Sync()
	end
	general.lock:SetText(ns.db.locked and L["Unlock frames to move them"] or L["Lock frames"])
	general.test:SetText(ns.Units.IsTesting() and L["End the test"] or L["Show every frame (test)"])
	general.profile:SetText(L["Profile"] .. ": |cffffffff" .. ns.profileName .. "|r")
	general.reload:SetShown(ns.Blizzard.NeedsReload())
	general.reloadNote:SetShown(ns.Blizzard.NeedsReload())
end

local function BuildGeneral(panel)
	local db = function() return ns.db end
	local y = -16
	MakeHeading(panel, "Pug Unit Frames", 16, y)
	local version = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	version:SetPoint("TOPLEFT", 190, y - 4)
	version:SetText(L["Version"] .. " " .. ns.version .. "    /pug")
	y = y - 34

	general.lock = MakeButton(panel, "", 230, function()
		ns.Movers.SetLocked(not ns.db.locked)
		SyncGeneral()
	end)
	general.lock:Place(16, y)
	general.test = MakeButton(panel, "", 230, function()
		ns.Units.SetTesting(not ns.Units.IsTesting())
	end)
	general.test:Place(252, y)
	y = y - 38

	MakeHeading(panel, L["Look"], 16, y)
	y = y - 26
	for index, key in ipairs(Defaults.GENERAL_ORDER) do
		local control = MakeControl(panel, key, Defaults.GENERAL_SPEC[key],
			function() return db()[key] end,
			function(value)
				db()[key] = value
				ns.Refresh()
				SyncGeneral()
			end)
		local column, row = (index - 1) % 2, math.floor((index - 1) / 2)
		control:Place(16 + column * COLUMN, y - row * ROW)
		general.controls[#general.controls + 1] = control
	end
	y = y - math.ceil(#Defaults.GENERAL_ORDER / 2) * ROW - 14

	MakeHeading(panel, L["Hide the game's own frames"], 16, y)
	y = y - 26
	for index, key in ipairs(Defaults.HIDE_ORDER) do
		local check = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
		check:SetSize(24, 24)
		check.Text:SetFontObject("GameFontHighlight")
		check.Text:SetText(key == "castbar" and L["Cast bar"] or key == "buffs" and L["Buffs and debuffs"] or Defaults.Label(key))
		check:SetScript("OnClick", function(self)
			ns.Try(function()
				db().hide[key] = self:GetChecked() and true or false
				ns.Refresh()
				SyncGeneral()
			end)
		end)
		check.Sync = function(self)
			self:SetChecked(db().hide[key])
		end
		local column, row = (index - 1) % 4, math.floor((index - 1) / 4)
		check:SetPoint("TOPLEFT", panel, "TOPLEFT", 16 + column * 160, y - row * ROW)
		general.controls[#general.controls + 1] = check
	end
	y = y - math.ceil(#Defaults.HIDE_ORDER / 4) * ROW

	-- Someone who shows themselves among the party frames wants no player frame at all: neither
	-- ours nor the game's, which otherwise comes back when ours is switched off.
	local hideAll = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
	hideAll:SetSize(24, 24)
	hideAll.Text:SetFontObject("GameFontHighlight")
	hideAll.Text:SetText(L["Also where my own frame is switched off"])
	hideAll:SetScript("OnClick", function(self)
		ns.Try(function()
			db().hideAll = self:GetChecked() and true or false
			ns.Refresh()
			SyncGeneral()
		end)
	end)
	hideAll.Sync = function(self)
		self:SetChecked(db().hideAll)
	end
	hideAll:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, y)
	general.controls[#general.controls + 1] = hideAll
	general.hideAll = hideAll
	y = y - ROW - 4

	general.reloadNote = panel:CreateFontString(nil, "ARTWORK", "GameFontRedSmall")
	general.reloadNote:SetPoint("TOPLEFT", 20, y - 4)
	general.reloadNote:SetText(L["A frame of the game's that was hidden comes back after a reload."])
	general.reload = MakeButton(panel, L["Reload now"], 120, ReloadUI)
	general.reload:Place(470, y)
	y = y - 36

	MakeHeading(panel, L["Profile"], 16, y)
	y = y - 28
	general.profile = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	general.profile:SetPoint("TOPLEFT", 20, y - 4)
	local x = 250
	local function Add(text, width, onClick)
		local button = MakeButton(panel, text, width, onClick)
		button:Place(x, y)
		x = x + width + 6
	end
	Add(L["Next"], 70, function()
		local names = ns.GetProfileNames()
		for index, name in ipairs(names) do
			if name == ns.profileName then
				ns.Profiles.Switch(names[index % #names + 1])
				break
			end
		end
		Options.Sync()
	end)
	Add(L["Copy"], 70, function()
		ns.Profiles.Copy()
		Options.Sync()
	end)
	Add(L["Delete"], 70, function()
		if not ns.Profiles.DeleteCurrent() then
			ns.Print(L["This is the only profile, so it stays."])
		end
		Options.Sync()
	end)
	Add(L["Export / import"], 130, function()
		ns.Profiles.ShowWindow()
	end)
end

---------------------------------------------------------------------------
-- The frames page
---------------------------------------------------------------------------
local frames = { kind = "player", section = Defaults.UNIT_SECTIONS[1].key, controls = {}, tabs = {}, sections = {}, lowered = 0 }

-- Where the rows of the page start: the frames, the parts of a frame's settings, the controls.
-- The row of frames takes a second line where its names would run past the page (eight frames,
-- and their names are longer in some languages); what is under it moves down by that much.
local TABS_Y, SECTIONS_Y, CONTROLS_Y = -44, -74, -112
local TAB_ROW = 26
local PAGE_WIDTH = 16 + 2 * COLUMN - 10 -- as far across as the controls go

local function SyncFrames()
	if not frames.panel then
		return
	end
	local kind = frames.kind
	for tabKind, tab in pairs(frames.tabs) do
		tab:SetEnabled(tabKind ~= kind)
	end
	local inSection = {}
	for _, section in ipairs(Defaults.UNIT_SECTIONS) do
		frames.sections[section.key]:SetEnabled(section.key ~= frames.section)
		if section.key == frames.section then
			for _, key in ipairs(section.keys) do
				inSection[key] = true
			end
		end
	end
	-- The controls of this section that this kind of frame has, in two columns; the rest are put away.
	local shown = {}
	for _, key in ipairs(Defaults.UNIT_ORDER) do
		local control = frames.controls[key]
		if inSection[key] and Defaults.UnitSpec(kind, key) then
			shown[#shown + 1] = control
		else
			control:Hide()
		end
	end
	local perColumn = math.ceil(#shown / 2)
	for index, control in ipairs(shown) do
		local column, row = math.floor((index - 1) / perColumn), (index - 1) % perColumn
		control:Place(16 + column * COLUMN, CONTROLS_Y - frames.lowered - row * ROW)
		control:Show()
		control:Sync()
	end
end

local function TabWidth(label)
	return math.max(64, #label * 7 + 16)
end

local function BuildFrames(panel)
	MakeHeading(panel, L["Frames"], 16, -16)
	-- Which frame, then which part of its settings.
	local x, lowered = 16, 0
	for _, kind in ipairs(Defaults.KINDS) do
		local label = Defaults.Label(kind)
		local width = TabWidth(label)
		if x > 16 and x + width > PAGE_WIDTH then
			x, lowered = 16, lowered + TAB_ROW
		end
		local tab = MakeButton(panel, label, width, function()
			frames.kind = kind
			SyncFrames()
		end)
		tab:Place(x, TABS_Y - lowered)
		x = x + width + 4
		frames.tabs[kind] = tab
	end
	frames.lowered = lowered
	x = 16
	for _, section in ipairs(Defaults.UNIT_SECTIONS) do
		local label = L[SECTION_LABELS[section.key]]
		local tab = MakeButton(panel, label, TabWidth(label), function()
			frames.section = section.key
			SyncFrames()
		end)
		tab:Place(x, SECTIONS_Y - lowered)
		x = x + tab:GetWidth() + 4
		frames.sections[section.key] = tab
	end

	for _, key in ipairs(Defaults.UNIT_ORDER) do
		frames.controls[key] = MakeControl(panel, key, Defaults.UNIT_SPEC[key],
			function() return ns.db.units[frames.kind][key] end,
			function(value)
				ns.db.units[frames.kind][key] = value
				ns.Refresh()
				SyncFrames()
			end)
	end

	local reset = MakeButton(panel, L["Reset this frame"], 160, function()
		Defaults.Reset(ns.db, frames.kind)
		ns.Refresh()
		SyncFrames()
	end)
	reset:ClearAllPoints()
	reset:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 16, 14)
end

---------------------------------------------------------------------------
-- The toolbox page
---------------------------------------------------------------------------
local toolbox = { controls = {} }

local function SyncToolbox()
	if not toolbox.panel then
		return
	end
	for _, control in ipairs(toolbox.controls) do
		control:Sync()
	end
end

local function BuildToolbox(panel)
	MakeHeading(panel, L["Toolbox"], 16, -16)
	-- The toolbox is a file of its own, new in 0.3.26, and the game learns of a new file only
	-- when it is started: after an update in the middle of a session it is not there yet.
	if not ns.Toolbox then
		local missing = panel:CreateFontString(nil, "ARTWORK", "GameFontRed")
		missing:SetPoint("TOPLEFT", 20, -52)
		missing:SetText(L["not loaded: close the game completely and start it again"])
		toolbox.missing = missing
		return
	end
	local y = -50
	local camera = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	camera:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, y)
	camera:SetText(L["Camera"])
	y = y - 24
	for _, key in ipairs(Defaults.TOOLBOX_ORDER) do
		local spec = Defaults.GENERAL_SPEC[key]
		local make = spec.type == "number" and MakeSlider or MakeControl
		local control = make(panel, key, spec,
			function() return ns.db[key] end,
			function(value)
				ns.db[key] = value
				-- The camera follows at once: nothing about the frames has changed.
				ns.Toolbox.Sync()
				SyncToolbox()
			end)
		control:Place(16, y)
		y = y - (spec.type == "number" and SLIDER_ROW or ROW)
		toolbox.controls[#toolbox.controls + 1] = control
		toolbox[key] = control
	end
	local note = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	note:SetPoint("TOPLEFT", panel, "TOPLEFT", 20, y - 6)
	note:SetWidth(PAGE_WIDTH - 24)
	note:SetJustifyH("LEFT")
	-- The last sentence names the game's own setting by the name the game gives it.
	note:SetText(L["On a mount the camera stands further out than your camera on foot by this percent. Mounting and dismounting glide between the two, and each is remembered exactly."] .. " "
		.. L["Zoom by hand while mounted and that becomes the percent. A camera already as far out as the game allows goes no further (the game's setting: %s)."]:format(MAX_FOLLOW_DIST or "Max Camera Distance"))
	toolbox.note = note
end

-- For the test suite, which presses the controls.
Options.pages = { general = general, frames = frames, toolbox = toolbox }

---------------------------------------------------------------------------
-- Registering with the game's Settings window
---------------------------------------------------------------------------
function Options.Sync()
	if general.panel and general.panel:IsShown() then
		SyncGeneral()
	end
	if frames.panel and frames.panel:IsShown() then
		SyncFrames()
	end
	if toolbox.panel and toolbox.panel:IsShown() then
		SyncToolbox()
	end
end

-- A page is filled in the first time it is opened.
local function MakePanel(page, build, sync)
	local panel = CreateFrame("Frame")
	panel:Hide()
	panel:SetScript("OnShow", function(self)
		ns.Try(function()
			if not page.panel then
				page.panel = self
				build(self)
			end
			sync()
		end)
	end)
	return panel
end

function Options.Register()
	local generalPanel = MakePanel(general, BuildGeneral, SyncGeneral)
	local framesPanel = MakePanel(frames, BuildFrames, SyncFrames)
	Options.category = Settings.RegisterCanvasLayoutCategory(generalPanel, "Pug Unit Frames")
	Settings.RegisterAddOnCategory(Options.category)
	Options.framesCategory = Settings.RegisterCanvasLayoutSubcategory(Options.category, framesPanel, L["Frames"])
	local toolboxPanel = MakePanel(toolbox, BuildToolbox, SyncToolbox)
	Options.toolboxCategory = Settings.RegisterCanvasLayoutSubcategory(Options.category, toolboxPanel, L["Toolbox"])
end

function Options.Open()
	Settings.OpenToCategory(Options.category:GetID())
end
