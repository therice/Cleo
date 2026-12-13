--- @type AddOn
local _, AddOn = ...
local C = AddOn.Constants
local Util = AddOn:GetLibrary('Util')
local Logging = AddOn:GetLibrary('Logging')
local GuildStorage = AddOn:GetLibrary('GuildStorage')
local Player = AddOn.Package('Models').Player
local Comm = AddOn.RequireOnUse('Core.Comm')
local Replication = AddOn.Instance('Models.Replication.Engine', function() return {} end)

local Prefix = C.CommPrefixes.Replication
local ProtocolVersion, RequestLifetime, DiscoveryLifetime = 6, 120, 10
local AutomaticPullInterval, AutomaticPullJitter = 90, 30
local UnsavedEdits = 'Save or revert pending edits in Lists before pulling a guild copy'
local InitialGeneration = 1
local RequestCommand, SnapshotCommand = C.Commands.ReplicationSnapshotRequest, C.Commands.ReplicationSnapshotResponse
local DiscoveryRequest, DiscoveryOffer = C.Commands.ReplicationDiscoveryRequest, C.Commands.ReplicationDiscoveryOffer

function Replication:IsRunning()
    return self.pending ~= nil
end

function Replication:Start()
    if self:IsRunning() then return end
    self.pending = {}
    self.Send = Comm():GetSender(Prefix)
    self.subscriptions = Comm():BulkSubscribe(Prefix, {
        [DiscoveryRequest] = function(data, sender, _, channel)
            if channel == C.Channels.Guild and type(data) == 'table' then
                self:OnDiscoveryRequest(sender, data[1])
            end
        end,
        [DiscoveryOffer] = function(data, sender, _, channel)
            if channel == C.Channels.Whisper and type(data) == 'table' then
                self:OnDiscoveryOffer(sender, data[1])
            end
        end,
        [RequestCommand] = function(data, sender, _, channel)
            if channel == C.Channels.Whisper and type(data) == 'table' then
                self:OnSnapshotRequest(sender, data[1])
            end
        end,
        [SnapshotCommand] = function(data, sender, _, channel)
            if channel == C.Channels.Whisper and type(data) == 'table' then
                self:OnSnapshot(sender, data[1])
            end
        end,
    })
    local timer
    timer = AddOn:ScheduleRepeatingTimer(function()
        if self.automaticTimer == timer then self:CheckNextGuildConfiguration() end
    end, AutomaticPullInterval + math.random(0, AutomaticPullJitter))
    self.automaticTimer = timer
end

local function CompleteGuildPull(self, pull, applied, result, current)
    if self.guildPull ~= pull then return end
    self.guildPull = nil
    if pull.timer then AddOn:CancelTimer(pull.timer) end
    if pull.discovery and self.discovery == pull.discovery then
        self.discovery = nil
        AddOn:CancelTimer(pull.discovery.timer)
    end
    pull.onResult(applied, result, current)
end

local function CancelAutomaticPull(self)
    local pull = self.guildPull
    if pull and pull.automatic then
        CompleteGuildPull(self, pull, nil, 'Background guild pull stopped')
    end
end

function Replication:Stop()
    if not self:IsRunning() then return end
    AddOn.Unsubscribe(self.subscriptions)
    self.pending, self.subscriptions = nil, nil
    if self.automaticTimer then AddOn:CancelTimer(self.automaticTimer) end
    self.automaticTimer, self.lastAutomaticConfigId = nil, nil
    if self.guildPull then CompleteGuildPull(self, self.guildPull, nil, 'Guild pull stopped') end
    local discovery = self.discovery
    if discovery then
        self.discovery = nil
        AddOn:CancelTimer(discovery.timer)
        discovery.onComplete(nil, 'Guild discovery stopped')
    end
end

local function ValidConfigId(id)
    return Util.Strings.IsSet(id) and not id:find('[.:]')
end

local function ValidFingerprint(value)
    return type(value) == 'string' and #value == 64 and value:match('^[0-9a-f]+$') ~= nil
end

local function PositiveInteger(value)
    return type(value) == 'number' and value > 0 and value < 2^53 and value % 1 == 0
end

local function GuildMember(name)
    local fullName = AddOn:UnitName(name)
    local member = fullName and GuildStorage:GetMember(fullName)
    if not member or not AddOn.CanRead(member.guid) or not Player.IsPlayerGUID(member.guid) then return end

    -- Guild storage may fall back to a short name on clients that include realms.
    local rosterName = AddOn:UnitName(member.name)
    if rosterName and Util.Utf8.Utf8Lower(rosterName) == Util.Utf8.Utf8Lower(fullName) then
        return member
    end
end

local function ExchangeContext(self)
    local lists = AddOn:ListsModule()
    if not self:IsRunning() or not AddOn.player or IsInRaid() or lists:HasActiveConfiguration()
        or not IsInGuild() or not GuildStorage:IsStateCurrent() then return end

    local guild = GuildStorage:GetGuildName()
    local service = lists:GetService()
    if Util.Strings.IsSet(guild) and service.Configuration.ShouldPersist() then
        return guild, service
    end
end

local function FindPublisher(service, guild, configId)
    local state = service:GetConfigurationState(configId)
    return state and state.publishers and state.publishers[guild]
end

local function BindPublisher(self, service, guild, configId, member, generation)
    local state = service:GetConfigurationState(configId, true)
    local publishers = state.publishers or {}
    local current = publishers[guild]
    local publisher = {
        guid = member.guid, name = member.name, generation = generation, sequence = 0,
        lastSnapshot = current and current.lastSnapshot,
    }
    publishers[guild] = publisher
    state.publishers = publishers
    self.pending[configId] = nil
    return publisher
end

local function FindConfigurationOwner(service, configId)
    if not service.Configuration.db[configId] then
        return nil, 'Load a trusted copy or select a publisher by configuration ID'
    end
    local config = service.Configuration:Get(configId)
    local guid = config:GetOwnerGuid()
    guid = guid and Player.ParseGUID(guid)
    if not guid or Player.IsPlayerGUID(guid) ~= guid then
        return nil, 'The configuration lacks a unique owner'
    end

    local _, member = Util.Tables.FindFn(GuildStorage:GetMembers(), function(entry)
        return AddOn.CanRead(entry.guid) and entry.guid == guid
    end)
    if not member or not AddOn.CanRead(member.name) or not Util.Strings.IsSet(member.name) then
        return nil, 'The configuration owner is missing from the guild roster'
    end
    return member
end

local function OwnerCandidate(service, guild, configId)
    if FindPublisher(service, guild, configId) then return nil, 'A publisher is already configured' end
    local owner, message = FindConfigurationOwner(service, configId)
    if not owner then return nil, message end
    return {guild = guild, guid = owner.guid, name = owner.name, configId = configId}
end

--- Propose the local configuration owner for initial approval. Incoming messages never call this path.
function Replication:GetOwnerCandidate(configId)
    if not ValidConfigId(configId) then return nil, 'Invalid configuration ID' end
    local guild, service = ExchangeContext(self)
    if not guild then return nil, 'Replication is unavailable' end
    return OwnerCandidate(service, guild, configId)
end

function Replication:ApproveOwner(candidate)
    if type(candidate) ~= 'table' or not ValidConfigId(candidate.configId) then
        return nil, 'Invalid configuration ID'
    end
    local guild, service = ExchangeContext(self)
    if not guild then return nil, 'Replication is unavailable' end
    if guild ~= candidate.guild then return nil, 'Your guild changed during publisher approval' end

    local current, message = OwnerCandidate(service, guild, candidate.configId)
    if not current then return nil, message end
    if current.guid ~= candidate.guid then
        return nil, 'The configuration owner changed during publisher approval'
    end

    BindPublisher(self, service, guild, current.configId, current, InitialGeneration)
    return true, current.name
end

--- Bind a locally selected publisher. A new generation explicitly supersedes the previous binding.
function Replication:SetPublisher(configId, name, generation)
    if not ValidConfigId(configId) or not PositiveInteger(generation) then
        return nil, 'Invalid configuration ID or publisher generation'
    end

    local guild, service = ExchangeContext(self)
    if not guild then return nil, 'Replication is unavailable' end
    local member = GuildMember(name)
    if not member then return nil, 'Publisher is missing from the guild roster' end

    local current = FindPublisher(service, guild, configId)
    if current then
        if generation == current.generation and current.guid == member.guid then
            current.name = member.name
            return true
        end
        if generation <= current.generation then
            return nil, 'A publisher change requires a newer generation'
        end
    end

    BindPublisher(self, service, guild, configId, member, generation)
    return true
end

function Replication:GetPublisher(configId)
    local guild, service = ExchangeContext(self)
    local publisher = guild and FindPublisher(service, guild, configId)
    return publisher and publisher.name
end

function Replication:GetStatus(configId)
    local guild, service = ExchangeContext(self)
    if not guild then return nil, 'Replication is unavailable' end
    local publisher = FindPublisher(service, guild, configId)
    local pending, pull = self.pending[configId], self.guildPull
    return {
        publisher = publisher and publisher.name,
        generation = publisher and publisher.generation,
        published = publisher and publisher.guid == AddOn.player.guid and publisher.publishedSnapshot ~= nil,
        received = publisher and publisher.lastSnapshot ~= nil,
        pending = pending and pending.publisher == publisher and pending.service == service and pending.expires > GetTime(),
        guildPull = pull and pull.configId == configId and pull.guild == guild and pull.service == service,
    }
end

--- Make the current saved copy available to followers until the next successful publication.
function Replication:PublishSnapshot(configId)
    if not ValidConfigId(configId) then return nil, 'Invalid configuration ID' end
    local guild, service = ExchangeContext(self)
    if not guild then return nil, 'Replication is unavailable' end
    local publisher = FindPublisher(service, guild, configId)
    local owner, reason
    if not publisher then
        owner, reason = FindConfigurationOwner(service, configId)
        if not owner then return nil, reason end
    end
    local authority = publisher or owner
    if authority.guid ~= AddOn.player.guid then
        return nil, 'Only the configured publisher can publish this configuration'
    end

    local snapshot, message = service:CapturePublishableConfigurationSnapshot(configId)
    if not snapshot then return nil, message end
    publisher = publisher or BindPublisher(self, service, guild, configId, owner, InitialGeneration)
    publisher.publishedSnapshot = snapshot
    return true
end

local function RequestBase(service, configId, publisher, replaceLocal)
    if replaceLocal == true then return service:CaptureConfigurationSnapshot(configId) end

    local lastSnapshot = publisher.lastSnapshot
    if lastSnapshot then
        local matches, message = service:MatchesConfigurationSnapshot(configId, lastSnapshot)
        if matches then return lastSnapshot end
        return nil, message or 'Local configuration or lists changed since the last successful pull'
    end

    if service.Configuration.db[configId] or publisher.sequence > 0 then
        return nil, 'Local configuration has no replication baseline. Confirm replacement to start syncing.'
    end
    return service:CaptureConfigurationSnapshot(configId)
end

--- Fetch a snapshot while preserving local edits. Pass true to replace the current local copy once.
--- The requested replacement still checks for edits made before the reply arrives.
function Replication:RequestSnapshot(configId, replaceLocal, onResult)
    if not ValidConfigId(configId) then return nil, 'Invalid configuration ID' end
    local guild, service = ExchangeContext(self)
    if not guild then return nil, 'Replication is unavailable' end
    local publisher = FindPublisher(service, guild, configId)
    if not publisher then return nil, 'Approve the configuration owner or select a publisher before pulling' end
    local member = GuildMember(publisher.name)
    if not member or member.guid ~= publisher.guid or publisher.guid == AddOn.player.guid then
        return nil, 'No remote publisher is available for this configuration'
    end

    local base, message = RequestBase(service, configId, publisher, replaceLocal)
    if not base then return nil, message end
    CancelAutomaticPull(self)

    local cid = Util.UUID.UUID()
    self.pending[configId] = {
        cid = cid, service = service, publisher = publisher, base = base, expires = GetTime() + RequestLifetime,
        requireNewer = replaceLocal ~= true, onResult = onResult,
    }
    self:Send(member.name, RequestCommand, {
        version = ProtocolVersion, configId = configId, generation = publisher.generation, cid = cid,
    })
    return true
end

local function ValidEnvelope(payload)
    return type(payload) == 'table' and payload.version == ProtocolVersion and ValidConfigId(payload.configId)
        and type(payload.cid) == 'string' and #payload.cid == 36
end

local function Discover(self, configId, onComplete, knownFingerprint)
    if not ValidConfigId(configId) then return nil, 'Invalid configuration ID' end
    local guild, service = ExchangeContext(self)
    if not guild then return nil, 'Replication is unavailable' end
    if self.discovery then return nil, 'Guild discovery is already in progress' end

    local discovery = {
        cid = Util.UUID.UUID(), guild = guild, service = service, configId = configId,
        expires = GetTime() + DiscoveryLifetime, peers = {}, onComplete = onComplete,
    }
    self.discovery = discovery
    discovery.timer = AddOn:ScheduleTimer(function()
        if self.discovery ~= discovery then return end
        self.discovery = nil
        local currentGuild, currentService = ExchangeContext(self)
        if currentGuild == discovery.guild and currentService == discovery.service then
            discovery.onComplete(discovery.peers)
        else
            discovery.onComplete(nil, 'Guild discovery stopped')
        end
    end, DiscoveryLifetime)
    self:Send(C.guild, DiscoveryRequest, {
        version = ProtocolVersion, configId = configId, cid = discovery.cid, knownFingerprint = knownFingerprint,
    })
    return true
end

--- Report responding guildmates and the fingerprints of their copies by player GUID.
function Replication:Discover(configId, onComplete)
    if ValidConfigId(configId) then CancelAutomaticPull(self) end
    return Discover(self, configId, onComplete)
end

function Replication:OnDiscoveryRequest(sender, request)
    if not ValidEnvelope(request) then return end
    if request.knownFingerprint ~= nil and not ValidFingerprint(request.knownFingerprint) then return end
    local guild, service = ExchangeContext(self)
    if not guild then return end

    local member = GuildMember(sender)
    if not member or member.guid == AddOn.player.guid then return end
    local configId = request.configId
    if not service.Configuration.db[configId] then return end
    local _, _, fingerprint = service:CapturePublishableConfigurationSnapshot(configId, true)
    if not fingerprint or fingerprint == request.knownFingerprint then return end
    self:Send(member.name, DiscoveryOffer, {
        version = ProtocolVersion, configId = configId, cid = request.cid, fingerprint = fingerprint,
    })
end

function Replication:OnDiscoveryOffer(sender, offer)
    local discovery = self.discovery
    if not discovery or not ValidEnvelope(offer) or not ValidFingerprint(offer.fingerprint) or offer.cid ~= discovery.cid
        or offer.configId ~= discovery.configId or GetTime() >= discovery.expires then return end
    local guild, service = ExchangeContext(self)
    if guild ~= discovery.guild or service ~= discovery.service then return end

    local member = GuildMember(sender)
    if member and member.guid ~= AddOn.player.guid then
        discovery.peers[member.guid] = {name = member.name, fingerprint = offer.fingerprint}
    end
end

local function RequestGuildCopies(self, pull, peers, reason)
    if self.guildPull ~= pull then return end
    if not peers then return CompleteGuildPull(self, pull, nil, reason) end
    local sources = {}
    for guid, peer in pairs(peers) do
        local previous = sources[peer.fingerprint]
        if not previous or peer.name < previous.name then
            sources[peer.fingerprint] = {guid = guid, name = peer.name}
        end
    end
    if not next(sources) then return CompleteGuildPull(self, pull, nil, 'No guildmate offered a saved copy') end

    pull.sources, pull.snapshots = sources, {}
    pull.expires = GetTime() + RequestLifetime
    pull.timer = AddOn:ScheduleTimer(function()
        CompleteGuildPull(self, pull, nil, 'Timed out while waiting for guild copies')
    end, RequestLifetime)
    for fingerprint, source in pairs(sources) do
        self:Send(source.name, RequestCommand, {
            version = ProtocolVersion, configId = pull.configId, cid = pull.cid, fingerprint = fingerprint,
        })
    end
end

function Replication:PullFromGuild(configId, onResult, automatic)
    if not ValidConfigId(configId) then return nil, 'Invalid configuration ID' end
    local guild, service = ExchangeContext(self)
    if not guild then return nil, 'Replication is unavailable' end
    if not automatic then CancelAutomaticPull(self) end
    if self.guildPull then return nil, 'A guild pull is already in progress' end
    if AddOn:ListsModule():HasUnsavedEdits() then return nil, UnsavedEdits end
    local base, message = service:CaptureConfigurationSnapshot(configId)
    if not base then return nil, message end

    local pull = {
        guild = guild, service = service, configId = configId, base = base, cid = Util.UUID.UUID(),
        onResult = onResult, automatic = automatic,
    }
    self.guildPull = pull
    local fingerprint = automatic and service:ConfigurationSnapshotFingerprint(configId, base) or nil
    local requested, reason = Discover(self, configId, function(peers, discoveryError)
        RequestGuildCopies(self, pull, peers, discoveryError)
    end, fingerprint)
    if requested then
        pull.discovery = self.discovery
    else
        self.guildPull = nil
    end
    return requested, reason
end

function Replication:CheckNextGuildConfiguration()
    if not AddOn:ReplicationModeEnabled() then return end
    local guild, service = ExchangeContext(self)
    if not guild or self.discovery or self.guildPull then return end
    local now = GetTime()
    for _, pending in pairs(self.pending) do
        if pending.service == service and pending.expires > now then return end
    end

    local first, nextId, previous = nil, nil, self.lastAutomaticConfigId
    for id, config in pairs(service.Configuration.db) do
        if ValidConfigId(id) and type(config) == 'table' and Util.Strings.IsSet(config.name) then
            if not first or id < first then first = id end
            if (not previous or id > previous) and (not nextId or id < nextId) then nextId = id end
        end
    end
    local configId = nextId or first
    if not configId then return end

    local configName = service.Configuration.db[configId].name
    local requested = self:PullFromGuild(configId, function(applied, result)
        if applied and result then
            AddOn:Print(format('Updated %s from guild replication. Undo checkpoint %s.', configName, result))
        elseif result then
            Logging:Debug('Background guild pull for %s ended (%s)', configId, result)
        end
    end, true)
    if requested then self.lastAutomaticConfigId = configId end
end

local function ServeGuildCopy(self, service, sender, request)
    if request.generation ~= nil or not ValidFingerprint(request.fingerprint) then return end
    local member = GuildMember(sender)
    if not member or member.guid == AddOn.player.guid then return end
    local snapshot, _, fingerprint = service:CapturePublishableConfigurationSnapshot(request.configId, true)
    self:Send({
        target = member.name, command = SnapshotCommand, prio = 'BULK', data = {{
            version = ProtocolVersion, configId = request.configId, cid = request.cid,
            fingerprint = request.fingerprint, snapshot = request.fingerprint == fingerprint and snapshot or nil,
        }},
    })
end

local function ReceiveGuildCopy(self, guild, service, sender, reply)
    local pull = self.guildPull
    if not pull or not pull.sources or guild ~= pull.guild or service ~= pull.service or reply.cid ~= pull.cid
        or reply.configId ~= pull.configId or GetTime() >= pull.expires or not ValidFingerprint(reply.fingerprint) then return end
    local source = pull.sources[reply.fingerprint]
    local member = source and GuildMember(sender)
    if not member or member.guid ~= source.guid then return end
    if reply.snapshot == nil then return CompleteGuildPull(self, pull, nil, "A guildmate's offered copy is no longer available") end
    if service:ConfigurationSnapshotFingerprint(pull.configId, reply.snapshot) ~= reply.fingerprint then
        return CompleteGuildPull(self, pull, nil, 'A guildmate returned a copy that did not match their offer')
    end
    pull.snapshots[reply.fingerprint], pull.sources[reply.fingerprint] = reply.snapshot, nil
    if next(pull.sources) then return end

    local chosen, reason = service:SelectConfigurationSnapshot(pull.configId, pull.base, pull.snapshots)
    if reason then
        if pull.automatic then Logging:Warn('Keeping the local configuration %s (%s)', pull.configId, reason) end
        return CompleteGuildPull(self, pull, nil, reason)
    end
    if not chosen then
        local matches, message = service:MatchesConfigurationSnapshot(pull.configId, pull.base)
        if not matches then
            return CompleteGuildPull(self, pull, nil, message or 'Local configuration or lists changed after the snapshot request')
        end
        return CompleteGuildPull(self, pull, true, nil, true)
    end
    if AddOn:ListsModule():HasUnsavedEdits() then return CompleteGuildPull(self, pull, nil, UnsavedEdits) end
    local applied, result = service:ApplyConfigurationSnapshot(pull.configId, chosen, pull.base, true)
    if applied then AddOn:ListsModule():Refresh() end
    CompleteGuildPull(self, pull, applied, result)
end

function Replication:OnSnapshotRequest(sender, request)
    if not ValidEnvelope(request) then return end
    local guild, service = ExchangeContext(self)
    if not guild then return end
    if request.fingerprint ~= nil then return ServeGuildCopy(self, service, sender, request) end

    local configId = request.configId
    local publisher = FindPublisher(service, guild, configId)
    if not publisher or publisher.guid ~= AddOn.player.guid or publisher.generation ~= request.generation
        or not publisher.publishedSnapshot or not service.Configuration.db[configId] then return end
    local requester = GuildMember(sender)
    if not requester or requester.guid == publisher.guid then return end

    local sequence = publisher.sequence + 1
    if not PositiveInteger(sequence) then return end
    publisher.sequence = sequence
    self:Send({
        target = requester.name, command = SnapshotCommand, prio = 'BULK',
        data = {{
            version = ProtocolVersion, configId = configId, generation = publisher.generation, cid = request.cid,
            sequence = sequence, snapshot = publisher.publishedSnapshot,
        }},
    })
end

function Replication:OnSnapshot(sender, reply)
    if not ValidEnvelope(reply) then return end
    local guild, service = ExchangeContext(self)
    if not guild then return end
    if reply.fingerprint ~= nil then return ReceiveGuildCopy(self, guild, service, sender, reply) end
    if not PositiveInteger(reply.sequence) then return end

    local configId = reply.configId
    local pending = self.pending[configId]
    if not pending or pending.cid ~= reply.cid or pending.service ~= service then return end
    if GetTime() >= pending.expires then
        self.pending[configId] = nil
        return
    end

    local publisher = FindPublisher(service, guild, configId)
    if publisher ~= pending.publisher or reply.generation ~= publisher.generation
        or reply.sequence <= publisher.sequence then return end
    local member = GuildMember(sender)
    if not member or member.guid ~= publisher.guid then return end

    self.pending[configId] = nil
    local applied, result, actualSnapshot = service:ApplyConfigurationSnapshot(configId, reply.snapshot, pending.base, pending.requireNewer)
    if not applied then
        Logging:Warn('Guild replication snapshot for %s was rejected (%s)', configId, result)
        if pending.onResult then pending.onResult(nil, result) end
        return
    end

    publisher.sequence = reply.sequence
    publisher.lastSnapshot = actualSnapshot or {data = reply.snapshot.data, hash = reply.snapshot.hash}
    AddOn:ListsModule():Refresh()
    if pending.onResult then pending.onResult(true, result) end
end
