local ADDON, ns = ...

-- The toolbox: small helpers that have nothing to do with unit frames. Each has a switch of its
-- own on the Toolbox page of the options and starts switched off. So far there is one.
--
-- Zoom out while mounted (0.3.26, the author's own wish): "when i mount it should zoom the camera
-- out 10 percent (let me adjust that in the options) once i dismount, it should zoom back in the
-- difference ... a smooth zoom when mount and dismount".
--
-- Mounting moves the camera out by a share of how far away it is, dismounting brings it back by
-- what was put on it. Both are a glide of a second: the camera is moved a little every frame,
-- which is how the game's own controller code zooms it (Blizzard_GamepadTargeting), and no
-- setting of the player's is touched for it.
--
-- What is brought back is what was put on, with one limit: the camera never ends closer than it
-- was before the mount. That takes care of a camera already at its farthest, which the game does
-- not let out any further, so that there is nothing to bring back; and of a player who pulled it
-- in by hand on the way. (How far the farthest is, is the player's own setting of the game, "Max
-- Camera Distance", which starts at its lowest on this client. This addon does not touch it.)
--
-- How far out the camera has been moved, and from where, is kept in the character's own saved
-- file: a reload or a logout on a mount does not lose what is owed, and the camera does not
-- creep outward over the days.
local Toolbox = {}
ns.Toolbox = Toolbox

local GLIDE = 1          -- seconds a zoom takes
local SETTLE = 1         -- seconds after a loading screen before the camera is looked at
local TINY = 1e-6        -- a distance not worth asking the game for: what rounding leaves over
local SHORT = 0.05       -- by this much short of where it was sent, a camera counts as held back
local FARTHEST = 200     -- no camera is this far away: a saved number beyond it is not believed
-- Where the game does not say how far away the camera is, this is taken for it: the farthest
-- the game's camera goes with its settings as they start.
local ASSUMED = 15

local mounted = false
local settled = false  -- the camera has had its moment since the last loading screen
local glide            -- { start =, goal =, t = } while the camera is being moved
local broken           -- why the zooming has stopped for this session, or nil
local stepping = false -- a zoom is being asked of the game at this moment
local outs, backs = 0, 0 -- glides out and back begun this session, for /pug status
local last             -- and of the last dismount: { asked =, had = }, what had been put on the camera and what of it was still there

-- The game's functions for it. The two that zoom are what its own key bindings and its
-- controller code call, and the third says how far away the camera is. All three are on the
-- list of this client's functions that the simulator is checked against (tools/sim/lab); none
-- is in the documentation the game generates of itself, so each is looked for before it is
-- called and /pug status says so where one is missing.
local function CanZoom()
	return type(CameraZoomIn) == "function" and type(CameraZoomOut) == "function"
end

local function CanTell()
	return type(IsMounted) == "function"
end

-- How far away the camera is, or nil where the game does not say.
local function Distance()
	if type(GetCameraZoom) ~= "function" then
		return nil
	end
	local distance = GetCameraZoom()
	if type(distance) == "number" and distance == distance and distance >= 0 then
		return distance
	end
	return nil
end

-- What is kept for this character: `out`, how far the camera has been moved out and not yet
-- brought back, and `from`, how far away it was before that. Saved variables are plain text and
-- outlive versions, so what is found there is checked.
local state
local function State()
	if state then
		return state
	end
	local own = ns.own
	local kept = own.mountZoom
	if type(kept) ~= "table" then
		kept = {}
		own.mountZoom = kept
	end
	local function Sound(number)
		return type(number) == "number" and number == number and number >= 0 and number <= FARTHEST
	end
	if not Sound(kept.out) then
		kept.out = 0
	end
	if not Sound(kept.from) then
		kept.from = nil
	end
	if not kept.from then
		kept.out = 0
	end
	if kept.out == 0 then
		kept.from = nil
	end
	state = kept
	return state
end

local mover = CreateFrame("Frame")
mover:Hide()

local function Rest()
	glide = nil
	mover:Hide()
end

-- Ends the zooming for this session. What is owed stays in the saved file: the next login
-- brings the camera back by it, as far as it really is out.
local function Stop(why)
	broken = why
	Rest()
end

-- Slow at both ends, quick in the middle.
local function Ease(t)
	return t * t * (3 - 2 * t)
end

local function Step(elapsed)
	local kept = State()
	glide.t = math.min(1, glide.t + elapsed / GLIDE)
	local last = glide.t >= 1
	local now = last and glide.goal or glide.start + (glide.goal - glide.start) * Ease(glide.t)
	local by = now - kept.out
	stepping = true
	if by > TINY then
		CameraZoomOut(by)
	elseif by < -TINY then
		CameraZoomIn(-by)
	end
	stepping = false
	if broken then
		return -- the game refused it (OnRefused below): nothing was moved, so nothing is noted
	end
	kept.out = now
	if last then
		if kept.out == 0 then
			kept.from = nil
		end
		Rest()
	end
end

mover:SetScript("OnUpdate", function(_, elapsed)
	-- An error here is reported like any other and ends the zooming: a camera is not worth an
	-- error a frame.
	if glide and not ns.Try(Step, elapsed) then
		stepping = false
		Stop("an error, which is on record below")
	end
end)

-- The game refuses some calls from addons and says so with an event, not with an error (Core
-- keeps those for /pug status). One that comes while the camera is being moved is taken for the
-- zoom's: asking again every frame would only pile them up.
local function OnRefused(_, addon)
	if addon == ADDON and (stepping or glide) then
		Stop("the game refused to let an addon zoom the camera")
	end
end
ns.On("ADDON_ACTION_BLOCKED", OnRefused)
ns.On("ADDON_ACTION_FORBIDDEN", OnRefused)

-- Brings the camera in line with the settings and with whether the player is mounted. Called
-- when either changes; it is safe to call at any time.
function Toolbox.Sync()
	if broken or not ns.own or not ns.db or not CanZoom() or not CanTell() then
		return
	end
	local kept = State()
	local goal = 0
	if ns.db.mountZoom and mounted then
		if not kept.from then
			kept.from = Distance() or ASSUMED
		end
		goal = kept.from * ns.db.mountZoomPercent / 100
	end
	if glide and math.abs(glide.goal - goal) < TINY then
		return -- already on its way there
	end
	if goal < kept.out then
		-- On its way back the camera is not to end closer than it was before the mount, plus
		-- what is still to stay on it. What it is short of that was never put on (the game holds
		-- a camera at its farthest) or was taken off by hand: it is not owed any more.
		local asked = kept.out
		local distance = Distance()
		if distance then
			local room = distance - (kept.from + goal)
			kept.out = goal + math.max(0, math.min(kept.out - goal, room))
		end
		if goal == 0 then
			last = { asked = asked, had = kept.out }
		end
	end
	-- However little is left to do, it is done: what is noted as put on the camera has to be
	-- what was asked of the game, or the camera would end a hair off after enough mounts.
	if math.abs(goal - kept.out) < TINY then
		kept.out = goal
		if goal == 0 then
			kept.from = nil
		end
		Rest()
		return
	end
	if goal > kept.out then
		outs = outs + 1
	else
		backs = backs + 1
	end
	glide = { start = kept.out, goal = goal, t = 0 }
	mover:Show()
end

local function Look()
	if CanTell() then
		mounted = IsMounted() and true or false
	end
	Toolbox.Sync()
end

-- After a login, a reload or any other loading screen the camera takes a moment to stand where
-- the game keeps it, and a camera asked too early would be measured wrong. So the look comes a
-- moment after the loading screen, and a mount the game announces before that (it may say so
-- while a character already mounted is still being drawn) waits for that look.
ns.On("PLAYER_MOUNT_DISPLAY_CHANGED", function()
	if settled then
		Look()
	end
end)
ns.On("PLAYER_ENTERING_WORLD", function()
	settled = false
	ns.After(SETTLE, function()
		settled = true
		Look()
	end)
end)

-- For /pug status. The facts are for whoever has to mend it, so they are not translated.
function Toolbox.Status()
	if not ns.db then
		return "the settings are not loaded yet"
	end
	if not CanZoom() then
		return "the game has no way here for an addon to zoom the camera"
	elseif not CanTell() then
		return "the game cannot be asked here whether you are mounted"
	end
	local parts = {}
	parts[#parts + 1] = ns.db.mountZoom and ("on, %d%%"):format(ns.db.mountZoomPercent) or "off"
	if broken then
		parts[#parts + 1] = "stopped for this session: " .. broken
	end
	parts[#parts + 1] = mounted and "mounted" or "not mounted"
	local kept = ns.own and State()
	local distance = Distance()
	if kept and kept.from then
		parts[#parts + 1] = ("out by %.1f from %.1f"):format(kept.out, kept.from)
		-- A camera that did not get as far as it was sent: said in so many words, because from
		-- the saddle it looks like a zoom that does nothing.
		if distance and not glide and distance < kept.from + kept.out - SHORT then
			parts[#parts + 1] = "the camera is nearer than that: at its farthest the game lets it no further (its own setting Max Camera Distance), or it was pulled in by hand"
		end
	end
	if distance then
		parts[#parts + 1] = ("the camera is at %.1f"):format(distance)
	else
		parts[#parts + 1] = ("the game does not say here how far away the camera is, so %d is taken for it"):format(ASSUMED)
	end
	if last then
		parts[#parts + 1] = ("at the last dismount %.1f of the %.1f put on it was still there"):format(last.had, last.asked)
	end
	parts[#parts + 1] = ("glides out %d, back %d this session"):format(outs, backs)
	return table.concat(parts, "; ")
end
