local _, BGV = ...

BGV.UI = {}

local UI = BGV.UI
local Utils = BGV.Utils
local Case = BGV.Case
local L = BGV.L

-- Hooks on Blizzard's vault: an error in one of ours is noted (Utils.Protect), never passed back to
-- the Blizzard code that called it.
local function Hook(target, method, fn)
    hooksecurefunc(target, method, Utils.Protect("vault hook", fn))
end

local function HookScript(frame, script, fn)
    frame:HookScript(script, Utils.Protect("vault hook", fn))
end

local AnimationsDisabled = Utils.AnimationsOff

local function OpenLootTableOnClick()
    return not BetterGreatVaultDB or BetterGreatVaultDB.openLootTable ~= false
end

-- The vault shows this week's progress, not rewards rolled: the only time the addon lays the slots
-- out itself.
local ProgressWeek = Utils.ProgressWeek

-- Whether the addon holds a slot's own art and text down: while it shows the slot itself (the
-- progress week's slots; at the vault, the rewards' cases). Otherwise Blizzard's refresh decides,
-- even before the addon has let go of the slot (RestoreVanilla).
local function Holds(activityFrame)
    return activityFrame.bgvClaim ~= nil or (activityFrame.bgvSlot ~= nil and ProgressWeek())
end

-- The addon's outlined small font, sized by the text size setting (Utils.ApplyFontSize).
local function ApplyFont(fontString)
    fontString:SetFontObject(Utils.Font("Vault"))
    fontString:SetJustifyH("CENTER")
    fontString:SetJustifyV("TOP")
    fontString:SetWordWrap(true)
    fontString:SetDrawLayer("OVERLAY", 7)
    if fontString.SetMaxLines then
        fontString:SetMaxLines(6)
    end
    if fontString.SetSpacing then
        fontString:SetSpacing(1)
    end
end

-- A slot's two lines: its progress, and what it awards in the vault's gold.
function UI.NewCaption(parent)
    local progress = parent:CreateFontString(nil, "OVERLAY")
    ApplyFont(progress)
    local reward = parent:CreateFontString(nil, "OVERLAY")
    ApplyFont(reward)
    reward:SetTextColor(1, 0.82, 0)
    return progress, reward
end

-- The middle of the band above a locked slot's keyhole, below the slot's top: the keyhole starts
-- about 50 below the top of Blizzard's 126-high slot, and the art's edge takes the first 8.
local LOCKED_BAND_MIDDLE = 28

-- Places a slot's lines on it.
local CAPTION_SIDE = 10

function UI.LayCaption(progress, reward, activityFrame, locked)
    -- wide enough before they're measured: a string without a width is one long line
    local room = (activityFrame:GetWidth() or 0) - 2 * CAPTION_SIDE
    if room > 0 then
        progress:SetWidth(room)
        reward:SetWidth(room)
    end
    local progressHeight = progress:GetStringHeight() or 0
    local rewardHeight = 0
    if reward:IsShown() then
        rewardHeight = reward:GetStringHeight() or 0
    end
    if progressHeight <= 0 then
        progressHeight = 12
    end

    local gap = rewardHeight > 0 and 2 or 0
    local total = progressHeight + gap + rewardHeight

    progress:ClearAllPoints()
    if locked then
        -- A locked slot's art has its keyhole in the middle: the text goes in the band above it,
        -- where Blizzard keeps its own (its Threshold sits 16 below the top).
        local top = math.min(-4, total / 2 - LOCKED_BAND_MIDDLE)
        progress:SetPoint("TOPLEFT", activityFrame, "TOPLEFT", CAPTION_SIDE, top)
        progress:SetPoint("TOPRIGHT", activityFrame, "TOPRIGHT", -CAPTION_SIDE, top)
    else
        local top = total / 2
        progress:SetPoint("TOPLEFT", activityFrame, "LEFT", CAPTION_SIDE, top)
        progress:SetPoint("TOPRIGHT", activityFrame, "RIGHT", -CAPTION_SIDE, top)
    end
    reward:ClearAllPoints()
    reward:SetPoint("TOPLEFT", progress, "BOTTOMLEFT", 0, -2)
    reward:SetPoint("TOPRIGHT", progress, "BOTTOMRIGHT", 0, -2)
end

local function LayoutLines(activityFrame)
    if activityFrame.bgvProgress and activityFrame.bgvReward then
        local slot = activityFrame.bgvSlot
        UI.LayCaption(activityFrame.bgvProgress, activityFrame.bgvReward, activityFrame, type(slot) == "table" and not slot.unlocked)
    end
end

local PUMP_STALL_DELAY = 0.25
-- Retries cover the ~10s Rewards may wait on item data before settling a list.
local PUMP_STALL_RETRIES = 40

local function BuryShownRegion(region)
    if not region then
        return
    end
    if not region.bgvBuryHook and type(hooksecurefunc) == "function" then
        region.bgvBuryHook = true
        local function Force(self)
            local parent = self.GetParent and self:GetParent()
            while parent and not (parent.bgvSlot or parent.bgvClaim) and parent.GetParent do
                parent = parent:GetParent()
            end
            if not parent or not Holds(parent) or self.bgvForcing then
                return
            end
            self.bgvForcing = true
            self:SetAlpha(0)
            self:Hide()
            self.bgvForcing = false
        end
        Hook(region, "Show", Force)
        Hook(region, "SetAlpha", function(self, alpha)
            if alpha ~= 0 then
                Force(self)
            end
        end)
    end
    region:SetAlpha(0)
    region:Hide()
end

local function KillAnim(anim)
    if not anim then
        return
    end
    if anim.HookScript and not anim.bgvBuryHook then
        anim.bgvBuryHook = true
        HookScript(anim, "OnPlay", function(self)
            local owner = self.GetParent and self:GetParent()
            while owner and not (owner.bgvSlot or owner.bgvClaim) and owner.GetParent do
                owner = owner:GetParent()
            end
            if owner and Holds(owner) then
                self:Stop()
            end
        end)
    end
    anim:Stop()
end

local function HideDefaultShine(activityFrame)
    if not activityFrame then
        return
    end
    BuryShownRegion(activityFrame.CompletedIcon)
    BuryShownRegion(activityFrame.CompletedActivityFlipbook)
    BuryShownRegion(activityFrame.ItemGlow)
    KillAnim(activityFrame.CompletedActivityAnim)
    KillAnim(activityFrame.SheenAnim)
    if activityFrame.UncollectedGlow then
        KillAnim(activityFrame.UncollectedGlow.FadeAnim)
        BuryShownRegion(activityFrame.UncollectedGlow)
    end
    if not activityFrame.bgvGlowRegionsSealed and type(activityFrame.GetRegions) == "function" then
        activityFrame.bgvGlowRegionsSealed = true
        for _, region in ipairs({ activityFrame:GetRegions() }) do
            local atlas = region.GetAtlas and region:GetAtlas()
            if type(atlas) == "string" then
                local name = atlas:lower()
                if name:find("backglow", 1, true) or name:find("checkmark", 1, true) or name:find("flipbook", 1, true) then
                    BuryShownRegion(region)
                end
            end
        end
    end
    if activityFrame.RewardGenerated then
        activityFrame.RewardGenerated:Hide()
    end

    -- The glow effects Blizzard adds to the vault's model scene go with the scene. Its own fields
    -- (activeEffect, activeEffectInfo) stay Blizzard's: its refresh reads them.
    local parent = activityFrame:GetParent()
    local scene = parent and parent.ModelScene
    if not scene and WeeklyRewardsFrame then
        scene = WeeklyRewardsFrame.ModelScene
    end
    if scene then
        scene:SetAlpha(0)
        scene:Hide()
    end
end

local function HideClosedGates(activityFrame)
    local closed = activityFrame and activityFrame.bgvClosed
    if closed then
        closed:Hide()
    end
end

local function EnsureClosedGates(activityFrame)
    if activityFrame.bgvClosed then
        return
    end

    local closed = CreateFrame("Frame", nil, activityFrame)
    closed:SetPoint("TOPLEFT", activityFrame, "TOPLEFT", 0, 0)
    closed:SetPoint("BOTTOMRIGHT", activityFrame, "BOTTOMRIGHT", 0, 0)
    closed:EnableMouse(false)
    closed:SetFrameLevel(activityFrame:GetFrameLevel() + 2)

    local function MakeDoor(anchor)
        local door = CreateFrame("Frame", nil, closed)
        door:EnableMouse(false)
        if door.SetClipsChildren then
            door:SetClipsChildren(true)
        end
        if anchor == "TOP" then
            door:SetPoint("TOPLEFT", closed, "TOPLEFT", 0, 0)
            door:SetPoint("TOPRIGHT", closed, "TOPRIGHT", 0, 0)
        else
            door:SetPoint("BOTTOMLEFT", closed, "BOTTOMLEFT", 0, 0)
            door:SetPoint("BOTTOMRIGHT", closed, "BOTTOMRIGHT", 0, 0)
        end
        local face = door:CreateTexture(nil, "ARTWORK")
        face:SetPoint("TOPLEFT", closed, "TOPLEFT", 0, 0)
        face:SetPoint("BOTTOMRIGHT", closed, "BOTTOMRIGHT", 0, 0)
        face:SetAlpha(1)
        if face.SetAtlas then
            face:SetAtlas("evergreen-weeklyrewards-reward-unlocked")
        end
        door.face = face
        return door
    end

    closed.topDoor = MakeDoor("TOP")
    closed.bottomDoor = MakeDoor("BOTTOM")
    closed:Hide()
    activityFrame.bgvClosed = closed
end

local function ShowClosedGates(activityFrame)
    Case.Stop(activityFrame)
    Case.RaiseAboveGlow(activityFrame)
    EnsureClosedGates(activityFrame)
    local closed = activityFrame.bgvClosed
    local slot = activityFrame:GetHeight()
    if not slot or slot < 4 then
        slot = 126
    end
    local half = slot * 0.5
    local atlas = Case.FaceAtlas(activityFrame)
    local level = activityFrame:GetFrameLevel() + 2
    if activityFrame.ItemFrame and type(activityFrame.ItemFrame.GetFrameLevel) == "function" then
        level = math.max(level, activityFrame.ItemFrame:GetFrameLevel() + 1)
    end
    level = level + 8
    for _, door in ipairs({ closed.topDoor, closed.bottomDoor }) do
        door:SetHeight(half)
        if door.face and type(door.face.SetAtlas) == "function" then
            door.face:SetAtlas(atlas)
        end
        door:Show()
    end
    closed:SetFrameLevel(level)
    if activityFrame.bgvText then
        activityFrame.bgvText:SetFrameLevel(level + 2)
        activityFrame.bgvText:SetAlpha(1)
    end
    closed:Show()
end

local function UpdateFX(activityFrame, slot, fromEnter)
    if BGV.Changes.Owns(activityFrame) and not AnimationsDisabled() then
        -- unlocking in front of the player: it opens once that's over, if it's still pointed at
        return
    end
    if AnimationsDisabled() then
        if slot and slot.unlocked then
            ShowClosedGates(activityFrame)
        else
            HideClosedGates(activityFrame)
            Case.Stop(activityFrame)
        end
        return
    end
    HideClosedGates(activityFrame)
    local fx = Case.Ensure(activityFrame)
    local hovering = fromEnter or (activityFrame.bgvHit and activityFrame.bgvHit:IsMouseOver())
    if hovering and slot and slot.unlocked and Case.VaultIsOpen() then
        local icons, pending = BGV.Rewards.PossibleIcons(slot)
        if fx.iconKey ~= icons or (type(icons) == "table" and #icons ~= fx.iconCount) then
            fx.reelReady = nil
        end
        fx.icons = icons
        fx.iconKey = icons
        fx.iconCount = type(icons) == "table" and #icons or 0
        fx.iconsPending = pending == true
        fx.refreshClock = 0
        Case.Open(activityFrame)
        if not fx.reelReady then
            Case.PaintReel(fx)
        end
        return
    end
    if slot and slot.unlocked then
        if not Case.IsAnimating(activityFrame) then
            Case.Rest(activityFrame)
        end
    else
        Case.Stop(activityFrame)
    end
end

-- A reward's own tooltip, as Blizzard's reward button shows it: compared with your gear while the
-- game says to (Shift held, or Always compare items).
local function CompareReward()
    if TooltipUtil and type(TooltipUtil.ShouldDoItemComparison) == "function" and TooltipUtil.ShouldDoItemComparison(GameTooltip) then
        if type(GameTooltip_ShowCompareItem) == "function" then
            GameTooltip_ShowCompareItem(GameTooltip)
        end
    elseif type(GameTooltip_HideShoppingTooltips) == "function" then
        GameTooltip_HideShoppingTooltips(GameTooltip)
    end
end

local function ShowRewardTooltip(hit, activityFrame)
    local claim = activityFrame.bgvClaim
    if not (GameTooltip and claim) then
        return
    end
    GameTooltip:SetOwner(hit, "ANCHOR_RIGHT", -3, -6)
    if type(GameTooltip.SetWeeklyReward) == "function" then
        GameTooltip:SetWeeklyReward(claim.itemDBID)
    else
        local link = C_WeeklyRewards and type(C_WeeklyRewards.GetItemHyperlink) == "function"
            and Utils.Call(C_WeeklyRewards.GetItemHyperlink, claim.itemDBID)
        if not link then
            return
        end
        GameTooltip:SetHyperlink(link)
    end
    GameTooltip:Show()
    Utils.Script(hit, "OnUpdate", CompareReward)
end

local function EnsureHit(activityFrame)
    if activityFrame.bgvHit then
        return
    end

    local hit = CreateFrame("Button", nil, activityFrame)
    hit:SetAllPoints(activityFrame)
    hit:RegisterForClicks("AnyUp")
    hit:EnableMouse(true)
    if hit.SetPropagateMouseClicks then
        hit:SetPropagateMouseClicks(true)
    end
    hit:SetScript("OnEnter", Utils.Protect("vault slot", function()
        activityFrame.bgvHoverGen = (activityFrame.bgvHoverGen or 0) + 1
        if activityFrame.bgvClaim then
            -- a reward to choose: its tooltip; the case stays open, and clicks still select it
            ShowRewardTooltip(hit, activityFrame)
            return
        end
        BGV.Tooltip.ShowStandalone(activityFrame)
        if activityFrame.bgvSlot then
            UpdateFX(activityFrame, activityFrame.bgvSlot, true)
        end
    end))
    hit:SetScript("OnLeave", Utils.Protect("vault slot", function()
        local owner = GameTooltip and GameTooltip:GetOwner()
        if owner == hit or owner == activityFrame then
            GameTooltip:Hide()
        end
        hit:SetScript("OnUpdate", nil)
        if activityFrame.bgvClaim then
            return
        end
        local generation = activityFrame.bgvHoverGen or 0
        if not (C_Timer and type(C_Timer.After) == "function") then
            Case.Close(activityFrame)
            return
        end
        C_Timer.After(0.05, Utils.Protect("vault slot", function()
            if not activityFrame:IsShown() or (activityFrame.bgvHoverGen or 0) ~= generation then
                return
            end
            if Case.PointerOnSlot(activityFrame) then
                return
            end
            Case.Close(activityFrame)
        end))
    end))
    -- Clicks pass through to Blizzard's slot (SetPropagateMouseClicks), which selects a reward.
    hit:SetScript("OnClick", Utils.Protect("vault slot", function(_, button)
        if button ~= "LeftButton" then
            return
        end
        if IsModifiedClick() then
            -- A revealed reward links as Blizzard's reward button does: the button links it itself
            -- when it's the one under the pointer, so only clicks elsewhere on the case do here.
            local claim = activityFrame.bgvClaim
            local itemButton = activityFrame.ItemFrame
            local overButton = type(itemButton) == "table" and type(itemButton.IsMouseOver) == "function" and itemButton:IsMouseOver()
            if claim and not overButton and C_WeeklyRewards and type(C_WeeklyRewards.GetItemHyperlink) == "function"
                and type(HandleModifiedItemClick) == "function" then
                local link = Utils.Call(C_WeeklyRewards.GetItemHyperlink, claim.itemDBID)
                if link then
                    HandleModifiedItemClick(link)
                end
            end
        elseif OpenLootTableOnClick() and activityFrame.bgvSlot and activityFrame.bgvSlot.unlocked and BGV.LootTable
            and type(BGV.LootTable.ShowSlot) == "function" then
            BGV.LootTable.ShowSlot(activityFrame.bgvSlot)
        end
    end))
    activityFrame.bgvHit = hit
end

local function EnsureLines(activityFrame)
    if not activityFrame.bgvProgress then
        activityFrame.bgvProgress, activityFrame.bgvReward = UI.NewCaption(activityFrame)
    end

    if not activityFrame.bgvText then
        local text = CreateFrame("Frame", nil, activityFrame)
        text:SetAllPoints(activityFrame)
        text:EnableMouse(false)
        activityFrame.bgvText = text
    end
    activityFrame.bgvProgress:SetParent(activityFrame.bgvText)
    activityFrame.bgvReward:SetParent(activityFrame.bgvText)

    LayoutLines(activityFrame)
    EnsureHit(activityFrame)
    -- hidden while the slot held a reward to choose, or was Blizzard's
    activityFrame.bgvText:Show()
    activityFrame.bgvHit:Show()
    if activityFrame.SetClipsChildren then
        activityFrame:SetClipsChildren(false)
    end

    local level = activityFrame:GetFrameLevel() + 4
    if activityFrame.bgvFX then
        activityFrame.bgvFX:SetFrameLevel(activityFrame:GetFrameLevel() + 1)
    end
    if activityFrame.bgvText then
        activityFrame.bgvText:SetFrameLevel(activityFrame:GetFrameLevel() + 3)
        level = activityFrame.bgvText:GetFrameLevel() + 2
    end
    if activityFrame.ItemFrame and type(activityFrame.ItemFrame.GetFrameLevel) == "function" then
        level = math.max(level, activityFrame.ItemFrame:GetFrameLevel() + 2)
    end
    activityFrame.bgvHit:SetFrameLevel(level)
end

local function BuryDefaultRegion(region)
    if not region then
        return
    end
    if region.bgvBuryHook then
        region:SetAlpha(0)
        return
    end
    region.bgvBuryHook = true
    local function Force()
        local parent = region.GetParent and region:GetParent()
        if not parent or not Holds(parent) or region.bgvForcing then
            return
        end
        region.bgvForcing = true
        region:SetAlpha(0)
        region.bgvForcing = false
    end
    if region.HookScript then
        HookScript(region, "OnShow", Force)
    elseif type(hooksecurefunc) == "function" then
        Hook(region, "Show", Force)
    end
    if type(hooksecurefunc) == "function" then
        Hook(region, "SetAlpha", function(_, alpha)
            if alpha ~= 0 then
                Force()
            end
        end)
    end
    Force()
end

local function HideDefaultCaption(activityFrame)
    if activityFrame.Threshold then
        BuryDefaultRegion(activityFrame.Threshold)
        activityFrame.Threshold:Hide()
    end
    if activityFrame.Progress then
        BuryDefaultRegion(activityFrame.Progress)
        activityFrame.Progress:Hide()
    end
end

local function ShowDefaultCaption(activityFrame)
    if activityFrame.Threshold then
        activityFrame.Threshold:Show()
    end
    if activityFrame.Progress then
        activityFrame.Progress:Show()
    end
end

-- EllesmereUI's Great Vault skin gives each slot a square card (frames of the slot marked with
-- _euiTileBg and _euiDarkOverlay, its border inside) and a progress bar along the bottom (marked
-- with _euiFill and _euiTrack), green on a complete slot. On the addon's unlocked slots both
-- showed around the gates (at their cut corners and bottom edge), so there they're made
-- transparent, and they're back wherever the vault is Blizzard's again. The skin shows its card
-- on every refresh but never sets the alpha of either, so this holds. What tells the selected reward
-- goes the same way, but for a reward whose gates are away: GW2 UI's box round a slot (its backdrop),
-- by its edge, and EllesmereUI's tint (a texture of the slot's own, marked _euiOwned). Returns how
-- much of such a piece shows on a slot, `held` for the addon's own; nil for anything else.
local function PieceAlpha(activityFrame, piece, held)
    if (piece._euiFill and piece._euiTrack) or piece._euiTileBg or piece._euiDarkOverlay then
        return held and 0 or 1
    elseif (activityFrame.gwSkinned and piece == activityFrame.backdrop)
        or (piece._euiOwned and piece.GetDrawLayer and piece:GetDrawLayer() == "ARTWORK") then
        return held and not (activityFrame.bgvClaim and Case.IsOpen(activityFrame)) and 0 or 1
    end
end

-- True when EllesmereUI's card is among them.
local function SyncPieces(activityFrame, held, ...)
    local ellesmere = false
    for index = 1, select("#", ...) do
        local piece = select(index, ...)
        local alpha = PieceAlpha(activityFrame, piece, held)
        if alpha then
            ellesmere = ellesmere or piece._euiTileBg ~= nil
            if piece:GetAlpha() ~= alpha then
                piece:SetAlpha(alpha)
            end
        end
    end
    return ellesmere
end

-- Blizzard's own cards, their corners cut off. A skin hides them by their alpha, or takes the picture away.
local BLIZZARD_CARDS = {
    ["evergreen-weeklyrewards-reward-locked"] = true,
    ["evergreen-weeklyrewards-reward-unlocked"] = true,
}

-- The card a skin has put on a slot in place of Blizzard's, a plain square: EllesmereUI's, GW2 UI's box, or of
-- a skin the addon doesn't know, the slot itself. Nil where the card is Blizzard's.
function UI.SkinCard(activityFrame)
    local card = activityFrame.Background
    if type(card) == "table" and type(card.GetAtlas) == "function" and (card:GetAlpha() or 0) >= 0.5
        and BLIZZARD_CARDS[card:GetAtlas() or ""] then
        return nil
    end
    for _, child in ipairs({ activityFrame:GetChildren() }) do
        if child._euiTileBg then
            return child
        end
    end
    local box = activityFrame.gwSkinned and activityFrame.backdrop
    return type(box) == "table" and box or activityFrame
end

-- The slots the addon shows itself: a completed slot's gates and case, or a reward's case, shut while the
-- reward is still loading.
local function Held(activityFrame)
    local slot = activityFrame.bgvSlot
    return activityFrame.bgvClaim ~= nil or (slot ~= nil and slot.unlocked == true) or Case.IsCovered(activityFrame)
end

-- Blizzard's selection frames: once a reward is selected, the selected card's frame
-- (SelectedTexture) and the others' dimmed frame (UnselectedFrame, over their cases). On the addon's
-- slots they go as soon as Blizzard sets them (SetSelectionState); let go, Blizzard's next
-- selection shows them as it should. The selected reward's golden glow behind its slot
-- (SelectionGlow) stays: it's how the selection shows around the case.
local SELECTION_ART = { "SelectedTexture", "UnselectedFrame" }

local function HideSelectionArt(activityFrame)
    for _, key in ipairs(SELECTION_ART) do
        local region = activityFrame[key]
        if type(region) == "table" and type(region.Hide) == "function" then
            region:Hide()
        end
    end
end

local function SyncSkin(activityFrame)
    if not activityFrame or type(activityFrame.GetChildren) ~= "function" then
        return
    end
    local held = Held(activityFrame)
    if SyncPieces(activityFrame, held, activityFrame:GetChildren()) then
        -- EllesmereUI's slot: its tint too
        SyncPieces(activityFrame, held, activityFrame:GetRegions())
    end
    -- Blizzard's own card (Background) goes too: the gates show its face, and once they open only
    -- the case shows. Blizzard sets its atlas on each refresh but never shows or hides it, and a
    -- skin (EllesmereUI) hides it by its alpha, which stays the skin's: so it's hidden and shown here,
    -- and only where the addon hid it.
    if (activityFrame.bgvCardHidden or false) ~= held then
        activityFrame.bgvCardHidden = held
        local card = activityFrame.Background
        if type(card) == "table" and type(card.SetShown) == "function" then
            card:SetShown(not held)
        end
    end
    if held then
        if not activityFrame.bgvSelectionHook and type(activityFrame.SetSelectionState) == "function" then
            activityFrame.bgvSelectionHook = true
            Hook(activityFrame, "SetSelectionState", function(self)
                if Held(self) then
                    HideSelectionArt(self)
                end
            end)
        end
        HideSelectionArt(activityFrame)
    end
end

-- a reward's gates gone, or coming back over it
Case.OnGates = Utils.Protect("vault skin", SyncSkin)

-- EllesmereUI's square Collect buttons: the skin strips Blizzard's golden "selected" frame (drawn
-- for Blizzard's rounded button) and only tints a selected one, so a selected one gets a square
-- golden glow of the addon's own, like Blizzard's: a gold edge and a soft halo around it. It needs
-- the skin's card (an inset frame of the button, marked _euiBorderCreated), so on the default
-- interface, where Blizzard's own frame shows, it never does.
local COLLECT_GLOW = 12
local COLLECT_EDGE = 2
local GOLD_R, GOLD_G, GOLD_B = 1, 0.8, 0.22

local function SkinCard(button)
    for _, child in ipairs({ button:GetChildren() }) do
        if child._euiBorderCreated then
            return child
        end
    end
end

local function CollectGlow(button)
    local glow = button.bgvGlow
    if glow then
        return glow
    end
    glow = CreateFrame("Frame", nil, button)
    glow:EnableMouse(false)
    -- the halo: the soft round glow's quarters at the corners, its middle along the edges, so it
    -- fades the same way all round
    local file = "Interface\\AddOns\\BetterGreatVault\\Media\\CaseGlow"
    local function Halo(point, relativePoint, u1, u2, v1, v2, across)
        local texture = glow:CreateTexture(nil, "ARTWORK")
        texture:SetTexture(file)
        texture:SetTexCoord(u1, u2, v1, v2)
        texture:SetBlendMode("ADD")
        texture:SetVertexColor(GOLD_R, GOLD_G, GOLD_B, 0.85)
        texture:SetPoint(point, glow, relativePoint, 0, 0)
        if across == "width" then
            texture:SetHeight(COLLECT_GLOW)
        elseif across == "height" then
            texture:SetWidth(COLLECT_GLOW)
        else
            texture:SetSize(COLLECT_GLOW, COLLECT_GLOW)
        end
        return texture
    end
    Halo("BOTTOMRIGHT", "TOPLEFT", 0, 0.5, 0, 0.5)
    Halo("BOTTOMLEFT", "TOPRIGHT", 0.5, 1, 0, 0.5)
    Halo("TOPRIGHT", "BOTTOMLEFT", 0, 0.5, 0.5, 1)
    Halo("TOPLEFT", "BOTTOMRIGHT", 0.5, 1, 0.5, 1)
    Halo("BOTTOMLEFT", "TOPLEFT", 0.49, 0.51, 0, 0.5, "width"):SetPoint("BOTTOMRIGHT", glow, "TOPRIGHT", 0, 0)
    Halo("TOPLEFT", "BOTTOMLEFT", 0.49, 0.51, 0.5, 1, "width"):SetPoint("TOPRIGHT", glow, "BOTTOMRIGHT", 0, 0)
    Halo("TOPRIGHT", "TOPLEFT", 0, 0.5, 0.49, 0.51, "height"):SetPoint("BOTTOMRIGHT", glow, "BOTTOMLEFT", 0, 0)
    Halo("TOPLEFT", "TOPRIGHT", 0.5, 1, 0.49, 0.51, "height"):SetPoint("BOTTOMLEFT", glow, "BOTTOMRIGHT", 0, 0)
    -- the edge: a fine gold line on the card's own
    for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
        { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }) do
        local line = Utils.Pixel(glow, "OVERLAY", GOLD_R, GOLD_G, GOLD_B, 1)
        line:SetPoint(side[1], glow, side[1], 0, 0)
        line:SetPoint(side[2], glow, side[2], 0, 0)
        if side[3] then
            line:SetHeight(COLLECT_EDGE)
        else
            line:SetWidth(COLLECT_EDGE)
        end
    end
    glow:Hide()
    button.bgvGlow = glow
    return glow
end

-- After Blizzard sets a Collect button's selection (state 3: selected).
local function SyncCollectGlow(button, state)
    local card = SkinCard(button)
    if card and state == 3 then
        local glow = CollectGlow(button)
        -- on the skin's card, as the skin lays it out, above its own edge
        glow:ClearAllPoints()
        glow:SetAllPoints(card)
        glow:SetFrameLevel(card:GetFrameLevel() + 1)
        glow:Show()
    elseif button.bgvGlow then
        button.bgvGlow:Hide()
    end
end

-- A skin makes its card and bar a frame after the vault first shows, from a timer it sets as the
-- window refreshes. This one is set once the window has shown, after that, so its turn comes right
-- behind the skin's, in the same frame; and once more in the next, should a skin take longer.
local function SyncSkins(weeklyRewardsFrame)
    for _, activityFrame in ipairs(type(weeklyRewardsFrame.Activities) == "table" and weeklyRewardsFrame.Activities or {}) do
        SyncSkin(activityFrame)
        if activityFrame.bgvSlot and ProgressWeek() then
            BGV.Changes.Layout(activityFrame, activityFrame.bgvSlot)
        end
    end
end

local function SyncSkinSoon(weeklyRewardsFrame)
    if not weeklyRewardsFrame or weeklyRewardsFrame.bgvSkinQueued or not (C_Timer and type(C_Timer.After) == "function") then
        return
    end
    weeklyRewardsFrame.bgvSkinQueued = true
    C_Timer.After(0, Utils.Protect("vault skin", function()
        C_Timer.After(0, Utils.Protect("vault skin", function()
            weeklyRewardsFrame.bgvSkinQueued = nil
            SyncSkins(weeklyRewardsFrame)
        end))
        SyncSkins(weeklyRewardsFrame)
    end))
end

-- Opened away from the vault with rewards waiting, Blizzard dims the whole window (its Blackout,
-- which also takes the mouse) and puts its "unclaimed rewards" box on top. The game rolls those
-- rewards when the vault is opened there, for the loot spec of that moment, so the loot spec
-- button and the line saying which spec that is (AwayNote) sit above the dimming.
local function AboveDimming(weeklyRewardsFrame)
    local level = weeklyRewardsFrame:GetFrameLevel() + 20
    local blackout = weeklyRewardsFrame.Blackout
    if type(blackout) == "table" and type(blackout.GetFrameLevel) == "function" then
        level = math.max(level, blackout:GetFrameLevel() + 10)
    end
    return level
end

local function EnsureSpecButton(weeklyRewardsFrame)
    local button = weeklyRewardsFrame.bgvSpecButton
    if button then
        return button
    end
    button = Utils.CreateLootSpecButton(weeklyRewardsFrame, true)
    -- In line with the rows' labels (Blizzard's RaidFrame and the rest sit at x 68), clear of the
    -- vault border's corner bracket, which draws over everything in the frame's top-left.
    button:SetPoint("TOPLEFT", weeklyRewardsFrame, "TOPLEFT", 68, -34)
    button:SetFrameLevel(AboveDimming(weeklyRewardsFrame))
    weeklyRewardsFrame.bgvSpecButton = button
    return button
end

local function HideSpecButton(weeklyRewardsFrame)
    local button = weeklyRewardsFrame and weeklyRewardsFrame.bgvSpecButton
    if button then
        button:Hide()
    end
end

local function RefreshSpecButton(weeklyRewardsFrame)
    if not Utils.LootSpecButtonEnabled() then
        HideSpecButton(weeklyRewardsFrame)
        return
    end
    Utils.RefreshLootSpecButton(EnsureSpecButton(weeklyRewardsFrame))
end

-- The line under Blizzard's "unclaimed rewards" box: which spec the rewards will be rolled for.
-- A soft dark band behind it, fading out to both sides, keeps the dimmed slots' edges out of it.
local NOTE_FADE = 48

local function AwayNote(weeklyRewardsFrame)
    local note = weeklyRewardsFrame.bgvAwayNote
    if note then
        return note
    end
    note = CreateFrame("Frame", nil, weeklyRewardsFrame)
    note.center = Utils.Pixel(note, "BACKGROUND", 0, 0, 0, 0.6)
    note.center:SetPoint("TOP")
    note.center:SetPoint("BOTTOM")
    note.left = Utils.Pixel(note, "BACKGROUND", 0, 0, 0, 0.6)
    note.left:SetPoint("TOPLEFT")
    note.left:SetPoint("BOTTOMRIGHT", note.center, "BOTTOMLEFT")
    note.right = Utils.Pixel(note, "BACKGROUND", 0, 0, 0, 0.6)
    note.right:SetPoint("TOPRIGHT")
    note.right:SetPoint("BOTTOMLEFT", note.center, "BOTTOMRIGHT")
    if type(CreateColor) == "function" then
        local clear, dark = CreateColor(0, 0, 0, 0), CreateColor(0, 0, 0, 0.6)
        if not (pcall(note.left.SetGradient, note.left, "HORIZONTAL", clear, dark)
            and pcall(note.right.SetGradient, note.right, "HORIZONTAL", dark, clear)) then
            note.left:SetVertexColor(0, 0, 0, 0.3)
            note.right:SetVertexColor(0, 0, 0, 0.3)
        end
    end
    note.text = Utils.FontString(note, "OVERLAY", "Highlight")
    note.text:SetPoint("CENTER", 0, 0)
    note.text:SetTextColor(0.82, 0.82, 0.85)
    weeklyRewardsFrame.bgvAwayNote = note
    return note
end

local function HideAwayNote(weeklyRewardsFrame)
    local note = weeklyRewardsFrame and weeklyRewardsFrame.bgvAwayNote
    if note then
        note:Hide()
    end
end

-- Shown with Blizzard's box, and only before the rewards are rolled (ProgressWeek): once they
-- are, the loot spec no longer changes them.
local function RefreshAwayNote(weeklyRewardsFrame)
    local overlay = weeklyRewardsFrame and weeklyRewardsFrame.Overlay
    local away = ProgressWeek() and type(overlay) == "table" and type(overlay.IsShown) == "function"
        and overlay:IsShown()
    local name = away and Utils.LootSpecName(Utils.LootSpecID())
    if not name then
        HideAwayNote(weeklyRewardsFrame)
        return
    end
    local note = AwayNote(weeklyRewardsFrame)
    note:ClearAllPoints()
    note:SetPoint("TOP", overlay, "BOTTOM", 0, -6)
    note:SetFrameLevel(AboveDimming(weeklyRewardsFrame))
    note.text:SetText(string.format(L["Your rewards will be rolled for %s at the Great Vault."], "|cffffffff" .. name .. "|r"))
    local width = math.ceil(note.text:GetStringWidth() or 0)
    note.center:SetWidth(width + 16)
    note:SetSize(width + 16 + 2 * NOTE_FADE, math.ceil(note.text:GetStringHeight() or 12) + 12)
    note:Show()
    local button = weeklyRewardsFrame.bgvSpecButton
    if button then
        button:SetFrameLevel(AboveDimming(weeklyRewardsFrame))
    end
end

local function RestoreScene()
    local scene = WeeklyRewardsFrame and WeeklyRewardsFrame.ModelScene
    if scene then
        scene:SetAlpha(1)
        scene:Show()
    end
end

-- Undoes the addon's alpha 0. Whether the region shows is Blizzard's: its refresh shows or hides
-- it per slot (a checkmark only on a finished one), and the hooks above no longer interfere.
local function ReleaseRegion(region)
    if not region then
        return
    end
    region.bgvForcing = true
    region:SetAlpha(1)
    region.bgvForcing = false
end

-- Blizzard's reward button (its icon and name, and whatever a skin adds to it, such as EllesmereUI's
-- quality border a level above it) goes invisible while the case shows the reward: still there for
-- the clicks that select it, which pass through the case to it.
local function HideRewardButton(activityFrame, hidden)
    local button = activityFrame.ItemFrame
    if type(button) ~= "table" or type(button.SetAlpha) ~= "function" or (activityFrame.bgvButtonHidden or false) == hidden then
        return
    end
    activityFrame.bgvButtonHidden = hidden
    button:SetAlpha(hidden and 0 or 1)
end

local function RestoreVanilla(activityFrame)
    if not activityFrame then
        return
    end
    BGV.Changes.Clear(activityFrame)
    activityFrame.bgvSlot = nil
    activityFrame.bgvClaim = nil
    HideRewardButton(activityFrame, false)
    activityFrame.bgvToken = (activityFrame.bgvToken or 0) + 1
    if activityFrame.bgvProgress then
        activityFrame.bgvProgress:Hide()
        activityFrame.bgvReward:Hide()
    end
    if activityFrame.bgvText then
        activityFrame.bgvText:Hide()
    end
    if activityFrame.bgvHit then
        activityFrame.bgvHit:Hide()
    end
    Case.Stop(activityFrame)
    HideClosedGates(activityFrame)
    ShowDefaultCaption(activityFrame)
    if activityFrame.Threshold then
        activityFrame.Threshold:SetAlpha(1)
    end
    if activityFrame.Progress then
        activityFrame.Progress:SetAlpha(1)
    end
    ReleaseRegion(activityFrame.CompletedIcon)
    ReleaseRegion(activityFrame.CompletedActivityFlipbook)
    ReleaseRegion(activityFrame.ItemGlow)
    ReleaseRegion(activityFrame.UncollectedGlow)
    -- RewardGenerated (the sheen as rewards appear) is left alone: this runs after Blizzard's
    -- refresh, which may just have started it.
    if activityFrame.bgvBaseLevel then
        activityFrame:SetFrameLevel(activityFrame.bgvBaseLevel)
    end
    SyncSkin(activityFrame)
end

local function RestoreVault(weeklyRewardsFrame)
    if weeklyRewardsFrame then
        weeklyRewardsFrame.bgvClaimSince = nil
    end
    RestoreScene()
    HideSpecButton(weeklyRewardsFrame)
    HideAwayNote(weeklyRewardsFrame)
    local frames = weeklyRewardsFrame and weeklyRewardsFrame.Activities
    if type(frames) ~= "table" then
        return
    end
    for _, activityFrame in ipairs(frames) do
        RestoreVanilla(activityFrame)
    end
end

-- --- the rewards rolled: every slot holding one opens onto it ----------------------------------------------

-- Once the rewards are rolled, each slot holding one opens onto it, unless slot animations are off;
-- then the vault is Blizzard's. At the vault, with the rewards to choose from, the reveal plays
-- (Case.OpenClaim). Away from it, Blizzard's read-only vault dims them under its "unclaimed
-- rewards" box: they show as the reveal leaves them (Case.ShowClaims), still, and out of the
-- pointer's reach under the dimming.
local function AtVault()
    return C_WeeklyRewards ~= nil and type(C_WeeklyRewards.CanClaimRewards) == "function"
        and Utils.Call(C_WeeklyRewards.CanClaimRewards) == true
end

local function ItemIcon(itemID)
    if C_Item and type(C_Item.GetItemIconByID) == "function" then
        return Utils.Call(C_Item.GetItemIconByID, itemID)
    end
end

-- The reward a slot shows: Blizzard's own pick (its best item), known once the items have loaded.
local function ClaimReward(activityFrame)
    local info = activityFrame.info
    if type(info) ~= "table" or type(info.rewards) ~= "table" or type(activityFrame.GetDisplayedItemDBID) ~= "function" then
        return nil
    end
    local shown = Utils.Call(activityFrame.GetDisplayedItemDBID, activityFrame)
    if shown == nil then
        return nil
    end
    for _, reward in ipairs(info.rewards) do
        if type(reward) == "table" and reward.itemDBID == shown and Utils.IsUsableNumber(reward.id) then
            local icon = ItemIcon(reward.id)
            if icon then
                return { itemDBID = shown, itemID = reward.id, icon = icon }
            end
        end
    end
end

-- What a reward's reel spins through: what its slot could have awarded (Rewards.ClaimIcons), and,
-- while that's short (still loading), the vault's other rewards too, never Collect's currencies.
-- `budget` is the pass's journal reading budget, shared by every reel it fills.
local CLAIM_REEL_MIN = 8

local function ClaimIcons(activityFrame, reward, held, budget)
    local icons, pending = {}, false
    if BGV.Rewards and type(BGV.Rewards.ClaimIcons) == "function" then
        local ok, list, loading = pcall(BGV.Rewards.ClaimIcons, activityFrame.info, reward.itemID, budget)
        if ok and type(list) == "table" then
            icons, pending = list, loading == true
        elseif not ok then
            Utils.NoteError("reward reel", list)
        end
    end
    if #icons < CLAIM_REEL_MIN then
        local seen = {}
        for _, entry in ipairs(icons) do
            seen[entry.itemID or entry.icon] = true
        end
        for _, other in ipairs(held) do
            local key = other.reward.itemID
            if not seen[key] then
                seen[key] = true
                icons[#icons + 1] = { icon = other.reward.icon, itemID = other.reward.itemID }
            end
        end
    end
    return icons, pending
end

-- A reel's own order: shuffled, at least eight items long.
local function Shuffled(list)
    local out = {}
    while #out < 8 and #list > 0 do
        for _, entry in ipairs(list) do
            out[#out + 1] = entry
        end
    end
    for i = #out, 2, -1 do
        local j = math.random(i)
        out[i], out[j] = out[j], out[i]
    end
    return out
end

-- One journal reading budget for a whole pass over the rewards (the reveal, and each pass that
-- fills the reels after it): the pass reads about one budget's worth of the journal in all, not one
-- per reward, so the frame it runs in stays short. Reels left short wait for the next pass.
local function ReadBudget()
    if BGV.Rewards and type(BGV.Rewards.NewReadBudget) == "function" then
        return BGV.Rewards.NewReadBudget()
    end
end

local function Clock()
    return type(debugprofilestop) == "function" and debugprofilestop() or nil
end

-- What the last reveal cost, for /bgv perf: the frame the vault opened its rewards in, and the
-- passes that filled the reels after it.
UI.lastReveal = nil

-- Rewards still loading: ask again shortly, for up to CLAIM_WAIT seconds, before opening any.
local CLAIM_WAIT = 2
local claimRetry = false
local ApplyClaim

-- Reels whose lists were still loading: fuller lists swap in while they spin (up to CLAIM_REEL_WAIT
-- seconds after the reveal).
local CLAIM_REEL_WAIT = 4
local reelRetry = false

local function RefreshClaimReels(vault, held, since)
    if reelRetry or not (C_Timer and type(C_Timer.After) == "function") then
        return
    end
    reelRetry = true
    C_Timer.After(0.3, Utils.Protect("vault overlay", function()
        reelRetry = false
        if not vault:IsShown() or GetTime() - since > CLAIM_REEL_WAIT then
            return
        end
        local budget, started = ReadBudget(), Clock()
        local waiting = false
        for _, entry in ipairs(held) do
            local activityFrame = entry.frame
            if activityFrame.bgvClaim and activityFrame.bgvClaim.itemDBID == entry.reward.itemDBID and entry.reelPending then
                local icons, pending = ClaimIcons(activityFrame, entry.reward, held, budget)
                if #icons > (entry.reelCount or 0) and Case.SetClaimIcons(activityFrame, Shuffled(icons)) then
                    entry.reelCount = #icons
                end
                entry.reelPending = pending
                waiting = waiting or pending
            end
        end
        local reveal = UI.lastReveal
        if started and reveal then
            local spent = Clock() - started
            reveal.passes = reveal.passes + 1
            reveal.passTime = reveal.passTime + spent
            reveal.passPeak = math.max(reveal.passPeak, spent)
        end
        if waiting then
            RefreshClaimReels(vault, held, since)
        end
    end))
end

local function RetryClaim(vault)
    if claimRetry or not (C_Timer and type(C_Timer.After) == "function") then
        return
    end
    claimRetry = true
    C_Timer.After(0.1, Utils.Protect("vault overlay", function()
        claimRetry = false
        if vault:IsShown() and not ProgressWeek() and not AnimationsDisabled() then
            ApplyClaim(vault)
        end
    end))
end

-- The week's progress view goes from a slot that shows its reward.
local function DropProgress(activityFrame)
    BGV.Changes.Clear(activityFrame)
    activityFrame.bgvSlot = nil
    if activityFrame.bgvText then
        activityFrame.bgvText:Hide()
    end
    HideClosedGates(activityFrame)
end

-- A reward's slot while the rewards are still loading: shut, so nothing shows before they all open together,
-- with nothing of a skin's around its gates, nor last week's text on them. The slot's hit area takes the
-- pointer, with nothing to say yet: under it is Blizzard's button, whose tooltip would give the reward away.
local function CoverReward(activityFrame)
    DropProgress(activityFrame)
    HideRewardButton(activityFrame, true)
    EnsureHit(activityFrame)
    activityFrame.bgvHit:Show()
    Case.Cover(activityFrame)
    SyncSkin(activityFrame)
end

function ApplyClaim(vault)
    RestoreScene()
    HideSpecButton(vault)
    HideAwayNote(vault)
    vault.bgvShellReady = nil
    vault.bgvClaimSince = vault.bgvClaimSince or GetTime()
    local waited = GetTime() - vault.bgvClaimSince >= CLAIM_WAIT
    local held, loading = {}, false
    for _, activityFrame in ipairs(type(vault.Activities) == "table" and vault.Activities or {}) do
        local reward = activityFrame.ItemFrame and activityFrame.hasRewards and activityFrame:IsShown() and ClaimReward(activityFrame)
        if reward then
            held[#held + 1] = { frame = activityFrame, reward = reward }
        elseif activityFrame.ItemFrame and activityFrame.hasRewards and activityFrame:IsShown() and not waited then
            loading = true
            CoverReward(activityFrame)
        else
            RestoreVanilla(activityFrame)
        end
    end
    if loading then
        for _, entry in ipairs(held) do
            CoverReward(entry.frame)
        end
        RetryClaim(vault)
        return
    end
    local still = not AtVault()
    local reelsLoading, shown = false, {}
    local budget, started, opened = ReadBudget(), Clock(), 0
    for _, entry in ipairs(held) do
        local activityFrame = entry.frame
        DropProgress(activityFrame)
        if still then
            if activityFrame.bgvHit then
                activityFrame.bgvHit:Hide()
            end
        else
            EnsureHit(activityFrame)
            activityFrame.bgvHit:Show()
        end
        HideRewardButton(activityFrame, true)
        local fresh = not (activityFrame.bgvClaim and activityFrame.bgvClaim.itemDBID == entry.reward.itemDBID)
        activityFrame.bgvClaim = entry.reward
        if fresh then
            opened = opened + 1
            local icons, pending = ClaimIcons(activityFrame, entry.reward, held, budget)
            if still then
                shown[#shown + 1] = { frame = activityFrame, reward = entry.reward, icons = Shuffled(icons) }
            else
                entry.reelCount, entry.reelPending = #icons, pending
                reelsLoading = reelsLoading or pending
                Case.OpenClaim(activityFrame, entry.reward, Shuffled(icons))
                if Case.PointerOnSlot(activityFrame) then
                    ShowRewardTooltip(activityFrame.bgvHit, activityFrame) -- pointed at while it loaded
                end
            end
        end
        -- Blizzard's own art and text under the case go, as on the progress week's slots
        HideDefaultCaption(activityFrame)
        HideDefaultShine(activityFrame)
        SyncSkin(activityFrame)
    end
    if #shown > 0 then
        Case.ShowClaims(shown)
    end
    if opened > 0 and started then
        UI.lastReveal = { open = Clock() - started, passes = 0, passTime = 0, passPeak = 0 }
    end
    if reelsLoading then
        RefreshClaimReels(vault, held, GetTime())
    end
end

-- --- reward day, got ready before the vault is opened ---------------------------------------------------

-- While rewards wait, what their reveal needs is made beforehand, a little at a time: the loot its reels
-- spin through (Rewards.ReadAhead, one dungeon or raid a step), then each rewarded slot's case (Case.Ready,
-- one a step). Never in combat or an instance, nor with the vault or the Adventure Guide open. What
-- interrupts it leaves the rest for later: leaving combat, or the next record of the vault (Characters.lua),
-- which every loading screen brings. Once done, nothing runs until something it depends on changes.
local PREPARE_STEP, GUIDE_WAIT = 0.3, 5
local PREPARE_STEPS = 150
local prepare = { steps = 0 }
local afterCombat = CreateFrame("Frame")
local PrepareStep

local function QueueStep(seconds)
    if not prepare.queued and C_Timer and type(C_Timer.After) == "function" then
        prepare.queued = true
        C_Timer.After(seconds, Utils.Protect("reward day", PrepareStep))
    end
end

-- The slots that will hold a reward: last week's, as they were recorded. Without a record, the rows whose
-- loot doesn't depend on what was done.
local function PrepareSlots()
    local slots = {}
    for _, slot in ipairs(BGV.Characters.Earned() or {}) do
        slots[#slots + 1] = { type = Utils.ThresholdType(slot.row), index = slot.index, level = slot.level, activityTierID = slot.tier }
    end
    if #slots == 0 then
        slots[1] = { type = Utils.ThresholdType("Activities") }
        slots[2] = { type = Utils.ThresholdType("World") }
    end
    return slots
end

function PrepareStep()
    prepare.queued = false
    local slots = prepare.slots
    if not slots then
        return
    end
    if AnimationsDisabled() or Case.VaultIsOpen() or Utils.Call(IsInInstance) == true or prepare.steps >= PREPARE_STEPS then
        prepare.slots = nil
        return
    end
    if Utils.Call(InCombatLockdown) == true then
        afterCombat:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    prepare.steps = prepare.steps + 1
    local guide = EncounterJournal
    if type(guide) == "table" and type(guide.IsShown) == "function" and guide:IsShown() then
        QueueStep(GUIDE_WAIT)
        return
    end
    if BGV.Rewards.ReadAhead(slots) then
        QueueStep(PREPARE_STEP)
        return
    end
    -- the lists are in: the cases
    local vault = WeeklyRewardsFrame
    for _, slot in ipairs(vault and type(vault.GetActivityFrame) == "function" and slots or {}) do
        local activityFrame = slot.index and vault:GetActivityFrame(slot.type, slot.index)
        if activityFrame and not activityFrame.bgvFX then
            Case.Ready(activityFrame)
            QueueStep(PREPARE_STEP)
            return
        end
    end
    prepare.done, prepare.slots = prepare.key, nil
end

Utils.Script(afterCombat, "OnEvent", function(self)
    self:UnregisterEvent("PLAYER_REGEN_ENABLED")
    QueueStep(PREPARE_STEP)
end)

-- Asked whenever the vault was recorded (Core) or the loot spec changed.
function UI.PrepareReveal()
    local week = BGV.Characters.Week()
    if not (week and week.waiting) then
        if prepare.key then
            BGV.Rewards.DropAhead()
            prepare = { steps = 0 }
        end
        return
    end
    -- what the lists depend on: the same again has nothing left to do
    local slots = PrepareSlots()
    -- (in brackets: either can come back with nothing at all, which tostring refuses)
    local parts = { tostring((Utils.LootSpecID())), tostring((BGV.Rewards.CurrentSeason())) }
    for _, slot in ipairs(slots) do
        parts[#parts + 1] = string.format("%s:%s:%s", tostring(slot.type), tostring(slot.level), tostring(slot.activityTierID))
    end
    local key = table.concat(parts, " ")
    if prepare.done == key or AnimationsDisabled() then
        return
    end
    if prepare.key ~= key then
        prepare.key, prepare.steps = key, 0
    end
    prepare.slots = slots
    QueueStep(PREPARE_STEP)
end

-- Out of the progress week: the rewards opened onto (at the vault or away from it), or Blizzard's
-- vault with slot animations off. Nothing is opened on a hidden vault.
local function LeaveWeek(weeklyRewardsFrame)
    if weeklyRewardsFrame and weeklyRewardsFrame:IsShown() and not AnimationsDisabled() then
        ApplyClaim(weeklyRewardsFrame)
    else
        RestoreVault(weeklyRewardsFrame)
    end
end

-- A slot the addon doesn't show (not in the vault's snapshot): all Blizzard's again, its tooltip too.
function UI.Clear(activityFrame)
    RestoreVanilla(activityFrame)
end

local function ShowReward(activityFrame, slot, info)
    if type(info) == "table" then
        if Utils.IsUsableNumber(info.itemLevel) then
            slot.itemLevel = info.itemLevel
        end
        if type(info.qualityName) == "string" and info.qualityName ~= "" then
            slot.itemQuality = info.qualityName
        end
        if Utils.IsUsableNumber(info.quality) then
            slot.quality = info.quality
        end
        if type(info.link) == "string" and info.link ~= "" then
            slot.rewardLink = info.link
        end
        if type(info.upgradeTrack) == "string" and info.upgradeTrack ~= "" then
            slot.upgradeTrack = info.upgradeTrack
        end
        if Utils.IsUsableNumber(info.upgradeLevel) then
            slot.upgradeLevel = info.upgradeLevel
        end
        if Utils.IsUsableNumber(info.upgradeMax) then
            slot.upgradeMax = info.upgradeMax
        end
        if info.icon and not Utils.IsSecret(info.icon) then
            slot.rewardIcon = info.icon
        end
    elseif Utils.IsUsableNumber(info) then
        slot.itemLevel = info
    end

    local rewardText = BGV.GreatVault.DetailText(slot)
    if rewardText then
        activityFrame.bgvReward:SetText(rewardText)
        activityFrame.bgvReward:Show()
    else
        activityFrame.bgvReward:Hide()
    end
    LayoutLines(activityFrame)
    UpdateFX(activityFrame, slot)
    BGV.Changes.Layout(activityFrame, slot)
end

-- A slot whose unlock has played (Changes.lua) is at rest: its gates, its text, and open if it's pointed at.
function UI.Settle(activityFrame)
    local slot = activityFrame.bgvSlot
    if slot then
        activityFrame.bgvText:Show()
        UpdateFX(activityFrame, slot)
        SyncSkin(activityFrame)
    end
end

function UI.Apply(activityFrame, slot)
    if not activityFrame or type(slot) ~= "table" then
        return
    end

    EnsureLines(activityFrame)
    Case.RaiseAboveGlow(activityFrame)
    activityFrame.bgvToken = (activityFrame.bgvToken or 0) + 1
    local token = activityFrame.bgvToken
    activityFrame.bgvSlot = slot

    activityFrame.bgvProgress:SetText(BGV.GreatVault.ProgressText(slot))
    if slot.unlocked then
        activityFrame.bgvProgress:SetTextColor(0.2, 1, 0.2)
    else
        activityFrame.bgvProgress:SetTextColor(0.95, 0.95, 0.95)
    end
    activityFrame.bgvProgress:Show()
    HideDefaultCaption(activityFrame)
    HideDefaultShine(activityFrame)

    local rewardText = BGV.GreatVault.DetailText(slot)
    if rewardText then
        activityFrame.bgvReward:SetText(rewardText)
        activityFrame.bgvReward:Show()
    else
        activityFrame.bgvReward:Hide()
    end
    LayoutLines(activityFrame)
    UpdateFX(activityFrame, slot)
    BGV.Changes.Layout(activityFrame, slot)
    SyncSkin(activityFrame)

    if Utils.IsUsableNumber(slot.itemLevel) or type(slot.itemQuality) == "string" or slot.rewardIcon then
        return
    end

    BGV.Rewards.ResolveReward(slot.source, function(info)
        if activityFrame.bgvToken ~= token or activityFrame.bgvSlot ~= slot then
            return
        end
        ShowReward(activityFrame, slot, info)
    end)
end

function UI.Update(weeklyRewardsFrame)
    if not weeklyRewardsFrame or type(weeklyRewardsFrame.GetActivityFrame) ~= "function" then
        return
    end
    if not ProgressWeek() then
        weeklyRewardsFrame.bgvShellReady = nil
        LeaveWeek(weeklyRewardsFrame)
        return
    end

    weeklyRewardsFrame.bgvShellReady = true
    RefreshSpecButton(weeklyRewardsFrame)
    RefreshAwayNote(weeklyRewardsFrame)
    BGV.GreatVault.Invalidate()
    local snapshot = BGV.GreatVault.GetSnapshot()
    local seen = {}

    for _, slot in ipairs(snapshot) do
        local activityFrame = weeklyRewardsFrame:GetActivityFrame(slot.type, slot.index)
        if activityFrame then
            seen[activityFrame] = true
            UI.Apply(activityFrame, slot)
        end
    end

    if type(weeklyRewardsFrame.Activities) == "table" then
        for _, activityFrame in ipairs(weeklyRewardsFrame.Activities) do
            if not seen[activityFrame] then
                UI.Clear(activityFrame)
            end
        end
    end
end

-- What is new since the window last showed the slots plays on them (Changes.lua).
local PlayChanges = Utils.Protect("vault changes", function(weeklyRewardsFrame)
    BGV.Changes.Play(weeklyRewardsFrame)
end)

function UI.SafeUpdate(weeklyRewardsFrame)
    if not weeklyRewardsFrame or not weeklyRewardsFrame.IsShown or not weeklyRewardsFrame:IsShown() then
        return
    end

    local ok, err = pcall(UI.Update, weeklyRewardsFrame)
    if not ok then
        Utils.NoteError("vault overlay", err)
    end
    PlayChanges(weeklyRewardsFrame)
end

function UI.ScheduleContent(weeklyRewardsFrame)
    if not ProgressWeek() then
        return
    end
    if not weeklyRewardsFrame or not Case.VaultIsOpen() or weeklyRewardsFrame.bgvContentQueued then
        return
    end
    weeklyRewardsFrame.bgvContentQueued = true
    BGV.GreatVault.RequestRunData()
    if not (C_Timer and type(C_Timer.After) == "function") then
        weeklyRewardsFrame.bgvContentQueued = nil
        return
    end
    C_Timer.After(0, Utils.Protect("reel preload", function()
        weeklyRewardsFrame.bgvContentQueued = nil
        if not Case.VaultIsOpen() then
            return
        end
        if weeklyRewardsFrame.bgvPumping then
            return
        end
        weeklyRewardsFrame.bgvPumping = true
        -- A restart (e.g. after a loot spec change) supersedes any run still scheduled.
        local generation = (weeklyRewardsFrame.bgvPumpGen or 0) + 1
        weeklyRewardsFrame.bgvPumpGen = generation
        weeklyRewardsFrame.bgvPumpStalls = 0
        local index = weeklyRewardsFrame.bgvPumpIndex or 1
        local Step
        -- A step that fails ends this run (the error noted), so the next show starts it again.
        local function SafeStep()
            local ok, err = pcall(Step)
            if not ok then
                weeklyRewardsFrame.bgvPumping = nil
                Utils.NoteError("reel preload", err)
            end
        end
        function Step()
            if weeklyRewardsFrame.bgvPumpGen ~= generation then
                return
            end
            if not Case.VaultIsOpen() then
                weeklyRewardsFrame.bgvPumping = nil
                return
            end
            local ok, snapshot = pcall(BGV.GreatVault.GetSnapshot)
            if not ok or type(snapshot) ~= "table" then
                weeklyRewardsFrame.bgvPumping = nil
                return
            end
            while index <= #snapshot do
                local slot = snapshot[index]
                if slot.unlocked and not AnimationsDisabled() then
                    break
                end
                index = index + 1
            end
            weeklyRewardsFrame.bgvPumpIndex = index
            if index > #snapshot then
                weeklyRewardsFrame.bgvPumping = nil
                weeklyRewardsFrame.bgvPumpIndex = nil
                weeklyRewardsFrame.bgvPumpCount = nil
                return
            end
            local icons, pending = BGV.Rewards.PossibleIcons(snapshot[index])
            local count = type(icons) == "table" and #icons or 0
            if pending and count <= (weeklyRewardsFrame.bgvPumpCount or -1) then
                -- No progress this pass. Loot often arrives without a journal event, so retry on a
                -- short timer for a few seconds before falling back to waiting for one.
                weeklyRewardsFrame.bgvPumpStalls = (weeklyRewardsFrame.bgvPumpStalls or 0) + 1
                if weeklyRewardsFrame.bgvPumpStalls <= PUMP_STALL_RETRIES then
                    C_Timer.After(PUMP_STALL_DELAY, SafeStep)
                    return
                end
                weeklyRewardsFrame.bgvPumping = nil
                weeklyRewardsFrame.bgvPumpWait = true
                return
            end
            weeklyRewardsFrame.bgvPumpStalls = 0
            if pending then
                weeklyRewardsFrame.bgvPumpCount = count
            else
                index = index + 1
                weeklyRewardsFrame.bgvPumpIndex = index
                weeklyRewardsFrame.bgvPumpCount = nil
            end
            if index <= #snapshot then
                C_Timer.After(0.05, SafeStep)
            else
                weeklyRewardsFrame.bgvPumping = nil
                weeklyRewardsFrame.bgvPumpIndex = nil
            end
        end
        C_Timer.After(0.05, SafeStep)
    end))
end

local function CloseOpenGates(weeklyRewardsFrame)
    if BGV.Faces then
        BGV.Faces.Stop()
    end
    BGV.Changes.Shut()
    if not ProgressWeek() then
        RestoreVault(weeklyRewardsFrame)
        return
    end
    local frames = weeklyRewardsFrame and weeklyRewardsFrame.Activities
    if type(frames) ~= "table" then
        return
    end
    for _, activityFrame in ipairs(frames) do
        activityFrame.bgvHoverGen = (activityFrame.bgvHoverGen or 0) + 1
        HideDefaultShine(activityFrame)
        Case.Shut(activityFrame)
    end
end

local function KeepShell(weeklyRewardsFrame)
    if not ProgressWeek() then
        LeaveWeek(weeklyRewardsFrame)
        return
    end
    local frames = weeklyRewardsFrame and weeklyRewardsFrame.Activities
    if type(frames) ~= "table" then
        return
    end
    for _, activityFrame in ipairs(frames) do
        if activityFrame.bgvSlot then
            HideDefaultCaption(activityFrame)
            HideDefaultShine(activityFrame)
        end
    end
end

function UI.Hook()
    if UI.hooked or type(WeeklyRewardsFrame) ~= "table" or type(hooksecurefunc) ~= "function" then
        return false
    end

    -- The hooks go on the vault frame itself: it copied its methods from WeeklyRewardsMixin when it
    -- was made, so hooks on the mixin never reach it (in game, WeeklyRewardsFrame.Refresh ~=
    -- WeeklyRewardsMixin.Refresh once hooked). Blizzard refreshes on every show (FullRefresh) and
    -- on every WEEKLY_REWARDS_UPDATE while it's open. The slots' own art and text are kept down
    -- by the hooks on those regions (BuryShownRegion, BuryDefaultRegion, KillAnim).
    if type(WeeklyRewardsFrame.Refresh) == "function" then
        Hook(WeeklyRewardsFrame, "Refresh", function(self)
            if not ProgressWeek() then
                LeaveWeek(self)
                return
            end
            if not self:IsShown() then
                return
            end
            if self.bgvShellReady then
                KeepShell(self)
                PlayChanges(self)
                -- reel lists still loading when it last closed carry on
                UI.ScheduleContent(self)
                return
            end
            UI.SafeUpdate(self)
            UI.ScheduleContent(self)
        end)
    end

    if WeeklyRewardsFrame and not WeeklyRewardsFrame.bgvHideHook then
        WeeklyRewardsFrame.bgvHideHook = true
        HookScript(WeeklyRewardsFrame, "OnShow", SyncSkinSoon)
        HookScript(WeeklyRewardsFrame, "OnHide", function(self)
            CloseOpenGates(self)
        end)
    end

    -- Every refresh decides on Blizzard's "unclaimed rewards" box here, so the line under it follows.
    if WeeklyRewardsFrame and type(WeeklyRewardsFrame.UpdateOverlay) == "function" and not WeeklyRewardsFrame.bgvOverlayHook then
        WeeklyRewardsFrame.bgvOverlayHook = true
        Hook(WeeklyRewardsFrame, "UpdateOverlay", function(self)
            RefreshAwayNote(self)
        end)
    end

    -- EllesmereUI's square Collect buttons glow gold when selected (SyncCollectGlow).
    local concessions = WeeklyRewardsFrame.ConcessionsFrame and WeeklyRewardsFrame.ConcessionsFrame.Rewards
    if type(concessions) == "table" and type(concessions.GetChildren) == "function" then
        for _, button in ipairs({ concessions:GetChildren() }) do
            if type(button) == "table" and type(button.SetSelectionState) == "function" and not button.bgvGlowHook then
                button.bgvGlowHook = true
                Hook(button, "SetSelectionState", SyncCollectGlow)
            end
        end
    end

    -- Pointing at Collect saddens the gates (Faces.lua).
    if BGV.Faces and WeeklyRewardsFrame then
        BGV.Faces.Hook(WeeklyRewardsFrame)
    end

    UI.hooked = true
    return true
end

function UI.RefreshOpenFrame()
    local vault = WeeklyRewardsFrame
    if not (vault and type(vault.IsShown) == "function" and vault:IsShown()) then
        -- changed while the vault was closed: it's laid out afresh when it shows (the refresh hook)
        if vault then
            vault.bgvShellReady = nil
        end
        return
    end
    if not ProgressWeek() then
        LeaveWeek(vault)
        return
    end
    UI.SafeUpdate(vault)
end
