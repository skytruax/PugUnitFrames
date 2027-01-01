local ADDON, ns = ...

-- The toolbox: small helpers that have nothing to do with unit frames. Each has a switch of its
-- own on the Toolbox page of the options and starts switched off. So far there is one.
--
-- Zoom out while mounted. The player has two cameras, and each is where they left it:
--
--   * on foot, wherever the camera stands (the game keeps that itself);
--   * on a mount, further out than that by a percent, the slider of the Toolbox page.
--
-- Mounting glides from the first to the second and dismounting glides back. Both ends are exact:
-- where the camera stood on foot is measured at the moment of mounting and kept, and that is
-- where it returns, whatever was done to it on the mount. A player who zooms by hand while
-- mounted has chosen another camera for the mount: at the dismount its distance is put as a
-- percent of the camera on foot, and that is the slider's percent from then on.
--
-- 0.3.26, the first version, moved the camera out by an amount and back by the same amount, and
-- the author's word from the game was: "It doesn't remember where my camera was. The baseline
-- should be off-mount. Wherever I set the zoom out on mount slider to, should be relative to the
-- off mount camera setting, and it should remember both that position, and the on-mount position
-- every time, relative to off mount ... I want to choose my off mount camera, and my mount camera
-- and have it remember perfectly." An amount out and the same amount back is the same place only
-- if the game moves the camera as far as it is asked to, both ways, and if nobody touches it in
-- between. So nothing is reckoned any more: the camera is sent to a place and measured.
--
-- How it is moved: a glide of a second, a little every frame, which is how the game's own
-- controller code zooms (Blizzard_GamepadTargeting). Each frame's step is what the camera is
-- short of where it should be by then. When the second is over the camera is given a moment to
-- come to rest and is put right, as often as it takes. A camera that will not go where it is
-- sent is left where the game lets it: the game holds one at its farthest, and how far that is,
-- is the player's own setting of the game ("Max Camera Distance"), which this addon does not
-- touch.
--
-- What is kept lives in the character's own saved file, so a reload or a logout on a mount loses
-- nothing.
local Toolbox = {}
ns.Toolbox = Toolbox

local GLIDE = 1          -- seconds a zoom takes
local SETTLE = 1         -- seconds after a loading screen before the camera is looked at
local TINY = 1e-6        -- a distance not worth asking the game for: what rounding leaves over
local EXACT = 0.005      -- within this of where it was sent, the camera is there
local SAME = 0.05        -- within this of where it was last put back to, the camera on foot has not been touched
local HAND = 0.1         -- moved by more than this since it was put there: the player's own hand
local STILL = 0.001      -- moved by less than this since the frame before: at rest
local RESTS = 3          -- frames at rest before the camera is put right
local GIVE_UP = 3        -- seconds after a glide in which the camera is put right; then it is left
local NEAR = 0.5         -- a camera on foot closer than this has no percent to be taken of
local SHORT = 0.05       -- by this much short of where it was sent, a camera counts as held back
local FARTHEST = 200     -- no camera is this far away: a saved number beyond it is not believed

local mounted = false
local settled = false  -- the camera has had its moment since the last loading screen
local glide            -- while the camera is being moved: { from =, goal =, to = "ride" or "foot", t =, ... }
local broken           -- why the zooming has stopped for this session, or nil
local stepping = false -- a zoom is being asked of the game at this moment
-- For /pug status: glides out and back begun this session, how the last one ended ({ goal =,
-- at = }), and the percent last taken from the camera on a mount.
local outs, backs = 0, 0
local last, learned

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

local function CanMeasure()
	return type(GetCameraZoom) == "function"
end

-- How far away the camera is, or nil where the game does not say.
local function Distance()
	if not CanMeasure() then
		return nil
	end
	local distance = GetCameraZoom()
	if type(distance) == "number" and distance == distance and distance >= 0 then
		return distance
	end
	return nil
end

-- What is kept for this character:
--   foot  how far away the camera stood on foot, for as long as it is moved for a mount
--   ride  where it came to rest for the mount, once it has
--   pct   the percent it was last sent out by
--   was   where the camera was last put back to on foot. A camera found within a hair of that
--         at the next mount has not been touched, and the hair is what the last glide left
--         over: the camera on foot is then taken to be what it was, not what it is, or it would
--         wander by a hair a mount.
-- Saved variables are plain text and outlive versions, so what is found there is checked. 0.3.26
-- kept an amount (`out`) and where the camera had been before it (`from`): a camera still out by
-- an amount goes back to where it had been.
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
	if kept.foot == nil and Sound(kept.from) and Sound(kept.out) and kept.out > 0 then
		kept.foot = kept.from
	end
	kept.out, kept.from = nil, nil
	if not Sound(kept.foot) then
		kept.foot = nil
	end
	if not (kept.foot and Sound(kept.ride)) then
		kept.ride = nil
	end
	if not (kept.foot and Sound(kept.pct)) then
		kept.pct = nil
	end
	if not Sound(kept.was) then
		kept.was = nil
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

-- Ends the zooming for this session. What is kept stays in the saved file: the next login takes
-- the camera back to where it stood on foot.
local function Stop(why)
	broken = why
	Rest()
end

-- Slow at both ends, quick in the middle.
local function Ease(t)
	return t * t * (3 - 2 * t)
end

-- Asks the game to move the camera, out for an amount above nought and in for one below.
local function Zoom(by)
	stepping = true
	if by > TINY then
		CameraZoomOut(by)
	elseif by < -TINY then
		CameraZoomIn(-by)
	end
	stepping = false
end

-- The camera is where it was sent, or as near as the game lets it.
local function Done(to, goal, at)
	local kept = State()
	last = { goal = goal, at = at }
	Rest()
	if to == "ride" then
		kept.ride = at
	else
		kept.foot, kept.ride, kept.pct = nil, nil, nil
		kept.was = math.abs(goal - at) < SAME and goal or nil
	end
end

-- Asks for a step of the glide in hand and keeps count of what that glide has asked for.
local function Ask(now, by)
	now.asked = now.asked + by
	Zoom(by)
end

local function Step(elapsed)
	local at = Distance()
	if not at then
		return -- the game says nothing this frame: the next one asks again
	end
	local now = glide
	if now.t < 1 then
		-- On its way. How far the camera goes for what it is asked is the game's own business,
		-- and nothing says that it is the amount: the most it has gone so far for what it was
		-- asked says it. (The most, because a camera that takes its time to get where it is
		-- sent has not gone less far, only not yet: it is not asked again for what is on its
		-- way already.) Each frame asks for what is still missing so that everything asked adds
		-- up to where the camera should be by now, and never against the way.
		if math.abs(now.asked) > SHORT then
			local went = (at - now.from) / now.asked
			if went >= 0.1 and went <= 10 and (not now.goes or went > now.goes) then
				now.goes = went
			end
		end
		now.t = math.min(1, now.t + elapsed / GLIDE)
		local way = now.goal - now.from
		local by = way * Ease(now.t) / (now.goes or 1) - now.asked
		if way > 0 then
			by = math.max(0, by)
		else
			by = math.min(0, by)
		end
		now.last = at
		Ask(now, by)
		return
	end
	-- The second is over. The camera is given a moment to come to rest; if it is not where it
	-- was sent then, it is sent the rest of the way, and so on until it is. A push that moved
	-- nothing means that the game holds it (a camera at its farthest): it is left there, and so
	-- is one that will not come to rest at all (somebody else is moving it).
	now.since = now.since + elapsed
	now.rests = math.abs(at - now.last) < STILL and now.rests + 1 or 0
	now.last = at
	if now.since > GIVE_UP then
		return Done(now.to, now.goal, at)
	end
	if now.rests < RESTS then
		return -- still moving: a camera passing by where it was sent is not there yet
	end
	local short = now.goal - at
	if math.abs(short) < EXACT then
		return Done(now.to, now.goal, at)
	end
	if now.pushed and math.abs(at - now.pushed) < STILL then
		return Done(now.to, now.goal, at)
	end
	-- What it went for the last push says how much to ask for the rest; before any push, what
	-- it went for the glide.
	local went = now.pushed and (at - now.pushed) / now.push or now.goes or 1
	if went < 0.1 or went > 10 then
		went = 1 -- an answer like that is a hand on the wheel or a camera held back, not a measure
	end
	now.pushed, now.push, now.rests = at, short / went, 0
	Ask(now, now.push)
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

-- Sends the camera to a place: the mount's ("ride") or the one it had on foot ("foot").
local function Send(goal, to)
	local at = Distance()
	if not at then
		return -- the game does not say where the camera is just now: the next look tries again
	end
	if math.abs(goal - at) < EXACT then
		return Done(to, goal, at)
	end
	if to == "ride" then
		outs = outs + 1
	else
		backs = backs + 1
	end
	glide = { from = at, goal = goal, to = to, t = 0, since = 0, rests = 0, last = at, asked = 0 }
	mover:Show()
end

-- A player who moved the camera by hand on the mount has chosen where it is to stand on a
-- mount. Looked at when they dismount: if the camera is not where it came to rest for the mount,
-- its distance is put as a percent of the camera on foot, and the setting takes that. A camera
-- pulled in to where it stands on foot, or closer, is a look around and not a camera for the
-- mount: the percent stays what it was.
local function Learn(kept)
	local at = Distance()
	if not (at and kept.ride and kept.foot > NEAR) or math.abs(at - kept.ride) <= HAND then
		return
	end
	local spec = ns.Defaults.GENERAL_SPEC.mountZoomPercent
	local pct = (at / kept.foot - 1) * 100
	if pct < spec.low then
		return
	end
	learned = math.min(spec.high, pct)
	ns.db.mountZoomPercent = learned
	-- The slider of the options shows it, if the page is up.
	if ns.Options and ns.Options.Sync then
		ns.Try(ns.Options.Sync)
	end
end

-- Brings the camera in line with the settings and with whether the player is mounted. Called
-- when either changes; it is safe to call at any time, and does nothing where nothing changed.
-- `live` says that the game has just announced a mount or a dismount in the middle of play.
function Toolbox.Sync(live)
	if broken or not ns.own or not ns.db or not CanZoom() or not CanTell() or not CanMeasure() then
		return
	end
	local kept = State()
	if ns.db.mountZoom and mounted then
		if not kept.foot then
			-- From the camera on foot to the mount's: where it stands now is what it comes back to.
			local at = Distance()
			if not at then
				return
			end
			kept.foot = (kept.was and math.abs(at - kept.was) < SAME) and kept.was or at
			kept.ride, kept.pct = nil, nil
		end
		local pct = ns.db.mountZoomPercent
		if kept.pct == pct and (kept.ride or (glide and glide.to == "ride")) then
			return -- there already, or on its way
		end
		kept.pct, kept.ride = pct, nil
		Send(kept.foot * (1 + pct / 100), "ride")
	elseif kept.foot then
		if glide and glide.to == "foot" then
			return -- on its way back already
		end
		-- Off the mount in the middle of play, with the switch still ticked: what the player
		-- made of the camera up there is kept first. (The switch unticked on a mount keeps
		-- nothing, and neither does a camera found after a loading screen: the game may have
		-- put it anywhere.)
		if ns.db.mountZoom and live then
			Learn(kept)
		end
		kept.ride, kept.pct = nil, nil
		Send(kept.foot, "foot")
	end
end

local function Look(live)
	if CanTell() then
		mounted = IsMounted() and true or false
	end
	Toolbox.Sync(live)
end

-- After a login, a reload or any other loading screen the camera takes a moment to stand where
-- the game keeps it, and a camera asked too early would be measured wrong. So the look comes a
-- moment after the loading screen, and a mount the game announces before that (it may say so
-- while a character already mounted is still being drawn) waits for that look.
ns.On("PLAYER_MOUNT_DISPLAY_CHANGED", function()
	if settled then
		Look(true)
	end
end)
ns.On("PLAYER_ENTERING_WORLD", function()
	settled = false
	ns.After(SETTLE, function()
		settled = true
		Look()
	end)
end)

-- A percent as it is said: whole where it is whole.
local function Percent(pct)
	return (("%.1f"):format(pct):gsub("%.0$", "")) .. "%"
end

-- For /pug status. The facts are for whoever has to mend it, so they are not translated.
function Toolbox.Status()
	if not ns.db then
		return "the settings are not loaded yet"
	end
	if not CanZoom() then
		return "the game has no way here for an addon to zoom the camera"
	elseif not CanTell() then
		return "the game cannot be asked here whether you are mounted"
	elseif not CanMeasure() then
		return "the game does not say here how far away the camera is, and without that there is no place to send it back to"
	end
	local parts = {}
	parts[#parts + 1] = ns.db.mountZoom and ("on, " .. Percent(ns.db.mountZoomPercent)) or "off"
	if broken then
		parts[#parts + 1] = "stopped for this session: " .. broken
	end
	parts[#parts + 1] = mounted and "mounted" or "not mounted"
	local kept = ns.own and State()
	local distance = Distance()
	if kept and kept.foot then
		parts[#parts + 1] = ("the camera on foot stood at %.1f"):format(kept.foot)
		if kept.pct then
			local goal = kept.foot * (1 + kept.pct / 100)
			parts[#parts + 1] = ("for the mount it was sent to %.1f"):format(goal)
			-- A camera that did not get as far as it was sent: said in so many words, because
			-- from the saddle it looks like a zoom that does nothing.
			if kept.ride and kept.ride < goal - SHORT then
				parts[#parts + 1] = ("the game let it no further than %.1f: a camera at its farthest goes no further (the game's own setting Max Camera Distance)"):format(kept.ride)
			end
		end
	end
	if distance then
		parts[#parts + 1] = ("the camera is at %.1f"):format(distance)
	else
		parts[#parts + 1] = "the game does not say just now how far away the camera is"
	end
	if last then
		parts[#parts + 1] = ("the last glide was to %.1f and ended at %.1f"):format(last.goal, last.at)
	end
	if learned then
		parts[#parts + 1] = ("the percent was last taken from the camera on a mount: %s"):format(Percent(learned))
	end
	parts[#parts + 1] = ("glides out %d, back %d this session"):format(outs, backs)
	return table.concat(parts, "; ")
end
