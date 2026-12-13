--- @type AddOn
local _, AddOn = ...
--- @type Models.List.Service
local Service = AddOn.Package('Models.List').Service
--- @type LibUtil
local Util = AddOn:GetLibrary('Util')
local sha256 = AddOn:GetLibrary('SHA').sha256
local pack = AddOn:GetLibrary('MessagePack').pack
local Configuration = AddOn.Package('Models.List').Configuration
local Player = AddOn.Package('Models').Player
local SemanticVersion = AddOn.Package('Models').SemanticVersion

local CheckpointVersion, MaxCheckpoints = 1, 5
local SnapshotVersion = 1

local function Encode(...)
    local ok, data = pcall(AddOn.Serialize, AddOn, ...)
    if ok then return {data = data, hash = sha256(data)} end
end

local function VerifyIntegrity(snapshot)
    return type(snapshot) == 'table' and type(snapshot.data) == 'string'
        and sha256(snapshot.data) == snapshot.hash
end

local function SavedLists(service, configId)
    local lists = {}
    for id, list in pairs(service.List.db) do
        if type(list) == 'table' and list.configId == configId then
            lists[id] = list
        end
    end
    return lists
end

local function CheckpointHistory(service, configId, create)
    local state = service:GetConfigurationState(configId, create)
    if create then state.checkpoints = state.checkpoints or {} end
    return state and state.checkpoints
end

local function InsertCheckpoint(history, position, checkpoint)
    table.insert(history, position, checkpoint)
    while #history > MaxCheckpoints do
        table.remove(history)
    end
end

function Service:ImportCheckpointHistory(legacy)
    for configId, checkpoints in pairs(legacy) do
        local history = CheckpointHistory(self, configId, true)
        for _, checkpoint in ipairs(checkpoints) do
            local duplicate = Util.Tables.FindFn(history, function(entry) return entry.id == checkpoint.id end)
            if not duplicate then
                local position = 1
                while history[position] and history[position].timestamp >= checkpoint.timestamp do
                    position = position + 1
                end
                InsertCheckpoint(history, position, checkpoint)
            end
        end
    end
end

local function SaveCheckpoint(service, configId, configuration, lists)
    -- Serialize saved rows directly to retain sparse ranks and unresolved player GUIDs.
    local checkpoint = Encode(CheckpointVersion, configId, configuration, lists)
    if not checkpoint then
        return nil, 'Could not serialize configuration checkpoint'
    end

    checkpoint.id = Util.UUID.UUID()
    checkpoint.timestamp = GetServerTime()
    InsertCheckpoint(CheckpointHistory(service, configId, true), 1, checkpoint)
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
    for index, checkpoint in ipairs(CheckpointHistory(self, configId) or {}) do
        checkpoints[index] = {id = checkpoint.id, timestamp = checkpoint.timestamp}
    end
    return checkpoints
end

local function LoadCheckpoint(service, configId, checkpointId)
    for _, checkpoint in ipairs(CheckpointHistory(service, configId) or {}) do
        if checkpoint.id == checkpointId then
            if not VerifyIntegrity(checkpoint) then
                return nil, 'Configuration checkpoint failed integrity check'
            end
            local ok, version, id, configuration, lists = AddOn:Deserialize(checkpoint.data)
            if not ok or version ~= CheckpointVersion or id ~= configId
                or type(configuration) ~= 'table' or type(lists) ~= 'table' then
                return nil, 'Invalid configuration checkpoint'
            end
            return configuration, lists
        end
    end
    return nil, 'Configuration checkpoint not found'
end

local function ReplaceSavedConfiguration(service, configId, configuration, lists)
    local configsDb, listsDb = service.Configuration.db, service.List.db
    local currentConfig, currentLists = configsDb[configId], SavedLists(service, configId)
    for id, list in pairs(lists) do
        if type(id) ~= 'string' or type(list) ~= 'table' or list.configId ~= configId then
            return nil, 'Checkpoint contains an invalid list'
        end
        if listsDb[id] and not currentLists[id] then
            return nil, 'A list ID is already in use by another configuration'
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
        undoId, message = SaveCheckpoint(service, configId, currentConfig, currentLists)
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

--- Replaces the saved rows for one configuration. Callers own refreshing any live views.
--- @return boolean? restored, string? undoCheckpointIdOrError
function Service:RestoreCheckpoint(configId, checkpointId)
    if not self.Configuration.ShouldPersist() then
        return nil, 'List persistence is disabled'
    end
    local configuration, lists = LoadCheckpoint(self, configId, checkpointId)
    if not configuration then return nil, lists end

    local restored, result = ReplaceSavedConfiguration(self, configId, configuration, lists)
    if restored then self:SetAutomaticPullPaused(configId, true) end
    return restored, result
end

local ConfigurationFields = {
    name = true, permissions = true, alts = true, status = true, default = true,
    revision = true, version = true, modifiedAt = true, listSetModifiedAt = true,
}
local ListFields = {
    name = true, configId = true, equipment = true, players = true,
    revision = true, version = true, modifiedAt = true,
}

local function ValidId(id)
    return Util.Strings.IsSet(id) and not id:find('[.:]')
end

local function NonnegativeInteger(value)
    return type(value) == 'number' and value >= 0 and value < 2^53 and value % 1 == 0
end

local function PositiveInteger(value)
    return NonnegativeInteger(value) and value > 0
end

local function ValidEntries(entries, validKey, validValue)
    if entries == nil then return true end
    if type(entries) ~= 'table' then return false end
    for key, value in pairs(entries) do
        if not validKey(key) or not validValue(value) then return false end
    end
    return true
end

local function SnapshotPlayerGuid(value)
    local guid = type(value) == 'string' and Player.ParseGUID(value)
    if guid and Player.IsPlayerGUID(guid) == guid then return guid end
end

local function ValidPlayerGuid(value)
    return SnapshotPlayerGuid(value) ~= nil
end

local function ValidPlayerOrder(players)
    local seen = {}
    return ValidEntries(players, PositiveInteger, function(value)
        local guid = SnapshotPlayerGuid(value)
        if not guid or seen[guid] then return false end
        seen[guid] = true
        return true
    end)
end

local function ValidRow(row, fields)
    if type(row) ~= 'table' or type(row.name) ~= 'string' then return false end
    for field in pairs(row) do
        if not fields[field] then return false end
    end
    return (row.revision == nil or NonnegativeInteger(row.revision))
        and (row.modifiedAt == nil or NonnegativeInteger(row.modifiedAt))
        and (row.version == nil or SemanticVersion.Create(row.version))
end

local function ValidConfiguration(row)
    return ValidRow(row, ConfigurationFields)
        and (row.listSetModifiedAt == nil or NonnegativeInteger(row.listSetModifiedAt))
        and (row.default == nil or type(row.default) == 'boolean')
        and (row.status == nil or row.status == Configuration.Status.Active or row.status == Configuration.Status.Inactive)
        and ValidEntries(row.permissions, ValidPlayerGuid, function(permission)
            return type(permission) == 'table' and NonnegativeInteger(permission.bitfield)
                and Util.Tables.Count(permission) == 1
        end)
        and ValidEntries(row.alts, ValidPlayerGuid, function(alts)
            return ValidEntries(alts, PositiveInteger, ValidPlayerGuid)
        end)
end

local function ValidList(row, configId)
    return ValidRow(row, ListFields) and row.configId == configId and ValidPlayerOrder(row.players)
        and ValidEntries(row.equipment, PositiveInteger, function(equipment)
            return Util.Strings.IsSet(equipment) or PositiveInteger(equipment)
        end)
end

local function SnapshotRow(row)
    if type(row) ~= 'table' then return row end
    local attrs = Util.Tables.Copy(row)
    -- DAO lookups add this redundant field when loading a saved row.
    attrs.id = nil
    return attrs
end

local function SnapshotRows(service, configId)
    return SnapshotRow(service.Configuration.db[configId]),
        Util.Tables.Copy(SavedLists(service, configId), SnapshotRow)
end

--- Capture detached configuration state. An absent configuration can serve as the base of a first sync.
function Service:CaptureConfigurationSnapshot(configId)
    if not ValidId(configId) then return nil, 'Invalid configuration ID' end

    local configuration, lists = SnapshotRows(self, configId)
    local snapshot = Encode({
        version = SnapshotVersion,
        configId = configId,
        configuration = configuration,
        lists = lists,
        listIds = Util.Tables.Keys(lists),
    })
    if not snapshot then return nil, 'Could not serialize configuration snapshot' end
    return snapshot
end

local function LoadSnapshot(configId, snapshot)
    if not VerifyIntegrity(snapshot) then
        return nil, 'Configuration snapshot failed integrity check'
    end
    local ok, content = AddOn:Deserialize(snapshot.data)
    if not ok or type(content) ~= 'table' or content.version ~= SnapshotVersion
        or content.configId ~= configId or type(content.lists) ~= 'table' or type(content.listIds) ~= 'table' then
        return nil, 'Invalid configuration snapshot'
    end
    if (content.configuration ~= nil and not ValidConfiguration(content.configuration))
        or (content.configuration == nil and next(content.lists)) then
        return nil, 'Invalid configuration in snapshot'
    end

    local expected = {}
    for index, id in pairs(content.listIds) do
        if not PositiveInteger(index) or not ValidId(id) or expected[id] or not content.lists[id] then
            return nil, 'Invalid list manifest in configuration snapshot'
        end
        expected[id] = true
    end
    for id, list in pairs(content.lists) do
        if not expected[id] then return nil, 'Invalid list manifest in configuration snapshot' end
        if not ValidList(list, configId) then return nil, 'Invalid list in configuration snapshot' end
    end

    return content
end

local function LoadPublishedSnapshot(configId, snapshot)
    local content, message = LoadSnapshot(configId, snapshot)
    if not content then return nil, message end
    if not content.configuration then return nil, 'Snapshot is missing its configuration' end

    local assigned = {}
    for id, list in pairs(content.lists) do
        for _, equipment in pairs(list.equipment or {}) do
            -- Custom items can be stored as numeric IDs or numeric strings.
            local key = tonumber(equipment) or AddOn.NormalizeEquipmentLocation(equipment)
            local previous = assigned[key]
            if previous and previous ~= id then
                return nil, format('Equipment %s is assigned to both %s and %s',
                    tostring(key), content.lists[previous].name, list.name)
            end
            assigned[key] = id
        end
    end
    return content
end

local function OrderedEntries(value)
    if type(value) ~= 'table' then return value end
    local keys = Util.Tables.Keys(value)
    table.sort(keys, function(first, second)
        if type(first) == type(second) then return first < second end
        return type(first) < type(second)
    end)
    local ordered = {}
    for index, key in ipairs(keys) do
        ordered[index] = {key, OrderedEntries(value[key])}
    end
    return ordered
end

local function Fingerprint(content)
    -- The manifest lists the same IDs as the saved rows and can arrive in any order.
    local ok, bytes = pcall(function()
        return pack(OrderedEntries({content.configuration, content.lists}))
    end)
    if not ok then return nil, 'Could not fingerprint configuration snapshot' end
    return sha256(bytes)
end

function Service:ConfigurationSnapshotFingerprint(configId, snapshot)
    local content, message = LoadPublishedSnapshot(configId, snapshot)
    if not content then return nil, message end
    return Fingerprint(content)
end

--- Capture a publication and validate the equipment assignments.
function Service:CapturePublishableConfigurationSnapshot(configId, fingerprint)
    local snapshot, message = self:CaptureConfigurationSnapshot(configId)
    if not snapshot then return nil, message end
    local content, validationError = LoadPublishedSnapshot(configId, snapshot)
    if not content then return nil, validationError end
    return snapshot, nil, fingerprint and Fingerprint(content) or nil
end

local function HasSnapshotRows(snapshot, configuration, lists)
    return (snapshot.configuration == configuration or Util.Tables.Equals(snapshot.configuration, configuration, true))
        and Util.Tables.Equals(snapshot.lists, lists, true)
end

local function SameRecordContent(first, second)
    local function Content(row)
        return Util.Tables.CopyUnselect(row, 'id', 'revision', 'version', 'modifiedAt', 'listSetModifiedAt')
    end
    return Util.Tables.Equals(Content(first), Content(second), true)
end

local function KeepNewerDate(row, modifiedAt)
    if NonnegativeInteger(modifiedAt) and modifiedAt > (row.modifiedAt or -1) then
        row.modifiedAt = modifiedAt
        row.revision = math.max(row.revision or 0, modifiedAt)
        return true
    end
end

local function CompareCopies(configuration, lists, incoming, keepDates)
    if not configuration then return incoming.configuration and 1 or 0 end
    if not incoming.configuration then return -1 end

    local order = 0
    local function CompareChange(localTime, incomingTime, description)
        if not NonnegativeInteger(localTime) or not NonnegativeInteger(incomingTime) or localTime == incomingTime then
            return nil, format('Cannot determine which copy has the newer %s', description)
        end
        local direction = incomingTime > localTime and 1 or -1
        if order ~= 0 and direction ~= order then
            return nil, 'Both copies have newer changes'
        end
        order = direction
        return true
    end

    local function CompareRow(localRow, incomingRow, description)
        if not SameRecordContent(localRow, incomingRow) then
            return CompareChange(localRow.modifiedAt, incomingRow.modifiedAt, description)
        end
        -- An unchanged record can carry an older timestamp from a peer's saved copy.
        if keepDates and KeepNewerDate(incomingRow, localRow.modifiedAt) then
            incomingRow.revision = math.max(incomingRow.revision, localRow.revision or 0)
        end
        return true
    end

    local remote = incoming.configuration
    local ordered, message = CompareRow(configuration, remote, 'configuration settings')
    if not ordered then return nil, message end

    local differentListSet = Util.Tables.Count(lists) ~= Util.Tables.Count(incoming.lists)
    for id, list in pairs(lists) do
        local incomingList = incoming.lists[id]
        if not incomingList then
            differentListSet = true
        else
            ordered, message = CompareRow(list, incomingList, format('list "%s"', list.name))
            if not ordered then return nil, message end
        end
    end

    local localTime, incomingTime = configuration.listSetModifiedAt, remote.listSetModifiedAt
    if differentListSet then
        ordered, message = CompareChange(localTime, incomingTime, 'set of lists')
        if not ordered then return nil, message end

        -- A deletion must be newer than the last known edit to the list it would remove.
        local retainedLists = order == 1 and incoming.lists or lists
        local previousLists = order == 1 and lists or incoming.lists
        local changedAt = order == 1 and incomingTime or localTime
        for id, list in pairs(previousLists) do
            if not retainedLists[id] and NonnegativeInteger(list.modifiedAt) and list.modifiedAt >= changedAt then
                return nil, format('List "%s" was edited at or after the change to the set of lists', list.name)
            end
        end
    elseif keepDates and NonnegativeInteger(localTime) and localTime > (incomingTime or -1) then
        remote.listSetModifiedAt = localTime
    end

    return order
end

local function SelectNewestCopy(current, snapshots)
    local copies = {current}
    for _, snapshot in pairs(snapshots) do
        local content, reason = LoadPublishedSnapshot(current.configId, snapshot)
        if not content then return nil, reason end

        -- Compare each distinct copy using the latest dates backed by its exact contents.
        local _, matching = Util.Tables.FindFn(copies, function(copy)
            return CompareCopies(content.configuration, content.lists, copy) == 0
        end)
        if matching then
            CompareCopies(content.configuration, content.lists, matching, true)
        else
            copies[#copies + 1] = content
        end
    end

    for _, candidate in ipairs(copies) do
        local newest = true
        for _, other in ipairs(copies) do
            if other ~= candidate then
                local order = CompareCopies(other.configuration, other.lists, candidate)
                if not order or order < 0 then
                    newest = false
                    break
                end
            end
        end
        if newest then
            -- Keep later dates for unchanged records even when another copy differs elsewhere.
            for _, other in ipairs(copies) do
                if other ~= candidate then CompareCopies(other.configuration, other.lists, candidate, true) end
            end
            return candidate
        end
    end
    return nil, 'Guild copies disagree. Could not identify a newer complete copy.'
end

--- Compare saved rows with a snapshot, independent of serialization order.
--- @return boolean? matches, string? error
function Service:MatchesConfigurationSnapshot(configId, snapshot)
    if not ValidId(configId) then return nil, 'Invalid configuration ID' end
    local content, message = LoadSnapshot(configId, snapshot)
    if not content then return nil, message end

    local configuration, lists = SnapshotRows(self, configId)
    return HasSnapshotRows(content, configuration, lists)
end

local function ApplyNewerCopy(service, configId, current, incoming)
    local order, comparisonError = CompareCopies(current.configuration, current.lists, incoming, true)
    if not order then return nil, comparisonError end
    if order < 0 then return nil, 'The received copy is older than the local copy' end
    if order == 0 then
        -- The saved contents already match. Keep their identity and update only the dates.
        local saved = service.Configuration.db[configId]
        local datesChanged = KeepNewerDate(saved, incoming.configuration.modifiedAt)
        if saved.listSetModifiedAt ~= incoming.configuration.listSetModifiedAt then
            service:SetListSetModifiedAt(configId, incoming.configuration.listSetModifiedAt)
            datesChanged = true
        end
        for id, list in pairs(incoming.lists) do
            if KeepNewerDate(service.List.db[id], list.modifiedAt) then datesChanged = true end
        end
        return true, nil, datesChanged
    end

    return ReplaceSavedConfiguration(service, configId, incoming.configuration, incoming.lists)
end

--- Apply one complete guild copy when it can be ordered against every reply and the saved copy.
--- @return boolean? applied, string? undoCheckpointIdOrError, boolean? unchanged, boolean? datesChanged
function Service:ApplyNewestConfigurationSnapshot(configId, base, snapshots)
    if not self.Configuration.ShouldPersist() then return nil, 'List persistence is disabled' end
    if not ValidId(configId) then return nil, 'Invalid configuration ID' end

    local current, message = LoadSnapshot(configId, base)
    if not current then return nil, message end
    local configuration, lists = SnapshotRows(self, configId)
    if not HasSnapshotRows(current, configuration, lists) then
        return nil, 'Local configuration or lists changed after the snapshot request'
    end

    local incoming, reason = SelectNewestCopy(current, snapshots)
    if not incoming then return nil, reason end
    if HasSnapshotRows(incoming, configuration, lists) then return true, nil, true end

    -- Keep the learned dates in memory until the full copy has passed selection and can be saved.
    local applied, result, datesChanged = ApplyNewerCopy(self, configId, current, incoming)
    return applied, result, nil, datesChanged
end

--- Apply a complete snapshot if local data still matches the state captured before the request.
--- @return boolean? applied, string? undoCheckpointIdOrError, boolean? datesChanged
function Service:ApplyConfigurationSnapshot(configId, snapshot, base, requireNewer)
    if not self.Configuration.ShouldPersist() then return nil, 'List persistence is disabled' end
    if not ValidId(configId) then return nil, 'Invalid configuration ID' end

    local incoming, message = LoadPublishedSnapshot(configId, snapshot)
    if not incoming then return nil, message end

    local before, baseError = LoadSnapshot(configId, base)
    if not before then return nil, baseError end

    local configuration, lists = SnapshotRows(self, configId)
    if HasSnapshotRows(incoming, configuration, lists) then return true end
    if not HasSnapshotRows(before, configuration, lists) then
        return nil, 'Local configuration or lists changed after the snapshot request'
    end

    if requireNewer then return ApplyNewerCopy(self, configId, before, incoming) end
    return ReplaceSavedConfiguration(self, configId, incoming.configuration, incoming.lists)
end
