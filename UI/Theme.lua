--- @type AddOn
local _, AddOn = ...

--- @class UI.Theme
local Theme = AddOn.Instance('UI.Theme', function()
    return {
        Background = {0.066, 0.086, 0.105, 0.98},
        Sidebar = {0.082, 0.109, 0.133, 1},
        Surface = {0.102, 0.137, 0.164, 1},
        Raised = {0.132, 0.180, 0.211, 1},
        Border = {0.223, 0.289, 0.320, 1},
        Text = {0.905, 0.941, 0.949, 1},
        Muted = {0.651, 0.725, 0.753, 1},
        Accent = {0.396, 0.796, 0.729, 1},
        Hover = {0.396, 0.796, 0.729, 0.12},
        Selected = {0.150, 0.278, 0.278, 1},
        RowHighlight = {r = 0.396, g = 0.796, b = 0.729, a = 0.27},
        HeaderHeight = 30,
    }
end)

local WhiteTexture = "Interface\\Buttons\\WHITE8X8"
local FlatBackdrop = {bgFile = WhiteTexture, edgeFile = WhiteTexture, edgeSize = 1}
local FontDirectory = "Interface\\AddOns\\" .. AddOn.name .. "\\Media\\Fonts\\"
local RegularFont = FontDirectory .. "RobotoCondensed-Regular.ttf"
local BoldFont = FontDirectory .. "RobotoCondensed-Bold.ttf"
local ControlFonts = {}

function Theme.SetFont(region, size, bold)
    local _, currentSize = region:GetFont()
    size = size or currentSize or 13
    region:SetShadowColor(0, 0, 0, 0)
    local locale = GetLocale()
    if locale == "koKR" or locale == "zhCN" or locale == "zhTW" then
        local font = _G.GameFontNormalSmall:GetFont()
        region:SetFont(font, size, "")
        return
    end

    local media = LibStub("LibSharedMedia-3.0", true)
    local fonts = media and media:HashTable("font")
    local numen = fonts and fonts.Numen
    if numen then
        -- Font objects apply SetFont without returning the FontString success flag.
        region:SetFont(numen, size, "")
        local appliedFont = region:GetFont()
        if appliedFont and appliedFont:lower() == numen:lower() then return end
    end
    region:SetFont(bold and BoldFont or RegularFont, size, "")
end

function Theme.GetControlFont(color)
    if not ControlFonts[color] then
        local font = CreateFont(AddOn.name .. "ThemeFont" .. color)
        Theme.SetFont(font, 13)
        font:SetTextColor(unpack(Theme[color]))
        ControlFonts[color] = font
    end
    return ControlFonts[color]
end

function Theme.SetButtonFonts(button, secondary)
    button:SetNormalFontObject(Theme.GetControlFont(secondary and "Muted" or "Text"))
    button:SetHighlightFontObject(Theme.GetControlFont("Accent"))
    button:SetDisabledFontObject(Theme.GetControlFont("Muted"))
end

function Theme.SetSecondary(button, secondary)
    button.Texture:SetColorTexture(unpack(secondary and Theme.Background or Theme.Surface))
    Theme.SetButtonFonts(button, secondary)
end

function Theme.IsAppliedTo(frame)
    while frame do
        if frame.cleoTheme then return true end
        frame = frame.GetParent and frame:GetParent()
    end
    return false
end

function Theme.ApplyBackdrop(frame, color)
    frame:SetBackdrop(FlatBackdrop)
    frame:SetBackdropColor(unpack(color or Theme.Background))
    frame:SetBackdropBorderColor(unpack(Theme.Border))
end

function Theme.Fill(parent, layer, color)
    local texture = parent:CreateTexture(nil, layer)
    texture:SetColorTexture(unpack(color))
    return texture
end

function Theme.Stroke(parent, anchor, x1, y1, x2, y2, color)
    local line = parent:CreateLine(nil, "OVERLAY")
    line:SetStartPoint(anchor, parent, x1, y1)
    line:SetEndPoint(anchor, parent, x2, y2)
    line:SetThickness(1.5)
    line:SetColorTexture(unpack(color))
    return line
end

function Theme.StyleDropdown(dropdown)
    local border = Theme.Fill(dropdown, "BACKGROUND", Theme.Border)
    border:SetAllPoints()
    local surface = Theme.Fill(dropdown, "BACKGROUND", Theme.Surface)
    surface:SetDrawLayer("BACKGROUND", 1)
    surface:SetPoint("TOPLEFT", 1, -1)
    surface:SetPoint("BOTTOMRIGHT", -1, 1)
    local hover = Theme.Fill(dropdown, "HIGHLIGHT", Theme.Hover)
    hover:SetAllPoints()

    local label = dropdown.Text
    label:ClearAllPoints()
    label:SetPoint("LEFT", 8, 0)
    label:SetPoint("RIGHT", -22, 0)
    label:SetHeight(20)
    label:SetJustifyH("LEFT")
    Theme.SetFont(label, 13)
    label:SetTextColor(unpack(Theme.Text))
    Theme.Stroke(dropdown, "RIGHT", -15, 2, -11, -2, Theme.Muted)
    Theme.Stroke(dropdown, "RIGHT", -11, -2, -7, 2, Theme.Muted)
    return border
end

local MenuStyles = {}

local function GetMenuStyle(mixin)
    local style = MenuStyles[mixin]
    if not style then
        style = _G.CreateFromMixins(mixin)
        function style:Generate()
            local border = self:AttachTexture()
            border:SetAllPoints()
            border:SetDrawLayer("BACKGROUND")
            border:SetColorTexture(unpack(Theme.Border))
            local surface = self:AttachTexture()
            surface:SetPoint("TOPLEFT", 1, -1)
            surface:SetPoint("BOTTOMRIGHT", -1, 1)
            surface:SetDrawLayer("BACKGROUND", 1)
            surface:SetColorTexture(unpack(Theme.Surface))
        end
        MenuStyles[mixin] = style
        MenuStyles[style] = style
    end
    return style
end

function Theme.StyleNativeDropdown(dropdown)
    dropdown.menuMixin = GetMenuStyle(dropdown.menuMixin or _G.MenuVariants.GetDefaultMenuMixin())
    dropdown.Background:Hide()
    dropdown.Arrow:Hide()
    return Theme.StyleDropdown(dropdown)
end

function Theme.OpenContextMenu(owner, generator)
    owner.menuMixin = GetMenuStyle(owner.menuMixin or _G.MenuVariants.GetDefaultContextMenuMixin())
    return _G.MenuUtil.CreateContextMenu(owner, generator)
end

function Theme.StyleMenuText(description)
    description:AddInitializer(function(row)
        local text = row.fontString
        -- Blizzard's menu compositor requires SetFontObject on attached text.
        text:SetFontObject(Theme.GetControlFont("Text"))
        text:SetTextColor(unpack(Theme.Text))
        text:SetTextToFit(text:GetText())
    end)
    return description
end

function Theme.SetPrimary(button)
    button.Texture:SetColorTexture(unpack(Theme.Selected))
    button:SetBorderColor(unpack(Theme.Accent))
end
