describe("Test loot", function()
    local AddOnName, AddOn
    local originalItemCheck, originalFojji, originalJournal, originalItems
    local createdConfig, createdList

    setup(function()
        AddOnName, AddOn = loadfile("Test/TestSetup.lua")(true, "Core_Testing")
        AddOnLoaded(AddOnName, true)
    end)

    teardown(function()
        After()
    end)

    before_each(function()
        originalItemCheck, originalFojji, originalJournal, originalItems =
            C_Item.DoesItemExistByID, _G.FojjiCoreNS, _G.ForeverDungeonJournal_NS, AddOn.TestItems
        _G.FojjiCoreNS, _G.ForeverDungeonJournal_NS = nil, nil
    end)

    after_each(function()
        local service = AddOn:ListsModule():GetService()
        if createdList then service.List:Remove(createdList, false) end
        if createdConfig then service.Configuration:Remove(createdConfig, false) end
        createdConfig, createdList = nil, nil
        C_Item.DoesItemExistByID = originalItemCheck
        AddOn.TestItems = originalItems
        _G.FojjiCoreNS, _G.ForeverDungeonJournal_NS = originalFojji, originalJournal
    end)

    local function CreateConfiguration(withList)
        local service = AddOn:ListsModule():GetService()
        local config = service.Configuration:Create()
        config.status = config.Status.Active
        config.default = true
        service.Configuration:Add(config)
        createdConfig = config
        if withList then
            createdList = service.List:Create(config.id)
            service.List:Add(createdList)
        end
        return config
    end

    it("draws without repeats from the bundled high-level drops without the journals", function()
        local fallback = AddOn:GetLibrary("Util").Tables.Copy(AddOn.TestItems)
        local items = AddOn.Testing.SampleItems(#fallback + 1)
        assert.equals(items[1], table.remove(items))
        table.sort(fallback)
        table.sort(items)
        assert.same(fallback, items)
        local contains = AddOn:GetLibrary("Util").Tables.ContainsValue
        assert.is_true(contains(items, 13167)) -- Lower Blackrock Spire
        assert.is_true(contains(items, 12939)) -- Upper Blackrock Spire
        assert.is_true(contains(items, 13335)) -- Deathcharger's Reins
        assert.is_true(contains(items, 287032)) -- Blackmaw Hold trash
        assert.is_false(contains(items, 5193)) -- The Deadmines
    end)

    it("merges the bundled catalog with boss, trash, and shared loot from both journals", function()
        AddOn.TestItems = {101, 110}
        C_Item.DoesItemExistByID = function(id) return id ~= 108 end
        _G.FojjiCoreNS = {
            DJ = { Dungeons = {
                {key = "brd", range = {52, 60}, bosses = {{lv = 52, loot = {103, 108}}}, trash = {106, 110}},
                {key = "lbrs", range = {55, 60}, bosses = {{loot = {102}}}},
                {key = "deadmines", range = {17, 26}, bosses = {{loot = {104}}}},
            }},
        }
        _G.ForeverDungeonJournal_NS = {
            DB = {
                ["Upper Blackrock Spire"] = {level = "59-60", bosses = {{loot = {{101}}}}},
                ["Lower Blackrock Spire"] = {level = "55-60", bosses = {{loot = {{102}}}, {trash = true, loot = {{109}}}}},
                ["The Deadmines"] = {level = "17-26", bosses = {{loot = {{105}}}}},
            },
            GetBossSharedLoot = function(dungeon)
                if dungeon == "Upper Blackrock Spire" then return {{107}} end
            end,
        }
        local config = CreateConfiguration(true)
        local masterLooter = AddOn:MasterLooterModule()
        local preference = masterLooter.db.profile.lcSelectionMethod
        masterLooter.db.profile.lcSelectionMethod = masterLooter.ListConfigSelectionMethod.Default
        finally(function() masterLooter.db.profile.lcSelectionMethod = preference end)
        local enable = stub(AddOn.Testing, "EnableAndBecomeMasterLooter").returns(true)
        local loot = stub(AddOn:MasterLooterModule(), "Test", function(_, items)
            table.sort(items)
            assert.same({101, 102, 103, 106, 107, 109, 110}, items)
        end)
        __WOW_Input("/cleo test 7")
        assert.stub(enable).was_called_with(AddOn.Testing, config.id)
        assert.stub(loot).was_called(1)
        loot:revert()
        enable:revert()
    end)

    describe("configuration selection", function()
        local masterLooter, dialog, popupId
        local getNumGroupMembers, group, raid, preference, previousMasterLooter, previousPlayer

        before_each(function()
            masterLooter = AddOn:MasterLooterModule()
            dialog = AddOn:GetLibrary("Dialog")
            popupId = AddOn.Constants.Popups.SelectConfiguration

            getNumGroupMembers = _G.GetNumGroupMembers
            group, raid = _G.IsInGroupVal, _G.IsInRaidVal
            preference = masterLooter.db.profile.lcSelectionMethod
            previousMasterLooter, previousPlayer = AddOn.masterLooter, AddOn.player
            WoWAPI_SetUnitName("player", "Mira", "Ash", "Player-1-00000042")
            AddOn.player = AddOn.Package("Models").Player:Get("player")
            _G.GetNumGroupMembers = function() return 0 end
            _G.IsInGroupVal, _G.IsInRaidVal = false, false
            masterLooter.db.profile.lcSelectionMethod = masterLooter.ListConfigSelectionMethod.Ask
        end)

        after_each(function()
            local popup = dialog:ActiveDialog(popupId)
            if popup then
                dialog:Dismiss(popupId)
                popup:GetScript("OnHide")(popup)
            end
            AddOn.Testing:ResignMasterLooterAndDisable()
            AddOn.masterLooter, AddOn.player = previousMasterLooter, previousPlayer
            WoWAPI_SetUnitName("player")
            _G.GetNumGroupMembers = getNumGroupMembers
            _G.IsInGroupVal, _G.IsInRaidVal = group, raid
            masterLooter.db.profile.lcSelectionMethod = preference
        end)

        local function ClickPopup(index)
            local popup = dialog:ActiveDialog(popupId)
            assert(popup)
            if not popup.selectedConfiguration then
                popup:GetScript("OnShow")(popup)
            end
            local button = popup.buttons[index]
            button:GetScript("OnClick")(button)
            popup:GetScript("OnHide")(popup)
        end

        it("stops before entering test mode if there are no usable configurations", function()
            CreateConfiguration(false)
            local message, printWarning = nil, AddOn.PrintWarning
            AddOn.PrintWarning = function(_, warning) message = warning end
            finally(function() AddOn.PrintWarning = printWarning end)

            __WOW_Input("/cleo test 2")
            assert.equals(AddOn.Locale["error_test_requires_configuration"], message)
            assert.is_nil(dialog:ActiveDialog(popupId))
            assert.is_false(AddOn:TestModeEnabled())
            assert.is_falsy(AddOn.handleLoot)
        end)

        it("leaves test mode off when the selection is canceled", function()
            CreateConfiguration(true)
            local loot = stub(masterLooter, "Test")
            finally(function() loot:revert() end)

            __WOW_Input("/cleo test 2")
            assert.is_false(AddOn:TestModeEnabled())
            ClickPopup(2)
            assert.is_nil(dialog:ActiveDialog(popupId))
            assert.is_false(AddOn:TestModeEnabled())
            assert.is_falsy(AddOn.handleLoot)
            assert.stub(loot).was_not_called()
        end)

        it("starts the loot session only after the selected configuration activates", function()
            local config = CreateConfiguration(true)
            local loot = stub(masterLooter, "Test", function(_, items) assert.equal(2, #items) end)
            finally(function() loot:revert() end)

            __WOW_Input("/cleo test 1")
            local popup = dialog:ActiveDialog(popupId)
            assert(popup)
            __WOW_Input("/cleo test 2")
            assert.is_true(popup == dialog:ActiveDialog(popupId))
            assert.is_false(AddOn:TestModeEnabled())
            assert.stub(loot).was_not_called()
            ClickPopup(1)
            assert.stub(loot).was_called(1)
            assert.is_true(AddOn:TestModeEnabled())
            assert.equals(config.id, AddOn:ListsModule():GetActiveConfiguration().config.id)
        end)

        it("adds bag items and can reopen an Award Later item by link in a new solo test", function()
            CreateConfiguration(true)
            local storage = AddOn.Testing.LootLedger.Storage
            storage:Replace()
            local session = AddOn:LootSessionModule()
            finally(function()
                session:Disable()
                storage:Restore()
            end)

            local items = {
                {itemID = 18832, quality = Enum.ItemQuality.Epic, guid = "Item-1-0-0000000000000001"},
                {itemID = 18803, quality = Enum.ItemQuality.Epic, guid = "Item-1-0-0000000000000002"},
                {itemID = 12952, quality = Enum.ItemQuality.Rare, guid = "Item-1-0-0000000000000003"},
            }
            for _, item in ipairs(items) do item.link = select(2, C_Item.GetItemInfo(item.itemID)) end
            local function BagItem(location)
                local _, slot = location:GetBagAndSlot()
                return items[slot]
            end
            local mocks = {
                stub(C_Container, "GetContainerNumSlots", function(bag) return bag == 0 and #items or 0 end),
                stub(C_Container, "GetContainerItemInfo", function(_, slot) return items[slot] end),
                stub(C_Item, "GetItemQuality", function(location) return BagItem(location).quality end),
                stub(C_Item, "GetItemLink", function(location) return BagItem(location).link end),
                stub(C_Item, "GetItemGUID", function(location) return BagItem(location).guid end),
                stub(AddOn, "GetTooltipItemTradeTimeRemaining").returns(0),
            }
            finally(function()
                for _, mock in ipairs(mocks) do mock:revert() end
            end)

            __WOW_Input("/cleo add bags")
            assert.is_false(AddOn:TestModeEnabled())
            ClickPopup(1)
            assert.is_true(AddOn:TestModeEnabled())
            assert.is_true(masterLooter:IsHandled())
            assert.is_true(session.frame:IsShown())
            assert.equals(2, #masterLooter:GetLootTable())
            if not session.awardLater then session.frame.toggle:GetScript("OnClick")(session.frame.toggle) end
            session.frame.start:GetScript("OnClick")(session.frame.start)
            assert.is_false(AddOn:TestModeEnabled())
            assert.is_false(masterLooter:IsHandled())
            local deferred = AddOn:LootLedgerModule():GetStorage():GetByItemGUID(items[1].guid)
            assert.is_true(deferred:IsAwardLater())

            __WOW_Input("/cleo add " .. items[1].link)
            ClickPopup(1)
            assert.is_true(session.frame:IsShown())
            local added = masterLooter:GetLootTable()
            assert.equals(1, #added)
            assert.equals(deferred.id, added[1]:GetLootLedgerEntry():get().id)
            session.frame.cancel:GetScript("OnClick")(session.frame.cancel)
            assert.is_false(AddOn:TestModeEnabled())
            assert.is_false(masterLooter:IsHandled())
        end)

        it("leaves loot handling off if the player joins a group before confirming the solo add", function()
            CreateConfiguration(true)
            __WOW_Input("/cleo add all")
            assert(dialog:ActiveDialog(popupId))
            _G.GetNumGroupMembers = function() return 2 end
            local messages, print = {}, AddOn.Print
            AddOn.Print = function(_, message) messages[#messages + 1] = message end
            finally(function() AddOn.Print = print end)

            ClickPopup(1)
            local warning = AddOn.Locale["command_must_be_master_looter"]
            assert.same({warning}, messages)
            assert.is_false(AddOn:TestModeEnabled())
            assert.is_falsy(AddOn.handleLoot)

            __WOW_Input("/cleo add all")
            assert.same({warning, warning}, messages)
            assert.is_nil(dialog:ActiveDialog(popupId))
        end)
    end)
end)
