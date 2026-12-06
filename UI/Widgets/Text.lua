local _, AddOn = ...
--- @type LibUtil
local Util =  AddOn:GetLibrary("Util")
--- @type UI.Native
local NativeUI = AddOn.Require('UI.Native')
local Theme = AddOn.Require('UI.Theme')
--- @type UI.Native.Widget
local BaseWidget = AddOn.ImportPackage('UI.Native').Widget
--- @class UI.Widgets.Text
local Text = AddOn.Package('UI.Widgets'):Class('Text', BaseWidget)

function Text:initialize(parent, name, text, size, font)
    BaseWidget.initialize(self, parent, name)
    self.text = text or ""
    self.size = size or 12
    self.font = font
end

function Text:Create()
    local text = self.parent:CreateFontString(nil, "ARTWORK", self.font or "GameFontNormalSmall")
    if not self.font and Theme.IsAppliedTo(self.parent) then
        Theme.SetFont(text, self.size, self.size >= 18)
        text:SetTextColor(unpack(Theme.Text))
    else
        local font = text:GetFont()
        if font then text:SetFont(font, self.size) end
    end

    text:SetJustifyH("LEFT")
    text:SetJustifyV("MIDDLE")
    text:SetText(self.text)

    BaseWidget.Mod(
            text,
            'Font', Text.SetFont,
            'Color', Text.Color,
            'Left', Text.Left,
            'Center', Text.Center,
            'Right', Text.Right,
            'Top', Text.Top,
            'Middle', Text.Middle,
            'Bottom', Text.Bottom,
            'Shadow', Text.Shadow,
            'Outline', Text.Outline,
            'FontSize', Text.FontSize,
            -- 'Tooltip', Text.Tooltip,
            'MaxLines', Text.MaxLines,
            'OnDatasourceConfigured', Text.OnDatasourceConfigured,
            'UpdateText', function(self, t) text:SetText(t) end
    )

    return text
end

local function IsFontPath(font)
    return Util.Objects.IsString(font) and (font:find("[/\\]") or font:find("%.[Tt][Tt][Ff]$"))
end

local function ResolveFont(font)
    local fontObject = Util.Objects.IsString(font) and _G[font] or font
    if fontObject and fontObject.GetFont then
        return fontObject:GetFont()
    end

    return font
end

function Text.SetFont(self, ...)
    local font, size, flags = ...
    local fontName, fontSize, fontFlags = ResolveFont(font)
    if fontName and fontName ~= font then
        self:SetFont(fontName, size or fontSize, flags or fontFlags)
    elseif Util.Objects.IsString(font) and not IsFontPath(font) and self.SetFontObject then
        self:SetFontObject(font)
        fontName, _, fontFlags = self:GetFont()
        if fontName and size then
            self:SetFont(fontName, size, flags or fontFlags)
        end
    else
        self:SetFont(...)
    end

    return self
end

function Text.Color(self, colR, colG, colB, colA)
    if Util.Objects.IsString(colR) then
        local r, g, b = colR:sub(-6, -5), colR:sub(-4, -3), colR:sub(-2, -1)
        colR, colG, colB = tonumber(r, 16), tonumber(g, 16), tonumber(b, 16)
        colR = (colR or 255) / 255
        colG = (colG or 255) / 255
        colB = (colB or 255) / 255
    end
    self:SetTextColor(colR or 1, colG or 1, colB or 1, colA or 1)
    return self
end

function Text.Left(self)
    self:SetJustifyH("LEFT")
    return self
end

function Text.Center(self)
    self:SetJustifyH("CENTER")
    return self
end

function Text.Right(self)
    self:SetJustifyH("RIGHT")
    return self
end

function Text.Top(self)
    self:SetJustifyV("TOP")
    return self
end

function Text.Middle(self)
    self:SetJustifyV("MIDDLE")
    return self
end

function Text.Bottom(self)
    self:SetJustifyV("BOTTOM")
    return self
end

function Text.Shadow(self,disable)
    self:SetShadowColor(0,0,0,disable and 0 or 1)
    self:SetShadowOffset(1,-1)
    return self
end

function Text.Outline(self, disable)
    local filename, fontSize = self:GetFont()
    self:SetFont(filename, fontSize, (not disable) and "OUTLINE")
    return self
end

function Text.FontSize(self, size)
    local filename, _, fontParam1, fontParam2, fontParam3 = self:GetFont()
    self:SetFont(filename, size, fontParam1, fontParam2, fontParam3)
    return self
end

function Text.MaxLines(self,num)
    self:SetMaxLines(num)
    return self
end

function Text.OnDatasourceConfigured(self)
    self:UpdateText(self.ds:Get())
end


NativeUI:RegisterWidget('Text', Text)
