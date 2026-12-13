--- @type AddOn
local _, AddOn = ...
local L, C = AddOn.Locale, AddOn.Constants
--- @type LibLogging
local Logging = AddOn:GetLibrary("Logging")
--- @type LibUtil
local Util = AddOn:GetLibrary("Util")
--- @type UI.Native
local UI = AddOn.Require('UI.Native')
local Theme = AddOn.Require('UI.Theme')
--- @type UI.Util
local UIUtil = AddOn.Require('UI.Util')
--- @type UI.DropDown
local DropDown = AddOn.Require('UI.DropDown')
--- @type UI.MoreInfo
local MI = AddOn.Require('UI.MoreInfo')
--- @type Models.DateFormat
local DateFormat = AddOn.ImportPackage('Models').DateFormat
local Replication = AddOn.RequireOnUse('Models.Replication.Engine')
--- @type LibDialog
local Dialog = AddOn:GetLibrary("Dialog")
--- @type Models.Player
local Player = AddOn.ImportPackage('Models').Player
--- @type Models.List.Configuration
local Configuration = AddOn.Package('Models.List').Configuration
--- @type Models.List.List
local List = AddOn.Package('Models.List').List
--- @type Models.Dao
local Dao = AddOn.Package('Models').Dao
--- @type Lists
local Lists = AddOn:GetModule("Lists", true)
--- @type ListsDataPlane
local ListsDp = AddOn:GetModule("ListsDataPlane", true)
--- @type LibGuildStorage
local GuildStorage = AddOn:GetLibrary("GuildStorage")

local Tabs = {
	[L["list_configs"]]     = L["list_configs_desc"],
	[L["list_lists"]]       = L["list_lists_desc"],
}

local function CanEditConfiguration(module, configId)
	if not configId or not AddOn.player then return false end
	local config = module:GetService().Configuration:Get(configId)
	return config and config:IsAdminOrOwner() or false
end

local function AlphabeticalOrder(list)
	local order, index = {}, 1
	for v, _ in Util.Tables.OrderedPairs(Util.Tables.Flip(list, function(c) return c.name end)) do
		order[index] = v.id
		index = index + 1
	end
	return order
end

function Lists:LayoutInterface(container)
	container:SetWide(1150)

	container.warning =
		UI:New('Text', container, L["warning_persistence_disabled"])
	        :Point("RIGHT", container.banner, "RIGHT", -5, 0)
	        :Color(0.99216, 0.48627, 0.43137, 0.8)
	        :Right()
	        :FontSize(12)
	        :Shadow(true)
	container.ShowPersistenceWarningIfNeeded = function(self)
		if Dao.ShouldPersist() then
			self.warning:Hide()
		else
			self.warning:Show()
		end
	end

	container.tabs =
		UI:New('Tabs', container, unpack(Util.Tables.Sort(Util.Tables.Keys(Tabs))))
			:Point(0, -36):Size(1150, 580):SetTo(1)
	container.tabs:SetBackdropBorderColor(0, 0, 0, 0)
	container.tabs:SetBackdropColor(0, 0, 0, 0)
	container.tabs:First():SetPoint("TOPLEFT", 0, 20)

	for index, key in ipairs(Util.Tables.Sort(Util.Tables.Keys(Tabs))) do
		container.tabs.tabs[index]:Tooltip(Tabs[key])
	end

	self:LayoutConfigurationTab(container.tabs:Get(1))
	self:LayoutListTab(container.tabs:Get(2))
	container:ShowPersistenceWarningIfNeeded()

	self.interfaceFrame = container
end

-- this is invoked as result of a ModeChanged message
function Lists:OnModeChange(_, mode, flag, enabled)
	-- ignore it unless the flag was persistence mode
	if (flag == C.Modes.Persistence) and self.interfaceFrame then
		self.interfaceFrame:ShowPersistenceWarningIfNeeded()
	end
end

-- this is invoked as result of a ResourceRequestCompleted message
function Lists:OnResourceRequestCompleted(_, resource)
	Logging:Trace("OnResourceRequestCompleted(%s)", tostring(resource))
	local ok,msg = pcall(
		function()
			if Util.Objects.IsInstanceOf(resource, Configuration) and self.configTab then
				self.configTab:Refresh(resource)
			end

			if Util.Objects.IsInstanceOf(resource, List) and self.listTab then
				self.listTab:Refresh()
			end
		end
	)

	if not ok then
		Logging:Error("OnResourceRequestCompleted() : %s", tostring(msg))
	end
end

function Lists:HasUnsavedEdits()
	local alts, priorities = self.configAltsTab, self.listPriorityTab
	return (alts and alts:IsVisible() and alts:HasPendingChanges())
		or (priorities and priorities:IsVisible() and priorities:HasPendingChanges())
		or false
end

-- will refresh any displayed UI element with updated data
function Lists:Refresh()
	local ok, msg = pcall(
		function()
			if self.interfaceFrame then
				if self.configTab then
					self.configTab:Refresh()
				end
				if self.listTab then
					self.listTab:Refresh()
				end
			end
		end
	)

	if not ok then
		Logging:Error("Refresh() : %s", tostring(msg))
	end
end

function Lists:Players(mapFn, ...)
	mapFn = Util.Objects.IsFunction(mapFn) and mapFn or Util.Objects.Noop

	local players = AddOn:Players(true, true, true)
	for _, p in pairs({...}) do
		-- Logging:Trace("Players() : Evaluating %s", tostring(p))
		local player = Player.Resolve(p)
		if player and not players[player:GetShortName()] then
			players[player:GetShortName()] = player
		else
			players[player:GetShortName()] = {}
		end
	end

	return mapFn(players)
end

local ConfigTabs = {
	[L["list_alts"]] = L["list_alts_desc"],
	[L["general"]]   = L["general_desc"],
}

local ConfigActionsMenu

local FullDf = DateFormat:new("mm/dd/yyyy HH:MM:SS")

local function ConfigurationReplicationStatus(lists, configId)
	if not AddOn:ReplicationModeEnabled() then return L["replication_off"] end
	if IsInRaid() or lists:HasActiveConfiguration() then return L["replication_paused_in_raid"] end

	local status = Replication():GetStatus(configId)
	if not status then return L["replication_unavailable"] end
	return status.guildPull and L["replication_checking"] or L["replication_idle"]
end

local function ConfigurationReplicationDetails(lists, configId)
	local service = lists:GetService()
	local checkpoints = service:GetCheckpoints(configId)
	local rows = {
		{L["configuration_id"], configId},
		{L["replication_status"], ConfigurationReplicationStatus(lists, configId)},
		{L["local_checkpoints"], tostring(#checkpoints)},
	}
	if service:GetAutomaticPullPause(configId) then
		table.insert(rows, 3, {L["automatic_guild_pulls"], L["replication_paused_after_recovery"]})
	end
	if checkpoints[1] then
		rows[#rows + 1] = {L["latest_checkpoint"], FullDf:format(checkpoints[1].timestamp)}
	end
	return rows
end

function Lists:LayoutConfigurationTab(tab)
	local module = self

	ConfigActionsMenu = MSA_DropDownMenu_Create(C.DropDowns.ConfigActions, tab)
	MSA_DropDownMenu_Initialize(ConfigActionsMenu, self.ConfigActionsMenuInitializer, "MENU")
	ConfigActionsMenu.module = module

	tab.configList =
		UI:New('ScrollList', tab)
			:Size(230, 540)
			:Point(1, -56)
			:LinePaddingLeft(2)
			:ScrollWidth(12)
			:LineTexture(15, UIUtil.ColorWithAlpha(C.Colors.White, 0.5), UIUtil.ColorWithAlpha(C.Colors.ItemArtifact, 0.6))
			:HideBorders()
	tab.configList.frame.ScrollBar:Size(10,0):Point("TOPRIGHT",0,0):Point("BOTTOMRIGHT",0,0)
	tab.configList.frame.ScrollBar.buttonUp:HideBorders()
	tab.configList.frame.ScrollBar.buttonDown:HideBorders()
	-- invoked when a list item is clicked, where index is the numeric id within the list
	tab.configList.SetListValue = function(self, index, button, ...)
		Logging:Trace("Config(Tab).ConfigList.SetListValue(%d)", index)
		self:GetParent():Update()
		self.List[index]:SetScript(
			"OnMouseDown",
			function(self, button)
				if Util.Strings.Equal(C.Buttons.Right, button) then
					Logging:Trace("Config(Tab).ConfigList.OnMouseDown(%s)", tostring(index))
					ConfigActionsMenu.entry = tab.configList:Selected()
					DropDown.ToggleMenu(1, ConfigActionsMenu, self, 100)
				end
			end
		)
	end

	local configs = module:GetService():Configurations()
	tab.configList:SetList(configs, AlphabeticalOrder(configs))

	-- returns the currently selected configuration
	--- @return Models.List.Configuration
	local function SelectedConfiguration()
		Logging:Trace("SelectedConfiguration()")
		return tab.configList:Selected()
	end

	local tabBar = Theme.Fill(tab, "BACKGROUND", Theme.Surface)
	tabBar:SetPoint("TOPLEFT", tab.configList, "TOPLEFT", 0, 20)
	tabBar:SetPoint("BOTTOMRIGHT", tab, "TOPRIGHT", -2, -56)

	-- vertical lines on right side of list
	UI:New('DecorationLine', tab)
	  :Point("TOPLEFT", tab.configList,"TOPRIGHT", -1, 1)
	  :Point("BOTTOMLEFT",tab:GetParent(),"BOTTOM",0,-18)
	  :Size(1,0)


	MI.EmbedWidgets(self:GetName() .. "_Configuration", tab, function(frame, config)
		self:UpdateMoreInfo(frame, config or SelectedConfiguration())
	end)
	tab.moreInfoBtn:SetPoint("TOPRIGHT", tab, "TOPRIGHT", -15, -30)

	local detailsElapsed = 0
	tab.moreInfo:HookScript("OnUpdate", function(tip, elapsed)
		detailsElapsed = detailsElapsed + elapsed
		if detailsElapsed < 1 then return end
		detailsElapsed = 0
		local config = SelectedConfiguration()
		if config and not Util.Tables.Equals(tip.replicationDetails, ConfigurationReplicationDetails(module, config.id), true) then
			MI.Update(tab, config)
		end
	end)

	-- delete configuration
	tab.delete =
		UI:New('ButtonClose', tab)
	        :Point("TOPRIGHT", tab.configList, "TOPRIGHT", -5, 20)
			:Tooltip(L["delete"])
			:OnClick(
				function(...)
					module.OnDeleteConfigurationClick(SelectedConfiguration())
				end
			)
	-- add configuration
	tab.add =
		UI:New('ButtonPlus', tab)
			:Point("TOPRIGHT", tab.delete, "TOPRIGHT", -25, 0)
			:Tooltip(L["add"])
			:OnClick(
				function(...)
					-- create and persist new configuration
					local config = module:GetService().Configuration:Create()
					tab.configList:Add(config)
					module:GetService():AddConfiguration(config)
					-- select it in the list
					tab.configList:SetToLast()
					-- update fields to reflect the selected configuration
					tab:Update()
				end
			)

	-- various tabs related to a configuration list
	tab.configSettings = UI:New('Tabs', tab, unpack(Util.Tables.Sort(Util.Tables.Keys(ConfigTabs)))):Point(230, -56):Size(840, 530):SetTo(1)
	tab.configSettings:SetBackdropBorderColor(0, 0, 0, 0)
	tab.configSettings:SetBackdropColor(0, 0, 0, 0)
	tab.configSettings:First():SetPoint("TOPLEFT", 0, 20)
	tab.configSettings:SetTo(2)

	for index, key in ipairs(Util.Tables.Sort(Util.Tables.Keys(ConfigTabs))) do
		tab.configSettings.tabs[index]:Tooltip(ConfigTabs[key])
	end

	tab.SetButtonsEnabled = function(self, config)
		local enabled = config and config:IsOwner()
		self.delete:SetEnabled(enabled)
	end

	tab.Update = function(self)
		local config = SelectedConfiguration()
		MI.Update(tab, config)
		self:SetButtonsEnabled(config)

		for _, childTab in self.configSettings:IterateTabs() do
			if childTab.Update then
				childTab:Update()
			end
		end
	end

	tab.Refresh = function(self, config)
		Logging:Trace("Lists.ConfigurationTab:Refresh()")
		local cs = module:GetService():Configurations()
		self.configList:SetList(cs, AlphabeticalOrder(cs))
		self:ConfigurationUpdated(nil, {entity=config})
	end

	-- handles updates to configuration, both via UI and external sources
	tab.ConfigurationUpdated = function(self, _, detail)
		--Logging:Debug("ConfigurationUpdated() : %s", Util.Objects.ToString(detail))

		local config = detail.entity
		if config then
			--Logging:Debug("ConfigurationUpdated() : Resolving %s [%s]", tostring(config), tostring(config.id))
			self.configList:Set(config, function(item) return Util.Strings.Equal(config.id, item.id) end)
		end

		self:Update()
	end

	-- register for callback when configuration is updated
	self.listsService:RegisterCallbacks(tab, {
		[Configuration] = {
			[Dao.Events.EntityUpdated] = function(...)
				tab:ConfigurationUpdated(...)
			end,
		}
	})

	self:LayoutConfigAltsTab(
		tab.configSettings:GetByName(L["list_alts"]),
		SelectedConfiguration
	)

	self:LayoutConfigGeneralTab(
		tab.configSettings:GetByName(L["general"]),
		SelectedConfiguration
	)

	tab:Update()
	self.configTab = tab
end

function Lists.OnDeleteConfigurationClick(config)
	Dialog:Spawn(C.Popups.ConfirmDeleteListConfig, config)
end

function Lists.DeleteConfigurationOnShow(frame, config)
	UIUtil.DecoratePopup(frame)
	frame.text:SetText(format(L['confirm_delete_entry'], UIUtil.ColoredDecorator(C.Colors.ItemArtifact):decorate(config.name)))
end

function Lists:DeleteConfigurationOnClickYes(_, config)
	-- need to remove the associated lists as well
	local lists = self:GetService().List:GetAll(
		function(list)
			return list.configId == config.id
		end
	)
	if lists then
		for _, list in pairs(lists) do
			self:GetService().List:Remove(list)
		end
	end
	self:GetService().Configuration:Remove(config)
	local configList = self.configTab.configList
	local selected = configList:Selected()
	local function IndexOf(id)
		return (Util.Tables.FindFn(configList:GetList(), function(entry) return entry.id == id end))
	end
	local index = IndexOf(config.id)
	if index then configList:Remove(index) end
	configList:SetTo(selected and IndexOf(selected.id))
	self.configTab:Update()
end

function Lists:ExportFrame()
	if not self.exportFrame then
		local f = UI:Popup(UIParent, 'ExportConfigurationOrList', self:GetName(), L['frame_export_config_or_list'], 550, 450, true)
		f.name = UI:New('Text', f.content):Size(200,15):Point("LEFT", f.banner, "LEFT", 20, 0)

		local detail =
			UI:NewNamed('MultiLineEditBox', f.content, 'ExportDetail')
				:Point("CENTER", f.content, "CENTER", 0, 0)
				:Point("TOPLEFT", f.banner, "BOTTOMLEFT", 15, -15)
				:Size(f:GetWidth() - 25, f:GetHeight() - 75)
		f.detail = detail

		self.exportFrame = f
	end

	return self.exportFrame
end

--- @param config Models.List.Configuration
function Lists:ExportConfig(config)
	Logging:Debug("ExportList(%s)", tostring(config))
	local exportFrame = self:ExportFrame()
	if not exportFrame:IsVisible() then
		exportFrame.name:SetText(config.name)
		exportFrame.detail:SetText("")

		local csv = self:GetService():ToCsv(config)
		for _, line in pairs(csv) do
			exportFrame.detail:Append(Util.Strings.Join(',', unpack(line)) .. '\n')
		end
		exportFrame:Show()
		exportFrame.detail:SetFocus()
		exportFrame.detail:HighlightText()
	end
end

local PlayerWidth, PlayerHeight, MaxAlts, AltWidthReduction = 125, 15, 3, 15
local EditDragType = {
	Within = 1, -- within existing values (reorder)
	Into   = 2, -- new addition to existing values (insert)
}

function Lists:RefreshAvailablePlayers(filter)
	for _, tab in pairs({self.configAltsTab, self.listPriorityTab}) do
		if tab[filter] and tab:IsVisible() then
			tab:UpdateAvailablePlayers()
		end
	end
end

local PlayerRowsPerWheelStep = 5

local function SetupPlayerRoster(scroll, displayRows, createEdit)
	local players, edits = {}, {}

	local function OnMouseWheel(_, delta)
		scroll:ScrollBy(-delta * PlayerRowsPerWheelStep)
	end

	-- Keep wheel input active in the gaps between roster rows and beside the scrollbar.
	local wheelArea = CreateFrame("Frame", nil, scroll:GetParent())
	wheelArea:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT")
	wheelArea:SetScript("OnMouseWheel", OnMouseWheel)
	wheelArea:Hide()

	local function Render()
		local count = min(displayRows, #players)
		local offset = min(floor(scroll:GetValue() + 0.5), #players - count)
		for index = 1, count do
			local edit = edits[index]
			if not edit then
				local x, y
				edit, x, y = createEdit(index)
				if index == 1 then wheelArea:SetPoint("TOPLEFT", x, y) end
				edit:SetScript("OnMouseWheel", OnMouseWheel)
				edits[index] = edit
			end

			local player = players[index + offset]
			edit.player, edit.guid = player, player.guid
			edit:SetText(player:GetAmbiguatedName())
			edit:SetCursorPosition(1)
			edit:Show()
		end

		for index = count + 1, #edits do
			edits[index]:Hide()
		end
	end

	scroll:Hide()
	scroll.slider:SetValueStep(1)
	scroll:SetScript("OnMouseWheel", OnMouseWheel)
	scroll:OnChange(function()
		scroll:UpdateButtons()
		Render()
	end)

	return function(available)
		players = available
		local overflow = max(0, #players - displayRows)
		scroll:SetMinMaxValues(0, overflow)
		scroll:SetShown(overflow > 0)
		wheelArea:SetShown(overflow > 0)
		Render()
	end
end

local ConfigAltsActionMenu

--- @param tab Frame
function Lists:LayoutConfigAltsTab(tab, configSupplier)
	local module = self

	local function EditableConfiguration()
		local config = configSupplier()
		if config and CanEditConfiguration(module, config.id) then return config end
	end

	ConfigAltsActionMenu = MSA_DropDownMenu_Create(C.DropDowns.ConfigAltActions, tab)
	MSA_DropDownMenu_Initialize(ConfigAltsActionMenu, self.ConfigAltsMenuInitializer, "MENU")

	-- minor positioning and size tweaks
	tab:SetPoint("TOPLEFT", 15, -10)

	local rowsPerColumn, columns =
		ceil(tab:GetHeight()/(PlayerHeight + 6)), min(5, floor(tab:GetWidth()/(PlayerWidth + 25)))

	-- need main + max alts grouped together, don't overflow into next column
	rowsPerColumn = rowsPerColumn - (rowsPerColumn % (MaxAlts + 1))

	local function PriorityCoord(self, xAdjust, yAdjust)
		xAdjust = Util.Objects.IsNumber(xAdjust) and xAdjust or 0
		yAdjust = Util.Objects.IsNumber(yAdjust) and yAdjust or 0
		local column = floor((self.index - 1) / rowsPerColumn)
		local row = ((self.index -1) % rowsPerColumn)

		-- shift to right
		if not self.isMain then
			xAdjust = xAdjust + AltWidthReduction
		end

		return (10 + (column * (PlayerWidth + 15))) + xAdjust, (-20 - (row  * 22)) + yAdjust
	end

	local function EditOnDragStart(self)
		if self:IsMovable() and EditableConfiguration() then
			Logging:Trace("EditOnDragStart[alts]() : %s / %s", tostring(self:GetText()), tostring(self.guid))
			-- capture the original position
			_, _, _, self.x, self.y = self:GetPoint()
			self:StartMoving()
		end
	end

	local function EditOnDragStop(self, dragType)
		Logging:Trace("EditOnDragStop()[alt] : %s / %s", tostring(self:GetText()), tostring(self.guid))

		local originalX, originalY = self.x, self.y
		if not (originalX and originalY) then return end
		self.x, self.y = nil, nil
		self:StopMovingOrSizing()
		if not EditableConfiguration() then
			self:NewPoint("TOPLEFT", originalX, originalY)
			self:ClearFocus()
			return
		end

		local function SetText(edit, text, guid)
			Logging:Trace("SetText()[alt] : %s / %s", tostring(text), tostring(guid))
			edit:Set(text, guid)
		end

		local function SwapText(from, to)
			local textFrom, textTo = from:GetText(), to:GetText()
			SetText(to, textFrom, from.guid)
			SetText(from, textTo, to.guid)
		end

		local x, y
		for i = 1, #tab.altEdits do
			local target = tab.altEdits[i]
			if target:IsMouseOver() and target ~= self then
				if dragType == EditDragType.Within then
					SwapText(self, target)
					x, y = PriorityCoord(self)
				elseif dragType == EditDragType.Into then
					SetText(target, self:GetText(), self.guid)
					x, y = originalX, originalY
				end
				break
			end
		end

		-- not  match, send it back to where it came from
		if not (x and y) then
			x, y = originalX, originalY
		end

		self:NewPoint("TOPLEFT", x, y)
		self:ClearFocus()
	end


	-- the implementation of this function is garbage
	local function EditOnChange(self, isPlayer, userInput)
		local playerName, priorValue, isMain, index =
			self:GetText(), self.priorValue, self.isMain, self.index

		if Util.Objects.IsEmpty(playerName) then playerName = nil end
		if Util.Objects.IsEmpty(priorValue) then priorValue = nil end

		Logging:Trace(
			"EditOnChange(%s, %d, %s, %s)[alt] : %s / %s",
			tostring(isPlayer), index, tostring(isMain), tostring(userInput),
			tostring(playerName), tostring(priorValue)
		)

		if playerName then
			local color = UIUtil.GetPlayerClassColor(playerName)
			if Util.Objects.IsFunction(color.GetRGBA) then
				self:SetTextColor(color:GetRGBA())
			else
				self:SetTextColor(unpack(color))
			end
		end

		if isPlayer then
			-- clear the cache of processed players
			Util.Tables.Wipe(self:GetParent().playersCache)

			if isMain then
				-- if the main was removed, the alts have no meaning - wipe them
				if not playerName and priorValue then
					Logging:Trace("EditOnChange()[alt] : %s (previous) cleared", tostring(priorValue))
					for i = index + 1, index + MaxAlts do
						self:GetParent().altEdits[i]:Reset()
					end
				end
			end

			if tab:HasPendingChanges() then
				tab.warning:Show()
			else
				tab.warning:Hide()
			end

			tab:UpdateAvailablePlayers()
		end
	end

	-- yuck, yuck, yuck
	local rt = tab:GetParent():GetParent():GetParent():GetParent().banner
	tab.warning =
		UI:New('Text', tab, L["warning_unsaved_changes"])
	        :Point("TOPRIGHT", rt, "TOPRIGHT", 0, 17)
	        :Color(0.99216, 0.48627, 0.43137, 0.8)
	        :Right()
	        :FontSize(12)
	        :Shadow(true)
	tab.warning:Hide()

	tab.altEdits = {}
	for index = 1, (columns * rowsPerColumn) do
		local isMain = ((index) % (MaxAlts + 1)) == 1

		local altEdit =
			UI:New('EditBox', tab)
				:Size(PlayerWidth - (isMain and 0 or AltWidthReduction), PlayerHeight)
		        :AddXButton()
				:OnChange(function(self, userInput) EditOnChange(self, true, userInput) end)

		tab.altEdits[index] = altEdit
		altEdit.index = index
		altEdit.isMain = isMain
		altEdit:BackgroundText(altEdit.isMain and "Main" or "Alt")
		altEdit.xButton:Hide()
		altEdit.xButton:SetScript(
			"OnClick",
			function(self)
				if EditableConfiguration() then self:GetParent():Set(nil) end
			end
		)
		altEdit.Reset = function(self)
			local otcFn = self:GetScript("OnTextChanged")
			self:OnChange(nil)
			self:Set(nil)
			self:OnChange(otcFn)
			self.priorValue = nil
			self.guid = nil
		end
		altEdit.Set = function(self, text, guid)
			Logging:Trace("Set()[alt] : %s / %s", tostring(text), tostring(guid))
			self.priorValue = self:GetText()
			self:SetText(text or "")
			self.guid = guid

			if Util.Objects.IsEmpty(text) then
				self:BackgroundText(self.isMain and "Main" or "Alt")
				self.xButton:Hide()
			else
				self:BackgroundText(nil)
				-- bind this to whether edit is movable
				-- if not movable, then set to inactive due to permissions
				if self:IsMovable() then self.xButton:Show() end
			end
			self:SetCursorPosition(1)
		end
		altEdit.SetActive = function(self, active)
			self:SetMovable(active)
			if active then
				self:RegisterForDrag("LeftButton")
			else
				self:RegisterForDrag()
			end
			self:SetScript("OnDragStart", active and EditOnDragStart or nil)
			self:SetScript("OnDragStop", active and function(e) EditOnDragStop(e, EditDragType.Within) end or nil)
			if active then self.xButton:Show() else self.xButton:Hide() end
		end

		altEdit:SetScript("OnMouseDown",
			function(self, button)
				if Util.Strings.Equal(C.Buttons.Right, button) and EditableConfiguration() then
					ConfigAltsActionMenu.module = module
					DropDown.ToggleMenu(1, ConfigAltsActionMenu, self)
				end
			end
		)

		altEdit:SetEnabled(false)
		altEdit:Point("TOPLEFT", PriorityCoord(altEdit))
		altEdit:SetActive(true)
	end


	tab.playersScroll =
		UI:New('ScrollBar', tab)
			:Point("TOP", PriorityCoord(tab.altEdits[1], 0, -(PlayerHeight * 1.5)))
			:Point("BOTTOM", 0, ((columns - 1.8) * PlayerHeight) - PlayerHeight)
			:Point("RIGHT", tab, 20, 0)
			:Size(12,558)
			:SetMinMaxValues(0,1)
			:SetValue(0)
			:SetObey(true)

	local setAvailablePlayers = SetupPlayerRoster(tab.playersScroll, rowsPerColumn - 3, function(index)
		local playerEdit =
			UI:New('EditBox', tab)
				:Size(PlayerWidth, PlayerHeight)
				:OnChange(function(self, userInput) EditOnChange(self, false, userInput) end)
		playerEdit.index = index
		local x, y = PriorityCoord(playerEdit, 5.5 * PlayerWidth, -PlayerHeight * 1.5)
		playerEdit:Point("TOPLEFT", x, y)

		playerEdit:SetEnabled(false)
		playerEdit:SetMovable(true)
		playerEdit:RegisterForDrag("LeftButton")
		playerEdit:SetScript("OnDragStart", EditOnDragStart)
		playerEdit:SetScript("OnDragStop", function(self) EditOnDragStop(self, EditDragType.Into) end)
		return playerEdit, x, y
	end)

	tab.playersInGuild =
		UI:New('Checkbox', tab, L["guild"], false)
			:Point("TOPLEFT", PriorityCoord(tab.altEdits[1], (columns + 0.6) * PlayerWidth))
			:OnClick(
				function(self)
					self:GetParent().includeGuild = self:GetChecked()
					self:GetParent():UpdateAvailablePlayers()
				end
			)
	tab.playersInGuild:SetSize(14, 14)

	tab.playersInRaid =
		UI:New('Checkbox', tab, L["raid"], false)
			:Point("LEFT", tab.playersInGuild, "RIGHT", 40, 0)
			:OnClick(
				function(self)
					self:GetParent().includeRaid = self:GetChecked()
					self:GetParent():UpdateAvailablePlayers()
				end
			)
	tab.playersInRaid:SetSize(14, 14)

	tab.HasPendingChanges = function(self)
		local config, changes = configSupplier(), false
		if config then
			changes = not Util.Tables.Equals(config:GetAlternates(), self:ProcessPlayers(), true)
		end

		Logging:Trace("HasPendingChanges(%s)[alt]", tostring(changes))
		return changes
	end

	tab.playersCache = {}
	tab.ProcessPlayers = Util.Memoize.Memoize(
		function(self)
			Logging:Trace("ProcessPlayers()[alt]")

			local players = {}
			-- iterate through main indexes
			for mainIndex = 1, (columns * rowsPerColumn), (MaxAlts + 1) do
				local mainName, mainGuid = self.altEdits[mainIndex]:GetText(), self.altEdits[mainIndex].guid
				Logging:Trace("ProcessPlayers(%d)[alt] : %s => %s", mainIndex, tostring(mainGuid), tostring(mainName))

				if Util.Objects.IsSet(mainName) and Util.Objects.IsSet(mainGuid) then
					local main, alts = Player:Get(mainGuid), {}
					for altIndex = mainIndex + 1, (mainIndex + MaxAlts) do
						local altName, altGuid = self.altEdits[altIndex]:GetText(), self.altEdits[altIndex].guid
						Logging:Trace("ProcessPlayers(%d)[alt] : %s => %s", altIndex, tostring(altGuid), tostring(altName))
						if Util.Objects.IsSet(altName) and Util.Objects.IsSet(altGuid) then
							local alt = Player:Get(altGuid)
							if alt then
								Util.Tables.Push(alts, alt)
							end
						end
					end

					if Util.Tables.Count(alts) > 0 then
						Util.Tables.Sort(alts, function(p1, p2) return p1.guid < p2.guid end)
						players[main.guid] = alts
						players = Util.Tables.Sort2(players, false)
					end
				end
			end

			--Logging:Trace("ProcessPlayers(RESULT)[alt] : %s", Util.Objects.ToString(players))

			return players
		end,
		tab.playersCache
	)

	tab.UpdatePlayers = function(self)
		local config = configSupplier()
		Logging:Trace("UpdatePlayers(%s)[alt]", config and config.id or 'nil')

		if config then
			local mappings = config:GetAlternates()
			local mains = Util.Tables.Sort(Util.Tables.Keys(mappings), function(m1, m2) return m1 < m2 end)
			local mainCount = Util.Tables.Count(mains)
			Logging:Trace("UpdatePlayers(%s)[alt] : Count(%d)", config and config.id or 'nil', mainCount)

			local editIndex = 1
			for _, mainGuid in pairs(mains) do
				-- reset it so potential change to previous value still fires the OnTextChanged event
				self.altEdits[editIndex]:Reset()
				local main = Player.Resolve(mainGuid) or Player.Unknown(mainGuid)
				Logging:Trace("UpdatePlayers(%s)[alt] : %s => %s ", config.id, tostring(mainGuid), tostring(main:GetAmbiguatedName()))
				self.altEdits[editIndex]:Set(main:GetAmbiguatedName(), mainGuid)

				local altCount = Util.Tables.Count(mappings[mainGuid])
				for _, alt in pairs(mappings[mainGuid]) do
					editIndex = editIndex + 1
					self.altEdits[editIndex]:Reset()
					self.altEdits[editIndex]:Set(alt:GetAmbiguatedName(), alt.guid)
				end

				for _ = altCount, MaxAlts do
					editIndex = editIndex + 1
					self.altEdits[editIndex]:Reset()
				end
			end

			for index = editIndex, #self.altEdits do
				self.altEdits[index]:Set(nil)
			end

			self:ProcessPlayers()
		end
	end

	tab.SavePlayers = function(self)
		Logging:Trace("SavePlayers()[alt]")
		--- @type Models.List.Configuration
		local config = EditableConfiguration()
		if config and self:HasPendingChanges() then
			-- clear out any current alt mappings, they will be re-created on save
			-- technically, should be able to determine the delta and only update those
			-- but this is "easier"
			config:ResetAlternates()

			for main, alts in pairs(self:ProcessPlayers()) do
				local compacted = Util.Tables.Compact(alts)
				config:SetAlternates(Player.Resolve(main), unpack(compacted))
			end
			module:GetService().Configuration:Update(config, "alts")
			self:UpdatePlayers()
		end
	end

	tab.UpdateAvailablePlayers = function(self)
		--- @type  table<string, Models.Player>
		local allPlayers = AddOn:Players(self.includeRaid, self.includeGuild, true)
		local players = self:ProcessPlayers()
		local allAlts = Util.Tables.Flatten(Util.Tables.Values(players))
		Logging:Trace(
			"UpdateAvailablePlayers()[alt] : all(%d) alts(%d)",
			function() return Util.Tables.Count(allPlayers) end,
			function() return Util.Tables.Count(allAlts) end
		)

		--Logging:Trace("UpdateAvailablePlayers()[alt] : players=%s", Util.Objects.ToString(players))
		Logging:Trace("UpdateAvailablePlayers()[alt] : allAlts=%s", Util.Objects.ToString(allAlts))

		local available =
			Util(allPlayers)
				:CopyFilter(
					function(player)
						-- include player as an available option should they not already be on the players list and they are not in set of alts
						local retain = not Util.Tables.ContainsKey(players, player.guid) and not Util.Tables.ContainsValue(allAlts, player)
						Logging:Trace("UpdateAvailablePlayers()[alt] : %s (retain=%s)", tostring(player), tostring(retain))
						return retain
					end)
				:Sort(function(p1, p2) return p1:GetName() < p2:GetName() end)()
		setAvailablePlayers(available)
	end

	tab.SetFieldsEnabled = function(self, config)
		local enabled = config and config:IsAdminOrOwner() or false
		self.playersInGuild:SetEnabled(enabled)
		self.playersInRaid:SetEnabled(enabled)

		for index = 1, #self.altEdits do
			self.altEdits[index]:SetActive(enabled)
		end
	end

	tab.Update = function(self)
		Logging:Trace("Config.Alts(Tab).Update(%s)", tostring(self:IsVisible()))
		if self:IsVisible() then
			self:SetFieldsEnabled(configSupplier())
			self:UpdatePlayers()
			self:UpdateAvailablePlayers()
		end
	end

	tab:SetScript("OnShow", function(self) self:Update() end)

	self.configAltsTab = tab
end

function Lists:LayoutConfigGeneralTab(tab, configSupplier)
	local module, configList = self, tab:GetParent():GetParent().configList

	tab.name =
		UI:New('EditBox', tab)
		  :Size(425,20)
		  :Point("TOPLEFT", tab, "TOPLEFT", 15, -15)
		  :Tooltip(L["name"], L["list_config_name_desc"])
		  :OnChange(
			Util.Functions.Debounce(
				function(self, userInput)
					Logging:Trace("Configuration[Name].OnChange(%s)", tostring(userInput))
					local config = userInput and configSupplier()
					if config then
						config.name = self:GetText()
						module:GetService().Configuration:Update(config, 'name')
						configList:Update()
					end
				end, -- function
				1, -- seconds
				true -- leading
			)
		)

	tab.default =
		UI:New('Checkbox', tab, L["default"])
	        :Point("LEFT", tab.name, "RIGHT", 15, 0)
	        :Tooltip(L["list_config_default_desc"])
	        :Size(14,14):AddColorState()
	        :OnClick(
				function(self)
					local config = configSupplier()
					if config then
						Logging:Trace("Config.Default.OnClick(%s) : %s", tostring(config.id), tostring(self:GetChecked()))
						-- this will mutate the configurations (only one default permitted)
						-- so set the list to the returned list
						configList:SetList(
							module:GetService():ToggleDefaultConfiguration(config.id, self:GetChecked())
						)
					end
				end
			)

	tab.status =
		UI:New('Dropdown', tab)
		  :Size(175)
		  :Point("TOPLEFT", tab.name, "BOTTOMLEFT", 0, -10)
		  :Tooltip(L["status"], L["list_config_status_desc"])
		  :MaxLines(3)
		  :SetList(Util.Tables.Flip(Configuration.Status))
		  :SetClickHandler(
				function(_, _, item)
					local config = configSupplier()
					--Logging:Trace("Config.Status.OnClick(%s) : %s", tostring(config.id), Util.Objects.ToString(item))
					config.status = item.key
					module:GetService().Configuration:Update(config, "status")
					return true
				end
			)

	tab.owner =
		UI:New('Dropdown', tab)
		  :SetWidth(175)
		  :Point("TOPRIGHT", tab.name, "BOTTOMRIGHT", 0, -10)
		  :Tooltip(L["owner"], L["list_config_owner_desc"])
		  :MaxLines(10)
		  :SetTextDecorator(
				function(item)
					return UIUtil.PlayerClassColorDecorator(item.value):decorate(item.value)
				end
			)
		  :SetClickHandler(
			function(_, _, item)
				local config = configSupplier()
				--Logging:Trace("Config.Owner.OnClick(%s) : %s", tostring(config.id), Util.Objects.ToString(item))
				config:SetOwner(item.value)
				module:GetService().Configuration:Update(config, "permissions")
				return true
			end
		)

	tab.owner.Refresh = function(self)
		local config = configSupplier()
		local owner = config:GetOwner()
		local players =
			module:Players(
				function(t) return Util.Tables.Sort(Util.Tables.Keys(t)) end,
				owner
			)
		self:SetList(players)
		if owner then
			self:SetViaValue(owner:GetShortName())
		end
	end

	-- admin selection start
	tab.admins =
		UI:New('DualListbox', tab)
			:Point("TOPLEFT", tab.status, "BOTTOMLEFT", 0, -10)
		    :Point("TOPRIGHT", tab.name, "BOTTOMRIGHT", 0, -10)
		    :Height(210)
		    :AvailableTooltip(L["available"], L["list_config_administrators_avail_desc"])
		    :SelectedTooltip(L["administrators"], L["list_config_administrators_desc"])
		    :LineTextFormatter(
				function(player)
					return UIUtil.ClassColorDecorator(player.class):decorate(player:GetShortName())
				end
			)
			:OptionsSupplier(
				function()
					local config = configSupplier()
					local owner, admins = config:GetOwner(), config:GetAdministrators()
					Logging:Trace("Config.Admins(OptionsSupplier) : id=%s owner=%s", tostring(config.id), tostring(owner))
					local available =
						module:Players(
							function(t)
								if owner then Util.Tables.Remove(t, owner:GetShortName()) end
								t = Util.Tables.Filter(t, function(p) return not Util.Tables.ContainsValue(admins, p) end)
								return t
							end
						)

					-- available = Util.Tables.Filter(available, function(p) return not Util.Tables.ContainsValue(admins, p) end)
					return available, Util.Tables.Sort(admins)
				end
			)
			:OnSelectedChanged(
				function(player, added)
					Logging:Trace("Config.Admins(OnSelectedChanged) : %s, %s", tostring(player), tostring(added))
					local config = configSupplier()
					if added then
						config:GrantPermissions(player, Configuration.Permissions.Admin)
					else
						config:RevokePermissions(player, Configuration.Permissions.Admin)
					end
					module:GetService().Configuration:Update(config, "permissions")
				end
			)

	--- @param self any
	--- @param config Models.List.Configuration
	tab.SetFieldsEnabled = function(self, config)
		-- admins can only modify the list associated with the configuration, not the configuration itself
		local enabled = config and config:IsOwner()
		self.name:SetEnabled(enabled)
		self.default:SetEnabled(enabled)
		self.status:SetEnabled(enabled)
		self.owner:SetEnabled(enabled)
		self.admins:SetEnabled(enabled)
	end

	-- will be invoked when a list is selected
	tab.Update = function(self)
		local config = configSupplier()
		self:SetFieldsEnabled(config)

		if config then
			self.name:Text(config.name)
			self.default:SetChecked(config.default)
			self.status:SetViaKey(config.status)
			self.owner:Refresh()
			self.admins:Refresh()
		else
			self.name:Text("")
			self.default:SetChecked(false)
			self.status:ClearValue()
			self.owner:ClearValue()
			self.owner:SetList({})
			self.admins:Options({}, {})
		end
	end

	tab:SetFieldsEnabled()

	self.configGeneralTab = tab
end

local ListTabs = {
	[L["priority"]]        = L["list_list_priority_desc"],
	[L["priority_active"]] = L["list_list_priority_raid_desc"],
	[L["equipment"]]       = L["list_list_equipment_desc"],
}

local ListActionsMenu

function Lists:LayoutListTab(tab)
	local module = self

	ListActionsMenu = MSA_DropDownMenu_Create(C.DropDowns.ListActions, tab)
	MSA_DropDownMenu_Initialize(ListActionsMenu, self.ListActionsMenuInitializer, "MENU")
	ListActionsMenu.module = module

	tab.lists =
		UI:New('ScrollList', tab)
			:Size(230, 540)
			:Point(1, -46)
			:LinePaddingLeft(2)
			:ScrollWidth(12)
			:LineTexture(15, UIUtil.ColorWithAlpha(C.Colors.White, 0.5), UIUtil.ColorWithAlpha(C.Colors.ItemArtifact, 0.6))
			:LineTextFormatter(function(list) return list.name end)
		    :HideBorders()
	tab.lists.frame.ScrollBar:Size(10,0):Point("TOPRIGHT",0,0):Point("BOTTOMRIGHT",0,0)
	tab.lists.frame.ScrollBar.buttonUp:HideBorders()
	tab.lists.frame.ScrollBar.buttonDown:HideBorders()
	-- invoked when a list item is clicked, where index is the numeric id within the list
	tab.lists.SetListValue = function(self, index,...)
		Logging:Trace("List(Tab).Lists.SetListValue(%d)", index)
		self:GetParent():Update()
		module.bulkManageFrame:Update()
		self.List[index]:SetScript(
			"OnMouseDown",
			function(self, button)
				if Util.Strings.Equal(C.Buttons.Right, button) then
					Logging:Trace("List(Tab).List.OnMouseDown(%s)", tostring(index))
					ListActionsMenu.entry = tab.lists:Selected()
					DropDown.ToggleMenu(1, ListActionsMenu, self, 100)
				end
			end
		)
	end

	local listControls = Theme.Fill(tab, "BACKGROUND", Theme.Surface)
	listControls:SetPoint("TOPLEFT", tab.lists, "TOPLEFT", 0, 30)
	listControls:SetPoint("BOTTOMRIGHT", tab.lists, "TOPRIGHT", 0, 0)

	--- @return Models.List.Configuration
	local function SelectedConfiguration()
		local values = tab.config:Selected()
		local config = #values == 1 and values[1].value or nil
		return config
	end

	--- @return Models.List.List
	local function SelectedList()
		return tab.lists:Selected()
	end

	local function LoadLists(config, selectedId)
		local entries = config and module:GetService():Lists(config.id) or {}
		local order = AlphabeticalOrder(entries)
		tab.lists:SetList(entries, order)
		tab.lists:SetTo(selectedId and Util.Tables.Find(order, selectedId))
		tab:Update()
		module.bulkManageFrame:Update()
	end

	tab.delete =
		UI:New('ButtonClose', tab)
			:Point("TOPRIGHT", tab.lists, "TOPRIGHT", -5, 25)
			:Tooltip(L["delete"])
			:OnClick(
				function(...)
					module.OnDeleteListClick(SelectedList())
				end
			)

	tab.add =
		UI:New('ButtonPlus', tab)
			:Point("TOPRIGHT", tab.delete, "TOPRIGHT", -25, 0)
			:Tooltip(L["add"])
			:OnClick(
				function(...)
					local config = SelectedConfiguration()
					local list = module:GetService().List:Create(config.id)
					tab.lists:Add(list)
					module:GetService():AddList(list)
					-- select it in the list
					tab.lists:SetToLast()
					-- update fields to reflect the selected list
					tab:Update()
				end
			)

	-- vertical line separating list from tabs
	UI:New('DecorationLine', tab)
	  :Point("TOPLEFT", tab.lists,"TOPRIGHT", -1, 1)
	  :Point("BOTTOMLEFT",tab:GetParent(),"BOTTOM",0,-18)
	  :Size(1,0)

	tab.config =
		UI:New('Dropdown', tab)
			:SetWidth(170)
		    :Point("TOPLEFT", tab.lists, 5, 25)
		    :MaxLines(10)
			:SetTextDecorator(function(item) return item.value.name end)
			:Tooltip(L["configuration"], L["list_config_dd_desc"])
			:OnShow(
				function(self)
					local configs = module:GetService():Configurations()
					self:SetList(configs, AlphabeticalOrder(configs))
				end, false
			)
			:OnValueChanged(
				function(item)
					local config = item.value
					Logging:Trace("List.Config.OnValueChanged(%s)", tostring(config.id))
					LoadLists(config)
					return true
				end
			)

	-- todo : fix text to front
	tab.name =
		UI:New('EditBox', tab)
		    :Size(425,20)
		    :Point("LEFT", tab.delete, "RIGHT", 15, 2)
		    :Tooltip(L["name"], L["list_list_name_desc"])
			:OnChange(
				Util.Functions.Debounce(
						function(self, userInput)
							Logging:Trace("List[Name].OnChange(%s)", tostring(userInput))
							if userInput then
								local list = SelectedList()
								list.name = self:GetText()
								module:GetService().List:Update(list, 'name')
								tab.lists:Update()
							end
						end, -- function
						1, -- seconds
						true -- leading
				)
			)

	--- @param self any
	--- @param config Models.List.Configuration
	tab.SetButtonsEnabled = function(self, config)
		local enabled = config and config:IsAdminOrOwner()
		self.add:SetEnabled(enabled)
		self.delete:SetEnabled(enabled)
	end

	--- @param self any
	--- @param config Models.List.Configuration
	--- @param list Models.List.List
	tab.SetFieldsEnabled = function(self, config, list)
		local enabled = (list and config) and config:IsAdminOrOwner()
		self.name:SetEnabled(enabled)
	end

	tab.Update = function(self)
		local config, list = SelectedConfiguration(), SelectedList()
		Logging:Trace("List(Tab).Update() : %s - %s", tostring(config and config.id or nil), tostring(list and list.id or nil))
		self:SetFieldsEnabled(config, list)
		self:SetButtonsEnabled(config)

		if list then
			self.name:Text(list.name)
		else
			self.name:Text(nil)
		end

		MI.Update(tab, list)

		-- iterate any child tabs and update their fields
		for _, childTab in self.listSettings:IterateTabs() do
			if childTab.Update then
				childTab:Update()
			end
		end
	end

	tab.Refresh = function(self)
		Logging:Trace("Lists.ListsTab:Refresh()")
		local selected = SelectedList()
		local configs = module:GetService():Configurations()
		self.config:SetList(configs, AlphabeticalOrder(configs))
		local config = SelectedConfiguration()
		if config then
			self.config:SetText(config.name)
		else
			self.config:ClearValue()
		end
		LoadLists(config, selected and selected.id)
	end

	-- various tabs related to a configuration list
	tab.listSettings = UI:New('Tabs', tab, unpack(Util.Tables.Keys(ListTabs))):Point(230, -65):Size(1150, 530):SetTo(1)
	tab.listSettings:SetBackdropBorderColor(0, 0, 0, 0)
	tab.listSettings:SetBackdropColor(0, 0, 0, 0)
	tab.listSettings:First():SetPoint("TOPLEFT", 0, 20)
	tab.listSettings:SetTo(2)

	for index, description in pairs(Util.Tables.Values(ListTabs)) do
		tab.listSettings.tabs[index]:Tooltip(description)
	end

	local tabBar = Theme.Fill(tab, "BACKGROUND", Theme.Surface)
	tabBar:SetPoint("TOPLEFT", tab.listSettings, "TOPLEFT", 0, 20)
	tabBar:SetPoint("BOTTOMRIGHT", tab, "TOPRIGHT", -2, -65)

	MI.EmbedWidgets(self:GetName() .. "_List", tab, function(frame, list)
		self:UpdateMoreInfo(frame, list or SelectedList())
	end)
	tab.moreInfoBtn:SetPoint("TOPRIGHT", tab, "TOPRIGHT", -15, -30)

	-- handles updates to a list, both via UI and external sources
	tab.ListUpdated = function(self, _, detail)
		--Logging:Debug("ListUpdated() : %s", Util.Objects.ToString(detail))
		local list = detail.entity
		if list then
			self.lists:Set(list, function(item) return Util.Strings.Equal(list.id, item.id) end)
		end
		self:Update()
	end

	-- register for callback when list is updated (only to update hash and revision)
	self.listsService:RegisterCallbacks(tab, {
		[List] = {
			[Dao.Events.EntityUpdated] = function(...)
				tab:ListUpdated(...)
			end,
		}
	})

	self:LayoutListPriorityBulkManageFrame(SelectedConfiguration, SelectedList)

	self:LayoutListEquipmentTab(
		tab.listSettings:GetByName(L["equipment"]),
		SelectedConfiguration,
		SelectedList
	)

	self:LayoutListPriorityTab(
		tab.listSettings:GetByName(L["priority"]),
		SelectedConfiguration,
		SelectedList
	)

	self:LayoutListPriorityRaidTab(
		tab.listSettings:GetByName(L["priority_active"]),
		SelectedConfiguration,
		SelectedList
	)

	tab:Update()
	self.listTab = tab
end

function Lists.OnDeleteListClick(list)
	Dialog:Spawn(C.Popups.ConfirmDeleteListList, list)
end

function Lists.DeleteListOnShow(frame, list)
	UIUtil.DecoratePopup(frame)
	frame.text:SetText(format(L['confirm_delete_entry'], UIUtil.ColoredDecorator(C.Colors.ItemArtifact):decorate(list.name)))
end

function Lists:DeleteListOnClickYes(_, list)
	self:GetService():RemoveList(list)
	self.listTab.lists:RemoveSelected()
	self.listTab:Update()
end

function Lists:LayoutListEquipmentTab(tab, configSupplier, listSupplier)
	local module = self

	---- fuck-fuckery to deal with item equipment locations which may actually be the item itself
	local function UnassignedEquipmentLocations(config, list)
		--Logging:Trace("UnassignedEquipmentLocations : %s ", tostring(list and list.id or nil))
		local all, unassigned = {}, {}
		if config then
			all, unassigned = module:GetService():UnassignedEquipmentLocations(config.id)
		end
		return all, unassigned
	end

	tab.equipment =
		UI:New('DualListbox', tab)
			:Point("TOPLEFT", tab, "TOPLEFT", 20, -35)
			:Point("TOPRIGHT", tab, "TOPRIGHT", -650, 0)
			:Height(210)
			:AvailableTooltip(L["available"], L["equipment_type_avail_desc"])
			:SelectedTooltip(L["equipment_types"], L["equipment_type_desc"])
			:LineTextFormatter(
				function(equipment)
					if Util.Tables.ContainsKey(C.EquipmentNameToLocation, equipment) then
						return UIUtil.ColoredDecorator(C.Colors.ItemHeirloom):decorate(equipment)
					else
						return UIUtil.ColoredDecorator(C.Colors.LuminousYellow):decorate(equipment)
					end
				end
			)
			:OptionsSorter(
				function(opts)
					local sorted = {}
					for i, v in pairs(Util.Tables.ASort(opts, function(a, b) return a[2] < b[2] end)) do
						sorted[i] = v[1]
					end

					--Logging:Trace("%s", Util.Objects.ToString(sorted))
					return sorted
				end
			)
			:OptionsSupplier(
				function()
					local config, list = configSupplier(), listSupplier()
					local all, unassigned = UnassignedEquipmentLocations(config, list)
					--[[
					Logging:Trace("%s // %s // %s",
					              Util.Objects.ToString(all),
					              Util.Objects.ToString(unassigned),
					              Util.Objects.ToString(Util.Tables.CopySelect(all, unpack(unassigned))))
	                --]]
					return Util.Tables.CopySelect(all, unpack(unassigned)), list and list:GetEquipment(true) or {}
				end
			)
			:OnSelectedChanged(
				function(equipment, added)
					-- translate name into actual type/slot
					local config, list = configSupplier(), listSupplier()
					local slot = AddOn.GetEquipmentLocation(equipment, select(1, UnassignedEquipmentLocations(config, list)))
					--Logging:Trace("List.Equipment(OnSelectedChanged) : %s => %s, %s", tostring(equipment), tostring(slot), tostring(added))

					if list then
						if added then
							list:AddEquipment(slot)
						else
							list:RemoveEquipment(slot)
						end
						module:GetService().List:Update(list, "equipment")
					end
				end
			)

	--- @param self any
	--- @param config Models.List.Configuration
	--- @param list Models.List.List
	tab.SetFieldsEnabled = function(self, config, list)
		local enabled = (config and list) and config:IsAdminOrOwner()
		self.equipment:SetEnabled(enabled)
	end

	-- will be invoked when a list is selected
	tab.Update = function(self)
		Logging:Trace("List.Equipment(Tab).Update(%s)", tostring(self:IsVisible()))
		if self:IsVisible() then
			self:SetFieldsEnabled(configSupplier(), listSupplier())
			self.equipment:Refresh()
		end
	end

	tab:SetScript("OnShow", function(self) self:Update() end)
	self.listEquipmentTab = tab
end


local PriorityWidth, PriorityHeight, AttendanceInterval, AttendanceIntervalWeeks = 150, 18, 30, 28
local PriorityActionsMenu, PlayerActionsMenu
local PlayerTooltip

function Lists:LayoutListPriorityTab(tab, configSupplier, listSupplier)
	local module = self

	local function EditableList()
		local list = listSupplier()
		if list and CanEditConfiguration(module, list.configId) then return list end
	end

	PriorityActionsMenu = MSA_DropDownMenu_Create(C.DropDowns.ListPriorityActions, tab)
	PlayerActionsMenu = MSA_DropDownMenu_Create(C.DropDowns.ListPlayerActions, tab)
	MSA_DropDownMenu_Initialize(PriorityActionsMenu, self.PriorityActionsMenuInitializer, "MENU")
	MSA_DropDownMenu_Initialize(PlayerActionsMenu, self.PlayerActionsMenuInitializer, "MENU")

	PlayerTooltip = UIUtil.CreateGameTooltip(module, tab)

	local rowsPerColumn, columns = ceil(tab:GetHeight()/(PriorityHeight+6)), min(4, floor(tab:GetWidth()/(PriorityWidth + 25)))
	Logging:Trace("rowsPerColumn=%d, columns=%d, total=%d", rowsPerColumn, columns, (columns * rowsPerColumn))

	local function PriorityCoord(self, xAdjust, yAdjust)
		xAdjust = Util.Objects.IsNumber(xAdjust) and xAdjust or 0
		yAdjust = Util.Objects.IsNumber(yAdjust) and yAdjust or 0

		local column = floor((self.index - 1) / rowsPerColumn)
		local row = ((self.index -1) % rowsPerColumn)
		return (10 + (column * (PriorityWidth + 15))) + xAdjust, (-20 - (row  * 22)) + yAdjust
	end

	local function EditOnDragStart(self)
		if self:IsMovable() and EditableList() then
			Logging:Trace("EditOnDragStart()[priority] : %s / %s", tostring(self:GetText()), tostring(self.guid))
			-- capture the original position
			 _, _, _, self.x, self.y = self:GetPoint()
			self:StartMoving()
		end
	end

	local function EditOnDragStop(self, dragType)
		Logging:Trace("EditOnDragStop()[priority] : %s / %s", tostring(self:GetText()), tostring(self.guid))

		local originalX, originalY = self.x, self.y
		if not (originalX and originalY) then return end
		self.x, self.y = nil, nil
		self:StopMovingOrSizing()
		if not EditableList() then
			self:NewPoint("TOPLEFT", originalX, originalY)
			self:ClearFocus()
			return
		end

		local function SetText(edit, text, guid)
			Logging:Trace("SetText()[priority] : %s / %s", tostring(text), tostring(guid))
			edit:Set(text, guid)
		end

		local function SwapText(from, to)
			local textFrom, textTo = from:GetText(), to:GetText()
			SetText(to, textFrom, from.guid)
			SetText(from, textTo, to.guid)
		end

		local x, y
		for i = 1, #tab.priorityEdits do
			local target = tab.priorityEdits[i]
			if target:IsMouseOver() and target ~= self then
				if dragType == EditDragType.Within then
					SwapText(self, target)
					x, y = PriorityCoord(self)
				elseif dragType == EditDragType.Into then
					SetText(target, self:GetText(), self.guid)
					x, y = originalX, originalY
				end
				break
			end
		end

		-- not  match, send it back to where it came from
		if not (x and y) then
			x, y = originalX, originalY
		end

		self:NewPoint("TOPLEFT", x, y)
		self:ClearFocus()
	end

	local function EditOnChange(self, isPriority)
		Logging:Trace(
			"EditOnChange()[priority] : player=%s, guid=%s, index=%d, isPriority=%s",
			tostring(self:GetText()), tostring(self.guid), self.index, tostring(isPriority)
		)

		local playerName, playerGuid, index, priorities = self:GetText(), self.guid, self.index, self:GetParent().priorities
		if Util.Strings.IsSet(playerName) then
			local color = UIUtil.GetPlayerClassColor(playerName)
			if Util.Objects.IsFunction(color.GetRGBA) then
				self:SetTextColor(color:GetRGBA())
			else
				self:SetTextColor(C.Colors.ItemPoor:GetRGBA())
			end
		end

		-- reset border and tooltip back to default
		self:ColorBorder()
		self:ClearTooltip()

		if isPriority then
			if not tab.renderingPriorities then
				priorities[index] =
					Util.Strings.IsSet(playerName) and Util.Objects.IsSet(playerGuid) and Player:Get(playerGuid) or nil
			end

			-- if the player has alts, then color the border
			local config = configSupplier()
			if config and Util.Strings.IsSet(playerName) then
				local alts = config:GetAlternates(playerName)
				if Util.Objects.IsSet(alts) then
					self:ColorBorder(C.Colors.LightBlue:GetRGBA())
				end

				local PlayerMappingFn = tab:GetPlayerMappingFn()

				-- handle tooltips inline as extra stuff to add
				self:SetScript(
					'OnEnter',
					function(self)
						PlayerTooltip:SetOwner(self, 'ANCHOR_RIGHT')
						PlayerTooltip:AddLine(L['raid_attendance'])
						PlayerTooltip:AddLine(" ")

						local stats = AddOn:RaidAuditModule():GetAttendanceStatistics(AttendanceInterval, nil, PlayerMappingFn)
						local playerStats = stats.players[AddOn.Ambiguate(playerName)]
						local pct = playerStats and playerStats.pct
						pct = pct and (pct * 100.0) or (0.0)

						local lrd = playerStats and playerStats.lastRaid or nil
						if lrd then
							lrd = DateFormat.Short:format(lrd)
						else
							lrd = L['none']
						end

						PlayerTooltip:AddDoubleLine(
							format("%s %s", L['past'], format(L["n_days"], AttendanceInterval)),
							format("%.2f %%", pct),
							0.90, 0.80, 0.50,
							1, 1, 1
						)

						local sd, ed = AddOn:RaidAuditModule():GetNormalizedInterval(AttendanceIntervalWeeks)
						stats = AddOn:RaidAuditModule():GetAttendanceStatistics(sd, ed, PlayerMappingFn)
						playerStats = stats.players[AddOn.Ambiguate(playerName)]
						pct = playerStats and playerStats.pct
						pct = pct and (pct * 100.0) or (0.0)

						PlayerTooltip:AddDoubleLine(
							format("%s %s", L['past'], format(L["n_raid_weeks"], AttendanceIntervalWeeks / 7)),
							format("%.2f %%", pct),
							0.90, 0.80, 0.50,
							1, 1, 1
						)

						PlayerTooltip:AddDoubleLine(
							L["last_raid_date"],
							lrd,
							0.90, 0.80, 0.50,
							1, 1, 1
						)

						if Util.Tables.Count(alts) > 0 then
							PlayerTooltip:AddLine(" ")
							PlayerTooltip:AddLine(L['list_alts'])
							PlayerTooltip:AddLine(" ")
							for _, alt in pairs(alts) do
								PlayerTooltip:AddLine(UIUtil.PlayerClassColorDecorator(alt:GetName()):decorate(alt:GetShortName()))
							end
						end

						PlayerTooltip:Show()
					end
				)
				self:SetScript("OnLeave", function() PlayerTooltip:Hide() end)
			end

			if not tab.renderingPriorities then
				tab.warning:SetShown(tab:HasPendingChanges())
				tab:UpdateAvailablePlayers()
			end
		end
	end

	-- yuck, yuck, yuck
	local rt = tab:GetParent():GetParent():GetParent():GetParent().banner
	tab.warning =
		UI:New('Text', tab, L["warning_unsaved_changes"])
			:Point("TOPRIGHT", rt, "TOPRIGHT", 0, 17)
			:Color(0.99216, 0.48627, 0.43137, 0.8)
			:Right()
			:FontSize(12)
			:Shadow(true)
	tab.warning:Hide()

	-- this tracks player's priority "edits" which are currently on the list (pure UI element)
	tab.priorityEdits = {}
	-- create individual priority slots (which can be dragged and dropped)
	for index = 1, (columns * rowsPerColumn) do
		local priorityEdit = UI:New('EditBox', tab)
								:Size(PriorityWidth, PriorityHeight)
								:AddXButton()
								:TextInsets(25)
								:BackgroundText(tostring(index), true)
		tab.priorityEdits[index] = priorityEdit
		priorityEdit.index = index
		priorityEdit.xButton:Hide()
		priorityEdit.xButton:SetScript(
			"OnClick",
			function(self)
				if EditableList() then self:GetParent():Set(nil) end
			end
		)
		priorityEdit.Set = function(self, text, guid)
			Logging:Trace("Set()[priority] : %s / %s", tostring(text), tostring(guid))
			self.guid = guid
			self:SetText(text or "")
			EditOnChange(self, true)
			if Util.Objects.IsEmpty(text) then
				self.xButton:Hide()
			else
				-- bind this to whether edit is movable
				-- if not movable, then set to inactive due to permissions
				if self:IsMovable() then self.xButton:Show() end
			end
			self:SetCursorPosition(1)
		end
		priorityEdit:SetScript("OnMouseDown",
				function(self, button)
					if Util.Strings.Equal(C.Buttons.Right, button) and EditableList() then
						PriorityActionsMenu.module = module
						PriorityActionsMenu.name = self:GetText()
						PriorityActionsMenu.entry = tab.priorities[self.index]
						DropDown.ToggleMenu(1, PriorityActionsMenu, self)
					end
				end
		)
		priorityEdit:SetEnabled(false)
		priorityEdit:Point("TOPLEFT", PriorityCoord(priorityEdit))

		priorityEdit.SetActive = function(self, active)
			active = Util.Objects.Default(active, false)
			self:SetMovable(active)
			if active then
				self:RegisterForDrag("LeftButton")
			else
				self:RegisterForDrag()
			end
			self:SetScript("OnDragStart", active and EditOnDragStart or nil)
			self:SetScript("OnDragStop", active and function(e) EditOnDragStop(e, EditDragType.Within) end or nil)
			if active then self.xButton:Show() else self.xButton:Hide() end
		end
		priorityEdit:SetActive(true)
	end

	tab.playersScroll =
		UI:New('ScrollBar', tab)
			:Point("TOP", PriorityCoord(tab.priorityEdits[1], 0, -(PriorityHeight * 1.5)))
			:Point("BOTTOM", 0, (columns * PriorityHeight) - PriorityHeight)
			:Point("RIGHT", tab, -285, 0)
			:Size(12,558)
			:SetMinMaxValues(0,1)
			:SetValue(0)
			:SetObey(true)

	local setAvailablePlayers = SetupPlayerRoster(tab.playersScroll, rowsPerColumn - 3, function(index)
		local playerEdit =
			UI:New('EditBox', tab)
				:Size(PriorityWidth, PriorityHeight)
				:OnChange(function(self, userInput) EditOnChange(self, false, userInput) end)
		playerEdit.index = index
		local x, y = PriorityCoord(playerEdit, 4.5 * PriorityWidth, -PriorityHeight * 1.5)
		playerEdit:Point("TOPLEFT", x, y)

		playerEdit:SetEnabled(false)
		playerEdit:SetMovable(true)
		playerEdit:RegisterForDrag("LeftButton")
		playerEdit:SetScript("OnDragStart", EditOnDragStart)
		playerEdit:SetScript("OnDragStop", function(self) EditOnDragStop(self, EditDragType.Into) end)
		playerEdit:SetScript("OnMouseDown", function(self, button)
			if Util.Strings.Equal(C.Buttons.Right, button) and EditableList() then
				PlayerActionsMenu.name = self:GetText()
				PlayerActionsMenu.entry = self.player
				PlayerActionsMenu.module = module
				DropDown.ToggleMenu(1, PlayerActionsMenu, self)
			end
		end)
		return playerEdit, x, y
	end)

	tab.playersInGuild =
		UI:New('Checkbox', tab, L["guild"], false)
			:Point("TOPLEFT", PriorityCoord(tab.priorityEdits[1], (columns + 0.5) * PriorityWidth))
		    :OnClick(
				function(self)
					self:GetParent().includeGuild = self:GetChecked()
					self:GetParent():UpdateAvailablePlayers()
				end
			)
	tab.playersInGuild:SetSize(14, 14)

	tab.playersInRaid =
		UI:New('Checkbox', tab, L["raid"], false)
			:Point("LEFT", tab.playersInGuild, "RIGHT", 40, 0)
			:OnClick(
				function(self)
					self:GetParent().includeRaid = self:GetChecked()
					self:GetParent():UpdateAvailablePlayers()
				end
			)
	tab.playersInRaid:SetSize(14, 14)

	tab.HasPendingChanges = function(self)
		local result = not Util.Tables.Equals(self.prioritiesOrig, self.priorities, true)
		Logging:Trace("HasPendingChanges(%s)", tostring(result))
		return result
	end

	tab.UpdatePriorities = function(self, reload, list)
		reload = Util.Objects.IsNil(reload) and true or reload
		list = list or listSupplier()

		Logging:Debug("UpdatePriorities(%s) : reload(%s)", list and list.id or 'nil', tostring(reload))

		if reload then
			self.prioritiesOrig = list and list:GetPlayers() or {}
			self.priorities = Util.Tables.Copy(self.prioritiesOrig)
		end

		local reschedule = false
		self.renderingPriorities = true
		for priority, edit in ipairs(self.priorityEdits) do
			local player = self.priorities[priority]
			edit:Set(player and player:GetAmbiguatedName(), player and player.guid)
			reschedule = reschedule or (player and player:IsUNK())
		end
		self.renderingPriorities = false
		self.warning:SetShown(self:HasPendingChanges())
		self:UpdateAvailablePlayers()

		Logging:Trace("UpdatePriorities(%s) : reschedule(%s)", list and list.id or 'nil', tostring(reschedule))
		if reschedule then
			AddOn:ScheduleTimer(function()
				if tab:IsVisible() and list == listSupplier() and not tab:HasPendingChanges() then
					tab:UpdatePriorities()
				end
			end, 6)
		end
	end

	tab.ClearPriorities = function(self)
		if EditableList() then
			self.priorities = {}
			self:UpdatePriorities(false)
		end
	end

	tab.GetPriorities = function(self)
		return self.priorities
	end

	tab.GetPlayerMappingFn = function(self)
		local config = configSupplier()
		return Lists:GetService():PlayerMappingFunction(config and config.id or nil)
	end

	--- @param rank number numeric rank of guild
	--- @param modifier LibUtil.Optional if empty, only the specified rank. if present and true, that rank and any rank "higher", if present and false, that rank and any rank "lower"
	tab.ClearAndPopulatePrioritiesViaGuild = function(self, rank, modifier)
		local config = configSupplier()
		if not config or not EditableList() then return end

		modifier = modifier or Util.Optional.empty()
		local minimumLevel = GetMaxPlayerLevel()
		local priorities, seen = {}, {}
		for _, member in pairs(GuildStorage:GetMembers()) do
			local index = member.rankIndex
			-- A lower index indicates a higher guild rank.
			local matchesRank = index and (index == rank or modifier:ifPresent(function(higher)
				if higher then return index < rank end
				return index > rank
			end))
			if matchesRank and (member.level or 0) >= minimumLevel then
				local player = config:ResolvePlayer(member.name)
				-- An alt resolves to its main, so compare identities against the roster entry.
				if player and player:IsValid() and player.guid == member.guid and not seen[player.guid] then
					priorities[#priorities + 1] = player
					seen[player.guid] = true
				end
			end
		end

		if #priorities == 0 then
			AddOn:PrintWarning(format(L["no_eligible_guild_priorities"], minimumLevel))
			return
		end
		if #priorities > #self.priorityEdits then
			AddOn:PrintWarning(format(L["too_many_guild_priorities"], #priorities, #self.priorityEdits))
			return
		end

		-- The Priority tab loads the saved list when it opens, so select it before editing.
		if not self:IsShown() then
			self:GetParent():SetTo(self.button.id)
		end
		Util.Tables.Shuffle(priorities)
		self.priorities = priorities
		self:UpdatePriorities(false)
	end

	tab.SavePriorities = function(self)
		local list = EditableList()
		if list and self:HasPendingChanges() then
			local compacted = Util.Tables.Compact(self.priorities)
			list:SetPlayers(unpack(Util.Tables.Values(compacted)))
			module:GetService().List:Update(list, "players")
			self:UpdatePriorities()
		end
	end

	tab.SetPriority = function(self, player, first)
		if EditableList() then
			local position
			-- random
			if Util.Objects.IsNil(first) then
				position = math.random(1, math.max(table.maxn(self.priorities), 1))
				self.priorities = Util.Tables.Splice2(self.priorities, position, position + 1, {player})
			elseif first then
				Util.Tables.Insert(self.priorities, 1, player)
			else
				Util.Tables.Insert(self.priorities, table.maxn(self.priorities) + 1, player)
			end

			Logging:Trace("SetPriority(%s, %s) : %d", tostring(player), tostring(first), Util.Tables.Count(self.priorities))
			self:UpdatePriorities(false)
		end
	end

	tab.SetPriorityRelative = function(self, player, other, after)
		-- if after wasn't specified, default to true
		after = Util.Objects.Default(after, true)
		Logging:Debug("SetPriorityRelative(%s) : %s / %s", tostring(after), tostring(player), tostring(other))

		if not player and not other then
			return
		end

		if EditableList() then
			local priorities, modifier, handled = {}, 0, false
			for priority, p in Util.Tables.Sparse.ipairs(self.priorities) do
				if p ~= player and p ~= other then
					priorities[priority + modifier] = p
				else
					if not handled and p == other then
						priorities[priority + modifier] = after and p or player
						priorities[priority + modifier + 1] = after and player or p
						modifier, handled = (modifier + 1), true
					end

					if p == player then
						modifier = (modifier - 1)
					end
				end
			end

			if handled then
				self.priorities = priorities
				self:UpdatePriorities(false)
			end
		end
	end

	tab.RemovePlayer = function(self, player)
		if EditableList() and player then
			local priority = Util.Tables.Find(self.priorities, player)
			if priority then
				self.priorities[priority] = nil
				self:UpdatePriorities(false)
			end
		end
	end

	tab.AdjustPriority = function(self, player, amount)
		amount = Util.Objects.Default(tonumber(amount), 0)
		Logging:Debug("AdjustPriority(%s, %d)", tostring(player), amount)

		if amount ~= 0 then
			local compacted = Util.Tables.Compact(self.priorities)
			local priority = Util.Tables.Find(compacted, player)
			if priority then
				local newPriority, other = priority + amount, nil

				Logging:Debug("AdjustPriority(%s, %d) : %d => %d (%d)", tostring(player), amount, priority, newPriority, #compacted)

				if newPriority < 0 then
					other = compacted[1]
				elseif newPriority > #compacted then
					other = compacted[#compacted]
				else
					other = compacted[newPriority]
				end

				Logging:Debug("AdjustPriority(%s, %d) : %s", tostring(player), amount, tostring(other))

				self:SetPriorityRelative(player, other, (amount > 0))
			end
		end
	end

	tab.UpdateAvailablePlayers = function(self)
		local config = configSupplier()
		--- @type  table<string, Models.Player>
		local allPlayers = AddOn:Players(self.includeRaid, self.includeGuild, true)
		local allAlts = config and Util.Tables.Flatten(Util.Tables.Values(config:GetAlternates())) or {}

		Logging:Trace(
			"UpdateAvailablePlayers()[priority] : all(%d) list(%d)",
			function() return Util.Tables.Count(allPlayers) end,
			function() return Util.Tables.Count(self.priorities) end
		)

		--Logging:Trace("UpdateAvailablePlayers()[priority] : %s", Util.Objects.ToString(self.priorities))

		local available =
			Util(allPlayers)
				:CopyFilter(
					function(player)
						-- include player as an available option should they not already be on the priorities list and they are not in set of alts
						local retain = not Util.Tables.ContainsValue(self.priorities, player) and not Util.Tables.ContainsValue(allAlts, player)
						Logging:Trace("UpdateAvailablePlayers()[priority] : %s (retain=%s)", tostring(player), tostring(retain))
						return retain
					end
				)
				:Sort(function(p1, p2) return p1:GetName() < p2:GetName() end)()
		setAvailablePlayers(available)
	end

	--- @param self any
	--- @param config Models.List.Configuration
	--- @param list Models.List.List
	tab.SetFieldsEnabled = function(self, config, list)
		local enabled = (config and list) and config:IsAdminOrOwner()
		self.playersInGuild:SetEnabled(enabled)
		self.playersInRaid:SetEnabled(enabled)

		for index = 1, #self.priorityEdits do
			self.priorityEdits[index]:SetActive(enabled)
		end
	end

	tab.Update = function(self)
		Logging:Trace("List.Priority(Tab).Update(%s)", tostring(self:IsVisible()))
		if self:IsVisible() then
			self:SetFieldsEnabled(configSupplier(), listSupplier())
			self:UpdatePriorities()
		end
	end

	tab:SetScript("OnShow", function(self) self:Update() end)
	self.listPriorityTab = tab
end

function Lists:LayoutListPriorityRaidTab(tab, configSupplier, listSupplier)

	local rowsPerColumn = ceil(tab:GetHeight()/(PriorityHeight+6))

	local function PriorityCoord(self, xAdjust, yAdjust)
		xAdjust = Util.Objects.IsNumber(xAdjust) and xAdjust or 0
		yAdjust = Util.Objects.IsNumber(yAdjust) and yAdjust or 0

		local column = floor((self.index - 1) / rowsPerColumn)
		local row = ((self.index -1) % rowsPerColumn)
		return (10 + (column * (PriorityWidth + 15))) + xAdjust, (-20 - (row  * 22)) + yAdjust
	end

	local function EditOnChange(self)
		local playerName = self:GetText()
		if Util.Strings.IsSet(playerName) then
			local color = UIUtil.GetPlayerClassColor(playerName)
			if Util.Objects.IsFunction(color.GetRGBA) then
				self:SetTextColor(color:GetRGBA())
			else
				self:SetTextColor(C.Colors.ItemPoor:GetRGBA())
			end
		end

		self:ColorBorder()
		self:ClearTooltip()

		-- if the player has alts, then color the border
		local config = configSupplier()
		if config and Util.Strings.IsSet(playerName) then
			local alts = config:GetAlternates(playerName)
			if Util.Objects.IsSet(alts) then
				self:ColorBorder(C.Colors.LightBlue:GetRGBA())

				local altsColored = {}
				for _, alt in pairs(alts) do
					Util.Tables.Push(
						altsColored,
						UIUtil.PlayerClassColorDecorator(alt:GetName()):decorate(alt:GetShortName())
					)
				end
				self:Tooltip(L['list_alts'], unpack(altsColored))
			end
		end
	end

	-- this tracks player's priorities
	tab.priorities = {}
	-- create individual priority slots
	for index = 1, 40 do
		local priorityEdit =
			UI:New('EditBox', tab)
				:Size(PriorityWidth, PriorityHeight)
				:TextInsets(25)
				:BackgroundText(tostring(index), true)
				:OnChange(function(self) EditOnChange(self) end)
		tab.priorities[index] = priorityEdit
		priorityEdit.index = index
		priorityEdit.Reset = function(self)
			local otcFn = self:GetScript("OnTextChanged")
			self:OnChange(nil)
			self:Set(nil)
			self:OnChange(otcFn)
		end
		priorityEdit.Set = function(self, text)
			self:SetText(text or "")
			self:SetCursorPosition(1)
		end
		priorityEdit:SetEnabled(false)
		priorityEdit:Point("TOPLEFT", PriorityCoord(priorityEdit))
		priorityEdit:SetMovable(false)
	end


	tab.UpdatePriorities = function(self)
		local ac, list = Lists:GetActiveConfiguration(), listSupplier()
		local priorityCount = 0

		if ac and list then
			--- @type Models.List.List
			local al = ac:GetActiveList(list.id)
			local players = al:GetPlayers(true, true)
			--Logging:Trace("UpdatePriorities() : %s", Util.Objects.ToString(players))
			priorityCount = #players

			local player
			for priority = 1, priorityCount do
				self.priorities[priority]:Reset()
				player = Player.Resolve(players[priority])
				self.priorities[priority]:Set(player and player:GetAmbiguatedName() or L['unknown'])
			end
		end

		for priority = priorityCount + 1, #self.priorities do
			self.priorities[priority]:Set(nil)
		end
	end

	tab.Update = function(self)
		Logging:Trace("List.PriorityRaid(Tab).Update(%s)", tostring(self:IsVisible()))

		-- this tab is only visible when in a raid and there is an active configuration
		if (IsInRaid() or AddOn:DevModeEnabled()) and Lists:HasActiveConfiguration() then
			self.button:Show()
		else
			self.button:Hide()
		end


		if self:IsVisible() then
			self:UpdatePriorities()
		end
	end

	tab:SetScript("OnShow", function(self) self:Update() end)
	self.listPriorityRaidTab = tab
end

function Lists:UpdateMoreInfo(tab, entity)
	Logging:Debug("UpdateMoreInfo(%s)", tab:GetName())
	local tip = tab.moreInfo
	if entity then
		tip:SetOwner(tab.moreInfoBtn, "ANCHOR_RIGHT")
		tip:ClearLines()
		tip:AddLine(entity.name)
		tip:AddLine(" ")
		MI.AddDetailsRow(tip, L["hash"], entity:hash())
		MI.AddDetailsRow(tip, L["revision"], entity.revision)
		MI.AddDetailsRow(tip, L["modified"], FullDf:format(entity:GetModifiedAt()))

		if Util.Objects.IsInstanceOf(entity, Configuration) then
			tip:AddLine(" ")
			tip.replicationDetails = ConfigurationReplicationDetails(self, entity.id)
			for _, row in ipairs(tip.replicationDetails) do
				MI.AddDetailsRow(tip, row[1], row[2])
			end
		end

		tip:Show()
		tip:SetAnchorType("ANCHOR_RIGHT", 0, -tip:GetHeight())
	else
		tip:Hide()
	end
end

function Lists:SelectListModuleFn()
	return function(lpad)
		-- select the 'list' module
		lpad:SetModuleIndex(self.interfaceFrame.moduleIndex)
		-- select the 'list' tab
		self.interfaceFrame.tabs:SetTo(2)
		-- select the default active configuration
		local configs = self:GetService():Configurations(true, true)
		if Util.Tables.Count(configs) == 0 then
			configs = self:GetService():Configurations()
		end

		local configId = configs and Util.Tables.Keys(configs)[1] or nil
		if configId then
			self.listTab.config:SetViaKey(configId)
			self.listTab.lists:SetTo(1)
			self.listTab:Update()
			self.listPriorityTab:Update()
		end
	end
end

--- @class BulkManageBase
local BulkManageBase = AddOn.Class('BulkManageBase')
function BulkManageBase:initialize(text)
	self.text = text
end

function BulkManageBase:__tostring()
	return self.text
end

--- @class BulkManageMeasure
local BulkManageMeasure = AddOn.Class('BulkManageMeasure', BulkManageBase)
function BulkManageMeasure:initialize(text, criteria)
	BulkManageBase.initialize(self, text)
	self.criteria = Util.Objects.Default(criteria, {})
end

function BulkManageMeasure:HasCriteria()
	return not Util.Objects.IsEmpty(self.criteria)
end

function BulkManageMeasure:GetCriteria()
	return self.criteria
end

function BulkManageMeasure:Evaluate(...) error("Evaluate() not implemented") end

--- @class NoMeasure
local NoMeasure = AddOn.Class('NoMeasure', BulkManageMeasure)
function NoMeasure:initialize()
	BulkManageMeasure.initialize(self, L['none'])
end

function NoMeasure:Evaluate(...)
	return Util.Tables.Copy(Lists.listPriorityTab:GetPriorities())
end

--- @class AttendanceMeasure
local AttendanceMeasure = AddOn.Class('AttendanceMeasure', BulkManageMeasure)
function AttendanceMeasure:initialize(criteria)
	BulkManageMeasure.initialize(self, L['attendance'], criteria)
end

function AttendanceMeasure:Evaluate(...)
	local evaluation, criteria, priorities = {}, select(1, ...), Lists.listPriorityTab:GetPriorities()
	if Util.Objects.IsSet(criteria) and Util.Tables.ContainsValue(self.criteria, criteria) then
		for _, days in pairs(criteria.interval) do
			Logging:Debug("Evaluate(%s) : %d days", tostring(criteria), days)
			local sd, ed = AddOn:RaidAuditModule():GetNormalizedInterval(days)
			Logging:Debug(
				"Evaluate(%s) : %d days => '%s' -> '%s'",
				tostring(criteria), days, tostring(sd), tostring(ed)
			)


			local PlayerMappingFn = Lists.listPriorityTab:GetPlayerMappingFn()
			local stats = AddOn:RaidAuditModule():GetAttendanceStatistics(sd, ed, PlayerMappingFn)
			-- todo : union of multi range
			if stats then
				for _, player in Util.Tables.Sparse.ipairs(priorities) do
					local pstats = stats.players[AddOn.Ambiguate(player:GetShortName())]
					if (not pstats or pstats.count == 0) and not Util.Tables.ContainsValue(evaluation, player) then
						Util.Tables.Push(evaluation, player)
					end
				end
			end
		end
	end

	return evaluation
end

--- @class BulkManageCriteria
local BulkManageCriteria = AddOn.Class('BulkManageCriteria', BulkManageBase)
function BulkManageCriteria:initialize(text)
	BulkManageBase.initialize(self, text)
end

local AbsentCriteria = AddOn.Class('AbsentCriteria', BulkManageCriteria)
function AbsentCriteria:initialize(text, ...)
	BulkManageCriteria.initialize(self, text)
	self.interval = Util.Tables.New(...)
end

local BulkManageCriterion = {
	Absent2To4  = AbsentCriteria(
		format("%s : %s %s", L['absent'], L['past'], format(L["n_raid_weeks"], "2-4")),
		14, 21
	),
	Absent4Plus = AbsentCriteria(
		format("%s : %s %s", L['absent'], L['past'], format(L["n_raid_weeks"], "4+")),
		28
	)
}

local BulkManageMeasures = {
	Attendance = AttendanceMeasure({BulkManageCriterion.Absent2To4, BulkManageCriterion.Absent4Plus}),
	None       = NoMeasure(),
}

local BulkActions = {
	Drop2  = Util.Tables.New(
		format("%s %s", L["move_down"], format(L['n_positions'], 2)),
		function(self, players)
			Logging:Debug("Drop2(%d)", Util.Tables.Count(players))
			for _, player in pairs(players) do
				self.listPriorityTab:AdjustPriority(player, 2)
			end
		end
	),
	Drop5  = Util.Tables.New(
		format("%s %s", L["move_down"], format(L['n_positions'], 5)),
		function(self, players)
			Logging:Debug("Drop5(%d)", Util.Tables.Count(players))
			for _, player in pairs(players) do
				self.listPriorityTab:AdjustPriority(player, 5)
			end
		end
	),
	Remove = Util.Tables.New(
		L['remove'],
		function(self, players)
			Logging:Debug("Remove(%d)", Util.Tables.Count(players))
			for _, player in pairs(players) do
				self.listPriorityTab:RemovePlayer(player)
			end
		end
	)
}

function Lists:LayoutListPriorityBulkManageFrame(_, listSupplier)
	local module = self
	local f = UI:Popup(UIParent, 'BulkManageListPriorities', self:GetName(), L['bulk_manage_priorities'], 450, 520, true)
	f.list = UI:New('Text', f.content):Size(200,15):Point("LEFT", f.banner, "LEFT", 20, 0):Color(unpack(Theme.Text))

	f.criteriaGroup =
		UI:New('InlineGroup',f.content)
			:Point("CENTER", f.content, "CENTER", 0, 0)
			:Point("TOPLEFT", f.banner, "BOTTOMLEFT", 0, -15)
			:SetWidth(450):SetHeight(350):Title(L['criteria'])

	--- @type UI.Widgets.Dropdown
	f.measure =
		UI:New('Dropdown', f.content)
			:SetList(Util.Tables.Copy(BulkManageMeasures)):SetWidth(200)
			:Point("CENTER", f.criteriaGroup, "CENTER", 0, 0)
			:Point("TOP", f.criteriaGroup, "TOP", 0, -30)
			:OnValueChanged(function() f.criteria:Update() end)

	--- @type UI.Widgets.Dropdown
	f.criteria =
		UI:New('Dropdown', f.content)
			:SetWidth(200):Point("TOPRIGHT", f.measure, "BOTTOMRIGHT", 0, -10)
			-- should only be called when a value has been selected, which infers a list of criteria has been set
			:OnValueChanged(function() f.evaluate:Enable() end)
	f.criteria.Update = function(self)
		-- measure only supports a single value
		local measure = f.measure:Selected()[1]
		if measure then measure = measure.value end

		if Util.Objects.IsNil(measure) then
			self:SetEnabled(false)
			self:SetList({})
			f.evaluate:Disable()
		else
			self:SetEnabled(measure:HasCriteria())
			self:SetList(measure:GetCriteria())
			f.evaluate:SetEnabled(not measure:HasCriteria())
		end


		f.players:SetEnabled(false)
		self:ClearValue()
	end

	f.evaluate =
		UI:New('Button', f.content, L['evaluate'])
	        :Point("CENTER", f.content, "CENTER", 0, 0)
	        :Point("TOP", f.criteria, "BOTTOM", 0, -10)
			:OnClick(function(self) f:Evaluate() end)
			:Disable()

	f.players =
		UI:New('DualListbox', f.content)
			:Point("CENTER", f.content, "CENTER", 0, 0):Point("TOP", f.evaluate, "BOTTOM", 0, -10):Height(210)
			:SetEnabled(false)
			:AvailableTooltip(L["matched"], L["bulk_manage_matched"])
			:SelectedTooltip(L["selected"], L["bulk_manage_selected"])
			:LineTextFormatter(
				function(player)
					return UIUtil.ClassColorDecorator(player.class):decorate(player:GetShortName())
				end
			)
			:OrderingByListOperation()
			:OnSelectedChanged(function() f.action:Update() end)

	f.Evaluate = function(self)
		--- @type BulkManageMeasure
		local measure = self.measure:Selected()[1].value
		--- @type BulkManageCriteria
		local criteria = measure:HasCriteria() and self.criteria:Selected()[1].value or nil
		--[[
		Logging:Trace(
			"BulkManageFrame:Evaluate() : %s, %s",
			Util.Objects.ToString(measure:toTable()),
			Util.Objects.ToString( Util.Tables.IsEmpty({}) and {} or criteria:toTable())
		)
		--]]
		local priorities = measure:Evaluate(criteria)
		f.players:Options(priorities, {}):SetEnabled(true)
	end

	f.actionGroup =
		UI:New('InlineGroup',f.content)
	        :Point("CENTER", f.content, "CENTER", 0, 0)
	        :Point("TOPLEFT", f.criteriaGroup, "BOTTOMLEFT", 0, -15)
	        :SetWidth(450):SetHeight(100):Title('Action')

	--- @type UI.Widgets.Dropdown
	f.action =
		UI:New('Dropdown', f.content)
			:SetList(Util.Tables.Copy(BulkActions)):SetWidth(200)
			:SetTextDecorator(function(i) return i.value[1] end)
			:OnValueChanged(function() f.action:Update() end)
			:Point("CENTER", f.actionGroup, "CENTER", 0, 0)
			:Point("TOP", f.actionGroup, "TOP", 0, -30)
			:SetEnabled(false)

	f.action.Update = function(self)
		local selected = f.players.selected:GetList()
		local playersSelected = (Util.Tables.Count(selected) > 0)

		self:SetEnabled(playersSelected)

		if not playersSelected then
			self:ClearValue()
			f.execute:Disable()
		else
			if self:HasValue() then
				f.execute:Enable()
			else
				f.execute:Disable()
			end
		end
	end

	f.execute =
		UI:New('Button', f.content, L['execute'])
			:Point("CENTER", f.actionGroup, "CENTER", 0, 0)
			:Point("TOP", f.action, "BOTTOM", 0, -10)
			:OnClick(function(self) f:Execute() end)
			:Disable()

	f.Execute = function(self)
		local list = listSupplier()
		if not list or not CanEditConfiguration(module, list.configId) then return end
		local action, selected = f.action:Selected()[1].value, f.players.selected:GetList()
		--Logging:Debug("Execute() : action=%s, players=%d", Util.Objects.ToString(action), Util.Tables.Count(selected))
		-- index 2 will be the function to execute for action
		action[2](module, selected)
	end

	f.Update = function(self)
		if self:IsVisible() then
			local list = listSupplier()
			if list then
				self.list:SetText(list and tostring(list) or "")
			end

			self.measure:ClearValue()
			self.criteria:ClearValue()
			self.players:Clear()
			self.criteria:Update()
			self.action:Update()
		end
	end

	f:SetScript("OnShow", function(self) self:Update() end)
	self.bulkManageFrame = f
end

function Lists.ConfirmBroadcastDeleteOnShow(frame, params)
	local configName, targetName = params['configName'], params['targetName']
	Logging:Debug("ConfirmBroadcastDeleteOnShow(%s, %s)", tostring(configName), tostring(targetName))
	UIUtil.DecoratePopup(frame)
	frame.text:SetText(format(L['confirm_broadcast_delete_configuration'], configName, targetName))
end

do
	local PriorityAction = {
		All     = "ALL",
		Player  = "PLAYER"
	}

	local PlayerAction = {
		After  = "AFTER",
		Before = "BEFORE",
		Down   = "DOWN"
	}

	local PriorityActionsEntryBuilder =
		DropDown.EntryBuilder()
	        :nextlevel()
	            :add():text(L["all"])
	                :set('colorCode', UIUtil.RGBToHexPrefix(C.Colors.ItemArtifact:GetRGBA()))
	                :value(PriorityAction.All)
	                :checkable(false):arrow(true)
	            :add():text(function(name, entry) return entry and UIUtil.ClassColorDecorator(entry.class):decorate(name) or L["na"] end)
	                :value(PriorityAction.Player)
	                :checkable(false):arrow(true)
            :nextlevel()
	            :add():set('special', PriorityAction.All)
	            :add():set('special', PriorityAction.Player)
	        :nextlevel()
	            :add():set('special', PlayerAction.After)
	            :add():set('special', PlayerAction.Before)
	            :add():set('special', PlayerAction.Down)


	Lists.PriorityActionsMenuInitializer = DropDown.RightClickMenu(
		Util.Functions.True,
		PriorityActionsEntryBuilder:build(),
		function(info, menu, level, entry, value)
			--Logging:Warn("%s / %s / %s", tostring(level), tostring(value) ,Util.Objects.ToString(entry))

			local player, self = menu.entry, menu.module
			if value == PriorityAction.All and entry.special == value then
				info.text = L['revert']
				info.notCheckable = true
				info.disabled = not self.listPriorityTab:HasPendingChanges()
				info.func = function() self.listPriorityTab:UpdatePriorities() end
				MSA_DropDownMenu_AddButton(info, level)

				info.text = L['save']
				info.notCheckable = true
				info.disabled = not self.listPriorityTab:HasPendingChanges()
				info.func = function() self.listPriorityTab:SavePriorities() end
				MSA_DropDownMenu_AddButton(info, level)
			elseif value == PriorityAction.Player and entry.special == value then
				local enabled = not Util.Objects.IsEmpty(player)

				info.text = L['move_after']
				info.notCheckable = true
				info.hasArrow = enabled
				info.disabled = not enabled
				info.value = PlayerAction.After
				MSA_DropDownMenu_AddButton(info, level)

				info.text = L['move_before']
				info.notCheckable = true
				info.hasArrow = enabled
				info.disabled = not enabled
				info.value = PlayerAction.Before
				MSA_DropDownMenu_AddButton(info, level)

				info.text = L['move_down']
				info.notCheckable = true
				info.hasArrow = enabled
				info.disabled = not enabled
				info.value = PlayerAction.Down
				MSA_DropDownMenu_AddButton(info, level)
			elseif Util.Objects.In(value, PlayerAction.After, PlayerAction.Before) and entry.special == value then
				for _, pplayer in pairs(self.listPriorityTab.priorities) do
					if not Util.Objects.Equals(player, pplayer) then
						info = MSA_DropDownMenu_CreateInfo()
						info.text = UIUtil.ClassColorDecorator(pplayer.class):decorate(pplayer.name)
						info.notCheckable = true
						info.func = function()
							Logging:Warn("%s(%s, %s)", entry.special, tostring(player), tostring(pplayer))
							self.listPriorityTab:SetPriorityRelative(player, pplayer, value == PlayerAction.After or false)
						end
						MSA_DropDownMenu_AddButton(info, level)
					end
				end
			elseif value == PlayerAction.Down and entry.special == value then
				info.text = format(L['n_positions'], 2)
				info.notCheckable = true
				info.func = function() self.listPriorityTab:AdjustPriority(player, 2) end
				MSA_DropDownMenu_AddButton(info, level)

				info.text = format(L['n_positions'], 5)
				info.notCheckable = true
				info.func = function() self.listPriorityTab:AdjustPriority(player, 5) end
				MSA_DropDownMenu_AddButton(info, level)
			end
		end
	)
	local PlayerActionsEntryBuilder =
		DropDown.EntryBuilder()
	            :nextlevel()
	                :add():text(function(name, entry) return UIUtil.ClassColorDecorator(entry.class):decorate(name) end)
						:checkable(false):title(true)
	                :add():text(L["insert"]):checkable(false):arrow(true)
	            :nextlevel()
	                :add():text(L["insert_first"]):checkable(false)
	                    :fn(function(_, player, self) self.listPriorityTab:SetPriority(player, true) end)
	                :add():text(L["insert_last"]):checkable(false)
	                    :fn(function(_, player, self) self.listPriorityTab:SetPriority(player, false) end)
	                :add():text(L["insert_random"]):checkable(false)
	                    :fn(function(_, player, self) self.listPriorityTab:SetPriority(player, nil) end)

	Lists.PlayerActionsMenuInitializer = DropDown.RightClickMenu(
		Util.Functions.True,
		PlayerActionsEntryBuilder:build()
	)

	local ConfigAltsMenuEntryBuilder =
		DropDown.EntryBuilder()
	        :nextlevel()
	            :add():text(L["list_alts"]):checkable(false):title(true)
		        :add():text(L["save"]):checkable(false)
		        :disabled(function(_, _, self) return not self.configAltsTab:HasPendingChanges() end)
		        :fn(
					function(_, _, self)
						self.configAltsTab:SavePlayers()
					end
				)
	        :add():text(L["revert"]):checkable(false)
	            :disabled(function(_, _, self) return not self.configAltsTab:HasPendingChanges() end)
	            :fn(
					function(_, _, self)
						self.configAltsTab:UpdatePlayers()
					end
				)

	Lists.ConfigAltsMenuInitializer = DropDown.RightClickMenu(
		Util.Functions.True,
		ConfigAltsMenuEntryBuilder:build()
	)

	local function ConfigActionDisabled(config)
		return not config:IsAdminOrOwner(AddOn.player)
	end

	local ConfigAction = {
		BroadcastAddUpdate  =   "BAU",
		BroadcastRemove     =   "BR",
		Export              =   "EXPORT",
	}

	local ConfigActionsMenuEntryBuilder =
		DropDown.EntryBuilder()
	        :nextlevel()
	            :add():text(function(_, config, _) return config.name end):checkable(false):title(true)
		        :add():text(L["broadcast"]):checkable(false):arrow(true):value(ConfigAction.BroadcastAddUpdate)
		        :add():text(L["broadcast_remove"]):checkable(false):arrow(true):value(ConfigAction.BroadcastRemove)
				:add():text(L["export"]):checkable(false):arrow(true):value(ConfigAction.Export)
	        :nextlevel()
	            :add():set('special', ConfigAction.BroadcastAddUpdate)
	            :add():set('special', ConfigAction.BroadcastRemove)
				:add():set('special', ConfigAction.Export)

	Lists.ConfigActionsMenuInitializer = DropDown.RightClickMenu(
		Util.Functions.True,
		ConfigActionsMenuEntryBuilder:build(),
		function(info, menu, level, entry, value)
			if value == ConfigAction.BroadcastAddUpdate and entry.special == value then
				info.text = L["guild"]
				info.checkable = true
				info.colorCode = UIUtil.RGBToHexPrefix(C.Colors.Green:GetRGBA())
				info.disabled = ConfigActionDisabled(menu.entry)
				info.func = function()
					local config = menu.entry
					ListsDp:Broadcast(config.id, C.guild)
				end
				MSA_DropDownMenu_AddButton(info, level)

				info = MSA_DropDownMenu_CreateInfo()
				info.text = L["raid"]
				info.checkable = true
				info.colorCode = UIUtil.RGBToHexPrefix(C.Colors.ItemLegendary:GetRGBA())
				info.disabled = ConfigActionDisabled(menu.entry)
				info.func = function()
					local config = menu.entry
					ListsDp:Broadcast(config.id, C.group)
				end
				MSA_DropDownMenu_AddButton(info, level)
			elseif value == ConfigAction.BroadcastRemove and entry.special == value then
				info.text = L["guild"]
				info.checkable = true
				info.colorCode = UIUtil.RGBToHexPrefix(C.Colors.Green:GetRGBA())
				info.disabled = ConfigActionDisabled(menu.entry)
				info.func = function()
					local config = menu.entry
					Dialog:Spawn(C.Popups.ConfirmBroadcastDelete,{
						configId = config.id,
						configName = config.name,
						target= C.guild,
						targetName= L['guild'],
					})
				end
				MSA_DropDownMenu_AddButton(info, level)

				info = MSA_DropDownMenu_CreateInfo()
				info.text = L["raid"]
				info.checkable = true
				info.colorCode = UIUtil.RGBToHexPrefix(C.Colors.ItemLegendary:GetRGBA())
				info.disabled = ConfigActionDisabled(menu.entry)
				info.func = function()
					local config = menu.entry
					Dialog:Spawn(C.Popups.ConfirmBroadcastDelete, {
						configId = config.id,
						configName = config.name,
						target = C.group,
						targetName= L['group'],
					})
				end
				MSA_DropDownMenu_AddButton(info, level)
			elseif value == ConfigAction.Export and entry.special == value then
				info.text = L["lists"]
				info.checkable = true
				info.colorCode = UIUtil.RGBToHexPrefix(C.Colors.White:GetRGBA())
				-- info.disabled = ConfigActionDisabled(menu.entry)
				info.func = function() Lists:ExportConfig(menu.entry) end
				MSA_DropDownMenu_AddButton(info, level)
			end
		end
	)

	local ListAction = {
		Populate = "POPULATE",
	}

	local PopulateVia = {
		Guild = "GUILD",
		Rank  = "RANK",
	}
	local GuildActionQualifiers = {
		{ L["this_rank_only"], C.Colors.Blue, Util.Optional.empty() },
		{ L["this_rank_and_higher"], C.Colors.Green, Util.Optional.of(true) },
		{ L["this_rank_and_lower"], C.Colors.ItemLegendary, Util.Optional.of(false) },
	}

	--- @param list Models.List.List
	--- @param module Lists
	local function ListActionDisabled(_, list, module)
		return not CanEditConfiguration(module, list.configId)
	end

	local ListActionsMenuEntryBuilder =
		DropDown.EntryBuilder()
	        :nextlevel()
	            :add():text(function(_, list, _) return list.name end)
	                :checkable(false):title(true)
	            :add():text(L["clear"])
	                :checkable(false):arrow(false)
	                :disabled(ListActionDisabled)
	                :fn(function(_, _, module) module.listPriorityTab:ClearPriorities() end)
	            :add():text(format("%s and %s", L["clear"], L["randomize"]))
	                :checkable(false):arrow(true)
	                :disabled(ListActionDisabled)
	                :value(ListAction.Populate)
	            :add():text(L['bulk_manage_priorities'])
	                :checkable(false):arrow(false)
	                :disabled(ListActionDisabled)
	                :fn(function(_, list, module)
					if CanEditConfiguration(module, list.configId) then module.bulkManageFrame:Show() end
				end)
	        :nextlevel()
	            :add():set('special', ListAction.Populate)
	        :nextlevel()
	            :add():set('special', PopulateVia.Guild)
	        :nextlevel()
	            :add():set('special', PopulateVia.Rank)

	Lists.ListActionsMenuInitializer = DropDown.RightClickMenu(
		Util.Functions.True,
		ListActionsMenuEntryBuilder:build(),
		function(info, menu, level, entry, value)
			local self = menu.module
			--Logging:Warn("%s / %s / %s", tostring(level), Util.Objects.ToString(value), tostring(entry.special))
			if value == ListAction.Populate and entry.special == value then
				info.text = format("%s %s", L['via'], UIUtil.ColoredDecorator(C.Colors.Green):decorate(L['guild']))
				info.notCheckable = true
				info.hasArrow = true
				info.value = PopulateVia.Guild
				MSA_DropDownMenu_AddButton(info, level)
			elseif value == PopulateVia.Guild and entry.special == value then
				for rank, name in pairs(Util.Tables.Sort2(AddOn.GetGuildRanks(), true)) do
					info = MSA_DropDownMenu_CreateInfo()
					info.notCheckable = true
					info.text = name
					info.hasArrow = true
					info.value = { PopulateVia.Rank, rank }
					MSA_DropDownMenu_AddButton(info, level)
				end
			elseif Util.Objects.IsTable(value) and value[1] == PopulateVia.Rank and entry.special == value[1] then
				local rank = value[2]
				for _, qualifier in pairs(GuildActionQualifiers) do
					info = MSA_DropDownMenu_CreateInfo()
					info.notCheckable = true
					info.text = UIUtil.ColoredDecorator(qualifier[2]):decorate(qualifier[1])
					info.func = function()
						self.listPriorityTab:ClearAndPopulatePrioritiesViaGuild(rank, qualifier[3])
					end
					MSA_DropDownMenu_AddButton(info, level)
				end
			end
		end
	)
end
