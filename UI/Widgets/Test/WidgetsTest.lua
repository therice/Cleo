local AddOn, NativeUI

describe("Native UI Widgets", function()
    setup(function()
        _, AddOn = loadfile("Test/TestSetup.lua")(true, 'UI_Native_Widgets')
        NativeUI = AddOn.Require('UI.Native')
        AddOn.BuildInfo = {
            IsWrath = function() return true end,
            IsWrathP1 = function() return false end,
        }
    end)

    teardown(function()
        After()
    end)

    describe("widget creation", function()
        it("succeeds for Button", function()
            NativeUI:New('Button')
        end)
        it("succeeds for EditBox", function()
            NativeUI:New('EditBox')

        end)
        it("succeeds for IconBordered", function()
            local w = NativeUI:New('IconBordered')
            w:SetBorderColor("green")
            w:SetBorderColor("yellow")
            w:SetBorderColor("grey")
            w:SetBorderColor("red")
            w:SetBorderColor("purple")
            w:SetBorderColor("")
            w:Desaturate("red")
            w:GetScript("OnLeave")()
        end)
        it("succeeds for Text", function()
            local w = NativeUI:New('Text')
            w:SetHeight(10)
            w:SetWidth(10)
            w:SetTextColor()
            w:SetText('t')
        end)
        it("resolves Text font object names", function()
            _G.CleoTestFontObject = {
                GetFont = function()
                    return "Fonts\\FRIZQT__.TTF", 11, "OUTLINE"
                end
            }

            local w = NativeUI:New('Text')
            local font, size, flags
            w.SetFont = function(_, ...)
                font, size, flags = ...
            end

            w:Font("CleoTestFontObject", 14)

            _G.CleoTestFontObject = nil

            assert.equal("Fonts\\FRIZQT__.TTF", font)
            assert.equal(14, size)
            assert.equal("OUTLINE", flags)
        end)
        it("uses the same registered font for text and named button fonts", function()
            local theme = AddOn.Require('UI.Theme')
            local text = NativeUI:New('Text')
            local applied
            text.SetFont = function(_, path)
                applied = path
                return true
            end
            text.GetFont = function() return applied end
            local font = CreateFont("CleoTestThemeFont")

            local numen = "Interface\\AddOns\\FojjiCore\\font\\Numen.ttf"
            local mediaType = "LibSharedMedia-3.0"
            local original = LibStub.libs[mediaType]
            LibStub.libs[mediaType] = {HashTable = function() return {Numen = numen} end}
            theme.SetFont(text, 13)
            theme.SetFont(font, 13)
            local withNumen = applied
            local buttonFontWithNumen = font:GetFont()
            LibStub.libs[mediaType] = nil
            theme.SetFont(text, 13)
            theme.SetFont(font, 13)
            LibStub.libs[mediaType] = original

            local bundled = "Interface\\AddOns\\" .. AddOn.name .. "\\Media\\Fonts\\RobotoCondensed-Regular.ttf"
            assert.equals(numen, withNumen)
            assert.equals(numen, buttonFontWithNumen)
            assert.equals(bundled, applied)
            assert.equals(bundled, (font:GetFont()))
        end)
        it("succeeds for Frame", function()
            local w = NativeUI:New('Frame', nil, 'FrameName', 'UI_Native_Widgets')
            assert(w.content)
            assert(w.title)

            assert(not w:IsMinimized())
            w:Minimize()
            assert(w:IsMinimized())
            w:Maximize()
            assert(not w:IsMinimized())

            w:GetScript("OnKeyDown")(w, 'ESCAPE')
            w.title:GetScript("OnMouseUp")(w)
            w.content:GetScript("OnMouseUp")(w)
        end)
    end)
end)
