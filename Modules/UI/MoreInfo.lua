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

--- @class UI.MoreInfo
local MI = AddOn.Instance(
        'UI.MoreInfo',
        function()
            return {

            }
        end
)

local function Enabled(module)
    local settings = AddOn:ModuleSettings(module)
    return settings and settings.moreInfo or false, settings
end

local function Toggle(module)
    local enabled, settings = Enabled(module)
    enabled = not enabled
    if settings then settings.moreInfo = enabled end
    return enabled
end


-- fn : function(frame [frame on which widget was embedded], data, row)
function MI.EmbedWidgets(module, frame, fn)
    if not Util.Objects.IsFunction(fn) then error("no function provided for updating more info") end

    local miButton = UI:New('Button', frame.content or frame, L["details"])
    miButton:SetSize(math.max(70, miButton.Text:GetStringWidth() + 16), 25)
    miButton:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -10, -20)

    local function UpdateButton()
        if Enabled(module) then
            Theme.SetPrimary(miButton)
        else
            miButton.Texture:SetColorTexture(unpack(Theme.Surface))
            miButton:SetBorderColor(unpack(Theme.Border))
        end
    end

    UpdateButton()
    miButton:SetScript(
            "OnClick",
            function()
                Toggle(module)
                UpdateButton()
                frame.moreInfo.Update()
            end
    )
    miButton:SetScript("OnEnter", function(self) UIUtil.ShowTooltip(self, nil, L["click_more_info"]) end)
    miButton:SetScript("OnLeave", function() UIUtil:HideTooltip() end)
    frame.moreInfoBtn = miButton

    local mi = UI:New('GameTooltip', frame.content or frame)
    mi.Update = function(...)
        -- no more information widget, cannot update
        if not frame.moreInfo then return end
        local enabled = Enabled(module)
        -- not enabled, just hide and return
        if not enabled then return frame.moreInfo:Hide() end
        fn(frame, ...)
    end

    frame:HookScript("OnHide", function() frame.moreInfo:Hide() end)
    frame.moreInfo = mi
end

function MI.Update(frame, ...)
    if frame and frame.moreInfo then
        frame.moreInfo.Update(...)
    end
end


--- @return boolean, any
function MI.Context(frame, data, row, attr)
    if not frame and frame.moreInfo then
        return false, nil
    end

    local val
    if data and row then
        val = data[row][attr]
        Logging:Trace("Context(%s) : via data[%s] %s", tostring(row), tostring(attr), tostring(val))
    end

    if Util.Objects.IsEmpty(val) and frame.st then
        local selection = frame.st:GetSelection()
        local r = frame.st:GetRow(selection)
        val = r and r[attr] or nil
        Logging:Trace("Context(%s) : via selection %s", tostring(attr), tostring(val))
    end

    if Util.Objects.IsNil(val) then
        Logging:Trace("Context() : hiding")
        frame.moreInfo:Hide()
        return false, nil
    end

    return true, val
end

function MI.UpdateMoreInfoWithLootStats(frame, data, row)
    local proceed, name = MI.Context(frame, data, row, 'name')
    if proceed then
        local class = AddOn:UnitClass(name)
        local c = UIUtil.GetClassColor(class)
        local tip = frame.moreInfo
        tip:SetOwner(frame, "ANCHOR_RIGHT")
        tip:AddLine(AddOn.Ambiguate(name), c.r, c.g, c.b)

        local stats = AddOn:LootAuditModule():GetStatistics()
        if stats and stats:Get(name) then
            local playerEntry = stats:Get(name)
            local playerStats = playerEntry:GetTotals()

            tip:AddLine(" ")
            tip:AddLine(L["latest_items_won"])
            for _, v in pairs(playerEntry.awards) do
                -- Logging:Trace("%s", Util.Objects.ToString(v))
                local item, text = v[1], v[2]
                tip:AddDoubleLine(item, text, 0, 0, 0, 1, 1, 1)
            end
            tip:AddLine(" ")
            tip:AddLine(_G.TOTAL)
            for _, v in pairs(playerStats.responses) do
                local text, count, id = v[1], v[2], v[3]
                local r, g, b = AddOn:GetResponseColor(id)
                tip:AddDoubleLine(text, count, r, g, b, 1, 1, 1)
            end
        else
            tip:AddLine(L["no_entries_in_loot_history"])
        end

        tip:Show()
        tip:SetAnchorType("ANCHOR_RIGHT", 0, -tip:GetHeight())
    else
        Logging:Warn("UpdateMoreInfoWithLootStats() : could not get context for update")
    end
end
