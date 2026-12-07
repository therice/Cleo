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
        it("draws matching plus and minus icons", function()
            local theme = AddOn.Require('UI.Theme')
            local strokes = {}
            local stroke = theme.Stroke
            local draw = stub(theme, 'Stroke', function(parent, ...)
                strokes[#strokes + 1] = {parent:GetName(), ...}
                return stroke(parent, ...)
            end)
            local add = NativeUI:New('ButtonPlus')
            local remove = NativeUI:New('ButtonMinus')
            draw:revert()

            assert.same({
                {add:GetName(), "CENTER", -6, 0, 6, 0, theme.Accent},
                {add:GetName(), "CENTER", 0, -6, 0, 6, theme.Accent},
                {remove:GetName(), "CENTER", -6, 0, 6, 0, theme.Text},
            }, strokes)
        end)
        it("succeeds for EditBox", function()
            NativeUI:New('EditBox')

        end)
        it("themes EditBox background labels at the field's font size", function()
            local parent = CreateFrame("Frame")
            parent.cleoTheme = true
            local editBox = NativeUI:New('EditBox', parent)
            editBox.GetFont = function() return nil, 14 end

            local theme = AddOn.Require('UI.Theme')
            local sizes = {}
            local setFont = theme.SetFont
            local applyFont = stub(theme, 'SetFont', function(region, size, bold)
                sizes[region] = size
                setFont(region, size, bold)
            end)
            finally(function() applyFont:revert() end)

            editBox:BackgroundText("1", true)
            assert.equals(14, sizes[editBox.backgroundText])
        end)
        it("opens the dropdown near its selection and uses the space available for options", function()
            local options = {}
            for index = 1, 20 do options[index] = "Option " .. index end
            local dropdown = NativeUI:New('Dropdown'):SetList(options):SetViaKey(17)
            local popup = _G[AddOn.name .. "_DropdownTemplate_1"]

            dropdown.Button:GetScript("OnClick")(dropdown.Button)
            assert.equals(11, popup.Position)
            assert.equals(10, popup.LinesNow)
            assert.equals(17, popup.Buttons[7].item.key)
            assert.is_true(popup.Slider:IsShown())

            local short = NativeUI:New('Dropdown'):SetList({"First", "Second"})
            short.Button:GetScript("OnClick")(short.Button)
            assert.equals(short, popup.parent)
            assert.equals(1, popup.Position)
            assert.equals(2, popup.LinesNow)
            assert.is_false(popup.Slider:IsShown())
            assert.is_false(popup.Buttons[3]:IsShown())

            short.Button:GetScript("OnClick")(short.Button)
            assert.is_false(popup:IsShown())
        end)
        it("uses the theme for existing dropdowns and restores the shared menu's style between parents", function()
            local theme = AddOn.Require('UI.Theme')
            local parent = CreateFrame('Frame')
            parent.cleoTheme = true
            local popup = _G[AddOn.name .. '_DropdownTemplate_1']
            local strokes, surface = {}
            local draw = theme.Stroke
            local arrow = stub(theme, 'Stroke', function(region, ...)
                strokes[#strokes + 1] = {region:GetName(), ...}
                return draw(region, ...)
            end)
            local fill = stub(popup.Background, 'SetColorTexture', function(_, ...) surface = {...} end)
            finally(function()
                arrow:revert()
                fill:revert()
            end)

            local dropdown = NativeUI:New('Dropdown', parent):SetList({'First', 'Second'}):SetViaKey(1)
            assert.same({dropdown:GetName(), 'RIGHT', -15, 2, -11, -2, theme.Muted}, strokes[1])
            dropdown.Button:GetScript('OnClick')(dropdown.Button)
            assert.same(theme.Surface, surface)
            assert.is_false(popup.Border:IsShown())
            assert.is_false(popup.Animation:IsShown())
            local second = popup.Buttons[2]
            second:GetScript('OnClick')(second)
            assert.equals(2, dropdown:Selected()[1].key)
            assert.is_false(popup:IsShown())

            local unthemed = NativeUI:New('Dropdown'):SetList({'First'})
            unthemed.Button:GetScript('OnClick')(unthemed.Button)
            assert.same({0, 0, 0, 0.9}, surface)
            assert.is_true(popup.Border:IsShown())
            assert.is_true(popup.Animation:IsShown())
            unthemed.Button:GetScript('OnClick')(unthemed.Button)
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
        it("uses the shared theme font in the Logging console", function()
            local logging = AddOn:GetModule("Logging")
            local theme = AddOn.Require("UI.Theme")
            local originalCreate, originalFrame = _G.CreateFrame, logging.frame
            local messageFont

            _G.CreateFrame = function(kind, ...)
                local frame = originalCreate(kind, ...)
                if kind == "ScrollingMessageFrame" then
                    frame.SetFontObject = function(_, font) messageFont = font end
                end
                return frame
            end
            logging.frame = nil
            finally(function()
                _G.CreateFrame = originalCreate
                logging.frame = originalFrame
            end)

            local console = logging:BuildFrame()
            assert.is_true(console.cleoTheme)
            assert.is_true(messageFont == theme.GetControlFont("Text"))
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

        it("releases the keyboard during combat and restores Escape after combat", function()
            local inCombat = false
            local lockdown = stub(_G, "InCombatLockdown", function() return inCombat end)
            finally(function() lockdown:revert() end)

            local frame = NativeUI:New('Frame', nil, 'KeyboardTest', 'UI_Native_Widgets')
            frame.close.Click = function(button) button:GetScript("OnClick")(button) end
            local onKeyDown = frame:GetScript("OnKeyDown")
            frame:Show()
            assert.is_true(frame:IsKeyboardEnabled())
            onKeyDown(frame, "S")
            assert.is_true(frame:GetPropagateKeyboardInput())
            onKeyDown(frame, "ESCAPE")
            assert.is_false(frame:IsShown())
            assert.is_false(frame:GetPropagateKeyboardInput())

            frame:Show()
            WoWAPI_FireEvent("PLAYER_REGEN_DISABLED")
            inCombat = true
            assert.is_false(frame:IsKeyboardEnabled())
            assert.is_nil(frame:GetScript("OnKeyDown"))
            onKeyDown(frame, "S")
            onKeyDown(frame, "ESCAPE")
            assert.is_true(frame:IsShown())

            local openedInCombat = NativeUI:New('Frame', nil, 'CombatKeyboardTest', 'UI_Native_Widgets')
            openedInCombat:Show()
            assert.is_false(openedInCombat:IsKeyboardEnabled())
            assert.is_nil(openedInCombat:GetScript("OnKeyDown"))

            inCombat = false
            WoWAPI_FireEvent("PLAYER_REGEN_ENABLED")
            assert.is_true(frame:IsKeyboardEnabled())
            assert.is_true(openedInCombat:IsKeyboardEnabled())
            onKeyDown = frame:GetScript("OnKeyDown")
            onKeyDown(frame, "S")
            assert.is_true(frame:GetPropagateKeyboardInput())

            frame.keepOpenOnEscape = true
            onKeyDown(frame, "ESCAPE")
            assert.is_true(frame:IsShown())
            assert.is_false(frame:GetPropagateKeyboardInput())
            frame.keepOpenOnEscape = false
            onKeyDown(frame, "ESCAPE")
            assert.is_false(frame:IsShown())
        end)
    end)
end)
