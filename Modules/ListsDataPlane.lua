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
local Replication = AddOn.RequireOnUse('Models.Replication.Engine')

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
	self:RegisterEvent("GROUP_ROSTER_UPDATE", "OnGroupEvent")
	self:OnGroupEvent()
end

function ListsDP:OnDisable()
	Logging:Debug("OnEnable(%s)", self:GetName())
	self:UnsubscribeFromComms()
	self:UnregisterMessage(C.Messages.ModeChanged)
	self:UnregisterEvent("GROUP_ROSTER_UPDATE")
	Util.Tables.Wipe(self.requestsTemp)
	self:CancelBroadcastRequest()
	Replication():Stop()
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
		[C.Commands.ConfigBroadcast] = function(data, sender, _, channel)
			Logging:Debug("ConfigBroadcast from %s", tostring(sender))
			--don't consume our own broadcast (unless we're in dev mode)
			if not AddOn.UnitIsUnit(sender, AddOn.player) or AddOn:DevModeEnabled() then
				self:OnBroadcastReceived(data[1], sender, channel)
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

local function SendResourceRequest(self, to, callback, isCurrent, request)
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
		isCurrent = isCurrent,
	}
	self:Send(to, C.Commands.ConfigResourceRequest, request)
end

local function SendRequests(self, to, callback, isCurrent, ...)
	to = to or AddOn.masterLooter
	callback = callback or Util.Functions.Noop

	Logging:Trace("SendRequest(%s)", (to and tostring(to) or nil))

	if not to then
		Logging:Warn("SendRequest() : target not specified, not sending")
		return
	end

	for _, r in Util.Objects.Each(Util.Tables.Temp(...)) do
		SendResourceRequest(self, to, callback, isCurrent, r)
	end
end

function ListsDP:SendRequest(to, callback, ...)
	SendRequests(self, to, callback, nil, ...)
end

function ListsDP:SendActivationRequests(to, isCurrent, ...)
	SendRequests(self, to, nil, isCurrent, ...)
end

function ListsDP:CancelActivationRequests()
	for cid, request in pairs(self.requestsTemp) do
		if request.isCurrent then self.requestsTemp[cid] = nil end
	end
	if self.broadcastRequest and self.broadcastRequest.isCurrent then
		self:CancelBroadcastRequest()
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

local function IsModificationTime(value)
	return type(value) == 'number' and value >= 0 and value < 2^53 and value % 1 == 0
end

local function ApplyModifiedAt(resource, modifiedAt, dao)
	resource.modifiedAt = nil
	if IsModificationTime(modifiedAt) and type(resource.revision) == 'number' and modifiedAt <= resource.revision then
		resource.modifiedAt = modifiedAt
	end

	-- A matching record can arrive with an older date or with no date from a legacy client.
	local current = dao.db[resource.id]
	if current and IsModificationTime(current.modifiedAt) and current.modifiedAt > (resource.modifiedAt or -1)
		and resource:Verify(dao:Get(resource.id)) then
		resource.modifiedAt = current.modifiedAt
		resource.revision = math.max(resource.revision or 0, current.modifiedAt)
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

	if pending.isCurrent and not pending.isCurrent() then
		self.requestsTemp[payload.cid] = nil
		return
	end

	local data = payload.payload
	if type(data) ~= 'table' or data.id ~= pending.id or type(data.name) ~= 'string' then return end
	local revision = data.revision
	if revision == nil then revision = 0 end
	if type(revision) ~= 'number' or revision < 0 or revision == math.huge or revision % 1 ~= 0 then return end

	local dao = ResourceDao(pending.type)
	local current = dao.db[pending.id]
	if current ~= pending.current or (current and current.revision) ~= pending.revision then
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
	ApplyModifiedAt(resource, response.modifiedAt, dao)
	local service = Lists:GetService()
	local listSetModifiedAt
	if pending.type == Configuration.name then
		listSetModifiedAt = service:GetListSetModifiedAt(resource.id)
	end
	-- A resource received from a peer does not generate a local edit or traffic event.
	dao:Add(resource, false)
	if pending.type == Configuration.name then
		-- A configuration-only reply leaves the local set of lists in place.
		service:SetListSetModifiedAt(resource.id, listSetModifiedAt)
	elseif not current then
		-- A single list reply establishes no date for the resulting set of lists.
		service:SetListSetModifiedAt(resource.configId, nil)
	end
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
--- @param cid string? the request ID for a directed reply
function ListsDP:Broadcast(configId, target, cid)
	Logging:Debug("Broadcast(%s, %s)", tostring(configId), tostring(target))

	if Util.Strings.IsSet(configId) and Util.Strings.IsSet(target) then
		local service = Lists:GetService()
		local config = service.Configuration:Get(configId)
		if config and config:IsAdminOrOwner(AddOn.player) then
			local lists = service:Lists(configId) or {}
			self:Send(target, C.Commands.ConfigBroadcast, {
				config = config,
				lists = lists,
				cid = cid,
				modifiedAt = {
					config = config.modifiedAt,
					lists = Util.Tables.Copy(lists, function(list) return list.modifiedAt end),
					listSet = service:GetListSetModifiedAt(configId),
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

-- Older builds read only the configuration ID and omit the request ID from their reply.
function ListsDP:SendBroadcastRequest(to, configId, activation, isCurrent)
	to = to or AddOn.masterLooter
	local sender, service = RequestSender(to), Lists:GetService()
	if not sender or not Util.Strings.IsSet(configId) then return false end

	local pending = self.broadcastRequest
	if not pending or pending.sender ~= sender or pending.configId ~= configId
		or pending.service ~= service or pending.isCurrent ~= isCurrent then
		local base = service:CaptureConfigurationSnapshot(configId)
		if not base then return false end
		pending = {
			sender = sender, configId = configId, activation = activation,
			service = service, base = base, cid = Util.UUID.UUID(), isCurrent = isCurrent,
		}
		self.broadcastRequest = pending
	end
	self:Send(to, C.Commands.ConfigBroadcastRequest, configId, pending.cid)
	return true
end

function ListsDP:CancelBroadcastRequest()
	self.broadcastRequest = nil
end

function ListsDP:OnBroadcastRequest(sender, configId, cid)
	Logging:Trace("OnBroadcastRequest(%s, %s)", tostring(sender), tostring(configId))
	self:Broadcast(configId, sender, cid)
end

local function MatchesActivation(activation, config, lists)
	if not activation then return true end
	if not config:Verify(activation.config) or Util.Tables.Count(lists) ~= Util.Tables.Count(activation.lists) then
		return false
	end
	for _, ref in pairs(activation.lists) do
		local list = lists[ref.id]
		if not list or not list:Verify(ref) then return false end
	end
	return true
end

local function ReconstituteBroadcast(payload)
	local config = Configuration:reconstitute(payload.config)
	local lists = {}
	for _, row in pairs(payload.lists) do
		local list = List:reconstitute(row)
		if not Util.Strings.IsSet(list.id) or list.configId ~= config.id or lists[list.id] then return end
		lists[list.id] = list
	end
	return config, lists
end

function ListsDP:OnBroadcastReceived(payload, sender, channel)
	if type(payload) ~= 'table' or type(payload.config) ~= 'table' or type(payload.lists) ~= 'table' then return end
	local service, pending = Lists:GetService()
	if not service.Configuration.ShouldPersist() then return end

	if channel == C.Channels.Whisper then
		pending = self.broadcastRequest
		if not pending or pending.sender ~= RequestSender(sender) or pending.configId ~= payload.config.id
			or pending.service ~= service or (payload.cid ~= nil and payload.cid ~= pending.cid)
			or (pending.isCurrent and not pending.isCurrent()) then return end
		if not service:MatchesConfigurationSnapshot(pending.configId, pending.base) or Lists:HasUnsavedEdits() then
			Logging:Warn("OnBroadcastReceived() : local data changed after requesting %s", pending.configId)
			return
		end
	elseif payload.cid ~= nil then
		return
	end

	local ok, config, lists = pcall(ReconstituteBroadcast, payload)
	if not ok or not config or not Util.Strings.IsSet(config.id) then return end
	if pending and not MatchesActivation(pending.activation, config, lists) then return end

	local current = service:Lists(config.id) or {}
	local sameListSet = Util.Tables.Count(current) == Util.Tables.Count(lists)
	local contentsChanged = pending and not config:Verify(service.Configuration:Get(config.id))
	for id, list in pairs(lists) do
		if service.List.db[id] and not current[id] then
			Logging:Warn("OnBroadcastReceived() : list %s belongs to another configuration", id)
			return
		end
		sameListSet = sameListSet and current[id] ~= nil
		if pending and not contentsChanged then contentsChanged = not list:Verify(current[id]) end
	end

	local modifiedAt = type(payload.modifiedAt) == 'table' and payload.modifiedAt or {}
	local listModifiedAt = type(modifiedAt.lists) == 'table' and modifiedAt.lists or {}
	local listSetModifiedAt = modifiedAt.listSet
	if sameListSet then
		listSetModifiedAt = service:GetNewestListSetModifiedAt(config.id, listSetModifiedAt)
	elseif not IsModificationTime(listSetModifiedAt) then
		listSetModifiedAt = nil
	end
	ApplyModifiedAt(config, modifiedAt.config, service.Configuration)
	for id, list in pairs(lists) do
		ApplyModifiedAt(list, listModifiedAt[id], service.List)
	end

	if pending and service.Configuration.db[config.id] and (contentsChanged or not sameListSet) then
		local checkpoint, reason = service:CreateCheckpoint(config.id)
		if not checkpoint then
			Logging:Warn("OnBroadcastReceived() : %s", tostring(reason))
			return
		end
	end

	if pending then self:CancelBroadcastRequest() end
	service.Configuration:Add(config, false)
	for _, list in pairs(lists) do
		service.List:Add(list, false)
	end
	if config.default then service:EnsureSingleDefaultConfiguration(config) end
	for id, list in pairs(current) do
		if not lists[id] then service.List:Remove(list, false) end
	end
	service:SetListSetModifiedAt(config.id, listSetModifiedAt)
	Lists:Refresh()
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
	end
end

function ListsDP:OnModeChange(_, _, flag)
	if flag == C.Modes.Replication then
		self:OnGroupEvent()
	end
end

function ListsDP:OnGroupEvent()
	if self:IsEnabled() and AddOn:ReplicationModeEnabled() and not IsInRaid() then
		Replication():Start()
	else
		Replication():Stop()
	end
end

if AddOn._IsTestContext() then
	function ListsDP:ReconstructResponse(payload)
		return Response:reconstitute(payload)
	end
end