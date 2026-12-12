local ADDON, ns = ...

-- The cast bar, under the plate: the spell's icon, its name, a timer that fills for a cast and
-- drains for a channel with a bright edge where the fill ends, and a shield while it cannot be
-- interrupted. Where the frame asks for it (the target's and the focus's, as they start), the
-- bar's color says the same before the shield is looked for: green for a cast that can be
-- interrupted, red for one that cannot. Elsewhere every cast is the cast's gold.
local Frame, Style, Sealed = ns.Frame, ns.Style, ns.Sealed
local L = ns.L

local CastBar = { name = "CastBar" }

-- The time on the bar ("2.5s / 5s": what is left, and the whole cast) is written by the game.
-- How long someone else's cast takes is sealed, so the addon could not write it; the game has
-- a text binding that takes a cast's duration and a text and keeps the one written on the
-- other. Everything about it is kept apart from the bar: if the game will not make one, or will
-- not take a cast, the bar is drawn as ever, without numbers, and the refusal is in /pug status.
local TENTHS_BELOW = 60 -- seconds: a time shorter than this is written with tenths ("2.5s")
-- The room kept for the numbers at the end of the bar, in letter heights. Text is never
-- measured here; this is what "10.0s / 10.0s" and "10.0s" take in the addon's font, with a little over.
local ROOM = { left = 3.4, both = 7.6 }
-- The time left and the whole, as the game's binding takes a pattern: a place for each number.
local BOTH = "{} / {}"

-- The game's formatter for a time in seconds, made the first time it is needed.
local seconds
local function Seconds()
	if not seconds then
		local made = C_StringUtil.CreateSecondsFormatter()
		made:SetDefaultAbbreviation(Enum.SecondsFormatterAbbreviation.OneLetter)
		made:SetStripIntervalWhitespace(Enum.SecondsFormatterIntervalWhitespace.Strip)
		made:SetMillisecondsThreshold(TENTHS_BELOW)
		seconds = made
	end
	return seconds
end

-- What the pattern's two places are filled with. (The game's names for them are looked up
-- here and not as the file loads: on a client without them this is reported like any other
-- refusal, and the file still loads.)
local function BothNumbers()
	local property, formatter = Enum.DurationTextBindingProperty, Seconds()
	return {
		{ property = property.RemainingDuration, formatter = formatter },
		{ property = property.TotalDuration, formatter = formatter },
	}
end

-- Whether this game writes the pattern as its documentation says. Nobody has seen it do so:
-- the game's own code only ever asks a binding for the time left. So it is tried once, on a
-- span of five seconds that is this addon's own and therefore open to read: two numbers have to
-- come out, and nothing of the pattern. Where they do not, "time left and whole" is the time
-- left alone, which is the binding doing what the game's own buff icons have it do.
local writesBoth, trial
local function WritesBoth()
	if writesBoth == nil then
		local ran, written = ns.Try(function()
			return Sealed.TrialOfTimeFormat(BOTH, BothNumbers(), 5)
		end)
		trial = ran and written or nil
		writesBoth = type(trial) == "string" and not trial:find("{", 1, true) and select(2, trial:gsub("%d+", "")) >= 2
	end
	return writesBoth
end

-- A binding that writes a cast's time on cast.time: one for each of the two ways, made when
-- it is first wanted and never set up afresh, so that nothing rests on how the game takes a
-- second set of instructions.
local function MakeClock(cast, mode)
	local clock = C_DurationUtil.CreateDurationTextBinding()
	clock:SetFontString(cast.time)
	-- Nothing where there is no time to write, and nothing once a cast's time is up.
	clock:SetZeroDurationText("")
	clock:SetExpiredText("")
	if mode == "both" then
		clock:SetTextFormat(BOTH, BothNumbers())
	else
		clock:SetFormatter(Seconds())
	end
	cast.clocks[mode] = clock
end

-- The numbers are given up for this bar: the bar itself goes on as before.
local function DropClock(cast)
	cast.clockFailed = true
	cast.clock = nil
	cast.parts.clock = nil
	cast.time:Hide()
end

-- Has the binding in use stop writing while there is nothing to write. One that will not even
-- do that is let go of.
local function Rest(cast)
	if cast.clock and not ns.Try(cast.clock.SetEnabled, cast.clock, false) then
		DropClock(cast)
	end
end

CastBar.events = {
	"UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED",
	"UNIT_SPELLCAST_DELAYED", "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_CHANNEL_UPDATE",
	"UNIT_SPELLCAST_CHANNEL_STOP", "UNIT_SPELLCAST_INTERRUPTIBLE", "UNIT_SPELLCAST_NOT_INTERRUPTIBLE",
}

local INTERRUPT_HOLD = 0.7 -- seconds an interrupted cast stays up, in red
local INTERRUPTED = { 0.86, 0.24, 0.20 }
local SPARK_ALPHA = 0.75
local LOOK_AGAIN = 0.25    -- seconds between looks at a cast that is on show

function CastBar.Wanted(cfg)
	return cfg.castbar
end

-- A cast colour as Sealed.CastToParts takes it: the fill, then the empty part behind it, which
-- is the same colour darkened as the empty part of a health bar is.
local function Tints(color)
	local r, g, b = Style.Toned(color)
	local behindR, behindG, behindB = Style.Veiled(r, g, b)
	return { r, g, b, behindR, behindG, behindB }
end

-- The bar and its shadow, fully there (they are made see-through when a cast's time is up).
local function Solid(cast)
	for _, region in ipairs(cast.fading) do
		region:SetAlpha(1)
	end
end

-- A cast bar goes away when the game says the cast has ended. It does not always say so (a party
-- member out of sight; players report a hunter's Aimed Shot standing on the party frames for
-- good, the game's own included). So a bar that is up is looked at again a few times a second:
-- it is put away if the unit is plainly not casting, and unseen once the cast's time has run out.
local function LookAgain(cast)
	local frame = cast.frame
	if cast.held or not frame.unit or not frame.active.CastBar then
		return
	end
	if not Sealed.CastTimeLeftToAlpha(cast.fading, frame.unit) then
		cast:Hide()
	end
end

local function OnUpdate(cast, elapsed)
	cast.since = cast.since + elapsed
	if cast.since >= LOOK_AGAIN then
		cast.since = 0
		ns.Try(LookAgain, cast)
	end
end

function CastBar.Create(frame)
	local cast = CreateFrame("Frame", nil, frame.body)
	cast.frame = frame
	cast.since = 0
	cast.back = cast:CreateTexture(nil, "BACKGROUND")
	cast.back:SetAllPoints(cast)
	cast.edge = Frame.MakeEdge(cast, "BORDER")
	cast.icon = cast:CreateTexture(nil, "ARTWORK")
	cast.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) -- trims the icon's own border
	cast.bar = CreateFrame("StatusBar", nil, cast)
	cast.trough = cast.bar:CreateTexture(nil, "BACKGROUND")
	cast.trough:SetAllPoints(cast.bar)
	-- The bright edge rides the end of the fill: it is pinned to the edge of the bar's own fill
	-- texture, which the game moves, so nothing here has to know how far the cast is. What of
	-- its glow would reach past the bar is cut off.
	cast.bar:SetClipsChildren(true)
	cast.spark = cast.bar:CreateTexture(nil, "ARTWORK", nil, 1)
	cast.spark:SetTexture(ns.ART .. "Spark")
	cast.spark:SetBlendMode("ADD")
	cast.spark:SetAlpha(SPARK_ALPHA)
	cast.shadow = Frame.MakeShadow(frame, cast)
	cast.text = cast.bar:CreateFontString(nil, "OVERLAY")
	cast.text:SetWordWrap(false)
	cast.text:SetJustifyH("LEFT")
	cast.time = cast.bar:CreateFontString(nil, "OVERLAY")
	cast.time:SetWordWrap(false)
	cast.time:SetJustifyH("RIGHT")
	cast.time:Hide()
	cast.shield = cast.bar:CreateTexture(nil, "OVERLAY")
	cast.shield:SetTexture(ns.ART .. "Mark-Shield")
	cast.shield:SetAlpha(0)
	-- What Sealed.CastToParts draws on.
	cast.parts = { bar = cast.bar, trough = cast.trough, text = cast.text, icon = cast.icon, shield = cast.shield }
	cast.clocks = {} -- the game's bindings that write the time, by what they write ("left", "both")
	cast.fading = { cast, cast.shadow.holder }
	cast:SetScript("OnUpdate", OnUpdate)
	-- A bar that is put away has nothing to write: the game's binding rests until the next cast.
	cast:HookScript("OnHide", function()
		Rest(cast)
	end)
	cast:Hide()
	frame.cast = cast
end

function CastBar.Layout(frame, cfg, on)
	local cast, pixel, theme = frame.cast, frame.pixel, Style.theme
	if not on then
		cast:Hide()
		return
	end
	local height = cfg.castHeight
	local offset = Frame.TakeBelow(frame, height)
	local square = height - 2 * pixel

	cast:ClearAllPoints()
	cast:SetPoint("TOPLEFT", frame.body, "BOTTOMLEFT", 0, -offset)
	cast:SetPoint("TOPRIGHT", frame.body, "BOTTOMRIGHT", 0, -offset)
	cast:SetHeight(height)
	cast.back:SetColorTexture(theme.back[1], theme.back[2], theme.back[3], theme.back[4])
	Frame.LayoutEdge(cast.edge, cast, pixel, theme.edge)

	cast.icon:ClearAllPoints()
	cast.icon:SetPoint("TOPLEFT", cast, "TOPLEFT", pixel, -pixel)
	cast.icon:SetSize(square, square)

	cast.bar:ClearAllPoints()
	cast.bar:SetPoint("TOPLEFT", cast.icon, "TOPRIGHT", pixel, 0)
	cast.bar:SetPoint("BOTTOMRIGHT", cast, "BOTTOMRIGHT", -pixel, pixel)
	cast.bar:SetStatusBarTexture(Style.texture)
	cast.trough:SetTexture(Style.texture)
	-- The colors a cast is drawn in (Sealed.CastToParts lays them on when one begins): green
	-- and red where the frame tells a cast that can be interrupted from one that cannot, and
	-- the cast's gold for every cast where it does not.
	local told = cfg.castLocked
	local open = Tints(told and Style.CAST_OPEN or Style.CAST)
	cast.parts.open = open
	cast.parts.shut = told and Tints(Style.CAST_SHUT) or nil
	cast.trough:SetVertexColor(open[4], open[5], open[6])

	local fill = cast.bar:GetStatusBarTexture()
	cast.spark:ClearAllPoints()
	cast.spark:SetPoint("TOP", fill, "TOPRIGHT")
	cast.spark:SetPoint("BOTTOM", fill, "BOTTOMRIGHT")
	cast.spark:SetWidth(math.max(8, height))
	Frame.LayoutShadow(cast.shadow, cast)

	-- The time on the bar, where the frame wants it and the game can write it. Each step on its
	-- own: a refusal is reported, and the bar is laid out without the numbers.
	local mode = ROOM[cfg.castTime] and cfg.castTime or nil
	if mode == "both" and not WritesBoth() then
		mode = "left"
	end
	if mode and not cast.clocks[mode] and not cast.clockFailed then
		cast.clockFailed = not ns.Try(MakeClock, cast, mode)
	end
	local clock = mode and not cast.clockFailed and cast.clocks[mode] or nil
	if cast.clock ~= clock then
		-- The one that was in use writes no more; a cast on show is handed to the new one below
		-- (Frame.Layout draws the frame afresh when it is done).
		Rest(cast)
		cast.clock = not cast.clockFailed and clock or nil
	end
	local numbers = cast.clock ~= nil
	cast.parts.clock = cast.clock
	cast.time:SetShown(numbers)

	local delta = height >= 14 and -1 or -3
	local room = numbers and math.ceil(ROOM[mode] * math.max(6, Style.fontSize + delta)) or 0
	Style.SetFont(cast.time, delta)
	cast.time:SetTextColor(theme.text[1], theme.text[2], theme.text[3])
	cast.time:ClearAllPoints()
	cast.time:SetPoint("RIGHT", cast.bar, "RIGHT", -(square + 4), 0)
	cast.time:SetWidth(math.max(1, room))

	-- The spell's name has what is left of the bar: up to the numbers, or up to the shield's place.
	Style.SetFont(cast.text, delta)
	cast.text:SetTextColor(theme.text[1], theme.text[2], theme.text[3])
	cast.text:ClearAllPoints()
	cast.text:SetPoint("LEFT", cast.bar, "LEFT", 4, 0)
	cast.text:SetPoint("RIGHT", cast.bar, "RIGHT", -(square + 4) - (numbers and room + 4 or 0), 0)

	cast.shield:ClearAllPoints()
	cast.shield:SetPoint("RIGHT", cast.bar, "RIGHT", -2, 0)
	cast.shield:SetSize(square, square)
end

function CastBar.Update(frame, unit, event)
	local cast = frame.cast
	-- The player among the party frames: the player's own frame already shows that cast.
	if frame.kind == "party" and unit == "player" then
		cast:Hide()
		return
	end
	local casting, id = Sealed.CastToParts(cast.parts, unit)
	if casting then
		cast.id = id
		cast.held = false
		cast.since = 0
		Solid(cast)
		cast.spark:Show()
		cast:Show()
		-- The numbers, after the bar and apart from it: a game that will not take the cast for
		-- them says so once, and this bar goes without from then on.
		local clock = cast.parts.clock
		if clock then
			cast.time:Show()
			if not ns.Try(Sealed.CastToClock, clock, unit) then
				DropClock(cast)
			end
		end
		return
	end

	if event == "UNIT_SPELLCAST_INTERRUPTED" and cast:IsShown() and not cast.held then
		-- Leave it up for a moment, full and red, so the interrupt is seen.
		cast.held = true
		Solid(cast)
		cast.bar:SetMinMaxValues(0, 1)
		cast.bar:SetValue(1)
		cast.bar:SetStatusBarColor(Style.Toned(INTERRUPTED))
		cast.text:SetText(L["Interrupted"])
		cast.shield:SetAlpha(0)
		cast.spark:Hide()
		cast.time:Hide()
		ns.After(INTERRUPT_HOLD, function()
			if cast.held then
				cast.held = false
				-- Shows a cast that began in the meantime, or puts the bar away.
				if frame.unit and frame.active.CastBar then
					CastBar.Update(frame, frame.unit)
				else
					cast:Hide()
				end
			end
		end)
		return
	end

	if not cast.held then
		cast:Hide()
	end
end

-- For /pug status: the numbers as the game's formatter writes them, so that a report shows what
-- players see ("2.5s / 5.0s"), or that this client has no such formatter.
function CastBar.Status()
	local ran, formatter = ns.Try(Seconds)
	if not ran then
		return L["not available on this client"]
	end
	if WritesBoth() then
		return formatter:Format(2.5) .. " / " .. formatter:Format(5)
	end
	-- With what the game made of the pattern for five seconds, for whoever reads the report.
	return ("%s (%s: %s)"):format(formatter:Format(2.5), L["this client writes the time left only"], tostring(trial))
end

Frame.Register(CastBar)
