--- @type AddOn
local _, AddOn = ...
local L, C  = AddOn.Locale, AddOn.Constants
--- @type LibLogging
local Logging =  AddOn:GetLibrary("Logging")
--- @type LibUtil
local Util = AddOn:GetLibrary("Util")
--- @type UI.ScrollingTable
local ST = AddOn.Require('UI.ScrollingTable')
--- @type UI.ScrollingTable.ColumnBuilder
local STColumnBuilder = AddOn.Package('UI.ScrollingTable').ColumnBuilder
--- @type UI.ScrollingTable.CellBuilder
local STCellBuilder = AddOn.Package('UI.ScrollingTable').CellBuilder
--- @type UI.MoreInfo
local MI = AddOn.Require('UI.MoreInfo')
local Theme = AddOn.Require('UI.Theme')
--- @type UI.Native
local UI = AddOn.Require('UI.Native')
--- @type Models.CompressedDb
local CDB = AddOn.Package('Models').CompressedDb
--- @type Models.Player
local Player = AddOn.Package('Models').Player
--- @type Models.Audit.TrafficRecord
local TrafficRecord = AddOn.ImportPackage('Models.Audit').TrafficRecord
local PriorityHistory = AddOn.ImportPackage('Models.Audit').PriorityHistory
--- @type UI.Util
local UIUtil = AddOn.Require('UI.Util')
--- @type UI.DropDown
local DropDown = AddOn.Require('UI.DropDown')

--- @type TrafficAudit
local TrafficAudit = AddOn:GetModule("TrafficAudit", true)

local VisibleMoves = 20
local FilterSelection = {date = nil, action = nil, resource = nil}

local ScrollColumns =
	ST.ColumnBuilder()
		:column(""):width(20)                                                            -- 1 (actor class icon)
        :column(L['actor']):width(100)                                                          -- 2 (actor)
        :column(L['date']):width(125)                                                           -- 3 (date)
            :defaultsort(STColumnBuilder.Descending):sort(STColumnBuilder.Descending)
            :comparesort(function(...) return TrafficAudit.SortByTimestamp(... )end)
		:column(""):width(20)                                                                   -- 4 (loot icon)
		:column(L['action']):width(50)                                                          -- 5 (action)
		:column(L['resource']):width(75)                                                        -- 6 (resource)
		:column(L['name']):width(150)                                                           -- 7 (resource name)
		:column(L['attribute']):width(75)                                                       -- 8 (resource attribute)
		:column(L['value']):width(200)                                                          -- 9 (resource attribute value)
		:column(""):width(20)                                                                   -- 10 (delete icon)
    :build()

local DateFilterColumns, ActionFilterColumns, ResourceFilterColumns  =
	ST.ColumnBuilder():column(L['date']):width(80)
		:sort(STColumnBuilder.Descending):defaultsort(STColumnBuilder.Descending)
		:comparesort(ST.SortFn(function(row) return row.timestamp end))
		:build(),
	ST.ColumnBuilder():column(L['action']):width(50):sort(STColumnBuilder.Ascending):build(),
	ST.ColumnBuilder():column(L['resource']):width(75):sort(STColumnBuilder.Ascending):build()

local ActionTypesForDisplay, ResourceTypesForDisplay = {}, {}

do
	for key, value in pairs(TrafficRecord.ActionType) do
		Util.Tables.Push(
			ActionTypesForDisplay,
			{
				{ value = key, name = key, DoCellUpdate = ST.DoCellUpdateFn(function(_, frame, ...) TrafficAudit.SetAction(frame,  _, _, _, value) end)},
			}
		)
	end

	for key, value in pairs(TrafficRecord.ResourceType) do
		Util.Tables.Push(
			ResourceTypesForDisplay,
			{
				{ value = key, name = key, DoCellUpdate = ST.DoCellUpdateFn(function(_, frame, ...) TrafficAudit.SetResource(frame,  _, _, _, value) end)},
			}
		)
	end
end

local RightClickMenu

function TrafficAudit:LayoutInterface(container)
	Logging:Debug("LayoutInterface(%s)", tostring(container:GetName()))

	-- grab a reference to self for later use
	local module = self
	container:SetWide(1000)

	RightClickMenu = MSA_DropDownMenu_Create(C.DropDowns.TrafficAuditActions, container)
	RightClickMenu.module = module
	MSA_DropDownMenu_Initialize(RightClickMenu, self.RightClickMenu)

	local st = ST.New(ScrollColumns, 20, 20, nil, container)
	st:RegisterEvents({
		["OnClick"] = function(_, cellFrame, data, _, row, realrow, _, _, button, ...)
			if button == C.Buttons.Left and row then
				MI.Update(container, data, realrow)
		    elseif button == C.Buttons.Right then
				MSA_ToggleDropDownMenu(1, nil, RightClickMenu, cellFrame, 0, 0)
		    end

			return false
		end,
	})
	st.frame:SetPoint("TOPLEFT", container.banner, "TOPLEFT", 10, -200)
	st.frame:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", -15, 0)
	st:SetFilter(function(...) return self:FilterFunc(...) end)
	st:EnableSelection(true)

	MI.EmbedWidgets(self:GetName(), container, function(...) self:UpdateMoreInfo(...) end)
	container.moreInfoBtn:SetPoint("TOPRIGHT", container.banner, "BOTTOMRIGHT", -13, -10)
	container.moreInfoBtn:RegisterEvent("MODIFIER_STATE_CHANGED")
	container.moreInfoBtn:SetScript("OnEvent", function(_, _, key)
		if (key == "LSHIFT" or key == "RSHIFT") and container.moreInfo:IsVisible() then
			MI.Update(container)
		end
	end)

	container.moreInfo:SetScript("OnMouseWheel", function(_, delta)
		local row = st:GetRow(st:GetSelection())
		if not row or not row.changes then return end
		local offset = (row.moveOffset or 0) - delta * 5
		row.moveOffset = math.max(0, math.min(offset, #row.changes.moves - VisibleMoves))
		MI.Update(container)
	end)

	container.date = ST.New(DateFilterColumns, 5, 20, nil, container, false)
	container.date.frame:SetPoint("TOPLEFT", container.banner, "TOPLEFT", 10, -50)
	container.date:EnableSelection(true)
	container.date:RegisterEvents({
	  ["OnClick"] = function(_, _, data, _, row, realrow, _, _, button, ...)
	      if button == C.Buttons.Left and row then
	          FilterSelection.date = data[realrow][1]
	          self:Update()
	      end
	      return false
	  end
	})

	container.dateClear = ST.AddFilterClear(container.date, L["date"], function()
		FilterSelection.date = nil
		container.date:ClearSelection()
		module:Update()
	end)

	container.action = ST.New(ActionFilterColumns, 5, 20, nil, container, false)
	container.action.frame:SetPoint("TOPLEFT", container.date.frame, "TOPRIGHT", 20, 0)
	container.action:EnableSelection(true)
	container.action:RegisterEvents({
      ["OnClick"] = function(_, _, data, _, row, realrow, column, _, button, ...)
          if button == C.Buttons.Left and row then
	          FilterSelection.action = data[realrow][column].name or nil
              self:Update()
          end
          return false
      end
    })

	container.actionClear = ST.AddFilterClear(container.action, L["action"], function()
		FilterSelection.action = nil
		container.action:ClearSelection()
		module:Update()
	end)

	container.resource = ST.New(ResourceFilterColumns, 5, 20, nil, container, false)
	container.resource.frame:SetPoint("TOPLEFT", container.action.frame, "TOPRIGHT", 20, 0)
	container.resource:EnableSelection(true)
	container.resource:RegisterEvents({
        ["OnClick"] = function(_, _, data, _, row, realrow, column, _, button, ...)
            if button == C.Buttons.Left and row then
                FilterSelection.resource = data[realrow][column].name or nil
                self:Update()
            end
            return false
        end
    })

	container.resourceClear = ST.AddFilterClear(container.resource, L["resource"], function()
		FilterSelection.resource = nil
		container.resource:ClearSelection()
		module:Update()
	end)


	container:SetScript("OnShow", function(self) module:BuildData(self) end)
	self.interfaceFrame = container
end

TrafficAudit.SortByTimestamp =
	ST.SortFn(
		function(row)
			return row.entry:TimestampAsDate()
		end
	)


function TrafficAudit:FilterFunc(_, row)
	--Logging:Trace("FilterFunc() : %s", Util.Objects.ToString(FilterSelection))
	--local settings = AddOn:ModuleSettings(self:GetName())

	local function SelectionFilter(entry)
		local include = true
		-- Logging:Debug("%s", Util.Objects.ToString(FilterSelection))
		if FilterSelection.date then
			include = row.date == FilterSelection.date
		end

		if include and Util.Objects.IsSet(FilterSelection.action) then
			include =  entry.action == TrafficRecord.ActionType[FilterSelection.action]
		end

		if include and Util.Strings.IsSet(FilterSelection.resource) then
			include =  entry:GetResourceType() == TrafficRecord.ResourceType[FilterSelection.resource]
		end

		return include
	end

	local entry = row.entry
	local selectionFilter = SelectionFilter(entry)

	return selectionFilter
end

function TrafficAudit:RefreshData()
	if self:IsEnabled() and self.interfaceFrame and self.interfaceFrame:IsVisible() then
		self:BuildData(self.interfaceFrame)
	end
end

local cpairs = CDB.static.pairs
function TrafficAudit:BuildData(container)
	local LM = AddOn:ListsModule()

	--- @type table<number, table<num=number, Models.Audit.TrafficRecord, table<Models.List.Configuration, Models.List.List>, table>>
	container.rows = {}
	local tsData = {}
	local priorityHistory = PriorityHistory()
	for row, entryData in cpairs(self:GetHistory()) do
		--- @type Models.Audit.TrafficRecord
		local entry = TrafficRecord:reconstitute(entryData)
		local date = entry:FormattedDate()
		priorityHistory:Add(entry)
		container.rows[row] = {
			priorityHistory = priorityHistory,
			num = row,
			entry = entry,
			date = date,
			-- just load all of the associated resources, they'll be needed at some point
			resources = {LM:GetService():LoadAuditRefs(entry)},
			cols =
				STCellBuilder()
					:playerIconAndColoredNameCell(entry.actor) -- this adds two columns (icon and name)
					:cell(entry:FormattedTimestamp() or "")
					:cell(""):DoCellUpdate(ST.DoCellUpdateFn(function(...) self:SetCellLootRecord(...) end))
					:cell(entry.action):DoCellUpdate(ST.DoCellUpdateFn(function(...) TrafficAudit.SetCellAction(...) end))
					:cell(entry:GetResourceType()):DoCellUpdate(ST.DoCellUpdateFn(function(...) TrafficAudit.SetCellResource(...) end))
					:cell(""):DoCellUpdate(ST.DoCellUpdateFn(function(...) TrafficAudit.SetCellResourceName(...) end))
					:cell(""):DoCellUpdate(ST.DoCellUpdateFn(function(...) TrafficAudit.SetCellResourceAttribute(...) end))
					:cell(""):DoCellUpdate(ST.DoCellUpdateFn(function(...) TrafficAudit.SetCellResourceAttributeValue(...) end))
					:deleteCell(
						function(_, d, r)
							local selectedRow = d[r]
							local history = self:GetHistory()
							local record = history:get(selectedRow.num)
							if not record or record.id ~= selectedRow.entry.id then return end
							Logging:Debug("TrafficHistory : Deleting %s", tostring(selectedRow.num))
							history:del(selectedRow.num)
							self:OnHistoryChanged()
						end
					)
				:build()
		}

		if not tsData[date] or tsData[date].timestamp < entry.timestamp then
			tsData[date] = {date, timestamp = entry.timestamp}
		end
	end

	if FilterSelection.date and not tsData[FilterSelection.date] then FilterSelection.date = nil end
	ST.SetDataKeepingSelection(container.st, container.rows, function(row) return row.entry.id end)
	ST.SetDataKeepingSelection(container.date, Util.Tables.Values(tsData), function(row) return row[1] end, true)
	container.action:SetData(ActionTypesForDisplay, true)
	container.resource:SetData(ResourceTypesForDisplay, true)
	MI.Update(container)
end

function TrafficAudit:Update()
	--[[
	local function IsFiltering()
		local settings = AddOn:ModuleSettings(self:GetName())
		for _, v in pairs(settings.filters.class) do
			if not v then return true end
		end
		for _, v in pairs(settings.filters.response) do
			if not v then return true end
		end
		return false
	end
	--]]

	local interfaceFrame = self.interfaceFrame

	if interfaceFrame then
		interfaceFrame.st:SortData()
		--[[
		if IsFiltering() then
			interfaceFrame.filter.Text:SetTextColor(0.86,0.5,0.22) -- #db8238
		else
			interfaceFrame.filter.Text:SetTextColor(_G.NORMAL_FONT_COLOR:GetRGB()) --#ffd100
		end
		--]]
	end
end

function TrafficAudit.SetCellAction(_, frame, data, _, _, realrow, column, _)
	TrafficAudit.SetAction(frame, data, realrow, column, data[realrow].entry.action)
end

function TrafficAudit.SetAction(frame, data, realrow, column, actionType)
	actionType = actionType or data[realrow][column].args[1]
	frame.text:SetText(TrafficRecord.TypeIdToAction[actionType])
	frame.text:SetTextColor(UIUtil.GetActionTypeColor(actionType):GetRGB())
end

function TrafficAudit.SetCellResource(_, frame, data, _, _, realrow, column, _)
	TrafficAudit.SetResource(frame, data, realrow, column, data[realrow].entry:GetResourceType())
end

function TrafficAudit.SetResource(frame, data, realrow, column, resourceType)
	resourceType = resourceType or data[realrow][column].args[1]
	frame.text:SetText(TrafficRecord.TypeIdToResource[resourceType])
	frame.text:SetTextColor(UIUtil.GetResourceTypeColor(resourceType):GetRGB())
end

function TrafficAudit.SetCellResourceName(_, frame, data, _, _, realrow, column, _)
	local resources, entry, resource = data[realrow].resources, data[realrow].entry, nil

	if entry:GetResourceType() == TrafficRecord.ResourceType.Configuration then
		resource = resources[1]
	elseif entry:GetResourceType() == TrafficRecord.ResourceType.List then
		resource = resources[2]
	end

	-- Logging:Trace("%s", Util.Objects.ToString(resource and resource:toTable() or {}))
	if resource then
		frame.text:SetText(resource.name)
		frame.text:SetTextColor(C.Colors.White:GetRGB())
	else
		frame.text:SetText(L['unknown'])
		frame.text:SetTextColor(C.Colors.Aluminum:GetRGB())
	end
end

function TrafficAudit.SetCellResourceAttribute(_, frame, data, _, _, realrow, column, _)
	--- @type Models.Audit.TrafficRecord
	local record = data[realrow].entry
	if Util.Objects.In(record.action, TrafficRecord.ActionType.Create, TrafficRecord.ActionType.Delete) then
		frame.text:SetText(L["na"])
	else
		-- we could do a mapping here from attribute name to text
		-- right now it just shows the actual name from the code (with uppercase first letter)
		frame.text:SetText(Util.Strings.UcFirst(record:GetModifiedAttribute()))
	end
end

-- The Value cell and Details share the same result until BuildData refreshes the view.
local function PriorityChanges(row)
	if row.changes == nil then
		row.changes = row.entry:GetPriorityChanges(row.resources[2], row.priorityHistory) or false
	end
	return row.changes
end

local function WithPriority(name, move)
	if move and move.before then
		return format("%s (%s)", name, format(L["priority_from_to"], move.before, move.after))
	end
	return name
end

local function PriorityValue(row)
	local changes = PriorityChanges(row)
	if not changes then return L["priority_new_positions"] end
	local winner = changes.winner
	if winner and winner.before then
		local player = Player.Resolve(winner.guid)
		if player then
			return WithPriority(AddOn.Ambiguate(player), winner)
		end
	end
	local count = #changes.moves
	return count == 1 and L["priority_one_changed"] or format(L["priority_players_changed"], count)
end

function TrafficAudit.SetCellResourceAttributeValue(_, frame, data, _, _, realrow, column, _)
	--- @type Models.Audit.TrafficRecord
	local record = data[realrow].entry
	local fontName, _, fontFlags = frame.text:GetFont()

	if Util.Objects.In(record.action, TrafficRecord.ActionType.Create, TrafficRecord.ActionType.Delete) then
		frame.text:SetText(L["na"])
		frame.text:SetFont(fontName, 11, fontFlags)
		frame.text:SetTextColor(C.Colors.White:GetRGB())
	else
		local value = record:GetModifiedAttributeValue()
		if record.list and record:GetModifiedAttribute() == 'players' then
			frame.text:SetText(PriorityValue(data[realrow]))
			frame.text:SetFont(fontName, 11, fontFlags)
			frame.text:SetTextColor(unpack(Theme.Text, 1, 3))
		elseif Util.Objects.IsTable(value) then
			frame.text:SetText("...")
			frame.text:SetFont(fontName, 16, fontFlags)
			frame.text:SetTextColor(C.Colors.ItemArtifact:GetRGB())
		else
			frame.text:SetText(Util.Objects.ToString(value))
			frame.text:SetFont(fontName, 11, fontFlags)
			frame.text:SetTextColor(C.Colors.White:GetRGB())
		end

	end
end

function TrafficAudit:SetCellLootRecord(_, frame, data, _, _, realrow, _, _)
	--- @type Models.Audit.TrafficRecord
	local record = data[realrow].entry
	local playerId, lrId = record:GetLootRecord()
	local player = playerId and Player.Resolve(playerId)
	if playerId and lrId then
		frame:SetNormalTexture(133784)
		frame:GetNormalTexture():SetTexCoord(0,1,0,1)
		frame:SetScript(
			"OnEnter",
			function(f)
				UIUtil.ShowTooltip(
					f, nil,
					format(
						L['item_awarded_to_click_to_view'],
						player and UIUtil.PlayerClassColorDecorator(player:GetName()):decorate(player:GetShortName()) or L['unknown']
					)
				)
			end
		)
		frame:SetScript("OnLeave", function() UIUtil:HideTooltip() end)
		frame:SetScript(
			"OnClick",
			function()
				if not player then return end
				-- select the loot audit tab
				AddOn:LootAuditModule():SelectRecord(player:GetName(), lrId)
				self.interfaceFrame:GetLaunchPad():SetModuleIndex(self.interfaceFrame.moduleIndex - 3)
			end
		)
	else
		frame:SetNormalTexture(237020)
		frame:GetNormalTexture():SetTexCoord(0,1,0,1)
		frame:SetScript("OnEnter", function(f) UIUtil.ShowTooltip(f, nil, L["changed_by_admin_or_owner"]) end)
		frame:SetScript("OnLeave", function() UIUtil:HideTooltip() end)
		frame:SetScript("OnClick", nil)
	end
end

local ColorConfiguration = {UIUtil.GetResourceTypeColor(TrafficRecord.ResourceType.Configuration):GetRGB()}
local ColorList = {UIUtil.GetResourceTypeColor(TrafficRecord.ResourceType.List):GetRGB()}

local AttributeChangeHandlers = {
	['permissions'] = function(tip, player, permissions)
		local c = UIUtil.GetPlayerClassColor(player:GetShortName())
		-- Logging:Debug("%s", Util.Objects.ToString(c))
		MI.AddDetailsRow(tip, AddOn.Ambiguate(player), permissions, Theme.Text, {c.r, c.g, c.b})
	end,
	['equipment'] = function(tip, index, equipment)
		if equipment then
			tip:AddLine(equipment, unpack(Theme.Accent, 1, 3))
		else
			tip:AddLine(format("%s [#%s]", L['removed'], tostring(index)), C.Colors.Salmon:GetRGB())
		end
	end,
	['players'] = function(tip, priority, player)
		local c = player and UIUtil.GetPlayerClassColor(player:GetShortName())
		MI.AddDetailsRow(
			tip, format("%s #%s", L['priority'], tostring(priority)),
			player and AddOn.Ambiguate(player) or L['unknown'],
			c and {c.r, c.g, c.b} or Theme.Muted
		)
	end,
	['alts'] = function(tip, main, alts)
		-- Logging:Debug("%s => %s", tostring(main), Util.Objects.ToString(alts))

		local classColor = main and UIUtil.GetPlayerClassColor(main:GetShortName())
		local mainColor = classColor and {classColor.r, classColor.g, classColor.b} or Theme.Muted
		tip:AddLine(main and AddOn.Ambiguate(main) or L['unknown'], unpack(mainColor, 1, 3))

		local removed, added = 0, {}
		for _, alt in pairs(alts) do
			if Util.Objects.IsBoolean(alt) and not alt then
				removed = removed + 1
			else
				Util.Tables.Push(added, alt)
			end
		end

		for _, alt in pairs(added) do
			local c = alt and UIUtil.GetPlayerClassColor(alt:GetShortName())
			MI.AddDetailsRow(tip, L['added'], alt and AddOn.Ambiguate(alt) or L['unknown'], c and {c.r, c.g, c.b} or Theme.Muted)
		end

		if removed > 0 then
			MI.AddDetailsRow(tip, L['removed'], tostring(removed))
		end
	end
}

local Promoted, Demoted = {C.Colors.MonkGreen:GetRGB()}, {C.Colors.Salmon:GetRGB()}

local function PlayerLabel(player)
	if not player then return L['unknown'], Theme.Muted end
	local c = UIUtil.GetClassColor(player.class)
	return AddOn.Ambiguate(player), {c.r, c.g, c.b}
end

local function FormatPriorityMove(move)
	if not move.before then
		return format(L["priority_added"], move.after), Promoted
	elseif not move.after then
		return format(L["priority_removed"], move.before), Demoted
	end
	local delta = move.before - move.after
	local text = format("%s  (%+d)", format(L["priority_from_to"], move.before, move.after), delta)
	return text, delta > 0 and Promoted or Demoted
end

local function AddAward(tip, entry, changes)
	local guid, id = entry:GetLootRecord()
	if not guid or not id then return end
	local winner = Player.Resolve(guid)
	if not winner then return end
	local award = AddOn:LootAuditModule():FindRecord(winner:GetName(), id)
	tip:AddLine(" ")
	if award then
		MI.AddDetailsRow(tip, L["loot_won"], award.item or L["unknown"])
		local encounter = award.encounterName or (award.encounterId and AddOn.GetEncounterCreatures(award.encounterId))
		if encounter then MI.AddDetailsRow(tip, L["dropped_by"], encounter) end
		if award.response then MI.AddDetailsRow(tip, L["reason"], award.response) end
	end
	local name, color = PlayerLabel(winner)
	MI.AddDetailsRow(tip, L["winner"], name, color)
	if changes.raid then
		MI.AddDetailsRow(tip, L["priority_active"], FormatPriorityMove(changes.raid))
	end
	if changes.winner and changes.winner.before then
		MI.AddDetailsRow(tip, L["priority_overall"], FormatPriorityMove(changes.winner))
	end
end

local function AddPriorityChanges(tip, changes, offset)
	tip:AddLine(" ")
	tip:AddLine(L["priority_changes"], unpack(Theme.Accent, 1, 3))
	local counts = {}
	for _, kind in ipairs({"promoted", "demoted", "added", "removed", "unchanged"}) do
		if changes[kind] > 0 then
			table.insert(counts, format(L["priority_" .. kind .. "_count"], changes[kind]))
		end
	end
	if #counts > 0 then tip:AddLine(table.concat(counts, "  ·  "), unpack(Theme.Muted, 1, 3)) end
	local total = #changes.moves
	local last = math.min(total, offset + VisibleMoves)
	if total > VisibleMoves then
		tip:AddLine(format(L["priority_move_range"], offset + 1, last, total), unpack(Theme.Muted, 1, 3))
	end
	for index = offset + 1, last do
		local move = changes.moves[index]
		local name, color = PlayerLabel(Player.Resolve(move.guid))
		local value, direction = FormatPriorityMove(move)
		MI.AddDetailsRow(tip, name, value, direction, color)
	end
end

local function AddVersion(tip, entry)
	tip:AddLine(" ")
	tip:AddLine(L['version'], unpack(Theme.Accent, 1, 3))
	tip:AddLine(" ")
	for _, attr in ipairs({'hash', 'revision'}) do
		for index, ref in ipairs({entry:GetResource(), entry.ref}) do
			local label = L[attr] .. (entry.ref and format(" (%s)", index == 1 and L['after'] or L['before']) or '')
			MI.AddDetailsRow(tip, label, ref[attr])
		end
	end
end

function TrafficAudit:UpdateMoreInfo(f, data, row)
	local proceed, entry = MI.Context(f, data, row, 'entry')
	if not proceed then return end
	local selected = data and row and data[row] or f.st:GetRow(f.st:GetSelection())
	local config, list = selected.resources[1], selected.resources[2]
	local tip = MI.BeginDetails(f)

	MI.AddDetailsRow(tip, L['configuration'], config and config.name or L['unknown'], config and ColorConfiguration or Theme.Muted)
	if entry:GetResourceType() == TrafficRecord.ResourceType.List then
		MI.AddDetailsRow(tip, L['list'], list and list.name or L['unknown'], list and ColorList or Theme.Muted)
	end

	local changes = PriorityChanges(selected)
	tip:EnableMouseWheel(changes and #changes.moves > VisibleMoves)
	if changes then
		AddAward(tip, entry, changes)
		AddPriorityChanges(tip, changes, selected.moveOffset or 0)
		if IsShiftKeyDown() then
			AddVersion(tip, entry)
		else
			tip:AddLine(" ")
			tip:AddLine(L["hold_shift_for_version"], unpack(Theme.Muted, 1, 3))
		end
	else
		AddVersion(tip, entry)
		if entry:ParseableModification() then
			local parser = AttributeChangeHandlers[entry:GetModifiedAttribute()]
			if parser then
				tip:AddLine(" ")
				tip:AddLine(L['changes'], unpack(Theme.Accent, 1, 3))
				tip:AddLine(" ")
				entry:ParseModification(function(k, v) parser(tip, k, v) end)
			end
		end
	end
	tip:Show()
end

local RightClickMenuEntriesBuilder =
	DropDown.EntryBuilder()
		-- level 1
        :nextlevel()
	        :add():text(L["delete"]):set('isTitle', true):checkable(false):disabled(true)
	        :add():text(L["older_than"]):value("DELETE_OLDER_THAN"):checkable(false):arrow(true)
		-- level 2
	        :nextlevel()
	            :add():set('special', "DELETE_OLDER_THAN")
TrafficAudit.RightClickMenuEntries = RightClickMenuEntriesBuilder:build()
TrafficAudit.RightClickMenu = DropDown.RightClickMenu(
	Util.Functions.True,
	TrafficAudit.RightClickMenuEntries,
	function(info, menu, level, entry, value)
		local self = menu.module
		if Util.Strings.Equal(value, "DELETE_OLDER_THAN") and Util.Strings.Equal(entry.special, value) then
			for _, days in pairs({7, 30, 60, 90, 120, 365}) do
				info.text = format(L['n_days'], days)
				info.checkable = false
				info.arg1 = days
				info.func = function(_, ageInDays)
					self:Delete(ageInDays)
				end
				MSA_DropDownMenu_AddButton(info, level)
				info = MSA_DropDownMenu_CreateInfo()
			end
		end
	end
)
