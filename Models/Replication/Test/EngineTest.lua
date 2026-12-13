local AddOn, C, guildStorage, replication, lists, comm, Service, Player
local requestCommand, snapshotCommand, discoveryRequest, discoveryOffer
local protocolVersion = 7
local guildName, configId = 'Snapshot Guild', 'raid'
local remoteName, followerName, otherName = 'Mira Birch', 'Nell Ward', 'Mira Ash'
local remoteGuid, followerGuid, otherGuid = 'Player-7-00000001', 'Player-7-00000002', 'Player-7-00000003'

describe('Guild replication protocol', function()
    setup(function()
        local name
        name, AddOn = loadfile('Test/TestSetup.lua')(true, 'ReplicationEngine')
        WoWAPI_SetUnitName('player', 'Nell', 'Ward', followerGuid)
        AddOnLoaded(name, true)
        C = AddOn.Constants
        requestCommand, snapshotCommand = C.Commands.ReplicationSnapshotRequest, C.Commands.ReplicationSnapshotResponse
        discoveryRequest, discoveryOffer = C.Commands.ReplicationDiscoveryRequest, C.Commands.ReplicationDiscoveryOffer
        guildStorage = AddOn:GetLibrary('GuildStorage')
        replication = AddOn.Require('Models.Replication.Engine')
        lists = AddOn:ListsModule()
        comm = AddOn.Require('Core.Comm').private
        Service = AddOn.Package('Models.List').Service
        Player = AddOn.Package('Models').Player
        assert.is_false(replication:IsRunning())
    end)

    teardown(function() After() end)

    local active, guild, now, sent, transmissions, remote, follower, members
    local inParty, inRaid
    local automaticTimer, automaticDelay
    local oldPlayer, oldGroup, roster, oldMembers, stubs

    local function Client(guid, name, configurationName)
        local configs = {raid = {name = configurationName, revision = 3}}
        local listRows = {armor = {name = 'Armor', configId = configId, players = {[1] = '7-00000003'}}}
        local localDb = {}
        return {
            player = Player(guid, name, 'WARRIOR'),
            configs = configs,
            listRows = listRows,
            service = Service({lists, configs}, {lists, listRows}, localDb),
            localDb = localDb,
        }
    end

    local function UseClient(client)
        active = client
        AddOn.player = client.player
        local first, surname = client.player.name:match('^(%S+) (.+)$')
        WoWAPI_SetUnitName('player', first, surname, client.player.guid)
    end

    before_each(function()
        oldPlayer, oldGroup = AddOn.player, AddOn.group
        roster, oldMembers = guildStorage:GetMembers(), {}
        members = {
            [remoteName] = {name = remoteName, guid = remoteGuid},
            [followerName] = {name = followerName, guid = followerGuid},
            [otherName] = {name = otherName, guid = otherGuid},
        }
        for name, member in pairs(members) do
            oldMembers[name], roster[name] = roster[name], member
        end
        guild, now, sent, transmissions = guildName, 1, {}, {}
        inParty, inRaid = false, false
        automaticTimer, automaticDelay = nil, nil
        WoWAPI_SetUnitName('raid1', 'Nell', 'Ward', followerGuid)
        WoWAPI_SetUnitName('raid2', 'Mira', 'Birch', remoteGuid)
        WoWAPI_SetUnitName('party1', 'Mira', 'Birch', remoteGuid)
        stubs = {
            stub(_G, 'RegionalUniqueNamesEnabled', function() return true end),
            stub(_G, 'IsInGuild', function() return true end),
            stub(_G, 'IsInGroup', function() return inParty or inRaid end),
            stub(_G, 'IsInRaid', function() return inRaid end),
            stub(_G, 'GetNumGroupMembers', function() return (inParty or inRaid) and 2 or 0 end),
            stub(_G, 'GetTime', function() return now end),
            stub(guildStorage, 'GetGuildName', function() return guild end),
            stub(guildStorage, 'IsStateCurrent', function() return true end),
            stub(lists, 'GetService', function() return active.service end),
            stub(AddOn, 'ScheduleRepeatingTimer', function(_, callback, delay)
                automaticTimer, automaticDelay = callback, delay
                return callback
            end),
            stub(comm.AceComm, 'SendCommMessage', function(_, prefix, message, channel, target, priority)
                local ok, command, args = comm:ProcessReceived(message)
                assert.is_true(ok)
                local packet = {prefix = prefix, channel = channel, target = target, priority = priority, payload = args[1]}
                sent[command] = packet
                transmissions[command] = transmissions[command] or {}
                table.insert(transmissions[command], packet)
            end),
        }
        remote = Client(remoteGuid, remoteName, 'Remote configuration')
        follower = Client(followerGuid, followerName, 'Local configuration')
        UseClient(follower)
        __WOW_Input('/cleo rm')
        assert.is_true(replication:IsRunning())
    end)

    after_each(function()
        if AddOn:ReplicationModeEnabled() then __WOW_Input('/cleo rm') end
        AddOn.player, AddOn.group = oldPlayer, oldGroup
        WoWAPI_SetUnitName('player', 'Nell', 'Ward', followerGuid)
        WoWAPI_SetUnitName('raid1')
        WoWAPI_SetUnitName('raid2')
        WoWAPI_SetUnitName('party1')
        for name in pairs(members) do roster[name] = oldMembers[name] end
        for _, mock in ipairs(stubs) do mock:revert() end
    end)

    local function Deliver(command, payload, sender, prefix, channel)
        comm:ReceiveComm(prefix or C.CommPrefixes.Replication, comm:PrepareForSend(command, payload),
            channel or C.Channels.Whisper, sender)
    end

    local function AssertUnchanged()
        assert.equals('Local configuration', follower.configs.raid.name)
        assert.equals(0, #follower.service:GetCheckpoints(configId))
    end

    local function CaptureMessages()
        local messages = {}
        local capture = stub(AddOn, 'Print', function(_, message) messages[#messages + 1] = message end)
        finally(function() capture:revert() end)
        return function() return table.concat(messages, '\n') end
    end

    local function SetOwners(client, ...)
        local ownerFlag = AddOn.Package('Models.List').Configuration.Permissions.Owner
        local permissions = {}
        for _, owner in ipairs({...}) do
            permissions[owner] = {bitfield = ownerFlag}
        end
        client.configs.raid.permissions = permissions
    end

    local function CaptureDiscoveryTimer()
        local timer
        local cancelled, delays = {}, {}
        local schedule = stub(AddOn, 'ScheduleTimer', function(_, callback, delay)
            timer = callback
            delays[callback] = delay
            return callback
        end)
        local cancel = stub(AddOn, 'CancelTimer', function(_, handle)
            if handle then cancelled[handle] = true end
        end)
        finally(function()
            schedule:revert()
            cancel:revert()
        end)
        return function() return timer end, cancelled, delays
    end

    local function CaptureAutomaticTimer()
        assert.is_function(automaticTimer)
        assert.is_true(automaticDelay >= 90 and automaticDelay <= 120)
        return function() return automaticTimer end
    end

    local function OfferCopies(timer, ...)
        local request = sent[discoveryRequest].payload
        for _, client in ipairs({...}) do
            UseClient(client)
            sent[discoveryOffer] = nil
            Deliver(discoveryRequest, request, followerName, nil, C.Channels.Guild)
            local offer = assert(sent[discoveryOffer])
            UseClient(follower)
            Deliver(discoveryOffer, offer.payload, client.player.name)
        end
        timer()()
        return transmissions[requestCommand]
    end

    local function ServeCopy(client, request)
        UseClient(client)
        sent[snapshotCommand] = nil
        Deliver(requestCommand, request.payload, followerName)
        UseClient(follower)
        return assert(sent[snapshotCommand])
    end

    local function PullOfferedCopies(timer, ...)
        local clients = {}
        for _, client in ipairs({...}) do clients[client.player.name] = client end
        local applied, result, current
        assert(replication:PullFromGuild(configId, function(ok, message, same)
            applied, result, current = ok, message, same
        end))
        local first = #(transmissions[requestCommand] or {}) + 1
        local requests = OfferCopies(timer, ...)
        for index = first, #requests do
            local request = requests[index]
            Deliver(snapshotCommand, ServeCopy(clients[request.target], request).payload, request.target)
        end
        return applied, result, current
    end

    it('discovers a saved copy held by a read-only guildmate', function()
        local messages = CaptureMessages()
        local timer = CaptureDiscoveryTimer()
        SetOwners(remote, otherGuid)
        __WOW_Input('/cleo replication discover "Local configuration"')
        assert.matches('Looking for guildmates', messages(), 1, true)
        local request = sent[discoveryRequest]
        assert.equals(C.CommPrefixes.Replication, request.prefix)
        assert.equals(C.Channels.Guild, request.channel)
        assert.equals(protocolVersion, request.payload.version)
        assert.equals(configId, request.payload.configId)

        Deliver(discoveryRequest, request.payload, followerName, nil, C.Channels.Guild)
        assert.is_nil(sent[discoveryOffer])
        UseClient(remote)
        Deliver(discoveryRequest, request.payload, followerName, nil, C.Channels.Guild)
        local offer = sent[discoveryOffer]
        assert.equals(C.CommPrefixes.Replication, offer.prefix)
        assert.equals(C.Channels.Whisper, offer.channel)
        assert.equals(followerName, offer.target)
        assert.equals(request.payload.cid, offer.payload.cid)
        assert.equals(configId, offer.payload.configId)
        assert.equals(protocolVersion, offer.payload.version)
        assert.equals(64, #offer.payload.fingerprint)
        assert.is_nil(offer.payload.snapshot)
        assert.is_nil(remote.service:GetConfigurationState(configId))

        UseClient(follower)
        Deliver(discoveryOffer, offer.payload, remoteName)
        Deliver(discoveryOffer, offer.payload, 'mira birch-Realm1')
        timer()()
        assert.matches('Guildmates with a saved copy of Local configuration include Mira Birch.', messages(), 1, true)
        AssertUnchanged()
        assert.is_nil(follower.service:GetConfigurationState(configId))
    end)

    it('responds only to matching guild requests when a valid saved copy is available outside a raid', function()
        UseClient(remote)
        local request = {version = protocolVersion, configId = configId, cid = '01234567-1234-1234-1234-012345678901'}
        Deliver(discoveryRequest, request, followerName)
        Deliver(discoveryRequest, request, 'Outside Guild', nil, C.Channels.Guild)
        Deliver(discoveryRequest, request, followerName, C.CommPrefixes.Lists, C.Channels.Guild)
        request.version = protocolVersion - 1
        Deliver(discoveryRequest, request, followerName, nil, C.Channels.Guild)
        request.version, request.configId = protocolVersion, 'unknown-config'
        Deliver(discoveryRequest, request, followerName, nil, C.Channels.Guild)
        request.configId = configId
        inRaid = true
        Deliver(discoveryRequest, request, followerName, nil, C.Channels.Guild)
        inRaid = false
        remote.listRows.armor.players[0] = '7-00000001'
        Deliver(discoveryRequest, request, followerName, nil, C.Channels.Guild)
        assert.is_nil(sent[discoveryOffer])

        remote.listRows.armor.players[0] = nil
        Deliver(discoveryRequest, request, followerName, nil, C.Channels.Guild)
        assert.equals(followerName, sent[discoveryOffer].target)
    end)

    it('rejects unrelated offers, keeps each guildmate once, and ignores late replies', function()
        local timer = CaptureDiscoveryTimer()
        local peers
        assert(replication:Discover(configId, function(found) peers = found end))
        local requested, reason = replication:Discover(configId, function() end)
        assert.is_nil(requested)
        assert.matches('already in progress', reason)

        local offer = sent[discoveryRequest].payload
        offer.fingerprint = string.rep('a', 64)
        Deliver(discoveryOffer, offer, otherName, nil, C.Channels.Guild)
        Deliver(discoveryOffer, offer, 'Outside Guild')
        Deliver(discoveryOffer, offer, followerName)
        local cid = offer.cid
        offer.cid = '01234567-1234-1234-1234-012345678901'
        Deliver(discoveryOffer, offer, otherName)
        offer.cid, offer.configId = cid, 'other-config'
        Deliver(discoveryOffer, offer, otherName)
        offer.configId, offer.version = configId, protocolVersion - 1
        Deliver(discoveryOffer, offer, otherName)
        offer.version = protocolVersion
        Deliver(discoveryOffer, offer, remoteName)
        Deliver(discoveryOffer, offer, 'mira birch-Realm1')
        now = now + 20
        Deliver(discoveryOffer, offer, otherName)

        timer()()
        assert.same({[remoteGuid] = {name = remoteName, fingerprint = offer.fingerprint}}, peers)
        AssertUnchanged()
    end)

    it('reports discovery completion when no guildmate offers the requested configuration', function()
        local messages = CaptureMessages()
        local timer = CaptureDiscoveryTimer()
        local id = '01234567-1234-1234-1234-012345678901'
        __WOW_Input('/cleo replication discover ' .. id)
        assert.equals(id, sent[discoveryRequest].payload.configId)
        timer()()
        assert.matches('No guildmate offered a saved copy of ' .. id, messages(), 1, true)
    end)

    it('cancels guild discovery on joining a raid and ignores its queued callbacks', function()
        local timer, cancelled = CaptureDiscoveryTimer()
        local peers, message, completions
        completions = 0
        assert(replication:Discover(configId, function(found, reason)
            peers, message = found, reason
            completions = completions + 1
        end))
        local offer = sent[discoveryRequest].payload
        local timeout = timer()
        inRaid = true
        WoWAPI_FireEvent('GROUP_ROSTER_UPDATE')
        assert.is_true(cancelled[timeout])
        assert.equals('Guild discovery stopped', message)
        Deliver(discoveryOffer, offer, remoteName)
        timeout()
        assert.is_nil(peers)
        assert.equals(1, completions)
        assert.is_nil(replication:Discover(configId, function() end))
    end)

    it('pulls one identical copy from guild relays and saves an undo checkpoint', function()
        local messages = CaptureMessages()
        local timer = CaptureDiscoveryTimer()
        local relay = Client(otherGuid, otherName, 'Latest Guild Copy')
        remote.configs.raid.name = relay.configs.raid.name
        follower.configs.raid.modifiedAt, remote.configs.raid.modifiedAt, relay.configs.raid.modifiedAt = 10, 20, 20
        SetOwners(remote, followerGuid)
        SetOwners(relay, followerGuid)
        SetOwners(follower, followerGuid)

        __WOW_Input('/cleo replication pull "Local configuration"')
        __WOW_Input('/cleo replication status raid')
        assert.matches('Waiting for guild copies.', messages(), 1, true)
        local requests = OfferCopies(timer, remote, relay)
        assert.equals(1, #requests)
        assert.equals(otherName, requests[1].target)
        local reply = ServeCopy(relay, requests[1])
        assert.equals('BULK', reply.priority)
        assert.equals(followerName, reply.target)
        Deliver(snapshotCommand, reply.payload, remoteName)
        AssertUnchanged()
        Deliver(snapshotCommand, reply.payload, otherName)

        assert.equals('Latest Guild Copy', follower.configs.raid.name)
        assert.matches('Snapshot received for Local configuration.', messages(), 1, true)
        local checkpoint = follower.service:GetCheckpoints(configId)[1].id
        assert(follower.service:RestoreCheckpoint(configId, checkpoint))
        assert.equals('Local configuration', follower.configs.raid.name)
    end)

    it('waits for distinct copies and applies the one that is newer than all others', function()
        local timer = CaptureDiscoveryTimer()
        local relay = Client(otherGuid, otherName, 'Newest Copy')
        follower.configs.raid.modifiedAt, remote.configs.raid.modifiedAt, relay.configs.raid.modifiedAt = 10, 20, 30
        local result
        assert(replication:PullFromGuild(configId, function(applied) result = applied end))
        local requests = OfferCopies(timer, remote, relay)
        assert.equals(2, #requests)
        local earlier = requests[1].target == remoteName and requests[1] or requests[2]
        local latest = requests[1].target == otherName and requests[1] or requests[2]

        Deliver(snapshotCommand, ServeCopy(remote, earlier).payload, remoteName)
        AssertUnchanged()
        assert.is_nil(result)
        Deliver(snapshotCommand, ServeCopy(relay, latest).payload, otherName)
        assert.is_true(result)
        assert.equals('Newest Copy', follower.configs.raid.name)
        assert.equals(1, #follower.service:GetCheckpoints(configId))
    end)

    it('learns dates from matching copies before accepting later changes', function()
        local timer = CaptureDiscoveryTimer()
        local config, armor = follower.configs.raid, follower.listRows.armor
        local relay = Client(otherGuid, otherName, config.name)
        remote.configs.raid.name = config.name
        config.revision, config.listSetModifiedAt = 20, 8
        remote.configs.raid.revision, remote.configs.raid.modifiedAt, remote.configs.raid.listSetModifiedAt = 30, 5, 9
        relay.configs.raid.modifiedAt, relay.configs.raid.listSetModifiedAt = 3, 7
        remote.listRows.armor.revision, remote.listRows.armor.modifiedAt = 4, 4
        relay.listRows.armor.revision, relay.listRows.armor.modifiedAt = 6, 6

        local function Pull(...)
            local applied, reason, current
            assert(replication:PullFromGuild(configId, function(ok, message, same)
                applied, reason, current = ok, message, same
            end))
            local first = #(transmissions[requestCommand] or {}) + 1
            local requests = OfferCopies(timer, ...)
            for index = first, #requests do
                local request = requests[index]
                local client = request.target == remoteName and remote or relay
                Deliver(snapshotCommand, ServeCopy(client, request).payload, client.player.name)
            end
            assert.is_true(applied, reason)
            return current
        end

        assert.is_true(Pull(remote, relay))
        assert.equals(5, config.modifiedAt)
        assert.equals(20, config.revision)
        assert.equals(9, config.listSetModifiedAt)
        assert.equals(6, armor.modifiedAt)
        assert.equals(6, armor.revision)
        assert.equals('7-00000003', armor.players[1])
        assert.equals(config, follower.configs.raid)
        assert.equals(armor, follower.listRows.armor)
        assert.equals(0, #follower.service:GetCheckpoints(configId))

        remote.listRows.armor.players[1] = '7-00000001'
        remote.listRows.armor.revision, remote.listRows.armor.modifiedAt = 7, 7
        assert.is_nil(Pull(remote))
        assert.equals('7-00000001', follower.listRows.armor.players[1])
        assert.equals(1, #follower.service:GetCheckpoints(configId))
    end)

    it('does not let an intermediate edit overwrite a previously accepted copy', function()
        local timer = CaptureDiscoveryTimer()
        local relay = Client(otherGuid, otherName, remote.configs.raid.name)
        follower.configs.raid.modifiedAt = 3
        follower.listRows.armor.modifiedAt = 3
        remote.configs.raid.revision, remote.configs.raid.modifiedAt = 10, 10
        remote.listRows.armor.revision, remote.listRows.armor.modifiedAt = 20, 20
        remote.listRows.armor.players[1] = '7-00000001'
        relay.configs.raid.revision, relay.configs.raid.modifiedAt = 20, 20
        relay.listRows.armor.revision, relay.listRows.armor.modifiedAt = 10, 10
        relay.listRows.armor.players[1] = '7-00000001'

        local applied, result = PullOfferedCopies(timer, remote, relay)
        assert.is_true(applied, result)
        local configDate = follower.configs.raid.modifiedAt
        local listDate = follower.listRows.armor.modifiedAt
        if configDate <= listDate then
            remote.configs.raid.name = 'Intermediate configuration'
            remote.configs.raid.revision, remote.configs.raid.modifiedAt = 15, 15
        else
            remote.listRows.armor.players[1] = '7-00000002'
            remote.listRows.armor.revision, remote.listRows.armor.modifiedAt = 15, 15
        end

        local _, _, current = PullOfferedCopies(timer, remote)
        assert.equals('Remote configuration', follower.configs.raid.name)
        assert.equals('7-00000001', follower.listRows.armor.players[1])
        assert.is_true(current)
        assert.equals(20, follower.configs.raid.modifiedAt)
        assert.equals(20, follower.listRows.armor.modifiedAt)
    end)

    it('uses complementary dates from two identical newer guild copies', function()
        local timer = CaptureDiscoveryTimer()
        local relay = Client(otherGuid, otherName, remote.configs.raid.name)
        follower.configs.raid.modifiedAt = 3
        follower.listRows.armor.modifiedAt = 3
        remote.configs.raid.revision, remote.configs.raid.modifiedAt = 4, 4
        remote.listRows.armor.players[1] = '7-00000001'
        relay.listRows.armor.revision, relay.listRows.armor.modifiedAt = 4, 4
        relay.listRows.armor.players[1] = '7-00000001'

        local applied, result = PullOfferedCopies(timer, remote, relay)
        assert.is_true(applied, result)
        assert.equals('Remote configuration', follower.configs.raid.name)
        assert.equals('7-00000001', follower.listRows.armor.players[1])
    end)

    it('keeps newer dates for unchanged records from an older complete copy', function()
        local timer = CaptureDiscoveryTimer()
        local relay = Client(otherGuid, otherName, follower.configs.raid.name)
        follower.configs.raid.modifiedAt, relay.configs.raid.modifiedAt = 3, 3
        follower.listRows.armor.modifiedAt = 3
        remote.configs.raid.revision, remote.configs.raid.modifiedAt = 20, 20
        remote.listRows.armor.revision, remote.listRows.armor.modifiedAt = 10, 10
        relay.listRows.armor.revision, relay.listRows.armor.modifiedAt = 20, 20
        remote.listRows.armor.players[1], relay.listRows.armor.players[1] = '7-00000001', '7-00000001'

        local applied, result = PullOfferedCopies(timer, remote, relay)
        assert.is_true(applied, result)
        assert.equals('Remote configuration', follower.configs.raid.name)
        assert.equals('7-00000001', follower.listRows.armor.players[1])
        assert.equals(20, follower.listRows.armor.modifiedAt)
    end)

    it('discards dates from a previously matching copy if local contents changed during the pull', function()
        local timer = CaptureDiscoveryTimer()
        remote.configs.raid.name = follower.configs.raid.name
        remote.configs.raid.modifiedAt = 3
        local message
        assert(replication:PullFromGuild(configId, function(_, reason) message = reason end))
        local requests = OfferCopies(timer, remote)
        follower.listRows.armor.players[1] = '7-00000002'
        Deliver(snapshotCommand, ServeCopy(remote, requests[1]).payload, remoteName)

        assert.matches('changed after the snapshot request', message)
        assert.is_nil(follower.configs.raid.modifiedAt)
        assert.equals('7-00000002', follower.listRows.armor.players[1])
        assert.equals(0, #follower.service:GetCheckpoints(configId))
    end)

    it('uses dates from a matching guild copy to order a newer edit in the same pull', function()
        local timer = CaptureDiscoveryTimer()
        local relay = Client(otherGuid, otherName, follower.configs.raid.name)
        remote.configs.raid.name = follower.configs.raid.name
        relay.configs.raid.modifiedAt, relay.configs.raid.listSetModifiedAt = 3, 3
        relay.listRows.armor.revision, relay.listRows.armor.modifiedAt = 3, 3
        remote.listRows.armor.revision, remote.listRows.armor.modifiedAt = 4, 4
        remote.listRows.armor.players[1] = '7-00000001'

        local applied, checkpoint
        assert(replication:PullFromGuild(configId, function(ok, result) applied, checkpoint = ok, result end))
        local requests = OfferCopies(timer, relay, remote)
        assert.equals(2, #requests)
        for _, request in ipairs(requests) do
            local client = request.target == remoteName and remote or relay
            Deliver(snapshotCommand, ServeCopy(client, request).payload, client.player.name)
        end

        assert.is_true(applied, checkpoint)
        assert.equals('7-00000001', follower.listRows.armor.players[1])
        assert.equals(3, follower.configs.raid.modifiedAt)
        assert.equals(3, follower.configs.raid.listSetModifiedAt)
        assert.equals(1, #follower.service:GetCheckpoints(configId))
        assert(follower.service:RestoreCheckpoint(configId, checkpoint))
        assert.equals('7-00000003', follower.listRows.armor.players[1])
        assert.is_nil(follower.listRows.armor.modifiedAt)
    end)

    it('tries another relay immediately when the requested copy is no longer available', function()
        local timer, cancelled = CaptureDiscoveryTimer()
        local relay = Client(otherGuid, otherName, remote.configs.raid.name)
        follower.configs.raid.modifiedAt, remote.configs.raid.modifiedAt, relay.configs.raid.modifiedAt = 10, 20, 20
        local applied
        assert(replication:PullFromGuild(configId, function(result) applied = result end))
        local requests = OfferCopies(timer, remote, relay)
        assert.equals(1, #requests)
        assert.equals(otherName, requests[1].target)
        local retry = timer()
        relay.configs.raid.name = 'Edited after offering the copy'
        local unavailable = ServeCopy(relay, requests[1]).payload
        assert.is_nil(unavailable.snapshot)
        Deliver(snapshotCommand, unavailable, otherName)
        AssertUnchanged()
        assert.is_true(cancelled[retry])
        retry()
        assert.equals(2, #requests)
        assert.equals(remoteName, requests[2].target)
        assert.equals(requests[1].payload.fingerprint, requests[2].payload.fingerprint)
        assert.equals(requests[1].payload.cid, requests[2].payload.cid)

        Deliver(snapshotCommand, ServeCopy(remote, requests[2]).payload, remoteName)
        assert.is_true(applied)
        assert.equals('Remote configuration', follower.configs.raid.name)
        assert.equals(1, #follower.service:GetCheckpoints(configId))
    end)

    it('tries a backup for a slow relay and still accepts a verified late reply', function()
        local timer, _, delays = CaptureDiscoveryTimer()
        local relay = Client(otherGuid, otherName, remote.configs.raid.name)
        follower.configs.raid.modifiedAt, remote.configs.raid.modifiedAt, relay.configs.raid.modifiedAt = 10, 20, 20
        local applied
        assert(replication:PullFromGuild(configId, function(result) applied = result end))
        local requests = OfferCopies(timer, remote, relay)
        local lateReply = ServeCopy(relay, requests[1]).payload
        local retry = timer()

        now = now + delays[retry]
        retry()
        assert.equals(2, #requests)
        assert.equals(remoteName, requests[2].target)
        AssertUnchanged()
        Deliver(snapshotCommand, lateReply, otherName)
        assert.is_true(applied)
        assert.equals('Remote configuration', follower.configs.raid.name)
        Deliver(snapshotCommand, ServeCopy(remote, requests[2]).payload, remoteName)
        assert.equals(1, #follower.service:GetCheckpoints(configId))
    end)

    it('preserves local data when all relays for a distinct copy are unavailable', function()
        local timer = CaptureDiscoveryTimer()
        local relay = Client(otherGuid, otherName, remote.configs.raid.name)
        follower.configs.raid.modifiedAt, remote.configs.raid.modifiedAt, relay.configs.raid.modifiedAt = 10, 20, 20
        local message
        assert(replication:PullFromGuild(configId, function(_, reason) message = reason end))
        local requests = OfferCopies(timer, remote, relay)
        relay.configs.raid.name, remote.configs.raid.name = 'First new copy', 'Second new copy'

        Deliver(snapshotCommand, ServeCopy(relay, requests[1]).payload, otherName)
        assert.is_nil(message)
        Deliver(snapshotCommand, ServeCopy(remote, requests[2]).payload, remoteName)
        assert.matches('offered copy is no longer available', message)
        AssertUnchanged()
    end)

    it('cancels queued relay retries on joining a raid', function()
        local timer, cancelled = CaptureDiscoveryTimer()
        local relay = Client(otherGuid, otherName, remote.configs.raid.name)
        follower.configs.raid.modifiedAt, remote.configs.raid.modifiedAt, relay.configs.raid.modifiedAt = 10, 20, 20
        local message
        assert(replication:PullFromGuild(configId, function(_, reason) message = reason end))
        local requests = OfferCopies(timer, remote, relay)
        local retry = timer()

        inRaid = true
        WoWAPI_FireEvent('GROUP_ROSTER_UPDATE')
        assert.is_true(cancelled[retry])
        assert.equals('Guild pull stopped', message)
        retry()
        assert.equals(1, #requests)
        AssertUnchanged()
    end)

    it('keeps local data when different relays have conflicting newer changes', function()
        local timer = CaptureDiscoveryTimer()
        local relay = Client(otherGuid, otherName, 'Other Copy')
        follower.configs.raid.modifiedAt, remote.configs.raid.modifiedAt, relay.configs.raid.modifiedAt = 10, 30, 20
        follower.listRows.armor.modifiedAt, remote.listRows.armor.modifiedAt, relay.listRows.armor.modifiedAt = 10, 20, 30
        remote.listRows.armor.players[1], relay.listRows.armor.players[1] = '7-00000001', '7-00000002'
        local message
        assert(replication:PullFromGuild(configId, function(_, reason) message = reason end))
        local requests = OfferCopies(timer, remote, relay)
        for _, request in ipairs(requests) do
            local client = request.target == remoteName and remote or relay
            Deliver(snapshotCommand, ServeCopy(client, request).payload, client.player.name)
        end

        assert.matches('Guild copies disagree', message)
        AssertUnchanged()
        assert.equals('7-00000003', follower.listRows.armor.players[1])
    end)

    it('rejects a changed offer or a saved edit made while the pull was pending', function()
        local timer = CaptureDiscoveryTimer()
        follower.configs.raid.modifiedAt, remote.configs.raid.modifiedAt = 10, 20
        local message
        local function CaptureResult(_, reason) message = reason end

        assert(replication:PullFromGuild(configId, CaptureResult))
        local requests = OfferCopies(timer, remote)
        local reply = ServeCopy(remote, requests[1])
        remote.configs.raid.name = 'Changed After Offer'
        reply.payload.snapshot = assert(remote.service:CapturePublishableConfigurationSnapshot(configId))
        Deliver(snapshotCommand, reply.payload, remoteName)
        assert.matches('did not match their offer', message)
        AssertUnchanged()

        assert(replication:PullFromGuild(configId, CaptureResult))
        OfferCopies(timer, remote)
        local request = assert(sent[requestCommand])
        follower.listRows.armor.players[1] = '7-00000002'
        Deliver(snapshotCommand, ServeCopy(remote, request).payload, remoteName)
        assert.matches('changed after the snapshot request', message)
        AssertUnchanged()
        assert.equals('7-00000002', follower.listRows.armor.players[1])
    end)

    it('pulls a previously unknown configuration by ID from a guildmate', function()
        local timer = CaptureDiscoveryTimer()
        local id = '12345678-1234-1234-1234-123456789ABC'
        remote.configs[id] = {name = 'Imported Raid'}
        __WOW_Input('/cleo replication pull ' .. id)
        local requests = OfferCopies(timer, remote)
        assert.equals(id, requests[1].payload.configId)
        Deliver(snapshotCommand, ServeCopy(remote, requests[1]).payload, remoteName)
        assert.equals('Imported Raid', follower.configs[id].name)
        assert.equals(0, #follower.service:GetCheckpoints(id))
    end)

    it('preserves unsaved priority edits made before or during a guild pull', function()
        local timer = CaptureDiscoveryTimer()
        local original = lists.listPriorityTab
        local dirty, message = true, nil
        lists.listPriorityTab = {
            IsVisible = function() return true end,
            HasPendingChanges = function() return dirty end,
        }
        finally(function() lists.listPriorityTab = original end)
        follower.configs.raid.modifiedAt, remote.configs.raid.modifiedAt = 10, 20

        local started, reason = replication:PullFromGuild(configId, function() end)
        assert.is_nil(started)
        assert.matches('Save or revert pending edits', reason)

        dirty = false
        assert(replication:PullFromGuild(configId, function(_, detail) message = detail end))
        local requests = OfferCopies(timer, remote)
        dirty = true
        Deliver(snapshotCommand, ServeCopy(remote, requests[1]).payload, remoteName)
        assert.matches('Save or revert pending edits', message)
        AssertUnchanged()
    end)

    it('leaves the saved copy in place when a guild reply times out', function()
        local timer = CaptureDiscoveryTimer()
        follower.configs.raid.modifiedAt, remote.configs.raid.modifiedAt = 10, 20
        local message
        assert(replication:PullFromGuild(configId, function(_, reason) message = reason end))
        local requests = OfferCopies(timer, remote)
        timer()()
        assert.matches('Timed out while waiting for guild copies', message)
        Deliver(snapshotCommand, ServeCopy(remote, requests[1]).payload, remoteName)
        AssertUnchanged()
    end)

    it('checks a known configuration automatically and suppresses replies for identical copies', function()
        local messages = CaptureMessages()
        local automatic = CaptureAutomaticTimer()
        local timer = CaptureDiscoveryTimer()
        local matching = Client(otherGuid, otherName, 'Local configuration')
        follower.configs.raid.modifiedAt, matching.configs.raid.modifiedAt, remote.configs.raid.modifiedAt = 10, 10, 20
        assert.is_nil(sent[discoveryRequest])

        automatic()()
        automatic()()
        assert.equals(1, #transmissions[discoveryRequest])
        local request = sent[discoveryRequest].payload
        assert.equals(configId, request.configId)
        assert.equals(64, #request.knownFingerprint)
        UseClient(matching)
        Deliver(discoveryRequest, request, followerName, nil, C.Channels.Guild)
        assert.is_nil(sent[discoveryOffer])
        UseClient(follower)

        local copies = OfferCopies(timer, remote)
        assert.equals(1, #copies)
        Deliver(snapshotCommand, ServeCopy(remote, copies[1]).payload, remoteName)
        assert.equals('Remote configuration', follower.configs.raid.name)
        assert.equals(1, #follower.service:GetCheckpoints(configId))
        assert.matches('Updated Local configuration from guild replication.', messages(), 1, true)
    end)

    it('rotates through saved configurations and gives manual pulls priority', function()
        local automatic = CaptureAutomaticTimer()
        local timer, cancelled = CaptureDiscoveryTimer()
        follower.configs['second-raid'] = {name = 'Second raid'}

        automatic()()
        assert.equals(configId, sent[discoveryRequest].payload.configId)
        timer()()
        automatic()()
        assert.equals('second-raid', sent[discoveryRequest].payload.configId)
        local background, timeout = sent[discoveryRequest].payload, timer()

        __WOW_Input('/cleo replication pull "Local configuration"')
        assert.is_true(cancelled[timeout])
        local manual = sent[discoveryRequest].payload
        assert.equals(configId, manual.configId)
        assert.is_not_equal(background.cid, manual.cid)
        assert.is_nil(manual.knownFingerprint)
        timeout()
        automatic()()
        assert.equals(3, #transmissions[discoveryRequest])
        AssertUnchanged()
    end)

    it('pauses background checks in a raid and restarts them after leaving an active configuration', function()
        local automatic = CaptureAutomaticTimer()
        local _, cancelled = CaptureDiscoveryTimer()
        local original = lists.activeConfig
        finally(function() lists.activeConfig = original end)
        local oldTimer = automatic()

        inRaid = true
        WoWAPI_FireEvent('GROUP_ROSTER_UPDATE')
        assert.is_true(cancelled[oldTimer])
        oldTimer()
        assert.is_nil(sent[discoveryRequest])
        lists.activeConfig = {config = follower.service.Configuration:Get(configId)}

        inRaid = false
        WoWAPI_FireEvent('GROUP_LEFT')
        assert.is_nil(lists.activeConfig)
        assert.is_not_equal(oldTimer, automatic())
        oldTimer()
        assert.is_nil(sent[discoveryRequest])
        automatic()()
        assert.equals(configId, sent[discoveryRequest].payload.configId)
        AssertUnchanged()
    end)

    it('replaces once from the named guildmate and restores the previous copy from its checkpoint', function()
        local messages = CaptureMessages()
        CaptureDiscoveryTimer()
        follower.configs.raid.modifiedAt, remote.configs.raid.modifiedAt = 20, 10
        SetOwners(remote, otherGuid)

        __WOW_Input('/cleo replication replace "Local configuration" "Mira Birch"')
        local request = assert(sent[requestCommand])
        assert.equals(remoteName, request.target)
        assert.equals(C.CommPrefixes.Replication, request.prefix)
        assert.equals(C.Channels.Whisper, request.channel)
        assert.equals(protocolVersion, request.payload.version)
        assert.is_nil(sent[discoveryRequest])
        local response = ServeCopy(remote, request)
        assert.equals('BULK', response.priority)

        Deliver(snapshotCommand, response.payload, remoteName)
        Deliver(snapshotCommand, response.payload, remoteName)
        assert.equals('Remote configuration', follower.configs.raid.name)
        assert.equals(10, follower.configs.raid.modifiedAt)
        local history = follower.service:GetCheckpoints(configId)
        assert.equals(1, #history)
        assert.matches('Undo checkpoint ' .. history[1].id, messages(), 1, true)
        assert.is_nil(follower.service:GetConfigurationState(configId).publishers)
        local replacementPause = assert(follower.service:GetAutomaticPullPause(configId))

        __WOW_Input('/cleo replication restore raid ' .. history[1].id)
        assert.equals('Local configuration', follower.configs.raid.name)
        assert.equals(20, follower.configs.raid.modifiedAt)
        assert.matches('Restored a checkpoint', messages(), 1, true)
        assert.matches('Automatic guild pulls are paused', messages(), 1, true)
        assert.is_not_equal(replacementPause, follower.service:GetAutomaticPullPause(configId))
    end)

    it('keeps a restored copy when a background reply arrives and resumes after a successful manual pull', function()
        local messages = CaptureMessages()
        local automatic = CaptureAutomaticTimer()
        local timer = CaptureDiscoveryTimer()
        follower.configs.raid.modifiedAt, remote.configs.raid.modifiedAt = 10, 20
        local checkpoint = assert(follower.service:CreateCheckpoint(configId))

        automatic()()
        local requests = OfferCopies(timer, remote)
        local oldReply = ServeCopy(remote, requests[1])
        __WOW_Input('/cleo replication restore raid ' .. checkpoint)
        local pause = assert(follower.service:GetAutomaticPullPause(configId))
        Deliver(snapshotCommand, oldReply.payload, remoteName)
        assert.equals('Local configuration', follower.configs.raid.name)
        assert.equals(pause, follower.service:GetAutomaticPullPause(configId))
        assert.equals(2, #follower.service:GetCheckpoints(configId))

        automatic()()
        assert.equals(1, #transmissions[discoveryRequest])
        __WOW_Input('/cleo replication status raid')
        assert.matches('Automatic guild pulls are paused', messages(), 1, true)

        __WOW_Input('/cleo replication pull raid')
        timer()()
        assert.equals(pause, follower.service:GetAutomaticPullPause(configId))

        __WOW_Input('/cleo replication pull raid')
        OfferCopies(timer, remote)
        Deliver(snapshotCommand, ServeCopy(remote, sent[requestCommand]).payload, remoteName)
        assert.equals('Remote configuration', follower.configs.raid.name)
        assert.is_nil(follower.service:GetAutomaticPullPause(configId))
        assert.matches('Automatic guild pulls resumed', messages(), 1, true)
    end)

    it('skips a paused configuration after restart and resumes on a manual pull of an identical copy', function()
        local automatic = CaptureAutomaticTimer()
        local timer = CaptureDiscoveryTimer()
        follower.configs['second-raid'] = {name = 'Second raid'}
        remote.configs.raid.name = follower.configs.raid.name
        local checkpoint = assert(follower.service:CreateCheckpoint(configId))
        assert(follower.service:RestoreCheckpoint(configId, checkpoint))

        replication:Stop()
        follower.service = Service({lists, follower.configs}, {lists, follower.listRows}, follower.localDb)
        replication:Start()
        automatic()()
        assert.equals('second-raid', sent[discoveryRequest].payload.configId)
        timer()()

        local current
        assert(replication:PullFromGuild(configId, function(_, _, same) current = same end))
        local requests = OfferCopies(timer, remote)
        Deliver(snapshotCommand, ServeCopy(remote, requests[1]).payload, remoteName)
        assert.is_true(current)
        assert.is_nil(follower.service:GetAutomaticPullPause(configId))
        assert.equals(2, #follower.service:GetCheckpoints(configId))
    end)

    it('cancels an earlier manual pull when the same checkpoint is restored again', function()
        local timer = CaptureDiscoveryTimer()
        local checkpoint = assert(follower.service:CreateCheckpoint(configId))
        assert(follower.service:RestoreCheckpoint(configId, checkpoint))
        local previousPause = follower.service:GetAutomaticPullPause(configId)
        local message
        assert(replication:PullFromGuild(configId, function(_, reason) message = reason end))
        assert(follower.service:RestoreCheckpoint(configId, checkpoint))

        OfferCopies(timer, remote)
        assert.is_nil(sent[requestCommand])
        assert.matches('restored while the guild pull was pending', message)
        assert.is_not_equal(previousPause, follower.service:GetAutomaticPullPause(configId))
        assert.equals('Local configuration', follower.configs.raid.name)
    end)

    it('requires a valid guildmate, exact protocol, original guild, and matching response', function()
        CaptureDiscoveryTimer()
        local received
        local function Complete(applied) received = applied end
        assert.is_nil(replication:ReplaceFromGuildmate(configId, followerName, Complete))
        assert.is_nil(replication:ReplaceFromGuildmate(configId, 'Outside Guild', Complete))
        assert.is_nil(sent[requestCommand])
        assert(replication:ReplaceFromGuildmate(configId, remoteName, Complete))
        local reply = ServeCopy(remote, sent[requestCommand]).payload

        Deliver(snapshotCommand, reply, otherName)
        Deliver(snapshotCommand, reply, remoteName, C.CommPrefixes.Lists)
        Deliver(snapshotCommand, reply, remoteName, nil, C.Channels.Guild)
        reply.version = protocolVersion - 1
        Deliver(snapshotCommand, reply, remoteName)
        reply.version = protocolVersion
        local cid = reply.cid
        reply.cid = '01234567-1234-1234-1234-012345678901'
        Deliver(snapshotCommand, reply, remoteName)
        reply.cid = cid
        guild = 'Another Guild'
        Deliver(snapshotCommand, reply, remoteName)
        guild = guildName
        AssertUnchanged()
        assert.is_nil(received)

        Deliver(snapshotCommand, reply, 'mira birch-Realm1')
        assert.is_true(received)
        assert.equals('Remote configuration', follower.configs.raid.name)
    end)

    it('rejects a replacement after local edits or after the request expires', function()
        local timer = CaptureDiscoveryTimer()
        local message
        local function Complete(_, reason) message = reason end
        assert(replication:ReplaceFromGuildmate(configId, remoteName, Complete))
        local reply = ServeCopy(remote, sent[requestCommand]).payload
        follower.listRows.armor.players[1] = '7-00000002'
        Deliver(snapshotCommand, reply, remoteName)
        assert.matches('changed after the snapshot request', message)
        AssertUnchanged()
        assert.equals('7-00000002', follower.listRows.armor.players[1])

        assert(replication:ReplaceFromGuildmate(configId, remoteName, Complete))
        reply = ServeCopy(remote, sent[requestCommand]).payload
        now = now + 121
        Deliver(snapshotCommand, reply, remoteName)
        timer()()
        assert.matches('Timed out', message)
        AssertUnchanged()
    end)

    it('cancels a named replacement on entering a raid and ignores its response', function()
        local timer, cancelled = CaptureDiscoveryTimer()
        local message
        assert(replication:ReplaceFromGuildmate(configId, remoteName, function(_, reason) message = reason end))
        local reply = ServeCopy(remote, sent[requestCommand]).payload
        local timeout = timer()
        inRaid = true
        WoWAPI_FireEvent('GROUP_ROSTER_UPDATE')
        assert.is_true(cancelled[timeout])
        assert.equals('Guild pull stopped', message)

        inRaid = false
        WoWAPI_FireEvent('GROUP_ROSTER_UPDATE')
        Deliver(snapshotCommand, reply, remoteName)
        AssertUnchanged()
    end)

    it('rejects ambiguous configuration names before requesting any copies', function()
        local messages = CaptureMessages()
        follower.configs.other = {name = 'local configuration'}
        __WOW_Input('/cleo replication pull "Local Configuration"')
        assert.matches('More than one configuration has that name', messages(), 1, true)
        assert.is_nil(sent[discoveryRequest])
    end)

    it('saves priorities from the refreshed list after applying a guild copy', function()
        AddOn:PrepareForLaunch()
        local timer, _, delays = CaptureDiscoveryTimer()
        remote.configs.raid.name = follower.configs.raid.name
        SetOwners(follower, followerGuid)
        SetOwners(remote, followerGuid)
        follower.configs.raid.listSetModifiedAt, remote.configs.raid.listSetModifiedAt = 3, 4
        follower.listRows.armor.revision, follower.listRows.armor.modifiedAt = 3, 3
        remote.listRows.armor.revision, remote.listRows.armor.modifiedAt = 4, 4
        remote.listRows.armor.players[1] = '7-00000002'
        follower.listRows.retired = {name = 'Retired', configId = configId}
        remote.listRows.accessories = {name = 'Accessories', configId = configId}

        local tab, priority = lists.listTab, lists.listPriorityTab
        tab.config:SetList(follower.service:Configurations())
        tab.config:SetViaKey(configId)
        tab.lists:SetTo(1)
        tab.listSettings:SetTo(priority.button.id)
        local oldPlayer = tab.lists:Selected():GetPlayer(1)
        local unresolved = stub(oldPlayer, 'IsUNK').returns(true)
        finally(function() unresolved:revert() end)
        priority:Update()
        local deferred = timer()
        assert.equals(6, delays[deferred])

        local applied, reason
        assert(replication:PullFromGuild(configId, function(ok, message) applied, reason = ok, message end))
        local requests = OfferCopies(timer, remote)
        Deliver(snapshotCommand, ServeCopy(remote, requests[1]).payload, remoteName)
        assert.is_true(applied, reason)
        assert.equals('accessories', tab.lists:GetList()[1].id)
        assert.equals('armor', tab.lists:Selected().id)
        assert.equals(2, #tab.lists:GetList())
        assert.equals('7-00000002', priority:GetPriorities()[1]:ForTransmit())

        priority:SetPriority(remote.player, false)
        deferred()
        priority:SavePriorities()
        assert.same({'7-00000002', '7-00000001'}, follower.listRows.armor.players)
    end)

    it('rechecks current permissions when confirming deletion after a guild pull', function()
        AddOn:PrepareForLaunch()
        local timer = CaptureDiscoveryTimer()
        remote.configs.raid.name = follower.configs.raid.name
        follower.configs.raid.modifiedAt = 3
        remote.configs.raid.revision, remote.configs.raid.modifiedAt = 4, 4
        SetOwners(follower, followerGuid)
        SetOwners(remote, remoteGuid)

        local config = assert(follower.service.Configuration:Get(configId))
        assert.is_true(config:IsOwner(follower.player))
        local list = assert(follower.service.List:Get('armor'))
        local dialogs = AddOn:GetLibrary('Dialog')
        lists.OnDeleteConfigurationClick(config)
        lists.OnDeleteListClick(list)
        local configDialog = assert(dialogs:ActiveDialog(C.Popups.ConfirmDeleteListConfig, config))
        local listDialog = assert(dialogs:ActiveDialog(C.Popups.ConfirmDeleteListList, list))
        local applied, result = PullOfferedCopies(timer, remote)
        assert.is_true(applied, result)
        assert.is_false(follower.service.Configuration:Get(configId):IsOwner(follower.player))

        local yes = listDialog.buttons[1]
        yes:GetScript('OnClick')(yes)
        assert.is_not_nil(follower.listRows.armor)
        yes = configDialog.buttons[1]
        yes:GetScript('OnClick')(yes)
        assert.is_not_nil(follower.configs.raid)
        assert.is_not_nil(follower.listRows.armor)
    end)

    it('keeps the selected configuration when a guild rename reorders rows', function()
        AddOn:PrepareForLaunch()
        local timer = CaptureDiscoveryTimer()
        follower.configs.raid.name, follower.configs.raid.modifiedAt = 'Alpha', 3
        follower.configs.other = {name = 'Bravo', revision = 3}
        remote.configs.raid.name = 'Zulu'
        remote.configs.raid.revision, remote.configs.raid.modifiedAt = 4, 4
        SetOwners(follower, followerGuid)
        SetOwners(remote, followerGuid)
        local tab = lists.configTab
        tab:Refresh()
        tab.configList:SetTo(1)
        tab:Update()
        assert.equals(configId, tab.configList:Selected().id)
        local applied, result = PullOfferedCopies(timer, remote)
        assert.is_true(applied, result)
        assert.equals('Zulu', follower.configs.raid.name)
        assert.equals(configId, tab.configList:Selected().id)
    end)

    it('uses the current list selection and the confirmed ID after a guild pull changes the list set', function()
        AddOn:PrepareForLaunch()
        local timer = CaptureDiscoveryTimer()
        remote.configs.raid.name = follower.configs.raid.name
        SetOwners(follower, followerGuid)
        SetOwners(remote, followerGuid)
        follower.configs.raid.listSetModifiedAt, remote.configs.raid.listSetModifiedAt = 3, 4
        remote.listRows.armor = nil
        remote.listRows.accessories = {configId = configId, name = 'Accessories'}
        remote.listRows.weapons = {configId = configId, name = 'Weapons'}
        local tab = lists.listTab
        tab.config:SetList(follower.service:Configurations())
        tab.config:SetViaKey(configId)
        tab.lists:SetTo(1)
        local deleteEnabled
        local setEnabled = tab.delete.SetEnabled
        tab.delete.SetEnabled = function(self, enabled)
            deleteEnabled = enabled
            setEnabled(self, enabled)
        end
        finally(function() tab.delete.SetEnabled = setEnabled end)
        tab:Update()
        assert.equals('armor', tab.lists:Selected().id)
        assert.is_true(deleteEnabled)
        local applied, result = PullOfferedCopies(timer, remote)
        assert.is_true(applied, result)
        assert.is_nil(tab.lists:Selected())
        assert.is_false(deleteEnabled)
        assert.has_no.errors(function()
            tab.delete:GetScript('OnClick')(tab.delete)
        end)

        tab.lists:SetTo(2)
        local weapons = tab.lists:Selected()
        assert.equals('weapons', weapons.id)
        lists.OnDeleteListClick(weapons)
        local dialog = assert(AddOn:GetLibrary('Dialog'):ActiveDialog(C.Popups.ConfirmDeleteListList, weapons))
        tab.lists:SetTo(1)
        local yes = dialog.buttons[1]
        yes:GetScript('OnClick')(yes)
        assert.is_nil(follower.listRows.weapons)
        assert.is_not_nil(follower.listRows.accessories)
        assert.equals('accessories', tab.lists:Selected().id)
    end)

end)
