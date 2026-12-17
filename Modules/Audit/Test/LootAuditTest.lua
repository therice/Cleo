local AddOnName, AddOn, Util, CDB

describe("Loot Audit", function()
	setup(function()
		AddOnName, AddOn = loadfile("Test/TestSetup.lua")(true, 'Modules_LootAudit')
		Util, CDB = AddOn:GetLibrary('Util'), AddOn.ImportPackage('Models').CompressedDb
		AddOnLoaded(AddOnName, true)
	end)

	teardown(function()
		After()
	end)

	describe("lifecycle", function()
		it("is enabled on startup", function()
			local lh = AddOn:LootAuditModule()
			assert(lh)
			assert(lh:IsEnabled())
		end)
		it("can be disabled", function()
			AddOn:ToggleModule("LootAudit")
			local lh = AddOn:LootAuditModule()
			assert(lh)
			assert(not lh:IsEnabled())
		end)
		it("can be enabled", function()
			AddOn:ToggleModule("LootAudit")
			local lh = AddOn:LootAuditModule()
			assert(lh)
			assert(lh:IsEnabled())
		end)
	end)
	describe("functional", function()

		it("filters loot through Forever menus and keeps the record view available", function()
			local audit = AddOn:LootAuditModule()
			local LootRecord = AddOn.Package('Models.Audit').LootRecord
			local ItemAward = AddOn.Package('Models.Item').ItemAward
			local L = AddOn.Locale
			AddOn:PrepareForLaunch()
			local frame = audit.interfaceFrame
			frame:Show()
			audit:BuildData(frame)
			assert.is_true(frame.empty:IsShown())
			assert.is_false(frame.clearFilters:IsShown())
			assert.equals(L["no_entries_in_loot_history"], frame.empty:GetText())
			local dates = frame.filterControls.date
			assert.is_true(dates:IsEnabled())
			dates:OpenMenu()
			local emptyChoice = dates:GetMenuDescription().entries[1]
			assert.equals(L["loot_history_no_filter_choices"], emptyChoice.text)
			local theme = AddOn.Require('UI.Theme')
			local fontObject, fittedText
			emptyChoice.initializer({fontString = {
				SetFont = function() error("Menu text disallows SetFont") end,
				SetFontObject = function(_, font) fontObject = font end,
				SetTextColor = function() end,
				GetText = function() return emptyChoice.text end,
				SetTextToFit = function(_, text) fittedText = text end,
			}})
			assert.is_true(rawequal(theme.GetControlFont("Text"), fontObject))
			assert.equals(emptyChoice.text, fittedText)

			local function AddAward(owner, timestamp, encounterId, encounterName)
				local award = LootRecord(timestamp)
				award.owner = owner
				award.class = "WARRIOR"
				award.item = "item:19019"
				award.response = "Need"
				award.responseId = 1
				award.responseOrigin = ItemAward.Origin.Response
				award.encounterId = encounterId
				award.encounterName = encounterName
				audit:OnRecordAdd(award)
				return award
			end

			local refresh
			local timer = stub(C_Timer, 'After', function(_, callback) refresh = callback end)
			local first = AddAward("Mira", 1585928063, 3484, "Amethrax")
			local second = AddAward("Vex", 1586014463)
			assert.stub(timer).was.called(1)
			timer:revert()
			refresh()
			assert.is_false(frame.empty:IsShown())
			assert.equals(2, #frame.st.filtered)

			local sources = frame.filterControls.encounterId
			sources:OpenMenu()
			assert.equals("Amethrax", sources:GetMenuDescription().entries[2].text)

			local droppedBy
			local detail = stub(frame.moreInfo, "AddDoubleLine", function(_, label, value)
				if label == L["dropped_by"] then droppedBy = value end
			end)
			finally(function() detail:revert() end)
			audit:UpdateMoreInfo(frame, {{entry = first}}, 1)
			assert.is_true(frame.moreInfo:GetOwner() == frame)
			assert.equals("ANCHOR_RIGHT", frame.moreInfo.anchorType)
			assert.equals("Amethrax", droppedBy)
			audit:UpdateMoreInfo(frame, {{entry = second}}, 1)
			assert.equals(L["unknown"], droppedBy)
			frame.moreInfo:Hide()

			dates:OpenMenu()
			local dateEntries = dates:GetMenuDescription().entries
			assert.equals(second:FormattedDate(), dateEntries[2].text)
			dateEntries[2].callback(dateEntries[2].data)
			assert.is_true(dateEntries[2].isSelected(dateEntries[2].data))
			assert.equals(second:FormattedDate(), dates:GetText())
			assert.is_true(frame.clearFilters:IsShown())
			assert.equals(1, #frame.st.filtered)

			local names = frame.filterControls.name
			names:OpenMenu()
			local nameEntries = names:GetMenuDescription().entries
			assert.equals("Mira", nameEntries[2].text)
			nameEntries[2].callback(nameEntries[2].data)
			assert.equals(0, #frame.st.filtered)
			assert.is_true(frame.empty:IsShown())
			assert.equals(L["no_matching_loot_history"], frame.empty:GetText())

			audit:SelectRecord(first.owner, first.id)
			assert.equals(1, #frame.st.filtered)
			assert.is_false(names:IsEnabled())
			frame.recordFilterClear:GetScript("OnClick")(frame.recordFilterClear)
			assert.equals(2, #frame.st.filtered)
			assert.is_true(names:IsEnabled())

			nameEntries[2].callback(nameEntries[2].data)
			frame.clearFilters:GetScript("OnClick")()
			assert.equals(L["all"], names:GetText())
			assert.is_false(frame.clearFilters:IsShown())
			assert.equals(2, #frame.st.filtered)

			audit:Delete(1)
			assert.equals(0, #frame.st.filtered)
			assert.is_true(frame.empty:IsShown())
		end)
	end)
end)
