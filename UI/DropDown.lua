local _, AddOn = ...
local Util = AddOn:GetLibrary('Util')
local Theme = AddOn.Require('UI.Theme')
local Attributes, Builder = AddOn.Package('UI.Util').Attributes, AddOn.Package('UI.Util').Builder
--- @type LibLogging
local Logging = AddOn:GetLibrary('Logging')

local Entry = AddOn.Class('Entry', Attributes)
function Entry:initialize() Attributes.initialize(self, {}) end
function Entry:text(text) return self:set('text', text) end
function Entry:checkable(val) return self:set('notCheckable', not val) end
function Entry:arrow(val) return self:set('hasArrow',val) end
function Entry:value(val) return self:set('value',val) end
function Entry:disabled(val) return self:set('disabled', val) end
function Entry:fn(fn) return self:set('func', fn)  end
function Entry:hidden(val) return self:set('hidden', val) end
function Entry:title(val) return self:set('isTitle', val) end

--- @class UI.DropDown.EntryBuilder
local EntryBuilder = AddOn.Package('UI.DropDown'):Class('EntryBuilder', Builder)
function EntryBuilder:initialize(entries)
    Builder.initialize(self, entries or {})
    self.level = 0
    tinsert(self.embeds, 'nextlevel')
    tinsert(self.embeds, 'add')
end

function EntryBuilder:_InsertPending()
    -- no attributes on current entry being added
    if Util.Tables.Count(self.pending.attrs) == 0 then
        error(format('no attributes were added to pending entry at level %d index %d', self.level, #self.entries[self.level] + 1))
    end
    tinsert(self.entries[self.level], self.pending.attrs)
end

--- @return UI.DropDown.EntryBuilder
function EntryBuilder:nextlevel()
    self:_CheckPending()
    self.level = self.level + 1
    self.entries[self.level] = {}
    return self
end

--- @return UI.DropDown.EntryBuilder
function EntryBuilder:add()
    return self:entry(Entry)
end

function EntryBuilder:build()
    if self.level == 0 then error("must call 'nextlevel' at least once before adding entries or building") end
    local built = Builder.build(self)
    for level, _ in pairs(built) do
        if #built[level] == 0 then
            error(format("no entries were added to level %d", level))
        end
    end
    return built
end

--- @class UI.DropDown
local DropDown = AddOn.Instance(
        'UI.DropDown',
        function()
            return {

            }
        end
)

-- MSA reuses its rows across menus. Style only rows initialized by Cleo's themed windows.
local originalHighlights = {}
_G.hooksecurefunc("MSA_DropDownMenu_AddButton", function(info, level)
    local listName = "MSA_DropDownList" .. (level or 1)
    local list = _G[listName]
    local buttonName = listName .. "Button" .. list.numButtons
    local highlight = _G[buttonName .. "Highlight"]
    local original = originalHighlights[highlight]
    if not Theme.IsAppliedTo(_G.MSA_DROPDOWNMENU_INIT_MENU) then
        if original then
            highlight:SetTexture(original.texture)
            highlight:SetBlendMode(original.blendMode)
            originalHighlights[highlight] = nil
        end
        return
    end

    if not original then
        originalHighlights[highlight] = {texture = highlight:GetTexture(), blendMode = highlight:GetBlendMode()}
    end
    highlight:SetColorTexture(unpack(Theme.Hover))
    highlight:SetBlendMode("BLEND")
    if not info.text then return end
    local button = _G[buttonName]
    Theme.SetButtonFonts(button)
    if info.isTitle or info.notClickable then
        button:SetDisabledFontObject(Theme.GetControlFont(info.isTitle and "Accent" or "Text"))
    end
    list.maxWidth = math.max(list.maxWidth, _G.MSA_DropDownMenu_GetButtonWidth(button))
end)

-- MSA shares its list frames between addons. Give Cleo menus their own backdrop.
local menuBackdrops = {}
_G.hooksecurefunc("MSA_ToggleDropDownMenu", function(level)
    local listName = "MSA_DropDownList" .. (level or 1)
    local list = _G[listName]
    if not list then return end

    local backdrop = menuBackdrops[list]
    if not list:IsShown() or not Theme.IsAppliedTo(list.dropdown) then
        if backdrop then backdrop:Hide() end
        return
    end

    if not backdrop then
        backdrop = CreateFrame("Frame", nil, list, "BackdropTemplate")
        backdrop:SetAllPoints(list)
        Theme.ApplyBackdrop(backdrop, Theme.Surface)
        menuBackdrops[list] = backdrop
    end
    _G[listName .. "Backdrop"]:Hide()
    _G[listName .. "MenuBackdrop"]:Hide()
    backdrop:Show()
end)

--- @return UI.DropDown.EntryBuilder
function DropDown.EntryBuilder()
    return EntryBuilder()
end

function DropDown.ToggleMenu(level, menu, cellFrame, xOffset, yOffset)
    MSA_ToggleDropDownMenu(level, nil, menu, cellFrame, Util.Objects.Default(xOffset, 0), Util.Objects.Default(yOffset, 0))
end

function DropDown.RightClickMenu(predicate, entries, callback)
    return function(menu, level)
        if not predicate() then return end
        if not menu or not level then return end

        local name, el, module = menu.name, menu.entry, menu.module
        local value = _G.MSA_DROPDOWNMENU_MENU_VALUE
        local levelEntries = entries[level]
        if not levelEntries then return end

        local info
        for _, entry in ipairs(levelEntries) do
            info = MSA_DropDownMenu_CreateInfo()
            if not entry.special then
                local handle = (not entry.onValue or entry.onValue == value or (Util.Objects.IsFunction(entry.onValue) and entry.onValue(name, el)))
                if handle then
                    handle = ((entry.hidden and Util.Objects.IsFunction(entry.hidden) and not entry.hidden(name, el)) or not entry.hidden)
                    if handle then
                        for attr, val in pairs(entry) do
                            -- custom attributes with support for callbacks
                            -- the parameters are attributes on the menu itself, which must be manually specified
                            -- typically done in the OnClick event, see Standings.lua for example
                            if attr == "func" then
                                info[attr] = function() return val(name, el, module) end
                            elseif Util.Objects.IsFunction(val) then
                                info[attr] = val(name, el, module)
                            else
                                info[attr] = val
                            end
                        end
                        MSA_DropDownMenu_AddButton(info, level)
                    end
                end
            else
                if callback then callback(info, menu, level, entry, value) end
            end
        end
    end
end

function DropDown.HideCheckButton(level, index)
    local buttonPrefix = format("MSA_DropDownList%dButton%d", level, index)
    local check, uncheck = _G[buttonPrefix .. "Check"], _G[buttonPrefix .. "UnCheck"]
    if check then check:Hide() end
    if uncheck then uncheck:Hide() end
end
