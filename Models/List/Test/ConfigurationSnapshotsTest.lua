local AddOn, Service, listsModule, sha256

describe("Configuration snapshots", function()
    setup(function()
        local name
        name, AddOn = loadfile("Test/TestSetup.lua")(true, "Models_List_Snapshots")
        AddOnLoaded(name, true)
        Service = AddOn.Package('Models.List').Service
        listsModule = AddOn:ListsModule()
        sha256 = AddOn:GetLibrary('SHA').sha256
    end)

    teardown(function() After() end)

    local service, configs, lists, base, incoming
    before_each(function()
        configs = {
            raid = {name = 'Original raid', default = true, revision = 10, listSetModifiedAt = 9},
            other = {name = 'Unrelated configuration'},
        }
        lists = {
            armor = {name = 'Armor', configId = 'raid', players = {[6] = '7-00000008'}, revision = 10},
            retired = {name = 'Retired', configId = 'raid', players = {}},
            unrelated = {name = 'Unrelated list', configId = 'other', players = {}},
        }
        service = Service({listsModule, configs}, {listsModule, lists})
        base = assert(service:CaptureConfigurationSnapshot('raid'))

        local remote = Service(
            {listsModule, {raid = {
                name = 'Updated raid', default = true, revision = 12, modifiedAt = 11, listSetModifiedAt = 13,
                version = {major = 1, minor = 0, patch = 0},
                permissions = {['Player-7-00000001'] = {bitfield = 3}},
                alts = {['7-00000001'] = {'7-00000002'}},
            }}},
            {listsModule, {
                armor = {
                    name = 'Armor', configId = 'raid', equipment = {'INVTYPE_HEAD'},
                    players = {[1] = '7-00000001', [4] = '7-00000008'},
                },
                weapons = {name = 'Weapons', configId = 'raid', equipment = {18832}, players = {}},
            }}
        )
        incoming = assert(remote:CaptureConfigurationSnapshot('raid'))
    end)

    local function ChangeSnapshot(snapshot, change)
        local ok, content = AddOn:Deserialize(snapshot.data)
        assert.is_true(ok)
        change(content)
        local data = AddOn:Serialize(content)
        return {data = data, hash = sha256(data)}
    end

    it('dates local additions and deletions independently of edits to existing rows', function()
        local now = 20
        local clock = stub(_G, 'GetServerTime', function() return now end)
        finally(function() clock:revert() end)
        local config = service.Configuration:Get('raid')
        local originalRef = config:ToRef()
        local added = AddOn.Package('Models.List').List('raid', 'new-list', 'Extra list')

        service:AddList(added)
        assert.equals(20, service:GetListSetModifiedAt('raid'))
        assert.same(originalRef, service.Configuration:Get('raid'):ToRef())
        assert.is_nil(service.Configuration:Get('raid'):toTable().listSetModifiedAt)

        now = 21
        added.name = 'Renamed list'
        service.List:Update(added, 'name', false)
        config.name = 'Renamed raid'
        service.Configuration:Update(config, 'name', false)
        assert.equals(20, service:GetListSetModifiedAt('raid'))

        now = 22
        service:RemoveList(added)
        assert.equals(22, service:GetListSetModifiedAt('raid'))
        assert.is_nil(lists[added.id])
        now = 23
        service:RemoveList(added)
        assert.equals(22, service:GetListSetModifiedAt('raid'))
    end)

    it('accepts the first settings, list addition, and equipment edits after sharing a new configuration', function()
        local now = 100
        local clock = stub(_G, 'GetServerTime', function() return now end)
        finally(function() clock:revert() end)
        local source = Service({listsModule, {}}, {listsModule, {}})
        local receiver = Service({listsModule, {}}, {listsModule, {}})
        local config = source.Configuration:Create()
        source:AddConfiguration(config)

        local function Pull()
            local baseCopy = assert(receiver:CaptureConfigurationSnapshot(config.id))
            local sourceCopy = assert(source:CapturePublishableConfigurationSnapshot(config.id))
            assert(receiver:ApplyConfigurationSnapshot(config.id, sourceCopy, baseCopy, true))
        end

        Pull()
        assert.equals(100, receiver.Configuration:Get(config.id).modifiedAt)
        assert.equals(100, receiver:GetListSetModifiedAt(config.id))

        now = 101
        config.name = 'Renamed configuration'
        source.Configuration:Update(config, 'name', false)
        local list = source.List:Create(config.id)
        source:AddList(list)
        Pull()
        assert.equals(config.name, receiver.Configuration:Get(config.id).name)
        assert.equals(101, receiver:GetListSetModifiedAt(config.id))
        assert.equals(101, receiver.List:Get(list.id).modifiedAt)

        now = 102
        list:AddEquipment('INVTYPE_HEAD')
        source.List:Update(list, 'equipment', false)
        Pull()
        assert.same({'INVTYPE_HEAD'}, receiver.List:Get(list.id).equipment)
    end)

    it("compares snapshot rows independently of manifest order and DAO lookups", function()
        local reordered = ChangeSnapshot(base, function(content)
            content.listIds[1], content.listIds[2] = content.listIds[2], content.listIds[1]
        end)
        assert.is_true(reordered.hash ~= base.hash)
        assert(service.Configuration:Get('raid'))
        assert(service.List:Get('armor'))
        assert.is_true(service:MatchesConfigurationSnapshot('raid', reordered))
        lists.armor.players[6] = '7-00000009'
        assert.is_false(service:MatchesConfigurationSnapshot('raid', reordered))
    end)

    it('fingerprints saved rows independently of manifest order and includes dates and sparse priorities', function()
        local fingerprint = assert(service:ConfigurationSnapshotFingerprint('raid', incoming))
        local reordered = ChangeSnapshot(incoming, function(content)
            content.listIds[1], content.listIds[2] = content.listIds[2], content.listIds[1]
        end)
        assert.equals(fingerprint, service:ConfigurationSnapshotFingerprint('raid', reordered))

        local changedDate = ChangeSnapshot(incoming, function(content) content.configuration.modifiedAt = 12 end)
        local movedPlayer = ChangeSnapshot(incoming, function(content)
            content.lists.armor.players[5], content.lists.armor.players[4] = content.lists.armor.players[4], nil
        end)
        assert.is_not_equal(fingerprint, service:ConfigurationSnapshotFingerprint('raid', changedDate))
        assert.is_not_equal(fingerprint, service:ConfigurationSnapshotFingerprint('raid', movedPlayer))
    end)

    it("replaces the complete configuration and restores the exact pre-apply rows", function()
        -- Lookups before the reply arrives should leave the captured base equivalent.
        assert(service.Configuration:Get('raid'))
        assert(service.List:Get('armor'))
        local previousConfiguration, previousArmor, previousOther = configs.raid, lists.armor, lists.unrelated

        local applied, undo = service:ApplyConfigurationSnapshot('raid', incoming, base)
        assert.is_true(applied)
        assert.is_string(undo)
        assert.equals('Updated raid', configs.raid.name)
        assert.equals(11, configs.raid.modifiedAt)
        assert.equals(13, service:GetListSetModifiedAt('raid'))
        assert.equals(3, configs.raid.permissions['Player-7-00000001'].bitfield)
        assert.same({'7-00000002'}, configs.raid.alts['7-00000001'])
        assert.same({[1] = '7-00000001', [4] = '7-00000008'}, lists.armor.players)
        assert.same({18832}, lists.weapons.equipment)
        assert.is_nil(lists.retired)
        assert.equals(previousOther, lists.unrelated)

        assert(service:RestoreCheckpoint('raid', undo))
        assert.same(previousConfiguration, configs.raid)
        assert.equals(9, service:GetListSetModifiedAt('raid'))
        assert.same(previousArmor, lists.armor)
        assert.equals('Retired', lists.retired.name)
        assert.is_nil(lists.weapons)
    end)

    it("initializes a missing configuration from a complete snapshot", function()
        configs.raid, lists.armor, lists.retired = nil, nil, nil
        local emptyBase = assert(service:CaptureConfigurationSnapshot('raid'))
        local applied, undo = service:ApplyConfigurationSnapshot('raid', incoming, emptyBase)
        assert.is_true(applied)
        assert.is_nil(undo)
        assert.equals('Updated raid', configs.raid.name)
        assert.equals('Weapons', lists.weapons.name)
        assert.equals(0, #service:GetCheckpoints('raid'))
    end)

    it("treats duplicate delivery as a successful no-op", function()
        assert(service:ApplyConfigurationSnapshot('raid', incoming, base))
        local savedArmor = lists.armor
        local applied, undo = service:ApplyConfigurationSnapshot('raid', incoming, base)
        assert.is_true(applied)
        assert.is_nil(undo)
        assert.equals(savedArmor, lists.armor)
        assert.equals(1, #service:GetCheckpoints('raid'))
    end)

    it('compares a changed list by its modification date', function()
        lists.armor.revision, lists.armor.modifiedAt = 28, 20
        local current = assert(service:CaptureConfigurationSnapshot('raid'))

        for _, date in ipairs({19, 20, false}) do
            local received = ChangeSnapshot(current, function(content)
                content.lists.armor.players[6] = '7-00000009'
                content.lists.armor.revision, content.lists.armor.modifiedAt = 29, date or nil
            end)
            local applied, message = service:ApplyConfigurationSnapshot('raid', received, current, true)
            assert.is_nil(applied)
            assert.matches(date == 19 and 'older than the local copy' or 'newer list', message)
        end
        assert.same({[6] = '7-00000008'}, lists.armor.players)
        assert.equals(0, #service:GetCheckpoints('raid'))

        local received = ChangeSnapshot(current, function(content)
            content.lists.armor.players[6] = '7-00000009'
            content.lists.armor.revision, content.lists.armor.modifiedAt = 21, 21
        end)
        assert(service:ApplyConfigurationSnapshot('raid', received, current, true))
        assert.same({[6] = '7-00000009'}, lists.armor.players)
        assert.equals(1, #service:GetCheckpoints('raid'))
    end)

    it('keeps newer local dates for unchanged lists and list membership on an accepted pull', function()
        configs.raid.modifiedAt = 10
        lists.armor.modifiedAt, lists.armor.revision = 20, 25
        local current = assert(service:CaptureConfigurationSnapshot('raid'))
        local received = ChangeSnapshot(current, function(content)
            content.configuration.name, content.configuration.modifiedAt = 'Renamed raid', 11
            content.configuration.listSetModifiedAt = 8
            content.lists.armor.modifiedAt, content.lists.armor.revision = 5, 5
        end)
        assert(service:ApplyConfigurationSnapshot('raid', received, current, true))
        assert.equals('Renamed raid', configs.raid.name)
        assert.equals(9, configs.raid.listSetModifiedAt)
        assert.equals(20, lists.armor.modifiedAt)
        assert.equals(25, lists.armor.revision)
    end)

    it('keeps a local copy when each side has a newer change', function()
        configs.raid.modifiedAt, lists.armor.modifiedAt = 10, 20
        local current = assert(service:CaptureConfigurationSnapshot('raid'))
        local received = ChangeSnapshot(current, function(content)
            content.configuration.name, content.configuration.modifiedAt = 'Renamed raid', 11
            content.lists.armor.players[6], content.lists.armor.modifiedAt = '7-00000009', 19
        end)
        local applied, message = service:ApplyConfigurationSnapshot('raid', received, current, true)
        assert.is_nil(applied)
        assert.matches('Both copies have newer changes', message)
        assert.equals('Original raid', configs.raid.name)
        assert.same({[6] = '7-00000008'}, lists.armor.players)
        assert.equals(0, #service:GetCheckpoints('raid'))
    end)

    it('uses the date the set of lists changed to order additions and deletions', function()
        for _, date in ipairs({8, 9, false, 10}) do
            local received = ChangeSnapshot(base, function(content)
                content.configuration.modifiedAt = 50
                content.configuration.listSetModifiedAt = date or nil
                content.lists.retired = nil
                content.lists.weapons = {name = 'Weapons', configId = 'raid'}
                content.listIds = {'armor', 'weapons'}
            end)
            local applied, message = service:ApplyConfigurationSnapshot('raid', received, base, true)
            if date == 10 then
                assert.is_true(applied)
                assert.is_nil(lists.retired)
                assert.equals('Weapons', lists.weapons.name)
            else
                assert.is_nil(applied)
                assert.matches(date == 8 and 'older than the local copy' or 'newer set of lists', message)
                assert.is_not_nil(lists.retired)
                assert.is_nil(lists.weapons)
            end
        end
        assert.equals(1, #service:GetCheckpoints('raid'))
    end)

    it('keeps a list whose last edit is as recent as a competing deletion', function()
        lists.retired.modifiedAt = 20
        local current = assert(service:CaptureConfigurationSnapshot('raid'))
        local received = ChangeSnapshot(current, function(content)
            content.configuration.listSetModifiedAt = 20
            content.lists.retired = nil
            content.listIds = {'armor'}
        end)
        local applied, message = service:ApplyConfigurationSnapshot('raid', received, current, true)
        assert.is_nil(applied)
        assert.matches('was edited at or after', message)
        assert.is_not_nil(lists.retired)
        assert.equals(0, #service:GetCheckpoints('raid'))
    end)

    it("keeps checkpoints local when capturing and applying snapshots", function()
        assert(service:CreateCheckpoint('raid'))
        local checkpoint = service:GetCheckpoints('raid')[1].id
        service:SetAutomaticPullPaused('raid', true)
        local pause = assert(service:GetAutomaticPullPause('raid'))

        local snapshot = assert(service:CaptureConfigurationSnapshot('raid'))
        local ok, payload = AddOn:Deserialize(snapshot.data)
        assert.is_true(ok)
        assert.is_nil(payload.configurationState)
        assert.is_nil(payload.configuration.checkpoints)
        assert.is_nil(payload.configuration.automaticPullPause)

        assert(service:ApplyConfigurationSnapshot('raid', incoming, snapshot))
        assert.equals(2, #service:GetCheckpoints('raid'))
        assert.equals(checkpoint, service:GetCheckpoints('raid')[2].id)
        assert.equals(pause, service:GetAutomaticPullPause('raid'))
    end)

    it("preserves local priority and membership edits made after the base was captured", function()
        lists.armor.players[6] = '7-00000009'
        lists.new = {name = 'New local list', configId = 'raid', players = {}}
        local applied, message = service:ApplyConfigurationSnapshot('raid', incoming, base)
        assert.is_nil(applied)
        assert.matches('changed after', message)
        assert.equals('Original raid', configs.raid.name)
        assert.equals('7-00000009', lists.armor.players[6])
        assert.equals('New local list', lists.new.name)
        assert.equals(0, #service:GetCheckpoints('raid'))
    end)

    it("rejects a missing list even if the damaged snapshot has a valid checksum", function()
        local incomplete = ChangeSnapshot(incoming, function(content) content.lists.weapons = nil end)
        local applied, message = service:ApplyConfigurationSnapshot('raid', incomplete, base)
        assert.is_nil(applied)
        assert.matches('manifest', message)
        assert.equals('Original raid', configs.raid.name)
        assert.equals('Retired', lists.retired.name)
        assert.equals(0, #service:GetCheckpoints('raid'))
    end)

    it("rejects malformed priority data before saving anything", function()
        local invalid = ChangeSnapshot(incoming, function(content)
            content.lists.armor.players[0] = '7-00000001'
        end)
        local applied, message = service:ApplyConfigurationSnapshot('raid', invalid, base)
        assert.is_nil(applied)
        assert.matches('Invalid list', message)
        assert.same({[6] = '7-00000008'}, lists.armor.players)
        assert.equals(0, #service:GetCheckpoints('raid'))
    end)

    it("rejects a published snapshot assigning the same custom item to different lists", function()
        local duplicate = ChangeSnapshot(incoming, function(content)
            content.lists.armor.equipment = {'18832'}
        end)
        local applied, message = service:ApplyConfigurationSnapshot('raid', duplicate, base)
        assert.is_nil(applied)
        assert.matches('Equipment 18832 is assigned to both', message)
        assert.equals('Original raid', configs.raid.name)
        assert.equals(0, #service:GetCheckpoints('raid'))
    end)

    it("recognizes equivalent equipment slots when checking a publication", function()
        lists.armor.equipment = {'INVTYPE_CHEST'}
        lists.retired.equipment = {'INVTYPE_ROBE'}
        local snapshot, message = service:CapturePublishableConfigurationSnapshot('raid')
        assert.is_nil(snapshot)
        assert.matches('Equipment INVTYPE_CHEST is assigned to both', message)
    end)

    it("can replace a local duplicate assignment using a clean publication", function()
        lists.armor.equipment, lists.retired.equipment = {'INVTYPE_HEAD'}, {'INVTYPE_HEAD'}
        local localBase = assert(service:CaptureConfigurationSnapshot('raid'))
        assert(service:ApplyConfigurationSnapshot('raid', incoming, localBase))
        assert.same({'INVTYPE_HEAD'}, lists.armor.equipment)
        assert.is_nil(lists.retired)
        assert.equals(1, #service:GetCheckpoints('raid'))
    end)

    it("rejects a snapshot that would replace another configuration's list ID", function()
        local collision = ChangeSnapshot(incoming, function(content)
            content.lists.unrelated = {configId = 'raid', name = 'Collision'}
            table.insert(content.listIds, 'unrelated')
        end)
        local applied, message = service:ApplyConfigurationSnapshot('raid', collision, base)
        assert.is_nil(applied)
        assert.matches('already in use', message)
        assert.equals('other', lists.unrelated.configId)
        assert.equals('Original raid', configs.raid.name)
        assert.equals(0, #service:GetCheckpoints('raid'))
    end)

    it("keeps the current rows if creating the recovery checkpoint fails", function()
        local serialize = stub(AddOn, 'Serialize', function() error('checkpoint write failure') end)
        finally(function() serialize:revert() end)
        local applied, message = service:ApplyConfigurationSnapshot('raid', incoming, base)
        assert.is_nil(applied)
        assert.matches('serialize configuration checkpoint', message)
        assert.equals('Original raid', configs.raid.name)
        assert.equals('Retired', lists.retired.name)
        assert.is_nil(lists.weapons)
        assert.equals(0, #service:GetCheckpoints('raid'))
    end)
end)
