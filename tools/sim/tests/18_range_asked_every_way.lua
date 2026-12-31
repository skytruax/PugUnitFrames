-- Against Blizzard's own interface code: what 0.3.24 changed about the target's range. The
-- highest rank the player knows is the one asked about; a game that has no answer when the unit
-- is named is asked again with none, as Blizzard's own controller bar asks; the frame's own line
-- in /pug status says what its looks found, a fight's among them; and the two new ways of
-- writing a number, on the health and on the power.
--
-- What the simulator answers for a spell's reach says nothing about the game, so the tests
-- answer that themselves. (A look that raises an error is tried in tools/tests alone: this
-- suite counts every error that reaches the game's handler as a failure, a test's own included.)
local ns = PugUnitFrames

local function Tick(seconds)
	A_Admin.AdvanceTime(seconds or 0.5)
end
-- A second, in which a target's frame is looked at again four times.
local function Second()
	for _ = 1, 4 do
		Tick(0.25)
	end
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
end

local function Name(spell)
	return C_Spell.GetSpellName(spell) or tostring(spell)
end

-- Two ranks of Arcane Shot, and Raptor Strike. (Auto Shot is left to the simulator: see
-- 15_shots_and_the_row_above.lua.)
local ARCANE_SHOT, ARCANE_SHOT_2, RAPTOR_STRIKE = 3044, 14281, 2973

test("the game's other questions about a spell's reach can be asked as the addon asks them", function()
	-- Asked of the simulator's own functions, with nothing stood in. The addon only calls what is
	-- there, so one the simulator lacks is passed over here as it would be in the game.
	A_Admin.SetTarget("Hogger", 11, 1, true)
	Tick()
	local reaches = C_Spell.IsSpellInRange(ARCANE_SHOT)
	assertTrue(reaches == nil or type(reaches) == "boolean", "with no unit named: " .. tostring(reaches))
	if C_SpellBook.FindSpellBookSlotForSpell then
		local slot, bank = C_SpellBook.FindSpellBookSlotForSpell(ARCANE_SHOT, true)
		assertTrue(slot == nil or type(slot) == "number", "a place in the book, or none: " .. tostring(slot))
		if slot and C_SpellBook.IsSpellBookItemInRange then
			local byBook = C_SpellBook.IsSpellBookItemInRange(slot, bank, "target")
			assertTrue(byBook == nil or type(byBook) == "boolean")
		end
	end
	if C_ActionBar and C_ActionBar.FindSpellActionButtons then
		local slots = C_ActionBar.FindSpellActionButtons(ARCANE_SHOT)
		assertTrue(slots == nil or type(slots) == "table", "buttons that hold it, or none")
		if slots and slots[1] and C_ActionBar.IsActionInRange then
			local byButton = C_ActionBar.IsActionInRange(slots[1], "target")
			assertTrue(byButton == nil or type(byButton) == "boolean")
		end
	end
	A_Admin.ClearTarget()
	NoProblems()
end)

test("a hunter's highest rank is asked about, a game with no answer for a named unit is asked with none, and the frame says what its looks found", function()
	local realKnown, realReach = C_SpellBook.IsSpellKnown, C_Spell.IsSpellInRange
	local asked, named = {}, 0
	local yards = 20
	C_SpellBook.IsSpellKnown = function(spell)
		return spell == ARCANE_SHOT or spell == ARCANE_SHOT_2 or spell == RAPTOR_STRIKE
	end
	-- A game that answers only where no unit is named.
	C_Spell.IsSpellInRange = function(spell, unit)
		asked[spell] = (asked[spell] or 0) + 1
		if unit ~= nil then
			named = named + 1
			return nil
		elseif spell == ARCANE_SHOT or spell == ARCANE_SHOT_2 then
			return yards >= 8 and yards <= 35
		elseif spell == RAPTOR_STRIKE then
			return yards <= 5
		end
		return nil
	end
	A_Admin.SetPlayerClass(3)
	A_Admin.FireEvent("SPELLS_CHANGED")
	local cfg = ns.db.units.target
	cfg.range = true
	A_Admin.SetTarget("Hogger", 11, 1, true)
	ns.Refresh()
	Tick()
	local frame = PugUnitFrames_target
	assertTrue(frame.active.Range)
	assertAlmostEquals(1, frame.body:GetAlpha(), 0.001, "twenty yards: in bow range")
	assertTrue((asked[ARCANE_SHOT_2] or 0) > 0, "the second rank is the one asked about")
	assertNil(asked[ARCANE_SHOT], "and the first is left alone")
	assertTrue(named > 0, "first with the unit named, as documented")
	yards = 60
	Second()
	assertAlmostEquals(ns.db.farAlpha, frame.body:GetAlpha(), 0.001, "sixty yards: beyond the bow")
	local way = " [" .. ns.L["asked without a unit"] .. "]"
	assertEquals(("Range of target and focus: %s no%s, %s no%s."):format(Name(ARCANE_SHOT_2), way, Name(RAPTOR_STRIKE), way), StatusLine("Range of target and focus"),
		"the line says which way the answers came")

	-- The frame's own line: how it is drawn and why, and that the clock looks at it.
	local line = StatusLine("Fading of the target")
	assertNotNil(line, "the frame's own line")
	local percent = math.floor(ns.db.farAlpha * 100 + 0.5)
	assertNotNil(line:find(("Fading of the target: faded to %d%%, out of reach; looks by the clock: "):format(percent), 1, true), line)
	local looks = tonumber(line:match("looks by the clock: (%d+)"))
	assertTrue(looks >= 4, "looked at by the clock: " .. tostring(looks))
	assertNil(line:find("in the last fight", 1, true), "no fight yet: " .. line)
	assertNil(StatusLine("Fading of the focus"), "the focus's fading is off: no line for it")

	-- A fight, in which the target comes into reach: its looks are counted by what they found.
	A_Admin.SetInCombat(true)
	Second()
	yards = 20
	Second()
	A_Admin.SetInCombat(false)
	Second()
	line = StatusLine("Fading of the target")
	local near, far, open, chosen = line:match("in the last fight: within reach (%d+), out of reach (%d+), nothing could tell (%d+), chosen by the game (%d+)")
	assertNotNil(near, line)
	assertTrue(tonumber(near) >= 3 and tonumber(far) >= 3, "both were seen in the fight: " .. line)
	assertEquals("0", open)
	assertEquals("0", chosen)
	assertNotNil(line:find("Fading of the target: in full, within reach; ", 1, true), line)
	assertTrue(tonumber(line:match("looks by the clock: (%d+)")) > looks, "and the clock has gone on")

	cfg.range = false
	C_SpellBook.IsSpellKnown, C_Spell.IsSpellInRange = realKnown, realReach
	A_Admin.ClearTarget()
	A_Admin.SetPlayerClass(2)
	A_Admin.FireEvent("SPELLS_CHANGED")
	ns.Refresh()
	Tick()
	assertNil(StatusLine("Fading of the target"), "switched off: no line")
	NoProblems()
end)

test("the health and the power number can be written percent first, and the power number short and percent", function()
	local cfg = ns.db.units.player
	local health, power = cfg.healthText, cfg.powerText
	local frame = PugUnitFrames_player
	cfg.healthText, cfg.powerText = "percentShort", "both"
	ns.Refresh()
	Tick()
	NoProblems()
	assertTrue(frame.texts.health:IsShown())
	assertTrue(frame.texts.power:IsShown())
	cfg.powerText = "percentShort"
	ns.Refresh()
	Tick()
	NoProblems()
	-- The options name them.
	Settings.OpenToCategory(ns.Options.framesCategory:GetID())
	Tick()
	local page = ns.Options.pages.frames
	page.tabs.player:Click()
	page.sections.text:Click()
	Tick()
	for _, key in ipairs({ "healthText", "powerText" }) do
		local button = select(1, page.controls[key]:GetChildren())
		assertEquals(ns.L["Percent and short"], button:GetText(), key)
	end
	page.sections.frame:Click()
	HideUIPanel(SettingsPanel)
	cfg.healthText, cfg.powerText = health, power
	ns.Refresh()
	Tick()
	NoProblems()
end)
