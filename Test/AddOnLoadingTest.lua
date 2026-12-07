local AddOnName, AddOn

describe("AddOn", function()
    setup(function()
        AddOnName, AddOn = loadfile("Test/TestSetup.lua")(true)
    end)
    teardown(function()
        After()
    end)

    describe("is", function()
        it("loaded", function()
            assert(AddOn.Constants.name == AddOnName)
        end)
        it("able to use the native guild and item APIs directly", function()
            assert.is_function(C_GuildInfo.GuildRoster)
            assert.is_function(C_GuildInfo.GetInfoText)
            assert.is_function(GetGuildRosterInfo)
            assert.equal(2, Enum.ItemBind.OnEquip)
            assert.is_nil(_G.GuildRoster)
            assert.is_nil(_G.GetGuildInfoText)
            assert.is_nil(_G.LE_ITEM_BIND_ON_EQUIP)
            assert.is_nil(C_Timer.Schedule)
        end)
        it("initalized", function()
            AddOnLoaded(AddOnName, false)
        end)
        it("enabled", function()
            AddOnLoaded(AddOnName, true)
        end)
        it("able to handle player entering world", function()
            PlayerEnteredWorld()
        end)
        it("defers guild info until combat, chat, and addon restrictions clear", function()
            local guildStorage = AddOn:GetLibrary("GuildStorage")
            local states, types = Enum.AddOnRestrictionState, Enum.AddOnRestrictionType
            local restrictionStates = {}
            local combat, chat = true, false
            local read = stub(C_GuildInfo, "GetInfoText", function() return "Updated description" end)
            local inCombat = stub(_G, "InCombatLockdown", function() return combat end)
            local inChat = stub(C_ChatInfo, "InChatMessagingLockdown", function() return chat end)
            local getRestrictionState = stub(C_RestrictedActions, "GetAddOnRestrictionState", function(restrictionType)
                return restrictionStates[restrictionType] or states.Inactive
            end)
            local listener, changed = {}, spy.new(function() end)
            guildStorage.RegisterCallback(listener, guildStorage.Events.GuildInfoChanged, function(...) changed(...) end)
            finally(function()
                guildStorage.UnregisterAllCallbacks(listener)
                read:revert()
                inCombat:revert()
                inChat:revert()
                getRestrictionState:revert()
            end)

            GuildRosterUpdate()
            assert.is_true(guildStorage:IsStateCurrent())
            assert.equal(GetGuildInfo("player"), guildStorage:GetGuildName())
            assert.equal("Player-1-00000101", guildStorage:GetGUID("Player101-Realm1"))
            assert.stub(read).was_not_called()

            combat, chat = false, true
            WoWAPI_FireEvent("PLAYER_REGEN_ENABLED")
            assert.stub(read).was_not_called()

            chat = false
            restrictionStates[types.Map] = states.Active
            restrictionStates[types.Encounter] = states.Activating
            GuildRosterUpdate()
            restrictionStates[types.Map] = states.Inactive
            WoWAPI_FireEvent("ADDON_RESTRICTION_STATE_CHANGED", types.Map, states.Inactive)
            assert.stub(read).was_not_called()
            assert.spy(changed).was_not_called()

            restrictionStates[types.Encounter] = states.Inactive
            WoWAPI_FireEvent("ADDON_RESTRICTION_STATE_CHANGED", types.Encounter, states.Inactive)
            assert.stub(read).was_called(1)
            assert.spy(changed).was_called_with(guildStorage.Events.GuildInfoChanged)

            GuildRosterUpdate()
            assert.spy(changed).was_called(1)
        end)

        it("keeps the roster current and backs off after an unexpected guild info denial", function()
            local guildStorage = AddOn:GetLibrary("GuildStorage")
            local now, denied = GetTime(), true
            local time = stub(_G, "GetTime", function() return now end)
            local read = stub(C_GuildInfo, "GetInfoText", function()
                if denied then error("C_GuildInfo.GetInfoText is protected in this context") end
                return "Readable again"
            end)
            local listener, changed = {}, spy.new(function() end)
            guildStorage.RegisterCallback(listener, guildStorage.Events.GuildInfoChanged, function(...) changed(...) end)
            finally(function()
                guildStorage.UnregisterAllCallbacks(listener)
                read:revert()
                time:revert()
            end)

            GuildRosterUpdate()
            assert.is_true(guildStorage:IsStateCurrent())
            assert.stub(read).was_called(1)
            assert.spy(changed).was_not_called()

            denied = false
            GuildRosterUpdate()
            assert.stub(read).was_called(1)

            now = now + 60
            GuildRosterUpdate()
            assert.stub(read).was_called(2)
            assert.spy(changed).was_called(1)
        end)
    end)
end)
