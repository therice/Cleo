--- @type AddOn
local _, AddOn = ...
local C = AddOn.Constants
-- @type LibLogging
local Logging = AddOn:GetLibrary('Logging')
--- @type LibUtil
local Util =  AddOn:GetLibrary("Util")
--- @type UI.Native
local NativeUI = AddOn.Require('UI.Native')
--- @type UI.Native.Widget
local BaseWidget = AddOn.ImportPackage('UI.Native').Widget
--- @class UI.Widgets.Slider
local Slider = AddOn.Package('UI.Widgets'):Class('Slider', BaseWidget)
---@type UI.Util
local UIUtil = AddOn.Require('UI.Util')
local Theme = AddOn.Require('UI.Theme')

local GameTooltip = GameTooltip

function Slider:initialize(parent, name, horizontal, width, height, x, y, relativePoint, minVal, maxVal, defVal, text)
	BaseWidget.initialize(self, parent, name)
	self.horizontal = Util.Objects.IsBoolean(horizontal) and horizontal or false
	self.width = width
	self.height = height
	self.x = x
	self.y = y
	self.relativePoint = relativePoint
	self.minVal = minVal
	self.maxVal = maxVal
	self.defVal = defVal or self.maxVal
	self.text = text or ""
end

function Slider:Create()
	local themed = Theme.IsAppliedTo(self.parent)
	local slider = CreateFrame("Slider", self.name, self.parent)
	slider:SetOrientation(self.horizontal and "HORIZONTAL" or "VERTICAL")
	slider.IsVertical = not self.horizontal
	if self.horizontal then slider:SetSize(144, 10) else slider:SetSize(10, 144) end

	slider.Text = slider:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	slider.Text:SetPoint("BOTTOM", slider, "TOP", 0, 1)
	slider.Text:SetText(self.text)
	slider.text = slider.Text
	slider:SetValueStep(1)

	slider.Low = slider:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	if self.horizontal then
		slider.Low:SetPoint("TOPLEFT", slider, "BOTTOMLEFT", -2,- 3)
	else
		slider.Low:SetPoint("TOPLEFT", slider, "TOPRIGHT", 1, -1)
	end

	slider.High = slider:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	if self.horizontal then
		slider.High:SetPoint("TOPRIGHT", slider,"BOTTOMRIGHT", 2,-3)
	else
		slider.High:SetPoint("BOTTOMLEFT", slider, "BOTTOMRIGHT", 1, 1)
	end

	local r, g, b, a = unpack(themed and Theme.Border or {0.24, 0.25, 0.3, 1})
	BaseWidget.Border(slider, r, g, b, a, 1, self.horizontal and 1 or 0, self.horizontal and 0 or 1)
	if themed then
		local track = Theme.Fill(slider, "BACKGROUND", Theme.Raised)
		track:SetAllPoints(slider)
	end

	slider.Thumb = slider:CreateTexture()
	if themed then
		slider.Thumb:SetColorTexture(unpack(Theme.Accent))
	else
		slider.Thumb:SetColorTexture(0.44, 0.45, 0.50, 0.7)
	end
	if self.horizontal then slider.Thumb:SetSize(16,8) else slider.Thumb:SetSize(8,16) end
	slider:SetThumbTexture(slider.Thumb)

	if not self.horizontal then
		slider.Low:Hide()
		slider.High:Hide()
		slider.Text:Hide()
	end

	slider:SetScript("OnMouseWheel", SliderOnMouseWheel)
	slider.ShowTooltip = Slider.ShowTooltip
	slider.HideTooltip = Slider.HideTooltip
	slider.ReloadTooltip = Slider.ReloadTooltip
	slider:SetScript("OnEnter", self.ShowTooltip)
	slider:SetScript("OnLeave", self.HideTooltip)

	BaseWidget.Mod(
		slider,
		'SetText', Slider.SetText,
		'Tooltip', Slider.SetTooltip,
		'EditBox', Slider.WithEditBox,
		'OnDatasourceConfigured', Slider.OnDatasourceConfigured,
		'NoValueOnTooltip', Slider.NoValueOnTooltip
	)

	slider.Range = Slider.Range
	slider.SetTo = Slider.SetTo
	slider.OnChange = Slider.OnChange
	slider.Obey = Slider.SetObey

	slider._Size = slider.Size
	slider.Size = Slider.SetSize

	slider._SetEnabled = slider.SetEnabled
	slider.SetEnabled = Slider.SetEnabled

	for _, label in ipairs({slider.Text, slider.Low, slider.High}) do
		if themed then
			Theme.SetFont(label, label == slider.Text and 12 or 11)
			label:SetTextColor(unpack(Theme.Muted))
		else
			local path, _, flags = label:GetFont()
			label:SetFont(path, 10, flags)
		end
	end

	if self.width and self.height then
		slider:Size(self.width, self.height)
	end

	if self.relativePoint and self.x and self.y then
		slider:SetPoint(self.relativePoint, self.x, self.y)
	end

	if self.minVal and self.maxVal then
		slider:Range(self.minVal, self.maxVal)
	end

	if self.defVal or self.maxVal then
		slider:SetTo(self.defVal or self.maxVal)
	end

	return slider
end

function Slider.SetEnabled(self, enabled)
	self:_SetEnabled(enabled)
	if self.editBox then
		self.editBox:SetEnabled(enabled)
	end
end

function Slider.OnDatasourceConfigured(self)
	-- remove any currently configured callback function
	self:OnChange(Util.Functions.Noop)
	-- set the current value
	self:SetTo(tonumber(self.ds:Get()))
	-- establish callback for setting db value
	self:OnChange(
		function(self, value)
			local v = Util.Numbers.Round2(value)
			self.ds:Set(v)
			self:SetTo(v)
		end
	)
end

function Slider.Range(self, min, max, hideRange)
	-- Logging:Debug("Slider.Range()")
	self.Low:SetText(min)
	self.High:SetText(max)
	self:SetMinMaxValues(min, max)
	if not self.IsVertical then
		self.Low:SetShown(not hideRange)
		self.High:SetShown(not hideRange)
	end
	return self
end

function Slider.WithEditBox(self)
	if not self.editBox then
		local themed = Theme.IsAppliedTo(self)
		self.editBox =
			NativeUI:New('EditBox', self:GetParent(), nil, true)
				:Point("CENTER", self, "CENTER", 0, themed and -18 or -15)
				:Size(50, themed and 16 or 10)
		if not themed then
			self.editBox:ColorBorder(C.Colors.ItemArtifact:GetRGB())
			self.editBox:SetFontObject(GameFontHighlightSmall)
		end
		self.editBox:SetJustifyH("CENTER")
		self.editBox:SetScript(
				"OnEnterPressed",
				function(eb)
					self:SetValue(tonumber(eb:GetText()))
				end
		)
	end

	return self
end

function Slider.SetSize(self, size)
	if self:GetOrientation() == "VERTICAL" then
		self:SetHeight(size)
	else
		self:SetWidth(size)
	end
	return self
end

function Slider.NoValueOnTooltip(self)
	self.tipNoValue = true
	return self
end

function Slider.SetTooltip(self, title, ...)
	self.tipTitle = title
	self.tipLines = {...}
	return self
end

function Slider.ShowTooltip(self)
	-- Logging:Debug("Slider.ShowTooltip()")
	local lines = Util.Tables.Copy(self.tipLines or {})
	if not Util.Objects.Default(self.tipNoValue, false) then
		Util.Tables.Push(lines, {self:GetValue(), 0.90, 0.80, 0.50})
	end
	-- Logging:Debug("Slider.ShowTooltip() : %s, %s", tostring(self.tipTitle), Util.Objects.ToString(lines))
	UIUtil.ShowTooltip(self, nil, self.tipTitle, unpack(lines))
end

function Slider.HideTooltip(self)
	GameTooltip:Hide()
end

function Slider.ReloadTooltip(self)
	if GameTooltip:IsVisible() then
		self:HideTooltip()
		self:ShowTooltip()
	end
end

function Slider.SetText(self, text)
	self.text:SetText(text)
	return self
end

function Slider.SetTo(self, value)
	-- Logging:Debug("SetTo(%s)", tostring(value))
	if not value then
		local _, max = self:GetMinMaxValues()
		value = max
	end
	self:SetValue(value)
	if self.editBox then self.editBox:SetText(value) end
	self:ReloadTooltip()
	return self
end

function Slider.OnChange(self, func)
	self:SetScript("OnValueChanged",func)
	return self
end

function Slider.SetObey(self, val)
	self:SetObeyStepOnDrag(val)
	return self
end

NativeUI:RegisterWidget('Slider', Slider)