-- How the big UI addons leave the Great Vault's window, as far as the addon's own pieces meet it: which of
-- Blizzard's textures they hide, and what they put on a slot instead. Written from what they do to the
-- window; none of the code is theirs.
--
--   W.Skin("gw2")          skins the window now, after the addon has hooked it
--   W.SkinOnLoad("gw2")    skins it as Blizzard's vault loads, before the addon does (call it before login)
--
-- elvui     hides the slots' borders; the cards stay Blizzard's
-- ndui      hides the window's frame (as AuroraClassic does); the cards stay Blizzard's
-- gw2       hides the cards: a flat box whose edge tells the state, and a small lock of its own
-- ellesmere hides the cards: a card of its own on a child frame, a lock, and a bar along the bottom, all set a
--           frame after the window shows

local M = EJModel
local GOLD, GREY, DARK = { 0.9, 0.75, 0.3 }, { 0.55, 0.55, 0.52 }, { 0.2, 0.2, 0.2 }
local GREEN = { 0.25, 0.85, 0.45 }

local function Slots()
    local list = {}
    for _, slot in ipairs(WeeklyRewardsFrame.Activities) do
        if slot.type ~= 5 then
            list[#list + 1] = slot
        end
    end
    return list
end

local function Box(parent, inset, level)
    local box = CreateFrame("Frame", nil, parent)
    box:SetPoint("TOPLEFT", parent, "TOPLEFT", inset, -inset)
    box:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -inset, inset)
    box:SetFrameLevel(math.max(0, parent:GetFrameLevel() + level))
    box.edges = {}
    for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local edge = box:CreateTexture(nil, "BORDER")
        edge:SetPoint(side[1])
        edge:SetPoint(side[2])
        edge:SetSize(1, 1)
        box.edges[#box.edges + 1] = edge
    end
    function box:Edge(color, alpha)
        for _, edge in ipairs(self.edges) do
            edge:SetColorTexture(color[1], color[2], color[3], alpha or 1)
        end
    end
    return box
end

local skins = {}

-- the window's own frame and emblem, which all of them take away
local function NoFrame()
    WeeklyRewardsFrame.BorderContainer:SetAlpha(0)
end

function skins.elvui()
    WeeklyRewardsFrame.BorderContainer.Border:SetAtlas(nil)
    WeeklyRewardsFrame.BorderContainer.TopDecor:SetAtlas(nil)
    for _, slot in ipairs(Slots()) do
        slot.Border:SetAlpha(0)
    end
end

function skins.ndui()
    NoFrame()
end

function skins.gw2()
    NoFrame()
    local function State(slot)
        local unlocked = slot.CompletedIcon:IsShown()
        slot.gwLock:SetShown(not unlocked)
        slot.backdrop:Edge(slot.SelectedTexture:IsShown() and GOLD or unlocked and GREY or DARK)
    end
    for _, slot in ipairs(Slots()) do
        slot.gwSkinned = true
        for _, name in ipairs({ "Background", "Border", "SelectedTexture", "UnselectedFrame", "SelectionGlow", "RewardGenerated" }) do
            slot[name]:SetAlpha(0)
        end
        for _, name in ipairs({ "ItemGlow", "UncollectedGlow" }) do
            slot[name]:Hide()
            slot[name].Show = slot[name].Hide
        end
        slot.backdrop = Box(slot, 0, -1)
        local fill = slot.backdrop:CreateTexture(nil, "BACKGROUND")
        fill:SetAllPoints()
        fill:SetColorTexture(0, 0, 0, 0.6)
        slot.gwLock = slot:CreateTexture(nil, "ARTWORK")
        slot.gwLock:SetTexture("Interface/AddOns/GW2_UI/textures/talents/lock.png")
        slot.gwLock:SetSize(34, 34)
        slot.gwLock:SetPoint("CENTER", slot, "CENTER", 0, -8)
        slot.gwLock:SetAlpha(0.5)
        hooksecurefunc(slot, "Refresh", State)
        hooksecurefunc(slot, "SetSelectionState", State)
        State(slot)
    end
end

function skins.ellesmere()
    local gone = CreateFrame("Frame")
    gone:Hide()
    WeeklyRewardsFrame.BorderContainer:SetParent(gone)
    local kept = {}
    local function Dress()
        for _, slot in ipairs(Slots()) do
            local info = slot.info or { progress = 0, threshold = 1 }
            local done = slot.hasRewards or info.progress >= info.threshold
            for _, name in ipairs({ "Background", "SelectedTexture", "ItemGlow" }) do
                slot[name]:SetTexture("")
                slot[name]:SetAlpha(0)
            end
            slot.Border:SetAlpha(0)
            slot.Border:Hide()
            slot.UnselectedFrame:SetAlpha(0)
            slot.UncollectedGlow:SetParent(gone)
            slot.CompletedActivityFlipbook:SetParent(gone)
            local own = kept[slot]
            if not own then
                own = {}
                kept[slot] = own
                own.card = Box(slot, 4, 0)
                own.card._euiBorderCreated = true
                own.card:Edge({ 1, 1, 1 }, 0.4)
                own.card._euiTileBg = own.card:CreateTexture(nil, "BACKGROUND")
                own.card._euiTileBg:SetAllPoints()
                own.card._euiTileBg:SetAtlas("characterupdate_background")
                own.card._euiDarkOverlay = own.card:CreateTexture(nil, "ARTWORK")
                own.card._euiDarkOverlay:SetAllPoints()
                own.card._euiDarkOverlay:SetColorTexture(0, 0, 0, 1)
                own.bar = CreateFrame("Frame", nil, slot)
                own.bar._euiTrack = own.bar:CreateTexture(nil, "BACKGROUND")
                own.bar._euiTrack:SetAllPoints()
                own.bar._euiTrack:SetColorTexture(1, 1, 1, 0.12)
                own.bar._euiFill = own.bar:CreateTexture(nil, "ARTWORK")
                own.bar._euiFill:SetPoint("TOPLEFT")
                own.bar._euiFill:SetPoint("BOTTOMLEFT")
                own.bar:SetPoint("BOTTOMLEFT", own.card, "BOTTOMLEFT", 1, 1)
                own.bar:SetPoint("BOTTOMRIGHT", own.card, "BOTTOMRIGHT", -1, 1)
                own.bar:SetHeight(3)
                own.lock = slot:CreateTexture(nil, "OVERLAY")
                own.lock._euiOwned = true
                own.lock:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-LOCK")
                own.lock:SetSize(28, 28)
                own.lock:SetPoint("CENTER", own.card, "CENTER", 0, -7)
                own.selected = slot:CreateTexture(nil, "ARTWORK")
                own.selected._euiOwned = true
                slot.euiSelected = own.selected -- for the tests
                own.selected:SetAllPoints(own.card)
                own.selected:SetColorTexture(0.05, 0.82, 0.62, 0.08)
            end
            own.selected:SetShown(WeeklyRewardsFrame.selectedActivity == slot)
            -- one picture, its lower half for a complete slot
            own.card._euiTileBg:SetTexCoord(0, 1, done and 0.5 or 0, done and 1 or 0.5)
            own.card._euiDarkOverlay:SetAlpha(done and 0.2 or 0.4)
            local color = done and GREEN or { 0.9, 0.75, 0.3 }
            own.bar._euiFill:SetColorTexture(color[1], color[2], color[3], 0.95)
            own.bar._euiFill:SetWidth(math.max(0.01, 209 * math.min(1, done and 1 or info.progress / info.threshold)))
            own.lock:SetShown(not done)
            if done then
                slot.CompletedIcon:SetAtlas("VAS-icon-checkmark-glw")
            end
        end
    end
    local queued
    local function Soon()
        if not queued then
            queued = true
            C_Timer.After(0, function()
                queued = nil
                Dress()
            end)
        end
    end
    WeeklyRewardsFrame:HookScript("OnShow", Soon)
    hooksecurefunc(WeeklyRewardsFrame, "Refresh", Soon)
    hooksecurefunc(WeeklyRewardsFrame, "UpdateSelection", Soon)
end

W.SKINS = { "elvui", "ndui", "gw2", "ellesmere" }

-- another addon's work, not this one's
local function AsOther(fn)
    local addon = M.ctx.addon
    M.ctx.addon = 0
    fn()
    M.ctx.addon = addon
end

function W.Skin(name)
    M.Invoke("client", function()
        AsOther(skins[name])
    end)
end

function W.SkinOnLoad(name)
    AsOther(function()
        local frame = CreateFrame("Frame")
        frame:RegisterEvent("ADDON_LOADED")
        frame:SetScript("OnEvent", function(self, _, loaded)
            if loaded == "Blizzard_WeeklyRewards" then
                self:UnregisterEvent("ADDON_LOADED")
                AsOther(skins[name])
            end
        end)
    end)
end
