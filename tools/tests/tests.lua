-- Scenarios for Pug Unit Frames, run by tools/tests/run.py against wowmock.lua.
-- Each runs in a fresh Lua state: the stand-in for the client, then the addon, then the scenario.
--
-- The stand-in seals what the client seals. A value that arrives on a widget sealed is opened
-- with Value() to check that the right one arrived; the addon itself never could.
TESTS = {}
local function Test(name, fn)
	TESTS[#TESTS + 1] = { name = name, fn = fn }
end

local M = Mock
local Value, IsSealed = M.Unseal, M.IsSealed

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
local function Equal(expected, actual, what)
	if expected ~= actual then
		error(("%s: expected %s, got %s"):format(what or "value", tostring(expected), tostring(actual)), 2)
	end
end

local function Near(expected, actual, what)
	if type(actual) ~= "number" or math.abs(expected - actual) > 0.001 then
		error(("%s: expected %s, got %s"):format(what or "value", tostring(expected), tostring(actual)), 2)
	end
end

local function True(value, what)
	if not value then
		error((what or "value") .. ": expected something true, got " .. tostring(value), 2)
	end
end

local function False(value, what)
	if value then
		error((what or "value") .. ": expected nothing true, got " .. tostring(value), 2)
	end
end

local function Sealed(value, what)
	if not IsSealed(value) then
		error((what or "value") .. ": expected a sealed value, got " .. tostring(value), 2)
	end
end

local function PlainValue(value, what)
	if IsSealed(value) then
		error((what or "value") .. ": expected a plain value, got a sealed one", 2)
	end
end

local function Printed(fragment)
	for _, line in ipairs(M.printed) do
		if line:find(fragment, 1, true) then
			return true
		end
	end
	return false
end

local function LoadAddon()
	local ns = {}
	for _, path in ipairs(ADDON_LUA_FILES) do
		local chunk = assert(loadstring(ReadFile(path), "@" .. path))
		chunk("PugUnitFrames", ns)
	end
	return ns
end

local function Player(class, extra)
	local fields = {
		name = "Uther", class = class or "PALADIN", level = 60, isPlayer = true, playerControlled = true,
		health = 4000, healthMax = 5000, power = 3000, powerMax = 4000, reaction = 5,
	}
	for key, value in pairs(extra or {}) do
		fields[key] = value
	end
	return M.SetUnit("player", fields)
end

-- The settings the scenarios are written against. What a frame starts out as is a matter of
-- taste and changes with it (0.3.4 took the author's own settings for it): a scenario about how
-- something is drawn should not break when it does. So unless a scenario brings saved settings
-- of its own, it starts from these, which are what the frames started as up to 0.3.3. The
-- scenarios about the starting settings themselves say `PugUnitFramesDB = {}` first.
local BENCH = {
	shadows = true,
	units = {
		player = { scale = 1, healthText = "both", castHeight = 16, powerHeight = 10, x = -290, y = -210 },
		target = { scale = 1, healthText = "both", castHeight = 16, powerHeight = 10, buffs = 9, marks = true, x = 290, y = -210, portraitDragon = "never" },
		targettarget = { x = 484, y = -219 },
		focus = { scale = 1, x = -306, y = -130, portraitDragon = "never" },
		pet = { x = -476, y = -219 },
		party = { scale = 1, castbar = false, castHeight = 10, healthText = "short", level = false, mirror = false, x = -620, y = 160 },
		raid = { enabled = true, combat = true, x = -640, y = 250 },
	},
}

-- Sets a player up, loads the addon and goes through the game's login events.
local function Login(class)
	if not M.units.player then
		Player(class)
	end
	if PugUnitFramesDB == nil then
		PugUnitFramesDB = { schema = 3, profiles = { Default = CopyTable(BENCH) } }
	end
	local ns = LoadAddon()
	M.Fire("ADDON_LOADED", "PugUnitFrames")
	M.Fire("PLAYER_LOGIN")
	M.Fire("PLAYER_ENTERING_WORLD")
	M.UpdateUnitWatch()
	return ns
end

local function Friend(index, extra)
	local classes = { "WARRIOR", "PRIEST", "MAGE", "DRUID" }
	local fields = {
		name = "Friend" .. index, class = classes[(index - 1) % #classes + 1], level = 60, isPlayer = true,
		playerControlled = true, inGroup = true, reaction = 5, health = 2000, healthMax = 2500,
	}
	for key, value in pairs(extra or {}) do
		fields[key] = value
	end
	return fields
end

-- Puts the player in a party with `count` others.
local function Party(count)
	M.raidSize = 0
	M.partySize = count
	for index = 1, 4 do
		M.SetUnit("party" .. index, index <= count and Friend(index) or nil)
	end
	M.RosterChanged()
end

local function Raid(count)
	M.partySize = 0
	M.raidSize = count
	for index = 1, 40 do
		M.SetUnit("raid" .. index, index <= count and Friend(index) or nil)
	end
	M.RosterChanged()
end

-- Puts the player in a raid of `count`, with `own` others in the player's own party of it. The
-- game then shows and hides what it shows and hides by a rule.
local function RaidWithParty(count, own)
	M.raidSize, M.partySize = count, own
	for index = 1, 40 do
		M.SetUnit("raid" .. index, index <= count and Friend(index) or nil)
	end
	for index = 1, 4 do
		M.SetUnit("party" .. index, index <= own and Friend(index) or nil)
	end
	M.RosterChanged()
	M.UpdateUnitWatch()
end

local function Target(fields)
	M.SetUnit("target", fields)
	M.Fire("PLAYER_TARGET_CHANGED")
	M.UpdateUnitWatch()
end

local HOGGER = { name = "Hogger", class = "WARRIOR", level = 11, health = 300, healthMax = 600, reaction = 2, canAttack = true, classification = "elite" }

local function PartyButton(ns, index)
	return ns.Group.Get("party"):GetAttribute("child" .. index)
end

-- The parts of a frame's aura buttons that have an aura on them: the debuffs, then the buffs, as
-- the game has them in its containers. Each is what the addon made for one button: button, edge,
-- icon, cooldown, count. The game works a container through on the next screen update, so one
-- is let pass first.
local AURA_SIDES = { "above", "below", "left", "right", "inside" }
local function ShownIcons(frame)
	M.Advance(0)
	local shown = {}
	for _, kind in ipairs({ "debuffs", "buffs" }) do
		for _, side in ipairs(AURA_SIDES) do
			local there = frame.auras.sides[side]
			if there then
				local partOf = {}
				for _, part in ipairs(there.parts) do
					partOf[part.button] = part
				end
				for _, button in ipairs(M.AuraButtons(there.container, kind)) do
					-- A container that has been put away keeps its buttons as they were, unseen.
					if button:IsVisible() then
						shown[#shown + 1] = partOf[button] or error("the game has an aura on a button the addon gave no parts")
					end
				end
			end
		end
	end
	return shown
end

-- Lets whole seconds pass one at a time, so that a timer set by a timer comes due as well.
local function Pass(seconds)
	for _ = 1, seconds do
		M.Advance(1)
	end
end

---------------------------------------------------------------------------
-- Login and the frames themselves
---------------------------------------------------------------------------
Test("login builds a secure unit button for each single unit", function()
	local ns = Login()
	True(ns.IsBuilt(), "built")
	for _, kind in ipairs({ "player", "target", "targettarget", "focus", "focustarget", "pet" }) do
		local frame = _G["PugUnitFrames_" .. kind]
		True(frame, kind .. " frame")
		True(frame:IsProtected(), kind .. " is protected")
		Equal(kind, frame:GetAttribute("unit"), kind .. " unit")
		Equal("target", frame:GetAttribute("type1"), "a click targets")
		Equal("togglemenu", frame:GetAttribute("*type2"), "a right click opens the menu")
		Equal(SecureUnitButton_OnClick, frame:GetScript("OnClick"), "the secure click handler is still there")
		True(ClickCastFrames[frame], kind .. " is offered to click-casting addons")
	end
	True(PugUnitFrames_player:IsShown(), "the player's frame is up")
	False(PugUnitFrames_target:IsShown(), "no target, no target frame")
	False(PugUnitFrames_pet:IsShown(), "no pet, no pet frame")
	Equal(0, #ns.GetProblems(), "problems")
	Equal(0, #M.blocked, "refused calls")
end)

Test("a frame is placed from the middle of the screen, in screen units whatever its scale", function()
	local ns = Login()
	local cfg = ns.db.units.player
	local anchor = PugUnitFrames_player.anchors[1]
	Equal("CENTER", anchor[1])
	Equal(UIParent, anchor[2])
	Equal(cfg.x, anchor[4])
	Equal(cfg.y, anchor[5])
	cfg.scale = 2
	ns.Refresh()
	anchor = PugUnitFrames_player.anchors[1]
	Near(cfg.x / 2, anchor[4], "x at double scale")
	Near(cfg.y / 2, anchor[5], "y at double scale")
	Near(2, PugUnitFrames_player:GetScale(), "scale")
end)

Test("a frame comes and goes with its unit, and a disabled one stays away", function()
	local ns = Login()
	Target(HOGGER)
	True(PugUnitFrames_target:IsShown(), "target frame with a target")
	Target(nil)
	False(PugUnitFrames_target:IsShown(), "target frame without one")

	ns.db.units.target.enabled = false
	ns.Refresh()
	Target(HOGGER)
	False(PugUnitFrames_target:IsShown(), "a disabled frame stays hidden")
	ns.db.units.target.enabled = true
	ns.Refresh()
	True(PugUnitFrames_target:IsShown(), "enabled again")
end)

---------------------------------------------------------------------------
-- Health, power and the words
---------------------------------------------------------------------------
Test("the player's health reaches the bar sealed, and is never opened on the way", function()
	Login()
	local bar = PugUnitFrames_player.health
	Sealed(bar.value, "health")
	Equal(4000, Value(bar.value), "health")
	-- A player's own maximum health is one of the things the game does not seal.
	PlainValue(bar.high, "maximum health of a player")
	Equal(5000, bar.high, "maximum health")
	Equal(0, bar.low)
end)

Test("health text is written by the game from the sealed numbers, in every style", function()
	local ns = Login()
	local cfg, text = ns.db.units.player, PugUnitFrames_player.texts.health
	local expected = {
		value = "4,000", short = "4,000", percent = "80%", both = "4,000  80%", percentShort = "80%  4,000", max = "4,000 / 5,000",
		percentMax = "80% / 5,000", deficit = "1000",
	}
	for style, written in pairs(expected) do
		cfg.healthText = style
		ns.Refresh()
		Sealed(text.text, style .. " text")
		Equal(written, Value(text.text), style)
	end
	cfg.healthText = "none"
	ns.Refresh()
	False(text:IsShown(), "no health text when switched off")

	cfg.healthText = "deficit"
	M.units.player.health = 5000
	ns.Refresh()
	Equal("", Value(text.text), "nothing is missing at full health")

	-- Long numbers: the exact style keeps every digit, the short one is the game's own short form.
	M.units.player.health, M.units.player.healthMax = 1234567, 2000000
	cfg.healthText = "value"
	ns.Refresh()
	Equal("1,234,567", Value(text.text))
	cfg.healthText = "short"
	ns.Refresh()
	Equal("1234K", Value(text.text))
	-- The share of it that is left, and the whole in its short form.
	cfg.healthText = "percentMax"
	ns.Refresh()
	Equal("62% / 2000K", Value(text.text))
	Sealed(text.text, "percent / maximum")
	-- It follows the health, and the maximum when that changes.
	M.units.player.health = 500000
	M.Fire("UNIT_HEALTH", "player")
	Equal("25% / 2000K", Value(text.text))
	M.units.player.healthMax = 1000000
	M.Fire("UNIT_MAXHEALTH", "player")
	Equal("50% / 1000K", Value(text.text))
	Equal(0, #ns.GetProblems())
end)

Test("the power number has the health number's styles, short and percent both ways round among them", function()
	-- A player's wish: "short and percent" as a text option for the power text too, and "a
	-- reversed option", "percent and short". A day later: "what I actually wanted to request was
	-- a "percent / maximum" text option (for both health and power)".
	local ns = Login()
	local cfg, text = ns.db.units.player, PugUnitFrames_player.texts.power
	local expected = {
		value = "3,000", short = "3,000", percent = "75%", both = "3,000  75%", percentShort = "75%  3,000", max = "3,000 / 4,000",
		percentMax = "75% / 4,000",
	}
	for style, written in pairs(expected) do
		cfg.powerText = style
		ns.Refresh()
		Sealed(text.text, style .. " text")
		Equal(written, Value(text.text), style)
	end
	cfg.powerText = "none"
	ns.Refresh()
	False(text:IsShown(), "no power text when switched off")
	-- A long number in its short form, with the share before it.
	M.units.player.power, M.units.player.powerMax = 1234567, 2000000
	cfg.powerText = "percentShort"
	ns.Refresh()
	Equal("62%  1234K", Value(text.text))
	-- The number follows the power as it changes.
	M.units.player.power = 500000
	M.Fire("UNIT_POWER_UPDATE", "player")
	Equal("25%  500K", Value(text.text))
	-- The share of it and the whole: it follows the power, and the maximum when that changes.
	cfg.powerText = "percentMax"
	ns.Refresh()
	Equal("25% / 2000K", Value(text.text))
	Sealed(text.text, "percent / maximum")
	M.units.player.power = 1500000
	M.Fire("UNIT_POWER_UPDATE", "player")
	Equal("75% / 2000K", Value(text.text))
	M.units.player.powerMax = 3000000
	M.Fire("UNIT_MAXPOWER", "player")
	Equal("50% / 3000K", Value(text.text))
	-- The settings know the styles: both ways round and the share of the maximum on both numbers,
	-- "what is missing" on health alone.
	Equal("none value short percent both percentShort max percentMax deficit", table.concat(ns.Defaults.UnitSpec("player", "healthText").choices, " "))
	Equal("none value short percent both percentShort max percentMax", table.concat(ns.Defaults.UnitSpec("player", "powerText").choices, " "))
	Equal(0, #ns.GetProblems())
end)

Test("the options offer the new styles for both numbers, each after the one it turns round", function()
	local ns = Login()
	Settings.OpenToCategory(ns.Options.framesCategory:GetID())
	local page = ns.Options.pages.frames
	page.sections.text:Click()
	for _, key in ipairs({ "healthText", "powerText" }) do
		local choice = page.controls[key]
		True(choice:IsShown(), key)
		ns.db.units.player[key] = "percent"
		ns.Refresh()
		ns.Options.Sync()
		Equal("Percent (87%)", choice.children[1]:GetText())
		choice.children[1]:Click("LeftButton")
		Equal("both", ns.db.units.player[key])
		Equal("Short and percent", choice.children[1]:GetText(), key)
		choice.children[1]:Click("LeftButton")
		Equal("percentShort", ns.db.units.player[key])
		Equal("Percent and short", choice.children[1]:GetText(), key)
		choice.children[1]:Click("LeftButton")
		Equal("max", ns.db.units.player[key])
		choice.children[1]:Click("RightButton")
		Equal("percentShort", ns.db.units.player[key], "and back with the other button")
	end
	Equal("75%  3,000", Value(PugUnitFrames_player.texts.power.text), "drawn at once")
	Equal("80%  4,000", Value(PugUnitFrames_player.texts.health.text))
	Equal(0, #ns.GetProblems())
end)

Test("the options offer percent / maximum for both numbers, after short / maximum", function()
	local ns = Login()
	Settings.OpenToCategory(ns.Options.framesCategory:GetID())
	local page = ns.Options.pages.frames
	page.sections.text:Click()
	local after = { healthText = "deficit", powerText = "none" }
	for _, key in ipairs({ "healthText", "powerText" }) do
		local choice = page.controls[key]
		ns.db.units.player[key] = "max"
		ns.Refresh()
		ns.Options.Sync()
		Equal("Short / maximum", choice.children[1]:GetText())
		choice.children[1]:Click("LeftButton")
		Equal("percentMax", ns.db.units.player[key])
		Equal("Percent / maximum", choice.children[1]:GetText(), key)
		choice.children[1]:Click("LeftButton")
		Equal(after[key], ns.db.units.player[key], "the last of the two-number styles")
		choice.children[1]:Click("RightButton")
		Equal("percentMax", ns.db.units.player[key], "and back with the other button")
	end
	Equal("75% / 4,000", Value(PugUnitFrames_player.texts.power.text), "drawn at once")
	Equal("80% / 5,000", Value(PugUnitFrames_player.texts.health.text))
	-- In every language the addon speaks the style has a name of its own.
	for code, words in pairs(ns.translations) do
		local named = words["Percent / maximum"]
		True(type(named) == "string" and named ~= "", code)
		True(named ~= words["Short / maximum"] and named ~= words["Percent and short"], code .. ": not another style's name")
	end
	Equal(0, #ns.GetProblems())
end)

Test("the power number is two sizes smaller than the health number, or as large where that is asked for", function()
	-- A player's question: "is there a reason why the power text is in a smaller font than the
	-- health text? I find it a little distracting". The reason is the bar it sits on, much lower
	-- than the health bar. Since 0.3.25 a frame can be told to write the two alike. This is about
	-- what a player sees who changed nothing, so it starts from the settings the frames start with.
	PugUnitFramesDB = {}
	local ns = Login()
	local frame, cfg = PugUnitFrames_player, ns.db.units.player
	local texts = frame.texts
	for _, kind in ipairs(ns.Defaults.KINDS) do
		Equal(false, ns.db.units[kind].powerLarge, kind .. " starts as it always was")
	end
	Equal(11, texts.health.font[2])
	Equal(9, texts.power.font[2], "two sizes smaller")
	Equal(frame.power, texts.power.anchors[1][2], "on its bar")

	cfg.powerLarge = true
	ns.Refresh()
	Equal(11, texts.power.font[2], "the health number's size")
	Equal(11, texts.health.font[2], "which stays what it was")
	Equal(12, texts.name.font[2], "as does the name's")
	Equal(12, cfg.powerHeight, "the height the player's power bar starts with")
	Equal(frame.power, texts.power.anchors[1][2], "still on its bar, which is high enough for it")
	Equal("3,000", Value(texts.power.text))

	-- A bar holds a number smaller than it is high: one 11 high holds the small number alone.
	cfg.powerHeight = 11
	ns.Refresh()
	Equal(texts.level, texts.power.anchors[1][2], "the large one goes beside the level")
	Equal(11, texts.power.font[2])
	cfg.powerLarge = false
	ns.Refresh()
	Equal(frame.power, texts.power.anchors[1][2], "the small one stays on the bar")
	Equal(9, texts.power.font[2])

	-- Both follow the text size of the profile.
	cfg.powerLarge, cfg.powerHeight = true, 16
	ns.db.fontSize = 14
	ns.Refresh()
	Equal(14, texts.health.font[2])
	Equal(14, texts.power.font[2])
	Equal(frame.power, texts.power.anchors[1][2])
	cfg.powerLarge = false
	ns.Refresh()
	Equal(12, texts.power.font[2])
	ns.db.fontSize = 11
	cfg.powerLarge, cfg.powerHeight = true, 12
	ns.Refresh()

	-- Every frame has its own switch.
	Target(HOGGER)
	Equal(9, PugUnitFrames_target.texts.power.font[2], "the target's is its own")
	Equal(11, texts.power.font[2])
	ns.db.units.target.powerLarge = true
	ns.Refresh()
	Equal(11, PugUnitFrames_target.texts.power.font[2])

	-- On a low plate, where the power number goes under the health number, the two are alike too.
	M.SetUnit("targettarget", Friend(9))
	M.UpdateUnitWatch()
	local low, lowCfg = PugUnitFrames_targettarget, ns.db.units.targettarget
	lowCfg.healthText, lowCfg.powerText = "percent", "percent"
	ns.Refresh()
	Equal("TOPRIGHT", low.texts.power.anchors[1][1], "under the health number")
	Equal(11, low.texts.health.font[2])
	Equal(9, low.texts.power.font[2])
	lowCfg.powerLarge = true
	ns.Refresh()
	Equal(11, low.texts.power.font[2])
	Equal("TOPRIGHT", low.texts.power.anchors[1][1], "in the same place")
	Equal(0, #ns.GetProblems())
end)

Test("the options have the switch for the power number's size after its style, on every frame", function()
	local ns = Login()
	Settings.OpenToCategory(ns.Options.framesCategory:GetID())
	local page = ns.Options.pages.frames
	for _, kind in ipairs(ns.Defaults.KINDS) do
		page.tabs[kind]:Click()
		page.sections.text:Click()
		local box = page.controls.powerLarge
		True(box:IsShown(), kind .. " has the switch")
		Equal("Power text as large as health text", box.Text:GetText())
		False(box:GetChecked(), kind .. " starts with it off")
	end
	local order = table.concat(ns.Defaults.UNIT_ORDER, " ")
	True(order:find(" powerText powerLarge ", 1, true) ~= nil, "right after the power number's style")
	page.tabs.player:Click()
	page.sections.text:Click()
	local box, power = page.controls.powerLarge, PugUnitFrames_player.texts.power
	box:SetChecked(true)
	box:Click()
	True(ns.db.units.player.powerLarge)
	False(ns.db.units.target.powerLarge, "this frame's alone")
	Equal(11, power.font[2], "drawn at once")
	box:SetChecked(false)
	box:Click()
	False(ns.db.units.player.powerLarge)
	Equal(9, power.font[2])
	page.sections.bars:Click()
	False(box:IsShown(), "it belongs to the texts")
	-- In every language the addon speaks.
	for code, words in pairs(ns.translations) do
		local named = words["Power text as large as health text"]
		True(type(named) == "string" and named ~= "" and named ~= words["Power text"], code)
	end
	Equal(0, #ns.GetProblems())
end)

Test("settings from before the power number had a size of its own come in with the small one", function()
	PugUnitFramesDB = { schema = 3, profiles = { Default = { units = { player = { powerText = "both", powerHeight = 14 }, target = { powerLarge = "yes" } } } } }
	local ns = Login()
	Equal("both", ns.db.units.player.powerText, "what was saved is kept")
	Equal(14, ns.db.units.player.powerHeight)
	for _, kind in ipairs(ns.Defaults.KINDS) do
		Equal(false, ns.db.units[kind].powerLarge, kind)
	end
	Equal(9, PugUnitFrames_player.texts.power.font[2])
	-- A set of settings passed on by another player carries the switch along.
	ns.db.units.player.powerLarge = true
	local carried = ns.Profiles.Import(ns.Profiles.Export(ns.db))
	True(carried.units.player.powerLarge)
	False(carried.units.target.powerLarge)
	-- And a style this version does not know is put back to how the frame starts.
	local packed = C_EncodingUtil.EncodeBase64(C_EncodingUtil.CompressString(C_EncodingUtil.SerializeCBOR({
		units = { player = { healthText = "maxPercent", powerText = "percentMax" } },
	})))
	local odd = ns.Profiles.Import("PUGUF2:" .. packed)
	Equal("value", odd.units.player.healthText)
	Equal("percentMax", odd.units.player.powerText)
	Equal(0, #ns.GetProblems())
end)

Test("a health change redraws the bar and the text", function()
	Login()
	M.units.player.health = 1000
	M.Fire("UNIT_HEALTH", "player")
	Equal(1000, Value(PugUnitFrames_player.health.value), "bar")
	Equal("1,000  20%", Value(PugUnitFrames_player.texts.health.text), "text")
	Equal(Enum.StatusBarInterpolation.ExponentialEaseOut, PugUnitFrames_player.health.interpolation, "a change of the same unit glides")
end)

Test("a creature's name and maximum health are sealed and still shown", function()
	Login()
	Target(HOGGER)
	local frame = PugUnitFrames_target
	Sealed(frame.texts.name.text, "a creature's name")
	Equal("Hogger", Value(frame.texts.name.text))
	Sealed(frame.health.high, "a creature's maximum health")
	Equal(600, Value(frame.health.high))
	Equal(300, Value(frame.health.value))
	Equal("11+", frame.texts.level.text, "level of an elite")
	Equal(Enum.StatusBarInterpolation.Immediate, frame.health.interpolation, "a new target's bar jumps, it does not glide")
end)

Test("a creature is coloured by how it stands to the player, a player by class", function()
	local ns = Login()
	local tone = ns.Style.theme.tone
	Target(HOGGER)
	local hostile = ns.Style.REACTION.hostile
	Near(hostile[1] * tone, PugUnitFrames_target.health.barColor[1], "hostile red")

	Target({ name = "Jaina", class = "MAGE", isPlayer = true, playerControlled = true, reaction = 5, health = 10, healthMax = 10 })
	local mage = M.CLASS_COLORS.MAGE
	Near(mage[1] * tone, PugUnitFrames_target.health.barColor[1], "mage red part")
	Near(mage[3] * tone, PugUnitFrames_target.health.barColor[3], "mage blue part")

	Target({ name = "Wolf", tapped = true, reaction = 2, canAttack = true })
	Near(ns.Style.REACTION.tapped[1] * tone, PugUnitFrames_target.health.barColor[1], "someone else's kill is grey")
end)

Test("a class the game seals still colours the bar, untouched", function()
	Login()
	-- Contrived: a "player" the game does not treat as player-controlled, so its class is sealed.
	Target({ name = "Echo", class = "DRUID", isPlayer = true, playerControlled = false, inGroup = false, reaction = 4 })
	local color = PugUnitFrames_target.health.barColor
	Sealed(color[1], "a sealed class gives sealed colour numbers")
	Near(M.CLASS_COLORS.DRUID[1], Value(color[1]), "they are handed on as they came, not toned")
end)

Test("colouring by health goes through a curve inside the game", function()
	local ns = Login()
	ns.db.units.player.color = "health"
	ns.Refresh()
	local color = PugUnitFrames_player.health.barColor
	Sealed(color[1], "red part")
	Sealed(color[2], "green part")
	-- 80% lies between the amber point at 55% and the green one at 100%.
	True(Value(color[1]) < 0.88 and Value(color[1]) > 0.36, "between amber and green")
	M.units.player.health = 100
	M.Fire("UNIT_HEALTH", "player")
	True(Value(PugUnitFrames_player.health.barColor[1]) > 0.8, "nearly empty is red")
end)

Test("power reaches its bar sealed, coloured by its kind", function()
	local ns = Login()
	local bar = PugUnitFrames_player.power
	Sealed(bar.value, "mana")
	Equal(3000, Value(bar.value))
	Equal(4000, Value(bar.high))
	local r, g, b = ns.Style.PowerColor("MANA")
	Near(b, bar.barColor[3], "mana is blue")
	Equal("3,000", Value(PugUnitFrames_player.texts.power.text), "power text")

	M.units.player.powerType, M.units.player.powerToken, M.units.player.power, M.units.player.powerMax = 1, "RAGE", 40, 100
	M.Fire("UNIT_DISPLAYPOWER", "player")
	local rr = ns.Style.PowerColor("RAGE")
	Near(rr, bar.barColor[1], "rage is red")
	Equal(40, Value(bar.value))
end)

Test("a frame with no power bar has none, and gets one when asked", function()
	local ns = Login()
	ns.db.units.player.powerHeight = 0
	ns.Refresh()
	False(PugUnitFrames_player.power:IsShown(), "power bar")
	False(PugUnitFrames_player.active.Power, "power element")
	ns.db.units.player.powerHeight = 8
	ns.Refresh()
	True(PugUnitFrames_player.power:IsShown(), "power bar back")
end)

Test("dead, ghost and offline are said in words, with an empty bar", function()
	local ns = Login()
	Party(2)
	local button = PartyButton(ns, 1)
	M.units.party1.dead = true
	M.Fire("UNIT_HEALTH", "party1")
	Equal(ns.L["Dead"], button.texts.health.text)
	Equal(0, button.health.value, "a dead member's bar is empty")
	Equal(1, button.health.high)

	M.units.party1.dead, M.units.party1.ghost = false, true
	M.Fire("UNIT_HEALTH", "party1")
	Equal(ns.L["Ghost"], button.texts.health.text)

	M.units.party1.ghost, M.units.party1.connected = false, false
	M.Fire("UNIT_CONNECTION", "party1")
	Equal(ns.L["Offline"], button.texts.health.text)
	Equal(0, button.power.value, "an offline member's power bar is empty")

	M.units.party1.connected = true
	M.Fire("UNIT_CONNECTION", "party1")
	Equal("2,000", Value(button.texts.health.text), "back to the number")
end)

Test("healing on its way is drawn past the end of the health bar", function()
	Login()
	local heal = PugUnitFrames_player.health.heal
	Equal(0, heal.value, "nothing coming")
	M.units.player.incomingHeals = 700
	M.Fire("UNIT_HEAL_PREDICTION", "player")
	Sealed(heal.value, "the heal's size")
	Equal(700, Value(heal.value))
	Equal(5000, heal.high, "on the health bar's scale")
end)

---------------------------------------------------------------------------
-- Threat, range, marks
---------------------------------------------------------------------------
Test("threat fills the outlines up to its level, sealed or not", function()
	Login()
	local bars = PugUnitFrames_player.threat.bars
	for level, bar in ipairs(bars) do
		Equal(level - 1, bar.low, "outline " .. level .. " starts at")
		Equal(level, bar.high, "outline " .. level .. " is full at")
		Equal(0, bar.value, "no threat")
	end
	M.units.player.threat = 2
	M.Fire("UNIT_THREAT_SITUATION_UPDATE", "player")
	for _, bar in ipairs(bars) do
		Equal(2, bar.value)
	end
	M.sealThreat = true
	M.units.player.threat = 3
	M.Fire("UNIT_THREAT_SITUATION_UPDATE", "player")
	for _, bar in ipairs(bars) do
		Sealed(bar.value, "a sealed threat level")
		Equal(3, Value(bar.value))
	end
end)

Test("a party member out of range fades, from two sealed answers", function()
	local ns = Login()
	Party(2)
	local button = PartyButton(ns, 1)
	Sealed(button.body.alpha, "the alpha comes out of sealed booleans")
	Equal(1, Value(button.body.alpha), "in range")
	M.units.party1.inRange = false
	-- The event's own payload is sealed too, and is not looked at.
	M.Fire("UNIT_IN_RANGE_UPDATE", "party1", M.Seal(false))
	Near(ns.db.farAlpha, Value(button.body.alpha), "out of range")
	Near(ns.db.farAlpha, Value(button.body.shadow.holder.alpha), "and the plate's shadow fades with it")
	M.units.party1.rangeChecked = false
	M.Fire("UNIT_IN_RANGE_UPDATE", "party1", M.Seal(false))
	Equal(1, Value(button.body.alpha), "a range that could not be checked counts as near")
	Equal(nil, PugUnitFrames_player.body.alpha, "the player's own frame does not fade")
end)

Test("a raid mark is one cell of the game's sheet, chosen by a sealed number", function()
	Login()
	local mark = PugUnitFrames_player.marks.raid
	False(mark:IsShown(), "no mark")
	M.units.player.raidMark = 8
	M.Fire("RAID_TARGET_UPDATE")
	True(mark:IsShown(), "skull")
	Sealed(mark.cell, "which mark")
	Equal(8, Value(mark.cell))
	M.units.player.raidMark = nil
	M.Fire("RAID_TARGET_UPDATE")
	False(mark:IsShown(), "mark taken off")
end)

Test("the raid mark closes the name's line on a plate with two lines, and rides the edge of the others", function()
	local ns = Login()
	local mark = PugUnitFrames_player.marks.raid
	Equal("RIGHT", mark.anchors[1][1], "inside, clear of icons above the plate")
	Equal(PugUnitFrames_player.health, mark.anchors[1][2])
	Equal(PugUnitFrames_player.texts.name.anchors[1][5], mark.anchors[1][5], "on the name's line")
	Target(HOGGER)
	M.SetUnit("targettarget", Friend(9))
	M.UpdateUnitWatch()
	Equal("CENTER", PugUnitFrames_targettarget.marks.raid.anchors[1][1], "one line of text: on the edge, clear of the name")
	Equal("TOP", PugUnitFrames_targettarget.marks.raid.anchors[1][3])
	Raid(3)
	local button = ns.Group.Get("raid"):GetAttribute("child1")
	Equal("CENTER", button.marks.raid.anchors[1][1], "a narrow frame: on the edge too")
end)

Test("leader, combat and resting marks follow the game", function()
	local ns = Login()
	ns.db.units.player.leader = true
	ns.Refresh()
	local marks = PugUnitFrames_player.marks
	Equal(0, marks.leader.alpha, "not the leader")
	M.units.player.leader = true
	M.Fire("PARTY_LEADER_CHANGED")
	Equal(1, marks.leader.alpha, "leader")

	False(marks.state:IsShown(), "neither resting nor fighting")
	M.resting = true
	M.Fire("PLAYER_UPDATE_RESTING")
	True(marks.state:IsShown(), "resting")
	Equal(ns.ART .. "Mark-Rest", marks.state.texture)
	M.units.player.combat = true
	M.Fire("UNIT_FLAGS", "player")
	Equal(ns.ART .. "Mark-Combat", marks.state.texture, "combat outranks resting")
end)

Test("resting is shown by the moon, or for those who choose it by the game's own rising Zs", function()
	local ns = Login()
	local frame, cfg = PugUnitFrames_player, ns.db.units.player
	local marks = frame.marks
	Equal("moon", cfg.restIcon, "the moon, as it always was")
	M.resting = true
	M.Fire("PLAYER_UPDATE_RESTING")
	Equal(ns.ART .. "Mark-Rest", marks.state.texture)
	True(marks.state:IsShown())
	Equal(nil, marks.rest, "nothing of the game's picture is made for someone who has not asked for it")

	cfg.restIcon = "zzz"
	ns.Refresh()
	local rest, loop = marks.rest, marks.restLoop
	Equal("UI-HUD-UnitFrame-Player-Rest-Flipbook", rest.zs.atlas, "the game's own sheet of pictures")
	Equal(rest, rest.zs.anchors[1][2], "on a frame of its own, which it fills")
	True(rest:IsShown(), "shown, as the player is resting")
	False(marks.state:IsShown(), "in the moon's place, not beside it")
	True(loop:IsPlaying(), "and played: without that the picture is the whole sheet at once")
	Equal("REPEAT", loop.looping, "over and over")
	Equal(1, #loop.animations)
	local flip = loop.animations[1]
	Equal("FlipBook", flip.kind)
	Equal(6, flip.columns, "six pictures across")
	Equal(7, flip.rows, "seven down")
	Equal(42, flip.frames, "all of them")
	Near(1.5, flip.seconds, "in the game's own time")
	Equal(0, flip.frameWidth, "each picture its share of the sheet")
	Equal(0, flip.frameHeight)
	True(rest.width > marks.state.width, "drawn larger than the moon: most of it is the air the Zs rise through")
	Equal(rest.width, rest.height)
	-- The picture holds the whole climb, from a small z at its lower left: it is set up and to
	-- the right of the moon's place, so that the first z is where the moon would be.
	Equal(marks.state, rest.anchors[1][2], "placed by the moon")
	Near(rest.width * 0.25, rest.anchors[1][5], "higher")
	Near(rest.width * 0.29, rest.anchors[1][4], "and to the right, over the plate")

	-- With no portrait at the left end the marks ride the right end of the edge: there the
	-- picture is not set aside, or it would stand out past the plate.
	cfg.portrait = "none"
	ns.Refresh()
	Equal("TOPRIGHT", marks.state.anchors[1][3], "the marks at the right end")
	Near(0, rest.anchors[1][4], "the Zs straight above their place")
	Near(rest.width * 0.25, rest.anchors[1][5])
	cfg.portrait = "left"
	ns.Refresh()
	Equal("TOPLEFT", marks.state.anchors[1][3])
	True(rest:IsShown() and loop:IsPlaying(), "still there after the frame was laid out again")

	-- A fight outranks it, as it does the moon.
	M.units.player.combat = true
	M.Fire("UNIT_FLAGS", "player")
	Equal(ns.ART .. "Mark-Combat", marks.state.texture)
	True(marks.state:IsShown())
	False(rest:IsShown(), "no Zs in a fight")
	False(loop:IsPlaying())
	M.units.player.combat = false
	M.Fire("UNIT_FLAGS", "player")
	True(rest:IsShown(), "back when it is over")
	True(loop:IsPlaying())
	False(marks.state:IsShown())

	-- Out of the inn.
	M.resting = false
	M.Fire("PLAYER_UPDATE_RESTING")
	False(rest:IsShown())
	False(loop:IsPlaying(), "never shown without playing, never playing unseen")
	M.resting = true
	M.Fire("PLAYER_UPDATE_RESTING")
	True(rest:IsShown() and loop:IsPlaying())

	-- The moon again.
	cfg.restIcon = "moon"
	ns.Refresh()
	False(rest:IsShown(), "the Zs are put away")
	False(loop:IsPlaying())
	True(marks.state:IsShown())
	Equal(ns.ART .. "Mark-Rest", marks.state.texture)

	-- With the combat and resting mark switched off there is neither: the Zs go as they stand
	-- there, and do not come back while it is off.
	cfg.restIcon = "zzz"
	ns.Refresh()
	True(rest:IsShown() and loop:IsPlaying(), "the Zs again")
	cfg.combat = false
	ns.Refresh()
	False(marks.state:IsShown())
	False(rest:IsShown(), "no resting mark of either kind")
	False(loop:IsPlaying())
	M.Fire("PLAYER_UPDATE_RESTING")
	False(rest:IsShown())

	-- However the Zs go out of sight and come back, they are playing when they are seen: an
	-- animation stops with its frame going out of sight.
	cfg.combat = true
	ns.Refresh()
	True(rest:IsVisible() and loop:IsPlaying())
	M.Secure(function() frame:Hide() end)
	False(rest:IsVisible(), "the whole frame put away")
	False(loop:IsPlaying())
	M.Secure(function() frame:Show() end)
	True(rest:IsVisible(), "and back")
	True(loop:IsPlaying(), "playing again")
	Equal(0, #ns.GetProblems())
end)

Test("the resting icon is a choice on the player's frame only, and a saved one that is neither is the moon", function()
	PugUnitFramesDB = { schema = 3, profiles = { Default = { units = { player = { restIcon = "stars" }, target = { restIcon = "zzz" } } } } }
	local ns = Login()
	Equal("moon", ns.db.units.player.restIcon)
	Equal(nil, ns.db.units.target.restIcon, "no other frame has it")
	Settings.OpenToCategory(ns.Options.framesCategory:GetID())
	local page = ns.Options.pages.frames
	page.sections.marks:Click()
	local choice = page.controls.restIcon
	True(choice:IsShown(), "on the player's frame")
	Equal("Moon", choice.children[1]:GetText())
	M.resting = true
	M.Fire("PLAYER_UPDATE_RESTING")
	choice.children[1]:Click("LeftButton")
	Equal("zzz", ns.db.units.player.restIcon)
	Equal("The game's Zzz", choice.children[1]:GetText())
	True(PugUnitFrames_player.marks.rest:IsShown(), "and it is there at once")
	choice.children[1]:Click("LeftButton")
	Equal("moon", ns.db.units.player.restIcon, "round the end")
	page.tabs.target:Click()
	False(choice:IsShown(), "nobody else rests")
	page.tabs.pet:Click()
	False(choice:IsShown())
	Equal(0, #ns.GetProblems())
end)

Test("the in-combat mark has a switch of its own, apart from the other marks", function()
	local ns = Login() -- the bench has it on for the raid, as it was up to 0.3.5
	Raid(3)
	local marks = ns.Group.Get("raid"):GetAttribute("child1").marks
	M.units.raid1.combat = true
	M.Fire("UNIT_FLAGS", "raid1")
	True(marks.state:IsShown(), "a raid member in a fight is marked")
	Equal(ns.ART .. "Mark-Combat", marks.state.texture)

	ns.db.units.raid.combat = false
	ns.Refresh()
	False(marks.state:IsShown(), "switched off: no mark")
	M.Fire("UNIT_FLAGS", "raid1")
	M.Fire("PLAYER_REGEN_DISABLED")
	False(marks.state:IsShown(), "whatever the fight does")
	True(marks.has.raid, "the raid mark and the ready check are still there")
	True(marks.has.center)
	True(marks.holder:IsShown())

	-- It without the other marks.
	ns.db.units.raid.marks, ns.db.units.raid.combat = false, true
	ns.Refresh()
	True(marks.state:IsShown(), "the in-combat mark alone")
	False(marks.has.raid)
	False(marks.raid:IsShown())

	-- The player's frame: the same switch is the resting mark's too.
	local own = PugUnitFrames_player.marks
	M.resting = true
	M.Fire("PLAYER_UPDATE_RESTING")
	True(own.state:IsShown(), "resting")
	ns.db.units.player.combat = false
	ns.Refresh()
	False(own.state:IsShown())
	Equal(0, #ns.GetProblems())
end)

Test("the in-combat mark starts switched off on the raid frames and on the target, and on wherever else the other marks start on", function()
	PugUnitFramesDB = {}
	local ns = Login()
	local units = ns.db.units
	True(units.player.combat)
	True(units.party.combat)
	True(units.focus.combat)
	True(units.targettarget.combat)
	False(units.raid.combat, "the whole raid fights at once: a mark on each member says little")
	False(units.target.combat, "nor on the target, which has its raid mark from the start since 0.3.22")
	True(units.target.marks)
	False(units.pet.combat)
	Equal(0, #ns.GetProblems())
end)

Test("settings saved before the in-combat mark had its own switch keep the mark where it was", function()
	PugUnitFramesDB = { schema = 3, profiles = { Default = { units = {
		player = { marks = false }, target = { marks = true }, party = { marks = true }, raid = { marks = true, enabled = true },
	} } } }
	local ns = Login()
	local units = ns.db.units
	False(units.player.combat, "marks were off there: no in-combat mark arrives with the update")
	True(units.raid.combat, "they were on for the raid: the mark stays until it is switched off")
	True(units.party.combat)
	True(units.target.combat, "also on a frame where this version starts it switched off")

	-- Pasted settings from an older version are brought along the same way.
	local old = CopyTable(ns.db)
	for _, cfg in pairs(old.units) do
		cfg.combat = nil
	end
	old.units.focus.marks = false
	local settings = ns.Profiles.Import(ns.Profiles.Export(old))
	True(settings ~= nil, "the text is read")
	False(settings.units.focus.combat, "off with the marks it was part of")
	True(settings.units.raid.combat)
	-- And once a frame has the setting, it is its own: marks switched off later leave it alone.
	units.party.marks = false
	local again = ns.Profiles.Import(ns.Profiles.Export(ns.db))
	True(again.units.party.combat)
	False(again.units.party.marks)
	Equal(0, #ns.GetProblems())
end)

Test("a tank's and a healer's bar can each have the colour of their part, the others keeping theirs", function()
	local ns = Login()
	Party(3) -- a warrior, a priest and a mage
	M.units.party1.role, M.units.party2.role, M.units.party3.role = "TANK", "HEALER", "DAMAGER"
	M.RosterChanged()
	local function Bar(index)
		return PartyButton(ns, index).health
	end
	local function Is(bar, color, what)
		local r, g, b = ns.Style.Toned(color)
		Near(r, Value(bar.barColor[1]), what)
		Near(g, Value(bar.barColor[2]), what)
		Near(b, Value(bar.barColor[3]), what)
		Near(b, Value(bar.trough.vertex[3]), what .. ", and the empty part behind it")
	end
	local tank, healer = ns.Style.ROLE.TANK, ns.Style.ROLE.HEALER
	False(ns.db.units.party.roleColor, "switched off as it starts, also in settings saved before it")
	local warrior = { Value(Bar(1).barColor[1]), Value(Bar(1).barColor[2]), Value(Bar(1).barColor[3]) }
	local mage = { Value(Bar(3).barColor[1]), Value(Bar(3).barColor[2]), Value(Bar(3).barColor[3]) }
	True(math.abs(warrior[3] - tank[3] * ns.Style.theme.tone) > 0.1, "the tank is in the warrior's colour")

	ns.db.units.party.roleColor = true
	ns.Refresh()
	Is(Bar(1), tank, "the tank's bar is blue")
	Is(Bar(2), healer, "the healer's green")
	Near(mage[1], Value(Bar(3).barColor[1]), "and someone who deals damage keeps the class's colour")
	Near(mage[2], Value(Bar(3).barColor[2]))
	True(tank[3] > tank[1] and healer[2] > healer[1] and healer[2] > healer[3], "a blue and a green")

	-- The parts are handed out anew: the bars follow at once.
	M.units.party3.role, M.units.party1.role = "HEALER", "NONE"
	M.Fire("PLAYER_ROLES_ASSIGNED")
	Is(Bar(3), healer, "a healer now")
	Near(warrior[1], Value(Bar(1).barColor[1]), "and no part any more: the class's colour again")

	-- It is the bar's colour whatever else colours the bars, and the dead are grey as ever.
	ns.db.units.party.color = "plain"
	ns.Refresh()
	Is(Bar(2), healer, "over a plain bar too")
	M.units.party2.dead = true
	M.Fire("UNIT_HEALTH", "party2")
	Near(ns.Style.REACTION.gone[1] * ns.Style.theme.tone, Bar(2).trough.vertex[1], "dead: grey")
	M.units.party2.dead = false

	-- The raid frames have the same switch.
	ns.db.units.raid.roleColor = true
	ns.Refresh()
	Raid(3)
	M.units.raid2.role = "TANK"
	M.RosterChanged()
	local raidBar = ns.Group.Get("raid"):GetAttribute("child2").health
	Is(raidBar, tank, "a tank on a raid frame")
	Equal(nil, ns.db.units.player.roleColor, "a frame for one unit has no such setting")
	Equal(nil, ns.db.units.target.roleColor)
	Equal(0, #ns.GetProblems())
end)

Test("included among the party frames, the player stands first or last", function()
	local ns = Login()
	local cfg = ns.db.units.party
	Equal("first", cfg.ownPlace, "first as it starts, also in settings saved before it")
	local function Order()
		local list = {}
		for index = 1, 5 do
			local button = PartyButton(ns, index)
			local unit = button and button:IsShown() and button:GetAttribute("unit")
			if unit then
				list[#list + 1] = unit
			end
		end
		return table.concat(list, " ")
	end
	cfg.showPlayer = true
	ns.Refresh()
	Party(3)
	Equal("player party1 party2 party3", Order(), "first, as the game lists a party")
	cfg.ownPlace = "last"
	ns.Refresh()
	Equal("party3 party2 party1 player", Order(), "last: the game's list read backwards")
	Equal("DESC", PugUnitFrames_party:GetAttribute("sortDir"))

	-- With the party in order of the parts played, tanks still come first.
	M.units.player.role, M.units.party1.role, M.units.party2.role, M.units.party3.role = "HEALER", "DAMAGER", "TANK", "HEALER"
	cfg.byRole = true
	ns.Refresh()
	Equal("party2 party3 player party1", Order(), "the tank, then the healers with the player last of them, then the rest")
	cfg.ownPlace = "first"
	ns.Refresh()
	Equal("party2 player party3 party1", Order(), "and first of them")
	Equal("ASC", PugUnitFrames_party:GetAttribute("sortDir"))

	-- Not included: there is no place to choose, and the others stand as ever.
	cfg.showPlayer, cfg.byRole, cfg.ownPlace = false, false, "last"
	ns.Refresh()
	Equal("party1 party2 party3", Order())
	Equal("ASC", PugUnitFrames_party:GetAttribute("sortDir"))
	Equal(nil, ns.db.units.raid.ownPlace, "the raid is listed by its groups: no such setting there")
	Equal(0, #M.blocked)
	Equal(0, #ns.GetProblems())
end)

Test("the game's rows of buff and debuff icons step aside only where the player asks", function()
	local ns = Login()
	False(ns.db.hide.buffs, "they stay as it starts, also in settings saved before the switch")
	True(BuffFrame:IsShown())
	True(DebuffFrame:IsShown())
	False(ns.Blizzard.IsAway("buffs"))
	False(ns.Blizzard.NeedsReload())

	ns.db.hide.buffs = true
	ns.Refresh()
	False(BuffFrame:IsShown(), "switched on: away")
	False(DebuffFrame:IsShown())
	True(BuffFrame.parent ~= UIParent, "off the screen's tree")
	Equal(nil, next(BuffFrame.events), "and its events gone, so nothing brings it back")
	True(ns.Blizzard.IsAway("buffs"))
	False(ns.Blizzard.NeedsReload())
	Equal(0, #M.blocked)

	-- Switched off again: like every frame of the game's, only a reload brings it back.
	ns.db.hide.buffs = false
	ns.Refresh()
	True(ns.Blizzard.NeedsReload())
	Equal(0, #ns.GetProblems())
end)

Test("the game's buff icons stay where our player frame is switched off, unless all are to go", function()
	PugUnitFramesDB = { profiles = { Default = { hide = { buffs = true }, units = { player = { enabled = false } } } } }
	local ns = Login()
	True(ns.db.hide.buffs)
	True(BuffFrame:IsShown(), "no player frame of ours: nowhere else for the player's buffs to be seen")
	False(ns.Blizzard.IsAway("buffs"))
	ns.db.hideAll = true
	ns.Refresh()
	False(BuffFrame:IsShown(), "unless the game's frames are all to go, ours or no ours")
	Equal(0, #ns.GetProblems())
end)

Test("in a raid the party frames step aside for the raid frames, and come back with the party", function()
	local ns = Login() -- the bench has the raid frames on
	True(ns.db.units.raid.hideParty, "a setting of the raid frames, on as it starts, also in settings saved before it")
	local party, raid = PugUnitFrames_party, PugUnitFrames_raid
	Party(2)
	M.UpdateUnitWatch()
	True(party:IsShown(), "a party of three: the party frames")
	True(PartyButton(ns, 2):IsVisible())
	RaidWithParty(10, 2)
	False(party:IsShown(), "in a raid they step aside")
	False(PartyButton(ns, 1):IsVisible())
	True(raid:GetAttribute("child10"):IsVisible(), "the raid frames have everyone, the player's own party among them")
	Party(2)
	M.UpdateUnitWatch()
	True(party:IsShown(), "the raid is over: back")
	Equal("party1", PartyButton(ns, 1):GetAttribute("unit"))
	True(PartyButton(ns, 1):IsVisible())
	Equal(0, #M.blocked)
	Equal(0, #ns.GetProblems())
end)

Test("the party frames stay in a raid where that is wanted, and where the raid frames are off", function()
	local ns = Login()
	local party = PugUnitFrames_party
	ns.db.units.raid.hideParty = false
	ns.Refresh()
	Equal(nil, M.driven[party], "switched off: no rule on the party frames")
	RaidWithParty(10, 2)
	True(party:IsShown(), "both stand in a raid")
	Equal("party1", PartyButton(ns, 1):GetAttribute("unit"), "the game lists the player's own party of the raid")
	True(PartyButton(ns, 2):IsVisible())

	ns.db.units.raid.hideParty = true
	ns.Refresh()
	False(party:IsShown(), "switched on while in a raid: away at once")

	-- Without raid frames of ours the party frames are all this addon shows of the group.
	ns.db.units.raid.enabled = false
	ns.Refresh()
	True(party:IsShown(), "so they stay")
	True(PartyButton(ns, 1):IsVisible())
	False(PugUnitFrames_raid:IsShown())
	Equal(nil, M.driven[party], "and the rule is taken off them")
	Equal(nil, party:GetAttribute("statehidden"))

	-- Party frames that are switched off are not brought back by any of it.
	ns.db.units.raid.enabled, ns.db.units.party.enabled = true, false
	ns.Refresh()
	False(party:IsShown())
	Equal(nil, M.driven[party])
	Party(2)
	M.UpdateUnitWatch()
	False(party:IsShown(), "out of the raid too")
	Equal(0, #M.blocked)
	Equal(0, #ns.GetProblems())
end)

Test("the party frames step aside when a raid forms in the middle of a fight", function()
	local ns = Login()
	Party(2)
	M.UpdateUnitWatch()
	M.SetCombat(true)
	RaidWithParty(10, 2)
	False(PugUnitFrames_party:IsShown(), "the game hides them itself, fight or no fight")
	True(PugUnitFrames_raid:GetAttribute("child10"):IsVisible())
	Party(2)
	M.UpdateUnitWatch()
	True(PugUnitFrames_party:IsShown(), "and brings them back")
	True(PartyButton(ns, 2):IsVisible())
	Equal(0, #M.blocked, "nothing of this addon's touched a protected frame")
	M.SetCombat(false)
	Equal(0, #ns.GetProblems())
end)

Test("a ready check shows each answer, and a resurrection on its way shows too", function()
	local ns = Login()
	Party(2)
	local center = PartyButton(ns, 1).marks.center
	False(center:IsShown())
	M.readyCheck.party1 = "waiting"
	M.Fire("READY_CHECK")
	Equal(ns.ART .. "Mark-Waiting", center.texture)
	M.readyCheck.party1 = "ready"
	M.Fire("READY_CHECK_CONFIRM")
	Equal(ns.ART .. "Mark-Ready", center.texture)
	M.Fire("READY_CHECK_FINISHED")
	True(center:IsShown(), "the answer lingers")
	M.readyCheck.party1 = nil
	M.Advance(7)
	False(center:IsShown(), "and goes once the game has forgotten it")

	M.units.party1.resurrecting = true
	M.Fire("INCOMING_RESURRECT_CHANGED", "party1")
	Equal(ns.ART .. "Mark-Resurrect", center.texture)
end)

---------------------------------------------------------------------------
-- Casting
---------------------------------------------------------------------------
local function Cast(token, fields)
	M.units[token].cast = fields
	M.Fire(fields and (fields.channel and "UNIT_SPELLCAST_CHANNEL_START" or "UNIT_SPELLCAST_START") or "UNIT_SPELLCAST_STOP", token)
end

Test("another unit's cast is sealed and still drawn: timer, name, icon, shield", function()
	Login()
	Target(HOGGER)
	local cast = PugUnitFrames_target.cast
	False(cast:IsShown(), "no cast")
	Cast("target", { name = "Fireball", icon = 135812, start = M.now, length = 2.5, id = 7 })
	True(cast:IsShown(), "cast bar")
	Sealed(cast.text.text, "the spell's name")
	Equal("Fireball", Value(cast.text.text))
	Equal(135812, Value(cast.icon.texture), "icon")
	Equal(2.5, M.SpanOf(cast.bar.timer.duration).length, "the timer the game runs")
	Equal(Enum.StatusBarTimerDirection.ElapsedTime, cast.bar.timer.direction, "a cast fills")
	Sealed(cast.shield.alpha, "whether it can be interrupted")
	Equal(0, Value(cast.shield.alpha), "it can")
	Equal(7, cast.id, "the cast's id is never sealed")

	Cast("target", { name = "Shadow Bolt", icon = 1, start = M.now, length = 3, id = 8, shielded = true })
	Equal(1, Value(cast.shield.alpha), "this one cannot")
	Cast("target", nil)
	False(cast:IsShown(), "cast over")
end)

Test("the target's cast bar is green while the cast can be interrupted and red while it cannot", function()
	local ns = Login()
	Target(HOGGER)
	local cast = PugUnitFrames_target.cast
	local gold, green, red = ns.Style.CAST, ns.Style.CAST_OPEN, ns.Style.CAST_SHUT
	local function Is(color, what)
		local r, g, b = ns.Style.Toned(color)
		Near(r, Value(cast.bar.barColor[1]), what)
		Near(g, Value(cast.bar.barColor[2]), what)
		Near(b, Value(cast.bar.barColor[3]), what)
		local behindR, behindG, behindB = ns.Style.Veiled(r, g, b)
		Near(behindR, Value(cast.trough.vertex[1]), what .. ", behind the fill too")
		Near(behindG, Value(cast.trough.vertex[2]), what .. ", behind the fill too")
		Near(behindB, Value(cast.trough.vertex[3]), what .. ", behind the fill too")
	end
	True(ns.db.units.target.castLocked, "a profile saved before this setting gains it as it starts: on for the target")

	Cast("target", { name = "Fireball", icon = 135812, start = M.now, length = 2.5, id = 7 })
	Sealed(cast.bar.barColor[1], "which of the two colors it is, is sealed with the cast: the game picks")
	Sealed(cast.trough.vertex[1])
	Is(green, "a cast that can be interrupted is green")

	Cast("target", { name = "Shadow Bolt", icon = 1, start = M.now, length = 3, id = 8, shielded = true })
	Is(red, "one that cannot is red")
	Equal(1, Value(cast.shield.alpha), "with the shield as before")
	-- A green and a red, and nobody's guess which is which: each has its own part well above
	-- the other two, and the two are nowhere near each other or the cast's gold. (Up to 0.3.9
	-- they were gold and a grayed orange, which the addon's author could not tell apart in a fight.)
	True(green[2] > green[1] + 0.3 and green[2] > green[3] + 0.3, "a green")
	True(red[1] > red[2] + 0.4 and red[1] > red[3] + 0.4, "a red")
	local function Apart(one, other)
		return math.abs(one[1] - other[1]) + math.abs(one[2] - other[2]) + math.abs(one[3] - other[3])
	end
	True(Apart(green, red) > 0.9, "far apart")
	True(Apart(green, gold) > 0.6 and Apart(red, gold) > 0.6, "and neither is the gold of a cast that is not told apart")

	-- The game says so when a cast becomes one or the other part-way.
	M.units.target.cast.shielded = false
	M.Fire("UNIT_SPELLCAST_INTERRUPTIBLE", "target")
	Is(green, "green from the moment it can be interrupted")
	M.units.target.cast.shielded = true
	M.Fire("UNIT_SPELLCAST_NOT_INTERRUPTIBLE", "target")
	Is(red, "and back")

	-- Interrupted (by someone, somehow): the bar full and red for a moment with the word, and the
	-- next cast is colored afresh.
	M.units.target.cast = nil
	M.Fire("UNIT_SPELLCAST_INTERRUPTED", "target")
	Near(0.86 * ns.Style.theme.tone, cast.bar.barColor[1], "red")
	Equal(ns.L["Interrupted"], cast.text.text)
	M.Advance(1)
	Cast("target", { name = "Fireball", icon = 135812, start = M.now, length = 2.5, id = 9 })
	Is(green, "the next cast")

	-- A channel is colored the same way.
	Cast("target", { name = "Drain Life", icon = 2, start = M.now, length = 5, id = 12, channel = true, shielded = true })
	Is(red, "a channel that cannot be interrupted")
	Cast("target", { name = "Drain Life", icon = 2, start = M.now, length = 5, id = 13, channel = true })
	Is(green, "and one that can")

	-- A setting of the frame's cast bar.
	ns.db.units.target.castLocked = false
	ns.Refresh()
	Cast("target", { name = "Shadow Bolt", icon = 1, start = M.now, length = 3, id = 10, shielded = true })
	PlainValue(cast.bar.barColor[1], "switched off, the game is not asked")
	Is(gold, "and every cast is the cast's gold")
	Equal(1, Value(cast.shield.alpha), "the shield still says which is which")
	Equal(0, #ns.GetProblems())
	Equal(0, #M.luaErrors)
end)

Test("green and red start on for the target and the focus only: the player's own cast bar is gold", function()
	PugUnitFramesDB = {}
	local ns = Login()
	local units = ns.db.units
	True(units.target.castLocked, "the target")
	True(units.focus.castLocked, "the focus, which is watched for the same reason")
	False(units.player.castLocked, "the player's own cast is the player's to know")
	False(units.party.castLocked)
	False(units.pet.castLocked)
	Equal(nil, units.targettarget.castLocked, "a frame with no cast bar has no such setting")
	Equal(nil, units.raid.castLocked)
	local own = PugUnitFrames_player.cast
	Cast("player", { name = "Heal", icon = 3, start = M.now, length = 2, id = 4 })
	Near((ns.Style.Toned(ns.Style.CAST)), own.bar.barColor[1], "gold, as ever")
	Near(select(2, ns.Style.Toned(ns.Style.CAST)), own.bar.barColor[2])
	-- Switched on for the player, the player's own casts are colored the same way.
	units.player.castLocked = true
	ns.Refresh()
	Cast("player", { name = "Hearthstone", icon = 6, start = M.now, length = 10, id = 11, shielded = true })
	local r = ns.Style.Toned(ns.Style.CAST_SHUT)
	Near(r, Value(own.bar.barColor[1]))
	Cast("player", { name = "Heal", icon = 3, start = M.now, length = 2, id = 12 })
	local _, g = ns.Style.Toned(ns.Style.CAST_OPEN)
	Near(g, Value(own.bar.barColor[2]), "green for one that can be interrupted")
	Equal(0, #ns.GetProblems())
end)

Test("a channel drains instead of filling, and the player's own cast is not sealed", function()
	Login()
	Cast("player", { name = "Blizzard", icon = 2, start = M.now, length = 8, id = 3, channel = true })
	local cast = PugUnitFrames_player.cast
	True(cast:IsShown())
	Equal(Enum.StatusBarTimerDirection.RemainingTime, cast.bar.timer.direction, "a channel drains")
	PlainValue(cast.text.text, "the player's own spell")
	Equal("Blizzard", cast.text.text)
	M.units.player.cast = nil
	M.Fire("UNIT_SPELLCAST_CHANNEL_STOP", "player")
	False(cast:IsShown())
end)

Test("an interrupted cast stays up a moment in red, then goes, unless a new cast began", function()
	local ns = Login()
	local cast = PugUnitFrames_player.cast
	Cast("player", { name = "Heal", icon = 3, start = M.now, length = 2, id = 4 })
	M.units.player.cast = nil
	M.Fire("UNIT_SPELLCAST_INTERRUPTED", "player")
	M.Fire("UNIT_SPELLCAST_STOP", "player")
	True(cast:IsShown(), "held")
	Equal(ns.L["Interrupted"], cast.text.text)
	Equal(1, cast.bar.value, "full")
	M.Advance(1)
	False(cast:IsShown(), "gone after the hold")

	Cast("player", { name = "Heal", icon = 3, start = M.now, length = 2, id = 5 })
	M.units.player.cast = nil
	M.Fire("UNIT_SPELLCAST_INTERRUPTED", "player")
	Cast("player", { name = "Smite", icon = 4, start = M.now, length = 2, id = 6 })
	Equal("Smite", cast.text.text, "the new cast takes over at once")
	M.Advance(1)
	True(cast:IsShown(), "and the old hold does not put it away")
end)

Test("a new target that is casting shows its cast at once", function()
	Login()
	local caster = CopyTable(HOGGER)
	caster.cast = { name = "Net", icon = 5, start = M.now, length = 1.5, id = 9 }
	Target(caster)
	True(PugUnitFrames_target.cast:IsShown())
	Target(HOGGER)
	False(PugUnitFrames_target.cast:IsShown(), "and one that is not, does not")
end)

---------------------------------------------------------------------------
-- Auras
---------------------------------------------------------------------------
local function WithAuras(fields, auras)
	local unit = CopyTable(fields)
	unit.auras = auras
	return unit
end

local AURAS = {
	{ id = 11, icon = 111, helpful = false, kind = 1, stacks = 0, length = 12 },              -- magic
	{ id = 12, icon = 112, helpful = false, kind = 4, stacks = 3, length = 8, mine = true }, -- poison, mine
	{ id = 13, icon = 113, helpful = false, kind = 0, length = 0 },
	{ id = 21, icon = 121, helpful = true, stacks = 0, length = 60 },
	{ id = 22, icon = 122, helpful = true, stacks = 5, length = 0 },
}

Test("in a fight the game draws the auras on the addon's buttons: icon, stacks, time, kind", function()
	local ns = Login()
	M.SetCombat(true)
	Target(WithAuras(HOGGER, AURAS))
	local frame = PugUnitFrames_target
	local icons = ShownIcons(frame)
	Equal(5, #icons, "icons")

	local poison = icons[2]
	Equal(12, poison.button.aura.id, "debuffs come first, in the game's order")
	Sealed(poison.icon.texture, "the icon")
	Equal(112, Value(poison.icon.texture))
	Sealed(poison.count.text, "the stack count")
	Equal("3", Value(poison.count.text))
	Equal(8, M.SpanOf(poison.cooldown.duration).length, "the sweep")
	Sealed(poison.edge.vertex[1], "the rim's colour")
	Near(0.27, Value(poison.edge.vertex[1]), "poison is green: red part")
	Near(0.78, Value(poison.edge.vertex[2]), "poison is green: green part")
	Equal("", Value(icons[1].count.text), "one stack shows no number")
	True(icons[3].edge:IsShown(), "a debuff of no kind has its rim as well")
	Near(0.72, Value(icons[3].edge.vertex[1]), "in the red of plain harm")
	local edge = ns.Style.theme.edge
	Equal(edge[1], icons[4].edge.vertex[1], "a buff's rim is the theme's dark edge, set by the addon")

	-- Buffs start on a fresh row: the three debuffs took the first three places of a row of nine.
	local cfg = ns.db.units.target
	local step = cfg.auraSize + 2
	Equal(cfg.auraSize, poison.button:GetWidth(), "a button has the size the settings give")
	Equal(0, icons[4].button.anchors[1][4], "the first buff is at the start of its row")
	True(icons[4].button.anchors[1][5] > icons[1].button.anchors[1][5], "which is the next row up")
	Equal(2 * step, icons[3].button.anchors[1][4], "the third debuff is third in its row")

	-- In a fight an addon may not ask the game about auras at all, nor touch a finished button.
	Equal(0, M.auraRefusals or 0, "the addon asked the game nothing about an aura")
	Equal(0, #M.blocked, "and touched no button the game had closed")
	Equal(0, #ns.GetProblems(), "problems")
end)

Test("out of combat the same auras arrive plain and are drawn the same way", function()
	local ns = Login()
	Target(WithAuras(HOGGER, AURAS))
	local icons = ShownIcons(PugUnitFrames_target)
	Equal(5, #icons)
	PlainValue(icons[2].icon.texture)
	Equal(112, icons[2].icon.texture)
	Equal("3", icons[2].count.text)
	Equal(0, #ns.GetProblems())
end)

Test("only-mine shows just the player's debuffs, and the limits are kept", function()
	local ns = Login()
	local cfg = ns.db.units.target
	cfg.myDebuffs, cfg.buffs = true, 1
	ns.Refresh()
	Target(WithAuras(HOGGER, AURAS))
	local icons = ShownIcons(PugUnitFrames_target)
	Equal(2, #icons, "one debuff of mine, one buff")
	Equal(12, icons[1].button.aura.id)
	Equal(21, icons[2].button.aura.id)

	-- Switched off altogether, and on again: the game keeps a group once it is made.
	cfg.debuffs = 0
	ns.Refresh()
	icons = ShownIcons(PugUnitFrames_target)
	Equal(1, #icons, "no debuffs")
	Equal(21, icons[1].button.aura.id)
	cfg.debuffs, cfg.myDebuffs, cfg.buffs = 2, false, 0
	ns.Refresh()
	icons = ShownIcons(PugUnitFrames_target)
	Equal(2, #icons, "two debuffs at most, whoever cast them, and no buffs")
	Equal(11, icons[1].button.aura.id)
	Equal(12, icons[2].button.aura.id)
	Equal(0, #ns.GetProblems())
end)

Test("the game's containers hear of aura changes themselves, and are told of a new target", function()
	local ns = Login()
	local unit = WithAuras(HOGGER, CopyTable(AURAS))
	Target(unit)
	local frame = PugUnitFrames_target
	Equal(5, #ShownIcons(frame))
	Equal(nil, frame.listeners.UNIT_AURA, "the addon does not listen for aura changes itself")
	table.remove(unit.auras, 1)
	M.Fire("UNIT_AURA", "target")
	Equal(4, #ShownIcons(frame), "the game redraws them")

	-- What the game does not tell a container is that "target" is now someone else.
	local container = frame.auras.sides.above.container
	Equal("target", container:GetUnit())
	local before = container.refreshes
	Target(WithAuras(Friend(5, { inGroup = false }), { AURAS[4] }))
	True(container.refreshes > before, "told to look again")
	local icons = ShownIcons(frame)
	Equal(1, #icons, "the new target's one buff")
	Equal(21, icons[1].button.aura.id)
	Equal(0, #ns.GetProblems())
end)

Test("the target's target, drawn afresh four times a second, has its icons looked at afresh once a second", function()
	local ns = Login()
	ns.db.units.targettarget.debuffs = 4
	ns.Refresh()
	Target(HOGGER)
	M.SetUnit("targettarget", WithAuras(Friend(9), CopyTable(AURAS)))
	M.UpdateUnitWatch()
	local frame = PugUnitFrames_targettarget
	Equal(3, #ShownIcons(frame), "the three debuffs")
	local container = frame.auras.sides.below.container
	local before = container.refreshes
	for _ = 1, 20 do
		M.Advance(0.25) -- five seconds of being looked at
	end
	local looks = container.refreshes - before
	True(looks >= 4 and looks <= 6, "about one fresh look a second, not four: " .. looks)
	-- The game sends no word of this unit's auras, so the fresh look is what finds a change.
	table.remove(M.units.targettarget.auras, 1)
	for _ = 1, 5 do
		M.Advance(0.25)
	end
	Equal(2, #ShownIcons(frame), "a debuff that is gone goes within the second")
	Equal(0, #ns.GetProblems())
end)

Test("a setting that changes the icons in a fight is taken up by the buttons when it ends", function()
	local ns = Login()
	Target(WithAuras(HOGGER, AURAS))
	local frame, cfg = PugUnitFrames_target, ns.db.units.target
	local icons = ShownIcons(frame)
	Equal(22, icons[1].button:GetWidth())
	True(icons[1].time:IsShown(), "its time left in figures")
	M.SetCombat(true)
	cfg.auraSize = 30
	cfg.auraTime = false
	ns.Refresh()
	Equal(0, #M.blocked, "a finished button is closed to the addon in a fight, and it is left alone")
	Equal(0, #ns.GetProblems(), "so nothing goes wrong")
	Equal(22, icons[1].button:GetWidth(), "it keeps its look for now")
	Equal(5, #ShownIcons(frame), "and its aura")
	M.SetCombat(false)
	Equal(30, icons[1].button:GetWidth(), "and takes the new one when the fight is over")
	False(icons[1].time:IsShown(), "figures and all")
	Equal(0, #ns.GetProblems())
end)

Test("someone who joins in the middle of a fight gets a frame whose aura buttons are whole", function()
	local ns = Login()
	Party(1)
	M.SetCombat(true)
	Party(3)
	local button = PartyButton(ns, 3)
	True(button and button.auras, "the game made a button for the newcomer, and the addon dressed it")
	M.units.party3.auras = {
		{ id = 51, icon = 151, helpful = false, kind = 1, stacks = 4, length = 9, removable = true },
		{ id = 52, icon = 152, helpful = true, length = 30 },
	}
	M.Fire("UNIT_AURA", "party3")
	local icons = ShownIcons(button)
	Equal(2, #icons, "the debuff and the buff are drawn")
	Equal(ns.db.units.party.auraSize, icons[1].button:GetWidth(), "on buttons of the right size")
	Equal("4", Value(icons[1].count.text))
	True(icons[1].count.font, "the count lettered")
	local lamp = button.auras.lamp
	True(lamp.button:IsShown(), "and the light for a debuff the player can remove is lit")
	Equal(lamp.button, lamp.lines[1].anchors[1][2], "its lines laid along the rim")
	Equal(0, M.auraRefusals or 0, "without a question about auras")
	Equal(0, #M.blocked, "or a hand on a button the game had closed")
	Equal(0, #ns.GetProblems())
	M.SetCombat(false)
	Equal(0, #ns.GetProblems(), "and nothing is owed when the fight ends")
end)

Test("a party frame lights up in the colour of a debuff the player can remove", function()
	local ns = Login()
	Party(2)
	local button = PartyButton(ns, 1)
	M.Advance(0)
	local lamp = button.auras.lamp
	local light, pulse = lamp.lines, lamp.pulse
	False(lamp.button:IsShown(), "nothing to remove")
	False(pulse:IsPlaying())
	False(lamp.button.mouse, "the light never takes the pointer from the plate under it")
	Equal(button.body, lamp.button.anchors[1][2], "it is as large as the plate")
	M.SetCombat(true)
	M.units.party1.auras = {
		{ id = 31, icon = 1, helpful = false, kind = 2 },                  -- a curse the player cannot remove
		{ id = 32, icon = 2, helpful = false, kind = 3, removable = true }, -- a disease the player can
	}
	M.Fire("UNIT_AURA", "party1")
	M.Advance(0)
	True(light[1]:IsVisible(), "lit")
	True(pulse:IsPlaying(), "and breathing, so that it is seen in a fight")
	Sealed(light[1].vertex[1], "in a sealed colour")
	Near(0.72, Value(light[1].vertex[1]), "the disease's, not the curse's")
	Near(0.52, Value(light[4].vertex[2]), "on all four sides")
	M.units.party1.auras = { { id = 31, icon = 1, helpful = false, kind = 2 } }
	M.Fire("UNIT_AURA", "party1")
	M.Advance(0)
	False(light[1]:IsVisible(), "out again")
	False(pulse:IsPlaying())
	Equal(0, M.auraRefusals or 0, "all of it without asking the game about an aura")
	Equal(0, #ns.GetProblems())

	M.SetCombat(false)
	ns.db.units.party.dispel = false
	ns.Refresh()
	M.units.party1.auras = { { id = 32, icon = 2, helpful = false, kind = 3, removable = true } }
	M.Fire("UNIT_AURA", "party1")
	M.Advance(0)
	False(lamp.button:IsVisible(), "switched off, it stays dark")
end)

Test("a light the game will not make leaves the icons standing", function()
	M.unknownFilters.RAID = true -- a client whose aura containers do not know this filter word
	local ns = Login()
	Party(2)
	local button = PartyButton(ns, 1)
	M.units.party1.auras = CopyTable(AURAS)
	M.Fire("UNIT_AURA", "party1")
	Equal(5, #ShownIcons(button), "buffs and debuffs are drawn all the same")
	True(button.active.Auras, "the element stays on")
	Equal(nil, button.auras.lamp.button, "without the light")
	local problems = ns.GetProblems()
	Equal(1, #problems, "and the refusal is on the list, once for all the frames")
	True(problems[1].text:find("RAID", 1, true), "naming what the game would not take")
	M.luaErrors = {} -- expected in this scenario
end)

Test("icons on a raid frame let the mouse through; icons beside a frame keep it, for the game's tooltip", function()
	local ns = Login()
	Raid(3)
	local button = ns.Group.Get("raid"):GetAttribute("child1")
	M.units.raid1.auras = { { id = 41, icon = 1, helpful = false } }
	M.Fire("UNIT_AURA", "raid1")
	local icon = ShownIcons(button)[1]
	True(icon, "a debuff on the raid frame")
	False(icon.button.mouse, "the pointer there still finds the member")
	Equal(button.health, button.auras.sides.inside.container.anchors[1][2], "it stands on the health bar")
	Equal("BOTTOMRIGHT", button.auras.sides.inside.container.anchors[1][1], "in its lower right corner")
	Target(WithAuras(HOGGER, AURAS))
	local beside = ShownIcons(PugUnitFrames_target)[1]
	True(beside.button.mouse, "an icon beside a frame has the game's tooltip for its aura")
	Equal("ANCHOR_BOTTOMRIGHT", beside.button.tooltipAnchor, "which opens under it")
	Equal(0, #ns.GetProblems())
end)

---------------------------------------------------------------------------
-- Class pieces
---------------------------------------------------------------------------
Test("a rogue's combo points fill the pips from a sealed count", function()
	Login("ROGUE")
	Target(HOGGER)
	local bars = PugUnitFrames_target.points.bars
	Equal(5, #bars)
	M.comboPoints = 3
	M.Fire("UNIT_POWER_UPDATE", "player")
	for index, bar in ipairs(bars) do
		Equal(index - 1, bar.low)
		Equal(index, bar.high)
		Sealed(bar.value, "the count")
		Equal(3, Value(bar.value))
	end
	Equal(nil, PugUnitFrames_player.points, "only the target frame has them")
end)

Test("a class without combo points has no pips", function()
	Login("PALADIN")
	Target(HOGGER)
	Equal(nil, PugUnitFrames_target.points)
	Equal(-3, PugUnitFrames_target.cast.anchors[1][5], "and its target's cast bar is right under the plate")
	Equal(nil, PugUnitFrames_player.totems, "and a class without totems has none")
end)

Test("the combo points lie against the plate, and the cast bar under them", function()
	-- A player's report from the game (0.3.10): the pips hung a cast bar's height below the
	-- target's plate, with nothing in between but for the moments of a cast, unless the cast bar
	-- was switched off. The row is always there; the cast bar comes and goes.
	local ns = Login("DRUID")
	Target(HOGGER)
	local frame, cfg = PugUnitFrames_target, ns.db.units.target
	local pips, cast = frame.points.holder, frame.cast
	Equal(frame.body, pips.anchors[1][2])
	Equal("BOTTOMLEFT", pips.anchors[1][3])
	Equal(-3, pips.anchors[1][5], "the row is right under the plate")
	Equal(frame.body, cast.anchors[1][2])
	Equal(-(3 + 5 + 3), cast.anchors[1][5], "and the cast bar under the row")

	cfg.castbar = false
	ns.Refresh()
	Equal(-3, pips.anchors[1][5], "where the row stays with the cast bar switched off")
	cfg.castbar, cfg.points = true, false
	ns.Refresh()
	False(pips:IsShown())
	Equal(-3, cast.anchors[1][5], "without the row the cast bar is at the plate")

	-- Icons under the plate start past both.
	cfg.points, cfg.debuffSide = true, "below"
	ns.Refresh()
	Equal(-(3 + 5 + 3 + cfg.castHeight + 3), frame.auras.sides.below.container.anchors[1][5])
	Equal(0, #ns.GetProblems())
end)

Test("a shaman's totems show while they stand, also when the game seals them", function()
	local ns = Login("SHAMAN")
	local buttons = PugUnitFrames_player.totems.buttons
	Equal(4, #buttons)
	Equal(0, Value(buttons[2].alpha), "nothing standing")
	M.totems[2] = { icon = 310, start = M.now, length = 120 }
	M.Fire("PLAYER_TOTEM_UPDATE", 2)
	Equal(1, buttons[2].alpha, "slot 2")
	Equal(310, buttons[2].icon.texture)
	-- Out of a fight the game says everything in the open, and the sweep is drawn as the game's
	-- own totem frame draws it: from when the totem was set down, for as long as it lasts.
	Equal(M.now, buttons[2].cooldown.start, "the sweep, from the game's own numbers")
	Equal(120, buttons[2].cooldown.length)
	Equal(0, buttons[1].alpha, "slot 1 is still empty")
	-- A totem with no time on it is not shown: the game's own totem frame shows none either.
	M.totems[4] = { icon = 312, start = M.now, length = 0 }
	M.Fire("PLAYER_TOTEM_UPDATE", 4)
	Equal(0, buttons[4].alpha, "no time, no icon")
	Equal(nil, buttons[4].cooldown.start)
	M.totems[4] = nil

	M.SetCombat(true)
	M.totems[3] = { icon = 311, start = M.now, length = 60 }
	M.Fire("PLAYER_TOTEM_UPDATE", 3)
	Sealed(buttons[3].alpha, "in combat even whether one stands is sealed")
	Equal(1, Value(buttons[3].alpha))
	Equal(311, Value(buttons[3].icon.texture))
	Equal(60, M.SpanOf(buttons[3].cooldown.duration).length, "and the sweep is the span of time the game hands over")
	Equal(1, Value(buttons[2].alpha), "the one from before the fight stands on")
	Equal(120, M.SpanOf(buttons[2].cooldown.duration).length)
	Equal(0, Value(buttons[1].alpha), "the empty ones stay unseen")
	Equal(0, Value(buttons[4].alpha))
	Equal(0, #ns.GetProblems())
end)

Test("a shaman with empty totem slots logs in and reloads without an error: the game has no span of time for an empty slot", function()
	-- A player's report from the game (0.3.9): "Sealed.lua:482: bad argument #2 to '?' (Usage:
	-- self:SetCooldownFromDurationObject(duration [, clearIfZero]))" at every reload. For an empty
	-- slot the game says "no totem" and hands back no span of time at all, whatever its
	-- documentation promises; the addon gave that nothing to the sweep.
	local ns = Login("SHAMAN")
	local totems = PugUnitFrames_player.totems
	M.Fire("PLAYER_ENTERING_WORLD")
	M.Fire("PLAYER_TOTEM_UPDATE", 1)
	for slot, button in ipairs(totems.buttons) do
		Equal(0, button.alpha, "slot " .. slot .. " is empty")
		Equal(nil, button.cooldown.duration, "and nothing was handed to its sweep")
		Equal(nil, button.cooldown.start)
		False(totems.clicks[slot].mouse, "nor is it in the mouse's way")
	end
	-- A game that says "no" for an empty slot and nothing after it.
	M.emptySlotsSayOnlyNo = true
	M.Fire("PLAYER_ENTERING_WORLD")
	Equal(0, totems.buttons[1].alpha)
	-- And one that says nothing at all about a slot.
	M.totemSlotsUnanswered = true
	M.Fire("PLAYER_ENTERING_WORLD")
	Equal(0, totems.buttons[1].alpha)
	Equal(0, #ns.GetProblems(), "no error, at login or at a reload")
	Equal(0, #M.luaErrors)
end)

Test("a totem shows whichever slots before it are empty, in a fight and out of it", function()
	-- The error above ended the look at the slots where it happened: a totem behind an empty
	-- slot was never drawn.
	local ns = Login("SHAMAN")
	local totems = PugUnitFrames_player.totems
	local buttons = totems.buttons
	M.totems[3] = { icon = 311, start = M.now, length = 60 }
	M.Fire("PLAYER_TOTEM_UPDATE", 3)
	Equal(1, buttons[3].alpha, "the third slot, with the first two empty")
	Equal(311, buttons[3].icon.texture)
	True(totems.clicks[3].mouse, "and it can be sent away")
	False(totems.clicks[1].mouse)
	Equal(0, buttons[1].alpha)
	Equal(0, buttons[4].alpha)

	M.SetCombat(true)
	Equal(1, Value(buttons[3].alpha), "still there as the fight starts")
	Equal(0, Value(buttons[1].alpha))
	M.totems[4] = { icon = 312, start = M.now, length = 30 }
	M.Fire("PLAYER_TOTEM_UPDATE", 4)
	Equal(1, Value(buttons[4].alpha), "one set down in the fight, after three slots the game has no span for")
	Equal(312, Value(buttons[4].icon.texture))
	-- Sent away in the fight: the game has no span of time for its slot any more.
	M.totems[3] = nil
	M.Fire("PLAYER_TOTEM_UPDATE", 3)
	Equal(0, Value(buttons[3].alpha), "gone with its span")
	Equal(1, Value(buttons[4].alpha))
	M.SetCombat(false)
	Equal(1, buttons[4].alpha, "after the fight it is drawn from the open numbers again")
	Equal(30, buttons[4].cooldown.length)
	False(totems.clicks[3].mouse, "and the empty slots step back")
	True(totems.clicks[4].mouse)
	Equal(0, #M.blocked)
	Equal(0, #ns.GetProblems())
end)

Test("in a fight an empty totem slot stays unseen although the game calls it taken, and a totem is gone when its time is up", function()
	local ns = Login("SHAMAN")
	local buttons = PugUnitFrames_player.totems.buttons
	M.emptySlotsSayYes = true
	M.totems[2] = { icon = 310, start = M.now, length = 120 }
	M.SetCombat(true)
	M.Fire("PLAYER_TOTEM_UPDATE", 2)
	Equal(0, Value(buttons[1].alpha), "an empty slot: the game says yes, and has no span of time for it")
	Equal(0, Value(buttons[4].alpha))
	Sealed(buttons[2].alpha)
	Equal(1, Value(buttons[2].alpha), "the one that stands")
	-- Its time runs out and the game sends no word of it.
	M.Advance(121)
	Equal(0, Value(buttons[2].alpha), "gone with its time")
	Equal(0, #M.blocked)
	Equal(0, #ns.GetProblems())
end)

Test("a game that has an empty span of time for an empty totem slot, as its documentation says, shows nothing there either", function()
	-- Nobody has seen what the game hands back for an empty slot in a fight. If it is a span
	-- with no time on it, the time left decides, through a curve.
	local ns = Login("SHAMAN")
	local buttons = PugUnitFrames_player.totems.buttons
	M.emptySlotsHaveSpans, M.emptySlotsSayYes = true, true
	M.totems[2] = { icon = 310, start = M.now, length = 120 }
	M.SetCombat(true)
	M.Fire("PLAYER_TOTEM_UPDATE", 2)
	Sealed(buttons[1].alpha)
	Equal(0, Value(buttons[1].alpha), "an empty slot: the game says yes, its time says no")
	Equal(0, Value(buttons[4].alpha))
	Equal(1, Value(buttons[2].alpha), "the one that stands")
	M.Advance(121)
	Equal(0, Value(buttons[2].alpha), "gone with its time")
	M.totems[2] = nil
	M.SetCombat(false)
	Equal(0, buttons[1].alpha, "and out of the fight an empty slot is plainly empty")
	Equal(0, buttons[2].alpha)
	Equal(0, #M.blocked)
	Equal(0, #ns.GetProblems())
end)

Test("/pug status tells a shaman what the game says of each totem slot", function()
	local ns = Login("SHAMAN")
	M.totems[2] = { icon = 310, start = M.now, length = 120 }
	M.Fire("PLAYER_TOTEM_UPDATE", 2)
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Totems: 1 empty, 2 standing 120s, 3 empty, 4 empty (GetTotemDuration: 2)."))

	M.SetCombat(true)
	M.totems[4] = { icon = 312, start = M.now, length = 30 }
	M.printed = {}
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Totems: 1 sealed, 2 sealed, 3 sealed, 4 sealed (GetTotemDuration: 2 4)."), "in a fight: what is sealed is said to be, and is not looked at")
	M.SetCombat(false)

	M.totems = {}
	M.totemSlotsUnanswered = true
	M.printed = {}
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Totems: 1 no answer, 2 no answer, 3 no answer, 4 no answer (GetTotemDuration: -)."))

	ns.db.units.player.totems = false
	ns.Refresh()
	M.printed = {}
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Totems: switched off."))
	Equal(0, #ns.GetProblems())
end)

Test("/pug status has no line about totems for a class without them", function()
	local ns = Login("PALADIN")
	SlashCmdList.PUGUNITFRAMES("status")
	False(Printed("Totems"))
	True(Printed("No errors recorded."))
	Equal(0, #ns.GetProblems())
end)

Test("a right click sends a totem away, whichever half of a click the game acts on, and an empty slot is not in the mouse's way", function()
	Login("SHAMAN")
	local totems = PugUnitFrames_player.totems
	local clicks = totems.clicks
	True(clicks[1]:IsProtected(), "what is clicked is the game's secure button")
	False(totems.buttons[1]:IsProtected(), "what is seen is an ordinary frame")
	Equal(totems.buttons[1], totems.buttons[1].cooldown.parent, "with the sweep on it, not on the secure button")
	False(clicks[1].mouse, "an empty slot lets the mouse through")
	M.totems[1] = { icon = 310, start = M.now, length = 120 }
	M.Fire("PLAYER_TOTEM_UPDATE", 1)
	True(clicks[1].mouse, "a totem's slot takes it")
	False(clicks[2].mouse)

	M.Press(clicks[1], "LeftButton")
	Equal(0, #M.destroyed, "a left click does nothing")
	M.Press(clicks[1], "RightButton")
	Equal(1, M.destroyed[1], "with the game acting on the press")
	Equal(1, #M.destroyed, "once, not on the press and the release both")

	M.keyDown = false
	M.totems[1] = { icon = 310, start = M.now, length = 120 }
	M.Fire("PLAYER_TOTEM_UPDATE", 1)
	M.Press(clicks[1], "RightButton")
	Equal(2, #M.destroyed, "and with the game acting on the release")

	clicks[1].scripts.OnEnter(clicks[1])
	Equal(1, M.tooltip.totem, "the mouse over a slot says what stands there")

	-- A fight: nothing readable about the slots and no button may be changed, so all four take
	-- the mouse from its first moment, and a totem set down in the fight can be sent away.
	M.SetCombat(true)
	True(clicks[3].mouse)
	M.totems[3] = { icon = 311, start = M.now, length = 60 }
	M.Fire("PLAYER_TOTEM_UPDATE", 3)
	Equal(1, Value(totems.buttons[3].alpha), "drawn in the fight, sweep and all")
	M.Press(clicks[3], "RightButton")
	Equal(3, M.destroyed[3])
	M.SetCombat(false)
	False(clicks[3].mouse, "after the fight the empty slots step back")
	Equal(0, #M.blocked)

	-- Switched off, the row is put away, and what is clicked with it.
	local ns = PugUnitFrames
	True(totems.clickHolder:IsShown())
	ns.db.units.player.totems = false
	ns.Refresh()
	False(totems.holder:IsShown(), "the row")
	False(totems.clickHolder:IsShown(), "and the buttons that take the clicks")
	ns.db.units.player.totems = true
	ns.Refresh()
	True(totems.holder:IsShown())
	True(totems.clickHolder:IsShown())
	Equal(0, #M.blocked)
	Equal(0, #ns.GetProblems())
end)

---------------------------------------------------------------------------
-- Groups
---------------------------------------------------------------------------
Test("the party header makes a dressed frame for each member", function()
	local ns = Login()
	Party(3)
	local header = ns.Group.Get("party")
	True(header:IsShown(), "header")
	for index = 1, 3 do
		local button = PartyButton(ns, index)
		True(button, "button " .. index)
		Equal("party", button.kind)
		Equal("party" .. index, button.unit, "the drawing follows the unit the header gave")
		Equal(ns.db.units.party.width, button:GetWidth(), "sized by the secure snippet")
		Equal("target", button:GetAttribute("type1"))
		Equal("togglemenu", button:GetAttribute("*type2"))
		Equal(5, #button.clicks, "all mouse buttons, from the template")
		Equal("Friend" .. index, button.texts.name.text, "a group member's name is not sealed")
		True(ClickCastFrames[button])
	end
	Equal(nil, PartyButton(ns, 4))
	Equal(0, #ns.GetProblems())
end)

Test("the party frames can stay up with only the player on them", function()
	local ns = Login()
	local header = ns.Group.Get("party")
	Equal(nil, header:GetAttribute("child1"), "alone, no party frames")
	ns.db.units.party.showSolo = true
	ns.Refresh()
	local button = header:GetAttribute("child1")
	True(button and button:IsShown(), "the player's own party frame")
	Equal("player", button.unit)
	Equal("Uther", button.texts.name.text)
end)

Test("the player's own party frame does not repeat the player's cast bar", function()
	local ns = Login()
	ns.db.units.party.castbar, ns.db.units.party.showPlayer = true, true
	ns.Refresh()
	Party(2)
	local mine, theirs = PartyButton(ns, 1), PartyButton(ns, 2)
	Equal("player", mine.unit)
	M.units.player.cast = { name = "Heal", icon = 3, start = M.now, length = 2, id = 4 }
	M.Fire("UNIT_SPELLCAST_START", "player")
	True(PugUnitFrames_player.cast:IsShown(), "on the player's frame")
	False(mine.cast:IsShown(), "not a second time among the party")
	M.units.party1.cast = { name = "Smite", icon = 4, start = M.now, length = 2, id = 5 }
	M.Fire("UNIT_SPELLCAST_START", "party1")
	True(theirs.cast:IsShown(), "another member's cast is shown")
end)

Test("someone joining in the middle of a fight gets a working frame, with nothing refused", function()
	local ns = Login()
	Party(1)
	M.SetCombat(true)
	Party(3)
	local button = PartyButton(ns, 3)
	True(button, "the header made the button in combat")
	True(button.health, "and it is dressed")
	Equal("party3", button.unit)
	Equal(2000, Value(button.health.value))
	Equal(0, #M.blocked, "no protected call was attempted")
	Equal(0, #ns.GetProblems())
end)

Test("a header's button follows when the header points it at someone else", function()
	local ns = Login()
	Party(2)
	local button = PartyButton(ns, 1)
	Equal("Friend1", button.texts.name.text)
	M.Secure(function() button:SetAttribute("unit", "party2") end)
	Equal("party2", button.unit)
	Equal("Friend2", button.texts.name.text, "redrawn for the new unit")
	True(button:IsEventRegistered("UNIT_HEALTH"))
	M.units.party2.health = 5
	M.Fire("UNIT_HEALTH", "party2")
	Equal(5, Value(button.health.value), "and listening for it")
end)

Test("the same unit standing for a different person after a roster change is redrawn", function()
	local ns = Login()
	Party(2)
	M.units.party1.name = "Newcomer"
	M.RosterChanged()
	Equal("Newcomer", PartyButton(ns, 1).texts.name.text)
end)

Test("in a raid the raid frames are up and the party frames are not", function()
	local ns = Login()
	Party(2)
	True(PartyButton(ns, 1):IsShown())
	Raid(12)
	local raid = ns.Group.Get("raid")
	local count = 0
	for index = 1, 40 do
		local button = raid:GetAttribute("child" .. index)
		if button and button:IsShown() then
			count = count + 1
			Equal("raid", button.kind)
		end
	end
	Equal(12, count, "raid frames")
	False(PartyButton(ns, 1):IsShown(), "party frames")
	Equal("GROUP", raid:GetAttribute("groupBy"))
	Equal(5, raid:GetAttribute("unitsPerColumn"))
	Equal(8, raid:GetAttribute("maxColumns"))
end)

Test("raid frames are larger in a small raid, and change size only out of combat", function()
	local ns = Login()
	local cfg, raid = ns.db.units.raid, nil
	Raid(8)
	raid = ns.Group.Get("raid")
	Near(cfg.scale * cfg.scaleSmall, raid:GetScale(), "up to 10")
	Raid(15)
	Near(cfg.scale * cfg.scaleMid, raid:GetScale(), "up to 20")
	M.SetCombat(true)
	Raid(30)
	Near(cfg.scale * cfg.scaleMid, raid:GetScale(), "not in the middle of a fight")
	Equal(0, #M.blocked)
	M.SetCombat(false)
	Near(cfg.scale, raid:GetScale(), "once it is over")
end)

Test("a group grows the way the settings say, anchored by the corner that stays put", function()
	local ns = Login()
	local cfg, header = ns.db.units.party, ns.Group.Get("party")
	cfg.buffs = 0 -- no row of icons between the members: the gap is the gap
	ns.Refresh()
	Equal("TOP", header:GetAttribute("point"), "members go down")
	Equal(-cfg.spacing, header:GetAttribute("yOffset"))
	Equal("TOPLEFT", header.anchors[1][1])
	cfg.growth = "up"
	ns.Refresh()
	Equal("BOTTOM", header:GetAttribute("point"))
	Equal(cfg.spacing, header:GetAttribute("yOffset"))
	Equal("BOTTOMLEFT", header.anchors[1][1])
	cfg.growth = "left"
	ns.Refresh()
	Equal("RIGHT", header:GetAttribute("point"))
	Equal("TOPRIGHT", header.anchors[1][1])

	local raid = ns.db.units.raid
	raid.growth, raid.columnGrowth = "down", "down" -- nonsense: columns cannot run the way members do
	Equal("right", ns.Group.ColumnGrowth(raid), "read as the usual choice")
	raid.growth, raid.columnGrowth = "right", "up"
	Equal("BOTTOMLEFT", ns.Group.Corner(raid))
end)

---------------------------------------------------------------------------
-- Combat
---------------------------------------------------------------------------
Test("a change of size made in a fight waits for its end, and nothing is refused", function()
	local ns = Login()
	local cfg = ns.db.units.player
	local width = cfg.width
	M.SetCombat(true)
	cfg.width = width + 40
	ns.Refresh()
	Equal(width, PugUnitFrames_player:GetWidth(), "still the old width")
	Equal(0, #M.blocked)
	M.SetCombat(false)
	Equal(width + 40, PugUnitFrames_player:GetWidth(), "applied when the fight ended")
end)

Test("a reload in the middle of a fight builds the frames when it ends", function()
	Player()
	M.combat = true
	local ns = Login()
	False(ns.IsBuilt(), "nothing can be built yet")
	Equal(nil, _G.PugUnitFrames_player)
	Equal(0, #M.blocked)
	M.SetCombat(false)
	True(ns.IsBuilt())
	M.UpdateUnitWatch()
	True(PugUnitFrames_player:IsShown())
	Equal(4000, Value(PugUnitFrames_player.health.value))
end)

Test("what a frame draws keeps changing in combat", function()
	Login()
	Target(HOGGER)
	M.SetCombat(true)
	M.units.target.health = 20
	M.Fire("UNIT_HEALTH", "target")
	Equal(20, Value(PugUnitFrames_target.health.value))
	Cast("target", { name = "Enrage", icon = 9, start = M.now, length = 1, id = 2 })
	True(PugUnitFrames_target.cast:IsShown(), "a cast bar may come up in a fight: it is not protected")
	Equal(0, #M.blocked)
end)

---------------------------------------------------------------------------
-- The game's own frames
---------------------------------------------------------------------------
Test("the game's frames step aside, and what an addon may not touch is left alone", function()
	local ns = Login()
	False(PlayerFrame:IsShown())
	True(PlayerFrame.parent ~= UIParent, "moved off the screen's tree")
	Equal(nil, next(PlayerFrame.events), "its events are gone")
	Equal(nil, next(PlayerFrameHealthBar.events), "and its children's")
	False(TargetFrame:IsShown())
	True(TargetFrameAuraRows.events.UNIT_AURA, "the forbidden rows keep their events")
	False(PlayerCastingBarFrame:IsShown())
	False(ns.Blizzard.NeedsReload())
end)

Test("a frame of the game's is kept when the player says so, or when ours is off", function()
	PugUnitFramesDB = { profiles = { Default = { hide = { player = false }, units = { focus = { enabled = false } } } } }
	local ns = Login()
	True(PlayerFrame:IsShown(), "kept by choice")
	True(FocusFrame:IsShown(), "kept because our focus frame is off")
	False(TargetFrame:IsShown())

	ns.db.hide.target = false
	ns.Refresh()
	True(ns.Blizzard.NeedsReload(), "the target frame is gone until a reload")
end)

Test("the game's frames are put away as the addon loads, before any of them has come up", function()
	Player()
	LoadAddon()
	M.Fire("ADDON_LOADED", "SomeOtherAddon")
	True(PlayerFrame:IsShown(), "not on another addon's account")
	M.Fire("ADDON_LOADED", "PugUnitFrames")
	False(PlayerFrame:IsShown(), "away before login")
	False(PartyFrame:IsShown())
	Equal(nil, _G.PugUnitFrames_player, "our own frames are made at login")
	Equal(0, #M.blocked)
end)

Test("with the game's target frame away, picking and losing a target still sounds as it does", function()
	local ns = Login()
	Target(HOGGER)
	Equal(SOUNDKIT.IG_CREATURE_AGGRO_SELECT, M.sounds[1], "an enemy")
	Target(Friend(1))
	Equal(SOUNDKIT.IG_CHARACTER_NPC_SELECT, M.sounds[2], "a friend")
	Target({ name = "Deer", reaction = 4 })
	Equal(SOUNDKIT.IG_CREATURE_NEUTRAL_SELECT, M.sounds[3], "something neutral")
	Target(nil)
	Equal(SOUNDKIT.INTERFACE_SOUND_LOST_TARGET_UNIT, M.sounds[4], "target lost")
	M.looseTarget = true
	Target(nil)
	Equal(4, #M.sounds, "a target the game picked by itself goes quietly")
end)

Test("with the game's target frame kept, it plays its own sounds and we play none", function()
	PugUnitFramesDB = { profiles = { Default = { hide = { target = false } } } }
	Login()
	Target(HOGGER)
	Target(nil)
	Equal(0, #M.sounds)
end)

Test("the game's cast bar is kept unless ours is drawn", function()
	PugUnitFramesDB = { profiles = { Default = { units = { player = { castbar = false } } } } }
	Login()
	True(PlayerCastingBarFrame:IsShown())
	Equal(nil, PugUnitFrames_player.cast, "and ours is not made")
end)

---------------------------------------------------------------------------
-- Moving frames
---------------------------------------------------------------------------
local function Handle(kind)
	for _, frame in ipairs(M.frames) do
		if frame.kind == kind and frame.movable then
			return frame
		end
	end
end

Test("unlocking shows a handle on each frame; a dropped handle moves its frame", function()
	local ns = Login()
	Equal(nil, Handle("focus"), "no handles while locked")
	SlashCmdList.PUGUNITFRAMES("unlock")
	False(ns.db.locked)
	local handle = Handle("focus")
	True(handle and handle:IsShown(), "focus handle")
	local cfg = ns.db.units.focus
	Equal(cfg.width, handle:GetWidth())

	handle:GetScript("OnDragStart")(handle)
	handle.dropped = { "CENTER", UIParent, "CENTER", 123.4, -45.6 }
	handle:GetScript("OnDragStop")(handle)
	handle.dropped = nil
	Equal(123, cfg.x, "whole screen units")
	Equal(-46, cfg.y)
	Equal(123, PugUnitFrames_focus.anchors[1][4], "the frame went there")
	Equal(123, handle.anchors[1][4], "and the handle sits on it")

	SlashCmdList.PUGUNITFRAMES("lock")
	True(ns.db.locked)
	False(handle:IsShown())
end)

Test("a group's handle takes the room of a full group and is measured from its corner", function()
	local ns = Login()
	ns.Movers.SetLocked(false)
	local cfg, handle = ns.db.units.party, Handle("party")
	Equal("TOPLEFT", handle.point)
	Equal(cfg.width, handle:GetWidth())
	local row = 3 + cfg.auraSize -- the row of buffs above each member
	Equal(4 * cfg.height + 3 * (cfg.spacing + row), handle:GetHeight(), "four members, and the room between them")
	handle.dropped = { "TOPLEFT", UIParent, "CENTER", -500, 300 }
	handle:GetScript("OnDragStop")(handle)
	handle.dropped = nil
	Equal(-500, cfg.x)
	Equal(300, cfg.y)
	Equal("TOPLEFT", ns.Group.Get("party").anchors[1][1])
	Equal(-500, ns.Group.Get("party").anchors[1][4])

	local raid, raidHandle = ns.db.units.raid, Handle("raid")
	Near((8 * raid.width + 7 * raid.columnSpacing) * raid.scale * raid.scaleSmall, raidHandle:GetWidth(), "eight columns")
end)

Test("frames cannot be unlocked in a fight, and a fight locks them again", function()
	local ns = Login()
	M.SetCombat(true)
	SlashCmdList.PUGUNITFRAMES("unlock")
	True(ns.db.locked, "stays locked")
	True(Printed(ns.L["Frames cannot be moved during a fight. Unlock them when it is over."]))
	M.SetCombat(false)
	SlashCmdList.PUGUNITFRAMES("unlock")
	False(ns.db.locked)
	M.SetCombat(true)
	True(ns.db.locked, "the fight locked them")
	False(Handle("player"):IsShown())
end)

---------------------------------------------------------------------------
-- Settings: saved, checked, carried in and out
---------------------------------------------------------------------------
Test("a saved file that is nonsense is replaced by the defaults", function()
	PugUnitFramesDB = "broken"
	PugUnitFramesCharDB = { profile = 12 }
	local ns = Login()
	Equal("Default", ns.profileName)
	Equal("slate", ns.db.theme)
	Equal(232, ns.db.units.player.width)
	Equal("table", type(PugUnitFramesDB.profiles.Default))
	Equal("Default", PugUnitFramesCharDB.profile)
end)

Test("each setting that is not what it may be goes back to its default; the rest is kept", function()
	PugUnitFramesDB = { profiles = { Default = {
		theme = "neon", fontSize = 99, outline = "yes", farAlpha = 0.6, stray = true,
		hide = { player = "sure", raid = false, moon = true },
		units = {
			player = { width = "wide", height = 0 / 0, scale = 1.5, color = "plain", junk = 1, growth = "down" },
			alien = { enabled = true },
			raid = "nope",
		},
	} } }
	local ns = Login()
	local db = ns.db
	Equal("slate", db.theme)
	Equal(11, db.fontSize)
	Equal(false, db.outline)
	Equal(0.6, db.farAlpha, "a good value is kept")
	Equal(nil, db.stray, "what is not a setting is dropped")
	Equal(true, db.hide.player)
	Equal(false, db.hide.raid)
	Equal(nil, db.hide.moon)
	local player = db.units.player
	Equal(232, player.width)
	Equal(46, player.height, "not-a-number is not a height")
	Equal(1.5, player.scale)
	Equal("plain", player.color)
	Equal(nil, player.junk)
	Equal(nil, player.growth, "a single frame has no growth direction")
	Equal(nil, db.units.alien)
	Equal(82, db.units.raid.width)
end)

Test("on a narrow screen, fresh settings start inside it; chosen places are left alone", function()
	UIParent.width = 1024 -- a 4:3 screen: 512 either side of the middle
	PugUnitFramesDB = { profiles = { Mine = { units = { party = { x = -900 } } } } }
	local ns = Login()
	local units = ns.db.units
	Equal(-500, units.party.x, "the party starts twelve in from the left edge")
	Equal(-500, units.raid.x)
	Equal(-438, units.pet.x, "the pet frame's left edge is twelve in")
	Equal(430, units.targettarget.x, "and the frame on the far right likewise")
	Equal(-290, units.player.x, "what fits stays where it was laid out")

	True(ns.Profiles.Switch("Mine"))
	Equal(-900, ns.db.units.party.x, "a place the player chose is not second-guessed")
	SlashCmdList.PUGUNITFRAMES("reset party")
	Equal(-500, ns.db.units.party.x, "until the frame is reset")
end)

-- The rectangle a single frame takes on the screen, from its settings: left, bottom, right, top.
local function Plate(cfg)
	local halfWidth, halfHeight = cfg.width * cfg.scale / 2, cfg.height * cfg.scale / 2
	return cfg.x - halfWidth, cfg.y - halfHeight, cfg.x + halfWidth, cfg.y + halfHeight
end

Test("a new player starts with the author's own settings", function()
	PugUnitFramesDB = {}
	local ns = Login()
	local db, units = ns.db, ns.db.units
	False(db.shadows, "no shadows under the plates")
	Equal("value", units.player.healthText, "health as an amount")
	Equal("value", units.target.healthText)
	Equal("value", units.party.healthText)
	Near(1.15, units.player.scale, "larger frames")
	Near(1.15, units.target.scale)
	Near(1.3, units.focus.scale)
	Near(1.2, units.party.scale)
	Equal(12, units.player.powerHeight)
	Equal(20, units.player.castHeight)
	Equal(6, units.target.buffs)
	True(units.target.marks, "the raid mark on the target, since 0.3.22")
	False(units.target.combat, "and no in-combat mark on it")
	True(units.party.castbar, "cast bars on the party")
	Equal(13, units.party.castHeight)
	True(units.party.level, "and levels")
	True(units.party.mirror, "its portraits look towards the bars")
	False(units.raid.enabled, "raid frames only for those who switch them on")
	False(units.player.levelBadge, "and the level plain, as ever")
	True(db.locked)
	Near(1.15, PugUnitFrames_player:GetScale(), "the frames are built that way")
	Equal("1,000", (function()
		M.units.player.health = 1000
		M.Fire("UNIT_HEALTH", "player")
		return Value(PugUnitFrames_player.texts.health.text)
	end)())

	-- In a raid the game's own raid frames are left to the game, since ours are switched off.
	Raid(12)
	local raid = ns.Group.Get("raid")
	False(raid:IsShown(), "our raid header stays away")
	False(ns.Blizzard.IsAway("raid"), "and the game's raid frames are not put away")
	Party(2)
	local member = PartyButton(ns, 1)
	True(member.active.CastBar, "a party member has a cast bar")
	Equal("60", member.texts.level.text, "and its level")
	Equal(0, #ns.GetProblems())
end)

Test("settings a player already has are not touched by the new starting ones", function()
	PugUnitFramesDB = { schema = 3, profiles = { Default = { shadows = true, units = {
		player = { scale = 1, healthText = "both", x = -290, y = -210 },
		party = { castbar = false, level = false, scale = 1 },
		raid = { enabled = true },
	} } } }
	local ns = Login()
	local units = ns.db.units
	True(ns.db.shadows)
	Equal(1, units.player.scale)
	Equal("both", units.player.healthText)
	Equal(-290, units.player.x, "nor is a frame moved")
	False(units.party.castbar)
	False(units.party.level)
	True(units.raid.enabled)
	Equal(3, PugUnitFramesDB.schema, "the saved settings are laid out as before")
end)

Test("on a wide screen the frames start in the author's arrangement", function()
	UIParent.width = 2134 -- 16:9 with the interface scaled to 64%: 1067 either side of the middle
	PugUnitFramesDB = {}
	local ns = Login()
	local units = ns.db.units
	Equal(-525, units.player.x)
	Equal(141, units.player.y)
	Equal(506, units.target.x)
	Equal(125, units.target.y)
	Equal(567, units.targettarget.x)
	Equal(44, units.targettarget.y)
	Equal(-841, units.focus.x)
	Equal(153, units.focus.y)
	Equal(-909, units.pet.x)
	Equal(94, units.pet.y)
	Equal(-652, units.party.x)
	Equal(35, units.party.y)
	Equal(-1055, units.raid.x, "the raid's corner, twelve in from the edge of the screen")
	Equal(-319, units.raid.y)
	units.focus.x = 0
	SlashCmdList.PUGUNITFRAMES("reset focus")
	Equal(-841, ns.db.units.focus.x, "a frame that is reset goes back there")

	-- A screen a little too narrow for it starts with the close arrangement instead.
	UIParent.width = 1960
	SlashCmdList.PUGUNITFRAMES("reset all")
	Equal(-290, ns.db.units.player.x)
	Equal(-250, ns.db.units.focus.x)
end)

Test("on a screen of the game's own scale the frames start close together, none on another", function()
	UIParent.width, UIParent.height = 1365, 768
	PugUnitFramesDB = {}
	local ns = Login()
	local units = ns.db.units
	Equal(-290, units.player.x)
	Equal(-210, units.player.y)
	local kinds = { "player", "target", "targettarget", "focus", "focustarget", "pet" }
	for index, kind in ipairs(kinds) do
		local left, bottom, right, top = Plate(units[kind])
		True(left >= -682.5 + 12 and right <= 682.5 - 12, kind .. " is on the screen")
		True(bottom >= -384 and top <= 384, kind .. " is on the screen, top to bottom")
		for other = index + 1, #kinds do
			local l, b, r, t = Plate(units[kinds[other]])
			True(right + 6 <= l or r + 6 <= left or top + 6 <= b or t + 6 <= bottom, kind .. " and " .. kinds[other] .. " stand apart")
		end
	end
	-- The party's column, with its buffs above, its cast bars below and its debuffs beside,
	-- keeps clear of the single frames as well.
	local party = units.party
	local between = ns.Group.Gaps(party)
	local partyLeft, partyTop = party.x, party.y + (3 + party.auraSize) * party.scale
	local partyRight = party.x + (party.width + 4 + party.debuffs * (party.auraSize + 2)) * party.scale
	local partyBottom = party.y - (4 * party.height + 3 * between + party.castHeight + 3) * party.scale
	True(partyTop <= 384 and partyBottom >= -384 and partyLeft >= -682.5 + 12, "the party is on the screen")
	for _, kind in ipairs(kinds) do
		local l, b, r, t = Plate(units[kind])
		-- What stands above a single frame (a row of icons) and below it (a cast bar) is its as well.
		t = t + (units[kind].debuffs > 0 and (3 + units[kind].auraSize) * units[kind].scale or 0)
		b = b - (units[kind].castbar and (units[kind].castHeight + 3) * units[kind].scale or 0)
		True(partyRight + 4 <= l or r + 4 <= partyLeft or partyTop + 4 <= b or t + 4 <= partyBottom, "the party and the " .. kind .. " frame stand apart")
	end
end)

Test("each character remembers its profile through its own saved file", function()
	PugUnitFramesDB = { profiles = { Healer = { fontSize = 14 }, Default = {} } }
	PugUnitFramesCharDB = { profile = "Healer" }
	local ns = Login()
	Equal("Healer", ns.profileName)
	Equal(14, ns.db.fontSize)
	True(ns.Profiles.Switch("Default"))
	Equal("Default", PugUnitFramesCharDB.profile)
	Equal(11, ns.db.fontSize)
	False(ns.Profiles.Switch("Nobody"), "a profile that is not there")
end)

Test("a profile goes out as text and comes back the same", function()
	local ns = Login()
	ns.db.theme = "night"
	ns.db.units.raid.perColumn = 8
	ns.db.hide.pet = false
	local text = ns.Profiles.Export(ns.db)
	Equal("PUGUF3:", text:sub(1, 7))
	local copy = ns.Profiles.Import("  " .. text:sub(1, 40) .. "\n" .. text:sub(41) .. "  ")
	True(copy, "read back, spaces and line breaks and all")
	Equal("night", copy.theme)
	Equal(8, copy.units.raid.perColumn)
	Equal(false, copy.hide.pet)
	Equal(ns.db.units.player.width, copy.units.player.width)
end)

Test("text that is not a profile is turned away with a reason, and changes nothing", function()
	local ns = Login()
	local before = ns.Profiles.Export(ns.db)
	local function Refused(text)
		local settings, why = ns.Profiles.Import(text)
		Equal(nil, settings)
		True(type(why) == "string" and #why > 0, "a reason")
	end
	Refused(nil)
	Refused("")
	Refused("hello there")
	Refused("PUGUF3:not base64 at all!")
	Refused("PUGUF3:abcd")                               -- decodes, but is not packed data
	Refused("PUGUF3:" .. C_EncodingUtil.EncodeBase64("Z{{{")) -- unpacks, but is not a table
	Refused("PUGUF3:" .. C_EncodingUtil.EncodeBase64("Z12"))  -- a number, not settings
	Refused("PUGUF3:" .. ("ab"):rep(40000))
	Refused("PUGUF1:not base64 at all!")                 -- the older marks are read, and checked the same
	Refused("PUGUF2:not base64 at all!")
	Refused("PUGUF4:abcd")                               -- a mark this version does not know
	Equal(before, ns.Profiles.Export(ns.db))
	Equal(0, #M.luaErrors, "being handed rubbish is not an error in the addon")
end)

Test("an imported profile is checked like a saved one", function()
	local ns = Login()
	local hostile = { theme = "night", fontSize = 500, units = { player = { width = -5, healthText = "everything" }, raid = 7 }, payload = { 1, 2, 3 } }
	local text = "PUGUF3:" .. C_EncodingUtil.EncodeBase64(C_EncodingUtil.CompressString(C_EncodingUtil.SerializeCBOR(hostile)))
	local settings = ns.Profiles.Import(text)
	Equal("night", settings.theme)
	Equal(11, settings.fontSize)
	Equal(232, settings.units.player.width)
	Equal("value", settings.units.player.healthText, "what is not a setting's value becomes what the setting starts as")
	Equal(5, settings.units.raid.perColumn)
	Equal(nil, settings.payload)
end)

Test("the profile window copies settings out and brings pasted ones in as a new profile", function()
	local ns = Login()
	ns.db.theme = "hearth"
	SlashCmdList.PUGUNITFRAMES("profile")
	local window = PugUnitFramesProfileWindow
	True(window:IsShown())
	local exported = window.edit:GetText()
	True(window.edit.highlighted, "selected, ready to copy")

	ns.db.theme = "slate"
	window.edit:SetText(exported)
	ns.Profiles.ImportFromWindow()
	False(window:IsShown())
	Equal("Imported", ns.profileName)
	Equal("hearth", ns.db.theme)
	Equal("slate", ns.saved.profiles.Default.theme, "the old profile is untouched")

	SlashCmdList.PUGUNITFRAMES("profile")
	window.edit:SetText("rubbish")
	ns.Profiles.ImportFromWindow()
	True(window:IsShown(), "stays open so the text can be fixed")
	Equal("Imported", ns.profileName)
end)

Test("profiles can be copied and deleted, down to the last one", function()
	local ns = Login()
	local copy = ns.Profiles.Copy()
	Equal("Profile", copy)
	Equal("Profile 2", ns.Profiles.Copy(), "a name in use gets a number")
	True(ns.Profiles.DeleteCurrent())
	Equal("Default", ns.profileName, "deleting moves to another profile")
	True(ns.Profiles.DeleteCurrent())
	Equal("Profile", ns.profileName)
	Equal(1, #ns.GetProfileNames())
	False(ns.Profiles.DeleteCurrent(), "the last one stays")
	Equal("Profile", PugUnitFramesCharDB.profile)
end)

---------------------------------------------------------------------------
-- Options and commands
---------------------------------------------------------------------------
Test("the general page builds and its controls change the settings", function()
	local ns = Login()
	ns.Options.Open()
	local page = ns.Options.pages.general
	True(page.panel, "built when first shown")
	True(#page.controls >= 7 + 7, "a control per look setting and per frame of the game's")
	page.lock:Click()
	False(ns.db.locked, "the lock button unlocks")
	Equal(ns.L["Lock frames"], page.lock:GetText())
	page.lock:Click()
	True(ns.db.locked)
	page.hideAll:SetChecked(true)
	page.hideAll:Click()
	True(ns.db.hideAll, "the game's frames stay hidden also where ours is off")
	Equal(0, #ns.GetProblems())
end)

Test("the frames page shows each kind of frame the controls it has, and they work", function()
	local ns = Login()
	Settings.OpenToCategory(ns.Options.framesCategory:GetID())
	local page = ns.Options.pages.frames
	True(page.panel)
	True(page.controls.width:IsShown())
	False(page.controls.perColumn:IsShown(), "the player's frame has no columns")

	-- A stepper is a row with a minus and a plus button.
	local cfg = ns.db.units.player
	local width = cfg.width
	page.controls.width.children[2]:Click()
	Equal(width + 2, cfg.width, "plus")
	Equal(width + 2, PugUnitFrames_player:GetWidth(), "and the frame follows")
	page.controls.width.children[1]:Click()
	page.controls.width.children[1]:Click()
	Equal(width - 2, cfg.width, "minus")
	cfg.width = 500
	page.controls.width.children[2]:Click()
	Equal(500, cfg.width, "not past the most it may be")

	-- A choice is a row with one button: left click forward, right click back.
	Equal("class", cfg.color)
	page.controls.color.children[1]:Click("LeftButton")
	Equal("reaction", cfg.color)
	page.controls.color.children[1]:Click("RightButton")
	page.controls.color.children[1]:Click("RightButton")
	Equal("plain", cfg.color, "round the end")

	page.controls.castbar:SetChecked(false)
	page.controls.castbar:Click()
	Equal(false, cfg.castbar)

	page.tabs.raid:Click()
	True(page.controls.perColumn:IsShown(), "the raid has columns")
	False(page.controls.castbar:IsShown(), "and no cast bars")
	page.controls.perColumn.children[2]:Click()
	Equal(6, ns.db.units.raid.perColumn)

	-- A frame's settings come a section at a time.
	False(page.controls.color:IsShown(), "the bars' settings are on another section")
	page.sections.bars:Click()
	True(page.controls.color:IsShown())
	True(page.controls.absorbs:IsShown())
	False(page.controls.perColumn:IsShown())
	page.sections.icons:Click()
	True(page.controls.myBuffs:IsShown())
	True(page.controls.buffSide:IsShown(), "buffs and debuffs each have their side")
	True(page.controls.debuffSide:IsShown())
	False(page.controls.color:IsShown())
	page.sections.marks:Click()
	True(page.controls.leader:IsShown(), "the leader's mark, the role and the flag each have a switch")
	True(page.controls.role:IsShown())
	True(page.controls.pvp:IsShown())
	False(page.controls.quest:IsShown(), "raid members are not quest creatures")
	page.tabs.target:Click()
	True(page.controls.quest:IsShown())
	True(page.controls.elite:IsShown())
	page.controls.elite:SetChecked(false)
	page.controls.elite:Click()
	Equal(false, ns.db.units.target.elite)
	-- Green or red by whether a cast can be interrupted: a switch on the bars of a frame that has a cast bar.
	page.sections.bars:Click()
	True(page.controls.castLocked:IsShown(), "on the target")
	True(ns.db.units.target.castLocked)
	page.controls.castLocked:SetChecked(false)
	page.controls.castLocked:Click()
	Equal(false, ns.db.units.target.castLocked, "switched off with a click")
	page.tabs.raid:Click()
	False(page.controls.castLocked:IsShown(), "and none on the raid, which has no cast bars")
	-- The raid's own: the party frames step aside in a raid; and the in-combat mark's switch.
	page.sections.frame:Click()
	True(page.controls.hideParty:IsShown(), "on the raid")
	page.controls.hideParty:SetChecked(false)
	page.controls.hideParty:Click()
	Equal(false, ns.db.units.raid.hideParty)
	page.sections.marks:Click()
	True(page.controls.combat:IsShown(), "the in-combat mark has its switch")
	page.controls.combat:SetChecked(false)
	page.controls.combat:Click()
	Equal(false, ns.db.units.raid.combat)
	page.tabs.party:Click()
	page.sections.frame:Click()
	False(page.controls.hideParty:IsShown(), "the party has no such setting: it is the raid frames that take its place")
	-- The party's own: where the player stands among them, and the colours of the parts played.
	True(page.controls.ownPlace:IsShown(), "the player's place, on the party")
	Equal("first", ns.db.units.party.ownPlace)
	page.controls.ownPlace.children[1]:Click()
	Equal("last", ns.db.units.party.ownPlace, "a click moves to the next choice")
	page.sections.bars:Click()
	True(page.controls.roleColor:IsShown(), "a tank's and a healer's colour")
	page.controls.roleColor:SetChecked(true)
	page.controls.roleColor:Click()
	Equal(true, ns.db.units.party.roleColor)
	page.tabs.player:Click()
	False(page.controls.roleColor:IsShown(), "not on a frame for one unit")
	page.sections.frame:Click()
	False(page.controls.ownPlace:IsShown())
	-- Every setting is on exactly one section.
	local seen = {}
	for _, section in ipairs(ns.Defaults.UNIT_SECTIONS) do
		for _, key in ipairs(section.keys) do
			False(seen[key], key .. " is listed twice")
			seen[key] = true
			True(ns.Defaults.UNIT_SPEC[key], key .. " is a setting")
		end
	end
	for key in pairs(ns.Defaults.UNIT_SPEC) do
		True(seen[key] or key == "x" or key == "y", key .. " has no section")
	end
	Equal(0, #ns.GetProblems())
end)

Test("a copy left behind under the addon's old name is pointed out at login", function()
	Login()
	False(Printed("FreeUnitFrames folder"), "nothing to say when the old copy is gone")
end)

Test("with the old copy still installed, login says to delete it", function()
	M.loadedAddOns.FreeUnitFrames = true
	Login()
	True(Printed("Delete the FreeUnitFrames folder"), "said in chat")
end)

Test("every command answers", function()
	local ns = Login()
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed(ns.L["No errors recorded."]))
	True(Printed(ns.L["Sealed values"]))
	SlashCmdList.PUGUNITFRAMES("what")
	True(Printed("/pug unlock"), "anything unknown lists the commands")
	SlashCmdList.PUGUNITFRAMES("")
	Equal(ns.Options.category, M.settings.opened, "bare /pug opens the options")

	ns.db.units.player.width = 300
	SlashCmdList.PUGUNITFRAMES("reset player")
	Equal(232, ns.db.units.player.width)
	Equal(232, PugUnitFrames_player:GetWidth())
	ns.db.theme, ns.db.units.target.height = "night", 90
	SlashCmdList.PUGUNITFRAMES("  RESET   All ")
	Equal("slate", ns.db.theme)
	Equal(46, ns.db.units.target.height)
	SlashCmdList.PUGUNITFRAMES("reset everything")
	True(Printed(ns.L["Reset what?"]))
end)

Test("the game's language decides the words", function()
	M.locale = "deDE"
	local ns = Login()
	Equal("Fenster sperren", ns.L["Lock frames"])
	Equal("Ziel des Ziels", ns.Defaults.Label("targettarget"))
	Equal("Ziel des Fokus", ns.Defaults.Label("focustarget"))
	Equal("no such text", ns.L["no such text"], "a text without a translation is shown as it is")
	ns.Options.Open()
	Settings.OpenToCategory(ns.Options.framesCategory:GetID())
	Equal(0, #ns.GetProblems())
end)

Test("the frame tooltip follows the setting", function()
	local ns = Login()
	local frame = PugUnitFrames_player
	frame:GetScript("OnEnter")(frame)
	Equal("player", M.tooltip.unit)
	frame:GetScript("OnLeave")(frame)
	ns.db.tooltips = "never"
	frame:GetScript("OnEnter")(frame)
	Equal(nil, M.tooltip.unit)
	ns.db.tooltips = "calm"
	frame:GetScript("OnEnter")(frame)
	Equal("player", M.tooltip.unit, "out of combat")
	frame:GetScript("OnLeave")(frame)
	M.SetCombat(true)
	frame:GetScript("OnEnter")(frame)
	Equal(nil, M.tooltip.unit, "not in combat")
end)

---------------------------------------------------------------------------
-- Looks and odd corners
---------------------------------------------------------------------------
---------------------------------------------------------------------------
-- The look: lettering, shadows, and the empty part of a bar
---------------------------------------------------------------------------
Test("the frames are lettered in the addon's own font, or the game's when the player says so", function()
	local ns = Login()
	local inter = ns.Style.FONTS.inter
	True(inter:find("PugUnitFrames\\Fonts\\Inter-SemiBold.ttf", 1, true), "the font is the addon's own file")
	Equal(inter, PugUnitFrames_player.texts.name.font[1], "name")
	Equal(inter, PugUnitFrames_player.texts.health.font[1], "numbers")
	Equal(inter, PugUnitFrames_player.cast.text.font[1], "cast bar")

	ns.db.font = "game"
	ns.Refresh()
	Equal(STANDARD_TEXT_FONT, PugUnitFrames_player.texts.name.font[1], "the game's font on request")
	Equal(0, #ns.GetProblems())
end)

Test("where the game's language is written in another script, its own font is used", function()
	M.locale = "koKR"
	local ns = Login()
	Equal("inter", ns.db.font, "the setting is left as it is")
	Equal(STANDARD_TEXT_FONT, PugUnitFrames_player.texts.name.font[1])
	Equal(0, #ns.GetProblems())
end)

local INTER = "Interface\\AddOns\\PugUnitFrames\\Fonts\\Inter-SemiBold.ttf"

Test("a font file the game does not take leaves every text in the game's font, at its own size, and is no error", function()
	M.unreadableFonts[INTER] = true
	local ns = Login()
	local name, health, cast = PugUnitFrames_player.texts.name, PugUnitFrames_player.texts.health, PugUnitFrames_player.cast.text
	Equal(STANDARD_TEXT_FONT, name.font[1], "every text still has a font")
	Equal(STANDARD_TEXT_FONT, health.font[1])
	Equal(STANDARD_TEXT_FONT, cast.font[1])
	local sizes = { name.font[2], health.font[2], cast.font[2] }
	local asked = M.fontTries[INTER]
	True(asked >= 1 and asked <= 12, "the game was asked once for each size and style of text, not once for each text")
	ns.Refresh()
	Equal(asked, M.fontTries[INTER], "its no holds for a change of a setting a moment later")
	Pass(12)
	Equal(2 * asked, M.fontTries[INTER], "one look back on its own, a little after the first refusal")
	Pass(700)
	Equal(2 * asked, M.fontTries[INTER], "and after that nothing asks on a timer")
	ns.Refresh()
	Equal(3 * asked, M.fontTries[INTER], "the next lettering asks again")
	Equal(0, #ns.GetProblems(), "a refusal is not an error of the addon's: none is recorded, at once or later")
	Equal(0, #M.luaErrors)
	local status = ns.Style.FontStatus()
	True(status:find("has not taken the addon's font file", 1, true), "/pug status says so")
	True(status:find("start it again", 1, true), "and what there is to do")
	True(status:find("(0/", 1, true), "on how many texts it stands")
	True(status:find("IsKnownFile: true", 1, true), "that the game knows the file")
	True(status:find("SetFont: false", 1, true), "and what it answered")

	-- Taken the next time the frames are laid out, whenever that is.
	local refreshes, refresh = 0, ns.Refresh
	ns.Refresh = function()
		refreshes = refreshes + 1
		return refresh()
	end
	M.unreadableFonts[INTER] = nil
	Pass(11)
	ns.Refresh()
	Pass(5)
	Equal(1, refreshes, "taken at a lettering of everything: nothing is left to be lettered again")
	Equal(INTER, name.font[1], "taken up when the game takes it")
	Equal(sizes[1], name.font[2], "at the sizes the texts had in the game's font")
	Equal(sizes[2], health.font[2])
	Equal(sizes[3], cast.font[2])
	Equal("the addon's own", ns.Style.FontStatus())
	Equal(0, #ns.GetProblems())
end)

Test("a font file this running game does not know is said to be that, and is no error either", function()
	M.unknownFiles[INTER] = true
	M.fontRefusal = "error" -- what this game does when given a file it does not know is not documented
	local ns = Login()
	Equal(STANDARD_TEXT_FONT, PugUnitFrames_player.texts.name.font[1])
	Equal(nil, M.fontTries[INTER], "so a file the game says it does not know is not offered to it at all")
	True(ns.Style.FontStatus():find("(0/0; IsKnownFile: false)", 1, true), "what an addon updated while the game ran looks like")
	Equal(0, #ns.GetProblems())
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Font: the game's own: the game has not taken the addon's font file."), "in /pug status")
	True(Printed("close the game completely and start it again"))
	True(Printed("No errors recorded."))
end)

Test("a client that cannot be asked about files, and one that answers nothing for a font it takes", function()
	C_UIFileAsset = nil
	M.quietFonts = true
	local ns = Login()
	Equal(INTER, PugUnitFrames_player.texts.name.font[1], "the text has the font, and that is what counts")
	Equal("the addon's own", ns.Style.FontStatus())
	M.unreadableFonts[INTER] = true
	M.fontRefusal = "nothing"
	ns.Refresh()
	Equal(STANDARD_TEXT_FONT, PugUnitFrames_player.texts.name.font[1], "refused without a word: the game's font stays")
	local status = ns.Style.FontStatus()
	True(status:find("IsKnownFile: ?", 1, true), "nobody to ask")
	True(status:find("SetFont: nil", 1, true), "and no answer")
	Equal(0, #ns.GetProblems())
end)

Test("a client that takes a text's font away when it refuses one: the text gets the game's back", function()
	M.unreadableFonts[INTER] = true
	M.fontRefusal = "drop"
	local ns = Login()
	local player = PugUnitFrames_player
	Equal(STANDARD_TEXT_FONT, player.texts.name.font[1], "or the next thing written on it would be an error")
	Equal(STANDARD_TEXT_FONT, player.cast.text.font[1])
	Target(HOGGER)
	Cast("target", { name = "Fireball", icon = 135812, start = M.now, length = 2.5, id = 7 })
	M.Fire("UNIT_HEALTH", "player")
	Equal(0, #M.luaErrors, "names, numbers and spells are written as ever")
	Equal(0, #ns.GetProblems())
	True(ns.Style.FontStatus():find("(0/", 1, true), "and no text is counted as carrying the addon's font")
end)

Test("the game's own answer is believed: a text is not asked which font it holds", function()
	M.fontsUnnamed = true -- GetFont answers nothing, whatever a text holds
	local ns = Login()
	local name = PugUnitFrames_player.texts.name
	Equal(INTER, name.font[1], "the game said yes, so the text has it")
	Equal("the addon's own", ns.Style.FontStatus(), "and is counted so")
	Equal(0, #ns.GetProblems())
	-- Refused, by the same client: the game's font, and counted so.
	M.unreadableFonts[INTER] = true
	ns.Refresh()
	Equal(STANDARD_TEXT_FONT, name.font[1])
	True(ns.Style.FontStatus():find("(0/", 1, true))
	True(ns.Style.FontStatus():find("SetFont: false", 1, true))
	Equal(0, #ns.GetProblems())
end)

Test("a font the game takes after having refused it goes on every text, not only on those lettered since", function()
	M.unreadableFonts[INTER] = true
	local ns = Login()
	local name = PugUnitFrames_player.texts.name
	Equal(STANDARD_TEXT_FONT, name.font[1])
	Pass(30)
	M.unreadableFonts[INTER] = nil
	-- One frame is laid out again (as a group member's is when the group changes): the game
	-- says yes this time.
	Target(HOGGER)
	ns.Frame.Layout(PugUnitFrames_target)
	Equal(INTER, PugUnitFrames_target.texts.name.font[1], "a frame lettered now has the font")
	Equal(STANDARD_TEXT_FONT, name.font[1], "the player's, lettered earlier, not yet")
	True(ns.Style.FontStatus():find("but not on every text", 1, true))
	Pass(1)
	Equal(INTER, name.font[1], "a moment later everything has been lettered again")
	Equal(INTER, PugUnitFrames_player.texts.health.font[1])
	Equal("the addon's own", ns.Style.FontStatus())
	Equal(0, #ns.GetProblems())
	Equal(0, #M.blocked)
end)

Test("a client that raises an error over the font file hears of it once, and the file is left alone", function()
	M.unreadableFonts[INTER] = true
	M.fontRefusal = "error"
	local ns = Login()
	local player = PugUnitFrames_player
	Equal(STANDARD_TEXT_FONT, player.texts.name.font[1], "every text has the game's font")
	Equal(STANDARD_TEXT_FONT, player.texts.health.font[1])
	Equal(1, M.fontTries[INTER], "the game was given the file once")
	Equal(1, #ns.GetProblems(), "the error is kept for /pug status")
	Equal(1, #M.luaErrors, "and went to the game's error handler as any error does")
	ns.Refresh()
	ns.Refresh()
	Equal(1, M.fontTries[INTER], "and never again this session")
	Equal(1, ns.GetProblems()[1].count)
	True(ns.Style.FontStatus():find("SetFont: error", 1, true))
	-- Whichever text the error was over has a font again: everything is written as ever.
	Target(HOGGER)
	M.Fire("UNIT_HEALTH", "player")
	M.Fire("UNIT_NAME_UPDATE", "player")
	Cast("player", { name = "Heal", icon = 3, start = M.now, length = 2, id = 4 })
	Equal(1, #M.luaErrors, "everything else is drawn as ever")
	M.luaErrors = {} -- expected in this scenario
end)

Test("/pug status says which font the frames are lettered in", function()
	local ns = Login()
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Font: the addon's own."), "the addon's")
	ns.db.font = "game"
	ns.Refresh()
	M.printed = {}
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Font: the game's own."), "the game's, when that is what is asked for")
end)

Test("/pug status counts the texts when the game takes the font on some and not on others", function()
	local ns = Login()
	local name = PugUnitFrames_player.texts.name
	M.unreadableFonts[INTER] = true
	ns.Style.SetFont(name, 0)
	Equal(STANDARD_TEXT_FONT, name.font[1])
	local status = ns.Style.FontStatus()
	True(status:find("the addon's own, but not on every text", 1, true))
	False(status:find("(0/", 1, true), "the others still carry it")
end)

Test("a game that was only slow has its font on every text a little after login, with nothing done", function()
	M.unreadableFonts[INTER] = true
	local ns = Login()
	Pass(2)
	M.unreadableFonts[INTER] = nil -- refused for the first two seconds, and never again
	Equal(STANDARD_TEXT_FONT, PugUnitFrames_player.texts.name.font[1])
	Pass(10)
	Equal(INTER, PugUnitFrames_player.texts.name.font[1], "the one look back finds it")
	Equal(INTER, PugUnitFrames_player.texts.health.font[1])
	Equal("the addon's own", ns.Style.FontStatus())
	Equal(0, #ns.GetProblems())
end)

Test("a game that says yes and no by turns is left with what it has after three tries", function()
	M.unreadableFonts[INTER] = true
	local ns = Login()
	Pass(15) -- the look back is behind us
	local refreshes, refresh = 0, ns.Refresh
	ns.Refresh = function()
		refreshes = refreshes + 1
		return refresh()
	end
	Target(HOGGER)
	for round = 1, 6 do
		-- A yes on one frame after a no: everything is lettered again in a moment...
		M.unreadableFonts[INTER] = nil
		Pass(11)
		ns.Frame.Layout(PugUnitFrames_target)
		Equal(INTER, PugUnitFrames_target.texts.name.font[1])
		-- ...and by then the game says no again.
		M.unreadableFonts[INTER] = true
		Pass(11)
		ns.Frame.Layout(PugUnitFrames_target)
		Equal(math.min(round, 3), refreshes, "once for each late yes, three times at most")
	end
	Equal(0, #ns.GetProblems())
end)

Test("a client that says no and still has the text name the file: the no is what counts", function()
	M.unreadableFonts[INTER] = true
	M.fontRefusal = "named"
	local ns = Login()
	Equal(STANDARD_TEXT_FONT, PugUnitFrames_player.texts.name.font[1], "the game's font, given back")
	Equal(STANDARD_TEXT_FONT, PugUnitFrames_player.cast.text.font[1])
	local status = ns.Style.FontStatus()
	True(status:find("(0/", 1, true), "and no text counted as carrying the addon's")
	True(status:find("SetFont: false", 1, true))
	Equal(0, #ns.GetProblems())
end)

Test("a client that answers nothing is not taken at its word twice", function()
	M.quietFonts = true
	M.fickleFonts = true -- it takes the font, and the second time it is given it, takes every font away
	local ns = Login()
	local player = PugUnitFrames_player
	Equal(STANDARD_TEXT_FONT, player.texts.name.font[1], "the text is looked at again after the second laying, and has the game's font back")
	Equal(STANDARD_TEXT_FONT, player.texts.health.font[1])
	Equal(STANDARD_TEXT_FONT, player.cast.text.font[1])
	Target(HOGGER)
	M.Fire("UNIT_HEALTH", "player")
	Cast("player", { name = "Heal", icon = 3, start = M.now, length = 2, id = 4 })
	Equal(0, #M.luaErrors, "nothing is written on a text with no font")
	False(ns.Style.FontStatus() == "the addon's own", "and none is counted as carrying the addon's")
	Equal(0, #ns.GetProblems())
end)

Test("a refusal holds for texts of the same size and style, and for no others", function()
	M.refuseOutlined = true -- a game that takes the file for plain text and not for outlined text
	local ns = Login()
	local holder = CreateFrame("Frame")
	local plain, outlined, after = holder:CreateFontString(), holder:CreateFontString(), holder:CreateFontString()
	ns.Style.SetFont(plain, 0)
	ns.Style.SetFont(outlined, 0, true)
	ns.Style.SetFont(after, 0)
	Equal(INTER, plain.font[1])
	Equal(STANDARD_TEXT_FONT, outlined.font[1], "refused where the game refuses it")
	Equal("OUTLINE", outlined.font[3], "and outlined all the same")
	Equal(INTER, after.font[1], "a plain text right after is asked for itself, and has the font")
	local another = holder:CreateFontString()
	local asked = M.fontTries[INTER]
	ns.Style.SetFont(another, 0, true)
	Equal(asked, M.fontTries[INTER], "a second outlined text of that size is not asked about within ten seconds")
	Equal(STANDARD_TEXT_FONT, another.font[1])
	Equal(0, #ns.GetProblems())
end)

Test("an error over the font after texts have taken it: everything ends in the game's font", function()
	local ns = Login()
	local name = PugUnitFrames_player.texts.name
	Equal(INTER, name.font[1])
	M.unreadableFonts[INTER] = true
	M.fontRefusal = "error"
	Target(HOGGER)
	ns.Frame.Layout(PugUnitFrames_target) -- one frame is laid out, and the game raises an error over the file
	Equal(1, #M.luaErrors)
	Equal(INTER, name.font[1], "the player's frame still has the font for a moment")
	Pass(1)
	Equal(STANDARD_TEXT_FONT, name.font[1], "then everything is lettered again, in one font")
	Equal(STANDARD_TEXT_FONT, PugUnitFrames_player.texts.health.font[1])
	Equal(STANDARD_TEXT_FONT, PugUnitFrames_target.texts.name.font[1])
	local status = ns.Style.FontStatus()
	True(status:find("the game's own: the game has not taken", 1, true), "/pug status does not call it the addon's own")
	True(status:find("(0/0; IsKnownFile: true; SetFont: error)", 1, true))
	Equal(1, #M.luaErrors, "one error, raised once")
	M.luaErrors = {} -- expected in this scenario
end)

Test("/pug status does not call a refused font the addon's own while a fight holds the lettering back", function()
	M.unreadableFonts[INTER] = true
	local ns = Login()
	Pass(15)
	M.SetCombat(true)
	ns.db.fontSize = 12
	ns.Refresh() -- the count starts over, and the lettering waits for the fight to end
	local status = ns.Style.FontStatus()
	True(status:find("the game's own: the game has not taken", 1, true))
	True(status:find("(0/0; IsKnownFile: true; SetFont: false)", 1, true), "none lettered yet, and the game's last answer")
	M.SetCombat(false)
	True(ns.Style.FontStatus():find("(0/", 1, true))
	False(ns.Style.FontStatus():find("(0/0", 1, true), "lettered again when the fight ends")
	Equal(0, #ns.GetProblems())
end)

Test("a text that is no longer lettered is no longer counted", function()
	M.unreadableFonts[INTER] = true
	local ns = Login()
	True(ns.Style.FontStatus():find("(0/", 1, true))
	-- The player's cast bar is switched off: its text is not lettered again.
	ns.db.units.player.castbar = false
	M.unreadableFonts[INTER] = nil
	Pass(11)
	ns.Refresh()
	Equal(INTER, PugUnitFrames_player.texts.name.font[1])
	Equal(STANDARD_TEXT_FONT, PugUnitFrames_player.cast.text.font[1], "put away as it was")
	Equal("the addon's own", ns.Style.FontStatus(), "every text that is lettered carries it")
end)

Test("frames made when a fight ends are lettered as the game answers then", function()
	M.unreadableFonts[INTER] = true
	Player()
	M.SetCombat(true)
	local ns = Login()
	False(ns.IsBuilt(), "a login in the middle of a fight: no frames yet")
	Equal(nil, M.fontTries[INTER], "and no text to give a font to")
	Equal("the addon's own (0/0; IsKnownFile: true)", ns.Style.FontStatus(), "/pug status says that none has been lettered")
	M.unreadableFonts[INTER] = nil
	M.SetCombat(false)
	True(ns.IsBuilt())
	Equal(INTER, PugUnitFrames_player.texts.name.font[1])
	Equal("the addon's own", ns.Style.FontStatus())
	Equal(0, #ns.GetProblems())
end)

Test("the addon's font file is not asked for while the game's font is the one wanted", function()
	local ns = Login()
	ns.db.font = "game"
	ns.Refresh()
	Equal(STANDARD_TEXT_FONT, PugUnitFrames_player.texts.name.font[1])
	Equal("the game's own", ns.Style.FontStatus())
	local tries = M.fontTries[INTER]
	ns.Refresh()
	Equal(tries, M.fontTries[INTER])
	-- Asked for again, it is on every text again.
	ns.db.font = "inter"
	ns.Refresh()
	Equal(INTER, PugUnitFrames_player.texts.name.font[1])
	Equal(INTER, PugUnitFrames_player.texts.health.font[1])
	Equal("the addon's own", ns.Style.FontStatus())
	Equal(0, #ns.GetProblems())
end)

Test("the empty part of a health bar is the bar's own colour under a dark veil", function()
	local ns = Login()
	local bar = PugUnitFrames_player.health
	local paladin, tone = M.CLASS_COLORS.PALADIN, ns.Style.theme.tone
	Near(paladin[1] * tone, bar.barColor[1], "the bar")
	Near(paladin[1] * tone, bar.trough.vertex[1], "the empty part, red")
	Near(paladin[3] * tone, bar.trough.vertex[3], "the empty part, blue")
	Equal(ns.Style.texture, bar.trough.texture, "drawn with the bar's texture")
	Near(ns.Style.theme.shade, bar.veil.color[4], "the veil is as thick as the theme's shade")
	Equal(ns.Style.theme.veil[3], bar.veil.color[3], "and of the theme's own dark tone")
	True(bar.veil.sublevel > bar.trough.sublevel, "the veil lies over the colour")

	-- A colour the game seals cannot be darkened by arithmetic: it is handed to both as it came.
	Target({ name = "Echo", class = "DRUID", isPlayer = true, playerControlled = false, inGroup = false, reaction = 4 })
	local target = PugUnitFrames_target.health
	Sealed(target.trough.vertex[1], "a sealed colour reaches the empty part sealed")
	Near(M.CLASS_COLORS.DRUID[1], Value(target.trough.vertex[1]))

	ns.db.units.player.color = "health"
	ns.Refresh()
	Sealed(bar.trough.vertex[1], "colouring by health reaches it too")
	Near(Value(bar.barColor[2]), Value(bar.trough.vertex[2]), "the same colour as the bar")
end)

Test("someone dead or offline has a grey bar, whatever colour they had", function()
	local ns = Login()
	Party(2)
	local frame = PartyButton(ns, 1)
	M.units.party1.dead = true
	M.Fire("UNIT_HEALTH", "party1")
	Near(ns.Style.REACTION.gone[1] * ns.Style.theme.tone, frame.health.trough.vertex[1], "dead")
	M.units.party1.dead = false
	M.Fire("UNIT_HEALTH", "party1")
	Near(M.CLASS_COLORS.WARRIOR[1] * ns.Style.theme.tone, frame.health.trough.vertex[1], "alive again, class colour again")
end)

Test("the empty part of a power bar is its colour, darkened by the theme's shade", function()
	local ns = Login()
	local bar = PugUnitFrames_player.power
	local left = 1 - ns.Style.theme.shade
	Near(bar.barColor[1] * left, bar.trough.vertex[1], "red")
	Near(bar.barColor[3] * left, bar.trough.vertex[3], "blue")

	-- A theme can darken with a colour of its own: Night's empty bars lean blue.
	ns.db.theme = "night"
	ns.Refresh()
	local night = ns.Style.THEMES.night
	Near(bar.barColor[3] * (1 - night.shade) + night.veil[3] * night.shade, bar.trough.vertex[3], "under Night's veil")
	Equal(night.veil[3], PugUnitFrames_player.health.veil.color[3], "and the health bar wears the same veil")
end)

Test("every plate has a shadow under it, at the button's own level, and it can be switched off", function()
	local ns = Login()
	local frame = PugUnitFrames_player
	local shadow = frame.body.shadow
	Equal(9, #shadow.pieces, "nine pieces")
	True(shadow.holder:IsShown(), "shown")
	Equal(frame:GetFrameLevel(), shadow.holder:GetFrameLevel(), "under the threat outline and the plate")
	True(shadow.holder:GetFrameLevel() < frame.body:GetFrameLevel())
	Equal(frame, shadow.holder.parent, "a child of the unit button, beside the plate")
	for index, piece in ipairs(shadow.pieces) do
		True(piece.texture:find("Shadow", 1, true), "piece " .. index .. " is cut from the shadow picture")
		Near(ns.Style.theme.shadow, piece.alpha, "at the theme's strength")
	end
	-- The corner pieces reach past the plate by the same distance on every side, shifted down.
	local corner = shadow.pieces[1].anchors[1]
	Equal("TOPLEFT", corner[1])
	Equal(frame.body, corner[2])
	Equal(-ns.Frame.SHADOW_REACH, corner[4], "out to the left")
	Equal(ns.Frame.SHADOW_REACH - ns.Frame.SHADOW_DROP, corner[5], "up, less the drop")
	-- The cast bar's own shadow comes and goes with the cast bar.
	local cast = frame.cast
	False(cast:IsShown(), "no cast")
	False(cast.shadow.holder:IsShown(), "so no shadow of a cast bar")
	Cast("player", { name = "Heal", icon = 3, start = M.now, length = 2, id = 4 })
	True(cast.shadow.holder:IsShown(), "it comes with the cast bar")
	M.units.player.cast = nil
	M.Fire("UNIT_SPELLCAST_STOP", "player")
	False(cast.shadow.holder:IsShown(), "and goes with it")

	ns.db.shadows = false
	ns.Refresh()
	False(shadow.holder:IsShown(), "off")
	ns.db.shadows = true
	ns.Refresh()
	True(shadow.holder:IsShown(), "and on again")
	Equal(0, #ns.GetProblems())
end)

Test("a cast bar has a bright edge on the end of its fill, and loses it when interrupted", function()
	local ns = Login()
	local cast = PugUnitFrames_player.cast
	local spark = cast.spark
	Equal("ADD", spark.blend, "added to what is under it")
	Equal(cast.bar:GetStatusBarTexture(), spark.anchors[1][2], "pinned to the fill the game moves")
	Equal("TOPRIGHT", spark.anchors[1][3], "at its end")
	Cast("player", { name = "Heal", icon = 3, start = M.now, length = 2, id = 4 })
	True(spark:IsShown(), "while casting")
	local r = ns.Style.CAST[1] * ns.Style.theme.tone
	Near(r * (1 - ns.Style.theme.shade), cast.trough.vertex[1], "behind the fill, the cast colour darkened")
	M.units.player.cast = nil
	M.Fire("UNIT_SPELLCAST_INTERRUPTED", "player")
	False(spark:IsShown(), "an interrupted cast is a full red bar with no edge")
	M.Advance(1)
	Cast("player", { name = "Smite", icon = 4, start = M.now, length = 2, id = 6 })
	True(spark:IsShown(), "and the next cast has it again")
end)

Test("every theme, texture and text setting can be put on", function()
	local ns = Login()
	Target(WithAuras(HOGGER, AURAS))
	for _, theme in ipairs(ns.Style.THEME_ORDER) do
		for _, texture in ipairs(ns.Style.TEXTURE_ORDER) do
			ns.db.theme, ns.db.texture = theme, texture
			ns.db.outline = not ns.db.outline
			ns.db.shadows = not ns.db.shadows
			ns.db.font = ns.db.font == "inter" and "game" or "inter"
			ns.Refresh()
			Equal(ns.Style.TEXTURES[texture], PugUnitFrames_player.health.barTexture.texture)
		end
	end
	Equal(0, #ns.GetProblems())
end)

Test("every optional part can be switched on, on every frame, and off again", function()
	local ns = Login("SHAMAN")
	Party(2)
	Target(WithAuras(HOGGER, AURAS))
	M.SetUnit("targettarget", Friend(9))
	M.SetUnit("focus", HOGGER)
	M.SetUnit("pet", { name = "Wolf", playerControlled = true, reaction = 5 })
	M.UpdateUnitWatch()
	for _, kind in ipairs(ns.Defaults.KINDS) do
		local cfg = ns.db.units[kind]
		for _, pass in ipairs({ "last", "first" }) do
			for key, spec in pairs(ns.Defaults.UNIT_SPEC) do
				if cfg[key] ~= nil and key ~= "enabled" then
					if spec.type == "bool" then
						cfg[key] = pass == "last"
					elseif spec.type == "choice" then
						cfg[key] = spec.choices[pass == "last" and #spec.choices or 1]
					elseif key == "buffs" or key == "debuffs" then
						cfg[key] = pass == "last" and 8 or 0
					end
				end
			end
			ns.Refresh()
			M.Advance(0.3)
		end
	end
	Equal(0, #ns.GetProblems())
	Equal(0, #M.blocked)
end)

Test("the target's target, which sends no events, is looked at again a few times a second", function()
	Login()
	Target(HOGGER)
	M.SetUnit("targettarget", Friend(1, { health = 900, healthMax = 1000 }))
	M.UpdateUnitWatch()
	local frame = PugUnitFrames_targettarget
	True(frame:IsShown())
	Equal(900, Value(frame.health.value))
	M.units.targettarget.health = 400
	M.Advance(0.1)
	Equal(900, Value(frame.health.value), "not yet")
	M.Advance(0.2)
	Equal(400, Value(frame.health.value), "now")
end)

Test("a frame only hears about its own unit", function()
	local ns = Login()
	Party(2)
	local first, second = PartyButton(ns, 1), PartyButton(ns, 2)
	M.units.party1.health, M.units.party2.health = 111, 222
	M.Fire("UNIT_HEALTH", "party2")
	Equal(2000, Value(first.health.value), "the other member's frame did not redraw")
	Equal(222, Value(second.health.value))
end)

Test("an error in one part of a frame is reported and does not stop the others", function()
	local ns = Login()
	ns.Elements.Power.Update = function()
		error("the power bar broke")
	end
	M.units.player.health = 50
	ns.Frame.RefreshAll()
	Equal(50, Value(PugUnitFrames_player.health.value), "health still drawn")
	Equal(1, #ns.GetProblems(), "kept for /pug status")
	True(ns.GetProblems()[1].text:find("the power bar broke", 1, true))
	True(Printed("/pug status"), "said once in chat")
	Equal(1, #M.luaErrors, "and handed to the game's own error handler, not swallowed")
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("the power bar broke"))

	ns.Frame.RefreshAll()
	Equal(1, #ns.GetProblems(), "the same error is counted, not listed again")
	Equal(2, ns.GetProblems()[1].count)
	M.luaErrors = {} -- expected in this scenario
end)

Test("an element that cannot be laid out is left out, and the rest of the frame stands", function()
	local ns = Login()
	Party(2)
	local marks = ns.Elements.Marks
	local layout = marks.Layout
	marks.Layout = function()
		error("the marks will not lay out")
	end
	ns.db.units.player.width = 250
	ns.db.units.party.castbar = true
	ns.Refresh()
	local problems = ns.GetProblems()
	Equal(1, #problems, "reported, once for all the frames")
	True(problems[1].text:find("the marks will not lay out", 1, true))
	local player, member = PugUnitFrames_player, PartyButton(ns, 1)
	Equal(250, player:GetWidth(), "the frame took its new size")
	False(player.active.Marks, "without the element that failed")
	True(player.active.Health and player.active.Texts and player.active.CastBar, "and with every other")
	True(player.listeners.UNIT_HEALTH, "it still listens")
	-- The group is laid out as well, and what was switched on there works.
	True(member.active.CastBar, "the party's new cast bars are there")
	M.units.party1.cast = { name = "Smite", icon = 4, start = M.now, length = 2, id = 5 }
	M.Fire("UNIT_SPELLCAST_START", "party1")
	True(member.cast:IsShown(), "and come up")
	M.units.player.health = 50
	M.Fire("UNIT_HEALTH", "player")
	Equal(50, Value(player.health.value), "health is drawn as before")

	marks.Layout = layout
	ns.Refresh()
	True(player.active.Marks, "mended, the element is back")
	True(#M.luaErrors >= 1, "the errors went to the game's own handler, not into a drawer")
	M.luaErrors = {} -- expected in this scenario
end)

Test("an element that cannot be made is tried once, not at every layout", function()
	local ns = Login()
	local cast = ns.Elements.CastBar
	local made = 0
	local create = cast.Create
	cast.Create = function()
		made = made + 1
		error("the cast bar will not be made")
	end
	ns.db.units.pet.castbar = true -- a frame that had no cast bar yet
	ns.Refresh()
	ns.Refresh()
	ns.Refresh()
	Equal(1, made, "once")
	Equal(1, #ns.GetProblems(), "and reported once")
	Equal(1, ns.GetProblems()[1].count)
	False(PugUnitFrames_pet.active.CastBar, "the frame goes without it")
	True(PugUnitFrames_pet.active.Health, "and has everything else")
	cast.Create = create
	M.luaErrors = {} -- expected in this scenario
end)

Test("a single frame that cannot be placed does not keep the party from being laid out", function()
	local ns = Login()
	Party(2)
	local place = PugUnitFrames_focus.SetScale
	PugUnitFrames_focus.SetScale = function()
		error("the focus frame will not be placed")
	end
	ns.db.units.party.width = 180
	ns.Refresh()
	Equal(180, PartyButton(ns, 1):GetWidth(), "the party took its new width")
	Equal(1, #ns.GetProblems(), "and the failure is on the list")
	True(ns.GetProblems()[1].text:find("the focus frame will not be placed", 1, true))
	PugUnitFrames_focus.SetScale = place
	M.luaErrors = {} -- expected in this scenario
end)

Test("a refused call is kept with the errors", function()
	local ns = Login()
	M.Fire("ADDON_ACTION_BLOCKED", "PugUnitFrames", "Frame:SetPoint()")
	M.Fire("ADDON_ACTION_BLOCKED", "SomeoneElse", "Frame:Hide()")
	Equal(1, #ns.GetProblems())
	True(ns.GetProblems()[1].text:find("SetPoint", 1, true))
end)

Test("portraits are drawn by the game for the unit on show", function()
	local ns = Login()
	local picture = PugUnitFrames_player.portrait
	True(picture and picture:IsShown(), "there from the start")
	Equal("player", picture.portraitOf)
	Equal("TOPLEFT", picture.anchors[1][1], "at the left end of the player's plate")
	True(PugUnitFrames_player.barLeft > 40, "the bars make room for it")
	ns.db.units.player.portrait = "none"
	ns.Refresh()
	False(picture:IsShown())
	Equal(PugUnitFrames_player.pixel, PugUnitFrames_player.barLeft, "and have the room back")

	Target(HOGGER)
	Party(1)
	Equal("TOPRIGHT", PugUnitFrames_target.portrait.anchors[1][1], "the target's at the right end, as the game has it")
	Equal("target", PugUnitFrames_target.portrait.portraitOf)
	Equal("party1", PartyButton(ns, 1).portrait.portraitOf, "party members have theirs")
	Equal(nil, PugUnitFrames_pet.portrait, "the small frames start without")
	Equal(nil, PugUnitFrames_targettarget.portrait)
end)

Test("a narrow frame with no health number still says that someone is dead", function()
	local ns = Login()
	Raid(3)
	local button = ns.Group.Get("raid"):GetAttribute("child2")
	Equal("Friend2", button.texts.name.text)
	M.units.raid2.dead = true
	M.Fire("UNIT_HEALTH", "raid2")
	Equal(ns.L["Dead"], button.texts.name.text)
	M.units.raid2.dead = false
	M.Fire("UNIT_HEALTH", "raid2")
	Equal("Friend2", button.texts.name.text, "and the name comes back")
end)

---------------------------------------------------------------------------
-- What players of unit frames ran into: clicks, pings, a controller's menu
---------------------------------------------------------------------------
Test("the game's target frame is set aside and not hidden, so that a controller's target menu has a frame to belong to", function()
	local ns = Login()
	local aside = TargetFrame.parent
	True(aside ~= UIParent and aside:IsVisible(), "it sits on a frame of ours that is on screen")
	Equal(0, aside.alpha, "see-through")
	True(aside.scale <= 0.001, "and far too small to be seen or to be in the mouse's way")
	Equal(nil, next(TargetFrame.events), "its events are gone like the others'")
	True(ns.Blizzard.IsAway("target"))
	True(ns.Blizzard.IsKept("target"))
	False(ns.Blizzard.IsKept("player"), "the others are hidden")
	False(TargetFrame:IsVisible(), "no target: not there")

	Target(HOGGER)
	True(TargetFrame:IsVisible(), "with a target it is there, which is what keeps its menu open")
	Equal(PugUnitFrames_target, TargetFrame.anchors[1][2], "beside ours, where its menu then opens")
	M.SetCombat(true)
	Target(nil)
	False(TargetFrame:IsVisible(), "the game hides it in a fight too")
	Target(HOGGER)
	True(TargetFrame:IsVisible())
	Equal(0, #M.blocked)
	Equal(0, #ns.GetProblems())
end)

Test("losing a target sounds once: by the game's frame when it was set aside", function()
	Login()
	Target(HOGGER)
	Target(nil)
	Equal(2, #M.sounds, "picked, lost")
	Equal(SOUNDKIT.INTERFACE_SOUND_LOST_TARGET_UNIT, M.sounds[2])
end)

Test("a target frame of the game's that may not be given a new parent is hidden like the rest, and we play its sound", function()
	TargetFrame.aspects[Enum.ForbiddenAspect.ChangeParent] = true
	local ns = Login()
	False(ns.Blizzard.IsKept("target"))
	True(ns.Blizzard.IsAway("target"))
	Equal(UIParent, TargetFrame.parent, "left where it was")
	Target(HOGGER)
	False(TargetFrame:IsShown())
	Target(nil)
	Equal(SOUNDKIT.INTERFACE_SOUND_LOST_TARGET_UNIT, M.sounds[2], "ours")
	Equal(2, #M.sounds)
	Equal(0, #ns.GetProblems())
end)

Test("the game's frames can stay hidden also where ours is switched off", function()
	PugUnitFramesDB = { profiles = { Default = { hideAll = true, units = { player = { enabled = false } } } } }
	local ns = Login()
	False(PugUnitFrames_player:IsShown(), "ours is off")
	False(PlayerFrame:IsShown(), "and the game's does not come back for it")
	True(PlayerCastingBarFrame:IsShown(), "the game's cast bar stays: with ours off it is the only one")
	False(ns.Blizzard.NeedsReload())
end)

Test("a click with Shift, Ctrl or Alt held targets too, where the game alone would do nothing", function()
	local ns = Login()
	Target(HOGGER)
	M.Press(PugUnitFrames_target, "LeftButton")
	Equal("target", M.clicked.action, "a plain click targets directly")
	for _, held in ipairs({ "shift-", "ctrl-", "alt-" }) do
		M.Press(PugUnitFrames_target, "LeftButton", held)
		True(M.clicked, held .. "click does something")
		Equal("macro", M.clicked.action)
		Equal("/target [@mouseover,exists]", M.clicked.macro, "the unit under the mouse is the frame's")
	end
	M.Press(PugUnitFrames_target, "RightButton")
	Equal("togglemenu", M.clicked.action, "a plain right click opens the menu")
	M.Press(PugUnitFrames_target, "RightButton", "ctrl-")
	Equal(nil, M.clicked, "with a key held the game does not open it, and nothing else happens")

	Party(2)
	local button = PartyButton(ns, 2)
	M.Press(button, "LeftButton")
	Equal("target", M.clicked.action)
	Equal("party2", M.clicked.unit)
	M.Press(button, "LeftButton", "shift-")
	Equal("macro", M.clicked.action, "the members' buttons, which the game makes, do the same")
end)

Test("the game's ping key over a frame pings the frame's unit", function()
	local ns = Login()
	Party(1)
	Equal("Player-4444-Uther", M.PingOver(PugUnitFrames_player))
	Equal("Player-4444-Friend1", M.PingOver(PartyButton(ns, 1)), "a member's button, made by the game in or out of a fight")
	Target(HOGGER)
	True(IsSealed(M.PingOver(PugUnitFrames_target)), "a creature's identity stays sealed on the way: we never see it")
	Equal(0, #ns.GetProblems())
end)

---------------------------------------------------------------------------
-- Casts, power and health
---------------------------------------------------------------------------
Test("a cast the game never ends is unseen once its time is up, and put away when the unit is plainly not casting", function()
	Login()
	Target(HOGGER)
	local cast = PugUnitFrames_target.cast
	Cast("target", { name = "Aimed Shot", icon = 5, start = M.now, length = 3, id = 7 })
	True(cast:IsShown())
	M.Advance(1)
	Sealed(cast.alpha, "how long another unit's cast has left is sealed")
	Equal(1, Value(cast.alpha), "still running")
	Equal(1, Value(cast.shadow.holder.alpha), "its shadow with it")
	-- The cast is over and the game sends no word of it.
	M.Advance(2.5)
	Equal(0, Value(cast.alpha), "unseen")
	Equal(0, Value(cast.shadow.holder.alpha))
	M.units.target.cast = nil
	M.Advance(0.3)
	False(cast:IsShown(), "and put away")

	Cast("target", { name = "Shoot", icon = 6, start = M.now, length = 2, id = 8 })
	True(cast:IsShown())
	Equal(1, cast.alpha, "the next cast is drawn in full")
	Equal(0, #M.blocked)
end)

Test("the power number and the combo points move with every tick on the frames watched closely", function()
	local ns = Login("ROGUE")
	Target(HOGGER)
	M.units.player.power = 2500
	M.Fire("UNIT_POWER_FREQUENT", "player")
	Equal("2,500", Value(PugUnitFrames_player.texts.power.text))
	M.comboPoints = 2
	M.Fire("UNIT_POWER_FREQUENT", "player")
	Equal(2, Value(PugUnitFrames_target.points.bars[1].value))
	Party(1)
	False(PartyButton(ns, 1):IsEventRegistered("UNIT_POWER_FREQUENT"), "group frames are spared the stream")
end)

Test("a creature with no power to show has no power bar, and its health bar takes the room", function()
	local ns = Login()
	local frame = PugUnitFrames_target
	local function Bottom()
		return frame.health.anchors[2][5]
	end
	Target({ name = "Wizard", reaction = 2, canAttack = true, power = 50, powerMax = 100 })
	True(frame.power:IsShown(), "a creature with mana keeps its bar: how much it has is sealed, so it may have some")
	Equal(ns.db.units.target.powerHeight + 2, Bottom())

	-- Runs on rage, which a creature never gathers.
	Target({ name = "Brute", reaction = 2, canAttack = true, powerType = 1, powerToken = "RAGE", power = 0, powerMax = 100 })
	False(frame.power:IsShown())
	Equal(1, Bottom(), "the health bar reaches the plate's edge")
	Equal("", frame.texts.power.text, "and no number is written for it")

	-- Runs on mana in name only: the game says plainly that there is none.
	Target({ name = "Boar", reaction = 2, canAttack = true, powerless = true })
	False(frame.power:IsShown())

	-- A player who runs on rage has a bar worth watching.
	Target(Friend(1, { powerType = 1, powerToken = "RAGE", power = 30, powerMax = 100 }))
	True(frame.power:IsShown())
	Equal(ns.db.units.target.powerHeight + 2, Bottom())

	-- It changes in a fight too: the bars are not protected.
	M.SetCombat(true)
	Target({ name = "Brute", reaction = 2, canAttack = true, powerType = 1, powerToken = "RAGE", power = 0, powerMax = 100 })
	False(frame.power:IsShown())
	Equal(0, #M.blocked)
	M.SetCombat(false)

	ns.db.units.target.hideNoPower = false
	ns.Refresh()
	True(frame.power:IsShown(), "and it is a setting")
	Equal(ns.db.units.target.powerHeight + 2, Bottom())
end)

Test("a druid in a form keeps a strip of mana under the form's bar", function()
	Player("DRUID", { powerType = 1, powerToken = "RAGE", power = 20, powerMax = 100, mana = 900, manaMax = 1500 })
	local ns = Login()
	local strip = PugUnitFrames_player.power.mana
	True(strip:IsShown(), "bear form: rage on the bar, mana on the strip")
	Equal(900, Value(strip.value))
	Equal(1500, Value(strip.high))
	local _, _, blue = ns.Style.PowerColor("MANA")
	Near(blue, strip.barColor[3], "in mana's colour")
	Equal(20, Value(PugUnitFrames_player.power.value), "the bar itself is the form's")

	M.units.player.mana = 400
	M.Fire("UNIT_POWER_UPDATE", "player")
	Equal(400, Value(strip.value))

	-- Back in caster form the bar is mana and needs no strip.
	M.units.player.powerType, M.units.player.powerToken, M.units.player.power, M.units.player.powerMax = 0, "MANA", 400, 1500
	M.Fire("UNIT_DISPLAYPOWER", "player")
	False(strip:IsShown())
	Equal(nil, PugUnitFrames_target.power.mana, "only the player's frame has one")
end)

Test("a class with no mana has no mana strip", function()
	Player("WARRIOR", { powerType = 1, powerToken = "RAGE", power = 20, powerMax = 100 })
	Login()
	False(PugUnitFrames_player.power.mana:IsShown())
	True(PugUnitFrames_player.power:IsShown(), "the player's own bar is never put away")
end)

Test("someone else's kill is grey whatever colours the bar", function()
	PugUnitFramesDB = { profiles = { Default = { units = { target = { color = "health" } } } } }
	local ns = Login()
	local bar = PugUnitFrames_target.health
	local tapped = CopyTable(HOGGER)
	tapped.tapped = true
	Target(tapped)
	local r, g, b = ns.Style.Toned(ns.Style.REACTION.tapped)
	Near(r, bar.barColor[1])
	Near(g, bar.barColor[2])
	Near(b, bar.trough.vertex[3], "the empty part too")
	M.units.target.tapped = false
	M.Fire("UNIT_FACTION", "target")
	Sealed(bar.barColor[1], "free again, it is coloured by its health")
end)

-- Whether the cap on the end of a health bar is there to be seen. The cap is a small bar from
-- nought to one: it has to be shown, filled (there is a shield at all) and not see-through (the
-- shield does not all fit).
local function CapSeen(bar)
	local cap = bar.cap
	return cap:IsVisible() and Value(cap.alpha) > 0 and Value(cap.value) >= cap.high
end

Test("a shield is drawn as healing on its way is: after the health, as much of it as there is room for", function()
	local ns = Login() -- the player: 4000 of 5000 health
	local bar = PugUnitFrames_player.health
	local shield, cap = bar.shield, bar.cap
	True(shield:IsShown())
	Equal(0, Value(shield.value), "no shield, nothing drawn")
	False(CapSeen(bar), "and no cap on the bar")
	Equal(0, cap.low, "the cap is a bar from nought to one")
	Equal(1, cap.high)
	Equal(bar.heal.barTexture, shield.anchors[1][2], "it starts where the healing on its way ends")
	Equal("TOPLEFT", shield.anchors[1][1])
	Equal("TOPRIGHT", shield.anchors[1][3])

	M.units.player.absorb = 600
	M.Fire("UNIT_ABSORB_AMOUNT_CHANGED", "player")
	Sealed(shield.value, "the size of a shield is always sealed")
	Equal(600, Value(shield.value), "a shield smaller than what is missing is drawn whole")
	Equal(5000, Value(shield.high), "on the health bar's scale")
	Sealed(cap.alpha)
	Sealed(cap.value, "the cap is given the shield's size sealed, as the bar is")
	Equal(600, Value(cap.value), "the whole of it: any shield fills the cap")
	False(CapSeen(bar), "all of it fits: no cap")

	-- More shield than room: what fits is drawn, and the cap on the end of the bar says there is more.
	M.units.player.absorb = 1800
	M.Fire("UNIT_ABSORB_AMOUNT_CHANGED", "player")
	Equal(1000, Value(shield.value), "as much as the missing thousand has room for")
	True(CapSeen(bar), "the cap is lit")

	-- Healing on its way stands between the health and the shield and has its room first.
	M.units.player.incomingHeals = 700
	M.Fire("UNIT_HEAL_PREDICTION", "player")
	Equal(700, Value(bar.heal.value))
	Equal(300, Value(shield.value), "what the heal leaves")
	True(CapSeen(bar))

	-- At full health there is room for none of it: the cap alone shows the shield.
	M.units.player.health, M.units.player.incomingHeals = 5000, nil
	M.Fire("UNIT_HEALTH", "player")
	Equal(0, Value(shield.value))
	True(CapSeen(bar), "which is when a shield is usually cast")
	Equal("TOPRIGHT", cap.anchors[1][1], "on the end the bar fills towards")
	Near(ns.Style.ABSORB[1], cap.barColor[1], "in the shield's colour")
	Near(ns.Style.ABSORB[3], cap.barColor[3])
	True(cap.barColor[4] > 0.9)
	Equal(ns.Style.TEXTURES.flat, cap.barTexture.texture, "one even colour")
	Equal(nil, cap.barTexture.gradient, "with no fade on it: in the game a fade is drawn whatever alpha it is given")
	Equal(nil, cap.barTexture.alpha, "and no alpha of the texture's own either: it is the cap's, a frame's")
	Equal(4, cap:GetWidth(), "as wide as the gap the numbers keep from the bar's end, so that no digit stands on it")
	True(cap.level > shield.level, "over the shield and the healing")
	Equal(1, M.calculators, "one calculator serves every frame")

	M.units.player.dead = true
	M.Fire("UNIT_HEALTH", "player")
	Equal(0, shield.value, "nobody shields the dead")
	Equal(0, cap.alpha, "see-through")
	Equal(0, cap.value, "and empty")
	False(CapSeen(bar))
	M.units.player.dead = false

	ns.db.units.player.absorbs = false
	ns.Refresh()
	False(shield:IsShown())
	False(cap:IsShown())
	Equal(0, #ns.GetProblems())
end)

Test("no shield, no cap, whatever the game's calculator makes of someone at full health", function()
	M.clampedAtNought = true -- this one calls nothing in no room "more than fits"
	local ns = Login()
	local bar = PugUnitFrames_player.health
	M.units.player.health = 5000
	M.Fire("UNIT_HEALTH", "player")
	Equal(1, Value(bar.cap.alpha), "the calculator says there is more")
	Equal(0, Value(bar.cap.value), "of a shield that is not there")
	False(CapSeen(bar), "so the cap is empty, and nothing is seen")
	M.units.player.absorb = 1
	M.Fire("UNIT_ABSORB_AMOUNT_CHANGED", "player")
	True(CapSeen(bar), "the smallest shield fills it")
	M.units.player.absorb = nil
	M.Fire("UNIT_ABSORB_AMOUNT_CHANGED", "player")
	False(CapSeen(bar), "gone with the shield")
	Party(2)
	False(CapSeen(PartyButton(ns, 1).health), "nor on anyone else at rest")
	Equal(0, #ns.GetProblems())
end)

Test("a game that answers nothing about a unit's shields has none drawn", function()
	M.noAbsorbAnswer = true
	local ns = Login()
	local bar = PugUnitFrames_player.health
	M.units.player.absorb = 1800
	M.Fire("UNIT_ABSORB_AMOUNT_CHANGED", "player")
	Equal(0, Value(bar.cap.value), "nothing is taken for no shield")
	False(CapSeen(bar))
	Equal(0, #ns.GetProblems())
	Equal(0, #M.luaErrors)
end)

Test("a client without the shield calculator draws the whole shield and never a cap", function()
	CreateUnitHealPredictionCalculator = nil
	local ns = Login()
	local bar = PugUnitFrames_player.health
	M.units.player.absorb = 1800
	M.Fire("UNIT_ABSORB_AMOUNT_CHANGED", "player")
	Equal(1800, Value(bar.shield.value), "all of it, cut off where the health bar ends")
	Equal(0, bar.cap.value, "and nothing to say that it was")
	Equal(0, bar.cap.alpha)
	False(CapSeen(bar))
	Equal(0, #ns.GetProblems())
end)

Test("with healing on its way not drawn, the shield follows the health itself", function()
	local ns = Login()
	local cfg, bar = ns.db.units.player, PugUnitFrames_player.health
	cfg.heals = false
	ns.Refresh()
	Equal(bar.barTexture, bar.shield.anchors[1][2], "after the health")
	M.units.player.absorb, M.units.player.incomingHeals = 900, 700
	M.Fire("UNIT_ABSORB_AMOUNT_CHANGED", "player")
	Equal(900, Value(bar.shield.value), "and a heal that is not drawn takes none of its room")
	False(CapSeen(bar))
end)

Test("a shield on a party member and on a target is drawn the same way", function()
	local ns = Login()
	Party(1) -- Friend1: 2000 of 2500
	M.units.party1.absorb = 800
	M.Fire("UNIT_ABSORB_AMOUNT_CHANGED", "party1")
	local bar = PartyButton(ns, 1).health
	Equal(500, Value(bar.shield.value))
	True(CapSeen(bar))
	Target(HOGGER) -- 300 of 600, health and maximum both sealed
	M.units.target.absorb = 100
	M.Fire("UNIT_ABSORB_AMOUNT_CHANGED", "target")
	Equal(100, Value(PugUnitFrames_target.health.shield.value))
	False(CapSeen(PugUnitFrames_target.health))
	-- More shield than the creature has room for, and then it dies under it: an empty bar with
	-- no cap on its end.
	M.units.target.absorb = 900
	M.Fire("UNIT_ABSORB_AMOUNT_CHANGED", "target")
	True(CapSeen(PugUnitFrames_target.health), "lit while it lives")
	M.units.target.health, M.units.target.dead = 0, true
	M.Fire("UNIT_HEALTH", "target")
	False(CapSeen(PugUnitFrames_target.health), "a dead creature's bar has no cap")
	Equal(0, #ns.GetProblems())
end)

Test("bars can fill to the left or upwards, and a bar can be turned round", function()
	local ns = Login()
	local cfg, bar = ns.db.units.player, PugUnitFrames_player.health
	Equal("HORIZONTAL", bar.orientation)
	False(bar.reverseFill)
	Equal("TOPLEFT", bar.heal.anchors[1][1], "healing on its way starts where the health ends")
	Equal("TOPRIGHT", bar.heal.anchors[1][3])

	cfg.fill = "left"
	ns.Refresh()
	True(bar.reverseFill)
	True(bar.heal.reverseFill, "the healing runs the same way")
	Equal("TOPRIGHT", bar.heal.anchors[1][1])
	Equal("TOPLEFT", bar.heal.anchors[1][3], "from the other end of the fill")
	True(PugUnitFrames_player.power.reverseFill, "and so does the power bar")
	True(bar.shield.reverseFill, "and the shield after the healing")
	Equal("TOPRIGHT", bar.shield.anchors[1][1])
	Equal("TOPLEFT", bar.shield.anchors[1][3])
	Equal("TOPLEFT", bar.cap.anchors[1][1], "the cap is on the end the bar now fills towards")
	Equal("BOTTOMLEFT", bar.cap.anchors[2][1])

	cfg.fill = "up"
	ns.Refresh()
	Equal("VERTICAL", bar.orientation)
	Equal("VERTICAL", bar.heal.orientation)
	Equal("BOTTOMLEFT", bar.heal.anchors[1][1])
	Equal("VERTICAL", bar.shield.orientation)
	Equal("BOTTOMLEFT", bar.shield.anchors[1][1], "the shield above the healing")
	Equal("TOPLEFT", bar.cap.anchors[1][1], "and the cap along the top")
	Equal("TOPRIGHT", bar.cap.anchors[2][1])
	Equal(4, bar.cap:GetHeight())
	False(PugUnitFrames_player.power.reverseFill, "the power bar, a strip along the bottom, fills as ever")

	-- Turned round: a dark bar, and the class colour where health is missing.
	cfg.fill, cfg.invert = "right", true
	ns.Refresh()
	False(bar.veil:IsShown(), "the colour behind the bar is bare")
	local r, g, b = ns.Style.Readable(ns.Style.Toned(M.CLASS_COLORS.PALADIN))
	Near(r, bar.trough.vertex[1], "the class colour, behind")
	True(bar.barColor[1] < 0.25 and bar.barColor[2] < 0.25, "the bar itself dark")
	cfg.color = "health"
	ns.Refresh()
	Sealed(bar.trough.vertex[1], "by health as well, the sealed colour goes behind")
	True(type(bar.barColor[1]) == "number" and bar.barColor[1] < 0.25, "and the bar stays dark")
	Equal(0, #ns.GetProblems())
end)

Test("a rare creature is marked beside its level", function()
	Login()
	Target({ name = "Mazzranache", level = 9, reaction = 2, canAttack = true, classification = "rare" })
	Equal("9R", PugUnitFrames_target.texts.level.text)
	M.units.target.classification = "rareelite"
	M.Fire("UNIT_CLASSIFICATION_CHANGED", "target")
	Equal("9R+", PugUnitFrames_target.texts.level.text)
	Target(HOGGER)
	Equal("11+", PugUnitFrames_target.texts.level.text, "an elite as before")
end)

---------------------------------------------------------------------------
-- Marks, a pet's mood, the member targeted, fading
---------------------------------------------------------------------------
Test("a group member's part shows as a mark, and nobody's outside the group", function()
	local ns = Login()
	ns.db.units.party.role, ns.db.units.target.role = true, true
	ns.Refresh()
	Party(2)
	M.units.party1.role = "HEALER"
	M.Fire("PLAYER_ROLES_ASSIGNED")
	local first, second = PartyButton(ns, 1).marks.role, PartyButton(ns, 2).marks.role
	True(first:IsShown())
	True(first.texture:find("Mark-Healer", 1, true))
	False(second:IsShown(), "no part taken, no mark")
	M.units.party2.role = "TANK"
	M.Fire("GROUP_ROSTER_UPDATE")
	True(second.texture:find("Mark-Tank", 1, true))

	local stranger = Friend(7, { inGroup = false, playerControlled = false, role = "TANK" })
	Target(stranger)
	False(PugUnitFrames_target.marks.role:IsShown(), "sealed for someone outside the group: counted as none")
	Equal(0, #ns.GetProblems())
end)

Test("the party can be put in order of the parts its members play", function()
	local ns = Login()
	Party(3)
	M.units.party1.role, M.units.party2.role, M.units.party3.role = "DAMAGER", "TANK", "HEALER"
	ns.db.units.party.byRole = true
	ns.Refresh()
	Equal("party2", PartyButton(ns, 1).unit, "the tank first")
	Equal("party3", PartyButton(ns, 2).unit, "then the healer")
	Equal("party1", PartyButton(ns, 3).unit)
	ns.db.units.party.byRole = false
	ns.Refresh()
	Equal("party1", PartyButton(ns, 1).unit, "and back to the order they joined in")
end)

Test("someone marked for fighting other players carries a flag in their side's colour", function()
	local ns = Login()
	ns.db.units.player.pvp, ns.db.units.target.pvp = true, true
	ns.Refresh()
	local flag = PugUnitFrames_player.marks.pvp
	Equal(0, flag.alpha, "not marked, no flag")
	M.units.player.pvp, M.units.player.faction = true, "Alliance"
	M.Fire("UNIT_FACTION", "player")
	Equal(1, flag.alpha)
	True(flag.vertex[3] > flag.vertex[1], "blue for the Alliance")

	-- A guard: whether a creature is marked comes back sealed, and is drawn all the same.
	Target({ name = "Orgrimmar Grunt", reaction = 2, canAttack = true, pvp = true, faction = "Horde" })
	local theirs = PugUnitFrames_target.marks.pvp
	Sealed(theirs.alpha)
	Equal(1, Value(theirs.alpha))
	True(theirs.vertex[1] > theirs.vertex[3], "red for the Horde")

	M.units.target.freeForAll, M.units.target.faction = true, nil
	M.Fire("UNIT_FACTION", "target")
	Equal(1, theirs.alpha, "everyone's enemy")
	True(theirs.vertex[1] > 0.9 and theirs.vertex[2] > 0.6, "in amber")
end)

Test("a hunter sees how the pet feels beside its frame", function()
	Player("HUNTER")
	M.SetUnit("pet", { name = "Wolf", playerControlled = true, reaction = 5 })
	M.petHappiness = 1
	local ns = Login()
	local face = PugUnitFrames_pet.mood
	True(face:IsShown())
	True(face.texture:find("Mood-Unhappy", 1, true), "unhappy: time to feed it")
	M.petHappiness = 3
	M.Fire("UNIT_HAPPINESS", "pet")
	True(face.texture:find("Mood-Happy", 1, true))
	M.petHappiness = nil
	M.Fire("UNIT_PET", "player")
	False(face:IsShown(), "a pet without a mood has no face")
	ns.db.units.pet.happiness = false
	ns.Refresh()
	False(PugUnitFrames_pet.active.Mood)
end)

Test("only a hunter's pet frame has a mood", function()
	Player("WARLOCK")
	M.SetUnit("pet", { name = "Imp", playerControlled = true, reaction = 5 })
	M.petHappiness = 3
	Login()
	Equal(nil, PugUnitFrames_pet.mood)
end)

Test("the group member the player has targeted is outlined", function()
	local ns = Login()
	Party(2)
	local first, second = PartyButton(ns, 1).highlight, PartyButton(ns, 2).highlight
	Equal(0, first.alpha)
	Target(Friend(2))
	Equal(1, second.alpha, "the one targeted")
	Equal(0, first.alpha)
	M.sealComparisons = true
	Target(Friend(1))
	Sealed(first.alpha, "where the game seals the comparison it is drawn all the same")
	Equal(1, Value(first.alpha))
	Equal(0, Value(second.alpha))
	Equal(nil, PugUnitFrames_player.highlight, "single frames have no such line")
	ns.db.units.party.highlight = false
	ns.Refresh()
	False(first:IsShown())
end)

Test("every frame takes the overall opacity, and the player's frame can step back when nothing is going on", function()
	PugUnitFramesDB = { profiles = { Default = { alpha = 0.8, units = { player = { calm = 0.5 } } } } }
	local ns = Login()
	local frame = PugUnitFrames_player
	Near(0.4, frame.alpha, "no fight, no target: the overall opacity, faded")
	Target(HOGGER)
	Near(0.8, frame.alpha, "a target brings it back")
	Near(0.8, PugUnitFrames_target.alpha, "a frame that does not fade is at the overall opacity")
	Target(nil)
	Near(0.4, frame.alpha)
	frame.scripts.OnEnter(frame)
	Near(0.8, frame.alpha, "the mouse over it brings it back")
	frame.scripts.OnLeave(frame)
	Near(0.4, frame.alpha)
	M.SetCombat(true)
	Near(0.8, frame.alpha, "and so does a fight, from its first moment")
	M.SetCombat(false)
	Near(0.4, frame.alpha)
	Equal(0, #M.blocked, "a protected frame's alpha may change in a fight")

	ns.db.units.player.calm = 1
	ns.Refresh()
	Near(0.8, frame.alpha, "switched off, it stays in full")
	Party(1)
	Near(0.8, PartyButton(ns, 1).alpha, "group frames too")
end)

Test("the player's frame can stay away while in a group, also when the group forms in a fight", function()
	PugUnitFramesDB = { profiles = { Default = { units = { player = { hideInGroup = true } } } } }
	local ns = Login()
	True(PugUnitFrames_player:IsShown(), "alone: there")
	Party(2)
	M.UpdateUnitWatch()
	False(PugUnitFrames_player:IsShown(), "in a party: away")
	M.SetCombat(true)
	Party(0)
	M.UpdateUnitWatch()
	True(PugUnitFrames_player:IsShown(), "the game brings it back in a fight")
	Equal(0, #M.blocked)

	-- Switched off in a fight: waits for its end, then the frame simply follows its unit again.
	ns.db.units.player.hideInGroup = false
	ns.Refresh()
	M.SetCombat(false)
	Party(2)
	M.UpdateUnitWatch()
	True(PugUnitFrames_player:IsShown())
	Equal(0, #M.blocked)
	Equal(0, #ns.GetProblems())
end)

---------------------------------------------------------------------------
-- Icons
---------------------------------------------------------------------------
Test("stack counts are outlined, time left can be a number, and buffs can be the player's own only", function()
	local ns = Login()
	local mine = { id = 23, icon = 123, helpful = true, stacks = 2, length = 30, mine = true }
	local auras = CopyTable(AURAS)
	auras[#auras + 1] = mine
	Target(WithAuras(HOGGER, auras))
	local icons = ShownIcons(PugUnitFrames_target)
	Equal(6, #icons)
	Equal("OUTLINE", icons[1].count.font[3], "readable on a bright icon, whatever the text setting")
	Equal("", PugUnitFrames_target.texts.name.font[3], "the rest of the lettering keeps its soft shadow")
	True(icons[1].time:IsShown(), "the time left is a number on the icon")
	Equal("OUTLINE", icons[1].time.font[3], "outlined as the count is")
	True(icons[1].cooldown.hideNumbers, "and the sweep writes none of its own under it")

	ns.db.units.target.auraTime = false
	ns.db.units.target.myBuffs = true
	ns.Refresh()
	icons = ShownIcons(PugUnitFrames_target)
	False(icons[1].time:IsShown(), "the sweep alone, for a frame that is set so")
	True(icons[1].cooldown.hideNumbers)
	Equal(4, #icons, "three debuffs, and of three buffs the one that is the player's")
	Equal(123, icons[4].icon.texture)
	Equal(0, #ns.GetProblems())
end)

---------------------------------------------------------------------------
-- Version 0.3: portraits, names in full, dragons, quest icons, the party's buffs and numbers
---------------------------------------------------------------------------
local function Packed(profile)
	return C_EncodingUtil.EncodeBase64(C_EncodingUtil.CompressString(C_EncodingUtil.SerializeCBOR(profile)))
end

local function Creature(fields, npc)
	local unit = CopyTable(fields)
	unit.npc = npc
	return unit
end

-- A stand-in for Questie as this addon meets it: its loader, and the one function of its
-- nameplate module that says which icon a creature gets. Returns the list of GUIDs it was asked about.
local function Questie(icons)
	local asked = {}
	QuestieLoader = {
		ImportModule = function(_, name)
			if name ~= "QuestieNameplate" then
				return { private = {} }
			end
			return {
				GetIcon = function(guid)
					asked[#asked + 1] = guid
					return icons[tonumber(guid:match("^%a+%-%d+%-%d+%-%d+%-%d+%-(%d+)%-"))]
				end,
			}
		end,
	}
	return asked
end

Test("a tall plate gives the name a line of its own, the whole width of the bar", function()
	Login()
	local frame = PugUnitFrames_player
	local texts = frame.texts
	local name = texts.name
	Equal(2, #name.anchors, "held at both ends")
	Equal("LEFT", name.anchors[1][1])
	Equal(frame.health, name.anchors[1][2], "from one end of the health bar")
	Equal("RIGHT", name.anchors[2][1])
	Equal(frame.health, name.anchors[2][2], "to the other")
	Equal("RIGHT", name.anchors[2][3])
	True(name.anchors[1][5] > 0, "above the middle of the bar")
	Equal(nil, name.width, "and no width of its own to cut it short")

	True(texts.health.anchors[1][5] < 0, "the health number on the line below")
	Equal(frame.health, texts.level.anchors[1][2], "which the level starts")
	True(texts.level.anchors[1][5] < 0)
	Equal(frame.power, texts.power.anchors[1][2], "and the power number is on the power bar")
	True(frame.nameRow > 0, "the marks are told where the name's line runs")
end)

Test("switched on, the level stands on a badge at the foot of the portrait, in gold for the player", function()
	local ns = Login()
	local frame = PugUnitFrames_player
	local texts, badge = frame.texts, frame.texts.badge
	False(ns.db.units.player.levelBadge, "off to begin with: the level is plain text on its line")
	False(badge.back:IsShown())
	Equal(frame.health, texts.level.anchors[1][2])
	ns.db.units.player.levelBadge = true
	ns.Refresh()
	True(badge:IsShown(), "the badge")
	True(badge.back:IsShown(), "a dark tile")
	True(badge.edge[1]:IsShown(), "with a thin rim")
	Equal("BOTTOM", badge.anchors[1][1], "at the foot")
	Equal(frame.body, badge.anchors[1][2])
	Equal("BOTTOMLEFT", badge.anchors[1][3], "of the portrait, which is at the left end")
	Near(frame.pixel + (46 - 2 * frame.pixel) / 2, badge.anchors[1][4], "in the middle of it")
	Equal(badge, texts.level.anchors[1][2], "the number is in it")
	Equal("60", texts.level.text)
	local gold = ns.Style.LEVEL
	Near(gold[1], texts.level.textColor[1], "in gold")
	Near(gold[2], texts.level.textColor[2])
	Near(gold[3], badge.edge[1].color[3], "and so is the rim")
	Equal(16, badge.height, "a little higher than its figures")
	local two = badge.width

	-- The badge is as wide as what it holds.
	M.units.player.level = 7
	M.Fire("UNIT_LEVEL", "player")
	Equal("7", texts.level.text)
	True(badge.width < two, "one figure needs less than two")

	-- With the level on the portrait, a power number that has no bar to sit on starts the lower line.
	ns.db.units.player.powerHeight = 6
	ns.Refresh()
	Equal(frame.health, texts.power.anchors[1][2])
	Near(4, texts.power.anchors[1][4])
	ns.db.units.player.powerHeight = 10

	-- A portrait too small to carry it leaves it on the line.
	ns.db.units.player.height = 30
	ns.Refresh()
	Equal(frame.health, badge.anchors[1][2], "on a low plate the badge starts the line")
	Equal("LEFT", badge.anchors[1][1])
	ns.db.units.player.height = 46
	ns.db.units.player.portrait = "none"
	ns.Refresh()
	Equal(frame.health, badge.anchors[1][2], "and so it does with no portrait")
	True(badge.anchors[1][5] < 0, "on the lower line")
	Equal(14, badge.height, "a little lower there, to stay on the bar")

	-- Switched off again, everything is where it was.
	ns.db.units.player.portrait = "left"
	ns.db.units.player.levelBadge = false
	ns.Refresh()
	False(badge.back:IsShown())
	Equal(frame.health, texts.level.anchors[1][2])
	Near(ns.Style.theme.text[1], texts.level.textColor[1], "in the colour of the other words")
	Equal(0, #ns.GetProblems())
end)

Test("switched on, the badge holds an elite's dragon and the number stands alone", function()
	local ns = Login()
	ns.db.units.target.levelBadge = true
	ns.Refresh()
	Target(HOGGER)
	local frame = PugUnitFrames_target
	local texts, badge = frame.texts, frame.texts.badge
	True(texts.rank:IsShown(), "an elite")
	Equal(badge, texts.rank.anchors[1][2], "inside the badge")
	Equal("LEFT", texts.rank.anchors[1][1], "at its left")
	Equal(badge, texts.level.anchors[1][2], "the level after it")
	Equal("RIGHT", texts.level.anchors[1][1])
	Equal("11", texts.level.text, "with no mark of its own: the dragon says it")
	Equal("BOTTOMRIGHT", badge.anchors[1][3], "the badge at the foot of the target's portrait, at the right end")
	Near(-(frame.pixel + (46 - 2 * frame.pixel) / 2), badge.anchors[1][4])
	local withDragon = badge.width

	-- The color says how hard the fight would be: to a player of level 60 this one is none.
	local tone = ns.Style.DIFFICULTY.trivial
	Near(tone[1], texts.level.textColor[1], "the number")
	Near(tone[2], texts.level.textColor[2])
	Near(tone[3], badge.edge[2].color[3], "and the rim")

	Target({ name = "Mottled Boar", level = 3, reaction = 2, canAttack = true })
	False(texts.rank:IsShown(), "an ordinary creature has no dragon")
	True(badge:IsShown(), "and its level has the badge to itself")
	Equal("3", texts.level.text)
	True(badge.width < withDragon, "a narrower one")
	Target(Friend(5, { inGroup = false }))
	Near(ns.Style.LEVEL[1], texts.level.textColor[1], "a player's level is in gold, as nobody is to be fought")

	-- A rare has the silver dragon and its number alone. One that is elite as well keeps its "+",
	-- which a silver dragon does not say, and its badge is wider by that much.
	Target(HOGGER)
	M.units.target.classification = "rare"
	M.Fire("UNIT_CLASSIFICATION_CHANGED", "target")
	Equal("nameplates-icon-elite-silver", texts.rank.atlas)
	Equal("11", texts.level.text, "a rare: the dragon says it")
	Equal(withDragon, badge.width, "as wide as an elite's")
	M.units.target.classification = "rareelite"
	M.Fire("UNIT_CLASSIFICATION_CHANGED", "target")
	Equal("nameplates-icon-elite-silver", texts.rank.atlas)
	Equal("11+", texts.level.text, "a rare elite: silver, and the mark of an elite")
	True(badge.width > withDragon, "in a wider badge")

	Target(HOGGER)
	ns.db.units.target.elite = false
	ns.Refresh()
	False(texts.rank:IsShown(), "the dragon switched off")
	Equal("11+", texts.level.text, "the level says it then")

	-- A frame with a dragon and no level has no badge to put it in: the dragon stands bare.
	M.SetUnit("targettarget", HOGGER)
	M.UpdateUnitWatch()
	ns.db.units.targettarget.levelBadge = true
	ns.Refresh()
	local other = PugUnitFrames_targettarget.texts
	True(other.rank:IsShown())
	False(other.badge.back:IsShown(), "no tile behind a dragon alone")
	Equal(PugUnitFrames_targettarget.health, other.rank.anchors[1][2], "it starts the line as ever")
	Equal(0, #ns.GetProblems())
end)

Test("the level of something that can be fought is colored by the game's own word on how hard the fight would be", function()
	Player("MAGE", { level = 45 })
	local ns = Login()
	local texts = PugUnitFrames_target.texts
	local tones = ns.Style.DIFFICULTY
	local function Shows(level, tone, what)
		Target({ name = "Stranglethorn Tiger", level = level, reaction = 2, canAttack = true })
		Equal(tostring(level), texts.level.text)
		for part = 1, 3 do
			Near(tones[tone][part], texts.level.textColor[part], what)
		end
	end
	-- What a mage of level 45 reported of 0.3.11: creatures of level 41 and 42 written as an
	-- even fight, and lower ones as not worth fighting, all of which the game counts as easy.
	Shows(42, "easy", "three levels below the player")
	Shows(41, "easy", "four below")
	Shows(36, "easy", "as far down as the game still counts it a fight")
	Shows(35, "trivial", "under that it is none")
	Shows(43, "fair", "two below is an even fight")
	Shows(47, "fair", "and so is two above")
	Shows(48, "hard", "three above")
	Shows(50, "deadly", "five above")

	-- It is the game's word and not a sum over the two levels: where the game says otherwise,
	-- the game is believed.
	Target({ name = "Training Dummy", level = 45, reaction = 2, canAttack = true, difficulty = "Trivial" })
	Near(tones.trivial[1], texts.level.textColor[1], "a creature of the player's own level that the game calls no fight")
	Near(tones.trivial[2], texts.level.textColor[2])
	Target({ name = "Ragged Scavenger", level = 40, reaction = 2, canAttack = true, difficulty = "Impossible" })
	Near(tones.deadly[2], texts.level.textColor[2], "and one five levels below that it calls deadly")
	Equal(0, #ns.GetProblems())
end)

Test("the five tones of a level are told apart, and the red and the green are not pale", function()
	local ns = Login()
	local tones = ns.Style.DIFFICULTY
	local seen = {}
	for _, name in ipairs({ "trivial", "easy", "fair", "hard", "deadly" }) do
		local tone = tones[name]
		True(tone, name)
		local key = ("%.2f %.2f %.2f"):format(tone[1], tone[2], tone[3])
		False(seen[key], name .. " has a tone of its own")
		seen[key] = true
	end
	-- Up to 0.3.11 the red was 1, 0.51, 0.51 and the green 0.59, 0.86, 0.59: half way to white.
	True(tones.deadly[2] <= 0.42 and tones.deadly[3] <= 0.42, "the red is a red")
	True(tones.easy[1] <= 0.45 and tones.easy[3] <= 0.45 and tones.easy[2] >= 0.90, "the green is a green")
end)

Test("a level too high for the game to tell is written ?? in the deadly tone, and nobody friendly is asked about", function()
	local ns = Login()
	local texts = PugUnitFrames_target.texts
	M.difficultyAsked = 0
	Target({ name = "Onyxia", level = -1, reaction = 2, canAttack = true, classification = "worldboss" })
	Equal("??", texts.level.text:sub(1, 2))
	local deadly = ns.Style.DIFFICULTY.deadly
	Near(deadly[1], texts.level.textColor[1])
	Near(deadly[2], texts.level.textColor[2])
	Equal(0, M.difficultyAsked, "the game is not asked how hard something is whose level it will not tell")

	Target(Friend(5, { inGroup = false }))
	Near(ns.Style.theme.text[1], texts.level.textColor[1], "someone who cannot be fought has the level in the tone of the name")
	Near(ns.Style.theme.text[3], texts.level.textColor[3])
	Equal(0, M.difficultyAsked, "and the game is not asked how hard a fight a friend would be")

	Target(HOGGER)
	True(M.difficultyAsked > 0, "it is asked about someone who can be fought")
	Equal(0, #ns.GetProblems())
end)

Test("a profile saved by 0.3.2, which put every level on a badge, has the badge switched off once", function()
	PugUnitFramesDB = { schema = 2, profiles = { Default = { units = {
		player = { levelBadge = true, width = 250 },
		target = { levelBadge = true },
	} } } }
	local ns = Login()
	False(ns.db.units.player.levelBadge, "off: nobody can say whether it was chosen")
	False(ns.db.units.target.levelBadge)
	Equal(250, ns.db.units.player.width, "everything else is as it was saved")
	Equal(3, PugUnitFramesDB.schema)
	False(PugUnitFrames_player.texts.badge.back:IsShown(), "and the level is plain text again")
	Equal(PugUnitFrames_player.health, PugUnitFrames_player.texts.level.anchors[1][2])
end)

Test("a badge switched on in this version stays on, in the saved settings and in exported text", function()
	PugUnitFramesDB = { schema = 3, profiles = { Default = { units = { player = { levelBadge = true } } } } }
	local ns = Login()
	True(ns.db.units.player.levelBadge, "chosen in this version: kept")
	True(PugUnitFrames_player.texts.badge.back:IsShown())
	local text = ns.Profiles.Export(ns.db)
	Equal("PUGUF3:", text:sub(1, 7))
	True(ns.Profiles.Import(text).units.player.levelBadge, "and it travels in exported text")
	local older = ns.Profiles.Import("PUGUF2:" .. Packed({ units = { player = { levelBadge = true, width = 250 } } }))
	False(older.units.player.levelBadge, "text from 0.3.2 comes in without it, as a saved profile does")
	Equal(250, older.units.player.width)
end)

Test("a power bar too thin for its number leaves it beside the level", function()
	local ns = Login()
	local frame = PugUnitFrames_player
	ns.db.units.player.powerHeight = 6
	ns.Refresh()
	local texts = frame.texts
	Equal(texts.level, texts.power.anchors[1][2], "after the level, on the lower line")
	Equal("LEFT", texts.power.justify)
	ns.db.units.player.level = false
	ns.Refresh()
	Equal(frame.health, texts.power.anchors[1][2], "or at the start of it")
	Equal(0, #ns.GetProblems())
end)

Test("a low plate has one line: the name has the whole bar, or what the numbers' share leaves", function()
	local ns = Login()
	Target(HOGGER)
	M.SetUnit("targettarget", Friend(9))
	M.UpdateUnitWatch()
	local frame, cfg = PugUnitFrames_targettarget, ns.db.units.targettarget
	local texts = frame.texts
	Equal("none", cfg.healthText, "no number on it to begin with: the name has the plate")
	Equal(frame.health, texts.name.anchors[1][2])
	Equal(frame.health, texts.name.anchors[2][2], "to the end of the bar")
	Near(-4, texts.name.anchors[2][4])
	Equal(nil, frame.nameRow, "one line")

	cfg.healthText = "percent"
	ns.Refresh()
	Equal(0, texts.name.anchors[1][5], "one line, on the middle of the bar")
	Equal(frame.health, texts.name.anchors[2][2], "the name is tied to the bar, never to a number whose width the game may seal")
	Near(-(4 + frame.barWidth * 0.30), texts.name.anchors[2][4], "and ends where the number's share of the bar begins")
	Equal(nil, texts.name.width)
	cfg.healthText = "both"
	ns.Refresh()
	Near(-(4 + frame.barWidth * 0.46), texts.name.anchors[2][4], "two numbers have a larger share")
	cfg.healthText = "percentShort"
	ns.Refresh()
	Near(-(4 + frame.barWidth * 0.46), texts.name.anchors[2][4], "the same two the other way round as well")
	cfg.healthText = "percentMax"
	ns.Refresh()
	Near(-(4 + frame.barWidth * 0.46), texts.name.anchors[2][4], "and the share with the maximum after it")
	-- A power number beside the name, on a plate with no health number and no bar to hold it.
	cfg.healthText, cfg.powerText = "none", "percent"
	ns.Refresh()
	Equal(frame.health, texts.power.anchors[1][2], "the power number at the end of the line")
	Near(-(4 + frame.barWidth * 0.30), texts.name.anchors[2][4], "one number")
	for _, style in ipairs({ "both", "percentShort", "max", "percentMax" }) do
		cfg.powerText = style
		ns.Refresh()
		Near(-(4 + frame.barWidth * 0.46), texts.name.anchors[2][4], style .. ": two numbers")
	end
	cfg.healthText, cfg.powerText = "both", "none"
	ns.Refresh()

	cfg.level, cfg.powerText = true, "value"
	ns.Refresh()
	Equal(texts.level, texts.name.anchors[1][2], "after the level")
	Equal("BOTTOMRIGHT", texts.health.anchors[1][1], "health over power, a column at the right")
	Equal("TOPRIGHT", texts.power.anchors[1][1])
	Equal(frame.health, texts.power.anchors[1][2])
	Equal(0, #ns.GetProblems())
end)

Test("a raid frame keeps its name in the middle, with nearly the whole plate to itself", function()
	local ns = Login()
	Raid(3)
	local button = ns.Group.Get("raid"):GetAttribute("child1")
	Equal("CENTER", button.texts.name.justify)
	Equal(button.barWidth - 4, button.texts.name.width)
	False(button.texts.rank:IsShown())
end)

Test("an elite or a rare creature has the game's dragon beside its level", function()
	local ns = Login()
	Target(HOGGER)
	local frame = PugUnitFrames_target
	local texts = frame.texts
	True(texts.rank:IsShown(), "an elite")
	Equal("nameplates-icon-elite-gold", texts.rank.atlas, "the gold dragon of the game's nameplates")
	Equal(frame.health, texts.rank.anchors[1][2], "it starts the lower line")
	True(texts.rank.anchors[1][5] < 0)
	Equal(texts.rank, texts.level.anchors[1][2], "and the level stands after it")
	Equal("11+", texts.level.text, "which says it as well")

	-- A rare creature has the silver dragon, elite or not: that is how the game's own target
	-- frame shows one here. (Up to 0.3.12 a rare that is not elite had a star.)
	M.units.target.classification = "rare"
	M.Fire("UNIT_CLASSIFICATION_CHANGED", "target")
	True(texts.rank:IsShown(), "a rare")
	Equal("nameplates-icon-elite-silver", texts.rank.atlas, "the silver dragon for a rare creature")
	Equal("11R", texts.level.text, "and the level says it is not elite")
	M.units.target.classification = "rareelite"
	M.Fire("UNIT_CLASSIFICATION_CHANGED", "target")
	Equal("nameplates-icon-elite-silver", texts.rank.atlas, "the same dragon for a rare elite")
	Equal("11R+", texts.level.text, "which its level tells apart")
	M.units.target.classification = "worldboss"
	M.Fire("UNIT_CLASSIFICATION_CHANGED", "target")
	Equal("nameplates-icon-elite-gold", texts.rank.atlas, "gold for a boss")

	Target({ name = "Mottled Boar", level = 3, reaction = 2, canAttack = true })
	False(texts.rank:IsShown(), "an ordinary creature has none")
	Equal(frame.health, texts.level.anchors[1][2], "and its level starts the line itself")
	Target(Friend(5, { inGroup = false }))
	False(texts.rank:IsShown(), "nor has a player")

	Target(HOGGER)
	True(texts.rank:IsShown())
	ns.db.units.target.elite = false
	ns.Refresh()
	False(texts.rank:IsShown(), "switched off")
	Equal(frame.health, texts.level.anchors[1][2])
	Equal("11+", texts.level.text, "the level still says it")
	Equal(0, #ns.GetProblems())
end)

Test("on a plate with one line the dragon stands before the name", function()
	local ns = Login()
	Target(Friend(5, { inGroup = false }))
	M.SetUnit("targettarget", HOGGER)
	M.UpdateUnitWatch()
	local frame = PugUnitFrames_targettarget
	local texts = frame.texts
	True(texts.rank:IsShown())
	Equal(0, texts.rank.anchors[1][5], "on the one line")
	Equal(texts.rank, texts.name.anchors[1][2], "the name follows it")
	M.SetUnit("targettarget", Friend(9))
	M.Advance(0.3)
	False(texts.rank:IsShown(), "gone with the creature")
	Equal(frame.health, texts.name.anchors[1][2], "and the name is back at the start")
	Equal(0, #ns.GetProblems())
end)

Test("a creature that a quest needs carries Questie's icon, where the game says which creature it is", function()
	local icons = { [448] = "Interface\\Addons\\Questie\\Icons\\slay.blp" }
	local asked = Questie(icons)
	M.openWorld = true
	local ns = Login()
	Target(Creature(HOGGER, 448))
	local icon = PugUnitFrames_target.quest.icon
	True(icon:IsShown(), "Hogger is wanted")
	Equal(icons[448], icon.texture, "Questie's own picture for what is wanted of him")
	Equal("Creature-0-4444-0-12-448-00001A2B3C", asked[#asked], "asked by the creature's GUID, as Questie's nameplates ask")
	Equal("TOPRIGHT", icon.anchors[1][3], "in the plate's top right corner")

	-- The quest log changes; Questie works it through a moment after the game says so.
	M.Fire("QUEST_LOG_UPDATE")
	True(icon:IsShown(), "still wanted")
	icons[448] = nil
	M.Advance(1)
	True(icon:IsShown(), "Questie has caught up, the frame has not looked yet")
	M.Advance(1)
	False(icon:IsShown(), "looked again: the quest is done")

	Target(Creature({ name = "Mottled Boar", level = 3, reaction = 2, canAttack = true }, 3098))
	False(icon:IsShown(), "a creature no quest needs")
	Target(Creature(HOGGER, 448))
	icons[448] = "Interface\\Addons\\Questie\\Icons\\loot.blp"
	M.Fire("QUEST_LOG_UPDATE")
	Equal(icons[448], icon.texture, "a new quest, a new icon")

	local before = #asked
	Target(Friend(5, { inGroup = false }))
	False(icon:IsShown(), "a player is not a quest creature")
	Equal(before, #asked, "and Questie is not asked about one")
	Equal(0, #ns.GetProblems())
end)

Test("where the game seals which creature a unit is, there is no quest icon and nothing goes wrong", function()
	local asked = Questie({ [448] = "Interface\\Addons\\Questie\\Icons\\slay.blp" })
	local ns = Login() -- the stand-in's strict rule: a creature's GUID is sealed
	Target(Creature(HOGGER, 448))
	False(PugUnitFrames_target.quest.icon:IsShown())
	Equal(0, #asked, "Questie is never handed a sealed value")
	M.Fire("QUEST_LOG_UPDATE")
	M.Advance(2)
	Equal(0, #asked)
	Equal(0, #ns.GetProblems())
end)

Test("without Questie, or with one that lacks the function, there is no quest icon", function()
	M.openWorld = true
	local ns = Login()
	Target(Creature(HOGGER, 448))
	False(PugUnitFrames_target.quest.icon:IsShown(), "no Questie")
	QuestieLoader = { ImportModule = function() return { private = {} } end }
	Target(Creature(HOGGER, 448))
	False(PugUnitFrames_target.quest.icon:IsShown(), "a Questie that cannot be asked")
	ns.db.units.target.quest = false
	ns.Refresh()
	False(PugUnitFrames_target.quest.holder:IsShown(), "and it can be switched off")
	Equal(0, #ns.GetProblems())
end)

Test("the target's target, redrawn several times a second, asks Questie about a creature once a second at most", function()
	local asked = Questie({ [448] = "Interface\\Addons\\Questie\\Icons\\slay.blp" })
	M.openWorld = true
	Login()
	Target(Friend(5, { inGroup = false }))
	M.SetUnit("targettarget", Creature(HOGGER, 448))
	M.UpdateUnitWatch()
	True(PugUnitFrames_targettarget.quest.icon:IsShown())
	local before = #asked
	M.Advance(0.9)
	Equal(before, #asked, "three redraws, no question")
	M.Advance(0.5)
	True(#asked > before, "asked again after a second")
	M.SetUnit("targettarget", Creature({ name = "Mottled Boar", level = 3, reaction = 2, canAttack = true }, 3098))
	M.Advance(0.3)
	False(PugUnitFrames_targettarget.quest.icon:IsShown(), "a different creature is asked about at once")
end)

Test("the leader's mark, the role and the flag start switched off, and the marks that are on close up", function()
	local ns = Login()
	local cfg, marks = ns.db.units.player, PugUnitFrames_player.marks
	M.units.player.leader, M.units.player.role = true, "TANK"
	M.units.player.pvp, M.units.player.faction, M.units.player.combat = true, "Alliance", true
	M.Fire("PARTY_LEADER_CHANGED")
	M.Fire("PLAYER_ROLES_ASSIGNED")
	M.Fire("UNIT_FACTION", "player")
	False(marks.leader:IsShown(), "no leader's mark")
	False(marks.role:IsShown(), "no role")
	False(marks.pvp:IsShown(), "no flag")
	True(marks.state:IsShown(), "in combat is still said")
	local small = ns.Frame.MarkSize(cfg)
	Equal("TOPLEFT", marks.state.anchors[1][3], "over the portrait at the plate's left end")
	Near(small * 0.5, marks.state.anchors[1][4], "first along the edge, with no gap left for the leader's mark")

	cfg.leader, cfg.role, cfg.pvp = true, true, true
	ns.Refresh()
	True(marks.leader:IsShown())
	Equal(1, marks.leader.alpha)
	True(marks.role:IsShown())
	True(marks.role.texture:find("Mark-Tank", 1, true))
	True(marks.pvp:IsShown())
	Equal(1, marks.pvp.alpha)
	Near(small * 1.5 + 2, marks.state.anchors[1][4], "second now, behind the leader's mark")
	Near(small * 2.5 + 4, marks.role.anchors[1][4], "the role third")

	-- Each switch stands alone: with the other marks off, the leader's is still there.
	cfg.marks, cfg.combat, cfg.role, cfg.pvp = false, false, false, false
	ns.Refresh()
	M.units.player.raidMark = 8
	M.Fire("RAID_TARGET_UPDATE")
	False(marks.raid:IsShown(), "raid marks are off")
	False(marks.state:IsShown(), "and the in-combat mark")
	True(marks.leader:IsShown())
	Equal(1, marks.leader.alpha)
	Equal(0, #ns.GetProblems())
end)

Test("the flag makes room for the quest icon, which has the corner", function()
	local ns = Login()
	Target(HOGGER)
	ns.db.units.target.pvp = true
	ns.Refresh()
	local frame, small = PugUnitFrames_target, ns.Frame.MarkSize(ns.db.units.target)
	Near(-small * 0.5, frame.quest.icon.anchors[1][4], "the quest icon in the corner")
	Near(-(small * 1.5 + 2), frame.marks.pvp.anchors[1][4], "the flag beside it")
	ns.db.units.target.quest = false
	ns.Refresh()
	Near(-small * 0.5, frame.marks.pvp.anchors[1][4], "and in the corner when there is no quest icon")
end)

Test("a party member's buffs stand above the plate, as the target's do, and the debuffs beside it", function()
	local ns = Login()
	Party(2)
	local cfg, header, button = ns.db.units.party, ns.Group.Get("party"), PartyButton(ns, 1)
	M.units.party1.auras = CopyTable(AURAS)
	M.Fire("UNIT_AURA", "party1")
	M.Advance(0)
	local icons = ShownIcons(button)
	Equal(5, #icons, "three debuffs and two buffs")
	Equal(113, icons[3].icon.texture, "the debuffs first")
	local beside, above = button.auras.sides.right.container, button.auras.sides.above.container
	Equal(beside, icons[1].button:GetParent(), "in the game's container")
	Equal("TOPLEFT", beside.anchors[1][1])
	Equal(button.body, beside.anchors[1][2])
	Equal("TOPRIGHT", beside.anchors[1][3], "which hangs to the right of the plate")
	Equal(121, icons[4].icon.texture, "then the buffs")
	Equal(above, icons[4].button:GetParent(), "in a container of their own")
	Equal("BOTTOMLEFT", above.anchors[1][1])
	Equal("TOPLEFT", above.anchors[1][3], "above the plate")
	Equal(0, icons[4].button.anchors[1][4], "from its left end, on a row of their own")
	Equal(cfg.auraSize + 2, icons[5].button.anchors[1][4])

	-- The members stand far enough apart for that row, whatever the gap is set to.
	local row = 3 + cfg.auraSize
	Equal(-(cfg.spacing + row), header:GetAttribute("yOffset"))
	cfg.castbar = true
	ns.Refresh()
	Equal(-(cfg.spacing + row + cfg.castHeight + 3), header:GetAttribute("yOffset"), "and for a cast bar under the plate")
	cfg.castbar, cfg.buffs = false, 0
	ns.Refresh()
	Equal(-cfg.spacing, header:GetAttribute("yOffset"), "and close up when nothing stands between them")

	-- Put on the debuffs' side, the buffs start a fresh row after them, as they always did.
	cfg.buffs, cfg.buffSide = 8, "right"
	ns.Refresh()
	icons = ShownIcons(button)
	Equal(beside, icons[4].button:GetParent(), "in the debuffs' container now")
	Equal(0, icons[4].button.anchors[1][4], "at the start of a row")
	Equal(-(cfg.auraSize + 2), icons[4].button.anchors[1][5], "one row down")
	Equal(-(cfg.spacing + 2), header:GetAttribute("yOffset"), "two rows beside the plate hang two below it, and the members stand that much further apart")
	cfg.buffs = 0
	ns.Refresh()
	Equal(-cfg.spacing, header:GetAttribute("yOffset"), "one row beside the plate takes no room between members who stand one under another")
	cfg.buffs = 8
	cfg.growth = "right"
	ns.Refresh()
	Equal(cfg.spacing + 4 + 8 * (cfg.auraSize + 2) - 2, header:GetAttribute("xOffset"), "but they do between members who stand side by side")
	Equal(0, #ns.GetProblems())
end)

Test("a party member's health is written as an amount, with the name on the line above it", function()
	local ns = Login()
	Party(1)
	local button = PartyButton(ns, 1)
	Equal("2,000", Value(button.texts.health.text), "an amount, not a share")
	Equal("Friend1", button.texts.name.text)
	True(button.texts.name.anchors[1][5] > 0, "the name above")
	True(button.texts.health.anchors[1][5] < 0, "the number below")
	True(button.portrait:IsShown(), "and a portrait")
end)

Test("a profile from version 0.2 moves to the new starting values where it was never changed, and keeps what was chosen", function()
	PugUnitFramesDB = { schema = 1, profiles = { Default = { units = {
		player = { portrait = "none", powerHeight = 9, auraSide = "above" },
		target = { portrait = "left", powerHeight = 12, auraSide = "below", buffs = 9 },
		targettarget = { healthText = "percent", width = 124, x = 476, auraSide = "below" },
		focus = { portrait = "none", width = 174, height = 34, x = -200, auraSide = "above" },
		pet = { auraSide = "left" },
		party = { portrait = "none", healthText = "percent", buffs = 0, width = 172, auraPerRow = 4, auraSide = "right", spacing = 20 },
		raid = { auraSide = "inside", debuffs = 3 },
	} } } }
	local ns = Login()
	local units = ns.db.units
	Equal("left", units.player.portrait, "never changed: the new start")
	Equal(10, units.player.powerHeight)
	Equal("left", units.target.portrait, "chosen: kept")
	Equal(12, units.target.powerHeight)
	Equal("below", units.target.buffSide, "where the icons were put, both kinds stay")
	Equal("below", units.target.debuffSide)
	Equal("none", units.targettarget.healthText)
	Equal(140, units.targettarget.width)
	Equal(484, units.targettarget.x, "a frame that grows keeps its near edge where it was")
	Equal(200, units.focus.width)
	Equal(40, units.focus.height)
	Equal(-200, units.focus.x, "unless the player had moved it")
	Equal("left", units.pet.buffSide)
	Equal("left", units.pet.debuffSide)
	Equal("left", units.party.portrait)
	Equal("short", units.party.healthText)
	Equal(8, units.party.buffs)
	Equal(200, units.party.width)
	Equal(8, units.party.auraPerRow)
	Equal("above", units.party.buffSide, "the party's buffs, never set up, go above")
	Equal("right", units.party.debuffSide, "its debuffs stay beside the plate")
	Equal(20, units.party.spacing)
	Equal(3, units.raid.debuffs)
	Equal("inside", units.raid.debuffSide)
	Equal(nil, units.party.auraSide, "the old setting is gone")
	Equal(3, PugUnitFramesDB.schema)
	Equal(0, #ns.GetProblems())
end)

Test("a party that had its buffs set up keeps them where they were", function()
	PugUnitFramesDB = { schema = 1, profiles = { Default = { units = {
		party = { buffs = 6, auraSide = "right", healthText = "both" },
	} } } }
	local ns = Login()
	local party = ns.db.units.party
	Equal(6, party.buffs)
	Equal("right", party.buffSide, "beside the plate, with the debuffs, as before")
	Equal("right", party.debuffSide)
	Equal("both", party.healthText)
end)

Test("the move to new starting values happens once: a setting put back afterwards stays", function()
	PugUnitFramesDB = { schema = 2, profiles = { Default = { units = {
		player = { portrait = "none", powerHeight = 9 },
		party = { healthText = "percent", buffs = 0, portrait = "none" },
	} } } }
	local ns = Login()
	Equal("none", ns.db.units.player.portrait)
	Equal(9, ns.db.units.player.powerHeight)
	Equal("percent", ns.db.units.party.healthText)
	Equal(0, ns.db.units.party.buffs)
	Equal("none", ns.db.units.party.portrait)
end)

Test("profile text from version 0.2 is still read, and brought along the same way", function()
	local ns = Login()
	local old = { theme = "night", units = {
		party = { healthText = "percent", auraSide = "below", buffs = 3 },
		player = { portrait = "none" },
	} }
	local settings = ns.Profiles.Import("PUGUF1:" .. Packed(old))
	True(settings, "read")
	Equal("night", settings.theme)
	Equal("short", settings.units.party.healthText)
	Equal("below", settings.units.party.buffSide)
	Equal("below", settings.units.party.debuffSide)
	Equal(3, settings.units.party.buffs)
	Equal("left", settings.units.player.portrait)

	local now = ns.Profiles.Import("PUGUF3:" .. Packed({ units = { player = { portrait = "none" } } }))
	Equal("none", now.units.player.portrait, "text from this version is taken as it is")
	local between = ns.Profiles.Import("PUGUF2:" .. Packed({ units = { player = { portrait = "none" } } }))
	Equal("none", between.units.player.portrait, "and so is text from 0.3.0 to 0.3.2, whose portraits were already this version's")
end)

Test("any mix of settings lays out and draws without an error, in and out of a fight", function()
	Questie({ [448] = "Interface\\Addons\\Questie\\Icons\\slay.blp" })
	M.openWorld = true
	local ns = Login("SHAMAN")
	Party(3)
	Target(WithAuras(Creature(HOGGER, 448), AURAS))
	M.SetUnit("targettarget", Friend(9))
	M.SetUnit("focus", Creature(HOGGER, 448))
	M.SetUnit("pet", { name = "Wolf", playerControlled = true, reaction = 5, isPet = true })
	M.UpdateUnitWatch()

	-- The same "random" settings every run: a small generator with a fixed start.
	local state = 20261124
	local function Pick(count)
		state = (state * 1103515245 + 12345) % 2147483648
		return math.floor(state / 65536) % count + 1
	end
	local sizes = { width = { 60, 82, 124, 180, 232, 400 }, height = { 16, 24, 28, 34, 40, 46, 80 }, powerHeight = { 0, 3, 6, 9, 10, 14, 30 } }
	local fonts = { 8, 11, 14, 18 }
	for round = 1, 60 do
		ns.db.fontSize = fonts[Pick(#fonts)]
		for _, kind in ipairs(ns.Defaults.KINDS) do
			local cfg = ns.db.units[kind]
			for key, spec in pairs(ns.Defaults.UNIT_SPEC) do
				if cfg[key] ~= nil and key ~= "enabled" and key ~= "x" and key ~= "y" then
					if spec.type == "bool" then
						cfg[key] = Pick(2) == 1
					elseif spec.type == "choice" then
						cfg[key] = spec.choices[Pick(#spec.choices)]
					elseif sizes[key] then
						cfg[key] = sizes[key][Pick(#sizes[key])]
					elseif key == "buffs" or key == "debuffs" then
						cfg[key] = Pick(10) - 1
					elseif key == "auraPerRow" then
						cfg[key] = Pick(9)
					end
				end
			end
		end
		ns.Refresh()
		M.Advance(0.3)
		-- Every third round the fight is on while things change on the frames.
		if round % 3 == 0 then
			M.SetCombat(true)
			M.units.target.classification = ({ "normal", "elite", "rare", "rareelite", "worldboss" })[Pick(5)]
			M.Fire("UNIT_CLASSIFICATION_CHANGED", "target")
			M.Fire("QUEST_LOG_UPDATE")
			M.Fire("UNIT_HEALTH", "target")
			M.Fire("UNIT_AURA", "party1")
			M.Fire("PARTY_LEADER_CHANGED")
			M.Advance(2)
			M.SetCombat(false)
		end
		if #ns.GetProblems() > 0 then
			error("round " .. round .. ": " .. ns.GetProblems()[1].text)
		end
		Equal(0, #M.blocked, "round " .. round .. ": nothing refused")
	end
end)

---------------------------------------------------------------------------
-- First name and surname
---------------------------------------------------------------------------
Test("a character's first name and surname are both written, as the game's own frames write them", function()
	Player("PALADIN", { name = "Halla", surname = "Brightmoor" })
	local ns = Login()
	Equal("Halla Brightmoor", PugUnitFrames_player.texts.name.text)
	M.partySize = 2
	M.SetUnit("party1", Friend(1, { name = "Thryn", surname = "Ironbeard" }))
	M.SetUnit("party2", Friend(2, { name = "Maeve" }))
	M.RosterChanged()
	Equal("Thryn Ironbeard", PartyButton(ns, 1).texts.name.text)
	Equal("Maeve", PartyButton(ns, 2).texts.name.text, "someone the game gives no surname for has none")
	Target(Friend(5, { name = "Lioren", surname = "Dawnwhisper", inGroup = false }))
	Equal("Lioren Dawnwhisper", PugUnitFrames_target.texts.name.text, "a stranger's too")
	M.SetUnit("targettarget", Friend(1, { name = "Thryn", surname = "Ironbeard" }))
	M.UpdateUnitWatch()
	Equal("Thryn Ironbeard", PugUnitFrames_targettarget.texts.name.text)

	ns.db.units.target.surname = false
	ns.Refresh()
	Equal("Lioren", PugUnitFrames_target.texts.name.text, "switched off: the first name alone")
	Equal("Halla Brightmoor", PugUnitFrames_player.texts.name.text, "frame by frame")
	Equal(0, #ns.GetProblems())
end)

Test("a creature's sealed name goes to the frame untouched, and nothing is joined to it", function()
	Login()
	Target(HOGGER)
	local name = PugUnitFrames_target.texts.name.text
	Sealed(name, "a creature's name")
	Equal("Hogger", Value(name))
	M.openWorld = true
	Target(HOGGER)
	Equal("Hogger", PugUnitFrames_target.texts.name.text, "plain where the game says it plainly, and still one name")
end)

Test("a player who has the game hide their own surname sees their first name on their frame", function()
	Player("PALADIN", { name = "Halla", surname = "Brightmoor" })
	M.hideOwnSurname = true
	local ns = Login()
	Equal("Halla", PugUnitFrames_player.texts.name.text)
	M.partySize = 1
	M.SetUnit("party1", Friend(1, { name = "Thryn", surname = "Ironbeard" }))
	M.RosterChanged()
	Equal("Thryn Ironbeard", PartyButton(ns, 1).texts.name.text, "everybody else's is written")
	-- The player's own raid frame is the player too, whatever the unit is called.
	Raid(2)
	M.SetUnit("raid1", { name = "Halla", surname = "Brightmoor", class = "PALADIN", isPlayer = true, playerControlled = true, inGroup = true, reaction = 5 })
	M.RosterChanged()
	local button = ns.Group.Get("raid"):GetAttribute("child1")
	Equal("Halla", button.texts.name.text)
	M.hideOwnSurname = false
	M.Fire("UNIT_NAME_UPDATE", "raid1")
	Equal("Halla\nBrightmoor", button.texts.name.text)
	Equal(0, #ns.GetProblems())
end)

Test("a raid frame writes the surname on a line of its own, or the first name alone over a health number", function()
	local ns = Login()
	M.partySize, M.raidSize = 0, 2
	M.SetUnit("raid1", Friend(1, { name = "Thryn", surname = "Ironbeard" }))
	M.SetUnit("raid2", Friend(2, { name = "Maeve", surname = "Copperpot" }))
	M.RosterChanged()
	local button = ns.Group.Get("raid"):GetAttribute("child1")
	local name = button.texts.name
	Equal("Thryn\nIronbeard", name.text, "first name over surname: twelve letters each fit a narrow plate, twenty-five on one line do not")
	True(name.wrap, "two lines")
	Equal(2, name.maxLines)
	Equal("CENTER", name.anchors[1][1])

	M.units.raid1.dead = true
	M.Fire("UNIT_HEALTH", "raid1")
	Equal(ns.L["Dead"], name.text)
	M.units.raid1.dead = false
	M.Fire("UNIT_HEALTH", "raid1")
	Equal("Thryn\nIronbeard", name.text, "and both names come back")

	ns.db.units.raid.healthText = "percent"
	ns.Refresh()
	Equal("Thryn", name.text, "the line under the name is the health number's")
	False(name.wrap)
	ns.db.units.raid.healthText, ns.db.units.raid.surname = "none", false
	ns.Refresh()
	Equal("Thryn", name.text, "or switched off")
	-- A wide frame has both on one line.
	Equal(false, PugUnitFrames_player.texts.name.wrap)
	Equal(0, #ns.GetProblems())
end)

Test("the party frame starts wide enough for a first name and a surname beside a portrait", function()
	local ns = Login()
	Party(1)
	local button = PartyButton(ns, 1)
	Equal(200, ns.db.units.party.width)
	-- The longest a name may be is twelve letters, a space and twelve more: about 166 units in the
	-- addon's font at this size. Typical names are well under the 150 the line has.
	True(button.barWidth - 8 >= 150, "the name's line")
end)

---------------------------------------------------------------------------
-- Marks and the name's line; gaps of a group; what a second reading found
---------------------------------------------------------------------------
Test("the marks on the top edge keep off the start of the name", function()
	local ns = Login()
	Target(WithAuras(HOGGER, AURAS))
	M.units.target.combat = true
	M.Fire("UNIT_FLAGS", "target")
	local frame, cfg = PugUnitFrames_target, ns.db.units.target
	local marks, small = frame.marks, ns.Frame.MarkSize(cfg)
	True(marks.state:IsShown(), "the target is fighting")
	-- The target's portrait is at the right end, so the name begins at the plate's left corner:
	-- the marks ride the edge over the portrait, beside the quest icon.
	Equal("TOPRIGHT", marks.state.anchors[1][3])
	Near(-(small * 0.5 + (small + 2)), marks.state.anchors[1][4], "second from the corner, after the quest icon")
	True(small + 2 + small <= frame.barRight, "both are over the portrait, not over the bar")
	Near(-4, marks.raid.anchors[1][4], "so the raid mark need not make room")

	-- With no portrait the row stays at the right end, and the raid mark steps aside for it.
	cfg.portrait = "none"
	ns.Refresh()
	Equal("TOPRIGHT", marks.state.anchors[1][3])
	Near(-(4 + 2 * (small + 2) - (frame.barRight - frame.pixel)), marks.raid.anchors[1][4], "left of the quest icon and the combat mark")

	-- A portrait at the left end has the row over itself, as on the player's frame.
	cfg.portrait = "left"
	ns.Refresh()
	Equal("TOPLEFT", marks.state.anchors[1][3])
	Near(small * 0.5, marks.state.anchors[1][4])
	Equal("TOPLEFT", PugUnitFrames_player.marks.state.anchors[1][3])

	-- One line of text sits on the middle of the bar, out of the marks' reach: the row is at the left.
	cfg.portrait, cfg.height = "none", 28
	ns.Refresh()
	Equal(nil, frame.nameRow)
	Equal("TOPLEFT", marks.state.anchors[1][3])
	Equal(0, #ns.GetProblems())
end)

Test("on a plate with one line and icons above it, the raid mark stays inside, clear of the icons", function()
	local ns = Login()
	Target(WithAuras(HOGGER, AURAS))
	local cfg, mark = ns.db.units.target, PugUnitFrames_target.marks.raid
	cfg.height = 28 -- too low for two lines; the target's icons stand above
	ns.Refresh()
	Equal(nil, PugUnitFrames_target.nameRow)
	Equal("TOP", mark.anchors[1][1], "inside, under the top edge")
	cfg.buffSide, cfg.debuffSide = "below", "below"
	ns.Refresh()
	Equal("CENTER", mark.anchors[1][1], "with nothing above the plate it rides the edge, clear of the name")
end)

Test("the room icons take is counted across the way they face too", function()
	local ns = Login()
	local Room = ns.Elements.Auras.Room
	local cfg = CopyTable(ns.db.units.party)
	cfg.buffs, cfg.debuffs, cfg.debuffSide, cfg.auraPerRow, cfg.auraSize, cfg.height, cfg.width = 0, 20, "right", 8, 20, 40, 200
	local room = Room(cfg)
	Equal(4 + 8 * 22 - 2, room.right, "eight to a row beside the plate")
	Equal(3 * 22 - 2 - 40, room.below, "three rows hang lower than a plate of forty")
	cfg.debuffs, cfg.debuffSide, cfg.auraPerRow, cfg.width = 12, "above", 12, 200
	room = Room(cfg)
	Equal(3 + 22 - 2, room.above)
	Equal(12 * 22 - 2 - 200, room.right, "a row above that runs past the plate's right end")
	Equal(0, room.below)
end)

Test("a gap the player had set keeps the members of a group as far apart as they were", function()
	PugUnitFramesDB = { schema = 1, profiles = { Default = { units = {
		-- A party in a row, its debuffs beside each member, the gap raised by hand to make room for them.
		party = { growth = "right", spacing = 92, debuffs = 4, buffs = 0, auraPerRow = 4, auraSize = 20, auraSide = "right" },
		-- A raid whose gaps were never touched.
		raid = { spacing = 4, columnSpacing = 6, auraSide = "inside" },
	} } } }
	local ns = Login()
	local party = ns.db.units.party
	Equal(92 - (4 + 4 * 22 - 2), party.spacing, "taken down by what stood between the plates")
	Equal(92, ns.Group.Get("party"):GetAttribute("xOffset"), "so that the plates are as far apart as before")
	Equal(4, ns.db.units.raid.spacing)
	Equal(6, ns.db.units.raid.columnSpacing)

	-- A party with a cast bar under each member and the gap raised to make room for it.
	PugUnitFramesDB = { schema = 1, profiles = { Default = { units = { party = { castbar = true, castHeight = 10, spacing = 30, auraSide = "inside", debuffs = 2 } } } } }
	local again = LoadAddon()
	M.Fire("ADDON_LOADED", "PugUnitFrames")
	Equal(30 - 13, again.db.units.party.spacing)
end)

Test("a party whose icons had been set up keeps every one of their settings", function()
	PugUnitFramesDB = { schema = 1, profiles = { Default = { units = {
		party = { debuffs = 8, buffs = 0, auraPerRow = 4, auraSize = 20, auraSide = "right", portrait = "none" },
	} } } }
	local ns = Login()
	local party = ns.db.units.party
	Equal(8, party.debuffs)
	Equal(4, party.auraPerRow, "two rows of four stay two rows of four")
	Equal(0, party.buffs, "and no buffs are switched on over a layout someone made")
	Equal("right", party.buffSide)
	Equal("right", party.debuffSide)
	Equal("left", party.portrait, "what had nothing to do with the icons still moves")
end)

Test("the look at Questie comes a moment after the last change of the quest log, not after the first", function()
	local icons = { [448] = "Interface\\Addons\\Questie\\Icons\\slay.blp" }
	local asked = Questie(icons)
	M.openWorld = true
	Login()
	Target(Creature(HOGGER, 448))
	M.Advance(10) -- past the look that follows coming into the world
	local icon = PugUnitFrames_target.quest.icon
	True(icon:IsShown())
	M.Fire("QUEST_LOG_UPDATE")
	M.Advance(1.2)
	M.Fire("QUEST_LOG_UPDATE") -- a burst: the last word comes late
	icons[448] = nil           -- and Questie works it through after that
	M.Advance(0.5)
	True(icon:IsShown(), "1.7 seconds after the first, 0.5 after the last: not yet")
	M.Advance(1.2)
	False(icon:IsShown(), "a moment after the last")
	local before = #asked
	M.Advance(5)
	Equal(before, #asked, "and then no more until something changes")
end)

Test("coming into the world with a target kept, Questie is asked again once it has had time to wake", function()
	local icons = {}
	Questie(icons)
	M.openWorld = true
	M.SetUnit("target", Creature(HOGGER, 448))
	Login()
	M.UpdateUnitWatch()
	local icon = PugUnitFrames_target.quest.icon
	False(icon:IsShown(), "Questie has nothing yet")
	icons[448] = "Interface\\Addons\\Questie\\Icons\\slay.blp"
	M.Advance(9)
	True(icon:IsShown(), "it has now")
end)

---------------------------------------------------------------------------
-- Reminders of the player's own class buffs
---------------------------------------------------------------------------
local INTELLECT_1, INTELLECT, BRILLIANCE, FROST_ARMOR, ICE_ARMOR = 1459, 10157, 23028, 168, 10220
local FORTITUDE, INNER_FIRE, DIVINE_SPIRIT = 1243, 588, 14752

local SPELLS = {
	[INTELLECT_1] = { name = "Arcane Intellect", icon = 135932 }, [INTELLECT] = { name = "Arcane Intellect", icon = 135932 },
	[BRILLIANCE] = { name = "Arcane Brilliance", icon = 135869 },
	[FROST_ARMOR] = { name = "Frost Armor", icon = 135843 }, [ICE_ARMOR] = { name = "Ice Armor", icon = 135844 },
	[FORTITUDE] = { name = "Power Word: Fortitude", icon = 135987 }, [INNER_FIRE] = { name = "Inner Fire", icon = 135926 },
	[DIVINE_SPIRIT] = { name = "Divine Spirit", icon = 135898 },
}

-- A player of a class that has such buffs, who knows these spells.
local function Caster(class, known)
	Player(class)
	for spell, facts in pairs(SPELLS) do
		M.spells[spell] = facts
	end
	for _, spell in ipairs(known) do
		M.knownSpells[spell] = true
	end
end

local function Mage(known)
	Caster("MAGE", known or { INTELLECT_1, INTELLECT, FROST_ARMOR, ICE_ARMOR })
end

-- The player's buffs, as the game has them: each a spell, cast by the player unless said otherwise.
local function Buffed(...)
	local auras = {}
	for index, spell in ipairs({ ... }) do
		auras[index] = { id = 900 + index, spell = spell, icon = SPELLS[spell] and SPELLS[spell].icon or 1, helpful = true, length = 1800, mine = true }
	end
	M.units.player.auras = auras
	M.Fire("UNIT_AURA", "player")
	M.Advance(0)
end

-- The reminders that are up on a frame, in the order of their places.
local function Reminders(frame)
	M.Advance(0)
	local up = {}
	for _, spot in ipairs(frame.reminders and frame.reminders.placed or {}) do
		if spot:IsVisible() then
			up[#up + 1] = spot
		end
	end
	return up
end

-- The game's button over a reminder, and the parts the addon gave it.
local function Cover(frame, spot)
	local button = M.SlotButton(frame.reminders.host, spot.key)
	for _, part in ipairs(frame.reminders.parts) do
		if part.button == button then
			return button, part
		end
	end
	return button, nil
end

Test("a class buff that is missing blinks beside the player's frame, and the game covers it while the buff is on", function()
	Mage()
	local ns = Login()
	local frame, cfg = PugUnitFrames_player, ns.db.units.player
	local spots = Reminders(frame)
	Equal(2, #spots, "Arcane Intellect and an armor")
	local intellect, armor = spots[1], spots[2]
	Equal(135932, intellect.icon.texture, "the spell's own icon")
	True(intellect.icon.desaturated, "in gray")
	True(intellect.pulse:IsPlaying(), "and blinking")
	Equal("BOUNCE", intellect.pulse.looping, "there and back, for as long as it is up")
	Equal(135844, armor.icon.texture, "of the armors the mage knows, the one that comes first")
	True(intellect.mouse, "a reminder takes the mouse: a click on it is not a click on the world behind it")
	Equal(nil, intellect.scripts.OnEnter, "but says nothing of its own under it: the tooltip is the game's, of the buff")

	-- Beside the right end of the plate, one under the other, a plate high together.
	local holder = frame.reminders.holder
	Equal(frame.body, holder.anchors[1][2])
	Equal("TOPRIGHT", holder.anchors[1][3])
	Equal(4, holder.anchors[1][4])
	Equal(cfg.auraSize, intellect:GetWidth())
	Equal(0, intellect.anchors[1][4])
	Equal(0, intellect.anchors[1][5])
	Equal(0, armor.anchors[1][4])
	Equal(-(cfg.auraSize + 2), armor.anchors[1][5])

	local cover, part = Cover(frame, intellect)
	False(cover:IsShown(), "no buff, so the game shows no button")
	Equal(intellect, cover.anchors[1][2], "the button lies exactly over the reminder")
	Equal("ALL", cover.anchors[1][1])
	True(cover:GetFrameLevel() > intellect:GetFrameLevel(), "and above it")
	True(part, "with an icon, a sweep and a count of its own")

	M.SetCombat(true)
	Buffed(INTELLECT)
	True(cover:IsVisible(), "the buff is on: the game shows its button, in a fight as out of it")
	True(intellect:IsShown(), "over the reminder, which the addon never takes down itself")
	Sealed(part.icon.texture, "the icon the game draws")
	Equal(135932, Value(part.icon.texture))
	Equal(1800, M.SpanOf(part.cooldown.duration).length, "with the time left")
	False((Cover(frame, armor)):IsShown(), "the armor is still missing")

	Buffed()
	False(cover:IsShown(), "dispelled in the fight: the reminder is uncovered again")

	-- Any rank counts, and so does the same buff from someone else, or the group's version of it.
	M.units.player.auras = { { id = 950, spell = INTELLECT_1, icon = 135932, helpful = true, length = 1800, mine = false } }
	M.Fire("UNIT_AURA", "player")
	M.Advance(0)
	True(cover:IsShown(), "rank 1 from another mage")
	Buffed(BRILLIANCE)
	True(cover:IsShown(), "Arcane Brilliance")
	Buffed(FORTITUDE)
	False(cover:IsShown(), "another buff is not this one")
	Buffed(FROST_ARMOR, INTELLECT)
	True(cover:IsShown())
	True((Cover(frame, armor)):IsShown(), "both on, both covered")

	Equal(0, M.auraRefusals or 0, "the addon asked the game nothing about an aura")
	Equal(0, #M.blocked, "and touched no button the game had closed")
	Equal(0, #ns.GetProblems())
end)

Test("only a buff the player knows a spell of is reminded of, and one learned later joins in", function()
	Mage({ FROST_ARMOR })
	local ns = Login()
	local frame, cfg = PugUnitFrames_player, ns.db.units.player
	local spots = Reminders(frame)
	Equal(1, #spots, "a new mage has Frost Armor and no Arcane Intellect yet")
	Equal(135843, spots[1].icon.texture)
	Equal(0, spots[1].anchors[1][5], "alone, it has the first place")

	-- What the player knows is looked up when it can have changed, not whenever something is drawn.
	local asks = M.spellAsks
	M.Fire("UNIT_AURA", "player")
	M.Fire("UNIT_HEALTH", "player")
	M.Advance(5)
	Equal(asks, M.spellAsks)

	M.SetCombat(true) -- the game's news of it can come in a fight
	M.knownSpells[INTELLECT_1] = true
	M.Fire("SPELLS_CHANGED")
	spots = Reminders(frame)
	Equal(2, #spots)
	Equal(135932, spots[1].icon.texture, "Arcane Intellect has the first place")
	Equal(135843, spots[2].icon.texture)
	Equal(-(cfg.auraSize + 2), spots[2].anchors[1][5], "and the armor moves down")
	local cover, part = Cover(frame, spots[1])
	Equal(spots[1], cover.anchors[1][2], "its cover was made whole, fight or not")
	True(part and part.count.font, "the count lettered")
	Equal(0, #M.blocked)
	M.SetCombat(false)

	M.knownSpells[ICE_ARMOR] = true
	M.Fire("LEARNED_SPELL_IN_SKILL_LINE", ICE_ARMOR, 6)
	Equal(135844, Reminders(frame)[2].icon.texture, "with Ice Armor learned, the armor's picture is that one")

	-- A lower plate has room for one in a column: they stand side by side.
	cfg.auraSize, cfg.height = 30, 30
	ns.Refresh()
	spots = Reminders(frame)
	Equal(30, spots[1]:GetWidth())
	Equal(32, spots[2].anchors[1][4])
	Equal(0, spots[2].anchors[1][5])
	Equal(0, #ns.GetProblems())
end)

Test("a spell the game has no picture for is reminded of with the game's question mark", function()
	Caster("MAGE", { 13326 }) -- an Arcane Intellect the stand-in has nothing on
	local ns = Login()
	local spots = Reminders(PugUnitFrames_player)
	Equal(1, #spots)
	Equal("Interface\\Icons\\INV_Misc_QuestionMark", spots[1].icon.texture)
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Buff reminders: 13326."), "and named by its number where it has no name")
	Equal(0, #ns.GetProblems())
end)

Test("a class with no such buffs has no reminders, and nothing is made for it", function()
	Player("WARRIOR")
	M.knownSpells[6673] = true -- Battle Shout
	local ns = Login()
	Equal(nil, PugUnitFrames_player.reminders)
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Buff reminders: none for this class."))
	Equal(0, #ns.GetProblems())
end)

Test("the reminders are a setting of the player's frame: on from the start, also for settings that exist, and off when switched off", function()
	Mage()
	PugUnitFramesDB = { schema = 3, profiles = { Default = { units = { player = { width = 250 } } } } }
	local ns = Login()
	local frame, cfg = PugUnitFrames_player, ns.db.units.player
	Equal(true, cfg.reminders, "settings from before this version get it switched on")
	Equal(250, cfg.width, "and keep what they had")
	Equal(2, #Reminders(frame))
	for _, kind in ipairs({ "target", "targettarget", "focus", "focustarget", "pet", "party", "partypet", "raid" }) do
		Equal(nil, ns.db.units[kind].reminders, kind .. " has no such setting")
	end

	cfg.reminders = false
	ns.Refresh()
	Equal(0, #Reminders(frame), "switched off")
	False(frame.reminders.holder:IsShown())
	Buffed(INTELLECT)
	False((M.SlotButton(frame.reminders.host, "MAGE1")):IsVisible(), "and no cover either")
	M.printed = {}
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Buff reminders: switched off."))

	cfg.reminders = true
	ns.Refresh()
	Equal(2, #Reminders(frame), "switched on again: both are back")
	True((M.SlotButton(frame.reminders.host, "MAGE1")):IsVisible(), "one of them covered")
	Equal(0, #ns.GetProblems())
end)

Test("a player whose settings have the reminders off from the start gets none made", function()
	Mage()
	-- (The right click on a debuff asks which spells the player knows as well: off here, for
	-- every frame that starts with debuff icons beside it.)
	PugUnitFramesDB = { schema = 3, profiles = { Default = { units = {
		player = { reminders = false }, target = { cure = false }, focus = { cure = false }, party = { cure = false },
	} } } }
	local ns = Login()
	Equal(nil, PugUnitFrames_player.reminders)
	Equal(0, M.spellAsks, "and the game is asked nothing")
end)

Test("the dead are not reminded of their buffs", function()
	Mage()
	local ns = Login()
	local frame = PugUnitFrames_player
	Equal(2, #Reminders(frame))
	M.units.player.dead = true
	M.Fire("PLAYER_DEAD")
	Equal(0, #Reminders(frame), "every buff goes at once, and nothing blinks at a corpse")
	M.units.player.dead, M.units.player.ghost = false, true
	M.Fire("PLAYER_ALIVE") -- released: a ghost
	Equal(0, #Reminders(frame), "nor at a ghost")
	M.units.player.ghost = false
	M.Fire("PLAYER_UNGHOST")
	local spots = Reminders(frame)
	Equal(2, #spots, "back among the living, they are up again")
	True(spots[1].pulse:IsPlaying())
	Equal(0, #ns.GetProblems())
end)

Test("a reminder and its cover are drawn in full, however see-through the frame is", function()
	Mage()
	local ns = Login()
	ns.db.alpha = 0.5
	ns.db.units.player.calm = 0.4
	ns.Refresh()
	local frame = PugUnitFrames_player
	Buffed(INTELLECT)
	Near(0.2, M.SeenAlpha(frame.body), "the plate: at half, and fainter still with nothing going on")
	local spot = Reminders(frame)[1]
	Near(1, M.SeenAlpha(spot), "the reminder")
	Near(1, M.SeenAlpha((Cover(frame, spot))), "half a cover would let the reminder blink through a buff that is on")
end)

Test("icons that stand on the same side start after the reminders", function()
	Caster("PRIEST", { FORTITUDE, INNER_FIRE })
	PugUnitFramesDB = { schema = 3, profiles = { Default = CopyTable(BENCH) } }
	local player = PugUnitFramesDB.profiles.Default.units.player
	player.debuffs, player.debuffSide = 4, "right"
	local ns = Login()
	local frame, cfg = PugUnitFrames_player, ns.db.units.player
	local container = frame.auras.sides.right.container
	Equal(2, #Reminders(frame))
	Equal(4 + cfg.auraSize + 4, container.anchors[1][4], "past the column of reminders and a gap")

	M.knownSpells[DIVINE_SPIRIT] = true
	M.Fire("SPELLS_CHANGED")
	local spots = Reminders(frame)
	Equal(3, #spots, "a third buff starts a second column")
	Equal(cfg.auraSize + 2, spots[3].anchors[1][4])
	Equal(0, spots[3].anchors[1][5])
	Equal(4 + 2 * (cfg.auraSize + 2) - 2 + 4, container.anchors[1][4], "and the icons move out past that one too")

	cfg.reminders = false
	ns.Refresh()
	Equal(4, container.anchors[1][4], "without reminders the icons are at the plate's end, as before")
	Equal(0, #ns.GetProblems())
end)

Test("the reminders stand at the plate's right end or at its left, as the player chooses, nearest the plate either way", function()
	-- A player's request: "the option to choose whether to display (Remind me of missing class
	-- buffs) on the left or on the right".
	Caster("PRIEST", { FORTITUDE, INNER_FIRE, DIVINE_SPIRIT })
	PugUnitFramesDB = { schema = 3, profiles = { Default = CopyTable(BENCH) } }
	local player = PugUnitFramesDB.profiles.Default.units.player
	player.debuffs, player.debuffSide, player.buffs, player.buffSide = 4, "left", 4, "right"
	local ns = Login()
	local frame, cfg = PugUnitFrames_player, ns.db.units.player
	local holder = frame.reminders.holder
	local left, right = frame.auras.sides.left.container, frame.auras.sides.right.container
	local step = cfg.auraSize + 2
	local columns = 2 * step - 2 -- three buffs beside a plate two icons high: two columns

	Equal("right", cfg.reminderSide, "settings from before there was a choice keep them where they were")
	Equal(1, #holder.anchors)
	Equal("TOPLEFT", holder.anchors[1][1])
	Equal("TOPRIGHT", holder.anchors[1][3])
	Equal(4, holder.anchors[1][4])
	local spots = Reminders(frame)
	Equal(3, #spots)
	Equal("TOPLEFT", spots[1].anchors[1][1])
	Equal(0, spots[1].anchors[1][4])
	Equal(step, spots[3].anchors[1][4], "the second column further out, to the right")
	Equal(4 + columns + 4, right.anchors[1][4], "icons on the right start past them")
	Equal(-4, left.anchors[1][4], "icons on the left at the plate's end")

	cfg.reminderSide = "left"
	ns.Refresh()
	Equal(1, #holder.anchors)
	Equal("TOPRIGHT", holder.anchors[1][1], "the holder's right corner")
	Equal(frame.body, holder.anchors[1][2])
	Equal("TOPLEFT", holder.anchors[1][3], "at the plate's left end")
	Equal(-4, holder.anchors[1][4])
	Equal(0, holder.anchors[1][5])
	Equal(columns, holder:GetWidth())
	spots = Reminders(frame)
	Equal(3, #spots)
	Equal(1, #spots[1].anchors)
	Equal("TOPRIGHT", spots[1].anchors[1][1], "the first place is the one at the plate")
	Equal(0, spots[1].anchors[1][4])
	Equal(0, spots[2].anchors[1][4])
	Equal(-step, spots[2].anchors[1][5], "the second under it")
	Equal(-step, spots[3].anchors[1][4], "and the second column further out, to the left")
	Equal(0, spots[3].anchors[1][5])
	Equal(-(4 + columns + 4), left.anchors[1][4], "now the icons on the left start past them")
	Equal(4, right.anchors[1][4], "and the ones on the right are back at the plate's end")
	for index, spot in ipairs(spots) do
		Equal(spot, (Cover(frame, spot)).anchors[1][2], "cover " .. index .. " still lies over its reminder")
	end
	Buffed(FORTITUDE)
	True((Cover(frame, spots[1])):IsVisible(), "and the game still covers a buff that is on")

	-- A buff unlearned while they stand on the left: the icons there move in.
	M.knownSpells[DIVINE_SPIRIT] = nil
	M.Fire("SPELLS_CHANGED")
	Equal(2, #Reminders(frame))
	Equal(-(4 + step - 2 + 4), left.anchors[1][4], "one column now")
	Equal(4, right.anchors[1][4])

	cfg.reminders = false
	ns.Refresh()
	Equal(-4, left.anchors[1][4], "without reminders the icons on the left are at the plate's end")

	cfg.reminders, cfg.reminderSide = true, "right"
	ns.Refresh()
	Equal("TOPLEFT", holder.anchors[1][1], "and back at the right end")
	Equal(4 + step - 2 + 4, right.anchors[1][4])
	Equal(-4, left.anchors[1][4])
	for _, kind in ipairs({ "target", "targettarget", "focus", "focustarget", "pet", "party", "partypet", "raid" }) do
		Equal(nil, ns.db.units[kind].reminderSide, kind .. " has no such setting")
	end
	Equal(0, #ns.GetProblems())
	Equal(0, #M.blocked)
end)

Test("a side for the reminders that is no side at all is put right when the settings are read", function()
	Mage()
	PugUnitFramesDB = { schema = 3, profiles = { Default = { units = { player = { reminderSide = "above" } } } } }
	local ns = Login()
	Equal("right", ns.db.units.player.reminderSide)
	Equal("TOPLEFT", PugUnitFrames_player.reminders.holder.anchors[1][1])
	Equal(2, #Reminders(PugUnitFrames_player))
	Equal(0, #ns.GetProblems())
end)

Test("the options offer the reminders' side on the player's frame only, and it moves them at once", function()
	Mage()
	local ns = Login()
	Settings.OpenToCategory(ns.Options.framesCategory:GetID())
	local page = ns.Options.pages.frames
	page.sections.icons:Click()
	True(page.controls.reminders:IsShown())
	local choice = page.controls.reminderSide
	True(choice:IsShown(), "on the player's frame")
	Equal("Right", choice.children[1]:GetText())
	choice.children[1]:Click("LeftButton")
	Equal("left", ns.db.units.player.reminderSide)
	Equal("Left", choice.children[1]:GetText())
	Equal("TOPRIGHT", PugUnitFrames_player.reminders.holder.anchors[1][1], "the reminders are at the left end")
	Equal(2, #Reminders(PugUnitFrames_player))
	choice.children[1]:Click("LeftButton")
	Equal("right", ns.db.units.player.reminderSide, "round the end")
	page.tabs.target:Click()
	False(choice:IsShown(), "no other frame has reminders")
	Equal(0, #ns.GetProblems())
end)

Test("a druid is reminded of Thorns as well as Mark of the Wild", function()
	local MARK, THORNS = 1126, 467
	SPELLS[MARK] = { name = "Mark of the Wild", icon = 136078 }
	SPELLS[THORNS] = { name = "Thorns", icon = 136104 }
	Caster("DRUID", { MARK, THORNS })
	local ns = Login()
	local frame, cfg = PugUnitFrames_player, ns.db.units.player
	local spots = Reminders(frame)
	Equal(2, #spots, "two buffs a druid keeps up")
	Equal(136078, spots[1].icon.texture, "Mark of the Wild first")
	Equal(136104, spots[2].icon.texture, "Thorns under it")
	Equal(-(cfg.auraSize + 2), spots[2].anchors[1][5])
	Buffed(9910) -- Thorns at its highest rank, and no Mark
	False((Cover(frame, spots[1])):IsVisible(), "Mark of the Wild is missing")
	True((Cover(frame, spots[2])):IsVisible(), "Thorns is on, at any rank")
	Buffed(MARK)
	True((Cover(frame, spots[1])):IsVisible())
	False((Cover(frame, spots[2])):IsVisible(), "and now Thorns is the one that blinks")
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Buff reminders: Mark of the Wild, Thorns."))
	Equal(0, #ns.GetProblems())
end)

Test("a buff the player no longer knows gives up its place, cover and all", function()
	Caster("PRIEST", { FORTITUDE, INNER_FIRE, DIVINE_SPIRIT })
	local ns = Login()
	local frame, cfg = PugUnitFrames_player, ns.db.units.player
	local spots = Reminders(frame)
	Equal(3, #spots)
	local innerFire, spirit = spots[2], spots[3]
	Buffed(INNER_FIRE)
	True((Cover(frame, innerFire)):IsVisible())

	M.knownSpells[INNER_FIRE] = nil -- unlearned, with the buff still on for a while
	M.Fire("SPELLS_CHANGED")
	spots = Reminders(frame)
	Equal(2, #spots)
	Equal(spirit, spots[2], "the next one moves up")
	Equal(-(cfg.auraSize + 2), spirit.anchors[1][5], "into its place")
	False(innerFire:IsVisible(), "the old reminder is gone")
	False((Cover(frame, innerFire)):IsVisible(), "and its cover with it, though the buff is still on: it would lie over the other's place")

	M.knownSpells[INNER_FIRE] = true
	M.Fire("SPELLS_CHANGED")
	Equal(3, #Reminders(frame), "learned again, it is back")
	True((Cover(frame, innerFire)):IsVisible(), "covered, the buff being on")
	Equal(0, #ns.GetProblems())
end)

Test("a place belongs to its class's buff: nothing made for one class is used for another", function()
	Mage()
	local ns = Login()
	local frame = PugUnitFrames_player
	local mage = Reminders(frame)
	Equal(2, #mage)
	-- A player's class does not change in the game. The simulator's does, and found this out.
	M.units.player.class = "PRIEST"
	M.knownSpells[FORTITUDE], M.knownSpells[INNER_FIRE] = true, true
	M.Fire("SPELLS_CHANGED")
	local priest = Reminders(frame)
	Equal(2, #priest)
	True(priest[1] ~= mage[1] and priest[2] ~= mage[2], "the priest's places are their own")
	False(mage[1]:IsVisible() or mage[2]:IsVisible(), "and the mage's are put away")
	Equal(135987, priest[1].icon.texture, "Power Word: Fortitude")
	Buffed(INTELLECT, INNER_FIRE)
	False((Cover(frame, mage[1])):IsVisible(), "a mage's buff lights nothing now")
	False((Cover(frame, priest[1])):IsVisible(), "Fortitude is missing")
	True((Cover(frame, priest[2])):IsVisible(), "Inner Fire is on, under the priest's own button")
	Equal(0, #ns.GetProblems())
end)

Test("/pug status names the buffs the player is reminded of", function()
	Mage()
	local ns = Login()
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Buff reminders: Arcane Intellect, Ice Armor."))
	Equal(0, #ns.GetProblems())
end)

Test("/pug status says so when the player knows none of the class's buffs yet", function()
	Mage({})
	local ns = Login()
	Equal(0, #Reminders(PugUnitFrames_player))
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Buff reminders: no spell of this class's buffs known."))
	Equal(0, #ns.GetProblems())
end)

Test("where the game cannot tell auras apart by spell, no reminder is shown and the rest of the frame stands", function()
	M.noSpellFilters = true
	Mage()
	local ns = Login()
	local frame = PugUnitFrames_player
	Equal(0, #Reminders(frame), "a reminder without a cover would blink for good")
	for _, made in ipairs(frame.reminders.under.children) do
		False(made:IsVisible(), "not even one that was begun")
	end
	False(frame.active.Reminders, "the element is left out")
	True(frame.active.Health and frame.active.CastBar, "the others are there")
	local problems = ns.GetProblems()
	Equal(1, #problems, "and the refusal is on the list")
	True(problems[1].text:find("includeSpellIDs", 1, true), "naming what the game would not take")
	M.luaErrors = {} -- expected in this scenario
end)

Test("a cover the game would not take its parts for leaves its reminder unseen", function()
	M.brokenAuraParts = true
	Mage()
	PugUnitFramesDB = { schema = 3, profiles = { Default = CopyTable(BENCH) } }
	PugUnitFramesDB.profiles.Default.units.target.buffs = 0
	PugUnitFramesDB.profiles.Default.units.target.debuffs = 0
	local ns = Login()
	local frame = PugUnitFrames_player
	Equal(0, #Reminders(frame), "a cover with no picture covers nothing")
	True(#ns.GetProblems() > 0, "the refusal is on the list")
	True(frame.active.Reminders, "and the element stays on, for a buff learned later")
	M.luaErrors = {} -- expected in this scenario
end)

Test("the list of class buffs is whole: numbers, none of them twice for a class", function()
	Player("MAGE")
	local ns = Login()
	local buffs = ns.Elements.Reminders.buffs
	local classes = 0
	for class, groups in pairs(buffs) do
		classes = classes + 1
		True(#groups > 0, class .. " has a buff")
		local seen = {}
		for index, spells in ipairs(groups) do
			True(#spells > 0, class .. " " .. index .. " has spells")
			for _, spell in ipairs(spells) do
				True(type(spell) == "number" and spell > 0 and spell == math.floor(spell), class .. ": " .. tostring(spell))
				False(seen[spell], class .. " lists " .. tostring(spell) .. " twice: one buff would cover two reminders")
				seen[spell] = true
			end
		end
	end
	Equal(6, classes)
	True(buffs.MAGE and buffs.PRIEST and buffs.DRUID and buffs.PALADIN and buffs.WARLOCK and buffs.HUNTER)
end)

Test("any mix of the settings around them lays the reminders out without an error, in and out of a fight", function()
	Caster("PRIEST", { FORTITUDE, INNER_FIRE, DIVINE_SPIRIT })
	local ns = Login()
	local frame, cfg = PugUnitFrames_player, ns.db.units.player
	local state = 20261204
	local function Pick(count)
		state = (state * 1103515245 + 12345) % 2147483648
		return math.floor(state / 65536) % count + 1
	end
	local heights, sizes, sides = { 16, 24, 34, 46, 80 }, { 10, 15, 22, 30, 44 }, { "below", "above", "right", "left", "inside" }
	for round = 1, 40 do
		cfg.height, cfg.auraSize = heights[Pick(#heights)], sizes[Pick(#sizes)]
		cfg.buffs, cfg.debuffs = Pick(6) - 1, Pick(6) - 1
		cfg.buffSide, cfg.debuffSide = sides[Pick(#sides)], sides[Pick(#sides)]
		cfg.reminders = Pick(4) > 1
		cfg.reminderSide = Pick(2) == 1 and "right" or "left"
		ns.db.alpha = Pick(2) == 1 and 1 or 0.6
		ns.Refresh()
		if round % 3 == 0 then
			M.SetCombat(true)
			Buffed(Pick(2) == 1 and FORTITUDE or INNER_FIRE)
			M.knownSpells[DIVINE_SPIRIT] = Pick(2) == 1 or nil
			M.Fire("SPELLS_CHANGED")
			M.Advance(1)
			M.SetCombat(false)
		end
		local spots = Reminders(frame)
		if cfg.reminders then
			Equal(M.knownSpells[DIVINE_SPIRIT] and 3 or 2, #spots, "round " .. round)
			Equal(cfg.reminderSide == "left" and "TOPRIGHT" or "TOPLEFT", frame.reminders.holder.anchors[1][1], "round " .. round .. ": at the end asked for")
			for _, spot in ipairs(spots) do
				local cover = Cover(frame, spot)
				Equal(spot, cover.anchors[1][2], "round " .. round .. ": every reminder has its cover over it")
				Equal(cfg.auraSize, spot:GetWidth(), "round " .. round)
			end
		else
			Equal(0, #spots, "round " .. round)
		end
		if #ns.GetProblems() > 0 then
			error("round " .. round .. ": " .. ns.GetProblems()[1].text)
		end
		Equal(0, #M.blocked, "round " .. round .. ": nothing refused")
	end
end)

---------------------------------------------------------------------------
-- The cast's time in numbers
---------------------------------------------------------------------------
Test("a cast's time stands on its bar in numbers, what is left and the whole, written by the game", function()
	local ns = Login()
	local cast = PugUnitFrames_player.cast
	False(cast.time:IsVisible(), "no cast, no numbers")
	Cast("player", { name = "Heal", icon = 3, start = M.now, length = 2.5, id = 4 })
	True(cast.time:IsVisible())
	PlainValue(cast.time.text, "the player's own cast is open")
	Equal("2.5s / 2.5s", cast.time.text, "written at once, not a tick later")
	M.Advance(1)
	Equal("1.5s / 2.5s", cast.time.text, "and kept by the game as time passes")
	True(cast.clock:IsEnabled())
	Equal("RIGHT", cast.time.justify, "at the end of the bar")

	Cast("player", nil)
	False(cast:IsShown())
	False(cast.clock:IsEnabled(), "a bar that is put away has the game write nothing")
	Cast("player", { name = "Smite", icon = 4, start = M.now, length = 2, id = 5 })
	Equal("2.0s / 2.0s", cast.time.text, "the next cast has its own time")
	Equal(0, #ns.GetProblems())
end)

Test("someone else's cast has its numbers too: the time is sealed, and goes from the game to the game", function()
	local ns = Login()
	M.SetCombat(true)
	Target(HOGGER)
	local cast = PugUnitFrames_target.cast
	Cast("target", { name = "Fireball", icon = 135812, start = M.now, length = 3, id = 7 })
	M.Advance(0.5)
	True(cast.time:IsVisible())
	Sealed(cast.time.text, "the addon could not have written this")
	Equal("2.5s / 3.0s", Value(cast.time.text))
	Equal(3, M.SpanOf(cast.bar.timer.duration).length, "the bar runs as before")
	Equal(0, #M.blocked)
	Equal(0, #ns.GetProblems())
end)

Test("a channel counts down the same way, and the party's bars start with the time left alone", function()
	local ns = Login()
	Party(2)
	local button = PartyButton(ns, 1)
	ns.db.units.party.castbar = true
	ns.Refresh()
	local cast = button.cast
	Cast("party1", { name = "Mind Flay", icon = 9, start = M.now, length = 3, id = 2, channel = true })
	M.Advance(1)
	Equal("2.0s", Value(cast.time.text), "what is left of the channel")
	Equal("left", ns.db.units.party.castTime)
	Equal(0, #ns.GetProblems())
end)

Test("the numbers are a setting of each cast bar, and the spell's name has the room they leave", function()
	local ns = Login()
	local cast, cfg = PugUnitFrames_player.cast, ns.db.units.player
	local square = cfg.castHeight - 2
	local size = ns.db.fontSize - 1
	Equal("both", cfg.castTime)
	local room = math.ceil(7.6 * size)
	Equal(room, cast.time:GetWidth(), "room for the time left and the whole")
	Equal(-(square + 4), cast.time.anchors[1][4], "before the shield's place")
	Equal(-(square + 4) - (room + 4), cast.text.anchors[2][4], "the name ends before the numbers")

	cfg.castTime = "left"
	ns.Refresh()
	Cast("player", { name = "Heal", icon = 3, start = M.now, length = 2.5, id = 4 })
	Equal("2.5s", cast.time.text, "the time left alone")
	Equal(math.ceil(3.4 * size), cast.time:GetWidth(), "which takes less room")

	cfg.castTime = "none"
	ns.Refresh()
	False(cast.time:IsVisible(), "switched off")
	Equal(nil, cast.clock, "no binding is in use")
	False(cast.clocks.left:IsEnabled() or cast.clocks.both:IsEnabled(), "and the game writes nothing")
	Equal(-(square + 4), cast.text.anchors[2][4], "the name has the bar up to the shield's place, as before")
	Cast("player", { name = "Smite", icon = 4, start = M.now, length = 2, id = 5 })
	M.Advance(0.5)
	False(cast.time:IsVisible())
	Equal("2.5s", cast.time.text, "nothing new was written")
	Equal(0, #ns.GetProblems())
end)

Test("the numbers start on: time left and whole on player, target and focus, time left on pet and party, also for settings that exist", function()
	PugUnitFramesDB = { schema = 3, profiles = { Default = { units = { player = { width = 250 }, party = { castbar = true } } } } }
	local ns = Login()
	local units = ns.db.units
	Equal("both", units.player.castTime)
	Equal("both", units.target.castTime)
	Equal("both", units.focus.castTime)
	Equal("left", units.pet.castTime)
	Equal("left", units.party.castTime)
	Equal(nil, units.raid.castTime, "frames without a cast bar have no such setting")
	Equal(nil, units.targettarget.castTime)
	Equal(250, units.player.width, "and what was set is kept")
end)

Test("an interrupted cast shows no numbers while it stands in red, and the next cast has them again", function()
	local ns = Login()
	local cast = PugUnitFrames_player.cast
	Cast("player", { name = "Heal", icon = 3, start = M.now, length = 2, id = 4 })
	M.units.player.cast = nil
	M.Fire("UNIT_SPELLCAST_INTERRUPTED", "player")
	True(cast:IsShown(), "held")
	False(cast.time:IsVisible(), "no time beside the word Interrupted")
	Cast("player", { name = "Smite", icon = 4, start = M.now, length = 2, id = 6 })
	True(cast.time:IsVisible())
	Equal("2.0s / 2.0s", cast.time.text)
	Equal(0, #ns.GetProblems())
end)

Test("on a client without the game's formatter the cast bar is drawn as ever, without numbers", function()
	C_StringUtil.CreateSecondsFormatter = nil
	local ns = Login()
	Target(HOGGER)
	local cast = PugUnitFrames_target.cast
	Cast("target", { name = "Fireball", icon = 135812, start = M.now, length = 2.5, id = 7 })
	True(cast:IsShown(), "the bar is there")
	Equal("Fireball", Value(cast.text.text))
	False(cast.time:IsVisible(), "the numbers are not")
	True(PugUnitFrames_target.active.CastBar, "and the element stays on")
	local square = ns.db.units.target.castHeight - 2
	Equal(-(square + 4), cast.text.anchors[2][4], "the name has the whole bar")
	True(#ns.GetProblems() > 0, "the refusal is on the list")
	M.printed = {}
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Time on the cast bar: not available on this client."))
	M.luaErrors = {} -- expected in this scenario
end)

Test("on a client without the game's text binding the cast bar is drawn as ever, without numbers", function()
	C_DurationUtil.CreateDurationTextBinding = nil
	local ns = Login()
	local cast = PugUnitFrames_player.cast
	Cast("player", { name = "Heal", icon = 3, start = M.now, length = 2, id = 4 })
	True(cast:IsShown())
	False(cast.time:IsVisible())
	True(PugUnitFrames_player.active.CastBar)
	-- The list keeps one entry for an error and counts how often it came.
	local function Said()
		local times = 0
		for _, problem in ipairs(ns.GetProblems()) do
			times = times + problem.count
		end
		return times
	end
	local before = Said()
	True(before > 0, "said once for each bar")
	ns.Refresh()
	Cast("player", { name = "Smite", icon = 4, start = M.now, length = 2, id = 5 })
	Equal(before, Said(), "and not again with every layout and every cast")
	M.luaErrors = {} -- expected in this scenario
end)

Test("a game that will not take someone else's cast for the numbers still has the bar, and is asked once", function()
	M.bindingsRefuseSealed = true
	local ns = Login()
	Target(HOGGER)
	local cast = PugUnitFrames_target.cast
	Cast("target", { name = "Fireball", icon = 135812, start = M.now, length = 2.5, id = 7 })
	True(cast:IsShown(), "the bar is up")
	Equal(2.5, M.SpanOf(cast.bar.timer.duration).length, "and runs")
	False(cast.time:IsVisible(), "without numbers")
	local problems = ns.GetProblems()
	Equal(1, #problems, "the refusal is on the list")
	Equal(1, problems[1].count)
	Cast("target", { name = "Shadow Bolt", icon = 1, start = M.now, length = 3, id = 8 })
	True(cast:IsShown())
	Equal(1, ns.GetProblems()[1].count, "the second cast does not ask again")

	-- The player's own cast is open, and has its numbers all the same.
	local own = PugUnitFrames_player.cast
	Cast("player", { name = "Heal", icon = 3, start = M.now, length = 2, id = 4 })
	Equal("2.0s / 2.0s", own.time.text)
	M.luaErrors = {} -- expected in this scenario
end)

Test("whether the game fills the two-number pattern is tried once, on a span of the addon's own", function()
	local ns = Login()
	Equal(1, M.durationsMade, "one trial")
	for _ = 1, 5 do
		ns.Refresh()
	end
	Target(HOGGER)
	Cast("target", { name = "Fireball", icon = 135812, start = M.now, length = 3, id = 7 })
	Equal(1, M.durationsMade, "however often the frames are laid out and whoever casts")
	Equal(0, #ns.GetProblems())
end)

Test("a game that does not fill the pattern writes the time left alone, where both were asked for", function()
	M.bindingsIgnorePatterns = true -- the simulator is such a client: "{} / {}" comes out as it went in
	local ns = Login()
	local cast, cfg = PugUnitFrames_player.cast, ns.db.units.player
	Equal("both", cfg.castTime, "the setting is left as it is")
	Cast("player", { name = "Heal", icon = 3, start = M.now, length = 2.5, id = 4 })
	M.Advance(1)
	Equal("1.5s", cast.time.text, "the time left, and no pattern on the bar")
	Equal(math.ceil(3.4 * (ns.db.fontSize - 1)), cast.time:GetWidth(), "in the room that takes")
	Equal(0, #ns.GetProblems(), "which is no error")
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Time on the cast bar: 2.5s (this client writes the time left only: {} / {})."), "and the status says what came of the trial")
end)

Test("a game that hands even the trial's text back sealed is not looked into, and writes the time left alone", function()
	M.bindingsSealEverything = true
	local ns = Login()
	local cast = PugUnitFrames_player.cast
	Cast("player", { name = "Heal", icon = 3, start = M.now, length = 2.5, id = 4 })
	Equal("2.5s", cast.time.text, "what cannot be checked is not relied on")
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Time on the cast bar: 2.5s (this client writes the time left only: nil)."), "nothing sealed is carried along, into the report or anywhere")
	Equal(0, #ns.GetProblems(), "and a sealed text is left alone")
end)

Test("each way of writing the time has a binding of its own, and only the one in use writes", function()
	local ns = Login()
	local cast, cfg = PugUnitFrames_player.cast, ns.db.units.player
	local both = cast.clocks.both
	True(both and cast.clock == both)
	Cast("player", { name = "Heal", icon = 3, start = M.now, length = 10, id = 4 })
	cfg.castTime = "left"
	ns.Refresh()
	local left = cast.clocks.left
	True(left and left ~= both, "a second binding, the first not set up afresh")
	Equal(left, cast.clock)
	False(both:IsEnabled(), "the first rests")
	True(left:IsEnabled(), "and the cast on show went to the second")
	M.Advance(1)
	Equal("9.0s", cast.time.text)
	cfg.castTime = "both"
	ns.Refresh()
	Equal(both, cast.clock, "back to the first, which was kept")
	False(left:IsEnabled())
	M.Advance(1)
	Equal("8.0s / 10.0s", cast.time.text)
	Equal(0, #ns.GetProblems())
end)

Test("/pug status shows the numbers as the game's own formatter writes them", function()
	local ns = Login()
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Time on the cast bar: 2.5s / 5.0s."))
	Equal(0, #ns.GetProblems())
end)

---------------------------------------------------------------------------
-- The party's pets
---------------------------------------------------------------------------
-- Gives one of the others in the party a pet, or with no fields takes it away, as the game
-- would: its header for pets lists them again, then everyone is told.
local function PartyPet(index, fields)
	local pet
	if fields then
		pet = {
			name = "Pet" .. index, level = 58, playerControlled = true, inGroup = true, reaction = 5,
			health = 900, healthMax = 1200, powerType = 2, powerToken = "FOCUS", power = 60, powerMax = 100,
		}
		for key, value in pairs(fields) do
			pet[key] = value
		end
	end
	M.SetUnit("partypet" .. index, pet)
	M.PetChanged("party" .. index)
	M.UpdateUnitWatch()
end

local function PetButton(ns, index)
	return ns.Group.Get("partypet"):GetAttribute("child" .. index)
end

Test("the pets of the others in the party have frames of their own, in the party's order", function()
	local ns = Login()
	Party(3)
	local header = ns.Group.Get("partypet")
	True(header, "a group of its own")
	True(header.listsPets, "the game's own header for pets")
	Equal(nil, PetButton(ns, 1), "nobody has a pet out: no frames")

	PartyPet(1, { name = "Boar" })
	PartyPet(3, { name = "Imp" })
	local first, second = PetButton(ns, 1), PetButton(ns, 2)
	Equal("partypet1", first.unit)
	Equal("partypet3", second.unit, "the next pet there is, whoever's it is")
	Equal("partypet", first.kind)
	True(first:IsVisible())
	True(second:IsVisible())
	Equal("Boar", Value(first.texts.name.text), "by its name")
	Equal("Imp", Value(second.texts.name.text))
	local cfg = ns.db.units.partypet
	Equal(cfg.width, first:GetWidth(), "at the size its settings say")
	Equal(cfg.height, first:GetHeight())
	True(first.active.Health, "with its health")
	True(first.active.Power, "and what it runs on")
	Equal("target", first:GetAttribute("type1"), "a click targets it")
	Equal("togglemenu", first:GetAttribute("*type2"), "a right click opens its menu")
	True(ClickCastFrames[first], "and it is offered to addons that bind spells to clicks")
	Equal("TOP", header:GetAttribute("point"), "under one another, as its settings start")
	Equal(-(cfg.spacing), header:GetAttribute("yOffset"))

	-- The player's own pet has its own frame and is not among them.
	M.SetUnit("pet", { name = "Cat", playerControlled = true, reaction = 5 })
	M.PetChanged("player")
	M.UpdateUnitWatch()
	Equal(nil, PetButton(ns, 3), "two pets of the others, two frames")
	True(PugUnitFrames_pet:IsShown())

	-- One is sent away: those left move up.
	PartyPet(1, nil)
	Equal("partypet3", PetButton(ns, 1).unit)
	Equal("Imp", Value(PetButton(ns, 1).texts.name.text))
	False(PetButton(ns, 2):IsVisible(), "and a frame is left over, out of sight")
	Equal(0, #ns.GetProblems())
end)

Test("a pet called in the middle of a fight gets its frame there and then", function()
	local ns = Login()
	Party(2)
	M.SetCombat(true)
	PartyPet(2, { name = "Voidwalker" })
	local button = PetButton(ns, 1)
	True(button and button:IsVisible(), "made by the game, in the fight")
	Equal("partypet2", button.unit)
	Equal("Voidwalker", Value(button.texts.name.text), "and drawn")
	Equal(ns.db.units.partypet.width, button:GetWidth(), "at its size")
	M.SetCombat(false)
	Equal(0, #ns.GetProblems())
end)

Test("a pet changed for another is drawn again, though its frame keeps its unit", function()
	local ns = Login()
	Party(1)
	PartyPet(1, { name = "Boar", health = 900 })
	local button = PetButton(ns, 1)
	Equal("Boar", Value(button.texts.name.text))
	-- Another creature under the same unit: the game's header has nothing to change.
	M.units.partypet1.name = "Wolf"
	M.PetChanged("party1")
	Equal("partypet1", button.unit)
	Equal("Wolf", Value(button.texts.name.text), "the new pet's name")
	Equal(0, #ns.GetProblems())
end)

Test("the party's pets start beside the party frames, level with the first member", function()
	PugUnitFramesDB = {}
	local ns = Login()
	local party, pets = ns.db.units.party, ns.db.units.partypet
	True(pets.enabled, "there from the start")
	local room = ns.Elements.Auras.Room(party)
	True(room.right > 0, "the party starts with its debuffs at its right")
	Equal(math.floor(party.x + (party.width + room.right + 10) * party.scale + 0.5), pets.x, "past the party's plates and their icons")
	Equal(party.y, pets.y)
	Equal(party.growth, pets.growth, "running the way the party runs")
	Equal(ns.Defaults.UNITS.partypet.x, pets.x, "which is the place the starting settings name")
	Equal(ns.Defaults.UNITS.partypet.y, pets.y)
	local header = ns.Group.Get("partypet")
	Equal("TOPLEFT", header.anchors[1][1], "the group is placed by its corner")
	Near(pets.x / pets.scale, header.anchors[1][4])
	Near(pets.y / pets.scale, header.anchors[1][5])
	Equal(0, #ns.GetProblems())
end)

Test("settings saved before there were frames for the pets get them beside their own party frames", function()
	PugUnitFramesDB = { schema = 3, profiles = { Default = { units = {
		party = { x = 100, y = 50, scale = 1, growth = "up", buffs = 0, debuffs = 0 },
	} } } }
	local ns = Login()
	local party, pets = ns.db.units.party, ns.db.units.partypet
	Equal(100 + party.width + 10, pets.x, "at the right of where that player's party stands")
	Equal(50, pets.y)
	Equal("up", pets.growth, "growing upwards as it does")
	Equal("BOTTOMLEFT", ns.Group.Get("partypet").anchors[1][1], "from the same corner")
	Equal(3, PugUnitFramesDB.schema, "the saved settings are laid out as before")
	Equal(0, #ns.GetProblems())
end)

Test("a party that stands side by side has the pets underneath, and a party at the screen's right edge has them at its left", function()
	PugUnitFramesDB = { schema = 3, profiles = {
		Default = { units = { party = { x = -300, y = 200, scale = 1, growth = "right", buffs = 0, debuffs = 0, castbar = true, castHeight = 12 } } },
		Edge = { units = { party = { x = 600, y = 0, scale = 1, growth = "down", buffs = 0, debuffs = 0 } } },
	} }
	local ns = Login()
	local party, pets = ns.db.units.party, ns.db.units.partypet
	Equal(-300, pets.x, "under the row's start")
	Equal(200 - (party.height + 12 + 3 + 10), pets.y, "below the plates and their cast bars")
	Equal("right", pets.growth)

	-- At the right there is no room for them on the screen: they stand at the party's left.
	local edge = PugUnitFramesDB.profiles.Edge.units.partypet
	Equal(600 - 10 - edge.width, edge.x, "their right end short of the party's left")
	Equal(0, edge.y)
	True(600 + 200 + 10 + edge.width > UIParent:GetWidth() / 2 - 12, "(the right would have been off the screen)")
	Equal(0, #ns.GetProblems())
end)

Test("pets a player has placed stay where they were put, and a reset puts them beside the party again", function()
	PugUnitFramesDB = { schema = 3, profiles = { Default = { units = {
		party = { x = 100, y = 50, scale = 1, buffs = 0, debuffs = 0 },
		partypet = { x = 7, y = 9, growth = "right" },
	} } } }
	local ns = Login()
	local pets = ns.db.units.partypet
	Equal(7, pets.x)
	Equal(9, pets.y)
	Equal("right", pets.growth, "nor is anything else of theirs touched")
	SlashCmdList.PUGUNITFRAMES("reset partypet")
	pets = ns.db.units.partypet
	Equal(100 + ns.db.units.party.width + 10, pets.x, "beside the party, where it stands now")
	Equal(50, pets.y)
	Equal("down", pets.growth)
	Equal(100, ns.db.units.party.x, "the party is left where it was")

	-- Everything reset on a wide screen: the party goes to its place there, the pets with it.
	UIParent.width = 2134
	SlashCmdList.PUGUNITFRAMES("reset all")
	local party = ns.db.units.party
	Equal(-652, party.x)
	local room = ns.Elements.Auras.Room(party)
	Equal(math.floor(-652 + (party.width + room.right + 10) * party.scale + 0.5), ns.db.units.partypet.x)
	Equal(35, ns.db.units.partypet.y)
	Equal(0, #ns.GetProblems())
end)

Test("the party's pets step aside in a raid with the party frames, and can be switched off", function()
	local ns = Login() -- the bench has the raid frames on, which hide the party frames in a raid
	Party(2)
	PartyPet(1, { name = "Boar" })
	local header = ns.Group.Get("partypet")
	True(header:IsShown())
	True(PetButton(ns, 1):IsVisible())
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Party pets: 1 on screen."), "/pug status counts them")
	-- A second pet comes and goes: its frame is left over, out of sight, and is not counted.
	PartyPet(2, { name = "Imp" })
	M.printed = {}
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Party pets: 2 on screen."))
	PartyPet(2, nil)
	True(PetButton(ns, 2) ~= nil and not PetButton(ns, 2):IsVisible())
	M.printed = {}
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Party pets: 1 on screen."), "only the frames that are up")

	Raid(12)
	M.UpdateUnitWatch()
	False(ns.Group.Get("party"):IsShown(), "in a raid the party frames are away")
	False(header:IsShown(), "and the pets with them")
	Party(2)
	M.UpdateUnitWatch()
	True(header:IsShown(), "back in a party")

	ns.db.units.partypet.enabled = false
	ns.Refresh()
	False(header:IsShown(), "switched off")
	False(PetButton(ns, 1):IsVisible())
	M.printed = {}
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Party pets: switched off."))
	ns.db.units.partypet.enabled = true
	ns.Refresh()
	True(PetButton(ns, 1):IsVisible(), "and on again")
	Equal(0, #ns.GetProblems())
end)

Test("the party's pets have a handle to move them by, the size of four pets", function()
	local ns = Login()
	ns.Movers.SetLocked(false)
	local cfg, handle = ns.db.units.partypet, Handle("partypet")
	True(handle and handle:IsShown())
	Equal("TOPLEFT", handle.point, "measured from the group's corner")
	Equal(cfg.width, handle:GetWidth())
	Equal(4 * cfg.height + 3 * cfg.spacing, handle:GetHeight())
	handle.dropped = { "TOPLEFT", UIParent, "CENTER", -40, 120 }
	handle:GetScript("OnDragStop")(handle)
	handle.dropped = nil
	Equal(-40, cfg.x)
	Equal(120, cfg.y)
	Equal(-40, ns.Group.Get("partypet").anchors[1][4], "the group went there")
	Equal(0, #ns.GetProblems())
end)

Test("the options have a page for the party's pets, and the row of frames wraps where it runs out of room", function()
	local ns = Login()
	Settings.OpenToCategory(ns.Options.framesCategory:GetID())
	local page = ns.Options.pages.frames
	local tab = page.tabs.partypet
	True(tab, "a tab of its own")
	Equal("Party pets", tab:GetText())
	-- Nine frames since 0.3.13 (the focus's target): in English too the row takes a second line.
	Equal(-44, page.tabs.party.anchors[1][5], "the party's tab ends the first line")
	Equal(-70, tab.anchors[1][5], "and this one starts a second")
	Equal(16, tab.anchors[1][4], "at the left")
	Equal(-70, page.tabs.raid.anchors[1][5])
	Equal(26, page.lowered)
	for kind, other in pairs(page.tabs) do
		True(other.anchors[1][4] + other:GetWidth() <= 666, kind .. " ends on the page")
	end
	tab:Click()
	Equal("partypet", page.kind)
	True(page.controls.enabled:IsShown())
	True(page.controls.width:IsShown())
	True(page.controls.spacing:IsShown(), "the gap between the pets")
	False(page.controls.showPlayer:IsShown(), "the player's own pet has its frame")
	page.controls.enabled:SetChecked(false)
	page.controls.enabled:Click()
	False(ns.db.units.partypet.enabled, "switched off from the page")
	False(ns.Group.Get("partypet"):IsShown())
	Equal(0, #ns.GetProblems())
end)

Test("in a language with longer names the row of frames takes a second line and the page moves down", function()
	M.locale = "deDE"
	local ns = Login()
	Settings.OpenToCategory(ns.Options.framesCategory:GetID())
	local page = ns.Options.pages.frames
	Equal("Gruppenbegleiter", page.tabs.partypet:GetText())
	Equal(-44, page.tabs.party.anchors[1][5], "the party's tab is still on the first line")
	Equal(-70, page.tabs.partypet.anchors[1][5], "the next one starts a second line")
	Equal(16, page.tabs.partypet.anchors[1][4], "at the left")
	Equal(-70, page.tabs.raid.anchors[1][5], "and the last follows it there")
	Equal(26, page.lowered)
	Equal(-100, page.sections.frame.anchors[1][5], "the parts of a frame's settings under it")
	Equal(-138, page.controls.enabled.anchors[1][5], "and the controls under those")
	for kind, tab in pairs(page.tabs) do
		True(tab.anchors[1][4] + tab:GetWidth() <= 666, kind .. " ends on the page")
	end
	Equal(0, #ns.GetProblems())
end)

for _, language in ipairs({ "esES", "frFR" }) do
	Test("the row of frames ends on the page in " .. language .. ", on as many lines as it needs", function()
		M.locale = language
		local ns = Login()
		Settings.OpenToCategory(ns.Options.framesCategory:GetID())
		local page = ns.Options.pages.frames
		local lowest = 0
		for kind, tab in pairs(page.tabs) do
			True(tab.anchors[1][4] >= 16, kind .. " starts on the page")
			True(tab.anchors[1][4] + tab:GetWidth() <= 666, kind .. " ends on the page")
			lowest = math.min(lowest, tab.anchors[1][5])
		end
		Equal(-44 - page.lowered, lowest, "the page knows how far down the row goes")
		Equal(-74 - page.lowered, page.sections.frame.anchors[1][5], "and what is under it starts below")
		True(page.lowered > 0, "the names are longer than the English ones: a second line")
		Equal(0, #ns.GetProblems())
	end)
end

---------------------------------------------------------------------------
-- The focus's target
---------------------------------------------------------------------------
-- Makes someone the focus (or nobody), as the game would: the frames are told.
local function Focus(fields)
	M.SetUnit("focus", fields)
	M.Fire("PLAYER_FOCUS_CHANGED")
	M.UpdateUnitWatch()
end

-- The focus picks a target (or drops it): the game says that the focus's target changed.
local function FocusTargets(fields)
	M.SetUnit("focustarget", fields)
	M.Fire("UNIT_TARGET", "focus")
	M.UpdateUnitWatch()
end

Test("the focus's target has a frame of its own, set up like the target's target's", function()
	local ns = Login()
	local frame = PugUnitFrames_focustarget
	True(frame, "the frame")
	True(frame:IsProtected(), "one of the game's secure unit buttons")
	Equal("focustarget", frame:GetAttribute("unit"))
	Equal("target", frame:GetAttribute("type1"), "a click targets")
	Equal("togglemenu", frame:GetAttribute("*type2"), "a right click opens the menu")
	True(ClickCastFrames[frame], "offered to click-casting addons")
	Equal(frame, ns.Units.Get("focustarget"))
	False(frame:IsShown(), "no focus, no frame")

	Focus(HOGGER)
	True(PugUnitFrames_focus:IsShown())
	False(frame:IsShown(), "a focus with nobody targeted: still none")
	FocusTargets(Friend(1, { name = "Thryn", surname = "Ironbeard", health = 900, healthMax = 1000 }))
	True(frame:IsShown(), "up with the focus's target")
	Equal(900, Value(frame.health.value))
	Equal("Thryn Ironbeard", frame.texts.name.text)
	FocusTargets(nil)
	False(frame:IsShown(), "and away with it")

	-- It starts as the target's target frame starts, its place aside.
	local own, model = ns.Defaults.UNITS.focustarget, ns.Defaults.UNITS.targettarget
	True(own.enabled, "switched on from the start")
	for key, value in pairs(model) do
		if key ~= "x" and key ~= "y" then
			Equal(value, own[key], key)
		end
	end
	for key in pairs(own) do
		True(model[key] ~= nil, key .. " is a setting of the target's target too")
	end
	Equal(0, #ns.GetProblems())
	Equal(0, #M.blocked)
end)

Test("the focus's target, which sends no events, is looked at again a few times a second, and at once when the focus picks another", function()
	local ns = Login()
	Focus(HOGGER)
	FocusTargets(Friend(1, { health = 900, healthMax = 1000 }))
	local frame = PugUnitFrames_focustarget
	True(frame:IsShown())
	Equal(900, Value(frame.health.value))
	M.units.focustarget.health = 400
	M.Advance(0.1)
	Equal(900, Value(frame.health.value), "not yet")
	M.Advance(0.2)
	Equal(400, Value(frame.health.value), "now")

	-- The focus picks someone else: the game says so and the frame is drawn again there and then.
	M.SetUnit("focustarget", Friend(2, { health = 123, healthMax = 1000 }))
	M.Fire("UNIT_TARGET", "focus")
	Equal(123, Value(frame.health.value), "without waiting for the next look")
	-- Another focus altogether, who has someone else again.
	M.SetUnit("focus", Friend(3))
	M.SetUnit("focustarget", Friend(4, { health = 77, healthMax = 1000 }))
	M.Fire("PLAYER_FOCUS_CHANGED")
	Equal(77, Value(frame.health.value))

	-- The target's target is drawn again at the target's change of mind, as it always was.
	Target(HOGGER)
	M.SetUnit("targettarget", Friend(5, { health = 55, healthMax = 1000 }))
	M.UpdateUnitWatch()
	M.units.targettarget.health = 44
	M.Fire("UNIT_TARGET", "target")
	Equal(44, Value(PugUnitFrames_targettarget.health.value))
	Equal(0, #ns.GetProblems())
end)

Test("the focus's target starts beside the focus frame, at the side away from the middle, the lower edges level", function()
	UIParent.width, UIParent.height = 1365, 768
	PugUnitFramesDB = {}
	local ns = Login()
	local focus, cfg = ns.db.units.focus, ns.db.units.focustarget
	True(cfg.enabled, "there from the start")
	Equal(-460, cfg.x)
	Equal(-137, cfg.y)
	Equal(math.floor(focus.x - focus.width * focus.scale / 2 - 10 - cfg.width / 2 + 0.5), cfg.x, "ten short of the focus's left end")
	Equal(math.floor(focus.y - focus.height * focus.scale / 2 + cfg.height / 2 + 0.5), cfg.y, "the two lower edges level")
	Equal(ns.Defaults.UNITS.focustarget.x, cfg.x, "which is the place the starting settings name")
	Equal(ns.Defaults.UNITS.focustarget.y, cfg.y)
	local frame = PugUnitFrames_focustarget
	Equal("CENTER", frame.anchors[1][1], "the frame is built there")
	Near(cfg.x, frame.anchors[1][4])
	Near(cfg.y, frame.anchors[1][5])
	Equal(140, frame:GetWidth())
	Equal(28, frame:GetHeight())
	Equal(0, #ns.GetProblems())
end)

Test("settings saved before there was a frame for the focus's target get it beside their own focus frame", function()
	PugUnitFramesDB = { schema = 3, profiles = { Default = { units = {
		focus = { x = 300, y = 100, scale = 1, debuffs = 0, castbar = false },
	} } } }
	local ns = Login()
	local focus, cfg = ns.db.units.focus, ns.db.units.focustarget
	True(cfg.enabled, "switched on for them too")
	Equal(300 + focus.width / 2 + 10 + cfg.width / 2, cfg.x, "a focus in the right half of the screen has it at its right")
	Equal(100 - focus.height / 2 + cfg.height / 2, cfg.y)
	Equal(300, focus.x, "the focus is where that player put it")
	Equal(3, PugUnitFramesDB.schema, "the saved settings are laid out as before")
	Near(cfg.x, PugUnitFrames_focustarget.anchors[1][4], "and the frame is built there")
	Equal(0, #ns.GetProblems())
end)

Test("where that side is off the screen or taken the focus's target starts under the focus, then over it, then at its other side", function()
	-- A focus of 200 by 40 in the left half: its left end at -400, the lower edge at -20. The
	-- party's frames, which start as a column down the left of the screen, are out of the way.
	local function Units(more)
		local units = {
			focus = { x = -300, y = 0, scale = 1, debuffs = 0, castbar = true, castHeight = 12 },
			party = { enabled = false }, partypet = { enabled = false },
		}
		for kind, cfg in pairs(more) do
			units[kind] = cfg
		end
		return { units = units }
	end
	local atOuter = { x = -460, y = -6 }       -- a pet frame on the place at the focus's left
	local under = { x = -330, y = -70, scale = 1 } -- the player's frame on the place under it
	local over = { x = -330, y = 60, scale = 1, buffs = 0, debuffs = 0, castbar = false } -- the target's on the one over it
	local atInner = { x = -120, y = -6 }       -- the target's target on the place at its right
	PugUnitFramesDB = { schema = 3, profiles = {
		Default = Units({}),
		Edge = Units({ focus = { x = -680, y = 0, scale = 1, debuffs = 0, castbar = false } }),
		Column = { units = { focus = { x = -300, y = 0, scale = 1, debuffs = 0, castbar = false } } },
		Taken = Units({ pet = atOuter }),
		Both = Units({ pet = atOuter, player = under }),
		Three = Units({ pet = atOuter, player = under, target = over }),
		Full = Units({ pet = atOuter, player = under, target = over, targettarget = atInner }),
		Off = Units({ pet = { x = -460, y = -6, enabled = false } }),
	} }
	local ns = Login()
	local function Place(name)
		local cfg = PugUnitFramesDB.profiles[name].units.focustarget
		return cfg.x .. ", " .. cfg.y
	end
	Equal("-480, -6", Place("Default"), "at the focus's left, ten from its end, lower edges level")
	Equal("-710, -44", Place("Edge"), "a focus near the screen's left edge: under it, from its outer end")
	True(-680 - 100 - 10 - 140 < -UIParent:GetWidth() / 2 + 12, "(the left would have been off the screen)")
	Equal("-330, -59", Place("Taken"), "a frame stands at its left: under it, past its cast bar")
	Equal("-330, 44", Place("Both"), "that taken too: over it")
	Equal("-120, -6", Place("Three"), "and that: at its other side, towards the middle of the screen")
	Equal("-480, -6", Place("Full"), "nowhere free: the first place, which the player then moves")
	Equal("-480, -6", Place("Off"), "a frame that is switched off is in nobody's way")
	-- A group counts by the room a full one takes: the party's column, where it starts.
	local party = PugUnitFramesDB.profiles.Column.units.party
	True(party.enabled and party.x < -480 and party.x + party.width * party.scale > -480, "(the party's column runs through the place at the left)")
	Equal("-330, -44", Place("Column"), "so with the party there the frame starts under the focus")
	Equal(0, #ns.GetProblems())
end)

Test("a focus's target a player has placed stays where it was put, and a reset puts it beside the focus again", function()
	PugUnitFramesDB = { schema = 3, profiles = { Default = { units = {
		focus = { x = 300, y = 100, scale = 1, debuffs = 0, castbar = false },
		focustarget = { x = 7, y = 9, width = 150 },
	} } } }
	local ns = Login()
	local cfg = ns.db.units.focustarget
	Equal(7, cfg.x)
	Equal(9, cfg.y)
	Equal(150, cfg.width, "nor is anything else of it touched")
	SlashCmdList.PUGUNITFRAMES("reset focustarget")
	True(Printed("Target of focus"), "the reset says which frame")
	cfg = ns.db.units.focustarget
	Equal(140, cfg.width)
	Equal(300 + 100 + 10 + 70, cfg.x, "beside the focus, where it stands now")
	Equal(100 - 20 + 14, cfg.y)
	Equal(300, ns.db.units.focus.x, "the focus is left where it was")
	-- The focus reset by itself leaves its target's frame alone.
	cfg.x, cfg.y = 7, 9
	SlashCmdList.PUGUNITFRAMES("reset focus")
	Equal(7, ns.db.units.focustarget.x)
	Equal(9, ns.db.units.focustarget.y)

	-- Everything reset on a wide screen. The focus goes to the far left there, with the pet under
	-- it: its target's frame starts over it, past its icons.
	UIParent.width = 2134
	SlashCmdList.PUGUNITFRAMES("reset all")
	local units = ns.db.units
	local focus = units.focus
	cfg = units.focustarget
	Equal(-841, focus.x)
	local room = ns.Elements.Auras.Room(focus)
	True(room.above > 0, "the focus starts with its debuffs above it")
	local focusLeft, focusTop = focus.x - focus.width * focus.scale / 2, focus.y + focus.height * focus.scale / 2
	Equal(math.floor(focusLeft + cfg.width / 2 + 0.5), cfg.x, "from the focus's outer end")
	Equal(math.floor(focusTop + room.above * focus.scale + 10 + cfg.height / 2 + 0.5), cfg.y, "ten over its row of icons")
	True(focusLeft - 10 - cfg.width < -1067 + 12, "(its left is off the screen)")
	local _, _, _, petTop = Plate(units.pet)
	True(petTop > focus.y - focus.height * focus.scale / 2 - (focus.castHeight + 3) * focus.scale - 10 - cfg.height, "(and under it the pet's)")
	Equal(0, #ns.GetProblems())
end)

Test("the focus's target has a handle to move it by, a page of its own in the options and a line in /pug status", function()
	local ns = Login()
	local frame, cfg = PugUnitFrames_focustarget, ns.db.units.focustarget
	local placed = ("%d, %d"):format(cfg.x, cfg.y)
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Target of focus: at " .. placed .. ", not on screen: you have no focus."), "nobody is the focus")
	Focus(HOGGER)
	M.printed = {}
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Target of focus: at " .. placed .. ", not on screen: your focus has no target."), "a focus that has targeted nobody")
	FocusTargets(Friend(1))
	M.printed = {}
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Target of focus: at " .. placed .. ", on screen."), "up, and said to be")

	ns.Movers.SetLocked(false)
	local handle = Handle("focustarget")
	True(handle and handle:IsShown(), "a handle")
	Equal(cfg.width, handle:GetWidth())
	Equal(cfg.height, handle:GetHeight())
	handle:GetScript("OnDragStart")(handle)
	handle.dropped = { "CENTER", UIParent, "CENTER", -40, 120 }
	handle:GetScript("OnDragStop")(handle)
	handle.dropped = nil
	Equal(-40, cfg.x)
	Equal(120, cfg.y)
	Equal(-40, frame.anchors[1][4], "the frame went there")
	ns.Movers.SetLocked(true)

	Settings.OpenToCategory(ns.Options.framesCategory:GetID())
	local page = ns.Options.pages.frames
	local tab = page.tabs.focustarget
	True(tab, "a tab of its own")
	Equal("Target of focus", tab:GetText())
	Equal(page.tabs.focus.anchors[1][4] + page.tabs.focus:GetWidth() + 4, tab.anchors[1][4], "next to the focus's")
	tab:Click()
	Equal("focustarget", page.kind)
	True(page.controls.enabled:IsShown())
	True(page.controls.width:IsShown())
	False(page.controls.castbar:IsShown(), "it has what the target's target has: no cast bar")
	page.controls.enabled:SetChecked(false)
	page.controls.enabled:Click()
	False(cfg.enabled, "switched off from the page")
	False(frame:IsShown(), "and gone, focus or no focus")
	M.printed = {}
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Target of focus: frame switched off."))
	Equal(nil, Handle("focustarget") and Handle("focustarget"):IsShown() or nil, "no handle for a frame that is off")
	page.controls.enabled:SetChecked(true)
	page.controls.enabled:Click()
	True(frame:IsShown(), "and back")
	Equal(0, #ns.GetProblems())
	Equal(0, #M.blocked)
end)

Test("on a screen with no room for it anywhere beside the focus, the focus's target starts pulled inside the screen", function()
	UIParent.width = 240 -- 120 either side of the middle: a frame 140 wide fits in the middle only
	PugUnitFramesDB = { schema = 3, profiles = { Default = { units = {
		focus = { x = -20, y = 0, scale = 1, debuffs = 0, castbar = false },
		party = { enabled = false }, partypet = { enabled = false },
	} } } }
	local ns = Login()
	local cfg = ns.db.units.focustarget
	-- The place at the focus's left, moved right until its left edge is twelve in from the screen's.
	Equal(-120 + 12 + cfg.width / 2, cfg.x)
	Equal(0 - 20 + cfg.height / 2, cfg.y, "level with the focus's lower edge, as there")
	Equal(0, #ns.GetProblems())
end)

---------------------------------------------------------------------------
-- The game's dragon around the face
---------------------------------------------------------------------------
local SILVER_WINGED = "ui-hud-unitframe-target-portraiton-boss-rare-silver-winged"
local GOLD = "ui-hud-unitframe-target-portraiton-boss-gold"
local GOLD_WINGED = "ui-hud-unitframe-target-portraiton-boss-gold-winged"
local RARE = { name = "Narg the Taskmaster", level = 11, health = 300, healthMax = 600, reaction = 2, canAttack = true, classification = "rare" }

-- How large the game's pictures are drawn on a plate of this height: the round face they were
-- drawn around is 58 across, the square one here is the plate's height less its edges, and the
-- dragon is a little larger than that asks for, to cover the square's outer corners.
local function DragonScale(frame, height)
	return (height - 2 * frame.pixel) / 58 * 1.06
end

-- Checks that the dragon on show is the piece of the game's sheet with these sides (in the
-- sheet's 256 units), turned round or not.
local function IsPiece(dragon, left, right, top, bottom, what)
	Equal(8244541, dragon.texture, what .. ": the file the game names for the picture")
	Equal(nil, dragon.atlas, what)
	Near(left / 256, dragon.coords[1], what .. ": its left side")
	Near(right / 256, dragon.coords[2], what .. ": its right side")
	Near(top / 256, dragon.coords[3], what .. ": its top")
	Near(bottom / 256, dragon.coords[4], what .. ": its bottom")
end

Test("an elite or a rare creature has the game's own dragon around its face from the start, and no small one beside its level", function()
	PugUnitFramesDB = {}
	local ns = Login()
	Equal("all", ns.db.units.target.portraitDragon, "as the settings start: around an elite's face and a rare's")
	Equal("all", ns.db.units.focus.portraitDragon)
	Target(HOGGER)
	local frame = PugUnitFrames_target
	local dragon, texts = frame.dragon, frame.texts
	True(dragon and dragon:IsShown(), "an elite, on a frame as it starts")
	IsPiece(dragon, 1, 101, 1, 101, "gold")
	False(texts.rank:IsShown(), "no small one as well")
	Equal("11+", texts.level.text)
	Equal(0, #ns.GetProblems())
end)

Test("a rare creature has the silver dragon with wings around its face; chosen for rares alone, an elite keeps the small one", function()
	local ns = Login()
	ns.db.units.target.portraitDragon = "rare"
	ns.Refresh()
	Target(HOGGER)
	local frame = PugUnitFrames_target
	local dragon, texts = frame.dragon, frame.texts
	True(dragon, "made with the portrait")
	Equal(frame.body, dragon.parent, "on the plate itself")
	Equal("OVERLAY", dragon.layer, "over the face and the plate's edge")
	False(dragon:IsShown(), "an elite keeps the small dragon")
	True(texts.rank:IsShown())
	Equal("nameplates-icon-elite-gold", texts.rank.atlas)

	M.units.target.classification = "rare"
	M.Fire("UNIT_CLASSIFICATION_CHANGED", "target")
	True(dragon:IsShown(), "a rare")
	IsPiece(dragon, 113, 223, 103, 192, "silver with wings")
	local scale = DragonScale(frame, 46)
	Near(110 * scale, dragon.width, "the picture's own shape, at the size of this plate's face")
	Near(89 * scale, dragon.height)
	Equal(1, #dragon.anchors)
	Equal("TOPLEFT", dragon.anchors[1][1])
	Equal(frame.portrait, dragon.anchors[1][2], "laid by the middle of the face")
	Equal("CENTER", dragon.anchors[1][3])
	Near(-47 * scale, dragon.anchors[1][4], "where the middle of the game's round face is on the picture")
	Near(41 * scale, dragon.anchors[1][5])
	-- The body starts 28 from that middle on the picture: at the square's sides, clear of the face.
	True(28 * scale >= (46 - 2 * frame.pixel) / 2, "the dragon's body lies around the square, not across it")
	True(40 * scale >= (46 - 2 * frame.pixel) / 2 * math.sqrt(2), "and reaches over its corners")
	False(texts.rank:IsShown(), "no small one as well")
	Equal("11R", texts.level.text, "the level says the rest")
	Equal(frame.health, texts.level.anchors[1][2], "and starts its line itself")

	M.units.target.classification = "rareelite"
	M.Fire("UNIT_CLASSIFICATION_CHANGED", "target")
	True(dragon:IsShown(), "a rare elite: the same dragon, as on the game's own frame")
	IsPiece(dragon, 113, 223, 103, 192, "silver with wings")
	Equal("11R+", texts.level.text)
	M.units.target.classification = "worldboss"
	M.Fire("UNIT_CLASSIFICATION_CHANGED", "target")
	False(dragon:IsShown(), "a boss is no rare: the small gold dragon, as before")
	True(texts.rank:IsShown())

	Target(RARE)
	True(dragon:IsShown(), "another target that is rare")
	Target({ name = "Mottled Boar", level = 3, reaction = 2, canAttack = true })
	False(dragon:IsShown(), "an ordinary creature has none")
	False(texts.rank:IsShown())
	Target(Friend(5, { inGroup = false }))
	False(dragon:IsShown(), "nor has a player")
	Target(RARE)
	True(dragon:IsShown(), "and back")
	Equal(0, #ns.GetProblems())
	Equal(0, #M.blocked)
end)

Test("the setting says whose face the dragon lies around: nobody's, a rare's, or an elite's and a boss's as well", function()
	local ns = Login()
	local cfg = ns.db.units.target
	local frame = PugUnitFrames_target
	local dragon, texts = frame.dragon, frame.texts
	local scale = DragonScale(frame, 46)
	cfg.portraitDragon = "all"
	ns.Refresh()
	Target(HOGGER)
	True(dragon:IsShown(), "an elite")
	IsPiece(dragon, 1, 101, 1, 101, "gold")
	Near(100 * scale, dragon.width)
	Near(100 * scale, dragon.height)
	Near(-45 * scale, dragon.anchors[1][4], "each picture by its own middle")
	Near(49 * scale, dragon.anchors[1][5])
	False(texts.rank:IsShown(), "and no small one")
	Equal("11+", texts.level.text)
	M.units.target.classification = "worldboss"
	M.Fire("UNIT_CLASSIFICATION_CHANGED", "target")
	True(dragon:IsShown(), "a boss")
	IsPiece(dragon, 1, 111, 103, 193, "gold with wings")
	Near(110 * scale, dragon.width)
	Near(90 * scale, dragon.height)
	Near(-44 * scale, dragon.anchors[1][4])
	Near(44 * scale, dragon.anchors[1][5])
	Target(RARE)
	IsPiece(dragon, 113, 223, 103, 192, "silver with wings")
	Near(-47 * scale, dragon.anchors[1][4])

	cfg.portraitDragon = "never"
	ns.Refresh()
	False(dragon:IsShown(), "switched off")
	True(texts.rank:IsShown(), "the small dragon is back beside the level")
	Equal("nameplates-icon-elite-silver", texts.rank.atlas)

	-- A plate of another height has the dragon at its own face's size.
	cfg.portraitDragon = "rare"
	cfg.height = 60
	ns.Refresh()
	True(dragon:IsShown())
	Near(110 * DragonScale(frame, 60), dragon.width, "larger on a taller plate")
	Near(-47 * DragonScale(frame, 60), dragon.anchors[1][4])

	-- No face, no dragon around it: the small one says it.
	cfg.portrait = "none"
	ns.Refresh()
	False(dragon:IsShown(), "a frame without a portrait")
	True(texts.rank:IsShown())
	cfg.portrait = "right"
	ns.Refresh()
	True(dragon:IsShown(), "and with one again")
	False(texts.rank:IsShown())

	-- The four frames that can show a creature have the setting; no other has.
	for _, kind in ipairs({ "target", "targettarget", "focus", "focustarget" }) do
		Equal("all", ns.Defaults.UNITS[kind].portraitDragon, kind .. " starts with it for elites and rares")
		True(ns.db.units[kind].portraitDragon ~= nil, kind .. " has the setting")
	end
	for _, kind in ipairs({ "player", "pet", "party", "partypet", "raid" }) do
		Equal(nil, ns.db.units[kind].portraitDragon, kind .. " has no such setting")
	end
	Equal(0, #ns.GetProblems())
end)

Test("the small frames of someone's target start with the same choice, and show the dragon once they are given a portrait", function()
	PugUnitFramesDB = {}
	local ns = Login()
	Equal("all", ns.db.units.targettarget.portraitDragon, "as the settings start")
	Equal("all", ns.db.units.focustarget.portraitDragon)
	Target(Friend(5, { inGroup = false }))
	M.SetUnit("targettarget", HOGGER)
	M.UpdateUnitWatch()
	local frame = PugUnitFrames_targettarget
	Equal(nil, frame.dragon, "no portrait as it starts: no dragon around one")
	True(frame.texts.rank:IsShown(), "the small dragon before the name, as before")
	ns.db.units.targettarget.portrait = "right"
	ns.Refresh()
	True(frame.dragon and frame.dragon:IsShown(), "with a portrait, an elite has the dragon around it")
	IsPiece(frame.dragon, 1, 101, 1, 101, "gold")
	Near(100 * DragonScale(frame, 28), frame.dragon.width, "at the size of this small plate's face")
	False(frame.texts.rank:IsShown())
	-- This frame is looked at again four times a second: the dragon stays as it is.
	M.Advance(0.3)
	True(frame.dragon:IsShown())
	M.SetUnit("targettarget", Friend(9))
	M.Advance(0.3)
	False(frame.dragon:IsShown(), "gone with the creature")

	Focus(Friend(6, { inGroup = false }))
	M.SetUnit("focustarget", RARE)
	M.Fire("UNIT_TARGET", "focus")
	M.UpdateUnitWatch()
	local other = PugUnitFrames_focustarget
	ns.db.units.focustarget.portrait = "left"
	ns.Refresh()
	True(other.dragon and other.dragon:IsShown(), "the focus's target likewise")
	IsPiece(other.dragon, 223, 113, 103, 192, "silver with wings, turned round at the left end")
	Equal(0, #ns.GetProblems())
	Equal(0, #M.blocked)
end)

Test("at the left end of a plate the dragon is turned round, its body on the outer side there too", function()
	local ns = Login()
	ns.db.units.focus.portraitDragon = "rare"
	ns.Refresh()
	Focus(RARE)
	local frame = PugUnitFrames_focus -- on the bench 200 by 40, its portrait at the left
	local dragon = frame.dragon
	Equal("left", ns.db.units.focus.portrait)
	True(dragon:IsShown())
	IsPiece(dragon, 223, 113, 103, 192, "silver with wings, turned round")
	local scale = DragonScale(frame, 40)
	Near(110 * scale, dragon.width)
	Equal("TOPRIGHT", dragon.anchors[1][1])
	Equal(frame.portrait, dragon.anchors[1][2])
	Equal("CENTER", dragon.anchors[1][3])
	Near(47 * scale, dragon.anchors[1][4], "the middle of the face is as far from the picture's right side now")
	Near(41 * scale, dragon.anchors[1][5])
	False(frame.texts.rank:IsShown())

	ns.db.units.focus.portrait = "right"
	ns.Refresh()
	True(dragon:IsShown())
	IsPiece(dragon, 113, 223, 103, 192, "the right way round at the right end")
	Equal("TOPLEFT", dragon.anchors[1][1])
	Near(-47 * scale, dragon.anchors[1][4])
	Equal(0, #ns.GetProblems())
end)

Test("a client without the picture, or with one of a size not known, keeps the small dragon, and /pug status says which", function()
	M.atlases[SILVER_WINGED] = nil
	M.atlases[GOLD] = { 64, 64, 1, 65, 1, 65 }
	local ns = Login()
	ns.db.units.target.portraitDragon = "all"
	ns.Refresh()
	Target(RARE)
	local frame = PugUnitFrames_target
	False(frame.dragon:IsShown(), "the game has no such picture")
	True(frame.texts.rank:IsShown(), "the small dragon stands in")
	Equal("nameplates-icon-elite-silver", frame.texts.rank.atlas)
	Target(HOGGER)
	False(frame.dragon:IsShown(), "a picture of a size the addon has no place for")
	Equal("nameplates-icon-elite-gold", frame.texts.rank.atlas)
	M.units.target.classification = "worldboss"
	M.Fire("UNIT_CLASSIFICATION_CHANGED", "target")
	True(frame.dragon:IsShown(), "a picture that is there is drawn")
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Dragon around the portrait: Rare-Silver-Winged not in this game, Gold of a size not known (64x64)."), "/pug status names them")
	Equal(0, #ns.GetProblems(), "none of it is an error")

	-- The game is asked about a picture once, not at every look.
	local asked = M.atlasesAsked
	Target(RARE)
	Target(HOGGER)
	ns.Refresh()
	SlashCmdList.PUGUNITFRAMES("status")
	Equal(asked, M.atlasesAsked)
end)

Test("the game's other drawing of the gold dragons, which is smaller, is laid by its own middle", function()
	M.atlases[GOLD] = { 80, 79, 1, 81, 84, 163 }
	M.atlases[GOLD_WINGED] = { 99, 81, 1, 100, 1, 82 }
	local ns = Login()
	ns.db.units.target.portraitDragon = "all"
	ns.Refresh()
	Target(HOGGER)
	local frame = PugUnitFrames_target
	local dragon, scale = frame.dragon, DragonScale(frame, 46)
	True(dragon:IsShown())
	IsPiece(dragon, 1, 81, 84, 163, "the other gold")
	Near(80 * scale, dragon.width)
	Near(79 * scale, dragon.height)
	Near(-36 * scale, dragon.anchors[1][4])
	Near(40 * scale, dragon.anchors[1][5])
	M.units.target.classification = "worldboss"
	M.Fire("UNIT_CLASSIFICATION_CHANGED", "target")
	Near(99 * scale, dragon.width)
	Near(81 * scale, dragon.height)
	Near(-36 * scale, dragon.anchors[1][4])
	Near(40 * scale, dragon.anchors[1][5])
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Dragon around the portrait: the game has its three pictures."))
	Equal(0, #ns.GetProblems())
end)

Test("a game that names the picture's file by its path and gives no number has the dragon drawn from the path", function()
	M.atlasFile, M.atlasFilename = nil, "Interface\\hud\\uiunitframebossc60"
	local ns = Login()
	ns.db.units.target.portraitDragon = "all"
	ns.Refresh()
	Target(RARE)
	local dragon = PugUnitFrames_target.dragon
	True(dragon:IsShown())
	Equal("Interface\\hud\\uiunitframebossc60", dragon.texture)
	Near(113 / 256, dragon.coords[1])
	Equal(0, #ns.GetProblems())
end)

Test("a game that names no file at all for the picture has no picture to draw: the small dragon stands in", function()
	M.atlasFile, M.atlasFilename = nil, nil
	local ns = Login()
	ns.db.units.target.portraitDragon = "all"
	ns.Refresh()
	Target(RARE)
	False(PugUnitFrames_target.dragon:IsShown())
	True(PugUnitFrames_target.texts.rank:IsShown())
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Rare-Silver-Winged not in this game"))
	Equal(0, #ns.GetProblems())
end)

Test("with the level on a badge, a creature with the dragon around its face has its mark written in the badge", function()
	local ns = Login()
	ns.db.units.target.levelBadge = true
	ns.db.units.target.portraitDragon = "rare"
	ns.Refresh()
	Target(HOGGER)
	local frame = PugUnitFrames_target
	local texts, badge = frame.texts, frame.texts.badge
	True(texts.rank:IsShown(), "an elite: the small dragon in the badge")
	Equal("11", texts.level.text)
	local withDragon = badge.width
	Target(RARE)
	True(frame.dragon:IsShown(), "a rare: the large one around the face")
	False(texts.rank:IsShown(), "and none in the badge")
	Equal("11R", texts.level.text, "the badge says it in a letter")
	True(badge.width < withDragon, "and is the narrower for having no dragon in it")
	Equal(0, #ns.GetProblems())
end)

Test("the dragon lies under what else a frame shows, and the frame of someone's target lies over its wing", function()
	local ns = Login()
	for _, pair in ipairs({ { "target", "targettarget" }, { "focus", "focustarget" } }) do
		local big, small = _G["PugUnitFrames_" .. pair[1]], _G["PugUnitFrames_" .. pair[2]]
		True(small:GetFrameLevel() > big:GetFrameLevel(), pair[2] .. " is made a level higher")
		True(small.body:GetFrameLevel() > big.body:GetFrameLevel(), "so its plate is drawn over the plate that carries the dragon")
	end
	local frame = PugUnitFrames_target
	Equal(PugUnitFrames_player:GetFrameLevel(), frame:GetFrameLevel(), "the other frames are level with one another, as they were")
	Equal(PugUnitFrames_player:GetFrameLevel(), PugUnitFrames_pet:GetFrameLevel())
	Target(RARE)
	ns.db.units.target.marks = true
	ns.db.units.target.portraitDragon = "all"
	ns.Refresh()
	True(frame.dragon:IsShown())
	-- What is a frame of its own on the plate is drawn over the plate's own layers, the dragon among them.
	for name, holder in pairs({ texts = frame.texts.holder, marks = frame.marks.holder, health = frame.health }) do
		True(holder:GetFrameLevel() > frame.dragon.parent:GetFrameLevel(), name .. " over the dragon")
	end
	Equal(0, #ns.GetProblems())
end)

Test("the dragon around the portrait is a choice on the pages of the four frames that can show a creature, and a saved one that is none of the three is the one it starts as", function()
	PugUnitFramesDB = { schema = 3, profiles = { Default = { units = {
		target = { portraitDragon = "sometimes", x = 290, y = -210 },
		focus = { width = 180 },
		player = { portraitDragon = "all" },
	} } } }
	local ns = Login()
	Equal("all", ns.db.units.target.portraitDragon)
	Equal("all", ns.db.units.focus.portraitDragon, "settings from before this version get it for elites and rares")
	Equal(180, ns.db.units.focus.width, "and keep what they had")
	Equal(nil, ns.db.units.player.portraitDragon, "a frame that has no such setting is given none")
	Settings.OpenToCategory(ns.Options.framesCategory:GetID())
	local page = ns.Options.pages.frames
	page.tabs.target:Click()
	page.sections.marks:Click()
	local choice = page.controls.portraitDragon
	True(choice:IsShown(), "on the target's page")
	Equal("Elites and rares", choice.children[1]:GetText())
	Target(HOGGER)
	True(PugUnitFrames_target.dragon:IsShown(), "an elite has it")
	choice.children[1]:Click("LeftButton")
	Equal("never", ns.db.units.target.portraitDragon, "round the end")
	Equal("Never", choice.children[1]:GetText())
	False(PugUnitFrames_target.dragon:IsShown(), "and the elite on show loses it at once")
	True(PugUnitFrames_target.texts.rank:IsShown(), "for the small one")
	choice.children[1]:Click("LeftButton")
	Equal("rare", ns.db.units.target.portraitDragon)
	Equal("Rares", choice.children[1]:GetText())
	False(PugUnitFrames_target.dragon:IsShown(), "an elite is no rare")
	choice.children[1]:Click("LeftButton")
	Equal("all", ns.db.units.target.portraitDragon)
	True(PugUnitFrames_target.dragon:IsShown())
	for _, kind in ipairs({ "focus", "targettarget", "focustarget" }) do
		page.tabs[kind]:Click()
		True(choice:IsShown(), "and on the page of " .. kind)
		Equal("Elites and rares", choice.children[1]:GetText())
	end
	for _, kind in ipairs({ "player", "pet", "party", "partypet", "raid" }) do
		page.tabs[kind]:Click()
		False(choice:IsShown(), kind .. " has no such choice")
	end
	Equal(0, #ns.GetProblems())
end)

Test("a frame that starts without a portrait makes no dragon, and gets one with the portrait", function()
	PugUnitFramesDB = { schema = 3, profiles = { Default = { units = { target = { portrait = "none", x = 290, y = -210, portraitDragon = "rare" } } } } }
	local ns = Login()
	Target(RARE)
	local frame = PugUnitFrames_target
	Equal(nil, frame.dragon, "nothing made for a frame without a face")
	True(frame.texts.rank:IsShown(), "the small dragon marks the rare")
	ns.db.units.target.portrait = "left"
	ns.Refresh()
	True(frame.dragon and frame.dragon:IsShown(), "with a portrait, the dragon around it")
	Equal("TOPRIGHT", frame.dragon.anchors[1][1], "turned round for the left end")
	False(frame.texts.rank:IsShown())
	Equal("target", frame.portrait.portraitOf)
	-- A change of standing alone does not have the face drawn again.
	frame.portrait.portraitOf = nil
	M.units.target.classification = "normal"
	M.Fire("UNIT_CLASSIFICATION_CHANGED", "target")
	False(frame.dragon:IsShown())
	Equal(nil, frame.portrait.portraitOf, "the face is left as it is")
	M.Fire("UNIT_PORTRAIT_UPDATE", "target")
	Equal("target", frame.portrait.portraitOf, "and drawn again when the game says it changed")
	Equal(0, #ns.GetProblems())
end)

Test("the dragon's names are in the game's three languages", function()
	M.locale = "deDE"
	local ns = Login()
	Settings.OpenToCategory(ns.Options.framesCategory:GetID())
	local page = ns.Options.pages.frames
	page.tabs.target:Click()
	page.sections.marks:Click()
	ns.db.units.target.portraitDragon = "rare"
	page.tabs.target:Click()
	Equal("Seltene", page.controls.portraitDragon.children[1]:GetText())
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Drache um das Porträt: das Spiel hat seine drei Bilder."))
	Equal(0, #ns.GetProblems())
end)

---------------------------------------------------------------------------
-- The screen's size, which the game has only after the settings are loaded
---------------------------------------------------------------------------
-- The author's own arrangement, on their screen of 2134 by 1200 units (16:9, the interface scaled
-- to 64%), saved by a version that had no frame for the focus's target yet.
local function OwnArrangement(more)
	local units = {
		player = { x = -525, y = 141 }, target = { x = 506, y = 125 }, targettarget = { x = 567, y = 44 },
		focus = { x = -841, y = 153 }, pet = { x = -909, y = 94 }, party = { x = -652, y = 35 },
		raid = { x = -1067, y = -319, enabled = false },
	}
	for kind, cfg in pairs(more or {}) do
		units[kind] = cfg
	end
	return { schema = 3, profiles = { Default = { units = units } } }
end

-- Logs in the way the game does it for someone who plays at an interface scale of their own: the
-- screen is unscaled while addons load, and gets its size at `when`: "before login", "with an
-- event" some time after it, or "without a word" by the time the world is entered.
local function LateLogin(width, height, when)
	Player()
	UIParent.width, UIParent.height = 768 * width / height, 768
	local ns = LoadAddon()
	M.Fire("ADDON_LOADED", "PugUnitFrames")
	local function Scaled()
		UIParent.width, UIParent.height = width, height
	end
	if when == "before login" then Scaled() end
	M.Fire("PLAYER_LOGIN")
	if when == "without a word" then Scaled() end
	M.Fire("PLAYER_ENTERING_WORLD")
	if when == "with an event" then
		Scaled()
		M.Fire("UI_SCALE_CHANGED")
	end
	M.UpdateUnitWatch()
	return ns
end

-- A frame's plate on the screen from where the frame itself was built, not from its settings.
local function Built(kind)
	local frame = _G["PugUnitFrames_" .. kind]
	local scale, anchor = frame:GetScale(), frame.anchors[1]
	local x, y = anchor[4] * scale, anchor[5] * scale
	local halfWidth, halfHeight = frame:GetWidth() * scale / 2, frame:GetHeight() * scale / 2
	return x - halfWidth, y - halfHeight, x + halfWidth, y + halfHeight
end

local SINGLE = { "player", "target", "targettarget", "focus", "focustarget", "pet" }

-- Every single frame, with someone on each: up, whole on the screen, and on none of the others.
local function AllSeen(ns, what)
	Focus(HOGGER)
	FocusTargets(Friend(1))
	Target(RARE)
	M.SetUnit("targettarget", Friend(2))
	M.SetUnit("pet", { name = "Boar", level = 58, playerControlled = true, reaction = 5, health = 900, healthMax = 1200 })
	M.UpdateUnitWatch()
	local halfWidth, halfHeight = UIParent:GetWidth() / 2, UIParent:GetHeight() / 2
	for index, kind in ipairs(SINGLE) do
		local frame = _G["PugUnitFrames_" .. kind]
		True(frame:IsVisible(), what .. ": the " .. kind .. " frame is up")
		True(frame.health:IsVisible(), what .. ": with its bar")
		local left, bottom, right, top = Built(kind)
		True(left >= -halfWidth and right <= halfWidth and bottom >= -halfHeight and top <= halfHeight, what .. ": the " .. kind .. " frame is on the screen")
		for other = index + 1, #SINGLE do
			local l, b, r, t = Built(SINGLE[other])
			True(right <= l or r <= left or top <= b or t <= bottom, what .. ": the " .. kind .. " frame and the " .. SINGLE[other] .. " frame stand apart")
		end
	end
	Equal(0, #ns.GetProblems(), what)
	Equal(0, #M.blocked, what)
end

for _, when in ipairs({ "before login", "with an event", "without a word" }) do
	Test("in the author's arrangement the focus's target is put where it can be seen, though the screen got its size late: " .. when, function()
		PugUnitFramesDB = OwnArrangement()
		local ns = LateLogin(2134, 1200, when)
		local cfg = ns.db.units.focustarget
		Equal(-901, cfg.x, "over the focus frame, from its outer end")
		True(cfg.y > 153 + 26, "clear of it")
		Equal(nil, ns.Defaults.LiesOn(ns.db.units, "focustarget"), "and on no other frame")
		Equal(-525, ns.db.units.player.x, "nothing the player had placed is moved")
		Equal(-841, ns.db.units.focus.x)
		AllSeen(ns, when)
	end)

	Test("a frame that 0.3.13 or 0.3.14 put on top of the player's is put right at the first login: " .. when, function()
		PugUnitFramesDB = OwnArrangement({ focustarget = { x = -600, y = 141 }, partypet = { x = -292, y = 35 } })
		local ns = LateLogin(2134, 1200, when)
		local cfg = ns.db.units.focustarget
		Equal(-901, cfg.x)
		Equal(nil, ns.Defaults.LiesOn(ns.db.units, "focustarget"))
		Equal(-292, ns.db.units.partypet.x, "the pets stood well and stay")
		Equal(35, ns.db.units.partypet.y)
		AllSeen(ns, when)
	end)

	Test("a new player on a wide screen gets the wide arrangement, though the screen got its size late: " .. when, function()
		PugUnitFramesDB = {}
		local ns = LateLogin(2134, 1200, when)
		Equal(-525, ns.db.units.player.x)
		Equal(506, ns.db.units.target.x)
		Equal(-841, ns.db.units.focus.x)
		Equal(-652, ns.db.units.party.x)
		Equal(-901, ns.db.units.focustarget.x)
		AllSeen(ns, when)
	end)
end

Test("a place the player gave the focus's target is left alone, at the first login with this version and after it", function()
	PugUnitFramesDB = OwnArrangement({ focustarget = { x = 300, y = -250 }, partypet = { x = 100, y = 400 } })
	local ns = LateLogin(2134, 1200, "with an event")
	Equal(300, ns.db.units.focustarget.x)
	Equal(-250, ns.db.units.focustarget.y)
	Equal(100, ns.db.units.partypet.x)
	Equal(400, ns.db.units.partypet.y)
	-- Near the edge of the real screen, which is off the unscaled one, is a place too.
	Equal(true, PugUnitFramesDB.placesChecked, "the look is taken once")
end)

Test("a place near the edge of the real screen is not taken for one off it while the screen has no size yet", function()
	PugUnitFramesDB = OwnArrangement({ focustarget = { x = 980, y = 500 } })
	local ns = LateLogin(2134, 1200, "with an event")
	Equal(980, ns.db.units.focustarget.x)
	Equal(500, ns.db.units.focustarget.y)
	Near(980, PugUnitFrames_focustarget.anchors[1][4], "and the frame is there")
end)

Test("once looked at, a frame the player has since put on another is left there", function()
	PugUnitFramesDB = OwnArrangement({ focustarget = { x = -600, y = 141 } })
	PugUnitFramesDB.placesChecked = true
	local ns = LateLogin(2134, 1200, "before login")
	Equal(-600, ns.db.units.focustarget.x)
	Equal(141, ns.db.units.focustarget.y)
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("lies on: Player."), "/pug status says what it lies on")
	SlashCmdList.PUGUNITFRAMES("reset focustarget")
	Equal(-901, ns.db.units.focustarget.x, "and a reset puts it clear")
end)

Test("a frame dragged somewhere is the player's from then on, whatever the screen does afterwards", function()
	PugUnitFramesDB = {}
	local ns = LateLogin(1365, 768, "before login")
	Equal(-460, ns.db.units.focustarget.x)
	ns.Movers.SetLocked(false)
	local handle = Handle("focustarget")
	handle.dropped = { "CENTER", UIParent, "CENTER", 40, 200 }
	handle:GetScript("OnDragStop")(handle)
	handle.dropped = nil
	UIParent.width, UIParent.height = 2134, 1200
	M.Fire("UI_SCALE_CHANGED")
	Equal(40, ns.db.units.focustarget.x, "the dragged one stays")
	Equal(200, ns.db.units.focustarget.y)
	Equal(-525, ns.db.units.player.x, "those never touched are placed for the new screen")
	Near(-525 / ns.db.units.player.scale, PugUnitFrames_player.anchors[1][4], "and the frames with them")
	Equal(0, #ns.GetProblems())
end)

for _, screen in ipairs({ { 1365, 768 }, { 1229, 768 }, { 1792, 768 }, { 1707, 960 }, { 2134, 1200 }, { 2752, 1152 } }) do
	Test(("on a screen of %d by %d every frame of a new player can be seen, none on another"):format(screen[1], screen[2]), function()
		PugUnitFramesDB = {}
		AllSeen(LateLogin(screen[1], screen[2], "with an event"), "a new player")
	end)
	Test(("on a screen of %d by %d someone who comes from before 0.3.13 sees every frame too"):format(screen[1], screen[2]), function()
		PugUnitFramesDB = { schema = 3, profiles = { Default = { units = { player = {}, target = {}, focus = {} } } } }
		AllSeen(LateLogin(screen[1], screen[2], "with an event"), "an older profile")
	end)
end

---------------------------------------------------------------------------
-- /pug test
---------------------------------------------------------------------------
Test("/pug test shows every frame that is switched on with the player on it, and ends again", function()
	local ns = Login()
	ns.db.units.pet.enabled = false
	ns.Refresh()
	False(PugUnitFrames_focustarget:IsShown(), "nobody is the focus")
	False(PartyButton(ns, 1) and PartyButton(ns, 1):IsVisible() or false, "nobody is in a party")
	SlashCmdList.PUGUNITFRAMES("test")
	M.UpdateUnitWatch()
	True(ns.Units.IsTesting())
	for _, kind in ipairs({ "player", "target", "targettarget", "focus", "focustarget" }) do
		local frame = _G["PugUnitFrames_" .. kind]
		True(frame:IsVisible(), kind .. " is shown")
		Equal("player", frame.unit, "with the player on it")
		Equal(4000, Value(frame.health.value), kind .. " has the player's health")
	end
	False(PugUnitFrames_pet:IsShown(), "a frame that is switched off stays away")
	True(PartyButton(ns, 1) and PartyButton(ns, 1):IsVisible(), "the party's frames have the player on one")
	-- Switched on while testing, a frame is there at once: that is what a test is for.
	ns.db.units.pet.enabled = true
	ns.Refresh()
	M.UpdateUnitWatch()
	True(PugUnitFrames_pet:IsShown())

	SlashCmdList.PUGUNITFRAMES("test")
	M.UpdateUnitWatch()
	False(ns.Units.IsTesting())
	for _, kind in ipairs({ "target", "targettarget", "focus", "focustarget", "pet" }) do
		False(_G["PugUnitFrames_" .. kind]:IsShown(), kind .. " is for its own unit again")
		Equal(kind, _G["PugUnitFrames_" .. kind]:GetAttribute("unit"))
	end
	False(PartyButton(ns, 1) and PartyButton(ns, 1):IsVisible() or false, "and the party's frames are away")
	True(PugUnitFrames_player:IsShown())
	Equal(0, #ns.GetProblems())
	Equal(0, #M.blocked)
end)

Test("a fight ends the test before it locks the frames, and none begins in one", function()
	local ns = Login()
	ns.Units.SetTesting(true)
	M.UpdateUnitWatch()
	True(PugUnitFrames_target:IsShown())
	M.SetCombat(true)
	False(ns.Units.IsTesting())
	Equal("target", PugUnitFrames_target:GetAttribute("unit"), "in a fight the target's frame is for the target")
	M.UpdateUnitWatch()
	False(PugUnitFrames_target:IsShown())
	SlashCmdList.PUGUNITFRAMES("test")
	False(ns.Units.IsTesting())
	True(Printed("Frames cannot be tested during a fight."))
	M.SetCombat(false)
	False(ns.Units.IsTesting())
	Equal(0, #ns.GetProblems())
	Equal(0, #M.blocked)
end)

Test("the test has a button on the general page, beside the one that unlocks the frames", function()
	local ns = Login()
	Settings.OpenToCategory(ns.Options.category:GetID())
	local button = ns.Options.pages.general.test
	Equal("Show every frame (test)", button:GetText())
	button:Click()
	True(ns.Units.IsTesting())
	Equal("End the test", button:GetText())
	button:Click()
	False(ns.Units.IsTesting())
	Equal("Show every frame (test)", button:GetText())
	Equal(0, #ns.GetProblems())
end)

Test("in a party the test leaves the party's frames to the party", function()
	local ns = Login()
	Party(2)
	ns.Units.SetTesting(true)
	local header = ns.Group.Get("party")
	False(header:GetAttribute("showPlayer"), "the player is not put among them")
	Equal("party1", PartyButton(ns, 1):GetAttribute("unit"))
	ns.Units.SetTesting(false)
	Equal(0, #ns.GetProblems())
end)

Test("a screen that has its size by the login has every frame built in its place there and then", function()
	PugUnitFramesDB = OwnArrangement()
	Player()
	UIParent.width, UIParent.height = 1365, 768
	local ns = LoadAddon()
	M.Fire("ADDON_LOADED", "PugUnitFrames")
	UIParent.width, UIParent.height = 2134, 1200
	M.Fire("PLAYER_LOGIN")
	Near(-901, PugUnitFrames_focustarget.anchors[1][4], "before the world is entered")
	Equal(0, #ns.GetProblems())
end)

Test("a new frame's place chosen on the unscaled screen is chosen again even where it lies on nothing", function()
	PugUnitFramesDB = OwnArrangement({ player = { x = 0, y = -300 } }) -- nobody where the frame used to be pulled in to
	local ns = LateLogin(2134, 1200, "with an event")
	Equal(-901, ns.db.units.focustarget.x, "over the focus frame, not where the unscaled screen ended")
	AllSeen(ns, "the player elsewhere")
end)

---------------------------------------------------------------------------
-- A tune
---------------------------------------------------------------------------
-- Presses each controller button or key in turn and lets it go again, over a few frames.
local function EnterCode(keys)
	for key in keys:gmatch("%S+") do
		M.KeyDown(key)
		M.Advance(.05)
		M.Advance(.05) -- another frame with the same button down is not another press
		M.KeyUp(key)
		M.Advance(.05)
	end
end
local DIRECTIONS = "PADDUP PADDUP PADDDOWN PADDDOWN PADDLEFT PADDRIGHT PADDLEFT PADDRIGHT "
local ARROWS = "UP UP DOWN DOWN LEFT RIGHT LEFT RIGHT " -- the same on the keyboard
local TUNE_FILE = "Interface\\AddOns\\PugUnitFrames\\Art\\Feather.ogg"

local function TunePicture()
	for _, frame in ipairs(M.frames) do
		for _, region in ipairs(frame.regions) do
			if region.texture == "Interface\\AddOns\\PugUnitFrames\\Art\\Toasty" then return frame end
		end
	end
end

-- How many of the lines printed so far hold `fragment`.
local function Said(fragment)
	local count = 0
	for _, line in ipairs(M.printed) do
		if line:find(fragment, 1, true) then
			count = count + 1
		end
	end
	return count
end

Test("ten presses on a controller play the tune, and not again until it has ended", function()
	local ns = Login()
	SlashCmdList.PUGUNITFRAMES("status")
	False(Printed("Tune:"), "nothing gives the tune away before it is found")
	EnterCode(DIRECTIONS .. "PAD2")
	Equal(0, #M.soundFiles, "not before the last press")
	EnterCode("PAD1")
	Equal(1, #M.soundFiles)
	Equal(TUNE_FILE, M.soundFiles[1].path)
	Equal("Master", M.soundFiles[1].channel, "the main channel: heard with Sound Effects off too")
	Near(11.9, FeatherTunePlayingUntil - GetTime(), "FreeControl is told how long it plays")
	EnterCode(DIRECTIONS .. "PAD2 PAD1")
	Equal(1, #M.soundFiles, "no second copy over the first")
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Tune: played."))
	False(Printed("Tune: left to FreeControl."), "this addon is playing it: a press meanwhile changes nothing")
	M.Advance(12)
	EnterCode("PADDUP " .. DIRECTIONS .. "PAD2 PAD1")
	Equal(2, #M.soundFiles, "again once it has ended, even with an Up too many")
	Equal(0, #ns.GetProblems())
end)

Test("a controller's B and A may end the tune's presses either way round, as long as they are two", function()
	local ns = Login()
	EnterCode(DIRECTIONS .. "PAD2 PAD1")
	Equal(1, #M.soundFiles)
	M.Advance(12)
	EnterCode(DIRECTIONS .. "PAD1 PAD2")
	Equal(2, #M.soundFiles, "the other way round: a pad lettered the Nintendo way, or otherwise than the game says")
	M.Advance(12)
	EnterCode(DIRECTIONS .. "PAD1 PAD1")
	EnterCode(DIRECTIONS .. "PAD2 PAD2")
	Equal(2, #M.soundFiles, "one button twice is not the two")

	-- And nothing hangs on what the game says of the lettering.
	for _, labels in ipairs({ "Reverse", "Letters", "Shapes" }) do
		M.padLabels = labels
		local before = #M.soundFiles
		EnterCode(DIRECTIONS .. "PAD2 PAD1")
		M.Advance(12)
		EnterCode(DIRECTIONS .. "PAD1 PAD2")
		M.Advance(12)
		Equal(before + 2, #M.soundFiles, labels)
	end
	Equal(0, #ns.GetProblems())
end)

Test("a wrong press, a slow one, two at once or a held one start the tune's presses over", function()
	local ns = Login()
	EnterCode(DIRECTIONS:sub(8) .. "PAD2 PAD1")     -- an Up short
	EnterCode("PADDUP PADDUP PADDDOWN PADDLEFT PADDDOWN PADDRIGHT PADDLEFT PADDRIGHT PAD2 PAD1") -- two the wrong way round
	EnterCode(DIRECTIONS .. "PADDDOWN PAD2 PAD1")   -- a Down too many
	EnterCode(DIRECTIONS)
	M.Advance(2.1)                                  -- too long a wait
	EnterCode("PAD2 PAD1")
	Equal(0, #M.soundFiles)

	-- Two at once. The right one is asked about last, so that only the count of presses can
	-- tell the two apart.
	EnterCode(DIRECTIONS .. "PAD2")
	M.KeyDown("PADDLEFT")
	M.KeyDown("PAD1")
	M.Advance(.05)
	M.KeyUp("PADDLEFT")
	M.KeyUp("PAD1")
	M.Advance(.05)
	Equal(0, #M.soundFiles, "two buttons at once are no press of the code")

	M.KeyDown("PADDUP")
	for _ = 1, 4 do
		M.Advance(.05)
	end
	M.KeyUp("PADDUP")
	M.Advance(.05)
	EnterCode(DIRECTIONS:sub(15) .. "PAD2 PAD1")
	Equal(0, #M.soundFiles, "an Up held down is one Up")

	EnterCode(DIRECTIONS .. "PAD2 PAD1")
	Equal(1, #M.soundFiles, "and pressed right it plays")
	Equal(0, #ns.GetProblems())
end)

Test("a controller button that is not one of the tune's is not looked at, so it cannot get in the way", function()
	local ns = Login()
	local asked = {}
	local ask = IsKeyDown
	IsKeyDown = function(key)
		asked[key] = true
		return ask(key)
	end
	EnterCode("PADDUP PADDUP PADLTRIGGER PADDDOWN PADDDOWN PAD3 PADDLEFT PADDRIGHT PADPADDLE1 PADDLEFT PADDRIGHT PADRSTICK PAD2 PAD4 PAD1")
	Equal(1, #M.soundFiles, "with other buttons pressed in between")
	M.Advance(12)
	M.KeyDown("PADLTRIGGER")
	M.KeyDown("PADRSHOULDER")
	EnterCode(DIRECTIONS .. "PAD2 PAD1")
	M.KeyUp("PADLTRIGGER")
	M.KeyUp("PADRSHOULDER")
	Equal(2, #M.soundFiles, "and with others held down throughout")
	True(asked.PADDUP and asked.PAD1 and asked.UP and asked.A, "the tune's own are asked about")
	for _, key in ipairs({ "PADLTRIGGER", "PADRTRIGGER", "PADLSHOULDER", "PADRSHOULDER", "PAD3", "PAD4", "PADLSTICK", "PADRSTICK", "PADPADDLE1", "PADBACK", "PADFORWARD" }) do
		Equal(nil, asked[key], key .. " is never asked about")
	end
	IsKeyDown = ask
	Equal(0, #ns.GetProblems())
end)

Test("where the game will not answer for a controller's buttons, the tune takes the controller's own word", function()
	M.padLabels = "Letters"
	M.padBlind = true -- IsKeyDown says no for every controller button: the keyboard alone is seen that way
	local ns = Login()
	EnterCode(DIRECTIONS .. "PAD2")
	Equal(0, #M.soundFiles, "not before the last press")
	EnterCode("PAD1")
	Equal(1, #M.soundFiles)
	Equal(TUNE_FILE, M.soundFiles[1].path)
	EnterCode(DIRECTIONS .. "PAD2 PAD1")
	Equal(1, #M.soundFiles, "no second copy over the first")
	M.Advance(12)
	EnterCode(DIRECTIONS .. "PAD1 PAD2")
	Equal(2, #M.soundFiles, "either way round here too")
	M.Advance(12)
	EnterCode("PADDUP UP PADDDOWN DOWN LEFT PADDRIGHT PADDLEFT RIGHT PAD2 A")
	Equal(3, #M.soundFiles, "and mixed with the keyboard")

	M.Advance(12)
	M.KeyDown("PADDUP")
	for _ = 1, 4 do
		M.Advance(.05)
	end
	M.KeyUp("PADDUP")
	M.Advance(.05)
	EnterCode(DIRECTIONS:sub(15) .. "PAD2 PAD1")
	Equal(3, #M.soundFiles, "an Up held down is one Up")
	EnterCode(DIRECTIONS:sub(8) .. "PAD2 PAD1")
	Equal(3, #M.soundFiles, "and an Up short is not the code")
	EnterCode("PADDUP PADDUP PADLTRIGGER PADDDOWN PADDDOWN PADDLEFT PADDRIGHT PAD4 PADDLEFT PADDRIGHT PAD2 PAD1")
	Equal(4, #M.soundFiles, "pressed right it plays, other buttons or not")
	Equal(0, #ns.GetProblems())
end)

Test("a controller whose numbers and names do not agree is not believed for the tune, and nothing goes wrong", function()
	M.padLabels = "Letters"
	M.padBlind = true
	M.padMisnamed = true -- the number the game gives a button leads back to another button's name
	local ns = Login()
	EnterCode(DIRECTIONS .. "PAD2 PAD1")
	Equal(0, #M.soundFiles, "no button is taken on a guess")
	EnterCode(ARROWS .. "B A")
	Equal(1, #M.soundFiles, "the keyboard is as good as ever")
	Equal(0, #ns.GetProblems())
end)

Test("once the game has answered for all six of the tune's controller buttons, the controller is not asked again", function()
	M.padLabels = "Letters"
	local ns = Login()
	M.Advance(.05)
	True(M.padAsked > 0, "asked while nothing is known of the game's answers")
	EnterCode(DIRECTIONS .. "PAD2 PAD1")
	Equal(1, #M.soundFiles, "both ways saw every press, and each press counted once")
	local asked = M.padAsked
	for _ = 1, 10 do
		M.Advance(.05)
	end
	M.Advance(12)
	EnterCode(DIRECTIONS .. "PAD1 PAD2")
	Equal(asked, M.padAsked, "the game's own answers are enough from here on")
	Equal(2, #M.soundFiles)
	Equal(0, #ns.GetProblems())
end)

Test("an error from the controller's own report is said once, and the tune's keys still count", function()
	M.padLabels = "Letters"
	M.padStateFails = true
	local ns = Login()
	for _ = 1, 3 do
		M.Advance(.05)
	end
	Equal(1, M.padAsked, "not asked again")
	Equal(1, #ns.GetProblems(), "it is on record for /pug status")
	EnterCode(DIRECTIONS .. "PAD2 PAD1")
	Equal(1, #M.soundFiles, "the game still answers for the buttons")
	M.Advance(12)
	EnterCode(ARROWS .. "B A")
	Equal(2, #M.soundFiles, "and for the keyboard")
	SlashCmdList.PUGUNITFRAMES("tune")
	True(Printed("controller cannot be asked; its buttons answered for by the game 6 of 6, found in its own report (asking failed)"),
		"the line is still printed, and says so")
	Equal(1, M.padAsked, "nor does the line ask again")
	Equal(1, #M.luaErrors, "and the game was told once")
	wipe(M.luaErrors) -- this scenario's own doing, not a failure of it
end)

Test("beside a FreeControl that keeps the same time, the tune plays once", function()
	M.loadedAddOns.FreeControl = true
	M.addOnVersions.FreeControl = "1.10.5"
	-- FreeControl's watcher, made before this addon's and so run before it each frame. It comes
	-- to the last press first, once.
	local freeControlPlays = 0
	CreateFrame("Frame"):SetScript("OnUpdate", function()
		if freeControlPlays == 0 and IsKeyDown("PAD1") then
			freeControlPlays = 1
			FeatherTunePlayingUntil = GetTime() + 12
		end
	end)
	local ns = Login()
	EnterCode(DIRECTIONS .. "PAD2 PAD1")
	Equal(1, freeControlPlays)
	Equal(0, #M.soundFiles, "FreeControl is playing it: no second copy")
	Equal(nil, TunePicture(), "no second picture")
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Tune: left to FreeControl."), "/pug status says this addon heard the presses too")

	M.Advance(12)
	EnterCode(DIRECTIONS .. "PAD2 PAD1") -- FreeControl sits this one out
	Equal(1, #M.soundFiles, "left alone with the presses, this addon plays")
	Near(11.9, FeatherTunePlayingUntil - GetTime(), "and FreeControl is told for how long")
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Tune: played."))
	Equal(0, #ns.GetProblems())
end)

Test("beside a FreeControl that says nothing of playing, the tune is this addon's own to play", function()
	M.loadedAddOns.FreeControl = true
	local ns = Login()
	-- Up to 1.10.2 FreeControl does not keep the shared time, and what it makes of a controller's
	-- presses cannot be counted on: the tune is played here whatever version stands beside.
	for count, version in ipairs({ "1.10.0", "1.10.1", "1.10.2", "1.10.4" }) do
		M.addOnVersions.FreeControl = version
		EnterCode(DIRECTIONS .. "PAD2 PAD1")
		Equal(count, #M.soundFiles, "beside FreeControl " .. version)
		M.Advance(12)
	end
	Equal(0, #ns.GetProblems())
end)

Test("a tune the game will not play is said once, and not again after FreeControl has said it", function()
	M.soundRefused = true
	local ns = Login()
	EnterCode(DIRECTIONS .. "PAD2 PAD1")
	Equal(0, #M.soundFiles)
	Equal(1, Said("Could not play Feather.ogg"))
	Equal(nil, TunePicture(), "no picture until the tune starts")
	Equal(nil, FeatherTunePlayingUntil, "nothing is playing, so the next try is not held up")
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Tune: could not be played."))

	-- FreeControl tried in the same frame, before this addon, and has said so.
	local refuse = PlaySoundFile
	PlaySoundFile = function(...)
		FeatherTuneFailedAt = GetTime()
		return refuse(...)
	end
	EnterCode(DIRECTIONS .. "PAD2 PAD1")
	Equal(1, Said("Could not play Feather.ogg"), "one of the two says it, not both")

	PlaySoundFile = refuse
	EnterCode(DIRECTIONS .. "PAD2 PAD1")
	Equal(2, Said("Could not play Feather.ogg"), "on its own again, this addon says it")

	M.soundRefused = false
	EnterCode(DIRECTIONS .. "PAD2 PAD1")
	Equal(1, #M.soundFiles, "and it plays once the game will play it")
	Equal(0, #ns.GetProblems())
end)

Test("the tune's presses are looked at in a fight too, and nothing the game protects is touched", function()
	M.padLabels = "Letters"
	local ns = Login()
	M.SetCombat(true)
	EnterCode(DIRECTIONS .. "PAD2 PAD1")
	Equal(1, #M.soundFiles)
	M.Advance(12)
	M.padBlind = true
	EnterCode(ARROWS .. "B A")
	Equal(2, #M.soundFiles)
	Equal(0, #M.blocked)
	Equal(0, #ns.GetProblems())
end)

Test("the tune shows a click-through picture in combat, fades it out, and reuses it", function()
	local ns = Login()
	M.SetCombat(true)
	EnterCode(DIRECTIONS .. "PAD2")
	Equal(nil, TunePicture())
	EnterCode("PAD1")
	local picture = TunePicture()
	True(picture:IsVisible())
	Equal(UIParent, picture:GetParent())
	Equal("BOTTOMRIGHT", picture.anchors[1][1])
	False(picture.mouse)
	M.Advance(2.7)
	True(picture:GetAlpha() > 0 and picture:GetAlpha() < 1)
	M.Advance(.3)
	False(picture:IsShown())
	M.Advance(9)
	SlashCmdList.PUGUNITFRAMES("tune")
	True(picture:IsVisible())
	Equal(1, picture:GetAlpha())
	Equal(0, #M.blocked)
	Equal(0, #ns.GetProblems())
end)

Test("a client that cannot be asked about a button has no tune and no error", function()
	IsKeyDown = nil
	local ns = Login()
	M.KeyDown("PADDUP")
	M.Advance(.05)
	M.KeyUp("PADDUP")
	M.Advance(.05)
	Equal(0, #M.soundFiles)
	Equal(0, #ns.GetProblems())
end)

Test("an error while looking at the keys is reported once and ends the tune's watching", function()
	local ns = Login()
	local asked = 0
	IsKeyDown = function()
		asked = asked + 1
		error("the keys cannot be read")
	end
	for _ = 1, 3 do
		M.Advance(.05)
	end
	Equal(1, asked, "the keys are not asked about again")
	Equal(1, #ns.GetProblems(), "it is on record for /pug status")
	Equal(1, #M.luaErrors, "and the game was told once")
	wipe(M.luaErrors) -- this scenario's own doing, not a failure of it
end)

Test("the arrow keys, then B and A, play the tune from the keyboard", function()
	local ns = Login()
	EnterCode(ARROWS .. "B")
	Equal(0, #M.soundFiles, "not before the last press")
	EnterCode("A")
	Equal(1, #M.soundFiles)
	Equal(TUNE_FILE, M.soundFiles[1].path)
	Equal("Master", M.soundFiles[1].channel)
	EnterCode(ARROWS .. "B A")
	Equal(1, #M.soundFiles, "no second copy over the first")
	M.Advance(12)
	EnterCode(ARROWS .. "A B")
	Equal(1, #M.soundFiles, "on the keyboard, where the letters are plain, it is B then A")
	EnterCode(ARROWS:sub(4) .. "B A")
	Equal(1, #M.soundFiles, "nor with an Up short")
	EnterCode(ARROWS)
	M.Advance(2.1)
	EnterCode("B A")
	Equal(1, #M.soundFiles, "nor with too long a wait")
	EnterCode("UP " .. ARROWS .. "B A")
	Equal(2, #M.soundFiles, "pressed right it plays again, even with an Up too many")
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Tune: played."))
	Equal(0, #ns.GetProblems())
end)

Test("the tune's presses may come from the controller and the keyboard mixed", function()
	local ns = Login()
	EnterCode("PADDUP UP PADDDOWN DOWN LEFT PADDRIGHT PADDLEFT RIGHT PAD2 A")
	Equal(1, #M.soundFiles)
	M.Advance(12)
	EnterCode(DIRECTIONS .. "B A")
	Equal(2, #M.soundFiles, "the controller's arrows, the keyboard's letters")
	M.Advance(12)
	EnterCode(ARROWS .. "PAD1 A")
	Equal(3, #M.soundFiles, "either of the controller's two for B, then the keyboard's A")
	M.Advance(12)
	EnterCode(ARROWS .. "B PAD2")
	Equal(4, #M.soundFiles, "the keyboard's B, then either of the controller's two for A")
	M.Advance(12)
	EnterCode(ARROWS .. "PAD1 B")
	EnterCode(ARROWS .. "A PAD1")
	Equal(4, #M.soundFiles, "the keyboard's own letters keep their order")

	EnterCode(ARROWS .. "B")
	M.KeyDown("PADDLEFT")
	M.KeyDown("A")
	M.Advance(.05)
	M.KeyUp("PADDLEFT")
	M.KeyUp("A")
	M.Advance(.05)
	Equal(4, #M.soundFiles, "a key and a button at once are no press of the code")
	Equal(0, #ns.GetProblems())
end)

Test("/pug tune plays the tune without the presses and says what the game answered", function()
	local ns = Login()
	SlashCmdList.PUGUNITFRAMES("help")
	False(Printed("tune"), "it is in no list of commands: the tune is for finding")
	SlashCmdList.PUGUNITFRAMES("tune")
	Equal(1, #M.soundFiles)
	Equal(TUNE_FILE, M.soundFiles[1].path)
	Equal("Master", M.soundFiles[1].channel)
	True(Printed("Tune: Feather.ogg on Master; the game said true (sound 1); known file true; sound 1 at volume 0.8; controller input 1; controller none; its buttons answered for by the game 0 of 6, found in its own report 0 of 6; most presses in a row 0 of 10; seen none."))
	Near(12, FeatherTunePlayingUntil - GetTime(), "FreeControl is told it is playing")
	EnterCode(DIRECTIONS .. "PAD2 PAD1")
	Equal(1, #M.soundFiles, "and the presses start no second copy over it")
	SlashCmdList.PUGUNITFRAMES("tune")
	Equal(1, #M.soundFiles, "nor does asking for the line again")
	True(Printed("already playing"))
	-- While the tune plays no press counts, so each Up is where a code would start and the
	-- rest are not looked at: that is all the line can show of them.
	True(Printed("its buttons answered for by the game 1 of 6, found in its own report 0 of 6; most presses in a row 0 of 10; seen PADDUP PADDUP."))
	Equal(0, #ns.GetProblems())
end)

Test("/pug tune says how a controller's buttons were read and what else is not as it should be", function()
	M.padLabels = "Letters"
	M.padBlind = true
	M.soundRefused = true
	M.unknownFiles[TUNE_FILE] = true
	M.cvars.Sound_EnableAllSound, M.cvars.Sound_MasterVolume, M.cvars.GamePadEnable = "0", "0", "0"
	M.loadedAddOns.FreeControl = true
	M.addOnVersions.FreeControl = "1.10.5"
	local ns = Login()
	-- Seventeen presses seen (what comes before the first Up is not looked at): the line keeps
	-- the last twelve.
	EnterCode("B A PAD1 PADLTRIGGER " .. DIRECTIONS .. DIRECTIONS .. "PAD2")
	SlashCmdList.PUGUNITFRAMES("tune")
	True(Printed("Tune: Feather.ogg on Master; the game said false; known file false; sound 0 at volume 0; controller input 0; controller Letters; its buttons answered for by the game 0 of 6, found in its own report 6 of 6; most presses in a row 9 of 10; seen PADDRIGHT PADDLEFT PADDRIGHT PADDUP PADDUP PADDDOWN PADDDOWN PADDLEFT PADDRIGHT PADDLEFT PADDRIGHT PAD2; FreeControl 1.10.5."))
	Equal(0, #M.soundFiles)
	Equal(0, #ns.GetProblems())
end)

---------------------------------------------------------------------------
-- A hunter's hawks: what else the game keeps in a totem slot
---------------------------------------------------------------------------
Test("a hunter's hawks have their icons and their time under the plate, in the fight they are called in", function()
	-- A player's comment on 0.3.19: with the Hawk talent "there's no icon showing the duration
	-- of the Hawk effect. It appears in the default Blizzard UI". The game keeps the hawks of
	-- Summon Hawk in totem slots 2 and 3, eighteen seconds each, and draws them in its own
	-- totem row, which is gone with its player frame. Ours was a shaman's alone.
	local ns = Login("HUNTER")
	local totems = PugUnitFrames_player.totems
	True(totems, "a hunter's frame has the row")
	True(PugUnitFrames_player.active.Totems)
	local buttons = totems.buttons
	Equal(4, #buttons)
	-- The two slots the hawks take stand first, at the plate's left end.
	Equal(0, buttons[2].anchors[1][4], "slot 2")
	Equal(25, buttons[3].anchors[1][4], "slot 3")
	Equal(50, buttons[1].anchors[1][4], "slot 1")
	Equal(75, buttons[4].anchors[1][4], "slot 4")
	for slot = 1, 4 do
		Equal(0, buttons[slot].alpha, "nothing out: slot " .. slot)
	end

	M.SetCombat(true)
	M.totems[2] = { name = "Hawk", icon = 132172, start = M.now, length = 18 }
	M.Fire("PLAYER_TOTEM_UPDATE", 2)
	Sealed(buttons[2].alpha, "in a fight whether anything is there is sealed")
	Equal(1, Value(buttons[2].alpha), "the first hawk")
	Equal(132172, Value(buttons[2].icon.texture))
	Equal(18, M.SpanOf(buttons[2].cooldown.duration).length, "with the sweep of its eighteen seconds")
	Equal(0, Value(buttons[3].alpha))
	M.Advance(5)
	M.totems[3] = { name = "Hawk", icon = 132172, start = M.now, length = 18 }
	M.Fire("PLAYER_TOTEM_UPDATE", 3)
	Equal(1, Value(buttons[3].alpha), "a second one beside it")
	Equal(1, Value(buttons[2].alpha))
	-- The first one's time runs out, and the game sends no word of it.
	M.Advance(14)
	Equal(0, Value(buttons[2].alpha), "gone with its time")
	Equal(1, Value(buttons[3].alpha), "the second has four seconds yet")
	M.totems[2] = nil
	-- The fight ends with that one still out.
	M.SetCombat(false)
	Equal(1, buttons[3].alpha, "after the fight it is drawn from the open numbers")
	Equal(18, buttons[3].cooldown.length)
	Equal(0, buttons[2].alpha)
	M.totems[3] = nil
	M.Fire("PLAYER_TOTEM_UPDATE", 3)
	Equal(0, buttons[3].alpha, "and gone when the game says so")
	Equal(0, #M.blocked)
	Equal(0, #ns.GetProblems())
end)

Test("nothing of a hunter's row takes the mouse, in a fight or out of one", function()
	-- A shaman's slots are the game's secure buttons, so that a right click can send a totem
	-- away, and in a fight all four take the mouse. Nobody sends a hawk away: four squares under
	-- a hunter's plate that swallow clicks meant for the world would be all there is to it.
	local ns = Login("HUNTER")
	local totems = PugUnitFrames_player.totems
	Equal(0, #totems.clicks, "no secure buttons")
	Equal(nil, totems.clickHolder)
	for slot, button in ipairs(totems.buttons) do
		False(button:IsProtected(), "slot " .. slot .. " is an ordinary frame")
		False(button.mouse, "that lets the mouse through")
	end
	M.SetCombat(true)
	M.totems[2] = { name = "Hawk", icon = 132172, start = M.now, length = 18 }
	M.Fire("PLAYER_TOTEM_UPDATE", 2)
	for slot, button in ipairs(totems.buttons) do
		False(button.mouse, "in a fight too: slot " .. slot)
	end
	M.SetCombat(false)
	Equal(0, #M.blocked)
	Equal(0, #ns.GetProblems())

	-- The option that switches the row off puts it away.
	ns.db.units.player.totems = false
	ns.Refresh()
	False(totems.holder:IsShown())
	False(PugUnitFrames_player.active.Totems)
end)

Test("a hunter's row has its room under the plate as a shaman's has, and a class without slots has neither row nor room", function()
	local function Below(class)
		Player(class)
		PugUnitFramesDB = { schema = 3, profiles = { Default = CopyTable(BENCH) } }
		local cfg = PugUnitFramesDB.profiles.Default.units.player
		cfg.debuffs, cfg.debuffSide, cfg.reminders = 4, "below", false
		local ns = LoadAddon()
		M.Fire("ADDON_LOADED", "PugUnitFrames")
		M.Fire("PLAYER_LOGIN")
		M.Fire("PLAYER_ENTERING_WORLD")
		local frame = PugUnitFrames_player
		return ns, frame, -frame.auras.sides.below.container.anchors[1][5], ns.db.units.player.castHeight
	end
	local ns, frame, icons, cast = Below("HUNTER")
	-- Under the plate: the cast bar, then the row, then the icons, three apart.
	Equal(-(3 + cast + 3), frame.totems.holder.anchors[1][5], "the row, under the cast bar's place")
	Equal(3 + cast + 3 + 22 + 3, icons, "and the icons past it")
	Equal(0, #ns.GetProblems())
end)

Test("the row of totems and hawks stands over the plate for whoever chooses that, above the marks on its edge, and the icons there start past it", function()
	-- The hunter's question on 0.3.20: "is it possible to place the 'hawk' icon on top of the
	-- unit frame? Is there no way to adjust its position?"
	Player("HUNTER")
	PugUnitFramesDB = { schema = 3, profiles = { Default = CopyTable(BENCH) } }
	local cfg = PugUnitFramesDB.profiles.Default.units.player
	cfg.debuffs, cfg.debuffSide, cfg.reminders = 4, "above", false
	local ns = Login()
	local frame = PugUnitFrames_player
	local holder = frame.totems.holder
	local icons = frame.auras.sides.above.container
	cfg = ns.db.units.player
	Equal("below", cfg.totemSide, "it starts under the plate, where it was")
	Equal("TOPLEFT", holder.anchors[1][1])
	Equal("BOTTOMLEFT", holder.anchors[1][3])
	local under = holder.anchors[1][5]
	Equal(-(3 + cfg.castHeight + 3), under, "under the cast bar's place")
	Equal(3, icons.anchors[1][5], "and the icons over the plate start at its edge")

	cfg.totemSide = "above"
	ns.Refresh()
	Equal(1, #holder.anchors, "the row hangs by one corner")
	Equal("BOTTOMLEFT", holder.anchors[1][1], "its lower left")
	Equal(frame.body, holder.anchors[1][2])
	Equal("TOPLEFT", holder.anchors[1][3], "on the plate's upper left")
	Equal(0, holder.anchors[1][4])
	-- The mark of a fight rides the left end of the plate's top edge, half over it, and a fight
	-- is when a hawk is out: the row starts a pixel above the mark.
	Equal("TOPLEFT", frame.marks.state.anchors[1][3], "the mark of a fight is at that end")
	local mark = ns.Frame.MarkSize(cfg) / 2
	True(mark > 3, "and reaches further over the edge than the three a row keeps from it")
	Equal(mark + 1, holder.anchors[1][5], "clear of it")
	Equal(mark + 1 + 22 + 3, icons.anchors[1][5], "the icons over the plate start past the row")
	-- The row itself is as it was: the two slots of the hawks first.
	Equal(0, frame.totems.buttons[2].anchors[1][4], "slot 2")
	Equal(25, frame.totems.buttons[3].anchors[1][4], "slot 3")
	Equal(frame.totems.holder, frame.totems.buttons[2].anchors[1][2])
	-- A hawk out, in a fight: drawn up there like down below.
	M.SetCombat(true)
	M.totems[2] = { name = "Hawk", icon = 132172, start = M.now, length = 18 }
	M.Fire("PLAYER_TOTEM_UPDATE", 2)
	Equal(1, Value(frame.totems.buttons[2].alpha))
	M.totems[2] = nil
	M.SetCombat(false)

	-- With no mark at that end of the edge the row starts three over the plate, like any other.
	cfg.combat, cfg.leader, cfg.role = false, false, false
	ns.Refresh()
	Equal(3, holder.anchors[1][5])
	Equal(3 + 22 + 3, icons.anchors[1][5])
	cfg.combat = true

	cfg.totemSide = "below"
	ns.Refresh()
	Equal("TOPLEFT", holder.anchors[1][1], "and back under the plate")
	Equal("BOTTOMLEFT", holder.anchors[1][3])
	Equal(under, holder.anchors[1][5])
	Equal(3, icons.anchors[1][5])
	Equal(0, #M.blocked)
	Equal(0, #ns.GetProblems())
end)

Test("a shaman's totems over the plate are clicked where they are seen", function()
	Player("SHAMAN")
	PugUnitFramesDB = { schema = 3, profiles = { Default = CopyTable(BENCH) } }
	PugUnitFramesDB.profiles.Default.units.player.totemSide = "above"
	local ns = Login()
	local frame = PugUnitFrames_player
	local totems = frame.totems
	Equal("BOTTOMLEFT", totems.holder.anchors[1][1])
	local over = totems.holder.anchors[1][5]
	True(over > 0, "over the plate")
	for slot = 1, 4 do
		local click = totems.clicks[slot]
		Equal(1, #click.anchors)
		Equal("BOTTOMLEFT", click.anchors[1][1], "slot " .. slot .. ": the button that takes the click")
		Equal(frame, click.anchors[1][2], "hangs on the unit button, as under the plate")
		Equal("TOPLEFT", click.anchors[1][3])
		Equal((slot - 1) * 25, click.anchors[1][4], "at its icon's place along the row")
		Equal(over, click.anchors[1][5], "and at the row's height")
	end
	M.totems[1] = { icon = 310, start = M.now, length = 120 }
	M.Fire("PLAYER_TOTEM_UPDATE", 1)
	True(totems.clicks[1].mouse, "a totem's slot takes the mouse")
	M.Press(totems.clicks[1], "RightButton")
	Equal(1, M.destroyed[1], "and a right click sends it away")
	-- Moved under the plate again, the buttons go with the icons.
	ns.db.units.player.totemSide = "below"
	ns.Refresh()
	Equal("TOPLEFT", totems.clicks[2].anchors[1][1])
	Equal("BOTTOMLEFT", totems.clicks[2].anchors[1][3])
	Equal(totems.holder.anchors[1][5], totems.clicks[2].anchors[1][5])
	Equal(0, #M.blocked)
	Equal(0, #ns.GetProblems())
end)

Test("with the row over the plate the raid mark keeps inside, as it does for icons there", function()
	Player("HUNTER")
	PugUnitFramesDB = { schema = 3, profiles = { Default = CopyTable(BENCH) } }
	local cfg = PugUnitFramesDB.profiles.Default.units.player
	cfg.name = false -- one line of text: the raid mark rides the middle of the top edge
	local ns = Login()
	local mark = PugUnitFrames_player.marks.raid
	Equal("CENTER", mark.anchors[1][1], "on the edge")
	Equal("TOP", mark.anchors[1][3])
	ns.db.units.player.totemSide = "above"
	ns.Refresh()
	Equal("TOP", mark.anchors[1][1], "inside, under the edge")
	Equal("TOP", mark.anchors[1][3])
	True(mark.anchors[1][5] < 0)
	-- Switched off, the row is not there to keep clear of.
	ns.db.units.player.totems = false
	ns.Refresh()
	Equal("CENTER", mark.anchors[1][1])
	Equal(0, #ns.GetProblems())
end)

Test("a class without totem slots is not moved by the row's side, and a side that is none is put right", function()
	Player("MAGE")
	PugUnitFramesDB = { schema = 3, profiles = { Default = { units = { player = { totemSide = "left", name = false, buffs = 4, buffSide = "above" } } } } }
	local ns = Login()
	local frame = PugUnitFrames_player
	Equal("below", ns.db.units.player.totemSide, "a side that is none goes back to under the plate")
	ns.db.units.player.totemSide = "above"
	ns.Refresh()
	Equal(nil, frame.totems, "no row is made for a mage")
	Equal(3, frame.auras.sides.above.container.anchors[1][5], "and the icons over the plate start at its edge")
	for _, kind in ipairs({ "target", "targettarget", "focus", "focustarget", "pet", "party", "partypet", "raid" }) do
		Equal(nil, ns.db.units[kind].totemSide, kind .. " has no such setting")
	end
	Equal(0, #ns.GetProblems())
end)

Test("settings from before the row had a side keep it under the plate, and the options offer the side on the player's frame only", function()
	Player("HUNTER")
	PugUnitFramesDB = { schema = 3, profiles = { Default = { units = { player = { totems = true } } } } }
	local ns = Login()
	Equal("below", ns.db.units.player.totemSide)
	Settings.OpenToCategory(ns.Options.framesCategory:GetID())
	local page = ns.Options.pages.frames
	page.sections.bars:Click()
	True(page.controls.totems:IsShown())
	local choice = page.controls.totemSide
	True(choice:IsShown(), "on the player's frame")
	Equal("Below", choice.children[1]:GetText())
	choice.children[1]:Click("LeftButton")
	Equal("above", ns.db.units.player.totemSide)
	Equal("Above", choice.children[1]:GetText())
	Equal("BOTTOMLEFT", PugUnitFrames_player.totems.holder.anchors[1][1], "the row moves at once")
	choice.children[1]:Click("LeftButton")
	Equal("below", ns.db.units.player.totemSide, "round the end")
	Equal("TOPLEFT", PugUnitFrames_player.totems.holder.anchors[1][1])
	page.tabs.target:Click()
	False(choice:IsShown(), "no other frame has the row")
	Equal(0, #ns.GetProblems())
end)

Test("a class the game gives no totem slot has no row, no room for one and no line in /pug status", function()
	Player("MAGE")
	PugUnitFramesDB = { schema = 3, profiles = { Default = CopyTable(BENCH) } }
	local cfg = PugUnitFramesDB.profiles.Default.units.player
	cfg.debuffs, cfg.debuffSide, cfg.reminders = 4, "below", false
	local ns = Login()
	local frame = PugUnitFrames_player
	Equal(nil, frame.totems, "nothing is made")
	False(frame.active.Totems)
	Equal(3 + ns.db.units.player.castHeight + 3, -frame.auras.sides.below.container.anchors[1][5], "the icons start right under the cast bar's place")
	-- Whatever the game were to say of a slot, nobody asks.
	M.totems[2] = { name = "Something", icon = 1, start = M.now, length = 18 }
	M.Fire("PLAYER_TOTEM_UPDATE", 2)
	M.SetCombat(true)
	M.Advance(1)
	M.SetCombat(false)
	SlashCmdList.PUGUNITFRAMES("status")
	False(Printed("Totems"))
	Equal(0, #ns.GetProblems())
end)

Test("/pug status tells a hunter what the game says of each slot", function()
	local ns = Login("HUNTER")
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Totems: 1 empty, 2 empty, 3 empty, 4 empty (GetTotemDuration: -)."))
	M.SetCombat(true)
	M.totems[2] = { name = "Hawk", icon = 132172, start = M.now, length = 18 }
	M.printed = {}
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Totems: 1 sealed, 2 sealed, 3 sealed, 4 sealed (GetTotemDuration: 2)."), "in a fight: the slot the game has a span of time for")
	M.SetCombat(false)
	M.printed = {}
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Totems: 1 empty, 2 standing 18s, 3 empty, 4 empty (GetTotemDuration: 2)."), "and after it, with the hawk still out")
	Equal(0, #ns.GetProblems())
end)

Test("a look at the slots that goes wrong in a fight is said once and ends the looking", function()
	local ns = Login("HUNTER")
	local totems = PugUnitFrames_player.totems
	M.SetCombat(true)
	local asked = 0
	local real = GetTotemInfo
	GetTotemInfo = function()
		asked = asked + 1
		error("the game would not say")
	end
	M.Advance(1)
	Equal(1, asked, "one look, which fails at the first slot")
	Equal(1, #ns.GetProblems(), "and is reported")
	M.Advance(1)
	M.Advance(1)
	Equal(1, asked, "no second look by the clock")
	Equal(1, ns.GetProblems()[1].count)
	-- The game's own word of a change still draws the row.
	GetTotemInfo = real
	M.totems[2] = { name = "Hawk", icon = 132172, start = M.now, length = 18 }
	M.Fire("PLAYER_TOTEM_UPDATE", 2)
	Equal(1, Value(totems.buttons[2].alpha))
	M.luaErrors = {} -- expected in this scenario
end)

---------------------------------------------------------------------------
-- The target's and the focus's range
---------------------------------------------------------------------------
-- Spells with a reach, by their numbers in the game, and what this section sets up with them.
local R = {
	FIREBALL = 133, FIREBALL_2 = 143, FROSTBOLT = 116, INTELLECT = 1459,
	AUTO_SHOT = 75, RAPTOR_STRIKE = 2973, SUMMON_HAWK = 1293241, ARCANE_SHOT = 3044, AIMED_SHOT = 19434,
	HEROIC_STRIKE = 78, CHARGE = 100,
	SMITE = 585, LESSER_HEAL = 2050,
}
R.SPELLS = {
	[R.FIREBALL] = { name = "Fireball", reach = 35, harmful = true }, [R.FIREBALL_2] = { name = "Fireball", reach = 35, harmful = true },
	[R.FROSTBOLT] = { name = "Frostbolt", reach = 30, harmful = true },
	[R.INTELLECT] = { name = "Arcane Intellect", icon = 135932, reach = 30, helpful = true },
	[R.AUTO_SHOT] = { name = "Auto Shot", reach = 35, near = 8, harmful = true },
	[R.RAPTOR_STRIKE] = { name = "Raptor Strike", reach = 5, harmful = true },
	[R.SUMMON_HAWK] = { name = "Summon Hawk", reach = 35, harmful = true },
	[R.ARCANE_SHOT] = { name = "Arcane Shot", reach = 35, near = 8, harmful = true },
	[R.AIMED_SHOT] = { name = "Aimed Shot", reach = 35, near = 8, harmful = true },
	[R.HEROIC_STRIKE] = { name = "Heroic Strike", reach = 5, harmful = true },
	[R.CHARGE] = { name = "Charge", reach = 25, near = 8, harmful = true },
	[R.SMITE] = { name = "Smite", reach = 30, harmful = true },
	[R.LESSER_HEAL] = { name = "Lesser Heal", reach = 40, helpful = true },
}

-- A player of this class who knows these spells, with the target's and the focus's fading
-- switched on (it starts off), logged in.
function R.Login(class, known, settings)
	Player(class)
	for spell, facts in pairs(R.SPELLS) do
		M.spells[spell] = facts
	end
	for _, spell in ipairs(known) do
		M.knownSpells[spell] = true
	end
	PugUnitFramesDB = { schema = 3, profiles = { Default = CopyTable(BENCH) } }
	local units = PugUnitFramesDB.profiles.Default.units
	units.target.range, units.focus.range = true, true
	for key, value in pairs(settings or {}) do
		units.player[key] = value
	end
	return Login()
end

-- Someone to target, this many yards away. Of someone who is not of the group the game has no
-- word of its own on being in range.
function R.Enemy(distance, extra)
	local fields = { name = "Hogger", level = 11, reaction = 2, canAttack = true, distance = distance, inRange = false, rangeChecked = false }
	for key, value in pairs(extra or {}) do
		fields[key] = value
	end
	return fields
end

function R.Friend(distance, extra)
	local fields = { name = "Marshal Dughan", level = 25, reaction = 5, distance = distance, inRange = false, rangeChecked = false }
	for key, value in pairs(extra or {}) do
		fields[key] = value
	end
	return fields
end

-- The target moves to this distance and stays there for a second, in which the frame is looked
-- at again four times: someone who steps out of reach fades once that has lasted a moment.
function R.At(distance, token)
	M.units[token or "target"].distance = distance
	for _ = 1, 4 do
		M.Advance(0.25)
	end
end

Test("the target fades while it is out of reach of every attack the player knows, and is back within reach of one", function()
	-- A player's wish: "whenever I can't cast my spells on the target because they're too far
	-- away, the Target frame fades out."
	local ns = R.Login("MAGE", { R.FIREBALL, R.FROSTBOLT })
	local frame = PugUnitFrames_target
	True(frame.active.Range)
	local far = ns.db.farAlpha
	Target(R.Enemy(20))
	Equal(1, frame.body.alpha, "at twenty yards, drawn as the target is picked")
	PlainValue(frame.body.alpha, "an open answer, as Blizzard documents it")
	R.At(33)
	Equal(1, frame.body.alpha, "Frostbolt is short of it, Fireball reaches")
	R.At(36)
	Near(far, frame.body.alpha, "beyond both")
	Near(far, frame.body.shadow.holder.alpha, "and the plate's shadow fades with it")
	M.units.target.distance = 34
	M.Advance(0.1)
	Near(far, frame.body.alpha, "looked at five times a second, not every frame")
	M.Advance(0.1)
	Equal(1, frame.body.alpha, "within reach again")
	Equal(1, frame.body.shadow.holder.alpha)

	-- In a fight nothing about it is different.
	M.SetCombat(true)
	R.At(50)
	Near(far, frame.body.alpha, "in a fight")
	PlainValue(frame.body.alpha)
	Target(R.Enemy(10, { name = "Wolf" }))
	Equal(1, frame.body.alpha, "a new target is drawn at once")
	M.SetCombat(false)
	Equal(nil, PugUnitFrames_player.body.alpha, "the player's own frame does not fade")
	Equal(0, #M.blocked)
	Equal(0, #ns.GetProblems())
end)

Test("the target's and the focus's fading is a switch that starts off, and switched off the game is asked nothing", function()
	Player("MAGE")
	for spell, facts in pairs(R.SPELLS) do
		M.spells[spell] = facts
	end
	M.knownSpells[R.FIREBALL] = true
	PugUnitFramesDB = {}
	local ns = Login()
	local units, frame = ns.db.units, PugUnitFrames_target
	False(units.target.range, "the target's starts off")
	False(units.focus.range, "and the focus's")
	True(units.party.range, "the party's is on, as it was")
	True(ns.Defaults.UnitSpec("target", "range"), "a setting of the target")
	True(ns.Defaults.UnitSpec("focus", "range"))
	Equal(nil, ns.Defaults.UnitSpec("player", "range"), "and not of the player")
	Target(R.Enemy(60))
	M.Advance(1)
	Equal(nil, frame.body.alpha, "far away and in full")
	Equal(nil, frame.reach, "nothing is made for it")
	Equal(0, M.reachAsks, "and the game is asked nothing")

	-- Switched on in the options, and off again.
	units.target.range = true
	ns.Refresh()
	Near(ns.db.farAlpha, frame.body.alpha, "switched on: faded at once")
	units.target.range = false
	ns.Refresh()
	Equal(1, frame.body.alpha, "switched off: back in full")
	Equal(1, frame.body.shadow.holder.alpha)
	local asks = M.reachAsks
	M.Advance(1)
	Equal(asks, M.reachAsks, "and nothing is asked any more")
	Equal(0, #ns.GetProblems())
end)

Test("settings saved before there was such a switch have it off", function()
	Player("MAGE")
	PugUnitFramesDB = { schema = 3, profiles = { Default = CopyTable(BENCH) } }
	local ns = Login()
	Equal(false, ns.db.units.target.range)
	Equal(false, ns.db.units.focus.range)
	Equal(0, #ns.GetProblems())
end)

Test("the options have the switch on the target's page and the focus's, under the name the party's has", function()
	local ns = R.Login("MAGE", { R.FIREBALL })
	Settings.OpenToCategory(ns.Options.framesCategory:GetID())
	local page = ns.Options.pages.frames
	page.sections.marks:Click()
	for _, kind in ipairs({ "target", "focus", "party" }) do
		page.tabs[kind]:Click()
		local control = page.controls.range
		True(control:IsShown(), kind .. " has it")
		Equal("Fade when out of range", control.Text:GetText())
	end
	page.tabs.player:Click()
	False(page.controls.range:IsShown(), "the player's page has none")
	page.tabs.target:Click()
	True(page.controls.range:GetChecked(), "ticked, as the settings have it")
	page.controls.range:SetChecked(false)
	page.controls.range:Click()
	Equal(false, ns.db.units.target.range, "a click switches it off")
	Equal(1, PugUnitFrames_target.body.alpha, "and the frame is in full")
	Equal(0, #ns.GetProblems())
end)

Test("a friend fades by the spells that help, and someone with nothing to cast on a friend sees friends in full", function()
	local ns = R.Login("MAGE", { R.FIREBALL, R.INTELLECT })
	local frame, far = PugUnitFrames_target, ns.db.farAlpha
	Target(R.Friend(25))
	Equal(1, frame.body.alpha, "within reach of Arcane Intellect")
	R.At(33)
	Near(far, frame.body.alpha, "beyond it: that Fireball would reach so far says nothing of a friend")
	-- An enemy is measured by the attacks alone.
	Target(R.Enemy(33))
	Equal(1, frame.body.alpha, "Fireball reaches an enemy there")
	Equal(0, #ns.GetProblems())
end)

Test("a warrior's friends stay in full, and an enemy is within reach of a charge, a blade or neither", function()
	local ns = R.Login("WARRIOR", { R.HEROIC_STRIKE, R.CHARGE })
	local frame, far = PugUnitFrames_target, ns.db.farAlpha
	Target(R.Friend(90))
	M.Advance(1)
	Equal(1, Value(frame.body.alpha), "nothing to cast on a friend: no telling, and in full")
	-- A game that says nothing at all about the range of someone who is not of the group.
	M.noRangeWord = true
	M.Advance(0.25)
	Equal(1, frame.body.alpha, "no word from the game either: in full")
	PlainValue(frame.body.alpha)
	M.noRangeWord = false
	Target(R.Enemy(3))
	Equal(1, frame.body.alpha, "at arm's length")
	R.At(20)
	Equal(1, frame.body.alpha, "a charge away")
	R.At(27)
	Near(far, frame.body.alpha, "further than a charge")
	R.At(6)
	Near(far, frame.body.alpha, "too far for the blade and too near for the charge")
	Equal(0, #ns.GetProblems())
end)

Test("a hunter's target is measured by the shots and the blade, and fades beyond the bow whatever a hawk would reach", function()
	-- A hunter's comment on 0.3.20: the fading "currently seems to use the range of Hunter's
	-- Mark", a hundred yards, and "it would be better if it used the range of Arcane Shot, Aimed
	-- Shot, etc. instead - basically the standard 8-35 yard spells". Summon Hawk was one of the
	-- spells a hunter was measured by. The game's tables give the talent 35 yards, and the two
	-- spells that put the hawks into the world Hunter's Mark's very hundred. Here is a game that
	-- answers for the talent by those.
	local ns = R.Login("HUNTER", { R.AUTO_SHOT, R.ARCANE_SHOT, R.AIMED_SHOT, R.RAPTOR_STRIKE, R.SUMMON_HAWK })
	M.spells[R.SUMMON_HAWK].reach = 100
	local frame, far = PugUnitFrames_target, ns.db.farAlpha
	Target(R.Enemy(20))
	Equal(1, frame.body.alpha, "in bow range")
	R.At(34)
	Equal(1, frame.body.alpha, "at its end")
	R.At(40)
	Near(far, frame.body.alpha, "beyond the bow, though a hawk could be sent that far")
	R.At(90)
	Near(far, frame.body.alpha, "and further")
	R.At(20)
	Equal(1, frame.body.alpha, "back in bow range")
	R.At(6)
	Near(far, frame.body.alpha, "too near for the bow, too far for the blade: nothing of the hunter's reaches")
	R.At(4)
	Equal(1, frame.body.alpha, "in reach of the blade")
	Equal(nil, M.reachAsked[R.SUMMON_HAWK], "the hawk is not asked about")
	True(M.reachAsked[R.AUTO_SHOT] > 0, "the shots are")
	-- The spells a hunter is measured by, as the list has them.
	local names = {}
	for _, ranks in ipairs(ns.Elements.Range.reach.HUNTER.attack) do
		names[#names + 1] = ranks[1]
	end
	Equal("75 3044 19434 2973", table.concat(names, " "), "Auto Shot, Arcane Shot, Aimed Shot, Raptor Strike")
	for _, ranks in ipairs(ns.Elements.Range.reach.HUNTER.attack) do
		for _, spell in ipairs(ranks) do
			False(spell == 1293241 or spell == 1293525 or spell == 1293526 or spell == 1293527, "no rank of Summon Hawk")
		end
	end
	Equal(0, #ns.GetProblems())
end)

Test("someone who steps out of reach fades after a moment, so an enemy running through the gap between bow and blade makes no blink", function()
	local ns = R.Login("HUNTER", { R.AUTO_SHOT, R.RAPTOR_STRIKE })
	local frame, far = PugUnitFrames_target, ns.db.farAlpha
	local function Moves(distance)
		M.units.target.distance = distance
		M.Advance(0.25) -- one look
	end
	Target(R.Enemy(20))
	Equal(1, frame.body.alpha, "in bow range")
	-- An enemy runs in: through the three yards neither the bow nor the blade reaches.
	Moves(7)
	Equal(1, frame.body.alpha, "in the gap, a quarter of a second: still in full")
	Moves(6)
	Equal(1, frame.body.alpha, "half a second")
	Moves(4)
	Equal(1, frame.body.alpha, "and at the blade: it never blinked")
	-- One that stays in the gap is out of reach, and fades once that has lasted.
	Moves(6)
	Equal(1, frame.body.alpha)
	Moves(6)
	Moves(6)
	Equal(1, frame.body.alpha, "three looks, just short of the wait")
	Moves(6)
	Near(far, frame.body.alpha, "the fourth: out of reach for longer than the wait")
	Moves(6)
	Near(far, frame.body.alpha, "and it stays faded")
	-- Within reach again is drawn at once.
	Moves(20)
	Equal(1, frame.body.alpha, "back in bow range, at the next look")
	-- Stepping out of reach and straight back in starts the wait afresh.
	Moves(40)
	Moves(40)
	Equal(1, frame.body.alpha)
	Moves(30)
	Moves(40)
	Moves(40)
	Moves(40)
	Equal(1, frame.body.alpha, "three looks out, after one in: not yet")
	Moves(40)
	Near(far, frame.body.alpha, "the fourth")
	-- A target picked while it is out of reach is drawn faded at once: there is nothing to wait for.
	Target(R.Enemy(20, { name = "Wolf" }))
	Equal(1, frame.body.alpha)
	Target(R.Enemy(60))
	Near(far, frame.body.alpha, "another target, sixty yards away: faded as it is picked")
	-- The focus keeps its own count.
	Focus(R.Enemy(20, { name = "Boar" }))
	local focus = PugUnitFrames_focus
	Equal(1, focus.body.alpha)
	M.units.focus.distance = 50
	M.Advance(0.25)
	Equal(1, focus.body.alpha, "the focus has only just stepped out")
	Near(far, frame.body.alpha, "while the target is long out of reach")
	M.Advance(0.25)
	M.Advance(0.25)
	M.Advance(0.25)
	Near(far, focus.body.alpha)
	Equal(0, #ns.GetProblems())
end)

Test("/pug status tells a hunter why a target is not measured: a friend, a corpse, someone out of sight", function()
	-- The same hunter's line from the game, as 0.3.20 printed it: "Auto Shot -, Arcane Shot -,
	-- Summon Hawk -, Raptor Strike -." Four dashes: nothing was asked about that target, and
	-- the line did not say why.
	local ns = R.Login("HUNTER", { R.AUTO_SHOT, R.ARCANE_SHOT, R.RAPTOR_STRIKE })
	local frame, far = PugUnitFrames_target, ns.db.farAlpha
	Target(R.Friend(60))
	M.Advance(0.25)
	Equal(1, Value(frame.body.alpha), "a friend sixty yards away: a hunter has nothing to measure a friend by")
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Range of target and focus: Auto Shot -, Arcane Shot -, Raptor Strike - (the target cannot be attacked, no spell here can measure this target: it fades only out of sight)."),
		"the line says so")
	-- Too far away to be drawn: that is where such a target fades, at about a hundred yards.
	M.units.target.visible = false
	M.Advance(0.25)
	Near(far, frame.body.alpha, "out of sight")
	M.printed = {}
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("(the target cannot be attacked, the target is out of sight, no spell here can measure this target: it fades only out of sight)."))
	-- An enemy that has just been killed.
	Target(R.Enemy(20, { dead = true }))
	M.printed = {}
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Range of target and focus: Auto Shot -, Arcane Shot -, Raptor Strike - (the target is dead, no spell here can measure this target: it fades only out of sight)."))
	-- A living enemy: the answers, and no note.
	Target(R.Enemy(50))
	M.printed = {}
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Range of target and focus: Auto Shot no, Arcane Shot no, Raptor Strike no."), "an enemy beyond the bow")
	R.At(20)
	M.printed = {}
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Range of target and focus: Auto Shot yes, Arcane Shot yes, Raptor Strike no."))
	Equal(0, #ns.GetProblems())
end)

Test("of each spell the highest rank the player knows is asked about, and a spell learned later counts from then on", function()
	-- Each rank of a spell is a spell of its own. A mage who knows only the second rank of
	-- Fireball is measured by that one.
	local ns = R.Login("MAGE", { R.FIREBALL_2 })
	local frame, far = PugUnitFrames_target, ns.db.farAlpha
	Target(R.Enemy(34))
	Equal(1, frame.body.alpha, "the second rank reaches")
	R.At(36)
	Near(far, frame.body.alpha)
	-- With two ranks known it is still one question a look, about the higher of them: the one
	-- a player casts. (Up to 0.3.23 it was the lower.)
	M.knownSpells[R.FIREBALL] = true
	M.Fire("SPELLS_CHANGED")
	M.Advance(0.25)
	local asks, first, second = M.reachAsks, M.reachAsked[R.FIREBALL], M.reachAsked[R.FIREBALL_2]
	M.Advance(0.25)
	Equal(asks + 1, M.reachAsks, "one spell, one question")
	Equal(second + 1, M.reachAsked[R.FIREBALL_2], "about the second rank")
	Equal(first, M.reachAsked[R.FIREBALL], "and not about the first")
	M.knownSpells[R.FIREBALL] = nil
	M.Fire("SPELLS_CHANGED")

	-- A priest who knows no spell yet: nothing can tell, and the frame stays in full.
	M.knownSpells[R.FIREBALL_2] = nil
	M.Fire("SPELLS_CHANGED")
	R.At(80)
	Equal(1, Value(frame.body.alpha), "no spell to measure by: in full")
	M.knownSpells[R.FROSTBOLT] = true
	M.Fire("LEARNED_SPELL_IN_SKILL_LINE", R.FROSTBOLT, 6)
	M.Advance(0.25)
	Near(far, frame.body.alpha, "Frostbolt learned: measured by it")
	R.At(29)
	Equal(1, frame.body.alpha)
	Equal(0, #ns.GetProblems())
end)

Test("someone too far away for the game to draw is out of reach, although the game has no answer about any spell and them", function()
	local ns = R.Login("MAGE", { R.FIREBALL })
	local frame, far = PugUnitFrames_target, ns.db.farAlpha
	Target(R.Enemy(60))
	Near(far, frame.body.alpha, "sixty yards: Fireball says no")
	M.units.target.visible = false
	R.At(140)
	Near(far, frame.body.alpha, "out of sight: no answer, and still out of reach")
	PlainValue(frame.body.alpha)
	-- A warrior has nothing to cast on a friend, so a friend in sight is in full; out of sight
	-- is out of reach for anyone.
	Target(R.Friend(140, { visible = false }))
	Near(far, frame.body.alpha, "a friend out of sight")
	M.units.target.visible = true
	R.At(30)
	Equal(1, Value(frame.body.alpha), "and back in sight")
	-- A spell that says it reaches is believed before anything else.
	M.reachOfUnseen = true
	Target(R.Enemy(20, { visible = false }))
	Equal(1, frame.body.alpha, "Fireball reaches: within reach, whatever the game says of seeing them")
	Equal(0, #ns.GetProblems())
end)

Test("the dead, and those who can be neither attacked nor helped, are never asked about and stay in full", function()
	local ns = R.Login("MAGE", { R.FIREBALL, R.INTELLECT })
	local frame = PugUnitFrames_target
	-- A game that says "no" where a spell cannot be cast on someone at all (its documentation
	-- says only that the answer is "nil if the range check was invalid").
	M.reachSaysNo = true
	Target(R.Enemy(80, { dead = true }))
	M.Advance(1)
	Equal(1, Value(frame.body.alpha), "a corpse")
	Target({ name = "Innkeeper Farley", reaction = 4, distance = 80, inRange = false, rangeChecked = false })
	M.Advance(1)
	Equal(1, Value(frame.body.alpha), "someone neutral")
	Equal(0, M.reachAsks, "the game was not asked about either")
	-- And each kind of spell is asked only about those it is for: an enemy within reach of the
	-- attacks is in full although no helping spell reaches an enemy, and the other way round.
	Target(R.Enemy(20))
	Equal(1, frame.body.alpha)
	Target(R.Friend(20))
	Equal(1, frame.body.alpha)
	Equal(0, #ns.GetProblems())
end)

Test("where no spell can tell, a member of the group has the game's own word, as on the party frames", function()
	local ns = R.Login("WARRIOR", { R.HEROIC_STRIKE })
	Party(2)
	local frame, far = PugUnitFrames_target, ns.db.farAlpha
	Target(Friend(1, { distance = 60, inRange = false, rangeChecked = true }))
	Sealed(frame.body.alpha, "the game's word on a group member comes sealed")
	Near(far, Value(frame.body.alpha), "out of range, as the game judges it")
	M.units.target.inRange = true
	M.Advance(0.25)
	Equal(1, Value(frame.body.alpha), "and in range")
	-- A healer's spells can tell, and are believed before it.
	Equal(0, #ns.GetProblems())
end)

Test("a priest's group member is measured by the healing spells, not by the game's word", function()
	local ns = R.Login("PRIEST", { R.SMITE, R.LESSER_HEAL })
	Party(2)
	local frame, far = PugUnitFrames_target, ns.db.farAlpha
	Target(Friend(1, { distance = 38, inRange = false, rangeChecked = true }))
	Equal(1, frame.body.alpha, "Lesser Heal reaches forty yards")
	PlainValue(frame.body.alpha)
	R.At(42)
	Near(far, frame.body.alpha)
	Equal(0, #ns.GetProblems())
end)

Test("an answer the game seals all the same is not looked at, and the frame fades by it; one in numbers is read", function()
	-- Up to 0.3.20 a sealed answer counted as none, and the frame stayed in full. A sealed
	-- answer is a yes or a no all the same: the game chooses the alpha by it, unread, as it does
	-- for a party member's range.
	local ns = R.Login("MAGE", { R.FIREBALL, R.FROSTBOLT })
	local frame, far = PugUnitFrames_target, ns.db.farAlpha
	M.reachSealed = true
	Target(R.Enemy(60))
	M.Advance(1)
	Sealed(frame.body.alpha, "what comes of a sealed answer is sealed")
	Near(far, Value(frame.body.alpha), "beyond both spells: faded")
	Near(far, Value(frame.body.shadow.holder.alpha), "and the shadow")
	R.At(33)
	Equal(1, Value(frame.body.alpha), "Frostbolt is short of it, Fireball reaches: one yes is enough")
	R.At(20)
	Equal(1, Value(frame.body.alpha), "both reach")
	R.At(36)
	Near(far, Value(frame.body.alpha), "and out again")
	M.units.target.distance = 20
	M.Advance(0.25)
	Equal(1, Value(frame.body.alpha))
	M.units.target.distance = 60
	M.Advance(0.25)
	Near(far, Value(frame.body.alpha), "a sealed answer is the game's own choice at every look: nothing is held back, since nothing is known")
	-- A friend is asked about with the helping spells, sealed or not.
	M.knownSpells[R.INTELLECT] = true
	M.Fire("SPELLS_CHANGED")
	Target(R.Friend(40))
	M.Advance(0.25)
	Near(far, Value(frame.body.alpha), "a friend beyond Arcane Intellect")
	R.At(10)
	Equal(1, Value(frame.body.alpha))
	Equal(0, #ns.GetProblems(), "nothing sealed was read")
	Equal(0, #M.luaErrors)

	M.reachSealed, M.reachAsNumbers = false, true
	Target(R.Enemy(60))
	M.Advance(0.25)
	Near(far, frame.body.alpha, "0 is no")
	R.At(20)
	Equal(1, frame.body.alpha, "1 is yes")
	Equal(0, #ns.GetProblems())
	Equal(0, #M.luaErrors)
end)

Test("a spell the game answers for in the open counts beside one it seals", function()
	local ns = R.Login("MAGE", { R.FIREBALL, R.FROSTBOLT })
	local frame, far = PugUnitFrames_target, ns.db.farAlpha
	-- Only Frostbolt's answer is sealed.
	local real = C_Spell.IsSpellInRange
	C_Spell.IsSpellInRange = function(spell, unit)
		M.reachSealed = spell == R.FROSTBOLT
		local answer = real(spell, unit)
		M.reachSealed = false
		return answer
	end
	Target(R.Enemy(33))
	M.Advance(0.25)
	Equal(1, frame.body.alpha, "an open yes settles it")
	PlainValue(frame.body.alpha, "without the sealed one being used")
	R.At(36)
	Near(far, Value(frame.body.alpha), "an open no and a sealed no: faded")
	R.At(31)
	M.spells[R.FIREBALL].reach = 20 -- Fireball out, Frostbolt in: only the sealed answer says yes
	R.At(25)
	Equal(1, Value(frame.body.alpha), "the sealed yes brings it back")
	Sealed(frame.body.alpha)
	Equal(0, #ns.GetProblems())
	Equal(0, #M.luaErrors)
end)

Test("a look at the target's range that goes wrong is said, leaves the frame in full, and is tried again when the frame is drawn anew", function()
	-- Up to 0.3.23 the first error ended the looking for the rest of the session, and a frame
	-- that never fades again says nothing of why.
	local ns = R.Login("MAGE", { R.FIREBALL })
	local frame, far = PugUnitFrames_target, ns.db.farAlpha
	Target(R.Enemy(60))
	Near(far, frame.body.alpha)
	M.reachFails = true
	M.Advance(0.25)
	Equal(1, frame.body.alpha, "back in full")
	Equal(1, frame.body.shadow.holder.alpha)
	Equal(1, #ns.GetProblems(), "and reported")
	local errors = #M.luaErrors
	M.Advance(1)
	M.Advance(1)
	Equal(errors, #M.luaErrors, "the clock rests: the error is not raised five times a second")
	True(frame.reach:IsShown())
	-- The frame's own line says it. (The line of answers above it cannot be had: one more error.)
	R.Status()
	True(Printed("Fading of the target: in full: the look went wrong; looks by the clock: 1, last look 2.0 s ago; looks that went wrong: 1."))
	errors = #M.luaErrors
	-- A new target, and the frames laid out again: each time the look is tried, and said again.
	Target(R.Enemy(70, { name = "Wolf" }))
	Equal(errors + 1, #M.luaErrors, "tried again at a new target")
	Equal(1, frame.body.alpha)
	errors = #M.luaErrors
	ns.Refresh()
	True(#M.luaErrors > errors, "and when the frames are laid out again")
	Equal(1, #ns.GetProblems(), "the same error, counted")
	errors = #M.luaErrors
	M.Advance(1)
	Equal(errors, #M.luaErrors, "between those the clock rests")
	-- The game answers again: the next time the frame is drawn the looking goes on.
	M.reachFails = false
	Target(R.Enemy(60, { name = "Boar" }))
	Near(far, frame.body.alpha, "measured again")
	R.At(20)
	Equal(1, frame.body.alpha, "and by the clock again")
	R.Status()
	True(frame.reach.failures >= 3, "every look that went wrong is counted")
	True(Printed(("Fading of the target: in full, within reach; looks by the clock: 5, last look 0.0 s ago; looks that went wrong: %d."):format(frame.reach.failures)))
	-- The focus's frame has its own looking.
	M.reachFails = true
	M.Advance(0.25)
	M.reachFails = false
	Focus(R.Enemy(60, { name = "Focus" }))
	Near(far, PugUnitFrames_focus.body.alpha, "the focus's frame is not the worse for the target's")
	Equal(1, frame.body.alpha, "while the target's waits to be drawn anew")
	M.luaErrors = {} -- expected in this scenario
end)

Test("the focus fades as the target does, and a frame that shows the player for a test is in full", function()
	local ns = R.Login("MAGE", { R.FIREBALL, R.INTELLECT })
	local focus, far = PugUnitFrames_focus, ns.db.farAlpha
	Focus(R.Enemy(50))
	Near(far, focus.body.alpha, "a focus out of reach")
	R.At(30, "focus")
	Equal(1, focus.body.alpha)
	-- Only the target's switched on.
	ns.db.units.focus.range = false
	ns.Refresh()
	R.At(80, "focus")
	Equal(1, focus.body.alpha, "the focus's switched off: in full")
	ns.db.units.focus.range = true
	ns.Refresh()
	Near(far, focus.body.alpha)

	-- The test shows the player on every frame: within reach of every spell that helps.
	M.SetUnit("focus", nil)
	M.UpdateUnitWatch()
	ns.Units.SetTesting(true)
	M.UpdateUnitWatch()
	M.Advance(0.25)
	Equal(1, focus.body.alpha, "the player, on the focus's frame")
	Equal(1, PugUnitFrames_target.body.alpha)
	ns.Units.SetTesting(false)
	Equal(0, #ns.GetProblems())
	Equal(0, #M.blocked)
end)

Test("the party's frames fade by the game's own word as before, whatever the player's spells reach", function()
	local ns = R.Login("PRIEST", { R.SMITE, R.LESSER_HEAL })
	Party(2)
	local button = PartyButton(ns, 1)
	Equal(nil, button.reach, "no looking again and again for a group's frames")
	M.units.party1.distance = 10
	M.units.party1.inRange = false
	M.Fire("UNIT_IN_RANGE_UPDATE", "party1", M.Seal(false))
	Sealed(button.body.alpha)
	Near(ns.db.farAlpha, Value(button.body.alpha), "out of range by the game's word, although a heal would reach")
	local asks = M.reachAsks
	M.Advance(1)
	Equal(asks, M.reachAsks, "and no spell is asked about for it")
	Equal(0, #ns.GetProblems())
end)

Test("/pug status names the spells the range is measured by, and what the game says of each and the target", function()
	local ns = R.Login("MAGE", { R.FIREBALL, R.FROSTBOLT, R.INTELLECT })
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Range of target and focus: Fireball, Frostbolt, Arcane Intellect (no target)."))
	Target(R.Enemy(33))
	M.printed = {}
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Range of target and focus: Fireball yes, Frostbolt no, Arcane Intellect - (the target cannot be helped)."), "an enemy: the attacks answered for, the helping spell not asked about, and why")
	Target(R.Friend(10))
	M.printed = {}
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Range of target and focus: Fireball -, Frostbolt -, Arcane Intellect yes (the target cannot be attacked)."))
	M.reachSealed = true
	M.printed = {}
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Range of target and focus: Fireball -, Frostbolt -, Arcane Intellect sealed (the target cannot be attacked)."), "a sealed answer is said to be one")
	-- A spell the game gives no answer for, although it is one for this target: said apart from
	-- a spell that is not asked about.
	M.reachSealed = false
	M.spells[R.INTELLECT].reach = nil
	M.printed = {}
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Range of target and focus: Fireball -, Frostbolt -, Arcane Intellect no answer (the target cannot be attacked, the game has no answer about this target: it fades only out of sight)."))
	M.spells[R.INTELLECT].reach = 30

	-- Switched off on both frames, the line still says what would be asked.
	M.reachSealed = false
	ns.db.units.target.range, ns.db.units.focus.range = false, false
	ns.Refresh()
	M.printed = {}
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Range of target and focus: Fireball -, Frostbolt -, Arcane Intellect yes (the target cannot be attacked, switched off)."))
	Equal(0, #ns.GetProblems())
end)

Test("/pug status says so when the player knows no spell to measure the range by, or the game will not answer", function()
	local ns = R.Login("MAGE", {})
	SlashCmdList.PUGUNITFRAMES("status")
	True(Printed("Range of target and focus: no spell of this class to measure by."))
	M.knownSpells[R.FIREBALL] = true
	M.Fire("SPELLS_CHANGED")
	Target(R.Enemy(20))
	M.reachFails = true
	M.printed = {}
	SlashCmdList.PUGUNITFRAMES("status")
	False(Printed("Range of target and focus"), "a failure in the asking: no line")
	True(Printed("Errors recorded this session:"), "the error is on the list")
	True(Printed("Dragon around the portrait"), "and the lines around it are printed")
	M.luaErrors = {} -- expected in this scenario
end)

Test("the list of spells the range is measured by is whole: every class, numbers, an attack for each", function()
	Player("MAGE")
	local ns = Login()
	local reach = ns.Elements.Range.reach
	local classes = 0
	for class, lists in pairs(reach) do
		classes = classes + 1
		True(#lists.attack > 0, class .. " has an attack")
		True(type(lists.help) == "table", class .. " has a list of helping spells, if an empty one")
		for _, kind in ipairs({ "attack", "help" }) do
			local seen = {}
			for index, ranks in ipairs(lists[kind]) do
				True(#ranks > 0, class .. " " .. kind .. " " .. index .. " has spells")
				for _, spell in ipairs(ranks) do
					True(type(spell) == "number" and spell > 0 and spell == math.floor(spell), class .. ": " .. tostring(spell))
					False(seen[spell], class .. " lists " .. tostring(spell) .. " twice among its " .. kind .. " spells")
					seen[spell] = true
				end
			end
		end
	end
	Equal(9, classes, "the nine classes of this client")
	for _, class in ipairs({ "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }) do
		True(reach[class], class)
	end
	-- The healers have spells that help.
	for _, class in ipairs({ "PALADIN", "PRIEST", "SHAMAN", "DRUID" }) do
		True(#reach[class].help > 0, class .. " heals")
	end
end)

Test("a list of spells that came out empty is worked out again a few seconds later, without a word from the game", function()
	-- At a login the game may be asked which spells the player knows before it has any.
	local ns = R.Login("MAGE", {})
	local frame, far = PugUnitFrames_target, ns.db.farAlpha
	Target(R.Enemy(80))
	M.Advance(0.25)
	Equal(1, Value(frame.body.alpha), "no spell known: in full")
	local asks = M.spellAsks
	M.Advance(0.25)
	Equal(asks, M.spellAsks, "the list is believed for a while, not worked out at every look")
	M.knownSpells[R.FIREBALL] = true -- and no event says so
	M.Advance(0.25)
	Equal(1, Value(frame.body.alpha))
	M.Advance(5)
	Near(far, frame.body.alpha, "a few seconds later the spell is found, and measured by")
	-- A list with a spell in it stands until the game says the spells have changed.
	asks = M.spellAsks
	M.Advance(6)
	M.Advance(0.25)
	Equal(asks, M.spellAsks, "nothing is worked out again by the clock")
	M.Fire("SPELLS_CHANGED")
	M.Advance(0.25)
	True(M.spellAsks > asks, "but at the game's word it is")
	Near(far, frame.body.alpha)
	Equal(0, #ns.GetProblems())
end)

---------------------------------------------------------------------------
-- The range since 0.3.24: every way of asking, the highest rank, the frame's own record
---------------------------------------------------------------------------
-- The same hunter on 0.3.21 to 0.3.23: "It always fades out at 99y." A hundred yards is where
-- the game stops drawing a unit, so the frame had stayed in full for as long as the unit was in
-- sight, which is what comes of a game that has no answer about the spells it is asked about.
-- What this section sets up is in R, above.
function R.Status()
	M.printed = {}
	SlashCmdList.PUGUNITFRAMES("status")
end

Test("a rank the game has no answer about gives way to the next one, look by look, and the one that answers is kept", function()
	local ns = R.Login("MAGE", { R.FIREBALL, R.FIREBALL_2 })
	local frame, far = PugUnitFrames_target, ns.db.farAlpha
	M.reachMute[R.FIREBALL_2] = true
	Target(R.Enemy(60))
	Equal(1, Value(frame.body.alpha), "no answer about the second rank: nothing can tell yet")
	True(M.reachAsked[R.FIREBALL_2] > 0, "the higher rank was asked about first")
	Equal(nil, M.reachAsked[R.FIREBALL], "and the lower one not in the same look")
	M.Advance(0.25)
	Near(far, frame.body.alpha, "the next look asks about the first rank, which answers: beyond it")
	local second = M.reachAsked[R.FIREBALL_2]
	M.Advance(0.25)
	M.Advance(0.25)
	Equal(second, M.reachAsked[R.FIREBALL_2], "the rank that answers is kept: the other is not asked about again")
	R.At(20)
	Equal(1, frame.body.alpha, "and it measures like any other")
	-- The other way round: the rank that answered falls silent, and the other one speaks.
	M.reachMute[R.FIREBALL_2], M.reachMute[R.FIREBALL] = nil, true
	M.units.target.distance = 60
	R.Status()
	True(Printed("Range of target and focus: Fireball no answer (the game has no answer about this target: it fades only out of sight)."),
		"/pug status asks about the rank that is being asked about")
	M.Advance(0.25)
	Equal(1, Value(frame.body.alpha), "for one look nothing can tell: the command did not move on to the other rank")
	M.Advance(0.25)
	Near(far, frame.body.alpha, "then the second rank is asked about again")
	R.Status()
	True(Printed("Range of target and focus: Fireball no."))
	second = M.reachAsked[R.FIREBALL]
	M.Advance(0.25)
	Equal(second, M.reachAsked[R.FIREBALL], "the silent rank is not gone back to")
	-- A spell with one rank and no answer has nowhere to turn.
	M.reachMute[R.FIREBALL_2] = true
	M.knownSpells[R.FIREBALL] = nil
	M.Fire("SPELLS_CHANGED")
	R.At(60)
	Equal(1, Value(frame.body.alpha), "no rank answers: in full")
	Equal(0, #ns.GetProblems())
	Equal(0, #M.luaErrors)
end)

Test("the helping spells turn to another rank as the attacks do", function()
	local ns = R.Login("PRIEST", { R.SMITE, R.LESSER_HEAL })
	local LESSER_HEAL_2 = 2052
	M.spells[LESSER_HEAL_2] = { name = "Lesser Heal", reach = 40, helpful = true }
	M.knownSpells[LESSER_HEAL_2] = true
	M.Fire("SPELLS_CHANGED")
	local frame, far = PugUnitFrames_target, ns.db.farAlpha
	M.reachMute[LESSER_HEAL_2] = true
	Target(R.Friend(60))
	Equal(1, Value(frame.body.alpha), "no answer about the second rank of Lesser Heal: nothing can tell yet")
	M.Advance(0.25)
	Near(far, frame.body.alpha, "the first rank answers: a friend beyond forty yards")
	R.At(30)
	Equal(1, frame.body.alpha)
	Equal(0, #ns.GetProblems())
	Equal(0, #M.luaErrors)
end)

Test("a game that answers only where no unit is named still fades the target, and a focus is never asked about that way", function()
	local ns = R.Login("MAGE", { R.FIREBALL })
	local frame, far = PugUnitFrames_target, ns.db.farAlpha
	M.reachOnlyBy = "target"
	Target(R.Enemy(60))
	Near(far, frame.body.alpha, "sixty yards: faded, by the answer that came with no unit named")
	PlainValue(frame.body.alpha)
	R.At(20)
	Equal(1, frame.body.alpha, "and within reach")
	True(M.reachWayAsks.target > 0, "asked the way Blizzard's own bar asks")
	Equal(0, M.reachWayAsks.book, "an answer ends the asking: the spell book was not asked")
	R.Status()
	True(Printed("Range of target and focus: Fireball yes [asked without a unit]."), "the line says which way answered")
	-- With no unit named the game speaks of the target: nothing is learned that way of a focus.
	Target(nil)
	Focus(R.Enemy(60))
	local asked = M.reachWayAsks.target
	M.Advance(1)
	M.Advance(1)
	Equal(asked, M.reachWayAsks.target, "the focus is not asked about with no unit named")
	Equal(1, Value(PugUnitFrames_focus.body.alpha), "so nothing can tell, and it stays in full")
	Equal(0, #ns.GetProblems())
	Equal(0, #M.luaErrors)
end)

Test("a game that answers only for a place in the spell book fades the target and the focus by it, a rank the book hides included", function()
	local ns = R.Login("MAGE", { R.FIREBALL, R.FIREBALL_2 })
	local frame, focus, far = PugUnitFrames_target, PugUnitFrames_focus, ns.db.farAlpha
	M.reachOnlyBy = "book"
	Target(R.Enemy(60))
	Near(far, frame.body.alpha, "sixty yards: faded, by what the spell book says")
	R.At(20)
	Equal(1, frame.body.alpha)
	Focus(R.Enemy(60, { name = "Boar" }))
	Near(far, focus.body.alpha, "the book is asked about any unit")
	R.Status()
	True(Printed("Range of target and focus: Fireball yes [asked of the spell book]."))
	Equal(0, M.reachWayAsks.bar, "an answer ends the asking: no button was asked")
	-- The book does not show a lower rank. It is found there all the same.
	M.reachMute[R.FIREBALL_2] = true
	M.Advance(0.25) -- the second rank has no answer now: the next look asks about the first
	R.At(60)
	Near(far, frame.body.alpha, "the first rank, hidden in the book, answers")
	R.At(20)
	Equal(1, frame.body.alpha)
	Equal(0, #ns.GetProblems())
	Equal(0, #M.luaErrors)
end)

Test("a game that answers only for a button on the action bars: a spell that has one measures, and a moved button is found again", function()
	local ns = R.Login("MAGE", { R.FIREBALL, R.FROSTBOLT })
	local frame, far = PugUnitFrames_target, ns.db.farAlpha
	M.reachOnlyBy = "bar"
	M.bars[5] = R.FIREBALL
	Target(R.Enemy(60))
	Near(far, frame.body.alpha, "sixty yards: faded, by what Fireball's button says")
	R.At(33)
	Equal(1, frame.body.alpha, "Fireball reaches; Frostbolt, on no button, has no answer")
	R.Status()
	True(Printed("Range of target and focus: Fireball yes [asked of an action button], Frostbolt no answer."))
	-- The bars are not searched at every look.
	local looks = M.barLooks
	M.Advance(0.25)
	M.Advance(0.25)
	Equal(looks, M.barLooks, "a button's place is believed for a while")
	-- The player moves the button: it is found again a few seconds later.
	M.bars[5], M.bars[12] = nil, R.FIREBALL
	R.At(60)
	Equal(1, Value(frame.body.alpha), "the old place has no answer: for a moment nothing can tell")
	M.Advance(5)
	Near(far, frame.body.alpha, "found on its new button")
	True(M.barLooks > looks, "the bars were searched again")
	Equal(0, #ns.GetProblems())
	Equal(0, #M.luaErrors)
end)

Test("a way of asking that raises an error is said once and left alone, and the other ways go on", function()
	local ns = R.Login("MAGE", { R.FIREBALL })
	local frame, far = PugUnitFrames_target, ns.db.farAlpha
	M.reachOnlyBy = "bar"
	M.bars[1] = R.FIREBALL
	M.bookRangeFails = true
	Target(R.Enemy(60))
	Near(far, frame.body.alpha, "the button still answers: faded")
	Equal(1, #ns.GetProblems(), "the spell book's error is on record")
	local asks, errors = M.reachWayAsks.book, #M.luaErrors
	Equal(1, asks)
	R.At(20)
	Equal(1, frame.body.alpha)
	Equal(asks, M.reachWayAsks.book, "the spell book is not asked again")
	Equal(errors, #M.luaErrors, "and the error is not raised again")
	R.Status()
	True(Printed("Range of target and focus: Fireball yes [asked of an action button] (not asked any more after an error: asked of the spell book)."))
	M.luaErrors = {} -- expected in this scenario
end)

Test("a spell book that cannot be searched and a button that cannot be asked are each said once, and what is left still measures", function()
	local ns = R.Login("MAGE", { R.FIREBALL, R.FROSTBOLT })
	local frame, far = PugUnitFrames_target, ns.db.farAlpha
	M.reachOnlyBy = "bar"
	M.bars[1] = R.FIREBALL
	M.bookFails = true
	Target(R.Enemy(60))
	Near(far, frame.body.alpha, "the button answers")
	Equal(1, #ns.GetProblems(), "the search that failed is on record")
	Equal(1, M.bookSearches, "the book was searched once: not again for Frostbolt, in the same look")
	local errors = #M.luaErrors
	R.At(20)
	Equal(1, frame.body.alpha)
	Equal(errors, #M.luaErrors, "nor at any later look")
	Equal(1, M.bookSearches)
	-- Now the button cannot be asked.
	M.barFails = true
	M.units.target.distance = 60
	M.Advance(0.25)
	Equal(2, #ns.GetProblems())
	Equal(1, Value(frame.body.alpha), "nothing answers any more: in full")
	errors = #M.luaErrors
	M.Advance(1)
	M.Advance(1)
	Equal(errors, #M.luaErrors, "said once")
	R.Status()
	True(Printed("(the game has no answer about this target: it fades only out of sight, not asked any more after an error: asked of an action button)."))
	M.luaErrors = {} -- expected in this scenario
end)

Test("a spell's place in the book is looked up again when the player's spells change, and bars that cannot be searched are said once", function()
	local ns = R.Login("MAGE", { R.FIREBALL })
	local frame, far = PugUnitFrames_target, ns.db.farAlpha
	M.reachOnlyBy = "book"
	Target(R.Enemy(33))
	Equal(1, frame.body.alpha, "Fireball reaches, by its place in the book")
	local searches = M.bookSearches
	R.At(33)
	Equal(searches, M.bookSearches, "a place in the book is kept: not searched for at every look")
	-- Frostbolt is learned, and stands before Fireball in the book: Fireball's place has moved.
	M.knownSpells[R.FROSTBOLT] = true
	M.Fire("SPELLS_CHANGED")
	R.At(33)
	Equal(1, frame.body.alpha, "Fireball still reaches: it is asked about where it stands now")
	R.At(36)
	Near(far, frame.body.alpha)
	Equal(0, #ns.GetProblems())
	-- Nothing answers but a button, and the bars cannot be searched.
	M.reachOnlyBy = "bar"
	M.bars[3] = R.FIREBALL
	M.barSearchFails = true
	M.Fire("SPELLS_CHANGED")
	R.At(20)
	Equal(1, Value(frame.body.alpha), "no button can be found: nothing can tell")
	Equal(1, #ns.GetProblems(), "the search that failed is on record")
	local errors, looks = #M.luaErrors, M.barLooks
	M.Advance(6)
	M.Advance(6)
	Equal(errors, #M.luaErrors, "said once")
	Equal(looks, M.barLooks, "and the bars are not searched again")
	M.luaErrors = {} -- expected in this scenario
end)

Test("/pug status says so when the game has no answer about a target it is asked about", function()
	-- What the hunter's game is taken to have done: a living enemy in sight, and no answer.
	local ns = R.Login("HUNTER", { R.AUTO_SHOT, R.ARCANE_SHOT, R.RAPTOR_STRIKE })
	M.reachOnlyBy = "bar" -- and nothing on a button: no answer, whichever way it is asked
	Target(R.Enemy(50))
	M.Advance(1)
	Equal(1, Value(PugUnitFrames_target.body.alpha), "nothing can tell: in full")
	R.Status()
	True(Printed("Range of target and focus: Auto Shot no answer, Arcane Shot no answer, Raptor Strike no answer (the game has no answer about this target: it fades only out of sight)."))
	True(Printed("Fading of the target: no spell can tell: in full, or for a member of the group as the game judges it; looks by the clock: 1, last look 0.0 s ago."))
	-- Out of sight it fades, as before.
	M.units.target.visible = false
	M.Advance(0.25)
	Near(ns.db.farAlpha, PugUnitFrames_target.body.alpha)
	Equal(0, #ns.GetProblems())
end)

Test("/pug status says what the fading itself last found, and what the looks of the last fight came to", function()
	local ns = R.Login("MAGE", { R.FIREBALL })
	R.Status()
	True(Printed("Fading of the target: not on screen; not looked at yet."), "no target yet")
	True(Printed("Fading of the focus: not on screen; not looked at yet."), "and no focus")
	Target(R.Enemy(20))
	R.Status()
	True(Printed("Fading of the target: in full, within reach; looks by the clock: 0, last look 0.0 s ago."), "drawn as the target was picked")
	R.At(20)
	R.Status()
	True(Printed("Fading of the target: in full, within reach; looks by the clock: 4, last look 0.0 s ago."))
	M.units.target.distance = 60
	M.Advance(0.25)
	R.Status()
	True(Printed("Fading of the target: in full, only just out of reach; looks by the clock: 5, last look 0.0 s ago."))
	R.At(60)
	M.now = M.now + 0.1
	R.Status()
	True(Printed("Fading of the target: faded to 45%, out of reach; looks by the clock: 9, last look 0.1 s ago."))
	False(Printed("in the last fight"), "no fight yet")

	-- A fight: its looks are counted by what they found.
	M.SetCombat(true)
	R.At(20)
	R.At(60)
	M.SetCombat(false)
	R.At(60)
	R.Status()
	True(Printed("; in the last fight: within reach 4, out of reach 4, nothing could tell 0, chosen by the game 0."),
		"kept after the fight, and the looks since are not added to it")
	M.SetCombat(true)
	M.Advance(0.25)
	R.Status()
	True(Printed("; in the last fight: within reach 0, out of reach 1, nothing could tell 0, chosen by the game 0."), "the next fight is counted afresh")
	M.reachSealed = true
	M.Advance(0.25)
	R.Status()
	True(Printed("Fading of the target: as the game chooses, by answers it seals; looks by the clock:"))
	True(Printed("out of reach 1, nothing could tell 0, chosen by the game 1."))
	M.reachSealed = false
	M.SetCombat(false)

	-- Someone no spell of the player's can tell about.
	Target(R.Friend(30))
	R.Status()
	True(Printed("Fading of the target: no spell can tell: in full, or for a member of the group as the game judges it; looks by the clock:"))
	-- No target any more: the frame is not up, whatever its last look found.
	Target(nil)
	R.Status()
	True(Printed("Fading of the target: not on screen; looks by the clock:"))
	Target(R.Friend(30))
	-- The focus has a line of its own while its fading is on, and a frame with it off has none.
	Focus(R.Enemy(60, { name = "Boar" }))
	ns.db.units.target.range = false
	ns.Refresh()
	R.Status()
	False(Printed("Fading of the target"), "switched off: no line")
	True(Printed("Fading of the focus: faded to 45%, out of reach; looks by the clock: 0, last look 0.0 s ago."))
	ns.db.farAlpha = 0.6
	R.Status()
	True(Printed("Fading of the focus: faded to 60%, out of reach;"), "as far as the setting says")
	Equal(0, #ns.GetProblems())
	Equal(0, #M.luaErrors)
end)

---------------------------------------------------------------------------
-- The target's raid mark from the start, and its line in /pug status
---------------------------------------------------------------------------
-- A player asked why the raid leader's mark was not on the target frame: it was a switch, and
-- from 0.3.4 to 0.3.21 it started switched off there. What this section sets up.
local K = {
	OGRE = { name = "Ogre", level = 60, health = 900, healthMax = 1000, reaction = 2, canAttack = true },
	-- The frames of a fresh install that have their marks on, as the line lists them.
	FRESH = "; marks on: player, target, targettarget, focus, focustarget, party.",
	WITHOUT_TARGET = "; marks on: player, targettarget, focus, focustarget, party.",
}

function K.Marked(mark)
	local fields = CopyTable(K.OGRE)
	fields.raidMark = mark
	return fields
end

-- /pug status, and only what it prints this time.
function K.Status()
	M.printed = {}
	SlashCmdList.PUGUNITFRAMES("status")
end

Test("a new player's target frame shows the raid leader's mark, and still no in-combat mark", function()
	PugUnitFramesDB = {}
	local ns = Login("WARRIOR")
	Target(K.Marked(8))
	local marks = PugUnitFrames_target.marks
	True(marks.raid:IsVisible(), "the skull, on a frame nobody set up")
	Sealed(marks.raid.cell, "which mark it is stays the game's sealed word")
	Equal(8, Value(marks.raid.cell))
	Equal("RIGHT", marks.raid.anchors[1][1], "at the end of the name's line")
	M.units.target.combat = true
	M.Fire("UNIT_FLAGS", "target")
	False(marks.state:IsShown(), "the in-combat mark has a switch of its own, and that starts off here")
	Target(K.OGRE)
	False(marks.raid:IsShown(), "nothing for a target nobody marked")
	M.units.target.raidMark = 1
	M.Fire("RAID_TARGET_UPDATE")
	True(marks.raid:IsVisible(), "a mark given while it is the target")
	Equal(1, Value(marks.raid.cell))
	M.SetCombat(true)
	Target(K.Marked(3))
	True(marks.raid:IsVisible(), "in a fight too")
	Equal(3, Value(marks.raid.cell))
	Target(K.OGRE)
	False(marks.raid:IsShown())
	M.SetCombat(false)
	Equal(0, #ns.GetProblems())
end)

Test("settings saved before the target started with its raid mark keep it without, until its switch is ticked or the frame is reset", function()
	PugUnitFramesDB = { schema = 3, profiles = { Default = { units = { target = { marks = false, combat = false } } } } }
	local ns = Login("WARRIOR")
	False(ns.db.units.target.marks, "what was saved stays as it was")
	Target(K.Marked(8))
	local frame = PugUnitFrames_target
	False(frame.made.Marks and frame.marks.raid:IsVisible() or false, "so no mark arrives with the update")

	-- The player's steps: Options > Frames > Target > Marks, and the box.
	Settings.OpenToCategory(ns.Options.framesCategory:GetID())
	local page = ns.Options.pages.frames
	page.tabs.target:Click()
	page.sections.marks:Click()
	local box = page.controls.marks
	True(box:IsShown(), "the switch is on the target's Marks page")
	Equal("Marks (raid icon, ready check)", box.Text:GetText())
	False(box:GetChecked(), "unticked, as it was saved")
	box:SetChecked(true)
	box:Click()
	True(ns.db.units.target.marks)
	False(ns.db.units.target.combat, "the in-combat mark is left as it was")
	True(frame.marks.raid:IsVisible(), "the skull is there at once")
	Equal(8, Value(frame.marks.raid.cell))
	box:SetChecked(false)
	box:Click()
	False(frame.marks.raid:IsVisible(), "and gone again with the tick")

	SlashCmdList.PUGUNITFRAMES("reset target")
	True(ns.db.units.target.marks, "a frame put back to how it starts has its raid mark")
	False(ns.db.units.target.combat)
	True(frame.marks.raid:IsVisible())
	Equal(8, Value(frame.marks.raid.cell))
	Equal(0, #ns.GetProblems())
end)

Test("/pug status says what the game answers for the target's raid mark, and whether it is on the frame", function()
	PugUnitFramesDB = {}
	local ns = Login("WARRIOR")
	K.Status()
	True(Printed("Raid mark: no target" .. K.FRESH))
	Target(K.OGRE)
	K.Status()
	True(Printed("Raid mark: the target has none" .. K.FRESH), "nobody marked it")
	Target(K.Marked(8))
	K.Status()
	True(Printed("Raid mark: the target has one (sealed), drawn" .. K.FRESH), "which one is the game's to know")
	True(Printed("No errors recorded."))
	M.SetCombat(true)
	K.Status()
	True(Printed("Raid mark: the target has one (sealed), drawn" .. K.FRESH), "in a fight too")
	M.SetCombat(false)
	-- The line is asked for by a player who sees no mark: the status itself draws nothing.
	Target(K.OGRE)
	K.Status()
	False(PugUnitFrames_target.marks.raid:IsShown())
	Equal(0, #ns.GetProblems())
end)

Test("/pug status says why a mark is not on the target frame: its marks switched off, or the whole frame", function()
	PugUnitFramesDB = { schema = 3, profiles = { Default = { units = { target = { marks = false } } } } }
	local ns = Login("WARRIOR")
	local units = ns.db.units
	Target(K.Marked(3))
	K.Status()
	True(Printed("Raid mark: the target has one (sealed), not drawn (the target frame has its marks switched off)" .. K.WITHOUT_TARGET),
		"settings from before 0.3.22: the line names the switch")
	units.target.marks = true
	ns.Refresh()
	K.Status()
	True(Printed("Raid mark: the target has one (sealed), drawn" .. K.FRESH))

	units.target.enabled = false
	ns.Refresh()
	K.Status()
	True(Printed("Raid mark: the target has one (sealed), not drawn (frame switched off)" .. K.WITHOUT_TARGET),
		"a frame that is switched off is not listed with those that have marks, whatever its switch says")
	units.target.marks = false
	ns.Refresh()
	K.Status()
	True(Printed("Raid mark: the target has one (sealed), not drawn (frame switched off)" .. K.WITHOUT_TARGET),
		"switched off altogether: that is the reason given, not its marks")
	units.target.enabled, units.target.marks = true, true
	ns.Refresh()

	-- A mark the game names and the frame does not show, for no reason this file knows: said
	-- as it is, with nothing after it. That would be a fault in here.
	PugUnitFrames_target.marks.raid:Hide()
	K.Status()
	True(Printed("Raid mark: the target has one (sealed), not drawn" .. K.FRESH))

	for _, kind in ipairs(ns.Defaults.KINDS) do
		units[kind].marks = false
	end
	ns.Refresh()
	K.Status()
	True(Printed("Raid mark: the target has one (sealed), not drawn (the target frame has its marks switched off); marks on: -."))
	Target(nil)
	K.Status()
	True(Printed("Raid mark: no target; marks on: -."))
	Equal(0, #ns.GetProblems())
end)

Test("/pug status after a login in a fight says the frames are not built yet, not that a mark is missing", function()
	PugUnitFramesDB = {}
	Player("WARRIOR")
	M.combat = true
	local ns = Login()
	False(ns.IsBuilt())
	M.SetUnit("target", K.Marked(8))
	K.Status()
	True(Printed("Raid mark: the target has one (sealed), not drawn (not built yet (waiting for the fight to end))" .. K.FRESH))
	M.SetCombat(false)
	M.UpdateUnitWatch()
	True(ns.IsBuilt())
	K.Status()
	True(Printed("Raid mark: the target has one (sealed), drawn" .. K.FRESH))
	Equal(0, #ns.GetProblems())
end)

Test("/pug status gives a raid mark's number where the game says it openly", function()
	M.plainRaidMarks = true
	PugUnitFramesDB = {}
	local ns = Login("WARRIOR")
	Target(K.Marked(8))
	local mark = PugUnitFrames_target.marks.raid
	True(mark:IsVisible(), "drawn from a plain number as from a sealed one")
	Equal(8, mark.cell)
	K.Status()
	True(Printed("Raid mark: the target has one (8), drawn" .. K.FRESH))
	Target(K.OGRE)
	K.Status()
	True(Printed("Raid mark: the target has none" .. K.FRESH))
	Equal(0, #ns.GetProblems())
end)

Test("a raid mark the game cannot be asked about is an error on record, and the rest of /pug status is still printed", function()
	PugUnitFramesDB = {}
	local ns = Login("WARRIOR")
	Target(K.OGRE)
	M.raidMarkFails = true
	K.Status()
	False(Printed("Raid mark:"), "no line is made up")
	True(Printed("Range of target and focus:"), "the lines before it")
	True(Printed("Errors recorded this session:"), "and after it")
	True(Printed("the raid mark cannot be had"), "with what went wrong")
	Equal(1, #ns.GetProblems())
	Equal(1, #M.luaErrors, "and the game was told")
	wipe(M.luaErrors) -- this scenario's own doing, not a failure of it
end)

Test("the raid mark's line of /pug status is in the game's language", function()
	M.locale = "deDE"
	PugUnitFramesDB = {}
	local ns = Login("WARRIOR")
	Target(K.Marked(8))
	K.Status()
	True(Printed("Schlachtzugssymbol: das Ziel hat eines (versiegelt), gezeichnet; Markierungen an: player, target, targettarget, focus, focustarget, party."))
	ns.db.units.target.marks = false
	ns.Refresh()
	K.Status()
	True(Printed("Schlachtzugssymbol: das Ziel hat eines (versiegelt), nicht gezeichnet (am Zielfenster sind die Markierungen ausgeschaltet); Markierungen an: player, targettarget, focus, focustarget, party."))
	Target(K.OGRE)
	K.Status()
	True(Printed("Schlachtzugssymbol: das Ziel hat keines; Markierungen an: player, targettarget, focus, focustarget, party."))
	Target(nil)
	K.Status()
	True(Printed("Schlachtzugssymbol: kein Ziel; Markierungen an: player, targettarget, focus, focustarget, party."))
	Equal(0, #ns.GetProblems())
end)

---------------------------------------------------------------------------
-- The time left on an icon in figures, and a right click on a buff of one's own
---------------------------------------------------------------------------
-- What this section sets up. (One table: the file has room for few names of its own.)
local I = {}

-- Logs in with the settings the scenarios are written against, and these on top: [kind] = { ... }.
function I.Login(units, class)
	local profile = CopyTable(BENCH)
	for kind, values in pairs(units or {}) do
		profile.units[kind] = profile.units[kind] or {}
		for key, value in pairs(values) do
			profile.units[kind][key] = value
		end
	end
	PugUnitFramesDB = { schema = 3, profiles = { Default = profile } }
	return Login(class)
end

-- Gives a unit these auras, as the game announces them.
function I.Auras(token, auras)
	M.units[token].auras = auras
	M.Fire("UNIT_AURA", token)
	M.Advance(0)
end

-- /pug status, and only what it prints this time.
function I.Status()
	M.printed = {}
	SlashCmdList.PUGUNITFRAMES("status")
end

-- The middle of a frame, to click there later.
function I.Middle(frame)
	local left, bottom, width, height = M.Rect(frame)
	return left + width / 2, bottom + height / 2
end

Test("the game writes each icon's time left in figures along its foot, and the count of stacks moves to the top right corner", function()
	local ns = Login()
	Target(WithAuras(HOGGER, {
		{ id = 11, icon = 111, helpful = false, kind = 1, stacks = 0, length = 12 },
		{ id = 12, icon = 112, helpful = false, kind = 4, stacks = 3, length = 1800 },
		{ id = 13, icon = 113, helpful = false, kind = 0, length = 0 },
		{ id = 21, icon = 121, helpful = true, stacks = 5, length = 7200 },
	}))
	local icons = ShownIcons(PugUnitFrames_target)
	Equal(4, #icons)
	Equal("12s", icons[1].time.text, "seconds, with no gap before the letter")
	Equal("30m", icons[2].time.text, "minutes for half an hour")
	Equal("", icons[3].time.text, "nothing for an aura that does not run out")
	Equal("2h", icons[4].time.text, "hours")
	for index = 1, 4 do
		True(icons[index].time:IsShown(), "icon " .. index)
	end

	-- Where the two sets of figures stand, and how they are lettered.
	Equal("BOTTOM", icons[2].time.anchors[1][1], "the time along the foot of the icon")
	Equal(icons[2].button, icons[2].time.anchors[1][2])
	Equal("TOPRIGHT", icons[2].count.anchors[1][1], "the stacks in the top right corner, out of its way")
	Equal("3", icons[2].count.text)
	Equal("OUTLINE", icons[2].time.font[3], "outlined, to be read on any icon")
	True(icons[2].time.font[2] < icons[2].count.font[2], "a little smaller than the count")
	True(icons[2].cooldown.hideNumbers, "the sweep writes no figures of its own under them")
	True(icons[1].button.parts.time.own, "in this addon's short words")

	-- The game keeps them written.
	M.Advance(5)
	Equal("7s", icons[1].time.text)
	M.Advance(1700)
	Equal("2m", icons[2].time.text, "95 seconds left: over a minute and a half is minutes")
	M.Advance(10)
	Equal("85s", icons[2].time.text, "under it, seconds")

	-- In a fight what the game writes is sealed, and the addon touches nothing.
	M.SetCombat(true)
	M.Advance(1)
	Sealed(icons[2].time.text, "the time left of a fight's auras")
	Equal("84s", Value(icons[2].time.text))
	Equal(0, #M.blocked)
	M.SetCombat(false)

	I.Status()
	True(Printed("Icons: the time left is written by the game, in short words."), "said in /pug status")
	Equal(0, #ns.GetProblems())
end)

Test("a frame may go without the figures, an icon too small to read them on has none, and each frame has its own switch", function()
	local ns = Login()
	Target(WithAuras(HOGGER, AURAS))
	local cfg = ns.db.units.target
	local icons = ShownIcons(PugUnitFrames_target)
	True(icons[2].time:IsShown())
	Equal("TOPRIGHT", icons[2].count.anchors[1][1])

	cfg.auraTime = false
	ns.Refresh()
	False(icons[2].time:IsShown(), "switched off for this frame")
	Equal("BOTTOMRIGHT", icons[2].count.anchors[1][1], "and the count is back in the corner it always had")

	cfg.auraTime, cfg.auraSize = true, 15
	ns.Refresh()
	False(icons[2].time:IsShown(), "an icon of fifteen is too small for figures")
	Equal("BOTTOMRIGHT", icons[2].count.anchors[1][1])
	cfg.auraSize = 16
	ns.Refresh()
	True(icons[2].time:IsShown(), "sixteen will do")
	Equal(1, icons[2].button.parts.timeSet, "the game is handed the text once, however often it is shown and put away")

	-- The switch: on every frame's Icons page, and no longer one for all of them.
	Equal(nil, ns.db.auraTimers, "the one switch for every frame is gone")
	Settings.OpenToCategory(ns.Options.framesCategory:GetID())
	local page = ns.Options.pages.frames
	for _, kind in ipairs(ns.Defaults.KINDS) do
		page.tabs[kind]:Click()
		page.sections.icons:Click()
		local box = page.controls.auraTime
		True(box:IsShown(), kind .. " has the switch")
		Equal("Time left as a number on icons", box.Text:GetText())
		True(box:GetChecked(), kind .. " starts with it on")
	end
	page.tabs.target:Click()
	page.sections.icons:Click()
	page.controls.auraTime:SetChecked(false)
	page.controls.auraTime:Click()
	False(cfg.auraTime)
	False(icons[2].time:IsShown(), "unticked: gone at once")
	Equal(0, #ns.GetProblems())
end)

Test("settings from before each frame had its own switch for the figures have them on every frame", function()
	PugUnitFramesDB = { schema = 3, profiles = { Default = { auraTimers = false, units = { target = { buffs = 6 } } } } }
	local ns = Login()
	Equal(nil, ns.db.auraTimers, "the old switch is not kept")
	for _, kind in ipairs(ns.Defaults.KINDS) do
		True(ns.db.units[kind].auraTime, kind .. ": the time left in figures")
		True(ns.db.units[kind].cure, kind .. ": and the right click on a debuff")
	end
	Equal(0, #ns.GetProblems())
end)

Test("where the game's formatter lacks what the addon sets up, the time is in the game's own words", function()
	M.noTimeWords = true
	local ns = Login()
	Target(WithAuras(HOGGER, AURAS))
	local icons = ShownIcons(PugUnitFrames_target)
	Equal("12 s", icons[1].time.text, "as the game writes it, with its gap")
	True(icons[1].time:IsShown())
	False(icons[1].button.parts.time.own)
	I.Status()
	True(Printed("Icons: the time left is written by the game, in its own words; the game said: "), "and /pug status says why")
	True(Printed("SetRounding"), "with the game's word on it")
	Equal(0, #ns.GetProblems(), "a nicety that could not be had is not an error")
end)

Test("where the game's icons do not take the addon's formatter, the time is in the game's own words", function()
	M.timeTextRefusesWords = true
	local ns = Login()
	Target(WithAuras(HOGGER, AURAS))
	local icons = ShownIcons(PugUnitFrames_target)
	Equal("12 s", icons[1].time.text)
	Equal("TOPRIGHT", icons[2].count.anchors[1][1], "and the count makes room for it all the same")
	I.Status()
	True(Printed("Icons: the time left is written by the game, in its own words; the game said: "))
	True(Printed("textFormatter is not a NumericFormatter"))
	Equal(0, #ns.GetProblems())
end)

Test("where the game refuses a text for the time altogether, the icons stand as they did without it", function()
	M.timeTextRefused = true
	local ns = Login()
	Target(WithAuras(HOGGER, AURAS))
	local icons = ShownIcons(PugUnitFrames_target)
	Equal(5, #icons, "every icon is there")
	Equal(111, icons[1].icon.texture)
	Equal("3", icons[2].count.text)
	Equal("BOTTOMRIGHT", icons[2].count.anchors[1][1], "the count where it always was")
	False(icons[1].time:IsShown())
	Equal(nil, icons[1].button.parts.time)
	True(icons[1].cooldown.hideNumbers, "and the sweep, as it was")
	I.Status()
	True(Printed("Icons: the time left is not written: the game refused the text; the game said: "))
	True(Printed("SetDurationText(): bad object in function call"))
	Equal(2, M.timeTextAsks, "asked once with the addon's words and once with none, and not again for every icon")
	Equal(0, #ns.GetProblems())
end)

Test("of two things the game refused about the time, /pug status has the later one", function()
	M.noTimeWords, M.timeTextRefused = true, true
	local ns = Login()
	Target(WithAuras(HOGGER, AURAS))
	False(ShownIcons(PugUnitFrames_target)[1].time:IsShown())
	I.Status()
	True(Printed("Icons: the time left is not written: the game refused the text; the game said: "))
	True(Printed("SetDurationText(): bad object in function call"), "the text refused, which is what is missing")
	False(Printed("SetRounding"), "not the words that could not be made before it")
	Equal(1, M.timeTextAsks, "and it was asked the once")
	Equal(0, #ns.GetProblems())
end)

Test("on a game whose icons take no text for the time, the sweep writes its figures in the middle as before", function()
	M.auraButtonLacks.SetDurationText = true
	local ns = Login()
	Target(WithAuras(HOGGER, AURAS))
	local cfg = ns.db.units.target
	local icons = ShownIcons(PugUnitFrames_target)
	False(icons[1].cooldown.hideNumbers, "the game writes the time left on the sweep")
	Equal("NumberFontNormalSmall", icons[1].cooldown.countdownFont)
	False(icons[1].time:IsShown())
	Equal("BOTTOMRIGHT", icons[2].count.anchors[1][1], "the count stays in its corner: the figures are in the middle")
	cfg.auraTime = false
	ns.Refresh()
	True(icons[1].cooldown.hideNumbers, "and none for a frame that is set so")
	I.Status()
	True(Printed("Icons: the time left is written by the sweep: this game's icons take no text for it."))
	Equal(0, #ns.GetProblems())
end)

Test("a right click on one of the player's own buffs takes it off, in a fight too, and is not a click on the world behind it", function()
	local ns = I.Login({ player = { buffs = 8, debuffs = 4 } })
	local frame = PugUnitFrames_player
	I.Auras("player", {
		{ id = 1, icon = 101, helpful = true, length = 1800, mine = true },
		{ id = 2, icon = 102, helpful = true, length = 0 },
		{ id = 3, icon = 103, helpful = false, kind = 0, length = 30 },
	})
	local icons = ShownIcons(frame)
	Equal(3, #icons, "a debuff, then the two buffs")
	True(icons[2].cancels and icons[3].cancels, "the buffs are told which click to take")
	Equal(nil, icons[1].cancels, "the debuff is not")

	M.ClickOn(icons[2].button, "LeftButton")
	Equal(0, #M.cancelled, "a left click takes nothing off")
	Equal(0, #M.worldClicks, "and stays on the icons")

	M.ClickOn(icons[2].button, "RightButton")
	Equal(1, #M.cancelled)
	Equal(1, M.cancelled[1].id, "the buff under the mouse")
	Equal(2, #ShownIcons(frame), "and it is gone")
	Equal(0, #M.worldClicks, "the floor under the icons kept the click from the world")

	M.SetCombat(true)
	icons = ShownIcons(frame)
	M.ClickOn(icons[2].button, "RightButton")
	Equal(2, #M.cancelled, "in a fight as out of one: the game does it itself")
	Equal(2, M.cancelled[2].id)
	Equal(0, #M.blocked)
	Equal(0, #M.worldClicks)
	M.SetCombat(false)

	icons = ShownIcons(frame)
	Equal(1, #icons)
	local x, y = I.Middle(icons[1].button)
	M.ClickOn(icons[1].button, "RightButton")
	Equal(2, #M.cancelled, "a debuff is not the player's to take off")
	Equal(0, #M.worldClicks)

	-- With no icon left there is nothing in the way where they stood.
	I.Auras("player", {})
	M.ClickAt(x, y, "RightButton")
	Equal(1, #M.worldClicks, "a click there is a click on the world again")

	I.Status()
	True(Printed("Icons: the time left is written by the game, in short words; a right click takes one of your buffs off."))
	Equal(0, #ns.GetProblems())
end)

Test("only the player's own buffs are taken off: a right click on someone else's goes where it always went", function()
	local ns = Login()
	Target(WithAuras(Friend(1, { inGroup = false }), {
		{ id = 5, icon = 105, helpful = true, length = 60 },
	}))
	local icons = ShownIcons(PugUnitFrames_target)
	Equal(1, #icons)
	Equal(nil, icons[1].cancels)
	M.ClickOn(icons[1].button, "RightButton")
	Equal(0, #M.cancelled)
	Equal(1, #M.worldClicks, "no floor under icons that take no click: as before, it goes on to the world")
	Equal(0, #ns.GetProblems())
end)

Test("buff icons on the player's plate itself take no mouse: a click there is the plate's", function()
	local ns = I.Login({ player = { buffs = 4, buffSide = "inside" } })
	local frame = PugUnitFrames_player
	I.Auras("player", { { id = 1, icon = 101, helpful = true, length = 1800, mine = true } })
	local icons = ShownIcons(frame)
	Equal(1, #icons)
	False(icons[1].button.mouse, "an icon on the plate lets the mouse through")
	Equal(nil, frame.auras.sides.inside.floor, "and has no floor under it")
	M.ClickOn(icons[1].button, "RightButton")
	Equal(0, #M.cancelled)
	Equal(frame, M.clicked.frame, "the click is the plate's")
	Equal(0, #M.worldClicks)
	Equal(0, #ns.GetProblems())
end)

Test("a right click on a lit reminder takes that buff off, and the reminder is back", function()
	Mage()
	local ns = Login()
	local frame = PugUnitFrames_player
	Buffed(INTELLECT)
	local spot = Reminders(frame)[1]
	local button = M.SlotButton(frame.reminders.host, "MAGE1")
	True(button:IsVisible(), "the buff is on: its icon covers the reminder")
	M.ClickOn(button, "RightButton")
	Equal(1, #M.cancelled)
	Equal(INTELLECT, M.cancelled[1].spell)
	Equal(0, #M.worldClicks, "the reminder's own place kept the click")
	M.Advance(0)
	False(button:IsVisible(), "the buff is off")
	True(spot:IsVisible(), "and the reminder blinks again")
	Equal(0, #ns.GetProblems())
end)

Test("on a game whose icons cannot take a buff off, a right click does nothing and /pug status says so", function()
	M.auraButtonLacks.SetCancelAuraButtons = true
	local ns = I.Login({ player = { buffs = 8 } })
	local frame = PugUnitFrames_player
	I.Auras("player", { { id = 1, icon = 101, helpful = true, length = 1800, mine = true } })
	local icons = ShownIcons(frame)
	Equal(nil, icons[1].cancels)
	M.ClickOn(icons[1].button, "RightButton")
	Equal(0, #M.cancelled)
	Equal(1, #ShownIcons(frame))
	I.Status()
	True(Printed("this game's icons cannot take a buff off"))
	Equal(0, #ns.GetProblems())
end)

Test("on a game without the template for it there is no floor: that is an error on record, and the icons still stand and take their click", function()
	M.noLayoutTemplate = true
	local ns = I.Login({ player = { buffs = 8 } })
	local frame = PugUnitFrames_player
	I.Auras("player", { { id = 1, icon = 101, helpful = true, length = 1800, mine = true } })
	local icons = ShownIcons(frame)
	Equal(1, #icons, "the icon is there")
	Equal(nil, frame.auras.sides.above.floor)
	M.ClickOn(icons[1].button, "RightButton")
	Equal(1, #M.cancelled, "and a right click takes the buff off")
	Equal(1, #M.worldClicks, "but is a click on the world as well")
	Equal(1, #ns.GetProblems(), "said once, however many icons and layouts")
	True(ns.GetProblems()[1].text:find("DisableUntrustedLayoutScriptsTemplate", 1, true) ~= nil)
	M.luaErrors = {} -- this scenario's own doing, not a failure of it
end)

---------------------------------------------------------------------------
-- A right click on a debuff casts the player's own spell that takes it off
---------------------------------------------------------------------------
-- The spells, by their numbers in the game, and what this section sets up with them.
local C = {
	REMOVE_LESSER_CURSE = 475, REMOVE_CURSE = 2782, ABOLISH_POISON = 2893, CURE_POISON = 8946,
	CLEANSE = 4987, PURIFY = 1152, DISPEL_MAGIC = 527, DISPEL_MAGIC_2 = 988, ABOLISH_DISEASE = 552, CURE_DISEASE = 528,
	TOTEM_CURE_POISON = 526, TOTEM_CURE_DISEASE = 2870, DEVOUR_MAGIC = 19736, SHATTER_CURSE = 1299026, STONEFORM = 20594,
	MAGIC = 1, CURSE = 2, DISEASE = 3, POISON = 4, NONE = 0,
}
C.NAMES = {
	[475] = "Remove Lesser Curse", [2782] = "Remove Curse", [2893] = "Abolish Poison", [8946] = "Cure Poison",
	[4987] = "Cleanse", [1152] = "Purify", [527] = "Dispel Magic", [988] = "Dispel Magic", [552] = "Abolish Disease",
	[528] = "Cure Disease", [526] = "Cure Poison", [2870] = "Cure Disease", [19736] = "Devour Magic",
	[1299026] = "Shatter Curse", [20594] = "Stoneform",
}

-- A player of this class who knows these spells.
function C.Knows(class, spells)
	Player(class)
	for spell, name in pairs(C.NAMES) do
		M.spells[spell] = { name = name, icon = 1 }
	end
	for _, spell in ipairs(spells) do
		M.knownSpells[spell] = true
	end
end

-- A debuff of a kind.
function C.Debuff(id, kind, extra)
	local aura = { id = id, icon = 100 + id, helpful = false, kind = kind, length = 30 }
	for key, value in pairs(extra or {}) do
		aura[key] = value
	end
	return aura
end

-- A right click on the first debuff icon of a frame (or on the one of that number).
function C.RightClick(frame, which, modifiers)
	local icons = ShownIcons(frame)
	return M.ClickOn(icons[which or 1].button, "RightButton", modifiers)
end

-- The spells cast so far, as "spell on unit", in order.
function C.Cast()
	local said = {}
	for index, cast in ipairs(M.casts) do
		said[index] = tostring(cast.spell) .. " on " .. tostring(cast.unit)
	end
	return table.concat(said, ", ")
end

Test("a mage's right click on a party member's debuff casts Remove Lesser Curse on them while they have a curse", function()
	C.Knows("MAGE", { C.REMOVE_LESSER_CURSE })
	local ns = Login()
	Party(2)
	local member, other = PartyButton(ns, 1), PartyButton(ns, 2)
	I.Auras("party1", { C.Debuff(31, C.CURSE), C.Debuff(32, C.NONE) })
	I.Auras("party2", { C.Debuff(41, C.POISON) })
	Equal(2, #ShownIcons(member))

	C.RightClick(member, 2)
	Equal("475 on party1", C.Cast(), "on either of their debuff icons: the spell is for the curse they have")
	Equal(0, #M.worldClicks, "and the click is not the world's")
	C.RightClick(member, 1, "shift-")
	Equal("475 on party1, 475 on party1", C.Cast(), "with a key held as without")

	M.ClickOn(ShownIcons(member)[1].button, "LeftButton")
	Equal(2, #M.casts, "a left click casts nothing")

	C.RightClick(other)
	Equal(2, #M.casts, "poison is not a mage's to remove: nothing is cast")
	Equal(1, #M.worldClicks, "and the click goes on to the world, as it did before")

	-- The curse goes, another debuff stays: nothing left for the mage there.
	I.Auras("party1", { C.Debuff(32, C.NONE) })
	C.RightClick(member)
	Equal(2, #M.casts)
	Equal(2, #M.worldClicks)

	-- In a fight a curse lands on the other member: the game's parts take it up by themselves.
	M.SetCombat(true)
	I.Auras("party2", { C.Debuff(41, C.POISON), C.Debuff(42, C.CURSE) })
	C.RightClick(other, 1)
	Equal("475 on party2", tostring(M.casts[3].spell) .. " on " .. M.casts[3].unit, "cast in the fight")
	Equal("number", M.casts[3].by, "by the spell's number, so that it is the same in every language")
	Equal(0, #M.blocked, "and nothing of the addon's was refused")
	M.SetCombat(false)
	Equal(0, #ns.GetProblems())
end)

Test("on the player's own frame a right click on a debuff reaches its button, over the floor that the buffs' click needs", function()
	C.Knows("MAGE", { C.REMOVE_LESSER_CURSE })
	local ns = I.Login({ player = { buffs = 8, debuffs = 4 } })
	local frame, cfg = PugUnitFrames_player, ns.db.units.player
	I.Auras("player", {
		{ id = 1, icon = 101, helpful = true, length = 1800, mine = true },
		C.Debuff(31, C.CURSE),
	})
	local icons = ShownIcons(frame)
	Equal(2, #icons, "the curse, and the buff in the row over it")
	local floor = frame.auras.sides.above.floor
	True(floor:IsVisible())
	True(floor.level < frame.cures.clicks[1].level, "the floor lies under the debuff's button")

	M.ClickOn(icons[1].button, "RightButton")
	Equal("475 on player", C.Cast(), "the debuff's click is not kept by the floor")
	Equal(0, #M.cancelled)
	M.ClickOn(icons[2].button, "RightButton")
	Equal(1, #M.cancelled, "the buff's click takes the buff off")
	Equal(1, #M.casts, "and casts nothing")
	Equal(0, #M.worldClicks)

	-- Without buff icons there is no click on that side to keep from the world: no floor.
	I.Auras("player", { C.Debuff(32, C.NONE) })
	cfg.buffs = 0
	ns.Refresh()
	False(floor:IsVisible(), "the floor goes with the buff icons")
	C.RightClick(frame)
	Equal(1, #M.casts)
	Equal(1, #M.worldClicks, "a debuff that is nobody's to remove: the click goes on, as on any other frame")
	Equal(0, #ns.GetProblems())
end)

Test("the click acts on the press or on the release, as the game's own setting says, and once", function()
	C.Knows("MAGE", { C.REMOVE_LESSER_CURSE })
	local ns = Login()
	Target(WithAuras(Friend(1, { inGroup = false }), { C.Debuff(31, C.CURSE) }))
	C.RightClick(PugUnitFrames_target)
	Equal("475 on target", C.Cast(), "on the press")
	M.keyDown = false
	C.RightClick(PugUnitFrames_target)
	Equal("475 on target, 475 on target", C.Cast(), "or on the release, for a player who has it so")
	Equal(0, #ns.GetProblems())
end)

Test("a druid's right click casts the spell for what the unit has: the curse first, then the poison", function()
	C.Knows("DRUID", { C.REMOVE_CURSE, C.ABOLISH_POISON, C.CURE_POISON })
	local ns = Login()
	Party(1)
	local member = PartyButton(ns, 1)
	I.Auras("party1", { C.Debuff(31, C.POISON), C.Debuff(32, C.CURSE), C.Debuff(33, C.MAGIC) })
	C.RightClick(member, 1)
	Equal("2782 on party1", C.Cast(), "curse and poison both: Remove Curse, which is named first")
	I.Auras("party1", { C.Debuff(31, C.POISON), C.Debuff(33, C.MAGIC) })
	C.RightClick(member, 2)
	Equal("2782 on party1, 2893 on party1", C.Cast(), "the curse gone: Abolish Poison, the better of the two for poison")
	I.Auras("party1", { C.Debuff(33, C.MAGIC) })
	C.RightClick(member)
	Equal(2, #M.casts, "magic is not a druid's to remove")
	Equal(2, #member.cures.armed, "two spells are in place")
	Equal(0, #ns.GetProblems())
end)

Test("a druid who has only learnt Cure Poison casts that, and nothing for a curse", function()
	C.Knows("DRUID", { C.CURE_POISON })
	local ns = Login()
	Party(1)
	local member = PartyButton(ns, 1)
	I.Auras("party1", { C.Debuff(31, C.CURSE) })
	C.RightClick(member)
	Equal(0, #M.casts)
	I.Auras("party1", { C.Debuff(31, C.CURSE), C.Debuff(32, C.POISON) })
	C.RightClick(member)
	Equal("8946 on party1", C.Cast())

	-- At level 24 Remove Curse is learnt: in place from then on.
	M.knownSpells[C.REMOVE_CURSE] = true
	M.Fire("SPELLS_CHANGED")
	C.RightClick(member)
	Equal("8946 on party1, 2782 on party1", C.Cast())
	Equal(0, #ns.GetProblems())
end)

Test("a paladin casts Cleanse for all three of its kinds once it is learnt, and Purify for its two until then", function()
	C.Knows("PALADIN", { C.PURIFY })
	local ns = Login()
	Party(1)
	local member = PartyButton(ns, 1)
	I.Auras("party1", { C.Debuff(31, C.MAGIC) })
	C.RightClick(member)
	Equal(0, #M.casts, "Purify does nothing for magic")
	I.Auras("party1", { C.Debuff(32, C.DISEASE) })
	C.RightClick(member)
	Equal("1152 on party1", C.Cast())
	I.Auras("party1", { C.Debuff(33, C.POISON) })
	C.RightClick(member)
	Equal("1152 on party1, 1152 on party1", C.Cast())

	M.knownSpells[C.CLEANSE] = true
	M.Fire("LEARNED_SPELL_IN_SKILL_LINE")
	Equal(1, #member.cures.armed, "one spell for everything: Purify is left with no kind of its own")
	for id, kind in pairs({ [41] = C.MAGIC, [42] = C.DISEASE, [43] = C.POISON }) do
		M.casts = {}
		I.Auras("party1", { C.Debuff(id, kind) })
		C.RightClick(member)
		Equal("4987 on party1", C.Cast(), "Cleanse for kind " .. kind)
	end
	I.Auras("party1", { C.Debuff(44, C.CURSE) })
	M.casts = {}
	C.RightClick(member)
	Equal(0, #M.casts, "a curse is nobody's here")
	Equal(0, #ns.GetProblems())
end)

Test("a priest casts the highest Dispel Magic known for magic and Abolish Disease before Cure Disease", function()
	C.Knows("PRIEST", { C.DISPEL_MAGIC, C.CURE_DISEASE })
	local ns = Login()
	Party(1)
	local member = PartyButton(ns, 1)
	I.Auras("party1", { C.Debuff(31, C.MAGIC), C.Debuff(32, C.DISEASE) })
	C.RightClick(member)
	Equal("527 on party1", C.Cast(), "magic first")
	I.Auras("party1", { C.Debuff(32, C.DISEASE) })
	C.RightClick(member)
	Equal("527 on party1, 528 on party1", C.Cast())

	M.knownSpells[C.DISPEL_MAGIC_2], M.knownSpells[C.ABOLISH_DISEASE] = true, true
	M.Fire("SPELLS_CHANGED")
	M.casts = {}
	I.Auras("party1", { C.Debuff(31, C.MAGIC), C.Debuff(32, C.DISEASE) })
	C.RightClick(member)
	I.Auras("party1", { C.Debuff(32, C.DISEASE) })
	C.RightClick(member)
	Equal("988 on party1, 552 on party1", C.Cast(), "the second rank, and Abolish Disease")
	Equal(0, #ns.GetProblems())
end)

Test("a spell of one's own people is cast on oneself alone, and only for a kind the class has nothing for", function()
	C.Knows("PRIEST", { C.DISPEL_MAGIC, C.CURE_DISEASE, C.STONEFORM })
	local ns = I.Login({ player = { debuffs = 4 } })
	Party(1)
	local own, member = PugUnitFrames_player, PartyButton(ns, 1)
	I.Auras("player", { C.Debuff(31, C.POISON) })
	C.RightClick(own)
	Equal("20594 on player", C.Cast(), "a dwarf's Stoneform for poison, which no priest removes")
	I.Auras("player", { C.Debuff(31, C.POISON), C.Debuff(32, C.DISEASE) })
	C.RightClick(own)
	Equal("20594 on player, 528 on player", C.Cast(), "disease is the priest's own: Cure Disease comes first")
	I.Auras("party1", { C.Debuff(41, C.POISON) })
	C.RightClick(member)
	Equal(2, #M.casts, "nobody else's poison is Stoneform's to remove")
	Equal(3, #own.cures.armed, "three spells on the player's own frame")
	Equal(2, #member.cures.armed, "two on anyone else's")
	Equal(0, #ns.GetProblems())
end)

Test("an orc mage's own curse is taken off by the class's spell, not the orc's", function()
	C.Knows("MAGE", { C.REMOVE_LESSER_CURSE, C.SHATTER_CURSE })
	local ns = I.Login({ player = { debuffs = 4 } })
	I.Auras("player", { C.Debuff(31, C.CURSE) })
	C.RightClick(PugUnitFrames_player)
	Equal("475 on player", C.Cast())
	Equal(1, #PugUnitFrames_player.cures.armed, "Shatter Curse is left with no kind of its own")
	Equal(0, #ns.GetProblems())
end)

Test("an orc warrior's own curse is taken off by Shatter Curse, and that is all a warrior has", function()
	C.Knows("WARRIOR", { C.SHATTER_CURSE })
	local ns = I.Login({ player = { debuffs = 4 } })
	Party(1)
	I.Auras("player", { C.Debuff(31, C.CURSE) })
	C.RightClick(PugUnitFrames_player)
	Equal("1299026 on player", C.Cast())
	Equal(nil, PartyButton(ns, 1).cures.shape, "nothing is made for a frame with nothing to cast")
	I.Status()
	True(Printed("Right click on a debuff: Shatter Curse (Curse); on: player, target, focus, party."))
	Equal(0, #ns.GetProblems())
end)

Test("a warlock's is the felhunter's Devour Magic, cast by its name", function()
	C.Knows("WARLOCK", {})
	local ns = Login()
	Party(1)
	I.Auras("party1", { C.Debuff(31, C.MAGIC) })
	C.RightClick(PartyButton(ns, 1))
	Equal("Devour Magic on party1", C.Cast())
	Equal("name", M.casts[1].by, "a pet's spell goes by its name")
	Equal(0, #ns.GetProblems())
end)

Test("an enemy's debuffs are not clicked off, a friendly target's are", function()
	C.Knows("PRIEST", { C.DISPEL_MAGIC })
	local ns = Login()
	Target(WithAuras(HOGGER, { C.Debuff(31, C.MAGIC, { mine = true }) }))
	C.RightClick(PugUnitFrames_target)
	Equal(0, #M.casts, "Dispel Magic is not cast on someone the player can attack")
	Target(WithAuras(Friend(1, { inGroup = false }), { C.Debuff(32, C.MAGIC) }))
	C.RightClick(PugUnitFrames_target)
	Equal("527 on target", C.Cast())
	-- Another target in the middle of a fight: the parts follow the unit.
	M.SetCombat(true)
	Target(WithAuras(Friend(2, { inGroup = false }), { C.Debuff(33, C.DISEASE) }))
	C.RightClick(PugUnitFrames_target)
	Equal(1, #M.casts, "this one has nothing a priest without Cure Disease removes")
	Target(WithAuras(Friend(3, { inGroup = false }), { C.Debuff(34, C.MAGIC) }))
	C.RightClick(PugUnitFrames_target)
	Equal("527 on target, 527 on target", C.Cast())
	Equal(0, #M.blocked)
	M.SetCombat(false)
	Equal(0, #ns.GetProblems())
end)

Test("the click reaches as far as the rows of debuff icons: not a buff's row, and not where no debuff stands", function()
	C.Knows("MAGE", { C.REMOVE_LESSER_CURSE })
	local ns = Login()
	local frame = PugUnitFrames_target
	Target(WithAuras(Friend(1, { inGroup = false }), {
		C.Debuff(31, C.CURSE), C.Debuff(32, C.NONE),
		{ id = 21, icon = 121, helpful = true, length = 60 },
	}))
	local icons = ShownIcons(frame)
	Equal(3, #icons, "two debuffs in the first row over the plate, a buff in the row over them")
	M.ClickOn(icons[3].button, "RightButton")
	Equal(0, #M.casts, "a right click on the buff casts nothing")

	-- The button for a spell is pinned by two corners: to the shape, which is as large as the
	-- rows of debuff icons, and to its sensor, which is a row wide while there is a curse.
	local cures = frame.cures
	local click, shape, sensor = cures.clicks[1], cures.shape, cures.sensors[1]
	Equal(2, #click.anchors)
	Equal("TOPLEFT", click.anchors[1][1], "the far end of the rows, at the side they start from")
	Equal(shape, click.anchors[1][2])
	Equal("BOTTOMRIGHT", click.anchors[2][1], "the near end, at the side they run to")
	Equal(sensor, click.anchors[2][2])
	Equal(frame, click.parent, "it hangs on the unit button itself, as its containers do")
	Equal(frame, shape.parent)
	True(click.protected, "one of the game's secure buttons")
	True(click.layoutScriptsOff, "that runs no layout scripts, so that it may be pinned there")
	True(click.level < icons[1].button.level, "under the icons")
	Equal(nil, click.scripts.PreClick, "and with no script of the addon's on it")
	Equal(nil, click.scripts.PostClick)
	Equal(nil, click.scripts.OnEnter)
	-- The containers it is pinned to show nothing and take no mouse: the icon the player points
	-- at, and reads the tooltip of, is the one the icons' own container shows.
	for _, container in ipairs({ shape, sensor }) do
		for _, group in ipairs(container.groups) do
			for _, button in ipairs(group.buttons) do
				False(button.mouse, "a button of the unseen containers takes no mouse")
				Equal(nil, button.parts.icon, "and has no parts")
			end
		end
	end

	-- A row wide: a click beside the last debuff, in its row, is still the curse's.
	local left, bottom, width, height = M.Rect(icons[2].button)
	M.ClickAt(left + width + 40, bottom + height / 2, "RightButton")
	Equal("475 on target", C.Cast(), "the row of the debuffs, to its end")
	-- Over the rows of debuffs it has no reach.
	M.ClickAt(left + width + 40, bottom + height + 40, "RightButton")
	Equal(1, #M.casts)

	-- No curse: the button has no size, and the same click is the world's.
	I.Auras("target", { C.Debuff(32, C.NONE), { id = 21, icon = 121, helpful = true, length = 60 } })
	local before = #M.worldClicks
	M.ClickAt(left + width + 40, bottom + height / 2, "RightButton")
	Equal(1, #M.casts)
	Equal(before + 1, #M.worldClicks)
	Equal(0, #ns.GetProblems())
end)

Test("debuffs that run into a second row are clicked in both rows, and the buffs' row after them is not", function()
	C.Knows("MAGE", { C.REMOVE_LESSER_CURSE })
	local ns = I.Login({ target = { auraPerRow = 2 } })
	local frame = PugUnitFrames_target
	Target(WithAuras(Friend(1, { inGroup = false }), {
		C.Debuff(31, C.NONE), C.Debuff(32, C.NONE), C.Debuff(33, C.CURSE),
		{ id = 21, icon = 121, helpful = true, length = 60 },
	}))
	local icons = ShownIcons(frame)
	Equal(4, #icons)
	local _, firstRow = M.Rect(icons[1].button)
	local _, secondRow = M.Rect(icons[3].button)
	local _, buffRow = M.Rect(icons[4].button)
	True(secondRow > firstRow and buffRow > secondRow, "two rows of debuffs over the plate, then the buff's")
	M.ClickOn(icons[1].button, "RightButton")
	M.ClickOn(icons[3].button, "RightButton")
	Equal("475 on target, 475 on target", C.Cast(), "an icon of either row")
	M.ClickOn(icons[4].button, "RightButton")
	Equal(2, #M.casts, "the buff's row is past the button's reach")
	Equal(0, #ns.GetProblems())
end)

Test("what is put in place the first time is already as the icons are: their rows, their number, their filter", function()
	C.Knows("MAGE", { C.REMOVE_LESSER_CURSE })
	local ns = I.Login({ target = { cure = false, myDebuffs = true, auraPerRow = 2, debuffs = 7 } })
	local frame, cfg = PugUnitFrames_target, ns.db.units.target
	Target(WithAuras(Friend(1, { inGroup = false }), {
		C.Debuff(31, C.NONE, { mine = true }), C.Debuff(32, C.NONE, { mine = true }), C.Debuff(33, C.CURSE, { mine = true }),
		C.Debuff(34, C.CURSE),
	}))
	Equal(nil, frame.cures, "nothing yet")
	cfg.cure = true
	ns.Refresh()
	local cures = frame.cures
	local shape, sensor = cures.shape.groupByKey.shape, cures.sensors[1].groupByKey.kind
	Equal("HARMFUL|PLAYER", shape.filter, "the shape holds what the icons show")
	Equal("HARMFUL|PLAYER", sensor.filter, "and so does the sensor")
	Equal(7, shape.maxFrameCount, "as many as there may be icons")
	Equal(1, sensor.maxFrameCount)
	Equal(2, shape.layout.elementSpacing, "with the icons' gaps")
	Equal(2, shape.layout.lineSpacing)
	local icons = ShownIcons(frame)
	Equal(3, #icons, "the player's own three, in two rows")
	local left, bottom, width, height = M.Rect(cures.shape)
	local iconLeft, iconBottom, iconWidth, iconHeight = M.Rect(icons[3].button)
	Near(2 * 22 + 2, width, "the shape is two icons wide")
	Near(2 * 22 + 2, height, "and two rows high")
	Near(iconBottom + iconHeight, bottom + height, "its far edge is the second row's")
	M.ClickOn(icons[3].button, "RightButton")
	Equal("475 on target", C.Cast(), "the second row's icon is clicked")
	Equal(0, #ns.GetProblems())
end)

Test("debuffs beside the plate at its right, its left and under it are clicked as those over it are", function()
	C.Knows("MAGE", { C.REMOVE_LESSER_CURSE })
	local ns = Login()
	local frame, cfg = PugUnitFrames_target, ns.db.units.target
	Target(WithAuras(Friend(1, { inGroup = false }), { C.Debuff(31, C.NONE), C.Debuff(32, C.CURSE) }))
	local corners = {
		above = { "TOPLEFT", "BOTTOMRIGHT" }, below = { "BOTTOMLEFT", "TOPRIGHT" },
		right = { "BOTTOMLEFT", "TOPRIGHT" }, left = { "BOTTOMRIGHT", "TOPLEFT" },
	}
	for _, side in ipairs({ "above", "below", "right", "left" }) do
		cfg.debuffSide = side
		ns.Refresh()
		M.casts = {}
		local click = frame.cures.clicks[1]
		Equal(corners[side][1], click.anchors[1][1], side .. ": pinned to the shape")
		Equal(corners[side][2], click.anchors[2][1], side .. ": and to the sensor")
		C.RightClick(frame, 1)
		Equal("475 on target", C.Cast(), side)
	end
	Equal(1, #frame.cures.sensors, "the same parts are used again, however often the icons move")
	Equal(0, #ns.GetProblems())
end)

Test("the right click can be switched off for a frame, and icons on the plate itself are never clicked", function()
	C.Knows("MAGE", { C.REMOVE_LESSER_CURSE })
	local ns = Login()
	local frame, cfg = PugUnitFrames_target, ns.db.units.target
	Target(WithAuras(Friend(1, { inGroup = false }), { C.Debuff(31, C.CURSE) }))
	C.RightClick(frame)
	Equal(1, #M.casts)

	cfg.cure = false
	ns.Refresh()
	C.RightClick(frame)
	Equal(1, #M.casts, "switched off: the click is the world's again")
	Equal(1, #M.worldClicks)
	False(frame.cures.clicks[1]:IsShown())
	False(frame.cures.shape:IsShown(), "and the game is not kept busy with parts nobody uses")

	cfg.cure, cfg.debuffSide = true, "inside"
	ns.Refresh()
	False(frame.cures.clicks[1]:IsShown(), "on the plate an icon takes no mouse: the click is the plate's")
	cfg.debuffSide = "above"
	ns.Refresh()
	C.RightClick(frame)
	Equal(2, #M.casts, "and back")

	-- The switch is on every frame's Icons page.
	Settings.OpenToCategory(ns.Options.framesCategory:GetID())
	local page = ns.Options.pages.frames
	page.tabs.target:Click()
	page.sections.icons:Click()
	local box = page.controls.cure
	True(box:IsShown())
	Equal("Right-click a debuff to remove it", box.Text:GetText())
	True(box:GetChecked())
	box:SetChecked(false)
	box:Click()
	False(cfg.cure)
	C.RightClick(frame)
	Equal(2, #M.casts, "unticked: off at once")
	Equal(0, #ns.GetProblems())
end)

Test("with only the player's own debuffs shown, what is not shown is not clicked either", function()
	C.Knows("MAGE", { C.REMOVE_LESSER_CURSE })
	local ns = I.Login({ target = { myDebuffs = true } })
	local frame = PugUnitFrames_target
	Target(WithAuras(Friend(1, { inGroup = false }), { C.Debuff(31, C.CURSE), C.Debuff(32, C.NONE, { mine = true }) }))
	Equal(1, #ShownIcons(frame), "the one the player put there")
	C.RightClick(frame)
	Equal(0, #M.casts, "the curse is not among the icons: the click is not for it")
	Equal("HARMFUL|PLAYER", frame.cures.sensors[1].groupByKey.kind.filter, "the sensor looks at what the icons show")
	Equal("HARMFUL|PLAYER", frame.cures.shape.groupByKey.shape.filter)
	Equal(0, #ns.GetProblems())
end)

Test("in a fight nothing is made or changed: what is asked for then is put in place when it ends", function()
	C.Knows("DRUID", { C.CURE_POISON })
	local ns = Login()
	local frame, cfg = PugUnitFrames_target, ns.db.units.target
	Target(WithAuras(Friend(1, { inGroup = false }), { C.Debuff(31, C.CURSE), C.Debuff(32, C.POISON) }))
	M.SetCombat(true)

	-- A spell learnt in the fight: not in place until it is over. What was in place still is.
	M.knownSpells[C.REMOVE_CURSE] = true
	M.Fire("SPELLS_CHANGED")
	Equal(0, #M.blocked, "nothing is asked of a secure button, or of what one is pinned to, in a fight")
	Equal(1, #frame.cures.armed, "as it was")
	C.RightClick(frame, 1)
	Equal("8946 on target", C.Cast(), "the poison's spell, as before the fight")
	I.Status()
	True(Printed("some frames wait for the fight to end"))

	-- The icons sent to another side in the fight: frames are laid out when it is over, icons
	-- and buttons together, so a click on an icon lands on its button all the while.
	cfg.debuffSide = "below"
	ns.Refresh()
	Equal(0, #M.blocked)
	Equal(nil, frame.auras.sides.below, "not laid out yet")
	C.RightClick(frame, 1)
	Equal("8946 on target, 8946 on target", C.Cast())

	M.SetCombat(false)
	Equal("TOPLEFT", frame.auras.sides.below.container.anchors[1][1], "the fight over: the icons are under the plate")
	Equal(2, #frame.cures.armed, "and both spells in place")
	M.casts = {}
	C.RightClick(frame, 2)
	Equal("2782 on target", C.Cast(), "under the icons where they now stand, the curse first")
	I.Status()
	False(Printed("some frames wait"))

	M.SetCombat(true)
	cfg.cure = false
	ns.Refresh()
	C.RightClick(frame, 1)
	Equal(2, #M.casts, "switched off in a fight: still there until it ends")
	M.SetCombat(false)
	C.RightClick(frame, 1)
	Equal(2, #M.casts, "and gone then")
	Equal(0, #M.blocked)
	Equal(0, #ns.GetProblems())
end)

Test("a group's frames are laid out when the fight is over, icons and right click together", function()
	C.Knows("DRUID", { C.CURE_POISON })
	local ns = Login()
	Party(1)
	local member, cfg = PartyButton(ns, 1), ns.db.units.party
	I.Auras("party1", { C.Debuff(31, C.CURSE), C.Debuff(32, C.POISON) })
	local before = M.Rect(ShownIcons(member)[1].button)
	M.SetCombat(true)
	cfg.debuffSide = "below"
	ns.Refresh()
	Equal(before, (M.Rect(ShownIcons(member)[1].button)), "a member's icons stay where they are for the fight")
	C.RightClick(member, 2)
	Equal("8946 on party1", C.Cast(), "and so does what a right click on them lands on")
	Equal(0, #M.blocked)
	M.SetCombat(false)
	True(before ~= (M.Rect(ShownIcons(member)[1].button)), "moved, the fight over")
	C.RightClick(member, 1)
	Equal("8946 on party1, 8946 on party1", C.Cast(), "with the button under them")
	Equal(0, #ns.GetProblems())
end)

Test("someone who joins in the middle of a fight has the right click from the end of it", function()
	C.Knows("MAGE", { C.REMOVE_LESSER_CURSE })
	local ns = Login()
	Party(1)
	M.SetCombat(true)
	Party(2)
	local joined = PartyButton(ns, 2)
	I.Auras("party2", { C.Debuff(31, C.CURSE) })
	Equal(1, #ShownIcons(joined), "their debuff is drawn")
	Equal(nil, joined.cures.shape, "but no secure button can be made in a fight")
	C.RightClick(joined)
	Equal(0, #M.casts)
	Equal(0, #M.blocked)
	M.SetCombat(false)
	C.RightClick(joined)
	Equal("475 on party2", C.Cast())
	Equal(0, #ns.GetProblems())
end)

Test("/pug status says which spells a right click casts, for which kinds, and on which frames", function()
	C.Knows("DRUID", { C.REMOVE_CURSE, C.ABOLISH_POISON, C.CURE_POISON })
	local ns = Login()
	I.Status()
	True(Printed("Right click on a debuff: Remove Curse (Curse), Abolish Poison (Poison); on: target, focus, party."))
	ns.db.units.focus.cure = false
	ns.db.units.player.debuffs = 4
	ns.Refresh()
	I.Status()
	True(Printed("Right click on a debuff: Remove Curse (Curse), Abolish Poison (Poison); on: player, target, party."))
	ns.db.units.target.enabled = false
	ns.Refresh()
	I.Status()
	True(Printed("Right click on a debuff: Remove Curse (Curse), Abolish Poison (Poison); on: player, party."), "a frame that is switched off is not listed")
	for _, kind in ipairs(ns.Defaults.KINDS) do
		ns.db.units[kind].cure = false
	end
	ns.Refresh()
	I.Status()
	True(Printed("Right click on a debuff: Remove Curse (Curse), Abolish Poison (Poison); on: -."))
	Equal(0, #ns.GetProblems())
end)

Test("/pug status says so when the player has no spell that takes a debuff off", function()
	local ns = Login("ROGUE")
	Party(1)
	I.Status()
	True(Printed("Right click on a debuff: no spell of yours takes a debuff off."))
	Equal(nil, PartyButton(ns, 1).cures.shape, "and nothing is made for it")
	I.Auras("party1", { C.Debuff(31, C.CURSE) })
	C.RightClick(PartyButton(ns, 1))
	Equal(0, #M.casts)
	Equal(1, #M.worldClicks, "a click on a debuff icon goes where it always went")
	Equal(0, #ns.GetProblems())
end)

Test("the right click's line of /pug status is in the game's language", function()
	M.locale = "deDE"
	C.Knows("MAGE", { C.REMOVE_LESSER_CURSE })
	local ns = Login()
	I.Status()
	True(Printed("Rechtsklick auf einen Schwächungszauber: Remove Lesser Curse (Curse); an: target, focus, party."))
	True(Printed("Symbole: "))
	Equal(0, #ns.GetProblems())
end)

Test("the list of spells that take a debuff off is whole: kinds the game has, numbers, and no kind twice in a spell", function()
	local ns = Login()
	local cures = ns.Elements.Cures
	local kinds = { Magic = true, Curse = true, Disease = true, Poison = true }
	local classes = 0
	local function Check(list, what)
		True(#list > 0, what .. " has spells")
		for index, cure in ipairs(list) do
			True(#cure.kinds > 0 and #cure.spells > 0, what .. " " .. index)
			local seen = {}
			for _, kind in ipairs(cure.kinds) do
				True(kinds[kind], what .. ": the game has no kind " .. tostring(kind))
				False(seen[kind], what .. ": a kind twice")
				seen[kind] = true
			end
			for _, spell in ipairs(cure.spells) do
				Equal("number", type(spell), what)
			end
		end
	end
	for class, list in pairs(cures.byClass) do
		classes = classes + 1
		Check(list, class)
	end
	Equal(6, classes, "paladin, priest, shaman, mage, druid, warlock")
	Equal(nil, cures.byClass.WARRIOR)
	Equal(nil, cures.byClass.ROGUE)
	Equal(nil, cures.byClass.HUNTER)
	Check(cures.own, "everybody's")
	True(cures.byClass.WARLOCK[1].pet, "a warlock's is a pet's")
end)

Test("on a game without the template for it the right click cannot be put in place: an error on record, and the icons stand", function()
	M.noLayoutTemplate = true
	C.Knows("MAGE", { C.REMOVE_LESSER_CURSE })
	local ns = Login()
	Target(WithAuras(Friend(1, { inGroup = false }), { C.Debuff(31, C.CURSE) }))
	Equal(1, #ShownIcons(PugUnitFrames_target), "the debuff is drawn")
	C.RightClick(PugUnitFrames_target)
	Equal(0, #M.casts)
	True(#ns.GetProblems() >= 1, "said in /pug status")
	True(ns.GetProblems()[1].text:find("DisableUntrustedLayoutScriptsTemplate", 1, true) ~= nil)
	M.luaErrors = {} -- this scenario's own doing, not a failure of it
end)

Test("any mix of settings puts the right click in place and away without an error, in and out of a fight", function()
	C.Knows("DRUID", { C.REMOVE_CURSE, C.ABOLISH_POISON, C.CURE_POISON, C.STONEFORM })
	local ns = I.Login({ player = { debuffs = 4, buffs = 4 } })
	Party(3)
	Target(WithAuras(Friend(7, { inGroup = false }), { C.Debuff(31, C.CURSE), C.Debuff(32, C.POISON) }))
	M.SetUnit("focus", WithAuras(Friend(8, { inGroup = false }), { C.Debuff(33, C.POISON) }))
	M.SetUnit("pet", { name = "Wolf", playerControlled = true, reaction = 5, isPet = true })
	M.UpdateUnitWatch()
	I.Auras("player", { C.Debuff(34, C.CURSE), { id = 1, icon = 101, helpful = true, length = 60, mine = true } })
	I.Auras("party1", { C.Debuff(35, C.CURSE), C.Debuff(36, C.MAGIC) })

	local state = 20261229
	local function Pick(count)
		state = (state * 1103515245 + 12345) % 2147483648
		return math.floor(state / 65536) % count + 1
	end
	local sides = { "above", "below", "left", "right", "inside" }
	for round = 1, 60 do
		local fighting = round % 3 == 0
		if fighting then
			M.SetCombat(true)
		end
		for _, kind in ipairs(ns.Defaults.KINDS) do
			local cfg = ns.db.units[kind]
			cfg.cure, cfg.auraTime, cfg.myDebuffs = Pick(3) > 1, Pick(2) == 1, Pick(4) == 1
			cfg.debuffs, cfg.buffs = Pick(7) - 1, Pick(5) - 1
			cfg.debuffSide, cfg.buffSide = sides[Pick(#sides)], sides[Pick(#sides)]
			cfg.auraPerRow, cfg.auraSize = Pick(6), 12 + 2 * Pick(8)
		end
		M.knownSpells[C.ABOLISH_POISON] = Pick(2) == 1 or nil
		M.Fire("SPELLS_CHANGED")
		ns.Refresh()
		M.Advance(0.3)
		-- A click on every debuff icon that takes the mouse, wherever it now stands.
		for _, frame in ipairs({ PugUnitFrames_player, PugUnitFrames_target, PugUnitFrames_focus, PartyButton(ns, 1) }) do
			for _, part in ipairs(ShownIcons(frame)) do
				if part.kind == "debuffs" and part.button.mouse ~= false and M.Rect(part.button) then
					M.ClickOn(part.button, "RightButton")
				end
			end
		end
		if fighting then
			M.Advance(1)
			M.SetCombat(false)
		end
		if #ns.GetProblems() > 0 then
			error("round " .. round .. ": " .. ns.GetProblems()[1].text)
		end
		Equal(0, #M.blocked, "round " .. round .. ": nothing refused")
	end
	True(#M.casts > 20, "and the clicks cast: " .. #M.casts)
	for _, cast in ipairs(M.casts) do
		True(cast.spell == C.REMOVE_CURSE or cast.spell == C.ABOLISH_POISON or cast.spell == C.CURE_POISON or cast.spell == C.STONEFORM, "a spell of the druid's: " .. tostring(cast.spell))
	end
end)

Test("where the file for the right click is not loaded yet, /pug status says what to do and nothing else goes wrong", function()
	C.Knows("MAGE", { C.REMOVE_LESSER_CURSE })
	local ns = Login()
	-- The game learns of a new file only when it is started: an update in the middle of a
	-- session leaves this one out until then, with every other file already the new one.
	ns.Elements.Cures = nil
	I.Status()
	True(Printed("Right click on a debuff: not loaded: close the game completely and start it again."))
	True(Printed("No errors recorded."))
	Equal(0, #ns.GetProblems())
end)

---------------------------------------------------------------------------
-- The toolbox: two cameras, one on foot and one on a mount (0.3.26, made exact in 0.3.27)
---------------------------------------------------------------------------
-- The author's wish: "when i mount it should zoom the camera out 10 percent (let me adjust that
-- in the options) once i dismount, it should zoom back in the difference, just a check box to
-- enable this, and a slider for percent, a smooth zoom when mount and dismount". And after a
-- day with 0.3.26, which moved the camera by an amount each way: "It doesn't remember where my
-- camera was. The baseline should be off-mount. Wherever I set the zoom out on mount slider to,
-- should be relative to the off mount camera setting, and it should remember both that
-- position, and the on-mount position every time, relative to off mount. I dont want to have to
-- make adjustments, I want to choose my off mount camera, and my mount camera and have it
-- remember perfectly."
local Z = {}

-- Logs in with the switch ticked (or with these settings of the profile on top of the bench's),
-- and with this kept for the character from the session before, if anything.
function Z.Login(settings, kept)
	local profile = CopyTable(BENCH)
	for key, value in pairs(settings or { mountZoom = true }) do
		profile[key] = value
	end
	PugUnitFramesDB = { schema = 3, profiles = { Default = profile } }
	if kept then
		PugUnitFramesCharDB = { profile = "Default", mountZoom = kept }
	end
	return Login()
end

-- The same, and a little later: the camera has had its moment after the loading screen, which
-- is when the addon first looks at it.
function Z.Play(settings, kept)
	local ns = Z.Login(settings, kept)
	M.Advance(1.5)
	M.Advance(0.5)
	return ns
end

-- Lets time pass a frame at a time, sixty to the second.
function Z.Wait(seconds)
	for _ = 1, math.floor(seconds * 60 + 0.5) do
		M.Advance(1 / 60)
	end
end

-- The camera stands where it was sent: to half a hundredth, which is what the addon holds it to.
function Z.At(expected, what)
	local distance = M.camera.distance
	if math.abs(distance - expected) > 0.00501 then
		error(("%s: the camera at %s, expected %s"):format(what or "camera", tostring(distance), tostring(expected)), 2)
	end
end

-- The zooms asked of the game since `first`: how many, their sum, the largest and the smallest
-- (out above nought), and when the first and the last were asked for.
function Z.Zooms(first)
	local calls = M.camera.calls
	local sum, most, least = 0, -math.huge, math.huge
	for index = first or 1, #calls do
		sum = sum + calls[index].by
		most, least = math.max(most, calls[index].by), math.min(least, calls[index].by)
	end
	local count = #calls - (first or 1) + 1
	return count, sum, most, least, calls[first or 1] and calls[first or 1].at, calls[#calls] and calls[#calls].at
end

-- Nothing went wrong so far; if something did, the scenario fails with what it was.
function Z.NoProblems(ns)
	if #ns.GetProblems() > 0 then
		error(ns.GetProblems()[1].text, 2)
	end
end

function Z.Status()
	I.Status()
	for _, line in ipairs(M.printed) do
		local found = line:match("Zoom out while mounted: (.*)")
		if found then
			return found
		end
	end
end

-- What is kept for the character.
function Z.Kept()
	return PugUnitFramesCharDB.mountZoom
end

Test("mounting does nothing to the camera until the switch is ticked", function()
	PugUnitFramesDB = {}
	local ns = Login()
	Equal(false, ns.db.mountZoom, "off as it starts")
	Equal(10, ns.db.mountZoomPercent, "ten percent when it is ticked")
	M.Advance(2)
	M.Mount(true)
	Z.Wait(2)
	M.Mount(false)
	Z.Wait(2)
	Equal(0, #M.camera.calls, "the camera is left alone")
	Equal(20, M.camera.distance)
	Equal("off; not mounted; the camera is at 20.0; glides out 0, back 0 this session.", Z.Status())
	Equal(0, #ns.GetProblems())
end)

Test("with the switch ticked, mounting glides the camera out by a tenth and dismounting glides it back to where it stood", function()
	local ns = Z.Play()
	M.Advance(2)
	Equal(0, #M.camera.calls, "nothing at login, on foot")
	local mountedAt = M.now
	M.Mount(true)
	Z.Wait(0.5)
	True(M.camera.distance > 20.6 and M.camera.distance < 21.4, "half a second on, half of the way: " .. M.camera.distance)
	Z.Wait(0.6)
	Near(22, M.camera.distance, "a tenth further away")
	-- A glide: many small steps over a second, none of them back, slow at both ends.
	local count, sum, most, least, first, last = Z.Zooms()
	True(count >= 50, "a step a frame: " .. count)
	Near(2, sum)
	True(least > 0, "every one of them outward")
	True(most < 0.06, "none of them a jump: " .. most)
	True(M.camera.calls[1].by < most / 4 and M.camera.calls[count].by < most / 4, "it starts and ends gently")
	True(first - mountedAt < 0.02, "begun with the mount")
	True(last - mountedAt > 0.95 and last - mountedAt < 1.05, "and a second long: " .. (last - mountedAt))
	-- Where the camera stood on foot is kept for the character, and where it stands for the mount.
	Near(20, Z.Kept().foot)
	Near(22, Z.Kept().ride)
	Equal(10, Z.Kept().pct)
	Equal("on, 10%; mounted; the camera on foot stood at 20.0; for the mount it was sent to 22.0; the camera is at 22.0; the last glide was to 22.0 and ended at 22.0; glides out 1, back 0 this session.", Z.Status())
	-- On the mount it is left alone.
	Z.Wait(5)
	Equal(count, #M.camera.calls)

	local before = #M.camera.calls
	local dismountedAt = M.now
	M.Mount(false)
	Z.Wait(0.5)
	True(M.camera.distance > 20.6 and M.camera.distance < 21.4, "half of the way back: " .. M.camera.distance)
	Z.Wait(0.6)
	Near(20, M.camera.distance, "back where it stood")
	count, sum, most, least, first, last = Z.Zooms(before + 1)
	True(count >= 50, "a glide back as well: " .. count)
	Near(-2, sum)
	True(most < 0, "every step inward")
	True(least > -0.06, "and none a jump: " .. least)
	True(last - dismountedAt > 0.95 and last - dismountedAt < 1.05)
	Equal(nil, Z.Kept().foot, "on foot the camera is the game's to keep")
	Equal(nil, Z.Kept().ride)
	Equal(nil, Z.Kept().pct)
	Equal("on, 10%; not mounted; the camera is at 20.0; the last glide was to 20.0 and ended at 20.0; glides out 1, back 1 this session.", Z.Status())

	-- And again, as often as the player mounts: it does not creep.
	for round = 1, 4 do
		M.Mount(true)
		Z.Wait(1.2)
		Near(22, M.camera.distance, "out, round " .. round)
		M.Mount(false)
		Z.Wait(1.2)
		Near(20, M.camera.distance, "back, round " .. round)
	end
	Equal(10, ns.db.mountZoomPercent, "and the percent is what it was")
	Equal(0, #ns.GetProblems())
	Equal(0, #M.blocked)
end)

Test("the percent set for the mount is a percent of the camera on foot", function()
	local ns = Z.Play({ mountZoom = true, mountZoomPercent = 25 })
	M.Mount(true)
	Z.Wait(1.2)
	Near(25, M.camera.distance, "a quarter of twenty on top")
	Equal("on, 25%; mounted; the camera on foot stood at 20.0; for the mount it was sent to 25.0; the camera is at 25.0; the last glide was to 25.0 and ended at 25.0; glides out 1, back 0 this session.", Z.Status())
	M.Mount(false)
	Z.Wait(1.2)
	Near(20, M.camera.distance)
	-- The player chooses another camera on foot: the mount's goes with it.
	M.CameraTo(8)
	ns.db.mountZoomPercent = 50
	M.Mount(true)
	Z.Wait(1.2)
	Near(12, M.camera.distance)
	M.Mount(false)
	Z.Wait(1.2)
	Near(8, M.camera.distance)
	ns.db.mountZoomPercent = 1
	M.Mount(true)
	Z.Wait(1.2)
	Near(8.08, M.camera.distance)
	M.Mount(false)
	Z.Wait(1.2)
	Near(8, M.camera.distance)
	-- A camera inside the head has nothing to take a percent of.
	M.CameraTo(0)
	local before = #M.camera.calls
	M.Mount(true)
	Z.Wait(1.2)
	M.Mount(false)
	Z.Wait(1.2)
	Equal(before, #M.camera.calls)
	Equal(nil, Z.Kept().foot)
	Equal(0, #ns.GetProblems())
end)

Test("the camera on foot is where the mount's camera returns, whatever was done to it on the mount", function()
	-- "It doesn't remember where my camera was. The baseline should be off-mount."
	local ns = Z.Play()
	M.camera.farthest = 60
	M.Mount(true)
	Z.Wait(1.2)
	Near(22, M.camera.distance)
	-- The player pushes the camera out on the mount, and dismounts.
	M.CameraTo(30)
	M.Mount(false)
	Z.Wait(1.2)
	Near(20, M.camera.distance, "back to the camera on foot, not to eight short of where it was left")
	-- And pulled in on the mount, closer than it stood on foot: it comes out again to the foot's.
	M.Mount(true)
	Z.Wait(1.2)
	M.CameraTo(12)
	M.Mount(false)
	Z.Wait(1.2)
	Near(20, M.camera.distance)
	Equal(nil, Z.Kept().foot)
	Equal(0, #ns.GetProblems())
end)

Test("a camera the player chooses by hand on the mount is the mount's camera from then on, as a percent of the one on foot", function()
	-- "it should remember both that position, and the on-mount position every time, relative to
	-- off mount ... I want to choose my off mount camera, and my mount camera and have it
	-- remember perfectly."
	local ns = Z.Play()
	M.camera.farthest = 60
	M.Mount(true)
	Z.Wait(1.2)
	M.CameraTo(23.7)
	M.Mount(false)
	Z.Wait(1.2)
	Near(20, M.camera.distance)
	Near(18.5, ns.db.mountZoomPercent, "23.7 is 18.5 percent further than 20")
	M.Mount(true)
	Z.Wait(1.2)
	Near(23.7, M.camera.distance, "the next mount has it exactly")
	Equal("on, 18.5%; mounted; the camera on foot stood at 20.0; for the mount it was sent to 23.7; the camera is at 23.7; the last glide was to 23.7 and ended at 23.7; the percent was last taken from the camera on a mount: 18.5%; glides out 2, back 1 this session.", Z.Status())
	M.Mount(false)
	Z.Wait(1.2)
	Near(20, M.camera.distance)
	Near(18.5, ns.db.mountZoomPercent, "a mount on which nothing was touched changes nothing")

	-- Relative to the camera on foot: the player moves that one, and the mount's goes with it.
	M.CameraTo(10)
	M.Mount(true)
	Z.Wait(1.2)
	Near(11.85, M.camera.distance)
	-- Pulled in a little on the mount: less of a percent.
	M.CameraTo(10.5)
	M.Mount(false)
	Z.Wait(1.2)
	Near(10, M.camera.distance)
	Near(5, ns.db.mountZoomPercent)
	-- Pulled in to where it stands on foot, or closer: a look around, not a camera for the mount.
	for _, looked in ipairs({ 10, 6, 0, 10.05 }) do
		M.Mount(true)
		Z.Wait(1.2)
		Near(10.5, M.camera.distance)
		M.CameraTo(looked)
		M.Mount(false)
		Z.Wait(1.2)
		Near(10, M.camera.distance, "back to the foot's from " .. looked)
		Near(5, ns.db.mountZoomPercent, "the percent stays after a look from " .. looked)
	end
	-- Pushed out past what the slider goes to: as far as the slider goes.
	M.Mount(true)
	Z.Wait(1.2)
	M.CameraTo(45)
	M.Mount(false)
	Z.Wait(1.2)
	Equal(100, ns.db.mountZoomPercent)
	M.Mount(true)
	Z.Wait(1.2)
	Near(20, M.camera.distance, "double the camera on foot")
	M.Mount(false)
	Z.Wait(1.2)
	-- A touch too small to be a hand's is not taken for one.
	ns.db.mountZoomPercent = 10
	M.Mount(true)
	Z.Wait(1.2)
	Near(11, M.camera.distance)
	M.CameraTo(11.05)
	M.Mount(false)
	Z.Wait(1.2)
	Equal(10, ns.db.mountZoomPercent)
	Near(10, M.camera.distance)
	-- A camera on foot as good as inside the head has no percent to be taken of.
	M.CameraTo(0.3)
	M.Mount(true)
	Z.Wait(1.2)
	M.CameraTo(5)
	M.Mount(false)
	Z.Wait(1.2)
	Equal(10, ns.db.mountZoomPercent)
	Near(0.3, M.camera.distance)
	M.CameraTo(10)
	-- The switch unticked on a mount keeps nothing of what was done to the camera up there.
	ns.db.mountZoomPercent = 10
	M.Mount(true)
	Z.Wait(1.2)
	M.CameraTo(14)
	ns.db.mountZoom = false
	ns.Refresh()
	Z.Wait(1.2)
	Near(10, M.camera.distance)
	Equal(10, ns.db.mountZoomPercent)
	Equal(0, #ns.GetProblems())
end)

Test("the slider's percent on a mount is of the camera on foot, wherever the camera was pushed to meanwhile", function()
	-- "Wherever I set the zoom out on mount slider to, should be relative to the off mount camera setting"
	local ns = Z.Play()
	M.Mount(true)
	Z.Wait(1.2)
	Near(22, M.camera.distance)
	M.CameraTo(27)
	ns.db.mountZoomPercent = 20
	ns.Refresh()
	Z.Wait(1.2)
	Near(24, M.camera.distance, "a fifth further than the twenty on foot, not a fifth on top of where it was pushed")
	M.Mount(false)
	Z.Wait(1.2)
	Near(20, M.camera.distance)
	Equal(20, ns.db.mountZoomPercent, "the slider's word stands: the camera was where the slider put it")
	Equal(0, #ns.GetProblems())
end)

Test("a hand on the wheel in the middle of a glide does not change where the mount zoom's glide ends", function()
	local ns = Z.Play()
	M.Mount(true)
	Z.Wait(0.5)
	M.CameraTo(M.camera.distance + 3)
	Z.Wait(2)
	Z.At(22, "pushed further out on the way out")
	M.Mount(false)
	Z.Wait(0.3)
	M.CameraTo(M.camera.distance + 2)
	Z.Wait(2)
	Z.At(20, "pushed out again on the way back")
	M.Mount(true)
	Z.Wait(0.5)
	M.CameraTo(M.camera.distance - 1.5)
	Z.Wait(2)
	Z.At(22, "pulled in on the way out")
	M.Mount(false)
	Z.Wait(0.4)
	M.CameraTo(M.camera.distance - 3)
	Z.Wait(2)
	Z.At(20, "pulled in on the way back")
	Equal(10, ns.db.mountZoomPercent, "and a hand on the way is not a camera chosen for the mount")
	-- With a camera that goes less far than it is asked to, on top of the hand: what is left
	-- over at the end of the glide is put right at once, by what the camera was seen to go for
	-- what it was asked, and not in a dozen pushes that each fall short.
	M.camera.scale = 0.4
	M.Mount(true)
	Z.Wait(0.5)
	M.CameraTo(M.camera.distance - 1.5)
	Z.Wait(0.52)
	True(math.abs(M.camera.distance - 22) > 1, "the glide's second is over and the camera well short: " .. M.camera.distance)
	Z.Wait(0.2)
	Z.At(22, "and a moment later it is there")
	M.Mount(false)
	Z.Wait(0.4)
	M.CameraTo(M.camera.distance + 2.5)
	Z.Wait(0.9)
	Z.At(20, "the same on the way back")
	Equal(0, #ns.GetProblems())
end)

Test("a camera that never comes to rest is left alone by the mount zoom after three seconds", function()
	-- Something else keeps moving it (a key held down, another addon): the glide is not the
	-- only hand on the camera, and it does not wait for ever.
	local ns = Z.Play()
	M.Mount(true)
	for _ = 1, 180 do
		M.Advance(1 / 60)
		M.CameraTo(M.camera.distance + 0.01)
	end
	Equal(nil, Z.Kept().ride, "three seconds on, still waiting for it to stand still")
	for _ = 1, 90 do
		M.Advance(1 / 60)
		M.CameraTo(M.camera.distance + 0.01)
	end
	True(Z.Kept().ride ~= nil, "and then it is taken as it is")
	local asked = #M.camera.calls
	for _ = 1, 120 do
		M.Advance(1 / 60)
		M.CameraTo(M.camera.distance + 0.01)
	end
	Equal(asked, #M.camera.calls, "and left alone")
	M.Mount(false)
	Z.Wait(1.5)
	Z.At(20, "the camera on foot is returned to all the same")
	Equal(0, #ns.GetProblems())
end)

Test("a camera at its farthest stays there on a mount, and the camera on foot is returned to all the same", function()
	local ns = Z.Play()
	M.CameraTo(39)
	M.Mount(true)
	Z.Wait(0.5)
	False(Z.Status():find("no further than", 1, true), "on its way, nothing is said yet")
	Z.Wait(1.5)
	Equal(39, M.camera.distance, "the game lets it no further")
	local asked = #M.camera.calls
	True(asked < 80, "and it is not asked for ever: " .. asked)
	Z.Wait(3)
	Equal(asked, #M.camera.calls, "left where the game holds it")
	-- From the saddle that looks like a zoom that does nothing, so /pug status says what it is.
	Equal("on, 10%; mounted; the camera on foot stood at 39.0; for the mount it was sent to 42.9; the game let it no further than 39.0: a camera at its farthest goes no further (the game's own setting Max Camera Distance); the camera is at 39.0; the last glide was to 42.9 and ended at 39.0; glides out 1, back 0 this session.", Z.Status())
	M.Mount(false)
	Z.Wait(1.2)
	Equal(39, M.camera.distance)
	Equal(10, ns.db.mountZoomPercent, "a camera the game held back is not one the player chose")
	Equal(nil, Z.Kept().foot)
	-- Nearly at its farthest: out as far as it goes, and back to where it stood.
	M.CameraTo(38)
	M.Mount(true)
	Z.Wait(2)
	Equal(39, M.camera.distance)
	M.Mount(false)
	Z.Wait(1.2)
	Near(38, M.camera.distance)
	Equal(10, ns.db.mountZoomPercent)
	-- Round after round, a player at the farthest keeps the camera they chose.
	M.CameraTo(39)
	for _ = 1, 3 do
		M.Mount(true)
		Z.Wait(2)
		M.Mount(false)
		Z.Wait(1.2)
	end
	Equal(39, M.camera.distance)
	Equal(0, #ns.GetProblems())
end)

Test("dismounting half way out, or mounting half way back, loses nothing of the mount zoom", function()
	local ns = Z.Play()
	M.Mount(true)
	Z.Wait(0.5)
	local half = M.camera.distance
	True(half > 20.6 and half < 21.4)
	M.Mount(false)
	Z.Wait(1.2)
	Near(20, M.camera.distance, "back to where it stood on foot")
	Equal(nil, Z.Kept().foot)
	Equal(10, ns.db.mountZoomPercent, "half a way is not a camera the player chose")

	M.Mount(true)
	Z.Wait(1.2)
	Near(22, M.camera.distance)
	M.Mount(false)
	Z.Wait(0.5)
	True(M.camera.distance > 20.6 and M.camera.distance < 21.4)
	M.Mount(true)
	Z.Wait(1.2)
	Near(22, M.camera.distance, "a tenth of the twenty it stood at on foot, not of where it was caught")
	Near(20, Z.Kept().foot)
	M.Mount(false)
	Z.Wait(1.2)
	Near(20, M.camera.distance)
	-- The game says "mounted" again while the camera is on its way: the glide is not begun anew.
	M.Mount(true)
	Z.Wait(0.5)
	M.Fire("PLAYER_MOUNT_DISPLAY_CHANGED")
	ns.Refresh()
	Z.Wait(0.55)
	Near(22, M.camera.distance, "there in its second, not in a second from the event")
	-- Nor the way back.
	M.Mount(false)
	Z.Wait(0.5)
	M.Fire("PLAYER_MOUNT_DISPLAY_CHANGED")
	ns.Refresh()
	Z.Wait(0.55)
	Near(20, M.camera.distance)
	Equal(0, #ns.GetProblems())
end)

Test("a reload on a mount keeps both cameras of the mount zoom", function()
	-- A reload while mounted: the camera stands at the mount's place and the character's file
	-- knows where it stood on foot.
	M.CameraTo(22)
	M.mounted = true
	local ns = Z.Login(nil, { foot = 20, ride = 22, pct = 10 })
	M.Advance(0.5)
	M.Advance(2)
	Equal(0, #M.camera.calls, "still mounted: nothing to do")
	Equal(22, M.camera.distance)
	M.Mount(false)
	Z.Wait(1.2)
	Near(20, M.camera.distance, "and at the dismount it goes back to the foot's")
	Equal(0, #ns.GetProblems())
end)

Test("a camera chosen by hand on a mount before a reload is still the player's after it", function()
	M.CameraTo(27)
	M.mounted = true
	local ns = Z.Login(nil, { foot = 20, ride = 22, pct = 10 })
	M.Advance(0.5)
	M.Advance(2)
	Equal(0, #M.camera.calls, "it is not pulled back to where the slider had it")
	Equal(27, M.camera.distance)
	M.Mount(false)
	Z.Wait(1.2)
	Near(20, M.camera.distance)
	Near(35, ns.db.mountZoomPercent, "and the dismount takes it for the mount's camera")
	Equal(0, #ns.GetProblems())
end)

Test("logged out on a mount and back on foot: the mount zoom puts the camera where it stood on foot, once it has settled", function()
	M.CameraTo(22)
	local ns = Z.Login(nil, { foot = 20, ride = 22, pct = 10 })
	Z.Wait(0.9)
	Equal(0, #M.camera.calls, "the camera is given a moment after a loading screen")
	Z.Wait(1.3)
	Near(20, M.camera.distance)
	Equal(nil, Z.Kept().foot)
	Equal(nil, Z.Kept().ride)
	Equal(0, #ns.GetProblems())
end)

Test("a camera found somewhere else after a loading screen is not taken for the mount's", function()
	-- Where the game puts the camera after a loading screen is its own business.
	M.CameraTo(31)
	local ns = Z.Login(nil, { foot = 20, ride = 22, pct = 10 })
	Z.Wait(2.5)
	Near(20, M.camera.distance)
	Equal(10, ns.db.mountZoomPercent)
	Equal(0, #ns.GetProblems())
end)

Test("what 0.3.26 kept for the mount zoom, an amount and where the camera had been, still brings the camera back", function()
	M.CameraTo(22)
	local ns = Z.Login(nil, { out = 2, from = 20 })
	Z.Wait(2.5)
	Near(20, M.camera.distance, "on foot: back to where it had been")
	Equal(nil, Z.Kept().out, "and the old words are gone from the file")
	Equal(nil, Z.Kept().from)
	Equal(nil, Z.Kept().foot)
	Equal(0, #ns.GetProblems())
end)

Test("what 0.3.26 kept for the mount zoom is the camera on foot for a player still mounted", function()
	M.CameraTo(22)
	M.mounted = true
	local ns = Z.Login(nil, { out = 2, from = 20 })
	Z.Wait(2.5)
	Equal(22, M.camera.distance, "where the mount's camera belongs already")
	Near(20, Z.Kept().foot)
	M.Mount(false)
	Z.Wait(1.2)
	Near(20, M.camera.distance)
	Equal(0, #ns.GetProblems())
end)

Test("logging in on a mount with nothing kept moves the camera out after a moment", function()
	M.mounted = true
	local ns = Z.Login()
	Z.Wait(0.9)
	Equal(0, #M.camera.calls)
	Z.Wait(1.3)
	Near(22, M.camera.distance)
	-- A later loading screen on the same mount changes nothing.
	local calls = #M.camera.calls
	M.Fire("PLAYER_ENTERING_WORLD")
	Z.Wait(2)
	Equal(calls, #M.camera.calls)
	Equal(0, #ns.GetProblems())
end)

Test("a mount announced while the loading screen is still up is not measured until the camera stands", function()
	-- A character that logs in mounted: the game may say "mounted" before it has put the camera
	-- where it keeps it, and a tenth of a wrong distance would be the wrong tenth.
	M.mounted = true
	M.CameraTo(5)
	local ns = Z.Login()
	M.Fire("PLAYER_MOUNT_DISPLAY_CHANGED")
	Z.Wait(0.5)
	Equal(0, #M.camera.calls, "not a step on a camera that is not in place yet")
	M.CameraTo(20)
	Z.Wait(0.4)
	Equal(0, #M.camera.calls)
	Z.Wait(1.3)
	Near(22, M.camera.distance, "a tenth of where the game put it")
	Near(20, Z.Kept().foot)
	-- The same after a loading screen in the middle of play.
	M.Mount(false)
	Z.Wait(1.2)
	Near(20, M.camera.distance)
	M.Fire("PLAYER_ENTERING_WORLD")
	M.CameraTo(5)
	M.Mount(true)
	Z.Wait(0.5)
	Equal(5, M.camera.distance)
	M.CameraTo(20)
	Z.Wait(1.8)
	Near(22, M.camera.distance)
	Equal(0, #ns.GetProblems())
end)

Test("what the character's file says of the mount zoom is not believed blindly", function()
	for _, kept in ipairs({
		{ foot = "far" }, { foot = -3 }, { foot = 1e9 }, { foot = 0 / 0 }, "nonsense", { ride = 22 }, { pct = 10 },
		{ ride = 22, pct = 10 }, { out = "far", from = 20 }, { out = 2 }, { out = 2, from = -3 }, { out = 1e9, from = 20 },
		{ out = -2, from = 20 }, { out = 0 / 0, from = 20 }, { out = 2, from = 0 / 0 }, { from = 20 }, { out = 0, from = 20 },
	}) do
		M.camera.calls = {}
		M.CameraTo(22)
		local ns = Z.Login(nil, kept)
		Z.Wait(2.5)
		Equal(0, #M.camera.calls, "a file like that says nothing of a camera")
		Equal(22, M.camera.distance)
		Equal(nil, Z.Kept().foot)
		Equal(nil, Z.Kept().ride)
		Equal(nil, Z.Kept().pct)
		Equal(0, #ns.GetProblems())
		-- The next login starts over (this one's frames are still there: they get no more events).
		for _, frame in ipairs(M.frames) do
			frame.events, frame.scripts = {}, {}
		end
		M.timers = {}
	end
	-- Where the camera stood on foot is believed; nonsense beside it is not.
	M.CameraTo(22)
	local ns = Z.Login(nil, { foot = 20, ride = "there", pct = -5, was = "here" })
	Z.Wait(2.5)
	Near(20, M.camera.distance)
	Equal(20, Z.Kept().was, "and where it was put back to is kept for the next mount")
	Equal(0, #ns.GetProblems())
	for _, frame in ipairs(M.frames) do
		frame.events, frame.scripts = {}, {}
	end
	M.timers = {}
	-- Nonsense for where it was put back to is not reckoned with at the next mount.
	M.CameraTo(20)
	ns = Z.Play(nil, { was = "here" })
	Equal(nil, Z.Kept().was)
	M.Mount(true)
	Z.Wait(1.2)
	Near(22, M.camera.distance)
	Z.NoProblems(ns)
end)

Test("a camera on foot that nobody touched is the same camera at the next mount, to the hair", function()
	-- A glide ends within a hair of where it was sent. If the next mount measured from there,
	-- the camera on foot would wander by that hair a mount: "remember perfectly" is not that.
	local ns = Z.Play()
	M.Mount(true)
	Z.Wait(1.2)
	M.Mount(false)
	Z.Wait(1.2)
	Equal(20, Z.Kept().was, "where it was put back to")
	-- The camera a hair off, as a glide may leave it (or the game, writing it down at a logout).
	M.CameraTo(20.004)
	M.Mount(true)
	Z.Wait(1.2)
	Equal(20, Z.Kept().foot, "is the camera it was")
	Near(22, M.camera.distance)
	M.Mount(false)
	Z.Wait(1.2)
	Near(20, M.camera.distance)
	-- Moved by the player, by however little that can be seen, it is the camera it is.
	M.CameraTo(20.3)
	M.Mount(true)
	Z.Wait(1.2)
	Equal(20.3, Z.Kept().foot)
	Near(22.33, M.camera.distance)
	M.Mount(false)
	Z.Wait(1.2)
	Near(20.3, M.camera.distance)
	Equal(20.3, Z.Kept().was)
	Equal(0, #ns.GetProblems())
end)

Test("the switch and the percent of the mount zoom are followed at once on a mount", function()
	local ns = Z.Play()
	M.Mount(true)
	Z.Wait(1.2)
	Near(22, M.camera.distance)
	ns.db.mountZoom = false
	ns.Refresh()
	Z.Wait(1.2)
	Near(20, M.camera.distance, "unticked: back at once")
	ns.db.mountZoom = true
	ns.Refresh()
	Z.Wait(1.2)
	Near(22, M.camera.distance, "ticked: out at once")
	ns.db.mountZoomPercent = 20
	ns.Refresh()
	Z.Wait(1.2)
	Near(24, M.camera.distance, "a percent of where it stood on foot")
	ns.db.mountZoomPercent = 5
	ns.Refresh()
	Z.Wait(1.2)
	Near(21, M.camera.distance)
	-- A change of settings that is none of the camera's moves nothing.
	local calls = #M.camera.calls
	ns.db.fontSize = 12
	ns.Refresh()
	Z.Wait(1.2)
	Equal(calls, #M.camera.calls)
	-- /pug reset all puts every setting back, this one too.
	SlashCmdList.PUGUNITFRAMES("reset all")
	False(ns.db.mountZoom)
	Z.Wait(1.2)
	Near(20, M.camera.distance)
	M.Mount(false)
	Z.Wait(1.2)
	Near(20, M.camera.distance)
	Equal(0, #ns.GetProblems())
end)

Test("the camera is moved for a mount in a fight as well", function()
	local ns = Z.Play()
	M.Mount(true)
	Z.Wait(1.2)
	M.SetCombat(true)
	M.Mount(false)
	Z.Wait(1.2)
	Near(20, M.camera.distance, "knocked off the mount: the camera comes back")
	Equal(0, #M.blocked)
	M.SetCombat(false)
	Equal(0, #ns.GetProblems())
end)

Test("a game that moves the camera further or less far than it is asked still has both cameras of the mount zoom exactly", function()
	-- Nothing documents how far the camera goes for an amount. 0.3.26 counted on its being the
	-- amount, both ways; where it is not, the camera did not come back to where it had been.
	for _, scale in ipairs({ 1.3, 0.7, 0.4, 1.8, function(distance) return 0.5 + distance / 40 end, function(distance) return 1.6 - distance / 40 end }) do
		M.camera.scale = scale
		M.CameraTo(20)
		local ns = Z.Play()
		local label = type(scale) == "number" and ("for an amount of one the camera goes " .. scale) or "the camera goes further the further out it is, or the other way round"
		-- Mount after mount: what one glide leaves over, a hair, is not where the next begins.
		local pushes = 0
		for round = 1, 12 do
			local asked = #M.camera.calls
			M.Mount(true)
			local furthest = 0
			for _ = 1, 61 do
				M.Advance(1 / 60)
				furthest = math.max(furthest, M.camera.distance)
			end
			True(furthest < 22.05, label .. ": the glide does not shoot past where it is going: " .. furthest)
			local _, _, _, least = Z.Zooms(asked + 1)
			True(least >= 0, label .. ": and takes no step back on the way out: " .. least)
			asked = #M.camera.calls
			Z.Wait(3)
			pushes = math.max(pushes, #M.camera.calls - asked)
			Z.At(22, label .. ", out, round " .. round)
			M.Mount(false)
			Z.Wait(4)
			Z.At(20, label .. ", back, round " .. round)
		end
		True(pushes <= 2, label .. ": put right in a push or two after the glide, not in a dozen: " .. pushes)
		Equal(10, ns.db.mountZoomPercent, "and none of it is taken for a hand on the wheel")
		Equal(nil, Z.Kept().foot)
		Z.NoProblems(ns)
		for _, frame in ipairs(M.frames) do
			frame.events, frame.scripts = {}, {}
		end
		M.timers = {}
		PugUnitFramesCharDB = nil
	end
end)

Test("a camera that takes its time to get where it is sent still has both cameras of the mount zoom exactly", function()
	for _, camera in ipairs({
		{ speed = 20, says = "is" }, { speed = 20, says = "going" }, { speed = 4, says = "is" }, { speed = 4, says = "going" },
		{ speed = 20, says = "is", scale = 1.3 }, { speed = 6, says = "is", scale = 0.7 },
		{ speed = 1, says = "is" }, { speed = 1.5, says = "is", scale = 1.6 }, { speed = 2, says = "going", scale = 0.5 },
	}) do
		M.camera.speed, M.camera.says, M.camera.scale = camera.speed, camera.says, camera.scale or 1
		M.CameraTo(20)
		local ns = Z.Play()
		local label = ("a camera that closes in at %s a second, says where it %s, scale %s"):format(tostring(camera.speed), camera.says == "is" and "is" or "is going", tostring(camera.scale or 1))
		for round = 1, 2 do
			M.Mount(true)
			local furthest = 0
			for _ = 1, 360 do
				M.Advance(1 / 60)
				furthest = math.max(furthest, M.camera.distance)
			end
			Z.At(22, label .. ", out, round " .. round)
			True(furthest < 22.05, label .. ": it does not shoot past: " .. furthest)
			M.Mount(false)
			local nearest = math.huge
			for _ = 1, 360 do
				M.Advance(1 / 60)
				nearest = math.min(nearest, M.camera.distance)
			end
			Z.At(20, label .. ", back, round " .. round)
			True(nearest > 19.95, label .. ": nor on the way back: " .. nearest)
		end
		Equal(10, ns.db.mountZoomPercent)
		Z.NoProblems(ns)
		for _, frame in ipairs(M.frames) do
			frame.events, frame.scripts = {}, {}
		end
		M.timers = {}
		PugUnitFramesCharDB = nil
	end
end)

Test("a game that does not say how far away the camera is leaves the mount zoom idle, and /pug status says so", function()
	GetCameraZoom = nil
	local ns = Z.Play()
	M.Mount(true)
	Z.Wait(1.2)
	ns.Refresh()
	M.Mount(false)
	Z.Wait(1.2)
	Equal(0, #M.camera.calls, "without a measure there is no place to come back to")
	Equal("the game does not say here how far away the camera is, and without that there is no place to send it back to.", Z.Status())
	Equal(0, #ns.GetProblems())
end)

Test("a game that answers nothing for the camera's distance for a while makes the mount zoom wait, not guess", function()
	local real = GetCameraZoom
	GetCameraZoom = function() return nil end
	local ns = Z.Play()
	M.Mount(true)
	Z.Wait(1.2)
	Equal(0, #M.camera.calls)
	Equal(nil, Z.Kept().foot, "nothing is kept that was not measured")
	True(Z.Status():find("the game does not say just now how far away the camera is", 1, true))
	-- It answers again: the next look finds the camera on foot where it is.
	GetCameraZoom = real
	ns.Refresh()
	Z.Wait(1.2)
	Near(22, M.camera.distance)
	-- And falls silent in the middle of the way back: the glide waits for it.
	M.Mount(false)
	Z.Wait(0.3)
	local reached = M.camera.distance
	GetCameraZoom = function() return nil end
	Z.Wait(0.5)
	Equal(reached, M.camera.distance)
	GetCameraZoom = real
	Z.Wait(2)
	Near(20, M.camera.distance)
	Equal(0, #ns.GetProblems())
end)

Test("a game without the zoom leaves the mount zoom idle, and /pug status says so", function()
	CameraZoomOut = nil
	local ns = Z.Play()
	M.Mount(true)
	Z.Wait(1.2)
	ns.Refresh()
	M.Mount(false)
	Z.Wait(1.2)
	Equal(0, #M.camera.calls)
	Equal("the game has no way here for an addon to zoom the camera.", Z.Status())
	Equal(0, #ns.GetProblems())
end)

Test("a game that cannot be asked about a mount leaves the mount zoom idle, and /pug status says so", function()
	IsMounted = nil
	local ns = Z.Play()
	M.Fire("PLAYER_MOUNT_DISPLAY_CHANGED")
	Z.Wait(2.5)
	ns.Refresh()
	Equal(0, #M.camera.calls)
	Equal("the game cannot be asked here whether you are mounted.", Z.Status())
	Equal(0, #ns.GetProblems())
end)

Test("a zoom that raises an error is reported once and ends the mount zoom for the session", function()
	local ns = Z.Play()
	M.camera.fails = true
	M.Mount(true)
	Z.Wait(1.2)
	Equal(1, #ns.GetProblems(), "said once")
	Equal(1, ns.GetProblems()[1].count, "not once a frame")
	True(ns.GetProblems()[1].text:find("the camera cannot be moved", 1, true))
	Equal(1, #M.luaErrors, "and handed to the game's own handler")
	True(Z.Status():find("stopped for this session: an error, which is on record below", 1, true))
	M.luaErrors = {} -- expected in this scenario
	-- Nothing more is asked of the camera, whatever happens.
	M.camera.fails = false
	M.Mount(false)
	Z.Wait(1.2)
	M.Mount(true)
	ns.Refresh()
	Z.Wait(1.2)
	Equal(0, #M.camera.calls)
	Equal(1, #ns.GetProblems())
end)

Test("a zoom the game refuses is asked for once, not every frame, and ends the mount zoom for the session", function()
	local ns = Z.Play()
	M.camera.refused = true
	M.Mount(true)
	Z.Wait(1.2)
	Equal(1, #M.blocked, "one call refused, and no more asked")
	Equal(20, M.camera.distance)
	Equal(1, #ns.GetProblems())
	True(ns.GetProblems()[1].text:find("The game refused to let Pug Unit Frames call", 1, true))
	True(Z.Status():find("stopped for this session: the game refused to let an addon zoom the camera", 1, true))
	Equal(nil, Z.Kept().ride, "the camera never came to the mount's place")
	M.camera.refused = false
	M.Mount(false)
	Z.Wait(1.2)
	Equal(0, #M.camera.calls)
end)

Test("a refusal that has nothing to do with the camera leaves the mount zoom alone", function()
	local ns = Z.Play()
	M.Fire("ADDON_ACTION_BLOCKED", "PugUnitFrames", "Frame:SetPoint()")
	M.Fire("ADDON_ACTION_FORBIDDEN", "SomeoneElse", "UNKNOWN()")
	M.Mount(true)
	Z.Wait(0.5)
	M.Fire("ADDON_ACTION_FORBIDDEN", "SomeoneElse", "UNKNOWN()")
	Z.Wait(0.7)
	Near(22, M.camera.distance, "another addon's refusal in the middle of the glide is not ours")
	False(Z.Status():find("stopped", 1, true))
end)

Test("the options have a Toolbox page with the mount zoom's switch and a slider for its percent", function()
	local ns = Z.Play({})
	local category = ns.Options.toolboxCategory
	True(category, "a page of its own")
	Equal("Toolbox", category.name)
	Equal(ns.Options.category, category.parent, "under the addon's own, as the frames' page is")
	Settings.OpenToCategory(category:GetID())
	local page = ns.Options.pages.toolbox
	True(page.panel:IsShown())
	Z.NoProblems(ns)
	Equal("Zoom out while mounted, Zoom out by", table.concat({ page.mountZoom.Text:GetText(), page.mountZoomPercent.regions[1]:GetText() }, ", "))
	Equal("On a mount the camera stands further out than your camera on foot by this percent. Mounting and dismounting glide between the two, and each is remembered exactly. Zoom by hand while mounted and that becomes the percent. A camera already as far out as the game allows goes no further (the game's setting: Max Camera Distance).", page.note:GetText())

	-- The switch, and under it the slider that belongs to it.
	local box = page.mountZoom
	Equal("Camera", page.panel.regions[2]:GetText(), "under a heading of what they are about")
	True(box.anchors[1][5] > page.mountZoomPercent.anchors[1][5], "the switch first")
	True(page.mountZoomPercent.anchors[1][5] > page.note.anchors[1][5], "the note last")
	False(box:GetChecked(), "unticked as it starts")
	box:SetChecked(true)
	box:Click()
	True(ns.db.mountZoom)

	-- The slider: the game's own, from one to a hundred in ones, with the value after it.
	local slider = page.mountZoomPercent.slider
	True(slider, "a slider")
	Equal("1 100", table.concat({ slider.Slider:GetMinMaxValues() }, " "))
	Equal(1, slider.Slider:GetValueStep())
	Equal(10, slider.Slider:GetValue())
	True(slider.RightText:IsShown())
	Equal("10%", slider.RightText:GetText())
	-- Its steppers, one percent a click.
	slider.Forward:Click()
	Equal(11, ns.db.mountZoomPercent)
	Equal("11%", slider.RightText:GetText())
	slider.Back:Click()
	slider.Back:Click()
	Equal(9, ns.db.mountZoomPercent)
	-- Dragged: onto a whole percent, and never past the ends.
	M.Drag(slider.Slider, 25.4)
	Equal(25, ns.db.mountZoomPercent)
	Equal("25%", slider.RightText:GetText())
	slider.Slider:SetValue(30.6)
	Equal(31, ns.db.mountZoomPercent, "a place between two steps counts as the nearer one")
	Equal("31%", slider.RightText:GetText())
	M.Drag(slider.Slider, 500)
	Equal(100, ns.db.mountZoomPercent)
	M.Drag(slider.Slider, -3)
	Equal(1, ns.db.mountZoomPercent)
	Equal("1%", slider.RightText:GetText())

	-- On a mount the camera follows the slider, so the percent can be chosen by eye.
	M.Mount(true)
	Z.Wait(1.2)
	Near(20.2, M.camera.distance)
	M.Drag(slider.Slider, 10)
	Z.Wait(1.2)
	Near(22, M.camera.distance)
	-- And the slider follows the camera: a percent taken from the camera on the mount shows at
	-- once, as the nearest whole one, and is kept as it is.
	M.CameraTo(23.7)
	M.Mount(false)
	Z.Wait(1.2)
	Near(18.5, ns.db.mountZoomPercent)
	Equal("19%", slider.RightText:GetText())
	Near(18.5, slider.Slider:GetValue())
	ns.Options.Sync()
	Near(18.5, ns.db.mountZoomPercent, "showing it does not round it")
	-- A click on a stepper goes to a whole percent from there.
	slider.Back:Click()
	Equal(18, ns.db.mountZoomPercent)
	Equal("18%", slider.RightText:GetText())
	M.Mount(true)
	Z.Wait(1.2)
	Near(23.6, M.camera.distance)
	box:SetChecked(false)
	box:Click()
	Z.Wait(1.2)
	Near(20, M.camera.distance, "and unticking brings it back")

	-- Settings that change elsewhere (another profile) show on the page.
	ns.db.mountZoomPercent, ns.db.mountZoom = 40, true
	ns.Options.Sync()
	Equal(40, slider.Slider:GetValue())
	Equal("40%", slider.RightText:GetText())
	True(box:GetChecked())
	Equal(40, ns.db.mountZoomPercent, "showing a value does not set it")
	Equal(0, #ns.GetProblems())
end)

Test("a game without the slider with steppers gets - and + for the mount zoom's percent", function()
	MinimalSliderWithSteppersMixin = nil
	local ns = Z.Play({})
	Settings.OpenToCategory(ns.Options.toolboxCategory:GetID())
	local row = ns.Options.pages.toolbox.mountZoomPercent
	Equal(nil, row.slider)
	Equal("Zoom out by", row.regions[1]:GetText())
	Equal("10%", row.regions[2]:GetText())
	row.children[2]:Click()
	Equal(11, ns.db.mountZoomPercent)
	Equal("11%", row.regions[2]:GetText())
	row.children[1]:Click()
	row.children[1]:Click()
	Equal(9, ns.db.mountZoomPercent)
	ns.db.mountZoomPercent = 100
	row.children[2]:Click()
	Equal(100, ns.db.mountZoomPercent, "no further than a hundred")
	-- A percent taken from the camera is shown as the nearest whole one, and stepped from there.
	ns.db.mountZoomPercent = 18.5
	ns.Options.Sync()
	Equal("19%", row.regions[2]:GetText())
	row.children[1]:Click()
	Equal(18, ns.db.mountZoomPercent)
	Equal(0, #ns.GetProblems())
end)

Test("the mount zoom's settings travel with a profile and are checked like the others", function()
	local ns = Z.Play({ mountZoom = true, mountZoomPercent = 18.5 })
	local carried = ns.Profiles.Import(ns.Profiles.Export(ns.db))
	True(carried.mountZoom)
	Near(18.5, carried.mountZoomPercent, "a percent taken from the camera travels as it is")
	local packed = C_EncodingUtil.EncodeBase64(C_EncodingUtil.CompressString(C_EncodingUtil.SerializeCBOR({
		mountZoom = "yes", mountZoomPercent = 500,
	})))
	local odd = ns.Profiles.Import("PUGUF2:" .. packed)
	Equal(false, odd.mountZoom)
	Equal(10, odd.mountZoomPercent)
	-- Settings from before there was a toolbox come in with it switched off.
	local older = ns.Profiles.Import("PUGUF2:" .. C_EncodingUtil.EncodeBase64(C_EncodingUtil.CompressString(C_EncodingUtil.SerializeCBOR({ theme = "night" }))))
	Equal("night", older.theme)
	Equal(false, older.mountZoom)
	Equal(10, older.mountZoomPercent)
	Equal(0, #ns.GetProblems())
end)

Test("where the toolbox's file is not loaded yet, the mount zoom's page and /pug status say what to do", function()
	-- The game learns of a new file only when it is started: an update in the middle of a
	-- session leaves this one out until then, with every other file already the new one.
	Player()
	PugUnitFramesDB = { schema = 3, profiles = { Default = CopyTable(BENCH) } }
	local ns = {}
	for _, path in ipairs(ADDON_LUA_FILES) do
		if not path:find("Toolbox.lua", 1, true) then
			local chunk = assert(loadstring(ReadFile(path), "@" .. path))
			chunk("PugUnitFrames", ns)
		end
	end
	Equal(nil, ns.Toolbox)
	M.Fire("ADDON_LOADED", "PugUnitFrames")
	M.Fire("PLAYER_LOGIN")
	M.Fire("PLAYER_ENTERING_WORLD")
	M.UpdateUnitWatch()
	ns.Refresh()
	M.Mount(true)
	Z.Wait(2.5)
	Equal(0, #M.camera.calls)
	Equal("not loaded: close the game completely and start it again.", Z.Status())
	Settings.OpenToCategory(ns.Options.toolboxCategory:GetID())
	local page = ns.Options.pages.toolbox
	Equal("not loaded: close the game completely and start it again", page.missing:GetText())
	Equal(nil, page.mountZoom, "and no controls that would do nothing")
	ns.Options.Sync()
	Equal(0, #ns.GetProblems())
end)

Test("any mix of mounting, dismounting, ticking, sliding and a hand on the wheel leaves the camera on foot where the player put it", function()
	local ns = Z.Play()
	M.camera.farthest = 90
	local seed = 20270101
	local function Random(n)
		seed = (seed * 1103515245 + 12345) % 2147483648
		return seed % n + 1
	end
	for round = 1, 40 do
		-- On foot and at rest, the player chooses a camera.
		local foot = 8 + Random(240) / 10
		M.CameraTo(foot)
		for _ = 1, 12 do
			local what = Random(7)
			if what == 1 then
				M.Mount(true)
			elseif what == 2 then
				M.Mount(false)
			elseif what == 3 then
				ns.db.mountZoom = not ns.db.mountZoom
				ns.Refresh()
			elseif what == 4 then
				ns.db.mountZoomPercent = Random(100)
				ns.Refresh()
			elseif what == 5 then
				M.Fire("PLAYER_ENTERING_WORLD")
				Z.Wait(1.1)
			elseif what == 6 and M.mounted and ns.db.mountZoom and Z.Kept().ride then
				-- On the mount, with the camera at rest there: a hand on the wheel, out or in.
				M.CameraTo(foot * (0.6 + Random(150) / 100))
			end
			-- A while, short or long, in frames of uneven length.
			for _ = 1, Random(50) do
				M.Advance(Random(40) / 1000)
			end
		end
		M.Mount(false)
		Z.Wait(4)
		Z.At(foot, "round " .. round)
		Equal(nil, Z.Kept().foot, "round " .. round .. ": nothing kept on foot")
		True(ns.db.mountZoomPercent >= 1 and ns.db.mountZoomPercent <= 100, "round " .. round .. ": a percent the slider has")
		if #ns.GetProblems() > 0 then
			error("round " .. round .. ": " .. ns.GetProblems()[1].text)
		end
	end
	Equal(0, #M.blocked)
end)
