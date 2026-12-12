local ADDON, ns = ...

-- Buffs and debuffs as rows of icons beside the plate, and for group frames a light on the plate
-- in the colour of a debuff the player can remove.
--
-- On this client an addon may not ask which auras a unit has while the game keeps auras sealed,
-- which is above all in a fight: every such question is an error then, not a sealed answer.
-- What the game offers in its place is its own aura container: a frame an addon creates and
-- sets up (which unit, which auras, how many, in what rows), and which the game itself fills
-- with one button for each aura, in a fight and out of it. The addon makes the parts of a
-- button as the game creates it (an icon, a sweep for the time left, a count of stacks, a rim)
-- and hands them over; the game puts each aura on them. So this file never learns what any
-- aura is, and never asks.
--
-- Buffs and debuffs each have a side of the plate (above, below, left, right, or on it), and
-- every side in use has a container of its own. On a shared side the debuffs come first,
-- nearest the plate, and the buffs start on a fresh row after them.
--
-- The second half of the file is the reminders: the buffs the player's own class keeps up, each
-- with a fixed place beside the player's plate (at its right end or its left, as the player
-- likes), lit while it is on and gray and blinking while it is not. They are built from the same
-- parts, so they live here.
local Frame, Style, Sealed = ns.Frame, ns.Style, ns.Sealed
local L = ns.L

local Auras = { name = "Auras" }

-- The containers hear of auras changing themselves. This only waits for a fight to end, to
-- bring the buttons' look up to date where that had to wait.
Auras.worldEvents = { "PLAYER_REGEN_ENABLED" }

local GAP = 2
local SIDE_GAP = 4          -- between the plate and icons beside it
local STACK_GAP = 3         -- between the plate and icons above or below it (Frame.TakeAbove)
local LOOK_AFRESH = 1       -- seconds between fresh looks at the auras of a unit the game sends no news of
local LIGHT_WIDTH = 2       -- pixels of the removable-debuff light along the plate's rim
local PULSE = 0.55          -- seconds for that light to dim, and again to come back
local PULSE_LOW = 0.35      -- how far it dims

local SIDES = { "above", "below", "left", "right", "inside" }
local KINDS = { "debuffs", "buffs" } -- in the order they are laid out
local MINE = { debuffs = "myDebuffs", buffs = "myBuffs" }
local SIDE_OF = { debuffs = "debuffSide", buffs = "buffSide" }
local FILTER = { debuffs = "HARMFUL", buffs = "HELPFUL" }

function Auras.Wanted(cfg)
	return cfg.buffs > 0 or cfg.debuffs > 0 or (cfg.dispel and true or false)
end

---------------------------------------------------------------------------
-- What the settings ask for
---------------------------------------------------------------------------
-- Which sides of the plate have icons: per side, how many of each kind at most, and how many
-- rows and columns that can come to.
local function Sides(cfg)
	local sides = {}
	for _, kind in ipairs(KINDS) do
		-- Whole icons only: the game takes no half button, and a settings file can be edited by hand.
		local count = math.floor(cfg[kind])
		if count > 0 then
			local side = cfg[SIDE_OF[kind]]
			local there = sides[side] or { rows = 0, columns = 0 }
			there[kind] = count
			there.rows = there.rows + math.ceil(count / cfg.auraPerRow)
			there.columns = math.max(there.columns, math.min(count, cfg.auraPerRow))
			sides[side] = there
		end
	end
	return sides
end

-- The room the icons can take outside the plate, on each of its four sides. Group.lua keeps
-- the members of a group that far apart, so one member's icons never lie on the next one's plate.
function Auras.Room(cfg)
	local room = { above = 0, below = 0, left = 0, right = 0 }
	local step = cfg.auraSize + GAP
	local sides = Sides(cfg)
	for _, side in ipairs({ "above", "below" }) do
		local there = sides[side]
		if there then
			room[side] = STACK_GAP + there.rows * step - GAP
			-- Rows above or below start at the plate's left end and may run past its right end.
			room.right = math.max(room.right, there.columns * step - GAP - cfg.width)
		end
	end
	for _, side in ipairs({ "left", "right" }) do
		local there = sides[side]
		if there then
			room[side] = math.max(room[side], SIDE_GAP + there.columns * step - GAP)
			-- Rows beside the plate start at its top and may hang lower than its bottom edge.
			room.below = math.max(room.below, there.rows * step - GAP - cfg.height)
		end
	end
	return room
end

-- Whether the game is keeping auras sealed right now. While it is, the buttons the game has
-- made are closed to this addon.
local function AurasSealed()
	return C_Secrets.ShouldAurasBeSecret()
end

---------------------------------------------------------------------------
-- A button's parts
---------------------------------------------------------------------------
-- Sizes and letters the parts of one button from the settings. Only possible while auras are
-- not sealed (and as the game creates the button, which is when it first runs).
local function Dress(frame, part)
	local cfg, pixel, theme = frame.cfg, frame.pixel, Style.theme
	local size = cfg.auraSize
	if part.fills then
		-- A reminder's button lies exactly over the reminder, whatever size that is given.
		part.button:SetAllPoints(part.fills)
	else
		part.button:SetSize(size, size)
	end
	-- Icons on the plate itself let the mouse through, so a click there still picks the unit.
	part.button:EnableMouse(part.side ~= "inside")
	part.icon:ClearAllPoints()
	part.icon:SetPoint("TOPLEFT", part.button, "TOPLEFT", pixel, -pixel)
	part.icon:SetPoint("BOTTOMRIGHT", part.button, "BOTTOMRIGHT", -pixel, pixel)
	part.cooldown:ClearAllPoints()
	part.cooldown:SetAllPoints(part.icon)
	-- The time left as a number on the icon, written by the game itself, for those who want it.
	part.cooldown:SetHideCountdownNumbers(not ns.db.auraTimers)
	part.cooldown:SetCountdownFont(Style.TIMER_FONT)
	-- The count of stacks is always outlined: on a bright icon (Inner Fire, a paladin's seal)
	-- light figures with only a soft shadow cannot be read.
	Style.SetFont(part.count, size >= 20 and -1 or -3, true)
	part.count:SetTextColor(theme.text[1], theme.text[2], theme.text[3])
	if part.kind == "buffs" then
		-- A buff's rim is the theme's dark edge. A debuff's is coloured by the game, by its kind.
		part.edge:SetVertexColor(theme.edge[1], theme.edge[2], theme.edge[3])
	end
end

-- Called by the game for each button it creates for a group, before the button is closed to
-- addon code: this is the one moment to give it its parts. The game writes on a part the moment
-- it is handed over (a question mark for the icon, an empty count), so every part has its size
-- and its font first. `fills` is for a button with a place of its own (a reminder's): the
-- region it lies over.
local function MakeButton(frame, there, kind, button, fills)
	-- The rim is a white square behind the icon, tinted: dark for a buff, and for a debuff in
	-- the colour of its kind (magic, curse, disease, poison), which the game looks up on this
	-- addon's own colour curve.
	local edge = button:CreateTexture(nil, "BACKGROUND")
	edge:SetAllPoints(button)
	edge:SetColorTexture(1, 1, 1, 1)
	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) -- trims the icon's own border
	local cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
	cooldown:SetReverse(true)
	cooldown:SetDrawEdge(false)
	-- The stack count sits above the sweep.
	local top = CreateFrame("Frame", nil, button)
	top:SetAllPoints(button)
	top:SetFrameLevel(cooldown:GetFrameLevel() + 1)
	local count = top:CreateFontString(nil, "OVERLAY")
	count:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 0, 1)

	local part = { button = button, edge = edge, icon = icon, cooldown = cooldown, count = count, kind = kind, side = there.side, fills = fills }
	there.parts[#there.parts + 1] = part
	Dress(frame, part)

	button:SetIcon(icon)
	button:SetDurationCooldown(cooldown)
	button:SetApplicationCount(count)
	if kind == "debuffs" then
		button:AddDispelTypeTexture(edge, {
			style = Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset,
			showWhenHarmful = true, showWithoutDispelType = true,
			customDispelColorCurve = Style.debuffKindCurve,
		})
	end
	-- The game shows an aura's tooltip itself when the mouse is over its button.
	button:SetTooltipAnchorPoint("ANCHOR_BOTTOMRIGHT", 0, 0)
end

-- The light for a debuff the player can remove is a button too: one that the game shows while
-- there is such a debuff and hides while there is none. It is as large as the plate, lets the
-- mouse through, and all it has is four lines along the plate's rim, which the game tints by
-- the debuff's kind and which breathe while they are lit. A steady line is easy to miss in a
-- fight; one that breathes is not.
local DressLamp

local function MakeLamp(frame, button)
	local lamp = frame.auras.lamp
	button:SetAllPoints(frame.body)
	lamp.button = button
	lamp.lines = {}
	for index = 1, 4 do
		local line = button:CreateTexture(nil, "OVERLAY")
		line:SetColorTexture(1, 1, 1, 1)
		lamp.lines[index] = line
	end
	DressLamp(frame)
	for index = 1, 4 do
		button:AddDispelTypeTexture(lamp.lines[index], {
			style = Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset,
			showWhenHarmful = true, showWithoutDispelType = true,
			customDispelColorCurve = Style.debuffKindCurve,
		})
	end
	local pulse = button:CreateAnimationGroup()
	pulse:SetLooping("BOUNCE")
	local dim = pulse:CreateAnimation("Alpha")
	dim:SetFromAlpha(1)
	dim:SetToAlpha(PULSE_LOW)
	dim:SetDuration(PULSE)
	dim:SetSmoothing("IN_OUT")
	lamp.pulse = pulse
	button:AddAuraShownAnimation(pulse)
	-- The game passes every click on one of its aura buttons on to what lies under it. With the
	-- mouse switched off the pointer passes too, so the plate keeps its own tooltip.
	button:EnableMouse(false)
end

function DressLamp(frame)
	local lamp = frame.auras.lamp
	local width, button = LIGHT_WIDTH * frame.pixel, lamp.button
	local top, bottom, left, right = lamp.lines[1], lamp.lines[2], lamp.lines[3], lamp.lines[4]
	for index = 1, 4 do
		lamp.lines[index]:ClearAllPoints()
	end
	top:SetPoint("TOPLEFT", button, "TOPLEFT")
	top:SetPoint("TOPRIGHT", button, "TOPRIGHT")
	top:SetHeight(width)
	bottom:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT")
	bottom:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT")
	bottom:SetHeight(width)
	left:SetPoint("TOPLEFT", button, "TOPLEFT")
	left:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT")
	left:SetWidth(width)
	right:SetPoint("TOPRIGHT", button, "TOPRIGHT")
	right:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT")
	right:SetWidth(width)
end

-- Brings every button made so far in line with the settings, or notes that it has to wait.
local function DressAll(frame)
	local auras = frame.auras
	if AurasSealed() then
		auras.undressed = true
		return
	end
	auras.undressed = false
	for _, side in ipairs(SIDES) do
		local there = auras.sides[side]
		for _, part in ipairs(there and there.parts or {}) do
			Dress(frame, part)
		end
	end
	if auras.lamp.button then
		DressLamp(frame)
	end
end

---------------------------------------------------------------------------
-- A side's container
---------------------------------------------------------------------------
-- How far the reminders of the player's own buffs reach past the plate at this end of it. They
-- stand nearest the plate there, and the icons of that side start after them.
local function PastReminders(frame, side)
	return frame.reminderSide == side and frame.reminderRoom or 0
end

-- Where each side's container hangs on the plate, and which way its rows run from there: the
-- corner the rows start from, then right or left, then down or up. Returns the gap between icons.
local function Hang(frame, there, cfg)
	local container, body, pixel = there.container, frame.body, frame.pixel
	local flow = AnchorUtil.FlowDirection
	local corner, across, along = "TOPLEFT", flow.Right, flow.Down
	container:ClearAllPoints()
	if there.side == "above" then
		corner, along = "BOTTOMLEFT", flow.Up
		container:SetPoint("BOTTOMLEFT", body, "TOPLEFT", 0, frame.auraAbove)
	elseif there.side == "below" then
		container:SetPoint("TOPLEFT", body, "BOTTOMLEFT", 0, -frame.auraBelow)
	elseif there.side == "right" then
		container:SetPoint("TOPLEFT", body, "TOPRIGHT", SIDE_GAP + PastReminders(frame, "right"), 0)
	elseif there.side == "left" then
		corner, across = "TOPRIGHT", flow.Left
		container:SetPoint("TOPRIGHT", body, "TOPLEFT", -SIDE_GAP - PastReminders(frame, "left"), 0)
	else -- inside: from the bottom right corner of the health bar, towards the left
		corner, across, along = "BOTTOMRIGHT", flow.Left, flow.Up
		container:SetPoint("BOTTOMRIGHT", frame.health, "BOTTOMRIGHT", -pixel, pixel)
	end
	container:SetFlowLayoutAxis(AnchorUtil.FlowLayoutAxis.Horizontal)
	container:SetFlowLayoutAnchorPoint(corner)
	container:SetFlowLayoutGrowthDirection(across, along)
	-- A row holds as many icons as the settings say and no more: the game starts a new row when
	-- the next icon would make the row longer than this.
	local gap = there.side == "inside" and pixel or GAP
	container:SetFlowLayoutMaximumLineSize(cfg.auraPerRow * (cfg.auraSize + gap) - gap + 0.5)
	return gap
end

local function MakeSide(frame, side)
	local auras = frame.auras
	local container = CreateFrame("AuraContainer", nil, auras.holder, "CustomAuraContainerTemplate")
	local there = { container = container, side = side, groups = {}, parts = {} }
	auras.sides[side] = there
	return there
end

-- Sets one side's container up from the settings: `wanted` is what Sides() says of this side,
-- or nil when it has no icons now.
local function SetUpSide(frame, there, cfg, wanted)
	local container = there.container
	container:SetShown(wanted ~= nil)
	if not wanted then
		return
	end
	local gap = Hang(frame, there, cfg)
	for order, kind in ipairs(KINDS) do
		local count = wanted[kind] or 0
		local filter = FILTER[kind] .. (cfg[MINE[kind]] and "|PLAYER" or "")
		local layout = {
			elementSpacing = gap, lineSpacing = gap, groupLineSpacing = gap,
			-- Buffs start on a fresh row after the debuffs.
			forceNewLine = kind == "buffs",
			elementWidth = cfg.auraSize, elementHeight = cfg.auraSize, layoutIndex = order,
		}
		if count > 0 and not there.groups[kind] then
			-- The game makes the group's first buttons at once, and more whenever it needs them.
			container:AddAuraGroup(kind, filter, {
				maxFrameCount = count, layout = layout,
				initializeFrame = function(button)
					ns.Try(MakeButton, frame, there, kind, button)
				end,
			})
			there.groups[kind] = true
		elseif there.groups[kind] then
			container:SetAuraGroupEnabled(kind, count > 0)
			if count > 0 then
				container:SetAuraGroupMaxFrameCount(kind, count)
				container:SetAuraGroupFilterString(kind, filter)
				container:SetAuraGroupLayout(kind, layout)
			end
		end
	end
	if frame.unit then
		container:SetUnit(frame.unit)
	end
end

-- The light for a debuff the player can remove ("RAID" on a harmful aura means just that): a
-- container of its own with one slot, which is the game's word for a single aura on a button
-- that stays where it is put.
local function SetUpLamp(frame, cfg)
	local auras, lamp = frame.auras, frame.auras.lamp
	local wanted = cfg.dispel and true or false
	if wanted and not lamp.host then
		lamp.host = CreateFrame("AuraContainer", nil, auras.holder, "CustomAuraContainerTemplate")
		lamp.host:SetAllPoints(frame.body)
	end
	if wanted and not lamp.slot then
		lamp.host:AddAuraSlot("removable", "HARMFUL|RAID", {
			initializeFrame = function(button)
				ns.Try(MakeLamp, frame, button)
			end,
		})
		lamp.slot = true
	end
	if lamp.slot then
		lamp.host:SetShown(wanted)
		lamp.host:SetAuraSlotEnabled("removable", wanted)
		if frame.unit then
			lamp.host:SetUnit(frame.unit)
		end
	end
end

---------------------------------------------------------------------------
-- The element
---------------------------------------------------------------------------
function Auras.Create(frame)
	local holder = CreateFrame("Frame", nil, frame.body)
	holder:SetAllPoints(frame.body)
	holder:SetFrameLevel(frame.body:GetFrameLevel() + 7)
	frame.auras = { holder = holder, sides = {}, lamp = {}, undressed = false }
end

function Auras.Layout(frame, cfg, on)
	local auras = frame.auras
	auras.holder:SetShown(on)
	if not on then
		return
	end
	-- Rows above or below the plate start past whatever else is stacked there.
	local sides = Sides(cfg)
	frame.auraAbove = sides.above and Frame.TakeAbove(frame, 0) or 0
	frame.auraBelow = sides.below and Frame.TakeBelow(frame, 0) or 0
	-- Each side and the light are set up on their own: if the game will not have one of them,
	-- that one is reported and the others are still there.
	for _, side in ipairs(SIDES) do
		local there = auras.sides[side]
		if sides[side] and not there then
			there = MakeSide(frame, side)
		end
		if there then
			ns.Try(SetUpSide, frame, there, cfg, sides[side])
		end
	end
	ns.Try(SetUpLamp, frame, cfg)

	DressAll(frame)
end

-- Has every container look at its unit afresh. The game tells a container when the auras of
-- its unit change; it does not tell it that the unit now stands for someone else (a new
-- target, a group button handed to another member).
function Auras.Update(frame, unit, event)
	local auras = frame.auras
	-- A look that had to wait (the buttons were closed to the addon) is caught up with at the
	-- end of a fight, and whenever the frame is drawn afresh.
	if auras.undressed then
		DressAll(frame)
	end
	if event == "PLAYER_REGEN_ENABLED" then
		return
	end
	-- A fresh look takes every icon down and puts it up again (and the tooltip of the one under
	-- the mouse with it). A frame drawn afresh four times a second, as the target's target is
	-- because the game sends no news of that unit, has it once a second.
	local now = GetTime()
	if frame.pollEvery and auras.unit == unit and now - (auras.looked or 0) < LOOK_AFRESH then
		return
	end
	auras.unit, auras.looked = unit, now
	for _, side in ipairs(SIDES) do
		local there = auras.sides[side]
		if there then
			there.container:SetUnit(unit)
			there.container:UpdateAllAuras()
		end
	end
	if auras.lamp.host then
		auras.lamp.host:SetUnit(unit)
		auras.lamp.host:UpdateAllAuras()
	end
end

---------------------------------------------------------------------------
-- Reminders of the player's own class buffs
---------------------------------------------------------------------------
-- A mage without Arcane Intellect, a paladin without a blessing: the buffs a class keeps on
-- itself each have a place beside the player's plate. While the buff is on, its icon stands
-- there with its time left, like any buff icon. While it is not, the same icon is there in
-- gray, blinking.
--
-- The addon cannot ask whether the buff is on (in a fight nothing about auras may be asked), so
-- it does not: a place is two things, one over the other. Underneath is the reminder, drawn by
-- this addon and always there. Over it lies one of the game's aura buttons, set to the spells
-- of that buff and nothing else (a "slot", which may be filtered by spell for the player's own
-- helpful auras): the game shows it while the buff is on and hides it while it is not, in a
-- fight and out of it. Shown, it covers the reminder exactly.
--
-- For the cover to be exact, neither layer may be see-through. So the reminders are drawn in
-- full whatever the opacity of the frames is set to, and when the player's frame fades because
-- nothing is going on (Fade.lua) they do not fade with it: half a cover would let the reminder
-- blink through a buff that is on.
--
-- Only buffs of which the player knows a spell are reminded of, and only the ones nearly
-- everyone of a class keeps up: tools/class_buffs.py has the list and says what was left out.

-- BEGIN class buffs (written by tools/class_buffs.py from the game's spell names, build 1.60.1.71139)
local CLASS_BUFFS = {
	MAGE = {
		{ -- Arcane Intellect, Arcane Brilliance
			1459, 1460, 1461, 10156, 10157, 13326, 16876, 364161, 23028,
		},
		{ -- Ice Armor, Frost Armor, Mage Armor, Molten Armor
			506, 7302, 7320, 10219, 10220, 168, 1200, 7300, 7301, 12544, 12556, 15784,
			18100, 1283419, 6117, 22782, 22783, 428741, 428743, 429307, 456403,
		},
	},
	PRIEST = {
		{ -- Power Word: Fortitude, Prayer of Fortitude
			1243, 1244, 1245, 2791, 10937, 10938, 10939, 10940, 13864, 23947, 23948, 21562,
			21564, 450086,
		},
		{ -- Inner Fire
			588, 602, 624, 1006, 1254, 7128, 10951, 10952,
		},
		{ -- Divine Spirit, Prayer of Spirit
			14752, 14818, 14819, 16875, 27841, 27681,
		},
	},
	DRUID = {
		{ -- Mark of the Wild, Gift of the Wild
			1126, 5232, 5234, 5286, 5287, 6756, 8907, 8908, 9884, 9885, 16878, 24752,
			364163, 1291335, 1310503, 21849, 21850,
		},
		{ -- Thorns
			467, 782, 1075, 8914, 9756, 9910, 15438, 16877, 21335, 21337, 22128, 22351,
			22696, 25640, 25777, 438294, 438326, 1213813, 1213816, 1213834, 1236308, 1291338, 1312955,
		},
	},
	PALADIN = {
		{ -- Blessing of Might, Blessing of Wisdom, Blessing of Kings, Blessing of Light, Greater Blessing of Might, Greater Blessing of Wisdom, Greater Blessing of Kings
			19740, 19834, 19835, 19836, 19837, 19838, 25291, 19742, 19850, 19852, 19853, 19854,
			25290, 20217, 1213408, 26650, 25782, 25916, 25894, 25918, 25898,
		},
		{ -- Devotion Aura, Retribution Aura, Concentration Aura, Sanctity Aura, Fire Resistance Aura, Frost Resistance Aura, Shadow Resistance Aura
			465, 643, 1032, 1876, 8258, 10290, 10291, 10292, 10293, 17232, 1233344, 7294,
			8990, 10298, 10299, 10300, 10301, 13008, 420998, 449669, 463620, 463621, 1232703, 19746,
			20218, 19891, 19899, 19900, 19888, 19897, 19898, 19876, 19895, 19896,
		},
	},
	WARLOCK = {
		{ -- Demon Armor, Demon Skin, Fel Armor
			706, 1086, 11733, 11734, 11735, 12956, 13787, 687, 696, 20798, 403619,
		},
	},
	HUNTER = {
		{ -- Aspect of the Hawk, Aspect of the Monkey, Aspect of the Cheetah, Aspect of the Pack, Aspect of the Wild, Aspect of the Beast, Aspect of the Viper, Aspect of the Falcon
			13165, 14318, 14319, 14320, 14321, 14322, 25296, 25406, 13163, 5118, 13159, 20043,
			20190, 13161, 1299445, 1299446, 1299447, 34074, 415423, 415424, 415718, 469145,
		},
		{ -- Trueshot Aura
			19506, 20905, 20906, 1299346, 1299348,
		},
	},
}
-- END class buffs

local UNKNOWN_ICON = "Interface\\Icons\\INV_Misc_QuestionMark" -- the game's own, for a spell it has no icon for

local Reminders = { name = "Reminders" }
Reminders.buffs = CLASS_BUFFS -- for the test suite

-- What the player knows changes with a new spell or a talent. Dying takes every buff at once,
-- and the dead are not reminded of them.
Reminders.worldEvents = {
	"SPELLS_CHANGED", "LEARNED_SPELL_IN_SKILL_LINE", "PLAYER_ENTERING_WORLD",
	"PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "PLAYER_REGEN_ENABLED",
}
local KNOWLEDGE = { SPELLS_CHANGED = true, LEARNED_SPELL_IN_SKILL_LINE = true, PLAYER_ENTERING_WORLD = true }

-- The buffs of the player's class, or nil for a class that has none here.
local function PlayerBuffs()
	return CLASS_BUFFS[Sealed.PlayerClassFile() or ""]
end

function Reminders.Wanted(cfg, kind)
	return kind == "player" and cfg.reminders and PlayerBuffs() ~= nil or false
end

-- The first spell of a buff that the player knows, or nil. Each rank of a spell is a spell of
-- its own on this client, so every one is asked about.
local function FirstKnown(spells)
	for _, spell in ipairs(spells) do
		if C_SpellBook.IsSpellKnown(spell) then
			return spell
		end
	end
	return nil
end

-- One place: the reminder, and over it the game's button for the buff. The reminder is only
-- ever shown once its cover is there and whole: without one it would blink for good. `key` names
-- the place to the game, and is the class and the buff's number in its list: the game's button
-- is set to that buff's spells once, when it is made.
local function MakeSpot(frame, key, spells)
	local reminders = frame.reminders
	local spot = CreateFrame("Frame", nil, reminders.under)
	spot:Hide()
	spot.key = key
	spot.edge = spot:CreateTexture(nil, "BACKGROUND")
	spot.edge:SetAllPoints(spot)
	spot.edge:SetColorTexture(1, 1, 1, 1)
	spot.icon = spot:CreateTexture(nil, "ARTWORK")
	spot.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) -- trims the icon's own border
	spot.icon:SetDesaturated(true)
	local pulse = spot:CreateAnimationGroup()
	pulse:SetLooping("BOUNCE")
	local dim = pulse:CreateAnimation("Alpha")
	dim:SetFromAlpha(1)
	dim:SetToAlpha(PULSE_LOW)
	dim:SetDuration(PULSE)
	dim:SetSmoothing("IN_OUT")
	spot.pulse = pulse
	-- An animation stops with its frame going out of sight: it is started each time the
	-- reminder comes into view.
	spot:SetScript("OnShow", function()
		pulse:Play()
	end)

	local wanted = {}
	for _, spell in ipairs(spells) do
		wanted[spell] = true
	end
	reminders.host:AddAuraSlot(spot.key, "HELPFUL", {
		candidateFilters = { includeSpellIDs = wanted },
		initializeFrame = function(button)
			spot.covered = ns.Try(MakeButton, frame, reminders, "buffs", button, spot)
		end,
	})
	reminders.spots[key] = spot
	return spot
end

-- Switches a place on or off: the reminder, and with it the game's button over it.
local function SetSpot(frame, spot, on)
	if spot.on ~= on then
		spot.on = on
		frame.reminders.host:SetAuraSlotEnabled(spot.key, on)
		spot:SetShown(on)
	end
end

-- Which of the class's buffs the player knows, and where each one's place is: beside the end
-- of the plate, in a column as high as the plate, then the next column further out.
local function Arrange(frame)
	local reminders, cfg, pixel, theme = frame.reminders, frame.cfg, frame.pixel, Style.theme
	local size = cfg.auraSize
	local step = size + GAP
	local rows = math.max(1, math.floor((cfg.height + GAP) / step))
	-- The holder's corner at the plate, and which way the columns go from it.
	local corner, outward = "TOPLEFT", 1
	if frame.reminderSide == "left" then
		corner, outward = "TOPRIGHT", -1
	end
	local class = Sealed.PlayerClassFile() or ""
	local placed = {}
	for index, spells in ipairs(CLASS_BUFFS[class] or {}) do
		local key = class .. index
		local known = FirstKnown(spells)
		local spot = reminders.spots[key]
		if known and not spot then
			spot = MakeSpot(frame, key, spells)
		end
		if spot and known and spot.covered == true then
			local before = #placed
			placed[before + 1] = spot
			SetSpot(frame, spot, true)
			spot:ClearAllPoints()
			spot:SetPoint(corner, reminders.holder, corner, outward * math.floor(before / rows) * step, -(before % rows) * step)
			spot:SetSize(size, size)
			spot.edge:SetVertexColor(theme.edge[1], theme.edge[2], theme.edge[3])
			spot.icon:ClearAllPoints()
			spot.icon:SetPoint("TOPLEFT", spot, "TOPLEFT", pixel, -pixel)
			spot.icon:SetPoint("BOTTOMRIGHT", spot, "BOTTOMRIGHT", -pixel, pixel)
			if spot.spell ~= known then
				spot.spell = known
				spot.icon:SetTexture(C_Spell.GetSpellTexture(known) or UNKNOWN_ICON)
			end
		end
	end
	-- Every other place is put away: a buff the player no longer knows, and anything made for
	-- another class (a player's class does not change, but nothing here should rest on that).
	local standing = {}
	for _, spot in ipairs(placed) do
		standing[spot] = true
	end
	for _, spot in pairs(reminders.spots) do
		if not standing[spot] then
			SetSpot(frame, spot, false)
		end
	end
	reminders.placed = placed
	local columns = math.ceil(#placed / rows)
	reminders.holder:SetSize(math.max(1, columns * step - GAP), math.max(1, math.min(#placed, rows) * step - GAP))
	-- How far they reach past the plate: buff and debuff icons on that side start after them.
	frame.reminderRoom = #placed > 0 and SIDE_GAP + columns * step - GAP or 0
end

-- Brings the game's buttons in line with the settings, or notes that it has to wait.
local function DressCovers(frame)
	local reminders = frame.reminders
	if AurasSealed() then
		reminders.undressed = true
		return
	end
	reminders.undressed = false
	for _, part in ipairs(reminders.parts) do
		Dress(frame, part)
	end
end

function Reminders.Create(frame)
	-- At the height of the other icons, and in full whatever the frame's own opacity is (see above).
	local holder = CreateFrame("Frame", nil, frame.body)
	holder:SetFrameLevel(frame.body:GetFrameLevel() + 7)
	holder:SetIgnoreParentAlpha(true)
	local under = CreateFrame("Frame", nil, holder)
	under:SetAllPoints(holder)
	local host = CreateFrame("AuraContainer", nil, holder, "CustomAuraContainerTemplate")
	host:SetAllPoints(holder)
	-- The game's buttons hang on the container: with it above the reminders, so are they.
	host:SetFrameLevel(under:GetFrameLevel() + 2)
	host:SetUnit("player")
	-- spots: every place made so far, by its key. placed: the ones that are up, in their order.
	frame.reminders = { holder = holder, under = under, host = host, spots = {}, placed = {}, parts = {}, side = "beside", undressed = false }
end

function Reminders.Layout(frame, cfg, on)
	local reminders = frame.reminders
	reminders.holder:SetShown(on)
	if not on then
		frame.reminderRoom = 0
		return
	end
	-- At the plate's right end unless its left is asked for.
	frame.reminderSide = cfg.reminderSide == "left" and "left" or "right"
	reminders.holder:ClearAllPoints()
	if frame.reminderSide == "left" then
		reminders.holder:SetPoint("TOPRIGHT", frame.body, "TOPLEFT", -SIDE_GAP, 0)
	else
		reminders.holder:SetPoint("TOPLEFT", frame.body, "TOPRIGHT", SIDE_GAP, 0)
	end
	Arrange(frame)
	DressCovers(frame)
end

function Reminders.Update(frame, _, event)
	local reminders = frame.reminders
	if KNOWLEDGE[event] then
		local room = frame.reminderRoom
		Arrange(frame)
		-- Icons that stand on the same side start after the reminders, however many there are now.
		local beside = frame.active.Auras and frame.auras.sides[frame.reminderSide]
		if beside and frame.reminderRoom ~= room then
			Hang(frame, beside, frame.cfg)
		end
	end
	-- A look that had to wait (the buttons were closed to the addon) is caught up with at the
	-- end of a fight, and whenever the frame is drawn afresh.
	if reminders.undressed then
		DressCovers(frame)
	end
	reminders.under:SetShown(not UnitIsDeadOrGhost("player"))
	if event == nil then
		reminders.host:UpdateAllAuras()
	end
end

-- For /pug status: which buffs the player is being reminded of, by the names the game has for them.
function Reminders.Status()
	local cfg = ns.db.units.player
	if not (cfg.enabled and cfg.reminders) then
		return L["switched off"]
	end
	local buffs = PlayerBuffs()
	if not buffs then
		return L["none for this class"]
	end
	local names = {}
	for _, spells in ipairs(buffs) do
		local known = FirstKnown(spells)
		if known then
			names[#names + 1] = C_Spell.GetSpellName(known) or tostring(known)
		end
	end
	if #names == 0 then
		return L["no spell of this class's buffs known"]
	end
	return table.concat(names, ", ")
end

-- Before the icons: where those start beside the plate depends on how far the reminders reach.
Frame.Register(Reminders)
Frame.Register(Auras)
