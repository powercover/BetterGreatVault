local _, BGV = ...

-- Midnight Season 2 delve, prey, and world-boss gear.
-- The reel keeps the pieces the current spec can equip.

-- The season these lists are for (C_MythicPlus.GetCurrentSeason): in another, the addon lists no
-- world loot rather than last season's.
BGV.WorldLootSeason = 18
local DELVES = {
    272227, -- Galerider's Veil
    272226, -- Miststalker's Shroud
    272230, -- Pledgebearer's Pall
    272225, -- Pyrewalker's Mantle
    272247, -- Galerider's Byrnie
    272239, -- Miststalker's Brigandine
    272255, -- Pledgebearer's Cuirass
    272231, -- Pyrewalker's Doublet
    272248, -- Galerider's Chausses
    272240, -- Miststalker's Striders
    272256, -- Pledgebearer's Sabatons
    272232, -- Pyrewalker's Buskins
    272249, -- Galerider's Chain Clasps
    272241, -- Miststalker's Grips
    272257, -- Pledgebearer's Gauntlets
    272233, -- Pyrewalker's Gloves
    272250, -- Galerider's Gaze
    272242, -- Miststalker's Cowl
    272258, -- Pledgebearer's Mask
    272234, -- Pyrewalker's Miter
    272251, -- Galerider's Chausses
    272243, -- Miststalker's Cuisses
    272259, -- Pledgebearer's Poleyns
    272235, -- Pyrewalker's Treads
    272229, -- Serpentine Talisman
    272228, -- Whispering Periapt
    272148, -- Anguine Gyre
    272147, -- Colubrine Band
    272149, -- Hex Loop
    272150, -- Ouroboric Signet
    272252, -- Galerider's Mantle
    272244, -- Miststalker's Spaulders
    272260, -- Pledgebearer's Pauldrons
    272236, -- Pyrewalker's Mantlet
    274494, -- Chiral Marrowgrafter
    251789, -- Consecrated Chalice
    264701, -- Cosmic Bell
    251790, -- Desecrated Chalice
    248583, -- Drum of Renewed Bonds
    274493, -- Effigy of Ula'tek's Faithful
    251786, -- Ever-Collapsing Void Fissure
    265657, -- Fiber of Living Agony
    251788, -- Gift of Light
    251792, -- Glorious Crusader's Keepsake
    251791, -- Holy Retributor's Order
    251783, -- Lost Idol of the Hash'ey
    274496, -- Ophidian Bone Whistle
    274495, -- Pulse Seeker's Oculus
    251787, -- Sealed Chaos Urn
    274498, -- Spirit Ward
    274497, -- Spirit-Rending Poison
    251784, -- Sylvan Wakrapuku
    274499, -- Toxiferous Transfusion
    264694, -- Ultradon Cuirass
    251785, -- Void-Reaper's Libram
    251782, -- Withered Saptor's Paw
    272253, -- Galerider's Mail Skirt
    272245, -- Miststalker's Cinch
    272261, -- Pledgebearer's Girdle
    272237, -- Pyrewalker's Obi
    251884, -- Abyss Sabre
    272270, -- Bonedust Pestle
    272273, -- Enshrined Ceremonial Scepter
    272280, -- Exhumed Soul-Cleaver
    272266, -- Forgotten Eidolon's Dagger
    272272, -- Harrowed Partisan
    251935, -- Lightgrasp Worldroot
    272268, -- Mask-Etcher
    251885, -- Radiant Foil
    272274, -- Realm Splitter
    272278, -- Recurve Wisp-Shooter
    272269, -- Soulsealer's Headstone
    272275, -- Soulsinger's Horn
    272271, -- Spiritbound Focus
    272277, -- Spirit-Reaver
    272283, -- Swordsman's Emanation
    272267, -- Unconfined Labrys
    272276, -- Wailing Bulwark
    272254, -- Galerider's Mesh Wraps
    272246, -- Miststalker's Wristbands
    272262, -- Pledgebearer's Splints
    272238, -- Pyrewalker's Wraps
}

local PREY = {
    275525, -- Preyhunter's Polished Cloak
    275522, -- Preyhunter's Refined Shawl
    275524, -- Preyhunter's Rugged Stole
    275523, -- Preyhunter's Sleek Capelet
    275488, -- Preyhunter's Polished Brigandine
    275503, -- Preyhunter's Refined Vestments
    275507, -- Preyhunter's Rugged Haubergeon
    275516, -- Preyhunter's Sleek Jerkin
    275490, -- Preyhunter's Polished Greatboots
    275501, -- Preyhunter's Refined Slippers
    275510, -- Preyhunter's Rugged Sabatons
    275514, -- Preyhunter's Sleek Boots
    275491, -- Preyhunter's Polished Handguards
    275500, -- Preyhunter's Refined Gloves
    275506, -- Preyhunter's Rugged Grips
    275515, -- Preyhunter's Sleek Gauntlets
    275492, -- Preyhunter's Polished Helmet
    275497, -- Preyhunter's Refined Crown
    275509, -- Preyhunter's Rugged Plume
    275517, -- Preyhunter's Sleek Mask
    275494, -- Preyhunter's Polished Tassets
    275502, -- Preyhunter's Refined Tights
    275508, -- Preyhunter's Rugged Legguards
    275519, -- Preyhunter's Sleek Trousers
    275531, -- Preyhunter's Choker
    275530, -- Preyhunter's Clasp
    275526, -- Preyhunter's Band
    275529, -- Preyhunter's Circle
    275528, -- Preyhunter's Ring
    275527, -- Preyhunter's Signet
    275493, -- Preyhunter's Polished Pauldrons
    275499, -- Preyhunter's Refined Epaulet
    275511, -- Preyhunter's Rugged Shoulderguards
    275518, -- Preyhunter's Sleek Shoulderpads
    275489, -- Preyhunter's Polished Greatbelt
    275496, -- Preyhunter's Refined Cord
    275505, -- Preyhunter's Rugged Clasp
    275513, -- Preyhunter's Sleek Belt
    275535, -- Preyhunter's Cudgel
    275546, -- Preyhunter's Falchion
    275537, -- Preyhunter's Hammer
    275532, -- Preyhunter's Hatchet
    275533, -- Preyhunter's Kukri
    275547, -- Preyhunter's Lantern
    275542, -- Preyhunter's Longbow
    275540, -- Preyhunter's Longsword
    275539, -- Preyhunter's Ritual Blade
    275536, -- Preyhunter's Scepter
    275538, -- Preyhunter's Scimitar
    275534, -- Preyhunter's Shiv
    275543, -- Preyhunter's Spear
    275545, -- Preyhunter's Spire
    275544, -- Preyhunter's Staff
    275548, -- Preyhunter's Tower Shield
    275541, -- Preyhunter's Warglaive
    275495, -- Preyhunter's Polished Vambraces
    275498, -- Preyhunter's Refined Cuffs
    275504, -- Preyhunter's Rugged Bindings
    275512, -- Preyhunter's Sleek Armlets
}

local WORLD_BOSSES = {
    250456, -- Wretched Scholar's Gilded Robe
    250459, -- Bramblestalker's Feathered Cowl
    250458, -- Host Commander's Casque
    250457, -- Devouring Outrider's Chausses
    250461, -- Chain of the Ancient Watcher
    250460, -- Encroaching Shadow Signet
    250462, -- Forgotten Farstrider's Insignia
    250455, -- Beastly Blossombarb
    250452, -- Blooming Thornblade
    250446, -- Cragtender Bulwark
    250451, -- Dawncrazed Beast Cleaver
    250454, -- Devouring Vanguard's Soulcleaver
    250450, -- Forest Sentinel's Savage Longbow
    250447, -- Radiant Eversong Scepter
    250453, -- Scepter of the Unbound Light
    250449, -- Skulking Nettledirk
    250448, -- Voidbender's Spire
}

-- Flat list plus where each piece comes from, so the loot table can group by source.
BGV.WorldLoot = {}
BGV.WorldLootSource = {}

local function Add(list, label)
    for _, itemID in ipairs(list) do
        BGV.WorldLoot[#BGV.WorldLoot + 1] = itemID
        BGV.WorldLootSource[itemID] = label
    end
end

Add(DELVES, "Delves")
Add(PREY, "Prey")
Add(WORLD_BOSSES, "World Boss")
