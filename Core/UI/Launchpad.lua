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

local Width, Height, ListWidth = 880, 650, 180

function AddOn:Launchpad()
	if not self.launchpad then
		local f = UI:NewNamed('Frame', UIParent, 'LaunchpadPlatform', 'Launchpad', C.name, Width, Height, true)

		local sidebar = Theme.Fill(f.content, "BACKGROUND", Theme.Sidebar)
		sidebar:SetPoint("TOPLEFT", f.content, "TOPLEFT", 1, -1)
		sidebar:SetPoint("BOTTOMLEFT", f.content, "BOTTOMLEFT", 1, 1)
		sidebar:SetWidth(ListWidth - 1)

		local divider = Theme.Fill(f.content, "BORDER", Theme.Border)
		divider:SetPoint("TOPLEFT", sidebar, "TOPRIGHT")
		divider:SetPoint("BOTTOMLEFT", sidebar, "BOTTOMRIGHT")
		divider:SetWidth(1)

		f.modulesList = UI:New('ScrollList', f.content)
			:LineHeight(32)
			:LinePaddingLeft(10)
			:Size(ListWidth - 18, Height - 24)
			:Point(8, -12)
			:FontSize(13)
			:HideBorders()
		f.modulesList.showSelectionMark = true

		local scrollBar = f.modulesList.frame.ScrollBar
		scrollBar:Size(8, 0):Point("TOPRIGHT", 0, 0):Point("BOTTOMRIGHT", 0, 0)
		scrollBar.buttonUp:Hide()
		scrollBar.buttonDown:Hide()

		f.frames, f.currentFrame = {}, nil

		f:SetScript(
				"OnShow",
				function(self)
					self.modulesList:Update()
					if self.currentFrame and Util.Objects.IsFunction(self.currentFrame.OnShow) then
						self.currentFrame:OnShow()
					end
				end
		)


		-- sets the current displayed frame to passed frame
		f.SetCurrentFrame = function(self, frame)
			if self.currentFrame then
				self.currentFrame:Hide()
			end

			self.currentFrame = frame
			self.currentFrame:Show()

			-- make this "nicer"
			if self.currentFrame.isWide and self.nowWide ~= self.currentFrame.isWide then
				local width = Util.Objects.IsNumber(self.currentFrame.isWide) and self.currentFrame.isWide or 850
				self:SetWidth(width + ListWidth)
				self.nowWide = self.currentFrame.isWide
			elseif not self.currentFrame.isWide and self.nowWide then
				self:SetWidth(Width)
				self.nowWide = nil
			end

			if self.currentFrame.isWide then
				self.currentFrame:SetWidth(Util.Objects.IsNumber(self.currentFrame.isWide) and self.currentFrame.isWide or 850)
			end

			if Util.Objects.IsFunction(self.currentFrame.OnShow) then
				self.currentFrame:OnShow()
			end
		end

		-- sets the current module index, results in that frame being set to current and displayed
		f.SetModuleIndex = function(self, index)
			Logging:Trace("SetModuleIndex(%d)", tonumber(index))
			self:SetCurrentFrame(self.frames[index])
			self.modulesList:SetTo(index)
		end

		f.modulesList.SetListValue = function(_, index)
			Logging:Trace("SetListValue(%d)", tonumber(index))
			f:SetModuleIndex(index)
		end

		-- creates a module frame, adds to list, and returns the created frame
		f.AddModule = function(self, moduleName, displayName, withTitle)
			Logging:Trace("AddModuleFrame(%s, %s)", tostring(moduleName), tostring(displayName))
			local moduleFrame = CreateFrame("Frame", self:GetName() .. "_" .. moduleName, self.content or self)
			moduleFrame.moduleName = moduleName
			moduleFrame.displayName = Util.Objects.Default(displayName, moduleName)
			moduleFrame:SetSize(Width - ListWidth, Height - 16)
			moduleFrame:SetPoint("TOPLEFT", ListWidth, - 16)

			moduleFrame.CreateTitle = function(self)
				self.title = UI:New('Text', self, self.displayName, 20):Point(15, 5):Color(unpack(Theme.Text)):Top()
				return self
			end

			moduleFrame.SetWide = function(self, value)
				self.isWide = Util.Objects.IsEmpty(value) and true or value
				return self
			end

			local position = #self.frames + 1
			moduleFrame.moduleIndex = position

			self.modulesList.L[position] = moduleFrame.displayName
			self.frames[position] = moduleFrame

			if self:IsShown() then
				self.modulesList:Update()
			end

			if withTitle then moduleFrame:CreateTitle() end
			moduleFrame:Hide()
			return position, moduleFrame
		end


		self.launchpad = f
	end

	return self.launchpad
end

function AddOn:ApplyModules(moduleSuppliers)
	if self.launchpad then
		local sorted = Util.Tables.Sort(Util.Tables.Keys(moduleSuppliers))

		for _, name in pairs(sorted) do
			-- suppliers will be a tuple or {[module], [function], [boolean]}
			local metadata = moduleSuppliers[name]
			Logging:Trace("ApplyModules(%s) : %s, %s, %s", tostring(name), metadata[1]:GetName(), Util.Objects.ToString(metadata[2]), tostring(metadata[3]))

			local _, moduleFrame = self.launchpad:AddModule(metadata[1]:GetName(), name, true)
			moduleFrame:SetWide()
			moduleFrame.module = metadata[1]
			moduleFrame.banner = Theme.Fill(moduleFrame, "BACKGROUND", Theme.Surface)
			moduleFrame.banner:SetPoint("TOPLEFT", moduleFrame, "TOPLEFT", 1, -16)
			moduleFrame.banner:SetPoint("BOTTOMRIGHT", moduleFrame, "TOPRIGHT", -2, -36)

			moduleFrame.GetLaunchPad = function(self)
				return self:GetParent():GetParent()
			end

			-- enableDisableSupport (as button with callbacks through module prototype)
			if metadata[3] then
				moduleFrame.enable =
					UI:New('Checkbox', moduleFrame, L["enable"], metadata[1]:IsEnabled())
				        :Point("TOPRIGHT", moduleFrame.banner, "TOPRIGHT", -75, -1)
				        :Tooltip(format(L["enabled_generic_desc"], name))
						:Size(18,18):AddColorState():OnClick(
							function(self)
								self:GetParent().module:SetEnabled(nil, self:GetChecked())
							end
						)
			end


			metadata[2](moduleFrame)
		end
	end
end

function AddOn:PrepareForLaunch()
	if not self.supplements[1] then
		local configSupplements, lpadSupplements = self.supplements[2], self.supplements[3]
		-- build the launchpad
		self:Launchpad()
		-- add about information to launchpad
		self:AddAbout()
		-- apply configuration supplements, registering as necessary in appropriate layout
		self:ApplyConfiguration(configSupplements)
		-- apply modules, registering each as an additional layout
		self:ApplyModules(lpadSupplements)
		self.supplements[1] = true
	end
end

function AddOn:ToggleLaunchpad()
	self:PrepareForLaunch()

	local lpad = self:Launchpad()
	if lpad:IsVisible() then
		lpad:Hide()
	else
		lpad:Show()
	end
end

function AddOn:ShowLaunchpadAndSelect(fn)
	self:ToggleLaunchpad()
	if self.launchpad:IsVisible() then
		fn(self.launchpad)
	end
end