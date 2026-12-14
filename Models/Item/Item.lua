--- @type AddOn
local _, AddOn = ...
--- @type LibUtil
local Util = AddOn:GetLibrary("Util")
--- @type LibLogging
local Logging = AddOn:GetLibrary("Logging")
--- @type LibItemUtil
local ItemUtil = AddOn:GetLibrary("ItemUtil")
--- @type table<number, Models.Item.Item>
local cache = {}
--
-- Item
--
-- This is intended to be a wrapper around item information obtained via native APIs, with additional attributes
-- such as classes which can use
--
--[[
Example Item(s) via GetItemInfo
{
	id = 12757,
	link = [Breastplate of Bloodthirst],
	quality = 4 -- Epic
	ilvl = 62,
	type = Armor,
    equipLoc = INVTYPE_CHEST,
    subType = Leather,
    texture = 132635,
    typeId = 4, -- Enum.ItemClass.Armor
    subTypeId = 2, -- Enum.ItemArmorSubclass.Leather
    bindType=  1 -- 0 - none; 1 - on pickup; 2 - on equip (Enum.ItemBind.OnEquip); 3 - on use; 4 - quest
    classes = 4294967295,
},
{
	id = 14555,
	link = [Alcor's Sunrazor],
	quality = 4
	ilvl = 63,
	type = Weapon,
    equipLoc = INVTYPE_WEAPON,
    subType = Daggers,
    texture = 135344,
    typeId = 2,
    subTypeId = 15,
    bindType = 2,
    classes = 4294967295,
}
--]]
---
--- An Item
---
--- @class Models.Item.Item
local Item = AddOn.Package('Models.Item'):Class('Item')
function Item:initialize(id, link, quality, ilvl, type, equipLoc, subType, texture, typeId, subTypeId, bindType, classes)
	self.id        = id
	self.link      = link
	self.quality   = quality
	self.ilvl      = ilvl
	self.typeId    = typeId
	self.type      = type
	self.equipLoc  = equipLoc
	self.subTypeId = subTypeId
	self.subType   = subType
	self.texture   = texture
	self.bindType  = bindType
	self.classes   = classes
end

-- create an Item via GetItemInfo
-- item can be a number, name, itemString, or itemLink
-- https://wow.gamepedia.com/API_GetItemInfo
local function ItemQuery(item, callback)
	Logging:Debug("ItemQuery(%s)", tostring(item))

	local function Query()
		local name, link, rarity, ilvl, _, type, subType, _, equipLoc, texture, _, typeId, subTypeId, bindType =
			C_Item.GetItemInfo(item)

		if name then
			local id = link and ItemUtil:ItemLinkToId(link)
			-- check to see if a custom item has been setup for the id
			-- which overrides anything provided by API
			local customItem = ItemUtil:GetCustomItem(id) or ItemUtil.TierTokens[id]
			-- Logging:Debug("CustomItem = %s, %s", Util.Objects.ToString(customItem), tostring(not customItem and subType or nil))
			if Util.Objects.IsSet(customItem) then
				rarity = customItem.rarity
				ilvl = customItem.item_level
				equipLoc = customItem.equip_location
				subType = nil
				subTypeId = nil
			end

			Logging:Debug("ItemQuery(%s) : result available", tostring(item))

			return Item:new(
				id,
				link,
				rarity,
				ilvl,
				type,
				equipLoc,
				subType,
				texture,
				typeId,
				subTypeId,
				bindType,
				ItemUtil:GetItemClassesAllowedFlag(link)
			)
		end

		return nil
	end

	local result = Query()
	-- if needed, submit async query now - which will cache item and invoke callback
	if Util.Objects.IsNil(result) and Util.Objects.IsFunction(callback) then
		Logging:Trace("ItemQuery(%s) : NO result available, submitting async query for callback", tostring(item))
		ItemUtil.QueryItem(
			item,
			function(i, _)
				Logging:Trace("ItemQuery[QueryItem](%s) : async query callback", tostring(i))
				local resolved
				Util.Functions.try(
					function()
						resolved = Query()
						cache[item] = resolved
						Logging:Trace("ItemQuery[QueryItem](%s) : entry now cached", tostring(i))
					end
				)
				.catch(function(err) Logging:Error("ItemQuery[QueryItem](%s) : %s", tostring(i), Util.Objects.ToString(err)) end)
				.finally(function() callback(resolved) end)
			end
		)
	end

	return result
end

--- @return boolean
function Item:IsBoe()
	return self.bindType == Enum.ItemBind.OnEquip
end

--- @return boolean
function Item:IsValid()
	return ((self.id and self.id > 0) and Util.Strings.IsSet(self.link))
end

function Item:GetEquipmentLocation()
	--Logging:Debug("GetEquipmentLocation(%s, %d)", tostring(self.equipLoc), tonumber(self.id))

	if Util.Strings.IsSet(self.equipLoc) and not Util.Strings.Equal(self.equipLoc, ItemUtil.CustomItemInvTypeSelf) then
		--Logging:Debug("GetEquipmentLocation(%s) : using normalized equipment location", tostring(self.equipLoc))
		return AddOn.NormalizeEquipmentLocation(self.equipLoc, self.subType)
	else
		local customItem = ItemUtil:GetCustomItem(self.id)
		if customItem then
			local equipLoc = customItem[3]
			if not Util.Strings.StartsWith(equipLoc, "CUSTOM_") and not Util.Strings.Equal(self.equipLoc, ItemUtil.CustomItemInvTypeSelf) then
				--Logging:Debug("GetEquipmentLocation(%s) : using custom equipment location", tostring(self.equipLoc))
				return equipLoc
			end
		end

		-- check for items which should be evaluated as "self" (not mapped to location, but rather use the item for lookup)
		if Util.Strings.Equal(self.equipLoc, ItemUtil.CustomItemInvTypeSelf) then
			--Logging:Debug("GetEquipmentLocation(%s) => %d", tostring(self.equipLoc), tonumber(self.id))
			-- always return a string due to way stored in addon configuration and referenced
			return tostring(self.id)
		end

		-- this uses an item which is a reward from the token for determining equipment location
		-- this works because all rewards for the token are like items (shoulders, chest, etc.)
		if ItemUtil:IsTokenBasedItem(self.id) then
			local items = ItemUtil:GetTokenItems(self.id)
			if items and Util.Tables.Count(items) > 0 then
				--Logging:Debug("GetEquipmentLocation(%s) : using token based equipment location", tostring(self.equipLoc))
				-- they will all have the same equipment location, just grab the 1st one
				local _, _, _, equipLoc = C_Item.GetItemInfoInstant(items[1])
				return equipLoc
			end
		end
	end

	return nil
end

--- @return string
function Item:GetLevelText()
	if not ItemUtil.TierTokens[self.id] and ItemUtil:IsTokenBasedItem(self.id) then
		local items = ItemUtil:GetTokenItems(self.id)
		if items and #items > 0 then
			-- they will all have the same item level, just grab the 1st one
			-- todo : this probably isn't reliably going to be available in time to set text
			local itemId, item = items[1], nil
			ItemUtil.QueryItem(itemId, function(i) item = i end)
			return tostring(item and item:GetCurrentItemLevel() or "")
		end
	end

	return self.ilvl and tostring(self.ilvl) or "?"
end

--- @return string
function Item:GetTypeText()
	local slot = Util.Strings.IsSet(self.equipLoc) and _G[self.equipLoc]
	local subType = Util.Strings.IsSet(self.subType) and self.subType or nil
	if Util.Strings.IsSet(slot) then
		local typeId, subTypeId = self.typeId, self.subTypeId
		if subType and self.equipLoc ~= "INVTYPE_CLOAK" and
			not (typeId == Enum.ItemClass.Miscellaneous and subTypeId == Enum.ItemMiscellaneousSubclass.Junk) and
			not (typeId == Enum.ItemClass.Armor and subTypeId == Enum.ItemArmorSubclass.Generic) and
			not (typeId == Enum.ItemClass.Weapon and subTypeId == Enum.ItemWeaponSubclass.Generic)
		then
			return slot .. ", " .. subType
		end
		return slot
	end

	if ItemUtil:IsTokenBasedItem(self.id) then
		local equipLocs = {}
		for _, equipLoc in pairs(ItemUtil:GetTokenBasedItemLocations(self.id)) do
			local label = _G[Util.Strings.Upper(equipLoc)]
			if Util.Strings.IsSet(label) then
				Util.Tables.Push(equipLocs, label)
			end
		end
		if #equipLocs > 0 then
			return Util.Tables.Concat(Util.Tables.Unique(equipLocs), ",")
		end
	end

	return subType or "?"
end

-- accepts same input types (except itemName) as https://wow.gamepedia.com/API_GetItemInfo
-- itemId : number - Numeric ID of the item. e.g. 30234 for  [Nordrassil Wrath-Kilt]
-- itemName : string - Name of an item owned by the player at some point during this play session, e.g. "Nordrassil Wrath-Kilt".
-- itemString : string - A fragment of the itemString for the item, e.g. "item:30234:0:0:0:0:0:0:0" or "item:30234".
-- itemLink : string - The full itemLink.
--- @return Models.Item.Item can return nil if item information is not available, in that case use the callback
function Item.Get(item, callback)
	-- cannot simply use the itemId as a number, as links could represent stuff
	-- that the base item id wouldn't capture (e.g. sockets eventually)

	-- see if it's a number as first pass
	local itemId = (Util.Objects.IsNumber(item) and item) or (strmatch(item,"^%d+$") and tonumber(item)) or nil
	-- not a number, now check for string permutations
	if not itemId and Util.Objects.IsString(item) and ItemUtil:ContainsItemString(item) then
		itemId = ItemUtil:NeutralizeItem(ItemUtil:ItemLinkToItemString(item))
	end

	-- Logging:Debug('Get(%s) : %s', tostring(item), tostring(itemId))
	if not itemId then
		error(format("item '%s' couldn't be parsed into a cache key", tostring(item)))
	end

	local instance = cache[itemId]
	-- local cached = Util.Objects.IsSet(instance)
	if not instance then
		instance = ItemQuery(itemId, callback)
		if instance then
			cache[itemId] = instance
		end
	end

	return instance
end

function Item.ClearCache(item)
	if Util.Objects.IsNil(item) then
		cache = {}
	else
		local itemId = Util.Objects.IsNumber(item) and item or ItemUtil:ItemLinkToId(item)
		if itemId then
			cache[itemId] = nil
		end
	end
end

---
--- A reference to an item, such that the actual item can be obtained as needed
---
--- @class Models.Item.ItemRef
--- @field public item any the identifier for the item (item strings, item links, and item ids)
local ItemRef = AddOn.Package('Models.Item'):Class('ItemRef')
--- @param item any supports item strings, item links and item ids (not item names)
function ItemRef:initialize(item)
	self.item = item
end

--- @return Models.Item.Item the item represented by the reference
function ItemRef:GetItem(callback)
	return Item.Get(self.item, callback)
end

--- invokes passed function (e.g. a class constructor) with varargs
--- followed by embedding the referenced item's attributes into the
--- value returned by the function
---
--- @param into function function to invoke, which returns an object into which the ref is embedded (attributes coped into)
--- @param ... any arguments to pass to function
--- @return any the return value from function
function ItemRef:Embed(into, ...)
	local item = self:GetItem()
	local embed = into(...)
	for k, v in pairs(item:toTable()) do
		embed[k] = v
	end
	for attr, value in pairs(self:toTable()) do
		if not Util.Objects.In(attr, 'ref') then
			embed[attr] = value
		end
	end
	return embed
end

--- @return Models.Item.ItemRef if passed instance is an ItemRef, returns "as is". if the passed instance is a table and has a
--- 'ref' attribute, it will return a new ItemRef based upon that value. otherwise, returns nil
function ItemRef.Resolve(i)
	if Util.Objects.IsInstanceOf(i, ItemRef) then
		return i
	end

	if Util.Objects.IsTable(i) and i.ref then
		return Util.Strings.StartsWith(i.ref, "item:") and ItemRef(i.ref) or ItemRef.FromTransmit(i.ref)
	end

	return nil
end

--[[
|cff9d9d9d|Hitem:18832:2564:0:0:0:0:0:0:60:0:0:0:0|h[Brutality Blade]|h|r -> item:18832:2564:0:0:0:0:0:::0:0:0:0
|cff9d9d9d|Hitem:18832:2564:0:0:0:0:0:::0:0:0:0|h[Brutality Blade]|h|r -> 18832:2564:0:0:0:0:0:::0:0:0:0

--]]
--- not sure we need the actual link here for transmission, but it could contain
--- "stuff" that will eventually be relevant to presenting items to group members
--- @return string
function ItemRef:ForTransmit()
	Logging:Trace("ForTransmit(%s)", tostring(self.item))
	local transmit
	-- if the reference is a number, try to obtain via an actual item lookup
	if Util.Objects.IsNumber(self.item) or strmatch(self.item or "", "^%d+$") then
		local item = self:GetItem()
		if item and item.link then
			transmit = item.link
		else
			transmit = 'item:' .. self.item
		end
	elseif ItemUtil:ContainsItemString(self.item) then
		transmit = self.item
	else
		error(format("cannot represent ItemRef '%s' for transmission", tostring(self.item)))
	end

	return AddOn.TransmittableItemString(transmit)
end

function ItemRef.FromTransmit(ref)
	return ItemRef(AddOn.DeSanitizeItemString(ref))
end

---
--- An item, which is located in a player's bags
---
--- @class Models.Item.ContainerItem : Models.Item.ItemRef
--- @see Models.Item.ItemRef
--- @field bag number the state of the bagged item
--- @field slot number the state of the bagged item
--- @field guid string the item GUID, which uniquely represents the item in bags
local ContainerItem = AddOn.Package('Models.Item'):Class('ContainerItem', ItemRef)
function ContainerItem:initialize(item, bag, slot, guid)
	ItemRef.initialize(self, item)
	self.bag = bag
	self.slot = slot
	self.guid = guid
end

--- @see AddOn.GetInventoryItemTradeTimeRemaining
function ContainerItem:TradeTimeRemaining()
	return AddOn:GetInventoryItemTradeTimeRemaining(self.bag, self.slot)
end

function ContainerItem:tostring()
	return Util.Objects.ToString(self:toTable())
end