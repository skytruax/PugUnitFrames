local ADDON, ns = ...

-- The unit's face, in a square at one end of the plate, and around it, for those the settings
-- name (an elite or a rare creature, as they start), the dragon the game's own target frame puts
-- around such a creature's face.
local Frame, Style = ns.Frame, ns.Style
local L = ns.L

local Portrait = { name = "Portrait" }

Portrait.events = { "UNIT_PORTRAIT_UPDATE", "UNIT_MODEL_CHANGED", "UNIT_CONNECTION", "UNIT_CLASSIFICATION_CHANGED" }

---------------------------------------------------------------------------
-- The dragon around the face
---------------------------------------------------------------------------
-- The game's own pictures, by the names its target frame asks for them on this client
-- (TargetFrameUtils.lua of its Camelot folder): silver with wings for every rare creature, gold
-- for an elite, gold with wings for a boss. They are drawn to lie around the game's round face,
-- head over the top, body down the outer side, tail underneath. Here one lies around the square
-- face at the end of the plate the same way, on the plate's own layer: whatever else the frame
-- shows there (icons, a cast bar) is drawn over it, and so is the frame of someone's target
-- (Units.lua), which starts next to this end.
local DRAGONS = {
	rare = "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Rare-Silver-Winged",
	rareelite = "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Rare-Silver-Winged",
	elite = "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Gold",
	worldboss = "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Gold-Winged",
}
-- Who has one, by the setting "portraitDragon".
local WRAPPED = {
	rare = { rare = true, rareelite = true },
	all = { rare = true, rareelite = true, elite = true, worldboss = true },
}
-- Where the middle of the game's round face lies on each picture, from the picture's top left
-- corner: the picture's width and height as the game gives them, then the middle. The game has
-- two drawings of the gold ones, of different sizes, and says which it uses by the size. (From
-- the place the game's target frame gives each picture and the face, and measured on the
-- pictures: the dragon's body starts 28 from that middle on every one.)
local MIDDLES = {
	["UI-HUD-UnitFrame-Target-PortraitOn-Boss-Rare-Silver-Winged"] = { { 110, 89, 47, 41 } },
	["UI-HUD-UnitFrame-Target-PortraitOn-Boss-Gold"] = { { 100, 100, 45, 49 }, { 80, 79, 36, 40 } },
	["UI-HUD-UnitFrame-Target-PortraitOn-Boss-Gold-Winged"] = { { 110, 90, 44, 44 }, { 99, 81, 36, 40 } },
}
local DRAGON_ORDER = {
	"UI-HUD-UnitFrame-Target-PortraitOn-Boss-Rare-Silver-Winged",
	"UI-HUD-UnitFrame-Target-PortraitOn-Boss-Gold",
	"UI-HUD-UnitFrame-Target-PortraitOn-Boss-Gold-Winged",
}
local GAME_FACE = 58 -- how wide the round face is that the pictures were drawn around
-- A little larger than the round face would ask for: the body then covers the square's two outer
-- corners, which a circle leaves bare.
local GROW = 1.06

-- What the game says of a picture, asked once: the file it is on and where on it, its size and
-- the middle of the face on it. A picture the game does not have, or has at a size not known
-- here, is not drawn; the frame then keeps the small dragon beside the level (Texts.lua), and
-- /pug status says which picture it was.
local pieces = {} -- [name] = the piece, or a string that says why there is none

local function Piece(name)
	local piece = pieces[name]
	if piece == nil then
		local info = C_Texture.GetAtlasInfo(name)
		local file = info and (info.file or info.filename)
		if not file then
			piece = L["not in this game"]
		else
			piece = ("%s (%sx%s)"):format(L["of a size not known"], tostring(info.width), tostring(info.height))
			for _, known in ipairs(MIDDLES[name]) do
				if math.abs(info.width - known[1]) <= 1 and math.abs(info.height - known[2]) <= 1 then
					piece = {
						file = file, width = known[1], height = known[2], middleX = known[3], middleY = known[4],
						left = info.leftTexCoord, right = info.rightTexCoord, top = info.topTexCoord, bottom = info.bottomTexCoord,
					}
				end
			end
		end
		pieces[name] = piece
	end
	return type(piece) == "table" and piece or nil, piece
end

-- The dragon a creature of this standing has around its face on a frame with these settings, or
-- nil: one that is neither rare nor elite, a frame without a face or without the setting, a
-- picture the game does not have. What a creature is (elite, rare, a boss) is never sealed.
function Portrait.Dragon(cfg, classification)
	local wrapped = cfg.portrait ~= "none" and WRAPPED[cfg.portraitDragon or "never"]
	local name = wrapped and wrapped[classification] and DRAGONS[classification]
	return name and Piece(name) or nil
end

-- For /pug status: whether the game has the pictures.
function Portrait.Status()
	local wrong = {}
	for _, name in ipairs(DRAGON_ORDER) do
		local piece, why = Piece(name)
		if not piece then
			wrong[#wrong + 1] = name:match("Boss%-(.+)$") .. " " .. why
		end
	end
	if #wrong == 0 then
		return L["the game has its three pictures"]
	end
	return table.concat(wrong, ", ")
end

local function ShowDragon(frame, unit)
	local dragon = frame.dragon
	local piece = Portrait.Dragon(frame.cfg, UnitClassification(unit))
	if not piece then
		dragon:Hide()
		return
	end
	if dragon.piece ~= piece then
		-- Laid by the middle of the face. At the left end of the plate the picture is turned round,
		-- so that the body is on the outer side there too.
		local scale, left = frame.dragonScale, frame.cfg.portrait == "left"
		dragon.piece = piece
		dragon:SetTexture(piece.file)
		if left then
			dragon:SetTexCoord(piece.right, piece.left, piece.top, piece.bottom)
		else
			dragon:SetTexCoord(piece.left, piece.right, piece.top, piece.bottom)
		end
		dragon:SetSize(piece.width * scale, piece.height * scale)
		dragon:ClearAllPoints()
		if left then
			dragon:SetPoint("TOPRIGHT", frame.portrait, "CENTER", piece.middleX * scale, piece.middleY * scale)
		else
			dragon:SetPoint("TOPLEFT", frame.portrait, "CENTER", -piece.middleX * scale, piece.middleY * scale)
		end
	end
	dragon:Show()
end

---------------------------------------------------------------------------
-- The element
---------------------------------------------------------------------------
function Portrait.Wanted(cfg)
	return cfg.portrait ~= "none"
end

function Portrait.Create(frame)
	frame.portrait = frame.body:CreateTexture(nil, "ARTWORK")
	-- Over the face and the plate's edge, and under everything that is a frame of its own.
	-- (Portrait.Layout, which follows at once, puts it out of sight until a unit has one.)
	frame.dragon = frame.body:CreateTexture(nil, "OVERLAY")
end

function Portrait.Layout(frame, cfg, on)
	local picture, pixel = frame.portrait, frame.pixel
	picture:SetShown(on)
	-- The dragon is put there, at the size of this plate, by Portrait.Update for a unit that has one.
	frame.dragon:Hide()
	frame.dragon.piece = nil
	if not on then
		return
	end
	local square = cfg.height - 2 * pixel
	frame.dragonScale = square / GAME_FACE * GROW
	-- The game draws these round, on a square; cutting the rim off leaves a square face. Mirrored,
	-- the face looks the other way (towards the bars, say, when it stands at the right end).
	if cfg.mirror then
		picture:SetTexCoord(0.86, 0.14, 0.14, 0.86)
	else
		picture:SetTexCoord(0.14, 0.86, 0.14, 0.86)
	end
	picture:ClearAllPoints()
	picture:SetSize(square, square)
	if cfg.portrait == "left" then
		picture:SetPoint("TOPLEFT", frame.body, "TOPLEFT", pixel, -pixel)
	else
		picture:SetPoint("TOPRIGHT", frame.body, "TOPRIGHT", -pixel, -pixel)
	end
end

function Portrait.Update(frame, unit, event)
	if event ~= "UNIT_CLASSIFICATION_CHANGED" then
		SetPortraitTexture(frame.portrait, unit)
	end
	ShowDragon(frame, unit)
end

Frame.Register(Portrait)
