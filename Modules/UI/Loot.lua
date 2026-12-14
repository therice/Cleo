--- @type AddOn
local _, AddOn = ...
local L, C  = AddOn.Locale, AddOn.Constants
--- @type LibLogging
local Logging =  AddOn:GetLibrary("Logging")
--- @type LibUtil
local Util =  AddOn:GetLibrary("Util")
--- @type UI.Native
local UI = AddOn.Require('UI.Native')
local Theme = AddOn.Require('UI.Theme')
--- @type UI.Util
local UIUtil = AddOn.Require('UI.Util')
--- @type Loot
local Loot = AddOn:GetModule('Loot')

local ENTRY_HEIGHT, MAX_ENTRIES, MIN_BUTTON_WIDTH = 116, 6, 48
local ENTRY_GAP, ENTRY_INSET = 6, 8
local ITEM_INSET, ICON_SIZE, BUTTON_GAP = 9, 64, 6
local RESPONSE_LEFT, RESPONSE_BOTTOM = ICON_SIZE + 2 * ITEM_INSET, 22
local GameTooltip = GameTooltip

---@class Loot.Entry
local Entry = AddOn.Class('Loot.Entry')
function Entry:initialize(type)
	self.type = Util.Objects.Default(type, 'default')
end

function Entry:Create(id, parent)
	self.width = parent:GetWidth()
	self.frame = CreateFrame("Frame", AddOn:Qualify('LootEntryFrame', tostring(id)), parent)
	self.frame:SetWidth(self.width)
	self.frame:SetHeight(ENTRY_HEIGHT)
	local background = Theme.Fill(self.frame, "BACKGROUND", Theme.Surface)
	background:SetAllPoints(self.frame)
	UI.LayerBorder(self.frame, 1, unpack(Theme.Border))

	-- icon for the item
	self.icon = UI:New('IconBordered', self.frame)
	self.icon:SetBorderColor()
	self.icon:SetSize(ICON_SIZE, ICON_SIZE)
	self.icon:SetPoint("TOPLEFT", self.frame, "TOPLEFT", ITEM_INSET, -8)
	self.icon:SetMultipleScripts({
         OnEnter = function()
             if not self.item.link then return end
             UIUtil:CreateHypertip(self.item.link)
             GameTooltip:AddLine("")
             GameTooltip:AddLine(L["always_show_tooltip_howto"], nil, nil, nil, true)
             GameTooltip:Show()
         end,
         OnClick = function()
             if not self.item.link then return end
             if IsModifiedClick() then
                 HandleModifiedItemClick(self.item.link)
             end
             if self.icon.lastClick and GetTime() - self.icon.lastClick <= 0.5 then
	             local moduleSettings = AddOn:ModuleSettings(Loot:GetName())
	             moduleSettings.alwaysShowTooltip = not moduleSettings.alwaysShowTooltip
                 Loot:Update()
             else
                 self.icon.lastClick = GetTime()
             end
         end,
     })

	-- for overlay when there are multiple of same item
	self.itemCount = self.icon:CreateFontString(nil, "OVERLAY", "NumberFontNormalLarge")
	Theme.SetFont(self.itemCount, 16, true)
	local fileName = self.itemCount:GetFont()
	if fileName then self.itemCount:SetFont(fileName, 16, "OUTLINE") end
	self.itemCount:SetJustifyH("RIGHT")
	self.itemCount:SetPoint("BOTTOMRIGHT", self.icon, "BOTTOMRIGHT", -2, 2)
	self.itemCount:SetText("error")

	-- buttons
	self.buttons = {}

	-- item text
	self.itemText = self.frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	Theme.SetFont(self.itemText, 16, true)
	self.itemText:SetPoint("TOPLEFT", self.icon, "TOPRIGHT", 9, -1)
	self.itemText:SetTextColor(unpack(Theme.Text))
	self.itemText:SetText("")

	-- the associated list for equipment and player's priority
	self.listWithPrio = self.frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	Theme.SetFont(self.listWithPrio, 13)
	self.listWithPrio:SetPoint("TOPLEFT", self.itemText, "BOTTOMLEFT", 1, -4)
	self.listWithPrio:SetTextColor(unpack(Theme.Muted))
	self.listWithPrio:SetText("")

	-- item level
	self.itemLvl = self.frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	Theme.SetFont(self.itemLvl, 13)
	self.itemLvl:SetPoint("TOPLEFT", self.listWithPrio, "BOTTOMLEFT", 1, -2)
	self.itemLvl:SetTextColor(unpack(Theme.Muted))
	self.itemLvl:SetText("")

	self.timer = CreateFrame("Frame", nil, self.frame)
	self.timer:SetHeight(12)
	self.timer:SetPoint("BOTTOMLEFT", self.frame, "BOTTOMLEFT", ITEM_INSET, 5)
	self.timer:SetPoint("BOTTOMRIGHT", self.frame, "BOTTOMRIGHT", -ITEM_INSET, 5)

	self.timeoutBar = CreateFrame("StatusBar", nil, self.timer, "TextStatusBar")
	self.timeoutBar:SetHeight(3)
	self.timeoutBar:SetPoint("LEFT", self.timer, "LEFT")
	self.timeoutBar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
	self.timeoutBar:SetStatusBarColor(unpack(Theme.Accent))
	local track = Theme.Fill(self.timeoutBar, "BACKGROUND", Theme.Raised)
	track:SetAllPoints(self.timeoutBar)
	self.timeoutBar:SetMinMaxValues(0, 60)
	self.timer:SetScript(
		"OnUpdate",
		function(_, elapsed)
			local item = self.item
			if item.responsePending or item.responseFailed or type(item.timeLeft) ~= "number" then return end
			if item.responseDeadline then item.timeLeft = item.responseDeadline - GetServerTime() end
			local bar = self.timeoutBar
			if item.timeLeft <= 0 then
				bar.text:SetText(L["timeout"])
				bar:SetValue(0)
				return Loot:OnRoll(self, C.Responses.Timeout)
			end
			if not item.responseDeadline then item.timeLeft = item.timeLeft - elapsed end
			bar.text:SetText(_G.CLOSES_IN .. ": " .. ceil(item.timeLeft))
			bar:SetValue(item.timeLeft)
		end
	)

	self.timeoutBar.text = self.timer:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	Theme.SetFont(self.timeoutBar.text, 12)
	self.timeoutBar.text:SetPoint("RIGHT", self.timer, "RIGHT")
	self.timeoutBar.text:SetTextColor(unpack(Theme.Muted))
	self.timeoutBar.text:SetText("")
	self.timeoutBar:SetPoint("RIGHT", self.timeoutBar.text, "LEFT", -8, 0)
end

function Entry:SetWidth(width)
	self.frame:SetWidth(width)
	self.width = width
end

function Entry:Show()
	self.frame:Show()
end

function Entry:Hide()
	self.frame:Hide()
end

--- @param item Models.Item.LootEntry
function Entry:Update(item)
	if not item then
		Logging:Warn("Update() : no item provided")
		return
	end

	--- @type Models.Item.LootEntry
	self.item = item
	self.itemText:SetText(
		(item.isRoll and (_G.ROLL .. ": ") or "") ..
		AddOn.GetItemTextWithCount(item.link or "error", #self.item.sessions)
	)
	self.icon:SetNormalTexture(self.item.texture or "Interface\\InventoryItems\\WoWUnknownItem01")
	self.itemCount:SetText(#self.item.sessions > 1 and tostring(#self.item.sessions) or "")
	Loot.UpdateItemText(self)
	Loot.UpdateListAndPriority(self)

	if type(item.timeLeft) == "number" then
		self.timeoutBar:SetMinMaxValues(0, math.max(1, item.timeLeft))
		if item.responseDeadline then
			item.timeLeft = math.max(0, item.responseDeadline - GetServerTime())
			self.timeoutBar:SetValue(item.timeLeft)
			self.timeoutBar.text:SetText(_G.CLOSES_IN .. ": " .. item.timeLeft)
		end
		self.timer:Show()
	else
		self.timer:Hide()
	end

	self:UpdateButtons()
	self:Show()
end

function Entry:UpdateButtons()
	local b = self.buttons
	local numButtons, buttons, ordering = AddOn:GetButtonCount(), AddOn:GetButtons(), AddOn:GetButtonOrder()
	local width = RESPONSE_LEFT + ITEM_INSET + numButtons * BUTTON_GAP
	-- +1 to numButtons is for mapping to the pass button
	Util.Tables.Push(ordering, numButtons + 1)
	for i, index in ipairs(ordering) do
		if i > numButtons then
			b[i] = b[i] or UI:NewNamed('Button', self.frame, format('%s_Button_Pass', self.frame:GetName()))
			b[i]:SetText(UIUtil.ColoredDecorator(C.Colors.Salmon):decorate(_G.PASS))
			b[i]:SetMultipleScripts({
                OnEnter = function() Loot.UpdateItemResponders(self, C.Responses.Pass, b[i]) end,
                OnLeave = function() UIUtil:HideTooltip() end,
                OnClick = function() Loot:OnRoll(self, C.Responses.Pass) end,
            })
		else
			local text = buttons[index].text
			b[i] = b[i] or UI:NewNamed('Button', self.frame, format('%s_Button_%s', self.frame:GetName(), gsub(text, " ", "")))
			-- this is kind of ugly, but ...
			b[i]:SetText(UIUtil.ColoredDecorator(buttons[index].color):decorate(text))
			b[i]:SetMultipleScripts({
                OnEnter = function()
                    Loot.UpdateItemResponders(self, index, b[i])
                    Loot.UpdateItemText(self)
                end,
                OnLeave = function()
                    UIUtil:HideTooltip()
                    Loot.UpdateItemText(self)
                end,
                -- this sends the player's response (index) to ML
                OnClick = function() Loot:OnRoll(self, index) end,
            })
		end

		b[i]:SetWidth(b[i]:GetTextWidth() + 16)
		if b[i]:GetWidth() < MIN_BUTTON_WIDTH then b[i]:SetWidth(MIN_BUTTON_WIDTH) end
		width = width + b[i]:GetWidth()
		if i == 1 then
			b[i]:SetPoint("BOTTOMLEFT", self.frame, "BOTTOMLEFT", RESPONSE_LEFT, RESPONSE_BOTTOM)
		else
			b[i]:SetPoint("LEFT", b[i-1], "RIGHT", BUTTON_GAP, 0)
		end
		b[i]:Show()
	end
	-- Check if we've more buttons than we should
	if #b > numButtons + 1 then
		for i = numButtons + 2, #b do b[i]:Hide() end
	end
	self.width = width
	self.width = math.max(self.width, 90 + self.itemText:GetStringWidth())
	self.width = math.max(self.width, 99 + self.itemLvl:GetStringWidth())
	self.width = math.max(self.width, 90 + self.listWithPrio:GetStringWidth())
	self:UpdateResponseControls()
end

function Entry:UpdateResponseControls()
	local pending = self.item.responsePending
	for _, button in ipairs(self.buttons) do
		button:SetEnabled(not pending)
	end
	if pending or self.item.responseFailed then
		self.timeoutBar:SetValue(0)
		self.timeoutBar.text:SetText(pending and L["response_sending"] or L["response_send_failed"])
		self.timer:Show()
	end
end

---@class Loot.EntryManager
local EntryManager = AddOn.Class('Loot.EntryManger')
function EntryManager:initialize()
	self.numEntries = 0
	self.entries    = {}
	self.pool       = {}
end

local function GetFromPool(self, type)
	if not self.pool[type] then return nil end
	local t = next(self.pool[type])
	if t then
		Util.Tables.Set(self.pool, type, t, nil)
		return t
	end
	return nil
end

--- @param item Models.Item.LootEntry
--- @return Loot.Entry
function EntryManager:GetEntry(item)
	if not item then
		Logging:Warn("GetEntry(%s) : No such item", Util.Objects.ToString(item))
		return
	end
	if self.entries[item] then
		return self.entries[item]
	end

	--- @type Loot.Entry
	local entry
	if item.isRoll then
		entry = GetFromPool(self, 'roll')
	else
		entry = GetFromPool(self, 'default')
	end

	if entry then
		entry:Update(item)
	else
		if item.isRoll then
			entry = self:CreateRollEntry(item)
		else
			entry = self:CreateEntry(item)
		end
	end

	entry:SetWidth(entry.width)
	entry:Show()
	self.numEntries = self.numEntries + 1
	entry.position = self.numEntries
	self.entries[self.numEntries] = entry
	self.entries[item] = entry
	return entry
end

function EntryManager:CreateEntry(item)
	local entry = Entry()
	entry:Create(self.numEntries + 1, Loot.frame.responseList.content)
	entry:Update(item)
	return entry
end

function EntryManager:CreateRollEntry(item)
	local entry = Entry('roll')
	entry:Create(self.numEntries + 1, Loot.frame.responseList.content)
	entry.UpdateButtons = function(entry)
		local b = entry.buttons
		if not b[1] then
			local roll = UI:New('Button', entry.frame, _G.ROLL)
			roll:SetWidth(math.max(60, roll:GetTextWidth() + 16))
			roll:SetPoint("BOTTOMLEFT", entry.frame, "BOTTOMLEFT", RESPONSE_LEFT, RESPONSE_BOTTOM)
			roll:SetScript("OnClick", function() Loot:OnRoll(entry, C.Responses.Roll) end)
			Theme.SetPrimary(roll)
			b[1] = roll

			local pass = UI:New('Button', entry.frame, _G.PASS)
			pass:SetWidth(math.max(60, pass:GetTextWidth() + 16))
			pass:SetPoint("LEFT", roll, "RIGHT", BUTTON_GAP, 0)
			pass:SetScript("OnClick", function() Loot:OnRoll(entry, C.Responses.Pass) end)
			b[2] = pass
		end
		local roll, pass = b[1], b[2]
		roll:Enable()
		roll:Show()
		pass:Show()

		entry.rollResult = entry.rollResult or entry.frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
		Theme.SetFont(entry.rollResult, 16, true)
		entry.rollResult:SetPoint("LEFT", roll, "RIGHT", 8, 0)
		entry.rollResult:SetTextColor(unpack(Theme.Text))
		entry.rollResult:SetText("")
		entry.rollResult:Hide()

		entry.width = math.max(250, 104 + roll:GetWidth() + pass:GetWidth())
		entry.width = math.max(entry.width, 90 + entry.itemText:GetStringWidth())
		entry.width = math.max(entry.width, 99 + entry.itemLvl:GetStringWidth())
		entry.width = math.max(entry.width, 90 + entry.listWithPrio:GetStringWidth())

	end
	entry.DisableButtons = function(entry)
		-- disable roll button
		entry.buttons[1]:Disable()
		-- disable pass button
		entry.buttons[2]:Hide()
	end
	entry.SetResult = function(entry, roll)
		entry.rollResult:SetText(roll)
		entry.rollResult:Show()
	end
	entry:Update(item)
	return entry
end

function EntryManager:Update()
	local frame = Loot.frame
	local scroll = frame.responseList
	local max = 0
	for i, entry in ipairs(self.entries) do
		if entry.width > max then max = entry.width end
		if i == 1 then
			entry.frame:SetPoint("TOPLEFT", scroll.content, "TOPLEFT", ENTRY_INSET, -ENTRY_GAP)
		else
			entry.frame:SetPoint("TOPLEFT", self.entries[i-1].frame, "BOTTOMLEFT", 0, -ENTRY_GAP)
		end
		entry.position = i
	end
	local count = #self.entries
	local visible = math.min(count, MAX_ENTRIES)
	local overflow = count > visible
	local contentWidth = max + 2 * ENTRY_INSET
	local width = contentWidth + (overflow and 20 or 0)
	local height = visible * (ENTRY_HEIGHT + ENTRY_GAP) + ENTRY_GAP
	frame:SetSize(width, height)
	scroll:Size(width, height)
	scroll.content:SetWidth(contentWidth)
	scroll:Height(count * (ENTRY_HEIGHT + ENTRY_GAP) + ENTRY_GAP)
	scroll.ScrollBar:SetShown(overflow)
	if not overflow then scroll.ScrollBar:SetTo(0) end

	for _, entry in ipairs(self.entries) do
		entry:SetWidth(max)
	end
end

function EntryManager:Recycle(entry)
	Logging:Trace("Recycle() : recycling %s", tostring(entry.type))
	if entry then
		entry:Hide()
	end

	if not Util.Tables.ContainsKey(self.pool, entry.type) then
		Util.Tables.Set(self.pool, entry.type, {})
	end
	Util.Tables.Set(self.pool, entry.type, entry, true)
	tDeleteItem(self.entries, entry)
	Util.Tables.Remove(self.entries, entry.item)
	self.numEntries = self.numEntries - 1
end

function EntryManager:RecycleAll()
	Logging:Trace("RecycleAll(BEGIN) : %d", Util.Tables.Count(self.entries))

	-- make a copy so we're not dealing with a mutating entry list
	-- as a result of removals
	--
	-- we add two entries to table on creation, one for index and one for the item
	-- they both point to same entry, so only go after the numeric index
	local copy = Util.Tables.CopyFilter(
		self.entries,
		function(_, k)
			return Util.Objects.IsNumber(k)
		end,
		true
	)

	for _, entry in pairs(copy) do
		self:Recycle(entry)
	end

	Logging:Trace("RecycleAll(COMPLETE) : %d", Util.Tables.Count(self.entries))
end

-- singleton, capture it now
Loot.EntryManager = EntryManager()

function Loot:GetFrame()
	if not self.frame then
		Logging:Trace("GetFrame() : building loot frame")
		local f = UI:NewNamed('Frame', UIParent, 'Loot', self:GetName(),  L["frame_loot"], 550, 400, true)
		f.keepOpenOnEscape = true
		f.itemTooltip = UIUtil.CreateGameTooltip(self:GetName(), f.content)
		f.close:Hide()
		f.scale:Hide()
		f.responseList = UI:New('ScrollFrame', f.content)
			:Point("TOPLEFT", f.content, "TOPLEFT")
			:MouseWheelRange(ENTRY_HEIGHT + ENTRY_GAP)
		f.responseList:LayerBorder(0)

		self.frame = f
	end
	return self.frame
end

function Loot:Show()
	if self.frame then
		self.frame:Show()
		self:Update()
	end
end

function Loot:Hide()
	if self.frame then
		self.frame:Hide()
	end
end

function Loot:Update()
	Logging:Trace("Update()")

	local synchronized = Util.Tables.FindFn(self.items, function(item) return item.responseDeadline ~= nil end)
	local numEntries = 0
	for _, item in pairs(self.items) do
		-- All cards in a timed batch must be reachable before their shared deadline.
		if not synchronized and numEntries >= MAX_ENTRIES then break end
		if not item.rolled then
			numEntries = numEntries + 1
			self.EntryManager:GetEntry(item)
		end
	end

	if numEntries == 0 then return self:Disable() end

	self.EntryManager:Update()

	-- this pins an item tooltip to the left of the 1st item with a link to the 1st item
	local first, alwaysShowTooltip = self.EntryManager.entries[1], AddOn:ModuleSettings(self:GetName()).alwaysShowTooltip
	if first and alwaysShowTooltip then
		self.frame.itemTooltip:SetOwner(self.frame.content, "ANCHOR_NONE")
		self.frame.itemTooltip:SetHyperlink(first.item.link)
		self.frame.itemTooltip:Show()
		self.frame.itemTooltip:SetPoint("TOPRIGHT", self.frame.responseList, "TOPLEFT", ENTRY_INSET, -ENTRY_GAP)
	else
		self.frame.itemTooltip:Hide()
	end
end

---@param entry Loot.Entry
function Loot.UpdateItemText(entry)
	local item = entry.item
	entry.itemLvl:SetText(
		"Level " .. item:GetLevelText() .." |cff7fffff".. item:GetTypeText() .. "|r"
	)
end

function Loot.UpdateListAndPriority(entry)
	local list, prio =
		AddOn:ListsModule():GetActiveListAndPriority(
			entry.item:GetEquipmentLocation()

		)

	entry.listWithPrio:SetText(
		format(
			"|cFFE6CC80%s|r (%s |cFFE6CC80%s|r)",
			(list and list.name or L['unknown']),
			L["priority"],
			prio and tostring(prio) or "?"
		)
	)
end

--- @param entry  Loot.Entry
--- @param response any
--- @param owner any widget to which to anchor
function Loot.UpdateItemResponders(entry, response, owner)
	if entry and entry.item and response then
		local responders = entry.item.responders and entry.item.responders[response] or nil
		if responders and Util.Tables.Count(responders) > 0 then
			local text = {}
			for _, responder in pairs(Util.Tables.Sort(Util.Tables.Copy(responders), function (a, b) return a < b end )) do
				Util.Tables.Push(
					text,
					UIUtil.PlayerClassColorDecorator(responder):decorate(AddOn.Ambiguate(responder))
				)
			end

			if #text > 0 then
				--UIUtil.ShowTooltipLines(unpack(text))
				UIUtil.ShowTooltip(owner, {"ANCHOR_BOTTOM", 0, 0}, nil, unpack(text))
			end
		elseif AddOn:TestModeEnabled() then
			UIUtil.ShowTooltip(owner, {"ANCHOR_BOTTOM", 0, 0}, nil, unpack({format('Player #1 (%s)', tostring(response))}))
		end
	end
end