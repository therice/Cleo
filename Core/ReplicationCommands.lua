--- @type AddOn
local _, AddOn = ...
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
    self:Print('/cleo replication status|discover|pull|checkpoints <configuration>')
    self:Print('/cleo replication replace <configuration> "Full Character Name"')
    self:Print('/cleo replication restore <configuration> <checkpoint ID>')
    self:Print('Replace uses the saved copy from the named guildmate and checkpoints any existing data.')
end

local function ShowPause(self, configId)
    self:Print(format('Automatic guild pulls are paused. Run /cleo replication pull %s to resume.', configId))
end

local function ShowStatus(self, service, configId, name)
    self:Print(format('Configuration %s (%s)', name, configId))
    if service:GetAutomaticPullPause(configId) then ShowPause(self, configId) end
    if not self:ReplicationModeEnabled() then
        self:Print('Replication is off. Use /cleo rm to enable it.')
        return
    end
    local status, message = Replication():GetStatus(configId)
    if not status then return self:PrintWarning(message) end
    self:Print(status.guildPull and 'Waiting for guild copies.' or 'No snapshot request is pending.')
end

local function RequestSnapshot(self, configId, name, guildmate)
    local wasPaused = not guildmate and self:ListsModule():GetService():GetAutomaticPullPause(configId)
    local function OnResult(applied, result, current)
        if current then
            self:Print(format('The saved copy of %s is current among guild replies.', name))
        elseif applied then
            self:Print(format('Snapshot received for %s.', name))
            if result then self:Print(format('Undo checkpoint %s', result)) end
            if guildmate then ShowPause(self, configId) end
        else
            self:PrintWarning(result)
        end
        if applied and wasPaused then self:Print('Automatic guild pulls resumed for this configuration.') end
    end
    local requested, message
    if guildmate then
        requested, message = Replication():ReplaceFromGuildmate(configId, guildmate, OnResult)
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

local ArgumentCounts = {
    status = 0, discover = 0, pull = 0, replace = 1, checkpoints = 0, restore = 1,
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
        ShowStatus(self, service, configId, name)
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
        if lists:HasUnsavedEdits() then
            return self:PrintWarning('Save or revert pending edits in Lists before restoring a checkpoint.')
        end
        local restored, result = service:RestoreCheckpoint(configId, ...)
        if not restored then return self:PrintWarning(result) end
        lists:Refresh()
        self:Print(format('Restored a checkpoint for %s.', name))
        if result then self:Print(format('Undo checkpoint %s', result)) end
        ShowPause(self, configId)
    elseif not self:ReplicationModeEnabled() then
        self:PrintWarning('Replication is off. Use /cleo rm to enable it.')
    elseif action == 'discover' then
        DiscoverCopies(self, configId, name)
    else
        RequestSnapshot(self, configId, name, ...)
    end
end
