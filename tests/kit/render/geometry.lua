-- Real geometry for whole.lua's frames, for render_ui.py: anchors, sizes, scales, levels, clipping, text
-- and textures as the game has them, so the addon's windows can be drawn as they'd look. Run after
-- whole.lua and before the addon's files. W.Snapshot(root) lists what's drawn of `root`, in draw order,
-- each with its place on the screen (up is +y).
--
-- render_ui.py gives TextWidth(text, size) in units.

local M = EJModel
local Frame = getmetatable(UIParent).__index
local unpack = unpack

-- Changes with anything that can move something: rects are worked out again after it.
local stamp = 1
local function Moved()
    stamp = stamp + 1
end

local order = 0
local function Ordered(region)
    order = order + 1
    region.__order = order
    return region
end

local SCREEN_W, SCREEN_H = 1920, 1080

---------------------------------------------------------------------------------------------------
-- Making frames and regions
---------------------------------------------------------------------------------------------------

local createFrame = CreateFrame
function CreateFrame(kind, name, parent, template)
    local frame = Ordered(createFrame(kind, name, parent, template))
    frame.__isFrame = true
    frame.__level = parent and parent:GetFrameLevel() + 1 or 0
    frame.__width, frame.__height = nil, nil
    return frame
end
for _, method in ipairs({ "CreateTexture", "CreateMaskTexture", "CreateFontString" }) do
    local create = Frame[method]
    Frame[method] = function(self, name, layer, template, sublevel)
        local region = Ordered(create(self, name, layer, template, sublevel))
        region.__layer, region.__sublevel = layer or "ARTWORK", sublevel or 0
        return region
    end
end
for _, frame in ipairs(M.frames) do
    Ordered(frame).__isFrame = true
end

function Frame:SetParent(parent)
    local before = self.__parent
    local list = self.__isFrame and "__children" or "__regions"
    for index, child in ipairs(before and before[list] or {}) do
        if child == self then
            table.remove(before[list], index)
            break
        end
    end
    self.__parent = parent
    if parent then
        parent[list] = parent[list] or {}
        table.insert(parent[list], self)
        if self.__isFrame and not self.__fixedLevel then
            self:SetFrameLevel(parent:GetFrameLevel() + 1)
        end
    end
    Moved()
end

---------------------------------------------------------------------------------------------------
-- Levels and strata
---------------------------------------------------------------------------------------------------

function Frame:GetFrameLevel()
    return self.__level or 0
end
-- a frame's children keep their distance to it
function Frame:SetFrameLevel(level)
    local shift = level - (self.__level or 0)
    self.__level = level
    if shift ~= 0 then
        for _, child in ipairs(self.__children or {}) do
            child:SetFrameLevel((child.__level or 0) + shift)
        end
    end
end
function Frame:SetFrameStrata(strata)
    self.__strata = strata
end
function Frame:GetFrameStrata()
    local frame = self
    while frame do
        if frame.__strata then
            return frame.__strata
        end
        frame = frame.__parent
    end
    return "MEDIUM"
end

---------------------------------------------------------------------------------------------------
-- Places and sizes
---------------------------------------------------------------------------------------------------

function Frame:SetPoint(point, relative, relativePoint, x, y)
    if type(relative) == "number" then
        relative, relativePoint, x, y = nil, nil, relative, relativePoint
    elseif type(relativePoint) == "number" then
        relativePoint, x, y = nil, relativePoint, x
    end
    if type(relative) == "string" then
        relative = _G[relative]
    end
    self.__points = self.__points or {}
    self.__points[point] = { relative or self.__parent, relativePoint or point, x or 0, y or 0 }
    Moved()
end
function Frame:ClearAllPoints()
    self.__points = nil
    Moved()
end
function Frame:SetAllPoints(relative)
    relative = type(relative) == "table" and relative or self.__parent
    self.__points = nil
    self:SetPoint("TOPLEFT", relative, "TOPLEFT", 0, 0)
    self:SetPoint("BOTTOMRIGHT", relative, "BOTTOMRIGHT", 0, 0)
end
function Frame:GetNumPoints()
    local count = 0
    for _ in pairs(self.__points or {}) do
        count = count + 1
    end
    return count
end
function Frame:GetPoint(index)
    local names = {}
    for name in pairs(self.__points or {}) do
        names[#names + 1] = name
    end
    table.sort(names)
    local name = names[index or 1]
    if name then
        local point = self.__points[name]
        return name, point[1], point[2], point[3], point[4]
    end
end
function Frame:SetSize(width, height)
    self.__width, self.__height = width, height
    Moved()
end
function Frame:SetWidth(width)
    self.__width = width
    Moved()
end
function Frame:SetHeight(height)
    self.__height = height
    Moved()
end
function Frame:SetScale(scale)
    self.__scale = scale
    Moved()
end
function Frame:GetEffectiveScale()
    local scale, frame = 1, self
    while frame do
        scale = scale * (frame.__scale or 1)
        frame = frame.__parent
    end
    return scale
end

local TextSize

-- Left, right, bottom and top on the screen; nothing for what has no place.
local function Rect(region)
    if region == UIParent or region == nil then
        return 0, SCREEN_W, 0, SCREEN_H
    end
    if region.__rectStamp == stamp then
        local rect = region.__rect
        if rect then
            return rect[1], rect[2], rect[3], rect[4]
        end
        return nil
    end
    region.__rectStamp, region.__rect = stamp, nil -- (a loop of anchors ends here)
    local points = region.__points
    if not points then
        if region.__fill then
            points = { TOPLEFT = { region.__parent, "TOPLEFT", 0, 0 }, BOTTOMRIGHT = { region.__parent, "BOTTOMRIGHT", 0, 0 } }
        else
            return nil
        end
    end
    local scale = region:GetEffectiveScale()
    local left, right, middle, bottom, top, center
    for point, anchor in pairs(points) do
        local l, r, b, t = Rect(anchor[1])
        if l then
            local x, y = (l + r) / 2, (b + t) / 2
            local at = anchor[2]
            if at:find("LEFT") then x = l elseif at:find("RIGHT") then x = r end
            if at:find("TOP") then y = t elseif at:find("BOTTOM") then y = b end
            x, y = x + anchor[3] * scale, y + anchor[4] * scale
            if point:find("LEFT") then left = x elseif point:find("RIGHT") then right = x else middle = x end
            if point:find("TOP") then top = y elseif point:find("BOTTOM") then bottom = y else center = y end
        end
    end
    if not (left or right or middle) then
        return nil
    end
    local width, height = region.__width, region.__height
    if width == 0 then width = nil end
    if height == 0 then height = nil end
    if region.__kind == "FontString" then
        local room = width or left and right and (right - left) / scale or nil
        local w, h = TextSize(region, room)
        width, height = width or w, height or h
    end
    width, height = (width or 0) * scale, (height or 0) * scale
    if left and not right then right = left + width
    elseif right and not left then left = right - width
    elseif not left then left, right = middle - width / 2, middle + width / 2 end
    if top and not bottom then bottom = top - height
    elseif bottom and not top then top = bottom + height
    elseif not top then bottom, top = center - height / 2, center + height / 2 end
    -- what a scroll frame scrolls
    local parent = region.__parent
    if parent and parent.__scrollChild == region then
        local up = (parent.__scroll or 0) * parent:GetEffectiveScale()
        bottom, top = bottom + up, top + up
    end
    region.__rect = { left, right, bottom, top }
    return left, right, bottom, top
end
W.Rect = Rect

function Frame:GetWidth()
    local left, right = Rect(self)
    if left then
        return (right - left) / self:GetEffectiveScale()
    end
    return self.__width or 0
end
function Frame:GetHeight()
    local _, _, bottom, top = Rect(self)
    if bottom then
        return (top - bottom) / self:GetEffectiveScale()
    end
    return self.__height or 0
end
function Frame:GetSize()
    return self:GetWidth(), self:GetHeight()
end
local function Edge(which)
    return function(self)
        local edge = select(which, Rect(self))
        return edge and edge / self:GetEffectiveScale()
    end
end
Frame.GetLeft, Frame.GetRight, Frame.GetBottom, Frame.GetTop = Edge(1), Edge(2), Edge(3), Edge(4)
function Frame:GetCenter()
    local left, right, bottom, top = Rect(self)
    if left then
        local scale = self:GetEffectiveScale()
        return (left + right) / 2 / scale, (bottom + top) / 2 / scale
    end
end
function Frame:GetRect()
    local left, right, bottom, top = Rect(self)
    return left, bottom, left and right - left, left and top - bottom
end
function GetCursorPosition()
    local left, right, bottom, top = nil, nil, nil, nil
    if W.pointed then
        left, right, bottom, top = Rect(W.pointed)
    end
    if left then
        return (left + right) / 2, (bottom + top) / 2
    end
    return 10, 10
end
function GetScreenWidth()
    return SCREEN_W
end
function GetScreenHeight()
    return SCREEN_H
end
function Frame:SetScrollChild(child)
    self.__scrollChild = child
    child:ClearAllPoints()
    child:SetPoint("TOPLEFT", self, "TOPLEFT", 0, 0)
end
function Frame:GetVerticalScrollRange()
    local child = self.__scrollChild
    return child and math.max(0, child:GetHeight() - self:GetHeight()) or 0
end
local setVerticalScroll = Frame.SetVerticalScroll
function Frame:SetVerticalScroll(offset)
    self.__scroll = offset
    Moved()
    setVerticalScroll(self, offset)
end
function Frame:SetClipsChildren(clips)
    self.__clips = clips
end

---------------------------------------------------------------------------------------------------
-- Text
---------------------------------------------------------------------------------------------------

local FONTS = {
    GameFontNormal = { 12, 1, 0.82, 0 }, GameFontNormalSmall = { 10, 1, 0.82, 0 }, GameFontNormalLarge = { 16, 1, 0.82, 0 },
    GameFontNormalHuge = { 20, 1, 0.82, 0 }, GameFontHighlight = { 12, 1, 1, 1 }, GameFontHighlightSmall = { 10, 1, 1, 1 },
    GameFontHighlightLarge = { 16, 1, 1, 1 }, GameFontDisable = { 12, 0.5, 0.5, 0.5 }, GameFontDisableSmall = { 10, 0.5, 0.5, 0.5 },
}
for name, look in pairs(FONTS) do
    local font = _G[name]
    font.__size, font.__color, font.__flags = look[1], { look[2], look[3], look[4], 1 }, ""
end

function Frame:SetFont(file, size, flags)
    self.__fontFile, self.__size, self.__flags = file, size, flags or ""
    Moved()
    return true
end
function Frame:GetFont()
    local source = self
    while source and not source.__size do
        source = source.__fontObject
    end
    return "Fonts\\FRIZQT__.TTF", source and source.__size or 12, source and source.__flags or ""
end
function Frame:SetFontObject(font)
    self.__fontObject = font
    self.__color = nil
    Moved()
end
function Frame:GetFontObject()
    return self.__fontObject
end
function Frame:CopyFontObject(font)
    self.__size, self.__flags, self.__color = font.__size, font.__flags, font.__color
end
function Frame:SetTextColor(r, g, b, a)
    self.__color = { r, g, b, a or 1 }
end
function Frame:GetTextColor()
    local source = self
    while source and not source.__color do
        source = source.__fontObject
    end
    return unpack(source and source.__color or { 1, 1, 1, 1 })
end
for name, field in pairs({ JustifyH = "__justifyH", JustifyV = "__justifyV", WordWrap = "__wrap", MaxLines = "__maxLines", Spacing = "__spacing" }) do
    Frame["Set" .. name] = function(self, value)
        self[field] = value
        Moved()
    end
end

local setText = Frame.SetText
function Frame:SetText(text)
    if text ~= self.__text then
        Moved()
    end
    if self.__kind == "Button" and not self.__label then
        self.__label = self:CreateFontString(nil, "OVERLAY")
        self.__label:SetFontObject(GameFontNormal)
        self.__label:SetPoint("CENTER", self, "CENTER", 0, 0)
    end
    setText(self, text)
end
function Frame:SetFormattedText(format, ...)
    self:SetText(string.format(format, ...))
end

-- The text without its codes: colors, textures and links (a texture counts as wide as it's drawn).
local function Plain(text)
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:]*:", ""):gsub("|r", "")
    text = text:gsub("|H.-|h(.-)|h", "%1"):gsub("|n", "\n")
    return text
end
local function Width(text, size)
    local extra = 0
    text = Plain(text)
    text = text:gsub("|[TA]([^|]*)|[ta]", function(inner)
        local height = inner:match(":(%d+)") or size
        extra = extra + tonumber(height)
        return ""
    end)
    return (text == "" and 0 or TextWidth(text, size)) + extra
end

-- The pieces a line can break between: words, and each Chinese character. (Not "%S+": to some C libraries
-- a byte inside a Korean letter is a space.) Each comes with what joins it to the one before.
local function Words(paragraph)
    local words, joints, word, joint = {}, {}, "", ""
    local function Take()
        if word ~= "" then
            words[#words + 1], joints[#joints + 1] = word, joint
            word, joint = "", ""
        end
    end
    for letter in paragraph:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        local lead = letter:byte()
        if letter == " " then
            Take()
            joint = " "
        elseif lead >= 0xE4 and lead <= 0xE9 then
            Take()
            word = letter
        elseif #letter == 1 and word:byte() and word:byte() >= 0xE4 and word:byte() <= 0xE9 and letter:find("[%w|]") then
            Take()
            word = letter
        else
            word = word .. letter
        end
    end
    Take()
    return words, joints
end

-- The lines a text breaks into in `room` units (nil: as wide as it is).
local function Lines(region, room)
    local text = region.__text
    if type(text) ~= "string" or issecretvalue(text) or text == "" then
        return {}, false
    end
    local _, size = region:GetFont()
    local wrap = region.__wrap ~= false and room
    local lines, cut = {}, false
    for paragraph in (text:gsub("|n", "\n") .. "\n"):gmatch("(.-)\n") do
        if not room or Width(paragraph, size) <= room + 0.01 then
            lines[#lines + 1] = paragraph
        elseif not wrap then
            -- cut short, with an ellipsis
            local plain = Plain(paragraph)
            local letters = {}
            for letter in plain:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
                letters[#letters + 1] = letter
            end
            while #letters > 0 and Width(table.concat(letters) .. "...", size) > room do
                letters[#letters] = nil
            end
            local color = paragraph:match("^(|c%x%x%x%x%x%x%x%x)") or ""
            lines[#lines + 1] = color .. table.concat(letters) .. "..."
            cut = true
        else
            local line, color = "", ""
            local words, joints = Words(paragraph)
            for index, word in ipairs(words) do
                local longer = line == "" and word or line .. joints[index] .. word
                if line ~= "" and Width(longer, size) > room then
                    lines[#lines + 1] = color .. line
                    color = (color .. line):match(".*(|c%x%x%x%x%x%x%x%x)[^|]*$") or ""
                    line = word
                else
                    line = longer
                end
            end
            lines[#lines + 1] = color .. line
        end
    end
    local most = region.__maxLines
    while most and most > 0 and #lines > most do
        lines[#lines] = nil
        cut = true
    end
    return lines, cut
end

local LINE = 1.18 -- a line's height, in font sizes

function TextSize(region, room)
    local lines = Lines(region, room)
    local _, size = region:GetFont()
    local widest = 0
    for _, line in ipairs(lines) do
        widest = math.max(widest, Width(line, size))
    end
    return widest, #lines * size * LINE + math.max(0, #lines - 1) * (region.__spacing or 0)
end

local function Room(region)
    if region.__width and region.__width > 0 then
        return region.__width
    end
    local points = region.__points or {}
    local left = points.LEFT or points.TOPLEFT or points.BOTTOMLEFT
    local right = points.RIGHT or points.TOPRIGHT or points.BOTTOMRIGHT
    if left and right then
        return region:GetWidth()
    end
end
function Frame:GetStringWidth()
    return (TextSize(self, Room(self)))
end
function Frame:GetUnboundedStringWidth()
    return (TextSize(self))
end
Frame.GetWrappedWidth = Frame.GetStringWidth
function Frame:GetStringHeight()
    return (select(2, TextSize(self, Room(self))))
end
function Frame:IsTruncated()
    return (select(2, Lines(self, Room(self))))
end
function Frame:GetNumLines()
    return #(Lines(self, Room(self)))
end

---------------------------------------------------------------------------------------------------
-- Textures
---------------------------------------------------------------------------------------------------

-- Blizzard's atlases the addon and the vault use, with their size.
W.ATLAS = {
    ["evergreen-weeklyrewards-reward-locked"] = { 218, 125 }, ["evergreen-weeklyrewards-reward-unlocked"] = { 218, 125 },
}

function Frame:SetTexture(file, wrapH)
    file = file ~= "" and file or nil
    self.__file, self.__texture, self.__atlas, self.__solid, self.__wrapMode = file, file, nil, nil, wrapH
end
function Frame:GetTexture()
    return self.__file
end
function Frame:SetColorTexture(r, g, b, a)
    self.__solid, self.__file, self.__atlas = { r, g, b, a or 1 }, nil, nil
end
function Frame:SetAtlas(atlas, useSize)
    self.__atlas, self.__file, self.__solid = atlas, nil, nil
    if useSize and W.ATLAS[atlas] then
        self:SetSize(W.ATLAS[atlas][1], W.ATLAS[atlas][2])
    end
end
C_Texture = C_Texture or {}
C_Texture.GetAtlasInfo = function(name)
    local size = W.ATLAS[name]
    return size and { file = "atlas:" .. name, width = size[1], height = size[2], leftTexCoord = 0, rightTexCoord = 1,
        topTexCoord = 0, bottomTexCoord = 1 } or nil
end
function Frame:SetVertexColor(r, g, b, a)
    self.__tint, self.__gradient = { r, g, b, a or 1 }, nil
end
-- one colour at the left (or the bottom), another at the right (or the top): it takes the vertex colour's place
function Frame:SetGradient(orientation, from, to)
    self.__gradient = { up = orientation == "VERTICAL", from = { from:GetRGBA() }, to = { to:GetRGBA() } }
end
function Frame:SetBlendMode(mode)
    self.__blend = mode
end
function Frame:SetRotation(angle)
    self.__rotation = angle
end
function Frame:SetTexCoord(...)
    self.__coords = { ... }
end
function Frame:SetDesaturated(grey)
    self.__grey = grey and 1 or 0
end
function Frame:SetDesaturation(grey)
    self.__grey = grey
end
function Frame:AddMaskTexture(mask)
    self.__masks = self.__masks or {}
    self.__masks[mask] = true
end
function Frame:RemoveMaskTexture(mask)
    if self.__masks then
        self.__masks[mask] = nil
    end
end
function Frame:SetVertexOffset(index, x, y)
    self.__corners = self.__corners or { { 0, 0 }, { 0, 0 }, { 0, 0 }, { 0, 0 } }
    self.__corners[index] = { x, y }
end
function Frame:ClearVertexOffsets()
    self.__corners = nil
end
UPPER_LEFT_VERTEX, LOWER_LEFT_VERTEX, UPPER_RIGHT_VERTEX, LOWER_RIGHT_VERTEX = 1, 2, 3, 4
function Frame:SetNormalTexture(file)
    self.__normal = self.__normal or self:CreateTexture(nil, "ARTWORK")
    self.__normal.__fill = true
    self.__normal:SetTexture(file)
end
function Frame:SetThumbTexture(texture)
    self.__thumb = texture
end

-- Fades (UI.lua's captions, the popup): played, an alpha animation ends at once where it was going.
function Frame:SetFromAlpha(alpha)
    self.__from = alpha
end
function Frame:SetToAlpha(alpha)
    self.__to = alpha
end

---------------------------------------------------------------------------------------------------
-- What's drawn
---------------------------------------------------------------------------------------------------

local STRATA = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }
local LAYERS = { BACKGROUND = 1, BORDER = 2, ARTWORK = 3, OVERLAY = 4, HIGHLIGHT = 5 }

local function Before(a, b)
    local first, second = a.path, b.path
    for index = 1, math.max(#first, #second) do
        local one, two = first[index], second[index]
        if one == nil or two == nil then
            return one == nil and two ~= nil
        end
        if one ~= two then
            return one < two
        end
    end
    return false
end

function W.Snapshot(root)
    local list = {}
    local function Walk(frame, alpha, clip, path)
        if not frame.__shown then
            return
        end
        alpha = alpha * (frame.__alpha or 1)
        local strata, level = STRATA[frame:GetFrameStrata()] or 3, frame.__level or 0
        local scale = frame:GetEffectiveScale()
        local inside, group = clip, path
        if frame.__clips or frame.__kind == "ScrollFrame" then
            local l, r, b, t = Rect(frame)
            if l then
                inside = { math.max(clip[1], l), math.min(clip[2], r), math.max(clip[3], b), math.min(clip[4], t) }
            end
            -- what's in a clipping frame is drawn with it, under the rest at its level (the vault's captions
            -- show over the gates)
            group = { unpack(path) }
            group[#group + 1], group[#group + 2], group[#group + 3], group[#group + 4] = strata, level, 0, frame.__order
        end
        for _, region in ipairs(frame.__regions or {}) do
            local l, r, b, t
            if region.__shown and region.__kind ~= "MaskTexture" and (region.__layer ~= "HIGHLIGHT" or W.pointed == frame) then
                l, r, b, t = Rect(region)
            end
            if l and (r - l) > 0.01 and (t - b) > 0.01 then
                local item = {
                    rect = { l, r, b, t }, clip = inside, alpha = alpha * (region.__alpha or 1),
                    path = { unpack(group) }, frame = frame.__name, scale = scale,
                }
                local path_ = item.path
                path_[#path_ + 1], path_[#path_ + 2] = strata, level
                path_[#path_ + 1], path_[#path_ + 2], path_[#path_ + 3] = LAYERS[region.__layer] or 3, region.__sublevel or 0, region.__order
                if region.__kind == "FontString" then
                    item.lines = Lines(region, Room(region))
                    local _, size, flags = region:GetFont()
                    item.size, item.outline = size * scale, flags:find("OUTLINE") ~= nil
                    item.color = { region:GetTextColor() }
                    item.justify, item.justifyV = region.__justifyH or "CENTER", region.__justifyV or "MIDDLE"
                    item.leading = (size * LINE + (region.__spacing or 0)) * scale
                    if #item.lines > 0 then
                        list[#list + 1] = item
                    end
                elseif region.__file or region.__atlas or region.__solid then
                    item.file, item.atlas, item.solid = region.__file, region.__atlas, region.__solid
                    item.color, item.blend, item.rotation = region.__tint or { 1, 1, 1, 1 }, region.__blend or "BLEND", region.__rotation or 0
                    item.coords, item.corners, item.grey = region.__coords, region.__corners, region.__grey
                    item.gradient = region.__gradient
                    item.masks = {}
                    for mask in pairs(region.__masks or {}) do
                        local ml, mr, mb, mt = Rect(mask)
                        if ml then
                            item.masks[#item.masks + 1] = { file = mask.__file, rect = { ml, mr, mb, mt }, wrap = mask.__wrapMode }
                        end
                    end
                    list[#list + 1] = item
                end
            end
        end
        for _, child in ipairs(frame.__children or {}) do
            Walk(child, alpha, inside, group)
        end
    end
    Walk(root, 1, { 0, SCREEN_W, 0, SCREEN_H }, {})
    table.sort(list, Before)
    return list
end

---------------------------------------------------------------------------------------------------
-- Blizzard's vault window, laid out (Blizzard_WeeklyRewards.xml)
---------------------------------------------------------------------------------------------------

function W.PlaceVault()
    Minimap:SetSize(200, 200)
    Minimap:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -20, -20)
    local vault = WeeklyRewardsFrame
    vault:SetSize(1165, C_WeeklyRewards.HasAvailableRewards() and 737 or 657)
    vault:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    vault.HeaderFrame:SetSize(1056, 85)
    vault.HeaderFrame:SetPoint("TOP", vault, "TOP", 0, -34)
    for name, y in pairs({ RaidFrame = -149, MythicFrame = -307, WorldFrame = -470 }) do
        vault[name]:SetSize(326, 131)
        vault[name]:SetPoint("TOPLEFT", vault, "TOPLEFT", 68, y)
    end
    vault.ConcessionsFrame:SetSize(1040, 60)
    vault.ConcessionsFrame:SetPoint("BOTTOM", vault, "BOTTOM", 0, 50)
    vault.ConcessionsFrame.Rewards:SetAllPoints()
    vault.ModelScene:SetAllPoints()
    vault.Blackout:SetAllPoints()
    vault.ModelScene:SetFrameLevel(300)
    vault.BorderContainer:SetAllPoints()
    vault.BorderContainer:SetFrameLevel(1500)
    vault.BorderContainer.Border:SetPoint("TOPLEFT", -2, 4)
    vault.BorderContainer.Border:SetPoint("BOTTOMRIGHT", 2, -4)
    vault.BorderContainer.TopDecor:SetSize(229, 103)
    vault.BorderContainer.TopDecor:SetPoint("CENTER", vault.BorderContainer, "TOP", 0, -16)
    local before = {}
    for _, slot in ipairs(vault.Activities) do
        local row = ({ [3] = vault.RaidFrame, [1] = vault.MythicFrame, [6] = vault.WorldFrame })[slot.type]
        if row then
            slot:SetSize(219, 126)
            if before[row] then
                slot:SetPoint("LEFT", before[row], "RIGHT", 9, 0)
            else
                slot:SetPoint("LEFT", row, "RIGHT", 44, 3)
            end
            before[row] = slot
            slot.Background:SetDrawLayer("BACKGROUND")
            slot.Background:SetPoint("BOTTOMRIGHT")
            slot.Background:SetSize(218, 125)
            slot.Border:SetAllPoints()
            slot.Threshold:SetFontObject(GameFontNormal)
            slot.Threshold:SetPoint("TOPLEFT", 36, -16)
            slot.Progress:SetFontObject(GameFontNormal)
            slot.Progress:SetPoint("BOTTOMRIGHT", -15, 15)
            slot.CompletedIcon:SetSize(25, 24)
            slot.CompletedIcon:SetPoint("TOPLEFT", 9, -12)
            slot.CompletedActivityFlipbook:SetSize(90, 60)
            slot.CompletedActivityFlipbook:SetPoint("BOTTOMLEFT", 2, 2)
            slot.UncollectedGlow:SetSize(120, 80)
            slot.UncollectedGlow:SetPoint("BOTTOMLEFT", 2, 2)
            slot.ItemFrame:SetSize(180, 40)
            slot.ItemFrame:SetPoint("BOTTOM", 0, 12)
        end
    end
end
