local ADDON, ns = ...

-- The group button template (Templates.xml) reaches the addon through this global, and so can a
-- player with /run. Blizzard code never reads it.
_G.PugUnitFrames = ns

ns.name = ADDON
ns.version = C_AddOns.GetAddOnMetadata(ADDON, "Version") or "dev"
ns.ART = "Interface\\AddOns\\" .. ADDON .. "\\Art\\"
ns.FONTS = "Interface\\AddOns\\" .. ADDON .. "\\Fonts\\"

local L = ns.L

---------------------------------------------------------------------------
-- Output
---------------------------------------------------------------------------
local PREFIX = "|cff7fd4a8Pug Unit Frames|r: "
function ns.Print(...)
	local parts = {}
	for i = 1, select("#", ...) do
		parts[i] = tostring((select(i, ...)))
	end
	print(PREFIX .. table.concat(parts, " "))
end

---------------------------------------------------------------------------
-- Errors
---------------------------------------------------------------------------
-- The game hides addon errors unless the player has switched them on, so an error while a frame
-- is being drawn would end that update without anyone seeing why. Code run through ns.Try still
-- hands every error to the game's own error handler, exactly as an uncaught one would be. On top
-- of that the first one is said in chat and they are kept for /pug status, so a problem can be
-- reported even with errors hidden. One failing handler or frame does not stop the next.
local MAX_PROBLEMS = 8 -- different errors kept; repeats of a kept one are only counted
local problems = {}    -- { text = "...", count = n }, in order of first appearance
local problemByText = {}

local function Record(text)
	local problem = problemByText[text]
	if problem then
		problem.count = problem.count + 1
	elseif #problems < MAX_PROBLEMS then
		problem = { text = text, count = 1 }
		problems[#problems + 1] = problem
		problemByText[text] = problem
		if #problems == 1 then
			ns.Print("|cffff4040" .. L["Something went wrong inside Pug Unit Frames, so a frame may not be updating. Type /pug status to see the error."] .. "|r")
		end
	end
end

-- Keeps a problem that is not a Lua error (a file the game would not load, say) with the errors.
function ns.Report(text)
	Record(tostring(text))
end

local function OnError(message)
	Record(tostring(message))
	geterrorhandler()(message)
	return message
end

-- Runs fn(...). Returns true and what it returned, or false after reporting what went wrong.
function ns.Try(fn, ...)
	return xpcall(fn, OnError, ...)
end

function ns.GetProblems()
	return problems
end

-- Runs fn in a while, with its errors reported like any other's.
function ns.After(seconds, fn)
	C_Timer.After(seconds, function()
		ns.Try(fn)
	end)
end

-- The game refuses some calls from addons, in a fight above all. That is not an error in Lua:
-- the call simply does nothing and the game announces it with one of these events, which nobody
-- sees. They are kept with the errors, so that a frame that quietly stays put can be explained.
local function OnBlocked(_, addon, what)
	if addon == ADDON then
		Record(("The game refused to let Pug Unit Frames call %s."):format(tostring(what)))
	end
end

---------------------------------------------------------------------------
-- Events: modules register handlers here, Core owns the one event frame for game-wide events.
-- (Each unit frame listens for its own unit's events itself; see Frame.lua.)
---------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
local handlers = {}

function ns.On(event, fn)
	if not handlers[event] then
		handlers[event] = {}
		eventFrame:RegisterEvent(event)
	end
	table.insert(handlers[event], fn)
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
	for _, fn in ipairs(handlers[event]) do
		ns.Try(fn, event, ...)
	end
end)

ns.On("ADDON_ACTION_BLOCKED", OnBlocked)
ns.On("ADDON_ACTION_FORBIDDEN", OnBlocked)

---------------------------------------------------------------------------
-- Combat: unit frames are protected, so they can only be moved, sized, shown or re-pointed at
-- another unit by addon code while the player is out of combat.
---------------------------------------------------------------------------
local pending, order = {}, {}

-- Runs fn now, or as soon as combat ends. A later call with the same key replaces the earlier one.
-- Returns true when it ran right away.
function ns.RunOutOfCombat(key, fn)
	if InCombatLockdown() then
		if not pending[key] then
			order[#order + 1] = key
		end
		pending[key] = fn
		return false
	end
	fn()
	return true
end

ns.On("PLAYER_REGEN_ENABLED", function()
	local keys = order
	order = {}
	for _, key in ipairs(keys) do
		local fn = pending[key]
		pending[key] = nil
		ns.Try(fn)
	end
end)

---------------------------------------------------------------------------
-- Saved settings
---------------------------------------------------------------------------
-- PugUnitFramesDB = {                      -- shared by every character on the account
--     schema   = 3,                        -- how the profiles are laid out; 1 was version 0.2, 2 was 0.3.0 to 0.3.2
--     placesChecked = true,                -- loaded by 0.3.15 or later, which chooses starting places by the real screen
--     profiles = { [name] = profile },     -- every setting lives in a profile (Defaults.lua)
-- }
-- PugUnitFramesCharDB = { profile = name } -- per character: which profile it uses
--
-- The per-character file is what ties a character to its profile, so the addon never has to ask
-- the game for the character's name: that is one of the answers the game can seal, and a reload
-- in the middle of a fight would then have nothing to look the profile up by.
local SCHEMA = 3
local DEFAULT_PROFILE = "Default"
local MAX_PROFILE_NAME = 32

-- A profile name is shown in chat and in the options, and typed by the player: plain and short.
function ns.IsProfileName(name)
	return type(name) == "string" and #name >= 1 and #name <= MAX_PROFILE_NAME and not name:find("[%c|]")
end

-- Saved variables are plain text the player can edit, and they outlive versions of this addon,
-- so the files are checked on the way in and anything that is not what it should be is replaced.
local function LoadDatabase()
	local saved = PugUnitFramesDB
	if type(saved) ~= "table" then
		saved = {}
	end
	if type(saved.profiles) ~= "table" then saved.profiles = {} end
	-- Profiles written by an older version are brought along first (Defaults.Migrate). A file
	-- with no number, or one that is not a number, is read as the oldest layout.
	local from = type(saved.schema) == "number" and saved.schema or 1
	saved.schema = SCHEMA
	local placesChecked = saved.placesChecked == true
	saved.placesChecked = true
	for name, profile in pairs(saved.profiles) do
		if not ns.IsProfileName(name) or type(profile) ~= "table" then
			saved.profiles[name] = nil
		else
			ns.Defaults.Sanitize(ns.Defaults.Migrate(profile, from))
			if not placesChecked then
				ns.Defaults.Doubt(profile)
			end
		end
	end

	local own = PugUnitFramesCharDB
	if type(own) ~= "table" then
		own = {}
	end
	if not ns.IsProfileName(own.profile) then
		own.profile = DEFAULT_PROFILE
	end

	PugUnitFramesDB = saved
	PugUnitFramesCharDB = own
	ns.saved = saved
	ns.own = own
	ns.UseProfile(own.profile)
end

-- Makes the named profile this character's, creating it from the defaults if it is new.
function ns.UseProfile(name)
	local saved = ns.saved
	if not saved.profiles[name] then
		saved.profiles[name] = ns.Defaults.Fresh()
	end
	ns.own.profile = name
	ns.profileName = name
	ns.db = saved.profiles[name]
end

function ns.GetProfileNames()
	local names = {}
	for name in pairs(ns.saved.profiles) do
		names[#names + 1] = name
	end
	table.sort(names)
	return names
end

---------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------
local built = false

function ns.IsBuilt()
	return built
end

-- Brings every frame in line with the settings: called after a setting changes, a profile is
-- switched or imported. Sizes and positions wait for the end of a fight; the rest is immediate.
function ns.Refresh()
	if not built then
		return
	end
	ns.Style.Apply()
	ns.RunOutOfCombat("layout", function()
		-- Each on its own: one that fails is reported, and the others are still done.
		ns.Try(ns.Units.ApplyLayout)
		ns.Try(ns.Group.ApplyLayout)
		ns.Try(ns.Blizzard.Apply)
		ns.Try(ns.Movers.Sync)
	end)
	ns.Frame.RefreshAll()
end

ns.On("ADDON_LOADED", function(_, name)
	if name == ADDON then
		LoadDatabase()
		-- The game's own frames step aside now, before any of them has come up (see Blizzard.lua).
		ns.RunOutOfCombat("blizzard", ns.Blizzard.Apply)
	end
end)

-- Until version 0.2 this addon was called Free Unit Frames and lived in a folder of that name. A
-- copy of it left behind draws its own frames next to these, which looks like a bug in either.
local OLD_NAME = "FreeUnitFrames"

ns.On("PLAYER_LOGIN", function()
	if C_AddOns.IsAddOnLoaded(OLD_NAME) then
		ns.Print("|cffff4040" .. L["Free Unit Frames, this addon's old name, is still installed and is drawing a second set of frames. Delete the FreeUnitFrames folder from Interface\\AddOns and reload."] .. "|r")
	end
	-- The screen has its size now, which it had not when the settings were loaded.
	ns.Try(ns.Defaults.Settle)
	ns.Style.Apply()
	-- A reload in the middle of a fight starts in combat: the frames are then made when it ends.
	ns.RunOutOfCombat("build", function()
		-- The look as it is now, not as it was at login: a setting may have changed while the
		-- frames were waiting for a fight to end.
		ns.Style.Apply()
		ns.Units.Spawn()
		ns.Group.Spawn()
		ns.Blizzard.Apply()
		built = true
		ns.Frame.RefreshAll()
	end)
	ns.Options.Register()
end)

-- The screen's size can still change after that: the player's interface scale may come later than
-- the login, and can be changed at any time. The frames whose place is this addon's choice, not
-- the player's, are placed for it again.
local function OnScreenSize()
	local fine, moved = ns.Try(ns.Defaults.Settle)
	if fine and moved then
		ns.Refresh()
	end
end
ns.On("PLAYER_ENTERING_WORLD", OnScreenSize)
ns.On("UI_SCALE_CHANGED", OnScreenSize)
ns.On("DISPLAY_SIZE_CHANGED", OnScreenSize)

---------------------------------------------------------------------------
-- A tune
---------------------------------------------------------------------------
-- Ten presses play a tune: on a controller, on the keyboard (the arrow keys, then B and A), or
-- on the two mixed. The keys are only looked at, once a frame: nothing is captured and nothing
-- is bound, so every one of them goes on doing what it does.
--
-- FreeControl hides the same tune behind the same presses, and where both are installed each of
-- them sees every press. So the two share one global, the time until which the tune is playing:
-- whichever comes to the last press first sets it and plays, the other finds it set and stays
-- quiet. FreeControl 1.10.1 and 1.10.2 play without looking at it, so beside one of those the
-- tune is left to FreeControl, unless a press was made on the keyboard: up to 1.10.3 FreeControl
-- looks at the controller alone.
local TUNE = "Feather.ogg"
local TUNE_CHANNEL = "Master" -- the main channel: heard with Sound Effects switched off too
local TUNE_LENGTH = 12 -- seconds, rounded up
local PRESS_TIME = 2   -- seconds a press may come after the one before it
-- Up Up Down Down Left Right Left Right B A.
local CODE = { "U", "U", "D", "D", "L", "R", "L", "R", "B", "A" }
-- What a key says towards the code. A controller button that says nothing is a wrong press. Of
-- the keyboard only these six keys are looked at.
local PAD_SAYS = { PADDUP = "U", PADDDOWN = "D", PADDLEFT = "L", PADDRIGHT = "R", PAD2 = "B", PAD1 = "A" }
local KEYBOARD_SAYS = { UP = "U", DOWN = "D", LEFT = "L", RIGHT = "R", B = "B", A = "A" }
local PAD_KEYS = {
	"PADDUP", "PADDDOWN", "PADDLEFT", "PADDRIGHT", "PAD1", "PAD2", "PAD3", "PAD4",
	"PADLTRIGGER", "PADRTRIGGER", "PADLSHOULDER", "PADRSHOULDER", "PADLSTICK", "PADRSTICK",
	"PADBACK", "PADFORWARD", "PADPADDLE1", "PADPADDLE2", "PADPADDLE3", "PADPADDLE4",
}
local KEYBOARD_KEYS = { "UP", "DOWN", "LEFT", "RIGHT", "B", "A" }
local FREECONTROL = "FreeControl"
local PLAYS_UNASKED = { ["1.10.1"] = true, ["1.10.2"] = true }
local held = {}     -- [key] = true while it is down
local matched = 0   -- presses of the code made so far
local fromPad = {}  -- [n] = whether the n-th of them was made on the controller
local lastPress = 0 -- when the last one was made
-- For /pug tune: what was seen of the presses since the addon was loaded.
local mostMatched, lastSeen = 0, nil

-- A Nintendo pad has B and A the other way round. The game says how the pad in use is lettered,
-- which is what its own controller icons go by.
local function LetteredInReverse()
	if not (C_GamePad and C_GamePad.GetActiveDeviceID and C_GamePad.GetDeviceMappedState) then
		return false
	end
	local state = C_GamePad.GetDeviceMappedState(C_GamePad.GetActiveDeviceID())
	return state ~= nil and state.labelStyle == "Reverse"
end

local function TuneIsPlaying(now)
	local untilWhen = _G.FeatherTunePlayingUntil
	return type(untilWhen) == "number" and now < untilWhen
end

-- What became of the code the last time it was entered, for /pug status. The tune can only be
-- tried in the game, so that line says what this addon made of it.
local tuneNote

-- padOnly: every one of the ten presses was made on the controller.
local function PlayTune(now, padOnly)
	-- A FreeControl that plays without asking has counted these presses too, and is playing:
	-- but only if all of them were on the controller, the one thing it looks at.
	if padOnly and C_AddOns.IsAddOnLoaded(FREECONTROL) and PLAYS_UNASKED[C_AddOns.GetAddOnMetadata(FREECONTROL, "Version")] then
		tuneNote = L["left to FreeControl"]
		return
	end
	if PlaySoundFile(ns.ART .. TUNE, TUNE_CHANNEL) then
		_G.FeatherTunePlayingUntil = now + TUNE_LENGTH
		tuneNote = L["played"]
		return
	end
	tuneNote = L["could not be played"]
	-- Said once: with FreeControl beside this addon, both have just tried.
	if _G.FeatherTuneFailedAt ~= now then
		_G.FeatherTuneFailedAt = now
		ns.Print(L["Could not play Feather.ogg. Close the game completely and start it again; if it still will not play, install Pug Unit Frames again."])
	end
end

-- The same rules as FreeControl's, press for press.
local function WatchKeys()
	-- Until the first Up there are two keys to ask about. A key that is held counts once.
	if matched == 0 and not IsKeyDown("PADDUP") and not IsKeyDown("UP") then
		held.PADDUP, held.UP = nil, nil
		return
	end
	local now = GetTime()
	local pressedKey, presses = nil, 0
	for _, keys in ipairs({ PAD_KEYS, KEYBOARD_KEYS }) do
		for _, key in ipairs(keys) do
			local down = IsKeyDown(key)
			if down and not held[key] then
				pressedKey, presses = key, presses + 1
			end
			held[key] = down or nil
		end
	end
	if now - lastPress > PRESS_TIME then
		matched = 0 -- too slow: the next press starts over
	end
	if not pressedKey then
		return
	end
	lastSeen = pressedKey
	local onPad = KEYBOARD_SAYS[pressedKey] == nil
	local said = KEYBOARD_SAYS[pressedKey] or PAD_SAYS[pressedKey]
	-- A Nintendo pad has B and A the other way round. Asked only where it matters, at the end.
	if matched >= 8 and (pressedKey == "PAD1" or pressedKey == "PAD2") and LetteredInReverse() then
		said = said == "A" and "B" or "A"
	end
	local expected = CODE[matched + 1]
	if TuneIsPlaying(now) then
		-- While the tune plays, a press counts for nothing. Nine made and this one the tenth:
		-- FreeControl counted the same presses and came to the last one first.
		if matched == #CODE - 1 and presses == 1 and said == expected then
			tuneNote = L["left to FreeControl"]
		end
		return
	end
	lastPress = now
	if presses > 1 or said ~= expected then
		-- A wrong press starts over. Up is where the code starts, and a third Up in a row
		-- still leaves two.
		if presses == 1 and said == CODE[1] then
			if matched == 2 then
				fromPad[1] = fromPad[2]
			else
				matched = 1
			end
			fromPad[matched] = onPad
		else
			matched = 0
		end
		return
	end
	matched = matched + 1
	fromPad[matched] = onPad
	mostMatched = math.max(mostMatched, matched)
	if matched == #CODE then
		matched = 0
		local padOnly = true
		for index = 1, #CODE do
			padOnly = padOnly and fromPad[index]
		end
		PlayTune(now, padOnly)
	end
end

-- A client that cannot be asked about a key gets no watcher. An error in here is reported once,
-- like any other, and ends the watching: a tune is not worth an error a frame.
if IsKeyDown then
	local watcher = CreateFrame("Frame")
	watcher:SetScript("OnUpdate", function(self)
		if not ns.Try(WatchKeys) then
			self:Hide()
		end
	end)
end

-- /pug tune plays the tune without the presses and says, in one line to send along, what the
-- game answered and what was seen of the presses. It is in no list of commands: the tune is
-- for finding. The facts are for whoever has to mend it, so they are not translated.
local function TuneTest()
	local path = ns.ART .. TUNE
	local facts = { TUNE .. " on " .. TUNE_CHANNEL }
	local willPlay, handle = PlaySoundFile(path, TUNE_CHANNEL)
	if willPlay then
		_G.FeatherTunePlayingUntil = GetTime() + TUNE_LENGTH
	end
	facts[#facts + 1] = "the game said " .. tostring(willPlay) .. (handle ~= nil and (" (sound " .. tostring(handle) .. ")") or "")
	if C_UIFileAsset and C_UIFileAsset.IsKnownFile then
		facts[#facts + 1] = "known file " .. tostring(C_UIFileAsset.IsKnownFile(path))
	end
	if C_CVar and C_CVar.GetCVar then
		facts[#facts + 1] = ("sound %s at volume %s"):format(tostring(C_CVar.GetCVar("Sound_EnableAllSound")), tostring(C_CVar.GetCVar("Sound_MasterVolume")))
		facts[#facts + 1] = "controller input " .. tostring(C_CVar.GetCVar("GamePadEnable"))
	end
	if C_GamePad and C_GamePad.GetActiveDeviceID and C_GamePad.GetDeviceMappedState then
		local state = C_GamePad.GetDeviceMappedState(C_GamePad.GetActiveDeviceID())
		facts[#facts + 1] = "controller " .. (state and tostring(state.labelStyle) or "none")
	end
	facts[#facts + 1] = IsKeyDown and ("presses %d of %d, last %s"):format(mostMatched, #CODE, lastSeen or "none") or "keys cannot be asked about"
	if C_AddOns.IsAddOnLoaded(FREECONTROL) then
		facts[#facts + 1] = FREECONTROL .. " " .. tostring(C_AddOns.GetAddOnMetadata(FREECONTROL, "Version"))
	end
	ns.Print(L["Tune"] .. ": " .. table.concat(facts, "; ") .. ".")
end

---------------------------------------------------------------------------
-- /pug
---------------------------------------------------------------------------
-- For /pug status: what the client says about sealed ("secret") values right now.
local function DescribeSealing()
	if not C_Secrets.HasSecretRestrictions() then
		return L["this client does not seal values"]
	end
	local parts = {}
	parts[#parts + 1] = C_Secrets.ShouldUnitHealthMaxBeSecret("player") and L["maximum health sealed"] or L["maximum health open"]
	parts[#parts + 1] = C_Secrets.ShouldUnitPowerBeSecret("player") and L["power sealed"] or L["power open"]
	parts[#parts + 1] = C_Secrets.ShouldAurasBeSecret() and L["auras sealed"] or L["auras open"]
	parts[#parts + 1] = C_Secrets.ShouldUnitIdentityBeSecret("target") and L["target identity sealed"] or L["target identity open"]
	return table.concat(parts, ", ")
end

local function Status()
	local _, build, _, interface = GetBuildInfo()
	ns.Print(("%s %s. %s %s (%s)."):format(L["Version"], ns.version, L["Client"], tostring(interface), tostring(build)))
	ns.Print(("%s: %s. %s: %s."):format(L["Profile"], ns.profileName, L["Frames"],
		built and (ns.db.locked and L["locked"] or L["unlocked"]) or L["not built yet (waiting for the fight to end)"]))
	ns.Print(L["Sealed values"] .. ": " .. DescribeSealing() .. ".")
	ns.Print(L["Font"] .. ": " .. ns.Style.FontStatus() .. ".")
	ns.Print(L["Buff reminders"] .. ": " .. ns.Elements.Reminders.Status() .. ".")
	ns.Print(L["Time on the cast bar"] .. ": " .. ns.Elements.CastBar.Status() .. ".")
	ns.Print(L["Party pets"] .. ": " .. ns.Group.PetStatus() .. ".")
	ns.Print(L["Target of focus"] .. ": " .. ns.Units.FocusTargetStatus() .. ".")
	ns.Print(L["Dragon around the portrait"] .. ": " .. ns.Elements.Portrait.Status() .. ".")
	-- A shaman's totems, said apart: a failure in the asking is reported and the rest still printed.
	local asked, totems = ns.Try(ns.Elements.Totems.Status)
	if asked and totems then
		ns.Print(L["Totems"] .. ": " .. totems .. ".")
	end
	-- Said only once the code has been entered: until then the line would give the tune away.
	if tuneNote then
		ns.Print(L["Tune"] .. ": " .. tuneNote .. ".")
	end
	if #problems == 0 then
		ns.Print(L["No errors recorded."])
		return
	end
	ns.Print(("|cffff4040%s|r"):format(L["Errors recorded this session:"]))
	for index, problem in ipairs(problems) do
		ns.Print(("%d. (x%d) %s"):format(index, problem.count, problem.text))
	end
end

local function Help()
	ns.Print(L["Commands:"])
	ns.Print("  /pug  -  " .. L["open the options"])
	ns.Print("  /pug unlock  -  " .. L["show the handles and drag the frames"])
	ns.Print("  /pug lock  -  " .. L["put the handles away"])
	ns.Print("  /pug test  -  " .. L["show every frame for a look, and end it again"])
	ns.Print("  /pug reset <" .. table.concat(ns.Defaults.KINDS, "|") .. "|all>  -  " .. L["put a frame back where and how it started"])
	ns.Print("  /pug profile  -  " .. L["copy your settings out, or paste a set in"])
	ns.Print("  /pug status  -  " .. L["version, what the game is sealing, and any errors"])
end

local function Reset(what)
	if what == "all" then
		ns.Defaults.Reset(ns.db)
		ns.Print(L["Every frame is back to its starting place and settings."])
	elseif ns.Defaults.UNITS[what] then
		ns.Defaults.Reset(ns.db, what)
		ns.Print(L["Back to its starting place and settings:"] .. " " .. ns.Defaults.Label(what) .. ".")
	else
		ns.Print(L["Reset what?"] .. " /pug reset <" .. table.concat(ns.Defaults.KINDS, "|") .. "|all>")
		return
	end
	ns.Refresh()
	if InCombatLockdown() then
		ns.Print(L["You are in combat: sizes and positions change when the fight ends."])
	end
end

local function OnSlash(message)
	local command, rest = (message or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
	if command == "" or command == "options" or command == "config" then
		ns.Options.Open()
	elseif command == "unlock" or command == "move" then
		ns.Movers.SetLocked(false)
	elseif command == "lock" then
		ns.Movers.SetLocked(true)
	elseif command == "test" then
		ns.Units.SetTesting(not ns.Units.IsTesting())
	elseif command == "reset" then
		Reset(rest)
	elseif command == "profile" or command == "profiles" then
		ns.Profiles.ShowWindow()
	elseif command == "status" then
		Status()
	elseif command == "tune" then
		TuneTest()
	else
		Help()
	end
end

SLASH_PUGUNITFRAMES1 = "/pug"
SLASH_PUGUNITFRAMES2 = "/puf"
SLASH_PUGUNITFRAMES3 = "/pugunitframes"
SlashCmdList["PUGUNITFRAMES"] = function(message)
	ns.Try(OnSlash, message)
end
