--- @type AddOn
local _, AddOn = ...
local L, C  = AddOn.Locale, AddOn.Constants
--- @type LibLogging
local Logging =  AddOn:GetLibrary("Logging")
--- @type LibUtil
local Util = AddOn:GetLibrary("Util")
--- @type UI.Native
local UI = AddOn.Require('UI.Native')
local Theme = AddOn.Require('UI.Theme')
--- @type UI.Util
local UIUtil = AddOn.Require('UI.Util')
--- @type UI.ScrollingTable
local ST = AddOn.Require('UI.ScrollingTable')
--- @type UI.ScrollingTable.ColumnBuilder
local STColumnBuilder = AddOn.Package('UI.ScrollingTable').ColumnBuilder
--- @type UI.ScrollingTable.CellBuilder
local STCellBuilder = AddOn.Package('UI.ScrollingTable').CellBuilder
--- @type UI.MoreInfo
local MI = AddOn.Require('UI.MoreInfo')
--- @type UI.DropDown
local DropDown = AddOn.Require('UI.DropDown')
---@type LibDialog
local Dialog = AddOn:GetLibrary("Dialog")
--- @type Models.Player
local Player = AddOn.ImportPackage('Models').Player
--- @type Models.Item.DeferredItemAward
local DeferredItemAward = AddOn.Package('Models.Item').DeferredItemAward

--- @type LootAllocate
local LA = AddOn:GetModule('LootAllocate')

local GameTooltip = GameTooltip
local RightClickMenu, Enchanters

local function SortByCandidateValue(key, default)
	return ST.SortFn(function(row)
		local response = LA:CurrentEntry().candidates[row.name]
		local value = response and response[key]
		if type(default) == "number" then
			return tonumber(value) or default
		end
		return value or default
	end)
end

local ScrollColumns, ScrollColumnCells =
	ST.ColumnBuilder()
		:column(""):set("col", "class"):sortnext(4):width(20)                                  -- 1
			:comparesort(SortByCandidateValue("class", ""))
		:column(_G.NAME):set("col", "name"):width(155):defaultsort(STColumnBuilder.Ascending)   -- 2
			:comparesort(ST.SortFn(function(row) return row.name end))
		:column(L["response"]):set("col", "response"):width(210)                               -- 3
			:defaultsort(STColumnBuilder.Ascending):sortnext(4)
			:comparesort(function(...) return LA.SortByResponse(...) end)
		:column(L["priority_active"]):set("col", "pa"):width(100)                              -- 4
			:defaultsort(STColumnBuilder.Ascending):sortnext(5)
			:comparesort(function(...) return LA.SortByActivePrio(...) end)
		:column(L["priority_overall"]):set("col", "po"):sortnext(10):width(100)                -- 5
			:comparesort(function(...) return LA.SortByOverallPrio(...) end)
		:column(_G.ITEM_LEVEL_ABBR):set("col", "ilvl"):sortnext(7):width(45)                    -- 6
			:comparesort(SortByCandidateValue("ilvl", 0))
		:column(L["diff"]):set("col", "diff"):sortnext(2):width(40)                             -- 7
			:comparesort(SortByCandidateValue("diff", 0))
		:column(L["g1"]):set("col", "gear1"):width(20):align('CENTER')                         -- 8
		:column(L["g2"]):set("col", "gear2"):width(20):align('CENTER')                         -- 9
		:column(_G.ROLL):set("col", "roll"):sortnext(7):width(50):align('CENTER')              -- 10
			:comparesort(SortByCandidateValue("roll", 0))
	:build()


function LA:GetFrame()
	if not self.frame then
		local f = UI:NewNamed('Frame', UIParent, 'LootAllocate', self:GetName(), L['frame_loot_allocate'], 450, 492, true)
		f.close:Hide()
		f.keepOpenOnEscape = true

		f:SetScript("OnShow", function(_) self.sw:Restart() end)
		f:SetScript("OnHide", function(_) self.sw:Stop() end)

		RightClickMenu = MSA_DropDownMenu_Create(C.DropDowns.AllocateRightClick, f.content)
		Enchanters = MSA_DropDownMenu_Create(C.DropDowns.Enchanters, f.content)
		MSA_DropDownMenu_Initialize(RightClickMenu, self.RightClickMenu, "MENU")
		MSA_DropDownMenu_Initialize(Enchanters, function(...) self:EnchantersMenu(...) end)

		local st = ST.New(ScrollColumns, 15, 20, nil, f)
		st.frame:ClearAllPoints()
		st.frame:SetPoint("BOTTOMLEFT", f.content, "BOTTOMLEFT", 10, 52)
		st:RegisterEvents({
			["OnClick"] = function(_, cellFrame, data, _, row, realrow, _, _, button, ...)
				if button == C.Buttons.Right and row then
					RightClickMenu.name = data[realrow].name
					RightClickMenu.module = self
					MSA_ToggleDropDownMenu(1, nil, RightClickMenu, cellFrame, 0, 0)
				elseif button == C.Buttons.Left and row then
					MI.Update(f, data, realrow)
					f.Update(Util.Objects.Check((data and row), data[row].name, nil), true)
					if IsAltKeyDown() then
						Dialog:Spawn(C.Popups.ConfirmAward, self:GetItemAward(self.session, data[realrow].name))
					end
				end
				return false
			end,
			["OnEnter"] = function(_, _, data, _, row, realrow, _, _, _, ...)
				if row then
					MI.Update(f, data, realrow)
					f.Update(Util.Objects.Check((data and row), data[row].name, nil), true)
				end
				return false
			end,
			["OnLeave"] = function(_, _, data, _, row, _, _, _, _, ...)
				if row then
					MI.Update(f)
					f.Update(Util.Objects.Check((data and row), data[row].name, nil), false)
				end
				return false
			end,
		})
		st:SetFilter(function (...) return self:FilterFunc(...) end)
		st:EnableSelection(true)

		MI.EmbedWidgets(self:GetName(), f, MI.UpdateMoreInfoWithLootStats)

		local item = UI:New('IconBordered', f.content,  "Interface/ICONS/INV_Misc_QuestionMark")
		item:SetMultipleScripts({
            OnEnter = function()
	            if not self:HaveLootTable() then return end
	            UIUtil:CreateHypertip(self:CurrentEntry().link)
	            GameTooltip:AddLine("")
	            GameTooltip:AddLine(L["always_show_tooltip_howto"], nil, nil, nil, true)
	            GameTooltip:Show()
            end,
            OnLeave = function() UIUtil:HideTooltip() end,
            OnClick = function()
	            if not self:HaveLootTable() then return end
	            if IsModifiedClick() then
		            HandleModifiedItemClick(self:CurrentEntry().link);
	            end

	            if item.lastClick and GetTime() - item.lastClick <= 0.5 then
		            local moduleSettings = AddOn:ModuleSettings(self:GetName())
		            moduleSettings.alwaysShowTooltip = not moduleSettings.alwaysShowTooltip
		            self:Update()
				else
		            item.lastClick = GetTime()
	            end
            end
        })
		item:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -20)
		item:SetSize(50,50)
		f.itemIcon = item
		f.itemTooltip = UIUtil.CreateGameTooltip(self:GetName(), f.content)

		local itemText = f.content:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
		Theme.SetFont(itemText, 16, true)
		itemText:SetPoint("TOPLEFT", item, "TOPRIGHT", 10, 0)
		itemText:SetText("")
		f.itemText = itemText

		-- the list to which this item corresponds
		local itemList= f.content:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
		Theme.SetFont(itemList, 16, true)
		itemList:SetPoint("TOPLEFT", itemText, "BOTTOMLEFT", 0, -5)
		itemList:SetTextColor(unpack(Theme.Accent))
		itemList:SetText("")
		f.itemList = itemList

		local ilvl = f.content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		Theme.SetFont(ilvl, 13)
		ilvl:SetPoint("TOPLEFT", itemList, "BOTTOMLEFT", 0, -4)
		ilvl:SetTextColor(1, 1, 1)
		ilvl:SetText("")
		f.itemLvl = ilvl

		local state = f.content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		Theme.SetFont(state, 13)
		state:SetPoint("LEFT", ilvl, "RIGHT", 5, 0)
		state:SetTextColor(0, 1, 0, 1)
		state:SetText("")
		f.itemState = state

		local owner = {}
		owner.icon = UI:New('ButtonIcon', f.content, nil, "Interface/InventoryItems/WoWUnknownItem01")
		owner.icon:SetPoint("LEFT", state, "RIGHT", 5, 0)
		owner.icon:SetSize(15,15)
		owner.icon:Hide()
		owner.text = f.content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		Theme.SetFont(owner.text, 13)
		owner.text:SetPoint("LEFT", owner.icon, "RIGHT", 5, 0)
		owner.text:Hide()
		f.owner = owner

		local type = f.content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		Theme.SetFont(type, 13)
		type:SetPoint("TOPLEFT", ilvl, "BOTTOMLEFT", 0, -4)
		type:SetTextColor(unpack(Theme.Muted))
		type:SetText("")
		f.itemType  = type

		local footer = Theme.Fill(f.content, "BACKGROUND", Theme.Surface)
		footer:SetPoint("BOTTOMLEFT", f.content, "BOTTOMLEFT", 1, 1)
		footer:SetPoint("BOTTOMRIGHT", f.content, "BOTTOMRIGHT", -1, 1)
		footer:SetHeight(42)

		local timerText = f.content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		Theme.SetFont(timerText, 13)
		timerText:SetPoint("LEFT", footer, "LEFT", 12, 0)
		timerText:SetTextColor(unpack(Theme.Accent))
		timerText:Hide()
		f.responseTimerText = timerText

		-- abort button
		local abort = UI:New('Button', f.content)
		abort:SetText(_G.CLOSE)
		Theme.SetSecondary(abort, true)
		abort:SetPoint("BOTTOMRIGHT", f.content, "BOTTOMRIGHT", -12, 10)
		abort:SetScript("OnClick", function()
			if AddOn:IsMasterLooter() and self:HaveUnawardedItems() then
				Dialog:Spawn(C.Popups.ConfirmAbort)
			else
				self:EndSession(true)
			end
		end)
		f.abort = abort

		-- filter
		local filter = CreateFrame("DropdownButton", nil, f.content, "WowStyle1DropdownTemplate")
		filter:SetSize(100, 24)
		filter:SetPoint("RIGHT", f.abort, "LEFT", -10, 0)
		f.filterBorder = Theme.StyleNativeDropdown(filter)
		filter:OverrideText(_G.FILTER)
		filter:SetTooltip(function(tooltip) tooltip:SetText(L["deselect_responses"]) end)
		filter:SetupMenu(function(_, root) self:BuildFilterMenu(root) end)
		f.filter = filter

		-- disenchant
		local disenchant = UI:New('Button', f.content):Tooltip(L["enchanter_select"])
		disenchant:SetText(_G.ROLL_DISENCHANT)
		disenchant:SetPoint("RIGHT", f.filter, "LEFT", -10, 0)
		disenchant:SetScript("OnClick", function(self) MSA_ToggleDropDownMenu(1, nil, Enchanters, self, 0, 0)  end)
		f.disenchant = disenchant

		local award  = f.content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		Theme.SetFont(award, 13)
		award:SetPoint("TOPRIGHT", f.content, "TOPRIGHT", -14, -22)
		award:SetText(L["item_awarded_to"])
		award:SetTextColor(unpack(Theme.Accent))
		award:Hide()
		f.awardString = award

		local awardPlayer = f.content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		Theme.SetFont(awardPlayer, 13)
		awardPlayer:SetPoint("TOPRIGHT", f.awardString, "BOTTOMRIGHT", 0, -4)
		awardPlayer:SetText("PlayerName")
		awardPlayer:SetTextColor(1, 1, 1, 1)
		awardPlayer:Hide()
		f.awardStringPlayer = awardPlayer

		local awardTexture= f.content:CreateTexture()
		awardTexture:SetTexture("Interface/ICONS/INV_Misc_QuestionMark")
		awardTexture.SetNormalTexture = function(self, tex) self:SetTexture(tex) end
		awardTexture.GetNormalTexture = function(self) return self end
		awardTexture:SetPoint("RIGHT", f.awardStringPlayer , "LEFT")
		awardTexture:SetSize(15, 15)
		awardTexture:Hide()
		f.awardStringPlayer.classIcon = awardTexture

		-- Session toggle
		local sessionToggle = CreateFrame("Frame", "SessionToggleFrame", f.content)
		sessionToggle:SetWidth(40)
		sessionToggle:SetHeight(f:GetHeight())
		sessionToggle:SetPoint("TOPRIGHT", f, "TOPLEFT", -2, 0)
		f.sessionToggleFrame = sessionToggle

		-- todo : may not need this if we don't alter stuff based upon response
		f.Update = function(name, userResponse) end

		self.sessionButtons = {}
		self.frame = f
	end

	return self.frame
end

function LA:UpdateSessionButtons()
	for session, entry in pairs(self.lootTable) do
		self.sessionButtons[session] =
			self:UpdateSessionButton(session, entry.texture, entry.link, entry.awarded)
	end
end

-- if button not present for session, then creates one and associates with session
-- any newly created or existing button is then updated to reflect the status
function LA:UpdateSessionButton(session, texture, link, awarded)
	local btn = self.sessionButtons[session]
	if not btn then
		btn = UI:NewNamed('IconBordered', self.frame.sessionToggleFrame, "AllocateButton".. session , texture)
		if session == 1 then
			btn:SetPoint("TOPRIGHT", self.frame.sessionToggleFrame)
		elseif mod(session, 10) == 1 then
			btn:SetPoint("TOPRIGHT", self.sessionButtons[session - 10], "TOPLEFT", -2, 0)
		else
			btn:SetPoint("TOP", self.sessionButtons[session - 1], "BOTTOM", 0, -2)
		end
		btn:SetScript("Onclick", function() self:SwitchSession(session) end)
	end

	-- then update it
	btn:SetNormalTexture(texture or "Interface/InventoryItems/WoWUnknownItem01")
	local lines = { format(L["click_to_switch_item"], link) }
	if awarded then tinsert(lines, L["item_has_been_awarded"]) end
	if session == self.session then
		btn:SetBorderColor(Theme.Accent)
	elseif awarded then
		btn:SetBorderColor("green")
	else
		btn:SetBorderColor(Theme.Border)
	end
	local brightness = session ~= self.session and awarded and 0.72 or 1
	btn:GetNormalTexture():SetVertexColor(brightness, brightness, brightness)
	btn:SetScript("OnEnter", function(self) UIUtil.ShowTooltip(self, nil, nil, unpack(lines)) end)
	return btn
end

function LA:GetItemStatus(item)
	if not item then
		return ""
	end

	GameTooltip:SetOwner(UIParent, "ANCHOR_NONE")
	GameTooltip:SetHyperlink(item)

	local text = ""
	if GameTooltip:NumLines() > 1 then
		local line = _G[GameTooltip:GetName() .. 'TextLeft2']
		local t = line:GetText() or ""
		--Logging:Warn("GetItemStatus() : %s", t)
		if Util.Strings.IsSet(t) then
			-- looking for the text being colored 'green', check both inline and via the font's color
			-- https://warcraft.wiki.gg/wiki/API_FontInstance_GetTextColor
			if strfind(t, "cFF 0FF 0") or Util.Tables.Equals({0, 1, 0, 1}, (line.GetTextColor and {line:GetTextColor()} or {})) then
				text = t
			end
		end
	end
	GameTooltip:Hide()
	return text
end

function LA:Hide()
	if self.frame then
		self.frame:Hide()
	end
end

function LA:Show()
	Logging:Trace("Show()")
	if self.frame and self.lootTable[self.session] then
		self.frame:Show()
		self:SwitchSession(self.session)
	else
		AddOn:Print(L["session_not running"])
	end
end

function LA:SwitchSession(session)
	--- @type  Models.Item.LootAllocateEntry
	local entry = self:GetEntry(session)
	Logging:Trace("SwitchSession(%d) : %s", session, tostring(entry.owner))

	self.session = session
	self.frame.itemIcon:SetNormalTexture(entry.texture)
	self.frame.itemIcon:SetBorderColor("purple")
	self.frame.itemText:SetText(entry.link)
	self.frame.itemState:SetText(self:GetItemStatus(entry.link))

	local itemList = AddOn:ListsModule():GetActiveListAndPriority(entry:GetEquipmentLocation())
	self.frame.itemList:SetText(itemList and itemList.name or L['unknown'])
	self.frame.itemLvl:SetText(_G.ITEM_LEVEL_ABBR..": " .. entry:GetLevelText())
	self.frame.itemType:SetText(entry:GetTypeText())

	if entry.owner then
		local player = Player:Get(entry.owner)
		-- in this case, currently owned by a player
		if player and not player:IsUNK() then
			UIUtil.ClassIconFn()(self.frame.owner.icon, player.class)
			self.frame.owner.icon:Show()
			self.frame.owner.text:SetText(player:GetShortName())
			local color = UIUtil.GetClassColor(player.class)
			self.frame.owner.text:SetTextColor(color.r, color.g, color.b, color.a)
			self.frame.owner.text:Show()
		-- otherwise, it's a creature or testing
		else
			-- stupid hack to use different icon for testing purposes
			if strfind(entry.owner:upper(), "TEST") then
				self.frame.owner.icon:SetNormalTexture("Interface/ICONS/INV_Misc_EngGizmos_swissArmy")
			else
				self.frame.owner.icon:SetNormalTexture("Interface/ICONS/Achievement_Boss_Illidan")
			end
			self.frame.owner.icon:Show()
			self.frame.owner.text:SetText(entry.owner)
			self.frame.owner.text:SetTextColor(C.Colors.ItemArtifact:GetRGBA())
			self.frame.owner.text:Show()
		end
	else
		self.frame.owner.icon:Hide()
		self.frame.owner.text:Hide()
	end

	self:UpdateSessionButtons()

	self:Update(true)
end

function LA:GetScrollingTableCells()
	if not ScrollColumnCells then
		--- @type UI.ScrollingTable.CellBuilder
		local CellBuilder = STCellBuilder()
		for _, col in ipairs(ScrollColumns) do
			local cell = CellBuilder:cell(""):set('col', col.col)
			local method = 'SetCell' .. Util.Strings.UcFirst(col.col)
			if self[method] then
				cell:DoCellUpdate(ST.DoCellUpdateFn(function(...) self[method](self, ...) end))
			end
		end
		ScrollColumnCells = CellBuilder:build()
	end

	return ScrollColumnCells
end

function LA:BuildScrollingTable()
	if self.frame then
		Logging:Trace("BuildScrollingTable()")

		local rows, cells = {}, self:GetScrollingTableCells()
		for name in pairs(self:CurrentEntry().candidates) do
			rows[#rows + 1] = {name = name, cols = cells}
		end

		local st = self.frame.st
		for _, column in ipairs(st.cols) do
			column.sort = column.col == "response" and STColumnBuilder.Ascending or nil
		end
		st:SetData(rows)
		st:ClearSelection()
		st.scrollframe.ScrollBar:SetValue(0)
	end
end

LA.SortByResponse =
	ST.SortFn(
		function(row)
			local cr = LA:CurrentEntry().candidates[row.name]
			return cr and AddOn:GetResponse(cr.response).sort or 9999
		end
	)

LA.SortByActivePrio =
	ST.SortFn(
		function(row)
			local name, entry = row.name, LA:CurrentEntry()
			local _, priority = AddOn:ListsModule():GetActiveListAndPriority(entry:GetEquipmentLocation(), name)
			return priority or 9999
		end
	)

LA.SortByOverallPrio =
	ST.SortFn(
       function(row)
	       local name, entry = row.name, LA:CurrentEntry()
	       local _, priority = AddOn:ListsModule():GetOverallListAndPriority(entry:GetEquipmentLocation(), name)
	       return priority or 9999
       end
	)

--
-- SetCellX BEGIN
--
-- these functions will be automatically discovered and injected into ST cell values
-- based up the column definitions (col value)
--
function LA:SetCellClass(_, frame, data, _, _, realrow)
	local name = data[realrow].name
	local class = self:GetCandidateResponse(self.session, name).class
	UIUtil.ClassIconFn()(frame, class)
end

function LA:SetCellName(_, frame, data, _, _, realrow)
	local name = data[realrow].name
	frame.text:SetText(AddOn.Ambiguate(name))
	local r = self:GetCandidateResponse(self.session, name)
	if r.class then
		local c = UIUtil.GetClassColor(r.class)
		frame.text:SetTextColor(c.r, c.g, c.b, c.a)
	end
end

function LA:SetCellResponse(_, frame, data, _, _, realrow, _, _, _, ...)
	local name = data[realrow].name
	local cresponse = self:GetCandidateResponse(self.session, name)
	local response = AddOn:GetResponse(cresponse.response)
	local text = response.text
	local unit = AddOn:FindGroupUnit(name)
	local playerMap = select(4, UnitPosition("player"))
	local candidateMap = unit and select(4, UnitPosition(unit))
	if AddOn.CanRead(playerMap) and AddOn.CanRead(candidateMap)
		and playerMap and candidateMap and playerMap ~= candidateMap then
		text = text.." ("..L["out_of_instance"]..")"
	end
	frame.text:SetText(text)
	frame.text:SetTextColor(response.color:GetRGBA())
end

-- Priority (Active)
function LA:SetCellPa(_, frame, data, _, _, realrow)
	local name, entry = data[realrow].name, self:CurrentEntry()
	local _, priority = AddOn:ListsModule():GetActiveListAndPriority(entry:GetEquipmentLocation(), name)
	frame.text:SetText(tostring(priority and priority or '?'))
	frame.text:SetTextColor(C.Colors.MageBlue:GetRGB())
end

-- Priority (Overall)
function LA:SetCellPo(_, frame, data, _, _, realrow)
	local name, entry = data[realrow].name, self:CurrentEntry()
	local _, priority = AddOn:ListsModule():GetOverallListAndPriority(entry:GetEquipmentLocation(), name)
	frame.text:SetText(tostring(priority and priority or '?'))
	frame.text:SetTextColor(C.Colors.ItemArtifact:GetRGB())
end

function LA:SetCellIlvl(_, frame, data, _, _, realrow)
	local name = data[realrow].name
	local cresponse = self:GetCandidateResponse(self.session, name)
	frame.text:SetText(Util.Numbers.Round2(cresponse.ilvl, 2) or Util.Numbers.Round2(cresponse.ilvl))
end

function LA:SetCellDiff(_, frame, data, _, _, realrow)
	local name = data[realrow].name
	local cresponse = self:GetCandidateResponse(self.session, name)
	frame.text:SetText(cresponse.diff)
	frame.text:SetTextColor(AddOn.GetDiffColor(cresponse.diff))
end

function LA:SetCellGear(frame, name, gearSlot)
	local gear = self:GetCandidateResponse(self.session, name)[gearSlot]
	if gear then
		UIUtil.ItemIconFn()(frame, gear)
		frame:Show()
	else
		frame:Hide()
	end
end

function LA:SetCellGear1(_, frame, data, _, _, realrow, column, _, _, ...)
	self:SetCellGear(frame, data[realrow].name, data[realrow].cols[column].col)
end

function LA:SetCellGear2(_, frame, data, _, _, realrow, column, _, _, ...)
	self:SetCellGear(frame, data[realrow].name, data[realrow].cols[column].col)
end

function LA:SetCellRoll(_, frame, data, _, _, realrow)
	local name = data[realrow].name
	local cresponse = self:GetCandidateResponse(self.session, name)
	frame.text:SetText(cresponse.roll or "")
end
--
-- SetCellX END
--

local UPDATE_THRESHOLD_IN_MS = 1500.0 -- 1.5 seconds

--- Only updates if the currently viewed session is the one specified
function LA:UpdateIfSession(session)
	if self.session == tonumber(session) then
		self:Update()
	end
end

local function ResponseDeadline(timer, deadline)
	if timer then
		if deadline == nil then return timer.deadline end
		return deadline
	end
end

function LA:UpdateResponseTimer(entry)
	local text = self.frame.responseTimerText
	if not self:IsEnabled() or not AddOn:IsMasterLooter() or not entry or entry.awarded then
		text:Hide()
		return
	end

	local latest, queued, pending, timed = 0, 0, false, entry.responseTimer
	for _, candidate in pairs(entry.candidates) do
		local timer = candidate.responseTimer
		if timer == nil then timer = entry.responseTimer end
		local awaitingResponse = candidate.response == C.Responses.Announced or candidate.response == C.Responses.Wait
		local deadline = awaitingResponse and ResponseDeadline(timer, candidate.responseDeadline)
		local rollDeadline = ResponseDeadline(candidate.rollTimer, candidate.rollDeadline)
		timed = timed or timer or candidate.rollTimer
		pending = pending or awaitingResponse or candidate.rollTimer
		if (awaitingResponse and deadline == false) or rollDeadline == false then queued = queued + 1 end
		latest = math.max(latest, deadline or 0, rollDeadline or 0)
	end
	if not timed then
		text:Hide()
		return
	end

	local remaining = latest - GetServerTime()
	local status = remaining > 0 and format(L["loot_response_time_remaining"], remaining)
		or L[pending and "loot_responses_pending" or "loot_responses_closed"]
	if queued > 0 then
		status = format(L["loot_responses_with_queue"], status, queued)
	end
	text:SetText(status)
	text:Show()
end

function LA:Update(forceUpdate)
	local elapsed = self.sw:Elapsed()
	forceUpdate = Util.Objects.Default(forceUpdate, false)
	--Logging:Trace('Update(%s, %.2f)', tostring(forceUpdate), elapsed)

	if not self.frame then return end

	local entry = self:CurrentEntry()
	self:UpdateResponseTimer(entry)
	if not entry then
		Logging:Warn("Update() : No Loot Table entry for session %d", self.session)
		return
	end

	-- if not a forced update, check to see if time elapsed has exceeded threshold
	if not forceUpdate and (elapsed < UPDATE_THRESHOLD_IN_MS) then
		return
	end

	--Logging:Trace('Update(%s, %.2f) : Proceeding with update. Unawarded Items ? %s', tostring(forceUpdate), elapsed, tostring(self:HaveUnawardedItems()))

	-- doing an actual update, restart timer
	self.sw:Restart()
	local st = self.frame.st
	-- Keep the last sort order while filtering and repainting the current candidate data.
	st:DoFilter()
	st:Refresh()

	if entry.awarded then
		local cr = entry:GetCandidateResponse(entry.awarded)
		self.frame.awardString:SetText(L["item_awarded_to"])
		self.frame.awardString:Show()
		self.frame.awardStringPlayer:SetText(AddOn.Ambiguate(entry.awarded))
		local c = UIUtil.GetClassColor(cr.class)
		self.frame.awardStringPlayer:SetTextColor(c.r, c.g, c.b, c.a)
		self.frame.awardStringPlayer:Show()
		UIUtil.ClassIconFn()(self.frame.awardStringPlayer.classIcon, cr.class)
		self.frame.awardStringPlayer.classIcon:Show()
	else
		self.frame.awardString:Hide()
		self.frame.awardStringPlayer:Hide()
		self.frame.awardStringPlayer.classIcon:Hide()
	end

	if AddOn:IsMasterLooter() then
		if self:HaveUnawardedItems() then
			self.frame.abort:SetText(L["abort"])
		else
			self.frame.abort:SetText(_G.CLOSE)
		end
	else
		self.frame.abort:SetText(_G.CLOSE)
	end

	self.frame.filterBorder:SetColorTexture(unpack(#st.filtered < #st.data and Theme.Accent or Theme.Border))

	local alwaysShowTooltip = AddOn:ModuleSettings(self:GetName()).alwaysShowTooltip
	if alwaysShowTooltip then
		self.frame.itemTooltip:SetOwner(self.frame.content, "ANCHOR_NONE")
		self.frame.itemTooltip:SetHyperlink(entry.link)
		self.frame.itemTooltip:Show()
		self.frame.itemTooltip:SetPoint("TOP", self.frame, "TOP", 0, 0)
		self.frame.itemTooltip:SetPoint("RIGHT", self.sessionButtons[#self.lootTable], "LEFT", 0, 0)
	else
		self.frame.itemTooltip:Hide()
	end
end

-- this stuff is stupid and ugly
do
	-- R(esponse)G(roup)
	local RG = {
		AwardFor       = "AWARD_FOR",
		ChangeResponse = "CHANGE_RESPONSE",
		Reannounce     = "REANNOUNCE",
		RequestRoll    = "REQUESTROLL",
	}

	-- R(esponse)C(ategory)
	local RC = {
		Candidate = "CANDIDATE",
		Group     = "GROUP",
		Roll      = "ROLL",
		Response  = "RESPONSE",
	}

	local function EndsWithRegEx(value, find)
		return value:find('_' .. find .. '$')
	end

	local function StartsWithRegEx(value, find)
		return value:find('^' .. find)
	end

	function LA.SolicitResponseText(candidate, category, self)
		if not Util.Objects.IsString(_G.MSA_DROPDOWNMENU_MENU_VALUE) then return end

		local ddMenuValue, text = _G.MSA_DROPDOWNMENU_MENU_VALUE, ""
		if category == RC.Candidate or EndsWithRegEx(ddMenuValue, RC.Candidate) then
			text = UIUtil.PlayerClassColorDecorator(candidate):decorate(AddOn.Ambiguate(candidate))
		elseif category == RC.Group or EndsWithRegEx(ddMenuValue, RC.Group) then
			text = _G.FRIENDS_FRIENDS_CHOICE_EVERYONE
		elseif category == RC.Roll or EndsWithRegEx(ddMenuValue, RC.Roll) then
			text = _G.ROLL .. ": "  .. (self:GetCandidateResponse(self.session, candidate).roll or "")
		elseif category == RC.Response or EndsWithRegEx(ddMenuValue, RC.Response) then
			local entry = self:CurrentEntry()
			local cresponse = entry:GetCandidateResponse(candidate)
			local response = AddOn:GetResponse(cresponse.response)
			text = L["response"] .. " : " ..
					UIUtil.ColoredDecorator(response.color or {1, 1, 1}):decorate(response.text or "")
		else
			Logging:Warn("unexpected category or dropdown menu values - %s, %s",
			             tostring(category), tostring(ddMenuValue))
		end

		return text
	end

	function LA.SolicitResponseRollPrint(target, thisItem, isRoll)
		Logging:Debug("SolicitResponseRollPrint(%s, %s, %s)", tostring(target), tostring(thisItem), tostring(isRoll))

		local itemText = Util.Objects.Check(thisItem, L["this_item"], L["all_unawarded_items"])
		if isRoll then
			AddOn:Print(format(L["requested_rolls_for_i_from_t"], itemText, target))
		else
			AddOn:Print(format(L["reannounced_i_to_t"], itemText, target))
		end
	end

	--- @param self LootAllocate
	function LA.SolicitResponseButton(candidate, thisItem, self)
		if not Util.Objects.IsString(_G.MSA_DROPDOWNMENU_MENU_VALUE) then return end

		local namePred, sesPred
		if thisItem then
			sesPred = function(session)
				local e1 = self:GetEntry(session)
				local e2 = self:GetEntry(self.session)
				return session == self.session or (not e1.awarded and AddOn.ItemIsItem(e1.link, e2.link))
			end
		else
			sesPred = function(session) return not self:GetEntry(session).awarded end
		end

		local ddMenuValue = _G.MSA_DROPDOWNMENU_MENU_VALUE
		local isRoll = StartsWithRegEx(ddMenuValue, RG.RequestRoll) and true or false

		if EndsWithRegEx(ddMenuValue, RC.Candidate) then
			namePred = candidate
		elseif EndsWithRegEx(ddMenuValue, RC.Group) then
			namePred = true
		elseif EndsWithRegEx(ddMenuValue, RC.Roll) then
			namePred = function(name)
				local r1 = self:GetCandidateResponse(self.session, name)
				local r2 = self:GetCandidateResponse(self.session, candidate)
				return r1.roll == r2.roll
			end
		elseif EndsWithRegEx(ddMenuValue, RC.Response) then
			namePred = function(name)
				local r1 = self:GetCandidateResponse(self.session, name)
				local r2 = self:GetCandidateResponse(self.session, candidate)
				return r1.response == r2.response
			end
		else
			Logging:Warn("unexpected dropdown menu value - '%s' ", tostring(ddMenuValue))
		end

		-- No auto-pass on isRoll, which may be wrong but could be useful in case where you just want to distribute
		-- item based upon random rolls
		local noAutopass = thisItem and (EndsWithRegEx(ddMenuValue, RC.Candidate) or isRoll) and true or false
		if thisItem then
			self:SolicitResponse(namePred, sesPred, isRoll, noAutopass)
			LA.SolicitResponseRollPrint(LA.SolicitResponseText(candidate, nil, self), thisItem, isRoll)
		else
			local target = LA.SolicitResponseText(candidate, nil, self)
			Dialog:Spawn(C.Popups.ConfirmReannounceItems, {
				target = target,
				isRoll = isRoll,
				func = function()
					self:SolicitResponse(namePred, sesPred, isRoll, noAutopass)
					LA.SolicitResponseRollPrint(target, thisItem, isRoll)
				end
			})
		end
	end

	function LA.SolicitResponseCategoryEntry(builder, category)
		builder
			:add():checkable(false):arrow(true)
				:set('onValue', function() return Util.Objects.In(_G.MSA_DROPDOWNMENU_MENU_VALUE, RG.Reannounce, RG.RequestRoll) end)
				:set('value', function() return _G.MSA_DROPDOWNMENU_MENU_VALUE .. "_" .. category end)
				:text(function(candidate, _, self) return LA.SolicitResponseText(candidate, category, self) end)
	end

	local RightClickEntriesBuilder =
		DropDown.EntryBuilder()
				-- level 1
		        :nextlevel()
			        :add():text(function(name) return AddOn.Ambiguate(name) end)
			            :set('isTitle', true):checkable(false):disabled(true)
			        :add():text(""):checkable(false):disabled(true)
			        :add():text(L['award']):checkable(false)
				        :fn(
							function(name, _, self)
								Dialog:Spawn(C.Popups.ConfirmAward, AddOn:LootAllocateModule():GetItemAward(self.session, name))
							end
						)
			        :add():text(L["award_for"]):value(RG.AwardFor):checkable(false):arrow(true)
					:add():text(L["award_later"]):checkable(false)
						:disabled(
							function(_, _, self)
								local laEntry = AddOn:LootAllocateModule():GetEntry(self.session)
								local ltEntry = AddOn:MasterLooterModule():GetLootTableEntry(self.session)
								return (not laEntry or laEntry.awarded) or (not ltEntry or ltEntry:GetLootLedgerEntry():isPresent())
							end
						)
						:fn(
							function(name, _, self)
								Dialog:Spawn(
									C.Popups.ConfirmAwardLater,
									DeferredItemAward(
										self.session,
										AddOn:LootAllocateModule():GetEntry(self.session).link
									)
								)
							end
						)
					:add():text(""):checkable(false):disabled(true)
			        :add():text(L["change_response"]):value(RG.ChangeResponse):checkable(false):arrow(true)
			        :add():text(L["reannounce"]):value(RG.Reannounce):checkable(false):arrow(true)
			        :add():text(L["add_rolls"]):checkable(false)
				        :fn(
							function(_)
								AddOn:LootAllocateModule():DoRandomRolls()
							end
						)
			        :add():text(_G.REQUEST_ROLL):value(RG.RequestRoll):checkable(false):arrow(true)
			        :add():text(L["remove_from_consideration"]):checkable(false)
				        :fn(
							function(name, _, self)
								AddOn:Send(AddOn.masterLooter, C.Commands.ChangeResponse, self.session, name, C.Responses.Removed)
							end
						)
				-- level2
		        :nextlevel()
			        :add():set('special', RG.AwardFor)
			        :add():set('special', RG.ChangeResponse)

	-- Reannounce/Reroll entries
	-- e.g. Reannounce -> Candidate, Reroll -> Response, etc.
	LA.SolicitResponseCategoryEntry(RightClickEntriesBuilder, RC.Candidate)
	LA.SolicitResponseCategoryEntry(RightClickEntriesBuilder, RC.Group)
	LA.SolicitResponseCategoryEntry(RightClickEntriesBuilder, RC.Roll)
	LA.SolicitResponseCategoryEntry(RightClickEntriesBuilder, RC.Response)

	RightClickEntriesBuilder
		-- level 3
		:nextlevel()
			:add():checkable(false):set('isTitle', true)
				:set('onValue',
	                 function()
		                 local ddMenuValue = _G.MSA_DROPDOWNMENU_MENU_VALUE
		                 return Util.Objects.IsString(ddMenuValue) and
								(StartsWithRegEx(ddMenuValue, RG.RequestRoll) or StartsWithRegEx(ddMenuValue, RG.Reannounce))
					end
				)
				:text(function(candidate, _, self) return LA.SolicitResponseText(candidate, nil, self) end)
				:fn(function(candidate, _, self) return LA.SolicitResponseButton(candidate, true, self) end)
			:add():checkable(false)
				:set('onValue',
		             function()
			             local ddMenuValue = _G.MSA_DROPDOWNMENU_MENU_VALUE
			             return Util.Objects.IsString(ddMenuValue) and
					             (StartsWithRegEx(ddMenuValue, RG.RequestRoll) or StartsWithRegEx(ddMenuValue, RG.Reannounce))
		             end
				)
				:text(
					function()
						local ddMenuValue = _G.MSA_DROPDOWNMENU_MENU_VALUE
						if Util.Objects.IsString(ddMenuValue) and StartsWithRegEx(ddMenuValue, RG.RequestRoll) then
							return L["this_item"] .. " (" .. _G.REQUEST_ROLL .. ")"
						else
							return L["this_item"]
						end
					end
				)
				:fn(function(candidate, _, self) return LA.SolicitResponseButton(candidate, true, self) end)
			:add():checkable(false)
				:set('onValue',
		             function()
			             local ddMenuValue = _G.MSA_DROPDOWNMENU_MENU_VALUE
			             return Util.Objects.IsString(ddMenuValue) and
					             (StartsWithRegEx(ddMenuValue, RG.RequestRoll) or StartsWithRegEx(ddMenuValue, RG.Reannounce)) and
					             (EndsWithRegEx(ddMenuValue, RC.Candidate) or EndsWithRegEx(ddMenuValue, RC.Group))
		             end
				)
				:text(
					function()
						local ddMenuValue = _G.MSA_DROPDOWNMENU_MENU_VALUE
						if Util.Objects.IsString(ddMenuValue) and StartsWithRegEx(ddMenuValue, RG.RequestRoll)  then
							return L["all_unawarded_items"] .. " (" .. _G.REQUEST_ROLL .. ")"
						else
							return L["all_unawarded_items"]
						end
					end
				)
				:fn(function(candidate, _, self) return LA.SolicitResponseButton(candidate, false, self) end)

	LA.RightClickEntries = RightClickEntriesBuilder:build()

	LA.RightClickMenu = DropDown.RightClickMenu(
			function() return AddOn:IsMasterLooter() end,
			LA.RightClickEntries,
			function(info, menu, level, entry, value)
				local candidateName, self = menu.name, menu.module
				if value == RG.AwardFor and entry.special == value then
					local reasonCount = self.db.profile.awardReasons.numAwardReasons
					for k, v in ipairs(self.db.profile.awardReasons) do
						if k > reasonCount then break end
						info.text = v.text
						info.notCheckable = true
						info.colorCode = UIUtil.RGBToHexPrefix(v.color:GetRGBA())
						info.func = function()
							Dialog:Spawn(C.Popups.ConfirmAward, self:GetItemAward(self.session, candidateName, v))
						end
						MSA_DropDownMenu_AddButton(info, level)
					end
				elseif value == RG.ChangeResponse and entry.special == value then
					local v
					for i = 1, AddOn:GetButtonCount() do
						v = AddOn:GetResponse(i)
						info.text = v.text
						info.colorCode = UIUtil.RGBToHexPrefix(v.color:GetRGBA())
						info.notCheckable = true
						info.func = function()
							AddOn:Send(AddOn.masterLooter, C.Commands.ChangeResponse, self.session, candidateName, i)
						end
						MSA_DropDownMenu_AddButton(info, level)
					end

					local passResponse = AddOn:MasterLooterModule().db.profile.responses.PASS
					info.text = passResponse.text
					info.colorCode = UIUtil.RGBToHexPrefix(passResponse.color:GetRGBA())
					info.notCheckable = true
					info.func = function()
						AddOn:Send(AddOn.masterLooter, C.Commands.ChangeResponse, self.session, candidateName, C.Responses.Pass)
					end

					MSA_DropDownMenu_AddButton(info, level)
					MSA_DropDownMenu_CreateInfo()
				end
			end
	)
end

function LA:BuildFilterMenu(root)
	local settings = AddOn:ModuleSettings(self:GetName())
	settings.filters = settings.filters or {}
	local filters = settings.filters
	local function IsSelected(key) return filters[key] end
	local function Toggle(key)
		filters[key] = not filters[key]
		self:Update(true)
	end
	local function AddFilter(key, label)
		Theme.StyleMenuText(root:CreateCheckbox(label, IsSelected, Toggle, key))
	end
	local function AddResponse(key)
		local response = AddOn:GetResponse(key)
		AddFilter(key, UIUtil.ColoredDecorator(response.color):decorate(response.text))
	end

	Theme.StyleMenuText(root:CreateTitle(_G.GENERAL))
	AddFilter("showPlayersCantUseTheItem", L["candidates_cannot_use"])
	root:CreateDivider()
	Theme.StyleMenuText(root:CreateTitle(L["responses"]))
	for button = 1, AddOn:GetButtonCount() do
		AddResponse(button)
	end
	AddFilter("STATUS", "|cffde34e2" .. L["Status texts"] .. "|r")
	AddResponse(C.Responses.Default)
	AddResponse(C.Responses.AutoPass)
	AddResponse(C.Responses.Pass)
end

function LA:FilterFunc(_, row)
	local settings = AddOn:ModuleSettings(LA:GetName())
	if not settings.filters then
		settings.filters = {}
	end

	local filters, entry, include = settings.filters, self:CurrentEntry(), true
	local cresponse = entry.candidates[row.name]
	if not cresponse then return false end

	if not filters.showPlayersCantUseTheItem then
		include = not AddOn:AutoPassCheck(cresponse.class, entry.equipLoc, entry.typeId, entry.subTypeId, entry.classes)
	end

	local response = cresponse.response
	if include then
		if Util.Objects.In(response, C.Responses.AutoPass, C.Responses.Pass) or Util.Objects.IsNumber(response) then
			include = filters[response]
		else
			include = filters['STATUS']
		end
	end

	return include
end

function LA:EnchantersMenu(_, level)
	if level == 1 then
		local added = false
		local info = MSA_DropDownMenu_CreateInfo()

		for name in AddOn:GroupIterator() do
			local player = Player:Get(name)
			if player.enchanter then
				info.text =
					UIUtil.ClassColorDecorator(player.class):decorate(AddOn.Ambiguate(player:GetName())) ..
					"(" .. tostring(player.enchanterLvl) .. ")"
				info.notCheckable = true
				info.func = function()
					for _, reason in ipairs(self.db.profile.awardReasons) do
						if Util.Objects.Default(reason.disenchant, false) then
							Dialog:Spawn(C.Popups.ConfirmAward, self:GetItemAward(self.session, name, reason))
							return
						end
					end
				end

				added = true
				MSA_DropDownMenu_AddButton(info, level)
			end
		end

		if not added then
			info.text = L["no_enchanters_found"]
			info.notCheckable = true
			info.isTitle = true
			MSA_DropDownMenu_AddButton(info, level)
		end
	end
end
