local _, BGV = ...

BGV.GreatVault = {}

local GreatVault = BGV.GreatVault
local Utils = BGV.Utils
local L = BGV.L

local cache
local runCache
local worldCache
local mapsReady = false
local mapsRequested = false
local retriedShortHistory = false

local DISPLAY_ORDER = { "Raid", "Activities", "World", "RankedPvP" }

function GreatVault.Invalidate()
    cache = nil
    runCache = nil
    worldCache = nil
end

function GreatVault.NoteMapsUpdated()
    mapsReady = true
end

function GreatVault.PrepareForNewRuns()
    mapsReady = false
    mapsRequested = false
    retriedShortHistory = false
end

function GreatVault.RequestRunData()
    if mapsRequested then
        return
    end
    if not (C_MythicPlus and type(C_MythicPlus.RequestMapInfo) == "function") then
        mapsReady = true
        return
    end
    mapsRequested = true
    Utils.Call(C_MythicPlus.RequestMapInfo)
end

local function RawActivities()
    if not (C_WeeklyRewards and type(C_WeeklyRewards.GetActivities) == "function") then
        return {}
    end

    local activities = Utils.Call(C_WeeklyRewards.GetActivities)
    if type(activities) ~= "table" then
        return {}
    end
    return activities
end

-- The vault's slots in a string: what each holds (kind, level, progress, reward count) and whether
-- rewards wait. Equal strings mean nothing a loot list is read from has changed; nil when that
-- can't be told.
local SIGNATURE_FIELDS = { "type", "index", "threshold", "progress", "level", "activityTierID", "id" }

function GreatVault.Signature()
    local parts = {}
    for _, name in ipairs({ "CanClaimRewards", "HasGeneratedRewards", "HasAvailableRewards" }) do
        local ask = C_WeeklyRewards and C_WeeklyRewards[name]
        parts[#parts + 1] = tostring(type(ask) == "function" and Utils.Call(ask) == true)
    end
    for _, activity in ipairs(RawActivities()) do
        if type(activity) ~= "table" then
            return nil
        end
        for _, field in ipairs(SIGNATURE_FIELDS) do
            local value = activity[field]
            if value ~= nil and not Utils.IsUsableNumber(value) then
                return nil
            end
            parts[#parts + 1] = tostring(value)
        end
        parts[#parts + 1] = type(activity.rewards) == "table" and tostring(#activity.rewards) or "-"
    end
    return table.concat(parts, ":")
end

local function IsDisplayActivity(activity)
    if type(activity) ~= "table" then
        return false
    end

    if not Utils.IsUsableNumber(activity.type) or not Utils.IsUsableNumber(activity.index) then
        return false
    end

    if not Utils.IsUsableNumber(activity.threshold) or not Utils.IsUsableNumber(activity.progress) then
        return false
    end

    local concessions = Utils.ThresholdType("Concession")
    local alsoReceive = Utils.ThresholdType("AlsoReceive")
    local none = Utils.ThresholdType("None")
    if Utils.SameType(activity.type, concessions) or Utils.SameType(activity.type, alsoReceive) or Utils.SameType(activity.type, none) then
        return false
    end

    return true
end

function GreatVault.CategoryName(activityType)
    if Utils.SameType(activityType, Utils.ThresholdType("Raid")) then
        return Utils.GameText("RAIDS", "Raids")
    end
    if Utils.SameType(activityType, Utils.ThresholdType("Activities")) then
        return Utils.GameText("DUNGEONS", "Dungeons")
    end
    if Utils.SameType(activityType, Utils.ThresholdType("World")) then
        return Utils.GameText("WORLD", "World")
    end
    if Utils.SameType(activityType, Utils.ThresholdType("RankedPvP")) then
        return Utils.GameText("PVP", "PvP")
    end
    return L["Great Vault"]
end

function GreatVault.UnitName(activity)
    if Utils.SameType(activity.type, Utils.ThresholdType("Raid")) then
        return L["Raid Bosses"]
    end
    if Utils.SameType(activity.type, Utils.ThresholdType("Activities")) then
        if Utils.IsHeroicDungeonTier(activity.activityTierID) then
            return L["Heroic"]
        end
        return L["Mythic+"]
    end
    if Utils.SameType(activity.type, Utils.ThresholdType("World")) then
        return L["World"]
    end
    if Utils.SameType(activity.type, Utils.ThresholdType("RankedPvP")) then
        return L["PvP"]
    end
    return L["Activities"]
end

function GreatVault.QualifierText(activity)
    if not Utils.IsUsableNumber(activity.level) then
        return nil
    end

    if Utils.SameType(activity.type, Utils.ThresholdType("Raid")) then
        return Utils.DifficultyName(activity.level)
    end

    if Utils.SameType(activity.type, Utils.ThresholdType("Activities")) then
        if Utils.IsHeroicDungeonTier(activity.activityTierID) then
            return L["Heroic"]
        end
        if activity.level >= 1 then
            return "+" .. activity.level
        end
        if activity.level == 0 then
            return L["Mythic"]
        end
        return nil
    end

    if Utils.SameType(activity.type, Utils.ThresholdType("World")) then
        if activity.level > 0 then
            local pattern = Utils.GameText("GREAT_VAULT_WORLD_TIER", "Tier %d")
            return string.format(pattern, activity.level)
        end
        return nil
    end

    if Utils.SameType(activity.type, Utils.ThresholdType("RankedPvP")) then
        if PVPUtil and type(PVPUtil.GetTierName) == "function" then
            local name = Utils.Call(PVPUtil.GetTierName, activity.level)
            if Utils.IsUsableString(name) then
                return name
            end
        end
    end
end

local function MapName(mapID)
    if not Utils.IsUsableNumber(mapID) then
        return nil
    end

    if C_ChallengeMode and type(C_ChallengeMode.GetMapUIInfo) == "function" then
        local name = Utils.Call(C_ChallengeMode.GetMapUIInfo, mapID)
        if Utils.IsUsableString(name) then
            return name
        end
    end

    return string.format(L["Mythic+ %d"], mapID)
end

local function CompletionTime(date)
    if type(date) ~= "table" then
        return nil
    end
    if not Utils.IsUsableNumber(date.year) or not Utils.IsUsableNumber(date.month) or not Utils.IsUsableNumber(date.monthDay) then
        return nil
    end
    local hour = Utils.IsUsableNumber(date.hour) and date.hour or 0
    local minute = Utils.IsUsableNumber(date.minute) and date.minute or 0
    return (((date.year * 12 + date.month) * 31 + date.monthDay) * 24 + hour) * 60 + minute
end

local function SortRunsByTime(runs)
    table.sort(runs, function(left, right)
        local leftTime = left.completedAt
        local rightTime = right.completedAt
        if leftTime and rightTime and leftTime ~= rightTime then
            return leftTime < rightTime
        end
        if leftTime and not rightTime then
            return true
        end
        if rightTime and not leftTime then
            return false
        end
        if left.level ~= right.level then
            return left.level > right.level
        end
        return (left.name or "") < (right.name or "")
    end)
end

local function ReadRunHistory()
    if not (C_MythicPlus and type(C_MythicPlus.GetRunHistory) == "function") then
        return nil
    end

    -- This week's runs, the ones that finished over time included: those still count for the Great
    -- Vault. Blizzard's vault reads the same list.
    return Utils.Call(C_MythicPlus.GetRunHistory, false, true)
end

local DungeonCounts

local function CompletedRuns()
    if runCache then
        return runCache
    end

    local history = ReadRunHistory()
    if type(history) ~= "table" then
        GreatVault.RequestRunData()
        return {}
    end

    local runs = {}
    for _, run in ipairs(history) do
        if type(run) == "table" and Utils.IsUsableNumber(run.level) and run.level >= 1 then
            runs[#runs + 1] = {
                level = run.level,
                name = MapName(run.mapChallengeModeID),
                completed = run.completed ~= false,
                completedAt = CompletionTime(run.completionDate),
            }
        end
    end

    local _, _, numMythicPlus = DungeonCounts()
    local historyShort = numMythicPlus > #runs
    if not mapsReady or (historyShort and not retriedShortHistory) then
        if mapsReady and historyShort then
            retriedShortHistory = true
            mapsRequested = false
        end
        GreatVault.RequestRunData()
        if not mapsReady then
            SortRunsByTime(runs)
            return runs
        end
    end

    SortRunsByTime(runs)

    runCache = runs
    return runCache
end

DungeonCounts = function()
    if not (C_WeeklyRewards and type(C_WeeklyRewards.GetNumCompletedDungeonRuns) == "function") then
        return 0, 0, 0
    end

    local heroic, mythic, mythicPlus = Utils.Call(C_WeeklyRewards.GetNumCompletedDungeonRuns)
    return tonumber(heroic) or 0, tonumber(mythic) or 0, tonumber(mythicPlus) or 0
end

function GreatVault.DungeonRows(threshold)
    local rows = {}
    local runs = CompletedRuns()
    local counted = 0
    local limit = Utils.IsUsableNumber(threshold) and threshold or 0
    local byLevel = {}
    for _, run in ipairs(runs) do
        byLevel[#byLevel + 1] = run
    end
    table.sort(byLevel, function(left, right)
        if left.level ~= right.level then
            return left.level > right.level
        end
        local leftTime = left.completedAt or 0
        local rightTime = right.completedAt or 0
        if leftTime ~= rightTime then
            return leftTime < rightTime
        end
        return (left.name or "") < (right.name or "")
    end)
    local countsFor = {}
    local rewardRun
    for index, run in ipairs(byLevel) do
        if index <= limit then
            countsFor[run] = true
            if index == limit then
                rewardRun = run
            end
        end
    end

    for _, run in ipairs(runs) do
        local counts = countsFor[run] == true
        if counts then
            counted = counted + 1
        end
        rows[#rows + 1] = {
            name = run.name,
            level = run.level,
            counts = counts,
            setsReward = run == rewardRun,
            text = string.format("+%d %s%s", run.level, run.name or L["Mythic+"], run.completed and "" or (" " .. L["(incomplete)"])),
        }
    end

    if not Utils.IsUsableNumber(threshold) or counted >= threshold then
        return rows
    end

    local heroic, mythic = DungeonCounts()
    local missing = threshold - counted

    while mythic > 0 and missing > 0 do
        rows[#rows + 1] = {
            name = L["Mythic dungeon"],
            level = 0,
            counts = true,
            setsReward = missing == 1,
            text = L["Mythic dungeon"],
        }
        mythic = mythic - 1
        missing = missing - 1
        counted = counted + 1
    end

    while heroic > 0 and missing > 0 do
        rows[#rows + 1] = {
            name = L["Heroic dungeon"],
            level = -1,
            counts = true,
            setsReward = missing == 1,
            text = L["Heroic dungeon"],
        }
        heroic = heroic - 1
        missing = missing - 1
    end

    return rows
end

local function EncounterName(encounterID)
    if not Utils.IsUsableNumber(encounterID) or type(EJ_GetEncounterInfo) ~= "function" then
        return nil, nil
    end

    local name, _, journalEncounterID, _, _, journalInstanceID, dungeonEncounterID = Utils.Call(EJ_GetEncounterInfo, encounterID)
    local instanceName
    if Utils.IsUsableNumber(journalInstanceID) and type(EJ_GetInstanceInfo) == "function" then
        instanceName = Utils.Call(EJ_GetInstanceInfo, journalInstanceID)
    end

    if not Utils.IsUsableString(name) then
        name = nil
    end
    if not Utils.IsUsableString(instanceName) then
        instanceName = nil
    end
    return name, instanceName, journalInstanceID, journalEncounterID, dungeonEncounterID
end

function GreatVault.RaidRows(activityType, index)
    if BGV.Rewards and BGV.Rewards.EnsureJournal then
        BGV.Rewards.EnsureJournal()
    end
    local rows = {}
    if not (C_WeeklyRewards and type(C_WeeklyRewards.GetActivityEncounterInfo) == "function") then
        return rows
    end

    local encounters = Utils.Call(C_WeeklyRewards.GetActivityEncounterInfo, activityType, index)
    if type(encounters) ~= "table" then
        return rows
    end

    for _, encounter in ipairs(encounters) do
        local name, instanceName, journalInstanceID, journalEncounterID, dungeonEncounterID = EncounterName(encounter.encounterID)
        local difficultyName = Utils.DifficultyName(encounter.bestDifficulty)
        rows[#rows + 1] = {
            name = name or string.format(L["Encounter %s"], Utils.IsUsableNumber(encounter.encounterID) and tostring(encounter.encounterID) or "?"),
            instanceName = instanceName,
            journalInstanceID = Utils.IsUsableNumber(journalInstanceID) and journalInstanceID or nil,
            journalEncounterID = Utils.IsUsableNumber(journalEncounterID) and journalEncounterID or nil,
            dungeonEncounterID = Utils.IsUsableNumber(dungeonEncounterID) and dungeonEncounterID or nil,
            activityEncounterID = Utils.IsUsableNumber(encounter.encounterID) and encounter.encounterID or nil,
            instanceID = Utils.IsUsableNumber(encounter.instanceID) and encounter.instanceID or nil,
            difficultyID = Utils.IsUsableNumber(encounter.bestDifficulty) and Utils.RaidDifficulty(encounter.bestDifficulty) or nil,
            uiOrder = Utils.IsUsableNumber(encounter.uiOrder) and encounter.uiOrder or nil,
            difficultyName = difficultyName,
            defeated = Utils.IsUsableNumber(encounter.bestDifficulty) and encounter.bestDifficulty > 0,
        }
    end
    -- by raid, the bosses killed first; sorted by what was read, never by the game's own values
    table.sort(rows, function(left, right)
        if left.instanceID ~= right.instanceID then
            return (left.instanceID or 0) < (right.instanceID or 0)
        end
        if left.defeated ~= right.defeated then
            return left.defeated
        end
        return (left.uiOrder or 0) < (right.uiOrder or 0)
    end)

    return rows
end

local function WorldProgress()
    if worldCache then
        return worldCache
    end

    worldCache = {}
    local worldType = Utils.ThresholdType("World")
    if not worldType or not (C_WeeklyRewards and type(C_WeeklyRewards.GetSortedProgressForActivity) == "function") then
        return worldCache
    end

    local progress = Utils.Call(C_WeeklyRewards.GetSortedProgressForActivity, worldType, true)
    if type(progress) ~= "table" then
        return worldCache
    end

    for _, tier in ipairs(progress) do
        if type(tier) == "table" and Utils.IsUsableNumber(tier.numPoints) and tier.numPoints > 0 then
            worldCache[#worldCache + 1] = {
                difficulty = Utils.IsUsableNumber(tier.difficulty) and tier.difficulty or 0,
                count = tier.numPoints,
            }
        end
    end

    return worldCache
end

function GreatVault.WorldRows(threshold)
    local rows = {}
    local remaining = Utils.IsUsableNumber(threshold) and threshold or 0

    for _, tier in ipairs(WorldProgress()) do
        local used = math.min(tier.count, math.max(remaining, 0))
        local text
        if tier.difficulty > 1 then
            text = string.format(L["Delve tier %d x%d"], tier.difficulty, tier.count)
        else
            text = string.format(L["World activities x%d"], tier.count)
        end

        rows[#rows + 1] = {
            difficulty = tier.difficulty,
            count = tier.count,
            used = used,
            counts = used > 0,
            text = text,
        }
        remaining = remaining - used
    end

    return rows
end

local function FindNext(activity, activities)
    local nextSlot
    for _, candidate in ipairs(activities) do
        if candidate ~= activity and Utils.SameType(candidate.type, activity.type) and candidate.index > activity.index then
            if not nextSlot or candidate.index < nextSlot.index then
                nextSlot = candidate
            end
        end
    end
    return nextSlot
end

local function BuildSlot(activity, activities)
    local unlocked = activity.progress >= activity.threshold
    local nextSlot = FindNext(activity, activities)
    local slot = {
        type = activity.type,
        index = activity.index,
        id = Utils.IsUsableNumber(activity.id) and activity.id or nil,
        activityTierID = Utils.IsUsableNumber(activity.activityTierID) and activity.activityTierID or nil,
        threshold = activity.threshold,
        progress = activity.progress,
        level = Utils.IsUsableNumber(activity.level) and activity.level or nil,
        unlocked = unlocked,
        category = GreatVault.CategoryName(activity.type),
        unit = GreatVault.UnitName(activity),
        qualifier = GreatVault.QualifierText(activity),
        itemLevel = nil,
        itemQuality = nil,
        runs = nil,
        encounters = nil,
        worldTiers = nil,
        nextThreshold = nextSlot and nextSlot.threshold or nil,
        nextProgress = nextSlot and nextSlot.progress or nil,
        source = activity,
    }

    if Utils.SameType(activity.type, Utils.ThresholdType("Activities")) then
        slot.runs = GreatVault.DungeonRows(activity.threshold)
    elseif Utils.SameType(activity.type, Utils.ThresholdType("Raid")) then
        slot.level = Utils.RaidDifficulty(slot.level)
        slot.encounters = GreatVault.RaidRows(activity.type, activity.index)
        slot.killSummary = GreatVault.KillSummary(slot.encounters)
        activity.bgvEncounters = slot.encounters
    elseif Utils.SameType(activity.type, Utils.ThresholdType("World")) then
        slot.worldTiers = GreatVault.WorldRows(activity.threshold)
    end

    local reward = BGV.Rewards.ResolveReward(activity)
    if type(reward) == "table" then
        slot.itemLevel = reward.itemLevel
        slot.itemQuality = reward.qualityName
        slot.quality = reward.quality
        slot.rewardLink = reward.link
        slot.upgradeTrack = reward.upgradeTrack
        slot.upgradeLevel = reward.upgradeLevel
        slot.upgradeMax = reward.upgradeMax
        slot.rewardIcon = reward.icon
    end

    return slot
end

-- A slot's reward item level. A slot read before its reward item had loaded is looked up again: nil until
-- it's in, and then every `onReady` that asked meanwhile is called. Kept beside the snapshot, whose
-- slots stay as they are.
local lookups = setmetatable({}, { __mode = "k" })

function GreatVault.ItemLevel(slot, onReady)
    if Utils.IsUsableNumber(slot.itemLevel) then
        return slot.itemLevel
    end
    local lookup = lookups[slot]
    if not lookup then
        if type(slot.source) ~= "table" then
            return nil
        end
        lookup = { asked = {} }
        lookups[slot] = lookup
        local info = BGV.Rewards.ResolveReward(slot.source, function(ready)
            if type(ready) == "table" and Utils.IsUsableNumber(ready.itemLevel) then
                lookup.itemLevel = ready.itemLevel
                local asked = lookup.asked
                lookup.asked = {}
                for callback in pairs(asked) do
                    callback()
                end
            end
        end)
        if type(info) == "table" and Utils.IsUsableNumber(info.itemLevel) then
            lookup.itemLevel = info.itemLevel
        end
    end
    if not lookup.itemLevel and onReady then
        lookup.asked[onReady] = true
    end
    return lookup.itemLevel
end

-- What raises an unlocked slot's reward: { nextLevel, itemLevel }, nil at the top. Looked up when it's
-- asked for, and kept. A raid's comes from an item that may still be loading: none until then, and
-- `onReady` is called once it's in.
function GreatVault.Upgrade(slot, onReady)
    if slot.unlocked and slot.upgrade == nil and type(slot.source) == "table" then
        slot.upgrade = BGV.Rewards.GetNextIncrease(slot.source, not slot.upgradeAwaited and onReady or nil)
        slot.upgradeAwaited = slot.upgradeAwaited or onReady ~= nil
    end
    return slot.upgrade
end

function GreatVault.KillSummary(encounters)
    if type(encounters) ~= "table" then
        return nil
    end

    local counts = {}
    local order = {}
    for _, encounter in ipairs(encounters) do
        if encounter.defeated and type(encounter.difficultyName) == "string" then
            if not counts[encounter.difficultyName] then
                order[#order + 1] = encounter.difficultyName
                counts[encounter.difficultyName] = 0
            end
            counts[encounter.difficultyName] = counts[encounter.difficultyName] + 1
        end
    end

    if #order == 0 then
        return nil
    end

    local parts = {}
    for _, name in ipairs(order) do
        parts[#parts + 1] = string.format("%s x%d", name, counts[name])
    end
    return table.concat(parts, ", ")
end

function GreatVault.GetSnapshot()
    if cache then
        return cache
    end

    local activities = {}
    for _, activity in ipairs(RawActivities()) do
        if IsDisplayActivity(activity) then
            activities[#activities + 1] = activity
        end
    end

    local snapshot = {}
    for _, activity in ipairs(activities) do
        snapshot[#snapshot + 1] = BuildSlot(activity, activities)
    end

    -- each slot's row looked up once, not in every comparison
    local order = {}
    for index, name in ipairs(DISPLAY_ORDER) do
        local kind = Utils.ThresholdType(name)
        for _, slot in ipairs(snapshot) do
            if Utils.SameType(slot.type, kind) then
                order[slot] = index
            end
        end
    end
    table.sort(snapshot, function(left, right)
        local leftOrder, rightOrder = order[left] or 99, order[right] or 99
        if leftOrder ~= rightOrder then
            return leftOrder < rightOrder
        end
        return left.index < right.index
    end)

    cache = snapshot
    return cache
end

-- What to run next: the fewest activities that unlock a slot or raise a slot's reward, from the
-- vault's own numbers (its thresholds, and the next item level it gives a slot: GreatVault.Upgrade).
local NEXT_ROWS = { "Raid", "Activities", "World" }

local function RowOf(slot)
    for _, name in ipairs(NEXT_ROWS) do
        if Utils.SameType(slot.type, Utils.ThresholdType(name)) then
            return name
        end
    end
end

-- How many of this week's activities of the slot's row count at `level` or higher; nil when that
-- can't be told.
local function DoneAtLeast(row, slot, level)
    local done = 0
    if row == "Activities" then
        for _, run in ipairs(CompletedRuns()) do
            if run.level >= level then
                done = done + 1
            end
        end
        if level <= 0 then
            local _, mythic = DungeonCounts()
            done = done + mythic
        end
    elseif row == "Raid" then
        local rank = Utils.RAID_RANK[Utils.RaidDifficulty(level)]
        if not rank or type(slot.encounters) ~= "table" then
            return nil
        end
        for _, encounter in ipairs(slot.encounters) do
            if (Utils.RAID_RANK[encounter.difficultyID] or 0) >= rank then
                done = done + 1
            end
        end
    else
        for _, tier in ipairs(WorldProgress()) do
            if tier.difficulty >= level then
                done = done + tier.count
            end
        end
    end
    return done
end

-- What counts toward the next level: "+10 or higher", "Heroic or higher" ("Mythic": there's nothing
-- above it), "Tier 8 or higher".
local function LevelText(row, level)
    if row == "Activities" then
        if level >= 2 then
            return string.format(L["+%d or higher"], level)
        end
        return L["Mythic dungeon"]
    elseif row == "Raid" then
        local name = Utils.DifficultyName(level)
        local top = Utils.RAID_RANK[Utils.RaidDifficulty(level)] == 4
        return name and (top and name or string.format(L["%s or higher"], name)) or nil
    elseif level > 1 then
        return string.format(L["Tier %d or higher"], level)
    end
end

-- The step: { slot, need, what, itemLevel (raising a reward) }, or nil when nothing is left to gain
-- this week. The fewest activities win; for as many, unlocking a slot (one more choice) before
-- raising one, then the higher item level. `onReady` is called when a level it was missing is in
-- (GreatVault.Upgrade).
function GreatVault.NextStep(snapshot, onReady)
    local best
    local function Better(step)
        if not best or step.need ~= best.need then
            return not best or step.need < best.need
        end
        if (step.itemLevel == nil) ~= (best.itemLevel == nil) then
            return step.itemLevel == nil
        end
        return step.itemLevel ~= nil and step.itemLevel > best.itemLevel
    end
    local lockedSeen = {}
    for _, slot in ipairs(type(snapshot) == "table" and snapshot or {}) do
        local row = type(slot) == "table" and RowOf(slot)
        if row and Utils.IsUsableNumber(slot.threshold) and Utils.IsUsableNumber(slot.progress) then
            local upgrade = GreatVault.Upgrade(slot, onReady)
            local step
            if not slot.unlocked then
                -- only a row's first locked slot: the others need more
                if not lockedSeen[row] then
                    lockedSeen[row] = true
                    local what = row == "Activities" and GreatVault.CategoryName(slot.type)
                        or slot.unit or GreatVault.UnitName(slot)
                    step = { slot = slot, need = slot.threshold - slot.progress, what = what }
                end
            elseif type(upgrade) == "table" and Utils.IsUsableNumber(upgrade.nextLevel)
                and Utils.IsUsableNumber(upgrade.itemLevel)
                and not (Utils.IsUsableNumber(slot.itemLevel) and upgrade.itemLevel <= slot.itemLevel) then
                local done = DoneAtLeast(row, slot, upgrade.nextLevel)
                local what = LevelText(row, upgrade.nextLevel)
                if done and what and done < slot.threshold then
                    step = { slot = slot, need = slot.threshold - done, what = what, itemLevel = upgrade.itemLevel }
                end
            end
            if step and step.need > 0 and type(step.what) == "string" and Better(step) then
                best = step
            end
        end
    end
    return best
end

-- The step as two lines: what to run ("+10 or higher x1") and what it gives ("Dungeons, slot 2,
-- rises to 272 item level").
function GreatVault.NextStepText(step)
    local what = string.format(L["%s x%d"], step.what, step.need)
    local category = step.slot.category or GreatVault.CategoryName(step.slot.type)
    if step.itemLevel then
        return what, string.format(L["%s, slot %d, rises to %d item level"], category, step.slot.index, step.itemLevel)
    end
    return what, string.format(L["%s, slot %d, unlocks"], category, step.slot.index)
end

function GreatVault.ProgressText(slot)
    return string.format("%d / %d %s", slot.progress, slot.threshold, slot.unit)
end

function GreatVault.DetailText(slot)
    local lines = {}
    if type(slot.killSummary) == "string" and slot.killSummary ~= "" then
        lines[#lines + 1] = string.format(L["Kills: %s"], slot.killSummary)
    end
    local reward = GreatVault.RewardText(slot)
    if type(reward) == "string" and reward ~= "" then
        lines[#lines + 1] = reward
    end
    if #lines == 0 then
        return nil
    end
    return table.concat(lines, "\n")
end

function GreatVault.RewardText(slot)
    if type(slot.upgradeTrack) == "string"
        and Utils.IsUsableNumber(slot.upgradeLevel)
        and Utils.IsUsableNumber(slot.upgradeMax)
        and Utils.IsUsableNumber(slot.itemLevel) then
        return string.format(
            L["Reward: %s %d/%d (%d ilvl)"],
            slot.upgradeTrack,
            slot.upgradeLevel,
            slot.upgradeMax,
            slot.itemLevel
        )
    end
    if Utils.IsUsableNumber(slot.itemLevel) then
        return string.format(L["%d ilvl"], slot.itemLevel)
    end
end
