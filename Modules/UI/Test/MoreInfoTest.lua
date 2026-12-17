local AddOnName, AddOn, Util
--- @type UI.MoreInfo
local MI


describe("MoreInfo", function()
	setup(function()
		AddOnName, AddOn = loadfile("Test/TestSetup.lua")(true, 'UI_MoreInfo')
		AddOnLoaded(AddOnName, true)
		Util = AddOn:GetLibrary('Util')
		MI = AddOn.Require('UI.MoreInfo')
	end)

	teardown(function()
		After()
	end)

	describe("operations", function()
		it("embeds a Details button that toggles the saved setting and display", function()
			local frame = CreateFrame("Frame")
			frame.cleoTheme = true
			local module = "DetailsTest"
			local settings = AddOn:ModuleSettings(module)
			MI.EmbedWidgets(module, frame, function(owner)
				owner.moreInfo:Show()
			end)
			local button = frame.moreInfoBtn
			local tip = frame.moreInfo
			tip.NineSlice = CreateFrame("Frame")
			tip.NineSlice:Show()
			tip.NumLines = function() return 2 end
			local heading = tip:CreateFontString(tip:GetName() .. "TextLeft1")
			local value = tip:CreateFontString(tip:GetName() .. "TextRight2")
			local theme = AddOn.Require('UI.Theme')
			local font = spy.on(theme, "SetFont")
			finally(function() font:revert() end)
			assert.equals(AddOn.Locale["details"], button.Text:GetText())
			MI.Update(frame)
			assert.is_false(frame.moreInfo:IsShown())

			local click = button:GetScript("OnClick")
			click(button)
			assert.is_true(settings.moreInfo)
			assert.is_true(frame.moreInfo:IsShown())
			assert.equals("ANCHOR_RIGHT", tip.anchorType)
			assert.equals(0, tip.anchorX)
			assert.equals(-tip:GetHeight(), tip.anchorY)
			tip.GetHeight = function() return 128 end
			MI.Update(frame)
			assert.equals(-128, tip.anchorY)
			assert.is_false(tip.NineSlice:IsShown())
			assert.spy(font).was_called_with(heading, 14, true)
			assert.spy(font).was_called_with(value, 13, false)
			click(button)
			assert.is_false(settings.moreInfo)
			assert.is_false(frame.moreInfo:IsShown())
		end)
		it("anchors loot statistics to the allocation window and hides them without a selection", function()
			local frame = {
				moreInfo = CreateFrame("Frame")
			}
			MI.UpdateMoreInfoWithLootStats(frame, nil, nil)
			assert(not frame.moreInfo:IsVisible())
			MI.UpdateMoreInfoWithLootStats(frame, { { name = 'Player101-Realm1'} }, 1)
			assert(frame.moreInfo:IsVisible())
			assert.is_true(frame.moreInfo:GetOwner() == frame)
			assert.equals("ANCHOR_RIGHT", frame.moreInfo.anchorType)
		end)
	end)
end)