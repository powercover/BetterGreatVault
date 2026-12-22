-- The whole addon in one game, for whole_test.py: every file in the TOC's order, on ej_model.lua's
-- journal, events, clock and timers. Here: frames that know their parents (a hidden parent stops its
-- children's scripts, as in the game), a stand-in for Blizzard's vault window that refreshes as the
-- real one does, the rest of the game's functions the addon asks for, and a player (W.Session) who
-- opens and points at everything.
--
-- An error in a script is what a player's error addon would show: M.errors has each one, with who ran
-- it. Errors the addon catches itself are in BGV.errors. W.work counts what the addon's code costs
-- (Lua instructions run while its code is on the stack).

local M = EJModel
W = { work = 0, counting = false, created = 0, regions = 0, menus = {}, scripts = {}, rows = {} }
W.BGV = {}

local Frame = getmetatable(UIParent).__index
local Meta = getmetatable(UIParent)

---------------------------------------------------------------------------------------------------
-- Secret values
---------------------------------------------------------------------------------------------------

-- 12.x hands some values to addons "secret": they can be passed on, but not compared, added or
-- indexed. type() names what's inside; issecretvalue() tells. (== can't be made to fail here.)
local kinds = setmetatable({}, { __mode = "k" })
local plainType, plainFormat = type, string.format

function type(value)
    return kinds[value] or plainType(value)
end

local function Refuse(what)
    return function()
        error("attempt to " .. what .. " a secret value", 2)
    end
end

function W.Secret(value)
    local kind = type(value)
    if kind == "table" then
        local copy = {}
        for key, inner in pairs(value) do
            copy[key] = W.Secret(inner)
        end
        return copy
    elseif kind ~= "number" and kind ~= "string" and kind ~= "boolean" then
        return value
    end
    local proxy = newproxy(true)
    local meta = getmetatable(proxy)
    for _, name in ipairs({ "add", "sub", "mul", "div", "mod", "pow", "unm" }) do
        meta["__" .. name] = Refuse("do arithmetic on")
    end
    meta.__lt, meta.__le = Refuse("compare"), Refuse("compare")
    meta.__index, meta.__newindex = Refuse("index"), Refuse("index")
    meta.__len, meta.__call = Refuse("get the length of"), Refuse("call")
    meta.__concat = function()
        return W.Secret("text")
    end
    kinds[proxy] = kind
    return proxy
end

function issecretvalue(value)
    return kinds[value] ~= nil
end

-- text made with a secret value is allowed, and secret too
string.format = function(format, ...)
    for index = 1, select("#", ...) do
        if kinds[(select(index, ...))] then
            return W.Secret("text")
        end
    end
    return plainFormat(format, ...)
end

---------------------------------------------------------------------------------------------------
-- Frames
---------------------------------------------------------------------------------------------------

local function Noop() end

local function Adopt(parent, list, child)
    if parent then
        parent[list] = parent[list] or {}
        table.insert(parent[list], child)
    end
end

function CreateFrame(kind, name, parent, template)
    W.created = W.created + 1
    local frame = M.NewFrame(kind, name, M.Owner())
    frame.__parent, frame.__template = parent, template
    Adopt(parent, "__children", frame)
    return frame
end

local function Region(kind, parent, name, layer)
    W.regions = W.regions + 1
    local region = setmetatable({ __kind = kind, __name = name, __owner = M.Owner(), __events = {}, __scripts = {},
        __hooks = {}, __shown = true, __parent = parent, __layer = layer }, Meta)
    if type(name) == "string" then
        _G[name] = region
    end
    return region
end

for method, kind in pairs({ CreateTexture = "Texture", CreateMaskTexture = "MaskTexture", CreateFontString = "FontString" }) do
    Frame[method] = function(self, name, layer)
        local region = Region(kind, self, name, layer)
        Adopt(self, "__regions", region)
        return region
    end
end
function Frame:CreateAnimationGroup()
    return Region("AnimationGroup", self)
end
function Frame:CreateAnimation()
    return Region("Animation", self)
end

-- the widget calls that show nothing here
for method in ([[AddMaskTexture RemoveMaskTexture ClearAllPoints SetPoint SetAllPoints ClearFocus CopyFontObject EnableKeyboard
    EnableMouse EnableMouseWheel HighlightText Raise RegisterForClicks RegisterForDrag SetAutoFocus SetBlendMode
    SetChange SetClampedToScreen SetClipsChildren SetColorTexture SetCursorPosition SetDesaturated
    SetFixedFrameLevel SetFixedFrameStrata SetFont SetFontObject SetFrameStrata SetFromAlpha SetHighlightTexture
    SetJustifyH SetJustifyV SetMaxLetters SetMaxLines SetMovable SetNormalTexture SetObeyStepOnDrag SetOrientation
    SetPropagateMouseClicks SetPushedTexture SetResizable SetResizeBounds SetRotation SetShadowColor SetShadowOffset
    SetSmoothing SetSpacing SetTexCoord SetTextColor SetTextInsets SetThumbTexture SetToAlpha SetToplevel SetValueStep
    SetVertexColor SetWordWrap StartMoving StartSizing StopMovingOrSizing SetBackdrop AddDynamicEffect Layout
    SetFormattedText SetSnapToPixelGrid SetTexelSnappingBias SetVertexOffset ClearVertexOffsets SetHitRectInsets
    SetDesaturation SetGradient]]):gmatch("%S+") do
    Frame[method] = Noop
end

function Frame:SetDrawLayer(layer, sublevel)
    self.__layer, self.__sublevel = layer, sublevel or 0
end
function Frame:GetDrawLayer()
    return self.__layer or "ARTWORK", self.__sublevel or 0
end

function Frame:IsVisible()
    local frame = self
    while frame do
        if not frame.__shown then
            return false
        end
        frame = frame.__parent
    end
    return true
end

local function Tell(frame, script)
    M.RunScript(frame, script)
    for _, child in ipairs(frame.__children or {}) do
        if child.__shown then
            Tell(child, script)
        end
    end
end

function Frame:Show()
    if not self.__shown then
        self.__shown = true
        if self.__children or self.__scripts.OnShow or self.__hooks.OnShow then
            if self:IsVisible() then
                Tell(self, "OnShow")
            end
        end
    end
end

function Frame:Hide()
    if self.__shown then
        local seen = self:IsVisible()
        self.__shown = false
        if seen and (self.__children or self.__scripts.OnHide or self.__hooks.OnHide) then
            Tell(self, "OnHide")
        end
    end
end

function Frame:GetParent()
    return self.__parent
end
function Frame:SetParent(parent)
    self.__parent = parent
end
function Frame:GetChildren()
    return unpack(self.__children or {})
end
function Frame:GetRegions()
    return unpack(self.__regions or {})
end
function Frame:IsForbidden()
    return false
end

local function Field(name, field, default)
    Frame["Set" .. name] = function(self, value)
        self[field] = value
    end
    Frame["Get" .. name] = function(self)
        local value = self[field]
        if value == nil then
            return default
        end
        return value
    end
end
Field("Alpha", "__alpha", 1)
Field("FrameLevel", "__level", 1)
Field("Scale", "__scale", 1)
Field("Atlas", "__atlas")
Field("Texture", "__texture")
Field("Height", "__height", 20)
Field("Width", "__width", 100)
Field("Looping", "__looping")
Field("Duration", "__duration", 0.5)

function Frame:SetSize(width, height)
    self.__width, self.__height = width, height
end
function Frame:GetEffectiveScale()
    return 1
end
function Frame:GetCenter()
    return 900, 500
end
function Frame:GetLeft()
    return 700
end
function Frame:GetRight()
    return 1100
end
function Frame:GetTop()
    return 700
end
function Frame:GetBottom()
    return 300
end
function Frame:IsMouseOver()
    local frame = W.pointed
    while frame do
        if frame == self then
            return true
        end
        frame = frame.__parent
    end
    return false
end
Frame.IsMouseMotionFocus = function(self)
    return W.pointed == self
end
function Frame:IsEnabled()
    return self.__enabled ~= false
end
function Frame:SetEnabled(enabled)
    self.__enabled = enabled and true or false
end
function Frame:SetPropagateKeyboardInput()
    if InCombatLockdown() then
        error("SetPropagateKeyboardInput is restricted in combat")
    end
end

-- text: measured by its length; a button's label is a font string of its own
function Frame:SetText(text)
    self.__text = text
    if self.__kind == "Button" then
        self.__label = self.__label or Region("FontString", self)
        self.__label.__text = text
    elseif self.__kind == "EditBox" then
        M.RunScript(self, "OnTextChanged", false)
    end
end
function Frame:GetText()
    return self.__text
end
function Frame:GetFontString()
    return self.__label
end
function Frame:GetStringWidth()
    return type(self.__text) == "string" and not issecretvalue(self.__text) and #self.__text * 6 or 0
end
Frame.GetUnboundedStringWidth = Frame.GetStringWidth
function Frame:GetStringHeight()
    return self.__text and 12 or 0
end
function Frame:IsTruncated()
    return false
end
function Frame:HasFocus()
    return false
end
function Frame:GetFont()
    return "Fonts\\FRIZQT__.TTF", 12, ""
end
function Frame:GetFontObjectForAlphabet()
    return self
end
function Frame:GetTextColor()
    return 1, 1, 1, 1
end
Frame.GetShadowColor = Frame.GetTextColor
function Frame:GetShadowOffset()
    return 1, -1
end

function Frame:SetScrollChild(child)
    self.__scrollChild = child
end
function Frame:GetVerticalScroll()
    return self.__scroll or 0
end
function Frame:GetVerticalScrollRange()
    return 600
end
function Frame:SetVerticalScroll(offset)
    self.__scroll = offset
    M.RunScript(self, "OnVerticalScroll", offset)
end
function Frame:SetMinMaxValues(low, high)
    self.__low, self.__high = low, high
end
function Frame:GetValue()
    return self.__value or 0
end
function Frame:SetValue(value)
    self.__value = value
    M.RunScript(self, "OnValueChanged", value)
end

-- animation groups: played, they finish after their time unless they loop
function Frame:Play()
    self.__playing = true
    M.RunScript(self, "OnPlay")
    if not self.__looping then
        M.Async(0.5, function()
            if self.__playing then
                self.__playing = false
                M.RunScript(self, "OnFinished")
            end
        end)
    end
end
function Frame:Stop()
    if self.__playing then
        self.__playing = false
        M.RunScript(self, "OnStop")
    end
end
function Frame:IsPlaying()
    return self.__playing == true
end

local function Font(name)
    return Region("Font", nil, name)
end
CreateFont = Font
CreateFontFamily = Font
for name in ([[GameFontNormal GameFontNormalSmall GameFontNormalLarge GameFontHighlight GameFontHighlightSmall
    GameFontHighlightLarge GameFontDisable GameFontDisableSmall GameFontNormalHuge NumberFontNormal
    SystemFont_Shadow_Small SystemFont_Shadow_Med1 SystemFont_Shadow_Large]]):gmatch("%S+") do
    Font(name)
end

---------------------------------------------------------------------------------------------------
-- The game around the addon
---------------------------------------------------------------------------------------------------

W.combat, W.shift, W.mouseDown, W.pointed = false, false, false, nil
W.week = { available = false, interacting = true }

function InCombatLockdown()
    return W.combat
end
function IsInInstance()
    return W.instance == true, W.instance and "party" or "none"
end
function IsShiftKeyDown()
    return W.shift
end
function IsModifiedClick()
    return W.shift
end
function IsMouseButtonDown()
    return W.mouseDown
end
function GetCursorPosition()
    return 880, 480
end
function GetMouseFoci()
    return { W.pointed }
end
function GetLocale()
    return "enUS"
end
function GetBuildInfo()
    return "12.1.7", "71586", "Dec 10 2026", 120107
end
function GetMinimapZoneText()
    return "Silvermoon City"
end
function GetBindingKey() end
function GetBindingText(key)
    return key
end
function BreakUpLargeNumbers(number)
    return tostring(number)
end
function HandleModifiedItemClick()
    return true
end
function UpdateAddOnMemoryUsage() end
function GetAddOnMemoryUsage()
    return 4096
end
function ReloadUI()
    W.reloads = (W.reloads or 0) + 1
end
function CreateColor(r, g, b, a)
    return { r = r, g = g, b = b, a = a, GetRGB = function(self)
        return self.r, self.g, self.b
    end, GetRGBA = function(self)
        return self.r, self.g, self.b, self.a or 1
    end }
end
ADDONS, COMBAT_LOG, GENERAL, WEEKLY_REWARDS_GET_CONCESSION = "AddOns", "Combat Log", "General", "Collect"
ITEM_SET_BONUS, ITEM_SET_BONUS_GRAY, ITEM_SET_BONUS_NO_VALID_SPEC = "Set: %s", "(%d) Set: %s", "Bonus effects vary."
ITEM_MOD_HASTE_RATING_SHORT, ITEM_MOD_MASTERY_RATING_SHORT = "Haste", "Mastery"
ITEM_MOD_CRIT_RATING_SHORT, ITEM_MOD_VERSATILITY = "Critical Strike", "Versatility"
ITEM_QUALITY_COLORS = { [3] = { r = 0, g = 0.4, b = 1 }, [4] = { r = 0.6, g = 0.2, b = 1 } }
RAID_CLASS_COLORS = {}
for class, color in pairs({ WARRIOR = "c69b6d", MAGE = "3fc7eb", PRIEST = "ffffff", DEATHKNIGHT = "c41e3a", DRUID = "ff7c0a", SHAMAN = "0070dd",
    MONK = "00ff98", EVOKER = "33937f", PALADIN = "f48cba", HUNTER = "aad372", ROGUE = "fff468", WARLOCK = "8788ee", DEMONHUNTER = "a330c9" }) do
    RAID_CLASS_COLORS[class] = { colorStr = "ff" .. color }
end
function GetMaxLevelForPlayerExpansion()
    return UnitLevel("player")
end
Enum.CachedRewardType = { None = 0, Item = 1, Currency = 2, Quest = 3 }
Enum.TooltipDataType = { Item = 0 }
Enum.AddOnProfilerMetric = { SessionAverageTime = 0, RecentAverageTime = 1, EncounterAverageTime = 2, LastTime = 3,
    PeakTime = 4, CountTimeOver1Ms = 5, CountTimeOver5Ms = 6 }

C_AddOnProfiler = {
    IsEnabled = function() return true end,
    GetAddOnMetric = function() return 0.01 end,
    GetApplicationMetric = function() return 8 end,
    GetOverallMetric = function() return 1 end,
}
C_AddOns.GetAddOnMetadata = function(name, field)
    return name == "BetterGreatVault" and ({ Title = "Better Great Vault", Version = "0", Author = "powercover" })[field] or nil
end
PVPUtil = { GetTierName = function() return "Combatant" end }

-- the player's own menus: MenuUtil makes one from the addon's generator, which it runs on its own (Blizzard's
-- Menu.PopulateDescription: an error in it is the player's to see); its entries can be picked
local function Description(text, selected, choose)
    local entry = { text = text, selected = selected, choose = choose, entries = {} }
    local function Add(make)
        return function(self, ...)
            local child = make(...)
            table.insert(self.entries, child)
            return child
        end
    end
    entry.CreateButton = Add(function(label, click) return Description(label, nil, click) end)
    entry.CreateRadio = Add(Description)
    entry.CreateCheckbox = Add(Description)
    entry.CreateTitle = Add(function(label) return Description(label) end)
    entry.CreateDivider = Add(function() return Description() end)
    entry.SetEnabled = Noop
    entry.SetOnEnter = function(self, fn) self.enter = fn end
    entry.SetOnLeave = function(self, fn) self.leave = fn end
    return entry
end
MenuResponse = { Refresh = 2 }
MenuUtil = { CreateContextMenu = function(owner, generator)
    local root = Description("root")
    M.Invoke("addon", generator, owner, root)
    W.menus[#W.menus + 1] = root
end }

-- the tooltip, and the calls addons add to every item tooltip
GameTooltip = M.NewFrame("GameTooltip", "GameTooltip", "client")
GameTooltip.__shown = false
local postCalls = {}
TooltipDataProcessor = { AddTooltipPostCall = function(_, fn)
    postCalls[#postCalls + 1] = { fn = fn, owner = M.Owner() }
end }
function GameTooltip:SetOwner(owner)
    self.__ownerFrame, self.__lines, self.__texts = owner, 0, {}
end
function GameTooltip:GetOwner()
    return self.__ownerFrame
end
function GameTooltip:AddLine(text)
    self.__lines = (self.__lines or 0) + 1
    self.__texts = self.__texts or {}
    table.insert(self.__texts, tostring(text))
end
function GameTooltip:AddDoubleLine(left, right)
    self:AddLine(tostring(left) .. " = " .. tostring(right))
end
function GameTooltip:ClearLines()
    self.__lines, self.__texts = 0, {}
end
function GameTooltip:NumLines()
    return self.__lines or 0
end
function GameTooltip:RefreshData() end
for _, method in ipairs({ "SetHyperlink", "SetItemKey", "SetItemByID", "SetWeeklyReward" }) do
    GameTooltip[method] = function(self, value)
        self.__lines = 6
        for _, call in ipairs(postCalls) do
            M.Invoke(call.owner, call.fn, self, { type = 0, id = value, lines = {} })
        end
    end
end
function GameTooltip_AddBlankLineToTooltip(tooltip)
    tooltip:AddLine(" ")
end
function GameTooltip_ShowCompareItem() end
function GameTooltip_HideShoppingTooltips() end
TooltipUtil = { ShouldDoItemComparison = function() return false end }

local function StatLines(level)
    return { lines = { { leftText = "Item" }, { leftText = "Item Level " .. level }, { leftText = "Binds" },
        { leftText = "+" .. level * 2 .. " Haste" }, { leftText = "+" .. level .. " Mastery" } } }
end
C_TooltipInfo = {
    GetItemKey = function(_, level) return StatLines(level or 300) end,
    GetItemByID = function() return StatLines(300) end,
    GetSpellByID = function() return { lines = { { leftText = "Spell" }, { leftText = "Does things." } } } end,
}
C_Spell = { GetSpellDescription = function() return "Does things." end }

-- the settings window and the color picker
SettingsPanel = M.NewFrame("Frame", "SettingsPanel", "client")
SettingsPanel.__shown = false
function SettingsPanel:HasUnappliedSettings()
    return false
end
Settings = {
    KEYBINDINGS_CATEGORY_ID = 7,
    RegisterCanvasLayoutCategory = function(frame, name)
        frame:SetParent(SettingsPanel)
        W.settingsPage = frame
        return { frame = frame, name = name, GetID = function() return 42 end }
    end,
    RegisterAddOnCategory = Noop,
    OpenToCategory = function(id)
        SettingsPanel:Show()
        if W.settingsPage then
            W.settingsPage:SetShown(id == 42)
        end
    end,
}
ColorPickerFrame = M.NewFrame("Frame", "ColorPickerFrame", "client")
ColorPickerFrame.__shown = false
function ColorPickerFrame:GetColorRGB()
    return 0.4, 0.5, 0.6
end
function ColorPickerFrame:SetupColorPickerAndShow(info)
    W.colorInfo = info
    self:Show()
end

Minimap = M.NewFrame("Frame", "Minimap", "client")
Minimap.__width, Minimap.__height = 200, 200
AddonCompartmentFrame = { registeredAddons = {}, UpdateDisplay = Noop }

-- a data bar addon's library, as LibStub hands it out
local broker = { objects = {} }
function broker:NewDataObject(name, object)
    W.brokerObject = object
    self.objects[name] = object
    return object
end
LibStub = setmetatable({}, { __call = function(_, name)
    return name == "LibDataBroker-1.1" and broker or nil
end })

-- items: a link carries its level as a bonus (9000 + level)
local function LevelLink(itemID, level)
    return plainFormat("|cffa335ee|Hitem:%d::::::::90:105::14:2:%d:1808|h[Item %d]|h|r", itemID, 9000 + level, itemID)
end
C_Item.GetDetailedItemLevelInfo = function(link)
    local bonus = plainType(link) == "string" and link:match(":(9%d%d%d):") or plainType(link) == "string" and link:match(":(9%d%d%d)$")
    return bonus and tonumber(bonus) - 9000 or 300
end
C_Item.GetItemInfoInstant = GetItemInfoInstant
C_Item.GetItemSpecInfo = GetItemSpecInfo
C_Item.GetItemQualityColor = function() return 0.64, 0.21, 0.93, "ffa335ee" end
C_Item.GetItemUpgradeInfo = function() return { itemLevel = 334, maxItemLevel = 334, trackString = "Myth", currentLevel = 6, maxLevel = 6 } end
C_Item.GetSetBonusesForSpecializationByItemID = function() return { 1, 2 } end
C_SpecializationInfo.GetNumSpecializationsForClassID = GetNumSpecializationsForClassID
C_SpecializationInfo.GetSpecialization = GetSpecialization
C_SpecializationInfo.GetSpecializationInfo = GetSpecializationInfo
C_LootJournal = {
    GetItemSets = function(classID)
        -- Season 2's set and Season 3's
        return { { setID = 2054 + (classID or 1), itemLevel = 285, name = "Class Set" },
            { setID = 2115 + (classID or 1), itemLevel = 331, name = "Next Class Set" } }
    end,
    GetItemSetItems = function(setID)
        local list = {}
        for index = 1, 5 do
            list[index] = { itemID = (setID < 2100 and 271000 or 281000) + setID % 100 * 10 + index, invType = index }
        end
        return list
    end,
}

-- the week: three slots a row, and what the vault says about them. The game answers a request for
-- the keystone dungeons, and a vault window opening, with an event a moment later.
M.weekly.activities = {}
for _, row in ipairs({ { 3, { 2, 4, 6 }, 0, 16, 5 }, { 1, { 1, 4, 8 }, 256, 10, 5 }, { 6, { 2, 4, 8 }, 249, 8, 3 } }) do
    for index, threshold in ipairs(row[2]) do
        M.weekly.activities[#M.weekly.activities + 1] = { type = row[1], index = index, threshold = threshold,
            activityTierID = row[3], level = row[5] >= threshold and row[4] or 0, progress = row[5],
            id = 1000 + #M.weekly.activities + 1 }
    end
end
W.calls = { RequestMapInfo = 0, OnUIInteract = 0, Turn = 0 }
C_MythicPlus.RequestMapInfo = function()
    W.calls.RequestMapInfo = W.calls.RequestMapInfo + 1
    M.Async(0.2, function()
        M.Fire("CHALLENGE_MODE_MAPS_UPDATE")
    end)
end
C_MythicPlus.GetRunHistory = function()
    local runs = {}
    for index, mapID in ipairs(M.SeasonMapIDs()) do
        runs[index] = { mapChallengeModeID = mapID, level = 8 + index % 5, completed = true, thisWeek = true, runScore = 200,
            completionDate = { year = 126, month = 11, day = 20, hour = index, minute = 0 } }
    end
    return runs
end
C_WeeklyRewards.GetExampleRewardItemHyperlinks = function(id)
    return LevelLink(270000 + id, 318), LevelLink(270000 + id, 334)
end
C_WeeklyRewards.GetItemHyperlink = function(dbid)
    return LevelLink(tonumber(tostring(dbid):match("%d+")) or 1, 334)
end
C_WeeklyRewards.GetNumCompletedDungeonRuns = function() return 2, 1, 5 end
C_WeeklyRewards.GetSortedProgressForActivity = function()
    return { { activityTierID = 249, difficulty = 8, numPoints = 3 }, { activityTierID = 249, difficulty = 5, numPoints = 1 } }
end
C_WeeklyRewards.HasAvailableRewards = function() return W.week.available end
C_WeeklyRewards.HasInteraction = function() return W.week.interacting end
C_WeeklyRewards.OnUIInteract = function()
    W.calls.OnUIInteract = W.calls.OnUIInteract + 1
    M.Async(0.1, function()
        M.Fire("WEEKLY_REWARDS_UPDATE")
    end)
end

-- `count` more done in a row of this week's vault (3 raids, 1 dungeons, 6 world), and the game says so.
function W.Progress(kind, count)
    for _, activity in ipairs(M.weekly.activities) do
        if activity.type == kind then
            activity.progress = activity.progress + count
            if activity.progress >= activity.threshold and activity.level == 0 then
                activity.level = ({ [3] = 16, [1] = 10, [6] = 8 })[kind]
            end
        end
    end
    M.Fire("WEEKLY_REWARDS_UPDATE")
end

-- The weekly reset: last week's rewards wait in the vault, rolled once it's visited (W.RollRewards), and
-- until then it answers with the new week, which has nothing yet.
function W.TurnWeek()
    W.week.last, W.week.new = M.weekly.activities, {}
    for index, activity in ipairs(W.week.last) do
        W.week.new[index] = { type = activity.type, index = activity.index, threshold = activity.threshold, id = activity.id + 100,
            activityTierID = 0, level = 0, progress = 0 }
    end
    M.weekly.activities, W.week.available = W.week.new, true
    M.server.resetIn = GetServerTime() - M.server.start + 7 * 86400
end

-- Rewards rolled: two items to a slot, for the slots done. Off again: one was chosen.
function W.RollRewards(on)
    M.weekly.activities = on and W.week.last or W.week.new or M.weekly.activities
    M.weekly.generated, W.week.available = on, on
    M.weekly.canClaim = on and W.week.interacting
    local seasonItems = {}
    for id, item in pairs(M.items) do
        if not item.cold and #seasonItems < 40 then
            seasonItems[#seasonItems + 1] = id
        end
    end
    table.sort(seasonItems)
    for index, activity in ipairs(M.weekly.activities) do
        activity.rewards = nil
        if on and activity.progress >= activity.threshold then
            activity.rewards = {}
            for piece = 1, 2 do
                local id = seasonItems[(index * 3 + piece) % #seasonItems + 1]
                activity.rewards[piece] = { type = 1, id = id, quantity = 1, itemDBID = "db" .. id }
            end
        end
    end
end
local listActivities = C_WeeklyRewards.GetActivities
C_WeeklyRewards.GetActivities = function()
    local list = listActivities()
    if M.weekly.generated then
        list[#list + 1] = { type = 5, index = 1, progress = 0, threshold = 0, level = 0, activityTierID = 0, id = 1099,
            rewards = { { type = 2, id = 3000, quantity = 5 } } }
    end
    return list
end

---------------------------------------------------------------------------------------------------
-- Blizzard's vault window
---------------------------------------------------------------------------------------------------

local function Parts(frame, kind, names, shown)
    for name in names:gmatch("%S+") do
        frame[name] = kind == "Frame" and CreateFrame("Frame", nil, frame) or frame["Create" .. kind](frame)
        frame[name].__shown = shown ~= false
    end
end

local function Slot(vault, activityType, index)
    local slot = CreateFrame("Frame", nil, vault)
    slot.type, slot.index, slot.__level = activityType, index, 200
    slot.__width, slot.__height = 219, 126
    Parts(slot, "Texture", "Background Border ItemGlow CompletedIcon CompletedActivityFlipbook UncollectedGlow SelectedTexture")
    Parts(slot, "FontString", "Threshold Progress")
    Parts(slot, "Frame", "RewardGenerated SelectionGlow UnselectedFrame", false)
    Parts(slot, "AnimationGroup", "CompletedActivityAnim SheenAnim")
    slot.UncollectedGlow.FadeAnim = slot.UncollectedGlow:CreateAnimationGroup()
    slot.ItemFrame = CreateFrame("Button", nil, slot)
    slot.ItemFrame.__shown, slot.ItemFrame.__level = false, 250
    function slot:SetSelectionState(state)
        self.SelectedTexture:SetShown(state == 3)
        self.SelectionGlow:SetShown(state == 3)
        self.UnselectedFrame:SetShown(state == 2)
    end
    function slot:GetDisplayedItemDBID()
        return self.ItemFrame.displayed
    end
    function slot:Refresh(info)
        self.info = info
        self.unlocked = info.progress >= info.threshold
        self.hasRewards = #info.rewards > 0
        self.Threshold:SetText("Threshold")
        self.Progress:SetText(info.progress .. "/" .. info.threshold)
        local done = self.unlocked or self.hasRewards
        self.Background:SetAtlas("evergreen-weeklyrewards-reward-" .. (done and "unlocked" or "locked"))
        self.CompletedIcon:SetShown(done)
        self.CompletedActivityFlipbook:SetShown(done)
        self.ItemFrame:Hide()
        if done then
            self.CompletedActivityAnim:Play()
            if self.hasRewards then
                -- the item shows once its data is in
                self.ItemFrame.displayed = nil
                M.Async(0.3, function()
                    self.ItemFrame.displayed = info.rewards[1].itemDBID
                    self.ItemFrame:Show()
                end)
                self.ItemGlow:Show()
                self.UncollectedGlow:Hide()
            else
                self.ItemGlow:Hide()
                self.UncollectedGlow:Show()
                self.UncollectedGlow.FadeAnim:Play()
            end
        else
            self.CompletedActivityAnim:Stop()
            self.ItemGlow:Hide()
            self.UncollectedGlow:Hide()
            self.UncollectedGlow.FadeAnim:Stop()
        end
    end
    return slot
end

local function BuildVault()
    local vault = CreateFrame("Frame", "WeeklyRewardsFrame", UIParent)
    vault.__shown, vault.__level, vault.Activities = false, 100, {}
    Parts(vault, "Frame", "Blackout HeaderFrame RaidFrame MythicFrame WorldFrame ModelScene ConcessionsFrame")
    vault.Blackout.__level, vault.Blackout.__shown = 1000, false
    Parts(vault, "Frame", "BorderContainer")
    vault.BorderContainer.__level = 1500
    Parts(vault.BorderContainer, "Texture", "Border TopDecor")
    vault.BorderContainer.Border:SetAtlas("evergreen-weeklyrewards-frame")
    vault.BorderContainer.TopDecor:SetAtlas("evergreen-weeklyrewards-frame-topdecor")
    vault.SelectRewardButton = CreateFrame("Button", nil, vault)
    vault.ConcessionsFrame.Rewards = CreateFrame("Frame", nil, vault.ConcessionsFrame)
    for index = 1, 2 do
        local collect = Slot(vault.ConcessionsFrame.Rewards, 5, index)
        collect.__shown = false
        local refresh = collect.Refresh
        function collect:Refresh(info)
            refresh(self, info)
            self:Show()
        end
        table.insert(vault.Activities, collect)
    end
    for _, activityType in ipairs({ 3, 1, 6 }) do
        for index = 1, 3 do
            table.insert(vault.Activities, Slot(vault, activityType, index))
        end
    end
    function vault:GetActivityFrame(activityType, index)
        for _, slot in ipairs(self.Activities) do
            if slot.type == activityType and slot.index == index then
                return slot
            end
        end
    end
    function vault:UpdateOverlay()
        local away = not C_WeeklyRewards.HasInteraction() and C_WeeklyRewards.HasAvailableRewards()
        if away and not self.Overlay then
            self.Overlay = CreateFrame("Frame", nil, self)
        end
        if self.Overlay then
            self.Overlay:SetShown(away)
        end
        self.Blackout:SetShown(away)
    end
    function vault:UpdateSelection()
        for _, slot in ipairs(self.Activities) do
            slot:SetSelectionState(self.selectedActivity and slot.hasRewards and (slot == self.selectedActivity and 3 or 2) or 1)
        end
    end
    function vault:SelectActivity(slot)
        if slot.hasRewards and C_WeeklyRewards.CanClaimRewards() then
            self.selectedActivity = self.selectedActivity ~= slot and slot or nil
            self:UpdateSelection()
        end
    end
    function vault:Refresh()
        self:UpdateOverlay()
        for _, collect in ipairs({ self.ConcessionsFrame.Rewards:GetChildren() }) do
            collect:Hide()
        end
        for _, info in ipairs(C_WeeklyRewards.GetActivities()) do
            local slot = self:GetActivityFrame(info.type, info.index)
            if slot then
                slot:Refresh(info)
            end
        end
        self:UpdateSelection()
    end
    local EVENTS = { "WEEKLY_REWARDS_UPDATE", "CHALLENGE_MODE_COMPLETED", "CHALLENGE_MODE_MAPS_UPDATE" }
    vault:SetScript("OnShow", function(self)
        for _, event in ipairs(EVENTS) do
            self:RegisterEvent(event)
        end
        C_WeeklyRewards.OnUIInteract()
        C_MythicPlus.RequestMapInfo()
        self:Refresh()
    end)
    vault:SetScript("OnHide", function(self)
        for _, event in ipairs(EVENTS) do
            self:UnregisterEvent(event)
        end
        self.selectedActivity = nil
    end)
    vault:SetScript("OnEvent", function(self, event)
        if event == "WEEKLY_REWARDS_UPDATE" then
            self:Refresh()
        elseif event == "CHALLENGE_MODE_COMPLETED" then
            C_MythicPlus.RequestMapInfo()
        end
    end)
    return vault
end

function M.LoadWeeklyRewards()
    if M.addonsLoaded["Blizzard_WeeklyRewards"] then
        return
    end
    M.addonsLoaded["Blizzard_WeeklyRewards"] = true
    M.ctx.addon, W.savedAddon = 0, M.ctx.addon
    BuildVault()
    M.ctx.addon = W.savedAddon
    M.Fire("ADDON_LOADED", "Blizzard_WeeklyRewards")
end

function WeeklyRewards_Show()
    if not M.addonsLoaded["Blizzard_WeeklyRewards"] then
        M.LoadWeeklyRewards()
    end
    M.Invoke("client", ShowUIPanel, WeeklyRewardsFrame)
end

---------------------------------------------------------------------------------------------------
-- Breaking the game
---------------------------------------------------------------------------------------------------

-- What a broken function does: "missing" (the game has none), "fails" (an error inside it), "silent"
-- (no answer), "empty" (an empty list) or "secret" (its answers secret).
local BROKEN = {
    missing = function() return nil end,
    fails = function(name)
        return function() error(name .. " failed") end
    end,
    silent = function()
        return function() end
    end,
    empty = function()
        return function() return {} end
    end,
    secret = function(_, original)
        return function(...)
            local results = { n = 0 }
            local function Take(...)
                results.n = select("#", ...)
                for index = 1, results.n do
                    results[index] = W.Secret((select(index, ...)))
                end
            end
            Take(original(...))
            return unpack(results, 1, results.n)
        end
    end,
}

-- Whose code runs now: the addon's, or the game's called from it (its vault window showing, say).
W.who = "client"
local invoke = M.Invoke

function M.Invoke(owner, fn, ...)
    local before = W.who
    W.who = owner
    local results = { n = 0 }
    local function Take(...)
        results.n = select("#", ...)
        for index = 1, results.n do
            results[index] = (select(index, ...))
        end
    end
    Take(invoke(owner, fn, ...))
    W.who = before
    return unpack(results, 1, results.n)
end

-- Breaks one function ("C_Item.GetItemInfo", "GetTime") or a whole table ("C_Item"). The game's own code
-- (Blizzard's vault, the journal) keeps the real one: only calls from the addon's code are broken.
function W.Break(name, how)
    local space, field = name:match("^([%w_]+)%.([%w_]+)$")
    local target = space and _G[space] or _G
    local key = field or name
    if type(target) ~= "table" or target[key] == nil then
        return false
    end
    local original = target[key]
    local broken
    if type(original) == "function" then
        broken = BROKEN[how](name, original)
    elseif how ~= "missing" then
        return false
    end
    if broken then
        target[key] = function(...)
            if W.who == "addon" then
                return broken(...)
            end
            return original(...)
        end
        return true
    end
    -- missing: gone for the addon's files, which look it up as they run (Environment); the game keeps it
    W.hidden = W.hidden or {}
    if target == _G then
        W.hidden[key] = true
    else
        W.hidden[space] = setmetatable({}, {
            __index = function(_, asked)
                if asked ~= key then
                    return target[asked]
                end
            end,
            __newindex = target,
        })
    end
    return true
end

---------------------------------------------------------------------------------------------------
-- Loading and playing
---------------------------------------------------------------------------------------------------

-- The addon's files read globals through this: the game's, without the ones made missing.
local function Environment()
    if not W.hidden then
        return _G
    end
    return setmetatable({}, {
        __index = function(_, key)
            local hidden = W.hidden[key]
            if hidden == true then
                return nil
            end
            return hidden or _G[key]
        end,
        __newindex = function(_, key, value)
            _G[key] = value
        end,
    })
end

function W.Load(files)
    local environment = Environment()
    for path in files:gmatch("[^\n]+") do
        local chunk = assert(loadfile(path))
        setfenv(chunk, environment)
        M.Invoke("addon", chunk, "BetterGreatVault", W.BGV)
        if path == "WorldLoot.lua" then
            M.RegisterWorldItems(W.BGV.WorldLoot)
        end
    end
end

function W.Login()
    M.Fire("ADDON_LOADED", "BetterGreatVault")
    M.Fire("PLAYER_LOGIN")
    M.Fire("PLAYER_ENTERING_WORLD", true, false)
end

-- Points at a frame, or away from everything (nil).
function W.Point(frame)
    local before = W.pointed
    if before == frame then
        return
    end
    W.pointed = frame
    if before then
        M.RunScript(before, "OnLeave")
    end
    if frame then
        M.RunScript(frame, "OnEnter")
    end
end

function W.Click(frame, button)
    button = button or "LeftButton"
    M.RunScript(frame, "OnMouseDown", button)
    M.RunScript(frame, "OnMouseUp", button)
    if frame:IsEnabled() and (frame.__scripts.OnClick or frame.__hooks.OnClick) then
        M.RunScript(frame, "OnClick", button)
    end
end

-- Every visible frame under `root` a player can point at or click, oldest first.
function W.Reachable(root)
    local list = {}
    local function Walk(frame)
        if not frame.__shown then
            return
        end
        local scripts, hooks = frame.__scripts, frame.__hooks
        if scripts.OnClick or scripts.OnEnter or scripts.OnMouseDown or hooks.OnEnter or hooks.OnClick then
            list[#list + 1] = frame
        end
        for _, child in ipairs(frame.__children or {}) do
            Walk(child)
        end
    end
    Walk(root)
    return list
end

-- Points at and clicks everything under `root` (at most `limit` frames), picking an entry from each
-- menu it opens. A window its own Close button shut is opened again. W.touched counts what it reached.
W.touched = 0

function W.Explore(root, limit, dwell)
    for index, frame in ipairs(W.Reachable(root)) do
        if index > (limit or 60) then
            break
        end
        if not root:IsVisible() then
            root:Show()
            M.Run(0.1)
        end
        if frame:IsVisible() then
            W.touched = W.touched + 1
            W.Point(frame)
            M.Run(dwell or 0.1)
            local menus = #W.menus
            W.Click(frame)
            M.Run(0.05)
            for menu = menus + 1, #W.menus do
                local entries = W.menus[menu].entries
                for number, entry in ipairs(entries) do
                    if entry.enter then
                        M.Invoke("addon", entry.enter, frame)
                        M.Run(0.1)
                    end
                    if entry.leave then
                        M.Invoke("addon", entry.leave, frame)
                    end
                    if entry.selected then
                        M.Invoke("addon", entry.selected)
                    end
                    if number == #entries and entry.choose then
                        M.Invoke("addon", entry.choose)
                    end
                end
            end
        end
    end
    W.Point(nil)
end

function W.Slash(text)
    M.Invoke("addon", SlashCmdList.BETTERGREATVAULT or Noop, text)
    M.Run(0.1)
end

-- Turns the wheel over whatever scrolls under `root`.
W.wheeled = 0

local function Wheel(root)
    if root.__scripts.OnMouseWheel then
        for _ = 1, 3 do
            W.wheeled = W.wheeled + 1
            M.RunScript(root, "OnMouseWheel", -1)
            M.Run(0.1)
        end
    end
    for _, child in ipairs(root.__children or {}) do
        if child.__shown then
            Wheel(child)
        end
    end
end

-- Other characters of the account, as their own logins would have saved them (Characters.lua): rewards
-- waiting since the week turned, rewards left unchosen, a full vault, some progress, none, one below the
-- maximum level, one last seen in another season.
function W.Alts()
    -- (the model's own numbers: the game's functions may be the thing that's broken)
    local now, season = M.server.start + math.floor(M.clock), M.mythicPlus.season
    local ends = M.server.start + M.server.resetIn
    local thresholds = { Raid = { 2, 4, 6 }, Activities = { 1, 4, 8 }, World = { 2, 4, 8 } }
    local function Slots(raid, dungeons, world)
        local slots = {}
        for _, row in ipairs({ { "Raid", raid }, { "Activities", dungeons }, { "World", world } }) do
            local name, had = row[1], row[2]
            for index, threshold in ipairs(thresholds[name]) do
                local level = had.level and had.level[index]
                slots[#slots + 1] = { row = name, index = index, progress = math.min(had[1], threshold), threshold = threshold,
                    level = had[2] or 0, tier = name == "Activities" and 256 or 249, itemLevel = had[1] >= threshold and level or nil }
            end
        end
        return slots
    end
    local best = Slots({ 6, 16, level = { 344, 334, 334 } }, { 8, 12, level = { 318, 318, 318 } }, { 8, 8, level = { 305, 305, 305 } })
    local some = Slots({ 3, 15, level = { 318 } }, { 5, 10, level = { 318, 315 } }, { 1, 8 })
    BetterGreatVaultAccountDB = BetterGreatVaultAccountDB or {}
    local characters = BetterGreatVaultAccountDB.characters or {}
    BetterGreatVaultAccountDB.characters = characters
    local function Add(key, name, realm, class, level, ago, fields)
        fields.name, fields.realm, fields.class, fields.level, fields.seen = name, realm, class, level, now - ago
        fields.season = fields.season or season
        characters[key] = fields
    end
    local day, week = 86400, 604800
    local top = 90
    Add("Player-1-0A", "Brannoch", "Silvermoon", "WARRIOR", top, 5 * day, { ends = ends - week, slots = best })
    Add("Player-1-0B", "Ilyssane", "The Forgotten Coast", "PRIEST", top, 3 * 3600, { ends = ends, slots = some, waiting = true,
        last = { slots = Slots({ 4, 14, level = { 305, 305 } }, { 8, 9, level = { 315, 315, 312 } }, { 0, 0 }) } })
    Add("Player-1-0C", "Veshkar", "Twisting Nether", "DEATHKNIGHT", top, 40 * 60, { ends = ends, slots = best })
    Add("Player-1-0D", "Mirelwen", "Silvermoon", "DRUID", top, 2 * day, { ends = ends, slots = some })
    Add("Player-1-0E", "Tok", "Draenor", "SHAMAN", top, 30 * 3600, { ends = ends, slots = Slots({ 0, 0 }, { 0, 0 }, { 0, 0 }) })
    Add("Player-1-0F", "Youngling", "Draenor", "MONK", 45, 9 * day, { ends = ends - week, slots = {} })
    Add("Player-1-10", "Oldhand", "Kazzak", "EVOKER", top, 120 * day, { ends = ends - 17 * week, season = season - 1, slots = best })
end

-- The rows of the loot table's Characters page: the played character's, and the others'.
function W.CharacterRows()
    local mine, others = nil, {}
    local function Walk(frame)
        if not frame.__shown then
            return
        end
        if type(frame.character) == "table" then
            if frame.character.mine then
                mine = frame
            else
                others[#others + 1] = frame
            end
        end
        for _, child in ipairs(frame.__children or {}) do
            Walk(child)
        end
    end
    if BetterGreatVaultLootTable then
        Walk(BetterGreatVaultLootTable)
    end
    return mine, others
end

-- An evening's look at the other characters: the page opened, every row pointed at and clicked, a menu
-- for each, one character removed, the played one untracked and tracked again. Notes what the page
-- listed on the way in W.characters.
local function PlayCharacters()
    local seen = { menus = 0, tooltips = 0 }
    W.characters = seen
    W.Slash("alts")
    M.Run(1)
    local mine, others = W.CharacterRows()
    seen.mine, seen.others = mine ~= nil, #others
    local rows = { mine }
    for _, row in ipairs(others) do
        rows[#rows + 1] = row
    end
    for _, row in ipairs(rows) do
        W.Point(row)
        M.Run(0.1)
        seen.tooltips = seen.tooltips + (GameTooltip.__shown and GameTooltip:GetOwner() == row and 1 or 0)
        W.Click(row)
        local menus = #W.menus
        W.Click(row, "RightButton")
        seen.menus = seen.menus + #W.menus - menus
        M.Run(0.1)
    end
    -- the last entry of the menu a row opens: "Remove from the list", or "Track this character"
    local function Choose(row)
        W.Click(row, "RightButton")
        local entries = W.menus[#W.menus] and W.menus[#W.menus].entries or {}
        local entry = entries[#entries]
        if entry and entry.choose then
            M.Invoke("addon", entry.choose)
            M.Run(0.5)
        end
        return entry
    end
    if others[1] then
        seen.removed = others[1].character.key
        Choose(others[1])
        _, others = W.CharacterRows()
        seen.left = #others
    end
    mine = W.CharacterRows()
    if mine then
        local entry = Choose(mine)
        seen.untracked = W.CharacterRows() == nil
        if entry and entry.choose then
            M.Invoke("addon", entry.choose)
            M.Run(0.5)
        end
        seen.tracked = W.CharacterRows() ~= nil
    end
    W.Point(nil)
end

-- Points at each of the vault's slots, long enough for its case to open, and clicks some.
local function PlayVault()
    for index, slot in ipairs(WeeklyRewardsFrame.Activities) do
        local hit = slot.bgvHit or slot
        if slot:IsVisible() then
            W.Point(hit)
            M.Run(index % 3 == 0 and 1.6 or 0.2)
            if index % 4 == 0 then
                W.Click(hit)
                M.Run(0.4)
                local loot = BetterGreatVaultLootTable
                if loot and loot:IsVisible() then
                    Wheel(loot)
                    loot:Hide()
                end
            end
        end
    end
    W.Point(nil)
    M.Run(1)
end

-- Watches the loot table's rows for `seconds`, frame by frame: how many lines came in, how long after the
-- first of them the last was in place, and any that went back on its way (a line seen fainter than before).
function W.WatchRows(seconds)
    local seen = { lines = 0, back = 0, away = 0, from = nil, till = nil }
    local best = {}
    local list
    for _, child in ipairs({ BetterGreatVaultLootTable:GetChildren() }) do
        if child.__kind == "ScrollFrame" then
            list = child:GetChildren()
        end
    end
    for frame = 1, math.floor(seconds * 60) do
        M.Step()
        seen.away = 0
        for _, row in ipairs({ list:GetChildren() }) do
            if row:IsVisible() and row.bgvKind and row.bgvKind ~= "message" then
                local key = row.bgvKind .. ":" .. tostring(row.bgvItem) .. ":" .. tostring(row.bgvItemLevel) .. ":"
                    .. tostring(row.bgvGroup) .. ":" .. tostring(row.bgvText)
                local alpha = row:GetAlpha()
                if not best[key] then
                    seen.lines = seen.lines + 1
                    seen.from = seen.from or frame
                elseif alpha < best[key] - 0.001 then
                    seen.back = seen.back + 1
                end
                best[key] = math.max(best[key] or 0, alpha)
                if alpha < 1 then
                    seen.away = seen.away + 1
                    seen.till = frame
                end
            end
        end
    end
    seen.time = seen.till and (seen.till - seen.from) / 60 or 0
    return seen
end

-- An evening with the addon. `step(name)` is told before each part.
function W.Session(step)
    step = step or Noop
    step("login")
    W.Alts()
    W.Login()
    M.Run(6)
    step("minimap button")
    local button = BetterGreatVaultMinimapButton
    if button then
        W.Point(button)
        M.Run(1)
        M.RunScript(button, "OnDragStart")
        M.Run(0.1)
        M.RunScript(button, "OnDragStop")
        W.Point(nil)
        M.Run(0.5)
        for _, name in ipairs({ "LeftButton", "MiddleButton", "RightButton" }) do
            W.Click(button, name)
            M.Run(1)
            W.Click(button, name)
            M.Run(0.3)
        end
    end
    step("addon compartment and data bar")
    local row = M.Invoke("client", CreateFrame, "Button", "CompartmentRow", UIParent) and CompartmentRow
    M.Invoke("client", BetterGreatVault_OnAddonCompartmentEnter or Noop, "BetterGreatVault", row)
    M.Run(0.5)
    M.Invoke("client", BetterGreatVault_OnAddonCompartmentLeave or Noop, "BetterGreatVault", row)
    for _ = 1, 2 do
        M.Invoke("client", BetterGreatVault_OnAddonCompartmentClick or Noop, "BetterGreatVault", "MiddleButton")
        M.Run(0.5)
    end
    if W.brokerObject then
        M.Invoke("client", W.brokerObject.OnEnter, row)
        M.Run(0.5)
        M.Invoke("client", W.brokerObject.OnLeave, row)
        for _ = 1, 2 do
            M.Invoke("client", W.brokerObject.OnClick, row, "RightButton")
            M.Run(0.5)
        end
        SettingsPanel:Hide()
    end
    step("vault")
    if not WeeklyRewardsFrame or not WeeklyRewardsFrame:IsShown() then
        WeeklyRewards_Show()
    end
    M.Run(2)
    PlayVault()
    step("the vault's events")
    for _, event in ipairs({ "WEEKLY_REWARDS_UPDATE", "CHALLENGE_MODE_COMPLETED", "CHALLENGE_MODE_MAPS_UPDATE",
        "PLAYER_LOOT_SPEC_UPDATED", "EJ_LOOT_DATA_RECIEVED" }) do
        M.Fire(event)
        M.Run(0.3)
    end
    M.Fire("PLAYER_SPECIALIZATION_CHANGED", "player")
    M.Run(2)
    step("loot table")
    M.Invoke("addon", BetterGreatVault_OnBinding or Noop, "loot")
    local loot = BetterGreatVaultLootTable
    if loot then
        W.rows.table = W.WatchRows(2)
        W.Explore(loot, 150)
        Wheel(loot)
        M.RunScript(loot, "OnKeyDown", "ESCAPE")
    end
    M.Invoke("client", HideUIPanel, WeeklyRewardsFrame)
    M.Run(1)
    step("loot database")
    W.Slash("db")
    if loot then
        W.rows.database = W.WatchRows(3)
        W.Explore(loot, 150)
        Wheel(loot)
        loot:Hide()
    end
    M.Run(0.5)
    step("other characters")
    PlayCharacters()
    if loot then
        W.Explore(loot, 40)
        W.Slash("alts")
        Wheel(loot)
        loot:Hide()
    end
    M.Run(0.5)
    step("settings")
    M.Invoke("addon", BetterGreatVault_OnBinding or Noop, "settings")
    M.Run(1)
    if W.settingsPage then
        W.Explore(W.settingsPage, 200, 0.4)
        Wheel(W.settingsPage)
    end
    SettingsPanel:Hide()
    ColorPickerFrame:Hide()
    M.Run(0.5)
    step("a slot unlocks")
    local turn = W.BGV.Minimap.Turn
    W.BGV.Minimap.Turn = function()
        W.calls.Turn = W.calls.Turn + 1
        return M.Invoke("addon", turn)
    end
    W.Progress(3, 1)
    M.Run(2)
    W.Point(button)
    M.Run(1)
    W.Point(nil)
    M.Run(2)
    W.Progress(6, 0)
    M.Run(2)
    step("chat commands")
    for _, text in ipairs({ "", "status", "debug", "debug", "refresh", "replay", "perf", "news", "nonsense", "reset" }) do
        W.Slash(text)
    end
    if BetterGreatVaultNews then
        W.Explore(BetterGreatVaultNews, 5)
        BetterGreatVaultNews:Hide()
    end
    step("the week turns")
    W.TurnWeek()
    M.Fire("WEEKLY_REWARDS_UPDATE")
    M.Run(4)
    WeeklyRewards_Show()
    M.Run(1)
    M.Invoke("client", HideUIPanel, WeeklyRewardsFrame)
    M.Fire("PLAYER_ENTERING_WORLD", false, false)
    M.Run(10)
    step("rewards at the vault")
    W.RollRewards(true)
    M.Fire("WEEKLY_REWARDS_UPDATE")
    WeeklyRewards_Show()
    M.Run(8)
    PlayVault()
    for _, collect in ipairs({ WeeklyRewardsFrame.ConcessionsFrame.Rewards:GetChildren() }) do
        W.Point(collect)
        M.Run(1.5)
        W.Point(nil)
        M.Run(1)
    end
    M.Invoke("client", HideUIPanel, WeeklyRewardsFrame)
    step("rewards away from the vault")
    W.week.interacting, M.weekly.canClaim = false, false
    WeeklyRewards_Show()
    M.Run(2)
    M.Invoke("client", HideUIPanel, WeeklyRewardsFrame)
    W.week.interacting = true
    W.RollRewards(false)
    M.Fire("WEEKLY_REWARDS_UPDATE")
    step("a new season")
    M.mythicPlus.season = -1
    M.Fire("CHALLENGE_MODE_MAPS_UPDATE")
    WeeklyRewards_Show()
    M.Run(1)
    M.mythicPlus.season = 19
    M.Fire("CHALLENGE_MODE_MAPS_UPDATE")
    M.Run(1)
    PlayVault()
    M.Invoke("client", HideUIPanel, WeeklyRewardsFrame)
    step("in combat")
    W.combat = true
    W.Slash("db")
    M.Run(1)
    if loot then
        loot:Hide()
    end
    W.Slash("news")
    if BetterGreatVaultNews then
        BetterGreatVaultNews:Hide()
    end
    WeeklyRewards_Show()
    M.Run(1)
    M.Invoke("client", HideUIPanel, WeeklyRewardsFrame)
    W.combat = false
    M.Run(2)
    step("logging out")
    M.Fire("PLAYER_LOGOUT")
end

-- Reward day: the vault opened `wait` seconds after the week turned, time in which the addon got its reveal
-- ready (UI.PrepareReveal). `interrupt(on)` (optional) is held on for the first ten of them. Returns the
-- journal reads: during the interruption, in the whole wait, and once the vault opened; and what the
-- addon measured of the reveal (milliseconds of the model's journal, passes that filled the reels after).
function W.RewardDay(wait, interrupt)
    local function Reads()
        return M.CallCount("addon", "EJ_SelectInstance") + M.CallCount("client", "EJ_SelectInstance")
    end
    W.Login()
    M.Run(10)
    W.TurnWeek()
    M.Fire("WEEKLY_REWARDS_UPDATE")
    local seen, before = {}, Reads()
    if interrupt then
        interrupt(true)
        M.Run(10)
        seen.held = Reads() - before
        interrupt(false)
    end
    M.Run(wait)
    seen.ahead = Reads() - before
    seen.idle = wait > 5 and W.Measure(M.Run, 5) or nil
    W.RollRewards(true)
    M.Fire("WEEKLY_REWARDS_UPDATE")
    before = Reads()
    seen.work = W.Measure(function()
        WeeklyRewards_Show()
        M.Run(6)
    end)
    seen.reveal = Reads() - before
    local last = W.BGV.UI.lastReveal or {}
    seen.open, seen.passes = last.open, last.passes
    seen.shown = 0
    for _, slot in ipairs(WeeklyRewardsFrame.Activities) do
        seen.shown = seen.shown + (slot.bgvFX and slot.bgvFX.claim and slot.bgvFX.landedAt and 1 or 0)
    end
    -- one is chosen: the vault opened again shows the new week, its slots with their text and tooltips
    HideUIPanel(WeeklyRewardsFrame)
    M.Run(1)
    W.RollRewards(false)
    M.Fire("WEEKLY_REWARDS_UPDATE")
    M.Run(2)
    WeeklyRewards_Show()
    M.Run(1)
    seen.captions, seen.hits = 0, 0
    for _, slot in ipairs(WeeklyRewardsFrame.Activities) do
        if slot.bgvSlot and slot.bgvProgress and slot.bgvProgress:IsVisible() then
            seen.captions = seen.captions + 1
        end
        if slot.bgvSlot and slot.bgvHit and slot.bgvHit:IsVisible() then
            seen.hits = seen.hits + 1
        end
    end
    HideUIPanel(WeeklyRewardsFrame)
    return seen
end

-- The week turns while the player is on, after the vault was opened: opened again, it holds rewards that
-- still load. On their slots until they open, frame by frame: last week's text, and Blizzard's own reward
-- button within reach (its tooltip would give the reward away).
function W.ResetWhileOn()
    W.Login()
    M.Run(6)
    WeeklyRewards_Show()
    M.Run(2)
    HideUIPanel(WeeklyRewardsFrame)
    M.Run(1)
    W.TurnWeek()
    W.RollRewards(true)
    M.Fire("WEEKLY_REWARDS_UPDATE")
    WeeklyRewards_Show()
    local seen = { looks = 0, texts = 0, bare = 0, opened = 0 }
    for _ = 1, 480 do
        M.Step()
        for _, slot in ipairs(WeeklyRewardsFrame.Activities) do
            if W.BGV.Case.IsCovered(slot) then
                seen.looks = seen.looks + 1
                seen.texts = seen.texts + (slot.bgvProgress and slot.bgvProgress:IsVisible() and 1 or 0)
                seen.bare = seen.bare + (slot.bgvHit and slot.bgvHit:IsVisible() and 0 or 1)
            end
        end
    end
    for _, slot in ipairs(WeeklyRewardsFrame.Activities) do
        seen.opened = seen.opened + (W.BGV.Case.IsOpen(slot) and 1 or 0)
    end
    HideUIPanel(WeeklyRewardsFrame)
    return seen
end

-- A login in the first minutes of Season 3: the game says there's no season until its Mythic+ data is
-- in. How often the loot lists were read again, for each step, and the season's Mythic raid level.
function W.NewSeason()
    local rewards, seen = W.BGV.Rewards, {}
    local reads, original = 0, rewards.InvalidateIcons
    rewards.InvalidateIcons = function(...)
        reads = reads + 1
        return original(...)
    end
    local function Note(name)
        seen[#seen + 1] = { name = name, reads = reads, season = rewards.CurrentSeason() or 0 }
        reads = 0
    end
    BetterGreatVaultCharDB = { rewardData = { season = 18 } }
    M.mythicPlus.season = -1
    W.Login()
    M.Run(1)
    W.Slash("db")
    M.Run(3)
    Note("before")
    M.mythicPlus.season = 19
    M.Fire("CHALLENGE_MODE_MAPS_UPDATE")
    M.Run(3)
    Note("named")
    M.Fire("CHALLENGE_MODE_MAPS_UPDATE")
    M.Run(1)
    Note("again")
    rewards.InvalidateIcons = original
    return seen
end

-- Fires `event` `times` times, one a frame, then lets things settle.
function W.Storm(event, times, ...)
    for _ = 1, times do
        M.Fire(event, ...)
        M.Step()
    end
    M.Run(1)
end

-- The addon's frames whose OnUpdate runs now: what it costs every frame.
function W.Running()
    local list = {}
    for _, frame in ipairs(M.frames) do
        if frame.__owner == "addon" and frame.__scripts.OnUpdate and frame:IsVisible() then
            list[#list + 1] = frame.__name or frame.__kind
        end
    end
    return list
end

-- Counts the instructions the addon's code runs in fn(), the game's functions it calls among them. The
-- count is taken every STRIDE instructions: the hook's own few are counted too, so a short stride
-- would mostly measure the hook.
local STRIDE = 1000

function W.Measure(fn, ...)
    W.work = 0
    debug.sethook(function()
        if W.who == "addon" then
            W.work = W.work + STRIDE
        end
    end, "", STRIDE)
    fn(...)
    debug.sethook()
    return W.work
end

-- What parts of an evening cost: { name, instructions, per what }.
function W.Costs()
    local costs = {}
    local function Note(name, work, unit)
        costs[#costs + 1] = { name = name, work = work, unit = unit }
    end
    W.Alts()
    Note("logging in", W.Measure(function()
        W.Login()
        M.Run(6)
    end), "in all")
    Note("everything closed", W.Measure(M.Run, 10) / 600, "a frame")
    local EVENTS = { "WEEKLY_REWARDS_UPDATE", "CHALLENGE_MODE_MAPS_UPDATE", "CHALLENGE_MODE_COMPLETED", "EJ_LOOT_DATA_RECIEVED",
        "GET_ITEM_INFO_RECEIVED", "PLAYER_SPECIALIZATION_CHANGED", "PLAYER_LOOT_SPEC_UPDATED", "PLAYER_ENTERING_WORLD" }
    local ARGUMENTS = { GET_ITEM_INFO_RECEIVED = 1, PLAYER_SPECIALIZATION_CHANGED = "party1", PLAYER_ENTERING_WORLD = false }
    for _, event in ipairs(EVENTS) do
        Note(event .. ", all closed", W.Measure(W.Storm, event, 200, ARGUMENTS[event]) / 200, "an event")
    end
    W.Progress(3, 1)
    M.Run(1.1)
    Note("a slot unlocked, the button's handle turning", W.Measure(M.Run, 2) / 120, "a frame")
    M.Run(1)
    Note("opening the vault, first time", W.Measure(function()
        WeeklyRewards_Show()
        M.Run(4)
    end), "in all")
    Note("the vault open", W.Measure(M.Run, 10) / 600, "a frame")
    for _, event in ipairs(EVENTS) do
        Note(event .. ", vault open", W.Measure(W.Storm, event, 200, ARGUMENTS[event]) / 200, "an event")
    end
    M.Run(5)
    local slot = WeeklyRewardsFrame:GetActivityFrame(1, 1)
    W.Point(slot.bgvHit)
    M.Run(0.1)
    Note("a slot opening and spinning", W.Measure(M.Run, 2) / 120, "a frame")
    W.Point(nil)
    M.Run(3)
    Note("the vault open, after it closed", W.Measure(M.Run, 10) / 600, "a frame")
    WeeklyRewardsFrame:Hide()
    Note("opening the vault again", W.Measure(function()
        WeeklyRewards_Show()
        M.Run(4)
    end), "in all")
    WeeklyRewardsFrame:Hide()
    if W.BGV.Characters then -- (an older version, measured for comparison, has none)
        W.BGV.Characters.ForgetShown()
    end
    WeeklyRewards_Show()
    M.Run(0.5)
    Note("all nine slots' changes playing", W.Measure(M.Run, 2.5) / 150, "a frame")
    M.Run(4)
    Note("the vault open, after they played", W.Measure(M.Run, 10) / 600, "a frame")
    Note("opening the loot table", W.Measure(function()
        M.Invoke("addon", BetterGreatVault_OnBinding, "loot")
        M.Run(3)
    end), "in all")
    Note("the loot table open", W.Measure(M.Run, 10) / 600, "a frame")
    M.Invoke("addon", BetterGreatVault_OnBinding, "loot")
    WeeklyRewardsFrame:Hide()
    Note("opening the characters, eight of them", W.Measure(function()
        W.Slash("alts")
        M.Run(1)
    end), "in all")
    Note("the characters open", W.Measure(M.Run, 10) / 600, "a frame")
    Note("WEEKLY_REWARDS_UPDATE, the characters open", W.Measure(W.Storm, "WEEKLY_REWARDS_UPDATE", 200) / 200, "an event")
    BetterGreatVaultLootTable:Hide()
    Note("opening the settings", W.Measure(function()
        M.Invoke("addon", BetterGreatVault_OnBinding, "settings")
        M.Run(1)
    end), "in all")
    Note("the settings open", W.Measure(M.Run, 10) / 600, "a frame")
    SettingsPanel:Hide()
    W.Point(BetterGreatVaultMinimapButton)
    M.Run(1)
    Note("the minimap popup open", W.Measure(M.Run, 5) / 300, "a frame")
    W.Point(nil)
    M.Run(1)
    -- the last slots of the week: everything unlocked, and the lights run down the frame
    for _, kind in ipairs({ 1, 3, 6 }) do
        W.Progress(kind, 8)
        M.Run(1.1)
    end
    M.Run(4)
    WeeklyRewards_Show()
    M.Run(0.5)
    -- the unlocks take up to 4.5 seconds, the lights after them 3.3
    local most, all = 0, 0
    for _ = 1, 85 do
        local work = W.Measure(M.Run, 0.1) / 6
        most, all = math.max(most, work), all + work
    end
    Note("all nine unlocked: the lights and the rest", all / 85, "a frame")
    Note("... at their busiest", most, "a frame")
    Note("the vault open, after the lights", W.Measure(M.Run, 10) / 600, "a frame")
    WeeklyRewardsFrame:Hide()
    Note("everything closed again", W.Measure(M.Run, 10) / 600, "a frame")
    return costs
end
