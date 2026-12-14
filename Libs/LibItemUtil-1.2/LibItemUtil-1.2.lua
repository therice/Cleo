local MAJOR_VERSION = "LibItemUtil-1.2"
local MINOR_VERSION = 40403

--- @class LibItemUtil
local lib, _ = LibStub:NewLibrary(MAJOR_VERSION, MINOR_VERSION)
if not lib then return end

local AceEvent = LibStub("AceEvent-3.0")
AceEvent:Embed(lib)

-- Inventory types are localized on each client. For this we need LibBabble-Inventory to unlocalize the strings.
-- Establish the lookup table for localized to english words
--local BabbleInv = LibStub("LibBabble-Inventory-3.0"):GetReverseLookupTable()
local Deformat = LibStub("LibDeformat-3.0")
local Logging  = LibStub("LibLogging-1.1")
--- @type LibUtil
local Util  = LibStub("LibUtil-1.2")

-- Use the GameTooltip or create a new one and initialize it
-- Used to extract Class limitations for an item, upgraded ilvl, and binding type.
lib.tooltip = lib.tooltip or CreateFrame("GameTooltip", MAJOR_VERSION .. "_TooltipParse", nil, "GameTooltipTemplate")
local tooltip = lib.tooltip
tooltip:SetOwner(UIParent, "ANCHOR_NONE")
tooltip:UnregisterAllEvents()
tooltip:Hide()

-- mapping of item ids to item names
-- for items which are related to reputation
lib.ReputationItems = {

}

-- mapping of item ids to equipment locations
-- for items which are obained via tokens
lib.TokenEquipmentLocations = {
}

-- mapping of item ids to item ids
-- for items which are obained via tokens
lib.TokenItems = {
}

lib.TierTokens = lib.TierTokens or {}

local ItemClass, ArmorSubclass, WeaponSubclass = Enum.ItemClass, Enum.ItemArmorSubclass, Enum.ItemWeaponSubclass

local DisallowedByClass = {
    DEATHKNIGHT = {
        [ItemClass.Armor]  = {
            [ArmorSubclass.Shield] = true,
            [ArmorSubclass.Idol]   = true,
            [ArmorSubclass.Libram] = true,
            [ArmorSubclass.Totem]  = true,
        },
        [ItemClass.Weapon] = {
            [WeaponSubclass.Bows]     = true,
            [WeaponSubclass.Crossbow] = true,
            [WeaponSubclass.Wand]     = true,
            [WeaponSubclass.Thrown]   = true,
            [WeaponSubclass.Dagger]   = true,
            [WeaponSubclass.Unarmed]  = true,
            [WeaponSubclass.Guns]     = true,
            [WeaponSubclass.Staff]    = true,
        }
    },
    DRUID       = {
        [ItemClass.Armor]  = {
            [ArmorSubclass.Mail]   = true,
            [ArmorSubclass.Plate]  = true,
            [ArmorSubclass.Shield] = true,
            [ArmorSubclass.Libram] = true,
            [ArmorSubclass.Sigil]  = true,
            [ArmorSubclass.Totem]  = true,
        },
        [ItemClass.Weapon] = {
            [WeaponSubclass.Bows]     = true,
            [WeaponSubclass.Crossbow] = true,
            [WeaponSubclass.Guns]     = true,
            [WeaponSubclass.Axe1H]    = true,
            [WeaponSubclass.Sword1H]  = true,
            [WeaponSubclass.Axe2H]    = true,
            [WeaponSubclass.Sword2H]  = true,
            [WeaponSubclass.Wand]     = true,
            [WeaponSubclass.Thrown]   = true,
        },
    },
    HUNTER      = {
        [ItemClass.Armor]  = {
            [ArmorSubclass.Plate]  = true,
            [ArmorSubclass.Shield] = true,
            [ArmorSubclass.Idol]   = true,
            [ArmorSubclass.Libram] = true,
            [ArmorSubclass.Sigil]  = true,
            [ArmorSubclass.Totem]  = true,
        },
        [ItemClass.Weapon] = {
            [WeaponSubclass.Mace1H] = true,
            [WeaponSubclass.Mace2H] = true,
            [WeaponSubclass.Wand]   = true,
        },
    },
    MAGE        = {
        [ItemClass.Armor]  = {
            [ArmorSubclass.Leather] = true,
            [ArmorSubclass.Mail]    = true,
            [ArmorSubclass.Plate]   = true,
            [ArmorSubclass.Shield]  = true,
            [ArmorSubclass.Idol]    = true,
            [ArmorSubclass.Libram]  = true,
            [ArmorSubclass.Sigil]   = true,
            [ArmorSubclass.Totem]   = true,
        },
        [ItemClass.Weapon] = {
            [WeaponSubclass.Bows]     = true,
            [WeaponSubclass.Crossbow] = true,
            [WeaponSubclass.Guns]     = true,
            [WeaponSubclass.Unarmed]  = true,
            [WeaponSubclass.Axe1H]    = true,
            [WeaponSubclass.Mace1H]   = true,
            [WeaponSubclass.Polearm]  = true,
            [WeaponSubclass.Axe2H]    = true,
            [WeaponSubclass.Mace2H]   = true,
            [WeaponSubclass.Sword2H]  = true,
            [WeaponSubclass.Thrown]   = true,
        },
    },
    MONK = {
        [ItemClass.Armor] = {
            [ArmorSubclass.Mail]    = true,
            [ArmorSubclass.Plate]   = true,
            [ArmorSubclass.Shield]  = true,
            [ArmorSubclass.Idol]    = true,
            [ArmorSubclass.Libram]  = true,
            [ArmorSubclass.Sigil]   = true,
            [ArmorSubclass.Totem]   = true,
        },
        [ItemClass.Weapon] = {
            [WeaponSubclass.Bows]       = true,
            [WeaponSubclass.Crossbow]   = true,
            [WeaponSubclass.Guns]       = true,
            [WeaponSubclass.Dagger]     = true,
            [WeaponSubclass.Axe2H]      = true,
            [WeaponSubclass.Mace2H]     = true,
            [WeaponSubclass.Sword2H]    = true,
            [WeaponSubclass.Wand]       = true,
        },
    },
    PALADIN     = {
        [ItemClass.Armor]  = {
            [ArmorSubclass.Idol]  = true,
            [ArmorSubclass.Sigil] = true,
            [ArmorSubclass.Totem] = true,

        },
        [ItemClass.Weapon] = {
            [WeaponSubclass.Bows]     = true,
            [WeaponSubclass.Crossbow] = true,
            [WeaponSubclass.Guns]     = true,
            [WeaponSubclass.Unarmed]  = true,
            [WeaponSubclass.Dagger]   = true,
            [WeaponSubclass.Staff]    = true,
            [WeaponSubclass.Wand]     = true,
            [WeaponSubclass.Thrown]   = true,
        },
    },
    PRIEST      = {
        [ItemClass.Armor]  = {
            [ArmorSubclass.Leather] = true,
            [ArmorSubclass.Mail]    = true,
            [ArmorSubclass.Plate]   = true,
            [ArmorSubclass.Shield]  = true,
            [ArmorSubclass.Idol]    = true,
            [ArmorSubclass.Libram]  = true,
            [ArmorSubclass.Sigil]   = true,
            [ArmorSubclass.Totem]   = true,
        },
        [ItemClass.Weapon] = {
            [WeaponSubclass.Bows]     = true,
            [WeaponSubclass.Crossbow] = true,
            [WeaponSubclass.Guns]     = true,
            [WeaponSubclass.Unarmed]  = true,
            [WeaponSubclass.Axe1H]    = true,
            [WeaponSubclass.Sword1H]  = true,
            [WeaponSubclass.Polearm]  = true,
            [WeaponSubclass.Axe2H]    = true,
            [WeaponSubclass.Mace2H]   = true,
            [WeaponSubclass.Sword2H]  = true,
            [WeaponSubclass.Thrown]   = true,
        },
    },
    ROGUE       = {
        [ItemClass.Armor]  = {
            [ArmorSubclass.Mail]   = true,
            [ArmorSubclass.Plate]  = true,
            [ArmorSubclass.Shield] = true,
            [ArmorSubclass.Idol]   = true,
            [ArmorSubclass.Libram] = true,
            [ArmorSubclass.Sigil]  = true,
            [ArmorSubclass.Totem]  = true,
        },
        [ItemClass.Weapon] = {
            [WeaponSubclass.Polearm] = true,
            [WeaponSubclass.Staff]   = true,
            [WeaponSubclass.Axe2H]   = true,
            [WeaponSubclass.Mace2H]  = true,
            [WeaponSubclass.Sword2H] = true,
            [WeaponSubclass.Wand]    = true,
        },
    },
    SHAMAN      = {
        [ItemClass.Armor]  = {
            [ArmorSubclass.Plate]  = true,
            [ArmorSubclass.Idol]   = true,
            [ArmorSubclass.Libram] = true,
            [ArmorSubclass.Sigil]  = true,
        },
        [ItemClass.Weapon] = {
            [WeaponSubclass.Bows]     = true,
            [WeaponSubclass.Crossbow] = true,
            [WeaponSubclass.Guns]     = true,
            [WeaponSubclass.Sword1H]  = true,
            [WeaponSubclass.Polearm]  = true,
            [WeaponSubclass.Sword2H]  = true,
            [WeaponSubclass.Thrown]   = true,
            [WeaponSubclass.Wand]     = true,
        },
    },
    WARLOCK     = {
        [ItemClass.Armor]  = {
            [ArmorSubclass.Leather] = true,
            [ArmorSubclass.Mail]    = true,
            [ArmorSubclass.Plate]   = true,
            [ArmorSubclass.Shield]  = true,
            [ArmorSubclass.Idol]    = true,
            [ArmorSubclass.Libram]  = true,
            [ArmorSubclass.Sigil]   = true,
            [ArmorSubclass.Totem]   = true,
        },
        [ItemClass.Weapon] = {
            [WeaponSubclass.Bows]     = true,
            [WeaponSubclass.Crossbow] = true,
            [WeaponSubclass.Guns]     = true,
            [WeaponSubclass.Unarmed]  = true,
            [WeaponSubclass.Axe1H]    = true,
            [WeaponSubclass.Mace1H]   = true,
            [WeaponSubclass.Polearm]  = true,
            [WeaponSubclass.Axe2H]    = true,
            [WeaponSubclass.Mace2H]   = true,
            [WeaponSubclass.Sword2H]  = true,
            [WeaponSubclass.Thrown]   = true,

        },
    },
    WARRIOR     = {
        [ItemClass.Armor]  = {
            [ArmorSubclass.Idol]   = true,
            [ArmorSubclass.Libram] = true,
            [ArmorSubclass.Sigil]  = true,
            [ArmorSubclass.Totem]  = true,
        },
        [ItemClass.Weapon] = {
            [WeaponSubclass.Wand] = true,
        },
    },
}

local PreferredArmorTypeByClass = {
    DEATHKNIGHT = Enum.ItemArmorSubclass.Plate,
    DRUID       = Enum.ItemArmorSubclass.Leather,
    HUNTER      = Enum.ItemArmorSubclass.Mail,
    MAGE        = Enum.ItemArmorSubclass.Cloth,
    MONK        = Enum.ItemArmorSubclass.Leather,
    PALADIN     = Enum.ItemArmorSubclass.Plate,
    PRIEST      = Enum.ItemArmorSubclass.Cloth,
    ROGUE       = Enum.ItemArmorSubclass.Leather,
    SHAMAN      = Enum.ItemArmorSubclass.Mail,
    WARLOCK     = Enum.ItemArmorSubclass.Cloth,
    WARRIOR     = Enum.ItemArmorSubclass.Plate,
}

local PreferredArmorSubTypes = {
    [ArmorSubclass.Cloth]   = true,
    [ArmorSubclass.Leather] = true,
    [ArmorSubclass.Mail]    = true,
    [ArmorSubclass.Plate]   = true,
}

local function GetNumClasses()
    return _G.MAX_CLASSES
end

lib.ClassDisplayNameToId = {}
lib.ClassTagNameToId = {}
lib.ClassIdToDisplayName = {}
lib.ClassIdToFileName = {}

do
    for i=1, GetNumClasses() do
        local info = C_CreatureInfo.GetClassInfo(i)
        -- could be nil
        if info then
            lib.ClassDisplayNameToId[info.className] = i
            lib.ClassTagNameToId[info.classFile] = i
        end
    end

    local druid = C_CreatureInfo.GetClassInfo(11)
    lib.ClassDisplayNameToId[druid.className] = 11
    lib.ClassTagNameToId[druid.classFile] = 11
end

lib.ClassIdToDisplayName = tInvert(lib.ClassDisplayNameToId)
lib.ClassIdToFileName = tInvert(lib.ClassTagNameToId)

function lib:ClassTransitiveMapping(class)
    if lib.ClassTagNameToId[class] ~= nil then
        return lib.ClassIdToDisplayName[lib.ClassTagNameToId[class]]
    elseif lib.ClassDisplayNameToId[class] ~= nil then
        return lib.ClassIdToFileName[lib.ClassDisplayNameToId[class]]
    else
       error("Could not find transitive mapping for " .. class)
    end
end

-- https://wowwiki-archive.fandom.com/wiki/ItemEquipLoc
-- https://wowwiki-archive.fandom.com/wiki/InventorySlotName
local EquipLocationToGearSlots = {
    INVTYPE_HEAD            = {"HeadSlot"},
    INVTYPE_NECK            = {"NeckSlot"},
    INVTYPE_SHOULDER        = {"ShoulderSlot"},
    INVTYPE_CLOAK           = {"BackSlot"},
    INVTYPE_CHEST           = {"ChestSlot"},
    INVTYPE_ROBE            = {"ChestSlot"},
    INVTYPE_WRIST           = {"WristSlot"},
    INVTYPE_HAND            = {"HandsSlot"},
    INVTYPE_WAIST           = {"WaistSlot"},
    INVTYPE_LEGS            = {"LegsSlot"},
    INVTYPE_FEET            = {"FeetSlot"},
    INVTYPE_SHIELD          = {"SecondaryHandSlot"},
    INVTYPE_ROBE            = {"ChestSlot"},
    INVTYPE_2HWEAPON        = {"MainHandSlot", "SecondaryHandSlot"},
    INVTYPE_WEAPONMAINHAND  = {"MainHandSlot"},
    INVTYPE_WEAPONOFFHAND   = {"SecondaryHandSlot", ["or"] = "MainHandSlot"},
    INVTYPE_WEAPON          = {"MainHandSlot", "SecondaryHandSlot"},
    INVTYPE_THROWN          = {"MainHandSlot", ["or"] = "SecondaryHandSlot"},
    INVTYPE_RANGED          = {"MainHandSlot", ["or"] = "SecondaryHandSlot"},
    INVTYPE_RANGEDRIGHT     = {"MainHandSlot", ["or"] = "SecondaryHandSlot"},
    INVTYPE_FINGER          = {"Finger0Slot", "Finger1Slot"},
    INVTYPE_HOLDABLE        = {"SecondaryHandSlot", ["or"] = "MainHandSlot"},
    INVTYPE_TRINKET         = {"Trinket0Slot", "Trinket1Slot"},
    -- https://wowpedia.fandom.com/wiki/Relic
    -- Includes, Idols, Librams, Totems, and Sigils
    INVTYPE_RELIC           = {"SecondaryHandSlot"},
}

-- @return a table containing corresponding gear slots (or nil if not found)
function lib:GetGearSlots(equipLoc)
    if not equipLoc then return nil end
    return EquipLocationToGearSlots[equipLoc]
end

-- Support for custom item definitions
--
-- keys are item ids and values are tuple where index is
--  1. rarity, int, 4 = epic
--  2. ilvl, int
--  3. inventory slot, string (supports special keywords such as CUSTOM_SCALE and CUSTOM_GP)
--  4. faction (Horde/Alliance), string
--[[
For example:

{
    -- Classic P2
    [18422] = { 4, 74, "INVTYPE_NECK", "Horde" },       -- Head of Onyxia
    [18423] = { 4, 74, "INVTYPE_NECK", "Alliance" },    -- Head of Onyxia
    -- Classic P5
    [20928] = { 4, 78, "INVTYPE_SHOULDER" },    -- T2.5 shoulder, feet (Qiraji Bindings of Command)
    [20932] = { 4, 78, "INVTYPE_SHOULDER" },    -- T2.5 shoulder, feet (Qiraji Bindings of Dominance)
}
--]]
local CustomItems = {}
-- for any custom items which may not have an inventory type or should be treated as the item itself
lib.CustomItemInvTypeSelf = "INVTYPE_SELF"

function lib:GetCustomItems()
    return CustomItems
end

function lib:SetCustomItems(data)
    CustomItems = {}
    for id, item in pairs(data) do
        local itemId = tonumber(id)
        if itemId and itemId > 0 and itemId % 1 == 0 and C_Item.DoesItemExistByID(itemId) then
            CustomItems[itemId] = item
            self.QueryItem(itemId, function() end)
        end
    end
end

function lib:ResetCustomItems()
    lib:SetCustomItems({})
end

function lib:AddCustomItem(itemId, rarity, ilvl, slot, faction)
    CustomItems[itemId] = { rarity, ilvl, slot, faction}
end

function lib:RemoveCustomItem(itemId)
    CustomItems[itemId] = nil
end

function lib:GetCustomItem(itemId)
    return CustomItems[itemId]
end

--- filters custom items to any where the inventory type is 'self', meaning item itself is used
--- @return table<number> list of item ids which reference 'self' instead of item slot
function lib:GetCustomItemsSlotIsSelf()
    local selfRef = {}

    for item, itemData in pairs(CustomItems) do
        if itemData["equip_location"] == self.CustomItemInvTypeSelf then
            tinsert(selfRef, item)
        end
    end

    return selfRef
end

--- Convert an itemlink to itemID
--  @param itemlink of which you want the itemID from
--  @returns number or nil
function lib:ItemLinkToId(link)
    return tonumber(strmatch(link or "", "item:(%d+):?"))
end

-- returns the 'itemString' from an item link
-- https://wowwiki.fandom.com/wiki/ItemString
-- e.g. 'item:22356:0:0:0:0:0:0:0:60'
-- item:6098::::::::2 OR item:6098:0:0:0:0:0:0:0:2
-- 9 indexes in classic wow
function lib:ItemLinkToItemString(link)
    return strmatch(strmatch(link or "", "item:[%d:-]+") or "", "(item:.-):*$")
end

-- returns an item name from the item link
-- e.g. '|cff9d9d9d|Hitem:22356:0:0:0:0:0:0::|h[Desecrated Waistguard]|h|r' -> 'Desecrated Waistguard'
function lib:ItemLinkToItemName(link)
    return strmatch(link or "", "%[(.+)%]")
end

-- returns the hex color code from an item link
-- e.g. '|cff9d9d9d|Hitem:22356:0:0:0:0:0:0::|h[Desecrated Waistguard]|h|r' -> '|cff9d9d9d'
function lib:ItemLinkToColor(link)
    return strmatch(link or "", "(|c[A-Za-z0-9]*)|")
end

--- @param item string
--- @return boolean indicating if passed string contains an item string
function lib:ContainsItemString(item)
    -- nil or not a string -> false
    if not item or type(item) ~= 'string' then return false end
    ---- empty string -> false
    if item:trim() == "" then return false end

    return strmatch(item, "item[%-?%d:]+") and true or false
end

function lib:ItemLinkToPrintable(link)
    return gsub(link or "", "\124", "\124\124")
end

-- https://wowpedia.fandom.com/wiki/ItemLink
--  E.G. When run by character of level 2, as of Wow Version 4.4.0 (Cataclysm) there are 18 indices
--
--  /run local _, l = C_Item.GetItemInfo(63536); print(l:gsub('\124','\124\124')) => |cffa335ee|Hitem:63536::::::::2:::::::::|h[Blade of the Witching Hour]|h|r
--
-- itemId (1), enchantId (2), gemId1 (3), gemId2 (4), gemId3(5), gemId4(6), suffixId(7), uniqueId(8), linkLevel(9), specializationID(10), modifiersMask(11),  itemContext(12), numModifiers(13), ...
-- neutralization removes uniqueId, linkLevel, specializationID, modifiersMask, and numModifiers
-- the remainder (up to index 13) are unchanged
local NEUTRALIZE_ITEM_PATTERN = "item:(%d*):(%d*):(%d*):(%d*):(%d*):(%d*):(%d*):%d*:%d*:%d*:%d*:(%d*):%d*"
local NEUTRALIZE_ITEM_REPLACEMENT = "item:%1:%2:%3:%4:%5:%6:%7::::%8:"

-- 'item:22356:0:0:0:0:0:0:0:60' -> 'item:22356:0:0:0:0:0:0::'
-- input can be an item link or item string, in each case the item string is neutralized
function lib:NeutralizeItem(item)
    return item:gsub(NEUTRALIZE_ITEM_PATTERN, NEUTRALIZE_ITEM_REPLACEMENT)
end

local TooltipFrameNameFormat = tooltip:GetName().."TextLeft%d"
local HEROIC = strtrim(_G.ITEM_HEROIC)
-- Not translated, will break if not an english client
-- Cannot figure out the global string which corresponds to it or not yet introduced
local THUNDER_FORGED = strtrim(_G.ITEM_THUNDERFORGED or "Thunderforged")
local WAR_FORGED = strtrim(_G.ITEM_WARFORGED or "Warforged")

lib.HEROIC = HEROIC
lib.THUNDER_FORGED = THUNDER_FORGED
lib.WAR_FORGED = WAR_FORGED

local function StripColor(text)
    text = string.gsub(text or "", "|c%x%x%x%x%x%x%x%x", "" )
    -- Apparently stuff like this exists "|cFF 0FF 0Heroic|r"
    text = string.gsub(text or "", "|c%x%x%s?%x%x%x%s?%x?", "" )
    text = string.gsub(text, "|c%x%x %x%x%x%x%x", "" )
    text = string.gsub(text, "|r", "" )
    return text
end

local HeroicVariety = {
	None          = 0,
	Normal        = 1,
	Thunderforged = 2,
	Warforged     = 3,
}

lib.IsItemHeroic = Util.Memoize.Memoize(
    function(itemLink)
        if type(itemLink) == "string" and itemLink:trim() == "" then
            return false
        end

        tooltip:SetOwner(UIParent, "ANCHOR_NONE")
        tooltip:SetHyperlink(itemLink)

        Logging:Trace("IsItemHeroic(%s) : NumLines=%s", itemLink, tooltip:NumLines())

        for i = 1, math.min(tooltip:NumLines(), 3) or 0 do
            local line = _G[TooltipFrameNameFormat:format(i)]
            if line and line.GetText then
                local text = strtrim(line:GetText() or "")
                Logging:Trace("IsItemHeroic(%s) : Text=%s, Stripped=%s, Checking=%s", itemLink, gsub(text, "\124", "\124\124"), StripColor(text), HEROIC)
				-- MoP heroic raid items can be qualified as Thunderforged or Warforged.
				local strippedText = StripColor(text):trim()
	            local isHeroicNormal = (strippedText == HEROIC)
	            local isHeroicTf = Util.Strings.StartsWith(strippedText, HEROIC) and Util.Strings.EndsWith(strippedText, THUNDER_FORGED)
	            local isHeroicWf = Util.Strings.StartsWith(strippedText, HEROIC) and Util.Strings.EndsWith(strippedText, WAR_FORGED)

	            if isHeroicNormal or isHeroicTf or isHeroicWf then
                    Logging:Trace("IsItemHeroic(%s) : IsHeroic=true", itemLink)
                    tooltip:Hide()
                    if isHeroicNormal then
                        return true, HeroicVariety.Normal
                    elseif isHeroicTf then
                        return true, HeroicVariety.Thunderforged
                    else
                        return true, HeroicVariety.Warforged
                    end
                end
            end
        end

        Logging:Trace("IsItemHeroic(%s) : IsHeroic=false", itemLink)
        tooltip:Hide()
        return false, HeroicVariety.None
    end
)

lib.DisambiguateIfHeroicItem = Util.Memoize.Memoize(
    function(item)
	    local itemName = item:GetItemName()
	    local itemLink = item:GetItemLink()
	    local isHeroic, variety = lib.IsItemHeroic(itemLink)

	    if not isHeroic then
		    return itemName
	    end

	    -- Heroic
	    if variety == HeroicVariety.Normal then
		    return string.format("%s (%s)", itemName, lib.HEROIC)
		-- Heroic Thunderforged
	    elseif variety == HeroicVariety.Thunderforged then
		    return string.format("%s (%s %s)", itemName, lib.HEROIC, lib.THUNDER_FORGED)
		-- Heroic Warforged
	    else
		    return string.format("%s (%s %s)", itemName, lib.HEROIC, lib.WAR_FORGED)
	    end
    end
)

-- @return The bitwise flag indicates the classes allowed for the item, as specified on the tooltip by "Classes: xxx"
-- If the tooltip does not specify "Classes: xxx" or if the item is not cached, return 0xffffffff
-- This function only checks the tooltip and does not consider if the item is equipable by the class.
-- Item must have been cached to get the correct result.
--
-- If the number at binary bit i is 1 (bit 1 is the lowest bit), then the item works for the class with ID i.
-- 0b100,000,000,010 indicates the item works for Paladin(classID 2) and DemonHunter(class ID 12)
function lib:GetItemClassesAllowedFlag(itemLink)
    if type(itemLink) == "string" and itemLink:trim() == "" then return 0 end
    local token = self.TierTokens[self:ItemLinkToId(itemLink)]
    if token then return token.classes end
    tooltip:SetOwner(UIParent, "ANCHOR_NONE")
    tooltip:SetHyperlink(itemLink)

    Logging:Trace("GetItemClassesAllowedFlag(%s) : NumLines=%s", itemLink, tooltip:NumLines())

    local delimiter = ", "
    for i = 1, tooltip:NumLines() or 0 do
        local line = _G[TooltipFrameNameFormat:format(i)]
        if line and line.GetText then
            local text = line:GetText() or ""
            Logging:Trace("GetItemClassesAllowedFlag(%s) : Text=%s", itemLink, text)
            local classesText = Deformat(text, ITEM_CLASSES_ALLOWED)
            Logging:Trace("GetItemClassesAllowedFlag(%s) : classesText=%s", itemLink, classesText or 'nil')
            if classesText then
                tooltip:Hide()
                if LIST_DELIMITER and LIST_DELIMITER ~= "" and classesText:find(LIST_DELIMITER:gsub("%%s","")) then
                    delimiter = LIST_DELIMITER:gsub("%%s","")
                elseif PLAYER_LIST_DELIMITER and PLAYER_LIST_DELIMITER ~= "" and classesText:find(PLAYER_LIST_DELIMITER) then
                    delimiter = PLAYER_LIST_DELIMITER
                end

                local result = 0
                for className in string.gmatch(classesText..delimiter, "(.-)"..delimiter) do
                    local classId = self.ClassDisplayNameToId[className]
                    if classId then
                        Logging:Trace("GetItemClassesAllowedFlag(%s) : ClassName=%s ClassId=%s", itemLink, className, classId)
                        result = result + bit.lshift(1, classId -1)
                    else
                        Logging:Warn("Error while getting classes flag of %s  Class %s does not exist", itemLink, className)
                    end
                end

                Logging:Trace("GetItemClassesAllowedFlag(%s) : Result=%s", itemLink, result)
                return result
            end
        end
    end

    tooltip:Hide()
    return 0xffffffff -- The item works for all classes
end

--[[
ClassCanUse(PRIEST) : Classes=4294967295 EquipLoc=INVTYPE_SHOULDER, TypeId=4 (Enum.ItemClass.Armor), SubTypeId=4 (Enum.ItemArmorSubclass.Cloth)
-- TypeId will be number representation of the type, e.g. 4 for Enum.ItemClass.Armor
-- SubTypeId will be the number representation of the sub-type, e.g. 1 for Enum.ItemArmorSubclass.Cloth
--]]
function lib:ClassCanUse(class, classesFlag, equipLoc, typeId, subTypeId, checkIfPreferred)
    -- default to not checking preferred unless specified
    checkIfPreferred = checkIfPreferred or false

    Logging:Trace("ClassCanUse(%s) : Classes=%s EquipLoc=%s, TypeId=%s, SubTypeId=%s, CheckIfPreferred=%s",
            class, classesFlag, tostring(equipLoc), tostring(typeId), tostring(subTypeId), tostring(checkIfPreferred))

    local classId = self.ClassTagNameToId[class]
    --Logging:Trace("ClassCanUse(%s) : ClassId=%s", class, classId)
    -- if the classes flag, parsed from tooltip, doesn't contain the class id then it cannot be used
    if bit.band(classesFlag, bit.lshift(1, classId-1)) == 0 then
        return false
    end

    local classCanUse = true
    -- skip check for cloak, rings, trinkets, and necks
    if not Util.Objects.In(equipLoc, "INVTYPE_CLOAK", "INVTYPE_FINGER", "INVTYPE_TRINKET", "INVTYPE_NECK") then
        if DisallowedByClass[class] and DisallowedByClass[class][typeId] then
            local canUse = DisallowedByClass[class][typeId][subTypeId]
            -- it's inverted, as boolean simply a placeholder to signify it isn't permitted
            -- presence and true means cannot use
            if canUse then
                classCanUse = false
            end
        end

        -- it's usable wearable armor, check if preferred type if specified
        if classCanUse and checkIfPreferred and typeId == Enum.ItemClass.Armor and PreferredArmorSubTypes[subTypeId] then
            classCanUse = PreferredArmorTypeByClass[class] == subTypeId
        end
    end

    --Logging:Trace("ClassCanUse() : result=%s", tostring(classCanUse))
    return classCanUse
end

function lib:IsTokenBasedItem(itemId)
    return lib.TokenEquipmentLocations[itemId] and true or false
end

function lib:GetTokenBasedItemLocations(itemId)
    return lib.TokenEquipmentLocations[itemId]
end

function lib:GetTokenItems(itemId, class)
    local token = self.TierTokens[itemId]
    if class and token then return token.rewardsByClass[class] end
    return self.TokenItems[itemId]
end

function lib:IsReputationItem(itemId)
    return lib.ReputationItems[itemId] and true or false
end
