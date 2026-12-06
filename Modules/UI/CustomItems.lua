--- @type AddOn
local _, AddOn = ...
local L, C = AddOn.Locale, AddOn.Constants
--- @type LibLogging
local Logging = AddOn:GetLibrary("Logging")
--- @type LibUtil
local Util = AddOn:GetLibrary("Util")
--- @type LibItemUtil
local ItemUtil = AddOn:GetLibrary("ItemUtil")
--- @type UI.Native
local UI = AddOn.Require('UI.Native')
local Theme = AddOn.Require('UI.Theme')
--- @type UI.Util
local UIUtil = AddOn.Require('UI.Util')
--- @type LibDialog
local Dialog = AddOn:GetLibrary("Dialog")
--- @type UI.Native.Widget
local BaseWidget = AddOn.ImportPackage('UI.Native').Widget
--- @type CustomItems
local CustomItems = AddOn:GetModule("CustomItems", true)

local ItemLineHeight, ItemListHeight = 34, 589

function CustomItems:CreateItemWidgets(parent)
	if parent then
		parent.quality =
			UI:New('Dropdown', parent.content or parent)
		        :SetList(Util.Tables.Copy(C.ItemQualityColoredDescriptions))
		        :Tooltip(L["quality"], L["quality_desc"])

		parent.type =
			UI:New('Dropdown', parent.content or parent)
		        :SetList(self.equipmentLocs, self.equipmentLocsSort)
		        :Tooltip(L["equipment_loc"], L["equipment_loc_desc"])

		parent.level =
			UI:New('Slider', parent.content or parent, true)
		        :Tooltip(L["item_lvl"], L["item_lvl_desc"])
				:EditBox()
		        :Size(125)
		        :Range(1,750)
	end

end

function CustomItems:LayoutInterface(container)
	Logging:Debug("LayoutInterface(%s)", tostring(container:GetName()))

	-- grab a reference to self for later use
	local module = self

	container.add =
		UI:New('ButtonAdd', container)
	        :Point("TOPRIGHT", container.banner, "TOPRIGHT", -10, 0)
			:Tooltip(L["add_item"])
			:OnClick(
				function(...)
					module:GetAddItemFrame():Show()
				end
			)

	container.itemList =
		UI:New('ScrollFrame', container)
			:Point("TOPLEFT", container.banner, "BOTTOMLEFT", 0, 0)
			:Point("BOTTOMRIGHT", container, "BOTTOMRIGHT", 0, 0)
			:Size(749, ItemListHeight)
			:MouseWheelRange(50)
	container.itemList:LayerBorder(0)
	container.itemList.lines = {}

	-- this only creates the necessary line templates, which can then later be updated with item specific information
	for index=1, ceil(ItemListHeight/ItemLineHeight) + 2 do
		local line = CreateFrame('Frame', nil, container.itemList.content)
		container.itemList.lines[index] = line
		line:SetPoint("TOPLEFT", 0, -(index - 1) * ItemLineHeight)
		line:SetPoint("RIGHT", 0, 0)
		line:SetHeight(ItemLineHeight)

		line.bgColor = line:CreateTexture(nil, "BACKGROUND")
		line.bgColor:SetPoint("LEFT",0,0)
		line.bgColor:SetSize(350, ItemLineHeight)
		line.bgColor:SetColorTexture(1, 1, 1, 1)
		line.bgColorRGB = {0, 0, 0}
		line:SetScript(
				"OnUpdate",
				function(self)
					local cR, cG, cB =  self.bgColorRGB[1], self.bgColorRGB[2], self.bgColorRGB[3]
					if self:IsMouseOver() then
						BaseWidget.Textures.SetGradientAlpha(self.bgColor, "HORIZONTAL", cR, cG, cB, 0.8, cR, cG, cB, 0)
					else
						BaseWidget.Textures.SetGradientAlpha(self.bgColor, "HORIZONTAL", cR, cG, cB, 0.4, cR, cG, cB, 0)
					end
				end
		)

		line.icon = line:CreateTexture(nil, "ARTWORK")
		line.icon:SetSize(28,28)
		line.icon:SetPoint("LEFT", 10, 0)
		line.icon:SetTexCoord(.1,.9,.1,.9)
		UI.LayerBorder(line.icon, 1,.12,.13,.15,1)

		line.itemName =
			UI:New('Text', line)
				:Size(200, ItemLineHeight)
				:Point("LEFT", line.icon, "RIGHT", 5 ,0)
				:Shadow()

		line.tooltipFrame = CreateFrame("Frame",nil,line)
		line.tooltipFrame:SetAllPoints(line.icon)
		line.tooltipFrame:SetScript(
				"OnEnter",
				function(self)
					local item = self:GetParent().item
					if item then
						UIUtil.Link(item.link, self)
					end
				end
		)
		line.tooltipFrame:SetScript("OnLeave", function() UIUtil:HideTooltip() end)

		self:CreateItemWidgets(line)
		line.quality:SetWidth(100):Point("LEFT", line.itemName, "RIGHT", 5, 0)
		line.type:SetWidth(125):Point("LEFT", line.quality, "RIGHT", 15, 0)
		line.level:Point("TOPLEFT", line.type, "TOPRIGHT", 15,-1):Size(125)

		line.delete =
			UI:New('ButtonClose', line)
				:Point("TOPLEFT", line.level, "TOPRIGHT", 15,-1)
				:Tooltip(format(L["double_click_to_delete_this_entry"], L["item"]))
				:OnClick(
					function(self)
						local item = self:GetParent().item
						if item and UIUtil.IsDoubleClick(self, item.id) then
							CustomItems.OnDeleteItemClick(item)
						end
					end
				)

		line:Hide()
	end

	container.itemList.Update = function(self)
		local scroll = self.ScrollBar:GetValue()
		self:SetVerticalScroll(scroll % ItemLineHeight)
		local start = floor(scroll / ItemLineHeight)  + 1

		local items = module.db.factionrealm.custom_items
		local sorted = Util.Tables.Sort(Util.Tables.Keys(items))
		local lineCount = 1
		for index = start, #sorted do
			local itemId, line = sorted[index], self.lines[lineCount]
			local item = items[itemId]
			lineCount = lineCount + 1
			if not line then break end

			local function UpdateItemQualityColor(quality)
				local itemQualityColor = _G.ITEM_QUALITY_COLORS[quality]
				if itemQualityColor then
					line.bgColorRGB = {itemQualityColor.r, itemQualityColor.g, itemQualityColor.b}
				end
			end

			ItemUtil.QueryItem(
				itemId,
				function(_, _)
					-- https://wowpedia.fandom.com/wiki/ItemMixin#Methods
					local name, link, _, _, _, _, _, _, _, texture = C_Item.GetItemInfo(itemId)
					line.item = {
						id = tonumber(itemId),
						link= link,
						GetDataSourceKey = function(self, attr)
							return 'custom_items.' .. tostring(self.id) .. '.' .. attr
						end
					}
					for attr, value in pairs(item) do
						line.item[attr] = value
					end

					line.icon:SetTexture(texture)
					line.icon:SetShown(true)
					line.itemName:SetText(name)

					UpdateItemQualityColor(item.rarity)
					line.quality:Datasource(
						module,
						module.db.factionrealm,
						line.item:GetDataSourceKey("rarity"),
						nil,
						function(quality) UpdateItemQualityColor(quality) end
					)

					line.type:Datasource(
						module,
						module.db.factionrealm,
						line.item:GetDataSourceKey("equip_location")
					)

					line.level:Datasource(
						module,
						module.db.factionrealm,
						line.item:GetDataSourceKey("item_level")
					)

					line.delete.lastClick = nil
				end
			)

			line:Show()
		end

		for i = lineCount, #self.lines do
			self.lines[i]:Hide()
		end

		self:Height(ItemLineHeight * #sorted)
	end

	container.itemList.ScrollBar.slider:SetScript(
			"OnValueChanged",
			function(self)
				self:GetParent():GetParent():Update()
				self:UpdateButtons()
			end
	)

	container.itemList:Update()

	self.interfaceFrame = container
end

function CustomItems:GetAddItemFrame()
	if not self.addItemFrame then
		local width, fieldX, inset = 350, 130, 16
		local fieldWidth = width - fieldX - inset
		local f = UI:NewNamed('Frame', UIParent, 'AddCustomItem', 'CustomItems', L['frame_add_custom_item'], width, 216, true)

		local function Label(control, text)
			UI:New('Text', f.content, text, 12)
				:Size(fieldX - inset - 10, 18)
				:Point("RIGHT", control, "LEFT", -10, 0)
				:Color(unpack(Theme.Muted))
		end

		f.query =
			UI:New('EditBox', f.content, nil, true)
				:Size(fieldWidth, 22)
				:Point(fieldX, -14)
				:TextInsets(8, 44, 0, 0)
				:Tooltip(L["item_add_search_desc"])
				:AddSearchIcon()
				:OnChange(function()
					f.add:EnableDisable()
					f:Query()
				end)
		Label(f.query, L["item_id"])

		local randomize = CreateFrame("Button", nil, f.query)
		f.query.randomize = randomize
		randomize:SetSize(20, 20)
		randomize:SetPoint("RIGHT", f.query.insideIcon, "LEFT", -4, 0)
		Theme.Fill(randomize, "HIGHLIGHT", Theme.Hover):SetAllPoints()
		-- Draw two crossing arrows to match the theme's line icons.
		for _, y in ipairs({4, -4}) do
			Theme.Stroke(randomize, "CENTER", -6, -y, -4, -y, Theme.Text)
			Theme.Stroke(randomize, "CENTER", -4, -y, 3, y, Theme.Text)
			Theme.Stroke(randomize, "CENTER", 3, y, 6, y, Theme.Text)
			Theme.Stroke(randomize, "CENTER", 6, y, 4, y + 2, Theme.Text)
			Theme.Stroke(randomize, "CENTER", 6, y, 4, y - 2, Theme.Text)
		end
		randomize:SetScript("OnEnter", function(self)
			UIUtil.ShowTooltip(self, nil, L["randomize"], L["item_random_desc"])
		end)
		randomize:SetScript("OnLeave", function() UIUtil:HideTooltip() end)
		randomize:SetScript("OnClick", function()
			local itemId = AddOn.Testing.SampleItems(1)[1]
			if itemId then f.query:SetText(tostring(itemId)) end
		end)

		local itemIconFn = UIUtil.ItemIconFn()
		f.icon =
			UI:New("IconBordered", f.content)
				:Size(24, 24)
				:Point("TOPLEFT", f.query, "BOTTOMLEFT", 0, -9)
		f.icon.Set = function(self, quality, ...)
			itemIconFn(self, ...)
			self:SetBorderColor(_G.ITEM_QUALITY_COLORS[quality])
		end
		f.icon.Reset = function(self)
			itemIconFn(self, nil, nil)
			self:SetBorderColor(unpack(Theme.Border))
		end

		f.name =
			UI:New('Text', f.content, "", 13)
				:Size(fieldWidth - 32, 24)
				:Point("LEFT", f.icon, "RIGHT", 8, 0)
				:MaxLines(1)
		f.name.Reset = function(self) self:SetText("") end
		Label(f.icon, L["name"])

		self:CreateItemWidgets(f)

		f.quality:SetWidth(fieldWidth):Point("TOPLEFT", f.icon, "BOTTOMLEFT", 0, -10)
			:OnValueChanged(
				function(item)
					f.item.rarity = item.key
					f.add:EnableDisable()
				end
			)
		f.quality.Reset = function(self) self:ClearValue() end
		Label(f.quality, L["quality"])


		f.type:SetWidth(fieldWidth):Point("TOPLEFT", f.quality, "BOTTOMLEFT", 0, -10)
			:OnValueChanged(
				function(item)
					f.item.equip_location = item.key
					f.add:EnableDisable()
				end
			)
		f.type.Reset = function(self) self:ClearValue() end
		Label(f.type, L["equipment_loc"])

		f.level:Size(fieldWidth - 56):Point("TOPLEFT", f.type, "BOTTOMLEFT", 0, -16)
			:OnChange(
				function(self, value)
					value = Util.Numbers.Round2(value)
					self:SetTo(value)
					f.item.item_level = value
					f.add:EnableDisable()
				end
			)
		f.level.Reset = function(self) self:SetTo(1) end
		Label(f.level, L["item_lvl"])
		f.level.editBox:ClearAllPoints()
		f.level.editBox:SetPoint("LEFT", f.level, "RIGHT", 12, 0)
		f.level.editBox:SetSize(44, 22)

		f.add =
			UI:New("Button", f.content, L['add_item'])
				:Size(108, 24)
				:Point("BOTTOMRIGHT", f.content, "BOTTOMRIGHT", -inset, 12)
				:OnClick(
					function()
						self:AddItem(f.item)
						f:Hide()
						self.interfaceFrame.itemList:Update()
					end
				)
		Theme.SetPrimary(f.add)
		f.add.EnableDisable = function(self)
			local f = self:GetParent():GetParent()
			local enable =
				f.item.id == tonumber(f.query:GetText()) and
				Util.Strings.IsSet(f.name:GetText()) and
				f.quality:HasValue() and
				f.type:HasValue() and
				tonumber(f.level:GetValue()) > 0
			self:SetEnabled(enable)
		end

		f.Enable = function(self, enable)
			enable = Util.Objects.IsNil(enable) and true or enable
			self.quality:SetEnabled(enable)
			self.type:SetEnabled(enable)
			self.level:SetEnabled(enable)
		end

		f.Reset = function(self)
			self.item = {}
			self:Enable(false)
			self.icon:Reset()
			self.name:Reset()
			self.quality:Reset()
			self.type:Reset()
			self.level:Reset()
			self.add:EnableDisable()
		end


		-- throttle queries to once every 2 seconds
		f.Query = Util.Functions.Throttle(
				function(self)
					Logging:Debug("Query()")

					local function query(id, success)
						if id ~= tonumber(self.query:GetText()) then return end
						Logging:Debug("query(%d) : result=%s", id, tostring(success))

						-- non-nil success that is false, means callback failed
						if not Util.Objects.IsNil(success) and not success then
							self:Reset()
							return
						end

						local name, link, quality, ilvl, _, _, subType, _, equipLoc, texture = C_Item.GetItemInfo(id)
						Logging:Trace(
								"%s => %s, %s, %s, %s, %s, %s",
								tostring(id), tostring(link), tostring(quality), tostring(ilvl),
								tostring(subType), tostring(equipLoc),
								tostring(C.EquipmentLocations[equipLoc])
						)
						if name then
							equipLoc = AddOn.NormalizeEquipmentLocation(equipLoc, subType)
							if not C.EquipmentLocations[equipLoc] then equipLoc = nil end

							self.item = {
								id             = id,
								default        = false,
							}

							self.name:SetText(name)
							self.quality:SetViaKey(quality)
							if equipLoc then
								self.type:SetViaKey(equipLoc)
							else
								self.type:ClearValue()
							end
							self.level:SetTo(ilvl)
							self.icon:Set(quality, link, texture)
							self:Enable(true)
							self.add:EnableDisable()
						else
							ItemUtil:QueryItemInfo(id, query)
						end
					end

					local itemId = tonumber(self.query:GetText() or "")
					if itemId and itemId > 0 then
						query(itemId)
					else
						f:Reset()
					end
				end, -- function
				2, -- seconds
				1 -- seconds
		)

		f:Reset()
		self.addItemFrame = f
	end

	return self.addItemFrame
end

function CustomItems.OnDeleteItemClick(item)
	Dialog:Spawn(C.Popups.ConfirmDeleteItem, item)
end

function CustomItems.DeleteItemOnShow(frame, item)
	UIUtil.DecoratePopup(frame)
	frame.text:SetText(format(L['confirm_delete_entry'], item.link))
end

function CustomItems:DeleteItemOnClickYes(_, item)
	self:RemoveItem(item.id)
	self.interfaceFrame.itemList:Update()
end
