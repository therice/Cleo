-- https://raw.githubusercontent.com/Gethe/wow-ui-source/forever/Interface/AddOns/Blizzard_APIDocumentationGenerated/ItemDocumentation.lua
C_Item = {}
-- Item metadata lookups are backed by Test/WowItemInfo.lua.

-- This isn't accurate as to the format of spawnUD, only length and in HEX
-- Item-[serverID]-0-[spawnUID]
function C_Item.GetItemGUID(location)
	return "Item-4372-0-" .. randomHexBytes(8)
end

function C_Item.GetItemID(location)
	return random(50000)
end

function C_Item.GetItemLink(location)
	local id = C_Item.GetItemID(location)
	return "|cffa335ee|Hitem:" .. id .. format(":::::::::::::::::|h[%s]|h|r", "ItemName" .. id)
end

function C_Item.DoesItemExist(itemLocation)
	return true
end

function C_Item.DoesItemExistByID(item)
	return true
end

function C_Item.RequestLoadItemDataByID(item)

end

_G.C_Item = C_Item