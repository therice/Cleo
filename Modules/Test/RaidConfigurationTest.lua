local AddOn, C, lists, dataPlane, Config, List, Player, Service, comm
local configId, weaponsId, armorId = 'raid-config', 'weapons', 'armor'
local masterName = 'Mira Birch'
local masterGuid, followerGuid = 'Player-7-00000001', 'Player-7-00000002'

describe('Raid configuration activation', function()
    setup(function()
        local name
        name, AddOn = loadfile('Test/TestSetup.lua')(true, 'RaidConfiguration')
        WoWAPI_SetUnitName('player', 'Nell', 'Ward', followerGuid)
        AddOnLoaded(name, true)
        C = AddOn.Constants
        local models = AddOn.Package('Models.List')
        Config, List, Service = models.Configuration, models.List, models.Service
        Player = AddOn.Package('Models').Player
        lists, dataPlane = AddOn:ListsModule(), AddOn:ListsDataPlaneModule()
        comm = AddOn.Require('Core.Comm').private
    end)

    teardown(function() After() end)

    local service, config, weapons, armor, activation, requests, retry, broadcast
    local originalService, originalActive, originalMaster, stubs

    before_each(function()
        originalService, originalActive, originalMaster = lists:GetService(), lists.activeConfig, AddOn.masterLooter
        service = Service({lists, {}}, {lists, {}})
        lists.listsService, lists.activeConfig = service, nil
        AddOn.masterLooter = Player(masterGuid, masterName, 'WARRIOR')
        stubs = {
            stub(lists, 'ScheduleTimer', function(_, callback)
                retry = callback
                return callback
            end),
            stub(dataPlane, 'Send', function(_, to, command, payload, cid)
                if command == C.Commands.ConfigResourceRequest then
                    assert.equals(AddOn.masterLooter:GetName(), to)
                    requests[#requests + 1] = payload
                elseif command == C.Commands.ConfigBroadcastRequest then
                    broadcast = {to = to, id = payload, cid = cid}
                end
            end),
        }
        requests, retry, broadcast = {}, nil, nil
        config = Config(configId, 'Friday Raid')
        config:GrantPermissions(AddOn.masterLooter, Config.Permissions.Owner)
        weapons, armor = List(configId, weaponsId, 'Weapons'), List(configId, armorId, 'Armor')
        weapons:AddEquipment('INVTYPE_WEAPON')
        armor:AddEquipment('INVTYPE_HEAD')
        activation = {config = config:ToRef(), lists = {weapons:ToRef(), armor:ToRef()}}
    end)

    after_each(function()
        lists:DeactivateConfiguration(config)
        lists.listsService, lists.activeConfig, AddOn.masterLooter = originalService, originalActive, originalMaster
        for _, mock in ipairs(stubs) do mock:revert() end
    end)

    local function Deliver(sender)
        local message = comm:PrepareForSend(C.Commands.ActivateConfig, activation)
        comm:ReceiveComm(C.CommPrefixes.Main, message, C.Channels.Raid, sender)
    end

    local function DeliverResourceReply(request, resource)
        local message = comm:PrepareForSend(C.Commands.ConfigResourceResponse, {
            cid = request.cid, type = request.type, id = request.id, payload = resource:toTable(),
        })
        comm:ReceiveComm(C.CommPrefixes.Lists, message, C.Channels.Whisper, masterName)
    end

    local function DeliverFullCopy(cid, sender)
        local message = comm:PrepareForSend(C.Commands.ConfigBroadcast, {
            config = config:toTable(),
            lists = {[weaponsId] = weapons:toTable(), [armorId] = armor:toTable()},
            cid = cid,
            modifiedAt = activation.listSetModifiedAt and {listSet = activation.listSetModifiedAt},
        })
        comm:ReceiveComm(C.CommPrefixes.Lists, message, C.Channels.Whisper, sender or masterName)
    end

    local function PrepareExtraList()
        service.Configuration:Add(config, false)
        service.List:Add(weapons, false)
        service.List:Add(armor, false)
        local extra = List(configId, 'extra', 'Extra list')
        service.List:Add(extra, false)
        service:SetListSetModifiedAt(configId, 5)
        return extra
    end

    local function AssertMatchesAnnouncement()
        local active = assert(lists:GetActiveConfiguration())
        local verified = active:Verify(activation.config, activation.lists)
        assert.is_true(verified[1].verified)
        local listResults = verified[2]
        assert.is_true(listResults[1][weaponsId].verified)
        assert.is_true(listResults[1][armorId].verified)
        assert.same({}, listResults[2])
        assert.same({}, listResults[3])
    end

    it('requests the advertised configuration and a missing list before the local copy matches', function()
        activation.listSetModifiedAt = 11
        service.Configuration:Add(config, false)
        service.List:Add(weapons, false)
        local stale = service.Configuration:Get(configId)
        stale.name = 'Stale local configuration'
        service.Configuration:Update(stale, 'name', false)

        Deliver(masterName)
        assert.equals(1, #requests)
        assert.equals('Configuration', requests[1].type)
        assert.equals(configId, requests[1].id)

        DeliverResourceReply(requests[1], config)
        requests = {}
        retry()
        assert.equals(1, #requests)
        assert.equals('List', requests[1].type)
        assert.equals(armorId, requests[1].id)
        assert.is_nil(service:GetListSetModifiedAt(configId))

        DeliverResourceReply(requests[1], armor)
        retry()
        AssertMatchesAnnouncement()
        assert.equals(11, service:GetListSetModifiedAt(configId))
    end)

    it('checkpoints an extra local list before applying a matching full raid reply', function()
        local extra = PrepareExtraList()
        activation.listSetModifiedAt = 12

        Deliver(masterName)
        assert.equals(masterName, broadcast.to)
        assert.equals(configId, broadcast.id)
        assert.is_string(broadcast.cid)
        assert.equals(5, service:GetListSetModifiedAt(configId))

        DeliverFullCopy('old-request')
        DeliverFullCopy(broadcast.cid, 'Another Master')
        assert.is_not_nil(service.List:Get(extra.id))
        assert.equals(0, #service:GetCheckpoints(configId))

        local checkpoint = stub(service, 'CreateCheckpoint', function() return nil, 'Checkpoint failed' end)
        finally(function() checkpoint:revert() end)
        DeliverFullCopy(broadcast.cid)
        assert.is_not_nil(service.List:Get(extra.id))
        checkpoint:revert()

        DeliverFullCopy(broadcast.cid)
        assert.is_nil(service.List:Get(extra.id))
        assert.equals(12, service:GetListSetModifiedAt(configId))
        retry()
        AssertMatchesAnnouncement()

        local checkpoints = service:GetCheckpoints(configId)
        assert.equals(1, #checkpoints)
        assert(service:RestoreCheckpoint(configId, checkpoints[1].id))
        assert.equals(extra.name, service.List:Get(extra.id).name)
        assert.equals(5, service:GetListSetModifiedAt(configId))
    end)

    it('checks a legacy full reply against the advertised configuration and list hashes', function()
        local extra = PrepareExtraList()
        Deliver(masterName)
        assert.is_not_nil(broadcast)

        armor.name = 'Earlier raid copy'
        DeliverFullCopy()
        assert.is_not_nil(service.List:Get(extra.id))
        assert.equals(0, #service:GetCheckpoints(configId))

        armor.name = 'Armor'
        DeliverFullCopy()
        assert.is_nil(service.List:Get(extra.id))
        assert.equals(1, #service:GetCheckpoints(configId))
    end)

    it('preserves edits made while waiting for a full raid reply across retries', function()
        local extra = PrepareExtraList()
        Deliver(masterName)
        local requestId = broadcast.cid
        local list = service.List:Get(weaponsId)
        list.name = 'Local edit'
        service.List:Update(list, 'name', false)

        DeliverFullCopy(requestId)
        retry()
        assert.equals(requestId, broadcast.cid)
        DeliverFullCopy(requestId)
        assert.equals('Local edit', service.List:Get(weaponsId).name)
        assert.is_not_nil(service.List:Get(extra.id))
        assert.equals(0, #service:GetCheckpoints(configId))
    end)

    it('ignores current and legacy full raid replies after leaving the group', function()
        local extra = PrepareExtraList()
        local inRaid = true
        local raid = stub(_G, 'IsInRaid', function() return inRaid end)
        local group = stub(_G, 'IsInGroup', function() return inRaid end)
        finally(function()
            raid:revert()
            group:revert()
        end)

        assert.is_false(AddOn:ReplicationModeEnabled())
        Deliver(masterName)
        local requestId = broadcast.cid
        inRaid = false
        WoWAPI_FireEvent('GROUP_LEFT')
        assert.is_false(lists:HasActiveConfiguration())

        local list = service.List:Get(weaponsId)
        list.name = 'Edited after leaving'
        service.List:Update(list, 'name', false)
        DeliverFullCopy(requestId)
        DeliverFullCopy()
        assert.equals('Edited after leaving', service.List:Get(weaponsId).name)
        assert.is_not_nil(service.List:Get(extra.id))
        assert.equals(0, #service:GetCheckpoints(configId))
    end)

    it('ignores a pending full reply and queued retry when the master looter deactivates the configuration', function()
        local extra = PrepareExtraList()
        Deliver(masterName)
        local requestId, queuedRetry = broadcast.cid, assert(retry)

        local deactivate = comm:PrepareForSend(C.Commands.DeactivateConfig, configId)
        comm:ReceiveComm(C.CommPrefixes.Main, deactivate, C.Channels.Raid, 'Another Master')
        assert.is_true(lists:HasActiveConfiguration())
        comm:ReceiveComm(C.CommPrefixes.Main, deactivate, C.Channels.Raid, masterName)
        assert.is_false(lists:HasActiveConfiguration())

        DeliverFullCopy(requestId)
        DeliverFullCopy()
        queuedRetry()
        assert.is_false(lists:HasActiveConfiguration())
        assert.is_not_nil(service.List:Get(extra.id))
        assert.equals(0, #service:GetCheckpoints(configId))
    end)

    it('ignores a pending individual reply from a former master looter', function()
        service.Configuration:Add(config, false)
        service.List:Add(weapons, false)
        Deliver(masterName)
        local request, queuedRetry = assert(requests[1]), assert(retry)
        AddOn.masterLooter = Player('Player-7-00000003', 'New Master', 'WARRIOR')

        DeliverResourceReply(request, armor)
        queuedRetry()
        assert.is_nil(service.List:Get(armorId))
        assert.equals(1, #requests)
    end)

    it('keeps a known date when an older master looter advertises matching lists', function()
        service.Configuration:Add(config, false)
        service.List:Add(weapons, false)
        service.List:Add(armor, false)
        service:SetListSetModifiedAt(configId, 5)

        Deliver(masterName)
        AssertMatchesAnnouncement()
        assert.equals(5, service:GetListSetModifiedAt(configId))
    end)

    it('keeps a removed list out when a matching raid announcement has an older date', function()
        service.Configuration:Add(config, false)
        service.List:Add(armor, false)
        service:SetListSetModifiedAt(configId, 30)
        activation.lists = {armor:ToRef()}
        activation.listSetModifiedAt = 10

        local peer = Service({lists, {}}, {lists, {}})
        peer.Configuration:Add(config, false)
        peer.List:Add(armor, false)
        weapons:NewRevision(20)
        peer.List:Add(weapons, false)
        peer:SetListSetModifiedAt(configId, 20)
        local older = assert(peer:CapturePublishableConfigurationSnapshot(configId))

        Deliver(masterName)
        assert.equals(30, service:GetListSetModifiedAt(configId))
        local saved = assert(service:CaptureConfigurationSnapshot(configId))
        local applied, reason = service:ApplyConfigurationSnapshot(configId, older, saved, true)
        assert.is_nil(applied)
        assert.matches('older than the local copy', reason)
        assert.is_nil(service.List:Get(weaponsId))

        activation.listSetModifiedAt = 40
        Deliver(masterName)
        assert.equals(40, service:GetListSetModifiedAt(configId))
    end)

    it('cancels activation, retries, and individual replies when the group is left', function()
        service.Configuration:Add(config, false)
        service.List:Add(weapons, false)
        Deliver(masterName)
        assert(lists:GetActiveConfiguration())
        local request = assert(requests[1])
        local timer, cancelled = assert(retry), false
        local cancel = stub(AddOn, 'CancelTimer', function(_, handle)
            if handle == timer then cancelled = true end
        end)
        local group = stub(_G, 'IsInGroup', function() return false end)
        local raid = stub(_G, 'IsInRaid', function() return false end)
        finally(function()
            cancel:revert()
            group:revert()
            raid:revert()
        end)

        WoWAPI_FireEvent('GROUP_LEFT')
        assert.is_nil(lists:GetActiveConfiguration())
        assert.is_true(cancelled)

        DeliverResourceReply(request, armor)
        timer()
        assert.is_nil(lists:GetActiveConfiguration())
        assert.is_nil(service.List:Get(armorId))
        assert.equals(1, #requests)
        assert.equals(config.name, service.Configuration:Get(configId).name)
        assert.equals(weapons.name, service.List:Get(weaponsId).name)
    end)

end)
