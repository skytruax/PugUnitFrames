-- Version 0.3.20 against Blizzard's real code: the row under the player's plate for a hunter,
-- whose hawks the game keeps in totem slots, and the target's and the focus's fading by the reach
-- of the player's own spells. The simulator seals nothing and knows no distances: what the game
-- answers about a slot or a spell is stood in for here, so that what the addon makes of it is
-- drawn on real widgets. (tools/tests has the fights and the sealing.)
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

test("a hunter has the row under the plate, a hawk in the second slot is drawn at its start, and nothing there is clicked", function()
	A_Admin.SetPlayerClass(3)
	local _, class = UnitClass("player")
	assertEquals("HUNTER", class)
	ns.Refresh()
	Tick()
	local frame = PugUnitFrames_player
	local totems = frame.totems
	assertNotNil(totems, "a hunter's frame has the row")
	assertTrue(frame.active.Totems)
	assertTrue(totems.holder:IsVisible())
	assertTrue(frame:IsEventRegistered("PLAYER_TOTEM_UPDATE"))
	-- The same frame was a shaman's earlier in this run, and has the secure buttons a shaman's
	-- slots are clicked by: for a hunter they are put away.
	if totems.clickHolder then
		assertFalse(totems.clickHolder:IsShown(), "what a shaman clicks is put away")
		for slot, click in ipairs(totems.clicks) do
			assertFalse(click:IsVisible(), "slot " .. slot .. " takes no click")
		end
	end
	local faces = totems.buttons
	for slot, face in ipairs(faces) do
		assertAlmostEquals(0, face:GetAlpha(), 0.001, "slot " .. slot .. " is empty")
		assertFalse(face:IsMouseEnabled(), "and lets the mouse through")
	end
	-- The second and the third slot, where the game keeps the hawks, stand first.
	assertAlmostEquals(frame.body:GetLeft(), faces[2]:GetLeft(), 0.01, "slot 2 at the plate's left end")
	assertAlmostEquals(faces[2]:GetRight() + 3, faces[3]:GetLeft(), 0.01, "slot 3 beside it")
	assertAlmostEquals(faces[3]:GetRight() + 3, faces[1]:GetLeft(), 0.01, "then slot 1")
	assertAlmostEquals(faces[1]:GetRight() + 3, faces[4]:GetLeft(), 0.01, "then slot 4")
	assertAlmostEquals(22, faces[2]:GetWidth(), 0.01)
	assertEquals("Totems: 1 empty, 2 empty, 3 empty, 4 empty (GetTotemDuration: -).", StatusLine("GetTotemDuration"))

	-- The simulator cannot call a hawk. The game's answer for the second slot is stood in for,
	-- so that the icon and its sweep are asked of real widgets.
	local real = GetTotemInfo
	local started = GetTime()
	GetTotemInfo = function(slot)
		if slot == 2 then
			return true, "Hawk", started, 18, 132172
		end
		return real(slot)
	end
	frame:GetScript("OnEvent")(frame, "PLAYER_TOTEM_UPDATE")
	assertAlmostEquals(1, faces[2]:GetAlpha(), 0.001, "the hawk's icon")
	assertTrue(faces[2]:IsVisible())
	assertAlmostEquals(0, faces[3]:GetAlpha(), 0.001)
	local _, length = faces[2].cooldown:GetCooldownTimes()
	assertAlmostEquals(18000, length, 1, "its sweep runs for the hawk's eighteen seconds")
	assertEquals("Totems: 1 empty, 2 standing 18s, 3 empty, 4 empty (GetTotemDuration: 2).", StatusLine("GetTotemDuration"))
	GetTotemInfo = real
	frame:GetScript("OnEvent")(frame, "PLAYER_TOTEM_UPDATE")
	assertAlmostEquals(0, faces[2]:GetAlpha(), 0.001, "and it is gone with the hawk")

	A_Admin.SetPlayerClass(2)
	ns.Refresh()
	Tick()
	assertFalse(frame.active.Totems, "a paladin has no row")
	assertFalse(totems.holder:IsShown())
	assertNil(StatusLine("GetTotemDuration"), "and no line about one")
	NoProblems()
end)

-- The player as a mage who knows Fireball and Arcane Intellect, and a game that says how far a
-- spell reaches: `reach` is what it answers, by the spell's number. Put back by the test's end.
local FIREBALL, INTELLECT = 133, 1459
local realKnown, realReach = C_SpellBook.IsSpellKnown, C_Spell.IsSpellInRange
local reach, asked = {}, {}

local function Mage()
	C_SpellBook.IsSpellKnown = function(spell)
		return spell == FIREBALL or spell == INTELLECT
	end
	C_Spell.IsSpellInRange = function(spell, unit)
		asked[#asked + 1] = tostring(spell) .. " " .. tostring(unit)
		return reach[spell]
	end
	A_Admin.SetPlayerClass(8)
	local _, class = UnitClass("player")
	assertEquals("MAGE", class)
	-- The game says so when a player's spells change, and the addon then looks again at which
	-- it knows. (A class does not change in the game; here it just has.)
	A_Admin.FireEvent("SPELLS_CHANGED")
end

local function NoMage()
	C_SpellBook.IsSpellKnown, C_Spell.IsSpellInRange = realKnown, realReach
	A_Admin.SetPlayerClass(2)
	A_Admin.FireEvent("SPELLS_CHANGED")
	ns.Refresh()
	Tick()
end

test("the game has the questions the range is measured by, and answers them without an error", function()
	-- Asked of the simulator's own functions, with nothing stood in: the calls are made as the
	-- addon makes them. What they answer here says nothing about the game.
	A_Admin.SetTarget("Hogger", 11, 1, true)
	Tick()
	assertEquals("function", type(C_Spell.IsSpellInRange))
	local reaches = C_Spell.IsSpellInRange(FIREBALL, "target")
	assertTrue(reaches == nil or type(reaches) == "boolean", "yes, no or nothing: " .. tostring(reaches))
	assertEquals("boolean", type(UnitCanAttack("player", "target")))
	assertEquals("boolean", type(UnitCanAssist("player", "target")))
	assertEquals("boolean", type(UnitIsDeadOrGhost("target")))
	assertTrue(UnitCanAttack("player", "target"), "an enemy can be attacked")
	NoProblems()
end)

test("switched on, the target's frame fades out of the mage's reach and is back within it, shadow and all", function()
	Mage()
	local cfg = ns.db.units.target
	assertFalse(cfg.range, "the switch starts off")
	A_Admin.SetTarget("Hogger", 11, 1, true)
	ns.Refresh()
	Tick()
	local frame = PugUnitFrames_target
	assertTrue(frame:IsVisible())
	assertFalse(frame.active.Range, "switched off: no fading")
	assertEquals(0, #asked, "and the game is asked nothing")
	assertAlmostEquals(1, frame.body:GetAlpha(), 0.001)

	cfg.range = true
	reach[FIREBALL] = false
	ns.Refresh()
	Tick()
	assertTrue(frame.active.Range)
	assertTrue(frame.reach:IsVisible(), "the frame is looked at again and again while it is up")
	assertAlmostEquals(ns.db.farAlpha, frame.body:GetAlpha(), 0.001, "out of Fireball's reach")
	assertAlmostEquals(ns.db.farAlpha, frame.body.shadow.holder:GetAlpha(), 0.001, "and the plate's shadow fades with it")
	assertEquals(FIREBALL .. " target", asked[#asked], "asked as the game's own controller bar asks: the spell's number, the unit")
	for _, question in ipairs(asked) do
		assertEquals(FIREBALL .. " target", question, "an enemy is asked about with the attack alone")
	end
	-- It is the plate that fades, with all that is drawn on it; the frame itself, which the game
	-- shows and hides, does not.
	assertEquals(frame.body, frame.health:GetParent(), "the health bar is on the plate")
	assertAlmostEquals(1, frame:GetAlpha(), 0.001)

	reach[FIREBALL] = true
	Tick(0.25)
	assertAlmostEquals(1, frame.body:GetAlpha(), 0.001, "within reach again a moment later")
	assertAlmostEquals(1, frame.body.shadow.holder:GetAlpha(), 0.001)

	-- No answer at all for the spell (it cannot be cast on this one): no telling, and in full.
	reach[FIREBALL] = nil
	Tick(0.25)
	assertAlmostEquals(1, frame.body:GetAlpha(), 0.001)

	assertEquals("Range of target and focus: Fireball no answer, Arcane Intellect - (the target cannot be helped, the game has no answer about this target: it fades only out of sight).", StatusLine("Range of target and focus"), "no answer for the attack, and the helping spell is not asked about an enemy: the line says why")
	reach[FIREBALL] = false
	assertEquals("Range of target and focus: Fireball no, Arcane Intellect - (the target cannot be helped).", StatusLine("Range of target and focus"))

	-- Switched off again: in full, and left alone.
	Tick(0.25)
	assertAlmostEquals(ns.db.farAlpha, frame.body:GetAlpha(), 0.001)
	cfg.range = false
	ns.Refresh()
	assertAlmostEquals(1, frame.body:GetAlpha(), 0.001, "switched off: in full")
	assertFalse(frame.reach:IsShown())
	local questions = #asked
	Tick(1)
	assertEquals(questions, #asked, "and nothing is asked any more")
	assertEquals("Range of target and focus: Fireball no, Arcane Intellect - (the target cannot be helped, switched off).", StatusLine("Range of target and focus"))

	reach, asked = {}, {}
	A_Admin.ClearTarget()
	NoMage()
	NoProblems()
end)

test("the focus's frame fades the same way, and the party's frames go on fading by the game's own word", function()
	Mage()
	local cfg = ns.db.units.focus
	assertFalse(cfg.range, "the switch starts off")
	cfg.range = true
	reach[FIREBALL] = false
	A_Admin.SetFocus("Hogger", 11, 1)
	A_Admin.SetFocusType("hostile")
	ns.Refresh()
	Tick()
	local frame = PugUnitFrames_focus
	assertTrue(frame:IsVisible())
	assertTrue(frame.active.Range)
	if UnitCanAttack("player", "focus") then
		assertAlmostEquals(ns.db.farAlpha, frame.body:GetAlpha(), 0.001, "a focus out of reach")
		reach[FIREBALL] = true
		Tick(0.25)
	end
	assertAlmostEquals(1, frame.body:GetAlpha(), 0.001)

	local member = PugUnitFrames_party:GetAttribute("child1")
	assertNotNil(member)
	assertTrue(member.active.Range, "a party member's frame fades as before")
	assertNil(member.reach, "by the game's word, with no looking again and again")

	cfg.range = false
	reach, asked = {}, {}
	A_Admin.ClearFocus()
	NoMage()
	assertFalse(frame.active.Range)
	NoProblems()
end)
