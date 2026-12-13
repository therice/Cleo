local AddOn, C, guildStorage, replication, lists, listsDp, comm, Service, Player
local requestCommand, snapshotCommand, discoveryRequest, discoveryOffer
local protocolVersion = 6
local guildName, configId, generation = 'Snapshot Guild', 'raid', 7
local publisherName, followerName, otherName = 'Mira Birch', 'Nell Ward', 'Mira Ash'
local publisherGuid, followerGuid, otherGuid = 'Player-7-00000001', 'Player-7-00000002', 'Player-7-00000003'

describe('Guild replication publisher protocol', function()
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
        listsDp = AddOn:ListsDataPlaneModule()
        comm = AddOn.Require('Core.Comm').private
        Service = AddOn.Package('Models.List').Service
        Player = AddOn.Package('Models').Player
        assert.is_false(replication:IsRunning())
    end)

    teardown(function() After() end)

    local active, guild, now, sent, transmissions, publisher, follower, members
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
            [publisherName] = {name = publisherName, guid = publisherGuid},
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
        WoWAPI_SetUnitName('raid2', 'Mira', 'Birch', publisherGuid)
        WoWAPI_SetUnitName('party1', 'Mira', 'Birch', publisherGuid)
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
        publisher = Client(publisherGuid, publisherName, 'Publisher configuration')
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

    local function StartRequest(replaceLocal)
        assert(replication:SetPublisher(configId, publisherName, generation))
        assert(replication:RequestSnapshot(configId, replaceLocal))
        assert.equals(C.CommPrefixes.Replication, sent[requestCommand].prefix)
        assert.equals(C.Channels.Whisper, sent[requestCommand].channel)
        assert.equals(publisherName, sent[requestCommand].target)
        assert.equals(protocolVersion, sent[requestCommand].payload.version)
        return sent[requestCommand].payload
    end

    local function Reply(sequence, replaceLocal)
        local request = StartRequest(replaceLocal)
        request.sequence = sequence
        request.snapshot = assert(publisher.service:CaptureConfigurationSnapshot(configId))
        return request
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

    local function OpenOwnerApproval()
        local dialog = AddOn:GetLibrary('Dialog')
        __WOW_Input('/cleo replication owner raid')
        local frame = assert(dialog:ActiveDialog(C.Popups.ConfirmReplicationOwner))
        finally(function() dialog:Dismiss(C.Popups.ConfirmReplicationOwner) end)
        return frame
    end

    local function ApproveOwner(frame)
        local button = frame.buttons[1]
        button:GetScript('OnClick')(button, 'LeftButton', false)
    end

    local function CaptureDiscoveryTimer()
        local timer
        local cancelled = {}
        local schedule = stub(AddOn, 'ScheduleTimer', function(_, callback)
            timer = callback
            return callback
        end)
        local cancel = stub(AddOn, 'CancelTimer', function(_, handle)
            if handle then cancelled[handle] = true end
        end)
        finally(function()
            schedule:revert()
            cancel:revert()
        end)
        return function() return timer end, cancelled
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

    it('discovers a guildmate with a saved copy without requiring them to be the owner or publisher', function()
        local messages = CaptureMessages()
        local timer = CaptureDiscoveryTimer()
        SetOwners(publisher, otherGuid)
        __WOW_Input('/cleo replication discover "Local configuration"')
        assert.matches('Looking for guildmates', messages(), 1, true)
        local request = sent[discoveryRequest]
        assert.equals(C.CommPrefixes.Replication, request.prefix)
        assert.equals(C.Channels.Guild, request.channel)
        assert.equals(protocolVersion, request.payload.version)
        assert.equals(configId, request.payload.configId)

        Deliver(discoveryRequest, request.payload, followerName, nil, C.Channels.Guild)
        assert.is_nil(sent[discoveryOffer])
        UseClient(publisher)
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
        assert.is_nil(publisher.service:GetConfigurationState(configId))

        UseClient(follower)
        Deliver(discoveryOffer, offer.payload, publisherName)
        Deliver(discoveryOffer, offer.payload, 'mira birch-Realm1')
        timer()()
        assert.matches('Guildmates with a saved copy of Local configuration include Mira Birch.', messages(), 1, true)
        AssertUnchanged()
        assert.is_nil(follower.service:GetConfigurationState(configId))
    end)

    it('responds only to matching guild requests when a valid saved copy is available outside a raid', function()
        UseClient(publisher)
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
        publisher.listRows.armor.players[0] = '7-00000001'
        Deliver(discoveryRequest, request, followerName, nil, C.Channels.Guild)
        assert.is_nil(sent[discoveryOffer])

        publisher.listRows.armor.players[0] = nil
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
        Deliver(discoveryOffer, offer, publisherName)
        Deliver(discoveryOffer, offer, 'mira birch-Realm1')
        now = now + 20
        Deliver(discoveryOffer, offer, otherName)

        timer()()
        assert.same({[publisherGuid] = {name = publisherName, fingerprint = offer.fingerprint}}, peers)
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
        Deliver(discoveryOffer, offer, publisherName)
        timeout()
        assert.is_nil(peers)
        assert.equals(1, completions)
        assert.is_nil(replication:Discover(configId, function() end))
    end)

    it('pulls one identical copy from guild relays without a publisher and saves an undo checkpoint', function()
        local messages = CaptureMessages()
        local timer = CaptureDiscoveryTimer()
        local relay = Client(otherGuid, otherName, 'Latest Guild Copy')
        publisher.configs.raid.name = relay.configs.raid.name
        follower.configs.raid.modifiedAt, publisher.configs.raid.modifiedAt, relay.configs.raid.modifiedAt = 10, 20, 20
        SetOwners(publisher, followerGuid)
        SetOwners(relay, followerGuid)
        SetOwners(follower, followerGuid)

        __WOW_Input('/cleo replication pull "Local configuration"')
        __WOW_Input('/cleo replication status raid')
        assert.matches('Waiting for guild copies.', messages(), 1, true)
        local requests = OfferCopies(timer, publisher, relay)
        assert.equals(1, #requests)
        assert.equals(otherName, requests[1].target)
        local reply = ServeCopy(relay, requests[1])
        assert.equals('BULK', reply.priority)
        assert.equals(followerName, reply.target)
        Deliver(snapshotCommand, reply.payload, publisherName)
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
        follower.configs.raid.modifiedAt, publisher.configs.raid.modifiedAt, relay.configs.raid.modifiedAt = 10, 20, 30
        local result
        assert(replication:PullFromGuild(configId, function(applied) result = applied end))
        local requests = OfferCopies(timer, publisher, relay)
        assert.equals(2, #requests)
        local earlier = requests[1].target == publisherName and requests[1] or requests[2]
        local latest = requests[1].target == otherName and requests[1] or requests[2]

        Deliver(snapshotCommand, ServeCopy(publisher, earlier).payload, publisherName)
        AssertUnchanged()
        assert.is_nil(result)
        Deliver(snapshotCommand, ServeCopy(relay, latest).payload, otherName)
        assert.is_true(result)
        assert.equals('Newest Copy', follower.configs.raid.name)
        assert.equals(1, #follower.service:GetCheckpoints(configId))
    end)

    it('keeps local data when different relays have conflicting newer changes', function()
        local timer = CaptureDiscoveryTimer()
        local relay = Client(otherGuid, otherName, 'Other Copy')
        follower.configs.raid.modifiedAt, publisher.configs.raid.modifiedAt, relay.configs.raid.modifiedAt = 10, 30, 20
        follower.listRows.armor.modifiedAt, publisher.listRows.armor.modifiedAt, relay.listRows.armor.modifiedAt = 10, 20, 30
        publisher.listRows.armor.players[1], relay.listRows.armor.players[1] = '7-00000001', '7-00000002'
        local message
        assert(replication:PullFromGuild(configId, function(_, reason) message = reason end))
        local requests = OfferCopies(timer, publisher, relay)
        for _, request in ipairs(requests) do
            local client = request.target == publisherName and publisher or relay
            Deliver(snapshotCommand, ServeCopy(client, request).payload, client.player.name)
        end

        assert.matches('Guild copies disagree', message)
        AssertUnchanged()
        assert.equals('7-00000003', follower.listRows.armor.players[1])
    end)

    it('rejects a changed offer or a saved edit made while the pull was pending', function()
        local timer = CaptureDiscoveryTimer()
        follower.configs.raid.modifiedAt, publisher.configs.raid.modifiedAt = 10, 20
        local message
        local function CaptureResult(_, reason) message = reason end

        assert(replication:PullFromGuild(configId, CaptureResult))
        local requests = OfferCopies(timer, publisher)
        local reply = ServeCopy(publisher, requests[1])
        publisher.configs.raid.name = 'Changed After Offer'
        reply.payload.snapshot = assert(publisher.service:CapturePublishableConfigurationSnapshot(configId))
        Deliver(snapshotCommand, reply.payload, publisherName)
        assert.matches('did not match their offer', message)
        AssertUnchanged()

        assert(replication:PullFromGuild(configId, CaptureResult))
        OfferCopies(timer, publisher)
        local request = assert(sent[requestCommand])
        follower.listRows.armor.players[1] = '7-00000002'
        Deliver(snapshotCommand, ServeCopy(publisher, request).payload, publisherName)
        assert.matches('changed after the snapshot request', message)
        AssertUnchanged()
        assert.equals('7-00000002', follower.listRows.armor.players[1])
    end)

    it('pulls a previously unknown configuration by ID from a guildmate', function()
        local timer = CaptureDiscoveryTimer()
        local id = '12345678-1234-1234-1234-123456789ABC'
        publisher.configs[id] = {name = 'Imported Raid'}
        __WOW_Input('/cleo replication pull ' .. id)
        local requests = OfferCopies(timer, publisher)
        assert.equals(id, requests[1].payload.configId)
        Deliver(snapshotCommand, ServeCopy(publisher, requests[1]).payload, publisherName)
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
        follower.configs.raid.modifiedAt, publisher.configs.raid.modifiedAt = 10, 20

        local started, reason = replication:PullFromGuild(configId, function() end)
        assert.is_nil(started)
        assert.matches('Save or revert pending edits', reason)

        dirty = false
        assert(replication:PullFromGuild(configId, function(_, detail) message = detail end))
        local requests = OfferCopies(timer, publisher)
        dirty = true
        Deliver(snapshotCommand, ServeCopy(publisher, requests[1]).payload, publisherName)
        assert.matches('Save or revert pending edits', message)
        AssertUnchanged()
    end)

    it('leaves the saved copy in place when a guild reply times out', function()
        local timer = CaptureDiscoveryTimer()
        follower.configs.raid.modifiedAt, publisher.configs.raid.modifiedAt = 10, 20
        local message
        assert(replication:PullFromGuild(configId, function(_, reason) message = reason end))
        local requests = OfferCopies(timer, publisher)
        timer()()
        assert.matches('Timed out while waiting for guild copies', message)
        Deliver(snapshotCommand, ServeCopy(publisher, requests[1]).payload, publisherName)
        AssertUnchanged()
    end)

    it('checks a known configuration automatically and suppresses replies for identical copies', function()
        local messages = CaptureMessages()
        local automatic = CaptureAutomaticTimer()
        local timer = CaptureDiscoveryTimer()
        local matching = Client(otherGuid, otherName, 'Local configuration')
        follower.configs.raid.modifiedAt, matching.configs.raid.modifiedAt, publisher.configs.raid.modifiedAt = 10, 10, 20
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

        local copies = OfferCopies(timer, publisher)
        assert.equals(1, #copies)
        Deliver(snapshotCommand, ServeCopy(publisher, copies[1]).payload, publisherName)
        assert.equals('Publisher configuration', follower.configs.raid.name)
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

    it('pulls a full snapshot through the replication prefix and saves an undo checkpoint', function()
        UseClient(publisher)
        assert(replication:SetPublisher(configId, publisherName, generation))
        assert(replication:PublishSnapshot(configId))
        UseClient(follower)
        local request = StartRequest(true)
        UseClient(publisher)
        Deliver(requestCommand, request, followerName)
        local response = sent[snapshotCommand]
        assert.equals(C.CommPrefixes.Replication, response.prefix)
        assert.equals(C.Channels.Whisper, response.channel)
        assert.equals(followerName, response.target)
        assert.equals('BULK', response.priority)
        assert.equals(1, response.payload.sequence)
        Deliver(requestCommand, request, followerName)
        assert.equals(2, sent[snapshotCommand].payload.sequence)
        UseClient(follower)
        Deliver(snapshotCommand, response.payload, publisherName)
        assert.equals('Publisher configuration', follower.configs.raid.name)
        local undo = follower.service:GetCheckpoints(configId)
        assert.equals(1, #undo)
        assert(follower.service:RestoreCheckpoint(configId, undo[1].id))
        Deliver(snapshotCommand, sent[snapshotCommand].payload, publisherName)
        assert.equals('Local configuration', follower.configs.raid.name)
        local requested, conflict = replication:RequestSnapshot(configId)
        assert.is_nil(requested)
        assert.matches('changed since the last successful pull', conflict)
    end)

    it('ignores other channels, other prefixes, unsupported versions, and mismatched replies', function()
        local reply = Reply(1, true)
        Deliver(snapshotCommand, reply, publisherName, C.CommPrefixes.Lists)
        Deliver(snapshotCommand, reply, publisherName, nil, C.Channels.Guild)
        for _, version in ipairs({false, 1, 2, 3, 4, 5, 7, '6'}) do
            reply.version = version or nil
            Deliver(snapshotCommand, reply, publisherName)
        end
        reply.version = protocolVersion
        local cid = reply.cid
        reply.cid = '01234567-1234-1234-1234-012345678901'
        Deliver(snapshotCommand, reply, publisherName)
        reply.cid, reply.configId = cid, 'wrong-config'
        Deliver(snapshotCommand, reply, publisherName)
        reply.configId, reply.generation = configId, generation + 1
        Deliver(snapshotCommand, reply, publisherName)
        AssertUnchanged()
        reply.generation = generation
        Deliver(snapshotCommand, reply, publisherName)
        assert.equals('Publisher configuration', follower.configs.raid.name)
    end)

    it('ignores legacy election traffic and reports a single publisher for a configuration and its lists', function()
        local reply = Reply(1, true)
        local oldPeer = {version = AddOn.version:toTable(), replicas = {}}
        Deliver('rpq', oldPeer, publisherName, nil, C.Channels.Guild)
        Deliver('rpr', oldPeer, publisherName)
        Deliver('rcl', {term = {100, 20}}, publisherName)
        assert.is_nil(sent.rpr)
        assert.is_nil(sent[C.Commands.ConfigResourceRequest])
        AssertUnchanged()

        Deliver(snapshotCommand, reply, publisherName)
        assert.equals('Publisher configuration', follower.configs.raid.name)
        assert.equals(publisherName, listsDp:GetReplicationPublisher(follower.service.Configuration:Get(configId)))
        assert.equals(publisherName, listsDp:GetReplicationPublisher(follower.service.List:Get('armor')))
    end)

    it('starts and stops the snapshot engine with the existing replication mode', function()
        local oldReply = Reply(1, true)
        __WOW_Input('/cleo rm')
        assert.is_false(replication:IsRunning())
        Deliver(snapshotCommand, oldReply, publisherName)
        assert.is_nil(replication:RequestSnapshot(configId))
        AssertUnchanged()

        __WOW_Input('/cleo rm')
        assert.is_true(replication:IsRunning())
        Deliver(snapshotCommand, oldReply, publisherName)
        AssertUnchanged()
        Deliver(snapshotCommand, Reply(1, true), publisherName)
        assert.equals('Publisher configuration', follower.configs.raid.name)
    end)

    it('matches the transport sender to the roster GUID and uses the full Forever name', function()
        local reply = Reply(1, true)
        reply.publisher = publisherName
        Deliver(snapshotCommand, reply, otherName)
        members[publisherName].guid = otherGuid
        Deliver(snapshotCommand, reply, publisherName)
        AssertUnchanged()
        members[publisherName].guid = publisherGuid
        local ambiguous = stub(guildStorage, 'GetMember', function() return members[publisherName] end)
        Deliver(snapshotCommand, reply, otherName)
        ambiguous:revert()
        AssertUnchanged()
        Deliver(snapshotCommand, reply, 'mira birch-Realm1')
        assert.equals('Publisher configuration', follower.configs.raid.name)
    end)

    it('serves exact-version requests from guild members only after the configured publisher publishes', function()
        local request = StartRequest(true)
        local published, message = replication:PublishSnapshot(configId)
        assert.is_nil(published)
        assert.matches('Only the configured publisher', message)

        UseClient(publisher)
        Deliver(requestCommand, request, followerName)
        assert.is_nil(sent[snapshotCommand])
        assert(replication:SetPublisher(configId, publisherName, generation))
        Deliver(requestCommand, request, followerName)
        assert.is_nil(sent[snapshotCommand])

        assert(replication:PublishSnapshot(configId))
        Deliver(requestCommand, request, 'Outsider Smith')
        Deliver(requestCommand, request, publisherName)
        request.version = protocolVersion - 1
        Deliver(requestCommand, request, followerName)
        assert.is_nil(sent[snapshotCommand])
        request.version = protocolVersion
        Deliver(requestCommand, request, followerName)
        assert.equals(1, sent[snapshotCommand].payload.sequence)

        assert(replication:SetPublisher(configId, publisherName, generation + 1))
        request.generation = generation + 1
        sent[snapshotCommand] = nil
        Deliver(requestCommand, request, followerName)
        assert.is_nil(sent[snapshotCommand])
    end)

    it('serves the saved publication during live edits and adopts a completed move only after republishing', function()
        UseClient(publisher)
        assert(replication:SetPublisher(configId, publisherName, generation))
        publisher.listRows.armor.equipment = {'INVTYPE_HEAD'}
        publisher.listRows.armor.modifiedAt = 1
        publisher.listRows.tier = {configId = configId, name = 'Tier', players = {}, equipment = {}, modifiedAt = 1}
        assert(replication:PublishSnapshot(configId))

        -- Removing the old assignment is just the first step in moving it.
        publisher.listRows.armor.equipment = {}
        publisher.listRows.armor.modifiedAt = 2
        replication:Stop()
        publisher.service = Service({lists, publisher.configs}, {lists, publisher.listRows}, publisher.localDb)
        replication:Start()
        UseClient(follower)
        local request = StartRequest(true)
        UseClient(publisher)
        Deliver(requestCommand, request, followerName)
        UseClient(follower)
        Deliver(snapshotCommand, sent[snapshotCommand].payload, publisherName)
        assert.same({'INVTYPE_HEAD'}, follower.listRows.armor.equipment)
        assert.same({}, follower.listRows.tier.equipment)

        UseClient(publisher)
        publisher.listRows.tier.equipment = {'INVTYPE_HEAD'}
        publisher.listRows.tier.modifiedAt = 3
        assert(replication:PublishSnapshot(configId))
        UseClient(follower)
        request = StartRequest()
        UseClient(publisher)
        Deliver(requestCommand, request, followerName)
        UseClient(follower)
        Deliver(snapshotCommand, sent[snapshotCommand].payload, publisherName)
        assert.same({}, follower.listRows.armor.equipment)
        assert.same({'INVTYPE_HEAD'}, follower.listRows.tier.equipment)
    end)

    it('preserves the last publication when duplicate equipment prevents republishing', function()
        UseClient(publisher)
        assert(replication:SetPublisher(configId, publisherName, generation))
        publisher.listRows.armor.equipment = {'INVTYPE_HEAD'}
        assert(replication:PublishSnapshot(configId))
        publisher.listRows.tier = {configId = configId, name = 'Tier', players = {}, equipment = {'INVTYPE_HEAD'}}

        local published, message = replication:PublishSnapshot(configId)
        assert.is_nil(published)
        assert.matches('Equipment INVTYPE_HEAD is assigned to both', message)
        UseClient(follower)
        local request = StartRequest(true)
        UseClient(publisher)
        Deliver(requestCommand, request, followerName)
        UseClient(follower)
        Deliver(snapshotCommand, sent[snapshotCommand].payload, publisherName)
        assert.same({'INVTYPE_HEAD'}, follower.listRows.armor.equipment)
        assert.is_nil(follower.listRows.tier)
    end)

    it('retains the accepted sequence after disabling and reenabling the module', function()
        publisher.configs.raid.modifiedAt = 2
        Deliver(snapshotCommand, Reply(3, true), publisherName)
        replication:Stop()
        follower.service = Service({lists, follower.configs}, {lists, follower.listRows}, follower.localDb)
        replication:Start()
        publisher.configs.raid.name = 'Stale publisher configuration'
        publisher.configs.raid.modifiedAt = 1
        local reply = Reply(2)
        Deliver(snapshotCommand, reply, publisherName)
        reply.sequence = 3
        Deliver(snapshotCommand, reply, publisherName)
        assert.equals('Publisher configuration', follower.configs.raid.name)
        assert.equals(1, #follower.service:GetCheckpoints(configId))

        reply.sequence = 4
        Deliver(snapshotCommand, reply, publisherName)
        assert.equals('Publisher configuration', follower.configs.raid.name)
        assert.equals(1, #follower.service:GetCheckpoints(configId))

        publisher.configs.raid.name = 'Latest publisher configuration'
        publisher.configs.raid.modifiedAt = 3
        Deliver(snapshotCommand, Reply(4), publisherName)
        assert.equals('Latest publisher configuration', follower.configs.raid.name)
    end)

    it('keeps newer dates for unchanged data and can pull again from the saved baseline', function()
        publisher.configs.raid.modifiedAt = 2
        publisher.configs.raid.listSetModifiedAt = 2
        publisher.listRows.armor.modifiedAt = 2
        publisher.listRows.armor.revision = 5
        Deliver(snapshotCommand, Reply(1, true), publisherName)

        publisher.configs.raid.modifiedAt = 1
        publisher.configs.raid.listSetModifiedAt = 1
        publisher.listRows.armor.modifiedAt = 1
        publisher.listRows.armor.revision = 1
        Deliver(snapshotCommand, Reply(2), publisherName)
        assert.equals(2, follower.configs.raid.modifiedAt)
        assert.equals(1, #follower.service:GetCheckpoints(configId))

        publisher.configs.raid.name = 'Newer configuration'
        publisher.configs.raid.modifiedAt = 3
        Deliver(snapshotCommand, Reply(3), publisherName)
        assert.equals('Newer configuration', follower.configs.raid.name)
        assert.equals(2, follower.configs.raid.listSetModifiedAt)
        assert.equals(2, follower.listRows.armor.modifiedAt)
        assert.equals(5, follower.listRows.armor.revision)

        publisher.listRows.armor.players[1] = '7-00000002'
        Deliver(snapshotCommand, Reply(4), publisherName)
        assert.equals('7-00000003', follower.listRows.armor.players[1])

        publisher.listRows.armor.modifiedAt = 4
        publisher.listRows.armor.revision = 6
        Deliver(snapshotCommand, Reply(4), publisherName)
        assert.equals('7-00000002', follower.listRows.armor.players[1])
    end)

    it('changes the publisher only through a local newer generation and invalidates its pending reply', function()
        local original = Reply(1, true)
        assert.is_nil(replication:SetPublisher(configId, otherName, generation))
        assert.is_nil(replication:SetPublisher(configId, otherName, generation - 1))
        assert(replication:SetPublisher(configId, otherName, generation + 1))
        Deliver(snapshotCommand, original, publisherName)
        AssertUnchanged()
        assert(replication:RequestSnapshot(configId, true))
        assert.equals(otherName, sent[requestCommand].target)
        local reply = sent[requestCommand].payload
        reply.sequence, reply.snapshot = 1, original.snapshot
        Deliver(snapshotCommand, reply, publisherName)
        AssertUnchanged()
        Deliver(snapshotCommand, reply, otherName)
        assert.equals('Publisher configuration', follower.configs.raid.name)
    end)

    it('drops replies outside the request lifetime and requires the same current guild', function()
        local reply = Reply(1, true)
        guild = 'Another Guild'
        Deliver(snapshotCommand, reply, publisherName)
        assert.is_nil(replication:RequestSnapshot(configId))
        AssertUnchanged()
        guild = guildName
        now = now + 120
        Deliver(snapshotCommand, reply, publisherName)
        AssertUnchanged()
        Deliver(snapshotCommand, Reply(1, true), publisherName)
        assert.equals('Publisher configuration', follower.configs.raid.name)
    end)

    it('discards pending replies when a party converts to a raid and resumes when the raid ends', function()
        inParty = true
        WoWAPI_FireEvent('GROUP_JOINED')
        assert.is_true(replication:IsRunning())
        local reply = Reply(1, true)

        inRaid = true
        -- The receive guard applies as soon as the client reports raid membership.
        assert.is_nil(replication:RequestSnapshot(configId))
        Deliver(snapshotCommand, reply, publisherName)
        AssertUnchanged()
        WoWAPI_FireEvent('GROUP_ROSTER_UPDATE')
        assert.is_false(replication:IsRunning())

        inRaid = false
        WoWAPI_FireEvent('GROUP_ROSTER_UPDATE')
        assert.is_true(replication:IsRunning())
        Deliver(snapshotCommand, reply, publisherName)
        AssertUnchanged()
        Deliver(snapshotCommand, Reply(1, true), publisherName)
        assert.equals('Publisher configuration', follower.configs.raid.name)
    end)

    it('protects an active loot configuration in a regular party', function()
        inParty = true
        WoWAPI_FireEvent('GROUP_JOINED')
        local reply = Reply(1, true)
        local activated = stub(lists, 'HasActiveConfiguration', function() return true end)
        assert.is_nil(replication:RequestSnapshot(configId))
        Deliver(snapshotCommand, reply, publisherName)
        activated:revert()
        AssertUnchanged()
        Deliver(snapshotCommand, Reply(1, true), publisherName)
        assert.equals('Publisher configuration', follower.configs.raid.name)
    end)

    it('preserves edits made during a request and advances the sequence only after applying', function()
        local reply = Reply(1, true)
        follower.service.List.db.armor.players[5] = '7-00000002'
        Deliver(snapshotCommand, reply, publisherName)
        AssertUnchanged()
        assert.equals('7-00000002', follower.service.List.db.armor.players[5])
        Deliver(snapshotCommand, Reply(1, true), publisherName)
        assert.equals('Publisher configuration', follower.configs.raid.name)
    end)

    it('requires confirmation for an existing copy with no baseline and allows an empty first pull', function()
        assert(replication:SetPublisher(configId, publisherName, generation))
        local requested, message = replication:RequestSnapshot(configId)
        assert.is_nil(requested)
        assert.matches('no replication baseline', message)
        assert.is_nil(sent[requestCommand])
        AssertUnchanged()

        follower.configs.raid, follower.listRows.armor = nil, nil
        Deliver(snapshotCommand, Reply(1), publisherName)
        assert.equals('Publisher configuration', follower.configs.raid.name)
        assert.equals(0, #follower.service:GetCheckpoints(configId))

        follower.configs.raid, follower.listRows.armor = nil, nil
        sent[requestCommand] = nil
        requested, message = replication:RequestSnapshot(configId)
        assert.is_nil(requested)
        assert.matches('changed since the last successful pull', message)
        assert.is_nil(sent[requestCommand])
    end)

    it('rejects a pull after local priority edits survive a restart and can explicitly replace them', function()
        Deliver(snapshotCommand, Reply(1, true), publisherName)
        follower.listRows.armor.players[1] = '7-00000002'
        replication:Stop()
        follower.service = Service({lists, follower.configs}, {lists, follower.listRows}, follower.localDb)
        replication:Start()

        sent[requestCommand] = nil
        local requested, message = replication:RequestSnapshot(configId)
        assert.is_nil(requested)
        assert.matches('changed since the last successful pull', message)
        assert.is_nil(sent[requestCommand])
        assert.equals('7-00000002', follower.listRows.armor.players[1])
        assert.equals(1, #follower.service:GetCheckpoints(configId))

        local reply = Reply(2, true)
        follower.listRows.armor.players[5] = '7-00000003'
        Deliver(snapshotCommand, reply, publisherName)
        assert.equals('7-00000003', follower.listRows.armor.players[5])
        assert.equals(1, #follower.service:GetCheckpoints(configId))

        Deliver(snapshotCommand, Reply(2, true), publisherName)
        assert.equals('7-00000003', follower.listRows.armor.players[1])
        assert.is_nil(follower.listRows.armor.players[5])
        local history = follower.service:GetCheckpoints(configId)
        assert.equals(2, #history)
        assert(replication:RequestSnapshot(configId))
        assert(follower.service:RestoreCheckpoint(configId, history[1].id))
        assert.same({[1] = '7-00000002', [5] = '7-00000003'}, follower.listRows.armor.players)
    end)

    it('keeps the last accepted state when changing publishers', function()
        local first = Reply(1, true)
        Deliver(snapshotCommand, first, publisherName)
        follower.configs.raid.name = 'Local edit'
        assert(replication:SetPublisher(configId, otherName, generation + 1))

        sent[requestCommand] = nil
        local requested, message = replication:RequestSnapshot(configId)
        assert.is_nil(requested)
        assert.matches('changed since the last successful pull', message)
        assert.is_nil(sent[requestCommand])

        assert(replication:RequestSnapshot(configId, true))
        local reply = sent[requestCommand].payload
        assert.equals(otherName, sent[requestCommand].target)
        reply.sequence, reply.snapshot = 1, first.snapshot
        Deliver(snapshotCommand, reply, otherName)
        assert.equals('Publisher configuration', follower.configs.raid.name)
    end)

    it('publishes and pulls from chat, reports conflicts, and restores the local checkpoint', function()
        local messages = CaptureMessages()
        UseClient(publisher)
        publisher.configs.raid.name = 'Friday Raid'
        __WOW_Input('/cleo replication publisher "Friday Raid" 7 "Mira Birch"')
        __WOW_Input('/cleo replication publish "Friday Raid"')
        assert.matches('Published the saved snapshot for Friday Raid.', messages(), 1, true)

        UseClient(follower)
        follower.configs.raid.name = 'My Local Raid'
        __WOW_Input('/cleo replication publisher "My Local Raid" 7 "Mira Birch"')
        __WOW_Input('/cleo replication replace "My Local Raid"')
        __WOW_Input('/cleo replication status raid')
        assert.matches('Publisher Mira Birch (generation 7)', messages(), 1, true)
        assert.matches('Waiting for a snapshot reply.', messages(), 1, true)
        assert.equals(publisherName, sent[requestCommand].target)
        local request = sent[requestCommand].payload

        UseClient(publisher)
        Deliver(requestCommand, request, followerName)
        UseClient(follower)
        Deliver(snapshotCommand, sent[snapshotCommand].payload, publisherName)
        assert.matches('Snapshot received for My Local Raid.', messages(), 1, true)
        assert.equals('Friday Raid', follower.configs.raid.name)
        local checkpoint = follower.service:GetCheckpoints(configId)[1].id
        assert.matches('Undo checkpoint ' .. checkpoint, messages(), 1, true)

        __WOW_Input('/cleo rm')
        __WOW_Input('/cleo replication checkpoints raid')
        inRaid = true
        __WOW_Input('/cleo replication restore raid ' .. checkpoint)
        assert.equals('Friday Raid', follower.configs.raid.name)
        assert.matches('Finish the active raid or loot session', messages(), 1, true)
        inRaid = false
        __WOW_Input('/cleo replication restore raid ' .. checkpoint)
        assert.equals('My Local Raid', follower.configs.raid.name)
        assert.matches('Restored a checkpoint for Friday Raid.', messages(), 1, true)
    end)

    it('rejects ambiguous configuration names and supports enrolling a missing configuration by ID', function()
        local messages = CaptureMessages()
        follower.configs.other = {name = 'local configuration'}
        __WOW_Input('/cleo replication publisher "Local Configuration" 7 "Mira Birch"')
        assert.matches('More than one configuration has that name', messages(), 1, true)
        assert.is_nil(replication:GetPublisher(configId))

        local id = '12345678-1234-1234-1234-123456789ABC'
        UseClient(publisher)
        publisher.configs[id] = {name = 'Imported Raid'}
        __WOW_Input('/cleo replication publisher ' .. id .. ' 1 "Mira Birch"')
        __WOW_Input('/cleo replication publish ' .. id)

        UseClient(follower)
        __WOW_Input('/cleo replication publisher ' .. id:lower() .. ' 1 "Mira Birch"')
        __WOW_Input('/cleo replication replace ' .. id)
        local request = sent[requestCommand].payload
        assert.equals(id, request.configId)
        UseClient(publisher)
        Deliver(requestCommand, request, followerName)
        UseClient(follower)
        Deliver(snapshotCommand, sent[snapshotCommand].payload, publisherName)
        assert.equals('Imported Raid', follower.configs[id].name)
    end)

    it('reports that a requested replacement was rejected after a local edit', function()
        local messages = CaptureMessages()
        __WOW_Input('/cleo replication publisher raid 7 "Mira Birch"')
        __WOW_Input('/cleo replication replace raid')
        local reply = sent[requestCommand].payload
        reply.sequence = 1
        reply.snapshot = assert(publisher.service:CaptureConfigurationSnapshot(configId))
        follower.configs.raid.name = 'A newer local edit'
        Deliver(snapshotCommand, reply, publisherName)
        assert.matches('changed after the snapshot request', messages(), 1, true)
        assert.equals('A newer local edit', follower.configs.raid.name)
        assert.equals(0, #follower.service:GetCheckpoints(configId))
    end)

    it('lets the owner publish directly and the follower approve the owner without entering a generation', function()
        local messages = CaptureMessages()
        SetOwners(publisher, publisherGuid)
        SetOwners(follower, publisherGuid)
        UseClient(publisher)
        assert.is_nil(replication:GetPublisher(configId))
        __WOW_Input('/cleo replication publish raid')
        local status = assert(replication:GetStatus(configId))
        assert.equals(publisherName, status.publisher)
        assert.equals(1, status.generation)
        assert.is_true(status.published)

        UseClient(follower)
        local frame = OpenOwnerApproval()
        assert.matches('Trust Mira Birch', frame.text:GetText(), 1, true)
        assert.is_nil(replication:GetPublisher(configId))
        ApproveOwner(frame)
        assert.matches('Approved Mira Birch', messages(), 1, true)
        __WOW_Input('/cleo replication replace raid')
        assert.equals(1, sent[requestCommand].payload.generation)
        assert.equals(publisherName, sent[requestCommand].target)
        local request = sent[requestCommand].payload
        UseClient(publisher)
        Deliver(requestCommand, request, followerName)
        UseClient(follower)
        Deliver(snapshotCommand, sent[snapshotCommand].payload, publisherName)
        assert.equals('Publisher configuration', follower.configs.raid.name)
    end)

    it('rejects an owner proposal if the saved owner changes before approval', function()
        local messages = CaptureMessages()
        SetOwners(follower, publisherGuid)
        local frame = OpenOwnerApproval()
        SetOwners(follower, otherGuid)
        ApproveOwner(frame)
        assert.matches('owner changed during publisher approval', messages(), 1, true)
        assert.is_nil(replication:GetPublisher(configId))
        assert.is_nil(sent[requestCommand])
    end)

    it('cannot derive a publisher from a missing, ambiguous, or out-of-guild owner', function()
        local candidate, message = replication:GetOwnerCandidate(configId)
        assert.is_nil(candidate)
        assert.matches('lacks a unique owner', message)

        SetOwners(follower, publisherGuid, 'Player-7-00000099')
        candidate, message = replication:GetOwnerCandidate(configId)
        assert.is_nil(candidate)
        assert.matches('lacks a unique owner', message)

        SetOwners(follower, 'Player-7-00000099')
        candidate, message = replication:GetOwnerCandidate(configId)
        assert.is_nil(candidate)
        assert.matches('missing from the guild roster', message)

        follower.configs.raid = nil
        candidate, message = replication:GetOwnerCandidate(configId)
        assert.is_nil(candidate)
        assert.matches('Load a trusted copy or select a publisher', message)
        assert.is_nil(replication:GetPublisher(configId))
    end)

    it('keeps an explicit publisher and never establishes authority from an incoming request', function()
        UseClient(publisher)
        SetOwners(publisher, publisherGuid)
        local request = {
            version = protocolVersion, configId = configId, generation = 1,
            cid = '12345678-1234-1234-1234-123456789ABC',
        }
        Deliver(requestCommand, request, followerName)
        assert.is_nil(sent[snapshotCommand])
        assert.is_nil(replication:GetPublisher(configId))

        assert(replication:SetPublisher(configId, otherName, generation))
        assert.is_nil(replication:PublishSnapshot(configId))
        assert.is_nil(replication:GetOwnerCandidate(configId))
        assert.equals(otherName, replication:GetPublisher(configId))
    end)
end)
