local _, BGV = ...

-- What changed in the Great Vault since its window was last open, played as it opens: a slot's count goes on
-- from where it was, and gold light runs along its card's edge as far as it has come; one unlocked meanwhile
-- unlocks in front of the player. Its lock wakes and turns, and a light passes over the card, the locked one
-- before it, the unlocked one behind. Once a week, with all nine slots unlocked, two lights run down the
-- window's frame and light up every row they pass. Each change plays once: the week's record keeps what the
-- window last showed (Characters.Shown). One frame drives it all, and only while something moves. The slots at
-- rest are UI.lua's, as they always were: none of this leaves anything on them.
BGV.Changes = {}

local Changes = BGV.Changes
local Case = BGV.Case
local Utils = BGV.Utils
local K = Case.kit
local MEDIA = K.MEDIA
local Clamp01, EaseInOut, EaseOutBack, Random = K.Clamp01, K.EaseInOut, K.EaseOutBack, K.Random
local abs, max, min, floor, exp = math.abs, math.max, math.min, math.floor, math.exp
local sin, cos, pi = math.sin, math.cos, math.pi

-- --- when things happen, in seconds -----------------------------------------------------------------------------

local OPENED, LIVE = 0.45, 0.1       -- to the first change: the window just opened, or open already
local APART = 0.08                   -- from one slot's count to the next one's
local FILL = 0.65                    -- a count's way, and the light's with it
local HOLD, FADE = 0.35, 0.6         -- the light on a slot that stays locked: it stays, and goes out
local LOCKS, ALL_LOCKS = 0.3, 1.5    -- from one lock to the next: less with many, so all start within ALL_LOCKS
-- An unlock, from the moment its lock wakes:
local WAKE = 0.3                     -- dark to lit
local TURN_AT, TURN = 0.1, 0.45      -- the quarter turn
local WIPE_AT, WIPE = 0.5, 0.65      -- the light's way over the card
local DONE = 1.65

-- --- the light on a slot's card --------------------------------------------------------------------------------------

local GOLD = { 1, 0.8, 0.42 }

local function SlotSize(frame)
    local width, height = frame:GetWidth(), frame:GetHeight()
    return width and width > 10 and width or 219, height and height > 10 and height or 126
end

local function Light(parent, layer, file)
    local texture = parent:CreateTexture(nil, layer)
    texture:SetTexture(MEDIA .. (file or "CaseGlow"))
    texture:SetBlendMode("ADD")
    texture:SetVertexColor(GOLD[1], GOLD[2], GOLD[3])
    texture:SetAlpha(0)
    return texture
end

-- A gold line on the card's very edge, and a warm light within its shape. Blizzard's card has its corners cut
-- off, and so have the gates, which show it; a skin's own card (UI.SkinCard) is a plain square. The line has a
-- picture for each, MARGIN larger than the card on every side; it runs `x` and `y` inside the card's sides,
-- its corners cut by `cut`.
local MARGIN = 12
local SOFT = 16 -- how long the line takes to end where it's lit only part of the way
local CUT = { file = "VaultCardGlow", x = 2.2, y = 2.4, cut = 10.5 }
local SQUARE = { file = "VaultCardGlowSquare", x = 0.5, y = 0.5, cut = 0 }

-- Blizzard's card, as a mask over the slot.
local function CardMask(parent, activityFrame)
    local mask = parent:CreateMaskTexture()
    mask:SetTexture(MEDIA .. "VaultCardMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(activityFrame)
    return mask
end

local function MakeCardLight(activityFrame, shape)
    local light = CreateFrame("Frame", nil, activityFrame)
    light:EnableMouse(false)
    light.shape = shape
    light.warmth = Utils.Pixel(light, "ARTWORK", 0.72, 0.5, 0.17, 1)
    light.warmth:SetBlendMode("ADD")
    light.warmth:SetAllPoints(light)
    if shape == CUT then
        light.warmth:AddMaskTexture(CardMask(light, activityFrame))
    end
    local edge = CreateFrame("Frame", nil, light)
    edge:EnableMouse(false)
    edge:SetPoint("TOPLEFT", -MARGIN, MARGIN)
    edge:SetPoint("BOTTOMRIGHT", MARGIN, -MARGIN)
    -- the line as far as it's lit, and its end, which fades out
    for _, name in ipairs({ "line", "tip" }) do
        local piece = Light(edge, "OVERLAY", shape.file)
        piece:SetAlpha(1)
        edge[name] = piece
    end
    edge.line:SetPoint("TOPLEFT")
    edge.line:SetPoint("BOTTOMLEFT")
    edge.tip:SetPoint("TOPLEFT", edge.line, "TOPRIGHT")
    edge.tip:SetPoint("BOTTOMLEFT", edge.line, "BOTTOMRIGHT")
    if type(CreateColor) == "function" then
        pcall(edge.tip.SetGradient, edge.tip, "HORIZONTAL", CreateColor(GOLD[1], GOLD[2], GOLD[3], 1), CreateColor(GOLD[1], GOLD[2], GOLD[3], 0))
    end
    -- the lights on its two ends, while they move
    edge.over, edge.under = Light(edge, "OVERLAY"), Light(edge, "OVERLAY")
    edge.over:SetSize(22, 22)
    edge.under:SetSize(22, 22)
    light.edge = edge
    light:Hide()
    return light
end

-- The light for the card a slot shows: a skin's (`skin`), or Blizzard's and the gates' (nil).
local function CardLight(activityFrame, skin)
    local shape, card = skin and SQUARE or CUT, skin or activityFrame
    local lights = activityFrame.bgvLights
    if not lights then
        lights = {}
        activityFrame.bgvLights = lights
    end
    local light = lights[shape]
    if not light then
        light = MakeCardLight(activityFrame, shape)
        lights[shape] = light
    end
    if light.card ~= card then
        light.card = card
        light:ClearAllPoints()
        light:SetAllPoints(card)
    end
    light.width, light.height = SlotSize(card)
    local fx = Case.Ensure(activityFrame)
    if not fx.level then
        K.Levels(fx, false) -- a slot whose gates were never shown
    end
    light:SetFrameLevel(fx.level + 13)
    light.edge:SetFrameLevel(fx.level + 13)
    return light
end

-- `line` for the gold line, `warmth` for the light within: 0 to 1; none hides it.
local function SetLight(light, line, warmth)
    light:SetShown(line > 0.004 or warmth > 0.004)
    light.edge:SetAlpha(line)
    light.warmth:SetAlpha(warmth)
end

-- Lights the line as far as `part` of the card's width, from the left, or all the way round (1). `moving`: how
-- bright the lights on its ends are.
local function LayLine(light, part, moving)
    local edge, shape = light.edge, light.shape
    part = Clamp01(part)
    local whole = light.width + 2 * MARGIN
    local at = MARGIN + light.width * part
    local lit = part == 1 and whole or max(1, at - SOFT / 2)
    edge.line:SetWidth(lit)
    edge.line:SetTexCoord(0, lit / whole, 0, 1)
    edge.tip:SetShown(part < 1)
    if part < 1 then
        local till = at + SOFT / 2
        edge.tip:SetWidth(till - lit)
        edge.tip:SetTexCoord(lit / whole, till / whole, 0, 1)
    end
    edge.over:SetAlpha(moving)
    edge.under:SetAlpha(moving)
    if moving > 0 then
        -- along the card's top and bottom, and over its cut corners
        local halfWidth = light.width / 2 - shape.x
        local x = halfWidth * (2 * part - 1)
        local y = light.height / 2 - shape.y - max(0, abs(x) - halfWidth + shape.cut)
        edge.over:SetPoint("CENTER", edge, "CENTER", x, y)
        edge.under:SetPoint("CENTER", edge, "CENTER", x, -y)
    end
end

-- --- a slot unlocking ------------------------------------------------------------------------------------------------

-- Blizzard's locked card. The lock is part of its picture: its middle is this far from the card's bottom right
-- corner, by which Blizzard places it. The addon's own lock (Media\VaultLock) takes over from it there; on a
-- skin's card, in the middle, from the skin's padlock.
local LOCKED = "evergreen-weeklyrewards-reward-locked"
local LOCK_X, LOCK_Y = -151.75, 46.6
local LOCK_REACH = 30  -- from its middle to the bolts' ends, across
local SKIN_LOCK = 0.85 -- its size on a skin's card, clear of the text above
local PADLOCK = "Interface\\LFGFrame\\UI-LFG-ICON-LOCK"

-- One side of the light: a window onto a whole card, which stays in place while the window's edge moves.
local function MakeSide(over, activityFrame, edge)
    local side = CreateFrame("Frame", nil, over)
    side:EnableMouse(false)
    side:SetClipsChildren(true)
    side:SetPoint("TOP" .. edge, activityFrame, "TOP" .. edge, 0, 0)
    side:SetPoint("BOTTOM" .. edge, activityFrame, "BOTTOM" .. edge, 0, 0)
    local content = CreateFrame("Frame", nil, side)
    content:EnableMouse(false)
    content:SetAllPoints(activityFrame)
    side.card = content:CreateTexture(nil, "BACKGROUND")
    side.progress, side.reward = BGV.UI.NewCaption(content)
    side.content = content
    return side
end

-- A skin's own card on a locked slot, drawn over again for the card before the light: by now the skin shows an
-- unlocked one, which UI.lua has put away. EllesmereUI's is a dark picture (the half of it that it shows on a
-- locked slot), GW2 UI's a dark box; both with a thin edge and a padlock.
local function MakeSkinCard(content)
    local copy = CreateFrame("Frame", nil, content)
    copy:EnableMouse(false)
    copy.back = copy:CreateTexture(nil, "BACKGROUND", nil, 1)
    copy.back:SetAllPoints()
    copy.shade = Utils.Pixel(copy, "BORDER", 0, 0, 0, 1)
    copy.shade:SetAllPoints()
    copy.edges = {}
    for index, side in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local edge = Utils.Pixel(copy, "ARTWORK", 1, 1, 1, 1)
        edge:SetPoint(side[1])
        edge:SetPoint(side[2])
        if index <= 2 then
            edge:SetHeight(1)
        else
            edge:SetWidth(1)
        end
        copy.edges[index] = edge
    end
    copy.padlock = copy:CreateTexture(nil, "OVERLAY")
    return copy
end

local function DressSkinCard(side, activityFrame, card)
    local copy = side.skin
    if not card then
        if copy then
            copy:Hide()
        end
        return
    end
    if not copy then
        copy = MakeSkinCard(side.content)
        side.skin = copy
    end
    copy:ClearAllPoints()
    copy:SetAllPoints(card)
    copy:SetFrameLevel(side.content:GetFrameLevel())
    local picture = card._euiTileBg
    local atlas = type(picture) == "table" and type(picture.GetAtlas) == "function" and picture:GetAtlas() or nil
    copy.back:SetShown(atlas ~= nil)
    if atlas then
        copy.back:SetAtlas(atlas)
        copy.back:SetTexCoord(0, 1, 0, 0.5)
    end
    copy.shade:SetAlpha(atlas and 0.4 or 0.6)
    for _, edge in ipairs(copy.edges) do
        edge:SetAlpha(picture and 0.4 or 0.2)
    end
    local own = activityFrame.gwLock -- GW2 UI's
    own = type(own) == "table" and type(own.GetTexture) == "function" and own or nil
    copy.padlock:SetTexture(own and own:GetTexture() or PADLOCK)
    copy.padlock:SetDesaturated(own ~= nil)
    copy.padlock:SetSize(own and 34 or 28, own and 34 or 28)
    copy.padlock:SetPoint("CENTER", 0, own and -8 or -7)
    copy.bright = own and 0.5 or 1
    copy:Show()
end

local function MakeLock(parent)
    local lock = CreateFrame("Frame", nil, parent)
    lock:EnableMouse(false)
    lock:SetSize(80, 80)
    local function Part(file, sublevel, size)
        local texture = lock:CreateTexture(nil, "ARTWORK", nil, sublevel)
        texture:SetTexture(MEDIA .. file)
        texture:SetPoint("CENTER")
        texture.size = size
        return texture
    end
    lock.body = Part("VaultLock", 1, 80)
    lock.plate = Part("VaultLockPlate", 2, 40)
    lock.key = Part("VaultLockKey", 3, 40)
    lock.key:SetVertexColor(1, 0.84, 0.42)
    -- a glow behind it, and the keyhole's own light on it
    lock.glow, lock.shine = Light(lock, "BACKGROUND"), Light(lock, "OVERLAY")
    lock.glow:SetPoint("CENTER")
    lock.shine:SetPoint("CENTER")
    lock.shine:SetSize(34, 34)
    return lock
end

-- The metal at `awake`: from a locked slot's, dark and grey, to `bright` of the emblem's.
local function SetMetal(part, awake, grow, bright)
    part:SetSize(part.size * grow, part.size * grow)
    part:SetVertexColor(0.41 + (0.96 * bright - 0.41) * awake, 0.4 + (0.94 * bright - 0.4) * awake,
        0.39 + (0.91 * bright - 0.39) * awake)
    part:SetDesaturation(0.8 * (1 - awake))
end

-- The lock: how awake it is (0: grey and dark, as on a locked slot; 1: as bright as the window's emblem), how
-- much of its quarter turn is done, how far it has come loose (1: gone).
local function SetLock(lock, awake, turn, loose, alpha, size)
    local grow = size * (1 + 0.25 * loose)
    SetMetal(lock.body, awake, grow, 1)
    SetMetal(lock.plate, awake, grow, 0.84) -- a little darker, for the lit keyhole to show on it
    lock.key:SetSize(lock.key.size * grow, lock.key.size * grow)
    lock.plate:SetRotation(-turn * pi / 2)
    lock.key:SetRotation(-turn * pi / 2)
    lock.key:SetAlpha(awake)
    lock.glow:SetSize((70 + 60 * awake) * size, (70 + 60 * awake) * size)
    lock.glow:SetAlpha(0.6 * awake)
    lock.shine:SetAlpha(0.45 * awake)
    lock:SetAlpha(alpha)
end

local function MakeOverlay(activityFrame)
    local over = CreateFrame("Frame", nil, activityFrame)
    over:SetAllPoints(activityFrame)
    over:EnableMouse(false)
    over.before = MakeSide(over, activityFrame, "RIGHT")
    over.after = MakeSide(over, activityFrame, "LEFT")
    over.before.card:SetPoint("BOTTOMRIGHT", activityFrame, "BOTTOMRIGHT", 0, 0)
    over.after.card:SetAllPoints(activityFrame)
    over.lock = MakeLock(over)
    -- the light on the edge, a long glow behind it and a short one ahead, kept within the card's shape
    local light = CreateFrame("Frame", nil, over)
    light:EnableMouse(false)
    light:SetAllPoints(activityFrame)
    local mask = CardMask(light, activityFrame)
    over.trail, over.head = Light(light, "ARTWORK"), Light(light, "ARTWORK")
    over.trail:SetTexCoord(0, 0.5, 0.49, 0.51)
    over.head:SetTexCoord(0.5, 1, 0.49, 0.51)
    over.trail:AddMaskTexture(mask)
    over.head:AddMaskTexture(mask)
    over.light = light
    over:Hide()
    return over
end

-- One side's text, as UI.Apply writes it on a slot.
local function Write(side, progress, detail, activityFrame, locked)
    side.progress:SetText(progress)
    side.reward:SetText(detail or "")
    side.reward:SetShown(detail ~= nil)
    BGV.UI.LayCaption(side.progress, side.reward, activityFrame, locked)
end

-- What the slot shows once it's open behind the light, and before it a locked one's text: the count, which
-- SayCount moves on, and a raid's kills.
local kills = {}

local function Caption(change)
    local slot, over = change.frame.bgvSlot, change.over
    Write(over.after, BGV.GreatVault.ProgressText(slot), BGV.GreatVault.DetailText(slot), change.frame, false)
    kills.killSummary = slot.killSummary
    Write(over.before, BGV.GreatVault.ProgressText(slot), BGV.GreatVault.DetailText(kills), change.frame, true)
    change.count = nil
end

-- The light, and the overlay, for the card the slot has now: Blizzard's own, or a skin's.
local function Dress(change)
    local activityFrame, over = change.frame, change.over
    local skin = BGV.UI.SkinCard(activityFrame)
    local light = CardLight(activityFrame, skin)
    if change.light and change.light ~= light then
        SetLight(change.light, 0, 0)
    end
    change.light, change.skin = light, skin
    if not over then
        return
    end
    over.before.card:SetShown(not skin)
    if not skin then
        over.before.card:SetAtlas(LOCKED, true)
    end
    DressSkinCard(over.before, activityFrame, skin)
    over.after.card:SetAtlas(Case.FaceAtlas(activityFrame))
    over.lock:ClearAllPoints()
    if skin then
        over.lock:SetPoint("CENTER", activityFrame, "CENTER", 0, -7)
        change.lockX, change.lockY = change.width / 2, change.height / 2 - 7
    else
        over.lock:SetPoint("CENTER", activityFrame, "BOTTOMRIGHT", LOCK_X, LOCK_Y)
        change.lockX, change.lockY = change.width + LOCK_X, LOCK_Y
    end
    -- ahead of the light's edge, only as high as the card it lies on
    change.inset = skin and max(0, (change.height - light.height) / 2) or 0
    over.head:SetSize(12, change.height - 2 * change.inset)
end

-- Sparks from the lock as it comes loose.
local function Burst(change)
    local fx = change.frame.bgvFX
    local x, y = change.lockX - change.width / 2, change.lockY - change.height / 2
    for index = 1, 22 do
        local angle = 2 * pi * (index + Random(-0.6, 0.6)) / 22
        local speed, start = Random(35, 165), Random(5, 24)
        local p = K.Spawn(fx, "sparkle", x + start * cos(angle), y + start * sin(angle), speed * cos(angle), speed * sin(angle),
            Random(0.35, 0.8), Random(5, 12))
        if p then
            p.drag, p.g, p.grow, p.spin = 0.93, -70, -0.5, Random(-4, 4)
            p.texture:SetVertexColor(1, 0.86, 0.55)
        end
    end
end

-- The unlock, `at` seconds after its lock starts to wake (before that, the lock is still Blizzard's, or the
-- skin's). Returns how bright the line round the open card is.
local function Unlock(change, at, dt)
    local over, width = change.over, change.width
    local edge = width * EaseInOut((at - WIPE_AT) / WIPE)
    over.before:SetShown(width - edge > 1)
    over.before:SetWidth(max(1, width - edge))
    over.after:SetShown(edge > 1)
    over.after:SetWidth(max(1, edge))
    local bright = edge > 0 and edge < width and 0.8 * min(1, edge / 24, (width - edge) / 24) or 0
    over.trail:SetAlpha(bright)
    over.head:SetAlpha(bright)
    if bright > 0 then
        over.trail:SetPoint("TOPRIGHT", change.frame, "TOPLEFT", edge, 0)
        over.head:SetPoint("TOPLEFT", change.frame, "TOPLEFT", edge, -change.inset)
    end
    -- it comes loose as the light goes over it
    local loose = Clamp01((edge - change.lockX + LOCK_REACH) / (2 * LOCK_REACH))
    local there = Clamp01(1 + at / 0.15)
    local alpha = there * (1 - loose)
    over.lock:SetShown(alpha > 0)
    if alpha > 0 then
        SetLock(over.lock, Clamp01(at / WAKE), EaseOutBack((at - TURN_AT) / TURN, 1.6), loose, alpha, change.skin and SKIN_LOCK or 1)
    end
    if change.skin then
        over.before.skin.padlock:SetAlpha(over.before.skin.bright * (1 - there))
    end
    if loose > 0.25 and not change.burst then
        change.burst = true
        Burst(change)
    end
    K.UpdateParticles(change.frame.bgvFX, dt)
    local open = at - WIPE_AT - WIPE + 0.12
    return open > 0 and 0.8 * min(1, open / 0.12) * exp(-3 * max(0, open - 0.12)) * Clamp01((DONE - at) / 0.3) or 0
end

-- --- a change, from start to finish ---------------------------------------------------------------------------------

local playing = {} -- the changes on screen
local driver = CreateFrame("Frame")
local opened       -- when the window opened
local record, week -- what it last showed of each slot, and the week that's part of (Characters.Shown)
local Drive

-- The count on its way.
local line = {}

local function SayCount(change, count)
    if change.count ~= count then
        change.count = count
        local slot = change.frame.bgvSlot
        line.progress, line.threshold, line.unit = count, slot.threshold, slot.unit
        local text = change.over and change.over.before.progress or change.frame.bgvProgress
        text:SetText(BGV.GreatVault.ProgressText(line))
    end
end

-- One frame of a change. Returns whether it's over.
local function Step(change, dt)
    change.at = change.at + dt
    local at = change.at
    local way = EaseInOut(at / FILL)
    local value = change.from + (change.to - change.from) * way
    SayCount(change, floor(value + 0.5))
    -- the light on the card's edge: it comes up at what the window last showed, runs on with the count, and goes
    -- out, on a slot that unlocks as its lock takes it over
    local since = change.over and at - max(change.lockAt, FILL + 0.1)
    local left = Clamp01(since and 1 - since / WAKE or 1 - (at - FILL - HOLD) / FADE)
    local bright = 0.9 * left * Clamp01((at + change.wait) / 0.3)
    if bright > 0 then
        LayLine(change.light, value / change.threshold, at > 0 and at < FILL and 0.9 * sin(pi * way) or 0)
    end
    if not since then
        SetLight(change.light, bright, 0)
        return at >= FILL + HOLD + FADE
    end
    -- and once it's open, a line all the way round it, on the gates' own card
    local flash = Unlock(change, since, dt)
    if flash > 0 and not change.flashed then
        change.flashed = true
        LayLine(change.shine, 1, 0)
    end
    if change.shine == change.light then
        SetLight(change.light, max(bright, flash), 0)
    else
        SetLight(change.light, bright, 0)
        SetLight(change.shine, flash, 0)
    end
    return since >= DONE
end

-- Gives a slot back to UI.lua once its change has ended, played to its end or not; one that was seen isn't
-- played again.
local function GiveBack(change, seen)
    local activityFrame = change.frame
    local slot = activityFrame.bgvSlot
    change.playing = false
    if seen and slot then
        local key = BGV.Characters.SlotKey(slot)
        record[key] = max(record[key] or 0, slot.progress)
    end
    if change.light then
        SetLight(change.light, 0, 0)
    end
    if change.shine then
        SetLight(change.shine, 0, 0)
    end
    if change.over then
        change.over:Hide()
        change.over = nil
        BGV.UI.Settle(activityFrame)
    elseif slot then
        activityFrame.bgvProgress:SetText(BGV.GreatVault.ProgressText(slot))
    end
end

-- One slot's trouble never holds up the others.
local function Finish(change, seen)
    local ok, err = pcall(GiveBack, change, seen)
    if not ok then
        Utils.NoteError("vault changes", err)
    end
end

local function Stop(activityFrame, seen)
    local change = activityFrame.bgvChange
    if not (change and change.playing) then
        return
    end
    for index = #playing, 1, -1 do
        if playing[index] == change then
            table.remove(playing, index)
        end
    end
    Finish(change, seen)
end

-- --- all nine slots ---------------------------------------------------------------------------------------------------

-- The lights' run, from the emblem at the top down both sides to the middle of the bottom, in seconds; and
-- when the whole of it is over.
local RUN_AT, RUN, ROW, LIT_DONE = 0.3, 1.45, 0.07, 3.3
local TAIL, TAIL_STEP = 18, 6.5 -- the glows behind each light, and how far apart
-- The window's emblem: the slots' lock again, larger, its middle this far from its picture's.
local EMBLEM, EMBLEM_SIZE, EMBLEM_X, EMBLEM_Y = "evergreen-weeklyrewards-frame-topdecor", 1.495, -5.8, -1.4
local FRAME = "evergreen-weeklyrewards-frame"

-- Its frame and textures, once made; `due` while it waits its turn, `at` while it plays, `full` when it's
-- for nine unlocked slots and `asked` when it's only for a look (/bgv replay).
local all = {}

-- Blizzard's own art, where no skin has taken it away.
local function Blizzards(vault, name, atlas)
    local container = vault.BorderContainer
    local art = type(container) == "table" and container[name]
    if type(art) ~= "table" or type(art.GetAtlas) ~= "function" or art:GetAtlas() ~= atlas then
        return nil
    end
    return art:IsVisible() and (art:GetAlpha() or 0) > 0.5 and (container:GetAlpha() or 0) > 0.5 and art or nil
end

local function MakeAll(vault)
    local frame = CreateFrame("Frame", nil, vault)
    frame:EnableMouse(false)
    frame:SetAllPoints(vault)
    all.frame = frame
    all.lights = {}
    for side = 1, 2 do
        local light = {}
        for index = 0, TAIL do
            local glow = Light(frame, "OVERLAY")
            local size = index == 0 and 36 or 19 - 12 * index / TAIL
            glow:SetSize(size, size)
            light[index] = glow
        end
        all.lights[side] = light
    end
    all.plate = frame:CreateTexture(nil, "ARTWORK", nil, 1)
    all.plate:SetTexture(MEDIA .. "VaultLockPlate")
    all.plate:SetVertexColor(0.95, 0.95, 0.95)
    all.key = frame:CreateTexture(nil, "ARTWORK", nil, 2)
    all.key:SetTexture(MEDIA .. "VaultLockKey")
    all.key:SetVertexColor(1, 0.84, 0.42)
    for _, part in ipairs({ all.plate, all.key }) do
        part:SetSize(40 * EMBLEM_SIZE, 40 * EMBLEM_SIZE)
    end
    all.top, all.bottom = Light(frame, "OVERLAY"), Light(frame, "OVERLAY")
    all.top:SetSize(170, 170)
    all.bottom:SetSize(150, 150)
end

-- The way the lights take: along the middle of the window's frame, or the window's edge with a skin's.
local CORNER = 16

local function LayPath(vault)
    local side, top, bottom = 10, 8, 8
    if Blizzards(vault, "Border", FRAME) then
        side, top, bottom = 17, 16, 16
    end
    all.half = vault:GetWidth() / 2 - side
    all.topY, all.bottomY = -top, bottom - vault:GetHeight()
    all.across = all.half - CORNER
    all.down = all.topY - all.bottomY - 2 * CORNER
    all.arc = CORNER * pi / 2
    all.length = 2 * (all.across + all.arc) + all.down
end

-- The place `far` along it: from the middle, and from the top.
local function Place(far)
    if far < all.across then
        return far, all.topY
    end
    far = far - all.across
    if far < all.arc then
        local turn = far / CORNER
        return all.across + CORNER * sin(turn), all.topY - CORNER * (1 - cos(turn))
    end
    far = far - all.arc
    if far < all.down then
        return all.half, all.topY - CORNER - far
    end
    far = far - all.down
    if far < all.arc then
        local turn = far / CORNER
        return all.across + CORNER * cos(turn), all.bottomY + CORNER * (1 - sin(turn))
    end
    return all.across - (far - all.arc), all.bottomY
end

-- When the lights are level with something `below` the window's top (a negative number), in seconds.
local function TimeAt(below)
    local part = Clamp01((all.across + all.arc + all.topY - CORNER - below) / all.length)
    return RUN_AT + RUN * (part < 0.5 and math.sqrt(part / 2) or 1 - math.sqrt((1 - part) / 2))
end

local function BeginAll(vault)
    if not all.frame then
        MakeAll(vault)
    end
    all.due, all.at = nil, 0
    local frame = all.frame
    local border = type(vault.BorderContainer) == "table" and vault.BorderContainer:GetFrameLevel() or vault:GetFrameLevel()
    frame:SetFrameLevel(border + 5)
    LayPath(vault)
    all.bottom:SetPoint("CENTER", vault, "TOP", 0, all.bottomY)
    local emblem = Blizzards(vault, "TopDecor", EMBLEM)
    all.plate:SetShown(emblem ~= nil)
    all.key:SetShown(emblem ~= nil)
    all.from = emblem and 36 or 0 -- the lights come out from behind the emblem
    for _, part in ipairs({ all.plate, all.key, all.top }) do
        part:ClearAllPoints()
        if emblem then
            part:SetPoint("CENTER", emblem, "CENTER", EMBLEM_X, EMBLEM_Y)
        else
            part:SetPoint("CENTER", vault, "TOP", 0, all.topY)
        end
    end
    -- each slot, and when the lights pass it
    all.slots = {}
    local above = vault:GetTop() or 0
    for _, activityFrame in ipairs(vault.Activities) do
        local slot = activityFrame.bgvSlot
        if slot then
            -- an unlocked slot has its gates, Blizzard's card; a locked one (a replay's) may have a skin's
            local light = CardLight(activityFrame, not slot.unlocked and BGV.UI.SkinCard(activityFrame) or nil)
            LayLine(light, 1, 0)
            local _, middle = activityFrame:GetCenter()
            all.slots[#all.slots + 1] = { light = light, at = TimeAt((middle or above) - above) + ROW * ((slot.index or 1) - 1) }
        end
    end
    frame:Show()
end

local function StepAll(dt)
    all.at = all.at + dt
    local at = all.at
    -- the emblem's lock turns all the way round, its keyhole lit
    local lit = Clamp01(at / 0.25) * Clamp01((1.5 - at) / 0.45)
    local turn = -2 * pi * EaseInOut((at - 0.05) / 1)
    all.plate:SetRotation(turn)
    all.key:SetRotation(turn)
    all.plate:SetAlpha(Clamp01(at / 0.12) * Clamp01((1.35 - at) / 0.25))
    all.key:SetAlpha(lit)
    all.top:SetAlpha(0.26 * lit)
    -- the lights, each with its tail
    local run = Clamp01((at - RUN_AT) / RUN)
    local far = all.length * (run < 0.5 and 2 * run * run or 1 - 2 * (1 - run) * (1 - run))
    local left = Clamp01((RUN_AT + RUN + 0.12 - at) / 0.12)
    for side, light in ipairs(all.lights) do
        for index = 0, TAIL do
            local glow, back = light[index], far - index * TAIL_STEP
            local alpha = run > 0 and left * Clamp01((back - all.from) / 30) * (index == 0 and 1 or 0.75 * (1 - index / (TAIL + 1))) or 0
            glow:SetAlpha(alpha)
            if alpha > 0 then
                local x, y = Place(back)
                glow:SetPoint("CENTER", all.frame, "TOP", side == 1 and x or -x, y)
            end
        end
    end
    local met = at - RUN_AT - RUN
    all.bottom:SetAlpha(met > -0.08 and 0.9 * Clamp01((met + 0.08) / 0.08) * exp(-3 * max(0, met)) or 0)
    -- every row as they pass it
    for _, slot in ipairs(all.slots) do
        local since = at - slot.at
        local glow = since > 0 and min(1, since / 0.1) * exp(-2.4 * max(0, since - 0.1)) * Clamp01((LIT_DONE - at) / 0.4) or 0
        SetLight(slot.light, 0.95 * glow, 0.42 * glow)
    end
    return at >= LIT_DONE
end

local function EndAll(seen)
    all.due = nil
    if all.at then
        all.at = nil
        if all.frame then
            all.frame:Hide()
        end
        for _, slot in ipairs(all.slots or {}) do
            SetLight(slot.light, 0, 0)
        end
        if seen then
            all.asked = nil
            week.lit = all.full or week.lit
        end
    end
end

-- --- the clock -----------------------------------------------------------------------------------------------------------

function Drive(_, elapsed)
    local dt = min(elapsed or 0, 0.1)
    for index = #playing, 1, -1 do
        local change = playing[index]
        local ok, over = pcall(Step, change, dt)
        if not ok then
            -- one that fails ends, rather than failing every frame
            Utils.NoteError("vault changes", over)
            over = true
        end
        if over then
            table.remove(playing, index)
            Finish(change, true)
        end
    end
    if #playing == 0 and (all.at or all.due) then
        local ok, over
        if all.at then
            ok, over = pcall(StepAll, dt)
        elseif opened and GetTime() - opened >= OPENED then
            ok, over = pcall(BeginAll, WeeklyRewardsFrame)
            over = not ok and over or false
        else
            return
        end
        if not ok then
            Utils.NoteError("vault changes", over)
            all.at = all.at or 0
        end
        if over then
            EndAll(true)
        end
    end
    if #playing == 0 and not all.at and not all.due then
        driver:SetScript("OnUpdate", nil)
    end
end

-- Starts one, `wait` seconds from now: the slot goes back to what the window last showed of it, at once.
local function Begin(activityFrame, slot, from, wait, lockAt)
    local change = activityFrame.bgvChange
    if not change then
        change = { frame = activityFrame }
        activityFrame.bgvChange = change
    end
    change.from, change.to, change.threshold = from, slot.progress, slot.threshold
    change.at, change.wait, change.count, change.playing = -wait, wait, nil, true
    change.burst, change.flashed = false, false
    change.width, change.height = SlotSize(activityFrame)
    change.over, change.light, change.shine = nil, nil, nil
    if lockAt then
        change.lockAt = lockAt
        -- the slot's own face, gates and text step back while the overlay shows it
        local over = activityFrame.bgvUnlock
        if not over then
            over = MakeOverlay(activityFrame)
            activityFrame.bgvUnlock = over
        end
        change.over, change.shine = over, CardLight(activityFrame)
        Case.Stop(activityFrame)
        local fx = Case.Ensure(activityFrame)
        K.Levels(fx, false)
        activityFrame.bgvText:Hide()
        over:SetFrameLevel(fx.level + 10)
        for _, side in ipairs({ over.before, over.after }) do
            side:SetFrameLevel(fx.level + 10)
            side.content:SetFrameLevel(fx.level + 10)
        end
        over.lock:SetFrameLevel(fx.level + 12)
        over.light:SetFrameLevel(fx.level + 13)
        over.trail:SetSize(46, change.height)
        over.before.progress:SetTextColor(0.95, 0.95, 0.95)
        over.after.progress:SetTextColor(0.2, 1, 0.2)
        Dress(change)
        Caption(change)
        over:Show()
    else
        Dress(change)
    end
    playing[#playing + 1] = change
    Step(change, 0)
end

-- --- what UI.lua calls ------------------------------------------------------------------------------------------------

-- Whether the slot is unlocking on screen: it's the overlay's until that ends.
function Changes.Owns(activityFrame)
    local change = activityFrame and activityFrame.bgvChange
    return change ~= nil and change.playing == true and change.over ~= nil
end

-- The slot was laid out: what plays on it goes on with the slot's new numbers, and the card it has now.
function Changes.Layout(activityFrame, slot)
    local change = activityFrame.bgvChange
    if not (change and change.playing) then
        return
    end
    if not change.over and slot.progress > change.to then
        -- more came in while its count was going up: Play goes on from the one on screen, to an unlock maybe
        record[BGV.Characters.SlotKey(slot)] = change.count
        Stop(activityFrame, false)
        return
    end
    change.count = nil
    Dress(change)
    if change.over then
        activityFrame.bgvText:Hide()
        Caption(change)
    end
    Step(change, 0)
end

-- The slot isn't the addon's any more: what plays on it ends, unseen.
function Changes.Clear(activityFrame)
    Stop(activityFrame, false)
end

-- The window closed: what hasn't played to its end plays again the next time.
function Changes.Shut()
    opened = nil
    for index = #playing, 1, -1 do
        Stop(playing[index].frame, false)
    end
    EndAll(false)
    driver:SetScript("OnUpdate", nil)
end

-- Plays the week from its start once more, and the lights of nine unlocked slots with it, for a look: now if
-- the window is open, or when it opens next. Returns whether it plays now.
function Changes.Replay()
    BGV.Characters.ForgetShown()
    local vault = WeeklyRewardsFrame
    local shows = vault ~= nil and vault:IsShown()
    if shows then
        Changes.Shut()
    end
    all.asked = true
    if shows then
        BGV.UI.RefreshOpenFrame()
    end
    return #playing > 0 or all.due == true
end

-- After the window has been laid out, as it opens or on an update: plays what is new since it last showed
-- each slot. Not under Blizzard's box over rewards from an earlier week, which dims the slots.
function Changes.Play(vault)
    if not vault or not vault:IsShown() or not Utils.ProgressWeek() then
        return
    end
    opened = opened or GetTime()
    local box = vault.Overlay
    if type(box) == "table" and type(box.IsShown) == "function" and box:IsShown() then
        return
    end
    local shown, current = BGV.Characters.Shown()
    if not shown then
        return
    end
    record, week = shown, current
    local plays = not Utils.AnimationsOff() and not (BetterGreatVaultDB and BetterGreatVaultDB.playChanges == false)
    local found, slots, open, locks = {}, 0, 0, 0
    for _, activityFrame in ipairs(type(vault.Activities) == "table" and vault.Activities or {}) do
        local slot = activityFrame.bgvSlot
        local key = slot and activityFrame:IsShown() and BGV.Characters.SlotKey(slot)
        if key then
            slots, open = slots + 1, open + (slot.unlocked and 1 or 0)
            local from = shown[key] or 0
            if not plays then
                Stop(activityFrame, true)
                shown[key] = max(from, slot.progress)
            elseif slot.progress > from and not (activityFrame.bgvChange and activityFrame.bgvChange.playing) then
                if from >= slot.threshold then
                    shown[key] = slot.progress -- unlocked then and now
                else
                    found[#found + 1] = { activityFrame, slot, from }
                    locks = locks + (slot.unlocked and 1 or 0)
                end
            end
        end
    end
    all.full = slots >= 9 and open == slots or nil
    if plays then
        all.due = (all.asked or all.full and not week.lit) and not all.at or nil
    else
        week.lit = all.full or week.lit
        EndAll(true)
        all.asked = nil
    end
    if #found == 0 and not all.due then
        return
    end
    local wait = max(LIVE, opened + OPENED - GetTime())
    local apart, lock = min(LOCKS, ALL_LOCKS / max(1, locks - 1)), 0
    for index, new in ipairs(found) do
        local activityFrame, slot, from = new[1], new[2], new[3]
        local start = wait + (index - 1) * APART
        local lockAt
        if slot.unlocked then
            lockAt = max(FILL + 0.1, wait + FILL + 0.1 + lock * apart - start)
            lock = lock + 1
        end
        local ok, err = pcall(Begin, activityFrame, slot, from, start, lockAt)
        if not ok then
            Utils.NoteError("vault changes", err)
            Stop(activityFrame, true)
        end
    end
    Utils.Script(driver, "OnUpdate", Drive)
end
