-- Characters.lua: what each character's vault held, kept between sessions. Logins, the weekly reset (while
-- away and while online), data that comes in late, rewards left unchosen, a new season, and what one
-- character shows of the others.
if not unpack then unpack = table.unpack end
local fails = 0
local function check(ok, message) if not ok then fails = fails + 1; print("CHARACTERS FAIL: " .. message) end end

local DAY, HOUR = 86400, 3600
local T = { None = 0, Activities = 1, RankedPvP = 2, Raid = 3, AlsoReceive = 4, Concession = 5, World = 6 }

-- --- the game ----------------------------------------------------------------------------------------------
local game = { now = 1000000 * 60, clock = 100, reset = nil, season = 18, waiting = false, generated = false, top = 90 }
game.reset = game.now + 3 * DAY
local player = { guid = "Player-1-A", name = "Anna", realm = "Draenor", class = "MAGE", level = 90 }
local activities = {}
local loaded, waitingItems = {}, {}

function GetLocale() return "enUS" end
function GetServerTime() return game.now end
function GetTime() return game.clock end
function GetBuildInfo() return "12.1.7", "1", "x", 120107 end
function UnitGUID() return player.guid end
function UnitName() return player.name end
function UnitClass() return player.class, player.class, 1 end
function UnitLevel() return player.level end
function GetRealmName() return player.realm end
function GetMaxLevelForPlayerExpansion() return game.top end
RAIDS, DUNGEONS, WORLD = "Raids", "Dungeons", "World"
Enum = { WeeklyRewardChestThresholdType = T }
DifficultyUtil = { GetDifficultyName = function(d) return ({ [17] = "Raid Finder", [14] = "Normal", [15] = "Heroic", [16] = "Mythic" })[d] end }
C_DateAndTime = { GetSecondsUntilWeeklyReset = function() return game.reset - game.now end }
C_MythicPlus = { GetCurrentSeason = function() return game.season end, GetRunHistory = function() return {} end, RequestMapInfo = function() end }
C_WeeklyRewards = {
  GetActivities = function() local copy = {} for i, a in ipairs(activities) do copy[i] = {} for k, v in pairs(a) do copy[i][k] = v end end return copy end,
  HasAvailableRewards = function() return game.waiting end,
  HasGeneratedRewards = function() return game.generated end,
  CanClaimRewards = function() return false end,
  GetExampleRewardItemHyperlinks = function(id) return "link:" .. id end,
  GetNumCompletedDungeonRuns = function() return 0, 0, 0 end,
}
-- a reward's item level is 200 + the activity's id, once loaded
C_Item = { GetDetailedItemLevelInfo = function(link) local id = tonumber(link:match("%d+")) if loaded[id] ~= false then return 200 + id end end }
Item = { CreateFromItemLink = function(_, link)
  local id = tonumber(link:match("%d+"))
  return { IsItemDataCached = function() return loaded[id] ~= false end, ContinueOnLoad = function(_, fn) waitingItems[#waitingItems + 1] = { id = id, fn = fn } end }
end }
local timers = {}
C_Timer = { After = function(seconds, fn) timers[#timers + 1] = { at = game.clock + seconds, fn = fn } end }

-- time passes, and the timers due in it run
local function Wait(seconds)
  local till = game.clock + seconds
  while true do
    local first
    for index, timer in ipairs(timers) do
      if timer.at <= till and (not first or timer.at < timers[first].at) then first = index end
    end
    if not first then break end
    local timer = table.remove(timers, first)
    game.now = game.now + (timer.at - game.clock)
    game.clock = timer.at
    timer.fn()
  end
  game.now = game.now + (till - game.clock)
  game.clock = till
end

-- progress for the nine slots: raid bosses, dungeons, world activities, each with its level
local function Progress(raid, raidLevel, dungeons, key, world, tier)
  activities = {}
  local id = 0
  for _, row in ipairs({ { T.Raid, raid, raidLevel, { 2, 4, 6 }, 0 }, { T.Activities, dungeons, key, { 1, 4, 8 }, 256 }, { T.World, world, tier, { 2, 4, 8 }, 249 } }) do
    for index, threshold in ipairs(row[4]) do
      id = id + 1
      local done = row[2] >= threshold
      activities[#activities + 1] = { type = row[1], index = index, threshold = threshold, progress = math.min(row[2], threshold),
        level = done and row[3] or 0, activityTierID = done and row[5] or 0, id = id, rewards = {} }
    end
  end
end

-- a session of a character: its own saved variables, the account's shared ones
local own = {}
local BGV
local function Start()
  BGV = {}
  BetterGreatVaultDB = own[player.guid] or {}
  own[player.guid] = BetterGreatVaultDB
  timers = {}
  for _, f in ipairs({ "Locales/Locales.lua", "Utils.lua", "Rewards.lua", "GreatVault.lua", "Characters.lua" }) do assert(loadfile(f))("BetterGreatVault", BGV) end
end
local function CheckErrors(where)
  for _, e in ipairs(BGV and BGV.errors or {}) do check(false, where .. ": an error was caught: " .. tostring(e.label) .. ": " .. tostring(e.message)) end
end
-- what each record told Core: whether a slot had just unlocked
local heard = {}
local function Heard()
  local list = {}
  for index, unlocked in ipairs(heard) do list[index] = tostring(unlocked) end
  heard = {}
  return table.concat(list, " ")
end
local function Login(who, dataLater)
  player = who
  Start()
  heard = {}
  BGV.Characters.OnRecorded = function(unlocked) heard[#heard + 1] = unlocked end
  if dataLater then Progress(0, 0, 0, 0, 0, 0) end
  BGV.Characters.OnEnterWorld(true)
end
-- the vault's data changed (Core: WEEKLY_REWARDS_UPDATE)
local function Changed()
  BGV.GreatVault.Invalidate()
  BGV.Characters.Queue()
end
local function Logout()
  BGV.Characters.OnLogout()
  CheckErrors(player.name)
  -- the saved files: what's written is a copy
  local function Copy(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for k, v in pairs(value) do copy[k] = Copy(v) end
    return copy
  end
  own[player.guid] = Copy(BetterGreatVaultDB)
  BetterGreatVaultAccountDB = Copy(BetterGreatVaultAccountDB)
end
local function Find(name)
  for index, character in ipairs((BGV.Characters.List())) do
    if character.name == name then return character, index end
  end
end
local function Numbers(slots, field)
  local parts = {}
  for _, slot in ipairs(slots or {}) do parts[#parts + 1] = slot.row:sub(1, 1) .. slot.index .. "=" .. tostring(slot[field or "progress"]) end
  return table.concat(parts, " ")
end

local anna = { guid = "Player-1-A", name = "Anna", realm = "Draenor", class = "MAGE", level = 90 }
local boris = { guid = "Player-1-B", name = "Boris", realm = "Kazzak", class = "PALADIN", level = 90 }
local celia = { guid = "Player-1-C", name = "Celia", realm = "Draenor", class = "ROGUE", level = 81 }

-- --- the first run: a week already begun ----------------------------------------------------------------------
Progress(4, 15, 4, 10, 2, 8)
Login(anna)
check(BetterGreatVaultDB.vaultWeek == nil, "nothing is recorded at the moment of login")
Wait(4)
check(BetterGreatVaultDB.vaultWeek == nil, "nor before the vault's data had time to come in")
Wait(2)
local week = BetterGreatVaultDB.vaultWeek
check(type(week) == "table" and week.count == 5, "five slots unlocked: " .. tostring(week and week.count))
check(week.ends == game.reset, "the week ends at the reset: " .. tostring(week.ends) .. " / " .. game.reset)
check(week.season == 18 and week.waiting == false and week.last == nil, "the season, nothing waiting, no finished week")
check(Numbers(week.slots) == "R1=2 R2=4 R3=4 A1=1 A2=4 A3=4 W1=2 W2=2 W3=2", "the progress: " .. Numbers(week.slots))
check(Numbers(week.slots, "itemLevel") == "R1=201 R2=202 R3=nil A1=204 A2=205 A3=nil W1=207 W2=nil W3=nil", "item levels of the unlocked slots only: " .. Numbers(week.slots, "itemLevel"))
check(week.slots[1].level == 15 and week.slots[4].level == 10 and week.slots[4].tier == 256, "difficulty, key level and tier")
local mine, at = Find("Anna")
check(mine and mine.mine and mine.unlocked == 5 and not mine.waiting and mine.realm == "Draenor" and mine.class == "MAGE", "this character's own row")
check(BGV.Characters.OthersWaiting() == 0, "no others waiting")

-- several updates at once are one, and nothing runs once it's recorded
local updates = 0
local real = BGV.Characters.Update
BGV.Characters.Update = function() updates = updates + 1 return real() end
check(Heard() == "false", "five slots were unlocked before: nothing unlocks at the first record")
Wait(30)
Progress(6, 15, 4, 10, 2, 8)
Changed() Changed() Changed()
Wait(2)
check(updates == 1, "three updates at once are recorded once: " .. updates)
check(week.count == 6 and week.slots[3].itemLevel == 203, "the sixth slot: " .. tostring(week.count))
check(Heard() == "true", "it's told that a slot unlocked, once")
Changed()
Wait(2)
check(Heard() == "false", "not again for the same numbers")
updates = updates - 1
Wait(600)
check(updates == 1 and #timers == 0, "nothing runs in between")

-- an item level that isn't loaded is recorded when it comes
loaded[8] = false
Progress(6, 15, 4, 10, 4, 8)
Changed()
Wait(2)
check(week.count == 7 and week.slots[8].itemLevel == nil, "unlocked, its item still loading: no item level")
loaded[8] = true
check(#waitingItems > 0, "the item is waited for")
for _, item in ipairs(waitingItems) do item.fn() end
waitingItems = {}
Wait(2)
check(week.slots[8].itemLevel == 208, "recorded once the item is in: " .. tostring(week.slots[8].itemLevel))

-- the settings reset keeps the record (Core does it this way), and a logout writes the last word
Progress(6, 15, 8, 10, 4, 8)
BGV.GreatVault.Invalidate()
Logout()
check(own["Player-1-A"].vaultWeek.count == 8, "logging out records what came last")

-- --- the same week, another login: the data comes in late ------------------------------------------------------
Login(anna, true)
Wait(2)
Logout()
check(own["Player-1-A"].vaultWeek.count == 8 and Numbers(own["Player-1-A"].vaultWeek.slots):find("A3=8"), "gone again at once: the record stays")
Login(anna, true)
Wait(8)
week = BetterGreatVaultDB.vaultWeek
check(Numbers(week.slots):find("A3=8", 1, true) and week.count == 8, "a login's empty numbers aren't taken for progress lost")
Progress(6, 15, 8, 10, 5, 8)
Changed()
Wait(2)
check(Numbers(week.slots):find("W3=5", 1, true), "the real ones are: " .. Numbers(week.slots))
Logout()

-- --- another character ------------------------------------------------------------------------------------------
Progress(0, 0, 1, 7, 0, 0)
Login(boris)
Wait(6)
check(#BGV.Characters.List() == 2, "both characters listed")
mine, at = Find("Anna")
check(at == 1 and mine.unlocked == 8 and not mine.mine and not mine.waiting, "Anna first: more unlocked")
check(Numbers(mine.slots, "itemLevel"):find("A3=206", 1, true), "with her item levels")
Logout()

-- a character below the top level: left out, unless wanted
Progress(0, 0, 0, 0, 0, 0)
Login(celia)
Wait(6)
local list, left = BGV.Characters.List()
check(#list == 2 and left == 1 and not Find("Celia"), "only the characters at the top level: " .. #list .. ", " .. tostring(left))
BetterGreatVaultDB.onlyMaxLevel = false
check(#BGV.Characters.List() == 3 and Find("Celia"), "all of them, if wanted")
Logout()

-- --- the weekly reset while they were away ------------------------------------------------------------------------
game.now = game.reset + 5 * HOUR
game.reset = game.reset + 7 * DAY
Progress(0, 0, 0, 0, 0, 0)
game.waiting = true
Login(boris)
mine, at = Find("Anna")
check(at == 1 and mine.waiting and mine.unlocked == 0, "Anna hasn't been back: her rewards wait, her new week is empty")
check(#mine.earned == 8 and Numbers(mine.earned, "itemLevel"):find("R1=201", 1, true) and Numbers(mine.earned, "itemLevel"):find("A3=206", 1, true), "with the item levels she earned: " .. Numbers(mine.earned, "itemLevel"))
check(Numbers(mine.slots) == "R1=0 R2=0 R3=0 A1=0 A2=0 A3=0 W1=0 W2=0 W3=0" and mine.slots[3].threshold == 6, "her new week's slots")
check(BGV.Characters.OthersWaiting() == 1, "one other character has rewards waiting: " .. BGV.Characters.OthersWaiting())
Wait(6)
week = BetterGreatVaultDB.vaultWeek
check(week.waiting and week.last and Numbers(week.last.slots):find("A1=1", 1, true) and week.count == 0, "Boris's own week turned too: last week's slot waits")
check(#BGV.Characters.Earned() == 1 and BGV.Characters.Earned()[1].level == 7, "the raid's level kept for the reveal")
mine = Find("Boris")
check(mine.waiting and #mine.earned == 1 and mine.earned[1].itemLevel == 204, "his own row says so")
-- he takes his reward
game.waiting = false
Changed()
Wait(2)
check(not Find("Boris").waiting and Find("Boris").earned == nil and BGV.Characters.Earned() == nil, "chosen: nothing waits any more")
Logout()

-- Anna is back but doesn't choose; she makes progress, and another week goes by
game.waiting = true
Progress(2, 16, 0, 0, 0, 0)
Login(anna)
Wait(6)
week = BetterGreatVaultDB.vaultWeek
check(week.waiting and #BGV.Characters.Earned() == 8 and week.count == 1, "last week's rewards and this week's progress, side by side")
Logout()
Progress(0, 0, 0, 0, 0, 0)
game.waiting = false
Login(boris)
mine = Find("Anna")
check(mine.waiting and #mine.earned == 8 and mine.unlocked == 1, "both seen from another character")
game.now = game.reset + HOUR
game.reset = game.reset + 7 * DAY
mine = Find("Anna")
check(mine.waiting and mine.earned == nil and mine.unlocked == 0, "two weeks' rewards could wait: no item levels are named")
Wait(6)
Logout()
game.waiting = true
Login(anna)
Wait(6)
check(BetterGreatVaultDB.vaultWeek.last.unsure == true, "on her own record too")
check(Find("Anna").waiting and Find("Anna").earned == nil, "nor on her own row")
Logout()

-- nothing earned that week: the older rewards are still the ones that wait
local before = own["Player-1-A"].vaultWeek.last
game.now = game.reset + HOUR
game.reset = game.reset + 7 * DAY
Login(anna)
Wait(6)
check(BetterGreatVaultDB.vaultWeek.last ~= nil and Numbers(BetterGreatVaultDB.vaultWeek.last.slots) == Numbers(before.slots), "a week without progress leaves them")
game.waiting = false
Changed()
Wait(2)
Logout()

-- --- the week turns while online ------------------------------------------------------------------------------------
Progress(8, 15, 8, 12, 8, 8)
Login(anna)
Wait(6)
week = BetterGreatVaultDB.vaultWeek
check(week.count == 9, "all nine: " .. tostring(week.count))
game.now = game.reset + 1
game.reset = game.reset + 7 * DAY
game.waiting = true
Changed() -- rewards wait, but the slots still answer with the old week
Wait(2)
check(week.count == 0 and week.slots == nil and #BGV.Characters.Earned() == 9, "old numbers aren't taken for the new week's")
check(Find("Anna").unlocked == 0 and #Find("Anna").earned == 9, "nor shown as such")
Progress(0, 0, 0, 0, 0, 0)
Changed()
Wait(2)
check(Numbers(week.slots) == "R1=0 R2=0 R3=0 A1=0 A2=0 A3=0 W1=0 W2=0 W3=0", "the new week's are: " .. Numbers(week.slots))
-- and the same numbers again, honestly earned
Wait(30)
Heard()
Progress(8, 15, 8, 12, 8, 8)
Changed()
Wait(2)
check(week.count == 9 and Numbers(week.slots):find("W3=8", 1, true), "the same progress in the new week counts")
check(Heard() == "true", "and its slots unlock anew")
-- rewards rolled at the vault: its slots hold last week's items, not this week's progress
game.generated = true
Progress(2, 15, 0, 0, 0, 0)
Changed()
Wait(2)
check(Numbers(week.slots):find("W3=8", 1, true), "the rewards to choose from aren't progress")
game.generated = false
Logout()

-- --- a session that closes after the game has let go of its data ----------------------------------------------------
do
  local jana = { guid = "Player-1-J", name = "Jana", realm = "Draenor", class = "MONK", level = 90 }
  Progress(6, 15, 4, 10, 2, 8)
  game.waiting = false
  Login(jana)
  Wait(6)
  local function Saved() return BetterGreatVaultAccountDB.characters["Player-1-J"] end
  local seen = Saved().seen
  -- nothing at all: no slots, no countdown, no name, no level
  local function Bare(change)
    local real = { activities, C_DateAndTime.GetSecondsUntilWeeklyReset, UnitName, UnitLevel, UnitClass, GetRealmName, C_Item.GetDetailedItemLevelInfo, game.waiting }
    change()
    BGV.GreatVault.Invalidate()
    Logout()
    activities, C_DateAndTime.GetSecondsUntilWeeklyReset, UnitName, UnitLevel, UnitClass, GetRealmName, C_Item.GetDetailedItemLevelInfo, game.waiting = unpack(real, 1, 8)
    BGV.GreatVault.Invalidate()
  end
  Wait(60)
  Bare(function()
    activities = {}
    C_DateAndTime.GetSecondsUntilWeeklyReset = function() return 7 * DAY end
    UnitName, UnitLevel = function() return "Unknown" end, function() return 0 end
    UnitClass, GetRealmName = function() end, function() return "" end
    UNKNOWNOBJECT = "Unknown"
  end)
  local saved = Saved()
  check(saved and saved.name == "Jana" and saved.level == 90 and saved.class == "MONK" and saved.realm == "Draenor", "who it is stays")
  check(saved.ends == game.reset and #saved.slots == 9 and Numbers(saved.slots) == "R1=2 R2=4 R3=6 A1=1 A2=4 A3=4 W1=2 W2=2 W3=2", "and its week: " .. Numbers(saved.slots))
  check(saved.seen >= seen + 60, "last seen as it logged out")
  -- part of the progress gone
  Bare(function() Progress(0, 0, 4, 10, 2, 8) end)
  check(Numbers(Saved().slots):find("R3=6", 1, true) and own[jana.guid].vaultWeek.count == 6, "less than before isn't believed: " .. Numbers(Saved().slots))
  -- the items' levels gone, one more slot done: the slot is recorded, the levels stay
  Bare(function()
    Progress(6, 15, 4, 10, 4, 8)
    C_Item.GetDetailedItemLevelInfo = function() end
  end)
  check(Numbers(Saved().slots, "itemLevel") == "R1=201 R2=202 R3=203 A1=204 A2=205 A3=nil W1=207 W2=nil W3=nil", "known item levels stay: " .. Numbers(Saved().slots, "itemLevel"))
  check(Numbers(Saved().slots):find("W2=4", 1, true), "what came last counts")
  -- rewards wait, and the game says none do any more
  game.now = game.reset + HOUR
  game.reset = game.reset + 7 * DAY
  game.waiting = true
  Progress(0, 0, 0, 0, 0, 0)
  Changed()
  Wait(2)
  check(Saved().waiting and #Saved().last.slots == 9, "rewards wait")
  Bare(function() activities, game.waiting = {}, false end)
  check(Saved().waiting and Saved().last ~= nil, "they still do, as far as anyone can tell")
  -- chosen just before logging out: the new week's slots are there to say so
  Bare(function() game.waiting = false end)
  check(not Saved().waiting and Saved().last == nil, "chosen: none wait")
  -- the week turns, and nothing tells the addon before the session closes
  game.waiting = false
  Progress(6, 15, 4, 10, 2, 8)
  Changed()
  Wait(2)
  game.now = game.reset + 60
  game.reset = game.reset + 7 * DAY
  BGV.GreatVault.Invalidate()
  Logout()
  local jana1 = Find("Jana")
  check(jana1.waiting and jana1.earned and #jana1.earned == 6 and jana1.unlocked == 0, "the others see the finished week's rewards waiting: " .. tostring(jana1.earned and #jana1.earned))
  game.waiting = true
  Progress(0, 0, 0, 0, 0, 0)
  Login(jana)
  Wait(6)
  check(BetterGreatVaultDB.vaultWeek.count == 0 and #BGV.Characters.Earned() == 6, "its own next login turns the week")
  game.waiting = false
  Logout()
  BGV.Characters.Forget("Player-1-J")
  UNKNOWNOBJECT = nil
end

-- --- a new season ------------------------------------------------------------------------------------------------------
Login(boris)
Wait(6)
game.now = game.reset + HOUR
game.reset = game.reset + 7 * DAY
game.season = 19
mine = Find("Anna")
check(not mine.waiting and mine.earned == nil, "a new season takes away what wasn't chosen")
game.season = -1
check(BGV.Rewards.CurrentSeason() == 19, "the season last seen, while the game names none")

-- --- the player's choices -------------------------------------------------------------------------------------------------
BetterGreatVaultDB.trackCharacter = false
BGV.Characters.ApplyTracking()
check(not Find("Boris") and BetterGreatVaultAccountDB.characters["Player-1-B"] == nil, "not tracked: gone from the others' view")
Changed()
Wait(2)
check(not Find("Boris") and type(BetterGreatVaultDB.vaultWeek) == "table", "and stays away, its own record kept")
BetterGreatVaultDB.trackCharacter = true
BGV.Characters.ApplyTracking()
check(Find("Boris") ~= nil, "tracked again")
BGV.Characters.Forget("Player-1-A")
check(not Find("Anna"), "forgotten")
Logout()

-- --- odd answers ----------------------------------------------------------------------------------------------------------
-- a character's first login with the addon, the vault's data late: five slots at once aren't an unlock
Progress(4, 15, 4, 10, 2, 8)
game.waiting = false
Login({ guid = "Player-1-H", name = "Hal", realm = "Draenor", class = "MONK", level = 90 }, true)
Wait(6)
Progress(4, 15, 4, 10, 2, 8)
Changed()
Wait(4)
check(BetterGreatVaultDB.vaultWeek.count == 5 and Heard() == "false false", "late data isn't slots unlocking")
Wait(20)
Progress(6, 15, 4, 10, 2, 8)
Changed()
Wait(2)
check(Heard() == "true", "the next one is")
Logout()
BGV.Characters.Forget("Player-1-H")
-- a GUID the game won't tell, no countdown, no vault API, damaged saved variables
local guid, countdown, rewards = UnitGUID, C_DateAndTime, C_WeeklyRewards
game.waiting = false
UnitGUID = function() return nil end
Login({ guid = "Player-1-D", name = "Dan", realm = "Draenor", class = "MONK", level = 90 })
Wait(6)
check(not Find("Dan"), "no GUID: not listed")
CheckErrors("no GUID")
UnitGUID = guid
C_DateAndTime = nil
Login({ guid = "Player-1-E", name = "Eva", realm = "Draenor", class = "MONK", level = 90 })
Wait(6)
check(Find("Eva") and not Find("Eva").waiting, "no countdown: the week as it was seen")
CheckErrors("no countdown")
C_DateAndTime = countdown
C_WeeklyRewards = nil
Login({ guid = "Player-1-F", name = "Finn", realm = "Draenor", class = "MONK", level = 90 })
Wait(6)
BGV.Characters.List()
CheckErrors("no vault")
C_WeeklyRewards = rewards
BetterGreatVaultAccountDB = { characters = { a = 5, b = { name = "Bare" }, c = { name = "Odd", slots = "x", last = 3, waiting = true, ends = "soon" }, d = {} } }
Login({ guid = "Player-1-G", name = "Gus", realm = "Draenor", class = "MONK", level = 90 })
BetterGreatVaultDB.vaultWeek = "damaged"
Wait(6)
list = BGV.Characters.List()
check(#list == 3, "what can be read of damaged records: " .. #list)
CheckErrors("damaged")

print(fails == 0 and "characters checks passed" or (fails .. " failed"))
