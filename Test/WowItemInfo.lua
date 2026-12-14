-- https://raw.githubusercontent.com/Gethe/wow-ui-source/forever/Interface/AddOns/Blizzard_APIDocumentationGenerated/ItemDocumentation.lua
-- https://wowwiki.fandom.com/wiki/ItemString
--
-- itemName, itemLink, itemRarity, itemLevel, itemMinLevel, itemType, itemSubType, itemStackCount,
-- itemEquipLoc, itemIcon, itemSellPrice, typeId, subTypeId, bindType, expacID, itemSetID
-- isCraftingReagent, itemDescription
--
-- itemLink - e.g. |cFFFFFFFF|Hitem:12345::::::::::::::::::|h[Item Name]|h|r
-- itemType : Localized name of the item’s class/type.
-- itemSubType : Localized name of the item’s subclass/subtype.
-- itemEquipLoc : Non-localized token identifying the inventory type of the item
--[[
|cffa335ee|Hitem:18832::::::::85:::::::::|h[Brutality Blade]|h|r
|cffa335ee|Hitem:21232::::::::85:::::::::|h[Imperial Qiraji Armaments]|h|r
|cffa335ee|Hitem:18646::::::::85:::::::::|h[The Eye of Divinity]|h|r
|cffa335ee|Hitem:17069::::::::85:::::::::|h[Striker's Mark]|h|r
|cffa335ee|Hitem:22356::::::::85:::::::::|h[Desecrated Waistguard]|h|r
|cffffffff|Hitem:2592::::::::::::::::::|h[Wool Cloth]|h|r
--]]
local Items = {
    [279031] = {
        "Corrupted Helm of the Warden",
        "|cffa335ee|Hitem:279031:::::::::::::::::|h[Corrupted Helm of the Warden]|h|r",
        4, 65, 60, "Miscellaneous", "Junk", 1, "", 0, 0,
        Enum.ItemClass.Miscellaneous, Enum.ItemMiscellaneousSubclass.Junk, Enum.ItemBind.OnAcquire,
    },
    -- https://classic.wowhead.com/item=18832/brutality-blade
    [18832] = {
        'Brutality Blade',
        -- there are attributes in this link which aren't standard/plain, but bonuses (e.g. enchant at 2564)
        '|cffa335ee|Hitem:18832:::::::::::::::::|h[Brutality Blade]|h|r',
        4, --itemQuality
        70, --itemLevel
        60, --itemMinLevel
        "Weapon", --itemType
        'One-Handed Swords', --itemSubType
        1, --itemStackCount
        "INVTYPE_WEAPON", --itemEquipLoc
        135313,--itemTexture
        104089, --sellPrice
        2, --typeId
        7, --subTypeId
        1, --bindType
        3, --expacID (https://wowpedia.fandom.com/wiki/LE_EXPANSION)
        nil, --setID
        false, --isCraftingReagent
        "" --itemDescription
    },
    [21232] = {
        'Imperial Qiraji Armaments',
        '|cffa335ee|Hitem:21232:::::::::::::::::|h[Imperial Qiraji Armaments]|h|r',
    },
    [18646] = {
        'The Eye of Divinity',
        '|cffa335ee|Hitem:18646:::::::::::::::::|h[The Eye of Divinity]|h|r',
    },
    [17069] = {
        'Striker\'s Mark',
        '|cffa335ee|Hitem:17069:::::::::::::::::|h[Striker\'s Mark]|h|r',
    },
    [22356] = {
        'Desecrated Waistguard',
        '|cffa335ee|Hitem:22356:::::::::::::::::|h[Desecrated Waistguard]|h|r',
        nil,
        nil,
        nil,
        nil,
        nil,
        nil,
        nil,
        133828
    }
}

local function ItemId(item)
    if type(item) == 'string' then
        if string.match(item,"^%d+$") then
            item = tonumber(item)
        else
            item = tonumber(strmatch(item or "", ".*item:(%d+):?"))
        end
    end
    return item
end

-- item can be one of following input types
-- 	Numeric ID of the item. e.g. 30234
-- 	Name of an item owned by the player at some point during this play session, e.g. "Nordrassil Wrath-Kilt"
--  A fragment of the itemString for the item, e.g. "item:30234:0:0:0:0:0:0:0" or "item:30234"
--  The full itemLink (e.g. |cff9d9d9d|Hitem:7073::::::::::::::::::|h[Broken Fang]|h|r )
local function ItemInfo(item)
    local id = ItemId(item)
    return id, Items[id] or {}
end

function C_Item.GetItemInfo(item)
    local id, info = ItemInfo(item)
    if not id or id <= 0 then
        return
    end
    if #info > 0 then
        return unpack(info, 1, 18)
    else
        local itemName = "ItemName" .. id
        return itemName, "|cffa335ee|Hitem:" .. id .. format(":::::::::::::::::|h[%s]|h|r", itemName),
                4, 70, 60,  "Weapon", 'One-Handed Swords', 1, "INVTYPE_WEAPON", 0, 0, 2, 7, nil --[[ bindType --]], 3, nil, false, ""
    end
end

-- itemID, itemType, itemSubType, itemEquipLoc, icon, itemClassID, itemSubClassID
-- GetItemInfoInstant(itemID or "itemString" or "itemName" or "itemLink")
-- https://wow.gamepedia.com/API_GetItemInfoInstant
function C_Item.GetItemInfoInstant(item)
    local id, info = ItemInfo(item)
    if id and id > 0 then
        return id,
        info and info[6] or nil,
        info and info[7] or nil,
        info and info[9] or nil,
        info and info[10] or nil,
        info and info[12] or nil,
        info and info[13] or nil
    end
end
