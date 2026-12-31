local ADDON, ns = ...

-- Fades a frame while the one on it is too far away.
--
-- A member of the group (party, raid, the party's pets) fades as the game itself judges it: the
-- game says of every group member whether they are in range, and sends word when that changes.
--
-- The target and the focus fade where the player has asked for it, and for them the game has no
-- such word. What it does say, for any spell the player knows, is whether that spell reaches a
-- unit: its own controller bar asks exactly that, of the target, many times a second. So each
-- class has a short list of its spells here, the attacks it reaches furthest with and the spells
-- it helps with. Someone who can be attacked is within reach while one of the attacks reaches
-- them, someone who can be helped while one of the helping spells does, and beyond it they fade.
-- Where none of the spells can tell (a class with nothing to cast on a friend, a corpse) the
-- frame stays in full until the unit is too far away for the game to draw it at all, which is at
-- about a hundred yards.
--
-- None of this can be tried outside the game, so /pug status says all of it: which spells are
-- asked about, what the game answers and by which way of asking, why a spell is not asked about
-- the target, and in a line of its own what the frame's own looks came to, the last one and
-- those of the last fight.
local Frame, Sealed = ns.Frame, ns.Sealed
local L = ns.L
local GROUPED = ns.Defaults.GROUPED

local Range = { name = "Range" }

Range.events = { "UNIT_IN_RANGE_UPDATE", "UNIT_CONNECTION" }

-- The game sends no word of how far away a target or a focus is: their frames are looked at
-- again this often, in seconds, while they are up.
local LOOK_AGAIN = 0.2
-- Someone who was within reach fades once they have been out of it for this long, in seconds.
-- Several classes have a gap between what they reach with a blade and what they reach with a
-- bow or a charge (from five to eight yards), and an enemy who runs in crosses it in less than
-- this: without the wait the frame would blink each time. A unit that is out of reach when it is
-- picked is drawn faded at once.
local FAR_FOR = 0.7

-- BEGIN class reach (written by tools/class_reach.py from the game's tables, build 1.60.1.71619)
local CLASS_REACH = {
	WARRIOR = {
		attack = {
			{ -- Charge, 25 yards
				100, 6178, 11578,
			},
			{ -- Intercept, 25 yards
				20252, 20616, 20617,
			},
			{ -- Throw, 30 yards
				2764,
			},
			{ -- Shoot Bow, 30 yards
				2480,
			},
			{ -- Shoot Gun, 30 yards
				7918,
			},
			{ -- Shoot Crossbow, 30 yards
				7919,
			},
			{ -- Heroic Strike, 5 yards
				78, 284, 285, 1608, 11564, 11565, 11566, 11567, 25286,
			},
		},
		help = {
		},
	},
	PALADIN = {
		attack = {
			{ -- Exorcism, 30 yards
				879, 5614, 5615, 10312, 10313, 10314, 415068, 415069, 415070, 415071, 415072, 415073,
			},
			{ -- Hammer of Wrath, 30 yards
				24239, 24274, 24275,
			},
			{ -- Holy Shock, 20 or 40 yards
				20473, 20929, 20930, 25902, 25903, 25911, 25912, 25913, 25914, 1311606,
			},
			{ -- Judgement, 10 yards
				20271,
			},
			{ -- Hammer of Justice, 10 yards
				853, 5588, 5589, 10308,
			},
		},
		help = {
			{ -- Holy Light, 40 yards
				635, 639, 647, 1026, 1042, 3472, 10328, 10329, 25292,
			},
			{ -- Flash of Light, 40 yards
				19750, 19939, 19940, 19941, 19942, 19943,
			},
			{ -- Holy Shock, 20 or 40 yards
				20473, 20929, 20930, 25902, 25903, 25911, 25912, 25913, 25914, 1311606,
			},
		},
	},
	HUNTER = {
		attack = {
			{ -- Auto Shot, 35 yards
				75,
			},
			{ -- Arcane Shot, 35 yards
				3044, 14281, 14282, 14283, 14284, 14285, 14286, 14287,
			},
			{ -- Aimed Shot, 35 yards
				19434, 20900, 20901, 20902, 20903, 20904,
			},
			{ -- Raptor Strike, 5 yards
				2973, 14260, 14261, 14262, 14263, 14264, 14265, 14266, 409691, 409693, 409748, 409750,
				409751, 409752, 409754, 409755, 415335, 415336, 415337, 415338, 415340, 415341, 415342, 415343,
			},
		},
		help = {
		},
	},
	ROGUE = {
		attack = {
			{ -- Throw, 30 yards
				2764,
			},
			{ -- Shoot Bow, 30 yards
				2480,
			},
			{ -- Shoot Gun, 30 yards
				7918,
			},
			{ -- Shoot Crossbow, 30 yards
				7919,
			},
			{ -- Shuriken Toss, 25 yards
				399986,
			},
			{ -- Sinister Strike, 5 yards
				1752, 1757, 1758, 1759, 1760, 8621, 11293, 11294,
			},
		},
		help = {
		},
	},
	PRIEST = {
		attack = {
			{ -- Mind Spike, 35 yards
				431655,
			},
			{ -- Smite, 30 yards
				585, 591, 598, 984, 1004, 6060, 10933, 10934,
			},
			{ -- Shadow Word: Pain, 30 yards
				589, 594, 970, 992, 2767, 10892, 10893, 10894,
			},
			{ -- Mind Blast, 30 yards
				8092, 8102, 8103, 8104, 8105, 8106, 10945, 10946, 10947,
			},
		},
		help = {
			{ -- Lesser Heal, 40 yards
				2050, 2052, 2053,
			},
			{ -- Heal, 40 yards
				2054, 2055, 6063, 6064,
			},
			{ -- Flash Heal, 40 yards
				2061, 9472, 9473, 9474, 10915, 10916, 10917,
			},
			{ -- Greater Heal, 40 yards
				2060, 10963, 10964, 10965, 25314,
			},
			{ -- Renew, 40 yards
				139, 6074, 6075, 6076, 6077, 6078, 10927, 10928, 10929, 25315, 425268, 425269,
				425270, 425271, 425272, 425273, 425274, 425275, 425276, 425277,
			},
		},
	},
	SHAMAN = {
		attack = {
			{ -- Lightning Bolt, 30 yards
				403, 529, 548, 915, 943, 6041, 10391, 10392, 15207, 15208, 408439, 408440,
				408441, 408442, 408443, 408472, 408473, 408474, 408475, 408477,
			},
			{ -- Earth Shock, 20 yards
				8042, 8044, 8045, 8046, 10412, 10413, 10414,
			},
		},
		help = {
			{ -- Healing Wave, 40 yards
				331, 332, 547, 913, 939, 959, 8005, 10395, 10396, 25357,
			},
			{ -- Lesser Healing Wave, 40 yards
				8004, 8008, 8010, 10466, 10467, 10468,
			},
			{ -- Chain Heal, 40 yards
				1064, 10622, 10623,
			},
		},
	},
	MAGE = {
		attack = {
			{ -- Fireball, 35 yards
				133, 143, 145, 3140, 8400, 8401, 8402, 10148, 10149, 10150, 10151, 25306,
			},
			{ -- Frostbolt, 30 yards
				116, 205, 837, 7322, 8406, 8407, 8408, 10179, 10180, 10181, 25304,
			},
			{ -- Arcane Missiles, 30 yards
				5143, 5144, 5145, 8416, 8417, 10211, 10212, 25345,
			},
		},
		help = {
			{ -- Regeneration, 40 yards
				401417,
			},
			{ -- Arcane Intellect, 30 yards
				1459, 1460, 1461, 10156, 10157,
			},
		},
	},
	WARLOCK = {
		attack = {
			{ -- Shadow Bolt, 30 yards
				686, 695, 705, 1088, 1106, 7641, 11659, 11660, 11661, 25307,
			},
			{ -- Immolate, 30 yards
				348, 707, 1094, 2941, 11665, 11667, 11668, 25309,
			},
			{ -- Corruption, 30 yards
				172, 6222, 6223, 7648, 11671, 11672, 25311,
			},
		},
		help = {
		},
	},
	DRUID = {
		attack = {
			{ -- Wrath, 30 yards
				5176, 5177, 5178, 5179, 5180, 6780, 8905, 9912,
			},
			{ -- Moonfire, 30 yards
				8921, 8924, 8925, 8926, 8927, 8928, 8929, 9833, 9834, 9835,
			},
		},
		help = {
			{ -- Healing Touch, 40 yards
				5185, 5186, 5187, 5188, 5189, 6778, 8903, 9758, 9888, 9889, 25297,
			},
			{ -- Rejuvenation, 40 yards
				774, 1058, 1430, 2090, 2091, 3627, 8910, 9839, 9840, 9841, 25299,
			},
			{ -- Regrowth, 40 yards
				8936, 8938, 8939, 8940, 8941, 9750, 9856, 9857, 9858,
			},
		},
	},
}
-- END class reach

Range.reach = CLASS_REACH -- for the test suite

---------------------------------------------------------------------------
-- The spells that are asked about
---------------------------------------------------------------------------
-- Of each spell of the class's two lists, the ranks the player knows, the highest first: every
-- rank is a spell of its own on this client, and the highest is the one a player casts. Each is
-- a question: the ranks, and which of them is being asked about. The game is asked about the
-- highest, and where it has no answer about that one the next look asks about the next
-- (Sealed.lua). Up to 0.3.23 it was the lowest rank the player knew, and no other.
--
-- Worked out when first wanted, and again after the player's spells have changed (the game says
-- so). A list that came out empty is not kept for long: the game may have been asked before it
-- had the player's spells at all.
local LOOK_FOR_SPELLS = 5 -- seconds an empty list is believed
local known

local function Known()
	if known and known.none and GetTime() - known.at >= LOOK_FOR_SPELLS then
		known = nil
	end
	if not known then
		local attack, help = {}, {}
		local lists = CLASS_REACH[Sealed.PlayerClassFile() or ""]
		for kind, into in pairs({ attack = attack, help = help }) do
			for _, ranks in ipairs(lists and lists[kind] or {}) do
				local spells = {}
				for index = #ranks, 1, -1 do
					if C_SpellBook.IsSpellKnown(ranks[index]) then
						spells[#spells + 1] = ranks[index]
					end
				end
				if #spells > 0 then
					into[#into + 1] = { spells = spells, at = 1 }
				end
			end
		end
		known = { attack = attack, help = help, none = #attack + #help == 0, at = GetTime() }
	end
	return known
end

---------------------------------------------------------------------------
-- Where a spell stands
---------------------------------------------------------------------------
-- Two of the ways the game can be asked about a spell's reach go by where the spell stands: in
-- the spell book, and on an action bar. Sealed.lua asks for this only once the plain ways have
-- had no answer. The place in the book holds until the player's spells change; a button can be
-- moved at any time, so that one is looked for again after a while. A lookup the game answers
-- with an error is said, like any error, and not made again this session.
local BAR_FOR = 5 -- seconds a button's place is believed
local places = {} -- [spell] = { slot =, bank =, bar =, barAt = }
local lookups = { book = true, bar = true }

local function FindInBook(spell)
	-- Hidden places count: the book does not show the lower ranks of a spell.
	return C_SpellBook.FindSpellBookSlotForSpell(spell, true)
end

local function FindOnBars(spell)
	local slots = C_ActionBar.FindSpellActionButtons(spell)
	return slots and slots[1]
end

local function Place(spell)
	local place = places[spell]
	if not place then
		place = {}
		places[spell] = place
		if lookups.book and C_SpellBook.FindSpellBookSlotForSpell then
			local fine, slot, bank = ns.Try(FindInBook, spell)
			if fine then
				place.slot, place.bank = slot, bank
			else
				lookups.book = false
			end
		end
	end
	local now = GetTime()
	if not lookups.bar then
		place.bar = nil
	elseif C_ActionBar and C_ActionBar.FindSpellActionButtons and (not place.barAt or now - place.barAt >= BAR_FOR) then
		place.barAt = now
		local fine, slot = ns.Try(FindOnBars, spell)
		if fine then
			place.bar = slot
		else
			place.bar, lookups.bar = nil, false
		end
	end
	return place
end

local function Forget()
	known = nil
	places = {}
end
ns.On("SPELLS_CHANGED", Forget)
ns.On("LEARNED_SPELL_IN_SKILL_LINE", Forget)
ns.On("PLAYER_ENTERING_WORLD", Forget)

-- How many fights there have been: what the looks of a fight came to is counted for
-- /pug status, fight by fight.
local fights = 0
ns.On("PLAYER_REGEN_DISABLED", function()
	fights = fights + 1
end)

---------------------------------------------------------------------------
-- The element
---------------------------------------------------------------------------
function Range.Wanted(cfg)
	return cfg.range
end

-- The plate, and its shadow with it (the shadow lies under the plate on a frame of its own).
local function InFull(frame)
	frame.body:SetAlpha(1)
	frame.body.shadow.holder:SetAlpha(1)
end

-- A target's or a focus's frame is looked at again and again while it is up.
local function OnUpdate(self, elapsed)
	self.since = self.since + elapsed
	if self.since < LOOK_AGAIN then
		return
	end
	self.since = 0
	local frame = self.frame
	-- After a look that went wrong the clock rests: see Range.Update.
	if frame.unit and not self.failed then
		self.again = true -- a look by the clock, at the same unit as the last one
		self.looks = self.looks + 1
		Range.Update(frame, frame.unit)
	end
end

function Range.Create(frame)
	if GROUPED[frame.kind] then
		return
	end
	-- On the plate, so that it rests while the frame is not up.
	local watch = CreateFrame("Frame", nil, frame.body)
	watch.frame = frame
	watch.since = 0
	watch.looks = 0    -- looks by the clock
	watch.failures = 0 -- looks that went wrong
	watch.fading = { frame.body, frame.body.shadow.holder }
	watch:SetScript("OnUpdate", OnUpdate)
	frame.reach = watch
end

function Range.Layout(frame, cfg, on)
	if frame.reach then
		frame.reach:SetShown(on)
	end
	if not on then
		InFull(frame)
	end
end

-- One look at a target or a focus: draws what the game says, and keeps what it found for
-- /pug status (which of the four it came to, when, and for a fight how often each).
local function Look(frame, unit, watch)
	local spells = Known()
	-- A look by the clock that finds the unit out of reach, after one that found it within
	-- reach, does not fade it until that has lasted (FAR_FOR). Any other look draws what it
	-- finds: the first at a new target, and one that finds the unit within reach again.
	local again, now = watch.again, GetTime()
	watch.again = nil
	local hold = (again and watch.near and (watch.farSince == nil or now - watch.farSince < FAR_FOR)) or false
	local verdict = Sealed.ReachToAlpha(watch.fading, unit, spells.attack, spells.help, 1, ns.db.farAlpha, hold, Place)
	local held = verdict == "far" and hold
	if held then
		watch.farSince = watch.farSince or now
	else
		watch.near, watch.farSince = verdict == "near", nil
	end
	watch.verdict, watch.held = verdict, held
	if InCombatLockdown() then
		local fight = watch.fight
		if not fight or fight.number ~= fights then
			fight = { number = fights, near = 0, far = 0, open = 0, sealed = 0 }
			watch.fight = fight
		end
		fight[verdict] = fight[verdict] + 1
	end
end

-- A look that goes wrong is said, like any error, and leaves the frame in full, which is how it
-- was before there was any fading. The clock then rests, so that the error is not raised five
-- times a second, until the frame is drawn for another reason (a new target, a change of
-- settings): that look is made, and if it goes well the clock goes on. Up to 0.3.23 the looking
-- ended for good with the first error, and a frame that never fades again says nothing of why.
function Range.Update(frame, unit)
	local watch = frame.reach
	if not watch then
		Sealed.RangeToAlpha(frame.body, unit, 1, ns.db.farAlpha)
		Sealed.RangeToAlpha(frame.body.shadow.holder, unit, 1, ns.db.farAlpha)
		return
	end
	watch.at = GetTime()
	local fine = ns.Try(Look, frame, unit, watch)
	watch.failed = not fine
	if not fine then
		watch.failures = watch.failures + 1
		watch.again, watch.near, watch.farSince, watch.verdict = nil, nil, nil, nil
		InFull(frame)
	end
end

---------------------------------------------------------------------------
-- /pug status
---------------------------------------------------------------------------
-- Which spells the target's and the focus's range is measured by, and for each what the game
-- says of it and the target right now: yes, no, no answer, or a dash where the spell is not
-- asked about this target (an attack and a friend). That answer is the whole of this fading,
-- and only the game can give it: with this line in a report, it is known.
--
-- A dash has a reason, and the line says it. The first report from the game (a hunter, 0.3.20)
-- was four dashes and nothing else, which left open whether the target had been a friend, a
-- corpse or too far away to be drawn, and so what the game would have answered for an enemy.
--
-- An answer that only came by another way of asking than the first says which, after it.
function Range.Status()
	local spells, names = Known(), {}
	local ways = { nil, L["asked without a unit"], L["asked of the spell book"], L["asked of an action button"] }
	local words = { yes = L["yes"], no = L["no"], unasked = "-", nothing = L["no answer"], sealed = L["sealed"] }
	local targeted = UnitExists("target")
	local asked, answered = 0, 0
	for _, kind in ipairs({ "attack", "help" }) do
		local answers, answeredBy = Sealed.ReachAnswers("target", kind, spells[kind], Place)
		for index, answer in ipairs(answers) do
			local question = spells[kind][index]
			local spell = question.spells[question.at]
			local name = C_Spell.GetSpellName(spell) or tostring(spell)
			local way = ways[answeredBy[index] or 1]
			names[#names + 1] = targeted and name .. " " .. words[answer] .. (way and " [" .. way .. "]" or "") or name
			if answer ~= "unasked" then
				asked = asked + 1
				if answer ~= "nothing" then
					answered = answered + 1
				end
			end
		end
	end
	if #names == 0 then
		return L["no spell of this class to measure by"]
	end
	local units = ns.db.units
	local notes = {}
	if not targeted then
		notes[#notes + 1] = L["no target"]
	else
		local state = Sealed.ReachState("target")
		if state.dead ~= "no" then
			notes[#notes + 1] = L["the target is dead"]
		else
			if #spells.attack > 0 and state.attack ~= "yes" then
				notes[#notes + 1] = L["the target cannot be attacked"]
			end
			if #spells.help > 0 and state.help ~= "yes" then
				notes[#notes + 1] = L["the target cannot be helped"]
			end
		end
		if state.seen == "no" then
			notes[#notes + 1] = L["the target is out of sight"]
		end
		if asked == 0 then
			notes[#notes + 1] = L["no spell here can measure this target: it fades only out of sight"]
		elseif answered == 0 then
			notes[#notes + 1] = L["the game has no answer about this target: it fades only out of sight"]
		end
	end
	for _, way in ipairs(Sealed.ReachWaysOff()) do
		notes[#notes + 1] = L["not asked any more after an error:"] .. " " .. ways[way]
	end
	if not (units.target.enabled and units.target.range or units.focus.enabled and units.focus.range) then
		notes[#notes + 1] = L["switched off"]
	end
	return table.concat(names, ", ") .. (#notes > 0 and " (" .. table.concat(notes, ", ") .. ")" or "")
end

-- What the fading itself last came to on the target's frame or the focus's (`kind`), for a line
-- of its own in /pug status: how the frame is drawn and why, how often it has been looked at by
-- the clock and how long ago, and what the looks of the last fight came to. The answers of the
-- line above are the game's at the moment the command is typed, which is seldom the moment that
-- matters: a player types it standing still, after the fight. This is the frame's own record.
-- Returns nil where the frame's fading is switched off.
function Range.FadeStatus(kind)
	local cfg = ns.db.units[kind]
	local frame = ns.Units.Get(kind)
	local watch = frame and frame.reach
	if not (cfg.enabled and cfg.range and watch and frame.active.Range) then
		return nil
	end
	local states = {
		near = L["in full, within reach"],
		held = L["in full, only just out of reach"],
		far = L["faded to %d%%, out of reach"]:format(math.floor(ns.db.farAlpha * 100 + 0.5)),
		open = L["no spell can tell: in full, or for a member of the group as the game judges it"],
		sealed = L["as the game chooses, by answers it seals"],
	}
	local parts = {}
	if watch.failed then
		parts[#parts + 1] = L["in full: the look went wrong"]
	elseif not frame:IsVisible() or not watch.verdict then
		parts[#parts + 1] = L["not on screen"]
	else
		parts[#parts + 1] = states[watch.held and "held" or watch.verdict]
	end
	if watch.at then
		parts[#parts + 1] = L["looks by the clock: %d, last look %.1f s ago"]:format(watch.looks, GetTime() - watch.at)
	else
		parts[#parts + 1] = L["not looked at yet"]
	end
	local fight = watch.fight
	if fight then
		parts[#parts + 1] = L["in the last fight: within reach %d, out of reach %d, nothing could tell %d, chosen by the game %d"]:format(
			fight.near, fight.far, fight.open, fight.sealed)
	end
	if watch.failures > 0 then
		parts[#parts + 1] = L["looks that went wrong: %d"]:format(watch.failures)
	end
	return table.concat(parts, "; ")
end

Frame.Register(Range)
