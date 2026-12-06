describe("Forever API fixtures", function()
    setup(function()
        loadfile("Test/TestSetup.lua")()
    end)

    teardown(function()
        After()
    end)

    it("reports the Forever client interface", function()
        local version, build, _, interfaceVersion = GetBuildInfo()
        assert.equal("1.60.1", version)
        assert.is_string(build)
        assert.equal(16001, interfaceVersion)
    end)

    it("preserves surnames and emits the full addon message payload", function()
        WoWAPI_SetUnitName("player", "Mira", "Ash")
        WoWAPI_SetUnitName("party1", "Mira", "Birch")
        local frame = CreateFrame("Frame")
        frame:RegisterEvent("CHAT_MSG_ADDON")
        local received
        frame:SetScript("OnEvent", function(_, _, ...)
            received = {...}
        end)

        finally(function()
            frame:UnregisterEvent("CHAT_MSG_ADDON")
            WoWAPI_SetUnitName("player")
            WoWAPI_SetUnitName("party1")
        end)

        assert.same({"Mira", "Ash"}, {UnitName("player")})
        assert.same({"Mira", "Birch"}, {UnitFullName("party1")})
        assert.equal("Mira Birch", GetUnitName("party1", true))
        assert.equal("", GetRealmName())

        assert.equal(Enum.RegisterAddonMessagePrefixResult.Success, C_ChatInfo.RegisterAddonMessagePrefix("CleoTest"))
        assert.equal(Enum.RegisterAddonMessagePrefixResult.DuplicatePrefix, C_ChatInfo.RegisterAddonMessagePrefix("CleoTest"))
        assert.is_true(C_ChatInfo.IsAddonMessagePrefixRegistered("CleoTest"))
        assert.equal(Enum.SendAddonMessageResult.Success, C_ChatInfo.SendAddonMessage("CleoTest", "test"))
        assert.same({"CleoTest", "test", "PARTY", "Mira Ash", "", 0, 0, "", 0}, received)

        received = nil
        local inLockdown = C_ChatInfo.InChatMessagingLockdown
        finally(function()
            C_ChatInfo.InChatMessagingLockdown = inLockdown
        end)
        C_ChatInfo.InChatMessagingLockdown = function() return true end
        assert.equal(Enum.SendAddonMessageResult.AddOnMessageLockdown, C_ChatInfo.SendAddonMessage("CleoTest", "test"))
        assert.is_nil(received)
    end)

    it("reports whether a loot-method change succeeds", function()
        local isLeader, isInRaid = _G.UnitIsGroupLeaderVal, _G.IsInRaidVal
        finally(function()
            _G.UnitIsGroupLeaderVal, _G.IsInRaidVal = true, true
            C_PartyInfo.SetLootMethod(Enum.LootMethod.Masterlooter, UnitName("player"))
            _G.UnitIsGroupLeaderVal, _G.IsInRaidVal = isLeader, isInRaid
        end)

        _G.UnitIsGroupLeaderVal, _G.IsInRaidVal = false, true
        assert.is_false(C_PartyInfo.SetLootMethod(Enum.LootMethod.Group))
        assert.equal(Enum.LootMethod.Masterlooter, C_PartyInfo.GetLootMethod())

        _G.UnitIsGroupLeaderVal = true
        assert.is_true(C_PartyInfo.SetLootMethod(Enum.LootMethod.Group))
        local method, partyID, raidID = C_PartyInfo.GetLootMethod()
        assert.equal(Enum.LootMethod.Group, method)
        assert.is_nil(partyID)
        assert.is_nil(raidID)
    end)

    it("resolves namespaced item and spell metadata without legacy globals", function()
        assert.is_nil(_G.GetItemInfo)
        assert.is_nil(_G.GetItemInfoInstant)
        assert.is_nil(_G.GetSpellInfo)
        assert.equal(18, select("#", C_Item.GetItemInfo(18832)))
        assert.equal("Brutality Blade", C_Item.GetItemInfo(18832))
        assert.equal(7, select("#", C_Item.GetItemInfoInstant(18832)))
        assert.equal(18832, C_Item.GetItemInfoInstant(18832))
        assert.is_nil((C_Item.GetItemInfo("unknown item")))
        local red, green, blue, color = C_Item.GetItemQualityColor(Enum.ItemQuality.Epic)
        assert.is_number(red)
        assert.is_number(green)
        assert.is_number(blue)
        assert.is_string(color)
        assert.equal("Enchanting", C_Spell.GetSpellName(7411))
        assert.is_nil((C_Spell.GetSpellName("unknown spell")))
    end)
end)

insulate("Cleo on Forever", function()
    local addon
    local playerGuid = "Player-12345-00000001"
    local partyGuid = "Player-12345-00000002"

    setup(function()
        local name
        name, addon = loadfile("Test/TestSetup.lua")(true, "ForeverRuntime", {function()
            WoWAPI_SetUnitName("player", "Mira", "Ash", playerGuid)
            WoWAPI_SetUnitName("party1", "Mira", "Birch", partyGuid)
            _G.IsInGroupVal = true
            _G.IsInRaidVal = false
            _G.UnitIsGroupLeaderVal = true
            _G.GetNumGroupMembers = function() return 2 end
            C_PartyInfo.SetLootMethod(Enum.LootMethod.Group)
        end})
        AddOnLoaded(name, true)
        PlayerEnteredWorld()
    end)

    teardown(function()
        After()
    end)

    it("distinguishes players with the same first name", function()
        local player = addon.Package("Models").Player
        assert.equal("Mira Ash", addon.player:GetName())
        assert.equal("Mira Birch", player:Get(partyGuid):GetName())
        assert.equal(partyGuid, player:Get("Mira Birch").guid)
        assert.is_false(addon.UnitIsUnit("Mira Ash", "Mira Birch"))
        assert.is_true(addon.UnitIsUnit("mira birch", "party1"))
        assert.equal("Mira Ash", addon.db.keys.char)
        assert.equal("Alliance - PvE", addon.db.keys.factionrealm)
    end)

    it("inserts chat links through the native AceGUI hooks", function()
        local aceGUI = addon.Libs.AceGUI
        local activeType
        local widgetCount = stub(aceGUI, "GetWidgetCount", function(_, widgetType)
            return widgetType == activeType and 1 or 0
        end)
        finally(function() widgetCount:revert() end)

        local widgetNames = {EditBox = "AceGUI-3.0EditBox1", MultiLineEditBox = "MultiLineEditBox1Edit"}
        for widgetType, name in pairs(widgetNames) do
            activeType = widgetType
            local previous, inserted = _G[name]
            finally(function() _G[name] = previous end)
            _G[name] = {
                IsVisible = function() return true end,
                HasFocus = function() return true end,
                Insert = function(_, link) inserted = link end,
            }

            ChatFrameUtil.InsertLink("item:18832")
            assert.equal("item:18832", inserted)
        end
    end)

    it("leaves loot handling disabled if the game rejects master loot", function()
        _G.UnitIsGroupLeaderVal = false
        addon:StartHandleLoot()
        assert.is_false(addon.handleLoot)
        assert.equal(Enum.LootMethod.Group, C_PartyInfo.GetLootMethod())
    end)

    it("records a raid absent from the embedded encounter catalog", function()
        local models = addon.Package("Models")
        local audits = addon.Package("Models.Audit")
        _G.TempInstanceInfo = {"New Raid", "raid", 4, "Normal", 20, 0, false, 9999, 20}
        finally(function() _G.TempInstanceInfo = nil end)

        local encounter = models.Encounter.End(9999, "New Boss", 4, 20, 1)
        local roster = audits.RaidRosterRecord.For(encounter)
        assert.equal(9999, roster.instanceId)
        assert.equal("New Raid", roster:GetInstanceName())
        assert.equal("New Boss", roster:GetEncounterName())
    end)
end)
