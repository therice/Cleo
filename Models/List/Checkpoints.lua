--- @type AddOn
local _, AddOn = ...
--- @type Models.List.Service
local Service = AddOn.Package('Models.List').Service
--- @type LibUtil
local Util = AddOn:GetLibrary('Util')
local sha256 = AddOn:GetLibrary('SHA').sha256

local CheckpointVersion, MaxCheckpoints = 1, 5

local function SavedLists(service, configId)
    local lists = {}
    for id, list in pairs(service.List.db) do
        if type(list) == 'table' and list.configId == configId then
            lists[id] = list
        end
    end
    return lists
end

local function SaveCheckpoint(service, configId, configuration, lists)
    -- Serialize saved rows directly to retain sparse ranks and unresolved player GUIDs.
    local ok, data = pcall(AddOn.Serialize, AddOn, CheckpointVersion, configId, configuration, lists)
    if not ok then
        return nil, 'Could not serialize configuration checkpoint'
    end

    local checkpoint = {
        id = Util.UUID.UUID(),
        timestamp = GetServerTime(),
        data = data,
        hash = sha256(data),
    }
    local history = service.checkpoints[configId] or {}
    service.checkpoints[configId] = history
    table.insert(history, 1, checkpoint)
    while #history > MaxCheckpoints do
        table.remove(history)
    end
    return checkpoint.id
end

--- @return string? checkpointId, string? error
function Service:CreateCheckpoint(configId)
    if not self.Configuration.ShouldPersist() then
        return nil, 'List persistence is disabled'
    end
    local configuration = self.Configuration.db[configId]
    if type(configuration) ~= 'table' then
        return nil, 'Configuration not found'
    end
    return SaveCheckpoint(self, configId, configuration, SavedLists(self, configId))
end

--- @return table[] checkpoints newest first
function Service:GetCheckpoints(configId)
    local checkpoints = {}
    for index, checkpoint in ipairs(self.checkpoints[configId] or {}) do
        checkpoints[index] = {id = checkpoint.id, timestamp = checkpoint.timestamp}
    end
    return checkpoints
end

local function LoadCheckpoint(service, configId, checkpointId)
    for _, checkpoint in ipairs(service.checkpoints[configId] or {}) do
        if checkpoint.id == checkpointId then
            local data = checkpoint.data
            if type(data) ~= 'string' or sha256(data) ~= checkpoint.hash then
                return nil, 'Configuration checkpoint failed integrity check'
            end
            local ok, version, id, configuration, lists = AddOn:Deserialize(data)
            if not ok or version ~= CheckpointVersion or id ~= configId
                or type(configuration) ~= 'table' or type(lists) ~= 'table' then
                return nil, 'Invalid configuration checkpoint'
            end
            return configuration, lists
        end
    end
    return nil, 'Configuration checkpoint not found'
end

--- Replaces the saved rows for one configuration. Callers own refreshing any live views.
--- @return boolean? restored, string? undoCheckpointIdOrError
function Service:RestoreCheckpoint(configId, checkpointId)
    if not self.Configuration.ShouldPersist() then
        return nil, 'List persistence is disabled'
    end
    local configuration, lists = LoadCheckpoint(self, configId, checkpointId)
    if not configuration then return nil, lists end

    local configsDb, listsDb = self.Configuration.db, self.List.db
    local currentConfig, currentLists = configsDb[configId], SavedLists(self, configId)
    for id, list in pairs(lists) do
        if type(id) ~= 'string' or type(list) ~= 'table' or list.configId ~= configId then
            return nil, 'Checkpoint contains an invalid list'
        end
        if listsDb[id] and not currentLists[id] then
            return nil, 'A checkpoint list ID is already in use'
        end
    end
    if configuration.default then
        for id, config in pairs(configsDb) do
            if id ~= configId and type(config) == 'table' and config.default then
                return nil, 'Another configuration is already the default'
            end
        end
    end

    local undoId
    if type(currentConfig) == 'table' then
        local message
        undoId, message = SaveCheckpoint(self, configId, currentConfig, currentLists)
        if not undoId then return nil, message end
    elseif currentConfig ~= nil or next(currentLists) then
        return nil, 'Cannot checkpoint the current configuration'
    end

    -- All fallible work is complete. Replace the rows together without DAO callbacks.
    for id in pairs(currentLists) do
        listsDb[id] = nil
    end
    for id, list in pairs(lists) do
        listsDb[id] = list
    end
    configsDb[configId] = configuration
    return true, undoId
end
