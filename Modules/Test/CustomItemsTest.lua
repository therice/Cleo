local AddOnName, AddOn, Util


describe("CustomItems", function()
	setup(function()
		AddOnName, AddOn = loadfile("Test/TestSetup.lua")(true, 'Modules_CustomItems')
		Util = AddOn:GetLibrary('Util')
		AddOnLoaded(AddOnName, true)
	end)

	teardown(function()
		After()
	end)

	describe("lifecycle", function()
		it("is disabled on startup", function()
			local module = AddOn:CustomItemsModule()
			assert(module)
			assert(module:IsEnabled())
		end)
		it("can be disabled", function()
			AddOn:ToggleModule("CustomItems")
			local module = AddOn:CustomItemsModule()
			assert(module)
			assert(not module:IsEnabled())
		end)
		it("can be enabled", function()
			AddOn:ToggleModule("CustomItems")
			local module = AddOn:CustomItemsModule()
			assert(module)
			assert(module:IsEnabled())
		end)
	end)

	describe("operations", function()
		local gpc

		before_each(function()
			if AddOn:IsModuleEnabled("CustomItems") then
				AddOn:ToggleModule("CustomItems")
			end
			AddOn:ToggleModule("CustomItems")
			gpc = AddOn:CustomItemsModule()
			PlayerEnteredWorld()
			GuildRosterUpdate()
		end)

		teardown(function()
			AddOn:ToggleModule("CustomItems")
			gpc = nil
		end)

		it("registers Tier 1 slots and class rewards on the default custom items", function()
			local itemUtil = AddOn:GetLibrary("ItemUtil")
			local defaults = gpc.db.factionrealm.custom_items
			local tier = {
				INVTYPE_HEAD = 279031, INVTYPE_SHOULDER = 279028, INVTYPE_CHEST = 279024,
				INVTYPE_HAND = 279034, INVTYPE_LEGS = 279037, INVTYPE_FEET = 279040,
			}
			for location, firstToken in pairs(tier) do
				for id = firstToken, firstToken + 2 do
					assert.equals(location, defaults[tostring(id)].equip_location)
					assert.same(itemUtil:GetGearSlots(location), itemUtil:GetTokenBasedItemLocations(id))
					assert.is_true(defaults[tostring(id)].default)
				end
			end
			assert.same({280977, 280986, 280998, 280992}, itemUtil:GetTokenItems(279031, "DRUID"))
			assert.same({280898}, itemUtil:GetTokenItems(279031, "HUNTER"))
			assert.is_nil(itemUtil:GetTokenItems(279031, "WARRIOR"))
			assert.same({280930, 280936, 280937}, itemUtil:GetTokenItems(279032, "PALADIN"))
			assert.same({280902, 280908}, itemUtil:GetTokenItems(279026, "WARRIOR"))
			assert.same({18403, 18404, 18406}, itemUtil:GetTokenItems(18423))
			assert.equals(itemUtil.CustomItemInvTypeSelf, defaults["18423"].equip_location)
			assert.is_nil(defaults["18422"])
		end)

		it("keeps a removed default item out of the shared list after changing profiles", function()
			local db = gpc.db
			local config = db.factionrealm
			local original = config.custom_items["279031"]
			local originalProfile = db:GetCurrentProfile()
			local alternateProfile = "Custom Items Alt"
			finally(function()
				db:SetProfile(originalProfile)
				db:DeleteProfile(alternateProfile, true)
				config.custom_items["279031"] = original
				config.ignored_default_items["279031"] = nil
			end)

			assert.is_true(original.default)
			gpc:RemoveItem(279031)
			assert.is_true(config.ignored_default_items["279031"])

			db:SetProfile(alternateProfile)
			gpc:AddDefaultCustomItems()
			assert.is_nil(config.custom_items["279031"])

			local sync = AddOn:SyncModule().handlers[gpc:GetName()].send()
			assert.is_true(sync.ignored_default_items["279031"])
			assert.is_nil(sync.custom_items["279031"])
		end)

		it("uses the token's slot and classes even before any reward item loads", function()
			local itemPackage = AddOn.Package("Models.Item")
			local token = itemPackage.ItemRef(279031)
			local item = token:GetItem()
			assert.equals("INVTYPE_HEAD", item:GetEquipmentLocation())
			assert.equals("65", item:GetLevelText())

			local oldClass, oldGear = AddOn.player.class, AddOn.playerData.gear
			local inventorySlot = stub(C_PaperDollInfo, "GetInventorySlotInfo", function(slot)
				assert.equals("HeadSlot", slot)
				return 1
			end)
			AddOn.playerData.gear = {[1] = select(2, C_Item.GetItemInfo(18832))}
			finally(function()
				AddOn.player.class, AddOn.playerData.gear = oldClass, oldGear
				inventorySlot:revert()
			end)

			AddOn.player.class = "WARRIOR"
			AddOn:DoAutoPass({token})
			assert.is_true(token.autoPass)
			token.autoPass = nil
			AddOn.player.class = "DRUID"
			AddOn:DoAutoPass({token})
			assert.is_nil(token.autoPass)

			local send = stub(AddOn, "Send", function(_, _, command, _, ack)
				assert.equals(AddOn.Constants.Commands.LootAck, command)
				assert.equals(18832, AddOn:GetLibrary("ItemUtil"):ItemLinkToId("item:" .. ack.gear1[1]))
				assert.equals(-5, ack.diff[1])
				assert.is_false(ack.response[1])
			end)
			finally(function() send:revert() end)
			AddOn:SendLootAck({token})
			assert.stub(send).was_called(1)

			local isEquippable = stub(C_Item, "IsEquippableItem").returns(false)
			finally(function() isEquippable:revert() end)
			local ml = AddOn:MasterLooterModule()
			assert.is_true(ml:ShouldAddItem(item.link, Enum.ItemQuality.Epic))
			assert.is_false(ml:ShouldAddItem("item:18832", Enum.ItemQuality.Epic))
		end)
	end)

	describe("ui", function()
		local gpc

		before_each(function()
			if AddOn:IsModuleEnabled("CustomItems") then
				AddOn:ToggleModule("CustomItems")
			end
			AddOn:ToggleModule("CustomItems")
			gpc = AddOn:CustomItemsModule()
			PlayerEnteredWorld()
			GuildRosterUpdate()
		end)

		teardown(function()
			AddOn:ToggleModule("CustomItems")
			gpc = nil
		end)

		it("previews an item and saves it only when Add Item is clicked", function()
			gpc:LayoutInterface(CreateFrame("Frame"))
			local f = gpc:GetAddItemFrame()
			assert(f)
			local sample = stub(AddOn.Testing, "SampleItems").returns({18832})
			assert.equals(f.query, f.query.randomize:GetParent())
			f.query.randomize:GetScript("OnClick")()
			sample:revert()
			assert.equals("18832", f.query:GetText())
			f.query:GetScript("OnTextChanged")()
			assert.equals(18832, f.item.id)
			assert.is_nil(gpc.db.factionrealm.custom_items["18832"])
			f.add:GetScript("OnClick")()
			assert.is_not_nil(gpc.db.factionrealm.custom_items["18832"])
		end)
	end)
end)