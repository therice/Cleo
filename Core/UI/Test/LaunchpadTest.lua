local AddOnName, AddOn

describe("Launchpad", function()
	setup(function()
		AddOnName, AddOn = loadfile("Test/TestSetup.lua")(true)
		AddOnLoaded(AddOnName, true)
	end)
	teardown(function()
		After()
	end)

	describe("is", function()
		it("created", function()
			AddOn:ToggleLaunchpad()
		end)

		it("opens themed Synchronize and Version Check windows from General after closing them", function()
			AddOn:PrepareForLaunch()
			local general = AddOn.configUi.tabGroup:GetByName(AddOn.Locale['general'])
			for _, action in ipairs({{general.sync, AddOn:SyncModule()}, {general.versionCheck, AddOn:VersionCheckModule()}}) do
				local button, module = unpack(action)
				local open = button:GetScript('OnClick')
				open(button)
				local frame = module.frame
				assert.is_true(frame.cleoTheme)
				assert.is_true(frame:IsShown())
				assert.is_true(rawequal(frame.title, frame.close:GetParent()))
				local close = frame.close:GetScript('OnClick')
				close(frame.close)
				assert.is_false(module:IsEnabled())
				assert.is_false(frame:IsShown())
				open(button)
				assert.is_true(frame:IsShown())
				close(frame.close)
			end
		end)

		it("uses the Synchronize dropdown selections when sending", function()
			local sync = AddOn:SyncModule()
			local targets = {['Mira Dusk'] = 'Mira Dusk'}
			local guild = stub(sync, 'AvailableGuildTargets').returns({})
			local group = stub(sync, 'AvailableGroupTargets').returns(targets)
			local recipient, dataType
			local send = stub(sync, 'SendSyncSYN', function(_, target, selectedType)
				recipient, dataType = target, selectedType
			end)
			finally(function()
				AddOn:YieldModule('Sync')
				sync.target, sync.type = nil, nil
				guild:revert()
				group:revert()
				send:revert()
			end)
			AddOn:CallModule('Sync')
			local function Select(dropdown, key)
				dropdown:OpenMenu()
				local _, choice = AddOn.Libs.Util.Tables.FindFn(dropdown:GetMenuDescription().entries,
					function(option) return option.data == key end)
				choice.callback(choice.data)
				assert.is_true(choice.isSelected(choice.data))
			end
			Select(sync.frame.type, 'LootAudit')
			Select(sync.frame.target, 'Mira Dusk')
			sync.frame.sync:GetScript('OnClick')()
			assert.equals('Mira Dusk', recipient)
			assert.equals('LootAudit', dataType)
		end)

		it("refreshes the metrics shown on each tab", function()
			AddOn:PrepareForLaunch()
			local metrics = AddOn:GetModule("Metrics")
			local tabs = metrics.interfaceFrame.tabs
			local rebuild = metrics.BuildScrollingTable
			local requested
			metrics.BuildScrollingTable = function(_, tab) requested = tab end
			finally(function() metrics.BuildScrollingTable = rebuild end)

			for index = 1, tabs.tabCount do
				tabs:SetTo(index)
				local tab = tabs:Get(index)
				assert.equals(AddOn.Locale["refresh"], tab.refresh.Text:GetText())
				requested = nil
				tab.refresh:GetScript("OnClick")()
				assert.is_true(rawequal(tab, requested))
			end
		end)

		it("applies the theme to list management popups and the Trade Times window", function()
			AddOn:PrepareForLaunch()
			local lists, theme = AddOn:ListsModule(), AddOn.Require('UI.Theme')
			local bulk = lists.bulkManageFrame
			assert.is_true(theme.IsAppliedTo(bulk.measure))
			assert.is_true(theme.IsAppliedTo(bulk.criteria))
			assert.is_true(theme.IsAppliedTo(bulk.players.available))
			assert.is_true(theme.IsAppliedTo(lists:ExportFrame().detail.editBox))

			AddOn.Require('LootLedger.TradeTimesOverview'):Open()
			local tradeTimes = _G[AddOn:Qualify('TradeTimesWindow')]
			assert.is_true(tradeTimes:IsShown())
			assert.is_true(theme.IsAppliedTo(tradeTimes.content))
			assert.equals(AddOn.Locale['frame_trade_times'], tradeTimes.title:GetText())
			tradeTimes:Hide()
		end)
	end)
end)
