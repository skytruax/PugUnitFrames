local ADDON, ns = ...

-- Sealed values, and the one place in this addon that touches them.
--
-- On this client much of what a unit frame shows comes back to an addon sealed: a "secret" value
-- that can be stored and handed to the game's own drawing functions, and nothing else. An addon
-- may not compare one, calculate with it, test it in an "if", index a table with it or join it to
-- a string; any of those is an error on the spot. Health is always sealed. Maximum health, power,
-- names, classes, auras, casts, threat and range are sealed some of the time (in a fight, in an
-- encounter, in a battleground: the game decides, and Blizzard's API documentation marks every
-- answer that can be: SecretReturns and SecretWhen... in Blizzard_APIDocumentationGenerated).
--
-- So nothing here ever looks at such a value. Each function below fetches what a widget needs and
-- hands it straight to a widget method Blizzard documents as accepting sealed values from addons
-- (SecretArguments = "AllowedWhenTainted"): a bar's value, a text, a texture, an alpha, a colour.
-- The widget draws it; this addon never learns what it was. Where a decision is unavoidable
-- (is there a cast at all? a raid mark?) the value is first asked "are you sealed?" and is only
-- compared when the answer is no.
--
-- The rest of the addon calls these functions and never the game functions behind them. The test
-- suite checks that (tools/tests/run.py, "only Sealed.lua reads values that can be sealed").
local Sealed = {}
ns.Sealed = Sealed

local issecretvalue = issecretvalue
local canaccesstable = canaccesstable

local IMMEDIATE = Enum.StatusBarInterpolation.Immediate
local EASE_OUT = Enum.StatusBarInterpolation.ExponentialEaseOut
local ELAPSED = Enum.StatusBarTimerDirection.ElapsedTime
local REMAINING = Enum.StatusBarTimerDirection.RemainingTime

-- True for a value that is not sealed and is nil. A sealed value is never asked what it is.
local function IsPlainNil(value)
	return not issecretvalue(value) and value == nil
end

-- Turns the 0-1 share the game works out into 0-100 for a text. The game does the arithmetic.
local PERCENT = C_CurveUtil.CreateCurve()
PERCENT:SetType(Enum.LuaCurveType.Linear)
PERCENT:AddPoint(0, 0)
PERCENT:AddPoint(1, 100)

-- Turns a length of time into "is there any": 1 while some is left, 0 when none is. A span of
-- time (a cast, a totem's life) can be put through it by the game, and what comes out, sealed or
-- not, is an alpha: something drawn with it is there while the time runs and gone when it is up.
local TIME_LEFT = C_CurveUtil.CreateCurve()
TIME_LEFT:SetType(Enum.LuaCurveType.Step)
TIME_LEFT:AddPoint(0, 0)
TIME_LEFT:AddPoint(0.001, 1)

---------------------------------------------------------------------------
-- Health
---------------------------------------------------------------------------
function Sealed.HealthToBar(bar, unit, smooth)
	bar:SetMinMaxValues(0, UnitHealthMax(unit))
	bar:SetValue(UnitHealth(unit), smooth and EASE_OUT or IMMEDIATE)
end

-- Colours a bar by how full the unit's health is, through a colour curve (Style.lua builds them:
-- red when nearly empty, through yellow, to green when full). `also`, when given, is a texture
-- that takes the same colour (the empty part of the bar, behind it); `bar` may be left out when
-- only that texture is to be coloured. Returns whether the game gave a colour.
function Sealed.HealthShareToBarColor(bar, unit, colorCurve, also)
	local color = UnitHealthPercent(unit, true, colorCurve)
	if not IsPlainNil(color) and canaccesstable(color) then
		if bar then
			bar:SetStatusBarColor(color:GetRGB())
		end
		if also then
			also:SetVertexColor(color:GetRGB())
		end
		return true
	end
	return false
end

-- style: "value" 1,234,567 | "short" 1234K | "percent" 87% | "both" short and percent |
--        "max" short / maximum | "deficit" what is missing, and nothing when nothing is
-- The short form is the game's own (AbbreviateLargeNumbers, what its default frames write): a
-- number of up to five digits in full, a longer one in thousands or millions.
function Sealed.HealthToText(text, unit, style)
	if style == "value" then
		text:SetText(BreakUpLargeNumbers(UnitHealth(unit)))
	elseif style == "short" then
		text:SetText(AbbreviateLargeNumbers(UnitHealth(unit)))
	elseif style == "percent" then
		text:SetFormattedText("%.0f%%", UnitHealthPercent(unit, true, PERCENT))
	elseif style == "both" then
		text:SetFormattedText("%s  %.0f%%", AbbreviateLargeNumbers(UnitHealth(unit)), UnitHealthPercent(unit, true, PERCENT))
	elseif style == "max" then
		text:SetFormattedText("%s / %s", AbbreviateLargeNumbers(UnitHealth(unit)), AbbreviateLargeNumbers(UnitHealthMax(unit)))
	elseif style == "deficit" then
		text:SetText(C_StringUtil.TruncateWhenZero(UnitHealthMissing(unit)))
	else
		text:SetText("")
	end
end

-- The healing on its way to the unit, as a bar that shares the health bar's scale.
function Sealed.IncomingHealsToBar(bar, unit)
	local amount = UnitGetIncomingHeals(unit)
	if IsPlainNil(amount) then
		amount = 0
	end
	bar:SetMinMaxValues(0, UnitHealthMax(unit))
	bar:SetValue(amount)
end

-- A shield: what soaks up damage before the unit's health does (a priest's Power Word: Shield).
-- It goes on a bar that follows the health, and the healing on its way, and shares the health
-- bar's scale, so its length is the shield's size.
--
-- How large a shield is, is always sealed, and so is how much health the unit is missing: this
-- addon cannot work out how much of the shield there is room for. The game has a calculator for
-- exactly that. Asked to keep the shield within what the unit is missing, it hands back that
-- much of it, and a second answer, whether there was more than fits. The first goes to the bar;
-- the second goes to `cap`, a mark on the end of the health bar, as its alpha (a frame's alpha,
-- set as the fading of a group member out of range is): someone at full health under a shield
-- has no room for any of it, and has the mark.
--
-- `cap` is a bar itself, from nought to one, and is given the whole shield's size: any shield
-- fills it and none leaves it empty. So the mark is only there to be seen while there is a
-- shield, whatever the calculator answers for a unit that has none and no room either.
--
-- `afterHeals` says whether healing on its way is drawn between the health and the shield, and
-- so has its room first.
local ROOM = Enum.UnitDamageAbsorbClampMode
local shieldSums -- one calculator, filled for each unit in turn
-- The game picks one of two numbers by a boolean that may be sealed.
local Either = C_CurveUtil.EvaluateColorValueFromBoolean

function Sealed.ShieldToBar(bar, cap, unit, afterHeals)
	local whole = UnitGetTotalAbsorbs(unit)
	if IsPlainNil(whole) then
		whole = 0
	end
	bar:SetMinMaxValues(0, UnitHealthMax(unit))
	if not ROOM or not CreateUnitHealPredictionCalculator then
		-- A client without the calculator: the whole shield, cut off where the health bar ends,
		-- and nothing to say that it was.
		bar:SetValue(whole)
		cap:SetValue(0)
		cap:SetAlpha(0)
		return
	end
	shieldSums = shieldSums or CreateUnitHealPredictionCalculator()
	shieldSums:SetDamageAbsorbClampMode(afterHeals and ROOM.MissingHealth or ROOM.MissingHealthWithoutIncomingHeals)
	UnitGetDetailedHealPrediction(unit, nil, shieldSums)
	local fits, more = shieldSums:GetDamageAbsorbs()
	bar:SetValue(fits)
	cap:SetValue(whole)
	cap:SetAlpha(Either(more, 1, 0))
end

---------------------------------------------------------------------------
-- Power (mana, rage, energy, focus)
---------------------------------------------------------------------------
function Sealed.PowerToBar(bar, unit, powerType, smooth)
	bar:SetMinMaxValues(0, UnitPowerMax(unit, powerType))
	bar:SetValue(UnitPower(unit, powerType), smooth and EASE_OUT or IMMEDIATE)
end

-- Whether the unit plainly has none of a power: true only when the game says so in a number
-- this addon may read. The most a unit can hold is sealed for anything a player does not
-- control; how much it holds now is sealed only when the unit has that power at all, so an
-- unsealed nought there means there is none to show. Anything sealed counts as "has some".
function Sealed.HasNoPower(unit, powerType)
	local most = UnitPowerMax(unit, powerType)
	if not issecretvalue(most) then
		return most == 0
	end
	local now = UnitPower(unit, powerType)
	if not issecretvalue(now) then
		return now == 0
	end
	return false
end

function Sealed.PowerToText(text, unit, powerType, style)
	if style == "value" then
		text:SetText(BreakUpLargeNumbers(UnitPower(unit, powerType)))
	elseif style == "short" then
		text:SetText(AbbreviateLargeNumbers(UnitPower(unit, powerType)))
	elseif style == "percent" then
		text:SetFormattedText("%.0f%%", UnitPowerPercent(unit, powerType, false, PERCENT))
	elseif style == "max" then
		text:SetFormattedText("%s / %s", AbbreviateLargeNumbers(UnitPower(unit, powerType)), AbbreviateLargeNumbers(UnitPowerMax(unit, powerType)))
	else
		text:SetText("")
	end
end

-- Combo points on the target, shown on a row of small bars: bar i runs from i-1 to i, so it is
-- full once there are i points and empty before. The bars' ranges are set where they are made.
function Sealed.ComboPointsToBars(bars)
	local points = GetComboPoints("player", "target")
	for _, bar in ipairs(bars) do
		bar:SetValue(points)
	end
end

---------------------------------------------------------------------------
-- Who the unit is
---------------------------------------------------------------------------
-- On this client a character has a first name and a surname, and the game hands them over as
-- two answers: the second, which other clients use for a realm, is the surname here. The game's
-- own frames join the two with this separator (NameUtil.FormatUnitNameForDisplay, in the
-- Blizzard_FrameXMLUtil of this client).
local SEPARATORS = Constants and Constants.CharacterNameSeparatorConsts
local SURNAME_SEPARATOR = SEPARATORS and SEPARATORS.CHARACTERNAME_SURNAME_SEPARATOR or " "

-- Whether the unit is the player's own character, as far as the game will say.
local function IsOwnCharacter(unit)
	if unit == "player" then
		return true
	end
	local same = UnitIsUnit(unit, "player")
	return not issecretvalue(same) and same == true
end

-- Writes the unit's name on a text. how:
--   "full"     first name and surname on one line, as the game's own frames write them
--   "stacked"  the surname on a line of its own under the first name (a narrow plate)
--   "first"    the first name alone
-- Only a character has a surname, and a character's two names are never sealed. The name the
-- game does seal is a creature's, which has one part: sealed, it goes to the text untouched.
function Sealed.NameToText(text, unit, how)
	local name, surname = UnitName(unit)
	if how == "first" or issecretvalue(name) or issecretvalue(surname) or name == nil or surname == nil or surname == "" then
		text:SetText(name)
		return
	end
	-- A player can ask the game not to show their own surname. Its own player frame then leaves
	-- it off, and so does this one.
	if IsOwnCharacter(unit) and RegionalUniqueNamesEnabled() and not C_PlayerInfo.ShouldDisplaySurname() then
		text:SetText(name)
		return
	end
	text:SetText(name .. (how == "stacked" and "\n" or SURNAME_SEPARATOR) .. surname)
end

-- The unit's class colour as r, g, b, or nothing when the client will not say. The numbers can
-- themselves be sealed (the class of something that is neither a player's nor in the group is):
-- the fourth result says whether they are plain numbers. Sealed ones may only be handed on to a
-- colour setter.
function Sealed.ClassColor(unit)
	local _, classFile = UnitClass(unit)
	if IsPlainNil(classFile) then
		return nil
	end
	local color = C_ClassColor.GetClassColor(classFile)
	if IsPlainNil(color) or not canaccesstable(color) then
		return nil
	end
	local r, g, b = color:GetRGB()
	return r, g, b, not issecretvalue(r)
end

-- The player's own class as the game's token for it ("SHAMAN"), or nil if the game seals it.
function Sealed.PlayerClassFile()
	local _, classFile = UnitClass("player")
	if issecretvalue(classFile) then
		return nil
	end
	return classFile
end

-- The unit's GUID if it is a creature of the world and the game lets that be read, else nil.
-- The game seals a creature's GUID where it restricts addons (in a dungeon, say); a player's or
-- a pet's is of no use to whoever asks which creature this is.
function Sealed.CreatureGUID(unit)
	local guid = UnitGUID(unit)
	if issecretvalue(guid) or type(guid) ~= "string" then
		return nil
	end
	local kind = guid:match("^(%a+)%-")
	if kind == "Creature" or kind == "Vehicle" then
		return guid
	end
	return nil
end

-- Shows a mark while the unit leads its group.
function Sealed.LeaderToAlpha(region, unit)
	region:SetAlphaFromBoolean(UnitIsGroupLeader(unit), 1, 0)
end

-- Shows a mark while the unit is flagged for fighting other players.
function Sealed.PvPToAlpha(region, unit)
	region:SetAlphaFromBoolean(UnitIsPVP(unit), 1, 0)
end

-- The part a group member has taken: "TANK", "HEALER" or "DAMAGER", or nil for none. The game
-- seals it for anyone outside the group, who then counts as having none.
function Sealed.Role(unit)
	local role = UnitGroupRolesAssigned(unit)
	if issecretvalue(role) or role == "NONE" then
		return nil
	end
	return role
end

-- Shows a region while two unit names stand for the same creature (a group member who is the
-- player's target). The game answers nothing for pairs it will not compare.
function Sealed.SameUnitToAlpha(region, unit, other)
	local same = UnitIsUnit(unit, other)
	if IsPlainNil(same) then
		region:SetAlpha(0)
		return
	end
	region:SetAlphaFromBoolean(same, 1, 0)
end

---------------------------------------------------------------------------
-- Range, raid marks, threat
---------------------------------------------------------------------------
-- Fades a region while a group member is out of range. The game answers with two booleans: is the
-- unit in range, and could that be checked at all. Unchecked counts as in range.
function Sealed.RangeToAlpha(region, unit, nearAlpha, farAlpha)
	local inRange, checked = UnitInRange(unit)
	local whenChecked = C_CurveUtil.EvaluateColorValueFromBoolean(inRange, nearAlpha, farAlpha)
	region:SetAlpha(C_CurveUtil.EvaluateColorValueFromBoolean(checked, whenChecked, nearAlpha))
end

-- Whether one of the player's spells reaches a unit, as the game says it: "yes", "no", or
-- "nothing" where it gives no answer (the spell cannot be cast on that unit at all). Blizzard
-- documents the answer as one that is never sealed, and its own controller bar reads it in a
-- fight. Should it come back sealed all the same it is not looked at: it is "sealed", and handed
-- back as it is for the game's own arithmetic (ReachToAlpha).
local function Reaches(spell, unit)
	local answer = C_Spell.IsSpellInRange(spell, unit)
	if issecretvalue(answer) then
		return "sealed", answer
	elseif answer == true or answer == 1 then
		return "yes"
	elseif answer == false or answer == 0 then
		return "no"
	end
	return "nothing"
end

-- Whether a unit is asked about at all with spells of this kind: an attack only of someone the
-- player can attack, a helping spell only of someone the player can help, and neither of the
-- dead. What the game answers for a spell that cannot be cast on a unit is not relied on.
local function Asked(unit, kind)
	if UnitIsDeadOrGhost(unit) then
		return false
	end
	local can
	if kind == "attack" then
		can = UnitCanAttack("player", unit)
	else
		can = UnitCanAssist("player", unit)
	end
	return not issecretvalue(can) and can == true
end

-- Returns whether one of these spells reaches the unit, and whether one of them said it does not.
-- An answer the game sealed is neither: it is put into `sealed`, unread.
local function Reach(unit, kind, spells, sealed)
	if #spells == 0 or not Asked(unit, kind) then
		return false, false
	end
	local beyond = false
	for _, spell in ipairs(spells) do
		local answer, kept = Reaches(spell, unit)
		if answer == "yes" then
			return true, false
		elseif answer == "no" then
			beyond = true
		elseif answer == "sealed" then
			sealed[#sealed + 1] = kept
		end
	end
	return false, beyond
end

-- Whether the unit is so far away (or otherwise out of the world the player's game has loaded)
-- that the game does not draw it at all. Nothing reaches someone like that, and the game need
-- not have an answer about any spell and them.
local function OutOfSight(unit)
	local seen = UnitIsVisible(unit)
	return not issecretvalue(seen) and seen == false
end

-- Fades regions while a unit is beyond the reach of the player's own spells: for the frames of
-- someone who need not be of the group (the target, the focus). `attacks` and `helps` are spells
-- the player knows. The unit is within reach while one spell that can be cast on it reaches it,
-- and beyond while none does and one says so, or while it is out of sight altogether. Where no
-- spell can tell, a member of the group still has the game's own word on being in range, as on
-- the party frames; anyone else is drawn in full.
--
-- An answer the game hands over sealed is a yes or a no all the same. It is not read: the game
-- itself chooses between the two alphas by it, as it does for a party member's range, so the
-- frame fades in a fight too should the game seal these there. With several sealed answers the
-- unit is within reach if one of them says yes.
--
-- Returns what came of it: "near", "far" (out of reach, in the open), "sealed" (the game chose,
-- and only it knows which) or "open" (nothing could tell). With `hold` a unit found out of reach
-- is drawn in full once more all the same: Range.lua asks for that while the unit has only just
-- stepped out, so that someone running through the gap between a bow's reach and a blade's
-- does not make the frame blink.
function Sealed.ReachToAlpha(regions, unit, attacks, helps, nearAlpha, farAlpha, hold)
	local sealed = {}
	local near, beyond = Reach(unit, "attack", attacks, sealed)
	if not near then
		local helped, tooFar = Reach(unit, "help", helps, sealed)
		near, beyond = helped, beyond or tooFar
	end
	local alpha, verdict = nearAlpha, "near"
	if not near then
		if #sealed > 0 then
			verdict, alpha = "sealed", farAlpha
			for index = #sealed, 1, -1 do
				alpha = Either(sealed[index], nearAlpha, alpha)
			end
		elseif beyond or OutOfSight(unit) then
			verdict = "far"
			if not hold then
				alpha = farAlpha
			end
		else
			verdict = "open"
			local inRange, checked = UnitInRange(unit)
			if not IsPlainNil(inRange) and not IsPlainNil(checked) then
				alpha = Either(checked, Either(inRange, nearAlpha, farAlpha), nearAlpha)
			end
		end
	end
	for _, region in ipairs(regions) do
		region:SetAlpha(alpha)
	end
	return verdict
end

-- For /pug status: what the game answers for each of these spells and a unit right now, as
-- "yes", "no", "nothing" or "sealed", and "unasked" where spells of this kind are not asked
-- about the unit (see Asked) or there is no such unit.
function Sealed.ReachAnswers(unit, kind, spells)
	local asked = UnitExists(unit) and Asked(unit, kind)
	local answers = {}
	for index, spell in ipairs(spells) do
		answers[index] = asked and Reaches(spell, unit) or "unasked"
	end
	return answers
end

-- For /pug status: what the game says of a unit that decides whether it is asked about at all,
-- each as "yes", "no" or "sealed": is it dead, can the player attack it, can the player help it,
-- is it near enough for the game to draw it. A line of dashes for every spell says nothing by
-- itself; with these it says why.
local function Word(value)
	if issecretvalue(value) then
		return "sealed"
	end
	return value and "yes" or "no"
end

function Sealed.ReachState(unit)
	return {
		dead = Word(UnitIsDeadOrGhost(unit)),
		attack = Word(UnitCanAttack("player", unit)),
		help = Word(UnitCanAssist("player", unit)),
		seen = Word(UnitIsVisible(unit)),
	}
end

-- The raid mark (star, circle, ...) on a unit: one cell of the game's own sheet of eight.
local MARK_ROWS = RAID_TARGET_TEXTURE_ROWS or 4
local MARK_COLUMNS = RAID_TARGET_TEXTURE_COLUMNS or 4
function Sealed.RaidMarkToTexture(texture, unit)
	local index = GetRaidTargetIndex(unit)
	if IsPlainNil(index) then
		texture:Hide()
		return
	end
	texture:SetSpriteSheetCell(index, MARK_ROWS, MARK_COLUMNS)
	texture:Show()
end

-- For /pug status: what the game answers when asked for a unit's raid mark, told without
-- looking at a sealed answer: "none" (it names no mark), "sealed" (a mark, and which one the
-- game keeps to itself), or the mark's number where the game says it openly.
function Sealed.RaidMarkAnswer(unit)
	local index = GetRaidTargetIndex(unit)
	if IsPlainNil(index) then
		return "none"
	elseif issecretvalue(index) then
		return "sealed"
	end
	return index
end

-- How much the unit is being attacked, from 0 (not at all) to 3 (everything is on it), shown on
-- three stacked outlines: outline i runs from i-1 to i, so it is drawn once the level reaches i.
function Sealed.ThreatToBars(bars, unit)
	local level = UnitThreatSituation(unit)
	if IsPlainNil(level) then
		level = 0
	end
	for _, bar in ipairs(bars) do
		bar:SetValue(level)
	end
end

---------------------------------------------------------------------------
-- Casting
---------------------------------------------------------------------------
-- Puts the unit's cast or channel on a cast bar: the timer on parts.bar, the spell's name on
-- parts.text, its icon on parts.icon, and parts.shield shown while it cannot be interrupted.
-- Returns whether there is one, and the game's id for it (never sealed), which says later whether
-- a "cast ended" event is about the cast on show or about an older one.
--
-- The bar's colour is parts.open, and while the cast cannot be interrupted parts.shut, where
-- the frame has one. Each is six numbers: the fill's colour, then the colour of the empty part
-- behind it (parts.trough). Whether a cast can be interrupted may be sealed, so it is the game
-- that picks between the two, a number at a time.
function Sealed.CastToParts(parts, unit)
	local channel = false
	local duration = UnitCastingDuration(unit)
	if IsPlainNil(duration) then
		duration = UnitChannelDuration(unit)
		channel = true
		if IsPlainNil(duration) then
			return false
		end
	end

	local label, icon, shielded, castBarID, _
	if channel then
		_, label, icon, _, _, _, shielded, _, _, _, castBarID = UnitChannelInfo(unit)
	else
		_, label, icon, _, _, _, _, shielded, _, castBarID = UnitCastingInfo(unit)
	end
	if IsPlainNil(shielded) then
		shielded = false
	end

	-- A cast fills up; a channel drains.
	parts.bar:SetTimerDuration(duration, IMMEDIATE, channel and REMAINING or ELAPSED)
	parts.text:SetText(label)
	parts.icon:SetTexture(icon)
	parts.shield:SetAlphaFromBoolean(shielded, 1, 0)
	local open, shut = parts.open, parts.shut
	if shut then
		parts.bar:SetStatusBarColor(Either(shielded, shut[1], open[1]), Either(shielded, shut[2], open[2]), Either(shielded, shut[3], open[3]))
		parts.trough:SetVertexColor(Either(shielded, shut[4], open[4]), Either(shielded, shut[5], open[5]), Either(shielded, shut[6], open[6]))
	else
		parts.bar:SetStatusBarColor(open[1], open[2], open[3])
		parts.trough:SetVertexColor(open[4], open[5], open[6])
	end
	return true, castBarID
end

-- Hands the unit's cast or channel to a text binding of the game's (CastBar.lua makes one where
-- a frame wants the cast's time in numbers), which from then on writes the time on its text by
-- itself. How long another unit's cast takes is sealed: it goes from the game to the game.
function Sealed.CastToClock(clock, unit)
	local duration = UnitCastingDuration(unit)
	if IsPlainNil(duration) then
		duration = UnitChannelDuration(unit)
		if IsPlainNil(duration) then
			clock:SetEnabled(false)
			return
		end
	end
	clock:SetDuration(duration)
	clock:SetEnabled(true)
	clock:UpdateFontString()
end

-- What the game writes through a text binding given this pattern, for a span of `length`
-- seconds that begins now. The span is this addon's own, so nothing about it is sealed and the text can be
-- read: it shows whether the game takes the pattern as documented. Nil if the game seals the
-- text all the same.
function Sealed.TrialOfTimeFormat(pattern, components, length)
	local span = C_DurationUtil.CreateDuration()
	span:SetTimeFromStart(GetTime(), length)
	local binding = C_DurationUtil.CreateDurationTextBinding()
	binding:SetDuration(span)
	binding:SetTextFormat(pattern, components)
	local written = binding:GetFormattedText()
	if issecretvalue(written) then
		return nil
	end
	return written
end

-- Looks at a cast that is on show again: returns false if the unit is plainly not casting any
-- more, and otherwise makes the regions see-through once the cast's time is up. The game does not
-- always say that a cast has ended (a party member out of sight; players report a hunter's Aimed
-- Shot staying up for good, on the game's own frames too), and a bar that waited for the word
-- would then stand there until the next cast.
function Sealed.CastTimeLeftToAlpha(regions, unit)
	local duration = UnitCastingDuration(unit)
	if IsPlainNil(duration) then
		duration = UnitChannelDuration(unit)
		if IsPlainNil(duration) then
			return false
		end
	end
	local alpha = duration:EvaluateRemainingDuration(TIME_LEFT)
	for _, region in ipairs(regions) do
		region:SetAlpha(alpha)
	end
	return true
end

---------------------------------------------------------------------------
-- Auras (buffs and debuffs)
---------------------------------------------------------------------------
-- Nothing of them passes through here. While the game keeps auras sealed an addon may not even
-- ask which auras a unit has (every question in C_UnitAuras is an error then), so there is no
-- sealed answer to hand on: the icons are drawn by the game's own aura container, which
-- Elements\Auras.lua sets up.

---------------------------------------------------------------------------
-- Totems
---------------------------------------------------------------------------
-- Draws totem slot `slot` on an icon button (button.icon, button.cooldown), visible while a
-- totem stands there with time left on it. Returns whether one does, or nil when the game will
-- not say (in a fight everything about a totem is sealed).
--
-- Out of a fight the game says it all in the open, and the slot is drawn by the rule and the
-- numbers of the game's own totem frame: a totem, with time on it, from when it was set down.
--
-- In a fight none of that may be looked at, and what there is instead is the totem's span of
-- time as an object the sweep can take. The game hands one back only where there is a span:
-- for an empty slot it hands back nothing at all, whatever its documentation says (seen in the
-- game in 0.3.9, which gave that nothing to the sweep and was refused with an error at every
-- reload). So a slot without one is drawn as empty.
--
-- "Is there a totem" alone is not enough either. In a fight the game is said to answer yes for
-- the slot of every element the shaman has learnt, standing or not: players of another addon
-- met black squares that stayed until the fight ended. So the time left decides as well,
-- through a curve, since it may not be looked at.
function Sealed.TotemToButton(button, slot)
	local standing, _, start, length, icon = GetTotemInfo(slot)
	if not issecretvalue(standing) and not issecretvalue(start) and not issecretvalue(length) then
		-- (No answer at all about the slot counts as no totem.)
		local up = standing and type(start) == "number" and type(length) == "number" and length > 0 or false
		if up then
			button.icon:SetTexture(icon)
			button.cooldown:SetCooldown(start, length)
		end
		button:SetAlpha(up and 1 or 0)
		return up
	end
	local duration = GetTotemDuration(slot)
	if IsPlainNil(duration) then
		button:SetAlpha(0)
		return nil
	end
	button.icon:SetTexture(icon)
	button.cooldown:SetCooldownFromDurationObject(duration, true)
	local left = duration:EvaluateRemainingDuration(TIME_LEFT)
	button:SetAlpha(C_CurveUtil.EvaluateColorValueFromBoolean(standing, left, 0))
	return nil
end

-- For /pug status: what the game answers about a totem slot right now, with nothing sealed
-- looked at. Returns "nothing" (no answer at all), "sealed", "empty" or "standing"; for a
-- standing totem how long it lasts in seconds, where that is a number in the open; and whether
-- the game hands back a span of time for the slot. What is written above about the game and
-- its totems comes from players' reports: with these in the next one, it says what the game does.
function Sealed.TotemSlotAnswers(slot)
	local standing, _, _, length = GetTotemInfo(slot)
	local timed = not IsPlainNil(GetTotemDuration(slot))
	if issecretvalue(standing) then
		return "sealed", nil, timed
	elseif standing == nil then
		return "nothing", nil, timed
	elseif not standing then
		return "empty", nil, timed
	end
	local seconds = not issecretvalue(length) and type(length) == "number" and length or nil
	return "standing", seconds, timed
end

---------------------------------------------------------------------------
-- Three old functions the documentation says nothing about
---------------------------------------------------------------------------
-- Blizzard's generated API documentation does not describe these, so it does not say whether
-- their answers can be sealed. The game's own raid frames call all three. They are asked here
-- and treated as if they could be: a sealed answer counts as no answer.

-- "ready", "notready" or "waiting" while a ready check is up, else nil.
function Sealed.ReadyCheckAnswer(unit)
	local answer = GetReadyCheckStatus(unit)
	if issecretvalue(answer) then
		return nil
	end
	return answer
end

function Sealed.IsBeingResurrected(unit)
	local coming = UnitHasIncomingResurrection(unit)
	if issecretvalue(coming) then
		return false
	end
	return coming
end

-- How many are in the group, the player included; 0 alone. Unknown counts as a full raid.
function Sealed.GroupSize()
	local members = GetNumGroupMembers()
	if issecretvalue(members) then
		return 40
	end
	return members
end
