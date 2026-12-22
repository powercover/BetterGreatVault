local addonName, BGV = ...

BGV.Minimap = {}

local Utils = BGV.Utils
local L = BGV.L
local MEDIA = "Interface\\AddOns\\BetterGreatVault\\Media\\"
-- How far outside the minimap's edge the button's center sits. LibDBIcon-1.0, which most addons'
-- minimap buttons use, places them the same way, so ours lines up with theirs.
local EDGE_OFFSET = 5
-- Before the minimap has a size (early in loading): the old minimap's edge.
local FALLBACK_RADIUS = 80
local DEFAULT_ANGLE = 220

-- Which quarters of the minimap are round (GetMinimapShape, set by minimap addons): right-bottom,
-- left-bottom, right-top, left-top. In a square quarter the button follows the edges instead.
local MINIMAP_SHAPES = {
    ["ROUND"] = { true, true, true, true },
    ["SQUARE"] = { false, false, false, false },
    ["CORNER-TOPLEFT"] = { false, false, false, true },
    ["CORNER-TOPRIGHT"] = { false, false, true, false },
    ["CORNER-BOTTOMLEFT"] = { false, true, false, false },
    ["CORNER-BOTTOMRIGHT"] = { true, false, false, false },
    ["SIDE-LEFT"] = { false, true, false, true },
    ["SIDE-RIGHT"] = { true, false, true, false },
    ["SIDE-TOP"] = { false, false, true, true },
    ["SIDE-BOTTOM"] = { true, true, false, false },
    ["TRICORNER-TOPLEFT"] = { false, true, true, true },
    ["TRICORNER-TOPRIGHT"] = { true, false, true, true },
    ["TRICORNER-BOTTOMLEFT"] = { true, true, false, true },
    ["TRICORNER-BOTTOMRIGHT"] = { true, true, true, false },
}

local function ShowMinimap()
    return not BetterGreatVaultDB or BetterGreatVaultDB.showMinimap ~= false
end

local function Independent()
    return BetterGreatVaultDB and BetterGreatVaultDB.independentMinimap == true
end

local function Fading()
    return BetterGreatVaultDB and BetterGreatVaultDB.fadeMinimap == true
end

local function PopupOnHover()
    return not BetterGreatVaultDB or BetterGreatVaultDB.minimapPopup ~= false
end

-- The popup's grid of this week's slots (settings).
local function PopupWeek()
    return not BetterGreatVaultDB or BetterGreatVaultDB.popupWeek ~= false
end

-- The popup's next step: what to run to unlock a slot or raise a reward (settings).
local function PopupNext()
    return not BetterGreatVaultDB or BetterGreatVaultDB.popupNext ~= false
end

local function PopupAlts()
    return not BetterGreatVaultDB or BetterGreatVaultDB.popupAlts ~= false
end

local function LoadVaultUI()
    BGV.Utils.LoadAddon("Blizzard_WeeklyRewards")
end

local function VaultShown()
    return WeeklyRewardsFrame and type(WeeklyRewardsFrame.IsShown) == "function" and WeeklyRewardsFrame:IsShown()
end

function BGV.Minimap.ShowVault()
    LoadVaultUI()
    if VaultShown() then
        return
    end
    if type(WeeklyRewards_Show) == "function" then
        WeeklyRewards_Show()
    elseif WeeklyRewardsFrame and type(WeeklyRewardsFrame.Show) == "function" then
        WeeklyRewardsFrame:Show()
    end
end

function BGV.Minimap.ToggleVault()
    LoadVaultUI()
    if VaultShown() then
        WeeklyRewardsFrame:Hide()
        return
    end
    BGV.Minimap.ShowVault()
end

function BGV.Minimap.ToggleSettings()
    if BGV.Settings and type(BGV.Settings.Toggle) == "function" then
        BGV.Settings.Toggle()
    end
end

local button = CreateFrame("Button", "BetterGreatVaultMinimapButton", Minimap)
button:SetSize(32, 32)
button:SetFrameStrata("MEDIUM")
button:SetFrameLevel(8)
button:RegisterForClicks("AnyUp")
button:RegisterForDrag("LeftButton")
button:Hide()

-- "Unaffected by other addons" (settings) moves the button into a frame of its own: minimap button
-- addons gather the minimap's children, not this. It follows the minimap's visibility and scale.
local container = CreateFrame("Frame", nil, UIParent)
container:SetSize(1, 1)
container:SetPoint("CENTER", Minimap, "CENTER")
container:SetShown(Minimap:IsShown())
Utils.AddScript(Minimap, "OnShow", function()
    container:Show()
end)
Utils.AddScript(Minimap, "OnHide", function()
    container:Hide()
end)

-- The vault door emblem in layers: the rim and door, the handle (turns a quarter on hover, like
-- unlocking), the gem, the gem's pulse (rewards waiting to be claimed), and a glow behind it in
-- the accent color (hover). The rim is the button's icon; every other layer is anchored to it, so
-- they stay together when a minimap button skin (e.g. EllesmereUI's) re-anchors or crops the icon.
local function Layer(file, drawLayer, sublevel)
    local texture = button:CreateTexture(nil, drawLayer, nil, sublevel)
    texture:SetTexture(MEDIA .. file)
    return texture
end

local base = Layer("MinimapBase", "ARTWORK", 0)
base:SetAllPoints(button)
button.icon = base

local function Around(texture, inset)
    texture:SetPoint("TOPLEFT", base, "TOPLEFT", -inset, inset)
    texture:SetPoint("BOTTOMRIGHT", base, "BOTTOMRIGHT", inset, -inset)
    return texture
end

local wheel = Around(Layer("MinimapWheel", "ARTWORK", 1), 0)
local gem = Around(Layer("MinimapGem", "OVERLAY", 0), 0)
local gemPulse = Around(Layer("MinimapGem", "OVERLAY", 1), 3)
gemPulse:SetBlendMode("ADD")
gemPulse:SetAlpha(0)
local glow = Around(Layer("MinimapGlow", "BACKGROUND", 0), 20)
glow:SetBlendMode("ADD")
glow:SetAlpha(0)

-- Pressed: the emblem darkens a little. (Colors only: moving the layers would undo a skin's layout.)
local function Press(down)
    local shade = down and 0.72 or 1
    for _, texture in ipairs({ base, wheel, gem }) do
        texture:SetVertexColor(shade, shade, shade)
    end
end

Utils.Script(button, "OnMouseDown", function()
    Press(true)
end)
Utils.Script(button, "OnMouseUp", function()
    Press(false)
end)

-- Rewards waiting in the vault: the gem pulses until they're claimed (RefreshAttention).
local pulse = gemPulse:CreateAnimationGroup()
pulse:SetLooping("BOUNCE")
local fade = pulse:CreateAnimation("Alpha")
fade:SetFromAlpha(0)
fade:SetToAlpha(0.9)
fade:SetDuration(1)
fade:SetSmoothing("IN_OUT")

-- A slot of the vault has unlocked: the handle makes one whole turn in the glow, and as it comes to rest
-- the gem flashes and a ring of light leaves the door. Nothing else: no sound, no message, no window.
local TURN_TIME, TURN_END = 1.2, 2.3
local TURN_REST = 1.15 -- the handle has slowed to a stop, all but
local RING_TIME = 0.7
-- at: seconds since the turn began, while it lasts; ring: its ring of light, made for the first one
local turn = {}

-- The turn's next moment. Returns how far round the handle is, and the glow with it.
local function StepTurn(elapsed)
    local at = math.min(turn.at + math.min(elapsed, 0.1), TURN_END)
    turn.at = at < TURN_END and at or nil
    local k = math.min(1, at / TURN_TIME)
    local round = k < 0.5 and 4 * k * k * k or 1 - (2 - 2 * k) ^ 3 / 2
    local rest = math.max(0, at - TURN_REST)
    local left = 1 - rest / (TURN_END - TURN_REST)
    -- while rewards wait, the gem keeps its own pulse
    if not pulse:IsPlaying() then
        gemPulse:SetAlpha(rest > 0 and left * left * left or 0)
    end
    local out = math.min(1, rest / RING_TIME)
    if rest > 0 then
        Around(turn.ring, -2 + 14 * (1 - (1 - out) ^ 3))
    end
    turn.ring:SetAlpha(rest > 0 and 1 - out or 0)
    return 360 * round, 0.85 * math.min(1, at / 0.4) * left
end

local function StopTurn()
    if turn.at then
        turn.at = nil
        turn.ring:SetAlpha(0)
        if not pulse:IsPlaying() then
            gemPulse:SetAlpha(0)
        end
    end
end

-- Hover: the handle eases a quarter turn and the glow fades in, and back on leave. With fading on, the
-- button's alpha eases the same way. Driven by an OnUpdate that only runs while something is still
-- moving, a turn included.
local motion = { angle = 0, target = 0, glow = 0, glowTarget = 0, alpha = 1, alphaTarget = 1, fading = false }
local animator = CreateFrame("Frame", nil, button)

local function Step(_, elapsed)
    motion.angle = motion.angle + (motion.target - motion.angle) * math.min(1, elapsed * 9)
    motion.glow = motion.glow + (motion.glowTarget - motion.glow) * math.min(1, elapsed * 12)
    motion.alpha = motion.alpha + (motion.alphaTarget - motion.alpha) * math.min(1, elapsed * 10)
    local round, shine = 0, 0
    if turn.at then
        round, shine = StepTurn(elapsed)
    end
    if math.abs(motion.target - motion.angle) < 0.2 and math.abs(motion.glowTarget - motion.glow) < 0.01
        and math.abs(motion.alphaTarget - motion.alpha) < 0.01 then
        motion.angle, motion.glow, motion.alpha = motion.target, motion.glowTarget, motion.alphaTarget
        if not turn.at then
            animator:SetScript("OnUpdate", nil)
        end
    end
    wheel:SetRotation(math.rad(motion.angle - round))
    glow:SetAlpha(math.max(motion.glow, shine))
    if motion.fading then
        button:SetAlpha(motion.alpha)
    end
end

local function AnimateTo(angle, glowAlpha, alpha)
    motion.target, motion.glowTarget = angle, glowAlpha
    if alpha then
        motion.alphaTarget = alpha
    end
    Utils.Script(animator, "OnUpdate", Step)
end

-- The glow, and the turn's ring, in the accent color.
local function PaintLight()
    local accent = Utils.AccentColor()
    glow:SetVertexColor(accent[1], accent[2], accent[3])
    if turn.ring then
        turn.ring:SetVertexColor(accent[1], accent[2], accent[3])
    end
end

-- Plays the turn, unless it's off (settings) or the button is out of sight: it isn't kept for later.
function BGV.Minimap.Turn()
    if (BetterGreatVaultDB and BetterGreatVaultDB.minimapTurn == false) or not button:IsVisible() then
        return
    end
    if not turn.ring then
        turn.ring = Around(Layer("CaseRing", "OVERLAY", 2), 0)
        turn.ring:SetBlendMode("ADD")
        turn.ring:SetAlpha(0)
    end
    PaintLight()
    turn.at = 0
    Utils.Script(animator, "OnUpdate", Step)
end

local function RewardsWaiting()
    return C_WeeklyRewards and type(C_WeeklyRewards.HasAvailableRewards) == "function"
        and C_WeeklyRewards.HasAvailableRewards() == true
end

function BGV.Minimap.RefreshAttention()
    if RewardsWaiting() then
        if not pulse:IsPlaying() then
            pulse:Play()
        end
    else
        pulse:Stop()
        gemPulse:SetAlpha(0)
    end
    if BGV.Minimap.UpdateFade then
        BGV.Minimap.UpdateFade()
    end
end

-- The button is ours to place while it sits on the minimap or in its own frame. A minimap button
-- addon can move it into a frame of its own (EllesmereUI's button group), which places it then.
local function OnMinimap()
    local parent = button:GetParent()
    return parent == Minimap or parent == container
end

local function Place()
    if not OnMinimap() then
        return
    end
    if button:GetParent() == container then
        -- The minimap's scale, so the button looks and sits as it would on the minimap.
        local scale = Minimap:GetEffectiveScale() / UIParent:GetEffectiveScale()
        if scale and scale > 0 then
            container:SetScale(scale)
        end
    end
    local angle = BetterGreatVaultDB and BetterGreatVaultDB.minimapAngle or DEFAULT_ANGLE
    local rad = math.rad(angle)
    local x, y = math.cos(rad), math.sin(rad)
    -- Just outside the minimap's edge, whatever its size (the old minimap was 140 wide, today's
    -- is about 198, and minimap addons resize it).
    local width, height = Minimap:GetWidth(), Minimap:GetHeight()
    local w = width and width > 0 and width / 2 + EDGE_OFFSET or FALLBACK_RADIUS
    local h = height and height > 0 and height / 2 + EDGE_OFFSET or FALLBACK_RADIUS
    local quarter = 1
    if x < 0 then
        quarter = quarter + 1
    end
    if y > 0 then
        quarter = quarter + 2
    end
    local shape = type(GetMinimapShape) == "function" and GetMinimapShape() or "ROUND"
    local round = MINIMAP_SHAPES[shape] or MINIMAP_SHAPES.ROUND
    if round[quarter] then
        x, y = x * w, y * h
    else
        x = math.max(-w, math.min(x * (math.sqrt(2 * w * w) - 10), w))
        y = math.max(-h, math.min(y * (math.sqrt(2 * h * h) - 10), h))
    end
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

-- A minimap addon resizing the minimap moves the edge.
Utils.AddScript(Minimap, "OnSizeChanged", function()
    Place()
end)

local placed = false
local hovered = false

-- The button's home: the minimap, or its own frame while unaffected by other addons. Taking it
-- back from a minimap button addon undoes that addon's size, anchors and locks where it can; its
-- other touches go with a reload.
local function Rehome()
    local parent = button:GetParent()
    local home
    if Independent() then
        home = parent ~= container and container or nil
    elseif parent == container then
        home = Minimap
    end
    if not home then
        return false
    end
    if button.SetFixedFrameStrata then
        button:SetFixedFrameStrata(false)
    end
    if button.SetFixedFrameLevel then
        button:SetFixedFrameLevel(false)
    end
    button:SetParent(home)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:SetSize(32, 32)
    button.icon:ClearAllPoints()
    button.icon:SetAllPoints(button)
    button.icon:SetTexCoord(0, 1, 0, 1)
    return true
end

-- Faded (settings): the button rests faint and shows fully while pointed at, or while rewards are
-- waiting. Only while it's ours: a minimap button addon sets its buttons' alpha itself.
local function RestAlpha()
    if RewardsWaiting() then
        return 1
    end
    return 0.25
end

local function UpdateFade()
    if Fading() and OnMinimap() then
        motion.fading = true
        AnimateTo(motion.target, motion.glowTarget, hovered and 1 or RestAlpha())
    elseif motion.fading then
        motion.fading = false
        motion.alpha, motion.alphaTarget = 1, 1
        button:SetAlpha(1)
    end
end

-- Shows or hides the button as the settings say. It's placed the first time it's shown, and
-- again with `reposition` (settings reset); turning it off and on leaves it where it is, which a
-- minimap button addon may have chosen.
function BGV.Minimap.Apply(reposition)
    if Rehome() then
        reposition = true
    end
    if ShowMinimap() then
        if not placed or reposition then
            Place()
            placed = true
        end
        -- Showing it must not leave it invisible: in its own frame, a minimap button addon's Show
        -- hook can zero the alpha until that addon lays the frame out again (EllesmereUI's does).
        local alpha = button:GetAlpha()
        button:Show()
        if button:GetParent() ~= Minimap and button:GetAlpha() < alpha then
            button:SetAlpha(alpha)
        end
        BGV.Minimap.RefreshAttention()
        UpdateFade()
    else
        button:Hide()
    end
end

BGV.Minimap.UpdateFade = UpdateFade

-- "Add to the addon compartment" (settings). It lists the addon from the .toc; turning this off
-- takes the entry out of the menu's list, and turning it on puts it back (as Narcissus does).
local compartmentEntry

function BGV.Minimap.ApplyCompartment()
    local menu = AddonCompartmentFrame
    if not (menu and type(menu.registeredAddons) == "table") then
        return
    end
    local wanted = not BetterGreatVaultDB or BetterGreatVaultDB.useCompartment ~= false
    local title = C_AddOns and type(C_AddOns.GetAddOnMetadata) == "function"
        and C_AddOns.GetAddOnMetadata(addonName, "Title") or nil
    local index
    for i, data in ipairs(menu.registeredAddons) do
        if data == compartmentEntry or (type(data) == "table" and title and data.text == title) then
            index = i
            break
        end
    end
    if wanted and not index and compartmentEntry then
        table.insert(menu.registeredAddons, compartmentEntry)
    elseif not wanted and index then
        compartmentEntry = table.remove(menu.registeredAddons, index)
    else
        return
    end
    if type(menu.UpdateDisplay) == "function" then
        menu:UpdateDisplay()
    end
end

-- Back to its first spot on the minimap (settings).
function BGV.Minimap.ResetPosition()
    if BetterGreatVaultDB then
        BetterGreatVaultDB.minimapAngle = DEFAULT_ANGLE
    end
    Place()
end

local function Locked()
    return BetterGreatVaultDB and BetterGreatVaultDB.lockMinimap == true
end

-- The hover popup, in the loot table's flat style: this week's vault slots (the reward's item
-- level once a slot is unlocked, progress until then) and what each click does, with the accent
-- color. Built on the first hover and refreshed on each one.
local POPUP_W = 300
local PAD = 12
local HEADER_H = 46
local CHIP_W = 62
local CHIP_H = 20
local CHIP_GAP = 6
local CHIPS_W = 3 * CHIP_W + 2 * CHIP_GAP
local CALLOUT_H = 40
local ROW_TYPES = { "Raid", "Activities", "World" }
local ACTIONS = {
    { key = "Left-click" },
    { key = "Middle-click", text = "Possible loot from your slots" },
    { key = "Shift + middle-click", text = "Loot database, any class" },
    { key = "Right-click", text = "Settings" },
    { key = "Drag", text = "Move this button", buttonOnly = true },
}

local popup
local LayoutPopup

local function Text(font, r, g, b)
    local text = popup:CreateFontString(nil, "OVERLAY", font)
    text:SetJustifyH("LEFT")
    text:SetWordWrap(false)
    text:SetTextColor(r, g, b)
    return text
end

local function BuildPopup()
    if popup then
        return
    end
    local Pixel = Utils.Pixel
    popup = CreateFrame("Frame", "BetterGreatVaultMinimapPopup", UIParent)
    popup:SetFrameStrata("TOOLTIP")
    popup:SetClampedToScreen(true)
    popup:SetWidth(POPUP_W)
    popup:Hide()
    -- It goes when its owner does: a menu row whose menu closed sends no leave event.
    Utils.Script(popup, "OnUpdate", function(self)
        if self.owner and not self.owner:IsVisible() then
            self:Hide()
        end
    end)
    for step, alpha in ipairs({ 0.22, 0.14, 0.07 }) do
        local shadow = Pixel(popup, "BACKGROUND", 0, 0, 0, alpha)
        shadow:SetDrawLayer("BACKGROUND", -8)
        shadow:SetPoint("TOPLEFT", -2 * step, 2 * step)
        shadow:SetPoint("BOTTOMRIGHT", 2 * step, -2 * step)
    end
    local body = Pixel(popup, "BACKGROUND", 0.055, 0.055, 0.065, 0.97)
    body:SetDrawLayer("BACKGROUND", -7)
    body:SetAllPoints()
    Utils.Border(popup, 0.24, 0.24, 0.27, 1)

    -- Title band: the emblem (its handle spinning, Utils.CreateEmblem), the addon's name and the
    -- time left to the weekly reset, over a rule in the accent color.
    local band = Pixel(popup, "BACKGROUND", 0.085, 0.085, 0.097, 1)
    band:SetPoint("TOPLEFT", 1, -1)
    band:SetPoint("TOPRIGHT", -1, -1)
    band:SetHeight(HEADER_H - 1)
    popup.rule = Pixel(popup, "ARTWORK", 1, 1, 1, 1)
    popup.rule:SetHeight(1)
    popup.rule:SetPoint("TOPLEFT", band, "BOTTOMLEFT", 0, 0)
    popup.rule:SetPoint("TOPRIGHT", band, "BOTTOMRIGHT", 0, 0)
    local emblem = Utils.CreateEmblem(popup, 30)
    emblem:SetPoint("TOPLEFT", PAD - 2, -8)
    popup.emblem = emblem
    popup.title = Text("GameFontNormal", 0.85, 0.65, 0.2)
    popup.title:SetPoint("TOPLEFT", emblem, "TOPRIGHT", 8, -2)
    popup.title:SetText("Better Great Vault")
    popup.subtitle = Text("GameFontHighlightSmall", 0.55, 0.55, 0.58)
    popup.subtitle:SetPoint("TOPLEFT", popup.title, "BOTTOMLEFT", 0, -3)

    -- Rewards waiting to be claimed: a callout with an accent bar.
    popup.callout = Pixel(popup, "ARTWORK", 1, 1, 1, 1)
    popup.callout:SetHeight(CALLOUT_H)
    popup.calloutBar = Pixel(popup, "ARTWORK", 1, 1, 1, 1)
    popup.calloutBar:SetDrawLayer("ARTWORK", 1)
    popup.calloutBar:SetWidth(2)
    popup.calloutBar:SetPoint("TOPLEFT", popup.callout, "TOPLEFT", 0, 0)
    popup.calloutBar:SetPoint("BOTTOMLEFT", popup.callout, "BOTTOMLEFT", 0, 0)
    popup.calloutTitle = Text("GameFontNormal", 0.96, 0.96, 0.96)
    popup.calloutTitle:SetPoint("TOPLEFT", popup.callout, "TOPLEFT", 12, -7)
    popup.calloutTitle:SetText(L["Rewards are waiting"])
    popup.calloutText = Text("GameFontHighlightSmall", 0.7, 0.7, 0.74)
    popup.calloutText:SetPoint("TOPLEFT", popup.calloutTitle, "BOTTOMLEFT", 0, -3)
    popup.calloutText:SetText(L["Choose one in the Great Vault"])

    -- This week's slots: a heading, then a row of chips for each row of the vault.
    popup.heading = Text("GameFontNormalSmall", 0.66, 0.66, 0.7)
    popup.heading:SetText(Utils.Upper(L["This week"]))
    popup.count = Text("GameFontHighlightSmall", 0.55, 0.55, 0.58)
    popup.count:SetJustifyH("RIGHT")
    popup.note = Text("GameFontHighlightSmall", 0.55, 0.55, 0.58)
    popup.note:SetText(L["Great Vault progress isn't available yet"])
    popup.rows = {}
    for index = 1, #ROW_TYPES do
        local row = { chips = {} }
        row.label = Text("GameFontNormalSmall", 0.66, 0.66, 0.7)
        for chipIndex = 1, 3 do
            row.chips[chipIndex] = Utils.CreateChip(popup, CHIP_W, CHIP_H, Text("GameFontHighlightSmall", 0.96, 0.96, 0.96))
        end
        popup.rows[index] = row
    end

    -- The next step: a heading, then a box with what to run and what it gives.
    popup.nextHeading = Text("GameFontNormalSmall", 0.66, 0.66, 0.7)
    popup.nextHeading:SetText(Utils.Upper(L["Next step"]))
    popup.nextBox = Pixel(popup, "ARTWORK", 1, 1, 1, 0.05)
    popup.nextBox:SetHeight(CALLOUT_H)
    popup.nextBar = Pixel(popup, "ARTWORK", 1, 1, 1, 1)
    popup.nextBar:SetDrawLayer("ARTWORK", 1)
    popup.nextBar:SetWidth(2)
    popup.nextBar:SetPoint("TOPLEFT", popup.nextBox, "TOPLEFT", 0, 0)
    popup.nextBar:SetPoint("BOTTOMLEFT", popup.nextBox, "BOTTOMLEFT", 0, 0)
    popup.nextTitle = Text("GameFontHighlight", 0.96, 0.96, 0.96)
    popup.nextTitle:SetPoint("TOPLEFT", popup.nextBox, "TOPLEFT", 12, -7)
    popup.nextText = Text("GameFontHighlightSmall", 0.7, 0.7, 0.74)
    popup.nextText:SetPoint("TOPLEFT", popup.nextTitle, "BOTTOMLEFT", 0, -3)

    -- The other characters, in one line: how many have rewards waiting.
    popup.alts = Text("GameFontNormalSmall", 0.66, 0.66, 0.7)
    popup.alts:SetText(Utils.Upper(L["Alts"]))
    popup.altsText = Text("GameFontHighlightSmall", 0.96, 0.96, 0.96)
    popup.altsText:SetJustifyH("RIGHT")

    -- What each click does: the action, and its mouse button in the accent color.
    popup.divider = Pixel(popup, "ARTWORK", 1, 1, 1, 0.08)
    popup.divider:SetHeight(1)
    popup.actions = {}
    for index, action in ipairs(ACTIONS) do
        local line = {}
        line.text = Text("GameFontHighlightSmall", 0.9, 0.9, 0.92)
        line.text:SetText(action.text and L[action.text] or "")
        line.key = Text("GameFontNormalSmall", 1, 1, 1)
        line.key:SetJustifyH("RIGHT")
        line.key:SetText(L[action.key])
        popup.actions[index] = line
    end
end

-- The time left to the weekly reset, or nil when the game doesn't say.
local function ResetIn()
    local seconds = C_DateAndTime and type(C_DateAndTime.GetSecondsUntilWeeklyReset) == "function"
        and C_DateAndTime.GetSecondsUntilWeeklyReset()
    if not Utils.IsUsableNumber(seconds) or seconds <= 0 then
        return nil
    end
    local days = math.floor(seconds / 86400)
    local hours = math.floor(seconds % 86400 / 3600)
    local minutes = math.floor(seconds % 3600 / 60)
    if days > 0 then
        return string.format(L["Weekly reset in %dd %dh"], days, hours)
    end
    if hours > 0 then
        return string.format(L["Weekly reset in %dh %dm"], hours, minutes)
    end
    return string.format(L["Weekly reset in %dm"], math.max(1, minutes))
end

local function ResetText()
    return ResetIn() or L["Your weekly Great Vault"]
end

-- The vault shows this week's progress (not last week's rewards to claim); same test as the vault's.
local ProgressWeek = Utils.ProgressWeek

-- The vault's slots for each row, from the snapshot the vault itself shows (cached until the
-- vault's data changes).
local function WeekRows()
    local vault = BGV.GreatVault
    local ok, snapshot = false, nil
    if vault and type(vault.GetSnapshot) == "function" then
        ok, snapshot = pcall(vault.GetSnapshot)
    end
    local rows = {}
    if not ok or type(snapshot) ~= "table" then
        return rows
    end
    for _, name in ipairs(ROW_TYPES) do
        local rowType = Utils.ThresholdType(name)
        local slots = {}
        for _, slot in ipairs(snapshot) do
            if type(slot) == "table" and Utils.SameType(slot.type, rowType) then
                slots[#slots + 1] = slot
            end
        end
        table.sort(slots, function(left, right)
            return (left.index or 0) < (right.index or 0)
        end)
        if #slots > 0 then
            rows[#rows + 1] = slots
        end
    end
    return rows
end

-- Something the open popup shows has loaded since: laid out again.
local function RelayPopup()
    if popup and popup:IsShown() then
        LayoutPopup()
    end
end

local function SlotItemLevel(slot)
    return BGV.GreatVault.ItemLevel(slot, RelayPopup)
end

-- Unlocked: filled with the accent and showing the reward's item level (the vault's number; the
-- difficulty or key level while the item loads). Locked: the progress, with a bar toward it.
local function PaintChip(chip, slot, accent)
    local gives
    if slot.unlocked then
        local itemLevel = SlotItemLevel(slot)
        gives = itemLevel and tostring(itemLevel) or slot.qualifier or L["Unlocked"]
    end
    Utils.PaintChip(chip, accent, gives, slot.progress, slot.threshold)
end

local function PlaceAt(region, x, y)
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", popup, "TOPLEFT", x, -y)
end

-- Whether anything counts toward the vault yet: some progress on any slot.
local function AnyProgress(rows)
    for _, slots in ipairs(rows) do
        for _, slot in ipairs(slots) do
            if slot.unlocked or (Utils.IsUsableNumber(slot.progress) and slot.progress > 0) then
                return true
            end
        end
    end
    return false
end

local function LayoutWeek(y, accent, rows)
    local unlocked, total = 0, 0
    for _, slots in ipairs(rows) do
        for _, slot in ipairs(slots) do
            total = total + 1
            unlocked = unlocked + (slot.unlocked and 1 or 0)
        end
    end
    PlaceAt(popup.heading, PAD, y)
    popup.count:ClearAllPoints()
    popup.count:SetPoint("TOPRIGHT", popup, "TOPRIGHT", -PAD, -y)
    popup.count:SetText(string.format(L["%d of %d unlocked"], unlocked, total))
    popup.count:SetShown(total > 0)
    y = y + 18
    popup.note:SetShown(total == 0)
    if total == 0 then
        PlaceAt(popup.note, PAD, y)
        y = y + 16
    end
    for index, row in ipairs(popup.rows) do
        local slots = rows[index]
        row.label:SetShown(slots ~= nil)
        if slots then
            row.label:ClearAllPoints()
            row.label:SetPoint("LEFT", popup, "TOPLEFT", PAD, -(y + CHIP_H / 2))
            row.label:SetText(Utils.Upper(BGV.GreatVault.CategoryName(slots[1].type)))
        end
        for chipIndex, chip in ipairs(row.chips) do
            local slot = slots and slots[chipIndex]
            Utils.ShowChip(chip, slot ~= nil)
            if slot then
                chip.fill:ClearAllPoints()
                chip.fill:SetPoint("TOPRIGHT", popup, "TOPRIGHT", -PAD - (3 - chipIndex) * (CHIP_W + CHIP_GAP), -y)
                PaintChip(chip, slot, accent)
            end
        end
        if slots then
            y = y + CHIP_H + CHIP_GAP
        end
    end
    return y + 4
end

-- The vault's next step (GreatVault.NextStep), as its two lines; nil when there's none. An item level
-- it had to leave out while its item loads joins the open popup once it's in.
local function NextStepLines()
    local vault = BGV.GreatVault
    if not (vault and type(vault.GetSnapshot) == "function" and type(vault.NextStep) == "function") then
        return nil
    end
    local ok, snapshot = pcall(vault.GetSnapshot)
    local step = ok and vault.NextStep(snapshot, RelayPopup)
    if not step then
        return nil
    end
    return vault.NextStepText(step)
end

local function LayoutNext(y, accent, what, gives)
    PlaceAt(popup.nextHeading, PAD, y)
    y = y + 18
    PlaceAt(popup.nextBox, PAD, y)
    popup.nextBox:SetPoint("TOPRIGHT", popup, "TOPRIGHT", -PAD, -y)
    popup.nextBar:SetVertexColor(accent[1], accent[2], accent[3], 1)
    popup.nextTitle:SetText(what)
    popup.nextText:SetText(gives)
    return y + CALLOUT_H + 12
end

-- How many of the other characters have rewards waiting, in words; nil when none does or it isn't wanted.
local function AltsLine()
    local count = PopupAlts() and BGV.Characters.OthersWaiting() or 0
    return count > 0 and string.format(L["%d with rewards waiting"], count) or nil
end

function LayoutPopup()
    local accent = Utils.AccentColor()
    local r, g, b = accent[1], accent[2], accent[3]
    popup.rule:SetVertexColor(r, g, b, 0.6)
    popup.subtitle:SetText(ResetText())
    local y = HEADER_H + 12

    local waiting = RewardsWaiting() == true
    popup.callout:SetShown(waiting)
    popup.calloutBar:SetShown(waiting)
    popup.calloutTitle:SetShown(waiting)
    popup.calloutText:SetShown(waiting)
    if waiting then
        PlaceAt(popup.callout, PAD, y)
        popup.callout:SetPoint("TOPRIGHT", popup, "TOPRIGHT", -PAD, -y)
        popup.callout:SetVertexColor(r, g, b, 0.12)
        popup.calloutBar:SetVertexColor(r, g, b, 1)
        y = y + CALLOUT_H + 12
    end

    -- Like the vault, the week's slots only while it shows the week's progress; and only if wanted.
    -- While rewards wait, only once something counts: a new week's empty slots say nothing then.
    local progressWeek = ProgressWeek() == true
    local rows = progressWeek and (PopupWeek() or PopupNext()) and WeekRows() or {}
    local quiet = waiting and not AnyProgress(rows)
    local week = progressWeek and PopupWeek() and not quiet
    local what, gives
    if progressWeek and PopupNext() and not quiet then
        what, gives = NextStepLines()
    end
    popup.heading:SetShown(week)
    if week then
        y = LayoutWeek(y, accent, rows)
    else
        popup.count:Hide()
        popup.note:Hide()
        for _, row in ipairs(popup.rows) do
            row.label:Hide()
            for _, chip in ipairs(row.chips) do
                Utils.ShowChip(chip, false)
            end
        end
    end

    local step = what ~= nil
    popup.nextHeading:SetShown(step)
    popup.nextBox:SetShown(step)
    popup.nextBar:SetShown(step)
    popup.nextTitle:SetShown(step)
    popup.nextText:SetShown(step)
    if step then
        y = LayoutNext(y, accent, what, gives)
    end

    local alts = AltsLine()
    popup.alts:SetShown(alts ~= nil)
    popup.altsText:SetShown(alts ~= nil)
    if alts then
        PlaceAt(popup.alts, PAD, y)
        popup.altsText:ClearAllPoints()
        popup.altsText:SetPoint("TOPRIGHT", popup, "TOPRIGHT", -PAD, -y)
        popup.altsText:SetText(alts)
        y = y + 23
    end

    popup.divider:SetShown(waiting or week or step or alts ~= nil)
    if waiting or week or step or alts then
        PlaceAt(popup.divider, PAD, y)
        popup.divider:SetPoint("TOPRIGHT", popup, "TOPRIGHT", -PAD, -y)
        y = y + 11
    else
        y = HEADER_H + 10
    end
    popup.actions[1].text:SetText(VaultShown() and L["Close the Great Vault"] or L["Open the Great Vault"])
    for index, line in ipairs(popup.actions) do
        -- From the addon compartment there's no button to drag.
        local shown = not (popup.compartment and ACTIONS[index].buttonOnly)
        line.text:SetShown(shown)
        line.key:SetShown(shown)
        if shown then
            PlaceAt(line.text, PAD, y)
            line.key:ClearAllPoints()
            line.key:SetPoint("TOPRIGHT", popup, "TOPRIGHT", -PAD, -y)
            line.key:SetTextColor(r, g, b)
            y = y + 17
        end
    end
    popup:SetHeight(y + PAD - 5)
    -- Wide enough for the longest line, as translations run longer than English.
    local width = POPUP_W
    for _, line in ipairs(popup.actions) do
        if line.text:IsShown() then
            width = math.max(width, PAD * 2 + (line.text:GetStringWidth() or 0) + 16 + (line.key:GetStringWidth() or 0))
        end
    end
    width = math.max(width, PAD * 2 + 24 + (popup.calloutText:GetStringWidth() or 0))
    if step then
        width = math.max(width, PAD * 2 + 24 + (popup.nextTitle:GetStringWidth() or 0),
            PAD * 2 + 24 + (popup.nextText:GetStringWidth() or 0))
    end
    if alts then
        width = math.max(width, PAD * 2 + 16 + (popup.alts:GetStringWidth() or 0) + (popup.altsText:GetStringWidth() or 0))
    end
    width = math.max(width, PAD * 2 + 38 + (popup.subtitle:GetStringWidth() or 0))
    -- The rows' names have what the chips on the right leave.
    if week then
        for _, row in ipairs(popup.rows) do
            if row.label:IsShown() then
                width = math.max(width, PAD * 2 + CHIPS_W + 6 + Utils.TextWidth(row.label))
            end
        end
    end
    width = math.ceil(width)
    popup:SetWidth(width)
    for _, row in ipairs(popup.rows) do
        row.label:SetWidth(width - PAD * 2 - CHIPS_W - 6)
    end
end

-- Beside the button, toward the middle of the screen.
local function AnchorPopup(owner)
    popup:ClearAllPoints()
    local x, y = owner:GetCenter()
    local scale = owner:GetEffectiveScale() / UIParent:GetEffectiveScale()
    local right = x and x * scale > UIParent:GetWidth() / 2
    local top = y and y * scale > UIParent:GetHeight() / 2
    local vertical = top and "TOP" or "BOTTOM"
    popup:SetPoint(vertical .. (right and "RIGHT" or "LEFT"), owner, vertical .. (right and "LEFT" or "RIGHT"), right and -8 or 8, 0)
end

-- `compartment`: shown for the minimap's addon compartment rather than the button.
local function ShowPopup(owner, compartment)
    BuildPopup()
    popup.owner = owner
    popup.compartment = compartment == true
    popup:SetScale(Utils.FontScale(10))
    LayoutPopup()
    AnchorPopup(owner)
    popup:Show()
end

local function HidePopup()
    if popup then
        popup:Hide()
    end
end

local function RunClick(mouseButton)
    if mouseButton == "RightButton" then
        BGV.Minimap.ToggleSettings()
    elseif mouseButton == "MiddleButton" then
        if not BGV.LootTable then
            return
        end
        if IsShiftKeyDown() and type(BGV.LootTable.ToggleDatabase) == "function" then
            BGV.LootTable.ToggleDatabase()
        elseif type(BGV.LootTable.Toggle) == "function" then
            BGV.LootTable.Toggle()
        end
    else
        BGV.Minimap.ToggleVault()
    end
end

-- The minimap's addon compartment (Blizzard's addon menu; the .toc names these functions): the same
-- clicks and hover popup as the minimap button.
-- Blizzard's menu code calls these: an error in one is noted (Utils.Protect), never passed back.
BetterGreatVault_OnAddonCompartmentClick = Utils.Protect("addon compartment", function(_, mouseButton)
    HidePopup()
    RunClick(mouseButton)
end)

BetterGreatVault_OnAddonCompartmentEnter = Utils.Protect("addon compartment", function(_, menuButton)
    if menuButton and PopupOnHover() then
        ShowPopup(menuButton, true)
    end
end)

BetterGreatVault_OnAddonCompartmentLeave = Utils.Protect("addon compartment", function()
    HidePopup()
end)

local function WeekCounts(rows)
    local unlocked, total = 0, 0
    for _, slots in ipairs(rows) do
        for _, slot in ipairs(slots) do
            total = total + 1
            unlocked = unlocked + (slot.unlocked and 1 or 0)
        end
    end
    return unlocked, total
end

-- This week's vault as lines of chat text (`/bgv status`): each row's slots, with the reward's
-- item level once unlocked and the progress until then, like the popup.
function BGV.Minimap.StatusLines()
    local lines = {}
    if RewardsWaiting() then
        lines[#lines + 1] = L["Rewards are waiting in your Great Vault."]
    end
    if ProgressWeek() == true then
        local rows = WeekRows()
        local unlocked, total = WeekCounts(rows)
        if total == 0 then
            lines[#lines + 1] = L["Great Vault progress isn't available yet"]
        else
            lines[#lines + 1] = string.format(L["This week: %d of %d unlocked"], unlocked, total)
            local accent = Utils.AccentColor()
            local color = string.format("|cff%02x%02x%02x", math.floor(accent[1] * 255 + 0.5),
                math.floor(accent[2] * 255 + 0.5), math.floor(accent[3] * 255 + 0.5))
            for _, slots in ipairs(rows) do
                local parts = {}
                for _, slot in ipairs(slots) do
                    if slot.unlocked then
                        local itemLevel = SlotItemLevel(slot)
                        parts[#parts + 1] = color .. (itemLevel and tostring(itemLevel) or slot.qualifier or L["Unlocked"]) .. "|r"
                    else
                        parts[#parts + 1] = string.format("|cff8a8a8e%d/%d|r", slot.progress or 0, slot.threshold or 0)
                    end
                end
                lines[#lines + 1] = BGV.GreatVault.CategoryName(slots[1].type) .. ":  " .. table.concat(parts, "   ")
            end
            local what, gives = NextStepLines()
            if what then
                lines[#lines + 1] = string.format("%s: %s%s|r - %s", L["Next step"], color, what, gives)
            end
        end
    end
    local alts = AltsLine()
    lines[#lines + 1] = alts and string.format("%s: %s", L["Alts"], alts)
    lines[#lines + 1] = ResetIn()
    return lines
end

-- A data broker feed (LibDataBroker), when another addon has loaded the library: the week's
-- unlocked slots as text for data bars (ElvUI, Titan Panel, ChocolateBar and the like), with the
-- minimap button's clicks and popup. Nothing is bundled for it.
local broker

local function BrokerText()
    if RewardsWaiting() then
        return L["Rewards waiting"]
    end
    if ProgressWeek() ~= true then
        return "-"
    end
    local unlocked, total = WeekCounts(WeekRows())
    if total == 0 then
        return "-"
    end
    return string.format("%d/%d", unlocked, total)
end

function BGV.Minimap.RefreshBroker()
    if broker then
        broker.text = BrokerText()
    end
end

function BGV.Minimap.RegisterBroker()
    if broker then
        return
    end
    local stub = _G.LibStub
    local ldb = type(stub) == "table" and stub("LibDataBroker-1.1", true) or nil
    if not ldb then
        return
    end
    broker = ldb:NewDataObject(addonName, {
        type = "data source",
        label = L["Great Vault"],
        text = BrokerText(),
        icon = "Interface\\AddOns\\BetterGreatVault\\Icon",
        -- Other addons' data bars call these: an error in one is noted, never passed back.
        OnClick = Utils.Protect("data broker", function(_, mouseButton)
            HidePopup()
            RunClick(mouseButton)
        end),
        OnEnter = Utils.Protect("data broker", function(frame)
            if PopupOnHover() then
                ShowPopup(frame, true)
            end
        end),
        OnLeave = Utils.Protect("data broker", function()
            HidePopup()
        end),
    })
end

-- The release that ends a drag isn't a click. Only a click from that same release is ignored: a
-- flag cleared by the next click would eat the next real click whenever the game sends none.
local function DragRelease(self)
    local stopped = self.dragStopped
    self.dragStopped = nil
    return self.dragging or (stopped ~= nil and GetTime() - stopped < 0.2)
end

Utils.Script(button, "OnClick", function(self, mouseButton)
    if DragRelease(self) then
        return
    end
    RunClick(mouseButton)
    if popup and popup:IsShown() then
        LayoutPopup()
    end
end)

Utils.Script(button, "OnDragStart", function(self)
    if Locked() then
        return
    end
    HidePopup()
    self.dragging = true
    Utils.Script(self, "OnUpdate", function(buttonFrame)
        if not buttonFrame.dragging or not Minimap then
            buttonFrame:SetScript("OnUpdate", nil)
            return
        end
        local mx, my = Minimap:GetCenter()
        local cx, cy = GetCursorPosition()
        local scale = Minimap:GetEffectiveScale()
        if not mx or not scale or scale == 0 or not OnMinimap() then
            return
        end
        local angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
        BetterGreatVaultDB.minimapAngle = angle
        Place()
    end)
end)

Utils.Script(button, "OnDragStop", function(self)
    self.dragging = false
    self.dragStopped = GetTime()
    self:SetScript("OnUpdate", nil)
end)

Utils.Script(button, "OnEnter", function(self)
    PaintLight()
    hovered = true
    AnimateTo(-90, 0.6, motion.fading and 1 or nil)
    if PopupOnHover() then
        ShowPopup(self)
    end
end)

Utils.Script(button, "OnLeave", function()
    Press(false)
    hovered = false
    AnimateTo(0, 0, motion.fading and RestAlpha() or nil)
    HidePopup()
end)

Utils.Script(button, "OnHide", function()
    StopTurn()
    HidePopup()
end)

function BGV.Minimap.RegisterSettings()
    BGV.Minimap.Apply()
    if BGV.Settings and type(BGV.Settings.RegisterBridge) == "function" then
        BGV.Settings.RegisterBridge()
    end
end
