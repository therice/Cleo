--- @type AddOn
local _, AddOn = ...
local C = AddOn.Constants
local Dialog = AddOn:GetLibrary('Dialog')
local Util = AddOn:GetLibrary('Util')
local Replication = AddOn.RequireOnUse('Models.Replication.Engine')

local UuidPattern = '^' .. string.rep('%x', 8) .. string.rep('%-' .. string.rep('%x', 4), 3)
    .. '%-' .. string.rep('%x', 12) .. '$'

local function FindConfiguration(service, reference)
    local configurations = service.Configuration.db
    local id = reference
    if reference:match(UuidPattern) and not configurations[id] then id = id:upper() end
    if configurations[id] then return id, configurations[id].name end

    local name = Util.Utf8.Utf8Lower(reference)
    local matchingId, matchingName
    for configId, config in pairs(configurations) do
        if Util.Strings.IsSet(config.name) and Util.Utf8.Utf8Lower(config.name) == name then
            if matchingId then return nil, 'More than one configuration has that name. Use its ID.' end
            matchingId, matchingName = configId, config.name
        end
    end
    if matchingId then return matchingId, matchingName end
    if service:GetConfigurationState(id) or reference:match(UuidPattern) then return id, id end
    return nil, 'Configuration not found. Use its full quoted name or ID.'
end

local function ShowUsage(self)
    self:Print('Use /cleo rm to toggle guild replication.')
    self:Print('Use a configuration ID or put its full name in quotes.')
    self:Print('/cleo replication status|discover|owner|publish|pull|replace|checkpoints <configuration>')
    self:Print('/cleo replication publisher <configuration> <generation> "Full Character Name"')
    self:Print('/cleo replication restore <configuration> <checkpoint ID>')
    self:Print('Pull checks with online guildmates. Replace explicitly uses the configured publisher.')
end

local function ShowStatus(self, configId, name)
    self:Print(format('Configuration %s (%s)', name, configId))
    if not self:ReplicationModeEnabled() then
        self:Print('Replication is off. Use /cleo rm to enable it.')
        return
    end
    local status, message = Replication():GetStatus(configId)
    if not status then return self:PrintWarning(message) end
    if status.publisher then
        self:Print(format('Publisher %s (generation %d)', status.publisher, status.generation))
        if status.published then self:Print('A published snapshot is available on this character.') end
        if status.received then self:Print('A previously accepted snapshot is available for comparison.') end
    end
    if status.guildPull then
        self:Print('Waiting for guild copies.')
    else
        self:Print(status.pending and 'Waiting for a snapshot reply.' or 'No snapshot request is pending.')
    end
end

local function RequestSnapshot(self, configId, name, replaceLocal)
    local function OnResult(applied, result, current)
        if current then
            self:Print(format('The saved copy of %s is current among guild replies.', name))
        elseif applied then
            self:Print(format('Snapshot received for %s.', name))
            if result then self:Print(format('Undo checkpoint %s', result)) end
        else
            self:PrintWarning(result)
        end
    end
    local requested, message
    if replaceLocal then
        requested, message = Replication():RequestSnapshot(configId, true, OnResult)
    else
        requested, message = Replication():PullFromGuild(configId, OnResult)
    end
    if requested then
        self:Print(format('Requested a copy of %s. Check with /cleo replication status %s.', name, configId))
    else
        self:PrintWarning(message)
    end
end

local function DiscoverCopies(self, configId, name)
    local requested, message = Replication():Discover(configId, function(peers, reason)
        if not peers then return self:PrintWarning(reason) end
        local names = {}
        for _, peer in pairs(peers) do names[#names + 1] = peer.name end
        table.sort(names)
        if #names == 0 then return self:Print(format('No guildmate offered a saved copy of %s.', name)) end
        self:Print(format('Guildmates with a saved copy of %s include %s.', name, table.concat(names, ', ')))
    end)
    if not requested then return self:PrintWarning(message) end
    self:Print(format('Looking for guildmates with a saved copy of %s.', name))
end

function AddOn:ConfirmReplicationOwner(candidate)
    local approved, name = Replication():ApproveOwner(candidate)
    if not approved then return self:PrintWarning(name) end
    self:Print(format('Approved %s as publisher for %s.', name, candidate.configurationName))
end

local ArgumentCounts = {
    status = 0, discover = 0, owner = 0, publisher = 2, publish = 0, pull = 0, replace = 0, checkpoints = 0, restore = 1,
}

function AddOn:HandleReplicationCommand(action, reference, ...)
    action = action and action:lower()
    if not action or action == 'help' then return ShowUsage(self) end
    if not Util.Strings.IsSet(reference) or ArgumentCounts[action] ~= select('#', ...) then
        return ShowUsage(self)
    end

    local lists = self:ListsModule()
    local service = lists:GetService()
    local configId, name = FindConfiguration(service, reference)
    if not configId then return self:PrintWarning(name) end

    if action == 'status' then
        ShowStatus(self, configId, name)
    elseif action == 'checkpoints' then
        local checkpoints = service:GetCheckpoints(configId)
        if #checkpoints == 0 then return self:Print('No checkpoints for this configuration.') end
        for _, checkpoint in ipairs(checkpoints) do
            self:Print(format('%s  %s', date('%Y-%m-%d %H:%M:%S', checkpoint.timestamp), checkpoint.id))
        end
    elseif action == 'restore' then
        if IsInRaid() or lists:HasActiveConfiguration() then
            return self:PrintWarning('Finish the active raid or loot session before restoring a checkpoint.')
        end
        local restored, result = service:RestoreCheckpoint(configId, ...)
        if not restored then return self:PrintWarning(result) end
        lists:Refresh()
        self:Print(format('Restored a checkpoint for %s.', name))
        if result then self:Print(format('Undo checkpoint %s', result)) end
    elseif not self:ReplicationModeEnabled() then
        self:PrintWarning('Replication is off. Use /cleo rm to enable it.')
    elseif action == 'discover' then
        DiscoverCopies(self, configId, name)
    elseif action == 'owner' then
        local candidate, message = Replication():GetOwnerCandidate(configId)
        if not candidate then return self:PrintWarning(message) end
        candidate.configurationName = name
        Dialog:Spawn(C.Popups.ConfirmReplicationOwner, candidate)
    elseif action == 'publisher' then
        local generation, publisher = ...
        local bound, message = Replication():SetPublisher(configId, publisher, tonumber(generation))
        if not bound then return self:PrintWarning(message) end
        self:Print(format('Set publisher for %s to %s (generation %s).', name, publisher, generation))
    elseif action == 'publish' then
        local published, message = Replication():PublishSnapshot(configId)
        if not published then return self:PrintWarning(message) end
        self:Print(format('Published the saved snapshot for %s.', name))
    else
        RequestSnapshot(self, configId, name, action == 'replace')
    end
end
