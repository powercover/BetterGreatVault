local _, BGV = ...

-- The loot table's "Characters" page: the account's characters (Characters.lua), one row each, with this
-- week's nine slots as chips like the minimap popup's, the rewards waiting in their vaults and when each was
-- last played. LootTable.lua owns the window, the list and its scrolling; this file makes and paints the rows.
BGV.CharacterPage = {}

local Page = BGV.CharacterPage
local Utils = BGV.Utils
local L = BGV.L

local ROWS = { "Raid", "Activities", "World" }
local PAD, GAP, CHIP_GAP = 12, 16, 4
local CHIP_MIN, CHIP_MAX = 40, 62
local CHIP_WELL = 46 -- chips this wide leave the next room to the rewards' column, up to STATUS_MORE
local STATUS_MORE = 20

-- The rows not in use; the loot table takes from here and puts back.
Page.pool = {}

-- --- what it says -----------------------------------------------------------------------------------------

local function CategoryName(row)
    return BGV.GreatVault.CategoryName(Utils.ThresholdType(row))
end

-- What a saved slot was unlocked with: the raid's difficulty, the key's level, the world's tier.
local function Qualifier(slot)
    return BGV.GreatVault.QualifierText({ type = Utils.ThresholdType(slot.row), level = slot.level, activityTierID = slot.tier })
end

local function LastSeen(character)
    if character.mine then
        return L["Now"]
    end
    local ago = character.ago
    if not ago then
        return ""
    end
    if ago >= 86400 then
        return string.format(L["%dd ago"], math.floor(ago / 86400))
    end
    if ago >= 3600 then
        return string.format(L["%dh ago"], math.floor(ago / 3600))
    end
    return string.format(L["%dm ago"], math.max(1, math.floor(ago / 60)))
end

-- The item levels of slots, the highest first, each once: "344, 334 x2". Empty when none is known.
local function Levels(slots)
    local count, levels = {}, {}
    for _, slot in ipairs(slots) do
        local level = slot.itemLevel
        if level then
            if not count[level] then
                levels[#levels + 1] = level
            end
            count[level] = (count[level] or 0) + 1
        end
    end
    table.sort(levels, function(one, other)
        return one > other
    end)
    for index, level in ipairs(levels) do
        levels[index] = count[level] > 1 and string.format(L["%s x%d"], tostring(level), count[level]) or tostring(level)
    end
    return table.concat(levels, ", ")
end

-- The characters to list, the page's line about them, and what else it has to say.
function Page.Model()
    local list, left = BGV.Characters.List()
    local waiting, others, mine = 0, 0, false
    for _, character in ipairs(list) do
        waiting = waiting + (character.waiting and 1 or 0)
        if character.mine then
            mine = true
        else
            others = others + 1
        end
    end
    local notes = {}
    if others == 0 then
        notes[#notes + 1] = L["Your other characters are listed here once you've logged in to them."]
    end
    if left > 0 then
        notes[#notes + 1] = string.format(L["Below the maximum level, not listed: %d"], left)
    end
    if not mine and BetterGreatVaultDB and BetterGreatVaultDB.trackCharacter == false then
        notes[#notes + 1] = L["This character isn't tracked (settings)."]
    end
    return list, waiting > 0 and string.format(L["%d with rewards waiting"], waiting) or L["No rewards waiting"], notes
end

-- --- the columns -------------------------------------------------------------------------------------------

function Page.RowHeight()
    return 40 + 2 * Utils.FontOffset()
end

-- Where the columns of a row this wide are: `name`, `groups` (the vault's three rows, each of three chips
-- `chip` wide), `status` and `seen`, each with its width. With no room for it, as with a large text in a
-- narrow window, `seen` is left to the tooltip.
local function Columns(width)
    local scale = Utils.FontScale(10)
    local status, seen = math.floor(136 * scale + 0.5), math.floor(78 * scale + 0.5)
    local free = width - 2 * PAD - math.floor(140 * scale) - status - 4 * GAP - 6 * CHIP_GAP
    if free - seen < 9 * CHIP_MIN then
        seen = 0
    end
    free = free - seen
    local more = math.max(0, math.min(math.floor(STATUS_MORE * scale + 0.5), free - 9 * CHIP_WELL))
    status, free = status + more, free - more
    local chip = math.max(CHIP_MIN, math.min(CHIP_MAX, math.floor(free / 9)))
    local columns = { chip = chip, groups = {}, groupWidth = 3 * chip + 2 * CHIP_GAP, statusWidth = status, seenWidth = seen }
    columns.seen = width - PAD - seen
    columns.status = columns.seen - (seen > 0 and GAP or 0) - status
    for index = 3, 1, -1 do
        columns.groups[index] = (columns.groups[index + 1] or columns.status) - GAP - columns.groupWidth
    end
    columns.name = PAD
    columns.nameWidth = math.max(40, columns.groups[1] - GAP - PAD)
    return columns
end

function Page.CreateHeader(parent)
    local header = CreateFrame("Frame", nil, parent)
    header:SetAllPoints(parent)
    header.labels = {}
    for _, key in ipairs({ "name", 1, 2, 3, "status", "seen" }) do
        local label = Utils.FontString(header, "OVERLAY", "NormalSmall")
        label:SetTextColor(0.66, 0.66, 0.7)
        label:SetJustifyH("LEFT")
        label:SetWordWrap(false)
        header.labels[key] = label
    end
    header.labels.name:SetText(Utils.Upper(L["Character"]))
    header.labels.status:SetText(Utils.Upper(L["Rewards"]))
    header.labels.seen:SetText(Utils.Upper(L["Last seen"]))
    for index, row in ipairs(ROWS) do
        header.labels[index]:SetText(Utils.Upper(CategoryName(row)))
    end
    return header
end

-- `inset`: where the rows start in the header.
function Page.PlaceHeader(header, width, inset)
    local columns = Columns(width)
    local function Place(label, x, room)
        label:SetPoint("LEFT", header, "LEFT", inset + x, 0)
        label:SetWidth(room)
    end
    Place(header.labels.name, columns.name, columns.nameWidth)
    for index, x in ipairs(columns.groups) do
        Place(header.labels[index], x, columns.groupWidth)
    end
    Place(header.labels.status, columns.status, columns.statusWidth)
    header.labels.seen:SetShown(columns.seenWidth > 0)
    Place(header.labels.seen, columns.seen, math.max(1, columns.seenWidth))
end

-- --- the rows ----------------------------------------------------------------------------------------------

local function OpenMenu(row)
    local character = row.character
    if not (character and MenuUtil and type(MenuUtil.CreateContextMenu) == "function") then
        return
    end
    MenuUtil.CreateContextMenu(row, Utils.Protect("menu", function(_, root)
        root:CreateTitle(Utils.ClassColorText(character.class, character.name))
        if character.mine then
            -- it would be back with the vault's next update: it's kept, or it isn't
            Utils.MenuCheckbox(root, L["Track this character"], function()
                return BetterGreatVaultDB.trackCharacter ~= false
            end, function()
                BGV.Characters.SetTracked(BetterGreatVaultDB.trackCharacter == false)
            end)
            return
        end
        root:CreateButton(L["Remove from the list"], Utils.Protect("menu", function()
            BGV.Characters.Forget(character.key)
        end))
    end))
end

function Page.Create(parent)
    local row = CreateFrame("Button", nil, parent)
    row:RegisterForClicks("RightButtonUp")
    row.stripe = Utils.Pixel(row, "BACKGROUND", 1, 1, 1, 0.025)
    row.stripe:SetDrawLayer("BACKGROUND", -1)
    row.stripe:SetAllPoints()
    -- Rewards waiting: a wash and an edge in the accent color, as in the minimap popup.
    row.wash = Utils.Pixel(row, "BACKGROUND", 1, 1, 1, 1)
    row.wash:SetAllPoints()
    row.edge = Utils.Pixel(row, "ARTWORK", 1, 1, 1, 1)
    row.edge:SetWidth(2)
    row.edge:SetPoint("TOPLEFT")
    row.edge:SetPoint("BOTTOMLEFT")
    row.hover = Utils.Pixel(row, "HIGHLIGHT", 1, 1, 1, 0.12)
    row.hover:SetAllPoints()
    local function Text(font)
        local text = Utils.FontString(row, "OVERLAY", font)
        text:SetJustifyH("LEFT")
        text:SetWordWrap(false)
        return text
    end
    row.name, row.realm = Text("Highlight"), Text("HighlightSmall")
    row.status, row.levels = Text("HighlightSmall"), Text("HighlightSmall")
    row.seen = Text("HighlightSmall")
    row.chips = {}
    for group = 1, #ROWS do
        row.chips[group] = {}
        for index = 1, 3 do
            row.chips[group][index] = Utils.CreateChip(row, CHIP_MIN, 20, Text("HighlightSmall"))
        end
    end
    Utils.Script(row, "OnLeave", function(self)
        if GameTooltip and GameTooltip:GetOwner() == self then
            GameTooltip:Hide()
        end
    end)
    Utils.Script(row, "OnClick", function(self, button)
        if button == "RightButton" then
            OpenMenu(self)
        end
    end)
    return row
end

-- Two lines of text, one above the other, or `upper` alone in the middle.
local function Stack(row, upper, lower, x, width)
    local both = (lower:GetText() or "") ~= ""
    upper:ClearAllPoints()
    lower:ClearAllPoints()
    if both then
        upper:SetPoint("BOTTOMLEFT", row, "LEFT", x, 0)
        lower:SetPoint("TOPLEFT", row, "LEFT", x, -3)
    else
        upper:SetPoint("LEFT", row, "LEFT", x, 0)
    end
    upper:SetWidth(width)
    lower:SetWidth(width)
    lower:SetShown(both)
end

function Page.Paint(row, character, width, even, accent)
    local columns = Columns(width)
    local r, g, b = accent[1], accent[2], accent[3]
    row.character = character
    row:SetSize(width, Page.RowHeight())
    row.hover:SetVertexColor(r, g, b, 0.12)
    row.stripe:SetShown(even and not character.waiting)
    row.wash:SetShown(character.waiting)
    row.wash:SetVertexColor(r, g, b, 0.1)
    row.edge:SetShown(character.waiting)
    row.edge:SetVertexColor(r, g, b, 1)

    row.name:SetText(Utils.ClassColorText(character.class, character.name)
        .. (character.belowTop and "  |cff8a8a8e" .. character.level .. "|r" or ""))
    row.name:SetTextColor(0.96, 0.96, 0.96)
    row.realm:SetText(character.realm or "")
    row.realm:SetTextColor(0.55, 0.55, 0.58)
    Stack(row, row.name, row.realm, columns.name, columns.nameWidth)

    local height = 20 + Utils.FontOffset()
    for group, name in ipairs(ROWS) do
        local slots = {}
        for _, slot in ipairs(character.slots) do
            if slot.row == name and type(slot.index) == "number" then
                slots[slot.index] = slot
            end
        end
        for index, chip in ipairs(row.chips[group]) do
            local slot = slots[index]
            Utils.ShowChip(chip, slot ~= nil)
            if slot then
                Utils.SizeChip(chip, columns.chip, height)
                chip.fill:SetPoint("LEFT", row, "LEFT", columns.groups[group] + (index - 1) * (columns.chip + CHIP_GAP), 0)
                local unlocked = slot.progress >= slot.threshold
                Utils.PaintChip(chip, accent, unlocked and (slot.itemLevel and tostring(slot.itemLevel) or Qualifier(slot) or L["Unlocked"]) or nil,
                    slot.progress, slot.threshold)
            end
        end
    end

    if character.waiting then
        row.status:SetText(L["Rewards waiting"])
        row.status:SetTextColor(1, 0.82, 0)
        row.levels:SetText(character.earned and Levels(character.earned) or "")
        row.levels:SetTextColor(0.9, 0.9, 0.92)
    else
        local total = #character.slots
        row.status:SetText(total > 0 and string.format(L["%d of %d unlocked"], character.unlocked, total) or "-")
        row.status:SetTextColor(0.55, 0.55, 0.58)
        row.levels:SetText("")
    end
    Stack(row, row.status, row.levels, columns.status, columns.statusWidth)

    row.seen:SetShown(columns.seenWidth > 0)
    row.seen:SetPoint("LEFT", row, "LEFT", columns.seen, 0)
    row.seen:SetWidth(math.max(1, columns.seenWidth))
    row.seen:SetText(LastSeen(character))
    row.seen:SetTextColor(0.7, 0.7, 0.72)
end

-- --- the tooltip -------------------------------------------------------------------------------------------

-- One line for each of the vault's rows: what its slots give and what for, or how far they are.
local function AddSlots(slots)
    for _, name in ipairs(ROWS) do
        local parts = {}
        for _, slot in ipairs(slots) do
            if slot.row == name then
                if slot.progress < slot.threshold then
                    parts[#parts + 1] = string.format("|cff8a8a8e%d/%d|r", slot.progress, slot.threshold)
                elseif slot.itemLevel then
                    local qualifier = Qualifier(slot)
                    parts[#parts + 1] = qualifier and string.format("%d (%s)", slot.itemLevel, qualifier) or tostring(slot.itemLevel)
                else
                    parts[#parts + 1] = Qualifier(slot) or L["Unlocked"]
                end
            end
        end
        if #parts > 0 then
            GameTooltip:AddDoubleLine(CategoryName(name), table.concat(parts, ", "), 0.7, 0.7, 0.74, 0.96, 0.96, 0.96)
        end
    end
end

function Page.ShowTooltip(row)
    local character = row.character
    if not character or not GameTooltip then
        return
    end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddDoubleLine(Utils.ClassColorText(character.class, character.name), character.realm or "", 1, 1, 1, 0.7, 0.7, 0.74)
    if character.waiting then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L["Rewards waiting"], 1, 0.82, 0)
        AddSlots(character.earned or {})
    end
    if #character.slots > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L["This week"], 1, 0.82, 0)
        AddSlots(character.slots)
    end
    GameTooltip:AddLine(" ")
    if not character.mine then
        GameTooltip:AddDoubleLine(L["Last seen"], LastSeen(character), 0.7, 0.7, 0.74, 0.96, 0.96, 0.96)
        GameTooltip:AddLine(L["Right-click to remove it from the list."], 0.55, 0.55, 0.58)
    else
        GameTooltip:AddLine(L["The character you're playing."], 0.55, 0.55, 0.58)
    end
    GameTooltip:Show()
end
