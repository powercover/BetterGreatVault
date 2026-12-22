-- A model of the game's frames with real geometry, so the opening styles can be drawn to images
-- (render_case.py). Regions keep their anchors, sizes, textures and masks; Snapshot() lists what
-- would be drawn, in draw order, with each rect in screen units (y up).
if not unpack then unpack = table.unpack end
local order = 0
local LAYERS = { BACKGROUND = 1, BORDER = 2, ARTWORK = 3, OVERLAY = 4, HIGHLIGHT = 5 }
local METHODS = {}
local all = {}
local function Region(kind, parent)
  order = order + 1
  local r = { kind = kind, shown = true, alpha = 1, _parent = parent, children = {}, regions = {}, masks = {},
    level = parent and (parent.level or 0) + 1 or 0, scripts = {}, points = {}, order = order, color = { 1, 1, 1, 1 } }
  all[#all + 1] = r
  return setmetatable(r, { __index = function(_, k)
    if METHODS[k] then return METHODS[k] end
    if type(k) == "string" and k:match("^%u") and k ~= "ItemFrame" and k ~= "Background" and k ~= "ModelScene" then
      return function() end
    end
  end })
end
local function SetPoint(self, point, rel, relPoint, x, y)
  if type(rel) == "number" then rel, relPoint, x, y = nil, nil, rel, relPoint end
  if type(relPoint) == "number" then relPoint, x, y = nil, relPoint, x end
  rel = rel or self._parent
  self.points[point] = { rel = rel, relPoint = relPoint or point, x = x or 0, y = y or 0 }
end
for k, v in pairs({
  Show = function(self) self.shown = true end,
  Hide = function(self) self.shown = false end,
  SetShown = function(self, v) self.shown = v and true or false end,
  IsShown = function(self) return self.shown end,
  IsVisible = function(self) return self.shown end,
  SetAlpha = function(self, a) self.alpha = a end,
  GetAlpha = function(self) return self.alpha end,
  SetSize = function(self, w, h) self.w, self.h = w, h end,
  SetWidth = function(self, w) self.w = w end,
  SetHeight = function(self, h) self.h = h end,
  GetWidth = function(self) local l, r = self:Rect() return l and (r - l) or self.w or 0 end,
  GetHeight = function(self) local l, r, b, t = self:Rect() return b and (t - b) or self.h or 0 end,
  SetPoint = SetPoint,
  ClearAllPoints = function(self) self.points = {} end,
  SetAllPoints = function(self, rel) rel = rel or self._parent; self.points = {}; SetPoint(self, "TOPLEFT", rel, "TOPLEFT", 0, 0); SetPoint(self, "BOTTOMRIGHT", rel, "BOTTOMRIGHT", 0, 0) end,
  SetFrameLevel = function(self, v) self.level = v end,
  GetFrameLevel = function(self) return self.level end,
  SetClipsChildren = function(self, v) self.clips = v end,
  CreateTexture = function(self, _, layer, _, sub)
    local t = Region("Texture", self); t.layer, t.sublevel = layer or "ARTWORK", sub or 0
    table.insert(self.regions, t)
    return t
  end,
  CreateFontString = function(self) local t = Region("FontString", self); t.isFont = true; return t end,
  CreateMaskTexture = function(self) local m = Region("Mask", self); m.isMask = true; return m end,
  AddMaskTexture = function(self, mask) self.masks[mask] = true end,
  RemoveMaskTexture = function(self, mask) self.masks[mask] = nil end,
  SetTexture = function(self, file, wrap) self.file = file; self.wrap = wrap; self.atlas = nil; self.solid = nil end,
  SetColorTexture = function(self, r, g, b, a) self.solid = { r, g, b, a or 1 }; self.file = nil; self.atlas = nil end,
  GetTexture = function(self) return self.file end,
  SetAtlas = function(self, a) self.atlas = a; self.file = nil end,
  GetAtlas = function(self) return self.atlas end,
  SetVertexColor = function(self, r, g, b, a) self.color = { r, g, b, a or 1 } end,
  SetBlendMode = function(self, m) self.blend = m end,
  SetRotation = function(self, r) self.rotation = r end,
  SetVertexOffset = function(self, i, x, y) self.corners = self.corners or { { 0, 0 }, { 0, 0 }, { 0, 0 }, { 0, 0 } }; self.corners[i] = { x, y } end,
  ClearVertexOffsets = function(self) self.corners = nil end,
  SetTexCoord = function(self, ...) self.coords = { ... } end,
  SetScript = function(self, name, fn) self.scripts[name] = fn end,
  HookScript = function(self, name, fn) local old = self.scripts[name]; self.scripts[name] = function(...) if old then old(...) end fn(...) end end,
  GetScript = function(self, name) return self.scripts[name] end,
  GetParent = function(self) return self._parent end,
  GetChildren = function(self) return unpack(self.children) end,
  IsMouseOver = function() return false end,
  GetEffectiveScale = function() return 1 end,
  GetRight = function(self) local _, r = self:Rect() return r end,
  CreateAnimationGroup = function(self)
    local g = Region("AnimationGroup", self)
    g.CreateAnimation = function() return Region("Animation", g) end
    g.Play = function(s) s.playing = true end
    g.Stop = function(s) s.playing = false end
    return g
  end,
}) do METHODS[k] = v end

local function AnchorXY(rel, point)
  local l, r, b, t = rel:Rect()
  if not l then return nil end
  local x, y = (l + r) / 2, (b + t) / 2
  if point:find("LEFT") then x = l elseif point:find("RIGHT") then x = r end
  if point:find("TOP") then y = t elseif point:find("BOTTOM") then y = b end
  return x, y
end
function METHODS.Rect(self)
  if self.fixed then return unpack(self.fixed) end
  local left, right, cx, bottom, top, cy
  for point, a in pairs(self.points) do
    local ax, ay = AnchorXY(a.rel, a.relPoint)
    if ax then
      ax, ay = ax + a.x, ay + a.y
      if point:find("LEFT") then left = ax elseif point:find("RIGHT") then right = ax else cx = ax end
      if point:find("TOP") then top = ay elseif point:find("BOTTOM") then bottom = ay else cy = ay end
    end
  end
  local w, h = self.w or 0, self.h or 0
  if not left and not right and not cx then
    if next(self.points) == nil and self._parent then return self._parent:Rect() end
    return nil
  end
  if left and not right then right = left + w elseif right and not left then left = right - w elseif not left then left, right = cx - w / 2, cx + w / 2 end
  if top and not bottom then bottom = top - h elseif bottom and not top then top = bottom + h elseif not top then
    cy = cy or 0; bottom, top = cy - h / 2, cy + h / 2 end
  return left, right, bottom, top
end

function CreateFrame(kind, name, parent)
  local f = Region(kind, parent)
  if parent then table.insert(parent.children, f) end
  if name then _G[name] = f end
  return f
end

local function Visible(r)
  while r do
    if not r.shown then return false end
    r = r._parent
  end
  return true
end
local function EffAlpha(r)
  local a = 1
  while r do a = a * (r.alpha or 1); r = r._parent end
  return a
end
local function Clip(r)
  local cl, cr, cb, ct = -1e9, 1e9, -1e9, 1e9
  local p = r._parent
  while p do
    if p.clips then
      local l, rr, b, t = p:Rect()
      if l then cl, cr, cb, ct = math.max(cl, l), math.min(cr, rr), math.max(cb, b), math.min(ct, t) end
    end
    p = p._parent
  end
  return { cl, cr, cb, ct }
end
local function FrameOf(r) return r._parent end

-- What's drawn, in draw order.
function Snapshot()
  local list = {}
  for _, r in ipairs(all) do
    if r.kind == "Texture" and Visible(r) and (r.file or r.atlas or r.solid) then
      local l, rr, b, t = r:Rect()
      if l and rr - l > 0.01 and t - b > 0.01 then
        local masks = {}
        for m in pairs(r.masks) do
          local ml, mr, mb, mt = m:Rect()
          if ml then masks[#masks + 1] = { file = m.file, rect = { ml, mr, mb, mt }, wrap = m.wrap } end
        end
        list[#list + 1] = {
          file = r.file, atlas = r.atlas, solid = r.solid, rect = { l, rr, b, t }, clip = Clip(r),
          color = r.color, alpha = EffAlpha(r), blend = r.blend or "BLEND", rotation = r.rotation or 0,
          coords = r.coords, masks = masks, corners = r.corners and { r.corners[1], r.corners[2], r.corners[3], r.corners[4] },
          sortkey = { FrameOf(r).level or 0, LAYERS[r.layer] or 3, r.sublevel or 0, r.order },
        }
      end
    end
  end
  table.sort(list, function(a, b)
    for i = 1, 4 do
      if a.sortkey[i] ~= b.sortkey[i] then return a.sortkey[i] < b.sortkey[i] end
    end
    return false
  end)
  return list
end

-- the game around the slot
local clock = 100
function GetTime() return clock end
function debugprofilestop() return os.clock() * 1000 end
C_Timer = { After = function(_, fn) fn() end }
function GetLocale() return "enUS" end
UIParent = Region("Frame")
UIParent.fixed = { 0, 400, 0, 300 }
GameTooltip = Region("GameTooltip")
BetterGreatVaultDB = {}
UPPER_LEFT_VERTEX, LOWER_LEFT_VERTEX, UPPER_RIGHT_VERTEX, LOWER_RIGHT_VERTEX = 1, 2, 3, 4
C_Texture = { GetAtlasInfo = function() return { file = "FACE", leftTexCoord = 0, rightTexCoord = 1, topTexCoord = 0, bottomTexCoord = 1 } end }
CURSOR = { 200, 150 }
function GetCursorPosition() return CURSOR[1], CURSOR[2] end
function GetSpecialization() return 1 end
function GetSpecializationInfo() return 71 end
function GetLootSpecialization() return 0 end

local BGV = {}
for _, path in ipairs({ "Locales/Locales.lua", "Utils.lua" }) do assert(loadfile(path))("BetterGreatVault", BGV) end
BGV.Bis = { Tier = function(itemID) return ({ [9001] = "S", [9005] = "A", [9007] = "S" })[itemID] end }
BGV.Rewards = { PossibleIcons = function() return {}, false end }
assert(loadfile("Case.lua"))("BetterGreatVault", BGV)
assert(loadfile("CaseStyles.lua"))("BetterGreatVault", BGV)
local extras = loadfile("CaseExtras.lua")
if extras then extras("BetterGreatVault", BGV) end
RENDER_BGV = BGV
local Case = BGV.Case
local driver = UIParent.children[#UIParent.children]

local vault = CreateFrame("Frame", "WeeklyRewardsFrame", UIParent)
vault:SetAllPoints(UIParent)
local slot = CreateFrame("Frame", nil, vault)
slot:SetSize(219, 126)
slot:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
slot.level = 200
slot.bgvHit = CreateFrame("Button", nil, slot)
slot.bgvText = CreateFrame("Frame", nil, slot)
slot.bgvSlot = { unlocked = true }
local hovering = true
function GetMouseFoci() return { hovering and slot.bgvHit or UIParent } end
local ICONS = {}
for i = 1, 12 do ICONS[i] = { icon = 5000 + i, itemID = 9000 + i } end
local fx = Case.Ensure(slot)
fx.icons, fx.iconKey, fx.iconCount, fx.iconsPending = ICONS, ICONS, #ICONS, false

-- Plays `style` and snapshots it at each of `times` (seconds since it opened); the pointer leaves
-- at `leave`.
function Film(style, times, leave)
  math.randomseed(7)
  BetterGreatVaultDB.vaultStyle = style
  Case.Rest(slot)
  hovering = true
  Case.Open(slot)
  local shots, now, step = {}, 0, 1 / 60
  for _, at in ipairs(times) do
    while now + step / 2 < at do
      clock = clock + step
      now = now + step
      if leave and now >= leave then hovering = false end
      local update = driver.scripts.OnUpdate
      if update then update(driver, step) end
    end
    shots[#shots + 1] = { t = at, phase = fx.phase .. string.format(" %.2f", fx.t), list = Snapshot() }
  end
  hovering = false
  Case.Rest(slot)
  return shots
end
function Styles()
  local ids = {}
  for _, s in ipairs(Case.STYLES) do ids[#ids + 1] = s.id end
  return ids
end
