local AddOnName, AddOn, Util


describe("LootSession", function()
    setup(function()
        AddOnName, AddOn = loadfile("Test/TestSetup.lua")(true, 'Modules_LootSession')
        Util = AddOn:GetLibrary('Util')
        AddOnLoaded(AddOnName, true)
    end)

    teardown(function()
        After()
    end)

    describe("lifecycle", function()
        teardown(function()
            AddOn:YieldModule("LootSession")
        end)

        it("is disabled on startup", function()
            local standings = AddOn:LootSessionModule()
            assert(standings)
            assert(not standings:IsEnabled())
        end)
        it("can be enabled", function()
            AddOn:ToggleModule("LootSession")
            local standings = AddOn:LootSessionModule()
            assert(standings)
            assert(standings:IsEnabled())
        end)
        it("can be disabled", function()
            AddOn:ToggleModule("LootSession")
            local standings = AddOn:LootSessionModule()
            assert(standings)
            assert(not standings:IsEnabled())
        end)
    end)

    describe("operations", function()
        local module

        before_each(function()
            AddOn:CallModule("LootSession")
            module = AddOn:LootSessionModule()
            PlayerEnteredWorld()
            GuildRosterUpdate()
            module.ml:ClearLootTable()
            module.ml.running = false
        end)

        after_each(function()
            AddOn:YieldModule("LootSession")
        end)

        it("fails to start when loading items", function()
            module.loadingItems = true
            module:Start()
        end)
        it("fails to start without loot table", function()
            module.loadingItems = false
            module:Start()
        end)
        it("fails to start in combat lockdown", function()
            local combat = stub(_G, "InCombatLockdown", function() return true end)
            finally(function() combat:revert() end)

            local ml = module.ml
            ml:AddLootTableItem(12952, AddOn.Testing.LootSource)
            module:Show(ml:GetLootTable(), true)
            module:Start()
            assert.is_true(module:IsRunning())
            assert.is_false(ml.running)
        end)

        it("keeps a rejected session ready to retry", function()
            local blocked = true
            local lockdown = stub(C_ChatInfo, "InChatMessagingLockdown", function() return blocked end)
            local receive = stub(AddOn, "OnLootTableReceived")
            finally(function()
                receive:revert()
                lockdown:revert()
            end)

            local ml = module.ml
            ml:AddLootTableItem(12952, AddOn.Testing.LootSource)
            module:Show(ml:GetLootTable(), true)
            local entry = ml:GetLootTableEntry(1)
            module:Start()
            WoWAPI_FireUpdate(GetTime() + 10)

            assert.is_true(module:IsRunning())
            assert.is_false(module:IsBusy())
            assert.is_false(ml.running)
            assert.is_falsy(entry.sent)
            assert.stub(receive).was_not_called()

            blocked = false
            module:Start()
            WoWAPI_FireUpdate(GetTime() + 10)

            assert.is_true(ml.running)
            assert.is_true(entry.sent)
            assert.stub(receive).was_called(1)
            assert.is_false(module:IsEnabled())
            assert.is_false(module.frame:IsShown())
        end)

        it("retains unsent additions if any chunk of their message is rejected", function()
            local comm = AddOn.Require("Core.Comm")
            local packet
            local send = stub(comm, "Send", function(_, args) packet = args end)
            finally(function() send:revert() end)

            local ml = module.ml
            ml:AddLootTableItem(18832, AddOn.Testing.LootSource)
            ml:AddLootTableItem(12952, AddOn.Testing.LootSource)
            local previous, added = ml:GetLootTableEntry(1), ml:GetLootTableEntry(2)
            previous.sent = true
            ml.running = true
            module:Show(ml:GetLootTable(), true)
            module:Start()

            assert.equals(AddOn.Constants.Commands.LootTableAdd, packet.command)
            assert.is_nil(packet.data[1][1])
            assert.is_not_nil(packet.data[1][2])
            packet.callback(nil, 254, 300, false)
            assert.is_true(module:IsBusy())
            packet.callback(nil, 300, 300, true)

            assert.is_true(ml.running)
            assert.is_true(previous.sent)
            assert.is_falsy(added.sent)
            assert.is_false(module:IsBusy())
            module:Cancel()
            assert.same({previous}, ml:GetLootTable())
        end)

        it("retains only failed unsent awards in an Award Later batch", function()
            local ml = module.ml
            local award = stub(ml, "Award", function(self, item, callback)
                local status = item.session == 3 and self.AwardStatus.Failure.LootNotOpen
                    or self.AwardStatus.Neutral.AwardLaterAlreadyInBags
                callback(false, item.session, nil, status)
            end)
            finally(function() award:revert() end)

            ml:AddLootTableItem(18832, AddOn.Testing.LootSource)
            ml:AddLootTableItem(18834, AddOn.Testing.LootSource)
            ml:AddLootTableItem(12952, AddOn.Testing.LootSource)
            local sent, failed = ml:GetLootTableEntry(1), ml:GetLootTableEntry(3)
            sent.sent = true
            ml.running = true
            module:Show(ml:GetLootTable())
            module.awardLater = true
            module:Start()

            assert.stub(award).was_called(2)
            assert.same({sent, failed}, ml:GetLootTable())
            assert.is_true(ml.running)
            assert.is_true(module:IsRunning())
            assert.is_false(module:IsBusy())
            assert.is_true(module.awardLater)
        end)

        it("disables after cancel", function()
            module:Enable()
            assert(module:IsEnabled())
            module:Cancel()
            assert(not module:IsEnabled())
        end)

        it("keeps Award Later item links in the temporary ledger after the test session ends", function()
            local modes = AddOn.Constants.Modes
            local wasDeveloping = AddOn:DevModeEnabled()
            local ledgerModule = AddOn:LootLedgerModule()
            local original = ledgerModule:GetStorage()
            local testStorage = AddOn.Testing.LootLedger.Storage
            AddOn.mode:Enable(modes.Develop)
            AddOn.Testing:Enable()
            testStorage:Replace()
            finally(function()
                testStorage:Restore()
                AddOn.Testing:Disable()
                if not wasDeveloping then AddOn.mode:Disable(modes.Develop) end
            end)

            local ml, ledger = module.ml, ledgerModule:GetStorage()
            assert.is_false(rawequal(ledger, original))
            local variant = "|cffa335ee|Hitem:18832:2564:0:0:0:0:0:0:60|h[Brutality Blade]|h|r"
            local resolved = select(2, C_Item.GetItemInfo(12952))
            ml:ClearLootTable()
            ml:AddLootTableItem(12952, AddOn.Testing.LootSource)
            ml:AddLootTableItem(variant, AddOn.Testing.LootSource)
            module:Show(ml:GetLootTable())
            if not module.awardLater then
                module.frame.toggle:GetScript("OnClick")(module.frame.toggle)
            end
            module.frame.start:GetScript("OnClick")(module.frame.start)

            local storedItems = {}
            ledger:ForEach(function(_, entry)
                assert.is_true(entry:IsAwardLater())
                storedItems[entry.item] = true
            end)
            assert.same({[resolved] = true, [variant] = true}, storedItems)
            assert.is_false(module:IsEnabled())
            assert.is_false(module.frame:IsShown())
            assert.is_false(AddOn:TestModeEnabled())
            assert.same({}, ml:GetLootTable())

            testStorage:Restore()
            assert.is_true(rawequal(original, ledgerModule:GetStorage()))
        end)
    end)
end)
