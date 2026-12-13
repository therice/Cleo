local AddOn, Service, listsModule

describe("List checkpoints", function()
    setup(function()
        local name
        name, AddOn = loadfile("Test/TestSetup.lua")(true, "Models_List_Checkpoints")
        AddOnLoaded(name, true)
        Service = AddOn.Package('Models.List').Service
        listsModule = AddOn:ListsModule()
    end)

    teardown(function() After() end)

    local configs, lists, localDb, service
    before_each(function()
        configs = {
            raid = {
                name = 'Raid',
                default = true,
                permissions = {['Player-7-00000001'] = {bitfield = 3}},
                alts = {['7-00000001'] = {'7-00000002'}},
            },
            other = {name = 'Other'},
        }
        lists = {
            armor = {
                configId = 'raid', name = 'Armor', equipment = {'INVTYPE_CHEST'},
                players = {[1] = '7-00000001', [4] = '7-00000008'},
            },
            weapons = {configId = 'raid', name = 'Weapons', players = {}},
            other = {configId = 'other', name = 'Other', players = {}},
        }
        localDb = {}
        service = Service({listsModule, configs}, {listsModule, lists}, localDb)
    end)

    it("restores the exact saved priorities, configuration, and membership with an undo point", function()
        local checkpoint = assert(service:CreateCheckpoint('raid'))
        configs.raid.name = 'Edited Raid'
        configs.raid.permissions['Player-7-00000001'].bitfield = 1
        configs.raid.alts['7-00000001'][1] = '7-00000007'
        lists.armor.players[1], lists.armor.players[4] = '7-00000008', nil
        lists.armor.equipment[1] = 'INVTYPE_FEET'
        lists.weapons = nil
        lists.extra = {configId = 'raid', name = 'Extra', players = {}}
        local otherConfig, otherList = configs.other, lists.other

        local restored, undo = service:RestoreCheckpoint('raid', checkpoint)
        assert.is_true(restored)
        assert.is_string(undo)
        assert.equals('Raid', configs.raid.name)
        assert.equals(3, configs.raid.permissions['Player-7-00000001'].bitfield)
        assert.same({'7-00000002'}, configs.raid.alts['7-00000001'])
        assert.same({[1] = '7-00000001', [4] = '7-00000008'}, lists.armor.players)
        assert.same({'INVTYPE_CHEST'}, lists.armor.equipment)
        assert.equals('Weapons', lists.weapons.name)
        assert.is_nil(lists.extra)
        assert.equals(otherConfig, configs.other)
        assert.equals(otherList, lists.other)

        assert(service:RestoreCheckpoint('raid', undo))
        assert.equals('Edited Raid', configs.raid.name)
        assert.same({'7-00000008'}, lists.armor.players)
        assert.equals('Extra', lists.extra.name)
        assert.is_nil(lists.weapons)
    end)

    it("restores a deleted configuration from persisted checkpoint history", function()
        assert.equals(listsModule.db.factionrealm.configurationState, listsModule:GetService().configurationState)
        local checkpoint = assert(service:CreateCheckpoint('raid'))
        configs.raid, lists.armor, lists.weapons = nil, nil, nil
        service = Service({listsModule, configs}, {listsModule, lists}, localDb)
        assert.equals(checkpoint, service:GetCheckpoints('raid')[1].id)
        assert(service:RestoreCheckpoint('raid', checkpoint))
        assert.equals('Raid', configs.raid.name)
        assert.equals('7-00000008', lists.armor.players[4])
        assert.equals('raid', lists.weapons.configId)
        local pause = assert(service:GetAutomaticPullPause('raid'))
        service = Service({listsModule, configs}, {listsModule, lists}, localDb)
        assert.equals(pause, service:GetAutomaticPullPause('raid'))
        assert(service:RestoreCheckpoint('raid', checkpoint))
        assert.is_not_equal(pause, service:GetAutomaticPullPause('raid'))
    end)

    it("loads legacy checkpoints and preserves stored copies from the publisher prototype", function()
        local checkpoint = assert(service:CreateCheckpoint('raid'))
        local history = localDb.configurationState.raid.checkpoints
        local snapshot = assert(service:CapturePublishableConfigurationSnapshot('raid'))
        local publisher = {guid = 'Player-7-00000001', publishedSnapshot = snapshot, lastSnapshot = snapshot}
        local saved = {
            checkpoints = {raid = history},
            replication = {Guild = {raid = publisher}},
            configurationState = {raid = {publishers = {Guild = publisher}}},
        }
        configs.raid, lists.armor, lists.weapons = nil, nil, nil

        service = Service({listsModule, configs}, {listsModule, lists}, saved)
        assert.equals(checkpoint, service:GetCheckpoints('raid')[1].id)
        assert.equals(publisher, saved.configurationState.raid.publishers.Guild)
        assert.is_nil(saved.checkpoints)
        assert.equals(publisher, saved.replication.Guild.raid)
        assert(service:RestoreCheckpoint('raid', checkpoint))
        assert.equals(publisher, service:GetConfigurationState('raid').publishers.Guild)
    end)

    it("rejects a corrupted checkpoint before changing any saved rows", function()
        local checkpoint = assert(service:CreateCheckpoint('raid'))
        local record = localDb.configurationState.raid.checkpoints[1]
        record.data = record.data:sub(1, -3)
        configs.raid.name = 'Edited Raid'
        lists.armor.players[4] = nil

        local restored, message = service:RestoreCheckpoint('raid', checkpoint)
        assert.is_nil(restored)
        assert.matches('integrity', message)
        assert.is_nil(service:GetAutomaticPullPause('raid'))
        assert.equals('Edited Raid', configs.raid.name)
        assert.is_nil(lists.armor.players[4])
        assert.equals(1, #service:GetCheckpoints('raid'))
    end)

    it("rejects a checkpoint if one of its list IDs belongs to another configuration", function()
        local checkpoint = assert(service:CreateCheckpoint('raid'))
        lists.weapons.configId = 'other'
        configs.raid.name = 'Edited Raid'
        local restored, message = service:RestoreCheckpoint('raid', checkpoint)
        assert.is_nil(restored)
        assert.matches('already in use', message)
        assert.equals('Edited Raid', configs.raid.name)
        assert.equals('other', lists.weapons.configId)
    end)

    it("keeps the current default if the checkpoint would create a second default", function()
        local checkpoint = assert(service:CreateCheckpoint('raid'))
        configs.raid.default, configs.other.default = false, true
        local restored, message = service:RestoreCheckpoint('raid', checkpoint)
        assert.is_nil(restored)
        assert.matches('already the default', message)
        assert.is_false(configs.raid.default)
        assert.is_true(configs.other.default)
    end)

    it("keeps the five newest checkpoints and returns detached metadata", function()
        local oldest = assert(service:CreateCheckpoint('raid'))
        local newest
        for _ = 1, 5 do
            newest = assert(service:CreateCheckpoint('raid'))
        end
        local history = service:GetCheckpoints('raid')
        assert.equals(5, #history)
        assert.equals(newest, history[1].id)
        history[1].id = 'changed'
        assert.equals(newest, service:GetCheckpoints('raid')[1].id)
        local restored, message = service:RestoreCheckpoint('raid', oldest)
        assert.is_nil(restored)
        assert.matches('not found', message)
    end)
end)
