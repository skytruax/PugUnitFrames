-- Against Blizzard's own interface code: the toolbox of 0.3.26. Its page in the game's settings
-- window, with the game's own slider (the one with a stepper at each end) for the percent; and
-- the camera moved out on a mount and back at the dismount, frame by frame, on the game's own
-- timers and updates.
--
-- What the simulator answers for a mount and a camera says nothing about the game, so the test
-- answers that itself and puts the simulator's own functions back afterwards.
local ns = PugUnitFrames

local function Tick(seconds)
	A_Admin.AdvanceTime(seconds or 0.5)
end
-- A while in small steps, as frames go by.
local function Frames(seconds)
	for _ = 1, math.floor(seconds / 0.05 + 0.5) do
		Tick(0.05)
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

test("the toolbox has a page of its own, with the game's slider for the mount zoom's percent", function()
	local zoom, percent = ns.db.mountZoom, ns.db.mountZoomPercent
	assertFalse(zoom, "off as it starts")
	assertEquals(10, percent)
	assertNotNil(ns.Options.toolboxCategory)
	Settings.OpenToCategory(ns.Options.toolboxCategory:GetID())
	Tick()
	NoProblems()
	local page = ns.Options.pages.toolbox
	assertNotNil(page.panel, "the page was built")
	assertNil(page.missing, "with the toolbox loaded")

	local box = page.mountZoom
	assertEquals(ns.L["Zoom out while mounted"], box.Text:GetText())
	assertFalse(box:GetChecked())
	box:Click()
	assertTrue(ns.db.mountZoom)

	-- The slider is the game's own, set up by the game's own code.
	local slider = page.mountZoomPercent.slider
	assertNotNil(slider, "the game has its slider with steppers")
	local low, high = slider.Slider:GetMinMaxValues()
	assertEquals(1, low)
	assertEquals(50, high)
	assertAlmostEquals(1, slider.Slider:GetValueStep(), 0.0001)
	assertAlmostEquals(10, slider.Slider:GetValue(), 0.0001)
	assertTrue(slider.RightText:IsShown())
	assertEquals("10%", slider.RightText:GetText())
	slider.Forward:Click()
	assertEquals(11, ns.db.mountZoomPercent)
	assertEquals("11%", slider.RightText:GetText())
	slider.Back:Click()
	slider.Back:Click()
	assertEquals(9, ns.db.mountZoomPercent)
	slider.Slider:SetValue(25)
	assertEquals(25, ns.db.mountZoomPercent)
	assertEquals("25%", slider.RightText:GetText())
	slider.Slider:SetValue(500)
	assertEquals(50, ns.db.mountZoomPercent, "never past its end")
	-- A setting changed elsewhere shows on the page.
	ns.db.mountZoomPercent = 40
	ns.Options.Sync()
	assertAlmostEquals(40, slider.Slider:GetValue(), 0.0001)
	assertEquals("40%", slider.RightText:GetText())
	assertTrue(#page.note:GetText() > 40)

	box:Click()
	assertFalse(ns.db.mountZoom)
	HideUIPanel(SettingsPanel)
	ns.db.mountZoom, ns.db.mountZoomPercent = zoom, percent
	ns.Refresh()
	Tick()
	NoProblems()
end)

test("mounting glides the camera out by the percent and dismounting glides it back", function()
	local zoom, percent = ns.db.mountZoom, ns.db.mountZoomPercent
	local real = { IsMounted = IsMounted, GetCameraZoom = GetCameraZoom, CameraZoomIn = CameraZoomIn, CameraZoomOut = CameraZoomOut }
	local mounted, distance, steps = false, 20, 0
	IsMounted = function() return mounted end
	GetCameraZoom = function() return distance end
	CameraZoomOut = function(by) distance, steps = distance + by, steps + 1 end
	CameraZoomIn = function(by) distance, steps = distance - by, steps + 1 end
	local function Mount(now)
		mounted = now
		A_Admin.FireEvent("PLAYER_MOUNT_DISPLAY_CHANGED")
	end

	-- Switched off: nothing.
	Mount(true)
	Frames(1.5)
	assertEquals(0, steps)
	Mount(false)
	Frames(0.5)

	ns.db.mountZoom, ns.db.mountZoomPercent = true, 10
	ns.Refresh()
	Mount(true)
	Frames(0.5)
	assertTrue(distance > 20.5 and distance < 21.5, "half a second on, about half of the way: " .. distance)
	Frames(0.7)
	assertAlmostEquals(22, distance, 0.001)
	assertTrue(steps >= 15, "in many small steps: " .. steps)
	local line = StatusLine("Zoom out while mounted")
	assertNotNil(line:find("on, 10%; mounted; out by 2.0 from 20.0; the camera is at 22.0", 1, true), line)

	-- The percent is followed on the mount.
	ns.db.mountZoomPercent = 25
	ns.Refresh()
	Frames(1.2)
	assertAlmostEquals(25, distance, 0.001)

	Mount(false)
	Frames(0.5)
	assertTrue(distance > 21.5 and distance < 23.5, "half of the way back: " .. distance)
	Frames(0.7)
	assertAlmostEquals(20, distance, 0.001)
	line = StatusLine("Zoom out while mounted")
	assertNotNil(line:find("not mounted; the camera is at 20.0; at the last dismount 5.0 of the 5.0 put on it was still there", 1, true), line)

	IsMounted, GetCameraZoom, CameraZoomIn, CameraZoomOut = real.IsMounted, real.GetCameraZoom, real.CameraZoomIn, real.CameraZoomOut
	ns.db.mountZoom, ns.db.mountZoomPercent = zoom, percent
	A_Admin.FireEvent("PLAYER_MOUNT_DISPLAY_CHANGED")
	ns.Refresh()
	Tick()
	NoProblems()
end)
