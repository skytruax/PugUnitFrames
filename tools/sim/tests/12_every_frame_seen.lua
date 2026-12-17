-- Version 0.3.15 against Blizzard's real code: every frame that is switched on can be seen. With
-- /pug test the player stands in for whoever a frame is for, so the game's own watch on a unit
-- shows each of them here, the focus's target among them, which the simulator cannot give a unit.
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

local SINGLE = { "player", "target", "targettarget", "focus", "focustarget", "pet" }

test("/pug test shows every frame that is switched on, drawn and on the screen, and puts them away again", function()
	A_Admin.ClearTarget()
	A_Admin.ClearFocus()
	A_Admin.SetPartySize(0)
	Tick()
	assertFalse(PugUnitFrames_focustarget:IsShown(), "nobody is the focus")
	SlashCmdList.PUGUNITFRAMES("test")
	Tick()
	assertTrue(ns.Units.IsTesting())
	local right, top = UIParent:GetRight(), UIParent:GetTop()
	for _, kind in ipairs(SINGLE) do
		local frame = _G["PugUnitFrames_" .. kind]
		assertTrue(frame:IsVisible(), kind .. " is shown by the game's own watch")
		assertEquals("player", frame:GetAttribute("unit"))
		assertTrue(frame:GetEffectiveAlpha() > 0.5, kind .. " is not see-through")
		assertTrue(frame.health:IsVisible() and frame.health:GetWidth() > 20 and frame.health:GetHeight() > 5, kind .. " has its bar")
		assertTrue((frame.texts.name:GetText() or "") ~= "", kind .. " has its name")
		local scale = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
		assertTrue(frame:GetLeft() * scale >= -1 and frame:GetRight() * scale <= right + 1 and frame:GetBottom() * scale >= -1 and frame:GetTop() * scale <= top + 1,
			kind .. " is whole on the screen")
	end
	local member = PugUnitFrames_party:GetAttribute("child1")
	assertTrue(member ~= nil and member:IsVisible(), "the party's frames have the player on one")
	SlashCmdList.PUGUNITFRAMES("test")
	Tick()
	assertFalse(ns.Units.IsTesting())
	for _, kind in ipairs({ "target", "targettarget", "focus", "focustarget" }) do
		assertFalse(_G["PugUnitFrames_" .. kind]:IsShown(), kind .. " is for its own unit again")
		assertEquals(kind, _G["PugUnitFrames_" .. kind]:GetAttribute("unit"))
	end
	assertTrue(PugUnitFrames_player:IsShown())
	NoProblems()
end)

test("switched off and on again while testing, the focus's target goes and comes at once", function()
	local cfg = ns.db.units.focustarget
	ns.Units.SetTesting(true)
	Tick()
	assertTrue(PugUnitFrames_focustarget:IsVisible())
	cfg.enabled = false
	ns.Refresh()
	Tick()
	assertFalse(PugUnitFrames_focustarget:IsShown())
	cfg.enabled = true
	ns.Refresh()
	Tick()
	assertTrue(PugUnitFrames_focustarget:IsVisible())
	ns.Units.SetTesting(false)
	Tick()
	assertFalse(PugUnitFrames_focustarget:IsShown())
	NoProblems()
end)

test("a frame whose place is the addon's choice is placed again when the interface scale changes", function()
	ns.Defaults.Reset(ns.db, "focustarget")
	ns.Refresh()
	Tick()
	local cfg = ns.db.units.focustarget
	assertNil(ns.Defaults.LiesOn(ns.db.units, "focustarget"), "on no other frame")
	local x, y = cfg.x, cfg.y
	cfg.x, cfg.y = x, y
	A_Admin.FireEvent("UI_SCALE_CHANGED")
	Tick()
	assertEquals(x, ns.db.units.focustarget.x, "the same screen, the same place")
	assertEquals(y, ns.db.units.focustarget.y)
	cfg.x, cfg.y = 11, 22 -- as a drag would
	A_Admin.FireEvent("UI_SCALE_CHANGED")
	Tick()
	assertEquals(11, ns.db.units.focustarget.x, "a place of the player's own is left alone")
	assertEquals(22, ns.db.units.focustarget.y)
	ns.Defaults.Reset(ns.db, "focustarget")
	ns.Refresh()
	Tick()
	NoProblems()
end)
