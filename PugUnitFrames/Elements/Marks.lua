local ADDON, ns = ...

-- Small marks on the plate: the raid mark, a resurrection on its way and the answer to a ready
-- check ("marks"); in combat, and on the player's own frame resting ("combat", a setting of its
-- own since 0.3.6: on a raid frame it says little, the whole raid fights at once, and it starts
-- switched off there); and, for those who want them, the group leader's mark, the part someone
-- plays in the group (tank, healer, damage) and a flag for someone marked for fighting other
-- players. Those three start switched off: each has its own setting.
local Frame, Sealed = ns.Frame, ns.Sealed
local L = ns.L

local Marks = { name = "Marks" }

-- UNIT_FACTION is also what the game sends when a unit's flag for fighting players goes up or down.
Marks.events = { "UNIT_FLAGS", "UNIT_FACTION", "INCOMING_RESURRECT_CHANGED" }
Marks.worldEvents = {
	"RAID_TARGET_UPDATE", "PARTY_LEADER_CHANGED", "GROUP_ROSTER_UPDATE", "PLAYER_ROLES_ASSIGNED", "PLAYER_UPDATE_RESTING",
	"PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "READY_CHECK", "READY_CHECK_CONFIRM", "READY_CHECK_FINISHED",
}

local ART = ns.ART
local RAID_MARKS = "Interface\\TargetingFrame\\UI-RaidTargetingIcons" -- the game's own sheet of eight
local READY_ART = { ready = ART .. "Mark-Ready", notready = ART .. "Mark-NotReady", waiting = ART .. "Mark-Waiting" }
local READY_LINGER = 6 -- seconds the answers stay up after a ready check ends
local ROLE_ART = { TANK = ART .. "Mark-Tank", HEALER = ART .. "Mark-Healer", DAMAGER = ART .. "Mark-Damage" }

-- Resting is shown by this addon's moon or, for those who choose it (the setting restIcon, on
-- the player's frame), by the game's own picture for it: the sleeper's Zs that drift up beside
-- its player frame. That is one sheet of 42 small pictures, six across and seven down, which the
-- game plays through in a second and a half, over and over; it is played here the same way.
local REST_SHEET = "UI-HUD-UnitFrame-Player-Rest-Flipbook"
local REST_ACROSS, REST_DOWN, REST_SECONDS = 6, 7, 1.5
-- Each picture holds the whole climb: a small z at its lower left, larger ones above and to the
-- right of it. So it is drawn larger than the other marks and set up and to the right of the
-- moon's place by this much of its size, which puts the first z where the moon would sit and
-- lets the others rise from there.
local REST_SIZE, REST_RISE, REST_ASIDE = 1.75, 0.25, 0.29

-- The flag is white and takes the colour of the side its bearer fights for; amber for someone
-- who is everybody's enemy (a free-for-all area), or whose side the game does not name.
local SIDE = { Alliance = { 0.36, 0.58, 0.96 }, Horde = { 0.90, 0.26, 0.21 } }
local NO_SIDE = { 0.95, 0.74, 0.25 }

function Marks.Wanted(cfg)
	return cfg.marks or cfg.combat or cfg.leader or cfg.role or cfg.pvp or false
end

function Marks.Create(frame)
	-- Above the bars and the words.
	local holder = CreateFrame("Frame", nil, frame.body)
	holder:SetAllPoints(frame.body)
	holder:SetFrameLevel(frame.body:GetFrameLevel() + 8)

	local marks = { holder = holder }
	marks.raid = holder:CreateTexture(nil, "OVERLAY")
	marks.raid:SetTexture(RAID_MARKS)
	marks.leader = holder:CreateTexture(nil, "OVERLAY")
	marks.leader:SetTexture(ART .. "Mark-Leader")
	marks.state = holder:CreateTexture(nil, "OVERLAY")  -- resting or in combat
	marks.role = holder:CreateTexture(nil, "OVERLAY")   -- tank, healer or damage
	marks.pvp = holder:CreateTexture(nil, "OVERLAY")    -- marked for fighting other players
	marks.pvp:SetTexture(ART .. "Mark-PvP")
	marks.center = holder:CreateTexture(nil, "OVERLAY") -- ready check answer or resurrection
	frame.marks = marks
end

-- The game's resting picture and what plays it, made the first time someone chooses it. It has
-- a frame of its own, as the game's has: without its animation the picture is the whole sheet at
-- once, and an animation stops when its frame goes out of sight, so it is started each time the
-- frame comes into view, by whatever road that is.
local function MakeRest(marks)
	local rest = CreateFrame("Frame", nil, marks.holder)
	rest:Hide()
	rest.zs = rest:CreateTexture(nil, "OVERLAY")
	rest.zs:SetAllPoints(rest)
	rest.zs:SetAtlas(REST_SHEET)
	local loop = rest.zs:CreateAnimationGroup()
	loop:SetLooping("REPEAT")
	local flip = loop:CreateAnimation("FlipBook")
	flip:SetDuration(REST_SECONDS)
	flip:SetFlipBookRows(REST_DOWN)
	flip:SetFlipBookColumns(REST_ACROSS)
	flip:SetFlipBookFrames(REST_ACROSS * REST_DOWN)
	-- Nought for both: each picture is its share of the sheet, as the game's own frame has it.
	flip:SetFlipBookFrameWidth(0)
	flip:SetFlipBookFrameHeight(0)
	rest:SetScript("OnShow", function()
		loop:Play()
	end)
	rest:SetScript("OnHide", function()
		loop:Stop()
	end)
	marks.rest, marks.restLoop = rest, loop
end

-- The small marks that ride the plate's top edge side by side, in the order they stand in. One
-- that is switched off leaves no gap.
local EDGE_ROW = { "leader", "state", "role" }

function Marks.Layout(frame, cfg, on)
	local marks = frame.marks
	marks.holder:SetShown(on)
	if not on then
		return
	end
	local body, pixel = frame.body, frame.pixel
	local narrow = cfg.width < Frame.NARROW
	local small = Frame.MarkSize(cfg)
	local big = math.max(12, math.min(22, cfg.height * 0.5))
	local step = small + 2

	-- Which marks this frame has. One it has not stays hidden and is never looked up.
	local has = {
		raid = cfg.marks or false, state = cfg.combat or false, center = cfg.marks or false,
		leader = cfg.leader or false, role = cfg.role or false, pvp = cfg.pvp or false,
	}
	marks.has = has
	for key, wanted in pairs(has) do
		if not wanted then
			marks[key]:Hide()
		end
	end
	-- These two are drawn or not by their alpha, which the game sets from an answer that can be
	-- sealed; the regions themselves are simply there while the mark is wanted.
	marks.leader:SetShown(has.leader)
	marks.pvp:SetShown(has.pvp)

	-- A mark on the top edge reaches half its height into the plate. On a plate with two lines
	-- of text that is where the name begins, at the left end of the bar: there the row stands
	-- over a portrait at the left end, and where the left end is the bar's, at the right end of
	-- the edge, which only a very long name reaches.
	local rowAtRight = (frame.nameRow ~= nil and not narrow and cfg.portrait ~= "left") or false

	-- From the right corner inwards: the quest icon (Quest.lua draws it there), the flag, and
	-- the row when it stands at this end.
	local fromRight = cfg.quest and 1 or 0
	marks.pvp:ClearAllPoints()
	marks.pvp:SetSize(small, small)
	marks.pvp:SetPoint("CENTER", body, "TOPRIGHT", -(small * 0.5 + fromRight * step), 0)
	if has.pvp then
		fromRight = fromRight + 1
	end

	local fromLeft = 0
	for _, key in ipairs(EDGE_ROW) do
		local mark = marks[key]
		mark:ClearAllPoints()
		mark:SetSize(small, small)
		if key == "role" and narrow then
			-- A narrow frame has its raid mark on the top edge: the part played sits in the
			-- bottom left corner instead.
			mark:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", 2 * pixel, 2 * pixel)
		elseif has[key] and rowAtRight then
			mark:SetPoint("CENTER", body, "TOPRIGHT", -(small * 0.5 + fromRight * step), 0)
			fromRight = fromRight + 1
		elseif has[key] then
			mark:SetPoint("CENTER", body, "TOPLEFT", small * 0.5 + fromLeft * step, 0)
			fromLeft = fromLeft + 1
		end
	end
	-- A mark on the edge stands half over it: whatever is stacked over this end of the plate
	-- starts above that.
	frame.edgeLeft = fromLeft > 0 and small * 0.5 or 0

	-- The game's Zs in the moon's place, for whoever chose them (ShowState shows them).
	marks.zzz = (has.state and frame.kind == "player" and cfg.restIcon == "zzz") or false
	if marks.zzz and not marks.rest then
		MakeRest(marks)
	end
	if marks.rest then
		local size = small * REST_SIZE
		marks.rest:ClearAllPoints()
		marks.rest:SetSize(size, size)
		-- (At the right end of the edge it is not set aside: it would stand out past the plate.)
		marks.rest:SetPoint("CENTER", marks.state, "CENTER", rowAtRight and 0 or size * REST_ASIDE, size * REST_RISE)
		if not marks.zzz then
			marks.rest:Hide()
		end
	end

	marks.raid:ClearAllPoints()
	if frame.nameRow and not narrow then
		-- Two lines of text: the mark closes the name's line, at the right, clear of the name
		-- and of the icons above the plate. It keeps to the left of whatever rides the edge
		-- above that end of the bar (a portrait at the right end has the marks over itself).
		local size = math.min(big, 16)
		local clear = math.max(0, fromRight * step - (frame.barRight - pixel))
		marks.raid:SetSize(size, size)
		marks.raid:SetPoint("RIGHT", frame.health, "RIGHT", -(4 + clear), frame.nameRow)
	elseif not narrow and (ns.Elements.Auras.Room(cfg).above > 0 or ns.Elements.Totems.Above(cfg, frame.kind)) then
		-- One line of text and icons standing above the plate (buffs, debuffs, or the row of
		-- totems and hawks): inside, under the top edge, where it keeps clear of the icons (a
		-- long name runs under it).
		marks.raid:SetSize(big, big)
		marks.raid:SetPoint("TOP", body, "TOP", 0, -2 * pixel)
	else
		-- One line, or a narrow plate: the words have the inside, so the mark rides the middle
		-- of the top edge.
		marks.raid:SetSize(big, big)
		marks.raid:SetPoint("CENTER", body, "TOP", 0, 0)
	end

	marks.center:ClearAllPoints()
	marks.center:SetSize(big, big)
	marks.center:SetPoint("CENTER", body, "CENTER")
end

local function ShowState(frame, unit)
	local marks = frame.marks
	local state = marks.state
	local asleep = false -- resting, and shown by the game's Zs
	if UnitAffectingCombat(unit) then
		state:SetTexture(ART .. "Mark-Combat")
		state:Show()
	elseif frame.kind == "player" and IsResting() then
		asleep = marks.zzz
		if asleep then
			state:Hide()
		else
			state:SetTexture(ART .. "Mark-Rest")
			state:Show()
		end
	else
		state:Hide()
	end
	if marks.rest then
		marks.rest:SetShown(asleep)
	end
end

local function ShowRole(frame, unit)
	local role = frame.marks.role
	local art = ROLE_ART[Sealed.Role(unit) or ""]
	if art then
		role:SetTexture(art)
		role:Show()
	else
		role:Hide()
	end
end

local function ShowPvP(frame, unit)
	local pvp = frame.marks.pvp
	if UnitIsPVPFreeForAll(unit) then
		pvp:SetVertexColor(NO_SIDE[1], NO_SIDE[2], NO_SIDE[3])
		pvp:SetAlpha(1)
		return
	end
	local color = SIDE[UnitFactionGroup(unit) or ""] or NO_SIDE
	pvp:SetVertexColor(color[1], color[2], color[3])
	-- Whether the flag is up can be sealed (for a creature, or a player outside the group).
	Sealed.PvPToAlpha(pvp, unit)
end

local function ShowCenter(frame, unit)
	local center = frame.marks.center
	local ready = Sealed.ReadyCheckAnswer(unit)
	if ready and READY_ART[ready] then
		center:SetTexture(READY_ART[ready])
		center:Show()
	elseif Sealed.IsBeingResurrected(unit) then
		center:SetTexture(ART .. "Mark-Resurrect")
		center:Show()
	else
		center:Hide()
	end
end

function Marks.Update(frame, unit, event)
	local marks = frame.marks
	local has = marks.has
	if has.raid then
		Sealed.RaidMarkToTexture(marks.raid, unit)
	end
	if has.leader then
		Sealed.LeaderToAlpha(marks.leader, unit)
	end
	if has.state then
		ShowState(frame, unit)
	end
	if has.role then
		ShowRole(frame, unit)
	end
	if has.pvp then
		ShowPvP(frame, unit)
	end
	if has.center then
		ShowCenter(frame, unit)
		if event == "READY_CHECK_FINISHED" then
			-- The game forgets the answers a few seconds after the check ends; look again then.
			ns.After(READY_LINGER, function()
				if frame.unit and frame.active.Marks and frame.marks.has.center and UnitExists(frame.unit) then
					ShowCenter(frame, frame.unit)
				end
			end)
		end
	end
end

---------------------------------------------------------------------------
-- /pug status
---------------------------------------------------------------------------
-- The target's raid mark, for a report from the game: what the game answers when asked for it,
-- whether the mark is on the target frame, why not where it is not, and which frames have their
-- marks switched on at all. That answer is all a raid mark is drawn from, and only the game can
-- give it: nobody has yet said from the game that a mark was seen on one of these frames.
--
-- Read from a report: "the target has none" of a target the raid leader marked says that the
-- game keeps the mark from addons. "Has one (sealed)" of a target nobody marked says that the
-- game seals its "none" as well, which the drawing takes for a mark. "Has one" with "not drawn"
-- and no reason after it says that the fault is in here.
function Marks.Status()
	local units = ns.db.units
	local on = {}
	for _, kind in ipairs(ns.Defaults.KINDS) do
		if units[kind].enabled and units[kind].marks then
			on[#on + 1] = kind
		end
	end
	local where = L["marks on:"] .. " " .. (#on > 0 and table.concat(on, ", ") or "-")
	if not UnitExists("target") then
		return L["no target"] .. "; " .. where
	end
	local answer = Sealed.RaidMarkAnswer("target")
	if answer == "none" then
		return L["the target has none"] .. "; " .. where
	end
	local said = L["the target has one"] .. " (" .. (answer == "sealed" and L["sealed"] or tostring(answer)) .. "), "
	local cfg, frame = units.target, ns.Units.Get("target")
	if frame and frame.made.Marks and frame.marks.raid:IsVisible() then
		said = said .. L["drawn"]
	else
		local why
		if not cfg.enabled then
			why = L["frame switched off"]
		elseif not cfg.marks then
			why = L["the target frame has its marks switched off"]
		elseif not frame then
			why = L["not built yet (waiting for the fight to end)"]
		end
		said = said .. L["not drawn"] .. (why and " (" .. why .. ")" or "")
	end
	return said .. "; " .. where
end

Frame.Register(Marks)
