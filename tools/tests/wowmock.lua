-- A stand-in for the parts of the WoW Forever client that Pug Unit Frames touches, strict enough
-- to catch real mistakes:
--
--   * what the client seals, it seals here: health always; maximum health, power, names, classes,
--     casts, auras, threat, range and raid marks under the conditions Blizzard documents
--     (SecretReturns and SecretWhen... in Blizzard_APIDocumentationGenerated, explained in its
--     SecretPredicatesDocumentation.lua). A sealed value can be stored and handed on. Indexing
--     it, calling it, calculating with it, ordering it or joining it to a string is an error;
--   * a game function or widget method only takes a sealed value where Blizzard's documentation
--     says addon code may pass one (SecretArguments = "AllowedWhenTainted"). Anywhere else it is
--     an error, as in the client;
--   * widgets only have the methods listed here, so a misspelt or invented method is an error;
--   * protected frames (secure unit buttons, group headers, the game's own unit frames) refuse to
--     be shown, hidden, moved, sized or re-pointed by addon code while "in combat";
--   * the group header makes its buttons itself, from the addon's XML template, also in combat,
--     and runs the addon's initialConfigFunction for each, as SecureGroupHeaders.lua does;
--   * some of the game's own frames carry a forbidden aspect and refuse to have their events
--     touched, which the first simulator run of this addon showed the client does;
--   * whatever a protected frame is pinned to (anchored to, directly or through other frames)
--     can itself not be moved or sized by addon code in combat;
--   * an aura container that holds a group, and every aura button, runs no layout scripts, and
--     only a frame that runs none either may be pinned to one: a descendant, or a frame made
--     from the game's template for it (DisableUntrustedLayoutScriptsTemplate);
--   * an aura button passes every click on to what lies under it, and a click that no frame
--     takes goes to the world behind the interface (M.ClickOn works out where a click lands
--     from the frames' real places);
--   * an error the addon hands to the game's error handler fails the test that caused it.
--
-- What this cannot model, Lua 5.1 being what it is: comparing a sealed value with == and testing
-- one in an "if" are errors in the client and pass silently here. That is why only one file of
-- the addon (Sealed.lua) is allowed near such values, and run.py checks that it is so.
--
-- This is a model of the client, not the client: a pass here shows the addon's own logic is
-- consistent with Blizzard's documentation, not that the game agrees with the model.

local M = {
	combat = false,
	secure = 0,            -- > 0 while the game's own (secure) code is running
	now = 1000,            -- seconds on the game's clock
	locale = "enUS",
	units = {},            -- [token] = unit record, see M.SetUnit
	partySize = 0,         -- other members of the party
	raidSize = 0,          -- members of the raid, the player included; 0 = not in a raid
	resting = false,
	sealThreat = false,    -- one-unit threat queries are "generally not secret"; a test can make them so
	plainPower = {},       -- [power type] = true for a power the game never seals
	comboPoints = 0,
	totems = {},           -- [slot] = { icon =, start =, length = }
	readyCheck = {},       -- [unit] = "ready" | "notready" | "waiting"
	frames = {},           -- every frame made, in order
	named = {},            -- [name] = frame
	watched = {},          -- [frame] = true: shown and hidden with its unit by the game
	timers = {},           -- C_Timer.After calls waiting: { due =, fn = }
	printed = {},
	sounds = {},           -- sound kit ids played, in order
	luaErrors = {},        -- what reached the game's error handler
	blocked = {},          -- protected calls the client refused
	templateScripts = {},  -- [template] = { OnLoad = "lua source" }, read from the addon's XML by run.py
	templateParents = {},  -- [template] = the template it inherits
	settings = { categories = {}, opened = nil },
	tooltip = {},          -- what the tooltip was last asked to show
	reloads = 0,
	unreadableFonts = {},  -- [path] = true: a font file the game cannot read
	unknownFiles = {},     -- [path] = true: a file this running game does not know (it was not there when the game started)
	fontRefusal = "false", -- how a font file is refused: "false", "nothing", "drop", "named" or "error" (see FontString:SetFont)
	refuseOutlined = false, -- a game that takes a font file for plain text and refuses it for outlined text
	noAbsorbAnswer = false, -- UnitGetTotalAbsorbs answers nothing at all
	quietFonts = false,    -- a client that answers nothing, not true, for a font it takes
	fickleFonts = false,   -- every second time a text is given a font file, the text is left with no font, without a word
	fontTries = {},        -- [path] = how often a text was given that font file
	fontsUnnamed = false,  -- a text does not say which font file it holds (GetFont answers nothing for it)
	clampedAtNought = false, -- the shield calculator calls no shield in no room "more than fits"
	unknownFilters = {},   -- [word] = true: an aura filter word this client's containers do not know
	loadedAddOns = {},     -- [name] = true: another addon that is loaded
	addOnVersions = {},    -- [name] = the version that addon's .toc gives
	keysDown = {},         -- [key] = true: a key or controller button held down (M.KeyDown, M.KeyUp)
	mounted = false,       -- the player sits on a mount (M.Mount)
	-- The camera: how far away it is, how far the game lets it, every zoom it was asked for
	-- ({ by =, at = }, out above nought), and what can be wrong with it: `refused`, the game
	-- refuses an addon's zoom with its event and does nothing; `fails`, a zoom raises an error.
	-- What nothing documents, and a game may do any of: `scale`, how far the camera goes for an
	-- amount of one (a number, or a function of where it stands); `speed`, yards a second at
	-- which it closes on where it was sent (false: it is there at once), with `ahead` what it
	-- still has to go; `says`, whether the game answers with where the camera is or with where
	-- it is going.
	camera = { distance = 20, farthest = 39, calls = {}, refused = false, fails = false, scale = 1, speed = false, ahead = 0, says = "is" },
	padLabels = false,     -- how the controller in use is lettered: "Letters", "Shapes" or "Reverse" (Nintendo); false without one
	padBlind = false,      -- the game answers no for every controller button asked about as a key (IsKeyDown)
	padMisnamed = false,   -- the game's numbers do not lead back to the names it gave them
	padStateFails = false, -- asking the controller for its state raises an error
	padAsked = 0,          -- how often the controller was asked for its state
	soundFiles = {},       -- sound files played, in order: { path =, channel = }
	soundRefused = false,  -- the game will not play a sound file: PlaySoundFile answers false
	cvars = { Sound_EnableAllSound = "1", Sound_MasterVolume = "0.8", GamePadEnable = "1" }, -- the game's settings, as text
	driven = {},           -- [frame] = the rule the game shows and hides it by (RegisterStateDriver)
	keyDown = true,        -- the game's "cast on key down" setting, on unless the player changes it
	modifiers = "",        -- the keys held during a click: "", "shift-", "ctrl-", "alt-"
	destroyed = {},        -- totem slots sent away by a click, in order
	macros = {},           -- macro texts run by a click, in order
	petHappiness = nil,    -- 1 unhappy, 2 content, 3 happy; nil: no pet that has a mood
	sealComparisons = false, -- whether two unit names being the same creature comes back sealed
	noRangeWord = false,   -- of someone who is not of the group the game says nothing at all about being in range
	emptySlotsSayYes = false, -- in a fight, an empty totem slot answers "there is a totem"
	emptySlotsHaveSpans = false, -- an empty totem slot has a span of time all the same (the documentation's word, not the game's)
	emptySlotsSayOnlyNo = false, -- out of a fight an empty totem slot answers "no" and nothing after it
	totemSlotsUnanswered = false, -- the game answers nothing at all about a totem slot (MayReturnNothing)
	plainRaidMarks = false, -- a client that says a raid mark's number openly
	auraButtonLacks = {},  -- [method] = true: a client whose aura buttons have no such method (SetDurationText, SetCancelAuraButtons)
	timeTextRefusesWords = false, -- an aura button takes a text for the time, but not with a formatter of the addon's
	timeTextRefused = false, -- an aura button refuses a text for the time, however it is handed over
	noTimeWords = false,   -- a client whose formatter for seconds lacks what the game sets its own up with for auras
	noLayoutTemplate = false, -- a client without the template for frames that run no layout scripts
	cancelled = {},        -- buffs the game took off at a click on their icon: { unit =, id = }
	casts = {},            -- spells a secure button cast at a click: { spell =, unit = }
	worldClicks = {},      -- clicks that no frame took: they went to the world behind the interface
	raidMarkFails = false,  -- asking for a unit's raid mark raises an error
}
Mock = M

local function insecure()
	return M.secure == 0
end

-- Runs fn as the game's own code: protected calls are allowed whatever the combat state.
function M.Secure(fn, ...)
	M.secure = M.secure + 1
	local results = { pcall(fn, ...) }
	M.secure = M.secure - 1
	if not results[1] then
		error(results[2], 0)
	end
	return unpack(results, 2)
end

---------------------------------------------------------------------------
-- Sealed ("secret") values
---------------------------------------------------------------------------
local sealedValue = setmetatable({}, { __mode = "k" }) -- [sealed] = what is inside

local function Refuse(what)
	return function()
		error("attempted to " .. what .. " a sealed value", 2)
	end
end

local SEALED = {
	__index = Refuse("index"),
	__newindex = Refuse("index"),
	__call = Refuse("call"),
	__concat = Refuse("join"),
	__add = Refuse("calculate with"),
	__sub = Refuse("calculate with"),
	__mul = Refuse("calculate with"),
	__div = Refuse("calculate with"),
	__mod = Refuse("calculate with"),
	__pow = Refuse("calculate with"),
	__unm = Refuse("calculate with"),
	__lt = Refuse("order"),
	__le = Refuse("order"),
	__tostring = function() return "<sealed>" end,
}

local function Seal(value)
	local sealed = setmetatable({}, SEALED)
	sealedValue[sealed] = value
	return sealed
end

local function IsSealed(value)
	return type(value) == "table" and getmetatable(value) == SEALED
end

local function Unseal(value)
	if IsSealed(value) then
		return sealedValue[value]
	end
	return value
end

local function SealIf(condition, value)
	if condition and value ~= nil then
		return Seal(value)
	end
	return value
end

local function AnySealed(...)
	for i = 1, select("#", ...) do
		if IsSealed((select(i, ...))) then
			return true
		end
	end
	return false
end

M.Seal, M.Unseal, M.IsSealed = Seal, Unseal, IsSealed

-- For functions and methods that do not take sealed values from addon code.
local function Plain(what, ...)
	if insecure() and AnySealed(...) then
		error(what .. " does not accept a sealed value from addon code", 3)
	end
end

function issecretvalue(value)
	return IsSealed(value)
end

function canaccesstable(value)
	return type(value) == "table" and not IsSealed(value)
end

C_Secrets = {
	HasSecretRestrictions = function() return true end,
	ShouldUnitHealthMaxBeSecret = function(unit) local u = M.units[unit] return u ~= nil and not u.playerControlled end,
	ShouldUnitPowerBeSecret = function(unit) local u = M.units[unit] return u ~= nil and not M.plainPower[u.powerType] end,
	ShouldAurasBeSecret = function() return M.combat end,
	ShouldUnitIdentityBeSecret = function(unit) local u = M.units[unit] return u ~= nil and not (u.playerControlled or u.inGroup) end,
}

---------------------------------------------------------------------------
-- Spells
---------------------------------------------------------------------------
-- M.spells[id] = { name =, icon = }: what the game has on a spell. M.knownSpells[id] = true: the
-- player knows it. Each rank of a spell is a spell of its own, as on the Forever client.
--
-- A spell that is cast at someone also says how far it reaches: reach = yards, near = the least
-- distance where it has one (a bow's), harmful = true for an attack, helpful = true for a spell
-- that helps. A unit has a distance from the player in yards (M.units[token].distance; ten
-- where a scenario says nothing).
M.spells = {}
M.knownSpells = {}
M.spellAsks = 0 -- how often the addon asked whether a spell is known
M.reachAsks = 0 -- how often it asked whether a spell reaches someone
M.reachAsked = {} -- [spell] = how often about that one
M.reachSaysNo = false    -- a game that answers "no", not nothing, for a spell that cannot be cast on the unit at all
M.reachSealed = false    -- a game that seals whether a spell reaches someone, whatever its documentation says
M.reachAsNumbers = false -- a game that answers 1 and 0, as the old function of that name did
M.reachFails = false     -- asking whether a spell reaches someone raises an error
M.reachOfUnseen = false  -- a game that answers by the distance also for someone it does not draw
-- A game that has an answer only when asked one way: "target" (of the spell, with no unit named),
-- "book" (of the spell's place in the spell book) or "bar" (of an action button that holds it).
-- Asked any other way it answers nothing. nil: it answers every way, as documented.
M.reachOnlyBy = nil
M.reachMute = {}         -- [spell] = true: a spell the game has no answer about, whichever way it is asked
M.reachWayAsks = { target = 0, book = 0, bar = 0 } -- how often it was asked each of the other ways
M.bookFails = false      -- looking for a spell's place in the spell book raises an error
M.bookSearches = 0       -- how often the spell book was searched for a spell's place
M.bookRangeFails = false -- asking the spell book whether a spell reaches someone raises an error
M.barFails = false       -- asking an action button whether it reaches someone raises an error
M.barSearchFails = false -- searching the action bars for a spell raises an error
M.bars = {}              -- [slot] = the spell on that action button
M.barLooks = 0           -- how often the action bars were searched for a spell

-- What the game answers about a spell and a unit, whichever way it is asked.
local function ReachOf(spell, token)
	local known, unit = M.spells[spell], M.units[token or "target"]
	if not known or not known.reach or not M.knownSpells[spell] or not unit or M.reachMute[spell] then
		return nil
	end
	-- Nobody has seen what the game answers about someone it does not draw: here, nothing.
	if unit.visible == false and not M.reachOfUnseen then
		return nil
	end
	local helps = unit.canAssist
	if helps == nil then
		helps = (unit.reaction or 4) >= 5 and not unit.canAttack
	end
	local answer
	local fits = not unit.dead and not unit.ghost and ((known.harmful and unit.canAttack) or (known.helpful and helps) or false)
	if fits then
		local distance = unit.distance or 10
		answer = distance <= known.reach and distance >= (known.near or 0)
	elseif M.reachSaysNo then
		answer = false
	else
		return nil
	end
	if M.reachAsNumbers then
		answer = answer and 1 or 0
	end
	return SealIf(M.reachSealed, answer)
end

-- The spell book: every spell the player knows has a place in it, in the order of the spells'
-- numbers, so a spell learned later can move the ones after it. A rank that is not the highest
-- known of its name is hidden.
local function BookOrder()
	local order = {}
	for spell in pairs(M.knownSpells) do
		order[#order + 1] = spell
	end
	table.sort(order)
	return order
end

local function HiddenInBook(spell)
	local name = M.spells[spell] and M.spells[spell].name
	for other in pairs(M.knownSpells) do
		if other > spell and M.spells[other] and M.spells[other].name == name then
			return true
		end
	end
	return false
end

C_SpellBook = {
	-- SecretArguments = "AllowedWhenUntainted": no sealed spell from addon code.
	IsSpellKnown = function(spell, bank)
		Plain("C_SpellBook.IsSpellKnown", spell, bank)
		assert(type(spell) == "number", "IsSpellKnown needs a spell's number")
		M.spellAsks = M.spellAsks + 1
		return M.knownSpells[spell] == true
	end,
	-- "If found, returns the first slot position of a SpellBookItem matching the specified spell
	-- and criteria" (MayReturnNothing). includeHidden: "search includes SpellBookItems that are
	-- hidden from the SpellBook UI (ex: spells that have been replaced, ...)".
	FindSpellBookSlotForSpell = function(spell, includeHidden)
		Plain("C_SpellBook.FindSpellBookSlotForSpell", spell, includeHidden)
		assert(type(spell) == "number", "FindSpellBookSlotForSpell needs a spell's number")
		M.bookSearches = M.bookSearches + 1
		if M.bookFails then
			error("FindSpellBookSlotForSpell: the game would not look", 2)
		end
		if not M.knownSpells[spell] or (HiddenInBook(spell) and not includeHidden) then
			return
		end
		for slot, held in ipairs(BookOrder()) do
			if held == spell then
				return slot, 0
			end
		end
	end,
	-- "Returns true if the current target is within range of the SpellBookIem; False if out of
	-- range; Nil if range check was invalid".
	IsSpellBookItemInRange = function(slot, bank, token)
		Plain("C_SpellBook.IsSpellBookItemInRange", slot, bank, token)
		assert(type(slot) == "number" and bank == 0, "IsSpellBookItemInRange needs a place in the spell book")
		M.reachWayAsks.book = M.reachWayAsks.book + 1
		if M.bookRangeFails then
			error("IsSpellBookItemInRange: the game would not answer", 2)
		end
		if M.reachOnlyBy and M.reachOnlyBy ~= "book" then
			return nil
		end
		return ReachOf(BookOrder()[slot], token)
	end,
}

C_ActionBar = {
	-- "Returns the list of action bar slots that contain a specified spell." (MayReturnNothing)
	FindSpellActionButtons = function(spell)
		assert(type(Unseal(spell)) == "number", "FindSpellActionButtons needs a spell's number")
		M.barLooks = M.barLooks + 1
		if M.barSearchFails then
			error("FindSpellActionButtons: the game would not look", 2)
		end
		local slots = {}
		for slot, held in pairs(M.bars) do
			if held == spell then
				slots[#slots + 1] = slot
			end
		end
		table.sort(slots)
		if #slots > 0 then
			return slots
		end
	end,
	-- RequiresValidActionSlot. "If nil, range cannot be determined (eg. no target is available)."
	IsActionInRange = function(slot, token)
		Plain("C_ActionBar.IsActionInRange", slot, token)
		assert(type(slot) == "number" and slot >= 1 and slot <= 180, "IsActionInRange needs an action slot")
		M.reachWayAsks.bar = M.reachWayAsks.bar + 1
		if M.barFails then
			error("IsActionInRange: the game would not answer", 2)
		end
		if not M.bars[slot] or (M.reachOnlyBy and M.reachOnlyBy ~= "bar") then
			return nil
		end
		return ReachOf(M.bars[slot], token)
	end,
}

C_Spell = {
	-- "Returns nothing if spell is not found."
	GetSpellTexture = function(spell)
		local known = M.spells[spell]
		if known and known.icon then
			return known.icon, known.icon
		end
	end,
	GetSpellName = function(spell)
		local known = M.spells[spell]
		if known then
			return known.name
		end
	end,
	-- "Returns true if the current target is within range of the spell; False if out of range;
	-- Nil if range check was invalid" ("ie due to unknown/invalid spell, missing/invalid target,
	-- etc"). SecretArguments = "AllowedWhenTainted", and no flag that seals the answer: it is
	-- plain, and the game's own controller bar compares it in a fight. Whether a spell that
	-- cannot be cast on a unit (an attack on a friend) is "invalid" or simply "out of range" the
	-- documentation does not say: M.reachSaysNo is the second reading.
	IsSpellInRange = function(spell, token)
		M.reachAsks = M.reachAsks + 1
		M.reachAsked[Unseal(spell)] = (M.reachAsked[Unseal(spell)] or 0) + 1
		if token == nil then
			M.reachWayAsks.target = M.reachWayAsks.target + 1
		end
		if M.reachFails then
			error("IsSpellInRange: the game would not answer", 2)
		end
		-- With no unit named it is the player's target that is asked about.
		if M.reachOnlyBy and (M.reachOnlyBy ~= "target" or token ~= nil) then
			return nil
		end
		return ReachOf(Unseal(spell), Unseal(token))
	end,
}

---------------------------------------------------------------------------
-- Small globals
---------------------------------------------------------------------------
Enum = {
	StatusBarInterpolation = { Immediate = 0, ExponentialEaseOut = 1 },
	StatusBarTimerDirection = { ElapsedTime = 0, RemainingTime = 1 },
	LuaCurveType = { Linear = 0, Step = 1, Cosine = 2, Cubic = 3 },
	UnitAuraSortRule = { Unsorted = 0, Default = 1 },
	UnitAuraSortDirection = { Normal = 0, Reverse = 1 },
	ForbiddenAspect = { EventRegistrations = 16, ChangeParent = 1024 },
	PowerType = { Mana = 0, Rage = 1, Focus = 2, Energy = 3, ComboPoints = 4 },
}

function Mixin(object, ...)
	for index = 1, select("#", ...) do
		for key, value in pairs((select(index, ...))) do
			object[key] = value
		end
	end
	return object
end

STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
RAID_TARGET_TEXTURE_ROWS = 4
RAID_TARGET_TEXTURE_COLUMNS = 4

function print(...)
	local parts = {}
	for i = 1, select("#", ...) do
		parts[i] = tostring((select(i, ...)))
	end
	M.printed[#M.printed + 1] = table.concat(parts, " ")
end

function geterrorhandler()
	return function(message)
		M.luaErrors[#M.luaErrors + 1] = tostring(message)
	end
end

-- The client's xpcall hands extra arguments on to the function; plain Lua 5.1's does not.
local plainXpcall = xpcall
function xpcall(fn, handler, ...)
	local count, arguments = select("#", ...), { ... }
	return plainXpcall(function() return fn(unpack(arguments, 1, count)) end, handler)
end

function GetLocale() return M.locale end
function GetTime() return M.now end
function GetBuildInfo() return "1.60.1", "71037", "Nov 20 2026", 16001 end
function InCombatLockdown() return M.combat end
function IsResting() return M.resting end
function ReloadUI() M.reloads = M.reloads + 1 end

function CopyTable(source)
	local copy = {}
	for key, value in pairs(source) do
		copy[key] = type(value) == "table" and CopyTable(value) or value
	end
	return copy
end

function wipe(target)
	for key in pairs(target) do
		target[key] = nil
	end
	return target
end

-- Whether this running game knows a file: one of its own, or one that was in an addon's folder
-- when the game was started. It does not look whether the file is still there.
C_UIFileAsset = {
	IsKnownFile = function(asset)
		Plain("IsKnownFile", asset)
		assert(type(asset) == "string" or type(asset) == "number", "IsKnownFile needs a path or a file id")
		return not M.unknownFiles[asset]
	end,
}

C_AddOns = {
	-- M.addOnVersions[name] is the version of an addon a scenario wants to be there besides this one.
	GetAddOnMetadata = function(name, field)
		if field == "Version" and M.addOnVersions[name] then
			return M.addOnVersions[name]
		end
		return "0.0.0-test"
	end,
	-- M.loadedAddOns[name] = true for an addon a scenario wants to be there besides this one.
	IsAddOnLoaded = function(name) return M.loadedAddOns[name] or false end,
}

-- A key or a controller button: the game says whether it is down right now. A scenario presses
-- one with M.KeyDown and lets it go with M.KeyUp.
function M.KeyDown(key) M.keysDown[key] = true end
function M.KeyUp(key) M.keysDown[key] = nil end

function IsKeyDown(key)
	Plain("IsKeyDown", key)
	assert(type(key) == "string", "IsKeyDown needs the name of a key")
	if M.padBlind and key:find("^PAD") then
		return false
	end
	return M.keysDown[key] or false
end

-- The controller in use: how its buttons are lettered and which of them are down. With no
-- controller there is no state. The game names a button by its number, counted from 0, and
-- hands the buttons' state out as a list that starts at 1.
local PAD_BUTTONS = {
	"PADDUP", "PADDRIGHT", "PADDDOWN", "PADDLEFT", "PAD1", "PAD2", "PAD3", "PAD4", "PAD5", "PAD6",
	"PADLSTICK", "PADRSTICK", "PADLSHOULDER", "PADRSHOULDER", "PADLTRIGGER", "PADRTRIGGER",
	"PADFORWARD", "PADBACK", "PADSYSTEM", "PADSOCIAL", "PADPADDLE1", "PADPADDLE2", "PADPADDLE3", "PADPADDLE4",
}
C_GamePad = {
	GetActiveDeviceID = function() return M.padLabels and 1 or nil end,
	GetDeviceMappedState = function(deviceID)
		Plain("GetDeviceMappedState", deviceID)
		M.padAsked = M.padAsked + 1
		assert(not M.padStateFails, "the controller's state cannot be had")
		if not M.padLabels then
			return nil
		end
		local buttons = {}
		for place, name in ipairs(PAD_BUTTONS) do
			buttons[place] = M.keysDown[name] == true
		end
		return {
			name = "A controller", labelStyle = M.padLabels, buttonCount = #PAD_BUTTONS, axisCount = 0, stickCount = 0,
			buttons = buttons, axes = {}, sticks = {},
		}
	end,
	ButtonBindingToIndex = function(name)
		Plain("ButtonBindingToIndex", name)
		assert(type(name) == "string", "ButtonBindingToIndex needs the name of a button")
		for place, button in ipairs(PAD_BUTTONS) do
			if button == name then
				return place - 1
			end
		end
		return nil
	end,
	ButtonIndexToBinding = function(number)
		Plain("ButtonIndexToBinding", number)
		assert(type(number) == "number", "ButtonIndexToBinding needs a button's number")
		-- A controller the game cannot map answers with the name of the button beside it.
		return PAD_BUTTONS[number + 1 + (M.padMisnamed and 1 or 0)]
	end,
}

-- One of the game's settings, as text; nothing for a name it does not have.
C_CVar = {
	GetCVar = function(name)
		Plain("GetCVar", name)
		assert(type(name) == "string", "GetCVar needs the name of a setting")
		return M.cvars[name]
	end,
}

-- A sound file of the game's or of an addon's: the game answers whether it will play it.
function PlaySoundFile(path, channel)
	Plain("PlaySoundFile", path, channel)
	assert(type(path) == "string" or type(path) == "number", "PlaySoundFile needs a path or a file id")
	if M.soundRefused then
		return false
	end
	M.soundFiles[#M.soundFiles + 1] = { path = path, channel = channel }
	return true, #M.soundFiles
end
PixelUtil = { GetNearestPixelSize = function(size) return size end }
SlashCmdList = {}

C_Timer = {
	After = function(seconds, fn)
		Plain("C_Timer.After", seconds)
		M.timers[#M.timers + 1] = { due = M.now + seconds, fn = fn }
	end,
}

-- Colour objects, as CreateColor and the game's colour-returning functions make them.
local COLOR = {}
COLOR.__index = COLOR
function COLOR:GetRGB() return self.r, self.g, self.b end
function COLOR:GetRGBA() return self.r, self.g, self.b, self.a end

function CreateColor(r, g, b, a)
	return setmetatable({ r = r, g = g, b = b, a = a or 1 }, COLOR)
end

local CLASS_COLORS = {
	WARRIOR = { 0.78, 0.61, 0.43 }, PALADIN = { 0.96, 0.55, 0.73 }, HUNTER = { 0.67, 0.83, 0.45 },
	ROGUE = { 1.00, 0.96, 0.41 }, PRIEST = { 1.00, 1.00, 1.00 }, SHAMAN = { 0.00, 0.44, 0.87 },
	MAGE = { 0.25, 0.78, 0.92 }, WARLOCK = { 0.53, 0.53, 0.93 }, DRUID = { 1.00, 0.49, 0.04 },
}
M.CLASS_COLORS = CLASS_COLORS

-- SecretArguments = "AllowedWhenTainted": a sealed class in, sealed numbers out.
C_ClassColor = {
	GetClassColor = function(classFile)
		local sealed = IsSealed(classFile)
		local color = CLASS_COLORS[Unseal(classFile)]
		if not color then
			return nil
		end
		return CreateColor(SealIf(sealed, color[1]), SealIf(sealed, color[2]), SealIf(sealed, color[3]), 1)
	end,
}


---------------------------------------------------------------------------
-- Numbers to text. These take sealed numbers from addon code and answer with sealed text.
---------------------------------------------------------------------------
local function Thousands(number)
	local text = tostring(math.floor(number))
	local grouped = text:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (grouped:gsub("^,", ""))
end

local function Short(number)
	if number >= 1000000 then
		return ("%.1fM"):format(number / 1000000)
	elseif number >= 1000 then
		return ("%.1fK"):format(number / 1000)
	end
	return tostring(math.floor(number))
end

local function TextOf(fn)
	return function(number)
		return SealIf(IsSealed(number), fn(Unseal(number)))
	end
end

-- What the game's own frames write: up to five digits in full, more in thousands or millions.
local function Large(number)
	local digits = tostring(math.floor(number))
	if #digits > 8 then
		return digits:sub(1, -7) .. "M"
	elseif #digits > 5 then
		return digits:sub(1, -4) .. "K"
	end
	return Thousands(number)
end

BreakUpLargeNumbers = TextOf(Thousands)
AbbreviateNumbers = TextOf(Short)
AbbreviateLargeNumbers = TextOf(Large)
C_StringUtil = {
	TruncateWhenZero = TextOf(function(number)
		local whole = math.floor(number)
		return whole == 0 and "" or tostring(whole)
	end),
}

---------------------------------------------------------------------------
-- Curves and durations
---------------------------------------------------------------------------
local CURVE = {}
CURVE.__index = CURVE
function CURVE:SetType(curveType) Plain("Curve:SetType", curveType) self.type = curveType end
function CURVE:AddPoint(x, y)
	Plain("Curve:AddPoint", x, y)
	self.points[#self.points + 1] = { x = x, y = y }
	table.sort(self.points, function(a, b) return a.x < b.x end)
end

-- The value of a curve at x: for a colour curve a table of four numbers, else a number.
local function Evaluate(curve, x)
	local points = curve.points
	if #points == 0 then
		return curve.isColor and { 0, 0, 0, 0 } or 0
	end
	local function Value(point)
		if curve.isColor then
			return { point.y.r, point.y.g, point.y.b, point.y.a }
		end
		return point.y
	end
	if x <= points[1].x then
		return Value(points[1])
	end
	for index = #points, 1, -1 do
		local point = points[index]
		if x >= point.x then
			local nextPoint = points[index + 1]
			if curve.type == Enum.LuaCurveType.Step or not nextPoint then
				return Value(point)
			end
			local share = (x - point.x) / (nextPoint.x - point.x)
			local from, to = Value(point), Value(nextPoint)
			if curve.isColor then
				local mixed = {}
				for channel = 1, 4 do
					mixed[channel] = from[channel] + (to[channel] - from[channel]) * share
				end
				return mixed
			end
			return from + (to - from) * share
		end
	end
end

-- What a game function hands back after putting a (sealed) number through a curve.
local function Through(curve, x, sealed)
	if not curve then
		return SealIf(sealed, x)
	end
	local value = Evaluate(curve, x)
	if curve.isColor then
		return CreateColor(SealIf(sealed, value[1]), SealIf(sealed, value[2]), SealIf(sealed, value[3]), SealIf(sealed, value[4]))
	end
	return SealIf(sealed, value)
end

C_CurveUtil = {
	CreateCurve = function()
		return setmetatable({ points = {}, type = Enum.LuaCurveType.Linear }, CURVE)
	end,
	CreateColorCurve = function()
		return setmetatable({ points = {}, type = Enum.LuaCurveType.Linear, isColor = true }, CURVE)
	end,
	-- SecretArguments = "AllowedWhenTainted"
	EvaluateColorValueFromBoolean = function(flag, whenTrue, whenFalse)
		-- "boolean", Nilable = false: nothing is not a boolean.
		if flag == nil then
			error("bad argument #1 to 'EvaluateColorValueFromBoolean' (boolean expected, got nil)", 2)
		end
		local sealed = AnySealed(flag, whenTrue, whenFalse)
		local value
		if Unseal(flag) then
			value = Unseal(whenTrue)
		else
			value = Unseal(whenFalse)
		end
		return SealIf(sealed, value)
	end,
}

-- A span of time the game can draw but an addon cannot read. The mock keeps what it stands for.
local durationSpan = setmetatable({}, { __mode = "k" }) -- [object] = { start =, length =, sealed = }
local DURATION_METHODS = {}
-- The time left, put through a curve by the game. What comes out is sealed when the span is of
-- something the game seals.
function DURATION_METHODS:EvaluateRemainingDuration(curve)
	local span = durationSpan[self]
	assert(type(curve) == "table" and curve.points and not curve.isColor, "EvaluateRemainingDuration needs a number curve")
	return Through(curve, math.max(0, span.start + span.length - M.now), span.sealed)
end
-- A span of the addon's own: from a start, for a length. Nothing about it is sealed.
function DURATION_METHODS:SetTimeFromStart(start, length, modRate)
	Plain("SetTimeFromStart", start, length, modRate)
	assert(type(start) == "number" and type(length) == "number", "SetTimeFromStart needs a start and a length")
	local span = durationSpan[self]
	span.start, span.length, span.sealed = start, length, false
end
local DURATION = {
	__index = function(_, key)
		local method = DURATION_METHODS[key]
		if not method then
			error("this model's duration objects have no '" .. tostring(key) .. "'", 2)
		end
		return method
	end,
	__tostring = function() return "LuaDurationObject" end,
}

local function Duration(start, length, sealed)
	local object = setmetatable({}, DURATION)
	durationSpan[object] = { start = start, length = length, sealed = sealed and true or false }
	return object
end

local function IsDuration(value)
	return type(value) == "table" and getmetatable(value) == DURATION
end

function M.SpanOf(duration)
	return durationSpan[duration]
end

---------------------------------------------------------------------------
-- A time written on a text by the game
---------------------------------------------------------------------------
-- The game's formatter for a time in seconds (C_StringUtil.CreateSecondsFormatter) and its
-- duration text binding (C_DurationUtil.CreateDurationTextBinding): given a duration object, a
-- text and a format, the game keeps the time written on the text. Only what the addon uses is
-- here, and each call is checked against the generated documentation. What the formatter's
-- words look like in the game is not written down anywhere: "2.5s" here is this model's.
Enum.SecondsFormatterAbbreviation = { None = 0, Truncate = 1, OneLetter = 2 }
Enum.SecondsFormatterIntervalWhitespace = { Preserve = 0, Strip = 1, StripIgnoreLocale = 2 }
Enum.SecondsFormatterInterval = { Seconds = 0, Minutes = 1, Hours = 2, Days = 3 }
Enum.SecondsFormatterRounding = { RoundUp = 0, Truncate = 1 }
Enum.DurationTextBindingProperty = { RemainingDuration = 0, RemainingPercent = 1, ElapsedDuration = 2, ElapsedPercent = 3, TotalDuration = 4, StartTime = 5, EndTime = 6 }

local function OneOf(enum, value)
	for _, known in pairs(enum) do
		if known == value then
			return true
		end
	end
	return false
end

local SECONDS = {}
SECONDS.__index = function(_, key)
	return SECONDS[key] or error("this model's seconds formatters have no '" .. tostring(key) .. "'", 2)
end
function SECONDS:SetDefaultAbbreviation(abbreviation)
	Plain("SetDefaultAbbreviation", abbreviation)
	assert(OneOf(Enum.SecondsFormatterAbbreviation, abbreviation), "SetDefaultAbbreviation: not an abbreviation")
	rawset(self, "abbreviation", abbreviation)
end
function SECONDS:SetStripIntervalWhitespace(strip)
	Plain("SetStripIntervalWhitespace", strip)
	assert(OneOf(Enum.SecondsFormatterIntervalWhitespace, strip), "SetStripIntervalWhitespace: not a whitespace mode")
	rawset(self, "strip", strip ~= Enum.SecondsFormatterIntervalWhitespace.Preserve)
end
function SECONDS:SetMillisecondsThreshold(threshold)
	Plain("SetMillisecondsThreshold", threshold)
	assert(type(threshold) == "number" and threshold >= 0, "SetMillisecondsThreshold needs a number")
	rawset(self, "tenthsBelow", threshold)
end
-- What the game sets its own formatter for auras up with (Blizzard_AuraContainerShared.lua): how
-- fractions of a second go, the smallest unit, the largest unit by a curve over the seconds, how
-- many units are written, and whether the last one is rounded up.
function SECONDS:SetRounding(rounding)
	assert(not M.noTimeWords, "attempt to call method 'SetRounding' (a nil value)")
	Plain("SetRounding", rounding)
	assert(OneOf(Enum.SecondsFormatterRounding, rounding), "SetRounding: not a rounding mode")
	rawset(self, "truncates", rounding == Enum.SecondsFormatterRounding.Truncate)
end
function SECONDS:SetCanRoundUpLastUnit(can)
	Plain("SetCanRoundUpLastUnit", can)
	assert(type(can) == "boolean", "SetCanRoundUpLastUnit needs a boolean")
	rawset(self, "roundsUp", can)
end
function SECONDS:SetMinInterval(interval)
	Plain("SetMinInterval", interval)
	assert(OneOf(Enum.SecondsFormatterInterval, interval), "SetMinInterval: not an interval")
	rawset(self, "minInterval", interval)
end
function SECONDS:SetMaxIntervalCurve(curve)
	assert(type(curve) == "table" and curve.points and not curve.isColor, "SetMaxIntervalCurve needs a number curve")
	assert(curve.type == Enum.LuaCurveType.Step, "this model takes a step curve for the largest unit, as the game's own formatter has")
	rawset(self, "maxIntervalCurve", curve)
end
function SECONDS:SetDesiredUnitCount(count)
	Plain("SetDesiredUnitCount", count)
	assert(type(count) == "number" and count >= 1 and count == math.floor(count), "SetDesiredUnitCount needs a whole number")
	assert(count == 1, "this model writes one unit")
	rawset(self, "units", count)
end
local UNIT_SECONDS = { [0] = 1, [1] = 60, [2] = 3600, [3] = 86400 }
local UNIT_LETTER = { [0] = "s", [1] = "m", [2] = "h", [3] = "d" }
local UNIT_WORD = { [0] = "sec", [1] = "min", [2] = "hr", [3] = "day" }
local function WriteSeconds(formatter, value)
	local short = rawget(formatter, "abbreviation") == Enum.SecondsFormatterAbbreviation.OneLetter
	local gap = rawget(formatter, "strip") and "" or " "
	local curve = rawget(formatter, "maxIntervalCurve")
	if curve then
		-- One unit, the one the curve gives for a time this long: the seconds whole, a larger
		-- unit rounded up where the formatter may ("30m" for a buff with 29:59 left).
		local unit = Evaluate(curve, value)
		local count
		if unit == 0 then
			count = rawget(formatter, "truncates") and math.floor(value) or math.ceil(value)
		elseif rawget(formatter, "roundsUp") then
			count = math.ceil(value / UNIT_SECONDS[unit])
		else
			count = math.floor(value / UNIT_SECONDS[unit])
		end
		return ("%d"):format(count) .. gap .. (short and UNIT_LETTER[unit] or UNIT_WORD[unit])
	end
	if value < (rawget(formatter, "tenthsBelow") or 0) then
		return ("%.1f"):format(value) .. gap .. (short and "s" or "sec")
	elseif value < 60 then
		return ("%d"):format(math.ceil(value)) .. gap .. (short and "s" or "sec")
	end
	return ("%d"):format(math.floor(value / 60)) .. gap .. (short and "m" or "min")
end
function SECONDS:Format(value, abbreviation)
	Plain("SecondsFormatter:Format", value, abbreviation)
	assert(type(value) == "number", "Format needs a number of seconds")
	return WriteSeconds(self, value)
end

C_StringUtil.CreateSecondsFormatter = function()
	return setmetatable({}, SECONDS)
end

local BINDING = {}
BINDING.__index = function(_, key)
	return BINDING[key] or error("this model's duration text bindings have no '" .. tostring(key) .. "'", 2)
end
M.durationBindings = {}

-- What the game makes of a binding's duration through its format, and whether that is sealed
-- (it is, if the duration is). M.bindingsIgnorePatterns stands for a client that does not fill
-- a pattern's places, as the simulator does not: the pattern comes out as it went in, while a
-- binding given a plain formatter writes the time left as ever.
local function Compose(binding)
	local components = rawget(binding, "components")
	if not components then
		return nil
	end
	local span = rawget(binding, "duration") and durationSpan[rawget(binding, "duration")]
	local sealed = span and span.sealed
	if not span or span.length == 0 then
		if rawget(binding, "zeroText") ~= nil then
			return rawget(binding, "zeroText"), sealed
		end
	elseif M.now >= span.start + span.length and rawget(binding, "expiredText") ~= nil then
		return rawget(binding, "expiredText"), sealed
	end
	if M.bindingsIgnorePatterns and rawget(binding, "patterned") then
		return rawget(binding, "format"), sealed
	end
	local length = span and span.length or 0
	local left = span and math.max(0, span.start + span.length - M.now) or 0
	local values = {
		[Enum.DurationTextBindingProperty.RemainingDuration] = left,
		[Enum.DurationTextBindingProperty.ElapsedDuration] = length - left,
		[Enum.DurationTextBindingProperty.TotalDuration] = length,
	}
	local index = 0
	local written = rawget(binding, "format"):gsub("{}", function()
		index = index + 1
		local component = components[index]
		return WriteSeconds(component.formatter, values[component.property] or error("this model does not write that property of a duration"))
	end)
	return written, sealed
end

-- What the game does on a tick, or when asked: the text, written on the binding's font string.
local function WriteBinding(binding)
	local text = rawget(binding, "fontString")
	local written, sealed = Compose(binding)
	if text and written ~= nil then
		text.text = SealIf(sealed, written)
	end
end

function BINDING:SetFontString(text)
	assert(type(text) == "table" and text.widget == "FontString", "SetFontString needs a font string")
	rawset(self, "fontString", text)
end
-- SecretArguments = "AllowedWhenUntainted", as on StatusBar:SetTimerDuration, which takes the
-- duration of someone else's cast from addon code: the object is not itself a sealed value.
-- M.bindingsRefuseSealed stands for a client that draws the line elsewhere.
function BINDING:SetDuration(duration)
	assert(IsDuration(duration), "SetDuration needs a duration object")
	if M.bindingsRefuseSealed and durationSpan[duration].sealed and insecure() then
		error("DurationTextBinding:SetDuration(): secret values are not allowed from tainted code", 2)
	end
	rawset(self, "duration", duration)
end
function BINDING:SetTextFormat(format, components)
	Plain("SetTextFormat", format)
	assert(type(format) == "string" and type(components) == "table", "SetTextFormat needs a format string and its components")
	local places = select(2, format:gsub("{}", "{}"))
	assert(places == #components, "SetTextFormat: " .. places .. " placeholders for " .. #components .. " components")
	for _, component in ipairs(components) do
		assert(OneOf(Enum.DurationTextBindingProperty, component.property), "SetTextFormat: not a property of a duration")
		assert(getmetatable(component.formatter) == SECONDS, "SetTextFormat: a component needs a numeric formatter")
	end
	rawset(self, "format", format)
	rawset(self, "components", components)
	rawset(self, "patterned", true)
end
-- "Configures the text format ... to display the remaining duration using the supplied formatter."
function BINDING:SetFormatter(formatter)
	assert(getmetatable(formatter) == SECONDS, "SetFormatter needs a numeric formatter")
	rawset(self, "format", "{}")
	rawset(self, "components", { { property = Enum.DurationTextBindingProperty.RemainingDuration, formatter = formatter } })
	rawset(self, "patterned", false)
end
-- "Returns the text that would currently be assigned to the configured font string." Sealed
-- when the duration is.
function BINDING:GetFormattedText()
	local written, sealed = Compose(self)
	-- M.bindingsSealEverything: a client that hands every such text back sealed, whatever it is of.
	return SealIf(sealed or M.bindingsSealEverything, written or "")
end
function BINDING:SetEnabled(enabled)
	Plain("SetEnabled", enabled)
	assert(type(enabled) == "boolean", "SetEnabled needs a boolean")
	rawset(self, "enabled", enabled)
end
function BINDING:IsEnabled() return rawget(self, "enabled") end
function BINDING:SetExpiredText(text)
	assert(text == nil or type(text) == "string", "SetExpiredText needs a string or nil")
	rawset(self, "expiredText", text)
end
function BINDING:SetZeroDurationText(text)
	assert(text == nil or type(text) == "string", "SetZeroDurationText needs a string or nil")
	rawset(self, "zeroText", text)
end
function BINDING:UpdateFontString() WriteBinding(self) end

C_DurationUtil = {
	-- "Creates a zero duration container that can represent a time span."
	CreateDuration = function()
		M.durationsMade = (M.durationsMade or 0) + 1
		return Duration(0, 0, false)
	end,
	CreateDurationTextBinding = function()
		local binding = setmetatable({}, BINDING)
		rawset(binding, "enabled", false)
		M.durationBindings[#M.durationBindings + 1] = binding
		return binding
	end,
}

-- A tick: every binding that is switched on writes its time.
function M.TickDurationBindings()
	for _, binding in ipairs(M.durationBindings) do
		if rawget(binding, "enabled") then
			M.Secure(WriteBinding, binding)
		end
	end
end

---------------------------------------------------------------------------
-- Widgets
---------------------------------------------------------------------------
-- A widget here is a plain table, and the addon keeps things of its own on its frames (frame.kind,
-- frame.unit, frame.health, ...) as it does in the game. The model's own bookkeeping therefore
-- uses names the addon does not: anchors, widget, shown, scripts, events, attributes, aspects,
-- children, regions, level, strata and the like.
local Region, Texture, FontString, Frame, StatusBar, Cooldown, Button, CheckButton, EditBox = {}, {}, {}, {}, {}, {}, {}, {}, {}

local function Inherit(class, parent)
	for key, value in pairs(parent) do
		if class[key] == nil then
			class[key] = value
		end
	end
end

-- Refuses a protected call from addon code in combat. The client does not raise a Lua error for
-- these: it does nothing and fires ADDON_ACTION_BLOCKED. Here it is both noted and an error, so
-- the test that caused it fails where it happened.
local function Guard(self, what)
	if self.protected and M.combat and insecure() then
		M.blocked[#M.blocked + 1] = (self.name or "?") .. ":" .. what
		error(("%s is protected: addon code cannot call %s in combat"):format(self.name or "a frame", what), 3)
	end
end

local function Forbid(self)
	if self.forbidden and insecure() then
		error("attempt to use a forbidden object from addon code", 3)
	end
end

-- Whether a protected frame is pinned to this one, directly or through other frames.
local function HoldsProtected(region, seen)
	seen = seen or {}
	if seen[region] then
		return false
	end
	seen[region] = true
	for dependent in pairs(region.dependents or {}) do
		if dependent.protected or HoldsProtected(dependent, seen) then
			return true
		end
	end
	return false
end

-- What a protected frame is pinned to can not be moved or sized by addon code in combat either.
local function GuardPlace(self, what)
	Guard(self, what)
	if M.combat and insecure() and HoldsProtected(self) then
		M.blocked[#M.blocked + 1] = (self.name or self.widget or "?") .. ":" .. what
		error(("a protected frame is pinned to this %s: addon code cannot call %s on it in combat"):format(self.widget or "region", what), 3)
	end
end

-- Whether something runs no layout scripts: one of the game's aura buttons, an aura container
-- that holds a group, anything on one of those, or a frame made from the game's template for it.
local function RunsNoLayoutScripts(region)
	while region do
		if region.layoutScriptsOff or region.widget == "AuraButton" or (region.widget == "AuraContainer" and #(region.groups or {}) > 0) then
			return true
		end
		region = region.owner or region.parent
	end
	return false
end

-- Pins `self` to `other`. The game refuses to pin to something that runs no layout scripts
-- anything that does run them: an addon could read from those what the game keeps sealed.
local function Pin(self, other)
	if type(other) ~= "table" then
		return
	end
	if insecure() and RunsNoLayoutScripts(other) and not RunsNoLayoutScripts(self) then
		error("SetPoint: cannot be anchored to an object that runs no layout scripts (UntrustedLayoutScriptExecution): make the frame from DisableUntrustedLayoutScriptsTemplate", 3)
	end
	other.dependents = other.dependents or setmetatable({}, { __mode = "k" })
	other.dependents[self] = true
end
local function Unpin(self)
	for _, anchor in ipairs(self.anchors) do
		for index = 2, 3 do
			local other = anchor[index]
			if type(other) == "table" and other.dependents then
				other.dependents[self] = nil
			end
		end
	end
end

-- Region: what textures, font strings and frames share --------------------
function Region:GetParent() return self.parent end
function Region:SetPoint(point, ...)
	GuardPlace(self, "SetPoint")
	Plain("SetPoint", point, ...)
	assert(type(point) == "string", "SetPoint needs a point name")
	Pin(self, (...))
	self.anchors[#self.anchors + 1] = { point, ... }
end
function Region:ClearAllPoints() GuardPlace(self, "ClearAllPoints") Unpin(self) self.anchors = {} end
function Region:SetAllPoints(other)
	GuardPlace(self, "SetAllPoints")
	Unpin(self)
	Pin(self, other or self.parent)
	self.anchors = { { "ALL", other or self.parent } }
end
function Region:SetSize(width, height)
	GuardPlace(self, "SetSize")
	Plain("SetSize", width, height)
	assert(type(width) == "number" and type(height) == "number", "SetSize needs two numbers")
	self.width, self.height = width, height
end
function Region:SetWidth(width) GuardPlace(self, "SetWidth") Plain("SetWidth", width) assert(type(width) == "number") self.width = width end
function Region:SetHeight(height) GuardPlace(self, "SetHeight") Plain("SetHeight", height) assert(type(height) == "number") self.height = height end
function Region:GetWidth() return self.width or 0 end
function Region:GetHeight() return self.height or 0 end
function Region:IsShown() return self.shown end
function Region:IsVisible()
	local region = self
	while region do
		if not region.shown then
			return false
		end
		region = region.parent
	end
	return true
end
-- A texture with a fade on it (SetGradient) is drawn with the fade's own alpha in the game:
-- giving it an alpha as well did nothing to it (seen in the game with 0.3.4, where a cap that
-- was "made see-through" stood on every health bar). So this stand-in takes that for a mistake.
local FADE_AND_ALPHA = "a texture with a gradient is drawn with the gradient's own alpha in the game: an alpha of its own does nothing to it. Put the alpha on a frame."

-- SecretArguments = "AllowedWhenTainted"
function Region:SetAlpha(alpha)
	if self.gradient then
		error(FADE_AND_ALPHA, 2)
	end
	self.alpha = alpha
end
function Region:SetAlphaFromBoolean(flag, whenTrue, whenFalse)
	if self.gradient then
		error(FADE_AND_ALPHA, 2)
	end
	local value
	if Unseal(flag) then
		value = Unseal(whenTrue)
	else
		value = Unseal(whenFalse)
	end
	self.alpha = SealIf(AnySealed(flag, whenTrue, whenFalse), value)
end
function Region:GetAlpha() return self.alpha end

-- Showing and hiding. A frame's OnShow runs when it comes into view, its own doing or a parent's.
local function Appeared(region)
	if region.scripts and region.scripts.OnShow then
		region.scripts.OnShow(region)
	end
	for _, child in ipairs(region.children or {}) do
		if child.shown then
			Appeared(child)
		end
	end
end

function Region:Show()
	Forbid(self)
	Guard(self, "Show")
	if not self.shown then
		self.shown = true
		if self:IsVisible() then
			Appeared(self)
		end
	end
end
-- Going out of sight, its own doing or a parent's: an animation on a frame or on one of its
-- pictures stops there and then (it does not start again by itself when the frame is back), and
-- the frame's OnHide runs.
local function StopAnimations(region)
	for _, group in ipairs(region.animationGroups or {}) do
		rawset(group, "playing", false)
	end
end
local function Vanished(region)
	StopAnimations(region)
	for _, part in ipairs(region.regions or {}) do
		StopAnimations(part)
	end
	if region.scripts and region.scripts.OnHide then
		region.scripts.OnHide(region)
	end
	for _, child in ipairs(region.children or {}) do
		if child.shown then
			Vanished(child)
		end
	end
end

function Region:Hide()
	Forbid(self)
	Guard(self, "Hide")
	if self.shown then
		local seen = self:IsVisible()
		self.shown = false
		if seen then
			Vanished(self)
		else
			StopAnimations(self)
			if self.scripts and self.scripts.OnHide then
				self.scripts.OnHide(self)
			end
		end
	end
end
function Region:SetShown(shown)
	Plain("SetShown", shown)
	if shown then
		self:Show()
	else
		self:Hide()
	end
end

-- Texture ------------------------------------------------------------------
Inherit(Texture, Region)
-- SecretArguments = "AllowedWhenTainted" for all of these.
function Texture:SetTexture(texture) self.texture = texture self.atlas = nil end
-- A picture out of one of the game's own sheets, by name.
function Texture:SetAtlas(atlas, useAtlasSize)
	Plain("SetAtlas's own size flag", useAtlasSize)
	self.atlas = atlas
	self.texture = nil
end
function Texture:SetColorTexture(r, g, b, a) self.color = { r, g, b, a } end
function Texture:SetVertexColor(r, g, b, a) self.vertex = { r, g, b, a } end
function Texture:SetTexCoord(...) self.coords = { ... } end
-- A colour that runs from one to another across the texture: from `low` at the left or the
-- bottom to `high` at the right or the top.
function Texture:SetGradient(orientation, low, high)
	Plain("SetGradient's orientation", orientation)
	assert(orientation == "HORIZONTAL" or orientation == "VERTICAL", "SetGradient: not an orientation: " .. tostring(orientation))
	assert(type(low) == "table" and low.GetRGBA and type(high) == "table" and high.GetRGBA, "SetGradient takes two colour objects")
	if self.alpha ~= nil then
		error(FADE_AND_ALPHA, 2)
	end
	self.gradient = { orientation = orientation, low = { low:GetRGBA() }, high = { high:GetRGBA() } }
end
function Texture:SetBlendMode(mode) Plain("SetBlendMode", mode) self.blend = mode end
-- The picture in gray. SecretArguments = "AllowedWhenTainted".
function Texture:SetDesaturated(desaturated) self.desaturated = desaturated and true or false end
function Texture:SetSpriteSheetCell(cell, rows, columns)
	Plain("SetSpriteSheetCell's rows and columns", rows, columns)
	self.cell = cell
end

-- FontString ---------------------------------------------------------------
Inherit(FontString, Region)
-- A font file the game cannot read (M.unreadableFonts[path]) or does not know
-- (M.unknownFiles[path]) is refused. How, is the client's affair (M.fontRefusal):
--   "false"    it answers false, and the text keeps whatever font it had, which for a fresh one
--              is none (this is what the Forever client was seen to do);
--   "nothing"  it answers nothing at all, and the text keeps the font it had;
--   "drop"     it answers false and the text is left with no font;
--   "named"    it answers false, and the text names the file all the same when asked;
--   "error"    it raises an error, and the text is left with no font.
-- A font it takes it answers with true, or with nothing where M.quietFonts is set.
function FontString:SetFont(path, size, flags)
	Plain("SetFont", path, size, flags)
	assert(type(path) == "string" and type(size) == "number", "SetFont needs a path and a size")
	M.fontTries[path] = (M.fontTries[path] or 0) + 1
	local outlined = M.refuseOutlined and path ~= STANDARD_TEXT_FONT and type(flags) == "string" and flags:find("OUTLINE", 1, true)
	if M.unreadableFonts[path] or M.unknownFiles[path] or outlined then
		if M.fontRefusal == "error" then
			self.font = nil
			error("FontString:SetFont(): the font file could not be loaded", 2)
		elseif M.fontRefusal == "drop" then
			self.font = nil
			return false
		elseif M.fontRefusal == "nothing" then
			return
		elseif M.fontRefusal == "named" then
			self.font = { path, size, flags }
		end
		return false
	end
	if M.fickleFonts and path ~= STANDARD_TEXT_FONT then
		self.fontAsks = (self.fontAsks or 0) + 1
		if self.fontAsks % 2 == 0 then
			self.font = nil
			return
		end
	end
	self.font = { path, size, flags }
	if M.quietFonts then
		return
	end
	return true
end
function FontString:GetFont()
	if self.font and not M.fontsUnnamed then
		return self.font[1], self.font[2], self.font[3]
	end
end
function FontString:SetFontObject(name) Plain("SetFontObject", name) self.fontObject = name end
function FontString:SetJustifyH(justify) Plain("SetJustifyH", justify) self.justify = justify end
function FontString:SetWordWrap(wrap) Plain("SetWordWrap", wrap) self.wrap = wrap end
function FontString:SetMaxLines(lines) Plain("SetMaxLines", lines) assert(type(lines) == "number") self.maxLines = lines end
function FontString:SetShadowColor(...) Plain("SetShadowColor", ...) end
function FontString:SetShadowOffset(...) Plain("SetShadowOffset", ...) end
-- SecretArguments = "AllowedWhenTainted"
function FontString:SetTextColor(r, g, b, a) self.textColor = { r, g, b, a } end
-- A text with no font cannot be written on: in the game that is an error.
function FontString:SetText(text)
	if not self.font and not self.fontObject then
		error("FontString:SetText(): Font not set", 2)
	end
	self.text = text
end
function FontString:SetFormattedText(format, ...)
	Plain("SetFormattedText's format", format)
	if not self.font and not self.fontObject then
		error("FontString:SetFormattedText(): Font not set", 2)
	end
	local arguments = { ... }
	local sealed = AnySealed(...)
	for index = 1, select("#", ...) do
		arguments[index] = Unseal(arguments[index])
	end
	self.text = SealIf(sealed, format:format(unpack(arguments, 1, select("#", ...))))
end
function FontString:GetText() return self.text end

-- Frame --------------------------------------------------------------------
Inherit(Frame, Region)
function Frame:CreateTexture(name, layer, template, sublevel)
	local texture = setmetatable({ widget = "Texture", parent = self, shown = true, anchors = {}, layer = layer, sublevel = sublevel or 0 }, { __index = Texture })
	self.regions[#self.regions + 1] = texture
	return texture
end
function Frame:CreateFontString(name, layer, fontObject)
	local text = setmetatable({ widget = "FontString", parent = self, shown = true, anchors = {}, layer = layer, fontObject = fontObject }, { __index = FontString })
	self.regions[#self.regions + 1] = text
	return text
end
function Frame:GetChildren() return unpack(self.children) end
function Frame:SetParent(parent)
	Forbid(self)
	Guard(self, "SetParent")
	if self.aspects[Enum.ForbiddenAspect.ChangeParent] and insecure() then
		error("Function call not permitted due to forbidden aspect 'ChangeParent'", 2)
	end
	if self.parent then
		for index, child in ipairs(self.parent.children) do
			if child == self then
				table.remove(self.parent.children, index)
				break
			end
		end
	end
	self.parent = parent
	if parent then
		parent.children[#parent.children + 1] = self
	end
end
function Frame:IsProtected() return self.protected or false, self.protected or false end
function Frame:IsForbidden() return self.forbidden or false end
function Frame:HasAnyForbiddenAspects(aspect) Forbid(self) return self.aspects[aspect] or false end
function Frame:SetScale(scale)
	Guard(self, "SetScale")
	Plain("SetScale", scale)
	assert(type(scale) == "number" and scale > 0, "SetScale needs a positive number")
	self.scale = scale
end
function Frame:GetScale() return self.scale end
function Frame:GetEffectiveScale()
	local scale, frame = 1, self
	while frame do
		scale = scale * (frame.scale or 1)
		frame = frame.parent
	end
	return scale
end
function Frame:SetFrameLevel(level)
	Guard(self, "SetFrameLevel")
	Plain("SetFrameLevel", level)
	assert(type(level) == "number" and level >= 0, "a frame level cannot be negative")
	self.level = level
end
function Frame:GetFrameLevel() return self.level end
function Frame:SetFrameStrata(strata) Guard(self, "SetFrameStrata") Plain("SetFrameStrata", strata) self.strata = strata end
function Frame:SetClipsChildren(clips) Plain("SetClipsChildren", clips) self.clips = clips end
-- Drawn at its own opacity alone, whatever its parents' is (M.SeenAlpha works that out).
function Frame:SetIgnoreParentAlpha(ignore)
	Plain("SetIgnoreParentAlpha", ignore)
	assert(type(ignore) == "boolean", "SetIgnoreParentAlpha needs a boolean")
	self.ignoresParentAlpha = ignore
end
function Frame:EnableMouse(enable) Guard(self, "EnableMouse") Plain("EnableMouse", enable) self.mouse = enable and true or false end
function Frame:SetMovable(movable) Plain("SetMovable", movable) self.movable = movable end
function Frame:SetClampedToScreen(clamped) Guard(self, "SetClampedToScreen") self.clamped = clamped end
function Frame:RegisterForDrag(...) Plain("RegisterForDrag", ...) self.drag = { ... } end
function Frame:StartMoving() Guard(self, "StartMoving") assert(self.movable, "StartMoving on a frame that is not movable") self.moving = true end
function Frame:StopMovingOrSizing() Guard(self, "StopMovingOrSizing") self.moving = false end

-- Where a frame is, worked out from a single anchor to UIParent's centre or to nothing; enough
-- for the handles, which are the only frames the addon asks.
local function Box(frame)
	local width, height = frame:GetWidth(), frame:GetHeight()
	local anchor = frame.dropped or frame.anchors[1]
	if not anchor then
		return 0, 0, width, height
	end
	local point, x, y = anchor[1], anchor[4] or 0, anchor[5] or 0
	local left = point:find("LEFT") and x or point:find("RIGHT") and x - width or x - width / 2
	local bottom = point:find("BOTTOM") and y or point:find("TOP") and y - height or y - height / 2
	return left, bottom, width, height
end
function Frame:GetLeft() return (Box(self)) end
function Frame:GetRight() local left, _, width = Box(self) return left + width end
function Frame:GetBottom() return (select(2, Box(self))) end
function Frame:GetTop() local _, bottom, _, height = Box(self) return bottom + height end
function Frame:GetCenter()
	local left, bottom, width, height = Box(self)
	return left + width / 2, bottom + height / 2
end

-- Giving a frame a script for the mouse switches its mouse on, as the game does (the simulator,
-- which runs the game's own widget code, showed it: an EnableMouse(false) before such a script
-- is undone by it).
local MOUSE_SCRIPTS = { OnEnter = true, OnLeave = true, OnMouseDown = true, OnMouseUp = true }

function Frame:SetScript(script, fn)
	Forbid(self)
	assert(fn == nil or type(fn) == "function", "SetScript needs a function or nil")
	self.scripts[script] = fn
	if fn and MOUSE_SCRIPTS[script] then
		self.mouse = true
	end
end
function Frame:GetScript(script) return self.scripts[script] end
function Frame:HookScript(script, fn)
	Forbid(self)
	assert(type(fn) == "function", "HookScript needs a function")
	if MOUSE_SCRIPTS[script] then
		self.mouse = true
	end
	local before = self.scripts[script]
	self.scripts[script] = function(...)
		if before then
			before(...)
		end
		fn(...)
	end
end

function Frame:RegisterEvent(event)
	Forbid(self)
	Plain("RegisterEvent", event)
	self.events[event] = true
end
function Frame:RegisterUnitEvent(event, unit1, unit2)
	Forbid(self)
	Plain("RegisterUnitEvent", event, unit1, unit2)
	assert(type(unit1) == "string", "RegisterUnitEvent needs a unit")
	self.events[event] = { [unit1] = true, [unit2 or unit1] = true }
end
function Frame:UnregisterEvent(event) self.events[event] = nil end
function Frame:UnregisterAllEvents()
	Forbid(self)
	if self.aspects[Enum.ForbiddenAspect.EventRegistrations] and insecure() then
		error("Function call not permitted due to forbidden aspect 'EventRegistrations'", 2)
	end
	self.events = {}
end
function Frame:IsEventRegistered(event) return self.events[event] ~= nil end

function Frame:SetAttribute(name, value)
	Guard(self, "SetAttribute")
	Plain("SetAttribute", name, value)
	self.attributes[name] = value
	if self.scripts.OnAttributeChanged then
		self.scripts.OnAttributeChanged(self, name, value)
	end
end
function Frame:GetAttribute(name) return self.attributes[name] end

-- Animations: only what makes a frame pulse.
local AnimationGroup, Animation = {}, {}
AnimationGroup.__index = function(_, key)
	return AnimationGroup[key] or error("this model's animation groups have no '" .. tostring(key) .. "'", 2)
end
Animation.__index = function(_, key)
	return Animation[key] or error("this model's animations have no '" .. tostring(key) .. "'", 2)
end
local LOOPS = { NONE = true, REPEAT = true, BOUNCE = true }
function Frame:CreateAnimationGroup()
	local group = setmetatable({}, AnimationGroup)
	rawset(group, "owner", self)
	rawset(group, "animations", {})
	rawset(group, "playing", false)
	self.animationGroups = self.animationGroups or {}
	self.animationGroups[#self.animationGroups + 1] = group
	return group
end
-- A texture can carry animations of its own, which then work on it.
Texture.CreateAnimationGroup = Frame.CreateAnimationGroup
function AnimationGroup:SetLooping(kind) assert(LOOPS[kind], "SetLooping needs NONE, REPEAT or BOUNCE") rawset(self, "looping", kind) end
local ANIMATIONS = { Alpha = true, FlipBook = true }
function AnimationGroup:CreateAnimation(kind)
	assert(ANIMATIONS[kind], "this model only has Alpha and FlipBook animations")
	local animation = setmetatable({}, Animation)
	rawset(animation, "kind", kind)
	local animations = rawget(self, "animations")
	animations[#animations + 1] = animation
	return animation
end
function AnimationGroup:Play() rawset(self, "playing", true) end
function AnimationGroup:Stop() rawset(self, "playing", false) end
function AnimationGroup:IsPlaying() return rawget(self, "playing") end
function Animation:SetFromAlpha(alpha) Plain("SetFromAlpha", alpha) rawset(self, "from", alpha) end
function Animation:SetToAlpha(alpha) Plain("SetToAlpha", alpha) rawset(self, "to", alpha) end
function Animation:SetDuration(seconds) Plain("SetDuration", seconds) rawset(self, "seconds", seconds) end
function Animation:SetSmoothing(kind) Plain("SetSmoothing", kind) rawset(self, "smoothing", kind) end
-- A flip book: a sheet of pictures shown one at a time. Plain whole numbers only
-- (SecretArguments = "AllowedWhenUntainted"); a width or height of 0 is each picture's share.
local function FlipBookSetter(field, least)
	return function(self, number)
		assert(rawget(self, "kind") == "FlipBook", "only a FlipBook animation has " .. field)
		Plain("a flip book's " .. field, number)
		assert(type(number) == "number" and number >= least and number == math.floor(number), "a flip book's " .. field .. " is a whole number")
		rawset(self, field, number)
	end
end
Animation.SetFlipBookRows = FlipBookSetter("rows", 1)
Animation.SetFlipBookColumns = FlipBookSetter("columns", 1)
Animation.SetFlipBookFrames = FlipBookSetter("frames", 1)
Animation.SetFlipBookFrameWidth = FlipBookSetter("frameWidth", 0)
Animation.SetFlipBookFrameHeight = FlipBookSetter("frameHeight", 0)

-- StatusBar ----------------------------------------------------------------
Inherit(StatusBar, Frame)
function StatusBar:SetStatusBarTexture(texture)
	Plain("SetStatusBarTexture", texture)
	self.barTexture = self.barTexture or self:CreateTexture()
	self.barTexture.texture = texture
end
function StatusBar:GetStatusBarTexture() return self.barTexture end
-- SecretArguments = "AllowedWhenTainted" for the values and the colour, never for the interpolation.
function StatusBar:SetMinMaxValues(low, high, interpolation)
	Plain("SetMinMaxValues' interpolation", interpolation)
	self.low, self.high = low, high
end
function StatusBar:SetValue(value, interpolation)
	Plain("SetValue's interpolation", interpolation)
	assert(value ~= nil, "SetValue needs a value")
	self.value, self.interpolation, self.timer = value, interpolation, nil
end
function StatusBar:GetValue() return self.value end
function StatusBar:SetOrientation(orientation)
	Plain("SetOrientation", orientation)
	assert(orientation == "HORIZONTAL" or orientation == "VERTICAL", "SetOrientation needs HORIZONTAL or VERTICAL")
	self.orientation = orientation
end
function StatusBar:SetReverseFill(reverse) Plain("SetReverseFill", reverse) self.reverseFill = reverse and true or false end
function StatusBar:GetMinMaxValues() return self.low, self.high end
function StatusBar:SetStatusBarColor(r, g, b, a) self.barColor = { r, g, b, a } end
function StatusBar:SetTimerDuration(duration, interpolation, direction)
	Plain("SetTimerDuration's interpolation and direction", interpolation, direction)
	assert(IsDuration(duration), "SetTimerDuration needs a duration object")
	self.timer = { duration = duration, direction = direction }
end

-- Cooldown -----------------------------------------------------------------
Inherit(Cooldown, Frame)
function Cooldown:SetReverse(reverse) Plain("SetReverse", reverse) self.reverse = reverse end
function Cooldown:SetDrawEdge(draw) self.drawEdge = draw end
function Cooldown:SetHideCountdownNumbers(hide) Plain("SetHideCountdownNumbers", hide) self.hideNumbers = hide end
-- Takes the name of one of the game's font objects.
local GAME_FONTS = { NumberFontNormalSmall = true }
function Cooldown:SetCountdownFont(name)
	Plain("SetCountdownFont", name)
	assert(GAME_FONTS[name], "this model has no font object '" .. tostring(name) .. "'")
	self.countdownFont = name
end
-- The sweep of a secure button is the button's business: set on a cooldown that sits directly
-- on a protected frame, it is refused in a fight (the simulator, which runs the game's own
-- widget rules, refused exactly that and nothing one step further away).
local function GuardSweep(self, what)
	Guard(self, what)
	if self.parent and self.parent.protected and M.combat and insecure() then
		M.blocked[#M.blocked + 1] = what
		error("a cooldown on a protected frame cannot be set by addon code in combat", 3)
	end
end
-- The duration is not nilable (FrameAPICooldownDocumentation.lua), and the game says so: handed
-- nothing, it raised "bad argument #2 to '?' (Usage: self:SetCooldownFromDurationObject(duration
-- [, clearIfZero]))" in a player's report.
function Cooldown:SetCooldownFromDurationObject(duration, clearIfZero)
	GuardSweep(self, "SetCooldownFromDurationObject")
	Plain("SetCooldownFromDurationObject's clearIfZero", clearIfZero)
	if not IsDuration(duration) then
		error("bad argument #2 to '?' (Usage: self:SetCooldownFromDurationObject(duration [, clearIfZero]))", 2)
	end
	self.duration, self.start, self.length = duration, nil, nil
end
-- The old way, with a start and a length in plain numbers: SecretArguments = "AllowedWhenUntainted",
-- so nothing sealed from addon code. The game's own totem frame draws its sweeps with this.
function Cooldown:SetCooldown(start, length, modRate)
	GuardSweep(self, "SetCooldown")
	Plain("SetCooldown", start, length, modRate)
	if type(start) ~= "number" or type(length) ~= "number" or (modRate ~= nil and type(modRate) ~= "number") then
		error("bad argument to '?' (Usage: self:SetCooldown(start, duration [, modRate]))", 2)
	end
	self.duration, self.start, self.length = nil, start, length
end

-- Button, CheckButton, EditBox ---------------------------------------------
Inherit(Button, Frame)
function Button:RegisterForClicks(...) Guard(self, "RegisterForClicks") Plain("RegisterForClicks", ...) self.clicks = { ... } end
function Button:SetText(text) Plain("Button:SetText", text) self.text = text end
function Button:GetText() return self.text end
function Button:SetEnabled(enabled) Guard(self, "SetEnabled") self.enabled = enabled and true or false end
function Button:IsEnabled() return self.enabled end
function Button:Click(mouseButton)
	if self.scripts.OnClick then
		self.scripts.OnClick(self, mouseButton or "LeftButton", false)
	end
end

-- A click of the mouse as the player makes it: the press, then the release, each handed to the
-- button only if it takes that half of a click of that button, is on screen and takes the mouse.
-- `modifiers` is "", "shift-", "ctrl-" or "alt-". The game's handlers run as the game's own code.
function M.Press(button, mouseButton, modifiers)
	mouseButton = mouseButton or "LeftButton"
	M.modifiers = modifiers or ""
	M.clicked = nil
	for _, down in ipairs({ true, false }) do
		local half = down and "Down" or "Up"
		local takes = false
		for _, registered in ipairs(button.clicks or { "LeftButtonUp" }) do
			if registered == mouseButton .. half or registered == "Any" .. half then
				takes = true
			end
		end
		if takes and button.mouse ~= false and button:IsVisible() and button.scripts.OnClick then
			M.Secure(button.scripts.OnClick, button, mouseButton, down)
		end
	end
	M.modifiers = ""
end

---------------------------------------------------------------------------
-- Where a frame is, and where a click lands
---------------------------------------------------------------------------
-- A region's rectangle from its anchors, as the game works it out: left, bottom, width, height
-- in the units of the frames around it, or nothing where it has no place (no anchors, or
-- pinned to something that has none). Scale is left out: what is measured here are frames of
-- one unit frame, which share theirs. The screen's middle is where a frame pinned to nothing
-- stands, as for the handles.
local EDGE = { TOPLEFT = { "left", "top" }, TOP = { "centerX", "top" }, TOPRIGHT = { "right", "top" },
	LEFT = { "left", "centerY" }, CENTER = { "centerX", "centerY" }, RIGHT = { "right", "centerY" },
	BOTTOMLEFT = { "left", "bottom" }, BOTTOM = { "centerX", "bottom" }, BOTTOMRIGHT = { "right", "bottom" } }
function M.Rect(region, seen)
	if region == UIParent then
		return -UIParent.width / 2, -UIParent.height / 2, UIParent.width, UIParent.height
	end
	-- `seen` holds what is being worked out further up: something pinned to itself has no place.
	seen = seen or {}
	if seen[region] then
		return nil
	end
	seen[region] = true
	local known = {}
	for _, anchor in ipairs(region.anchors) do
		local point, other, otherPoint, x, y = anchor[1], anchor[2], anchor[3], anchor[4], anchor[5]
		if type(other) == "number" then
			-- SetPoint(point, x, y): against the parent, at the same point.
			other, otherPoint, x, y = region.parent or UIParent, point, anchor[2], anchor[3]
		elseif type(other) == "string" then
			other = _G[other]
		elseif other == nil then
			other = region.parent or UIParent
		end
		local left, bottom, width, height = M.Rect(other, seen)
		if not left then
			seen[region] = nil
			return nil
		end
		if point == "ALL" then
			known.left, known.right, known.bottom, known.top = left, left + width, bottom, bottom + height
		else
			local at = { left = left, centerX = left + width / 2, right = left + width, bottom = bottom, centerY = bottom + height / 2, top = bottom + height }
			local theirs, mine = EDGE[otherPoint or point], EDGE[point]
			assert(theirs and mine, "this model does not know the point " .. tostring(point))
			known[mine[1]] = at[theirs[1]] + (x or 0)
			known[mine[2]] = at[theirs[2]] + (y or 0)
		end
	end
	seen[region] = nil
	local width, height = region.width or 0, region.height or 0
	local left, bottom
	if known.left and known.right then
		left, width = known.left, known.right - known.left
	elseif known.left then
		left = known.left
	elseif known.right then
		left = known.right - width
	elseif known.centerX then
		left = known.centerX - width / 2
	end
	if known.bottom and known.top then
		bottom, height = known.bottom, known.top - known.bottom
	elseif known.bottom then
		bottom = known.bottom
	elseif known.top then
		bottom = known.top - height
	elseif known.centerY then
		bottom = known.centerY - height / 2
	end
	if not left or not bottom then
		return nil
	end
	return left, bottom, width, height
end

-- Whether a frame takes the mouse: one that was told to, and a button unless told not to.
local function TakesMouse(frame)
	if frame.mouse ~= nil then
		return frame.mouse
	end
	return frame.widget == "Button" or frame.widget == "CheckButton" or frame.widget == "AuraButton"
end

-- One of the game's aura buttons and whatever is on it passes every click on (the forbidden
-- aspect AlwaysPropagateInput, which "propagates to any children").
local function PassesOn(frame)
	while frame do
		if frame.widget == "AuraButton" then
			return true
		end
		frame = frame.parent
	end
	return false
end

-- The frames a click at this place falls on, the topmost first: those that are on screen, take
-- the mouse and have the place inside them. A frame without a width or a height has no inside.
function M.FramesAt(x, y)
	local found = {}
	for order, frame in ipairs(M.frames) do
		if frame.widget ~= "Cooldown" and frame:IsVisible() and TakesMouse(frame) then
			local left, bottom, width, height = M.Rect(frame)
			if left and width > 0 and height > 0 and x >= left and x <= left + width and y >= bottom and y <= bottom + height then
				found[#found + 1] = { frame = frame, order = order }
			end
		end
	end
	table.sort(found, function(a, b)
		if a.frame.level ~= b.frame.level then
			return a.frame.level > b.frame.level
		end
		return a.order > b.order
	end)
	local frames = {}
	for index, entry in ipairs(found) do
		frames[index] = entry.frame
	end
	return frames
end

-- A click of the mouse at a place: the topmost frame there has it, and where that one passes
-- its clicks on, the next one under it has it as well, and so on down. A click that no frame
-- keeps is a click on the world. Returns the frames that had the click, in order.
function M.ClickAt(x, y, mouseButton, modifiers)
	mouseButton = mouseButton or "LeftButton"
	local had, kept = {}, false
	for _, frame in ipairs(M.FramesAt(x, y)) do
		had[#had + 1] = frame
		if frame.scripts.OnClick or frame.widget == "AuraButton" then
			M.Press(frame, mouseButton, modifiers)
		end
		if not PassesOn(frame) then
			kept = true
			break
		end
	end
	if not kept then
		M.worldClicks[#M.worldClicks + 1] = { button = mouseButton, x = x, y = y }
	end
	return had
end

-- A click in the middle of a frame.
function M.ClickOn(frame, mouseButton, modifiers)
	local left, bottom, width, height = M.Rect(frame)
	assert(left and width > 0 and height > 0, "this frame has no place on the screen to click")
	return M.ClickAt(left + width / 2, bottom + height / 2, mouseButton, modifiers)
end

Inherit(CheckButton, Button)
function CheckButton:SetChecked(checked) Plain("SetChecked", checked) self.checked = checked and true or false end
function CheckButton:GetChecked() return self.checked end

Inherit(EditBox, Frame)
function EditBox:SetMultiLine(multi) self.multiLine = multi end
function EditBox:SetAutoFocus(auto) self.autoFocus = auto end
function EditBox:SetMaxLetters(count) self.maxLetters = count end
function EditBox:SetFontObject(name) self.fontObject = name end
function EditBox:SetText(text) Plain("EditBox:SetText", text) assert(type(text) == "string") self.text = text end
function EditBox:GetText() return self.text or "" end
function EditBox:SetFocus() self.focused = true end
function EditBox:ClearFocus() self.focused = false end
function EditBox:HighlightText() self.highlighted = true end

-- Slider --------------------------------------------------------------------
-- A value between two ends. Setting one outside them brings it inside; a value that changes runs
-- OnValueChanged, the same value again does not.
local Slider = {}
Inherit(Slider, Frame)
function Slider:SetMinMaxValues(low, high)
	Plain("SetMinMaxValues", low, high)
	assert(type(low) == "number" and type(high) == "number" and low <= high, "SetMinMaxValues needs two numbers in order")
	self.low, self.high = low, high
end
function Slider:GetMinMaxValues() return self.low, self.high end
function Slider:SetValueStep(step)
	Plain("SetValueStep", step)
	assert(type(step) == "number" and step > 0, "SetValueStep needs a number above nought")
	self.step = step
end
function Slider:GetValueStep() return self.step end
function Slider:SetObeyStepOnDrag(obey) self.obeyStep = obey and true or false end
function Slider:GetValue() return self.value end
function Slider:SetValue(value, byHand)
	Plain("Slider:SetValue", value)
	assert(type(value) == "number", "Slider:SetValue needs a number")
	assert(self.low and self.high, "a slider is given its ends before a value")
	value = math.max(self.low, math.min(self.high, value))
	if value ~= self.value then
		self.value = value
		if self.scripts.OnValueChanged then
			self.scripts.OnValueChanged(self, value, byHand and true or false)
		end
	end
end
function Slider:SetEnabled(enabled) self.enabled = enabled and true or false end
function Slider:IsEnabled() return self.enabled ~= false end

-- The thumb pulled to a place by the player: onto a step where the slider keeps to its steps
-- while it is dragged, and wherever the pointer is where it does not.
function M.Drag(slider, value)
	if slider.obeyStep and slider.step then
		value = slider.low + math.floor((value - slider.low) / slider.step + 0.5) * slider.step
	end
	slider:SetValue(value, true)
end

-- The game's slider with a stepper at each end, as its own settings window has them
-- (Blizzard_SharedXML/Shared/Slider/MinimalSlider.xml and .lua): the frame holds the slider
-- itself, a button back and one forward, and five texts that a formatter each can fill and show.
-- What changes is announced to whoever registered for it, called with the one who registered
-- first and the value after.
MinimalSliderWithSteppersMixin = {
	Event = { OnValueChanged = "OnValueChanged", OnInteractStart = "OnInteractStart", OnInteractEnd = "OnInteractEnd" },
	Label = { Left = 1, Right = 2, Top = 3, Min = 4, Max = 5 },
}
local SteppedSlider = {}
function SteppedSlider:Init(value, minValue, maxValue, steps, formatters)
	assert(type(steps) == "number" and steps > 0, "a slider needs a number of steps")
	self.Slider:SetMinMaxValues(minValue, maxValue)
	self.Slider:SetValueStep((maxValue - minValue) / steps)
	self.Slider:SetValue(value)
	self.formatters = formatters
	self:FormatValue(value)
	self.Slider:SetScript("OnValueChanged", function(_, now)
		self:FormatValue(now)
		for owner, fn in pairs(self.callbacks.OnValueChanged or {}) do
			fn(owner, now)
		end
	end)
end
function SteppedSlider:FormatValue(value)
	for label, formatter in pairs(self.formatters or {}) do
		local text = self.Labels[label]
		if text then
			text:SetText(formatter(value))
			text:Show()
		end
	end
end
function SteppedSlider:RegisterCallback(event, fn, owner)
	assert(type(event) == "string", "CallbackRegistryMixin::RegisterCallback 'event' requires string type.")
	assert(MinimalSliderWithSteppersMixin.Event[event], "this slider announces no '" .. event .. "'")
	assert(type(fn) == "function", "CallbackRegistryMixin::RegisterCallback 'func' requires function type.")
	assert(type(owner) ~= "number", "CallbackRegistryMixin:RegisterCallback 'owner' as number is reserved internally.")
	assert(owner ~= nil, "this model wants to know who registers")
	self.callbacks[event] = self.callbacks[event] or {}
	self.callbacks[event][owner] = fn
	return owner
end
function SteppedSlider:SetValue(value) self.Slider:SetValue(value) end
function SteppedSlider:SetEnabled(enabled) self.Slider:SetEnabled(enabled) end

local CLASSES = { Frame = Frame, StatusBar = StatusBar, Cooldown = Cooldown, Button = Button, CheckButton = CheckButton, EditBox = EditBox, Slider = Slider }

---------------------------------------------------------------------------
-- Templates and CreateFrame
---------------------------------------------------------------------------
-- An attribute as a secure button looks it up for a click: with the keys held and the button,
-- then with "any keys", then with "any button", then bare (SecureButton_GetModifiedAttribute).
-- A button here is the left or the right mouse button, or a name an attribute gave the click
-- (see "helpbutton" below), which goes into an attribute's name after a hyphen. Where the frame
-- has no such attribute and says "useparent-<name>", its parent is asked the same.
local function ClickAttribute(self, name, mouseButton)
	local prefix = M.modifiers
	local suffix = mouseButton == "RightButton" and "2" or mouseButton == "LeftButton" and "1" or "-" .. mouseButton
	local attributes = self.attributes
	local value = attributes[prefix .. name .. suffix]
	if value == nil then value = attributes["*" .. name .. suffix] end
	if value == nil then value = attributes[prefix .. name .. "*"] end
	if value == nil then value = attributes["*" .. name .. "*"] end
	if value == nil then value = attributes[name] end
	if value == nil and (attributes["useparent-" .. name] or attributes["useparent*"]) and self.parent and self.parent.attributes then
		value = ClickAttribute(self.parent, name, mouseButton)
	end
	return value
end

-- What Blizzard's SecureUnitButton_OnClick does with a click. "target" and the menu only go
-- through for a click that Blizzard's click bindings list, and those list the plain left click
-- and the plain right click: with a key held, such a click does nothing. Other actions (a macro)
-- are not held back.
function SecureUnitButton_OnClick(self, mouseButton, down)
	if down then
		return
	end
	local kind = ClickAttribute(self, "type", mouseButton)
	local listed = M.modifiers == ""
	if (kind == "target" or kind == "menu" or kind == "togglemenu") and not listed then
		return
	end
	M.clicked = { frame = self, button = mouseButton, unit = self:GetAttribute("unit"), action = kind }
	if kind == "macro" then
		M.clicked.macro = ClickAttribute(self, "macrotext", mouseButton)
		M.macros[#M.macros + 1] = M.clicked.macro
	end
end

-- What Blizzard's SecureActionButton_OnClick does: it acts on the press or on the release of a
-- click, as the "cast on key down" setting says, and passes over the other.
--
-- A click is given another name by whom it would fall on (SecureTemplates.lua,
-- GetConvertedButtonUnitAndActionType): "harmbutton" for a unit the player can attack,
-- "helpbutton" for one the player can help, and what the click does is then looked up under
-- that name. For a unit that is neither, and where there is no such attribute, it keeps its own.
function SecureActionButton_OnClick(self, mouseButton, down)
	if (down and true or false) ~= M.keyDown then
		return
	end
	local token = ClickAttribute(self, "unit", mouseButton)
	local unit = token and M.units[token] or nil
	local button = mouseButton
	if unit then
		local canAttack = unit.canAttack and true or false
		local canHelp = not canAttack and (unit.reaction or 4) >= 5
		if canAttack then
			button = ClickAttribute(self, "harmbutton", mouseButton) or mouseButton
		elseif canHelp then
			button = ClickAttribute(self, "helpbutton", mouseButton) or mouseButton
		end
		if button ~= mouseButton then
			token = ClickAttribute(self, "unit", button)
			unit = token and M.units[token] or nil
		end
	end
	if token and token ~= "none" and not unit then
		return -- nobody there
	end
	local kind = ClickAttribute(self, "type", button)
	if kind == "destroytotem" then
		local slot = ClickAttribute(self, "totem-slot", button)
		assert(type(slot) == "number", "destroytotem needs a totem-slot")
		M.destroyed[#M.destroyed + 1] = slot
		M.totems[slot] = nil
	elseif kind == "spell" then
		-- CastSpellByID for a number, CastSpellByName for a name.
		local spell = ClickAttribute(self, "spell", button)
		if spell ~= nil then
			M.casts[#M.casts + 1] = { spell = spell, unit = token, by = tonumber(spell) and "number" or "name" }
		end
	end
end

local PROTECTED_TEMPLATES = {
	SecureUnitButtonTemplate = true, SecureGroupHeaderTemplate = true, SecureGroupPetHeaderTemplate = true, SecureActionButtonTemplate = true,
}

local function IsTemplate(template, wanted)
	while template do
		if template == wanted then
			return true
		end
		template = M.templateParents[template]
	end
	return false
end

function CreateFrame(kind, name, parent, template)
	local class = CLASSES[kind]
	assert(class, "this model has no frame type '" .. tostring(kind) .. "'")
	-- The buttons of an aura container are the game's to make.
	if kind == "AuraButton" and insecure() then
		error("CreateFrame: AuraButton cannot be created by addons", 2)
	end
	-- Several templates may be named at once, with commas between them.
	local templates = {}
	for one in (template or ""):gmatch("[^,%s]+") do
		templates[#templates + 1] = one
	end
	if kind == "AuraContainer" then
		assert(templates[1] == "CustomAuraContainerTemplate", "this model has aura containers of the template CustomAuraContainerTemplate only")
	end
	local frame = setmetatable({
		widget = kind, name = name, parent = parent, shown = true, anchors = {}, scale = 1,
		level = parent and parent.level + 1 or 0,
		children = {}, regions = {}, scripts = {}, events = {}, attributes = {}, aspects = {},
	}, { __index = class })
	if parent then
		parent.children[#parent.children + 1] = frame
	end
	if name then
		M.named[name] = frame
		_G[name] = frame
	end
	M.frames[#M.frames + 1] = frame

	for _, template in ipairs(templates) do
		assert(template == "CooldownFrameTemplate" or template == "UICheckButtonTemplate" or template == "UIPanelButtonTemplate"
			or template == "CustomAuraContainerTemplate"
			or template == "SecureUnitButtonTemplate" or template == "SecureGroupHeaderTemplate"
			or template == "SecureGroupPetHeaderTemplate"
			or template == "DisableUntrustedLayoutScriptsTemplate"
			or (template == "MinimalSliderWithSteppersTemplate" and MinimalSliderWithSteppersMixin ~= nil)
			or template == "SecureActionButtonTemplate" or M.templateScripts[template],
			"this model has no template '" .. tostring(template) .. "'")
		if template == "MinimalSliderWithSteppersTemplate" then
			assert(kind == "Frame", "the slider with steppers is a frame that holds a slider")
			for key, method in pairs(SteppedSlider) do
				frame[key] = method
			end
			frame.callbacks = {}
			frame.width, frame.height = 250, 40
			frame.Slider = CreateFrame("Slider", nil, frame)
			frame.Slider.obeyStep = true
			frame.Back = CreateFrame("Button", nil, frame)
			frame.Forward = CreateFrame("Button", nil, frame)
			frame.Back:SetScript("OnClick", function() frame.Slider:SetValue(frame.Slider:GetValue() - frame.Slider:GetValueStep(), true) end)
			frame.Forward:SetScript("OnClick", function() frame.Slider:SetValue(frame.Slider:GetValue() + frame.Slider:GetValueStep(), true) end)
			frame.Labels = {}
			for index, key in ipairs({ "LeftText", "RightText", "TopText", "MinText", "MaxText" }) do
				local text = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
				text:Hide()
				frame[key], frame.Labels[index] = text, text
			end
		end
		-- The game's template for a frame of an addon's that is to be pinned to something that
		-- runs no layout scripts: it runs none itself (Blizzard_SharedXMLBase/ForbiddenAspectTemplates.xml).
		if template == "DisableUntrustedLayoutScriptsTemplate" then
			assert(not M.noLayoutTemplate, "Couldn't find inherited node: DisableUntrustedLayoutScriptsTemplate")
			frame.layoutScriptsOff = true
		end
		for protected in pairs(PROTECTED_TEMPLATES) do
			if IsTemplate(template, protected) then
				frame.protected = true
			end
		end
		if IsTemplate(template, "SecureUnitButtonTemplate") then
			frame.scripts.OnClick = SecureUnitButton_OnClick
			frame.clicks = { "LeftButtonUp" }
		end
		if template == "SecureActionButtonTemplate" then
			frame.scripts.OnClick = SecureActionButton_OnClick
			frame.clicks = { "LeftButtonUp" }
		end
		if template == "UICheckButtonTemplate" then
			frame.Text = frame:CreateFontString()
		end
		if template == "SecureGroupHeaderTemplate" or template == "SecureGroupPetHeaderTemplate" then
			frame.isHeader = true
			frame.listsPets = template == "SecureGroupPetHeaderTemplate"
			frame.shown = false -- a header starts hidden until it is shown
			frame.scripts.OnShow = function(self) M.UpdateHeader(self) end
			frame.scripts.OnAttributeChanged = function(self, attribute)
				if attribute ~= "_ignore" and self:IsVisible() then
					M.UpdateHeader(self)
				end
			end
		end
		-- The addon's own template: its click registration and its OnLoad, which runs as addon code.
		local own = M.templateScripts[template]
		if own then
			if own.registerForClicks then
				frame.clicks = own.registerForClicks
			end
			if own.OnLoad then
				local chunk = assert(loadstring("return function(self) " .. own.OnLoad .. "\nend", "@" .. template .. ":OnLoad"))
				local saved = M.secure
				M.secure = 0
				local ok, problem = pcall(chunk(), frame)
				M.secure = saved
				if not ok then
					error(problem, 0)
				end
			end
		end
	end
	if kind == "AuraContainer" then
		M.NewAuraContainer(frame)
	end
	return frame
end

UIParent = CreateFrame("Frame", "UIParent")
UIParent.width, UIParent.height = 1600, 1200
UIParent.anchors = { { "CENTER", nil, "CENTER", 0, 0 } }

---------------------------------------------------------------------------
-- The game's own secure code: unit watch and the group header
---------------------------------------------------------------------------
local function Exists(unit)
	return unit ~= nil and M.units[unit] ~= nil
end

function RegisterUnitWatch(frame)
	if frame.protected and M.combat and insecure() then
		error("RegisterUnitWatch on a protected frame in combat", 2)
	end
	assert(not M.driven[frame], "a frame shown by a rule was also put under a unit watch")
	M.watched[frame] = true
	M.Secure(function()
		if Exists(frame:GetAttribute("unit")) then frame:Show() else frame:Hide() end
	end)
end

function UnregisterUnitWatch(frame)
	if frame.protected and M.combat and insecure() then
		error("UnregisterUnitWatch on a protected frame in combat", 2)
	end
	M.watched[frame] = nil
end

-- A frame shown and hidden by a rule, written as macro conditions. This model knows the rules
-- the addon uses.
local RULES = {
	["[group] hide; show"] = function() return M.partySize == 0 and M.raidSize == 0 end,
	["[group:raid] hide; show"] = function() return M.raidSize == 0 end,
}

local function FollowRule(frame)
	if RULES[M.driven[frame]]() then frame:Show() else frame:Hide() end
end

function RegisterStateDriver(frame, state, rule)
	if frame.protected and M.combat and insecure() then
		error("RegisterStateDriver on a protected frame in combat", 2)
	end
	assert(state == "visibility", "this model only drives visibility")
	assert(RULES[rule], "this model does not know the rule '" .. tostring(rule) .. "'")
	assert(not M.watched[frame], "a frame under a unit watch was also given a rule")
	M.driven[frame] = rule
	M.Secure(FollowRule, frame)
end

function UnregisterStateDriver(frame, state)
	if frame.protected and M.combat and insecure() then
		error("UnregisterStateDriver on a protected frame in combat", 2)
	end
	assert(state == "visibility", "this model only drives visibility")
	M.driven[frame] = nil
end

-- Shows and hides the watched frames with their units and the ruled ones by their rules, as the
-- game does a moment after a change.
function M.UpdateUnitWatch()
	M.Secure(function()
		for frame in pairs(M.watched) do
			if Exists(frame:GetAttribute("unit")) then frame:Show() else frame:Hide() end
		end
		for frame in pairs(M.driven) do
			FollowRule(frame)
		end
	end)
end

-- The units a header for pets shows: of the members a header for the group would list, the pets
-- of those who have one out (SecureGroupPetHeader_Update), each by its own unit.
local function PetHeaderUnits(header)
	local units = {}
	local function Add(pet)
		if M.units[pet] then
			units[#units + 1] = pet
		end
	end
	if M.raidSize > 0 and header:GetAttribute("showRaid") then
		for index = 1, M.raidSize do
			Add("raidpet" .. index)
		end
	elseif (M.raidSize > 0 or M.partySize > 0) and header:GetAttribute("showParty") then
		if header:GetAttribute("showPlayer") then
			Add("pet")
		end
		for index = 1, M.partySize do
			Add("partypet" .. index)
		end
	elseif header:GetAttribute("showSolo") then
		Add("pet")
	end
	if header:GetAttribute("sortDir") == "DESC" then
		local backwards = {}
		for index = #units, 1, -1 do
			backwards[#backwards + 1] = units[index]
		end
		units = backwards
	end
	return units
end

-- The units a header shows, in order.
local function HeaderUnits(header)
	if header.listsPets then
		return PetHeaderUnits(header)
	end
	local units = {}
	-- As the game's SecureGroupHeaders.lua decides it: in a raid, a header that shows raids
	-- lists the raid. One that does not, but shows parties, lists the player's own party, in a
	-- raid as much as out of one (M.partySize is the others in it either way).
	if M.raidSize > 0 and header:GetAttribute("showRaid") then
		for index = 1, M.raidSize do
			units[#units + 1] = "raid" .. index
		end
	elseif (M.raidSize > 0 or M.partySize > 0) and header:GetAttribute("showParty") then
		if header:GetAttribute("showPlayer") then
			units[#units + 1] = "player"
		end
		for index = 1, M.partySize do
			units[#units + 1] = "party" .. index
		end
	elseif header:GetAttribute("showSolo") then
		units[#units + 1] = "player"
	end
	-- Grouped by the part each member has taken, in the order the header was given; within a
	-- part, in the order they stood.
	if header:GetAttribute("groupBy") == "ASSIGNEDROLE" then
		local order, place = {}, {}
		local index = 0
		for role in header:GetAttribute("groupingOrder"):gmatch("[^,]+") do
			index = index + 1
			order[role] = index
		end
		for position, unit in ipairs(units) do
			place[unit] = { order[M.units[unit] and M.units[unit].role or "NONE"] or index + 1, position }
		end
		table.sort(units, function(a, b)
			if place[a][1] ~= place[b][1] then
				return place[a][1] < place[b][1]
			end
			return place[a][2] < place[b][2]
		end)
	end
	-- "DESC" is the finished list read backwards (configureChildren in SecureGroupHeaders.lua).
	if header:GetAttribute("sortDir") == "DESC" then
		local backwards = {}
		for index = #units, 1, -1 do
			backwards[#backwards + 1] = units[index]
		end
		units = backwards
	end
	return units
end

-- What SecureGroupHeader_Update does: a button for every member, made from the template the
-- addon named and run through its initialConfigFunction, each pointed at its unit.
function M.UpdateHeader(header)
	M.Secure(function()
		local units = HeaderUnits(header)
		local template = header:GetAttribute("template")
		for index, unit in ipairs(units) do
			local button = header:GetAttribute("child" .. index)
			if not button then
				button = CreateFrame("Button", (header.name or "Header") .. "UnitButton" .. index, header, template)
				header.attributes["child" .. index] = button
				local config = header:GetAttribute("initialConfigFunction")
				if config then
					assert(loadstring("return function(self) " .. config .. "\nend", "@initialConfigFunction"))()(button)
				end
			end
			button:SetAttribute("unit", unit)
			button:Show()
			-- Where the header puts it (SecureGroupHeaders.lua, a single column): the first
			-- button at the header's own point, each next one against the one before it.
			local point = header:GetAttribute("point") or "TOP"
			local opposite = ({ TOP = "BOTTOM", BOTTOM = "TOP", LEFT = "RIGHT", RIGHT = "LEFT" })[point] or "BOTTOM"
			if index == 1 then
				button.anchors = { { point, header, point, 0, 0 } }
			else
				button.anchors = { { point, header:GetAttribute("child" .. (index - 1)), opposite, header:GetAttribute("xOffset") or 0, header:GetAttribute("yOffset") or 0 } }
			end
		end
		local index = #units + 1
		while header:GetAttribute("child" .. index) do
			local button = header:GetAttribute("child" .. index)
			button:SetAttribute("unit", nil)
			button:Hide()
			index = index + 1
		end
	end)
end

-- Someone's pet came or went (`owner` is whose): the game's headers for pets list them again
-- (secure code, so also in combat), then everyone is told.
function M.PetChanged(owner)
	for _, frame in ipairs(M.frames) do
		if frame.isHeader and frame.listsPets and frame:IsVisible() then
			M.UpdateHeader(frame)
		end
	end
	M.Fire("UNIT_PET", owner or "party1")
end

-- The roster changed: the game's headers lay their buttons out again (secure code, so also in
-- combat), then everyone is told.
function M.RosterChanged()
	for _, frame in ipairs(M.frames) do
		if frame.isHeader and frame:IsVisible() then
			M.UpdateHeader(frame)
		end
	end
	M.Fire("GROUP_ROSTER_UPDATE")
end

---------------------------------------------------------------------------
-- Events and time
---------------------------------------------------------------------------
-- Sends an event to every frame registered for it. A unit event goes to frames registered for
-- that unit (the first payload value); `...` is handed on as it is, sealed values and all.
function M.Fire(event, ...)
	local unit = ...
	for _, frame in ipairs(M.frames) do
		local registration = frame.events[event]
		if registration and (registration == true or registration[unit]) and frame.scripts.OnEvent then
			frame.scripts.OnEvent(frame, event, ...)
		end
	end
	-- The game's aura containers hear of a unit's auras changing themselves.
	if event == "UNIT_AURA" then
		for _, container in ipairs(M.auraContainers or {}) do
			if container.unitToken == unit then
				container.dirty = true
			end
		end
	end
end

-- The game announces a fight before it locks protected frames and seals what a fight seals, and
-- announces its end after it has let go again: a handler of either event may still change them.
function M.SetCombat(combat)
	if M.combat == combat then
		return
	end
	if combat then
		M.Fire("PLAYER_REGEN_DISABLED")
		M.combat = true
	else
		M.combat = false
		M.Fire("PLAYER_REGEN_ENABLED")
	end
end

-- Lets `seconds` pass: frames on screen get their OnUpdate, and timers that have come due run.
function M.Advance(seconds)
	M.now = M.now + seconds
	-- A camera that takes its time closes on where it was sent before anybody looks at it.
	local camera = M.camera
	if camera.speed and camera.ahead ~= 0 then
		local step = math.min(math.abs(camera.ahead), camera.speed * seconds)
		local toward = camera.ahead > 0 and step or -step
		camera.distance, camera.ahead = camera.distance + toward, camera.ahead - toward
	end
	for _, frame in ipairs(M.frames) do
		if frame.scripts.OnUpdate and frame:IsVisible() then
			frame.scripts.OnUpdate(frame, seconds)
		end
	end
	M.FillAuraContainers()
	M.TickDurationBindings()
	local waiting = M.timers
	M.timers = {}
	for _, timer in ipairs(waiting) do
		if timer.due <= M.now then
			timer.fn()
		else
			M.timers[#M.timers + 1] = timer
		end
	end
end

---------------------------------------------------------------------------
-- Units
---------------------------------------------------------------------------
-- M.SetUnit(token, { name =, class =, level =, health =, healthMax =, power =, powerMax =,
--   powerType = 0, powerToken = "MANA", isPlayer =, playerControlled =, inGroup =, reaction = 5,
--   dead =, ghost =, connected = true, combat =, tapped =, classification = "normal", canAttack =,
--   leader =, inRange = true, rangeChecked = true, raidMark =, threat =, incomingHeals =,
--   cast = { name =, icon =, start =, length =, channel =, shielded =, id = },
--   auras = { { id =, spell =, icon =, helpful =, stacks =, length =, mine =, removable =, kind = } },
--   resurrecting = }), or M.SetUnit(token, nil) to remove it.
local UNIT_DEFAULTS = {
	name = "Someone", class = "WARRIOR", level = 60, health = 100, healthMax = 100, power = 100, powerMax = 100,
	powerType = 0, powerToken = "MANA", isPlayer = false, playerControlled = false, inGroup = false, reaction = 4,
	connected = true, classification = "normal", inRange = true, rangeChecked = true,
}

function M.SetUnit(token, fields)
	if fields == nil then
		M.units[token] = nil
		return
	end
	local unit = {}
	for key, value in pairs(UNIT_DEFAULTS) do
		unit[key] = value
	end
	for key, value in pairs(fields) do
		unit[key] = value
	end
	unit.auras = unit.auras or {}
	M.units[token] = unit
	return unit
end

local function Unit(token, what)
	if insecure() and IsSealed(token) then
		error(what .. " does not accept a sealed unit from addon code", 3)
	end
	return M.units[token]
end

-- The conditions Blizzard documents (SecretPredicatesDocumentation.lua).
-- Who a unit is: sealed for anything that is not a player's and not in the group. Players of
-- this client report that in the open world a creature's name and GUID can be read all the same,
-- and that it is inside dungeons that they cannot: M.openWorld = true stands for the first.
local function IdentitySealed(unit) return not M.openWorld and not (unit.playerControlled or unit.inGroup) end
local function HealthMaxSealed(unit) return not unit.playerControlled end
local function PowerSealed(unit) return not M.plainPower[unit.powerType] end
local function CastSealed(token) return token ~= "player" and token ~= "pet" end

-- Never sealed.
function UnitExists(token) return Unit(token, "UnitExists") ~= nil end
function UnitIsConnected(token) local unit = Unit(token, "UnitIsConnected") return unit ~= nil and unit.connected end
function UnitIsDead(token) local unit = Unit(token, "UnitIsDead") return unit ~= nil and (unit.dead or false) end
function UnitIsGhost(token) local unit = Unit(token, "UnitIsGhost") return unit ~= nil and (unit.ghost or false) end
function UnitIsDeadOrGhost(token) return UnitIsDead(token) or UnitIsGhost(token) end
function UnitIsPlayer(token) local unit = Unit(token, "UnitIsPlayer") return unit ~= nil and unit.isPlayer end
function UnitLevel(token) local unit = Unit(token, "UnitLevel") return unit and unit.level or 0 end
function UnitClassification(token) local unit = Unit(token, "UnitClassification") return unit and unit.classification or "normal" end
function UnitReaction(token, other) local unit = Unit(token, "UnitReaction") Plain("UnitReaction", other) return unit and unit.reaction end
function UnitIsTapDenied(token) local unit = Unit(token, "UnitIsTapDenied") return unit ~= nil and (unit.tapped or false) end
function UnitCanAttack(attacker, token) local unit = Unit(token, "UnitCanAttack") return unit ~= nil and (unit.canAttack or false) end
-- Whether the game draws the unit at all: not someone too far away to be seen (visible = false).
function UnitIsVisible(token) local unit = Unit(token, "UnitIsVisible") return unit ~= nil and unit.visible ~= false end
-- Whom the player can cast a helping spell on: a friend (canAssist says otherwise where a scenario needs it).
function UnitCanAssist(helper, token)
	local unit = Unit(token, "UnitCanAssist")
	if not unit then
		return false
	end
	if unit.canAssist ~= nil then
		return unit.canAssist
	end
	return (unit.reaction or 4) >= 5 and not unit.canAttack
end
function UnitAffectingCombat(token) local unit = Unit(token, "UnitAffectingCombat") return unit ~= nil and (unit.combat or false) end
function UnitPlayerControlled(token) local unit = Unit(token, "UnitPlayerControlled") return unit ~= nil and (unit.playerControlled or false) end
-- Marked for fighting other players: sealed like the rest of who a unit is; the side it fights
-- for and "everyone's enemy" are not.
function UnitIsPVP(token)
	local unit = Unit(token, "UnitIsPVP")
	if not unit then
		return false
	end
	return SealIf(not (unit.playerControlled or unit.inGroup), unit.pvp or false)
end
function UnitIsPVPFreeForAll(token) local unit = Unit(token, "UnitIsPVPFreeForAll") return unit ~= nil and (unit.freeForAll or false) end
function UnitFactionGroup(token) local unit = Unit(token, "UnitFactionGroup") return unit and unit.faction end
-- The part taken in a group: sealed for anyone outside it.
function UnitGroupRolesAssigned(token)
	local unit = Unit(token, "UnitGroupRolesAssigned")
	if not unit then
		return "NONE"
	end
	return SealIf(not (unit.playerControlled or unit.inGroup), unit.role or "NONE")
end
-- Whether two unit names stand for the same creature. This model tells creatures apart by name.
function UnitIsUnit(token, other)
	local unit, second = Unit(token, "UnitIsUnit"), Unit(other, "UnitIsUnit")
	return SealIf(M.sealComparisons, unit ~= nil and second ~= nil and unit.name == second.name)
end
-- A GUID as the game writes one: a creature's carries the number of its kind (unit.npc) in the
-- sixth place, a player's has three parts, a pet's starts with "Pet".
function UnitGUID(token)
	local unit = Unit(token, "UnitGUID")
	if not unit then
		return nil
	end
	local guid
	if unit.isPlayer then
		guid = "Player-4444-" .. unit.name
	else
		guid = ("%s-0-4444-0-12-%d-00001A2B3C"):format(unit.isPet and "Pet" or "Creature", unit.npc or 0)
	end
	return SealIf(IdentitySealed(unit), guid)
end
C_PetInfo = {
	GetPetHappiness = function()
		if M.petHappiness then
			return M.petHappiness, 100, 0
		end
	end,
}

-- What Blizzard's own unit frames answer the ping key with, mixed into a frame.
PingableType_UnitFrameMixin = {
	GetIsPingable = function() return true end,
	GetAllowRadialWheel = function() return true end,
	GetTargetInfo = function(self) return { guid = UnitGUID(self.unit or self:GetAttribute("unit")) } end,
}

-- The ping key pressed with the mouse over a frame: whom the ping is for, or nil when the frame
-- does not take pings and the ping falls through to the world behind it.
function M.PingOver(frame)
	if not frame:GetAttribute("ping-receiver") or not frame.GetIsPingable then
		return nil
	end
	return M.Secure(function()
		if frame:GetIsPingable() then
			return frame:GetTargetInfo().guid
		end
	end)
end
function UnitHasIncomingResurrection(token) local unit = Unit(token, "UnitHasIncomingResurrection") return unit ~= nil and (unit.resurrecting or false) end
function GetReadyCheckStatus(token) Unit(token, "GetReadyCheckStatus") return M.readyCheck[token] end
function UnitPowerType(token)
	local unit = Unit(token, "UnitPowerType")
	if not unit then
		return nil
	end
	return unit.powerType, unit.powerToken
end
function UnitIsEnemy(token, other) local unit = Unit(token, "UnitIsEnemy") return unit ~= nil and (unit.reaction or 4) <= 3 end
function UnitIsFriend(other, token) local unit = Unit(token, "UnitIsFriend") return unit ~= nil and (unit.reaction or 4) >= 5 end
function IsTargetLoose() return M.looseTarget or false end
C_PlayerInteractionManager = { IsReplacingUnit = function() return false end }
SOUNDKIT = { IG_CREATURE_AGGRO_SELECT = 873, IG_CHARACTER_NPC_SELECT = 867, IG_CREATURE_NEUTRAL_SELECT = 871, INTERFACE_SOUND_LOST_TARGET_UNIT = 684 }
C_Sound = {
	PlaySound = function(sound, subType, noDuplicates)
		Plain("C_Sound.PlaySound", sound, subType, noDuplicates)
		assert(type(sound) == "number", "PlaySound needs a sound kit id")
		M.sounds[#M.sounds + 1] = sound
	end,
}
function GetNumGroupMembers()
	if M.raidSize > 0 then
		return M.raidSize
	end
	return M.partySize > 0 and M.partySize + 1 or 0
end
function SetPortraitTexture(texture, token)
	Unit(token, "SetPortraitTexture")
	texture.portraitOf = token
end

-- Health: UnitHealth and what is worked out from it are always sealed (SecretReturns).
function UnitHealth(token) local unit = Unit(token, "UnitHealth") return Seal(unit and unit.health or 0) end
function UnitHealthMax(token)
	local unit = Unit(token, "UnitHealthMax")
	if not unit then
		return 0
	end
	return SealIf(HealthMaxSealed(unit), unit.healthMax)
end
function UnitHealthMissing(token) local unit = Unit(token, "UnitHealthMissing") return Seal(unit and unit.healthMax - unit.health or 0) end
function UnitHealthPercent(token, usePredicted, curve)
	local unit = Unit(token, "UnitHealthPercent")
	Plain("UnitHealthPercent", usePredicted)
	local share = unit and unit.healthMax > 0 and unit.health / unit.healthMax or 0
	return Through(curve, share, true)
end
function UnitGetIncomingHeals(token)
	local unit = Unit(token, "UnitGetIncomingHeals")
	if not unit or not unit.incomingHeals then
		return nil
	end
	return Seal(unit.incomingHeals)
end

-- What is soaking up damage for the unit: always sealed (SecretReturns).
function UnitGetTotalAbsorbs(token)
	local unit = Unit(token, "UnitGetTotalAbsorbs")
	if M.noAbsorbAnswer then
		return nil
	end
	return Seal(unit and unit.absorb or 0)
end

-- The game's calculator for healing on its way and shields: an object that is filled with a
-- unit's numbers and hands back, sealed, how much of a shield fits under the rule it was given
-- (Enum.UnitDamageAbsorbClampMode), and whether there was more than that.
Enum.UnitDamageAbsorbClampMode = { MissingHealth = 0, MissingHealthWithoutIncomingHeals = 1, MaximumHealth = 2 }
M.calculators = 0
function CreateUnitHealPredictionCalculator()
	M.calculators = M.calculators + 1
	local calculator = { mode = 0, health = 0, healthMax = 0, heals = 0, absorb = 0 }
	function calculator:SetDamageAbsorbClampMode(mode)
		Plain("SetDamageAbsorbClampMode", mode)
		assert(mode == 0 or mode == 1 or mode == 2, "SetDamageAbsorbClampMode: not a clamp mode: " .. tostring(mode))
		self.mode = mode
	end
	function calculator:GetDamageAbsorbs()
		local room = self.healthMax
		if self.mode == 0 then
			room = math.max(0, self.healthMax - self.health - self.heals)
		elseif self.mode == 1 then
			room = math.max(0, self.healthMax - self.health)
		end
		-- "If true, the value is in excess of the clamp boundary" is all the game's documentation
		-- says. Whether no shield in no room counts as that is not known, so a scenario can have
		-- it either way.
		local more = self.absorb > room
		if M.clampedAtNought then
			more = self.absorb >= room
		end
		return Seal(math.min(self.absorb, room)), Seal(more)
	end
	return calculator
end
function UnitGetDetailedHealPrediction(token, healer, calculator)
	local unit = Unit(token, "UnitGetDetailedHealPrediction")
	Plain("UnitGetDetailedHealPrediction's healer", healer)
	assert(type(calculator) == "table" and calculator.GetDamageAbsorbs, "UnitGetDetailedHealPrediction needs a calculator")
	calculator.health = unit and unit.health or 0
	calculator.healthMax = unit and unit.healthMax or 0
	calculator.heals = unit and unit.incomingHeals or 0
	calculator.absorb = unit and unit.absorb or 0
end

-- Power. A unit has the power it runs on, and a druid in a form has mana besides (mana, manaMax);
-- `powerless` is something that runs on a power in name only. Asked for a power it does not
-- have, the game answers a plain nought: how much there is is sealed "unless the subject unit
-- does not have a power of this type".
local function PowerOf(unit, powerType)
	if unit.powerless then
		return 0, 0, false
	elseif powerType == nil or powerType == unit.powerType then
		return unit.power, unit.powerMax, true
	elseif powerType == 0 and unit.manaMax then
		return unit.mana or 0, unit.manaMax, true
	end
	return 0, 0, false
end
function UnitPower(token, powerType)
	local unit = Unit(token, "UnitPower")
	Plain("UnitPower", powerType)
	if not unit then
		return 0
	end
	local now, _, has = PowerOf(unit, powerType)
	return SealIf(has and not M.plainPower[powerType or unit.powerType], now)
end
function UnitPowerMax(token, powerType)
	local unit = Unit(token, "UnitPowerMax")
	Plain("UnitPowerMax", powerType)
	if not unit then
		return 0
	end
	local _, most, has = PowerOf(unit, powerType)
	return SealIf((has and not M.plainPower[powerType or unit.powerType]) or not unit.playerControlled, most)
end
function UnitPowerPercent(token, powerType, unmodified, curve)
	local unit = Unit(token, "UnitPowerPercent")
	Plain("UnitPowerPercent", powerType, unmodified)
	local share = unit and unit.powerMax > 0 and unit.power / unit.powerMax or 0
	return Through(curve, share, unit ~= nil and PowerSealed(unit))
end
function GetComboPoints(attacker, target)
	Plain("GetComboPoints", attacker, target)
	return SealIf(not M.plainPower.combo, M.comboPoints)
end

-- Identity: sealed unless the unit is a player's or in the group.
-- On this client the second answer is a character's surname (unit.surname); a creature has none.
function UnitName(token)
	local unit = Unit(token, "UnitName")
	if not unit then
		return nil
	end
	local sealed = IdentitySealed(unit)
	return SealIf(sealed, unit.name), SealIf(sealed and unit.surname ~= nil, unit.surname)
end
-- Characters are named by first name and surname, unique across a region, and a player may hide
-- their own surname (M.hideOwnSurname).
function RegionalUniqueNamesEnabled() return not M.realmNames end
-- How hard a fight a unit would be for the player, as the game itself tells it (its own target
-- frame colors the level by this). The answer carries no sealing flags in the documentation; a
-- sealed unit is not taken from addon code. A unit can say its own (`difficulty`, one of the
-- enum's names); otherwise it is told from the two levels the way the old world does: within two
-- levels an even fight, five or more above the player deadly, below that easy down to a level
-- that sinks with the player's own, and under that not worth it.
Enum.RelativeContentDifficulty = { Trivial = 0, Easy = 1, Fair = 2, Difficult = 3, Impossible = 4 }
local function LastTrivialLevel(level)
	if level <= 5 then
		return 0
	elseif level <= 39 then
		return level - 5 - math.floor(level / 10)
	elseif level <= 59 then
		return level - 1 - math.floor(level / 5)
	end
	return level - 9
end
-- The game's sheets of pictures. What it says of one, asked for by name (any case): the file it
-- is on, where on that file, and its size; nothing at all for a name it does not have. These
-- are the dragons of the game's own target frame as this client has them (the sheet of file
-- 8244541, 256 units square). A scenario changes M.atlases to play a client that lacks one, or
-- that has another drawing of it at another size.
M.atlases = {
	["ui-hud-unitframe-target-portraiton-boss-rare-silver-winged"] = { 110, 89, 113, 223, 103, 192 },
	["ui-hud-unitframe-target-portraiton-boss-gold"] = { 100, 100, 1, 101, 1, 101 },
	["ui-hud-unitframe-target-portraiton-boss-gold-winged"] = { 110, 90, 1, 111, 103, 193 },
}
-- The file is given by its number (file), by its path (filename), or both: the structure allows
-- each to be missing, and a scenario sets M.atlasFile to nil and M.atlasFilename to a path.
M.atlasFile, M.atlasSheet = 8244541, 256
C_Texture = {
	-- MayReturnNothing = true, SecretArguments = "AllowedWhenUntainted".
	GetAtlasInfo = function(name)
		Plain("GetAtlasInfo", name)
		assert(type(name) == "string", "GetAtlasInfo needs a name")
		M.atlasesAsked = (M.atlasesAsked or 0) + 1
		local piece = M.atlases[name:lower()]
		if not piece then
			return
		end
		return {
			elementName = name, width = piece[1], height = piece[2],
			leftTexCoord = piece[3] / M.atlasSheet, rightTexCoord = piece[4] / M.atlasSheet,
			topTexCoord = piece[5] / M.atlasSheet, bottomTexCoord = piece[6] / M.atlasSheet,
			tilesHorizontally = false, tilesVertically = false,
			file = M.atlasFile, filename = M.atlasFilename,
		}
	end,
}

C_PlayerInfo = {
	ShouldDisplaySurname = function() return not M.hideOwnSurname end,
	GetContentDifficultyCreatureForPlayer = function(token)
		local unit = Unit(token, "GetContentDifficultyCreatureForPlayer")
		assert(unit, "this model does not know what the game answers about a unit that is not there")
		M.difficultyAsked = (M.difficultyAsked or 0) + 1
		local kinds = Enum.RelativeContentDifficulty
		if unit.difficulty then
			return assert(kinds[unit.difficulty], "no such difficulty: " .. tostring(unit.difficulty))
		end
		local own = M.units.player.level
		local apart = unit.level - own
		if unit.level <= 0 or apart >= 5 then
			return kinds.Impossible
		elseif apart >= 3 then
			return kinds.Difficult
		elseif apart >= -2 then
			return kinds.Fair
		elseif unit.level > LastTrivialLevel(own) then
			return kinds.Easy
		end
		return kinds.Trivial
	end,
}
Constants = Constants or {}
Constants.CharacterNameSeparatorConsts = { CHARACTERNAME_SURNAME_SEPARATOR = " ", CHARACTERNAME_REALMNAME_SEPARATOR = "-" }
function UnitClass(token)
	local unit = Unit(token, "UnitClass")
	if not unit then
		return nil
	end
	local sealed = IdentitySealed(unit)
	return SealIf(sealed, unit.class), SealIf(sealed, unit.class), SealIf(sealed, 1)
end
function UnitIsGroupLeader(token)
	local unit = Unit(token, "UnitIsGroupLeader")
	if not unit then
		return false
	end
	return SealIf(IdentitySealed(unit), unit.leader or false)
end

-- Range and raid marks: always sealed (SecretReturns). No mark is a plain nil. (That is this
-- model's reading of "Nilable = true": the game has not been heard on it. M.plainRaidMarks is a
-- client that does not seal the mark, M.raidMarkFails one where the asking raises an error.)
function UnitInRange(token)
	local unit = Unit(token, "UnitInRange")
	if M.noRangeWord and not (unit and unit.inGroup) then
		return nil
	end
	if not unit then
		return Seal(false), Seal(false)
	end
	return Seal(unit.inRange), Seal(unit.rangeChecked)
end
function GetRaidTargetIndex(token)
	assert(not M.raidMarkFails, "the raid mark cannot be had")
	local unit = Unit(token, "GetRaidTargetIndex")
	if not unit or not unit.raidMark then
		return nil
	end
	if M.plainRaidMarks then
		return unit.raidMark
	end
	return Seal(unit.raidMark)
end

-- Threat: a one-unit query is "generally not secret"; M.sealThreat makes it so.
function UnitThreatSituation(token, mob)
	local unit = Unit(token, "UnitThreatSituation")
	Plain("UnitThreatSituation", mob)
	if not unit or unit.threat == nil then
		return nil
	end
	return SealIf(M.sealThreat, unit.threat)
end

-- Casting: sealed unless the unit is the player or the pet. The cast bar id never is.
function UnitCastingDuration(token)
	local unit = Unit(token, "UnitCastingDuration")
	local cast = unit and unit.cast
	if not cast or cast.channel then
		return nil
	end
	return Duration(cast.start, cast.length, CastSealed(token))
end
function UnitChannelDuration(token)
	local unit = Unit(token, "UnitChannelDuration")
	local cast = unit and unit.cast
	if not cast or not cast.channel then
		return nil
	end
	return Duration(cast.start, cast.length, CastSealed(token))
end
function UnitCastingInfo(token)
	local unit = Unit(token, "UnitCastingInfo")
	local cast = unit and unit.cast
	if not cast or cast.channel then
		return nil
	end
	local s = CastSealed(token)
	return SealIf(s, cast.name), SealIf(s, cast.name), SealIf(s, cast.icon), SealIf(s, cast.start * 1000),
		SealIf(s, (cast.start + cast.length) * 1000), false, SealIf(s, "Cast-" .. cast.id), SealIf(s, cast.shielded or false),
		SealIf(s, 133), cast.id, 0
end
function UnitChannelInfo(token)
	local unit = Unit(token, "UnitChannelInfo")
	local cast = unit and unit.cast
	if not cast or not cast.channel then
		return nil
	end
	local s = CastSealed(token)
	return SealIf(s, cast.name), SealIf(s, cast.name), SealIf(s, cast.icon), SealIf(s, cast.start * 1000),
		SealIf(s, (cast.start + cast.length) * 1000), false, SealIf(s, cast.shielded or false), SealIf(s, 133), false, 0, cast.id
end

-- Totems: sealed while combat restrictions are in force.
function GetTotemInfo(slot)
	Plain("GetTotemInfo", slot)
	if M.totemSlotsUnanswered then
		return
	end
	local totem = M.totems[slot]
	local s = M.combat
	if not totem then
		if not s and M.emptySlotsSayOnlyNo then
			return false
		end
		-- In a fight the game answers "there is a totem" for the slot of every element the shaman
		-- has learnt, standing or not (M.emptySlotsSayYes); an empty one has no time on it.
		return SealIf(s, s and M.emptySlotsSayYes or false), SealIf(s, ""), SealIf(s, 0), SealIf(s, 0), SealIf(s, 0)
	end
	return SealIf(s, true), SealIf(s, totem.name or "Totem"), SealIf(s, totem.start), SealIf(s, totem.length), SealIf(s, totem.icon)
end
-- The documentation promises a duration object for every slot (not nilable). The game hands
-- back nothing for an empty one: a shaman's report from the game, where 0.3.9 gave that nothing
-- to a sweep at every reload. M.emptySlotsHaveSpans is the documentation's way, kept as a
-- switch because nobody has seen what the game does about an empty slot in a fight.
function GetTotemDuration(slot)
	Plain("GetTotemDuration", slot)
	local totem = M.totems[slot]
	if not totem then
		if M.emptySlotsHaveSpans then
			return Duration(0, 0, M.combat)
		end
		return nil
	end
	return Duration(totem.start, totem.length, M.combat)
end

---------------------------------------------------------------------------
-- Auras: what they are is sealed while combat restrictions are in force; their ids never are.
---------------------------------------------------------------------------
local function AuraOf(token, id)
	local unit = M.units[token]
	for _, aura in ipairs(unit and unit.auras or {}) do
		if aura.id == id then
			return aura
		end
	end
end

local KNOWN_FILTERS = { HELPFUL = true, HARMFUL = true, PLAYER = true, RAID = true }

C_UnitAuras = {
	GetUnitAuraInstanceIDs = function(token, filter, limit, sortRule, sortDirection)
		local unit = Unit(token, "GetUnitAuraInstanceIDs")
		Plain("GetUnitAuraInstanceIDs", filter, limit, sortRule, sortDirection)
		assert(type(filter) == "string", "GetUnitAuraInstanceIDs needs a filter")
		local wanted = {}
		for word in filter:gmatch("[^|]+") do
			assert(KNOWN_FILTERS[word], "this model has no aura filter '" .. word .. "'")
			wanted[word] = true
		end
		local ids = {}
		for _, aura in ipairs(unit and unit.auras or {}) do
			local fits = (not wanted.HELPFUL or aura.helpful) and (not wanted.HARMFUL or not aura.helpful)
				and (not wanted.PLAYER or aura.mine)
				-- RAID: a buff the player can cast, or a debuff the player can remove.
				and (not wanted.RAID or (aura.helpful and aura.mine) or (not aura.helpful and aura.removable))
			if fits and (not limit or #ids < limit) then
				ids[#ids + 1] = aura.id
			end
		end
		return ids
	end,
	GetAuraDataByAuraInstanceID = function(token, id)
		Unit(token, "GetAuraDataByAuraInstanceID")
		Plain("GetAuraDataByAuraInstanceID", id)
		local aura = AuraOf(token, id)
		if not aura then
			return nil
		end
		local s = M.combat
		return {
			auraInstanceID = id, icon = SealIf(s, aura.icon), applications = SealIf(s, aura.stacks or 0),
			isHelpful = SealIf(s, aura.helpful or false), name = SealIf(s, aura.name or "Aura"),
		}
	end,
	GetAuraDuration = function(token, id)
		Unit(token, "GetAuraDuration")
		Plain("GetAuraDuration", id)
		local aura = AuraOf(token, id)
		if not aura then
			return nil
		end
		return Duration(M.now, aura.length or 0, M.combat)
	end,
	GetAuraApplicationDisplayCount = function(token, id, minimum, maximum)
		Unit(token, "GetAuraApplicationDisplayCount")
		Plain("GetAuraApplicationDisplayCount", id, minimum, maximum)
		local aura = AuraOf(token, id)
		if not aura then
			return nil
		end
		local stacks = aura.stacks or 0
		return SealIf(M.combat, stacks >= (minimum or 2) and tostring(stacks) or "")
	end,
	GetAuraDispelTypeColor = function(token, id, curve)
		Unit(token, "GetAuraDispelTypeColor")
		Plain("GetAuraDispelTypeColor", id)
		local aura = AuraOf(token, id)
		if not aura then
			return nil
		end
		assert(curve and curve.isColor, "GetAuraDispelTypeColor needs a colour curve")
		return Through(curve, aura.kind or 0, M.combat)
	end,
}

---------------------------------------------------------------------------
-- The game's aura container (Blizzard_AuraContainer)
---------------------------------------------------------------------------
-- While auras are sealed, an addon may not ask the game about a unit's auras at all: every
-- C_UnitAuras question above raises an error (the precondition RequiresUnitAuraAccess, failure
-- mode "Error"; in the game: "Auras cannot be accessed when secret while tainted by <addon>").
-- What an addon has instead is this: a frame it creates and sets up, which the game's own code
-- fills with one button for each aura. The addon makes the parts of a button (an icon, a sweep,
-- a count, a rim) as the button is created and hands them to it; the game puts the aura on
-- them. Once made, a button may not be touched by addon code while auras are sealed.
--
-- This model does what the game's code does with such a container, as the game's code.
do
	local guarded = { "GetUnitAuraInstanceIDs", "GetAuraDataByAuraInstanceID", "GetAuraDuration", "GetAuraApplicationDisplayCount", "GetAuraDispelTypeColor" }
	for _, name in ipairs(guarded) do
		local answer = C_UnitAuras[name]
		C_UnitAuras[name] = function(...)
			if M.combat and insecure() then
				M.auraRefusals = (M.auraRefusals or 0) + 1
				error(name .. "(): Auras cannot be accessed when secret while tainted by 'PugUnitFrames'", 2)
			end
			return answer(...)
		end
	end
end

AuraContainerSortMethod = { Default = 0, BigDefensive = 1, UnitFrameDebuff = 2, ImportantOnly = 3, Expiration = 4, ExpirationOnly = 5, Name = 6, NameOnly = 7, AuraInstanceIDOnly = 8 }
AuraContainerSortDirection = { Normal = 0, Reverse = 1 }
AnchorUtil = { FlowLayoutAxis = { Horizontal = 0, Vertical = 1 }, FlowDirection = { Left = -1, Right = 1, Up = 1, Down = -1 } }
Enum.CustomAuraButtonDispelTypeTextureStyle = { Border = 0, BorderWithIcon = 1, Icon = 2, PreserveAsset = 3, CustomAsset = 4 }

local AuraContainer, AuraButton = {}, {}
Inherit(AuraContainer, Frame)
M.auraContainers = {}

local BATCH = 10 -- buttons the game makes at a time, so that their making says nothing about the auras
local FILTER_WORDS = { HELPFUL = true, HARMFUL = true, PLAYER = true, RAID = true, CANCELABLE = true }

local function ValidFilter(filter)
	assert(type(filter) == "string", "an aura filter must be a string")
	for word in filter:gmatch("[^|%s]+") do
		local bare = word:gsub("^!", "")
		assert(FILTER_WORDS[bare] and not M.unknownFilters[bare], "Unknown aura filter component: '" .. bare .. "'")
	end
	return true
end

local function InEnum(enum, value)
	for _, known in pairs(enum) do
		if known == value then
			return true
		end
	end
	return false
end

local function IsDescendant(region, owner)
	local parent = region.owner or region.parent
	while parent do
		if parent == owner then
			return true
		end
		parent = parent.owner or parent.parent
	end
	return false
end

-- A part handed to a button has to be the button's own: one of its regions, or of a frame on it.
local function Own(button, object, widget, what)
	assert(type(object) == "table", what .. ": bad object in function call")
	if widget == "AnimationGroup" then
		assert(rawget(object, "animations"), what .. ": expected object type 'AnimationGroup'")
	else
		assert(object.widget == widget, what .. ": expected object type '" .. widget .. "', got '" .. tostring(object.widget) .. "'")
	end
	assert(IsDescendant(object, button), what .. ": must be the owner or a direct or indirect descendant of owner")
	return object
end

-- Addon code may not touch a finished button while auras are sealed.
local function Restricted(button, what)
	if rawget(button, "restricted") and M.combat and insecure() then
		M.blocked[#M.blocked + 1] = "AuraButton:" .. what
		error("AuraButton:" .. what .. "(): access denied while auras are secret", 3)
	end
end
-- A button is one of the game's buttons with every call guarded. What only looks (is it shown,
-- how large is it) is left open here for the scenarios to read; the addon itself never asks.
local LOOKS = { IsShown = true, IsVisible = true, GetParent = true, GetWidth = true, GetHeight = true, GetFrameLevel = true, GetScript = true }
for name, method in pairs(Button) do
	if type(method) == "function" then
		if LOOKS[name] then
			AuraButton[name] = method
		else
			AuraButton[name] = function(self, ...)
				Restricted(self, name)
				return method(self, ...)
			end
		end
	end
end

-- The game brings a button's display up to date the moment a part is handed over: with no aura
-- on it, a question mark for the icon and an empty count. So a count has to have its font by then.
function AuraButton:SetIcon(texture)
	Restricted(self, "SetIcon")
	-- M.brokenAuraParts: a client that will not take a part the addon hands a button.
	assert(not M.brokenAuraParts, "SetIcon(): bad object in function call")
	self.parts.icon = Own(self, texture, "Texture", "SetIcon")
	texture.texture = "Interface\\Icons\\INV_Misc_QuestionMark"
end
function AuraButton:SetDurationCooldown(cooldown) Restricted(self, "SetDurationCooldown") self.parts.cooldown = Own(self, cooldown, "Cooldown", "SetDurationCooldown") end
function AuraButton:SetApplicationCount(text, options)
	Restricted(self, "SetApplicationCount")
	assert(options == nil or type(options) == "table", "SetApplicationCount: options must be a table or nil")
	self.parts.count = Own(self, text, "FontString", "SetApplicationCount")
	text:SetText("")
end
local DISPEL_OPTIONS = { showAlways = "boolean", showWhenHarmful = "boolean", showWhenHelpful = "boolean", showWithoutDispelType = "boolean",
	style = "number", customDispelColorCurve = "table", customDispelColorMap = "table", customDispelAssetMap = "table", stealableFilter = "number" }
function AuraButton:AddDispelTypeTexture(texture, options)
	Restricted(self, "AddDispelTypeTexture")
	Own(self, texture, "Texture", "AddDispelTypeTexture")
	options = options or {}
	for key, value in pairs(options) do
		assert(DISPEL_OPTIONS[key], "AddDispelTypeTexture: unknown option '" .. tostring(key) .. "'")
		assert(type(value) == DISPEL_OPTIONS[key], "AddDispelTypeTexture: option '" .. key .. "' must be a " .. DISPEL_OPTIONS[key])
	end
	if options.style ~= nil then
		assert(InEnum(Enum.CustomAuraButtonDispelTypeTextureStyle, options.style), "AddDispelTypeTexture: bad style")
	end
	assert(options.customDispelColorCurve == nil or options.customDispelColorCurve.isColor, "customDispelColorCurve must be a colour curve")
	for _, known in ipairs(self.parts.dispel) do
		assert(known.texture ~= texture, "Display element has already been added.")
	end
	self.parts.dispel[#self.parts.dispel + 1] = {
		texture = texture, showAlways = options.showAlways or false,
		harmful = options.showWhenHarmful ~= false, helpful = options.showWhenHelpful or false,
		untyped = options.showWithoutDispelType or false, curve = options.customDispelColorCurve,
		-- With no style given the game puts its own bordered picture on the texture.
		style = options.style or Enum.CustomAuraButtonDispelTypeTextureStyle.BorderWithIcon,
	}
end
function AuraButton:AddAuraShownAnimation(group)
	Restricted(self, "AddAuraShownAnimation")
	self.parts.shownAnimations[#self.parts.shownAnimations + 1] = Own(self, group, "AnimationGroup", "AddAuraShownAnimation")
end
local TOOLTIP_ANCHORS = { ANCHOR_LEFT = true, ANCHOR_RIGHT = true, ANCHOR_BOTTOMLEFT = true, ANCHOR_BOTTOM = true, ANCHOR_BOTTOMRIGHT = true,
	ANCHOR_TOPLEFT = true, ANCHOR_TOP = true, ANCHOR_TOPRIGHT = true, ANCHOR_CURSOR = true, ANCHOR_NONE = true, ANCHOR_PRESERVE = true }
function AuraButton:SetTooltipAnchorPoint(point, x, y)
	Restricted(self, "SetTooltipAnchorPoint")
	assert(TOOLTIP_ANCHORS[point], "point must be a valid tooltip anchor point name")
	assert((x == nil or type(x) == "number") and (y == nil or type(y) == "number"), "offsets must be numbers or nil")
	self.tooltipAnchor = point
end
function AuraButton:SetHideTooltipInCombat(hide) Restricted(self, "SetHideTooltipInCombat") self.tooltipHideInCombat = hide == true end

-- The game's own formatter for an aura's time left (Blizzard_AuraContainerShared.lua): as the
-- addon's, with the gap before the letter left in ("5 m").
local DEFAULT_TIME_WORDS
local function DefaultTimeWords()
	if not DEFAULT_TIME_WORDS then
		local units = C_CurveUtil.CreateCurve()
		units:SetType(Enum.LuaCurveType.Step)
		units:AddPoint(0, 0)
		units:AddPoint(91, 1)
		units:AddPoint(5401, 2)
		units:AddPoint(129601, 3)
		local words = C_StringUtil.CreateSecondsFormatter()
		rawset(words, "abbreviation", Enum.SecondsFormatterAbbreviation.OneLetter)
		rawset(words, "truncates", true)
		rawset(words, "roundsUp", true)
		rawset(words, "maxIntervalCurve", units)
		DEFAULT_TIME_WORDS = words
	end
	return DEFAULT_TIME_WORDS
end

-- A text the game keeps an aura's time left written on (CustomAuraButtonSharedMixin:SetDurationText).
-- Without options the game's own formatter writes it. The options are checked against
-- AuraContainerUtilDocumentation.lua (CustomAuraButtonDurationTextOptions).
local TIME_OPTIONS = { binding = "table", textFormatter = "table", textFormat = "table", textColor = "table" }
function AuraButton:SetDurationText(text, options)
	Restricted(self, "SetDurationText")
	M.timeTextAsks = (M.timeTextAsks or 0) + 1
	assert(not M.timeTextRefused, "SetDurationText(): bad object in function call")
	Own(self, text, "FontString", "SetDurationText")
	assert(options == nil or type(options) == "table", "SetDurationText: options must be a table or nil")
	for key, value in pairs(options or {}) do
		assert(TIME_OPTIONS[key], "SetDurationText: unknown option '" .. tostring(key) .. "'")
		assert(type(value) == TIME_OPTIONS[key], "SetDurationText: option '" .. key .. "' must be a " .. TIME_OPTIONS[key])
	end
	local words = options and options.textFormatter
	if words ~= nil then
		assert(not M.timeTextRefusesWords, "SetDurationText: textFormatter is not a NumericFormatter")
		assert(getmetatable(words) == SECONDS, "SetDurationText: textFormatter must be a numeric formatter")
	end
	self.parts.time = { text = text, words = words or DefaultTimeWords(), own = words ~= nil }
	self.parts.timeSet = (self.parts.timeSet or 0) + 1
	text.text = ""
end
function AuraButton:ClearDurationText() Restricted(self, "ClearDurationText") self.parts.time = nil end

-- Which clicks take the button's aura off (AuraButtonSharedMixin:SetCancelAuraButtons): click
-- names with commas or spaces between them, or nothing for none. The button is registered for
-- those clicks and no others.
local CLICK_NAMES = {}
for _, mouse in ipairs({ "LeftButton", "RightButton", "MiddleButton", "Button4", "Button5", "Any" }) do
	CLICK_NAMES[mouse .. "Up"], CLICK_NAMES[mouse .. "Down"] = true, true
end
function AuraButton:SetCancelAuraButtons(buttons)
	Restricted(self, "SetCancelAuraButtons")
	if buttons == nil then
		self.cancelClicks, self.clicks = nil, {}
		return
	end
	assert(type(buttons) == "string", "cancelAuraButtons must be a string or nil.")
	local clicks = {}
	for click in buttons:gmatch("[^,%s]+") do
		assert(CLICK_NAMES[click], "RegisterForClicks: unknown click '" .. click .. "'")
		clicks[#clicks + 1] = click
	end
	assert(#clicks > 0, "cancelAuraButtons must contain at least one click token when set.")
	self.cancelClicks, self.clicks = clicks, clicks
end

-- The game's own handler for a click on an aura button (AuraButtonPrivateMixin:OnClick_Intrinsic):
-- a click it was told to take takes the aura off. The game only ever takes off what the player
-- may cancel: a helpful aura on the player.
local function AuraButtonClick(self, mouseButton, down)
	local taken = false
	for _, click in ipairs(self.cancelClicks or {}) do
		if click == mouseButton .. (down and "Down" or "Up") then
			taken = true
		end
	end
	local aura = self.aura
	if not taken or not aura then
		return
	end
	M.cancelled[#M.cancelled + 1] = { unit = self.unit, id = aura.id, spell = aura.spell }
	local unit = M.units[self.unit]
	if self.unit == "player" and aura.helpful and unit then
		for index, held in ipairs(unit.auras or {}) do
			if held == aura then
				table.remove(unit.auras, index)
				break
			end
		end
		M.Fire("UNIT_AURA", "player")
	end
end

-- The time left of the aura on a button, on the text the addon gave the button for it: nothing
-- for an aura that does not run out, and for no aura.
local function WriteAuraTime(button)
	local time, aura = button.parts.time, button.aura
	if not time then
		return
	end
	if aura and aura.ends then
		time.text.text = SealIf(M.combat, WriteSeconds(time.words, math.max(0, aura.ends - M.now)))
	else
		time.text.text = ""
	end
end

-- The game's own code puts an aura on a button, or takes it off.
local function Apply(button, token, aura)
	local parts, sealed = button.parts, M.combat
	button.aura, button.unit = aura, aura and token or nil
	if parts.icon then
		parts.icon.texture = aura and SealIf(sealed, aura.icon) or nil
	end
	if parts.count then
		local stacks = aura and aura.stacks or 0
		parts.count.text = aura and SealIf(sealed, stacks > 1 and tostring(stacks) or "") or ""
	end
	if parts.cooldown then
		parts.cooldown.duration = Duration(M.now, aura and aura.length or 0, sealed)
	end
	if aura and aura.length and aura.length > 0 and aura.ends == nil then
		aura.ends = M.now + aura.length -- when this aura runs out: it began when the game first drew it
	end
	WriteAuraTime(button)
	for _, dispel in ipairs(parts.dispel) do
		local show = aura ~= nil and (dispel.showAlways
			or (((aura.helpful and dispel.helpful) or (not aura.helpful and dispel.harmful)) and ((aura.kind or 0) ~= 0 or dispel.untyped)))
		dispel.texture.shown = show and true or false
		if show and dispel.curve then
			local color = Through(dispel.curve, aura.kind or 0, sealed)
			dispel.texture.vertex = { color:GetRGBA() }
		end
	end
	local was = button.shown
	button.shown = aura ~= nil
	for _, group in ipairs(parts.shownAnimations) do
		if button.shown and not was then
			group:Play()
		elseif not button.shown then
			group:Stop()
		end
	end
end

local function NewButton(container, initializeFrame)
	local button = M.Secure(CreateFrame, "AuraButton", nil, container)
	button.parts = { dispel = {}, shownAnimations = {} }
	button.shown = false
	button.mouse = true
	-- It takes no click until it is told which (RegisterForClicks with nothing).
	button.clicks = {}
	button.scripts.OnClick = AuraButtonClick
	-- A client whose buttons lack a method: asked for, it is not there.
	for method in pairs(M.auraButtonLacks) do
		rawset(button, method, false)
	end
	if initializeFrame then
		-- The addon's own function, run as addon code, before the button is closed to it.
		local saved = M.secure
		M.secure = 0
		local ok, problem = pcall(initializeFrame, button)
		M.secure = saved
		if not ok then
			error(problem, 0)
		end
	end
	rawset(button, "restricted", true)
	return button
end

-- Telling auras apart by their spell is not allowed everywhere (AuraContainerUtil.
-- CanApplyIdentityCandidateFilters): it is for a helpful aura on the player, on something the
-- player controls or on a member of the group, and otherwise for a helpful aura on someone the
-- player can help and a harmful one on someone the player cannot.
local function BySpellAllowed(unit, aura)
	if aura.helpful and (unit.playerControlled or unit.inGroup) then
		return true
	end
	local canHelp = (unit.reaction or 4) >= 5 and not unit.canAttack
	if aura.helpful then
		return canHelp
	end
	return not canHelp
end

-- The game's names for the kinds of a debuff, by the numbers this model keeps them under.
local DISPEL_NAMES = { [1] = "Magic", [2] = "Curse", [3] = "Disease", [4] = "Poison" }

local function Matches(aura, filter, candidates, unit)
	for word in filter:gmatch("[^|%s]+") do
		local negated = word:sub(1, 1) == "!"
		local bare = negated and word:sub(2) or word
		local fits = true
		if bare == "HELPFUL" then
			fits = aura.helpful and true or false
		elseif bare == "HARMFUL" then
			fits = not aura.helpful
		elseif bare == "PLAYER" then
			fits = aura.mine and true or false
		elseif bare == "RAID" then
			-- A buff the player can cast, or a debuff the player can remove.
			fits = (aura.helpful and aura.mine) or (not aura.helpful and aura.removable) or false
		end
		if fits == negated then
			return false
		end
	end
	if candidates then
		if BySpellAllowed(unit, aura) then
			if candidates.excludeSpellIDs and candidates.excludeSpellIDs[aura.spell] then
				return false
			end
			if candidates.includeSpellIDs and not candidates.includeSpellIDs[aura.spell] then
				return false
			end
		elseif candidates.includeSpellIDs then
			-- Where spells may not be told apart, a list of the ones to show lets nothing through.
			return false
		end
		-- By the kind of a debuff (auraData.dispelName): allowed everywhere, unlike telling
		-- auras apart by their spell (AuraContainerUtil.DoesAuraPassCandidateFilters).
		local kind = DISPEL_NAMES[aura.kind or 0]
		if candidates.excludeDispelTypes and kind and candidates.excludeDispelTypes[kind] then
			return false
		end
		if candidates.includeDispelTypes and not (kind and candidates.includeDispelTypes[kind]) then
			return false
		end
		if candidates.isFromPlayerOrPlayerPet ~= nil and (aura.mine or false) ~= candidates.isFromPlayerOrPlayerPet then
			return false
		end
		if candidates.maxDuration ~= nil and ((aura.length or 0) == 0 or aura.length > candidates.maxDuration) then
			return false
		end
	end
	return true
end

local CANDIDATE_FIELDS = { includeSpellIDs = "table", excludeSpellIDs = "table", includeDispelTypes = "table", excludeDispelTypes = "table",
	maxDuration = "number", isFromPlayerOrPlayerPet = "boolean", isStealable = "boolean", isBossAura = "boolean" }
local LAYOUT_FIELDS = { elementSpacing = "number", lineSpacing = "number", groupSpacing = "number", groupLineSpacing = "number",
	forceNewLine = "boolean", elementWidth = "number", elementHeight = "number", layoutIndex = "number" }

local function CheckFields(what, given, known)
	assert(given == nil or type(given) == "table", what .. " must be a table or nil.")
	for key, value in pairs(given or {}) do
		assert(known[key], what .. ": unknown field '" .. tostring(key) .. "'")
		assert(type(value) == known[key], what .. "." .. key .. " must be a " .. known[key])
	end
	return given
end

-- The game works on a copy of the filters it is handed (securecopy), so what the addon does
-- to its own table afterwards changes nothing.
local function CopyFilters(given)
	if given == nil then
		return nil
	end
	local copy = {}
	for key, value in pairs(given) do
		if type(value) == "table" then
			local inner = {}
			for innerKey, innerValue in pairs(value) do
				inner[innerKey] = innerValue
			end
			value = inner
		end
		copy[key] = value
	end
	return copy
end

local function CheckCount(count)
	assert(count == math.huge or (type(count) == "number" and count >= 0 and count == math.floor(count)), "maxFrameCount must be a non-negative integer or infinity.")
	return count
end

local function Dirty(container)
	container.dirty = true
end

function AuraContainer:GetUnit() return self.unitToken end
function AuraContainer:SetUnit(token)
	assert(type(token) == "string", "SetUnit needs a unit token")
	if self.unitToken ~= token then
		self.unitToken = token
		Dirty(self)
	end
end
function AuraContainer:IsEnabled() return self.enabled == true end
function AuraContainer:SetEnabled(enabled)
	if self.enabled ~= enabled then
		self.enabled = enabled
		Dirty(self)
	end
end
function AuraContainer:UpdateAllAuras() self.refreshes = self.refreshes + 1 Dirty(self) end
function AuraContainer:SetEditModePreviewEnabled(enabled) self.editModePreview = enabled == true end

function AuraContainer:HasAuraGroup(key) return self.groupByKey[key] ~= nil end
local function Group(self, key)
	return self.groupByKey[key] or error(("aura group '%s' was not found with this key."):format(tostring(key)), 3)
end
function AuraContainer:AddAuraGroup(key, filter, options)
	assert(type(key) == "string" and key ~= "", "groupKey must be a non-empty string.")
	ValidFilter(filter)
	assert(not self.groupByKey[key], ("aura group '%s' already exists with this key."):format(key))
	options = options or {}
	assert(options.initializeFrame == nil or type(options.initializeFrame) == "function", "initializeFrame must be a function or nil.")
	assert(options.templateNames == nil or type(options.templateNames) == "table", "templateNames must be a table or nil.")
	assert(InEnum(AuraContainerSortMethod, options.sortMethod or 0), "sortMethod must be a valid AuraContainerSortMethod.")
	assert(InEnum(AuraContainerSortDirection, options.sortDirection or 0), "sortDirection must be a valid AuraContainerSortDirection.")
	local group = {
		key = key, filter = filter, enabled = true, buttons = {}, shown = {},
		maxFrameCount = CheckCount(options.maxFrameCount == nil and math.huge or options.maxFrameCount),
		candidates = CheckFields("candidateFilters", options.candidateFilters, CANDIDATE_FIELDS),
		layout = CheckFields("layout", options.layout, LAYOUT_FIELDS) or {},
		initializeFrame = options.initializeFrame, registered = #self.groups + 1,
	}
	self.groups[#self.groups + 1] = group
	self.groupByKey[key] = group
	for _ = 1, BATCH do
		group.buttons[#group.buttons + 1] = NewButton(self, group.initializeFrame)
	end
	Dirty(self)
end
function AuraContainer:GetAuraGroupFrameCount(key) local group = self.groupByKey[key] return group and #group.buttons or 0 end
function AuraContainer:GetAuraGroupFrame(key, index) local group = self.groupByKey[key] return group and group.buttons[index] or nil end
function AuraContainer:IsAuraGroupEnabled(key) return Group(self, key).enabled end
function AuraContainer:SetAuraGroupEnabled(key, enabled)
	assert(type(enabled) == "boolean", "enabled must be a boolean.")
	Group(self, key).enabled = enabled
	Dirty(self)
end
function AuraContainer:SetAuraGroupFilterString(key, filter)
	local group = Group(self, key)
	ValidFilter(filter)
	group.filter = filter
	Dirty(self)
end
function AuraContainer:SetAuraGroupMaxFrameCount(key, count)
	Group(self, key).maxFrameCount = CheckCount(count)
	Dirty(self)
end
function AuraContainer:SetAuraGroupCandidateFilters(key, candidates)
	Group(self, key).candidates = CheckFields("candidateFilters", candidates, CANDIDATE_FIELDS)
	Dirty(self)
end
function AuraContainer:SetAuraGroupLayout(key, layout)
	Group(self, key).layout = CheckFields("layout", layout, LAYOUT_FIELDS) or {}
	Dirty(self)
end

-- (The game has no "is there such a slot" for addons; GetAuraSlotFrame answers nil for none.)
local function Slot(self, key)
	return self.slotByKey[key] or error(("aura slot '%s' was not found with this key."):format(tostring(key)), 3)
end
function AuraContainer:AddAuraSlot(key, filter, options)
	assert(type(key) == "string" and key ~= "", "slotKey must be a non-empty string.")
	ValidFilter(filter)
	-- M.noSpellFilters: a client whose containers cannot tell auras apart by spell.
	assert(not (M.noSpellFilters and options and options.candidateFilters and options.candidateFilters.includeSpellIDs),
		"candidateFilters: unknown field 'includeSpellIDs'")
	assert(not self.slotByKey[key], ("aura slot '%s' already exists with this key."):format(key))
	options = options or {}
	assert(options.initializeFrame == nil or type(options.initializeFrame) == "function", "initializeFrame must be a function or nil.")
	local slot = { key = key, filter = filter, enabled = true,
		candidates = CopyFilters(CheckFields("candidateFilters", options.candidateFilters, CANDIDATE_FIELDS)) }
	slot.button = NewButton(self, options.initializeFrame)
	self.slots[#self.slots + 1] = slot
	self.slotByKey[key] = slot
	Dirty(self)
	return slot.button
end
function AuraContainer:GetAuraSlotFrame(key) local slot = self.slotByKey[key] return slot and slot.button or nil end
function AuraContainer:IsAuraSlotEnabled(key) return Slot(self, key).enabled end
function AuraContainer:SetAuraSlotEnabled(key, enabled)
	assert(type(enabled) == "boolean", "enabled must be a boolean.")
	Slot(self, key).enabled = enabled
	Dirty(self)
end

function AuraContainer:SetFlowLayoutAxis(axis)
	assert(InEnum(AnchorUtil.FlowLayoutAxis, axis), "layoutAxis must be valid.")
	self.flow.axis = axis
	Dirty(self)
end
local POINTS = { TOPLEFT = true, TOPRIGHT = true, BOTTOMLEFT = true, BOTTOMRIGHT = true, TOP = true, BOTTOM = true, LEFT = true, RIGHT = true, CENTER = true }
function AuraContainer:SetFlowLayoutAnchorPoint(point)
	assert(type(point) == "string" and POINTS[point], "anchorPoint must be a string.")
	self.flow.anchorPoint = point
	Dirty(self)
end
function AuraContainer:SetFlowLayoutGrowthDirection(horizontal, vertical)
	assert(horizontal == 1 or horizontal == -1, "horizontalDirection must be valid.")
	assert(vertical == 1 or vertical == -1, "verticalDirection must be valid.")
	self.flow.horizontal, self.flow.vertical = horizontal, vertical
	Dirty(self)
end
function AuraContainer:SetFlowLayoutPadding(left, right, top, bottom)
	assert(type(left) == "number" and type(right) == "number" and type(top) == "number" and type(bottom) == "number", "padding must be numbers.")
	self.flow.padding = { left, right, top, bottom }
	Dirty(self)
end
function AuraContainer:SetFlowLayoutMaximumLineSize(size)
	assert(size == nil or type(size) == "number", "maximumLineSize must be a number or nil.")
	self.flow.maximumLineSize = size or math.huge
	Dirty(self)
end

-- What the game's code does when a container has something new to show: the auras each group
-- lets through, in the game's order, one to a button; then the buttons in rows.
local function Fill(container)
	local unit = M.units[container.unitToken]
	local auras = container.enabled and unit and unit.auras or {}
	for _, group in ipairs(container.groups) do
		group.shown = {}
		local used = 0
		if group.enabled then
			for _, aura in ipairs(auras) do
				if used < group.maxFrameCount and Matches(aura, group.filter, group.candidates, unit) then
					used = used + 1
					if not group.buttons[used] then
						for _ = 1, BATCH do
							group.buttons[#group.buttons + 1] = NewButton(container, group.initializeFrame)
						end
					end
					Apply(group.buttons[used], container.unitToken, aura)
					group.shown[used] = group.buttons[used]
				end
			end
		end
		for index = used + 1, #group.buttons do
			Apply(group.buttons[index], nil, nil)
		end
	end
	for _, slot in ipairs(container.slots) do
		local chosen
		if slot.enabled then
			for _, aura in ipairs(auras) do
				if Matches(aura, slot.filter, slot.candidates, unit) then
					chosen = aura
					break
				end
			end
		end
		Apply(slot.button, container.unitToken, chosen)
	end

	-- The rows (the game's flow layout, along the horizontal axis as this addon uses it).
	local flow = container.flow
	assert(flow.axis == AnchorUtil.FlowLayoutAxis.Horizontal, "this model lays aura buttons out along the horizontal axis only")
	local order = {}
	for _, group in ipairs(container.groups) do
		order[#order + 1] = group
	end
	table.sort(order, function(a, b)
		local left, right = a.layout.layoutIndex or a.registered, b.layout.layoutIndex or b.registered
		if left ~= right then
			return left < right
		end
		return a.registered < b.registered
	end)
	local x, y, line, tallest, placed = 0, 0, 0, 0, false
	-- With nothing in it a container is nought by nought (AnchorUtil.ApplyFlowLayout, no padding).
	local width, height = 0, 0
	for _, group in ipairs(order) do
		local layout = group.layout
		local spacing, lineSpacing = layout.elementSpacing or 0, layout.lineSpacing or 0
		if placed and #group.shown > 0 and layout.forceNewLine then
			x, y, line = 0, y + (tallest + (layout.groupLineSpacing or lineSpacing)) * flow.vertical, 0
			tallest = 0
		end
		for _, button in ipairs(group.shown) do
			local w, h = layout.elementWidth or button:GetWidth(), layout.elementHeight or button:GetHeight()
			if line > 0 and line + w > flow.maximumLineSize then
				x, y, line = 0, y + (tallest + lineSpacing) * flow.vertical, 0
				tallest = 0
			end
			button.anchors = { { flow.anchorPoint, container, flow.anchorPoint, x, y } }
			x = x + (w + spacing) * flow.horizontal
			line = line + w + spacing
			tallest = math.max(tallest, h)
			width, height = math.max(width, line - spacing), math.max(height, math.abs(y) + h)
			placed = true
		end
	end
	-- The container takes the size of what it holds; in the game that size is sealed.
	container.width, container.height = width, height
	container.dirty = false
	container.fills = container.fills + 1
end

function M.NewAuraContainer(frame)
	frame.unitToken, frame.enabled, frame.groups, frame.groupByKey, frame.slots, frame.slotByKey = "none", true, {}, {}, {}, {}
	frame.flow = { axis = 0, anchorPoint = "TOPLEFT", horizontal = 1, vertical = -1, padding = { 0, 0, 0, 0 }, maximumLineSize = math.huge }
	frame.dirty, frame.fills, frame.refreshes, frame.wasVisible = true, 0, 0, false
	M.auraContainers[#M.auraContainers + 1] = frame
end

-- The game works a container through on the next screen update, while it is on screen, and
-- keeps the times it has written on its buttons up to date.
function M.FillAuraContainers()
	for _, container in ipairs(M.auraContainers) do
		local visible = container:IsVisible()
		if visible and (container.dirty or not container.wasVisible) then
			M.Secure(Fill, container)
		end
		container.wasVisible = visible
		for _, group in ipairs(container.groups) do
			for _, button in ipairs(group.buttons) do
				WriteAuraTime(button)
			end
		end
		for _, slot in ipairs(container.slots) do
			WriteAuraTime(slot.button)
		end
	end
end

-- The button of a slot (it has an aura on it while it is shown).
function M.SlotButton(container, key)
	local slot = container.slotByKey[key]
	return slot and slot.button or nil
end

-- How solid a frame is drawn: its own opacity times that of every parent, up to one that is
-- drawn at its own alone.
function M.SeenAlpha(frame)
	local alpha = 1
	while frame do
		alpha = alpha * (Unseal(frame.alpha) or 1)
		if frame.ignoresParentAlpha then
			break
		end
		frame = frame.parent
	end
	return alpha
end

-- The buttons of a group that have an aura on them, in order.
function M.AuraButtons(container, key)
	local shown = {}
	for _, button in ipairs(container.groupByKey[key] and container.groupByKey[key].buttons or {}) do
		if button.shown then
			shown[#shown + 1] = button
		end
	end
	return shown
end

CLASSES.AuraContainer = AuraContainer
CLASSES.AuraButton = AuraButton

---------------------------------------------------------------------------
-- Tooltip, settings window, text encoding
---------------------------------------------------------------------------
GameTooltip = {
	SetOwner = function(self, owner, anchor) M.tooltip = { owner = owner } end,
	SetUnit = function(self, unit) Plain("GameTooltip:SetUnit", unit) M.tooltip.unit = unit end,
	SetUnitAuraByAuraInstanceID = function(self, unit, id)
		Plain("GameTooltip:SetUnitAuraByAuraInstanceID", unit, id)
		M.tooltip.unit, M.tooltip.aura = unit, id
	end,
	SetTotem = function(self, slot) Plain("GameTooltip:SetTotem", slot) M.tooltip.totem = slot end,
	Hide = function() M.tooltip = {} end,
}
function GameTooltip_SetDefaultAnchor(tooltip, owner) M.tooltip = { owner = owner } end

-- The camera and the mount ---------------------------------------------------
MAX_FOLLOW_DIST = "Max Camera Distance" -- the game's name for its setting of the farthest the camera goes
-- Whether the player is mounted is plain (PlayerScriptDocumentation.lua); the game says so with
-- an event when it changes.
function IsMounted() return M.mounted and true or false end
function M.Mount(mounted)
	M.mounted = mounted and true or false
	M.Fire("PLAYER_MOUNT_DISPLAY_CHANGED")
end

-- How far away the camera is, and the two calls that move it: by an amount, never past the ends.
-- A zoom the game refuses does nothing and is announced with its event, in the middle of the call.
function GetCameraZoom()
	local camera = M.camera
	return camera.says == "going" and camera.distance + camera.ahead or camera.distance
end
-- The player's own hand on the wheel: the camera stands there at once.
function M.CameraTo(distance)
	M.camera.distance, M.camera.ahead = distance, 0
end
local function Zoom(name, direction, amount)
	Plain(name, amount)
	if type(amount) ~= "number" or amount ~= amount or amount < 0 then
		error(("bad argument #1 to '%s' (a number of nought or more expected)"):format(name), 3)
	end
	local camera = M.camera
	if camera.fails then
		error("the camera cannot be moved", 3)
	end
	if camera.refused then
		M.blocked[#M.blocked + 1] = name
		M.Fire("ADDON_ACTION_FORBIDDEN", "PugUnitFrames", "UNKNOWN()")
		return
	end
	-- Where it is sent counts from where it was going, not from where it has got to.
	local scale = type(camera.scale) == "function" and camera.scale(camera.distance + camera.ahead) or camera.scale
	local going = math.max(0, math.min(camera.farthest, camera.distance + camera.ahead + direction * amount * scale))
	if camera.speed then
		camera.ahead = going - camera.distance
	else
		camera.distance, camera.ahead = going, 0
	end
	camera.calls[#camera.calls + 1] = { by = direction * amount, at = M.now }
end
function CameraZoomOut(amount) Zoom("CameraZoomOut", 1, amount) end
function CameraZoomIn(amount) Zoom("CameraZoomIn", -1, amount) end

Settings = {
	RegisterCanvasLayoutCategory = function(panel, name)
		local category = { panel = panel, name = name, id = #M.settings.categories + 1 }
		function category:GetID() return self.id end
		M.settings.categories[category.id] = category
		return category
	end,
	RegisterCanvasLayoutSubcategory = function(parent, panel, name)
		local category = Settings.RegisterCanvasLayoutCategory(panel, name)
		category.parent = parent
		return category
	end,
	RegisterAddOnCategory = function(category) category.registered = true end,
	-- Opening a page puts its panel on screen; leaving it takes the last one off.
	OpenToCategory = function(id)
		local category = assert(M.settings.categories[id], "no such settings category")
		if M.settings.opened then
			M.settings.opened.panel:Hide()
		end
		M.settings.opened = category
		category.panel:Show()
	end,
}

-- Stand-ins that keep the two properties the addon relies on: what is packed comes back the
-- same, and damaged text is refused (with nil, or with an error for the deserialiser).
local function Serialize(value)
	local kind = type(value)
	if kind == "table" then
		local keys = {}
		for key in pairs(value) do
			keys[#keys + 1] = key
		end
		table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
		local parts = {}
		for _, key in ipairs(keys) do
			parts[#parts + 1] = "[" .. Serialize(key) .. "]=" .. Serialize(value[key])
		end
		return "{" .. table.concat(parts, ",") .. "}"
	elseif kind == "string" then
		return ("%q"):format(value)
	end
	return tostring(value)
end

C_EncodingUtil = {
	SerializeCBOR = function(value) return Serialize(value) end,
	DeserializeCBOR = function(source)
		local chunk = loadstring("return " .. source)
		if not chunk then
			error("malformed CBOR")
		end
		setfenv(chunk, {})
		return chunk()
	end,
	CompressString = function(source) return "Z" .. source end,
	DecompressString = function(source)
		if source:sub(1, 1) ~= "Z" then
			return nil
		end
		return source:sub(2)
	end,
	EncodeBase64 = function(source)
		return (source:gsub(".", function(character) return ("%02x"):format(character:byte()) end))
	end,
	DecodeBase64 = function(source)
		if #source % 2 ~= 0 or source:find("[^0-9a-f]") then
			return nil
		end
		return (source:gsub("..", function(pair) return string.char(tonumber(pair, 16)) end))
	end,
}

---------------------------------------------------------------------------
-- The game's own unit frames, for Blizzard.lua
---------------------------------------------------------------------------
for _, name in ipairs({ "PlayerFrame", "TargetFrame", "ComboFrame", "FocusFrame", "PetFrame", "PartyFrame", "CompactRaidFrameContainer", "PlayerCastingBarFrame", "BuffFrame", "DebuffFrame" }) do
	local frame = CreateFrame("Frame", name, UIParent)
	frame.protected = true
	frame.events = { PLAYER_ENTERING_WORLD = true }
	local bar = CreateFrame("StatusBar", name .. "HealthBar", frame)
	bar.events = { UNIT_HEALTH = true }
end
-- The target frame is one of the game's unit buttons, hidden until there is a target, and plays
-- the sound of losing one as it goes.
TargetFrame.attributes.unit = "target"
TargetFrame.shown = false
TargetFrame.scripts.OnHide = function()
	if not IsTargetLoose() then
		M.sounds[#M.sounds + 1] = SOUNDKIT.INTERFACE_SOUND_LOST_TARGET_UNIT
	end
end
-- The target frame's secure aura rows may not have their events touched by an addon.
local rows = CreateFrame("Frame", "TargetFrameAuraRows", TargetFrame)
rows.events = { UNIT_AURA = true }
rows.aspects[Enum.ForbiddenAspect.EventRegistrations] = true
