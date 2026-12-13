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
local ProtocolVersion, RequestLifetime, DiscoveryLifetime = 7, 120, 10
local RelayRetryDelay = 20
local AutomaticPullInterval, AutomaticPullJitter = 90, 30
local UnsavedEdits = 'Save or revert pending edits in Lists before pulling a guild copy'
local RequestCommand, SnapshotCommand = C.Commands.ReplicationSnapshotRequest, C.Commands.ReplicationSnapshotResponse
local DiscoveryRequest, DiscoveryOffer = C.Commands.ReplicationDiscoveryRequest, C.Commands.ReplicationDiscoveryOffer

function Replication:IsRunning()
    return self.subscriptions ~= nil
end

function Replication:Start()
    if self:IsRunning() then return end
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

local function CancelRelayRetry(source)
    local timer = source.retryTimer
    source.retryTimer = nil
    if timer then AddOn:CancelTimer(timer) end
end

local function CompleteGuildPull(self, pull, applied, result, unchanged, datesChanged)
    if self.guildPull ~= pull then return end
    self.guildPull = nil
    if pull.timer then AddOn:CancelTimer(pull.timer) end
    for _, source in pairs(pull.sources or {}) do CancelRelayRetry(source) end
    if pull.discovery and self.discovery == pull.discovery then
        self.discovery = nil
        AddOn:CancelTimer(pull.discovery.timer)
    end
    if applied and not pull.automatic then
        pull.service:SetAutomaticPullPaused(pull.configId, pull.replacementGuid ~= nil)
    end
    if applied and not unchanged then AddOn:ListsModule():Refresh() end
    pull.onResult(applied, result, unchanged or datesChanged)
end

local function IsGuildPullCurrent(self, pull)
    if self.guildPull ~= pull then return false end
    if pull.pause ~= pull.service:GetAutomaticPullPause(pull.configId) then
        CompleteGuildPull(self, pull, nil, 'The configuration was restored while the guild pull was pending')
        return false
    end
    return true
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
    self.subscriptions = nil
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

function Replication:GetStatus(configId)
    local guild, service = ExchangeContext(self)
    if not guild then return nil, 'Replication is unavailable' end
    local pull = self.guildPull
    return {guildPull = pull and pull.configId == configId and pull.guild == guild and pull.service == service
        and pull.pause == service:GetAutomaticPullPause(configId)}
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

local function StartSnapshotRequests(self, pull)
    pull.expires = GetTime() + RequestLifetime
    pull.timer = AddOn:ScheduleTimer(function()
        CompleteGuildPull(self, pull, nil, 'Timed out while waiting for guild copies')
    end, RequestLifetime)
end

local function RequestRelay(self, pull, fingerprint, source)
    local relay = source.relays[source.nextRelay]
    source.nextRelay = source.nextRelay + 1
    source.current, source.awaiting[relay.guid] = relay.guid, true

    if source.relays[source.nextRelay] then
        local timer
        timer = AddOn:ScheduleTimer(function()
            if source.retryTimer ~= timer then return end
            source.retryTimer = nil
            local guild, service = ExchangeContext(self)
            if guild == pull.guild and service == pull.service and GetTime() < pull.expires and IsGuildPullCurrent(self, pull) then
                RequestRelay(self, pull, fingerprint, source)
            end
        end, RelayRetryDelay)
        source.retryTimer = timer
    end

    self:Send(relay.name, RequestCommand, {
        version = ProtocolVersion, configId = pull.configId, cid = pull.cid, fingerprint = fingerprint,
    })
end

local function RequestGuildCopies(self, pull, peers, reason)
    if not IsGuildPullCurrent(self, pull) then return end
    if not peers then return CompleteGuildPull(self, pull, nil, reason) end
    local sources = {}
    for guid, peer in pairs(peers) do
        local source = sources[peer.fingerprint] or {relays = {}, awaiting = {}, nextRelay = 1}
        source.relays[#source.relays + 1] = {guid = guid, name = peer.name}
        sources[peer.fingerprint] = source
    end
    if not next(sources) then return CompleteGuildPull(self, pull, nil, 'No guildmate offered a saved copy') end

    pull.sources, pull.snapshots = sources, {}
    StartSnapshotRequests(self, pull)
    for fingerprint, source in pairs(sources) do
        table.sort(source.relays, function(first, second) return first.name < second.name end)
        RequestRelay(self, pull, fingerprint, source)
    end
end

local function StartGuildPull(self, configId, onResult, automatic, guildmate)
    if not ValidConfigId(configId) then return nil, 'Invalid configuration ID' end
    local guild, service = ExchangeContext(self)
    if not guild then return nil, 'Replication is unavailable' end
    local member
    if guildmate then
        member = GuildMember(guildmate)
        if not member or member.guid == AddOn.player.guid then return nil, 'Choose another player on the guild roster' end
    end
    if not automatic then CancelAutomaticPull(self) end
    if self.guildPull and IsGuildPullCurrent(self, self.guildPull) then return nil, 'A guild pull is already in progress' end
    local pause = service:GetAutomaticPullPause(configId)
    if automatic and pause then return nil, 'Automatic guild pulls are paused for this configuration' end
    if AddOn:ListsModule():HasUnsavedEdits() then return nil, UnsavedEdits end
    local base, message = service:CaptureConfigurationSnapshot(configId)
    if not base then return nil, message end

    local pull = {
        guild = guild, service = service, configId = configId, base = base, cid = Util.UUID.UUID(),
        onResult = onResult, automatic = automatic, pause = pause,
    }
    self.guildPull = pull
    if member then
        pull.replacementGuid = member.guid
        StartSnapshotRequests(self, pull)
        self:Send(member.name, RequestCommand, {version = ProtocolVersion, configId = configId, cid = pull.cid})
        return true
    end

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

function Replication:PullFromGuild(configId, onResult, automatic)
    return StartGuildPull(self, configId, onResult, automatic)
end

function Replication:ReplaceFromGuildmate(configId, guildmate, onResult)
    if not Util.Strings.IsSet(guildmate) then return nil, 'Specify the guildmate whose copy you want to use' end
    return StartGuildPull(self, configId, onResult, false, guildmate)
end

function Replication:CheckNextGuildConfiguration()
    if not AddOn:ReplicationModeEnabled() then return end
    local guild, service = ExchangeContext(self)
    if not guild or (self.guildPull and IsGuildPullCurrent(self, self.guildPull)) or self.discovery then return end
    local first, nextId, previous = nil, nil, self.lastAutomaticConfigId
    for id, config in pairs(service.Configuration.db) do
        if ValidConfigId(id) and type(config) == 'table' and Util.Strings.IsSet(config.name)
            and not service:GetAutomaticPullPause(id) then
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

function Replication:OnSnapshotRequest(sender, request)
    if not ValidEnvelope(request) then return end
    local expected = request.fingerprint
    if expected ~= nil and not ValidFingerprint(expected) then return end
    local guild, service = ExchangeContext(self)
    if not guild then return end

    local member = GuildMember(sender)
    if not member or member.guid == AddOn.player.guid then return end
    local snapshot, _, fingerprint = service:CapturePublishableConfigurationSnapshot(request.configId, expected ~= nil)
    self:Send({
        target = member.name, command = SnapshotCommand, prio = 'BULK', data = {{
            version = ProtocolVersion, configId = request.configId, cid = request.cid,
            fingerprint = expected, snapshot = expected == fingerprint and snapshot or nil,
        }},
    })
end

local function ApplyGuildCopy(self, pull, snapshot, requireNewer)
    if AddOn:ListsModule():HasUnsavedEdits() then return CompleteGuildPull(self, pull, nil, UnsavedEdits) end
    local applied, result, datesChanged = pull.service:ApplyConfigurationSnapshot(pull.configId, snapshot, pull.base, requireNewer)
    CompleteGuildPull(self, pull, applied, result, nil, datesChanged)
end

function Replication:OnSnapshot(sender, reply)
    if not ValidEnvelope(reply) then return end
    local guild, service = ExchangeContext(self)
    if not guild then return end
    local pull = self.guildPull
    if not pull or not pull.expires or guild ~= pull.guild or service ~= pull.service or reply.cid ~= pull.cid
        or reply.configId ~= pull.configId or GetTime() >= pull.expires then return end
    if not IsGuildPullCurrent(self, pull) then return end
    local member = GuildMember(sender)
    if not member then return end
    if pull.replacementGuid then
        if member.guid ~= pull.replacementGuid or reply.fingerprint ~= nil then return end
        if reply.snapshot == nil then return CompleteGuildPull(self, pull, nil, 'That guildmate has no valid saved copy') end
        return ApplyGuildCopy(self, pull, reply.snapshot, false)
    end

    if not ValidFingerprint(reply.fingerprint) then return end
    local fingerprint = reply.fingerprint
    local source = pull.sources[fingerprint]
    if not source or not source.awaiting[member.guid] then return end
    local unavailable
    if reply.snapshot == nil then
        unavailable = "A guildmate's offered copy is no longer available"
    elseif service:ConfigurationSnapshotFingerprint(pull.configId, reply.snapshot) ~= fingerprint then
        unavailable = 'A guildmate returned a copy that did not match their offer'
    end
    if unavailable then
        source.awaiting[member.guid] = nil
        if member.guid == source.current and source.relays[source.nextRelay] then
            CancelRelayRetry(source)
            RequestRelay(self, pull, fingerprint, source)
        elseif not next(source.awaiting) then
            CompleteGuildPull(self, pull, nil, unavailable)
        end
        return
    end

    CancelRelayRetry(source)
    pull.snapshots[fingerprint], pull.sources[fingerprint] = reply.snapshot, nil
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
    ApplyGuildCopy(self, pull, chosen, true)
end
