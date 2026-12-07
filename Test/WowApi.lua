_G.getfenv = function() return _G end
_G.random = math.random
-- need to set random seed and invoke once to avoid non-random behavior
math.randomseed(os.time())
math.random()
-- useful links for WOW API Stuff
--  https://wowpedia.fandom.com/wiki/Lua_functions
--  https://wowpedia.fandom.com/wiki/FrameXML_functions

-- utility function for "dumping" a number of arguments (return a string representation of them)
function dump(...)
    local t = {}
    for i=1,select("#", ...) do
        local v = select(i, ...)
        if type(v)=="string" then
            tinsert(t, string.format("%q", v))
        elseif type(v)=="table" then
            tinsert(t, tostring(v).." #"..#v)
        else
            tinsert(t, tostring(v))
        end
    end
    return "<"..table.concat(t, "> <")..">"
end

require('bit')
_G.bit = bit
_G.tInvert = function(tbl)
    local inverted = {};
    for k, v in pairs(tbl) do
        inverted[v] = k;
    end
    return inverted;
end
_G.getfenv = function() return _G end
-- define required function pointers in global space which won't be available in testing
_G.format = string.format
-- https://wowwiki.fandom.com/wiki/API_debugstack
-- debugstack([thread, ][start[, count1[, count2]]]])
-- ignoring count2 currently (lines at end)
_G.debugstack = function (start, count1, count2)
    -- UGH => https://lua-l.lua.narkive.com/ebUKEGpe/confused-by-lua-reference-manual-5-3-and-debug-traceback
    -- If message is present but is neither a string nor nil, this function returns message without further processing.
    -- Otherwise, it returns a string with a traceback of the call stack. An optional message string is appended at the
    -- beginning of the traceback. An optional level number tells at which level to start the traceback
    -- (default is 1, the function calling traceback).
    local stack = debug.traceback()
    local chunks = {}
    for chunk in stack:gmatch("([^\n]*)\n?") do
        -- remove leading and trailing spaces
        local stripped = string.gsub(chunk, '^%s*(.-)%s*$', '%1')
        table.insert(chunks, stripped)
    end

    -- skip first line that looks like 'stack traceback:'
    local start_idx = math.min(start + 2, #chunks)
    -- where to stop, it's the start index + count1 - 1 (to account for counting line where we start)
    local end_idx = math.min(start_idx + count1 - 1, #chunks)
    return table.concat(chunks, '\n', start_idx, end_idx)
end
_G.strmatch = string.match
_G.strjoin = function(delimiter, ...)
    return table.concat({...}, delimiter)
end
_G.string.trim = function(s)
    -- from PiL2 20.4
    return s:gsub("^%s*(.-)%s*$", "%1")
end

_G.randomHexBytes = function(count)
    local bytes = {}
    for i = 1, count do
        bytes[i] = string.format("%02X", math.random(0, 255))
    end

    return strjoin('', unpack(bytes))
end

_G.strtrim = _G.string.trim
_G.strfind = string.find
_G.gsub = string.gsub
_G.date = os.date
_G.time = os.time
_G.difftime = os.difftime
_G.tinsert = table.insert
_G.tremove = table.remove
_G.floor = math.floor
_G.strlower = string.lower
_G.strupper = string.upper
_G.mod = function(a,b) return a - math.floor(a/b) * b end
_G.max = math.max
_G.min = math.min
_G.ceil = math.ceil
_G.frexp = math.frexp
_G.ldexp = math.ldexp

-- https://wowwiki.fandom.com/wiki/API_strsplit
-- A list of strings. Not a table. If the delimiter is not found in the string, the whole subject string will be returned.
_G.strsplit = function(delimiter, str, max)
    local record = {}
    if string.len(str) > 0 then
        max = max or -1

        local field, start = 1, 1
        local first, last = string.find(str, delimiter, start, true)
        while first and max ~= 0 do
            record[field] = string.sub(str, start, first -1)
            field = field +1
            start = last +1
            first, last = string.find(str, delimiter, start, true)
            max = max -1
        end
        record[field] = string.sub(str, start)
    end

    return unpack(record)
end
string.split = _G.strsplit
_G.strsub = string.sub
_G.strbyte = string.byte
_G.strchar = string.char
_G.pack = table.pack
_G.unpack = table.unpack
_G.sort = table.sort

-- https://www.townlong-yak.com/framexml/latest/Blizzard_SharedXMLBase/TableUtil.lua#60
_G.tDeleteItem = function(tbl, item)
    local size = #tbl;
    local index = size;
    while index > 0 do
        if item == tbl[index] then
            tremove(tbl, index);
        end
        index = index - 1;
    end
    return size - #tbl;
end

--[[ Test code for debugprofilestop

		local clock = os.clock
		function sleep(n)  -- seconds
			local t0 = clock()
			while clock() - t0 <= n do end
		end

        t = debugprofilestop()
        sleep(2)
        print(format("%.2f", debugprofilestop() - t))
--]]
function sleep(n)  -- seconds
    local t = os.clock()
    while os.clock() - t <= n do end
end


-- this mostly works
_G.debugprofilestop = function() return os.clock() * 1000 end


function getglobal(k)
    return _G[k]
end

function setglobal(k, v)
    _G[k] = v
end


_G.securecallfunction = function(func, ...)  func(...) end

local wow_api_locale = 'enUS'
function GetLocale()
    return wow_api_locale
end

function SetLocale(locale)
    wow_api_locale = locale
end


local function GetDateTime()
    return date("%m/%d/%y %H:%M:%S", time())
end


C_Timer = {}
local timer = require("copas.timer")
local timerCount = 1
function C_Timer.After(duration, callback)
    local ref = timerCount
    timerCount = timerCount + 1

    print(format('%s C_Timer.After[START](%d, %d, %d) Async(%s)', GetDateTime(), ref, duration, os.time(), tostring(_G.IsAsync())))
    if _G.IsAsync() then
        return timer.new({
             delay = duration,
             recurring = false,
             callback = function()
                 print(format('%s C_Timer.After[END](%d, %d, %d)  Async(%s)', GetDateTime(), ref, duration, os.time(), tostring(_G.IsAsync())))
                 SetTime()
                 callback()
             end
         })
    else
        print(format('%s C_Timer.After[END](%d, %d, %d)  Async(%s)', GetDateTime(), ref, duration, os.time(), tostring(_G.IsAsync())))
        --SetTime()
        callback()
        return nil
    end
end

function C_Timer.NewTimer(duration, callback)  print('NewTimer') end
function C_Timer.NewTicker(duration, callback, iterations)  print('NewTicker') end
function C_Timer.Cancel(t)
    print(format('C_Timer.Cancel[EVAL]()'))
    if t and t.cancel then
        print(format('C_Timer.Cancel[EXEC]()'))
        t:cancel()
    end
end

function C_Timer.IsMock()
    return true
end

if not wipe then
    function wipe(tbl)
        for k in pairs(tbl) do
            tbl[k]=nil
        end
        return tbl
    end

    if not table.wipe then
        table.wipe = wipe
    end
end

function hooksecurefunc(target, method, postHook)
    if type(target) == "string" then
        target, method, postHook = _G, target, method
    end

    local original = target[method]
    local function RunPostHook(args, ...)
        postHook(unpack(args, 1, args.count))
        return ...
    end
    target[method] = function(...)
        return RunPostHook({count = select("#", ...), ...}, original(...))
    end
end

_time = 0
function GetTime()
    return _time
end

function SetTime(time)
    if not time then time = GetServerTime() end
    _time = time
end

function GetFramerate()
    return 60
end

function GetServerTime()
    return os.time()
end

function GetCurrentRegion()
    return 1 -- "US"
end

function GetCurrentRegionName()
    return "US"
end

C_GuildInfo = {}

function C_GuildInfo.GetInfoText()
    return "This is my guild info"
end

function C_GuildInfo.GuildRoster()
    -- dubious to work around issues with library using this function
    -- being called before addon is loaded
    if C_AddOns.IsAddOnLoaded('Cleo') then
        GuildRosterUpdate()
    end
end

C_RestrictedActions = {}

function C_RestrictedActions.GetAddOnRestrictionState(restrictionType)
    return Enum.AddOnRestrictionState.Inactive
end

-- https://warcraft.wiki.gg/wiki/API_GetBuildInfo
-- version, build, date, tocversion, localizedVersion, buildType = GetBuildInfo()
--[[
version : string - Current patch version
build : string - Build number
date : string - Build date
tocversion : number - Interface (.toc) version number
localizedVersion : string - Localized translation for the string "Version"
buildType : string - Localized build type and machine architecture
--]]

function GetBuildInfo()
    return "1.60.1", "71139", "Nov 24 2026", 16001, "", " "
end

function IsInGuild() return 1 end

function IsInRaid() return _G.IsInRaidVal end

function UnitInRaid() return _G.IsInRaidVal end

function IsInGroup() return _G.IsInGroupVal end

function UnitInParty() return _G.IsInGroupVal end

-- https://wow.gamepedia.com/API_UnitIsUnit
function UnitIsUnit(a, b)
    -- extremely rudimentary, doesnt' handle things like resolving targettarget, player, etc
    --print('UnitIsUnit -> ' .. tostring(a) .. '/' .. tostring(b))
    if a == b then return 1 else return nil end
end

function InCombatLockdown() return false end

function strlenutf8(value)
    local _, length = value:gsub("[^\128-\191]", "")
    return length
end

function GetLootThreshold() return 2 end

function GetNumLootItems() return 3 end

function LootSlotHasItem(slot) return (slot % 2 ~= 0)  end

-- https://raw.githubusercontent.com/Gethe/wow-ui-source/forever/Interface/AddOns/Blizzard_UIPanels_Game/Mainline/LootFrame.lua
function GetLootSlotInfo(slot)
    return 1000 + slot, "Item" .. slot, 1, nil, 4, false, false, nil, false, false
end

-- https://wowpedia.fandom.com/wiki/API_GetDifficultyInfo
-- name, groupType, isHeroic, isChallengeMode, displayHeroic, displayMythic, toggleDifficultyID = GetDifficultyInfo(id)
function GetDifficultyInfo(id)
    id = tonumber(id)
    if id == 1 then
        return "Normal", "party", false
    elseif id == 2 then
        return "Heroic", "party", true
    elseif id == 3 then
        return "10 Player", "raid", false
    elseif id == 4 then
        return "25 Player", "raid", false
    elseif id == 5 then
        return "10 Player (Heroic)", "raid", true
    elseif id == 6 then
        return "25 Player (Heroic)", "raid", true
    else
        error(string.format("%d not supported", id))
    end
end

local Creatures = {
    {44600, "Halfus Wyrmbreaker"},
    {43324, "Cho\'gall"},
    {41570, "Magmaw"},
    {41378, "Maloriak"},
    {46753, "Al\'Akir"},
}

-- https://wowpedia.fandom.com/wiki/GUID#Creature
-- [unitType]-0-[serverID]-[instanceID]-[zoneUID]-[ID]-[spawnUID]
local CreatureGuidTemplate = 'Creature-0-970-0-11-%d-000136DF91'

-- https://wowpedia.fandom.com/wiki/API_GetLootSourceInfo
-- Returns information about the source of the objects in a loot slot.
--  guid, quantity, ... = GetLootSourceInfo(lootSlot)
function GetLootSourceInfo(slot)
    return format(CreatureGuidTemplate, Creatures[math.random(#Creatures)][1]), 1
end

-- https://github.com/ATTWoWAddon/AllTheThings/issues/2630
-- Existing tests can keep their single-name players while exercising the rest of the harness.
local unitNames, unitGuids = {}, {}

function WoWAPI_SetUnitName(unit, firstName, surname, guid)
    unitNames[unit] = firstName and {firstName, surname} or nil
    unitGuids[unit] = guid
end

function RegionalUniqueNamesEnabled()
    return unitNames.player ~= nil
end

C_GameRules = {
    -- The default fixture and its characters use the PvE ruleset.
    IsGameRuleActive = function() return false end,
}

function GetUnitName(unit)
    local name = unitNames[unit]
    if name then
        return table.concat(name, " ")
    end
    if unit == "target" then
        return Creatures[math.random(#Creatures)][2]
    end

    return "Unknown"
end

function GetLootSlotLink(slot)
    return GetInventoryItemLink(nil, slot)
end

function LootSlot(slot)
    -- todo : fire event
end

function CloseLoot() end

local function IsEquippableItem(item)
    return true
end

function IsInInstance()
    local type = "none"
    if _G.IsInGroupVal then
        type = "party"
    elseif _G.IsInRaidVal then
        type = "raid"
    end
    return (IsInGroup() or IsInRaid()), type
end

-- https://warcraft.wiki.gg/wiki/API_CheckInteractDistance
function CheckInteractDistance(...)
    return 1
end

local PlayerToGuid = {
    ['Annasthétic'] = {
        guid = 'Player-4372-011C6125',
        name = 'Annasthétic-Atiesh',
        realm = 'Atiesh',
        class = 'PRIEST',
    },
    Eliovak = {
        guid = 'Player-4372-00706FE5',
        name = 'Eliovak-Atiesh',
        realm = 'Atiesh',
        class = 'ROGUE',
    },
    Folsom = {
        guid = 'Player-4372-007073FE',
        name = 'Folsom-Atiesh',
        realm = 'Atiesh',
        class = 'WARRIOR',
    },
    ['Gnomechómsky'] = {
        guid = 'Player-4372-00C1D806',
        name = 'Gnomechómsky-Atiesh',
        realm = 'Atiesh',
        class = 'WARLOCK',
    },
    Player1 = {
        guid = "Player-1-00000001",
        name = "Player1-Realm1",
        realm = "Realm1",
        class = "WARRIOR"
    },
    Player2 = {
        guid = "Player-1-00000002",
        name = "Player2-Realm1",
        realm = "Realm1",
        class = "WARRIOR"
    },
    Player3 = {
        guid = "Player-1122-00000003",
        name = "Player3-Realm2",
        realm = "Realm2",
        class = "WARRIOR"
    },
    Bud = {
        guid = "Player-1111-00000001",
        name = "Bud-Realm2",
        realm = "Realm2",
        class = "PRIEST"
    },
    Dee = {
        guid = "Player-2222-00000002",
        name = "Dee-Realm2",
        realm = "Realm2",
        class = "ROGUE"
    },
    Guy = {
        guid = "Player-3333-00000003",
        name = "Guy-Realm2",
        realm = "Realm2",
        class = "WARLOCK"
    },
}

local PlayerGuidInfo = {}
for _, info in pairs(PlayerToGuid) do
    PlayerGuidInfo[info.guid] = info
end

function AddPlayerGuid(name, guid, realm, class)
    if not PlayerToGuid[name] then
        local info = {
            guid = guid,
            name = name .. '-' .. realm,
            realm = realm,
            class = class
        }
        PlayerToGuid[name] = info
        PlayerGuidInfo[guid] = info
        -- print(format('AddPlayerGuid added %s, %s', name, guid))
    end
end

function GetGuildInfo(unit)
    return "Semi Hard and Casual", "Officer", 1, nil
end

local guildRanks = {"Guild Master", "Officer", "Member"}

function GuildControlGetNumRanks()
    return IsInGuild() and #guildRanks or 0
end

function GuildControlGetRankName(index)
    return guildRanks[index]
end

function GetMaxPlayerLevel() return 60 end

function GetNumGuildMembers() return 10 end

function GetGuildRosterInfo(index)
    local workingIdx = 100 + index
    local name, guid, realm = "Player" .. workingIdx, 'Player-1-' .. string.format("%08d", workingIdx), 'Realm1'
    local classInfo = C_CreatureInfo.GetClassInfo(math.random(1,5))

    AddPlayerGuid(name, guid, realm, classInfo.classFile)

    --  name, rankName, rankIndex, level, classDisplayName, zone, publicNote, officerNote, isOnline, status, class, achievementPoints, achievementRank, isMobile, canSoR, repStanding, GUID
    return
        name .. '-' .. realm, 'Member', 2, 60, classInfo.className, 'IronForge', "", "1240,34", true, 0, classInfo.classFile, -1, 64, false, false, 3, guid
end

function GetRealmName()
    return unitNames.player and "" or "Realm 1"
end
function GetNormalizedRealmName() return gsub(GetRealmName(), " ", "")  end
-- https://wowpedia.fandom.com/wiki/API_GetTradePlayerItemLink
-- Returns the item link for an item in the trade window. chatItemLink = GetTradePlayerItemLink(ID);
-- Arguments
--  ID (numeric) - index value of the "player's" (your character) trade slots (starts at 1 and proceeds to 6. 7 may be used for the will-not-be-traded-slot.)
-- Returns
--  chatItemLink (string) - a string that can be used to link items in the chat log
--
function GetTradePlayerItemLink(index)
    return ""
end

function UnitName(unit)
    local name = unitNames[unit]
    if name then
        return unpack(name)
    end
    if RegionalUniqueNamesEnabled() then return nil end
    if unit == "player" then
        return "Player1"
    elseif unit == "raid1" then
        return "Player1"
    else
        return unit --, "Realm1"
    end
end

UnitNameUnmodified = UnitName

function UnitFullName(unit)
    if unitNames[unit] then
        return UnitName(unit)
    end
    return UnitName(unit), GetNormalizedRealmName()
end

function UnitClass(unit)
    if unit == "player" then
        return "Warlock", "WARLOCK"
    else
        return "Warrior", "WARRIOR"
    end
end

function UnitRace(unit)
    if unit == "player" then
        return "Gnome", "Gnome"
    else
        return "Human", "Human"
    end
end

function UnitPosition(unit)
    return 0, 0, 0, 531
end

function Ambiguate(name, context)
    if context == "short" then
        name = gsub(name, "%-.+", "")
    end

    return name
end

function GetRaidRosterInfo(i)
    local workingIdx = 500 + i
    local name, guid, realm = "Player" .. workingIdx, 'Player-1-' .. string.format("%08d", workingIdx), 'Realm1'
    local classInfo = C_CreatureInfo.GetClassInfo(math.random(1,5))
    AddPlayerGuid(name, guid, realm, classInfo.classFile)

    -- https://wow.gamepedia.com/API_GetRaidRosterInfo
    -- name, rank, subgroup, level, class, fileName, zone, online
    -- return name, nil, nil, nil, nil, nil, classInfo.classFile, 1
    return name, nil, nil, nil, nil, classInfo.classFile, 'ZONE', 1
end

-- https://wowpedia.fandom.com/wiki/API_GetInstanceInfo
-- name, instanceType, difficultyID, difficultyName, maxPlayers, dynamicDifficulty, isDynamic, instanceID, instanceGroupSize, LfgDungeonID = GetInstanceInfo()
local InstanceInfo = {
    {"The Bastion of Twilight", "raid", 4, "25 Player", 25, 0, true, 671, 25, nil},
    {"Blackwing Descent", "raid", 6, "25 Player (Heroic)", 25, 0, true, 669, 25, nil},
    {"Throne of the Four Winds", "raid", 4, "25 Player", 25, 0, true, 754, 25, nil},
}

function GetInstanceInfo()

    if _G.TempInstanceInfo then
        return unpack(_G.TempInstanceInfo)
    end

    return unpack(InstanceInfo[math.random(#InstanceInfo)])
end

function IsLoggedIn() return false end

function IsMasterLooter()
    local method, partyID, raidID = C_PartyInfo.GetLootMethod()
    return method == Enum.LootMethod.Masterlooter and (partyID == 0 or raidID == 1)
end

function UnitHealthMax() return 100  end

function UnitHealth() return 50 end

_G.MAX_RAID_MEMBERS = 40

function GetNumRaidMembers() return GetNumGroupMembers() end

function GetMasterLootCandidate(slot, index)
    if index >= 1 and index <= GetNumRaidMembers() then
        local unit = "raid" .. index
        local name = unitNames[unit] and GetUnitName(unit) or "Player" .. index
        local className, class = UnitClass(unit)
        return name, class, className
    end
end

function GetNumPartyMembers() return 5 end

function GetNumGroupMembers() return 25 end

function UnitIsDeadOrGhost(name) return false end

function InCinematic() return false end

function UnitIsGroupLeader(name)
    if _G.UnitIsGroupLeaderVal then return true end
    return false
end

function UnitGUID (name)
    if RegionalUniqueNamesEnabled() then
        return unitGuids[name]
    end
    if name == 'player' then name = UnitName(name) end
    if name == 'noguid' then return nil end
    --print(format('UnitGUID(%s)', name))
    return PlayerToGuid[name] and PlayerToGuid[name].guid or "Player-1234-00C1D807"
end

--local playerNumber = 0

function UnitTokenFromGUID(guid)
    for unit, unitGuid in pairs(unitGuids) do
        if unitGuid == guid then return unit end
    end
end

function GetPlayerInfoByGUID (guid)
    if RegionalUniqueNamesEnabled() then
        local unit = UnitTokenFromGUID(guid)
        if unit then
            local className, class = UnitClass(unit)
            return className, class, nil, nil, nil, GetUnitName(unit), "", 60
        end
        return
    end
    local player = PlayerGuidInfo[guid]
    if player then
        return nil,player.class, nil,nil,nil, player.name, player.realm
    else
        --playerNumber = playerNumber + 1
        --return nil, "HUNTER", nil,nil,nil, format("Playername%d", playerNumber), "Realm1"
        return nil, "HUNTER", nil,nil,nil, "Unknown", "Unknown"
    end
end

-- https://warcraft.wiki.gg/wiki/API_GetInventorySlotInfo
-- invSlotId, textureName, checkRelic = GetInventorySlotInfo(invSlotName)
--
-- invSlotName : string - InventorySlotName to query (e.g. "HEADSLOT").
-- invSlotId : number : InventorySlotId - The ID to use to refer to that slot in the other GetInventory functions.
-- textureName : string - The texture to use for the empty slot on the paper doll display.
-- checkRelic : boolean
C_PaperDollInfo = {
    GetInventorySlotInfo = function(slot) end,
}

local function GetItemFamily(item)
    return 0
end

-- https://wowpedia.fandom.com/wiki/API_GetAverageItemLevel
function GetAverageItemLevel()
    local itemLevel, decimal = random(100, 400), random(1, 99)
    itemLevel = itemLevel + (decimal/100)
    return itemLevel, itemLevel, itemLevel
end

_G.BACKPACK_CONTAINER = 0
_G.NUM_BAG_SLOTS = 4

function escapePatternSymbols(value)
    return value
end

_G.FACTION_HORDE = "Horde"
_G.FACTION_ALLIANCE = "Alliance"

function UnitFactionGroup(unit)
    return _G.FACTION_ALLIANCE, _G.FACTION_ALLIANCE
end

-- https://raw.githubusercontent.com/Gethe/wow-ui-source/forever/Interface/AddOns/Blizzard_APIDocumentationGenerated/SpellDocumentation.lua
C_Spell = {}

C_StringUtil = {
    StripHyperlinks = function(text, maintainColor, maintainBrackets, stripNewlines, maintainAtlases, maintainTextures)
        text = text:gsub('|H.-|h(.-)|h', '%1')
        if not maintainColor then text = text:gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', '') end
        if not maintainBrackets then text = text:gsub('[%[%]]', '') end
        if stripNewlines then text = text:gsub('|n', '') end
        if not maintainAtlases then text = text:gsub('|A.-|a', '') end
        if not maintainTextures then text = text:gsub('|T.-|t', '') end
        return text
    end,
}

function C_Spell.GetSpellName(spellIdentifier)
    if spellIdentifier == 7411 or spellIdentifier == "Enchanting" then
        return "Enchanting"
    end
end

C_SkillInfo = {
    GetSkillLineInfoByID = function(id)
        if id == 333 then
            return {skillID = id, name = "Enchanting", rank = 298}
        end
    end,
}

function GetInventoryItemLink(unit, slotId)
    local id = random(50000)
    return "|cffa335ee|Hitem:" .. id .. format(":::::::::::::::::|h[%s]|h|r", "ItemName" .. id)
    -- return "item:" .. random(50000) .. ":::::::::::::::::"
end

function GiveMasterLoot(slot, i)

end

function C_GuildInfo.CanEditOfficerNote() return true end

ChatFrameUtil = {
    AddMessageEventFilter = function() end,
    InsertLink = function() end,
}

function ClearCursor()  end

function ClickTradeButton(...)  end

local function SenderName()
    if unitNames.player then
        return GetUnitName("player")
    end
    local player, realm = UnitFullName("player")
    return player .. "-" .. realm
end

-- https://raw.githubusercontent.com/Gethe/wow-ui-source/forever/Interface/AddOns/Blizzard_APIDocumentationGenerated/ChatInfoDocumentation.lua
C_ChatInfo = {}

function C_ChatInfo.SendChatMessage(text, chatType, languageID, target)
    assert(#text <= 255)
    WoWAPI_FireEvent("CHAT_MSG_" .. strupper(chatType or "SAY"), text, SenderName(), "Common")
end

local registeredPrefixes = {}

function C_ChatInfo.RegisterAddonMessagePrefix(prefix)
    local result = Enum.RegisterAddonMessagePrefixResult
    if #prefix == 0 or #prefix > 16 then
        return result.InvalidPrefix
    end
    if registeredPrefixes[prefix] then
        return result.DuplicatePrefix
    end
    registeredPrefixes[prefix] = true
    return result.Success
end

function C_ChatInfo.IsAddonMessagePrefixRegistered(prefix)
    return registeredPrefixes[prefix] == true
end

function C_ChatInfo.InChatMessagingLockdown()
    return false
end

-- Successful sends loop back locally so tests can exercise addon message delivery.
function C_ChatInfo.SendAddonMessage(prefix, message, chatType, target)
    local result = Enum.SendAddonMessageResult
    if #prefix == 0 or #prefix > 16 then
        return result.InvalidPrefix
    end
    if #message > 255 then
        return result.InvalidMessage
    end
    if C_ChatInfo.InChatMessagingLockdown() then
        return result.AddOnMessageLockdown
    end
    if registeredPrefixes[prefix] then
        WoWAPI_FireEvent("CHAT_MSG_ADDON", prefix, message, chatType or "PARTY", SenderName(),
                        target or "", 0, 0, "", 0)
    end
    return result.Success
end

_G.CANCEL = "Cancel"
_G.YES = "Yes"
_G.NO = "No"

_G.C_FriendList = {}

_G.MAX_CLASSES = 11

_G.C_CreatureInfo = {}
_G.C_CreatureInfo.ClassInfo = {
    [1]  = {
        "Warrior", "WARRIOR"
    },
    [2]  = {
        "Paladin", "PALADIN"
    },
    [3]  = {
        "Hunter", "HUNTER"
    },
    [4]  = {
        "Rogue", "ROGUE"
    },
    [5]  = {
        "Priest", "PRIEST"
    },
    [6]  = {
        "Death Knight", "DEATHKNIGHT"
    },
    [7]  = {
        "Shaman", "SHAMAN"
    },
    [8]  = {
        "Mage", "MAGE"
    },
    [9]  = {
        "Warlock", "WARLOCK"
    },
    [10] = {
        "Monk", "MONK"
    },
    [11] = {
        "Druid", "DRUID"
    },
    [12] = nil,
    [13] = nil,
}

-- className (localized name, e.g. "Warrior"), classFile (non-localized name, e.g. "WARRIOR"), classID
function _G.C_CreatureInfo.GetClassInfo(classID)
    local classInfo = _G.C_CreatureInfo.ClassInfo[classID]
    if classInfo then
        return {
            className = classInfo[1],
            classFile = classInfo[2],
            classID = classID
        }
    end
    return nil
end

local function CreatePlayerLocationMixin()
    return {
        guid = nil,
        SetGUID = function(self, guid)
            self.guid = guid
        end
    }
end

_G.PlayerLocation = {}
function _G.PlayerLocation:CreateFromGUID(guid)
    local playerLocation = CreatePlayerLocationMixin()
    playerLocation:SetGUID(guid)
    return playerLocation
end

_G.C_PlayerInfo = {}
function _G.C_PlayerInfo.IsConnected(playerLocation)
    return true
end

_G.SlashCmdList = {}
_G.hash_SlashCmdList = {}

function __WOW_Input(text)
    local a, b = string.find(text, "^/%w+")
    local arg, text = string.sub(text, a, b), string.sub(text, b + 2)
    for k, handler in pairs(_G.SlashCmdList) do
        local i = 0
        while true do
            i = i + 1
            if not _G["SLASH_" .. k .. i] then
                break
            elseif _G["SLASH_" .. k .. i] == arg then
                handler(text)
                return
            end
        end
    end;
    -- print("No command found:", text)
end

local ChatFrameTemplate = {
    AddMessage = function(self, text)
        print((string.gsub(text, "|c%x%x%x%x%x%x%x%x(.-)|r", "%1")))
    end
}

for i = 1, 7 do
    local f = {}
    for k, v in pairs(ChatFrameTemplate) do
        f[k] = v
    end
    _G["ChatFrame"..i] = f
end

_G.DEFAULT_CHAT_FRAME = _G.ChatFrame1

local Color = {}
function Color:New(r, g, b, a)
    local c = {r=r, g=g, b=b, a=a}
    c['GetRGB'] = function() return c.r, c.g, c.b end
    c['GetRGBA'] = function() return c.r, c.g, c.b, c.a end
    c.hex = string.format("%02X%02X%02X", math.floor(255*c.r), math.floor(255*c.g), math.floor(255*c.b))
    return c
end

_G.CreateColor = function(r, g, b, a)
    return Color:New(r, g, b, a)
end

_G.NORMAL_FONT_COLOR = Color:New(1, 1, 1, 1)

_G.ITEM_QUALITY_COLORS = {
    {color = Color:New(1, 0, 0, 0)},
    {color = Color:New(2, 0, 0, 0)},
    {color = Color:New(3, 0, 0, 0)},
    {color = Color:New(4, 0, 0, 0)},
    {color = Color:New(5, 0, 0, 0)},
    {color = Color:New(6, 0, 0, 0)},
    {color = Color:New(7, 0, 0, 0)},
}
_G.ITEM_QUALITY_COLORS[0] = {color = Color:New(0, 0, 0, 0)}

for _, c in pairs(_G.ITEM_QUALITY_COLORS) do
    c.hex = c.color.hex
end

local function GetItemQualityColor(rarity)
    local color = _G.ITEM_QUALITY_COLORS[rarity].color
    return color.r, color.g, color.b, color.hex
end


_G.CreateFont = function(name)
    local font = {}

    font.GetFont = function(self)
        if self.font then return unpack(self.font) end
    end
    font.SetFont = function(self, path, height, flags)
        self.font = {path, height, flags}
    end
    font.SetShadowColor = function()  end
    font.GetShadowColor = function()  end
    font.SetShadowOffset = function()  end
    font.GetShadowOffset = function()  end
    font.SetTextColor = function()  end

    return font
end
_G.GetFont = _G.CreateFont()
_G.GameFontNormal = _G.CreateFont()
_G.GameFontHighlightSmall = _G.CreateFont()
_G.GameFontHighlightSmallOutline = _G.CreateFont()
_G.GameFontNormalSmall = _G.CreateFont()
_G.PlaySoundFile = function(...)  end

_G.RAID_CLASS_COLORS = {}

-- https://github.com/Gethe/wow-ui-source/tree/classic
_G.INVTYPE_HEAD = "Head"
_G.INVTYPE_NECK = "Neck"
_G.INVTYPE_SHOULDER = "Shoulder"
_G.INVTYPE_CHEST = "Chest"
_G.INVTYPE_WAIST = "Waist"
_G.INVTYPE_LEGS = "Legs"
_G.INVTYPE_FEET = "Feet"
_G.INVTYPE_WRIST = "Wrist"
_G.INVTYPE_HAND = "Hands"
_G.INVTYPE_FINGER = "Finger"
_G.INVTYPE_TRINKET = "Trinket"
_G.INVTYPE_CLOAK = "Back"
_G.SHIELDSLOT = "Shield"
_G.INVTYPE_HOLDABLE = "Held In Off-Hand"
_G.INVTYPE_RANGED = "Ranged"
_G.INVTYPE_RELIC =  "Relic"
_G.INVTYPE_WEAPON = "One-Hand"
_G.INVTYPE_2HWEAPON = "Two-Handed"
_G.INVTYPE_WEAPONMAINHAND = "Main Hand"
_G.INVTYPE_WEAPONOFFHAND = "Off Hand"
_G.WEAPON = "Weapon"
-- not colored
_G.ITEM_QUALITY0_DESC = 'Poor'
_G.ITEM_QUALITY1_DESC = 'Common'
_G.ITEM_QUALITY2_DESC = 'Uncommon'
_G.ITEM_QUALITY3_DESC = 'Rare'
_G.ITEM_QUALITY4_DESC = 'Epic'
_G.ITEM_QUALITY5_DESC = 'Legendary'
_G.ITEM_QUALITY6_DESC = 'Artifact'


_G.INVSLOT_AMMO           = 0
_G.INVSLOT_HEAD           = 1
_G.INVSLOT_NECK           = 2
_G.INVSLOT_SHOULDER       = 3
_G.INVSLOT_BODY           = 4
_G.INVSLOT_CHEST          = 5
_G.INVSLOT_WAIST          = 6
_G.INVSLOT_LEGS           = 7
_G.INVSLOT_FEET           = 8
_G.INVSLOT_WRIST          = 9
_G.INVSLOT_HAND           = 10
_G.INVSLOT_FINGER1        = 11
_G.INVSLOT_FINGER2        = 12
_G.INVSLOT_TRINKET1       = 13
_G.INVSLOT_TRINKET2       = 14
_G.INVSLOT_BACK           = 15
_G.INVSLOT_MAINHAND       = 16
_G.INVSLOT_OFFHAND        = 17
_G.INVSLOT_RANGED         = 18
_G.INVSLOT_TABARD         = 19
_G.INVSLOT_FIRST_EQUIPPED = _G.INVSLOT_HEAD
_G.INVSLOT_LAST_EQUIPPED  = _G.INVSLOT_TABARD

_G.RANDOM_ROLL_RESULT = "%s rolls %d (%d-%d)"
_G.BIND_TRADE_TIME_REMAINING = "You may trade this item with players that were also eligible to loot this item for the next %s."
_G.ITEM_SOULBOUND = "Soulbound"
_G.ITEM_ACCOUNTBOUND = "Account Bound"
_G.ITEM_BNETACCOUNTBOUND = "Blizzard Account Bound"
_G.INT_SPELL_DURATION_HOURS = "%d |4hour:hrs;"
_G.INT_SPELL_DURATION_MIN = "%d min"
_G.INT_SPELL_DURATION_SEC = "%d sec"
_G.LOOT_ITEM_MULTIPLE = "%s receives loot: %sx%d."
_G.LOOT_ITEM= "%s receives loot: %s."
_G.LOOT_ITEM_SELF_MULTIPLE= "You receive loot: %sx%d."
_G.LOOT_ITEM_SELF = "You receive loot: %s."

_G.RandomRoll = function(low, high)
    local result = random(low, high)
    WoWAPI_FireEvent("CHAT_MSG_SYSTEM", format(_G.RANDOM_ROLL_RESULT, UnitName('player'), result, low, high))
end

_G.RETRIEVING_ITEM_INFO = "Retrieving item information"
_G.ERR_CHAT_PLAYER_NOT_FOUND_S = "No player named '%s' is currently playing."
_G.TOOLTIP_DEFAULT_BACKGROUND_COLOR = {
    r = 0,
    g = 0,
    b = 0,
}
_G.TOOLTIP_DEFAULT_COLOR = {
    r = 0,
    g = 0,
    b = 0,
}


_G.AUTO_LOOT_DEFAULT_TEXT = "Auto Loot"
_G.ITEM_LEVEL_ABBR = "Item Level"

_G.ROLL = "Roll"
_G.GENERAL = "General"
_G.FILTER = "Filter"
_G.UNKNOWNOBJECT = "Unknown"
_G.StaticPopup_DisplayedFrames = {}

_G.SOUNDKIT = {
    IG_MAINMENU_OPEN = 850,
    IG_MAINMENU_CLOSE = 851,
}
_G.PlaySound = function(...) end

_G.STATICPOPUP_NUMDIALOGS = 4
_G.FauxScrollFrame_Update = function() end
_G.FauxScrollFrame_GetOffset = function() return 0 end
_G.CLASS_ICON_TCOORDS = {}
_G.ENABLE = "Enable"
_G.CLOSES_IN = "Time remaining"
_G.FRIENDS_FRIENDS_CHOICE_EVERYONE = "Everyone"
_G.PLAYER_DIFFICULTY2 = "Heroic"
_G.MAX_TRADE_ITEMS = 7
_G.LE_GAME_ERR_TRADE_COMPLETE = 235
_G.ITEM_HEROIC = "Heroic"
_G.THUNDER_FORGED = "Thunderforged"
_G.ITEM_THUNDERFORGED = "Thunderforged"
_G.ITEM_WARFORGED = "Warforged"

-- https://wow.gamepedia.com/API_GetItemSubClassInfo
local function GetItemSubClassInfo(classId, subClassId)
    if classId == Enum.ItemClass.Weapon then
        if subClassId == Enum.ItemWeaponSubclass.Bows then
            return "Bows"
        elseif subClassId == Enum.ItemWeaponSubclass.Crossbow then
            return "Crossbows"
        elseif subClassId == Enum.ItemWeaponSubclass.Guns then
            return "Guns"
        elseif subClassId == Enum.ItemWeaponSubclass.Wand then
            return "Wands"
        elseif subClassId == Enum.ItemWeaponSubclass.Thrown then
            return "Thrown"
        end
    elseif classId == Enum.ItemClass.Armor then
        if subClassId == Enum.ItemArmorSubclass.Libram then
            return "Libram"
        elseif subClassId == Enum.ItemArmorSubclass.Idol then
            return "Idol"
        elseif subClassId == Enum.ItemArmorSubclass.Totem then
            return "Totem"
        end
    end
    return ""
end

function Mixin(object, ...)
    for i = 1, select("#", ...) do
        local mixin = select(i, ...)
        for k, v in pairs(mixin) do
            object[k] = v
        end
    end

    return object
end

function CreateFromMixins(...)
    return Mixin({}, ...)
end

function CreateAndInitFromMixin(mixin, ...)
    local object = CreateFromMixins(mixin)
    object:Init(...)
    return object
end

-- currently, there is a hodgepodge of WOW API implementations spread across various files
-- this is an artifact of how addon has evolved since initial implementation and testing requirements
-- at some point it would be create to consolidate into the API definitions exclusively
loadfile('Test/WowApiUI.lua')()
loadfile('Test/API/loader.lua')()
loadfile('Test/WowItemInfo.lua')()
C_Item.GetItemSubClassInfo = GetItemSubClassInfo
C_Item.GetItemQualityColor = GetItemQualityColor
C_Item.IsEquippableItem = IsEquippableItem
C_Item.GetItemFamily = GetItemFamily


