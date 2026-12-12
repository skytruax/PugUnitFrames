-- Version 0.3.11 against Blizzard's real code: what stands under a plate and in what order (the
-- combo points against it, the cast bar after them), the reminders at either end of the
-- player's plate, and a shaman's empty totem slots. What the simulator does not do is seal
-- anything, so a fight changes nothing in it (tools/tests has that).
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

-- What the game has put on one of its own aura buttons is closed to addon code. The simulator
-- lets a test ask as the game's own code would.
local function Seen(object, method, ...)
	return securecallfunction(object[method], object, ...)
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

test("the combo points lie against the target's plate, and the cast bar under them", function()
	A_Admin.SetPlayerClass(11)
	local _, class = UnitClass("player")
	assertEquals("DRUID", class)
	A_Admin.SetTarget("Hogger", 11, 1, true)
	ns.Refresh()
	Tick()
	local frame, cfg = PugUnitFrames_target, ns.db.units.target
	assertTrue(frame.active.Points, "a druid's target has the pips")
	assertTrue(frame.active.CastBar, "and a cast bar")
	local pips, cast = frame.points.holder, frame.cast
	assertTrue(pips:IsVisible())
	assertAlmostEquals(frame.body:GetBottom() - 3, pips:GetTop(), 0.01, "the row right under the plate")
	assertAlmostEquals(frame.body:GetLeft(), pips:GetLeft(), 0.01)
	assertAlmostEquals(frame.body:GetRight(), pips:GetRight(), 0.01)
	assertAlmostEquals(5, pips:GetHeight(), 0.01)
	-- The cast bar is an ordinary frame, put up here for the asking where it stands.
	cast:Show()
	assertAlmostEquals(pips:GetBottom() - 3, cast:GetTop(), 0.01, "the cast bar under the row")
	assertAlmostEquals(cfg.castHeight, cast:GetHeight(), 0.01)
	cast:Hide()

	cfg.points = false
	ns.Refresh()
	Tick()
	assertFalse(pips:IsVisible())
	cast:Show()
	assertAlmostEquals(frame.body:GetBottom() - 3, cast:GetTop(), 0.01, "without the row the cast bar is at the plate")
	cast:Hide()

	cfg.points = true
	A_Admin.ClearTarget()
	A_Admin.SetPlayerClass(2)
	ns.Refresh()
	Tick()
	NoProblems()
end)

local INTELLECT_1, INTELLECT, ICE_ARMOR = 1459, 10157, 10220
local ICON = 135932

test("the reminders stand at the left end of the player's plate when asked to, Blizzard's buttons over them", function()
	-- The simulator's player knows no spell of the list: a mage who knows two is stood in for.
	local known = { [INTELLECT_1] = true, [INTELLECT] = true, [ICE_ARMOR] = true }
	local IsSpellKnown = C_SpellBook.IsSpellKnown
	C_SpellBook.IsSpellKnown = function(spell)
		return known[spell] == true
	end
	A_Admin.ClearBuffs()
	A_Admin.SetPlayerClass(8)
	ns.Refresh()
	Tick()

	local frame, cfg = PugUnitFrames_player, ns.db.units.player
	local reminders = frame.reminders
	assertNotNil(reminders)
	assertEquals("right", cfg.reminderSide, "at the right end as they start")
	assertEquals(2, #reminders.placed)
	assertAlmostEquals(frame.body:GetRight() + 4, reminders.placed[1]:GetLeft(), 0.01)

	cfg.reminderSide = "left"
	ns.Refresh()
	Tick()
	assertEquals(2, #reminders.placed)
	local intellect, armor = reminders.placed[1], reminders.placed[2]
	assertTrue(intellect:IsVisible())
	assertTrue(intellect.pulse:IsPlaying(), "blinking there as it did at the other end")
	assertAlmostEquals(frame.body:GetLeft() - 4, intellect:GetRight(), 0.01, "beside the left end of the plate")
	assertAlmostEquals(frame.body:GetTop(), intellect:GetTop(), 0.01)
	assertAlmostEquals(cfg.auraSize, intellect:GetWidth(), 0.01)
	assertAlmostEquals(intellect:GetRight(), armor:GetRight(), 0.01, "one under the other")
	assertAlmostEquals(intellect:GetBottom() - 2, armor:GetTop(), 0.01)

	local cover = reminders.host:GetAuraSlotFrame("MAGE1")
	assertFalse(Seen(cover, "IsVisible"), "no buff, no button")
	A_Admin.AddBuff(INTELLECT, "Arcane Intellect", ICON, 1800, 1)
	Tick()
	assertTrue(Seen(cover, "IsVisible"), "the buff is on: Blizzard's button is shown")
	local left, bottom, width, height = Seen(cover, "GetRect")
	assertAlmostEquals(intellect:GetLeft(), left, 0.01, "exactly over the reminder, at this end too")
	assertAlmostEquals(intellect:GetBottom(), bottom, 0.01)
	assertAlmostEquals(intellect:GetWidth(), width, 0.01)
	assertAlmostEquals(intellect:GetHeight(), height, 0.01)
	A_Admin.ClearBuffs()
	Tick()
	assertFalse(Seen(cover, "IsVisible"))

	cfg.reminderSide = "right"
	ns.Refresh()
	Tick()
	assertAlmostEquals(frame.body:GetRight() + 4, reminders.placed[1]:GetLeft(), 0.01, "and back at the right end")
	C_SpellBook.IsSpellKnown = IsSpellKnown
	A_Admin.SetPlayerClass(2)
	ns.Refresh()
	Tick()
	NoProblems()
end)

test("a shaman's empty totem slots are drawn empty and raise nothing, at a reload's events too", function()
	A_Admin.SetPlayerClass(7)
	local _, class = UnitClass("player")
	assertEquals("SHAMAN", class)
	ns.Refresh()
	Tick()
	local frame = PugUnitFrames_player
	local totems = frame.totems
	assertNotNil(totems)
	for slot = 1, 4 do
		assertNil(GetTotemDuration(slot), "no span of time for an empty slot, as in the game")
	end
	for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_TOTEM_UPDATE" }) do
		assertTrue(frame:IsEventRegistered(event), "the frame listens for " .. event)
		frame:GetScript("OnEvent")(frame, event)
	end
	for slot, face in ipairs(totems.buttons) do
		assertAlmostEquals(0, face:GetAlpha(), 0.001, "slot " .. slot .. " is empty")
	end
	local line = StatusLine("GetTotemDuration")
	assertNotNil(line, "/pug status has a line about a shaman's totems")
	assertEquals("Totems: 1 empty, 2 empty, 3 empty, 4 empty (GetTotemDuration: -).", line)

	-- The simulator cannot set a totem down. The game's answer for the third slot is stood in
	-- for, so that the sweep is asked of a real cooldown widget: a totem behind two empty slots.
	local real = GetTotemInfo
	local started = GetTime()
	GetTotemInfo = function(slot)
		if slot == 3 then
			return true, "Mana Spring Totem", started, 60, 136053
		end
		return real(slot)
	end
	frame:GetScript("OnEvent")(frame, "PLAYER_TOTEM_UPDATE")
	local face = totems.buttons[3]
	assertAlmostEquals(1, face:GetAlpha(), 0.001, "the third slot is drawn, with the two before it empty")
	assertAlmostEquals(0, totems.buttons[1]:GetAlpha(), 0.001)
	assertAlmostEquals(0, totems.buttons[4]:GetAlpha(), 0.001)
	local _, length = face.cooldown:GetCooldownTimes()
	assertAlmostEquals(60000, length, 1, "its sweep runs for the totem's sixty seconds")
	assertTrue(totems.clicks[3]:IsMouseEnabled(), "and a right click can send it away")
	assertFalse(totems.clicks[1]:IsMouseEnabled())
	assertEquals("Totems: 1 empty, 2 empty, 3 standing 60s, 4 empty (GetTotemDuration: 3).", StatusLine("GetTotemDuration"))
	GetTotemInfo = real
	frame:GetScript("OnEvent")(frame, "PLAYER_TOTEM_UPDATE")
	assertAlmostEquals(0, face:GetAlpha(), 0.001, "and it is gone with the totem")
	assertFalse(totems.clicks[3]:IsMouseEnabled())

	A_Admin.SetPlayerClass(2)
	ns.Refresh()
	Tick()
	assertNil(StatusLine("GetTotemDuration"), "and none for a paladin")
	NoProblems()
end)
