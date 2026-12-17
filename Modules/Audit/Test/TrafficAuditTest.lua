local AddOnName, AddOn, Util, CDB

local function NewTrafficAuditDb(ta, data)
	local db = NewAceDb(ta.defaults)
	for k, history in pairs(data) do
		db.factionrealm[k] = history
	end
	ta.db = db
	ta.history = CDB(db.factionrealm)
end

-- A spy on each tooltip line would deep-copy the whole launchpad for every row.
local function CaptureDetails(tip)
	local addLine, addRow = tip.AddLine, tip.AddDoubleLine
	local headings, rows = {}, {}
	tip.AddLine = function(_, label, ...) headings[label] = {...} end
	tip.AddDoubleLine = function(_, label, ...) rows[label] = {...} end
	finally(function() tip.AddLine, tip.AddDoubleLine = addLine, addRow end)
	return headings, rows
end

--- @type Models.List.Configuration
local Configuration
--- @type Models.List.List
local List
--- @type Models.Audit.TrafficRecord
local TrafficRecord


describe("Traffic Audit", function()
	setup(function()
		AddOnName, AddOn = loadfile("Test/TestSetup.lua")(true, 'Modules_TrafficAudit')
		loadfile('Modules/Audit/Test/TrafficAuditTestData.lua')()
		Util, CDB = AddOn:GetLibrary('Util'), AddOn.ImportPackage('Models').CompressedDb
		Configuration, List = AddOn.Package('Models.List').Configuration, AddOn.Package('Models.List').List
		TrafficRecord = AddOn.Package('Models.Audit').TrafficRecord
		AddOnLoaded(AddOnName, true)
	end)

	teardown(function()
		After()
	end)

	describe("lifecycle", function()
		it("is enabled on startup", function()
			local ta = AddOn:TrafficAuditModule()
			assert(ta)
			assert(ta:IsEnabled())
		end)
		it("can be disabled", function()
			AddOn:ToggleModule("TrafficAudit")
			local ta = AddOn:TrafficAuditModule()
			assert(ta)
			assert(not ta:IsEnabled())
		end)
		it("can be enabled", function()
			AddOn:ToggleModule("TrafficAudit")
			local ta = AddOn:TrafficAuditModule()
			assert(ta)
			assert(ta:IsEnabled())
		end)
	end)

	describe("functional", function()

		--- @type TrafficAudit
		local ta
		local cpairs = CDB.static.pairs

		setup(function()
			AddOn:CallModule("TrafficAudit")
			ta = AddOn:TrafficAuditModule()
			NewTrafficAuditDb(ta, { })
		end)

		teardown(function()
			ta = nil
		end)

		it("broadcasts records", function()
			--- @type Models.List.Configuration
			local C = Configuration.CreateInstance()
			--- @type Models.List.List
			local L = List.CreateInstance(C.id)

			local record = TrafficRecord.For(C)
			record:SetAction(TrafficRecord.ActionType.Create)
			ta:Broadcast(record)
			WoWAPI_FireUpdate(GetTime() + 10)

			record = TrafficRecord.For(C, L)
			record:SetAction(TrafficRecord.ActionType.Create)
			ta:Broadcast(record)
			WoWAPI_FireUpdate(GetTime() + 10)

			record = TrafficRecord.For(C)
			record:SetAction(TrafficRecord.ActionType.Modify)
			record:SetModification('name', 'Y')
			ta:Broadcast(record)
			WoWAPI_FireUpdate(GetTime() + 10)

			record = TrafficRecord.For(C, L)
			record:SetAction(TrafficRecord.ActionType.Modify)
			record:SetModification('name', 'N')
			ta:Broadcast(record)
			WoWAPI_FireUpdate(GetTime() + 10)

			local history, count = ta:GetHistory(), 0
			for i, r in cpairs(history) do
				count = count + 1
				assert(TrafficRecord:reconstitute(r))
			end

			assert.equal(4, count)
		end)
		it("clears the selected traffic filter from its header", function()
			NewTrafficAuditDb(ta, {})
			local config = Configuration.CreateInstance()
			local created = TrafficRecord.For(config)
			created:SetAction(TrafficRecord.ActionType.Create)
			ta:OnRecordAdd(created)
			local modified = TrafficRecord.For(config)
			modified:SetAction(TrafficRecord.ActionType.Modify)
			modified:SetModification("name", "Changed")
			ta:OnRecordAdd(modified)

			AddOn:PrepareForLaunch()
			local frame = ta.interfaceFrame
			ta:BuildData(frame)
			local action = frame.action
			local row = Util.Tables.FindFn(action.data, function(option) return option[1].name == "Create" end)
			assert.is_not_nil(row)
			action:SetSelection(row)
			action.events.OnClick(nil, nil, action.data, nil, 1, row, 1, action, AddOn.Constants.Buttons.Left)
			assert.equals(1, #frame.st.filtered)

			local button = frame.actionClear
			assert.is_true(rawequal(action.head, button:GetParent()))
			button:GetScript("OnClick")(button)
			assert.is_nil(action:GetSelection())
			assert.equals(2, #frame.st.filtered)
		end)

		it("shows the linked award with separate raid and overall priority changes", function()
			local config = Configuration.CreateInstance()
			local list = List.CreateInstance(config.id)
			local winner = AddOn.player
			local other = AddOn.Package('Models').Player:Get("Player2")
			local a, b = winner:ForTransmit(), other:ForTransmit()
			local record = TrafficRecord.For(config, list)
			record:SetAction(TrafficRecord.ActionType.Modify)
			record:SetModification("players", {[1] = {v = b}, [4] = {v = a}}, {[1] = a, [4] = b}, 4)
			record:SetLootRecord({owner = winner, id = "award"}, {
				raidBefore = 1, raidAfter = 2, overallBefore = 1, overallAfter = 4,
			})
			local history = AddOn:LootAuditModule():GetHistory()
			local lookup = stub(history, "get", function(_, name)
				if name == winner:GetName() then
					return {
						{id = "other", item = "Wrong item"},
						{id = "award", item = "Gloves", response = "Major Upgrade", encounterName = "Boss"},
					}
				end
			end)
			AddOn:PrepareForLaunch()
			local frame = ta.interfaceFrame
			local data = {{entry = record, resources = {config, list}}}
			local headings, rows = CaptureDetails(frame.moreInfo)
			local shift = stub(_G, "IsShiftKeyDown", false)
			finally(function()
				shift:revert()
				lookup:revert()
			end)
			ta:UpdateMoreInfo(frame, data, 1)
			assert.equals("Gloves", rows["Loot won"][1])
			assert.equals(AddOn.Ambiguate(winner), rows["Winner"][1])
			assert.equals("#1 to #2  (-1)", rows["Priority (Raid)"][1])
			assert.equals("#1 to #4  (-3)", rows["Priority (Overall)"][1])
			assert.equals("Boss", rows["Dropped By"][1])
			assert.equals("Major Upgrade", rows["Reason"][1])
			assert.is_not_nil(headings["1 promoted  ·  1 demoted  ·  2 unchanged"])
			assert.equals("#1 to #4  (-3)", rows[AddOn.Ambiguate(winner)][1])
			assert.equals("#4 to #1  (+3)", rows[AddOn.Ambiguate(other)][1])
			local cell = frame.st.rows[1].cols[9]
			ta.SetCellResourceAttributeValue(nil, cell, data, nil, nil, 1)
			assert.equals(AddOn.Ambiguate(winner) .. " (#1 to #4)", cell.text:GetText())

			-- An unverifiable legacy record still shows the known positions.
			local legacy = TrafficRecord:reconstitute(record:toTable())
			legacy.priorities = nil
			data = {{entry = legacy, resources = {config, list}}}
			wipe(rows)
			wipe(headings)
			ta:UpdateMoreInfo(frame, data, 1)
			assert.equals(AddOn.Ambiguate(winner), rows["Priority #4"][1])
			assert.is_nil(headings["Overall priority changes"])
			ta.SetCellResourceAttributeValue(nil, cell, data, nil, nil, 1)
			assert.equals("New positions", cell.text:GetText())
		end)

		it("shares verified legacy movements between Value and Details until the next history refresh", function()
			NewTrafficAuditDb(ta, {})
			local service = AddOn:ListsModule():GetService()
			local config = Configuration.CreateInstance()
			local list = List.CreateInstance(config.id)
			list:SetPlayers("Player1", "Player2", "Player3")
			local winner = list:GetPlayer(1)
			local function swap(first, second)
				local ref, before = list:ToRef(false), list:GetPlayers(true)
				list.players[first], list.players[second] = list.players[second], list.players[first]
				list:NewRevision()
				local entry = TrafficRecord.For(config, list)
				entry:SetAction(TrafficRecord.ActionType.Modify)
				entry:SetReference(ref)
				entry:SetModification("players", Util.Patch.diff(before, list:GetPlayers(true)))
				return entry
			end
			local older = swap(1, 2)
			older:SetLootRecord({owner = winner, id = "older"})
			local newer = swap(1, 3)
			service.Configuration:Add(config, false)
			service.List:Add(list, false)
			ta:GetHistory():insert(older:toTable())
			ta:GetHistory():insert(newer:toTable())

			AddOn:PrepareForLaunch()
			local frame = ta.interfaceFrame
			ta:BuildData(frame)
			local cell, data = frame.st.rows[1].cols[9], frame.st.data
			ta.SetCellResourceAttributeValue(nil, cell, data, nil, nil, 1)
			local expected = AddOn.Ambiguate(winner) .. " (#1 to #2)"
			assert.equals(expected, cell.text:GetText())
			local _, rows = CaptureDetails(frame.moreInfo)
			local shift = stub(_G, "IsShiftKeyDown", false)
			finally(function() shift:revert() end)
			local cached = data[1].changes
			ta:UpdateMoreInfo(frame, data, 1)
			assert.is_true(rawequal(cached, data[1].changes))
			assert.equals(AddOn.Ambiguate(winner), rows["Winner"][1])
			assert.is_nil(rows["Priority (Raid)"])
			assert.equals("#1 to #2  (-1)", rows["Priority (Overall)"][1])
			assert.equals("#1 to #2  (-1)", rows[AddOn.Ambiguate(winner)][1])
			assert.same(older:toTable(), ta:GetHistory():get(1))

			ta:GetHistory():del(2)
			ta:BuildData(frame)
			ta.SetCellResourceAttributeValue(nil, cell, frame.st.data, nil, nil, 1)
			assert.equals("New positions", cell.text:GetText())
		end)

		it("scrolls long priority edits in Details and keeps the offset within the changed rows", function()
			AddOn:PrepareForLaunch()
			local frame = ta.interfaceFrame
			local config = Configuration.CreateInstance()
			local list = List.CreateInstance(config.id)
			local record = TrafficRecord.For(config, list)
			local ids = {}
			for i = 1, 27 do ids[i] = format("1-%08d", i) end
			record:SetAction(TrafficRecord.ActionType.Modify)
			record:SetModification("players", Util.Patch.diff(ids, {}), ids, 0)
			local data = {{entry = record, resources = {config, list}}}
			local settings = AddOn:ModuleSettings(ta:GetName())
			local prev = settings.moreInfo
			local getRow = frame.st.GetRow
			frame.st.GetRow = function() return data[1] end
			local shift = stub(_G, "IsShiftKeyDown", false)
			local values, addRow = {}, frame.moreInfo.AddDoubleLine
			frame.moreInfo.AddDoubleLine = function(_, _, value) values[value] = true end
			finally(function()
				settings.moreInfo = prev
				frame.st.GetRow = getRow
				shift:revert()
				frame.moreInfo.AddDoubleLine = addRow
				frame.moreInfo:Hide()
			end)
			settings.moreInfo = true
			ta:UpdateMoreInfo(frame, data, 1)
			assert.is_true(values["Removed from #1"])
			assert.is_nil(values["Removed from #27"])
			local wheel = frame.moreInfo:GetScript("OnMouseWheel")
			values = {}
			wheel(frame.moreInfo, -1)
			assert.is_nil(values["Removed from #1"])
			assert.is_true(values["Removed from #25"])
			wheel(frame.moreInfo, -1)
			assert.is_true(values["Removed from #27"])
			wheel(frame.moreInfo, 2)
			assert.is_true(values["Removed from #1"])
		end)

		it("refreshes a filtered open history after a list priority edit", function()
			NewTrafficAuditDb(ta, {})
			local service = AddOn:ListsModule():GetService()
			local config = Configuration.CreateInstance()
			local list = List.CreateInstance(config.id)
			service.Configuration:Add(config, false)
			service.List:Add(list)
			WoWAPI_FireUpdate(GetTime() + 10)

			AddOn:PrepareForLaunch()
			local frame = ta.interfaceFrame
			frame:Show()
			ta:BuildData(frame)
			assert.equals(1, #frame.st.filtered)
			local dates = frame.date
			dates:SetSelection(1)
			dates.events.OnClick(nil, nil, dates.data, nil, 1, 1, 1, dates, AddOn.Constants.Buttons.Left)

			list:SetPlayers(AddOn.player)
			service.List:Update(list, 'players')
			WoWAPI_FireUpdate(GetTime() + 10)
			assert.equals(2, #frame.st.filtered)
			assert.equals('players', frame.st.data[2].entry:GetModifiedAttribute())

			local theme, locale = AddOn.Require('UI.Theme'), AddOn.Locale
			local headings, rows = CaptureDetails(frame.moreInfo)
			local held = false
			local shift = stub(_G, "IsShiftKeyDown", function() return held end)
			finally(function() shift:revert() end)
			ta:UpdateMoreInfo(frame, frame.st.data, 2)
			assert.is_true(frame.moreInfo:GetOwner() == frame)
			assert.equals("ANCHOR_RIGHT", frame.moreInfo.anchorType)
			local accent = {unpack(theme.Accent, 1, 3)}
			assert.is_nil(headings[locale["version"]])
			assert.same(accent, headings[locale["priority_changes"]])
			local classColor = AddOn.Require('UI.Util').GetClassColor(AddOn.player.class)
			local promoted = AddOn.Constants.Colors.MonkGreen
			assert.same({
				"Added at #1", classColor.r, classColor.g, classColor.b, promoted:GetRGB()
			}, rows[AddOn.Ambiguate(AddOn.player)])
			local cell = frame.st.rows[1].cols[9]
			ta.SetCellResourceAttributeValue(nil, cell, frame.st.data, nil, nil, 2)
			assert.equals("1 player changed", cell.text:GetText())

			held = true
			frame.st:SetSelection(2)
			ta:UpdateMoreInfo(frame)
			assert.same(accent, headings[locale["version"]])
			assert.is_not_nil(rows["Hash (Before)"])
			assert.is_not_nil(rows["Hash (After)"])

			local remove = frame.st.rows[1].cols[10].deleteButton
			local click = remove:GetScript('OnClick')
			click(remove)
			click(remove)
			assert.equals(1, #frame.st.filtered)
			assert.equals(1, dates:GetSelection())
		end)

		--[[
		it("scratch", function()
			NewTrafficAuditDb(ta, TrafficAuditTestData_1)
			local history = ta:GetHistory()
			for i, r in cpairs(history) do
				local record = TrafficRecord:reconstitute(r)
				local n, v = record:GetModifiedAttribute(), record:GetModifiedAttributeValue()
				if Util.Objects.In(n, 'permissions') then
					record:ParseModification(
						function(player, permissions)
							print(tostring(player) .. ' -> ' .. tostring(permissions))
						end
					)
				elseif Util.Objects.In(n, 'equipment') then
					record:ParseModification(
						function(index, equipment)
							print(tostring(index) .. ' -> ' .. tostring(equipment))
						end
					)
				elseif Util.Objects.In(n, 'players') then
					record:ParseModification(
						function(priority, player)
							print(tostring(priority) .. ' -> ' .. tostring(player))
						end
					)
				end
				print('------------------------------')

				--if Util.Objects.IsTable(v) then
				--	print(n .. ' -> ' .. Util.Objects.ToString(v))
				--
				--	for k, v in Util.Tables.Sparse.ipairs(v) do
				--		print(tostring(k) .. ' -> ' .. Util.Objects.ToString(v))
				--	end
				--end
			end
		end)
		--]]

	end)
end)
