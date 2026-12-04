-- What players of unit frames ran into, against Blizzard's real code: the game's target frame
-- set aside for a controller's menu, clicks with a key held, the ping key, a frame hidden by a
-- rule, the secure totem buttons. Each of these rests on how Blizzard's own Lua behaves, which
-- is what this simulator runs; tools/tests has the same things against sealed values. Opening
-- that menu itself is tools/sim/menu.sh, which has to run apart.
local ns = PugUnitFrames

if not PUGUF_SIM_CLOCK then -- the test files share one simulator, and its clock is switched over once
	A_Admin.SetManualClock(GetTime())
	PUGUF_SIM_CLOCK = true
end
local function Tick(seconds)
	A_Admin.AdvanceTime(seconds or 0.5)
end

local refused = {}
local watcher = CreateFrame("Frame")
watcher:RegisterEvent("ADDON_ACTION_BLOCKED")
watcher:RegisterEvent("ADDON_ACTION_FORBIDDEN")
watcher:SetScript("OnEvent", function(_, event, addon, what)
	refused[#refused + 1] = event .. ": " .. tostring(addon) .. " " .. tostring(what)
end)

local function NothingRefused()
	assertEquals("", table.concat(refused, " | "))
end

local function NoProblems()
	local texts = {}
	for _, problem in ipairs(ns.GetProblems()) do
		texts[#texts + 1] = problem.text
	end
	assertEquals("", table.concat(texts, " | "))
end

local function PartyButton(index)
	return PugUnitFrames_party:GetAttribute("child" .. index)
end

test("the game's target frame is set aside: there with a target, unseen, beside ours", function()
	A_Admin.ClearTarget()
	Tick()
	assertFalse(TargetFrame:IsVisible())
	A_Admin.SetTarget("Hogger", 11, 1, true)
	Tick()
	-- Shown by Blizzard's unit watch, since its own events are gone.
	assertTrue(TargetFrame:IsVisible())
	assertFalse(TargetFrame:IsEventRegistered("PLAYER_TARGET_CHANGED"))
	assertTrue(TargetFrame:GetEffectiveScale() < 0.01)
	assertAlmostEquals(0, TargetFrame:GetEffectiveAlpha(), 0.001)
	local _, beside = TargetFrame:GetPoint(1)
	assertEquals(PugUnitFrames_target, beside)
	assertTrue(ns.Blizzard.IsKept("target"))
	A_Admin.ClearTarget()
	Tick()
	assertFalse(TargetFrame:IsVisible())
	NoProblems()
	NothingRefused()
end)

test("Blizzard's own lookup finds the target action for a plain click and the macro with a key held", function()
	for _, frame in ipairs({ PugUnitFrames_player, PugUnitFrames_focus, PartyButton(1) }) do
		assertEquals("target", SecureButton_GetModifiedAttribute(frame, "type", "LeftButton", ""))
		assertEquals("macro", SecureButton_GetModifiedAttribute(frame, "type", "LeftButton", "shift-"))
		assertEquals("macro", SecureButton_GetModifiedAttribute(frame, "type", "LeftButton", "alt-ctrl-"))
		assertEquals("/target [@mouseover,exists]", SecureButton_GetModifiedAttribute(frame, "macrotext", "LeftButton", "ctrl-"))
		assertEquals("togglemenu", SecureButton_GetModifiedAttribute(frame, "type", "RightButton", ""))
	end
end)

test("our frames answer the ping key as Blizzard's unit frames do", function()
	for _, frame in ipairs({ PugUnitFrames_player, PartyButton(1), PartyButton(4) }) do
		assertTrue(frame:GetAttribute("ping-receiver"))
		assertEquals(PingableType_UnitFrameMixin.GetTargetInfo, frame.GetTargetInfo)
		assertTrue(frame:GetIsPingable())
		assertTrue(frame:GetAllowRadialWheel())
		assertEquals(UnitGUID(frame.unit), frame:GetTargetInfo().guid)
	end
end)

test("the player's frame stays away in a group when asked, by Blizzard's state driver", function()
	local cfg = ns.db.units.player
	assertTrue(IsInGroup())
	cfg.hideInGroup = true
	ns.Refresh()
	Tick()
	assertFalse(PugUnitFrames_player:IsShown())
	cfg.hideInGroup = false
	ns.Refresh()
	Tick()
	assertTrue(PugUnitFrames_player:IsShown())
	NoProblems()
	NothingRefused()
end)

test("putting the party in order of roles loses nobody", function()
	local cfg = ns.db.units.party
	cfg.byRole = true
	ns.Refresh()
	Tick()
	local shown = 0
	for index = 1, 5 do
		local button = PartyButton(index)
		if button and button:IsShown() then
			shown = shown + 1
			assertEquals(button:GetAttribute("unit"), button.unit)
		end
	end
	assertEquals(4, shown)
	cfg.byRole = false
	ns.Refresh()
	Tick()
	NoProblems()
end)

test("a shaman's totem slots are Blizzard's secure buttons, set to send a totem away on a right click", function()
	A_Admin.SetPlayerClass(7)
	local _, class = UnitClass("player")
	assertEquals("SHAMAN", class)
	ns.Refresh()
	Tick()
	local totems = PugUnitFrames_player.totems
	assertNotNil(totems)
	for slot, click in ipairs(totems.clicks) do
		assertTrue((click:IsProtected()))
		assertEquals(SecureActionButton_OnClick, click:GetScript("OnClick"))
		assertEquals("destroytotem", SecureButton_GetModifiedAttribute(click, "type", "RightButton", ""))
		assertEquals("destroytotem", SecureButton_GetModifiedAttribute(click, "type", "RightButton", "shift-"))
		assertEquals(slot, SecureButton_GetModifiedAttribute(click, "totem-slot", "RightButton", ""))
		assertEquals(nil, SecureButton_GetModifiedAttribute(click, "type", "LeftButton", ""))
		assertFalse(click:IsMouseEnabled())
		-- What is seen is a frame of its own, exactly under what is clicked.
		local face = totems.buttons[slot]
		assertFalse((face:IsProtected()))
		assertAlmostEquals(0, face:GetAlpha(), 0.001)
		assertAlmostEquals(face:GetLeft(), click:GetLeft(), 0.01)
		assertAlmostEquals(face:GetTop(), click:GetTop(), 0.01)
	end
	-- A fight starts and ends, and nothing about the buttons is refused. (In the game the slots
	-- take the mouse as the fight is announced, a moment before the frames are locked. This
	-- simulator locks them first, so here they stay as they were: that half is tools/tests'.)
	A_Admin.SetInCombat(true)
	Tick()
	A_Admin.SetInCombat(false)
	Tick()
	assertFalse(totems.clicks[1]:IsMouseEnabled())
	A_Admin.SetPlayerClass(2)
	ns.Refresh()
	Tick()
	NoProblems()
	NothingRefused()
end)

test("the new parts draw on Blizzard's widgets without an error", function()
	local cfg = ns.db.units.player
	cfg.fill, cfg.invert, cfg.calm = "left", true, 0.4
	ns.db.alpha, ns.db.auraTimers = 0.8, true
	ns.Refresh()
	Tick()
	-- (The simulator's bars do not keep which way they fill, so that is not asked.)
	assertTrue(PugUnitFrames_player:GetAlpha() < 0.5)
	A_Admin.SetTarget("Hogger", 11, 1, true)
	Tick()
	assertAlmostEquals(0.8, PugUnitFrames_player:GetAlpha(), 0.001)
	assertAlmostEquals(0.8, PugUnitFrames_target:GetAlpha(), 0.001)
	cfg.fill = "up"
	ns.Refresh()
	Tick()
	assertEquals("VERTICAL", PugUnitFrames_player.health:GetOrientation())
	cfg.fill, cfg.invert, cfg.calm = "right", false, 1
	ns.db.alpha, ns.db.auraTimers = 1, false
	ns.Refresh()
	A_Admin.ClearTarget()
	Tick()
	NoProblems()
	NothingRefused()
end)

test("the in-combat mark has a switch of its own on every frame", function()
	local cfg, marks = ns.db.units.player, PugUnitFrames_player.marks
	assertTrue(cfg.combat)
	A_Admin.SetInCombat(true)
	Tick()
	assertTrue(marks.state:IsShown(), "in a fight: marked")
	A_Admin.SetInCombat(false)
	Tick()
	cfg.combat = false
	ns.Refresh()
	Tick()
	A_Admin.SetInCombat(true)
	Tick()
	assertFalse(marks.state:IsShown(), "switched off: no mark, whatever the fight does")
	A_Admin.SetInCombat(false)
	Tick()
	cfg.combat = true
	ns.Refresh()
	Tick()
	NoProblems()
	NothingRefused()
end)

test("with the raid frames on, the party frames follow the game's rule for a raid, and stand in a party", function()
	local raid, party = ns.db.units.raid, PugUnitFrames_party
	assertTrue(raid.enabled and raid.hideParty, "the raid frames are on, and take the party's place in a raid")
	A_Admin.SetPartySize(3)
	ns.Refresh()
	Tick()
	assertEquals("[group:raid] hide; show", party.rule, "the party's header is the game's to show and hide")
	assertEquals("show", (SecureCmdOptionParse(party.rule)), "which in a party of five says: show")
	assertTrue(party:IsShown())
	assertTrue(PartyButton(1):IsVisible())
	assertTrue(PartyButton(3):IsVisible())
	-- The game goes over its rules several times a second: the header stays as the rule has it.
	Tick(0.5)
	Tick(0.5)
	assertTrue(party:IsShown())
	assertTrue(PartyButton(3):IsVisible())

	-- Switched off, the rule is taken off and the header simply stands.
	raid.hideParty = false
	ns.Refresh()
	Tick()
	assertNil(party.rule)
	assertTrue(party:IsShown())
	assertTrue(PartyButton(3):IsVisible())
	raid.hideParty = true
	ns.Refresh()
	Tick()
	assertEquals("[group:raid] hide; show", party.rule)
	assertTrue(PartyButton(3):IsVisible())
	NoProblems()
	NothingRefused()
end)

test("included among the party frames, the player stands first or last, by the game's own header", function()
	local cfg, party = ns.db.units.party, PugUnitFrames_party
	A_Admin.SetPartySize(3)
	cfg.showPlayer = true
	ns.Refresh()
	Tick()
	local function Order()
		local list = {}
		for index = 1, 5 do
			local button = PartyButton(index)
			if button and button:IsShown() then
				list[#list + 1] = button:GetAttribute("unit")
			end
		end
		return table.concat(list, " ")
	end
	assertEquals("player party1 party2 party3", Order(), "first, as the game lists a party")
	local firstTop = PartyButton(1):GetTop()
	cfg.ownPlace = "last"
	ns.Refresh()
	Tick()
	assertEquals("party3 party2 party1 player", Order(), "last: the game's list read backwards")
	assertAlmostEquals(firstTop, PartyButton(1):GetTop(), 0.6, "the group stands where it stood")
	assertTrue(PartyButton(4):GetTop() < PartyButton(3):GetBottom(), "the player's frame under the others")
	assertEquals("player", PartyButton(4).unit, "and drawn for the player")
	cfg.showPlayer, cfg.ownPlace = false, "first"
	ns.Refresh()
	Tick()
	assertEquals("party1 party2 party3", Order())
	NoProblems()
	NothingRefused()
end)

test("a tank's and a healer's bar take the colour of their part on Blizzard's bars", function()
	local cfg = ns.db.units.party
	A_Admin.SetPartySize(3)
	ns.Refresh()
	Tick()
	-- The simulator hands out no parts: the question the addon asks is answered here.
	local gameRoles = UnitGroupRolesAssigned
	local parts = { party1 = "TANK", party2 = "HEALER" }
	UnitGroupRolesAssigned = function(unit)
		return parts[unit] or gameRoles(unit)
	end
	local ok, problem = pcall(function()
		local function Colour(index)
			return PartyButton(index).health:GetStatusBarColor()
		end
		local classR, classG, classB = Colour(1)
		cfg.roleColor = true
		ns.Refresh()
		Tick()
		local r, g, b = ns.Style.Toned(ns.Style.ROLE.TANK)
		local barR, barG, barB = Colour(1)
		assertAlmostEquals(r, barR, 0.01, "the tank: blue")
		assertAlmostEquals(g, barG, 0.01)
		assertAlmostEquals(b, barB, 0.01)
		r, g, b = ns.Style.Toned(ns.Style.ROLE.HEALER)
		barR, barG, barB = Colour(2)
		assertAlmostEquals(g, barG, 0.01, "the healer: green")
		assertAlmostEquals(b, barB, 0.01)
		cfg.roleColor = false
		ns.Refresh()
		Tick()
		barR, barG, barB = Colour(1)
		assertAlmostEquals(classR, barR, 0.01, "switched off: the class's colour again")
		assertAlmostEquals(classG, barG, 0.01)
		assertAlmostEquals(classB, barB, 0.01)
	end)
	UnitGroupRolesAssigned = gameRoles
	cfg.roleColor = false
	ns.Refresh()
	Tick()
	if not ok then
		error(problem, 0)
	end
	NoProblems()
	NothingRefused()
end)

-- Last in this file: a frame of the game's that has been put away stays away until a reload.
test("the game's rows of buff and debuff icons step aside where the player asks", function()
	assertNotNil(BuffFrame, "the game's buff frame")
	assertNotNil(DebuffFrame, "and its debuff frame")
	assertFalse(ns.db.hide.buffs)
	assertFalse(ns.Blizzard.IsAway("buffs"), "they stay as it starts")
	assertTrue(BuffFrame:GetParent() == UIParent)
	ns.db.hide.buffs = true
	ns.Refresh()
	Tick()
	assertTrue(ns.Blizzard.IsAway("buffs"))
	assertFalse(BuffFrame:IsVisible(), "the buffs are away")
	assertFalse(DebuffFrame:IsVisible(), "and the debuffs")
	assertTrue(BuffFrame:GetParent() ~= UIParent, "off the screen's tree, so nothing brings them back")
	-- A change of the player's auras, a fight beginning and ending: they stay away.
	A_Admin.SetInCombat(true)
	Tick()
	A_Admin.SetInCombat(false)
	Tick()
	assertFalse(BuffFrame:IsVisible())
	assertFalse(DebuffFrame:IsVisible())
	ns.db.hide.buffs = false
	ns.Refresh()
	Tick()
	assertTrue(ns.Blizzard.NeedsReload(), "switched off again: back with the next reload")
	NoProblems()
	NothingRefused()
end)
