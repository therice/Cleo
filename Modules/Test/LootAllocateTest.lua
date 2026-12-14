local AddOnName
--- @type AddOn
local AddOn
local Util, Player, LootAllocateEntry, ItemRef, C


describe("LootAllocate", function()
	setup(function()
		AddOnName, AddOn = loadfile("Test/TestSetup.lua")(true, 'Modules_LootAllocate')
		Util = AddOn:GetLibrary('Util')
		Player = AddOn.Package('Models').Player
		LootAllocateEntry = AddOn.Package('Models.Item').LootAllocateEntry
		ItemRef = AddOn.Package('Models.Item').ItemRef
		C = AddOn.Constants
		AddOnLoaded(AddOnName, true)
	end)

	teardown(function()
		After()
	end)

	describe("lifecycle", function()
		it("is disabled on startup", function()
			local module = AddOn:LootAllocateModule()
			assert(module)
			assert(not module:IsEnabled())
		end)
		it("can be enabled", function()
			AddOn:ToggleModule("LootAllocate")
			local module = AddOn:LootAllocateModule()
			assert(module)
			assert(module:IsEnabled())
		end)
		it("can be disabled", function()
			AddOn:ToggleModule("LootAllocate")
			local module = AddOn:LootAllocateModule()
			assert(module)
			assert(not module:IsEnabled())
		end)
	end)

	describe("functionality", function()
		--- @type LootAllocate
		local la

		setup(function()
			_G.UnitIsUnit = function(unit1, unit2) return true end
			AddOn.enabled = true
			AddOn.handleLoot = true
			AddOn.player = Player:Get("Player1")
			AddOn.masterLooter = AddOn.player
			local ml = AddOn:MasterLooterModule()
			ml.db.profile.showLootResponses = true
			ml.db.profile.outOfRaid = false
			ml.db.profile.announceItemText = { channel = "group", text = "&s: &i Item Level (&l) Item Type (&t) Owner(&o) List(&ln)"}
			ml:UpdateDb()
			AddOn:CallModule("LootAllocate")
			la = AddOn:LootAllocateModule()
			WoWAPI_FireUpdate()
		end)

		teardown(function()
			AddOn:YieldModule("LootAllocate")
		end)

		it("receives loot table", function()

			local lt = {
				{
					ref = ItemRef('item:18832'):ForTransmit(),
					owner = "Edwin VanCleef"
				},
				{
					ref = ItemRef('item:18833'):ForTransmit(),
					owner = "Jackburton"
				}
			}

			-- this will trigger LA to receive loot table as well
			AddOn:OnLootTableReceived(lt)
			assert.equal(#la.lootTable, 2)
		end)
		it("adds to loot table", function()
			WoWAPI_FireUpdate(GetTime() + 10)
			AddOn:OnLootTableAddReceived({
				nil,
				nil,
				{
					ref = ItemRef('item:18834'):ForTransmit()
				}
			})
			assert.equal(#la.lootTable, 3)
		end)

		it("handles LootAck", function()
			local cr1 = la:GetCandidateResponse(1, AddOn.player:GetName())
			local cr2 = la:GetCandidateResponse(2, AddOn.player:GetName())
			assert(cr1.response == C.Responses.Wait)
			assert(cr2.response == C.Responses.Wait)
		end)

		it("handles CheckIfOffline", function()
			local cr1 = la:GetCandidateResponse(1, AddOn.player:GetName())
			local cr2 = la:GetCandidateResponse(2, AddOn.player:GetName())

			WoWAPI_FireUpdate(GetTime() + 5)
			la:SetCandidateData(1, AddOn.player:GetName(), "response", C.Responses.Announced)
			la:SetCandidateData(2, AddOn.player:GetName(), "response", C.Responses.Announced)
			AddOn:Send(C.group, C.Commands.CheckIfOffline, AddOn.player:GetName())
			WoWAPI_FireUpdate(GetTime() + 10)

			--print(Util.Objects.ToString(cr1))
			--print(Util.Objects.ToString(cr2))

			assert(cr1.response == C.Responses.Nothing)
			assert(cr2.response == C.Responses.Nothing)

			la:OnLootAckReceived(AddOn.player:GetName(), 0, {response = {[1] = false}})
			assert.equals(C.Responses.Wait, cr1.response)
			assert.equals(C.Responses.Nothing, cr2.response)
		end)

		it("does all random rolls", function()
			la:DoAllRandomRolls()
		end)

		it("does random roll", function()
			la:DoRandomRolls(1)
		end)

		it("handles Response", function()
			AddOn:SendResponse(C.group, 1, 1)
			AddOn:SendResponse(C.group, 2, 2)
			WoWAPI_FireUpdate(GetTime() + 10)

			local cr1 = la:GetCandidateResponse(1, AddOn.player:GetName())
			local cr2 = la:GetCandidateResponse(2, AddOn.player:GetName())
			assert(cr1.response == 1)
			assert(cr2.response == 2)
		end)

		it("handles ChangeResponse", function()
			AddOn:Send(C.group, C.Commands.ChangeResponse, 1, AddOn.player:GetName(), 2)
			AddOn:Send(C.group, C.Commands.ChangeResponse, 2, AddOn.player:GetName(), 1)
			WoWAPI_FireUpdate(GetTime() + 10)

			local cr1 = la:GetCandidateResponse(1, AddOn.player:GetName())
			local cr2 = la:GetCandidateResponse(2, AddOn.player:GetName())
			assert(cr1.response == 2)
			assert(cr2.response == 1)
		end)

		it("handles Rolls", function()
			AddOn:Send(C.group, C.Commands.Rolls, 1, {61, 58, 24, 63, 35, 78, 19, 12, 16, 4, 26, 10, 6, 71, 48, 67, 57, 8, 85, 51, 75, 65, 83, 49, 59, 7})
			AddOn:Send(C.group, C.Commands.Rolls, 2, {29, 62, 61, 78, 18, 67, 57, 93, 73, 38, 74, 37, 81, 77, 64, 50, 54, 12, 39, 51, 65, 46, 59, 16, 24, 9})
			WoWAPI_FireUpdate(GetTime() + 10)
			local cr1 = la:GetCandidateResponse(1, AddOn.player:GetName())
			local cr2 = la:GetCandidateResponse(2, AddOn.player:GetName())
			assert.equal(cr1.roll, 61)
			assert.equal(cr2.roll, 29)
		end)

		it("handles Roll", function()
			AddOn:Send(C.group, C.Commands.Roll, AddOn.player:GetName(), 99, {2})
			WoWAPI_FireUpdate(GetTime() + 10)
			local cr2 = la:GetCandidateResponse(2, AddOn.player:GetName())
			assert.equal(cr2.roll, 99)
		end)

		it("handles Awarded", function()
			AddOn:Send(C.group, C.Commands.Awarded, 1, AddOn.player:GetName())
			WoWAPI_FireUpdate(GetTime() + 10)
			local cr1 = la:GetCandidateResponse(1, AddOn.player:GetName())
			assert(cr1.response == C.Responses.Awarded)
			assert(cr1.response_actual == 2)
		end)

		it("solicits response", function()
			la:SolicitResponse(AddOn.player:GetName(), 1, false, false)
		end)

		it("updates(forced)", function()
			AddOn.db.profile.modules.LootAllocate.alwaysShowTooltip = true
			la:SwitchSession(1)
			la:Update(true)
		end)

		it("distinguishes selected, awarded, and pending sessions", function()
			local theme = AddOn.Require('UI.Theme')
			local active, inactive = la.session, 2
			assert.equal(1, active)
			local activeButton, inactiveButton = la.sessionButtons[active], la.sessionButtons[inactive]
			local activeBorder, inactiveBorder = activeButton.SetBorderColor, inactiveButton.SetBorderColor
			finally(function()
				activeButton.SetBorderColor = activeBorder
				inactiveButton.SetBorderColor = inactiveBorder
			end)

			local activeColor, inactiveColor
			activeButton.SetBorderColor = function(_, color) activeColor = color end
			inactiveButton.SetBorderColor = function(_, color) inactiveColor = color end
			la:UpdateSessionButton(active, nil, la:GetEntry(active).link, false)
			la:UpdateSessionButton(inactive, nil, la:GetEntry(inactive).link, false)
			assert.same(theme.Accent, activeColor)
			assert.same(theme.Border, inactiveColor)

			la:UpdateSessionButton(inactive, nil, la:GetEntry(inactive).link, true)
			assert.equal("green", inactiveColor)
		end)

		it("solicits responses", function()
			_G.MSA_DROPDOWNMENU_MENU_VALUE = "_CANDIDATE"
			la.SolicitResponseButton(AddOn.player:GetName(), true, la)
			la.SolicitResponseButton(AddOn.player:GetName(), false, la)
			_G.MSA_DROPDOWNMENU_MENU_VALUE = "_GROUP"
			la.SolicitResponseButton(AddOn.player:GetName(), true, la)
			la.SolicitResponseButton(AddOn.player:GetName(), false, la)
			_G.MSA_DROPDOWNMENU_MENU_VALUE = "_RESPONSE"
			la.SolicitResponseButton(AddOn.player:GetName(), true, la)
			la.SolicitResponseButton(AddOn.player:GetName(), false, la)
			_G.MSA_DROPDOWNMENU_MENU_VALUE = ""
			la.SolicitResponseButton(AddOn.player:GetName(), true, la)
		end)

		it("refreshes live responses and rolls in the last sorted order", function()
			local session, st = la.session, la.frame.st
			local name = st.data[st.filtered[#st.filtered]].name
			for _, row in ipairs(st.data) do
				la:SetCandidateData(session, row.name, "roll", 50)
			end
			la:SetCandidateData(session, name, "roll", 99)

			local rollHeader = st.head.cols[10]
			local clickHeader = rollHeader:GetScript("OnClick")
			clickHeader(rollHeader, C.Buttons.Left)
			local selected = st.filtered[1]
			assert.equals(name, st.data[selected].name)
			st:SetSelection(selected)
			local order, visible = Util.Tables.Copy(st.sorttable), Util.Tables.Copy(st.filtered)

			local elapsed = stub(la.sw, "Elapsed").returns(2000)
			local filters = AddOn:ModuleSettings(la:GetName()).filters
			local passFilter = filters[C.Responses.Pass]
			finally(function()
				elapsed:revert()
				filters[C.Responses.Pass] = passFilter
			end)

			la:OnChangeResponseReceived(session, name, C.Responses.Pass)
			la:OnRollReceived(name, 1, {session})
			assert.same(order, st.sorttable)
			assert.same(visible, st.filtered)
			assert.equals(selected, st:GetSelection())
			assert.equals(AddOn:GetResponse(C.Responses.Pass).text, st.rows[1].cols[3].text:GetText())
			assert.equals(1, tonumber(st.rows[1].cols[10].text:GetText()))

			local filter = la.frame.filter
			assert.equals(_G.FILTER, filter:GetText())
			filter:OpenMenu()
			local _, pass = Util.Tables.FindFn(filter:GetMenuDescription().entries,
				function(option) return option.data == C.Responses.Pass end)
			assert.is_true(pass.isSelected(pass.data))
			pass.callback(pass.data)
			assert.is_false(pass.isSelected(pass.data))
			assert.is_false(Util.Tables.ContainsValue(st.filtered, selected))
			pass.callback(pass.data)
			la:SwitchSession(session == 1 and 2 or 1)
			la:SwitchSession(session)
			assert.same(order, st.sorttable)
			assert.same(visible, st.filtered)

			-- A new explicit descending sort uses the updated roll.
			clickHeader(rollHeader, C.Buttons.Left)
			clickHeader(rollHeader, C.Buttons.Left)
			assert.equals(selected, st.filtered[#st.filtered])
		end)

		it("ends session", function()
			la:EndSession(true)
			assert(not la.frame:IsVisible())
			assert(not la:IsEnabled())
		end)

		it("closes both windows when the group's abort message arrives after the master looter resigns", function()
			AddOn:CallModule("LootAllocate")
			la:ReceiveLootTable(AddOn.lootTable)
			local loot = AddOn:LootModule()
			assert.is_true(la.frame:IsShown())
			assert.is_true(loot.frame:IsShown())
			WoWAPI_FireUpdate(GetTime() + 10)

			local masterLooter, lootMethod, handleLoot = AddOn.masterLooter, AddOn.lootMethod, AddOn.handleLoot
			local group, raid = _G.IsInGroupVal, _G.IsInRaidVal
			_G.IsInGroupVal, _G.IsInRaidVal = true, false
			local compare = stub(_G, 'UnitIsUnit', function(first, second) return first == second end)
			local getMaster = stub(AddOn, "GetMasterLooter").returns(false, nil)
			local stopHandling = stub(AddOn, "StopHandleLoot", function(addon) addon.handleLoot = false end)
			local transport = C_ChatInfo.SendAddonMessage
			local comm = AddOn.Require('Core.Comm').private
			local prefix, message, channel
			local send = stub(C_ChatInfo, 'SendAddonMessage', function(p, data, distribution, target)
				local _, command = comm:ProcessReceived(data)
				if p == C.CommPrefixes.Main and command == C.Commands.LootSessionEnd then
					prefix, message, channel = p, data, distribution
					return Enum.SendAddonMessageResult.Success
				end
				return transport(p, data, distribution, target)
			end)
			finally(function()
				send:revert()
				compare:revert()
				getMaster:revert()
				stopHandling:revert()
				AddOn.masterLooter, AddOn.lootMethod, AddOn.handleLoot = masterLooter, lootMethod, handleLoot
				_G.IsInGroupVal, _G.IsInRaidVal = group, raid
			end)

			local abort = la.frame.abort
			abort:GetScript('OnClick')(abort)
			local confirmation = AddOn:GetLibrary('Dialog'):ActiveDialog(C.Popups.ConfirmAbort)
			confirmation:GetScript('OnShow')(confirmation)
			local yes = confirmation.buttons[1]
			yes:GetScript('OnClick')(yes)
			confirmation:GetScript('OnHide')(confirmation)
			WoWAPI_FireUpdate(GetTime() + 10)
			assert.equals(C.Channels.Party, channel)
			assert.is_true(la.frame:IsShown())
			assert.is_true(loot.frame:IsShown())

			AddOn:StopHandleLoot()
			AddOn:NewMasterLooterCheck()
			assert.is_nil(AddOn.masterLooter)
			assert.is_true(la.frame:IsShown())
			assert.is_true(loot.frame:IsShown())
			WoWAPI_FireEvent('CHAT_MSG_ADDON', prefix, message, channel, 'Unrelated-Realm1')
			assert.is_true(loot.frame:IsShown())
			WoWAPI_FireEvent('CHAT_MSG_ADDON', prefix, message, channel, masterLooter:GetName())
			assert.is_false(la.frame:IsShown())
			assert.is_false(loot.frame:IsShown())
			assert.is_false(loot:IsEnabled())
			assert.same({}, AddOn.lootTable)
		end)

		it("tracks each responder's window for queued loot", function()
			local ml = AddOn:MasterLooterModule()
			local oldTimeout, oldRunning, oldTable = ml.db.profile.timeout, ml.running, ml.lootTable
			local comm, sent = AddOn.Require('Core.Comm').private, {}
			local now = 1000
			local clock = stub(_G, 'GetServerTime', function() return now end)
			local autopass = stub(AddOn, 'DoAutoPass', function() end)
			local transport = stub(comm.AceComm, 'SendCommMessage', function(_, prefix, message, channel, _, _, callback, arg)
				local ok, command, args = comm:ProcessReceived(message)
				assert.is_true(ok)
				sent[command] = {prefix = prefix, message = message, channel = channel, args = args}
				if callback then callback(arg, #message, #message, true) end
			end)
			finally(function()
				transport:revert()
				autopass:revert()
				clock:revert()
				ml.db.profile.timeout, ml.running, ml.lootTable = oldTimeout, oldRunning, oldTable
				AddOn:YieldModule("Loot")
			end)

			ml.db.profile.timeout = {enabled = true, duration = 30}
			ml.running = false
			ml:ClearLootTable()
			for id = 18832, 18838 do ml:AddLootTableItem(id, AddOn.Testing.LootSource) end
			ml:StartSession()
			local function Deliver(command, sender)
				local packet = assert(sent[command])
				comm:ReceiveComm(packet.prefix, packet.message, packet.channel, sender or AddOn.player:GetName())
				return packet.args[1]
			end

			now = 1005
			local batch = Deliver(C.Commands.LootTable)
			local loot = AddOn:LootModule()
			local id = batch[1].responseTimer.id
			assert.is_string(id)
			local expected = {id = id, deadline = 1030, duration = 30}
			for index, item in ipairs(loot.items) do
				assert.same(expected, batch[index].responseTimer)
				assert.equals(1030, item.responseDeadline)
			end
			for index, entry in ipairs(loot.EntryManager.entries) do
				assert.equals(loot.items[index], entry.item)
				assert.equals(_G.CLOSES_IN .. ": 25", entry.timeoutBar.text:GetText())
			end
			assert.equals(6, loot.EntryManager.numEntries)
			assert.is_nil(loot.EntryManager.entries[loot.items[7]])
			assert.is_nil(loot.frame.responseList)
			assert.equals(format(AddOn.Locale.loot_response_time_remaining, 25), la.frame.responseTimerText:GetText())
			local windowCommand = C.Commands.LootResponseWindow
			assert.equals(C.Channels.Whisper, sent[windowCommand].channel)
			local function AutoPassOtherCandidates(session)
				for name, candidate in pairs(la:GetEntry(session).candidates) do
					if name ~= AddOn.player:GetName() then candidate.response = C.Responses.AutoPass end
				end
			end
			AutoPassOtherCandidates(7)
			local raider = Player("Player-12345-00000002", "Mira Birch", "WARRIOR", "")
			la:GetEntry(7):AddCandidate(raider)
			assert.same({[7] = {id = id, deadline = false}}, Deliver(windowCommand))
			la:SwitchSession(7)
			local countdown = AddOn.Locale.loot_response_time_remaining
			local pending = AddOn.Locale.loot_responses_pending
			local withQueue = AddOn.Locale.loot_responses_with_queue
			assert.equals(format(withQueue, format(countdown, 25), 1), la.frame.responseTimerText:GetText())
			Deliver(windowCommand, raider:GetName())
			assert.equals(format(withQueue, pending, 2), la.frame.responseTimerText:GetText())

			now = 1010
			ml:AddLootTableItem(12952, AddOn.Testing.LootSource)
			ml:StartSession()
			local addition = Deliver(C.Commands.LootTableAdd)
			local additionTimer = addition[8].responseTimer
			assert.not_equals(id, additionTimer.id)
			assert.same({id = additionTimer.id, deadline = 1040, duration = 30}, additionTimer)
			assert.equals(1030, ml:GetLootTableForTransmit(true)[1].responseTimer.deadline)
			assert.equals(1040, loot.items[8].responseDeadline)
			AutoPassOtherCandidates(8)
			la:SwitchSession(8)
			assert.same({[8] = {id = additionTimer.id, deadline = false}}, Deliver(windowCommand))
			assert.equals(format(withQueue, pending, 1), la.frame.responseTimerText:GetText())

			assert.is_nil(loot.EntryManager.entries[loot.items[8]])
			local first = loot.EntryManager.entries[loot.items[1]]
			loot:SendItemResponse(first, C.Responses.Pass)
			Deliver(C.Commands.Response)
			local seventh = loot.EntryManager.entries[6]
			assert.equals(loot.items[7], seventh.item)
			assert.equals(1040, seventh.item.responseDeadline)
			assert.equals(_G.CLOSES_IN .. ": 30", seventh.timeoutBar.text:GetText())
			assert.same({[7] = {id = id, deadline = 1040}}, Deliver(windowCommand))
			la:SwitchSession(7)
			assert.equals(format(withQueue, format(countdown, 30), 1), la.frame.responseTimerText:GetText())
			assert.is_nil(loot.EntryManager.entries[loot.items[8]])

			now = 1015
			la:Update()
			comm:ReceiveComm(C.CommPrefixes.Main, comm:PrepareForSend(windowCommand, {
				[7] = {id = "old request", deadline = 1045},
			}), C.Channels.Whisper, raider:GetName())
			assert.equals(format(withQueue, format(countdown, 25), 1), la.frame.responseTimerText:GetText())

			local laterWindow = comm:PrepareForSend(windowCommand, {[7] = {id = id, deadline = 1045}})
			comm:ReceiveComm(C.CommPrefixes.Main, laterWindow, C.Channels.Whisper, "Unrelated-Realm1")
			assert.equals(format(withQueue, format(countdown, 25), 1), la.frame.responseTimerText:GetText())
			comm:ReceiveComm(C.CommPrefixes.Main, laterWindow, C.Channels.Whisper, raider:GetName())
			assert.equals(format(countdown, 30), la.frame.responseTimerText:GetText())
			comm:ReceiveComm(C.CommPrefixes.Main, comm:PrepareForSend(windowCommand, {
				[7] = {id = id, deadline = false},
			}), C.Channels.Whisper, raider:GetName())
			assert.equals(format(countdown, 30), la.frame.responseTimerText:GetText())

			local response = comm:PrepareForSend(C.Commands.Response, 7, raider:GetName(), {response = 1})
			comm:ReceiveComm(C.CommPrefixes.Main, response, C.Channels.Raid, raider:GetName())
			assert.equals(format(countdown, 25), la.frame.responseTimerText:GetText())

			now = 1041
			la:SwitchSession(2)
			local second = loot.EntryManager.entries[loot.items[2]]
			second.timer:GetScript("OnUpdate")(second.timer, 0)
			Deliver(C.Commands.Response)
			assert.equals(C.Responses.Timeout, la:GetCandidateResponse(2, AddOn.player:GetName()).response)
			local eighth = loot.EntryManager.entries[6]
			assert.equals(loot.items[8], eighth.item)
			assert.equals(1071, eighth.item.responseDeadline)
			assert.equals(_G.CLOSES_IN .. ": 30", eighth.timeoutBar.text:GetText())
			la:SwitchSession(8)
			assert.equals(format(withQueue, pending, 1), la.frame.responseTimerText:GetText())
			assert.same({[8] = {id = additionTimer.id, deadline = 1071}}, Deliver(windowCommand))
			assert.equals(format(countdown, 30), la.frame.responseTimerText:GetText())

			now = 1045
			loot:Update()
			assert.equals(1071, eighth.item.responseDeadline)
			assert.equals(6, loot.EntryManager.numEntries)

			now = 1046
			la:SwitchSession(7)
			la:SolicitResponse(raider:GetName(), 7, false, false)
			local reroll = assert(sent[C.Commands.ReRoll]).args[1][1].responseTimer
			local candidate = la:GetCandidateResponse(7, raider:GetName())
			assert.same(reroll, candidate.responseTimer)
			assert.is_nil(candidate.responseDeadline)
			la:OnChangeResponseReceived(7, raider:GetName(), C.Responses.Wait)
			assert.equals(format(countdown, 30), la.frame.responseTimerText:GetText())
			comm:ReceiveComm(C.CommPrefixes.Main, laterWindow, C.Channels.Whisper, raider:GetName())
			assert.is_nil(candidate.responseDeadline)
		end)

		it("clears the old response window when the group changes master looter", function()
			local oldMaster, oldMethod = AddOn.masterLooter, AddOn.lootMethod
			local previous = Player("Player-12345-00000003", "Mira Alder", "WARRIOR", "Realm1")
			local successor = Player("Player-12345-00000004", "Mira Fir", "WARRIOR", "Realm1")
			local getMaster = stub(AddOn, "GetMasterLooter").returns(false, successor)
			local compare = stub(_G, "UnitIsUnit", function(first, second) return first == second end)
			local send = stub(AddOn, "Send")
			finally(function()
				compare:revert()
				getMaster:revert()
				send:revert()
				AddOn.masterLooter, AddOn.lootMethod = oldMaster, oldMethod
				AddOn:ClearLootSession(true)
			end)

			local comm = AddOn.Require('Core.Comm').private
			local function Deliver(sender, command, ...)
				local message = comm:PrepareForSend(command, ...)
				comm:ReceiveComm(C.CommPrefixes.Main, message, C.Channels.Raid, sender:GetName())
			end

			AddOn.masterLooter = previous
			local lootTable = {{ref = ItemRef('item:18832'):ForTransmit()}}
			Deliver(previous, C.Commands.LootTable, lootTable)
			local loot = AddOn:LootModule()
			assert.is_true(loot.frame:IsShown())

			WoWAPI_FireEvent(C.Events.PartyLootMethodChanged)
			assert.equals(successor, AddOn.masterLooter)
			assert.is_false(loot.frame:IsShown())
			assert.same({}, AddOn.lootTable)

			Deliver(successor, C.Commands.LootTable, lootTable)
			Deliver(previous, C.Commands.LootSessionEnd, true)
			assert.is_true(loot.frame:IsShown())
			Deliver(successor, C.Commands.LootSessionEnd, true)
			assert.is_false(loot.frame:IsShown())
		end)
	end)
end)
