--- @type AddOn
local _, AddOn = ...
local L, C = AddOn.Locale, AddOn.Constants
--- @type LibLogging
local Logging =  AddOn:GetLibrary("Logging")
--- @type LibUtil
local Util = AddOn:GetLibrary("Util")
--- @type Core.Comm
local Comm = AddOn.RequireOnUse('Core.Comm')
--- @type Models.List.Configuration
local Configuration = AddOn.Package('Models.List').Configuration
--- @type Models.List.List
local List = AddOn.Package('Models.List').List
--- @class ListsDataPlane
local ListsDP = AddOn:NewModule('ListsDataPlane', "AceEvent-3.0", "AceBucket-3.0", "AceTimer-3.0", "AceHook-3.0")
--- @type Lists
local Lists
--- @type Models.Replication.Replicate
local Replicate = AddOn.RequireOnUse('Models.Replication.Replicate')

local Base = AddOn.Class('Lists.Base')
--- @class Lists.Request
local Request = AddOn.Package('Lists'):Class('Request', Base)
--- @class Lists.Response
local Response = AddOn.Package('Lists'):Class('Response', Base)

function ListsDP:OnInitialize()
	Logging:Debug("OnInitialize(%s)", self:GetName())
	-- this is used for holding on to pending requests for configs and list
	-- for verifying responses were actually merited. it's used for nothing else
	self.requestsTemp = {}
	Lists = AddOn:ListsModule()
	self.Send = Comm():GetSender(C.CommPrefixes.Lists)
end

function ListsDP:OnEnable()
	Logging:Debug("OnEnable(%s)", self:GetName())
	self:SubscribeToComms()
	self:RegisterMessage(C.Messages.ModeChanged, "OnModeChange")
	self:ScheduleTimer(
		function()
			if not AddOn._IsTestContext() then
				self:InitiateReplication()
			end
		end,
		5
	)
end

function ListsDP:OnDisable()
	Logging:Debug("OnEnable(%s)", self:GetName())
	self:UnsubscribeFromComms()
	self:UnregisterMessage(C.Messages.ModeChanged)
end

function ListsDP:EnableOnStartup()
	return true
end

function ListsDP:SubscribeToComms()
	Logging:Debug("SubscribeToComms(%s)", self:GetName())
	self.commSubscriptions = Comm():BulkSubscribe(C.CommPrefixes.Lists, {
		[C.Commands.ConfigResourceRequest] = function(data, sender)
			Logging:Debug("ConfigResourceRequest from %s", tostring(sender))
			self:OnResourceRequest(sender, unpack(data))
		end,
		[C.Commands.ConfigResourceResponse] = function(data, sender)
			Logging:Debug("ConfigResourceResponse from %s", tostring(sender))
			self:OnResourceResponse(sender, unpack(data))
		end,
		[C.Commands.ConfigBroadcast] = function(data, sender)
			Logging:Debug("ConfigBroadcast from %s", tostring(sender))
			--don't consume our own broadcast (unless we're in dev mode)
			if not AddOn.UnitIsUnit(sender, AddOn.player) or AddOn:DevModeEnabled() then
				self:OnBroadcastReceived(unpack(data))
			end
		end,
		[C.Commands.ConfigBroadcastRequest] = function(data, sender)
			Logging:Debug("ConfigBroadcastRequest from %s", tostring(sender))
			--don't consume our own broadcast (unless we're in dev mode)
			if not AddOn.UnitIsUnit(sender, AddOn.player) or AddOn:DevModeEnabled() then
				self:OnBroadcastRequest(sender, unpack(data))
			end
		end,
		[C.Commands.ConfigBroadcastRemove] = function(data, sender)
			Logging:Debug("ConfigBroadcastRemove from %s", tostring(sender))
			--don't consume our own broadcast (unless we're in dev mode)
			if not AddOn.UnitIsUnit(sender, AddOn.player) or AddOn:DevModeEnabled() then
				self:OnBroadcastRemoveReceived(unpack(data))
			end
		end,
	})
end

function ListsDP:UnsubscribeFromComms()
	Logging:Debug("UnsubscribeFromComms(%s)", self:GetName())
	AddOn.Unsubscribe(self.commSubscriptions)
	self.commSubscriptions = nil
end

function Base:initialize(type, id, cid)
	self.type = type
	self.id = id
	-- correlation id for request/response pairing
	self.cid = cid or Util.UUID.UUID()
end

function Base:IsValid()
	return Util.Strings.IsSet(self.type) and Util.Strings.IsSet(self.id) and not self.id:find('[.:]')
end

function Base:__tostring()
	return format("[%s] : %s[%s(%s)]", self.cid, self.clazz.name, tostring(self.type), tostring(self.id))
end

function Request:initialize(type, id)
	Base.initialize(self, type, id)
end

function Response:initialize(type, id, cid)
	Base.initialize(self, type, id, cid)
	self.payload = nil
end

function Response:ResolvePayload()
	if self.payload then
		if Util.Strings.Equal(self.type, Configuration.name) then
			return Configuration:reconstitute(self.payload)
		elseif Util.Strings.Equal(self.type, List.name) then
			return List:reconstitute(self.payload)
		end
	end

	return nil
end

--- @return Lists.Request
function ListsDP:CreateRequest(type, id)
	return Request(type, id)
end

local function ResourceDao(type)
	local service = Lists:GetService()
	if type == Configuration.name then return service.Configuration end
	if type == List.name then return service.List end
end

local function RequestSender(target)
	local name = AddOn:UnitName(type(target) == 'table' and target.name or target)
	return name and Util.Utf8.Utf8Lower(name)
end

local function SendResourceRequest(self, to, callback, request, replica)
	local dao = request:IsValid() and ResourceDao(request.type)
	local sender = RequestSender(to)
	if not dao or not sender then return end

	local current = dao.db[request.id]
	self.requestsTemp[request.cid] = {
		sender = sender,
		type = request.type,
		id = request.id,
		current = current,
		revision = current and current.revision,
		callback = callback,
		replica = replica,
	}
	self:Send(to, C.Commands.ConfigResourceRequest, request)
end

function ListsDP:SendRequest(to, callback, ...)
	to = to or AddOn.masterLooter
	callback = callback or Util.Functions.Noop

	Logging:Trace("SendRequest(%s)", (to and tostring(to) or nil))

	if not to then
		Logging:Warn("SendRequest() : target not specified, not sending")
		return
	end

	for _, r in Util.Objects.Each(Util.Tables.Temp(...)) do
		SendResourceRequest(self, to, callback, r)
	end
end

function ListsDP:OnResourceRequest(sender, payload)
	Logging:Trace("OnResourceRequest() : %s from %s", function() return Util.Objects.ToString(payload) end, tostring(sender))

	--- @type Lists.Request
	local request = Request:reconstitute(payload)
	if request then
		Logging:Trace("OnResourceRequest() : %s from %s", tostring(request), tostring(sender))
		if request:IsValid() then
			local dao = ResourceDao(request.type)
			local resource = dao and dao:Get(request.id)
			if resource then
				local response = Response(request.type, request.id, request.cid)
				response.payload = resource:toTable()
				response.modifiedAt = resource.modifiedAt
				self:SendResponse(sender, response)
			else
				Logging:Warn("OnResourceRequest() : could not find resource of type %s id %s", request.type, request.id)
			end
		end
	end
end

function ListsDP:SendResponse(to, ...)
	if not to then
		Logging:Warn("SendResponse() : target not specified, not sending")
		return
	end
	Logging:Trace("SendResponse() : to %s", tostring(to))

	for _, r in Util.Objects.Each(Util.Tables.Temp(...)) do
		self:Send(to, C.Commands.ConfigResourceResponse, r)
	end
end

local function IsCurrentReplicaReply(pending, revision)
	local replica = pending.replica
	local leader = replica.leader
	return replica.running and leader and RequestSender(leader.id) == pending.sender
		and revision >= leader:Term()
		and (not pending.current or revision > (pending.revision or 0))
end

local function ApplyModifiedAt(resource, modifiedAt)
	resource.modifiedAt = nil
	if type(modifiedAt) == 'number' and modifiedAt >= 0 and modifiedAt % 1 == 0
		and type(resource.revision) == 'number' and modifiedAt <= resource.revision then
		resource.modifiedAt = modifiedAt
	end
end

function ListsDP:OnResourceResponse(sender, payload)
	if type(payload) ~= 'table' or type(payload.cid) ~= 'string' then return end
	local pending = self.requestsTemp[payload.cid]
	if not pending or RequestSender(sender) ~= pending.sender
		or pending.type ~= payload.type or pending.id ~= payload.id then
		Logging:Warn("OnResourceResponse() : response does not match a request from %s", tostring(sender))
		return
	end

	local data = payload.payload
	if type(data) ~= 'table' or data.id ~= pending.id or type(data.name) ~= 'string' then return end
	local revision = data.revision
	if revision == nil then revision = 0 end
	if type(revision) ~= 'number' or revision < 0 or revision == math.huge or revision % 1 ~= 0 then return end

	local dao = ResourceDao(pending.type)
	local current = dao.db[pending.id]
	if current ~= pending.current or (current and current.revision) ~= pending.revision
		or (pending.replica and not IsCurrentReplicaReply(pending, revision)) then
		self.requestsTemp[payload.cid] = nil
		Logging:Warn("OnResourceResponse() : ignoring stale response for %s from %s", pending.id, tostring(sender))
		return
	end

	if pending.type == List.name and (not Util.Strings.IsSet(data.configId)
		or (current and current.configId ~= data.configId)) then
		return
	end

	local response = Response:reconstitute(payload)
	local ok, resource = pcall(Response.ResolvePayload, response)
	if not ok or not resource then
		Logging:Warn("OnResourceResponse() : invalid data for %s from %s", pending.id, tostring(sender))
		return
	end

	self.requestsTemp[payload.cid] = nil
	if not dao.ShouldPersist() then return end
	ApplyModifiedAt(resource, response.modifiedAt)
	-- A resource received from a peer does not generate a local edit or traffic event.
	dao:Add(resource, false)
	Util.Functions.try(function()
		pending.callback(resource)
	end).finally(function()
		self:SendMessage(C.Messages.ResourceRequestCompleted, resource)
	end)
end

--- broadcasts the specified configuration and any associated lists (for add or update) to specified target
---
--- @param configId string the configuration identifier
--- @param target string the target channel to which to broadcast
function ListsDP:Broadcast(configId, target)
	Logging:Debug("Broadcast(%s, %s)", tostring(configId), tostring(target))

	if Util.Strings.IsSet(configId) and Util.Strings.IsSet(target) then
		local config = Lists:GetService().Configuration:Get(configId)
		if config and config:IsAdminOrOwner(AddOn.player) then
			local lists = Lists:GetService():Lists(configId) or {}
			self:Send(target, C.Commands.ConfigBroadcast, {
				config = config,
				lists = lists,
				modifiedAt = {
					config = config.modifiedAt,
					lists = Util.Tables.Copy(lists, function(list) return list.modifiedAt end),
				},
			})
		end
	end
end

--- broadcasts the specified configuration (for remove) to specified target
---
--- @param configId string the configuration identifier
--- @param target string the target channel to which to broadcast
function ListsDP:BroadcastRemove(configId, target)
	Logging:Debug("BroadcastRemove(%s, %s)", tostring(configId), tostring(target))
	if Util.Strings.IsSet(configId) and Util.Strings.IsSet(target) then
		local config = Lists:GetService().Configuration:Get(configId)
		if config then
			self:Send(target, C.Commands.ConfigBroadcastRemove, {config = config.id})
		end
	end
end

--- sends a request for a broadcast to the ML (or specified player)
---
--- @param sender string player requesting the broadcast
--- @param configId string the configuration identifier
function ListsDP:SendBroadcastRequest(to, configId)
	to = to or AddOn.masterLooter
	Logging:Trace("SendBroadcastRequest(%s, %s)", tostring(to), tostring(configId))
	if Util.Strings.IsSet(configId) then
		self:Send(to, C.Commands.ConfigBroadcastRequest, configId)
	end
end

--- handles a request for a broadcast to a single player
---
--- @param sender string player requesting the broadcast
--- @param configId string the configuration identifier
function ListsDP:OnBroadcastRequest(sender, configId)
	Logging:Trace("OnBroadcastRequest(%s, %s)", tostring(sender), tostring(configId))
	self:Broadcast(configId, sender)
end

-- todo : if admin or owner make sure we don't overwrite local changes
function ListsDP:OnBroadcastReceived(payload)
	Logging:Debug("OnBroadcastReceived()")

	--- @type Models.List.Configuration
	local config = Configuration:reconstitute(payload.config)
	if config then
		local lists = Util.Tables.Map(payload.lists, function(v) return List:reconstitute(v) end)
		Logging:Debug("OnBroadcastReceived() : config id = %s, list count = %d", tostring(config.id), Util.Tables.Count(lists))
		local service = Lists:GetService()
		local modifiedAt = type(payload.modifiedAt) == 'table' and payload.modifiedAt or {}
		local listModifiedAt = type(modifiedAt.lists) == 'table' and modifiedAt.lists or {}
		ApplyModifiedAt(config, modifiedAt.config)

		-- add will overwrite any current data (no need to delete in advance)
		service.Configuration:Add(config, false)
		Logging:Debug("OnBroadcastReceived() : updated/added config id = %s", tostring(config.id))

		for _, list in pairs(lists) do
			ApplyModifiedAt(list, listModifiedAt[list.id])
			service.List:Add(list, false)
			Logging:Debug("OnBroadcastReceived() : updated/added config id = %s, list id = %s", tostring(config.id), tostring(list.id))
		end

		-- if the current received config is default, make certain others are toggled to off
		if config.default then
			service:EnsureSingleDefaultConfiguration(config)
		end

		-- check if there were any lists that are no longer present
		-- could happen if config was originally received with a list that was deleted after
		local current = service:Lists(config.id)
		if current then
			Logging:Debug("OnBroadcastReceived() : current list count (%d)", Util.Tables.Count(current))
			for _, list in pairs(current) do
				Logging:Debug("OnBroadcastReceived() : verifying presence of list %s", list.id)
				if not lists[list.id] then
					Logging:Debug("OnBroadcastReceived() : removing list %s (absent)", list.id)
					service.List:Remove(list, false)
				end
			end
		end

		Lists:Refresh()

		-- we just received a broadcast of a configuration and the associated lists
		-- could re-query peers for updated details, but easier to just restart replication
		-- and let normal bootstrap process update them
		self:RestartReplication()
	end
end

function ListsDP:OnBroadcastRemoveReceived(payload)
	local id = payload.config
	Logging:Debug("OnBroadcastRemoveReceived(%s)", tostring(id))
	local service = Lists:GetService()
	local config = service.Configuration:Get(id)
	if config then
		-- need to remove the associated lists as well
		local lists = service.List:GetAll(function(list) return list.configId == id end)
		if lists then
			for _, list in pairs(lists) do
				service.List:Remove(list, false)
			end
		end

		service.Configuration:Remove(config, false)
		Lists:Refresh()
		self:RestartReplication()
	end
end

--- @param replica Models.Replication.Replica the replica for which the leader has changed
function ListsDP:OnReplicaLeaderChanged(replica)
	Logging:Debug("OnReplicaLeaderChanged() : %s", tostring(replica))

	local localMember, leader = replica:LocalMember(), replica.leader
	-- if a leader was established then see if we need to request an update on data (not us and term is greater)
	if leader and not Util.Objects.Equals(leader, localMember) then
		local behind = localMember:IsBehind(leader)
		Logging:Debug(
			"OnReplicaLeaderChanged(%s - %s [LOCAL]) : %s [LEADER] BEHIND(%s)",
			tostring(replica), tostring(localMember), tostring(leader), tostring(behind)
		)

		if behind then
			local typeAndId = Util.Strings.Split(replica.id, ':')
			SendResourceRequest(self, leader.id, function()
				replica:LocalMemberUpdated(false)
			end, self:CreateRequest(typeAndId[1], typeAndId[2]), replica)
		end
	end
end

function ListsDP:GetReplicaLeader(entity)
	if Replicate():IsRunning() then
		return Replicate():GetLeader(entity)
	else
		return nil
	end
end

function ListsDP:OnModeChange(_, _, flag, enabled)
	-- if develop was toggled, we need to check if replication is running
	-- as its functionality is dependent upon development mode
	--
	-- e.g. with development mode enabled, only considers inactive configurations
	--  see Models/Replication/Engine.CreateReplicaDefinitions()
	if flag == C.Modes.Develop then
		if Replicate():IsRunning() then
			self:RestartReplication()
		end
	elseif flag == C.Modes.Replication then
		local running = Replicate():IsRunning()
		if enabled and not running then
			self:InitiateReplication()
		elseif not enabled and running then
			Replicate():Shutdown()
		end
	end
end

function ListsDP:OnGroupEvent()
	if AddOn:ReplicationModeEnabled() then
		local inGroup, replicationRunning = IsInGroup(), Replicate():IsRunning()
		-- in a group and replication is running, stop it
		if inGroup and replicationRunning then
			Replicate():Shutdown()
			-- not in a group and replication is not running, start it
		elseif not inGroup and not replicationRunning then
			self:InitiateReplication()
		end
	end
end

function ListsDP:RestartReplication()
	if AddOn:ReplicationModeEnabled() and Replicate():IsRunning() then
		Logging:Trace("RestartReplication()")
		Replicate():Shutdown()
		-- use a random delay between 2 and 5 seconds so replication election is somewhat
		-- staggered between players
		C_Timer.After(math.random(2, 5), function() self:InitiateReplication() end)
	end
end

function ListsDP:InitiateReplication()
	if AddOn:ReplicationModeEnabled() then
		Logging:Trace("InitiateReplication()")
		Replicate():Initialize(Comm(), function(...) self:OnReplicaLeaderChanged(...) end)
	end
end

if AddOn._IsTestContext() then
	function ListsDP:ReconstructResponse(payload)
		return Response:reconstitute(payload)
	end
end