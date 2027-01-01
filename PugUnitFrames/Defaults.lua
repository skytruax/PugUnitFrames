local ADDON, ns = ...

-- Every setting: what it starts as and what it may hold. The same description checks the saved
-- file when it is loaded, checks a set of settings a player pastes in, and tells the options
-- page which controls to draw.
local Defaults = {}
ns.Defaults = Defaults

local L = ns.L

-- The frames, in the order they are listed everywhere.
Defaults.KINDS = { "player", "target", "targettarget", "focus", "focustarget", "pet", "party", "partypet", "raid" }

-- The ones that are a group of frames, one for each member: placed by a corner, not the middle.
Defaults.GROUPED = { party = true, partypet = true, raid = true }

local LABELS = {
	player = "Player",
	target = "Target",
	targettarget = "Target of target",
	focus = "Focus",
	focustarget = "Target of focus",
	pet = "Pet",
	party = "Party",
	partypet = "Party pets",
	raid = "Raid",
}

function Defaults.Label(kind)
	return L[LABELS[kind]]
end

---------------------------------------------------------------------------
-- What a setting may hold
---------------------------------------------------------------------------
local function Bool() return { type = "bool" } end
local function Number(low, high, step) return { type = "number", low = low, high = high, step = step or 1 } end
local function Choice(...) return { type = "choice", choices = { ... } } end

-- Settings of the whole profile.
Defaults.GENERAL_SPEC = {
	theme = Choice("slate", "night", "hearth"),
	texture = Choice("smooth", "flat", "glass"),
	font = Choice("inter", "game"), -- the lettering: the addon's own font, or the game's
	fontSize = Number(8, 18, 1),
	outline = Bool(),      -- outlined text instead of a soft shadow
	shadows = Bool(),      -- a soft shadow under every plate
	smooth = Bool(),       -- bars glide to a new value instead of jumping
	farAlpha = Number(0.2, 0.9, 0.05), -- how see-through a group member out of range becomes
	alpha = Number(0.2, 1, 0.05),      -- how solid every frame is drawn
	locked = Bool(),
	tooltips = Choice("always", "calm", "never"), -- the game's unit tooltip when the mouse is over a frame; calm = out of combat
	hideAll = Bool(),      -- the game's own frames stay hidden also where ours for them is switched off
	-- the toolbox (Toolbox.lua): helpers that are not about unit frames, each off unless asked for
	mountZoom = Bool(),                  -- the camera stands further out while the player is mounted
	mountZoomPercent = Number(1, 100, 1), -- by this percent of where it stands on foot; not always a whole number: a camera the player chose by hand on a mount is kept as it is
}
Defaults.GENERAL_ORDER = {
	"theme", "texture", "font", "fontSize", "outline", "shadows", "smooth", "alpha", "farAlpha", "tooltips",
}
-- The settings on the options' Toolbox page, in the order they stand there.
Defaults.TOOLBOX_ORDER = { "mountZoom", "mountZoomPercent" }

Defaults.GENERAL = {
	theme = "slate",
	texture = "smooth",
	font = "inter",
	fontSize = 11,
	outline = false,
	shadows = false,
	smooth = true,
	farAlpha = 0.45,
	alpha = 1,
	locked = true,
	tooltips = "always",
	hideAll = false,
	mountZoom = false,
	mountZoomPercent = 10,
}

-- Which of the game's own frames step aside. Each is only hidden while ours for it is enabled,
-- unless the player asks for all of them to stay hidden regardless (hideAll, above).
-- The last is the game's rows of buff and debuff icons. Those stay unless the player says
-- otherwise: this addon's player frame starts without icons of its own.
Defaults.HIDE_ORDER = { "player", "target", "focus", "pet", "party", "raid", "castbar", "buffs" }
Defaults.HIDE = { player = true, target = true, focus = true, pet = true, party = true, raid = true, castbar = true, buffs = false }

-- Settings a frame can have. A frame has the ones its defaults list, and no others.
Defaults.UNIT_SPEC = {
	enabled = Bool(),
	x = Number(-4000, 4000, 1),       -- from the middle of the screen to the frame's anchor point
	y = Number(-4000, 4000, 1),
	width = Number(40, 500, 2),
	height = Number(14, 160, 1),
	scale = Number(0.5, 2, 0.05),
	powerHeight = Number(0, 30, 1),   -- 0: no power bar
	hideNoPower = Bool(),             -- no power bar for something that has no power to show
	color = Choice("class", "reaction", "health", "plain"), -- what colors the health bar
	roleColor = Bool(),               -- groups: a tank's bar and a healer's each in a color of their part, whatever colors the others'
	invert = Bool(),                  -- a dark bar, with the color where health is missing
	fill = Choice("right", "left", "up"), -- which way the bars fill
	healthText = Choice("none", "value", "short", "percent", "both", "percentShort", "max", "percentMax", "deficit"),
	powerText = Choice("none", "value", "short", "percent", "both", "percentShort", "max", "percentMax"),
	powerLarge = Bool(),              -- the power number in the health number's size, not two sizes smaller; off unless asked for
	name = Bool(),
	surname = Bool(),                 -- a character's surname after the first name (under it on a narrow frame)
	level = Bool(),
	levelBadge = Bool(),              -- the level on a small plate of its own, on the portrait where there is one; off unless asked for
	portrait = Choice("none", "left", "right"),
	mirror = Bool(),                  -- the portrait turned to look the other way
	buffs = Number(0, 32, 1),         -- how many buff icons at most; 0: none
	debuffs = Number(0, 32, 1),
	auraSize = Number(10, 44, 1),
	auraPerRow = Number(1, 20, 1),
	buffSide = Choice("below", "above", "right", "left", "inside"),   -- where the buff icons stand
	debuffSide = Choice("below", "above", "right", "left", "inside"), -- and the debuff icons
	myBuffs = Bool(),                 -- of the buffs, only the ones the player cast
	myDebuffs = Bool(),               -- of the debuffs, only the ones the player put there
	auraTime = Bool(),                -- the time left on an icon in figures, besides the sweep (one switch for every frame up to 0.3.22)
	cure = Bool(),                    -- a right click on a debuff casts the player's own spell that removes it, on whoever has it
	reminders = Bool(),               -- the player's frame: the class's own buffs beside it, gray and blinking while one is missing
	reminderSide = Choice("right", "left"), -- and the end of the plate they stand at
	castbar = Bool(),
	castHeight = Number(6, 30, 1),
	castLocked = Bool(),              -- the cast bar green for a cast that can be interrupted and red for one that cannot, not the cast's gold for both
	castTime = Choice("none", "left", "both"), -- the cast's time in numbers on its bar: what is left, or that and the whole
	threat = Bool(),                  -- an outline while the unit is being attacked
	range = Bool(),                   -- fade who is out of range: a group member as the game judges it, the target and the focus by the reach of the player's own spells
	heals = Bool(),                   -- healing on its way, past the end of the health bar
	absorbs = Bool(),                 -- shields that soak up damage, drawn after the health as healing on its way is
	marks = Bool(),                   -- raid mark, ready check, resurrection
	combat = Bool(),                  -- in combat, and on the player's frame resting (part of "marks" up to 0.3.5)
	restIcon = Choice("moon", "zzz"), -- the player's frame: resting shown by the addon's moon, or by the game's own rising Zs
	leader = Bool(),                  -- the group leader's mark
	role = Bool(),                    -- tank, healer or damage
	pvp = Bool(),                     -- a flag on someone marked for fighting other players
	elite = Bool(),                   -- a dragon beside the level of an elite or rare creature
	portraitDragon = Choice("never", "rare", "all"), -- the game's large dragon around the portrait: of nobody, of rares, of elites as well (as it starts)
	quest = Bool(),                   -- Questie's icon on a creature that a quest of the player's needs
	happiness = Bool(),               -- a hunter's pet: how it feels
	highlight = Bool(),               -- a bright line around the group member the player has targeted
	calm = Number(0.1, 1, 0.05),      -- how solid the frame is drawn outside a fight with no target; 1: always in full
	hideInGroup = Bool(),             -- the player's frame stays away while in a party or raid
	dispel = Bool(),                  -- light the frame up in the color of a debuff the player can remove
	points = Bool(),                  -- combo points on the target
	totems = Bool(),                  -- what stands in the player's totem slots: a shaman's totems, a hunter's hawks
	totemSide = Choice("below", "above"), -- and whether that row stands under the plate or over it
	-- groups
	growth = Choice("down", "up", "right", "left"), -- where the next member goes
	spacing = Number(0, 40, 1),
	showPlayer = Bool(),              -- the player among the party
	ownPlace = Choice("first", "last"), -- party: where the player stands among them, where included
	showSolo = Bool(),                -- the party frames with only the player on them, when not in a group
	byRole = Bool(),                  -- party: tanks first, then healers, then the rest
	perColumn = Number(1, 40, 1),     -- raid: members before the next column starts
	columnGrowth = Choice("right", "left", "down", "up"),
	columnSpacing = Number(0, 60, 1),
	scaleSmall = Number(0.5, 2, 0.05), -- raid: how much larger the frames are with up to 10 players
	scaleMid = Number(0.5, 2, 0.05),   -- raid: ... with up to 20
	hideParty = Bool(),                -- raid: while in a raid the party frames step aside for these
}

-- The options page shows a frame's settings a section at a time, in this order (it has the
-- sections' names).
Defaults.UNIT_SECTIONS = {
	{ key = "frame", keys = {
		"enabled", "width", "height", "scale", "calm", "hideInGroup",
		"growth", "spacing", "showPlayer", "ownPlace", "showSolo", "byRole", "perColumn", "columnGrowth", "columnSpacing", "scaleSmall", "scaleMid",
		"hideParty",
	} },
	{ key = "bars", keys = {
		"color", "roleColor", "invert", "fill", "powerHeight", "hideNoPower", "heals", "absorbs", "castbar", "castHeight", "castLocked", "castTime", "points", "totems", "totemSide",
	} },
	{ key = "text", keys = {
		"name", "surname", "level", "levelBadge", "healthText", "powerText", "powerLarge", "portrait", "mirror",
	} },
	{ key = "marks", keys = {
		"marks", "combat", "restIcon", "leader", "role", "pvp", "elite", "portraitDragon", "quest", "happiness", "threat", "range", "highlight", "dispel",
	} },
	{ key = "icons", keys = {
		"buffs", "buffSide", "myBuffs", "debuffs", "debuffSide", "myDebuffs", "cure", "auraSize", "auraPerRow", "auraTime", "reminders", "reminderSide",
	} },
}

-- Every setting of a frame, in the order of the sections.
Defaults.UNIT_ORDER = {}
for _, section in ipairs(Defaults.UNIT_SECTIONS) do
	for _, key in ipairs(section.keys) do
		Defaults.UNIT_ORDER[#Defaults.UNIT_ORDER + 1] = key
	end
end

-- How each frame starts out. Version 0.3 changed some of this (portraits, the party's buffs and
-- health numbers, room for long names): Defaults.Migrate below brings older profiles along.
-- Version 0.3.4 changed more of it, to the settings the addon's author plays with: larger
-- frames, health as an amount, cast bars and levels on the party, no shadows, no raid frames
-- unless they are switched on. That is for new settings only (a new profile, a reset): what a
-- player already has is left as it is, sizes and places included.
--
-- The places here (x, y) are the close arrangement, which fits a screen of 1365 by 768 units
-- (16:9 at the game's own interface scale). A wider screen starts with the frames further apart:
-- see WIDE_PLACES below.
Defaults.UNITS = {
	player = {
		enabled = true, x = -290, y = -210, width = 232, height = 46, scale = 1.15, powerHeight = 12,
		color = "class", healthText = "value", powerText = "value", powerLarge = false, name = true, surname = true, level = true, levelBadge = false, portrait = "left",
		buffs = 0, debuffs = 0, myDebuffs = false, auraSize = 22, auraPerRow = 9, buffSide = "above", debuffSide = "above", auraTime = true, cure = true, reminders = true, reminderSide = "right",
		castbar = true, castHeight = 20, castLocked = false, castTime = "both", threat = true, heals = true, marks = true, combat = true, totems = true, totemSide = "below",
		restIcon = "moon", leader = false, role = false, pvp = false,
		invert = false, fill = "right", mirror = false, myBuffs = false, absorbs = true, calm = 1, hideInGroup = false,
	},
	-- The target has its raid mark from the start since 0.3.22: from 0.3.4 it started without,
	-- and a player looked for the raid leader's mark there and took it for missing. Nothing is
	-- drawn for a target nobody marked. The in-combat mark stays switched off, as since 0.3.4.
	target = {
		enabled = true, x = 290, y = -210, width = 232, height = 46, scale = 1.15, powerHeight = 12,
		color = "class", healthText = "value", powerText = "value", powerLarge = false, name = true, surname = true, level = true, levelBadge = false, portrait = "right",
		buffs = 6, debuffs = 18, myDebuffs = false, auraSize = 22, auraPerRow = 9, buffSide = "above", debuffSide = "above", auraTime = true, cure = true,
		castbar = true, castHeight = 20, castLocked = true, castTime = "both", marks = true, combat = false, points = true,
		leader = false, role = false, pvp = false, elite = true, portraitDragon = "all", quest = true, range = false,
		invert = false, fill = "right", mirror = false, myBuffs = false, absorbs = true, hideNoPower = true,
	},
	targettarget = {
		enabled = true, x = 504, y = -219, width = 140, height = 28, scale = 1, powerHeight = 4,
		color = "class", healthText = "none", powerText = "none", powerLarge = false, name = true, surname = true, level = false, levelBadge = false, portrait = "none",
		buffs = 0, debuffs = 0, myDebuffs = false, auraSize = 18, auraPerRow = 6, buffSide = "below", debuffSide = "below", auraTime = true, cure = true,
		marks = true, combat = true, leader = false, role = false, pvp = false, elite = true, portraitDragon = "all", quest = true,
		invert = false, fill = "right", mirror = false, myBuffs = false, absorbs = true, hideNoPower = true,
	},
	focus = {
		enabled = true, x = -250, y = -125, width = 200, height = 40, scale = 1.3, powerHeight = 6,
		color = "class", healthText = "percent", powerText = "none", powerLarge = false, name = true, surname = true, level = false, levelBadge = false, portrait = "left",
		buffs = 0, debuffs = 6, myDebuffs = false, auraSize = 20, auraPerRow = 8, buffSide = "above", debuffSide = "above", auraTime = true, cure = true,
		castbar = true, castHeight = 12, castLocked = true, castTime = "both", marks = true, combat = true,
		leader = false, role = false, pvp = false, elite = true, portraitDragon = "all", quest = true, range = false,
		invert = false, fill = "right", mirror = false, myBuffs = false, absorbs = true, hideNoPower = true,
	},
	-- Whom the focus has targeted, since 0.3.13: the target's target frame over again, for the
	-- focus. Where it starts is beside the focus frame, wherever that stands (BesideFocus below):
	-- the place here is where that comes to for a focus that starts as this file has it.
	focustarget = {
		enabled = true, x = -460, y = -137, width = 140, height = 28, scale = 1, powerHeight = 4,
		color = "class", healthText = "none", powerText = "none", powerLarge = false, name = true, surname = true, level = false, levelBadge = false, portrait = "none",
		buffs = 0, debuffs = 0, myDebuffs = false, auraSize = 18, auraPerRow = 6, buffSide = "below", debuffSide = "below", auraTime = true, cure = true,
		marks = true, combat = true, leader = false, role = false, pvp = false, elite = true, portraitDragon = "all", quest = true,
		invert = false, fill = "right", mirror = false, myBuffs = false, absorbs = true, hideNoPower = true,
	},
	pet = {
		enabled = true, x = -496, y = -219, width = 124, height = 28, scale = 1, powerHeight = 4,
		color = "reaction", healthText = "none", powerText = "none", powerLarge = false, name = true, surname = true, level = false, levelBadge = false, portrait = "none",
		buffs = 0, debuffs = 0, myDebuffs = false, auraSize = 18, auraPerRow = 6, buffSide = "below", debuffSide = "below", auraTime = true, cure = true,
		castbar = false, castHeight = 10, castLocked = false, castTime = "left", threat = true, heals = true, marks = false, combat = false,
		invert = false, fill = "right", mirror = false, myBuffs = false, absorbs = true, calm = 1, happiness = true,
	},
	party = {
		enabled = true, x = -671, y = 330, width = 200, height = 40, scale = 1.2, powerHeight = 6,
		color = "class", healthText = "value", powerText = "none", powerLarge = false, name = true, surname = true, level = true, levelBadge = false, portrait = "left",
		buffs = 8, debuffs = 4, myDebuffs = false, auraSize = 20, auraPerRow = 8, buffSide = "above", debuffSide = "right", auraTime = true, cure = true,
		castbar = true, castHeight = 13, castLocked = false, castTime = "left", threat = true, range = true, heals = true, marks = true, combat = true, dispel = true,
		leader = false, role = false, pvp = false,
		growth = "down", spacing = 12, showPlayer = false, ownPlace = "first", showSolo = false, roleColor = false,
		invert = false, fill = "right", mirror = true, myBuffs = false, absorbs = true, highlight = true, byRole = false,
	},
	-- The pets of the others in the party (the player's own has the pet frame above), as their
	-- own small group since 0.3.12, drawn like that pet frame. Where it starts is beside the party
	-- frames, wherever those stand (BesideParty below): the place here is where that comes to
	-- for a party that starts as this file has it.
	partypet = {
		enabled = true, x = -311, y = 330, width = 124, height = 28, scale = 1, powerHeight = 4,
		color = "reaction", healthText = "none", powerText = "none", powerLarge = false, name = true, surname = true, level = false, levelBadge = false, portrait = "none",
		buffs = 0, debuffs = 0, myDebuffs = false, auraSize = 18, auraPerRow = 6, buffSide = "below", debuffSide = "below", auraTime = true, cure = true,
		threat = true, range = true, heals = true, marks = false, combat = false,
		growth = "down", spacing = 6,
		invert = false, fill = "right", mirror = false, myBuffs = false, absorbs = true, highlight = true,
	},
	raid = {
		enabled = false, x = -640, y = 250, width = 82, height = 40, scale = 1, powerHeight = 3,
		color = "class", healthText = "none", powerText = "none", powerLarge = false, name = true, surname = true, level = false, levelBadge = false, portrait = "none",
		buffs = 0, debuffs = 2, myDebuffs = false, auraSize = 15, auraPerRow = 2, buffSide = "inside", debuffSide = "inside", auraTime = true, cure = true,
		threat = true, range = true, heals = true, marks = true, combat = false, dispel = true,
		leader = false, role = false, pvp = false,
		growth = "down", spacing = 4, perColumn = 5, columnGrowth = "right", columnSpacing = 6,
		scaleSmall = 1.3, scaleMid = 1.15, hideParty = true, roleColor = false,
		invert = false, fill = "right", mirror = false, myBuffs = false, absorbs = true, highlight = true,
	},
}

---------------------------------------------------------------------------
-- Checking
---------------------------------------------------------------------------
-- A number is kept if it is one, inside its range. It is not pulled onto its step: the steps are
-- what the options page moves by, and a hand-edited 137 is as good a width as 136.
local function Fits(spec, value)
	if spec.type == "bool" then
		return type(value) == "boolean"
	elseif spec.type == "number" then
		-- value == value is false only for NaN, which would poison every size it touched.
		return type(value) == "number" and value == value and value >= spec.low and value <= spec.high
	end
	for _, choice in ipairs(spec.choices) do
		if value == choice then
			return true
		end
	end
	return false
end
Defaults.Fits = Fits

-- A setting that was split off another one. Where a frame's settings do not have it yet, it
-- takes the other's value: up to 0.3.5 the in-combat mark came and went with "marks", and a
-- frame keeps it, or stays without it, as it was. (A frame that has neither starts as this
-- version starts it.)
local SPLIT_FROM = { combat = "marks" }

local function Inherit(cfg)
	for key, from in pairs(SPLIT_FROM) do
		if cfg[key] == nil and type(cfg[from]) == "boolean" then
			cfg[key] = cfg[from]
		end
	end
end

-- Makes `into` hold exactly the keys of `defaults`, each with a value its spec allows.
local function Conform(into, defaults, specs)
	for key in pairs(into) do
		if defaults[key] == nil then
			into[key] = nil
		end
	end
	for key, default in pairs(defaults) do
		if not Fits(specs[key], into[key]) then
			into[key] = default
		end
	end
	return into
end

---------------------------------------------------------------------------
-- Profiles from an older version
---------------------------------------------------------------------------
-- The saved file carries a number that says how its profiles are laid out (Core.lua). This is
-- what changed between 1 (version 0.2) and 2 (version 0.3).
--
-- Some frames start out differently now. A setting that still holds its old starting value is
-- taken for one the player never touched, and moves to the new one; whatever the player chose
-- stays as chosen. There is no telling a value left alone from one deliberately set to the same,
-- so someone who wanted no portrait gets one, once, and can switch it off again.
local OLD_STARTS = {
	player = { portrait = "none", powerHeight = 9 },
	target = { portrait = "none", powerHeight = 9 },
	targettarget = { healthText = "percent", width = 124, x = 476 },
	focus = { portrait = "none", width = 174, height = 34, x = -319 },
	party = { portrait = "none", healthText = "percent", buffs = 0, width = 172, auraPerRow = 4 },
}
-- And what each of those started as in version 0.3, which is where an untouched one goes. It is
-- written down here and not read from the starting settings above, which have moved on since.
local STARTS_0_3 = {
	player = { portrait = "left", powerHeight = 10 },
	target = { portrait = "right", powerHeight = 10 },
	targettarget = { healthText = "none", width = 140, x = 484 },
	focus = { portrait = "left", width = 200, height = 40, x = -306 },
	party = { portrait = "left", healthText = "short", buffs = 8, width = 200, auraPerRow = 8 },
}
-- Buffs and debuffs shared one setting for where their icons stand ("auraSide").
local OLD_AURA_SIDE = {
	player = "above", target = "above", targettarget = "below", focus = "above", pet = "below", party = "right", raid = "inside",
}
-- The party's icons start out differently as a set (buffs above each member now, eight icons
-- to a row). The set moves only as a whole: a party whose icons were set up in any way keeps
-- every one of these as it was.
local OLD_ICONS = { party = { buffs = 0, debuffs = 4, auraPerRow = 4, auraSize = 20, auraSide = "right" } }
local ICON_KEYS = { buffs = true, auraPerRow = true }
-- The gap between the members of a group, and between its columns, was the whole distance from
-- one plate to the next. It is now the clear room between them: what stands outside a plate
-- (rows of icons, a cast bar) is added to it (Group.lua). A gap the player had set is taken
-- down by what stood between the plates then, so that the members stay as far apart as they
-- were; a gap never touched is left to grow, which is what keeps icons off the next plate.
local OLD_GAPS = { party = { spacing = 12 }, raid = { spacing = 4, columnSpacing = 6 } }
-- What else decided how much stood between two members then, and has started differently since.
local OLD_BETWEEN = { party = { castbar = false, castHeight = 10 } }

-- How much stood between two members of a group, and between two columns, under the old
-- settings of a frame: asked of the code that lays groups out, of a copy of the settings with
-- whatever is missing filled in as it started then, and checked.
local function OldRoom(kind, cfg)
	local probe = {}
	for key, value in pairs(cfg) do
		probe[key] = value
	end
	for _, olds in ipairs({ OLD_STARTS[kind] or {}, OLD_ICONS[kind] or {}, OLD_BETWEEN[kind] or {} }) do
		for key, old in pairs(olds) do
			if probe[key] == nil then
				probe[key] = old
			end
		end
	end
	local side = probe.auraSide or OLD_AURA_SIDE[kind]
	probe.buffSide, probe.debuffSide = side, side
	Conform(probe, Defaults.UNITS[kind], Defaults.UNIT_SPEC)
	local between, betweenColumns = ns.Group.Gaps(probe)
	return between - probe.spacing, betweenColumns - (probe.columnSpacing or 0)
end

-- Brings a profile written under layout number `from` up to this version's. Returns the same
-- table. What it holds has not been checked yet (Sanitize does that next), so nothing in it is
-- taken for granted.
function Defaults.Migrate(profile, from)
	if type(profile) ~= "table" or type(profile.units) ~= "table" then
		return profile
	end
	if from < 3 then
		-- Version 0.3.2 put every level on a badge and saved that into every profile it touched,
		-- so there is no telling a badge someone chose from one that simply arrived. It was not
		-- liked: the level is plain text again, and the badge is switched off here, once. Whoever
		-- did like it switches it on again.
		for _, cfg in pairs(profile.units) do
			if type(cfg) == "table" then
				cfg.levelBadge = false
			end
		end
	end
	if from >= 2 then
		return profile
	end
	for kind, cfg in pairs(profile.units) do
		local starts = Defaults.UNITS[kind] and type(cfg) == "table" and (OLD_STARTS[kind] or {})
		if starts then
			-- A gap the player chose keeps the members as far apart as they were.
			local gaps = OLD_GAPS[kind]
			if gaps then
				local room, columnRoom = OldRoom(kind, cfg)
				if type(cfg.spacing) == "number" and cfg.spacing ~= gaps.spacing then
					cfg.spacing = math.max(0, cfg.spacing - room)
				end
				if type(cfg.columnSpacing) == "number" and cfg.columnSpacing ~= gaps.columnSpacing then
					cfg.columnSpacing = math.max(0, cfg.columnSpacing - columnRoom)
				end
			end

			local untouchedIcons = true
			for key, old in pairs(OLD_ICONS[kind] or {}) do
				untouchedIcons = untouchedIcons and (cfg[key] == nil or cfg[key] == old)
			end
			-- The debuffs stay where the icons were. So do the buffs, unless nothing about the
			-- icons was ever chosen: then they go where this version starts them.
			local side = cfg.auraSide
			if side ~= nil then
				cfg.debuffSide = side
				if side ~= OLD_AURA_SIDE[kind] or not untouchedIcons then
					cfg.buffSide = side
				end
			end
			-- A frame that grows keeps its edge where it was only if it was never moved.
			local widened = starts.width ~= nil and cfg.width == starts.width
			for key, old in pairs(starts) do
				if cfg[key] == old and (key ~= "x" or widened) and (untouchedIcons or not ICON_KEYS[key]) then
					cfg[key] = STARTS_0_3[kind][key]
				end
			end
		end
	end
	return profile
end

-- Brings a profile, however it arrived, to something every other file can rely on: every setting
-- present and allowed, nothing else in it. Returns the same table.
function Defaults.Sanitize(profile)
	local units = type(profile.units) == "table" and profile.units or {}
	local hide = type(profile.hide) == "table" and profile.hide or {}
	profile.units, profile.hide = nil, nil

	Conform(profile, Defaults.GENERAL, Defaults.GENERAL_SPEC)

	profile.hide = hide
	for key in pairs(hide) do
		if Defaults.HIDE[key] == nil then
			hide[key] = nil
		end
	end
	for key, default in pairs(Defaults.HIDE) do
		if type(hide[key]) ~= "boolean" then
			hide[key] = default
		end
	end

	profile.units = units
	for kind in pairs(units) do
		if not Defaults.UNITS[kind] then
			units[kind] = nil
		end
	end
	-- Settings from before there were frames for the party's pets (0.3.12) have none for them,
	-- and those from before there was one for the focus's target (0.3.13) none for that.
	local petsAreNew = type(units.partypet) ~= "table"
	local focusTargetIsNew = type(units.focustarget) ~= "table"
	for kind, defaults in pairs(Defaults.UNITS) do
		if type(units[kind]) ~= "table" then
			units[kind] = {}
		end
		Inherit(units[kind])
		Conform(units[kind], defaults, Defaults.UNIT_SPEC)
	end
	if petsAreNew then
		Defaults.BesideParty(units)
		Defaults.Remember(profile, "partypet")
	end
	if focusTargetIsNew then
		Defaults.BesideFocus(units)
		Defaults.Remember(profile, "focustarget")
	end
	return profile
end

-- Where the frames start on a screen with room for it: the author's own arrangement, the
-- player and the target well apart with the fight between them, the focus and the pet out at the
-- left. It was laid out on a screen 2134 units wide (16:9 with the interface scaled to 64%) and
-- needs most of that. The raid's place is the bottom left corner of that screen.
local WIDE_PLACES = {
	player = { x = -525, y = 141 }, target = { x = 506, y = 125 }, targettarget = { x = 567, y = 44 },
	focus = { x = -841, y = 153 }, pet = { x = -909, y = 94 }, party = { x = -652, y = 35 }, raid = { x = -1067, y = -319 },
}

-- A frame that would start off the side of the screen is pulled back in, to a little inside the
-- edge. This is for fresh settings only: where the player has put a frame is the player's business.
local SIDE_MARGIN = 12

-- How far from the middle of the screen a frame's sides are, at this place. A single frame is
-- placed by its middle, a group by its top left corner.
local function Sides(kind, cfg, x)
	local left = Defaults.GROUPED[kind] and x or x - cfg.width * cfg.scale / 2
	return left, left + cfg.width * cfg.scale
end

-- Pulls a frame that would start off the side of the screen back in.
local function PullIn(kind, cfg)
	local half = UIParent:GetWidth() / 2
	local left, right = Sides(kind, cfg, cfg.x)
	if left < -half + SIDE_MARGIN then
		cfg.x = math.floor(cfg.x + (-half + SIDE_MARGIN - left) + 0.5)
	elseif right > half - SIDE_MARGIN then
		cfg.x = math.floor(cfg.x - (right - (half - SIDE_MARGIN)) + 0.5)
	end
end

-- Where the party's pets start: beside the party frames, wherever those stand. A party whose
-- members stand under one another has the pets at its right, past whatever a member has standing
-- out at that end (a row of icons), the first pet level with the first member; at its left
-- instead, where the right would be off the screen. One whose members stand side by side has
-- them underneath, past the icons and the cast bar there. They run the way the party runs. Like
-- every starting place this is for settings that have none yet: new ones, a reset, and those
-- that were saved before there were frames for the pets.
local PETS_APART = 10
function Defaults.BesideParty(units)
	local party, pets = units.party, units.partypet
	local room = ns.Elements.Auras.Room(party)
	pets.growth = party.growth
	if party.growth == "down" or party.growth == "up" then
		pets.x = math.floor(party.x + (party.width + room.right + PETS_APART) * party.scale + 0.5)
		pets.y = party.y
		local _, right = Sides("partypet", pets, pets.x)
		if right > UIParent:GetWidth() / 2 - SIDE_MARGIN then
			pets.x = math.floor(party.x - (room.left + PETS_APART) * party.scale - pets.width * pets.scale + 0.5)
		end
	else
		local under = party.height + room.below + (party.castbar and party.castHeight + 3 or 0) + PETS_APART
		pets.x = party.x
		pets.y = math.floor(party.y - under * party.scale + 0.5)
	end
	PullIn("partypet", pets)
end

-- Where a frame's plate stands, in screen units from the middle of the screen: left, right,
-- bottom, top. For a group that is the room a full one takes.
local function Plate(kind, cfg)
	local point, x, y, width, height = ns.Movers.Footprint(kind, cfg)
	local left = (point == "CENTER" and x - width / 2) or (point:find("LEFT") and x) or x - width
	local top = (point == "CENTER" and y + height / 2) or (point:find("TOP") and y) or y + height
	return left, left + width, top - height, top
end

-- The same with what stands out from the plate (rows of icons, a cast bar).
local function Reach(kind, cfg)
	local left, right, bottom, top = Plate(kind, cfg)
	if Defaults.GROUPED[kind] then
		return left, right, bottom, top
	end
	local room, scale = ns.Elements.Auras.Room(cfg), cfg.scale
	local under = room.below + (cfg.castbar and cfg.castHeight + 3 or 0)
	return left - room.left * scale, right + room.right * scale, bottom - under * scale, top + room.above * scale
end

-- The frames that start beside another one, wherever that one stands.
local BESIDE = { partypet = "party", focustarget = "focus" }

-- Whether what lies between these sides is whole on the screen, `margin` inside its edges.
local function OnScreen(left, right, bottom, top, margin)
	local halfWidth, halfHeight = UIParent:GetWidth() / 2, UIParent:GetHeight() / 2
	return left >= -halfWidth + margin and right <= halfWidth - margin and bottom >= -halfHeight + margin and top <= halfHeight - margin
end

-- The first frame that is switched on and stands between these sides, where a frame of this kind
-- is or would be. The frame it belongs beside is not counted: whoever tucks a focus's target
-- into the corner of the focus frame means to.
local function InTheWay(units, kind, left, right, bottom, top)
	for _, other in ipairs(Defaults.KINDS) do
		if other ~= kind and other ~= BESIDE[kind] and units[other].enabled then
			local otherLeft, otherRight, otherBottom, otherTop = Reach(other, units[other])
			if left < otherRight and right > otherLeft and bottom < otherTop and top > otherBottom then
				return other
			end
		end
	end
	return nil
end

-- For /pug status: the frame that a frame lies on (or under) with the settings in use, if any.
function Defaults.LiesOn(units, kind)
	return InTheWay(units, kind, Plate(kind, units[kind]))
end

-- Where the focus's target starts: beside the focus frame, wherever that stands, as the target's
-- target stands beside the target. The first of these places that is whole on the screen and
-- clear of every other frame that is switched on: at the focus's side away from the middle of
-- the screen, the lower edges level; under the focus, past its cast bar; over it, past its
-- icons; at its side towards the middle of the screen, which is where the fight is and so comes
-- last. (With none of them free it is the first that is on the screen, and with none on the
-- screen the first, pulled in.) Like every starting place this is for settings that have none
-- yet: new ones, a reset, and those that were saved before there was such a frame.
local FOCUS_APART = 10
function Defaults.BesideFocus(units)
	local focus, cfg = units.focus, units.focustarget
	local width, height = cfg.width * cfg.scale, cfg.height * cfg.scale
	local left, right, bottom, top = Reach("focus", focus)
	local plateLeft, plateRight = Sides("focus", focus, focus.x)
	local plateBottom = focus.y - focus.height * focus.scale / 2
	-- The side away from the middle of the screen, and the end of the focus frame that is there.
	local outward = focus.x <= 0 and -1 or 1
	local function Side(direction)
		return direction < 0 and left - FOCUS_APART - width / 2 or right + FOCUS_APART + width / 2
	end
	local level = plateBottom + height / 2
	local atEnd = outward < 0 and plateLeft + width / 2 or plateRight - width / 2
	local places = {
		{ Side(outward), level },
		{ atEnd, bottom - FOCUS_APART - height / 2 },
		{ atEnd, top + FOCUS_APART + height / 2 },
		{ Side(-outward), level },
	}

	local chosen, taken
	for _, place in ipairs(places) do
		local x, y = place[1], place[2]
		local from, to, low, high = x - width / 2, x + width / 2, y - height / 2, y + height / 2
		if OnScreen(from, to, low, high, SIDE_MARGIN) then
			if not InTheWay(units, "focustarget", from, to, low, high) then
				chosen = place
				break
			end
			taken = taken or place
		end
	end
	chosen = chosen or taken or places[1]
	cfg.x, cfg.y = math.floor(chosen[1] + 0.5), math.floor(chosen[2] + 0.5)
	PullIn("focustarget", cfg)
end

-- Whether the wide arrangement fits this screen: every frame that starts switched on, whole and
-- inside the margin. (One that starts switched off is pulled in like any other when it is used.)
local function WideFits(units)
	local half = UIParent:GetWidth() / 2
	for kind, place in pairs(WIDE_PLACES) do
		local cfg = Defaults.UNITS[kind]
		if cfg.enabled then
			local left, right = Sides(kind, units[kind] or cfg, place.x)
			if left < -half + SIDE_MARGIN or right > half - SIDE_MARGIN then
				return false
			end
		end
	end
	return true
end

-- Puts the frames of these kinds (a table with a true for each) where they start on this screen.
local function Arrange(units, kinds)
	local wide = WideFits(units)
	for kind, cfg in pairs(units) do
		-- The party's pets and the focus's target have no place of their own in either
		-- arrangement: they go by the party and by the focus.
		if kinds[kind] and not BESIDE[kind] then
			local place = wide and WIDE_PLACES[kind] or Defaults.UNITS[kind]
			cfg.x, cfg.y = place.x, place.y
			PullIn(kind, cfg)
		end
	end
	if kinds.partypet then
		Defaults.BesideParty(units)
	end
	-- After the pets, which are among the frames it keeps clear of.
	if kinds.focustarget then
		Defaults.BesideFocus(units)
	end
end

local function FitToScreen(profile, only)
	local kinds = {}
	for _, kind in ipairs(Defaults.KINDS) do
		kinds[kind] = not only or kind == only
	end
	Arrange(profile.units, kinds)
	for _, kind in ipairs(Defaults.KINDS) do
		if kinds[kind] then
			Defaults.Remember(profile, kind)
		end
	end
	return profile
end

---------------------------------------------------------------------------
-- Starting places, once the screen is known
---------------------------------------------------------------------------
-- Settings are loaded before the game has applied the player's interface scale, and until it has,
-- it gives the size of an unscaled screen. A place worked out from that is wrong for everyone who
-- plays at another scale: on the author's own screen (2134 units wide, 1365 without the scale)
-- 0.3.13 and 0.3.14 took every place around the focus frame for one off the screen, and put the
-- focus's target where it had pulled it back in to, on top of the player's frame.
--
-- So the places this addon chose are remembered, for as long as the player leaves them alone, and
-- chosen again when the screen's size is known (at login) or changes (Core.lua calls Settle).
local chosen = setmetatable({}, { __mode = "k" }) -- [profile] = { [kind] = { x, y, growth, saved } }

-- Remembers that the place this frame has now is this addon's choice. With `doubtful` it may be
-- the player's: a place that was saved by a version that could get it wrong.
function Defaults.Remember(profile, kind, doubtful)
	local cfg = profile.units[kind]
	chosen[profile] = chosen[profile] or {}
	chosen[profile][kind] = {
		x = cfg.x, y = cfg.y, growth = cfg.growth,
		saved = doubtful and { x = cfg.x, y = cfg.y, growth = cfg.growth } or nil,
	}
end

-- For a profile from 0.3.12 to 0.3.14, as it is loaded: the two frames that could be put in a
-- wrong place are looked at once the screen is known, and stay where they are if that is sound.
function Defaults.Doubt(profile)
	for kind in pairs(BESIDE) do
		if not (chosen[profile] and chosen[profile][kind]) then
			Defaults.Remember(profile, kind, true)
		end
	end
end

-- Chooses the remembered places again for the screen as it is now. Returns whether a frame of the
-- profile in use has moved.
function Defaults.Settle()
	local moved = false
	for profile, places in pairs(chosen) do
		local units, kinds = profile.units, {}
		for kind, place in pairs(places) do
			local cfg = units[kind]
			if cfg.x ~= place.x or cfg.y ~= place.y or cfg.growth ~= place.growth then
				places[kind] = nil -- the player has put it somewhere since: it is theirs now
			elseif place.saved then
				cfg.x, cfg.y, cfg.growth = place.saved.x, place.saved.y, place.saved.growth
				local left, right, bottom, top = Plate(kind, cfg)
				kinds[kind] = not OnScreen(left, right, bottom, top, -1) or InTheWay(units, kind, left, right, bottom, top) ~= nil
			else
				kinds[kind] = true
			end
		end
		Arrange(units, kinds)
		for kind, place in pairs(places) do
			local cfg = units[kind]
			if cfg.x ~= place.x or cfg.y ~= place.y or cfg.growth ~= place.growth then
				place.x, place.y, place.growth = cfg.x, cfg.y, cfg.growth
				moved = moved or profile == ns.db
			end
		end
	end
	return moved
end

-- A profile as a new player gets it.
function Defaults.Fresh()
	return FitToScreen(Defaults.Sanitize({}))
end

-- Puts one frame's settings, or with no kind the whole profile, back to how it started.
function Defaults.Reset(profile, kind)
	if kind then
		profile.units[kind] = CopyTable(Defaults.UNITS[kind])
		FitToScreen(profile, kind)
		return
	end
	wipe(profile)
	FitToScreen(Defaults.Sanitize(profile))
end

-- The spec of a setting of a frame, and whether that frame has it at all.
function Defaults.UnitSpec(kind, key)
	if Defaults.UNITS[kind][key] == nil then
		return nil
	end
	return Defaults.UNIT_SPEC[key]
end
