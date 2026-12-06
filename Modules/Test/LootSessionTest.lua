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
            AddOn:ToggleModule("LootSession")
            module = AddOn:LootSessionModule()
            PlayerEnteredWorld()
            GuildRosterUpdate()
        end)

        teardown(function()
            AddOn:ToggleModule("LootSession")
            module = nil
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
            module.loadingItems = false
            module.ml.lootTable = {1, 2, 3}
            _G.InCombatLockdown = function() return true end
            module:Start()
        end)
        it("disables after starting", function()
            module.loadingItems = false
            module.ml.lootTable = {1, 2, 3}
            _G.InCombatLockdown = function() return false end
            module.ml.StartSession = function() end
            module:Start()
            assert(not module:IsEnabled())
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
