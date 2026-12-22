local _, BGV = ...

-- What the Great Vault held, kept between sessions.
-- Each character's own saved variables hold its week (`vaultWeek`):
--   ends      when the vault's week ends, in server time
--   season    the season it was seen in
--   waiting   whether rewards were waiting to be chosen
--   slots     this week's slots: { row, index, progress, threshold, level, tier, itemLevel }
--   count     the most slots seen unlocked this week
--   last      the finished week, whose rewards wait: { slots, unsure }
--   before    the finished week's slots while the game may still be answering with them
--   shown     each slot's progress as the vault's window last showed it ("Raid1" = 2; Changes.lua)
--   lit       whether the window has marked all nine slots being unlocked this week (Changes.lua)
-- What the other characters show of it is copied to the account's saved variables
-- (BetterGreatVaultAccountDB.characters), unless the player turned that off for the character.
BGV.Characters = {}

local Characters = BGV.Characters
local Utils = BGV.Utils

local ROWS = { "Raid", "Activities", "World" }
local DAY = 86400
-- The vault's data comes in a little after a login. Nothing is recorded before then, and several updates
-- in a row are recorded once.
local LOGIN_WAIT = 5
local UPDATE_WAIT = 1
-- Up to this long after it, more unlocked slots are data coming in late, not slots unlocking.
local SETTLED = 25
local loginAt

-- The most slots seen unlocked this week, as of this session's last record; nil before its first.
local counted

local function Now()
    local now = type(GetServerTime) == "function" and Utils.Call(GetServerTime) or nil
    return Utils.IsUsableNumber(now) and now or time()
end

-- When this week of the vault ends, to the minute (the game's own countdown is a second off now and
-- then); nil when the game doesn't say.
local function WeekEnds()
    local seconds = C_DateAndTime and Utils.Call(C_DateAndTime.GetSecondsUntilWeeklyReset) or nil
    if Utils.IsUsableNumber(seconds) and seconds > 0 and seconds <= 8 * DAY then
        return math.floor((Now() + seconds) / 60 + 0.5) * 60
    end
end

local function RowOf(slot)
    for _, name in ipairs(ROWS) do
        if Utils.SameType(slot.type, Utils.ThresholdType(name)) then
            return name
        end
    end
end

-- A slot's name in the record of what the window showed: its row and place, "Raid1".
function Characters.SlotKey(slot)
    local row = RowOf(slot)
    return row and row .. tostring(slot.index) or nil
end

local function Unlocked(slot)
    return slot.progress >= slot.threshold
end

local function CountUnlocked(slots)
    local count = 0
    for _, slot in ipairs(slots or {}) do
        count = count + (Unlocked(slot) and 1 or 0)
    end
    return count
end

local function AnyProgress(slots)
    for _, slot in ipairs(slots or {}) do
        if slot.progress > 0 then
            return true
        end
    end
    return false
end

local function SameNumbers(left, right)
    if type(left) ~= "table" or type(right) ~= "table" or #left ~= #right then
        return false
    end
    for index, slot in ipairs(left) do
        local other = right[index]
        if slot.row ~= other.row or slot.index ~= other.index or slot.progress ~= other.progress
            or slot.level ~= other.level then
            return false
        end
    end
    return true
end

-- The vault's slots as they stand, with just what's kept of them; nil while the vault holds rewards to
-- choose instead, or its data isn't in. An item level still loading is recorded once it has.
local function ReadSlots()
    if not Utils.ProgressWeek() then
        return nil
    end
    local slots = {}
    for _, slot in ipairs(BGV.GreatVault.GetSnapshot()) do
        local row = RowOf(slot)
        if row then
            slots[#slots + 1] = {
                row = row,
                index = slot.index,
                progress = slot.progress,
                threshold = slot.threshold,
                level = slot.level,
                tier = slot.activityTierID,
                itemLevel = slot.unlocked and BGV.GreatVault.ItemLevel(slot, Characters.Queue) or nil,
            }
        end
    end
    return #slots > 0 and slots or nil
end

-- As the game closes a session it may already have let go of some of its data. Slots showing less than the
-- record are no news then (nil), and an item level it can't name any more stays the recorded one.
local function LastWord(slots, known)
    local recorded = {}
    for _, slot in ipairs(known or {}) do
        recorded[slot.row .. tostring(slot.index)] = slot
    end
    for _, slot in ipairs(slots or {}) do
        local old = recorded[slot.row .. tostring(slot.index)]
        if old then
            if slot.progress < old.progress then
                return nil
            end
            if not slot.itemLevel and slot.level == old.level and slot.tier == old.tier then
                slot.itemLevel = old.itemLevel
            end
        end
    end
    return slots
end

local function HasRewards()
    return C_WeeklyRewards ~= nil and Utils.Call(C_WeeklyRewards.HasAvailableRewards) == true
end

-- --- this character's week --------------------------------------------------------------------------------

-- The week kept for this character, made on first use; nil before the settings are loaded.
function Characters.Week()
    local saved = BetterGreatVaultDB
    if type(saved) ~= "table" then
        return nil
    end
    if type(saved.vaultWeek) ~= "table" then
        saved.vaultWeek = {}
    end
    return saved.vaultWeek
end

-- The week is over: its slots become the finished week's, and the new one starts from nothing.
local function StartWeek(week)
    if CountUnlocked(week.slots) > 0 then
        -- with an earlier week's rewards still unchosen, the vault may offer either week's
        week.last = { slots = week.slots, unsure = week.waiting == true or nil }
    elseif week.waiting ~= true then
        week.last = nil
    end
    week.before = week.slots
    week.slots, week.count = nil, 0
    -- a new week's slots start from nothing, for the window too
    week.shown, week.lit = {}, nil
    counted = counted and 0
end

local function Tracked()
    return not BetterGreatVaultDB or BetterGreatVaultDB.trackCharacter ~= false
end

local function AccountCharacters()
    if type(BetterGreatVaultAccountDB) ~= "table" then
        BetterGreatVaultAccountDB = {}
    end
    if type(BetterGreatVaultAccountDB.characters) ~= "table" then
        BetterGreatVaultAccountDB.characters = {}
    end
    return BetterGreatVaultAccountDB.characters
end

-- This character's key among them: its GUID, which a new name keeps.
local playerKey

local function PlayerKey()
    if not playerKey then
        local guid = Utils.Call(UnitGUID, "player")
        playerKey = Utils.IsUsableString(guid) and guid or nil
    end
    return playerKey
end

-- Told when what's listed of the characters may have changed (Core).
Characters.OnListChanged = nil

local function ListChanged()
    if Characters.OnListChanged then
        Characters.OnListChanged()
    end
end

-- What the account's other characters may show of this one.
local function Share(week)
    local key = PlayerKey()
    if not key then
        return
    end
    local characters = AccountCharacters()
    if not Tracked() then
        characters[key] = nil
        ListChanged()
        return
    end
    local name = Utils.Call(UnitName, "player")
    local realm = Utils.Call(GetRealmName)
    local _, class = Utils.Call(UnitClass, "player")
    local level = Utils.Call(UnitLevel, "player")
    -- what the game can't say just now is as it was last recorded
    local old = type(characters[key]) == "table" and characters[key] or {}
    if not Utils.IsUsableString(name) or name == UNKNOWNOBJECT then
        name = old.name
    end
    if not name then
        return
    end
    characters[key] = {
        name = name,
        realm = Utils.IsUsableString(realm) and realm or old.realm,
        class = Utils.IsUsableString(class) and class or old.class,
        level = Utils.IsUsableNumber(level) and level > 0 and level or old.level,
        seen = Now(),
        ends = week.ends,
        season = week.season,
        waiting = week.waiting == true or nil,
        slots = week.slots,
        last = week.waiting and week.last or nil,
    }
    ListChanged()
end

-- This character's week as of now, the finished one put away if it has ended; and the vault's slots, once
-- they can be believed. `leaving`: the session is closing (LastWord).
local function Look(leaving)
    local week = Characters.Week()
    if not week then
        return nil
    end
    local ends = not (leaving and week.ends) and WeekEnds() or nil
    if type(week.ends) == "number" then
        local over = Now() >= week.ends
        if ends then
            over = ends - week.ends > DAY
        end
        if over and leaving then
            return week -- the record stays the finished week's, which its end tells; the next login turns it
        end
        if over then
            StartWeek(week)
        end
    end
    week.ends = ends or week.ends
    week.season = BGV.Rewards.CurrentSeason() or week.season

    local slots = ReadSlots()
    if slots and week.before then
        -- just after the week turned, the game can still answer with the finished one
        if AnyProgress(slots) and SameNumbers(slots, week.before) then
            slots = nil
        else
            week.before = nil
        end
    end
    -- progress never goes away within a week: none at all, where there was some, isn't loaded yet
    if slots and not AnyProgress(slots) and AnyProgress(week.slots) then
        slots = nil
    end
    if leaving then
        slots = LastWord(slots, week.slots)
    end
    -- rewards don't go without the slots of the week that follows
    if slots or not leaving then
        week.waiting = HasRewards()
    end
    return week, slots
end

-- Reads the vault into this character's week. Returns whether a slot has unlocked since the last look,
-- this session. `leaving`: at logout.
function Characters.Update(leaving)
    local week, slots = Look(leaving)
    if not week then
        return false
    end
    local unlocked = false
    if slots then
        week.slots = slots
        week.count = math.max(week.count or 0, CountUnlocked(slots))
        unlocked = counted ~= nil and week.count > counted and GetTime() - (loginAt or 0) > SETTLED
        counted = week.count
    end
    Share(week)
    return unlocked
end

-- What the vault's window last showed of this week, by slot (Characters.SlotKey), to be compared and kept
-- up to date by Changes.lua, and the week itself. Nil while the vault's data isn't in. A week this was never
-- kept for (the addon is new here) counts as shown the way it stands.
function Characters.Shown()
    local week, slots = Look()
    if not slots then
        return nil
    end
    if type(week.shown) ~= "table" then
        week.shown = {}
        for _, slot in ipairs(slots) do
            week.shown[slot.row .. tostring(slot.index)] = slot.progress
        end
        week.lit = CountUnlocked(slots) == #slots or nil
    end
    return week.shown, week
end

-- The window forgets what it showed this week, and plays all of it again the next time it opens.
function Characters.ForgetShown()
    local week = Characters.Week()
    if week then
        week.shown, week.lit = {}, nil
    end
end

local queued = false

-- Told after each record made on an update, with whether a slot has just unlocked (Core).
Characters.OnRecorded = nil

-- Records the vault in a moment: several updates in a row are one, and none before a login's data is in.
function Characters.Queue()
    if queued or not (C_Timer and type(C_Timer.After) == "function") then
        return
    end
    queued = true
    local quiet = loginAt and loginAt + LOGIN_WAIT - GetTime() or 0
    C_Timer.After(math.max(UPDATE_WAIT, quiet), Utils.Protect("characters", function()
        queued = false
        local unlocked = Characters.Update()
        if Characters.OnRecorded then
            Characters.OnRecorded(unlocked)
        end
    end))
end

function Characters.OnEnterWorld(login)
    if login then
        loginAt = GetTime()
    end
    Characters.Queue()
end

-- The last word on this session, unless it ended before the vault's data was in.
function Characters.OnLogout()
    if loginAt and GetTime() < loginAt + LOGIN_WAIT then
        return
    end
    Characters.Update(true)
end

-- "Track this character" changed (settings).
function Characters.ApplyTracking()
    local week = Characters.Week()
    if week then
        Share(week)
    end
end

function Characters.SetTracked(on)
    BetterGreatVaultDB.trackCharacter = on and true or false
    Characters.ApplyTracking()
end

-- The finished week's unlocked slots while their rewards wait to be chosen: what the vault will offer.
-- Nil when they aren't known.
function Characters.Earned()
    local week = Characters.Week()
    local last = week and week.waiting and week.last or nil
    local earned = {}
    for _, slot in ipairs(last and last.slots or {}) do
        if Unlocked(slot) then
            earned[#earned + 1] = slot
        end
    end
    return #earned > 0 and earned or nil
end

-- --- all of the account's characters -------------------------------------------------------------------------

local function MaxLevel()
    for _, name in ipairs({ "GetMaxLevelForPlayerExpansion", "GetMaxLevelForLatestExpansion" }) do
        local level = Utils.Call(_G[name])
        if Utils.IsUsableNumber(level) and level > 0 then
            return level
        end
    end
end

local function UnlockedOf(slots)
    local found = {}
    for _, slot in ipairs(slots or {}) do
        if Unlocked(slot) then
            found[#found + 1] = slot
        end
    end
    return found
end

-- A saved character as it stands today. Since it was last seen its week may have ended: what it had
-- unlocked waits in its vault then, and its new week has nothing yet. A new season takes away what
-- wasn't chosen (the game says so itself).
local function Standing(key, saved, now, season)
    local slots = type(saved.slots) == "table" and saved.slots or {}
    local waiting = saved.waiting == true
    local earned = waiting and type(saved.last) == "table" and not saved.last.unsure and UnlockedOf(saved.last.slots) or nil
    if type(saved.ends) == "number" and now >= saved.ends then
        local unlocked = UnlockedOf(slots)
        if #unlocked > 0 then
            earned = not waiting and unlocked or nil
            waiting = true
        end
        local fresh = {}
        for index, slot in ipairs(slots) do
            fresh[index] = { row = slot.row, index = slot.index, progress = 0, threshold = slot.threshold }
        end
        slots = fresh
        if season and saved.season and season ~= saved.season then
            waiting, earned = false, nil
        end
    end
    return {
        key = key,
        name = saved.name,
        realm = saved.realm,
        class = saved.class,
        level = saved.level,
        ago = type(saved.seen) == "number" and math.max(0, now - saved.seen) or nil,
        waiting = waiting,
        earned = earned and #earned > 0 and earned or nil,
        slots = slots,
        unlocked = CountUnlocked(slots),
        mine = key == PlayerKey(),
    }
end

-- The account's characters, those with rewards waiting first, then those with the most unlocked. Only
-- characters at the top level, if the player wants it so (settings). Returns how many that left out too.
function Characters.List()
    local list, left = {}, 0
    local now, season = Now(), BGV.Rewards.CurrentSeason()
    local top = MaxLevel()
    local every = BetterGreatVaultDB ~= nil and BetterGreatVaultDB.onlyMaxLevel == false
    for key, saved in pairs(AccountCharacters()) do
        if type(saved) == "table" and type(saved.name) == "string" then
            local below = top ~= nil and type(saved.level) == "number" and saved.level < top
            if below and not every then
                left = left + 1
            else
                local character = Standing(key, saved, now, season)
                character.belowTop = below
                list[#list + 1] = character
            end
        end
    end
    table.sort(list, function(one, other)
        if one.waiting ~= other.waiting then
            return one.waiting
        end
        if one.unlocked ~= other.unlocked then
            return one.unlocked > other.unlocked
        end
        if one.name ~= other.name then
            return one.name < other.name
        end
        return one.key < other.key
    end)
    return list, left
end

-- How many of the other characters have rewards waiting.
function Characters.OthersWaiting()
    local count = 0
    for _, character in ipairs((Characters.List())) do
        if character.waiting and not character.mine then
            count = count + 1
        end
    end
    return count
end

function Characters.Forget(key)
    AccountCharacters()[key] = nil
    ListChanged()
end
