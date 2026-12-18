--- @type AddOn
local _, AddOn = ...
local L, C  = AddOn.Locale, AddOn.Constants
--- @type LibLogging
local Logging =  AddOn:GetLibrary("Logging")
--- @type LibUtil
local Util = AddOn:GetLibrary("Util")
--- @type Models.CompressedDb
local CDB = AddOn.ImportPackage('Models').CompressedDb
--- @type Core.Comm
local Comm = AddOn.RequireOnUse('Core.Comm')
local UIUtil = AddOn.RequireOnUse('UI.Util')
--- @type Models.Date
local Date = AddOn.ImportPackage('Models').Date
--- @type Models.Audit.RaidRosterRecord
local RaidRosterRecord =  AddOn.ImportPackage('Models.Audit').RaidRosterRecord
--- @type Models.Audit.RaidAttendanceStatistics
local RaidAttendanceStatistics =  AddOn.ImportPackage('Models.Audit').RaidAttendanceStatistics
--- @type Models.Audit.RaidStatistics
local RaidStatistics =  AddOn.ImportPackage('Models.Audit').RaidStatistics

--- @class RaidAudit
local RA = AddOn:NewModule("RaidAudit")

RA.TrackingType = {
	EncounterStart       = 1,
	EncounterEnd         = 2,
	EncounterStartAndEnd = 3,
}

RA.defaults = {
	profile  = {
		enabled      = true,
		trackingType = RA.TrackingType.EncounterEnd,
		autoPurge = {
			enabled     = true, -- is auto purging enabled
			ageInDays   = 60,   -- purge threshold
			recurrence  = 3,    -- how often to auto-purge
			lts         = nil,  -- last time purge was completed
		}
	},
	factionrealm = {

	}
}

local cpairs = CDB.static.pairs

function RA:OnInitialize()
	Logging:Debug("OnInitialize(%s)", self:GetName())
	self.db = AddOn.Libs.AceDB:New(AddOn:Qualify('RaidAudit'), RA.defaults)
	self.history = CDB(self.db.factionrealm)
	-- cache of various stats which could be used elsewhere
	self.stats = {attendance = {}, raid = {}}
	self.intervalCache = {}

	self.Send = Comm():GetSender(C.CommPrefixes.Audit)
	AddOn:SyncModule():AddHandler(
		self:GetName(),
		L['attendance_audit'],
		function () return self:GetDataForSync() end,
		function(data) self:ImportDataFromSync(data) end
	)
end

function RA:OnEnable()
	Logging:Debug("OnEnable(%s)", self:GetName())
	self:SubscribeToComms()
end

function RA:OnDisable()
	Logging:Debug("OnEnable(%s)", self:GetName())
	self:UnsubscribeFromComms()
end

--- @param validate boolean if true history will be validated to insure no incorrect records before being returned
--- @return Models.CompressedDb
function RA:GetHistory(validate)
	validate = (validate == true)
	if validate then
		local toRemove = {}
		for row, data in cpairs(self.history) do
			--- @type Models.Audit.RaidRosterRecord
			local entry = RaidRosterRecord:reconstitute(data)
			if not entry or not entry:IsValid() then
				Util.Tables.Push(toRemove, tonumber(row))
			end
		end

		if #toRemove > 0 then
			Logging:Warn("GetHistory() : validation determined the following should be removed %s", Util.Objects.ToString(toRemove))
			table.sort(toRemove, function(a, b) return a > b end)
			for _, idx in ipairs(toRemove) do
				Logging:Warn("GetHistory() : removing entry %d", idx)
				self.history:del(idx)
			end
			self:InvalidateStatistics()
		end
	end

	return self.history
end

--- @param sd Models.Date the start date for history
--- @param ed Models.Date the end date for history
--- @return function
function RA:GetHistoryFiltered(sd, ed)
	assert(sd and ed, "start and end dates were not provided")
    return function()
	    return cpairs(
		    self:GetHistory(),
		    function(_, v)
			    local d = Date(v.timestamp)
			    return d >= sd and d <= ed
		    end
	    )
    end
end

function RA:SubscribeToComms()
	Logging:Debug("SubscribeToComms(%s)", self:GetName())
	self.commSubscriptions = Comm():BulkSubscribe(C.CommPrefixes.Audit, {
		[C.Commands.RaidRosterAuditAdd] = function(data, sender)
			Logging:Debug("RaidRosterAuditAdd from %s", tostring(sender))
			local record = RaidRosterRecord:reconstitute(unpack(data))
			self:OnRecordAdd(record)
		end
	})
end

function RA:UnsubscribeFromComms()
	Logging:Debug("UnsubscribeFromComms(%s)", self:GetName())
	AddOn.Unsubscribe(self.commSubscriptions)
	self.commSubscriptions = nil
end

--- @param encounter Models.Encounter
function RA:OnEncounterEvent(encounter)
	Logging:Trace("OnEncounterEvent() : %s", Util.Objects.ToString(encounter))
	-- create record and broadcast if settings dictate it should be done
	-- pre-requisites for this being called is already evaluated (valid encounter, is ML, and Cleo handling loot)
	local enabled, trigger = self.db.profile.enabled, self.db.profile.trackingType
	-- we are tracking raids and
	--  'encounter start' and no success data OR
	--  'encounter end' and success data
	--  'encounter start and end'
	if enabled and
		((trigger == RA.TrackingType.EncounterStart and encounter.success == nil) or
		 (trigger == RA.TrackingType.EncounterEnd and encounter.success ~= nil) or
		 (trigger == RA.TrackingType.EncounterStartAndEnd)) then
		self:Broadcast(RaidRosterRecord.For(encounter))
	end
end

--- @param record Models.Audit.RaidRosterRecord
function RA:OnRecordAdd(record)
	Logging:Trace("OnRecordAdd() : %s", Util.Objects.ToString(record and record:toTable() or {}))
	self:GetHistory():insert(record:toTable())
	self:OnHistoryChanged()
end

function RA:InvalidateStatistics()
	Util.Tables.Wipe(self.stats.attendance)
	Util.Tables.Wipe(self.stats.raid)
	Util.Tables.Wipe(self.intervalCache)
end

function RA:OnHistoryChanged()
	self:InvalidateStatistics()
	UIUtil().QueueRefresh(self, self.Refresh)
end

--- @param record Models.Audit.RaidRosterRecord
function RA:Broadcast(record)
	-- if in test mode and not development mode, return
	if (AddOn:TestModeEnabled() and not AddOn:DevModeEnabled()) then
		return
	end

	local channel = (IsInRaid() or IsInGroup()) and C.group or (IsInGuild() and C.guild or C.player)
	self:Send(channel, C.Commands.RaidRosterAuditAdd, record)
end

local WeekSeconds = 7 * 86400
-- The first Tuesday reset after the Unix epoch (Thursday) was five days later at 15:00 UTC.
local ResetOffset = 5 * 86400 + 15 * 3600

-- Count completed raid weeks, skipping weeks without any recorded encounters.
function RA:GetNormalizedInterval(intervalInDays)
	assert(Util.Objects.IsNumber(intervalInDays) and intervalInDays >= 7, "expected at least one full raid week")
	local requested = floor(intervalInDays / 7)
	local now = GetServerTime()
	local reset = now - (now - ResetOffset) % WeekSeconds
	local cache = self.intervalCache
	if cache.reset ~= reset then
		-- Only visit recorded weeks. Searching farther back for each empty week
		-- never terminates when fewer than the requested number exist.
		local seen, weeks = {}, {}
		for _, record in cpairs(self:GetHistory()) do
			local timestamp = record.timestamp
			if Util.Objects.IsNumber(timestamp) and timestamp < reset then
				local age = math.ceil((reset - timestamp) / WeekSeconds)
				if not seen[age] then
					seen[age] = true
					weeks[#weeks + 1] = age
				end
			end
		end
		table.sort(weeks)
		cache.reset, cache.weeks = reset, weeks
	end

	-- With limited history, cover the requested span and any older available raids.
	local weeks = cache.weeks
	local span = math.max(requested, weeks[requested] or weeks[#weeks] or 0)
	-- GetHistoryFiltered includes both endpoints. The reset itself starts the next week.
	return Date(reset - span * WeekSeconds), Date(reset - 1), span * 7
end

--- @param sd Models.Date|number the start date for history, or a number specifying days will be calculated
--- @param ed Models.Date the end date for history, can be nil if first parameter is a number
--- @param playerMappingFn  function<string> yields the name of passed player (string) to 'main' as/if needed
function RA:GetAttendanceStatistics(sd, ed, playerMappingFn)
	-- if a number, calculate the date range
	if Util.Objects.IsNumber(sd) then
		local now = Date():clear_time()
		local start = Date(now):add {day = -sd}
		sd, ed = start, now:end_of_day()
	end
	assert(sd and ed, "start and end dates were not provided")

	local cacheKey = Util.Strings.Join('_', tostring(sd), tostring(ed))
	local check, ret = pcall(
		function()
			local stats = self.stats.attendance[cacheKey]
			if not stats then
				-- Cache the recorded attendance. Main/alt credit depends on the caller.
				stats = RaidAttendanceStatistics.For(function() return self:GetHistoryFiltered(sd, ed)() end)
				self.stats.attendance[cacheKey] = stats
			end

			return stats:GetTotals(nil, playerMappingFn)
		end
	)

	if not check then
		Logging:Warn("Error processing Raid Audit : %s", tostring(ret))
		AddOn:Print("Error processing Raid Audit")
	else
		return ret
	end
end

function RA:GetRaidStatistics(sd, ed)
	-- if a number, calculate the date range
	if Util.Objects.IsNumber(sd) then
		local now = Date()
		local start = Date(now):add {day = -sd}
		sd, ed = start, now
	end
	assert(sd and ed, "start and end dates were not provided")
	local cacheKey = Util.Strings.Join('_', tostring(sd), tostring(ed))

	local check, ret = pcall(
		function()
			if Util.Tables.IsEmpty(self.stats.raid[cacheKey]) then
				local stats = RaidStatistics.For(function() return self:GetHistoryFiltered(sd, ed)() end)
				if stats then
					self.stats.raid[cacheKey] = stats:GetTotals()
				end
			end

			return self.stats.raid[cacheKey] or {}
		end
	)

	if not check then
		Logging:Warn("Error processing Raid Audit : %s", tostring(ret))
		AddOn:Print("Error processing Raid Audit")
	else
		return ret
	end
end

function RA:GetDataForSync()
	Logging:Debug("GetDataForSync()")
	if AddOn:DevModeEnabled() then
		Logging:Debug("GetDataForSync() : count=%d", Util.Tables.Count(self.db.factionrealm))

		local db = self.db.factionrealm
		local send = {}

		while Util.Tables.Count(send) < math.min(10, Util.Tables.Count(db)) do
			local v = Util.Tables.Random(db)
			if Util.Objects.IsString(v) then
				table.insert(send, v)
			end
		end

		Logging:Debug("GetDataForSync() : randomly selected entries count is %d", #send)
		return send
	else
		return self.db.factionrealm
	end
end

function RA:ImportDataFromSync(data)
	Logging:Debug(
		"ImportDataFromSync() : current history count is %d, import history count is %d",
		Util.Tables.Count(self.db.factionrealm),
		Util.Tables.Count(data)
	)

	local persist = (not AddOn:DevModeEnabled() and AddOn:PersistenceModeEnabled()) or AddOn._IsTestContext()
	if Util.Tables.Count(data) > 0 then
		-- make a copy of current history and sort it by timestamp
		-- will take a one time hit here, but will make searching able to be short circuited when
		-- timestamp of existing history is past any import entry
		local orderedHistory = {}
		for _, e in cpairs(self.history) do Util.Tables.Push(orderedHistory, e) end
		Util.Tables.Sort(orderedHistory, function(a, b) return a.timestamp < b.timestamp end)

		local function FindExistingEntry(importe)
			for i , e in pairs(orderedHistory) do
				-- if we've gone further into future than import record, it won't be found
				if e.timestamp > importe.timestamp then
					Logging:Debug(
						"FindExistingEntry(%s) : current history ts '%d' is after import ts '%d', aborting search...",
						e.id, e.timestamp, importe.timestamp
					)
					break
				end

				if e.timestamp == importe.timestamp then
					Logging:Debug(
						"FindExistingEntry(%s) : current history ts '%d' is equal to import ts '%d', performing final evaluation",
						e.id, e.timestamp, importe.timestamp
					)

					if Util.Strings.Equal(e.id, importe.id) then
						return i, e
					end
				end
			end
		end


		local cdb = CDB(data)
		local imported, skipped = 0, 0
		for _, entryTable in cpairs(cdb) do
			Logging:Debug("ImportDataFromSync(%s) : examining import entry", entryTable.id)
			local _, existing = FindExistingEntry(entryTable)
			if existing then
				Logging:Debug("ImportDataFromSync(%s) : found existing entry in history, skipping...", entryTable.id)
				skipped = skipped + 1
			else
				Logging:Debug("ImportDataFromSync(%s) : entry does not exist in history, adding...", entryTable.id)
				if persist then
					self.history:insert(entryTable)
				end
				imported = imported + 1
			end
		end

		if persist and imported > 0 then
			self:OnHistoryChanged()
		end

		Logging:Debug("ImportDataFromSync(%s) : imported %s history entries, skipped %d import history entries, new history entry count is %d",
		              tostring(persist),
		              imported,
		              skipped,
		              Util.Tables.Count(self.db.factionrealm)
		)
		AddOn:Print(format(L['import_successful_with_count'], AddOn.GetDateTime(), self:GetName(), imported))
	else
		AddOn:Print(format(L['import_successful_with_count'], AddOn.GetDateTime(), self:GetName(), 0))
	end
end

function RA:Delete(ageInDays)
	if ageInDays then
		local cutoff = Date()
		cutoff:add{day = -ageInDays}
		Logging:Debug("Delete(%d) : Deleting history before %s", ageInDays, tostring(cutoff))
		local history = self:GetHistory()

		-- cannot mutate as you iterated, so capture data to retain
		local retain, deleteCount = {}, 0
		for row, data in cpairs(history) do
			--- @type Models.Audit.RaidRosterRecord
			local entry = RaidRosterRecord:reconstitute(data)
			local ts = Date(entry.timestamp)
			if ts < cutoff then
				Logging:Debug("Delete() : deleting entry %s (%s)", row, tostring(ts))
				deleteCount = deleteCount + 1
			else
				Util.Tables.Push(retain, data)
			end
		end

		-- probably a better way to do this than clearing and re-inserting
		-- however, i'm feeling lazy today
		if deleteCount > 0 then
			history:clear()
			for _, data in pairs(retain) do
				history:insert(data)
			end
			self:OnHistoryChanged()
		end
	end
end

--[[
function RA:ConfigSupplement()
	return L["attendance_audit"], function(container) self:LayoutConfigSettings(container) end
end
--]]

function RA:LaunchpadSupplement()
	return L["attendance_audit"], function(container) self:LayoutInterface(container) end , true
end
