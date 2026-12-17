local AddOnName, AddOn
local TrafficRecord, Util, CDB
local Configuration, List, Player
local history = {}

describe("Traffic Audit Record", function()
	setup(function()
		AddOnName, AddOn = loadfile("Test/TestSetup.lua")(true, 'Audit_Loot')
		local AuditPkg = AddOn.Package('Models.Audit')
		TrafficRecord = AuditPkg.TrafficRecord
		CDB = AddOn.Package('Models').CompressedDb
		Util,Player = AddOn:GetLibrary('Util'), AddOn.Package('Models').Player
		Configuration, List = AddOn.Package('Models.List').Configuration, AddOn.Package('Models.List').List
		AddOn.player = Player:Get("Player1")
	end)

	teardown(function()
		history = {}
		AddOn.player = nil
		After()
	end)

	describe("creation", function()
		it("from no args", function()
			local entry = TrafficRecord()
			assert(entry:FormattedTimestamp() ~= nil)
			assert(entry.id:match("(%d+)-(%d+)"))
		end)
		it("from instant #travisignore", function()
			local entry = TrafficRecord(1585928063)
			assert(entry:FormattedTimestamp() == "04/03/2020 09:34:23")
			assert(entry.id:match("1585928063-(%d+)"))
		end)
		it("for config/list ", function()
			local c = Configuration.CreateInstance()
			local l = List.CreateInstance(c.id)
			local record = TrafficRecord.For(c)
			assert(record.config)
			assert(not record.list)
			--print(Util.Objects.ToString(record:toTable()))
			record = TrafficRecord.For(c, l)
			assert(record.config)
			assert(record.list)
			print(Util.Objects.ToString(record:toTable()))
		end)
	end)

	describe("priority changes", function()
		local function priorityRecord()
			local config = Configuration.CreateInstance()
			local record = TrafficRecord.For(config, List.CreateInstance(config.id))
			record:SetAction(TrafficRecord.ActionType.Modify)
			return record
		end

		it("keeps the original delta and identifies additions, removals and moves by GUID", function()
			local record = priorityRecord()
			local before = {"A", "B", "C", "D", "E"}
			local after = {"D", "B", "F", "A"}
			local delta = Util.Patch.diff(before, after)
			record:SetModification("players", delta, {[1] = "A", [3] = "C", [4] = "D", [5] = "E"}, #after)
			local db = CDB({})
			db:insert(record:toTable())
			local read = TrafficRecord:reconstitute(db:get(1))
			assert.same(record.delta, read.delta)
			local changes = read:GetPriorityChanges()
			assert.same({
				{guid = "D", before = 4, after = 1},
				{guid = "F", after = 3},
				{guid = "A", before = 1, after = 4},
				{guid = "C", before = 3},
				{guid = "E", before = 5},
			}, changes.moves)
			assert.same({1, 1, 1, 2, 1}, {changes.promoted, changes.demoted, changes.added, changes.removed, changes.unchanged})
		end)

		it("distinguishes clearing a list from adding all players and from no movement", function()
			local record = priorityRecord()
			local players = {"A", "B"}
			record:SetModification("players", Util.Patch.diff(players, {}), players, 0)
			assert.equals(2, record:GetPriorityChanges().removed)
			record:SetModification("players", Util.Patch.diff({}, players), {}, 2)
			assert.equals(2, record:GetPriorityChanges().added)
			record:SetModification("players", {}, {}, 2)
			local changes = record:GetPriorityChanges()
			assert.equals(0, #changes.moves)
			assert.equals(2, changes.unchanged)
		end)

		it("only recovers legacy drops when both versions verify, without changing the record or list", function()
			local config = Configuration.CreateInstance()
			local list = List.CreateInstance(config.id)
			list:SetPlayers("Player1", "Player2", "Player3", "Player4", "Player5")
			local ref, before = list:ToRef(false), list:GetPlayers(true)
			local a, b, c = list.players[1], list.players[3], list.players[5]
			list.players[1], list.players[3], list.players[5] = b, c, a
			local record = TrafficRecord.For(config, list)
			record:SetAction(TrafficRecord.ActionType.Modify)
			record:SetReference(ref)
			record:SetModification("players", Util.Patch.diff(before, list:GetPlayers(true)))
			record:SetLootRecord({owner = a, id = "loot"})
			local saved, savedList = record:toTable(), list:toTable()
			local changes = record:GetPriorityChanges(list)
			assert.same({guid = before[1], before = 1, after = 5}, changes.winner)
			assert.same({2, 1, 2}, {changes.promoted, changes.demoted, changes.unchanged})
			assert.same(saved, record:toTable())
			assert.same(savedList, list:toTable())
			assert.is_nil(record:GetPriorityChanges(nil))
			local afterHash = record.list.hash
			record.list.hash = "different"
			assert.is_nil(record:GetPriorityChanges(list))
			record.list.hash = afterHash
			record.ref.hash = "different"
			assert.is_nil(record:GetPriorityChanges(list))
		end)

		local function edit(config, list, players, withBefore)
			local ref, before = list:ToRef(false), list:GetPlayers(true)
			list:SetPlayers(unpack(players))
			list:NewRevision()
			local record = TrafficRecord.For(config, list)
			record:SetAction(TrafficRecord.ActionType.Modify)
			record:SetReference(ref)
			local delta = Util.Patch.diff(before, list:GetPlayers(true))
			local previous
			if withBefore then
				previous = {}
				for slot in pairs(delta) do previous[slot] = before[slot] end
			end
			record:SetModification("players", delta, previous, list:GetPlayerCount())
			return record
		end

		local function index(...)
			local priorities = AddOn.Package("Models.Audit").PriorityHistory()
			for _, entry in ipairs({...}) do priorities:Add(entry) end
			return priorities
		end

		it("bridges a missing edit using the preceding patch and verifies the earlier drops in revision order", function()
			local config = Configuration.CreateInstance()
			local list = List.CreateInstance(config.id)
			local a, b, c = "Player1", "Player2", "Player3"
			local d = Player("Player-1-00000004", "Four", "MAGE")
			local e = Player("Player-1-00000005", "Five", "MAGE")
			local f = Player("Player-1-00000006", "Six", "MAGE")
			list:SetPlayers(a, b, c, d, e, f)
			local prior = edit(config, list, {a, b, c, e, f, d})
			local selected = edit(config, list, {b, c, a, e, f, d})
			selected:SetLootRecord({owner = list:GetPlayer(3), id = "award"})
			edit(config, list, {b, c, a, d, e, f}) -- absent from history
			local recent = edit(config, list, {b, a, d, e, f, c})
			local savedList, savedRecord = list:toTable(), selected:toTable()
			assert.is_nil(selected:GetPriorityChanges(list))
			assert.is_nil(selected:GetPriorityChanges(list, index(selected, recent)))

			local history = index(selected, recent, prior)
			local changes = selected:GetPriorityChanges(list, history)
			assert.same({guid = selected.lr[1], before = 1, after = 3}, changes.winner)
			assert.same({2, 1, 3}, {changes.promoted, changes.demoted, changes.unchanged})
			assert.equals(1, prior:GetPriorityChanges(list, history).demoted)
			assert.equals(4, recent:GetPriorityChanges(list, history).promoted)
			assert.same(savedList, list:toTable())
			assert.same(savedRecord, selected:toTable())

			local after = selected.list.hash
			selected.list.hash = "invalid"
			assert.is_nil(selected:GetPriorityChanges(list, index(selected, prior, recent)))
			selected.list.hash = after
			selected.ref.hash = "invalid"
			assert.is_nil(selected:GetPriorityChanges(list, index(selected, prior, recent)))
		end)

		it("uses a complete earlier roster when the current one has grown, and rejects partial replays", function()
			local config = Configuration.CreateInstance()
			local list = List.CreateInstance(config.id)
			local a, b, c, d = "Player1", "Player2", "Player3", "Player4"
			local seed = edit(config, list, {a, b, c})
			local award = edit(config, list, {b, a, c})
			local joined = edit(config, list, {b, a, c, d})
			list:SetPlayers(b, a, c, d, Player("Player-1-00000005", "Five", "MAGE"))
			local saved = list:toTable()
			local history = index(award, seed, joined)
			assert.equals(1, award:GetPriorityChanges(list, history).promoted)
			assert.equals(1, joined:GetPriorityChanges(list, history).added)
			assert.same(saved, list:toTable())

			assert.is_nil(joined:GetPriorityChanges(list, index(award, joined)))
			joined.list.hash = "invalid"
			assert.is_nil(joined:GetPriorityChanges(list, index(seed, award, joined)))
		end)

		it("undoes recorded additions and removals for older drops and isolates each list", function()
			local config = Configuration.CreateInstance()
			local list = List.CreateInstance(config.id)
			local a, b, c, d = "Player1", "Player2", "Player3", "Player4"
			list:SetPlayers(a, b, c)
			local old = edit(config, list, {b, c, a})
			local removed = edit(config, list, {b, a}, true)
			local added = edit(config, list, {b, a, d}, true)
			local saved = list:toTable()
			local other = List.CreateInstance(config.id)
			other:SetPlayers(a, b, c)
			local unrelated = edit(config, other, {a, c, b})
			local history = index(removed, unrelated, old, added)
			assert.equals(1, added:GetPriorityChanges(nil, history).added)
			assert.equals(1, removed:GetPriorityChanges(nil, history).removed)
			assert.is_nil(old:GetPriorityChanges(nil, history))
			assert.is_nil(old:GetPriorityChanges(other, history))
			local hash, calls = List.hash, 0
			finally(function() List.hash = hash end)
			List.hash = function(self, ...)
				calls = calls + 1
				return hash(self, ...)
			end
			assert.equals(2, old:GetPriorityChanges(list, history).promoted)
			-- Current list, before the recorded edits, and before the legacy award.
			assert.equals(3, calls)
			assert.equals(2, old:GetPriorityChanges(list, history).promoted)
			assert.equals(3, calls)
			assert.equals(1, unrelated:GetPriorityChanges(other, history).promoted)
			assert.same(saved, list:toTable())
		end)
	end)

	--[[
	describe("marshalling", function()
		it("to table", function()
			local entry = TrafficRecord(1585928063)
			local asTable = entry:toTable()
			assert(asTable.timestamp == 1585928063)
			assert(asTable.auditVersion ~= nil)
			assert(asTable.auditVersion.major >= 1)
		end)
		it("from table", function()
			local entry1 = TrafficRecord(1585928063)
			local asTable = entry1:toTable()
			local entry2 = TrafficRecord:reconstitute(asTable)
			assert.equals(entry1.id, entry2.id)
			assert.equals(entry1.timestamp, entry2.timestamp)
			assert.equals(entry1.auditVersion.major, entry2.auditVersion.major)
			-- invoke to make sure class meta-data came back with reconstitute
			entry2.auditVersion:nextMajor()
			assert.equals(tostring(entry1.auditVersion), tostring(entry2.auditVersion))
		end)
	end)
	--]]

	--[[
	describe("stats", function()
		it("creation", function()
			local stats = LootStatistics()
			for k,  e in pairs(history) do
				for i, v in ipairs(e) do
					stats:ProcessEntry(k, v, i)
				end
			end

			local se = stats:Get('Gnomechómsky-Atiesh')
			local totals = se:CalculateTotals()
			assert(totals.count == 14)
			assert(totals.raids.count == 10)

			print(Util.Objects.ToString(totals))
		end)
	end)
	--]]
end )