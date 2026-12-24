local AddOnName, AddOn
--- @type Models.Item.Item
local Item
--- @type Models.Item.ItemRef
local ItemRef
--- @type LibUtil
local Util
--- @type LibItemUtil
local ItemUtil

describe("Item Model", function()
	setup(function()
		AddOnName, AddOn = loadfile("Test/TestSetup.lua")(true, 'Models_Item_Item')
		Item, ItemRef, Util, ItemUtil =
			AddOn.Package('Models.Item').Item, AddOn.Package('Models.Item').ItemRef,
			AddOn:GetLibrary('Util'), AddOn:GetLibrary("ItemUtil")
	end)

	teardown(function()
		After()
	end)

	describe("Item", function()
		before_each(function()
			ItemUtil:SetCustomItems({})
			Item.ClearCache()
		end)
		it("is created from query", function()
			local item = Item.Get(18832)
			assert.equals(item.id, 18832)
			assert(item:IsValid())
			assert(not item:IsBoe())
		end)
		it("is created from custom item", function()
			ItemUtil:SetCustomItems({
				[18832] = {
					rarity = 4,
					item_level = 100,
					equip_location =  "INVTYPE_WAIST",
				}
            })

			local item = Item.Get(18832)
			assert.equals(item.id, 18832)
			assert(item:IsValid())
			assert.equals("100", item:GetLevelText())
			assert.equals("Waist", item:GetTypeText())
		end)
		it("is cloned", function()
			local item1 = Item.Get(18832)
			local item2 = item1:clone()
			assert.are.same(item1:toTable(), item2:toTable())
		end)
		it("provides expected text", function()
			local item = Item.Get(18832)
			assert.equals("One-Hand, One-Handed Swords", item:GetTypeText())
			assert.equals("70", item:GetLevelText())
		end)
		it("omits blank slot and subtype labels from the item type", function()
			local original = _G.INVTYPE_NON_EQUIP_IGNORE
			_G.INVTYPE_NON_EQUIP_IGNORE = ""
			finally(function() _G.INVTYPE_NON_EQUIP_IGNORE = original end)

			local item = Item.Get(18832):clone()
			item.equipLoc = "INVTYPE_NON_EQUIP_IGNORE"
			item.subType = "Quest"
			assert.equals("Quest", item:GetTypeText())

			item.subType = "Leatherworking"
			assert.equals("Leatherworking", item:GetTypeText())

			item.equipLoc = "INVTYPE_WEAPON"
			item.subType = " "
			assert.equals("One-Hand", item:GetTypeText())

			item.equipLoc = nil
			assert.equals("?", item:GetTypeText())
		end)
	end)

	describe("ItemRef", function()
		it("provides item", function()
			assert.equal(ItemRef(18832):GetItem(), Item.Get(18832))
			assert.are.same(
					ItemRef("|cff9d9d9d|Hitem:18832:2564:0:0:0:0:0:0:60:0:0:0:0|h[Brutality Blade]|h|r"):GetItem():toTable(),
					Item.Get(18832):toTable()
			)
			assert.are.same(
					ItemRef("item:18832:2564:0:0:0:0:0:0:60:0:0:0:0"):GetItem():toTable(),
					Item.Get(18832):toTable()
			)
			assert.are.same(
					ItemRef("item:18832:0:0:0:0:0:0::"):GetItem():toTable(),
					Item.Get(18832):toTable()
			)
			assert.are.same(
					ItemRef("item:18832"):GetItem():toTable(),
					Item.Get(18832):toTable()
			)
			assert.equal(ItemRef("18832"):GetItem(), Item.Get(18832))
		end)
		it("preserves the Songwood drops through transmission and caching", function()
			for _, id in ipairs({"278665", "278943"}) do
				local raw = "item:" .. id .. "::::::::60:1484::::1:28:181:::::"
				local display = "item:" .. id .. "::::::::60:1484:::::::::"
				assert.is_false(AddOn.ItemIsItem(raw, display))
				local transmitted = ItemRef(raw):ForTransmit()
				assert.equals(id .. ":::::::::::::1:28:181", transmitted)
				local received = ItemRef.FromTransmit(transmitted)
				assert.equals(transmitted, received:ForTransmit())
				assert.is_true(AddOn.ItemIsItem(raw, received.item))
				assert.is_true(rawequal(Item.Get(raw), received:GetItem()))
				assert.is_false(rawequal(Item.Get(raw), Item.Get(display)))
			end
		end)
		it("distinguishes other modifiers, bonuses, suffixes, enchants and gems", function()
			local plain = "item:18832"
			assert.is_true(AddOn.ItemIsItem(plain, plain .. ":0:0:0:0:0:0::80"))
			for _, detail in ipairs({
				":2564", "::42", "::::::409", "::::::-409", ":::::::::::35",
				"::::::::::::1:28", ":::::::::::::1:9:60", ":::::::::::::1:77:181",
			}) do
				assert.is_false(AddOn.ItemIsItem(plain, plain .. detail))
			end
			assert.is_false(AddOn.ItemIsItem(plain .. "::::::::::::1:111", plain .. "::::::::::::1:222"))
		end)
		it("keeps bonus IDs, player GUIDs and unknown fields distinct across repeated transmission", function()
			for _, example in ipairs({
				{"14097::::::::21:1487:::1:12731::::::", "14097::::::::::::1:12731"},
				{"10051::::::::60:1484::::::::Player-1234-00000001:", "10051:::::::::::::::::Player-1234-00000001"},
				{"18832::::::::60:1484:7:35:2:337:29:1:987:0:::future-field:item:42",
				 "18832::::::::::7:35:2:337:29:1:987:0:::future-field:item:42"},
			}) do
				local item = "item:" .. example[1]
				local ref = ItemRef(item):ForTransmit()
				assert.equal(example[2], ref)
				assert.equal(ref, ItemRef.FromTransmit(ref):ForTransmit())
				assert.is_true(AddOn.ItemIsItem(item, "item:" .. ref))
				assert.is_false(AddOn.ItemIsItem(item, "item:" .. ref .. "0"))
			end
		end)
		it("provides transmission format", function()
			assert.equal("18832", ItemRef(18832):ForTransmit())
			assert.equal("18832", ItemRef("18832"):ForTransmit())
			assert.equal("18832", ItemRef("|cff9d9d9d|Hitem:18832::0:0:0:0:0:0:60:0:0:0:0|h[Brutality Blade]|h|r"):ForTransmit())
			assert.equal("18832", ItemRef("item:18832:::::::::::::::::"):ForTransmit())
			assert.equal("18832", ItemRef("item:18832:0:0:0:0:0:0::"):ForTransmit())
			assert.equal("18832", ItemRef("item:18832"):ForTransmit())
			assert.equal("18832", ItemRef("item:18832:"):ForTransmit())
		end)
	end)
end)