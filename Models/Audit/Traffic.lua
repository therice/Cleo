--- @type AddOn
local _, AddOn = ...
local L, C = AddOn.Locale, AddOn.Constants
--- @type LibUtil
local Util = AddOn:GetLibrary("Util")
--- @type Models.Referenceable
local Referenceable = AddOn.Require('Models.Referenceable')
--- @type Package
local AuditPkg = AddOn.ImportPackage('Models.Audit')
--- @type Models.Player
local Player = AddOn.Package('Models').Player
--- @type Models.List.Permission
local Permission = AddOn.Package('Models.List').Permission
--- @type LibLogging
local Logging =  AddOn:GetLibrary("Logging")

--- @type Models.Audit.Audit
local Audit = AuditPkg.Audit

local ActionType = {
	Create  =   1,
	Modify  =   2,
	Delete  =   3,
}

local ResourceType = {
	Configuration = 1,
	List          = 2,
}

local DeltaParsers = {
	[ResourceType.Configuration] = {},
	[ResourceType.List]          = {},
}

--- @class Models.Audit.TrafficRecord : Models.Audit.Audit
local TrafficRecord = AuditPkg:Class('TrafficRecord', Audit)

TrafficRecord.ActionType = ActionType
TrafficRecord.TypeIdToAction = tInvert(ActionType)

TrafficRecord.ResourceType = ResourceType
TrafficRecord.TypeIdToResource = tInvert(ResourceType)

function TrafficRecord:initialize(instant)
	Audit.initialize(self, instant)
	-- the guid of the player which performed the action
	self.actor = nil
	-- the configuration associated with the record
	self.config = nil
	-- the list associated with the record
	self.list = nil
	-- the type of action
	self.action = nil
	-- a reference to previous version of the entity
	-- can be used to say this record was applied on top of this reference
	-- and resulted in either associated configuration or list
	self.ref = nil
	-- if the action is a modify, the actual delta
	self.delta = nil
	-- an optional tuple (player, id) for the loot audit record associated with this traffic record
	-- this will only be set for traffic records generated as the result of loot being allocated
	self.lr = nil
end

function TrafficRecord:GetModifiedAttribute()
	if self.delta then
		return Util.Tables.Keys(self.delta)[1]
	end

	return nil
end

function TrafficRecord:GetModifiedAttributeValue()
	if self.delta then
		return self.delta[self:GetModifiedAttribute()]
	end

	return nil
end

function TrafficRecord:ParseableModification()
	return self:_GetModificationParser() ~= nil
end

function TrafficRecord:ParseModification(callback)
	if self.delta then
		local parser = self:_GetModificationParser()
		if parser then
			parser:Parse(self:GetModifiedAttributeValue(), callback)
		end
	end
end

function TrafficRecord:_GetModificationParser()
	if self.delta then
		local parsers = DeltaParsers[self:GetResourceType()]
		if parsers then
			local attr = self:GetModifiedAttribute()
			local _, parser =
				Util.Tables.FindFn(
					parsers,
					function(p) return Util.Strings.Equal(p.field, attr) end
				)
			return parser
		end
	end

	return nil
end

function TrafficRecord:GetResource()
	if self.list then
		return self.list
	elseif self.config then
		return self.config
	end

	return nil
end

function TrafficRecord:GetResourceType()
	return self.list and ResourceType.List or ResourceType.Configuration
end

function TrafficRecord:SetAction(type)
	if not Util.Tables.ContainsValue(ActionType, type) then
		error("Invalid action specified")
	end

	self.action = type
	if self.action ~= ActionType.Modify then
		self.delta = nil
		self.priorities = nil
	end
end

function TrafficRecord:SetModification(attr, diff, previous, playerCount)
	if self.action == ActionType.Modify then
		self.delta = {[attr] = diff}
		-- Keep priority metadata separate from the forward patch read by older clients.
		self.priorities = nil
		if attr == 'players' and previous and playerCount then
			self.priorities = {before = previous, size = playerCount}
		end
	end
end

function TrafficRecord:SetReference(ref)
	if Util.Objects.IsNil(ref) then
		self.ref = nil
		return
	end

	if Referenceable.IsReferenceable(ref) then
		self.ref = ref:ToRef(false)
	elseif Util.Objects.IsTable(ref) then
		self.ref = ref
	end
end

--- @param lootRecord Models.Audit.LootRecord
--- @param awardPriority table|nil Ranks of the winner at the time of the award
function TrafficRecord:SetLootRecord(lootRecord, awardPriority)
	if not lootRecord then return end
	local player = Player.Resolve(lootRecord.owner)
	if not player then return end
	self.lr = {player:ForTransmit(), lootRecord.id}
	if self.priorities then self.priorities.award = awardPriority end
end

--- @return string, number
function TrafficRecord:GetLootRecord()
	if self.lr then
		return unpack(self.lr)
	end

	return nil, nil
end

-- Older records only kept the new occupants. Undo a drop over the affected
-- slots (which can be non-contiguous) and require both list hashes. A verified
-- before list is also the starting point for the next older change.
local function RecoverPriorities(record, list, verifiedHash)
	if not list or list.id ~= record.list.id or not record.list.hash or not record.ref or not record.ref.hash then return end
	local delta = record.delta.players
	local slots = Util.Tables.Sparse.Keys(delta)
	if #slots < 2 then return end
	for _, slot in ipairs(slots) do
		local player = list:GetPlayer(slot)
		if not player or type(delta[slot]) ~= 'table' or player:ForTransmit() ~= delta[slot].v then return end
	end
	if verifiedHash ~= record.list.hash and not list:Verify(record.list) then return end
	local original, before, last = list:clone(), {}, slots[#slots]
	for _, slot in ipairs(slots) do
		before[slot] = delta[last].v
		original.players[slot] = list:GetPlayer(last)
		last = slot
	end
	if original:Verify(record.ref) then
		return {before = before, size = list:GetPlayerCount()}, original
	end
end

-- One index per Traffic History view. The table can be filtered, sorted or
-- scrolled in either direction, independently of list revision order.
local PriorityHistory = AuditPkg:Class('PriorityHistory')

function PriorityHistory:initialize()
	self.lists = {}
end

function PriorityHistory:Add(record)
	if not record.list or not record.list.id or not record.delta or type(record.delta.players) ~= 'table' then return end
	local id = record.list.id
	local history = self.lists[id] or {records = {}, cache = {}}
	self.lists[id] = history
	table.insert(history.records, record)
end

local function Linked(newer, older)
	return older and newer.ref and newer.ref.hash and newer.ref.hash == older.list.hash
end

-- Only the GUID of each player participates in a list hash. Recreate former
-- members on the working copy without changing the player cache.
local function ApplySlots(history, list, entry, reverse)
	local players = history.players
	for slot, patch in pairs(entry.delta.players) do
		if type(slot) ~= 'number' or type(patch) ~= 'table' then return false end
		local guid = patch.v
		if reverse then guid = entry.priorities.before[slot] end
		if guid and not players[guid] then
			if type(guid) ~= 'string' or not Player.ParseGUID(guid) then return false end
			players[guid] = Player.Unknown(guid)
		end
		list.players[slot] = players[guid]
	end
	return true
end

-- A missing edit can leave stale occupants. Overlay the linked predecessor
-- and this change on a copy. Neither patch is trusted without verification.
local function Candidate(history, index)
	local entry, prior = history.records[index], history.records[index + 1]
	if not entry.list.hash or not entry.ref or not entry.ref.hash then return end
	if history.hash == entry.list.hash then return history.current, history.hash end
	local copy = history.current:clone()
	if Linked(entry, prior) and not ApplySlots(history, copy, prior) then return end
	if ApplySlots(history, copy, entry) then return copy end
end

-- A list may have grown since an earlier raid. If adjacent edits aren't
-- enough, replay the linked run from an empty roster, once per run. This
-- only works when the saved slots account for the entire previous list.
local function ReplayPriorities(history, index)
	if index <= (history.replayedThrough or 0) then return end
	local records, oldest = history.records, index
	while Linked(records[oldest], records[oldest + 1]) do
		oldest = oldest + 1
	end
	history.replayedThrough = oldest
	if oldest == index then return end

	local original = history.current:clone()
	original:ClearPlayers()
	for i = oldest, index + 1, -1 do
		if not ApplySlots(history, original, records[i]) then return end
	end
	local entry = records[index]
	if not original:Verify(entry.ref) then return end
	local delta, before = entry.delta.players, {}
	for slot in pairs(delta) do
		local player = original:GetPlayer(slot)
		if player then before[slot] = player:ForTransmit() end
	end
	local updated = original:clone()
	if ApplySlots(history, updated, entry) and updated:Verify(entry.list) then
		return {before = before, size = updated:GetPlayerCount()}, original
	end
end

-- Newer records already contain the old slots. Undo a continuous run on one
-- copy, verifying its endpoints once even if the view jumps back many raids.
local function RewindRecorded(history)
	local index, records = history.index, history.records
	local first = records[index]
	local current, hash = Candidate(history, index)
	if not current or (hash ~= first.list.hash and not current:Verify(first.list)) then return index + 1 end
	local original = current:clone()
	local entry
	repeat
		entry = records[index]
		if not ApplySlots(history, original, entry, true) then return index + 1 end
		index = index + 1
	until not Linked(entry, records[index]) or not records[index].priorities
	if original:Verify(entry.ref) then
		history.current, history.hash = original, entry.ref.hash
	end
	return index
end

function PriorityHistory:Recover(record, list)
	local history = self.lists[record.list.id]
	if not history or not list or list.id ~= record.list.id then return end
	if not history.current then
		table.sort(history.records, function(a, b)
			return (tonumber(a.list.revision) or 0) > (tonumber(b.list.revision) or 0)
		end)
		history.current, history.hash, history.index = list:clone(), list:hash(), 1
		history.players = {}
		for _, player in pairs(history.current.players) do history.players[player:ForTransmit()] = player end
	end

	while history.cache[record] == nil and history.index <= #history.records do
		local index = history.index
		local entry = history.records[index]
		if entry.priorities then
			history.index = RewindRecorded(history)
		else
			local priorities, original = RecoverPriorities(entry, Candidate(history, index))
			if not original then priorities, original = ReplayPriorities(history, index) end
			if original then
				history.current, history.hash = original, entry.ref.hash
			end
			history.cache[entry] = priorities or false
			history.index = index + 1
		end
	end
	return history.cache[record]
end

-- Match by GUID, not by slot. Replacing a player at the same priority is a
-- removal and an addition, while a shift can move several players at once.
function TrafficRecord:GetPriorityChanges(list, history)
	if not self.list or not self.delta or type(self.delta.players) ~= 'table' then return end
	local priorities = self.priorities
	if not priorities then
		if history then
			priorities = history:Recover(self, list)
		else
			priorities = RecoverPriorities(self, list)
		end
	end
	if not priorities then return end

	local changes = {moves = {}, promoted = 0, demoted = 0, added = 0, removed = 0, unchanged = priorities.size}
	local previous = {}
	for slot, guid in pairs(priorities.before) do previous[guid] = slot end
	local winner = self:GetLootRecord()
	for slot, patch in Util.Tables.Sparse.ipairs(self.delta.players) do
		local guid = patch.v
		if guid then
			local from = previous[guid]
			previous[guid] = nil
			if from ~= slot then
				local move = {guid = guid, before = from, after = slot}
				local kind = not from and 'added' or (from > slot and 'promoted' or 'demoted')
				changes[kind] = changes[kind] + 1
				changes.unchanged = changes.unchanged - 1
				table.insert(changes.moves, move)
				if guid == winner then changes.winner = move end
			end
		end
	end
	for slot, guid in Util.Tables.Sparse.ipairs(priorities.before) do
		if previous[guid] then
			changes.removed = changes.removed + 1
			table.insert(changes.moves, {guid = guid, before = slot})
		end
	end
	-- The loot recipient can be an alt whose main occupies the list slot.
	-- Older awards can only show the overall move matched by GUID above.
	local award = priorities.award
	if winner and award then
		changes.raid = {before = award.raidBefore, after = award.raidAfter}
		changes.winner = {guid = winner, before = award.overallBefore, after = award.overallAfter}
	end
	return changes
end

--- @param config Models.List.Configuration
--- @param list Models.List.List
function TrafficRecord.For(config, list)
	local record = TrafficRecord()
	record.actor = AddOn.player.guid

	if Referenceable.IsReferenceable(config) then
		record.config = config:ToRef(false)
	elseif Util.Objects.IsTable(config) then
		record.config = config
	end

	if list then
		if Referenceable.IsReferenceable(list) then
			record.list = list:ToRef(false)
		elseif Util.Objects.IsTable(list) then
			record.list = list
		end
	end
	return record
end

local DeltaParser = AddOn.Class('DeltaParser')
function DeltaParser:initialize(resourceType, field)
	self.resourceType = resourceType
	self.field = field
	Util.Tables.Push(DeltaParsers[self.resourceType], self)
end

function DeltaParser:Parse(delta, callback)
	-- delta parser is only applicable to tables
	if Util.Objects.IsTable(delta) then
		Logging:Trace("Parse(%s) : %s", self.field, Util.Objects.ToString(delta))
		for k, v in Util.Tables.Sparse.ipairs(delta) do
			-- an empty value means placeholder for the
			-- delta patch, it assists with re-applying
			-- if self:HandleEmpty() or (not Util.Objects.IsEmpty(v) and not Util.Tables.IsEmpty(v)) then
			if self:HandleEmpty() or not Util.Tables.IsEmpty(v) then
				callback(self:Resolve(k, v))
			end
		end
	end
end

function DeltaParser:HandleEmpty()
	return false
end

local V = 'v'

-- return the 'v' value of the 'from'
-- this is a special key used in generating delta patches
function DeltaParser:V(from)
	-- {v = {key = value}}
	-- {key = {v = value}}
	return Util.Tables.ContainsKey(from, V) and from[V] or Util.Tables.Pluck(Util.Tables.Copy(from), V)
end

function DeltaParser:Resolve(key, value)
	assert(false, 'resolve not implemented')
end

local PermissionsParser = DeltaParser(ResourceType.Configuration, 'permissions')
function PermissionsParser:Resolve(player, permissions)
	player = Player.Resolve(player)
	Logging:Trace("Resolve(FROM) : %s", Util.Objects.ToString(permissions))
	local v = self:V(permissions)
	Logging:Trace("Resolve(TO) : %s", Util.Objects.ToString(v))

	local perm = Permission:reconstitute(v)
	return player, tostring(perm)
end

local AltsParser = DeltaParser(ResourceType.Configuration, 'alts')
function AltsParser:Resolve(main, alts)
	Logging:Trace("Resolve(%s) : %s", tostring(main), Util.Objects.ToString(alts))

	local altsM = {}

	for index, alt in pairs(alts) do
		if Util.Tables.IsEmpty(alt) then
			altsM[index] = false -- false means removed an ALT
		else
			altsM[index] = Player.Resolve(self:V(alt))
		end
	end

	return Player.Resolve(main), altsM
end

local EquipmentParser = DeltaParser(ResourceType.List, 'equipment')
function EquipmentParser:Resolve(index, equipment)
	return index, Util.Objects.IsEmpty(equipment) and nil or C.EquipmentLocations[self:V(equipment)]
end
function EquipmentParser:HandleEmpty()
	return true
end

local PriorityParser = DeltaParser(ResourceType.List, 'players')
function PriorityParser:Resolve(priority, player)
	local v = self:V(player)
	return priority, Util.Objects.IsSet(v) and Player.Resolve(v) or nil
end

