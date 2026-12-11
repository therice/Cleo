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
local  STCellBuilder = AddOn.Package('UI.ScrollingTable').CellBuilder
--- @type UI.MoreInfo
local MI = AddOn.Require('UI.MoreInfo')
local Theme = AddOn.Require('UI.Theme')
--- @type UI.Native
local UI = AddOn.Require('UI.Native')
--- @type Models.CompressedDb
local CDB = AddOn.Package('Models').CompressedDb
--- @type Models.Audit.LootRecord
local LootRecord = AddOn.Package('Models.Audit').LootRecord
--- @type LibEncounter
local LibEncounter = AddOn:GetLibrary("Encounter")
--- @type UI.Util
local UIUtil = AddOn.Require('UI.Util')
--- @type LibItemUtil
local ItemUtil = AddOn:GetLibrary("ItemUtil")

--- @type LootAudit
local LootAudit = AddOn:GetModule("LootAudit", true)

local ScrollColumns =
	ST.ColumnBuilder()
        :column(""):width(20):sortnext(2)                                                    -- 1 (class icon)
        :column(_G.NAME):width(140):sortnext(3):defaultsort(STColumnBuilder.Ascending)              -- 2 (player name)
        :column(L['date']):width(125)                                                               -- 3 (date)
			:defaultsort(STColumnBuilder.Descending):sort(STColumnBuilder.Descending)
			:comparesort(function(...) return LootAudit.SortByTimestamp(...) end)
        :column(L['instance']):width(125)                                                           -- 4 (instance)
			:defaultsort(STColumnBuilder.Descending):sort(STColumnBuilder.Descending)
		:column(L['list']):width(110)                                                               -- 5 (list)
			:defaultsort(STColumnBuilder.Descending):sort(STColumnBuilder.Descending)
        :column(""):width(20)                                                                       -- 6 (item icon)
        :column(L['item']):width(200)                                                               -- 7 (item string)
			:defaultsort(STColumnBuilder.Ascending):sortnext(2)
            :comparesort(function(...) return LootAudit.SortByItem(...) end)
        :column(L['reason']):width(180)                                                             -- 8 (response)
			:defaultsort(STColumnBuilder.Ascending):sortnext(2)
            :comparesort(function(...) return LootAudit.SortByResponse(...) end)
        :column(""):width(20)                                                                       -- 9 (delete icon)
  :build()

local FilterFields = {
	{key = "date", label = L["date"], width = 112},
	{key = "name", label = _G.NAME, width = 152},
	{key = "instance", label = L["instance"], width = 174},
	{key = "encounterId", label = L["dropped_by"], width = 214},
}

local function GetDroppedBy(entry)
	local name = AddOn.GetEncounterCreatures(entry.encounterId)
	if Util.Strings.IsSet(name) then return name end
	return Util.Strings.IsSet(entry.encounterName) and entry.encounterName or L["unknown"]
end

local FilterSelection = {}
local RecordSelection = {
	player = nil,
	id = nil,
	IsSet = function(self)
		return self.player and self.id
	end,
	Clear = function(self)
		self.player = nil
		self.id = nil
	end,
}

local function CreateFilter(module, container, field, x)
	local dropdown = CreateFrame("DropdownButton", nil, container, "WowStyle1DropdownTemplate")
	dropdown:SetPoint("TOPLEFT", container.banner, "BOTTOMLEFT", x, -27)
	dropdown:SetSize(field.width, 22)

	local label = UI:New('Text', container, field.label, 12)
		:Point("BOTTOMLEFT", dropdown, "TOPLEFT", 0, 4)
		:Point("BOTTOMRIGHT", dropdown, "TOPRIGHT", 0, 4)
		:MaxLines(1)
		:Color(unpack(Theme.Muted))
	label:SetHeight(14)

	Theme.StyleNativeDropdown(dropdown)
	dropdown:SetDefaultText(L["all"])

	local key = field.key
	local function IsSelected(value)
		return FilterSelection[key] == value
	end
	local function Select(value)
		FilterSelection[key] = value
		module:Update()
	end
	dropdown:SetupMenu(function(_, root)
		local options = container.filterOptions[key]
		if not next(options) then
			Theme.StyleMenuText(root:CreateTitle(L["loot_history_no_filter_choices"]))
			return
		end

		Theme.StyleMenuText(root:CreateRadio(L["all"], IsSelected, Select))
		local values = Util.Tables.Keys(options)
		table.sort(values, function(a, b)
			if options[a] ~= options[b] then
				if key == "date" then return options[a] > options[b] end
				return options[a] < options[b]
			end
			return tostring(a) < tostring(b)
		end)
		for _, value in ipairs(values) do
			Theme.StyleMenuText(root:CreateRadio(key == "date" and value or options[value], IsSelected, Select, value))
		end
		if #values > 12 then root:SetScrollMode(280) end
	end)

	return dropdown
end

local function UpdateFilterControls(container)
	local active, recordSelected = next(FilterSelection) ~= nil, RecordSelection:IsSet()
	for key, dropdown in pairs(container.filterControls) do
		local options, value = container.filterOptions[key], FilterSelection[key]
		local label = value and (key == "date" and value or options[value]) or L["all"]
		dropdown:OverrideText(label)
		dropdown:SetEnabled(not recordSelected)
	end
	container.clearFilters:SetShown(active and not recordSelected)
end

local function UpdateEmptyState(container)
	container.empty:SetText(#container.rows == 0 and L["no_entries_in_loot_history"] or L["no_matching_loot_history"])
	container.empty:SetShown(#container.st.filtered == 0)
end

function LootAudit:LayoutInterface(container)
	Logging:Debug("LayoutInterface(%s)", tostring(container:GetName()))

	-- grab a reference to self for later use
	local module = self
	container:SetWide(1000)

	local st = ST.New(ScrollColumns, 25, 20, nil, container)
	st:RegisterEvents({
		["OnClick"] = function(_, cellFrame, data, _, row, realrow, _, _, button, ...)
			if button == C.Buttons.Left and row then
				MI.Update(container, data, realrow)
			elseif button == C.Buttons.Right then
				Theme.OpenContextMenu(cellFrame, function(_, root) self:BuildActionsMenu(root) end)
			end

			return false
		end,
	})
	st.frame:SetPoint("TOPLEFT", container.banner, "TOPLEFT", 10, -98)
	st.frame:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", -15, 10)
	st:SetFilter(function(...) return self:FilterFunc(...) end)
	st:EnableSelection(true)

	MI.EmbedWidgets(self:GetName(), container, function(...) self:UpdateMoreInfo(...) end)
	container.moreInfoBtn:SetPoint("TOPRIGHT", container.banner, "BOTTOMRIGHT", -13, -27)

	container.filterControls, container.filterOptions, container.rows = {}, {}, {}
	local x = 10
	for _, field in ipairs(FilterFields) do
		container.filterOptions[field.key] = {}
		container.filterControls[field.key] = CreateFilter(self, container, field, x)
		x = x + field.width + 10
	end

	container.clearFilters = UI:New('Button', container, L["clear_filters"])
		:Point("TOPLEFT", container.banner, "BOTTOMLEFT", x, -27)
		:Size(90, 22)
		:OnClick(function()
			self:ClearFilter()
			self:Update()
		end)

	container.clearFilters:HideBorders()
	container.clearFilters.Texture:SetColorTexture(0, 0, 0, 0)
	container.clearFilters.HighlightTexture:SetColorTexture(0, 0, 0, 0)
	container.clearFilters.PushedTexture:SetColorTexture(0, 0, 0, 0)

	UI:New('Button', container, L["loot_history_options"])
		:Point("RIGHT", container.moreInfoBtn, "LEFT", -8, 0)
		:Size(82, 25)
		:OnClick(function(button)
			Theme.OpenContextMenu(button, function(_, root) self:BuildActionsMenu(root) end)
		end)

	container.empty = UI:New('Text', st.frame, "", 14)
		:Point("TOP", 0, -44)
		:Color(unpack(Theme.Muted))
		:Center()

	container.warning =
		UI:New('Text', container, L["warning_record_filter_applied"])
	        :Point("LEFT", container.banner, "LEFT", 20, 0)
	        :Color(0.99216, 0.48627, 0.43137, 0.8)
	        :Right()
	        :FontSize(12)
	        :Shadow(true)
	container.warning:Hide()

	container.recordFilterClear =
		UI:New('ButtonClose', container)
		  :Point("LEFT", container.warning, "RIGHT", 0, 0)
		  :Size(18,18)
		  :Tooltip(format(L["clear_x_filter"], Util.Strings.Lower(L['record'])))
		  :OnClick(
			function(self)
				RecordSelection:Clear()
				container.warning:Hide()
				self:Hide()
				module:Update()
			end
		)
	container.recordFilterClear:Hide()

	container:SetScript("OnShow", function(self) module:BuildData(self) end)
	self.interfaceFrame = container
	UpdateFilterControls(container)
	UpdateEmptyState(container)
end

local cpairs = CDB.static.pairs

function LootAudit:RefreshData()
	if self:IsEnabled() and self.interfaceFrame and self.interfaceFrame:IsVisible() then
		self:BuildData(self.interfaceFrame)
	end
end

function LootAudit:BuildData(container)
	local data = {}
	for name, entries in cpairs(self:GetHistory()) do
		for index, entryTable in pairs(entries) do
			local record = LootRecord:reconstitute(entryTable)
			local ts = record.timestamp

			if not Util.Tables.ContainsKey(data, ts) then
				data[ts] = {}
			end

			if not Util.Tables.ContainsKey(data[ts], name) then
				data[ts][name] = {}
			end

			if not Util.Tables.ContainsKey(data[ts][name], index) then
				data[ts][name][index] = {}
			end

			data[ts][name][index] = record
		end
	end

	table.sort(data)
	container.rows = {}

	local options = {date = {}, name = {}, instance = {}, encounterId = {}}
	local row = 1
	for _, names in pairs(data) do
		for _, entries in pairs(names) do
			for index, lootRecord in pairs(entries) do
				-- this is simply to help IDE with type mapping
				--- @type Models.Audit.LootRecord
				local entry = lootRecord

				-- some strange corruption, where the entry's encounter id is a table instead of string/number
				-- just ignore them in results
				if not Util.Objects.IsTable(entry.encounterId) then
					local instanceId = entry.instanceId or entry.instance
					local instanceName = entry.instanceName or LibEncounter:GetMapName(instanceId) or "N/A"
					local player = AddOn.Ambiguate(entry.owner)
					local date = entry:FormattedDate()
					container.rows[row] = {
						rownum = row,   -- this is the index in the rows table
						num = index,    -- this is the index within the player's table
						entry = entry,
						date = date,
						cols =
							STCellBuilder()
								:classIconCell(entry.class)
								:classColoredCell(player, entry.class)
								:cell(entry:FormattedTimestamp() or "")
								:cell(instanceName)
								:cell(entry.list)
								:itemIconCell(entry.item)
								:cell(entry.item)
								:cell(""):DoCellUpdate(ST.DoCellUpdateFn(function (...) LootAudit.SetCellResponse(...) end))
								:deleteCell(
									function(_, d, r)
										local entry, num = d[r].entry, d[r].num
										local name = entry.owner
										local history = self:GetHistory()
										local records = history:get(name)
										if not records or not records[num] or records[num].id ~= entry.id then return end
										if #records == 1 then
											history:del(name)
										else
											history:del(name, num)
										end
										self:OnHistoryChanged()
									end
								):build()
					}

					options.date[date] = math.max(options.date[date] or entry.timestamp, entry.timestamp)
					options.name[player] = player
					if Util.Objects.IsNumber(instanceId) then options.instance[instanceId] = instanceName end
					if Util.Objects.IsNumber(entry.encounterId) then options.encounterId[entry.encounterId] = GetDroppedBy(entry) end
					row = row + 1

				end
			end
		end
	end

	container.filterOptions = options
	for key, value in pairs(FilterSelection) do
		if options[key][value] == nil then FilterSelection[key] = nil end
	end
	ST.SetDataKeepingSelection(container.st, container.rows, function(row) return row.entry.id end)
	UpdateFilterControls(container)
	UpdateEmptyState(container)
	MI.Update(container)
end

function LootAudit:ClearFilter()
	wipe(FilterSelection)
end

function LootAudit:SelectRecord(player, id)
	self:ClearFilter()
	RecordSelection.player = player
	RecordSelection.id = id
	self.interfaceFrame.warning:Show()
	self.interfaceFrame.recordFilterClear:Show()
	self:Update()
end

function LootAudit.SetCellResponse(_, frame, data, _, _, realrow, ...)
	local entry = data[realrow].entry
	frame.text:SetText(entry.response)

	local responseId = entry:GetResponseId()
	if entry:IsCandidateResponse() then
		local response = AddOn:GetResponse(responseId)
		frame.text:SetTextColor(response.color:GetRGBA())
	else
		local response = AddOn.NonUserVisibleResponse(responseId)
		if response then
			frame.text:SetTextColor(response.color:GetRGBA())
		else
			frame.text:SetTextColor(1,1,1,1)
		end
	end
end

LootAudit.SortByTimestamp =
	ST.SortFn(
		function(row)
			return row.entry:TimestampAsDate()
		end
	)

LootAudit.SortByItem =
	ST.SortFn(
		function(row)
			return ItemUtil:ItemLinkToItemString(row.entry.item)
		end
	)

LootAudit.SortByResponse =
	ST.SortFn(
		function(row)
			return AddOn:GetResponse(row.entry:GetResponseId()).sort or 500
		end
	)

function LootAudit:FilterFunc(_, row)
	-- Logging:Trace("FilterFunc()")
	local settings = AddOn:ModuleSettings(self:GetName())

	local function SelectionFilter(entry)
		local include = true

		if FilterSelection.date then
			include = row.date == FilterSelection.date
		end

		if include and Util.Objects.IsNumber(FilterSelection.instance) then
			include = (entry.instanceId or entry.instance) == FilterSelection.instance
		end

		if include and Util.Objects.IsNumber(FilterSelection.encounterId) then
			include = entry.encounterId == FilterSelection.encounterId
		end

		if include and Util.Strings.IsSet(FilterSelection.name) then
			include = AddOn.UnitIsUnit(FilterSelection.name, entry.owner)
		end

		return include
	end

	local function ClassFilter(class)
		return settings.filters.class and settings.filters.class[ItemUtil:ClassTransitiveMapping(class)]
	end

	local function ResponseFilter(entry)
		local include, responseId = true, entry:GetResponseId()

		if Util.Objects.IsNumber(responseId) then
			include =  settings.filters.response and settings.filters.response[responseId]
		end

		return include
	end

	local function RecordFilter(entry)
		--Logging:Trace(
		--	"RecordFilter(%s, %s) : %s, %s",
		--	RecordSelection.player, RecordSelection.id,
		--	tostring(entry.owner), tostring(entry.id)
		--)
		return AddOn.UnitIsUnit(RecordSelection.player, entry.owner) and (entry.id == RecordSelection.id)
	end

	local entry = row.entry

	-- if there's a specific record selection, apply it
	if RecordSelection:IsSet() then
		return RecordFilter(entry)
	end

	-- otherwise, just apply the normal filter
	local selectionFilter, classFilter, responseFilter = SelectionFilter(entry), true, true
	if settings and settings.filters then
		classFilter = ClassFilter(entry.class)
		responseFilter = ResponseFilter(entry)
	end

	return selectionFilter and classFilter and responseFilter
end

function LootAudit:BuildActionsMenu(root)
	local settings = AddOn:ModuleSettings(self:GetName())
	local filters = settings.filters
	local function AddFilter(menu, section, key, label)
		Theme.StyleMenuText(menu:CreateCheckbox(label, function() return filters[section][key] end, function()
			filters[section][key] = not filters[section][key]
			self:Update()
		end))
	end

	local classMenu = Theme.StyleMenuText(root:CreateButton(_G.CLASS))
	local classes = Util(ItemUtil.ClassDisplayNameToId):Keys():Sort():Copy()()
	for _, class in ipairs(classes) do
		AddFilter(classMenu, "class", class, "|cff" .. UIUtil.GetClassColorRGB(class) .. class .. "|r")
	end
	classMenu:CreateDivider()
	Theme.StyleMenuText(classMenu:CreateButton(L["deselect_all"], function()
		local allSelected = true
		for _, class in ipairs(classes) do
			if not filters.class[class] then allSelected = false end
		end
		for _, class in ipairs(classes) do
			filters.class[class] = not allSelected
		end
		self:Update()
	end))

	local reasonMenu = Theme.StyleMenuText(root:CreateButton(L["reason"]))
	local function AddReason(key, reason)
		local color = UIUtil.RGBToHexPrefix(reason.color:GetRGB())
		AddFilter(reasonMenu, "response", key, color .. reason.text .. "|r")
	end
	for index = 1, AddOn:GetButtonCount() do
		AddReason(index, AddOn:GetResponse(index))
	end
	for index, reason in pairs(AddOn:LootAllocateModule().db.profile.awardReasons) do
		if Util.Objects.IsNumber(index) then AddReason(reason.sort, reason) end
	end

	root:CreateDivider()
	local deleteMenu = Theme.StyleMenuText(root:CreateButton(L["delete"] .. " " .. L["older_than"]))
	for _, days in ipairs({7, 30, 60, 90, 120, 365}) do
		Theme.StyleMenuText(deleteMenu:CreateButton(format(L["n_days"], days), function()
			self:Delete(days)
		end))
	end
end

function LootAudit:Update()
	local container = self.interfaceFrame
	if container then
		container.st:ClearSelection()
		container.st:SortData()
		UpdateFilterControls(container)
		UpdateEmptyState(container)
		MI.Update(container)
	end
end

function LootAudit:UpdateMoreInfo(f, data, row)
	local proceed, entry = MI.Context(f, data, row, 'entry')
	if proceed then
		local tip = f.moreInfo
		tip:SetOwner(f, "ANCHOR_RIGHT")
		local color = UIUtil.GetClassColor(entry.class)
		tip:AddLine(AddOn.Ambiguate(entry.owner), color.r, color.g, color.b)
		tip:AddLine(" ")
		MI.AddDetailsRow(tip, L["date"], entry:FormattedTimestamp() or L["unknown"])
		MI.AddDetailsRow(tip, L["loot_won"], entry.item or L["unknown"])
		MI.AddDetailsRow(tip, L["dropped_by"], GetDroppedBy(entry))
		tip:AddLine(" ")

		local stats, interval = self:GetStatistics():Get(entry.owner), LootAudit.StatsIntervalInDays
		if stats then
			stats:CalculateTotals()
			tip:AddLine(L["total_awards"] .. " for the past " .. tostring(interval) .. " days", unpack(Theme.Accent, 1, 3))
			tip:AddLine(" ")

			table.sort(
				stats.totals.responses,
	            function(a, b)
					local responseId1, responseId2 = a[3], b[3]
					return Util.Objects.IsNumber(responseId1) and Util.Objects.IsNumber(responseId2) and responseId1 < responseId2 or false
				end
			)
			-- v => {text, count, id}
			for _, v in pairs(stats.totals.responses) do
				local text, count, id = v[1], v[2], v[3]
				local r, g, b = AddOn:GetResponseColor(id)
				tip:AddDoubleLine(text, count, r, g, b, unpack(Theme.Text, 1, 3))
			end

			tip:AddLine(" ")
			MI.AddDetailsRow(tip, L["number_of_raids_from_which_loot_was_received"], stats.totals.raids.count)
			MI.AddDetailsRow(tip, L["total_items_won"], stats.totals.count, Theme.Accent)

		else
			tip:AddLine("No awards in the past " .. tostring(interval) .. " days", unpack(Theme.Text, 1, 3))
		end

		tip:Show()
		tip:SetAnchorType("ANCHOR_RIGHT", 0, -tip:GetHeight())
	end
end
