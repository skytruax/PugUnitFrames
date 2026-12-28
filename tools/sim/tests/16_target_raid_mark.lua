-- Version 0.3.22 against Blizzard's real code: the raid leader's mark on the target frame, which
-- now has it from the start, and the line of /pug status about it. This simulator keeps no raid
-- marks (it takes SetRaidTarget and goes on answering nothing), so what the game answers for the
-- target is stood in for, as the totem slots and the spells are in the two files before this
-- one. What the addon makes of the answer is drawn on a real texture by the game's own call for
-- a sheet of pictures, and held against what Blizzard's own function draws from the same number.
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

-- The frames that have their marks on, as the line lists them.
local function MarksOn()
	local on = {}
	for _, kind in ipairs(ns.Defaults.KINDS) do
		if ns.db.units[kind].enabled and ns.db.units[kind].marks then
			on[#on + 1] = kind
		end
	end
	return table.concat(on, ", ")
end

-- Where on its sheet a texture's picture is, as text.
local function Cell(texture)
	local parts = {}
	for index, value in ipairs({ texture:GetTexCoord() }) do
		parts[index] = ("%.3f"):format(value)
	end
	return table.concat(parts, " ")
end

-- The game's answer for the target, stood in for: `mark` while the test says so.
local real = GetRaidTargetIndex
local mark
local function StandIn()
	GetRaidTargetIndex = function(unit)
		if unit == "target" then
			return mark
		end
		return real(unit)
	end
end
local function Marked(index)
	mark = index
	A_Admin.FireEvent("RAID_TARGET_UPDATE")
	Tick()
end

test("the raid leader's mark is on the target frame, the same picture the game's own function draws, and comes and goes with the mark", function()
	local cfg = ns.db.units.target
	assertTrue(cfg.marks, "the target has its marks on")
	StandIn()
	mark = nil
	A_Admin.SetTarget("Hogger", 11, 1, true)
	ns.Refresh()
	Tick()
	local frame = PugUnitFrames_target
	assertTrue(frame:IsVisible())
	assertTrue(frame.active.Marks)
	local raid = frame.marks.raid
	assertFalse(raid:IsVisible(), "nobody marked this one")

	-- Blizzard's own function, on a texture of its own with the same sheet.
	local theirs = UIParent:CreateTexture(nil, "OVERLAY")
	theirs:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
	assertEquals(4, RAID_TARGET_TEXTURE_ROWS, "the game's sheet is four rows of four")
	assertEquals(4, RAID_TARGET_TEXTURE_COLUMNS)

	Marked(8)
	assertTrue(raid:IsVisible(), "the skull, at the game's word of a change")
	SetRaidTargetIconTexture(theirs, 8)
	assertEquals(Cell(theirs), Cell(raid), "the picture the game's own target frame would show")
	assertEquals("0.750 0.250 0.750 0.500 1.000 0.250 1.000 0.500", Cell(raid), "the last of the second row of four")
	assertEquals(theirs:GetTexture(), raid:GetTexture(), "from the game's own sheet")
	-- At the end of the name's line, inside the bar.
	assertTrue(raid:GetRight() <= frame.health:GetRight() + 0.01, "inside the health bar's right end")
	assertTrue(raid:GetLeft() >= frame.health:GetLeft() - 0.01)
	assertTrue(raid:GetWidth() > 0 and raid:GetHeight() > 0)

	Marked(1)
	SetRaidTargetIconTexture(theirs, 1)
	assertEquals(Cell(theirs), Cell(raid), "the star")
	assertEquals("0.000 0.000 0.000 0.250 0.250 0.000 0.250 0.250", Cell(raid))
	Marked(nil)
	assertFalse(raid:IsVisible(), "the mark taken off again")

	-- Another target that carries one already.
	mark = 4
	A_Admin.ClearTarget()
	Tick()
	A_Admin.SetTarget("Hogger", 11, 1, true)
	Tick()
	assertTrue(raid:IsVisible(), "a target picked with its mark on")
	SetRaidTargetIconTexture(theirs, 4)
	assertEquals(Cell(theirs), Cell(raid), "the triangle")

	theirs:Hide()
	mark = nil
	A_Admin.ClearTarget()
	GetRaidTargetIndex = real
	Tick()
	NoProblems()
end)

test("/pug status says what the game answers for the target's raid mark, whether it is drawn, and why not", function()
	local cfg = ns.db.units.target
	StandIn()
	mark = nil
	A_Admin.ClearTarget()
	Tick()
	assertEquals("Raid mark: no target; marks on: " .. MarksOn() .. ".", StatusLine("Raid mark"))
	A_Admin.SetTarget("Hogger", 11, 1, true)
	ns.Refresh()
	Tick()
	assertEquals("Raid mark: the target has none; marks on: " .. MarksOn() .. ".", StatusLine("Raid mark"))
	Marked(8)
	assertTrue(MarksOn():find("target", 1, true) ~= nil)
	-- This simulator seals nothing, so the line has the number; the game's would say "sealed".
	assertEquals("Raid mark: the target has one (8), drawn; marks on: " .. MarksOn() .. ".", StatusLine("Raid mark"))

	cfg.marks = false
	ns.Refresh()
	Tick()
	assertFalse(PugUnitFrames_target.marks.raid:IsVisible())
	assertEquals("Raid mark: the target has one (8), not drawn (the target frame has its marks switched off); marks on: " .. MarksOn() .. ".",
		StatusLine("Raid mark"))
	cfg.marks = true
	ns.Refresh()
	Tick()
	assertTrue(PugUnitFrames_target.marks.raid:IsVisible(), "switched on again: there at once")

	mark = nil
	A_Admin.ClearTarget()
	GetRaidTargetIndex = real
	Tick()
	NoProblems()
end)

test("the target's Marks page has the switch, and the mark goes and comes with its tick", function()
	local cfg = ns.db.units.target
	StandIn()
	mark = 8
	A_Admin.SetTarget("Hogger", 11, 1, true)
	ns.Refresh()
	Tick()
	local raid = PugUnitFrames_target.marks.raid
	assertTrue(raid:IsVisible())

	Settings.OpenToCategory(ns.Options.framesCategory:GetID())
	Tick()
	local page = ns.Options.pages.frames
	page.tabs.target:Click()
	page.sections.marks:Click()
	Tick()
	local box = page.controls.marks
	assertNotNil(box, "the control")
	assertTrue(box:IsVisible(), "on the target's Marks page")
	assertEquals(ns.L["Marks (raid icon, ready check)"], box.Text:GetText())
	assertTrue(box:GetChecked(), "ticked")
	box:Click()
	Tick()
	assertFalse(cfg.marks)
	assertFalse(raid:IsVisible(), "unticked: the mark is gone")
	box:Click()
	Tick()
	assertTrue(cfg.marks)
	assertTrue(raid:IsVisible(), "ticked: there again")

	page.tabs.player:Click()
	page.sections.frame:Click()
	HideUIPanel(SettingsPanel)
	mark = nil
	A_Admin.ClearTarget()
	GetRaidTargetIndex = real
	Tick()
	NoProblems()
end)
