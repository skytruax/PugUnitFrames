local ADDON, ns = ...

-- The frames that each show one unit: the player, the target, the target's target, the focus,
-- the focus's target and the pet.
local Units = {}
ns.Units = Units

local Frame = ns.Frame

local SINGLES = { "player", "target", "targettarget", "focus", "focustarget", "pet" }
local frames = {} -- [kind] = the frame

-- The game sends no events for someone's target (a target's target, a focus's target): what
-- such a frame shows is looked at again this often, in seconds, while the frame is up.
local SOMEONES_TARGET_POLL = 0.25
local SOMEONES_TARGET = { "targettarget", "focustarget" }
-- These two start next to the end of the frame they belong to, which is where the game's dragon
-- lies around a rare creature's face and reaches past the plate (Portrait.lua). They are made
-- one level higher than the other frames, so that where the two meet the small frame is whole.
local OVER_THE_OTHERS = 1

function Units.Get(kind)
	return frames[kind]
end

function Units.Kinds()
	return SINGLES
end

-- What the game is told to do with a frame that stays away while the player is in a group (the
-- player's own frame, for someone who shows themselves among the party frames instead).
local ALONE_ONLY = "[group] hide; show"

-- Puts a frame where its settings say, at their size, and has it come and go with its unit.
-- Only possible out of combat.
local function Place(frame, cfg)
	frame:ClearAllPoints()
	-- The settings hold the position in screen units; a scaled frame measures in its own.
	frame:SetPoint("CENTER", UIParent, "CENTER", cfg.x / cfg.scale, cfg.y / cfg.scale)
	frame:SetSize(cfg.width, cfg.height)
	frame:SetScale(cfg.scale)

	-- One of two things shows and hides the frame from here on, both the game's own and both at
	-- work in the middle of a fight too: a watch on the unit (there while it exists), or a rule.
	local rule = cfg.enabled and cfg.hideInGroup and ALONE_ONLY or nil
	if frame.rule and frame.rule ~= rule then
		UnregisterStateDriver(frame, "visibility")
	end
	if rule then
		UnregisterUnitWatch(frame)
		if frame.rule ~= rule then
			RegisterStateDriver(frame, "visibility", rule)
		end
	elseif cfg.enabled then
		RegisterUnitWatch(frame)
	else
		UnregisterUnitWatch(frame)
		frame:Hide()
	end
	frame.rule = rule
end

-- Call out of combat (ns.Refresh and the login code see to that).
function Units.ApplyLayout()
	for _, kind in ipairs(SINGLES) do
		local frame = frames[kind]
		if frame then
			-- One frame that cannot be placed is reported; the others are still laid out.
			ns.Try(Place, frame, ns.db.units[kind])
			Frame.Layout(frame)
		end
	end
end

-- Call out of combat, once.
function Units.Spawn()
	-- Other addons that bind spells to clicks on unit frames look in this table for frames.
	_G.ClickCastFrames = _G.ClickCastFrames or {}

	for _, kind in ipairs(SINGLES) do
		local frame = CreateFrame("Button", "PugUnitFrames_" .. kind, UIParent, "SecureUnitButtonTemplate")
		frame:SetFrameStrata("LOW")
		if kind == "targettarget" or kind == "focustarget" then
			frame:SetFrameLevel(frame:GetFrameLevel() + OVER_THE_OTHERS)
		end
		frame:SetAttribute("unit", kind)
		for name, value in pairs(Frame.CLICKS) do
			frame:SetAttribute(name, value)
		end
		frame:RegisterForClicks("AnyUp")
		Frame.Build(frame, kind)
		_G.ClickCastFrames[frame] = true
		frames[kind] = frame
	end
	for _, kind in ipairs(SOMEONES_TARGET) do
		Frame.SetPolling(frames[kind], SOMEONES_TARGET_POLL)
	end
	Units.ApplyLayout()
end

-- For /pug status: whether the focus's target has its frame, where that was put, whether it is up
-- right now and why not, and whether it lies on another frame.
function Units.FocusTargetStatus()
	local L = ns.L
	local cfg, frame = ns.db.units.focustarget, frames.focustarget
	if not cfg.enabled then
		return L["frame switched off"]
	elseif not frame then
		return L["not built yet (waiting for the fight to end)"]
	end
	local state = L["not on screen"]
	if frame:IsVisible() then
		state = L["on screen"]
	elseif not UnitExists("focus") then
		state = L["not on screen: you have no focus"]
	elseif not UnitExists("focustarget") then
		state = L["not on screen: your focus has no target"]
	end
	local other = ns.Defaults.LiesOn(ns.db.units, "focustarget")
	return L["at %d, %d"]:format(cfg.x, cfg.y) .. ", " .. state .. (other and ", " .. L["lies on:"] .. " " .. ns.Defaults.Label(other) or "")
end

---------------------------------------------------------------------------
-- Showing every frame for a look
---------------------------------------------------------------------------
-- Most frames are there only while there is someone to show on them, and for some (the focus's
-- target) that takes arranging. While testing, every one of them that is switched on shows the
-- player instead, where and as it will stand; Group.lua does the same for the groups. A frame's
-- unit can only be changed out of combat, so a fight ends the test: the game announces one
-- before it locks the frames.
local testing = false

function Units.IsTesting()
	return testing
end

function Units.SetTesting(on)
	if on and (InCombatLockdown() or not ns.IsBuilt()) then
		ns.Print(ns.L["Frames cannot be tested during a fight. Try again when it is over."])
		return
	end
	if testing == on then
		return
	end
	testing = on
	ns.RunOutOfCombat("testing", function()
		for kind, frame in pairs(frames) do
			frame:SetAttribute("unit", testing and "player" or kind)
		end
		ns.Refresh()
	end)
	ns.Print(on and ns.L["Every frame that is switched on is shown now, with you on it. /pug test ends it, and so does a fight."] or ns.L["The test is over: frames show who they are for again."])
	ns.Options.Sync()
end

ns.On("PLAYER_REGEN_DISABLED", function()
	Units.SetTesting(false)
end)

---------------------------------------------------------------------------
-- When a frame comes to show someone else
---------------------------------------------------------------------------
-- A frame that is already up does not hear when its unit becomes a different creature (a new
-- target, a new pet): these events say so.
local function Redraw(kind)
	local frame = frames[kind]
	if frame and frame:IsVisible() then
		Frame.Refresh(frame)
	end
end

-- The sounds of picking a target and of losing one are played by the game's own target frame.
-- With that frame put away nobody plays them, so we do: the same sounds, in the same cases.
local function PlayTargetSound()
	if not ns.Blizzard.IsAway("target") then
		return
	end
	if UnitExists("target") then
		if C_PlayerInteractionManager.IsReplacingUnit() then
			return
		elseif UnitIsEnemy("target", "player") then
			C_Sound.PlaySound(SOUNDKIT.IG_CREATURE_AGGRO_SELECT)
		elseif UnitIsFriend("player", "target") then
			C_Sound.PlaySound(SOUNDKIT.IG_CHARACTER_NPC_SELECT)
		else
			C_Sound.PlaySound(SOUNDKIT.IG_CREATURE_NEUTRAL_SELECT)
		end
	elseif ns.Blizzard.IsKept("target") then
		-- The game's frame was set aside, not hidden (Blizzard.lua): it is hidden by the game as
		-- the target goes, and plays the sound of losing one as it always did.
		return
	elseif not IsTargetLoose() then -- a target the game picked by itself comes and goes quietly
		C_Sound.PlaySound(SOUNDKIT.INTERFACE_SOUND_LOST_TARGET_UNIT, nil, true)
	end
end

ns.On("PLAYER_TARGET_CHANGED", function()
	PlayTargetSound()
	Redraw("target")
	Redraw("targettarget")
end)

ns.On("PLAYER_FOCUS_CHANGED", function()
	Redraw("focus")
	Redraw("focustarget")
end)

ns.On("PLAYER_ENTERING_WORLD", function()
	Frame.RefreshAll()
end)

-- The target or the focus picked someone else. (Which of the two it was is not looked at: what an
-- event carries along can be sealed, and drawing a small frame again costs next to nothing.)
local watcher = CreateFrame("Frame")
watcher:RegisterUnitEvent("UNIT_PET", "player")
watcher:RegisterUnitEvent("UNIT_TARGET", "target", "focus")
watcher:SetScript("OnEvent", function(_, event)
	if event == "UNIT_PET" then
		ns.Try(Redraw, "pet")
	else
		for _, kind in ipairs(SOMEONES_TARGET) do
			ns.Try(Redraw, kind)
		end
	end
end)
