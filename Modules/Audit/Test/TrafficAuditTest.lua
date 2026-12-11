local AddOnName, AddOn, Util, CDB

local function NewTrafficAuditDb(ta, data)
	local db = NewAceDb(ta.defaults)
	for k, history in pairs(data) do
		db.factionrealm[k] = history
	end
	ta.db = db
	ta.history = CDB(db.factionrealm)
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
			local headings, rows = {}, {}
			local line = stub(frame.moreInfo, "AddLine", function(_, label, ...) headings[label] = {...} end)
			local row = stub(frame.moreInfo, "AddDoubleLine", function(_, label, ...) rows[label] = {...} end)
			finally(function()
				line:revert()
				row:revert()
			end)
			ta:UpdateMoreInfo(frame, frame.st.data, 2)
			local accent = {unpack(theme.Accent, 1, 3)}
			assert.same(accent, headings[locale["version"]])
			assert.same(accent, headings[locale["changes"]])
			local classColor = AddOn.Require('UI.Util').GetPlayerClassColor(AddOn.player:GetShortName())
			assert.same({
				AddOn.Ambiguate(AddOn.player),
				theme.Muted[1], theme.Muted[2], theme.Muted[3], classColor.r, classColor.g, classColor.b
			}, rows[locale["priority"] .. " #1"])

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
