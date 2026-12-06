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
--- @type LibDialog
local Dialog = AddOn:GetLibrary("Dialog")

--- @type Sync
local Sync = AddOn:GetModule("Sync", true)

local function AddNameToList(l, name, class)
	l[name] = UIUtil.ClassColorDecorator(class):decorate(name)
end

function Sync:AvailableGuildTargets()
	local name, online, class, targets = nil, nil, nil, {}
	for i = 1, GetNumGuildMembers() do
		name, _, _, _, _, _, _, _, online,_,class = GetGuildRosterInfo(i)
		if online then
			AddNameToList(targets, AddOn:UnitName(name), class)
		end
	end

	return targets
end

function Sync:AvailableGroupTargets()
	local name, online, class, targets, groupCount = nil, nil, nil, {}, GetNumGroupMembers()
	for i = 1, groupCount do
		name, _, _, _, _, class, _, online = GetRaidRosterInfo(i)
		if Util.Objects.IsSet(name) and online then
			AddNameToList(targets, AddOn:UnitName(name), class)
		end
	end

	return targets
end

function Sync:AvailableSyncTargets()
	local targets = {}

	Util.Tables.CopyInto(targets, self:AvailableGuildTargets())
	Util.Tables.CopyInto(targets, self:AvailableGroupTargets())

	local playerName = AddOn:UnitName(AddOn.player.name)

	if not AddOn:DevModeEnabled() then
		targets[playerName] = nil
	else
		targets[playerName] = UIUtil.PlayerClassColorDecorator(playerName):decorate(playerName)
	end

	if next(targets) then
		-- add guild and group targets, which will processed dynamically if selected
		targets[C.guild] = UIUtil.ColoredDecorator(C.Colors.ItemUncommon):decorate(_G.GUILD)
		targets[C.group] = UIUtil.ColoredDecorator(C.Colors.ItemLegendary):decorate(_G.GROUP)
	end

	Logging:Trace("%s", Util.Objects.ToString(targets))

	return targets
end

function Sync.ConfirmSyncShow(data)
	Dialog:Spawn(C.Popups.ConfirmSync, data)
end

function Sync.ConfirmSyncOnShow(frame, data)
	UIUtil.DecoratePopup(frame)
	local sender, _, text = unpack(data)
	Logging:Trace("ConfirmSyncOnShow() : %s, %s", tostring(sender), tostring(text))
	frame.text:SetText(format(L["incoming_sync_message"], text, sender:GetName()))
end


function Sync:UpdateStatus(value, text)
	if not self:IsEnabled() or not self.frame then
		return
	end

	self.frame.statusBar:Update(value, text)
end

function Sync:OnDataTransmit(num, total)
	if not self:IsEnabled() or not self.frame then
		return
	end

	Logging:Debug("OnDataTransmit(%d, %d)", num, total)
	local pct = (num/total) * 100
	self.frame.statusBar:Update(
		pct,
		Util.Numbers.Round2(pct) .. "% - " ..
		Util.Numbers.Round2(num/1000) .."KB / "..
		Util.Numbers.Round2(total/1000) .. "KB"
	)

	if num == total then
		AddOn:Print(format(L["sync_complete"], AddOn.GetDateTime()))
		Logging:Debug("OnDataTransmit() : Data transmission complete")
	end
end

function Sync:IsVisible()
	return self.frame and self.frame:IsVisible()
end

local function CreateSelector(parent, module, key, title, tooltip, getOptions, sortByLabel, emptyText)
	local dropdown = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
	Theme.StyleNativeDropdown(dropdown)
	dropdown:SetDefaultText(title)
	dropdown:SetTooltip(function(tip) tip:SetText(tooltip) end)
	dropdown:SetupMenu(function(_, root)
		local options = getOptions(module)
		if module[key] and not options[module[key]] then module[key] = nil end
		if not next(options) then
			Theme.StyleMenuText(root:CreateTitle(emptyText))
			return
		end

		local choices = Util.Tables.Keys(options)
		table.sort(choices, function(a, b)
			local left, right = sortByLabel and options[a] or a, sortByLabel and options[b] or b
			return left:lower() < right:lower()
		end)
		for _, choice in ipairs(choices) do
			Theme.StyleMenuText(root:CreateRadio(options[choice], function(value) return module[key] == value end,
				function(value) module[key] = value end, choice))
		end
		if #choices > 12 then root:SetScrollMode(280) end
	end)
	return dropdown
end

function Sync:GetFrame()
	if not self.frame then
		local f = UI:NewNamed('Frame', UIParent, 'SyncPopup', self:GetName(), L['sync'], 430, 140, true)
		local footer = Theme.Fill(f.content, "BACKGROUND", Theme.Surface)
		footer:SetPoint("BOTTOMLEFT", 1, 1)
		footer:SetPoint("BOTTOMRIGHT", -1, 1)
		footer:SetHeight(42)

		local help =
			UI:New('Button', f.content, L["sync_header"])
				:Size(24, 24):Point("BOTTOMLEFT", f.content, "BOTTOMLEFT", 12, 10)
				:Tooltip(L["sync_detailed_description"])
		help:SetText("?")
		f.help = help

		f.type = CreateSelector(f.content, self, 'type', L['sync_type'], L['sync_type_desc'], self.HandlersSelect, true, L['none'])
		f.type:SetSize(180, 24)
		f.type:SetPoint("TOPLEFT", f.content, "TOPLEFT", 12, -18)
		f.target = CreateSelector(f.content, self, 'target', L['sync_target'], L['sync_target_desc'], self.AvailableSyncTargets,
			false, L['no_recipients_avail'])
		f.target:SetHeight(24)
		f.target:SetPoint("TOPLEFT", f.type, "TOPRIGHT", 12, 0)
		f.target:SetPoint("TOPRIGHT", f.content, "TOPRIGHT", -12, -18)

		local sync =
			UI:New('Button', f.content, L['sync']):Size(120, 24)
				:Point("BOTTOMRIGHT", f.content, "BOTTOMRIGHT", -12, 10)
		Theme.SetPrimary(sync)

		sync:SetScript(
			"OnClick",
			function()
				if not self.target then
					return AddOn:Print(L["sync_target_not_specified"])
				end
				if not self.type then
					return AddOn:Print(L["sync_type_not_specified"])
				end

				Logging:Debug("Sync() : %s, %s, %s", tostring(self.target), tostring(self.type), Util.Objects.ToString(self.handlers[self.type]))
				self:SendSyncSYN(self.target, self.type, self.handlers[self.type].send())
			end
		)
		f.sync = sync

		f.close:SetScript("OnClick", function() self:Disable() end)

		local statusBar = CreateFrame("StatusBar", nil, f.content)
		statusBar:SetHeight(6)
		statusBar:SetPoint("TOPLEFT", f.content, "TOPLEFT", 12, -80)
		statusBar:SetPoint("TOPRIGHT", f.content, "TOPRIGHT", -12, -80)
		statusBar:SetStatusBarTexture(UI.ResolveTexture("white"))
		statusBar:SetStatusBarColor(unpack(Theme.Accent))
		Theme.Fill(statusBar, "BACKGROUND", Theme.Raised):SetAllPoints()
		statusBar:SetMinMaxValues(0, 100)
		statusBar:Hide()

		statusBar.text = statusBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		statusBar.text:SetPoint("BOTTOM", statusBar, "TOP", 0, 4)
		Theme.SetFont(statusBar.text, 12)
		statusBar.text:SetTextColor(unpack(Theme.Text))
		statusBar.text:SetText("")

		statusBar.Reset = function(self)
			self:SetValue(0)
			self:Hide()
		end

		statusBar.Update = function(self, value, text)
			self:Show()
			if tonumber(value) then self:SetValue(value) end
			self.text:SetText(text)
		end

		f.statusBar = statusBar

		f.Update = function(self)
			self.type:GenerateMenu()
			self.target:GenerateMenu()
			self.statusBar:Reset()
		end

		self.frame = f
	end

	return self.frame
end

function Sync:Show()
	if self.frame then
		self.frame:Update()
		self.frame:Show()
	end
end

function Sync:Hide()
	if self.frame then
		self.frame:Hide()
	end
end
