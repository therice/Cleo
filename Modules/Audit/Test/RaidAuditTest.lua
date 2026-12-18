local AddOnName, AddOn, Util, CDB, Encounter, Date, DateFormat, df

local function NewTrafficAuditDb(ta, data)
	local db = NewAceDb(ta.defaults)
	for k, history in pairs(data) do
		db.factionrealm[k] = history
	end
	ta.db = db
	ta.history = CDB(db.factionrealm)
end

function parse_date(s)
	return df:parse(s)
end

function parse_utc(s)
	local d = parse_date(s)
	return d:toUTC()
end


--- @type Models.Audit.RaidRosterRecord
local RaidRosterRecord
--- @type Models.Audit.RaidAttendanceStatistics
local RaidAttendanceStatistics
--- @type Models.Audit.RaidStatistics
local RaidStatistics

describe("Raid Audit", function()
	setup(function()
		AddOnName, AddOn = loadfile("Test/TestSetup.lua")(true, 'Modules_TrafficAudit')
		loadfile('Modules/Audit/Test/RaidAuditTestData.lua')()
		Util, CDB, Encounter = AddOn:GetLibrary('Util'), AddOn.ImportPackage('Models').CompressedDb, AddOn:GetLibrary("Encounter")
		RaidRosterRecord = AddOn.Package('Models.Audit').RaidRosterRecord
		RaidAttendanceStatistics = AddOn.Package('Models.Audit').RaidAttendanceStatistics
		RaidStatistics = AddOn.Package('Models.Audit').RaidStatistics
		AddOnLoaded(AddOnName, true)
		Date, DateFormat = AddOn.Package('Models').Date, AddOn.Package('Models').DateFormat
		df = DateFormat()
	end)

	teardown(function()
		After()
	end)

	describe("lifecycle", function()
		it("is enabled on startup", function()
			local ra = AddOn:RaidAuditModule()
			assert(ra)
			assert(ra:IsEnabled())
		end)
		it("can be disabled", function()
			AddOn:ToggleModule("RaidAudit")
			local ra = AddOn:RaidAuditModule()
			assert(ra)
			assert(not ra:IsEnabled())
		end)
		it("can be enabled", function()
			AddOn:ToggleModule("RaidAudit")
			local ra = AddOn:RaidAuditModule()
			assert(ra)
			assert(ra:IsEnabled())
		end)
	end)

	describe("functional", function()
		--- @type RaidAudit
		local ra
		local cpairs = CDB.static.pairs

		setup(function()
			AddOn:CallModule("RaidAudit")
			ra = AddOn:RaidAuditModule()
			NewTrafficAuditDb(ra, { })
		end)

		teardown(function()
			ra = nil
		end)

		it("refreshes the selected date and invalidates cached statistics after a new record", function()
			NewTrafficAuditDb(ra, {})
			local function AddRecord(timestamp, encounterId)
				local record = RaidRosterRecord(timestamp)
				record.actor = {AddOn.player:GetClassId(), AddOn.player:GetShortName()}
				record.players = {record.actor}
				record.instanceId = 409
				record.encounterId = encounterId
				record.encounterDifficultyId = 3
				record.success = true
				ra:OnRecordAdd(record)
			end

			local first = parse_utc('2022-11-09T12:00:00Z').time
			local start, earlier, later = Date(first - 3600), Date(first + 120), Date(first + 86400)
			AddRecord(first, 663)
			local earlyStats = ra:GetRaidStatistics(start, earlier)
			local lateStats = ra:GetRaidStatistics(start, later)
			assert.equals(1, earlyStats.instances[409].total)
			assert.equals(1, lateStats.instances[409].total)

			AddOn:PrepareForLaunch()
			ra.interfaceFrame:Show()
			local frame = ra.raidTab.tab
			frame:Show()
			ra.raidTab:BuildData()
			local dates = frame.date
			dates:SetSelection(1)
			dates.events.OnClick(nil, nil, dates.data, nil, 1, 1, 1, dates, AddOn.Constants.Buttons.Left)
			assert.equals(1, #frame.st.filtered)

			local theme = AddOn.Require('UI.Theme')
			local heading
			local details = stub(frame.moreInfo, "AddDoubleLine", function(_, ...) heading = {...} end)
			finally(function() details:revert() end)
			ra.raidTab:UpdateMoreInfo(frame, frame.st.data, 1)
			assert.is_true(frame.moreInfo:GetOwner() == ra.interfaceFrame)
			assert.equals("ANCHOR_RIGHT", frame.moreInfo.anchorType)
			assert.same({
				AddOn.Locale["members"], 1,
				theme.Accent[1], theme.Accent[2], theme.Accent[3], unpack(theme.Text, 1, 3)
			}, heading)

			AddRecord(first + 60, 664)
			assert.equals(2, #frame.st.filtered)
			assert.equals(2, ra:GetRaidStatistics(start, earlier).instances[409].total)
			assert.equals(2, ra:GetRaidStatistics(start, later).instances[409].total)

			ra:Delete(1)
			assert.equals(0, #frame.st.filtered)
			assert.is_nil(dates:GetSelection())

			frame:Hide()
			local raidStats, playerStats = ra.raidStatsTab, ra.playerStatsTab
			playerStats.tab:Hide()
			raidStats.tab:Show()
			AddRecord(Date().time, 663)
			assert.equals(2, #raidStats.tab.st.data)

			raidStats.tab:Hide()
			playerStats.tab:Show()
			AddRecord(Date().time, 664)
			assert.equals(1, #playerStats.tab.st.data)
		end)

		it("raid statistics", function()
			NewTrafficAuditDb(ra, RaidAuditTestData_1)
			local stats = RaidStatistics.For(function() return cpairs(ra:GetHistory()) end)
			local totals = stats:GetTotals(7)
			assert(Util.Tables.Count(totals.instances) == 3)
		end)
		it("raid statistics filtered by dates", function()
			NewTrafficAuditDb(ra, RaidAuditTestData_2)
			local sd, ed = parse_utc('2022-11-08T15:00:00Z'), parse_utc('2022-12-06T15:00:00Z')
			local stats = ra:GetRaidStatistics(sd, ed)
			--print(Util.Objects.ToString(stats))
			assert(Util.Tables.Count(stats.instances) == 4)
		end)
		it("raid statistics filtered by days", function()
			NewTrafficAuditDb(ra, RaidAuditTestData_2)
			local stats = ra:GetRaidStatistics(14)
			--print(Util.Objects.ToString(stats))
			assert(Util.Tables.Count(stats.instances) <= 4)
		end)
		it("attendance statistics", function()
			NewTrafficAuditDb(ra, RaidAuditTestData_1)
			local stats = RaidAttendanceStatistics.For(function() return cpairs(ra:GetHistory()) end)
			local totals = stats:GetTotals(30)
			--print(Util.Objects.ToString(totals))
			assert(Util.Tables.Count(totals) > 0)
		end)
		it("attendance statistics filtered by dates", function()
			NewTrafficAuditDb(ra, RaidAuditTestData_2)
			local sd, ed = parse_utc('2022-11-08T15:00:00Z'), parse_utc('2022-12-06T15:00:00Z')
			local stats = ra:GetAttendanceStatistics(sd, ed)
			assert(stats.total == 12)
		end)
		it("attendance statistics filtered by days", function()
			NewTrafficAuditDb(ra, RaidAuditTestData_2)
			local stats = ra:GetAttendanceStatistics(14)
			assert(stats.total <= 8)
		end)
		it("counts attendance across raids and credits alts using the current mapping", function()
			NewTrafficAuditDb(ra, {})
			local date = parse_utc('2022-11-09T12:00:00Z').time
			local main, otherMain, alt = "First Main", "Second Main", "Alt Player"
			local function AddRecord(timestamp, instanceId, players)
				local record = RaidRosterRecord(timestamp)
				record.actor = players[1]
				record.players = players
				record.instanceId = instanceId
				record.encounterId = 663
				record.encounterDifficultyId = 3
				record.success = true
				ra:OnRecordAdd(record)
			end
			AddRecord(date, 409, {{1, main}, {1, alt}})
			AddRecord(date + 86400, 469, {{1, alt}})
			local start, finish = Date(date - 60), Date(date + 86460)
			local credited = ra:GetAttendanceStatistics(start, finish, function(name) return name == alt and main or name end)
			assert.equals(2, credited.total)
			assert.equals(2, credited.players[main].count)
			assert.is_nil(credited.players[alt])

			local remapped = ra:GetAttendanceStatistics(start, finish, function(name) return name == alt and otherMain or name end)
			assert.equals(2, remapped.total)
			assert.equals(1, remapped.players[main].count)
			assert.equals(2, remapped.players[otherMain].count)

			local recorded = ra:GetAttendanceStatistics(start, finish)
			assert.equals(2, recorded.total)
			assert.equals(1, recorded.players[main].count)
			assert.equals(2, recorded.players[alt].count)
		end)
		describe("completed raid weeks", function()
			local week = 7 * 86400
			local reset = 1793718000 -- Tuesday, November 3, 2026 at 15:00 UTC
			local now, clock

			before_each(function()
				now = reset + 3600
				clock = stub(_G, "GetServerTime", function() return now end)
				NewTrafficAuditDb(ra, {})
				ra:InvalidateStatistics()
			end)

			after_each(function()
				clock:revert()
				ra:InvalidateStatistics()
			end)

			local function checkInterval(days, span, finish)
				local sd, ed, interval = ra:GetNormalizedInterval(days)
				assert.equals(finish - span * week, sd.time)
				assert.equals(finish - 1, ed.time)
				assert.equals(span * 7, interval)
			end

			it("returns the requested full weeks when history is empty", function()
				checkInterval(28, 4, reset)
				checkInterval(30, 4, reset)
			end)

			it("skips gaps and counts multiple encounters in the same week once", function()
				for _, age in ipairs({5, 1, 3, 1, 9}) do
					ra:GetHistory():insert({timestamp = reset - age * week})
				end
				checkInterval(14, 3, reset)
				checkInterval(21, 5, reset)
				checkInterval(28, 9, reset)
				checkInterval(36, 9, reset)
			end)

			it("refreshes a short history after an encounter and across the weekly reset", function()
				ra:GetHistory():insert({timestamp = reset - 6 * week})
				checkInterval(14, 6, reset)
				ra:OnRecordAdd(RaidRosterRecord(reset - week))
				ra:OnRecordAdd(RaidRosterRecord(reset))
				checkInterval(14, 6, reset)
				now = reset + week - 1
				checkInterval(14, 6, reset)
				now = reset + week
				checkInterval(14, 2, reset + week)
			end)
		end)

		it("filtered iterator", function()
			NewTrafficAuditDb(ra, RaidAuditTestData_2)

			local sd, ed, d = parse_utc('2022-11-08T15:00:00Z'), parse_utc('2022-11-22T15:00:00Z')
			for k, v in ra:GetHistoryFiltered(sd, ed)() do
				d = Date(v.timestamp)
				--print(tostring(k) .. ' -> ' .. tostring(Date(v.timestamp)))
				assert(d >= sd and d <= ed)
			end
		end)
	end)
end)
