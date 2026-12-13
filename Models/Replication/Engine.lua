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
local ProtocolVersion, RequestLifetime = 2, 120
local RequestCommand, SnapshotCommand = C.Commands.ReplicationSnapshotRequest, C.Commands.ReplicationSnapshotResponse

function Replication:IsRunning()
    return self.pending ~= nil
end

function Replication:Start()
    if self:IsRunning() then return end
    self.pending = {}
    self.Send = Comm():GetSender(Prefix)
    self.subscriptions = Comm():BulkSubscribe(Prefix, {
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
end

function Replication:Stop()
    if not self:IsRunning() then return end
    AddOn.Unsubscribe(self.subscriptions)
    self.pending, self.subscriptions = nil, nil
end

local function ValidConfigId(id)
    return Util.Strings.IsSet(id) and not id:find('[.:]')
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

--- Bind a locally selected publisher. A new generation explicitly supersedes the previous binding.
function Replication:SetPublisher(configId, name, generation)
    if not ValidConfigId(configId) or not PositiveInteger(generation) then
        return nil, 'Invalid configuration ID or publisher generation'
    end

    local guild, service = ExchangeContext(self)
    if not guild then return nil, 'Replication is unavailable' end
    local member = GuildMember(name)
    if not member then return nil, 'Publisher is missing from the guild roster' end

    local state = service:GetConfigurationState(configId, true)
    local publishers = state.publishers or {}
    local current = publishers[guild]
    if current then
        if generation == current.generation and current.guid == member.guid then
            current.name = member.name
            return true
        end
        if generation <= current.generation then
            return nil, 'A publisher change requires a newer generation'
        end
    end

    publishers[guild] = {
        guid = member.guid, name = member.name, generation = generation, sequence = 0,
        lastSnapshot = current and current.lastSnapshot,
    }
    state.publishers = publishers
    self.pending[configId] = nil
    return true
end

local function FindPublisher(service, guild, configId)
    local state = service:GetConfigurationState(configId)
    return state and state.publishers and state.publishers[guild]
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
    local pending = self.pending[configId]
    return {
        publisher = publisher and publisher.name,
        generation = publisher and publisher.generation,
        published = publisher and publisher.guid == AddOn.player.guid and publisher.publishedSnapshot ~= nil,
        received = publisher and publisher.lastSnapshot ~= nil,
        pending = pending and pending.publisher == publisher and pending.service == service and pending.expires > GetTime(),
    }
end

--- Make the current saved copy available to followers until the next successful publication.
function Replication:PublishSnapshot(configId)
    if not ValidConfigId(configId) then return nil, 'Invalid configuration ID' end
    local guild, service = ExchangeContext(self)
    if not guild then return nil, 'Replication is unavailable' end
    local publisher = FindPublisher(service, guild, configId)
    if not publisher or publisher.guid ~= AddOn.player.guid then
        return nil, 'Only the configured publisher can publish this configuration'
    end

    local snapshot, message = service:CapturePublishableConfigurationSnapshot(configId)
    if not snapshot then return nil, message end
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
    local member = publisher and GuildMember(publisher.name)
    if not member or member.guid ~= publisher.guid or publisher.guid == AddOn.player.guid then
        return nil, 'No remote publisher is available for this configuration'
    end

    local base, message = RequestBase(service, configId, publisher, replaceLocal)
    if not base then return nil, message end

    local cid = Util.UUID.UUID()
    self.pending[configId] = {
        cid = cid, service = service, publisher = publisher, base = base, expires = GetTime() + RequestLifetime,
        onResult = onResult,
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

function Replication:OnSnapshotRequest(sender, request)
    if not ValidEnvelope(request) then return end
    local guild, service = ExchangeContext(self)
    if not guild then return end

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
    if not ValidEnvelope(reply) or not PositiveInteger(reply.sequence) then return end
    local guild, service = ExchangeContext(self)
    if not guild then return end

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
    local applied, result = service:ApplyConfigurationSnapshot(configId, reply.snapshot, pending.base)
    if not applied then
        Logging:Warn('Guild replication snapshot for %s was rejected (%s)', configId, result)
        if pending.onResult then pending.onResult(nil, result) end
        return
    end

    publisher.sequence = reply.sequence
    publisher.lastSnapshot = {data = reply.snapshot.data, hash = reply.snapshot.hash}
    AddOn:ListsModule():Refresh()
    if pending.onResult then pending.onResult(true, result) end
end
