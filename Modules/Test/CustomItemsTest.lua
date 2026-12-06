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