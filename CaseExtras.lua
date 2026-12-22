local _, BGV = ...

-- Opening styles that belong to no specialization, after Case.lua's own (Vault Door, Classic, Old
-- Cartoon): Titan Lock, Mosaic and Steel Iris. The style menu lists them last, and Random picks them
-- too. Built from the engine's parts (Case.kit) and the specialization styles' (CaseStyles.lua).
local Case = BGV.Case
local K = Case.kit
local S = K.styles

local IsUsableNumber = BGV.Utils.IsUsableNumber
local MEDIA = K.MEDIA
local GATE_CORNER = K.GATE_CORNER
local Clamp01, Smooth, EaseOutCubic, EaseInCubic = K.Clamp01, K.Smooth, K.EaseOutCubic, K.EaseInCubic
local EaseInOut, EaseOutBack = K.EaseInOut, K.EaseOutBack
local Random, MoveReel, DressCells, Now = K.Random, K.MoveReel, K.DressCells, K.Now
local Tex, Off, Put, Part, Sparks, Flash, Mood = S.Tex, S.Off, S.Put, S.Part, S.Sparks, S.Flash, S.Mood
local sin, cos, abs, max, min, pi = math.sin, math.cos, math.abs, math.max, math.min, math.pi
local exp, sqrt = math.exp, math.sqrt

-- --- textures with moved corners --------------------------------------------------------------------------

-- A texture whose corners are moved one by one (turned in depth, or about a point of its own): it
-- isn't snapped to whole pixels, so it moves smoothly.
local function Loose(texture)
    texture:SetSnapToPixelGrid(false)
    texture:SetTexelSnappingBias(0)
    return texture
end

-- Moves the corners of a texture `2 * hw` by `2 * hh` to these places from its centre (up is +y).
local function Corners(texture, hw, hh, ulx, uly, llx, lly, urx, ury, lrx, lry)
    texture:SetVertexOffset(1, ulx + hw, uly - hh) -- upper left, lower left, upper right, lower right
    texture:SetVertexOffset(2, llx + hw, lly + hh)
    texture:SetVertexOffset(3, urx - hw, ury - hh)
    texture:SetVertexOffset(4, lrx - hw, lry + hh)
end

-- --- Titan Lock: a disc's rune rings turn into line one by one, light runs through them, the gates part -----------

-- The disc across (UI units), and its rings: each one's runes (`size`: as part of the disc), how far
-- it stands out of line at first, and when it falls into place. Only the runes turn; the metal, and
-- the light on it, stays, as on a real ring.
local DISC = 108
local RINGS = {
    { file = "CaseTitanOuter", size = 0.990, from = 2.6, at = 0.30, reach = 0.43, back = 0.7 },
    { file = "CaseTitanMiddle", size = 0.716, from = -3.1, at = 0.44, reach = 0.29, back = -1.0 },
    { file = "CaseTitanCore", size = 0.445, from = 2.2, at = 0.57, reach = 0.15, back = 0.9 },
}
local TITAN_BEAM, TITAN_PART, TITAN_SHUT = 0.60, 0.70, 0.27
local TITAN_R, TITAN_G, TITAN_B = 0.38, 0.84, 1

-- Turns a ring's runes, only when that changes (`light`: how brightly they shine).
local function SetRing(ring, angle, light, shown)
    if ring.angle ~= angle then
        ring.angle = angle
        for _, texture in ipairs(ring.textures) do
            texture:SetRotation(angle)
        end
    end
    if ring.light ~= light or ring.shown ~= shown then
        ring.light, ring.shown = light, shown
        for index, texture in ipairs(ring.textures) do
            -- each half of the disc has the runes twice: cut into the metal, and the light in them
            texture:SetAlpha(index % 2 == 1 and 0.86 * shown or light * shown)
        end
    end
end

-- The disc's size and how much it shows.
local function SetDisc(art, scale, shown)
    if art.scale ~= scale then
        art.scale = scale
        for _, disc in ipairs(art.discs) do
            disc:SetSize(DISC * scale, DISC * scale)
        end
        for index, ring in ipairs(art.rings) do
            local size = DISC * RINGS[index].size * scale
            for _, texture in ipairs(ring.textures) do
                texture:SetSize(size, size)
            end
        end
    end
    if art.shown ~= shown then
        art.shown = shown
        for _, disc in ipairs(art.discs) do
            disc:SetAlpha(shown)
        end
    end
end

Case.AddStyle({ id = "titan", name = "Titan Lock" }, S.SlideStyle("titan", {
    openFor = 1.1, closeFor = 0.62,
    Build = function(fx, art)
        art.discs, art.rings = {}, {}
        for index = 1, #RINGS do
            art.rings[index] = { textures = {} }
        end
        -- half a disc on each gate, by the edge where they meet, so the gates carry it apart
        for _, gate in ipairs({ fx.topDoor, fx.bottomDoor }) do
            local edge = gate == fx.topDoor and "BOTTOM" or "TOP"
            local disc = Tex(art, gate, "CaseTitanDisc", nil, nil, nil, nil, "OVERLAY", 0)
            disc:SetPoint("CENTER", gate, edge, 0, 0)
            art.discs[#art.discs + 1] = disc
            for index, ring in ipairs(RINGS) do
                local textures = art.rings[index].textures
                local cut = Tex(art, gate, ring.file, "BLEND", 0.10, 0.065, 0.04, "OVERLAY", 1)
                cut:SetPoint("CENTER", gate, edge, 0, 0)
                textures[#textures + 1] = cut
                local light = Tex(art, gate, ring.file, "ADD", TITAN_R, TITAN_G, TITAN_B, "OVERLAY", 2)
                light:SetPoint("CENTER", gate, edge, 0, 0)
                textures[#textures + 1] = light
            end
        end
        art.glow = Tex(art, fx.mid, "CaseGlow", "ADD", TITAN_R, TITAN_G, TITAN_B)
        art.rims = {
            Tex(art, fx.top, "CaseGlow", "ADD", TITAN_R, TITAN_G, TITAN_B, "OVERLAY", 1),
            Tex(art, fx.top, "CaseGlow", "ADD", TITAN_R, TITAN_G, TITAN_B, "OVERLAY", 1),
        }
        art.beam = Tex(art, fx.top, "CaseGlow", "ADD", TITAN_R, TITAN_G, TITAN_B, "OVERLAY", 2)
        art.line = Tex(art, fx.top, "CaseGlow", "ADD", 0.92, 0.98, 1, "OVERLAY", 3)
        art.flash = Tex(art, fx.top, "CaseGlow", "ADD", 0.75, 0.95, 1, "OVERLAY", 4)
    end,
    Enter = function(fx, art)
        Mood(fx, { 0.015, 0.03, 0.045 }, { TITAN_R, TITAN_G, TITAN_B })
        K.EnsureGhosts(fx)
        art.scale, art.shown, art.flashAt, art.locked = nil, nil, nil, 0
        for index, ring in ipairs(art.rings) do
            ring.angle, ring.light, ring.shown = nil, nil, nil
            for _, texture in ipairs(ring.textures) do
                texture:Show()
                texture.bgvOn = true
            end
            SetRing(ring, RINGS[index].from, 0, 0)
        end
        SetDisc(art, 1.14, 0)
        for _, disc in ipairs(art.discs) do
            disc:Show()
            disc.bgvOn = true
        end
    end,
    Reveal = function(fx)
        if fx.phase == "opening" then
            return EaseInOut((fx.t - TITAN_PART) / (1.1 - TITAN_PART))
        elseif fx.phase == "open" then
            return 1
        end
        return 1 - EaseInCubic(fx.t / TITAN_SHUT)
    end,
    Update = function(fx, art, dt, ca, cb)
        local t, flags = fx.t, fx.flags
        local w, h = fx.slotWidth, fx.slotHeight
        local speed, beam, spread = 100, 0, 1
        if fx.phase == "opening" then
            local shown = Clamp01(t / 0.12)
            SetDisc(art, 1 + 0.14 * (1 - EaseOutCubic(t / 0.16)), shown)
            for index, ring in ipairs(art.rings) do
                local def = RINGS[index]
                local age = t - def.at
                local k = Clamp01((t - 0.02) / (def.at - 0.02))
                -- it runs a little past its place and falls back into it
                local light = 0
                if age >= 0 then
                    light = 0.72 + 0.28 * exp(-age / 0.07)
                    if art.locked < index then
                        art.locked = index
                        fx.shake = 0.5
                        for side = -1, 1, 2 do
                            Sparks(fx, 3, side * DISC * def.reach, 0, side > 0 and 0 or pi, 1.1, 60, 170, 0.7, 0.95, 1, 120, 0.35)
                        end
                    end
                end
                SetRing(ring, def.from * (1 - EaseOutBack(k, 1.1)), light, shown)
            end
            -- all in line: the light runs out through their slots to both edges, and the gates let go
            if t >= TITAN_BEAM then
                if not flags.lit then
                    flags.lit = true
                    art.flashAt = Now()
                    fx.shake = 0.9
                end
                spread = EaseOutCubic((t - TITAN_BEAM) / 0.10)
                beam = 1 - Clamp01((t - TITAN_PART - 0.04) / 0.22)
            end
            if t >= TITAN_PART then
                if not flags.parted then
                    flags.parted = true
                    fx.shake = 1.5
                    for _ = 1, 10 do
                        Sparks(fx, 1, Random(-w / 2 + 8, w / 2 - 8), 0, math.random() < 0.5 and pi / 2 or -pi / 2, 0.8, 60, 200, 0.7, 0.95, 1, 200, 0.4)
                    end
                end
                speed = 100 + 620 * (1 - Clamp01((t - TITAN_PART) / 0.5))
            else
                speed = 0
            end
        elseif fx.phase == "closing" then
            if t >= TITAN_SHUT then
                if not flags.shut then
                    flags.shut = true
                    art.flashAt = Now()
                    fx.shake = 1.7
                    Sparks(fx, 5, -w / 2 + 10, 0, pi / 2, 1.4, 60, 160, 0.7, 0.95, 1, 200, 0.35)
                    Sparks(fx, 5, w / 2 - 10, 0, pi / 2, 1.4, 60, 160, 0.7, 0.95, 1, 200, 0.35)
                end
                beam = 1 - Clamp01((t - TITAN_SHUT) / 0.12)
                -- locked again: the rings turn out of line, their light goes, and the disc after it
                local k = Clamp01((t - TITAN_SHUT - 0.02) / 0.26)
                local shown = 1 - Smooth((t - 0.45) / 0.16)
                SetDisc(art, 1, shown)
                for index, ring in ipairs(art.rings) do
                    SetRing(ring, RINGS[index].back * EaseInOut(k), 0.72 * (1 - Clamp01(k * 1.6)), shown)
                end
            end
            speed = 100 * (1 - Clamp01(t / TITAN_SHUT))
        elseif fx.entered then
            SetDisc(art, 1, 1)
            for _, ring in ipairs(art.rings) do
                SetRing(ring, 0, 0.72, 1)
            end
        end
        if beam > 0 then
            Put(fx, art.beam, 0, 0, max(1, w * 1.3 * spread), 34, 0.8 * beam)
            Put(fx, art.line, 0, 0, max(1, w * 1.7 * spread), 5, beam)
        else
            Off(art.beam)
            Off(art.line)
        end
        -- the gates' edges stay lit while they're apart, and light the reel as they part
        local apart = Clamp01((h - ca - cb) / 24)
        if apart > 0 then
            local rim = 0.55 * apart
            K.Seams(fx, ca, cb)
            Put(fx, art.rims[1], 0, h / 2 - ca, w * 1.1, 11, rim)
            Put(fx, art.rims[2], 0, cb - h / 2, w * 1.1, 11, rim)
        else
            K.Seams(fx, nil)
            Off(art.rims[1])
            Off(art.rims[2])
        end
        local glow = fx.phase == "opening" and apart * (1 - Smooth((t - TITAN_PART) / 0.42)) or 0
        if glow > 0 then
            Put(fx, art.glow, 0, 0, w * 1.3, h * 0.9, glow * 0.8)
        else
            Off(art.glow)
        end
        Flash(fx, art.flash, art.flashAt, 0.22, 0, 0, w * 0.75, h * 0.8, 0.8)
        MoveReel(fx, speed, dt)
        DressCells(fx, 0.12, true, false, 0, 0)
        K.Shake(fx, dt)
    end,
}))

-- --- Mosaic: the face is a wall of tiles; they turn over in a wave from the pointer, gilded behind, and are gone -----

-- The tiles across and down; how long one takes to turn, and the wave to cross the slot; how far the
-- eye is (UI units: nearer, deeper); how much of its sides a turning tile loses, so it stands apart.
local COLS, ROWS = 7, 4
local TURN_FOR, WAVE_FOR, TILE_START = 0.44, 0.44, 0.03
local BACK_FOR, BACK_WAVE = 0.36, 0.30
local EYE, TILE_GAP = 88, 0.7
local TILE_TURNS = 1.5 * pi -- to edge-on, over its gilded back, and to edge-on again
local TILE_BACK = MEDIA .. "CaseTile"
-- where the light comes from (left and front), and how bright a tile facing the eye is in it
local LIGHT_X, LIGHT_Z = -0.45, 0.893

-- The slot's face as a file and its place in it, for a tile to show a part (nil: the game has none).
local faces = {}

local function FaceArt(atlas)
    if not faces[atlas] then
        local info = C_Texture and type(C_Texture.GetAtlasInfo) == "function" and C_Texture.GetAtlasInfo(atlas) or nil
        local file = info and (info.file or info.filename)
        if file then
            faces[atlas] = {
                file = file, left = info.leftTexCoord, right = info.rightTexCoord, top = info.topTexCoord, bottom = info.bottomTexCoord,
            }
        end
    end
    return faces[atlas]
end

-- A tile's side toward the eye: its part of the face, or its gilded back.
local function TileSide(tile, face, back)
    if not face then
        back = true
    end
    if tile.back == back then
        return
    end
    tile.back = back
    if back then
        tile.texture:SetTexture(TILE_BACK)
        tile.texture:SetTexCoord(0, 1, 0, 1)
    else
        local across, down = face.right - face.left, face.bottom - face.top
        tile.texture:SetTexture(face.file)
        tile.texture:SetTexCoord(face.left + across * (tile.col - 1) / COLS, face.left + across * tile.col / COLS,
            face.top + down * (tile.row - 1) / ROWS, face.top + down * tile.row / ROWS)
    end
end

-- A tile turned by `angle` about its upright middle (0: the face, whole with its neighbors).
local function TurnTile(tile, face, angle)
    if tile.angle == angle then
        return
    end
    tile.angle = angle
    local texture = tile.texture
    local hw, hh = tile.hw, tile.hh
    local gap = TILE_GAP * Clamp01(abs(angle) * 4)
    local c, s = cos(angle), sin(angle)
    local back = c < 0
    TileSide(tile, face, back)
    -- the side toward the eye: how far its left and right edges are from it, so how large they look
    local depth = (back and -s or s) * (hw - gap)
    local left, right = EYE / (EYE + depth), EYE / (EYE - depth)
    local x, y = abs(c) * (hw - gap), hh - gap
    Corners(texture, hw, hh, -x * left, y * left, -x * left, -y * left, x * right, y * right, x * right, -y * right)
    local lit = (back and -1 or 1) * (c * LIGHT_Z - s * LIGHT_X) / LIGHT_Z
    if back then
        lit = 0.30 + 0.70 * lit
    end
    lit = max(0.12, min(1, lit))
    texture:SetVertexColor(lit, lit, lit)
    if not texture.bgvOn then
        texture:Show()
        texture.bgvOn = true
    end
end

-- The wave starts at the pointer (from the slot's centre; kept inside the slot): when each tile turns.
local function AimWave(fx, art, over)
    local w, h = fx.slotWidth, fx.slotHeight
    local x, y = 0, 0
    local left, bottom = fx:GetLeft(), fx:GetBottom()
    if IsUsableNumber(left) and IsUsableNumber(bottom) and type(GetCursorPosition) == "function" then
        local scale = fx:GetEffectiveScale()
        local px, py = GetCursorPosition()
        x = max(-w / 2, min(w / 2, px / scale - left - w / 2))
        y = max(-h / 2, min(h / 2, py / scale - bottom - h / 2))
    end
    art.x, art.y = x, y
    art.far = 1
    for _, tile in ipairs(art.tiles) do
        tile.away = sqrt((tile.x - x) ^ 2 + (tile.y - y) ^ 2)
        art.far = max(art.far, tile.away)
    end
    for _, tile in ipairs(art.tiles) do
        tile.delay = over * tile.away / art.far
        -- the edge toward the pointer lifts first
        tile.way = tile.x < x and 1 or -1
    end
end

Case.AddStyle({ id = "mosaic", name = "Mosaic" }, S.StillStyle("mosaic", {
    openFor = 0.94, closeFor = 0.68,
    Build = function(fx, art)
        art.tiles = {}
        for row = 1, ROWS do
            for col = 1, COLS do
                local texture = Loose(Tex(art, fx.top, nil, nil, nil, nil, nil, "ARTWORK", 0))
                art.tiles[#art.tiles + 1] = { texture = texture, col = col, row = row }
            end
        end
        art.wave = Tex(art, fx.top, "CaseRing", "ADD", 1, 0.80, 0.42, "OVERLAY", 1)
        art.glow = Tex(art, fx.mid, "CaseGlow", "ADD", 1, 0.78, 0.40)
    end,
    Enter = function(fx, art)
        Mood(fx, { 0.045, 0.03, 0.012 }, { 1, 0.80, 0.42 })
        K.EnsureGhosts(fx)
        local w, h = fx.slotWidth, fx.slotHeight
        local tw, th = w / COLS, h / ROWS
        art.face = FaceArt(K.FaceAtlas(fx.owner))
        for _, tile in ipairs(art.tiles) do
            tile.hw, tile.hh = tw / 2, th / 2
            tile.x, tile.y = (tile.col - 0.5) * tw - w / 2, h / 2 - (tile.row - 0.5) * th
            tile.texture:SetSize(tw, th)
            tile.texture:SetPoint("CENTER", fx, "CENTER", tile.x, tile.y)
            tile.back, tile.angle = nil, nil
            TurnTile(tile, art.face, 0)
        end
        AimWave(fx, art, WAVE_FOR)
        -- the tiles are the face now
        K.Doors(fx, 0, 0)
    end,
    Update = function(fx, art, dt)
        local t = fx.t
        local face = art.face
        local speed = 100
        if fx.phase == "opening" then
            for _, tile in ipairs(art.tiles) do
                local k = (t - TILE_START - tile.delay) / TURN_FOR
                if k < 1 then
                    TurnTile(tile, face, k > 0 and tile.way * TILE_TURNS * Smooth(k) or 0)
                elseif tile.texture.bgvOn then
                    Off(tile.texture)
                    if math.random() < 0.4 then
                        Part(fx, "sparkle", tile.x, tile.y, Random(-8, 8), Random(-8, 8), Random(0.3, 0.5), Random(6, 11), 1, 0.86, 0.5)
                    end
                end
            end
            -- a ring of light runs ahead of the wave
            local k = (t - TILE_START) / (WAVE_FOR + 0.12)
            if k > 0 and k < 1 then
                Put(fx, art.wave, art.x, art.y, 2.3 * art.far * k + 10, nil, 0.55 * (1 - k))
                Put(fx, art.glow, art.x, art.y, 2.2 * art.far * k + 20, nil, 0.45 * (1 - k))
            else
                Off(art.wave)
                Off(art.glow)
            end
            speed = t < 0.2 and 0 or 100 + 420 * (1 - Clamp01((t - 0.2) / 0.6))
        elseif fx.phase == "open" then
            if fx.entered then
                Off(art.wave)
                Off(art.glow)
                for _, tile in ipairs(art.tiles) do
                    Off(tile.texture)
                end
            end
        else
            -- back the same way, the tiles by the pointer last: the wave follows it out
            if fx.entered then
                AimWave(fx, art, BACK_WAVE)
            end
            for _, tile in ipairs(art.tiles) do
                local k = (t - BACK_WAVE + tile.delay) / BACK_FOR
                if k > 0 then
                    TurnTile(tile, face, k < 1 and tile.way * TILE_TURNS * (1 - Smooth(k)) or 0)
                end
            end
            speed = 100 * (1 - Clamp01(t / 0.4))
        end
        MoveReel(fx, speed, dt)
        DressCells(fx, 0.10, true, false, 0, 0)
    end,
}))

-- --- Steel Iris: eight blades close over the face like a camera's, click, and open onto the reel ---------------------

-- The blades, and a blade's texture: how large it is and how far its tip is in from its lower left
-- corner (make_extras_media.py). A blade slides along its neighbor's edge, so they cover everything
-- round the opening, once: its tip goes `r` out, SLIDE from its own edge's direction.
local BLADES, BLADE_SIZE, BLADE_PAD = 8, 136, 4
local SLIDE = 5 * pi / 8
local IRIS_SHUT, IRIS_OPENS, IRIS_FOR = 0.26, 0.33, 0.52
local IRIS_TURN = 1.05

-- The iris open `k` of the way (0: shut, 1: clear of the window), turned with it by `turn`.
local function Blades(fx, art, k, turn)
    if art.k == k then
        return
    end
    art.k = k
    if k >= 1 then
        for _, blade in ipairs(art.blades) do
            Off(blade)
        end
        return
    end
    local r = art.wide * k
    local low, high = -BLADE_PAD, BLADE_SIZE - BLADE_PAD
    for index, blade in ipairs(art.blades) do
        local a = turn * k + (index - 1) * 2 * pi / BLADES
        local c, s = cos(a), sin(a)
        local x, y = r * cos(a + SLIDE), r * sin(a + SLIDE)
        Corners(blade, BLADE_SIZE / 2, BLADE_SIZE / 2,
            x + low * c - high * s, y + low * s + high * c,
            x + low * c - low * s, y + low * s + low * c,
            x + high * c - high * s, y + high * s + high * c,
            x + high * c - low * s, y + high * s + low * c)
        -- the light stays where it is, so each blade catches it as it turns
        local lit = 0.74 + 0.26 * cos(a - 2.2)
        blade:SetVertexColor(lit, lit, lit)
        if not blade.bgvOn then
            blade:Show()
            blade.bgvOn = true
        end
    end
end

Case.AddStyle({ id = "iris", name = "Steel Iris" }, S.StillStyle("iris", {
    openFor = 0.88, closeFor = 0.66,
    Build = function(fx, art)
        -- in the reel's window; the card's own top and bottom stay round it
        local frame = CreateFrame("Frame", nil, fx.top)
        frame:SetPoint("TOPLEFT", fx.window, "TOPLEFT", 0, 0)
        frame:SetPoint("BOTTOMRIGHT", fx.window, "BOTTOMRIGHT", 0, 0)
        frame:EnableMouse(false)
        if frame.SetClipsChildren then
            frame:SetClipsChildren(true)
        end
        art.frame, art.blades = frame, {}
        for index = 1, BLADES do
            local blade = Loose(Tex(art, frame, "CaseIrisBlade", nil, nil, nil, nil, "ARTWORK", index - 1))
            blade:SetSize(BLADE_SIZE, BLADE_SIZE)
            blade:SetPoint("CENTER", fx, "CENTER", 0, 0)
            art.blades[index] = blade
        end
        art.flash = Tex(art, frame, "CaseGlow", "ADD", 0.85, 0.93, 1, "OVERLAY", 1)
        art.light = Tex(art, fx.mid, "CaseGlow", "ADD", 0.90, 0.95, 1)
    end,
    Enter = function(fx, art)
        Mood(fx, { 0.02, 0.022, 0.026 }, { 0.82, 0.90, 1 })
        K.EnsureGhosts(fx)
        local w, h = fx.windowWidth, fx.slotHeight - 2 * GATE_CORNER
        -- how far the blades go to clear the window's corners
        art.wide = sqrt(w * w + h * h) / 2 / cos(pi / BLADES) + 3
        art.k, art.flashAt = nil, nil
        art.frame:SetFrameLevel(fx.level + 10)
        Blades(fx, art, 1, 0)
    end,
    Update = function(fx, art, dt)
        local t, flags = fx.t, fx.flags
        local w, h = fx.slotWidth, fx.slotHeight
        local speed, light = 100, 0
        if fx.phase == "opening" then
            if t < IRIS_SHUT then
                Blades(fx, art, 1 - Smooth(t / IRIS_SHUT), -IRIS_TURN)
                speed = 0
            else
                if not flags.shut then
                    flags.shut = true
                    -- shut over the face: the gates go behind it
                    fx.shake = 1
                    art.flashAt = Now()
                    K.Doors(fx, GATE_CORNER, GATE_CORNER)
                    Sparks(fx, 10, 0, 0, 0, pi, 90, 240, 0.9, 0.96, 1, 120, 0.35)
                end
                local k = Clamp01((t - IRIS_OPENS) / IRIS_FOR)
                Blades(fx, art, EaseInOut(k), IRIS_TURN)
                light = k > 0 and 1 - Smooth(k * 1.15) or 0
                speed = k > 0 and 100 + 520 * (1 - k) or 0
            end
        elseif fx.phase == "open" then
            if fx.entered then
                Blades(fx, art, 1, 0)
            end
        else
            local shut = 0.27
            if t < shut then
                Blades(fx, art, 1 - Smooth(t / shut), -IRIS_TURN)
                speed = 100 * (1 - t / shut)
            else
                if not flags.closed then
                    flags.closed = true
                    fx.shake = 1.1
                    art.flashAt = Now()
                    K.DoorsClosed(fx)
                    Sparks(fx, 6, 0, 0, 0, pi, 70, 180, 0.9, 0.96, 1, 120, 0.3)
                end
                Blades(fx, art, EaseInOut(Clamp01((t - shut - 0.04) / 0.35)), IRIS_TURN)
                speed = 0
            end
        end
        if light > 0 then
            Put(fx, art.light, 0, 0, w * 0.95, h * 1.1, light * 0.9)
        else
            Off(art.light)
        end
        Flash(fx, art.flash, art.flashAt, 0.16, 0, 0, 90, 90, 0.55)
        MoveReel(fx, speed, dt)
        DressCells(fx, 0.12, true, false, 0, 0)
        K.Shake(fx, dt)
    end,
}))
