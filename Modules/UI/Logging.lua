--- @type AddOn
local _, AddOn = ...
local L, Log = AddOn.Locale, AddOn:GetLibrary("Logging")
--- @type UI.Native
local UI = AddOn.Require('UI.Native')
---@type UI.Util
local UIUtil = AddOn.Require('UI.Util')
--- @type UI.Widgets.Dropdown
local Dropdown = AddOn.ImportPackage('UI.Widgets').Dropdown
--- @type Logging
local Logging = AddOn:GetModule("Logging", true)

local function CreateLevelDropdown(parent)
    local threshold =
        UI:New('Dropdown', parent, Dropdown.Type.Radio, 100)
            :SetTextDecorator(
                function(item)
                    local c = Log:GetLevelRGBColor(item.key)
                    return (c and #c > 0) and UIUtil.ColoredDecorator(c):decorate(item.value) or item.value
                end
            )
            :SetClickHandler(
                function(_, _, item)
                    Logging:SetLoggingThreshold(item.key)
                    return true
                end
            )
            :SetList(Logging.GetLoggingLevels())
            :SetViaKey(Log:GetRootThreshold())
            :Tooltip(L["logging_threshold"], L["logging_threshold_desc"])
    return threshold
end

function Logging:BuildFrame()
    if not self.frame then
        local frame = UI:NewNamed('Frame', UIParent, 'Console', self:GetName(), L['logging'], 750, 400, true)
        frame:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", 0, 0)

        local msg = UI:NewNamed('ScrollingMessageFrame', frame.content, 'Messages')
        msg:SetMaxLines(self.MaxMessages)
        msg:SetPoint("CENTER", frame.content, "CENTER", 0, 10)
        frame.msg = msg

        local clear = UI:NewNamed("Button", frame.content or frame, "Clear", L['clear'])
        clear:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -13, 5)
        clear:SetScript("OnClick", function() self:Clear() end)
        frame.clear = clear

        local capture = UI:NewNamed("Button", frame.content or frame, "Capture", L['capture'])
        capture:SetPoint("RIGHT", clear, "LEFT", -5, 0)
        capture:SetScript("OnClick", function() self:Capture() end)
        frame.capture = capture

        local captureAndClear = UI:NewNamed("Button", frame.content or frame, "CaptureAndClear", L['capture_and_clear'])
        captureAndClear:SetPoint("RIGHT", capture, "LEFT", -5, 0)
        captureAndClear:SetScript("OnClick", function() self:Capture(true) end)
        frame.captureAndClear = captureAndClear

        local record = UI:New('Text', frame.content, L['logging_record'])
            :Point('LEFT', frame, 'BOTTOMLEFT', 12, 5 + clear:GetHeight() / 2)
        frame.threshold = CreateLevelDropdown(frame.content):Point('LEFT', record, 'RIGHT', 8, 0)
        frame:HookScript('OnShow', function() frame.threshold:SetViaKey(Log:GetRootThreshold()) end)

        local show = UI:New('Text', frame.content, L['logging_show']):Point('LEFT', frame.threshold, 'RIGHT', 14, 0)
        local levels = Logging.GetLoggingLevels()
        local all = Log:GetThreshold(Log.Level.Trace)
        levels[Log:GetThreshold(Log.Level.Disabled)] = nil
        for threshold, name in pairs(levels) do levels[threshold] = name .. '+' end
        levels[all] = L['all']
        frame.filter = UI:New('Dropdown', frame.content, Dropdown.Type.Radio, 100)
            :Point('LEFT', show, 'RIGHT', 8, 0)
            :SetClickHandler(function(_, _, item)
                self:SetDisplayThreshold(item.key)
                return true
            end)
            :SetList(levels)
            :SetViaKey(self.displayThreshold)
            :Tooltip(L['logging_show'], L['logging_filter_desc'])

        self.frame = frame
    end

    return self.frame
end

function Logging:LayoutConfigSettings(container)
    container:Tooltip(L['logging_help'])
    container.thresholdText = UI:New('Text', container, L['logging_threshold'], 11):Point(20, -20):Top()
    container.threshold =
        CreateLevelDropdown(container)
            :Point("TOPLEFT", container.thresholdText, "BOTTOMLEFT", 0, -10)
    container.toggle =
        UI:New("Button", container, L["logging_window_toggle"]):Size(150, 20)
            :Point("TOPLEFT", container.threshold, "BOTTOMLEFT", 0, -20)
            :Tooltip(L["logging_window_toggle_desc"])
            :OnClick(function() Logging:Toggle() end)
end

function Logging:ShowCapture(text)
    if not self.captureFrame then
        local frame = UI:NewNamed('Frame', UIParent, 'LogCapture', self:GetName(), L['logging_copy_title'], 750, 400, true)
        frame:SetPoint('CENTER')
        frame:SetFrameStrata('FULLSCREEN_DIALOG')

        local hint = UI:New('Text', frame.content, L['logging_copy_hint'])
            :Point('TOPLEFT', frame.content, 'TOPLEFT', 12, -10)
        frame.log = UI:New('MultiLineEditBox', frame.content)
            :Point('TOPLEFT', hint, 'BOTTOMLEFT', 0, -8)
            :Size(frame:GetWidth() - 24, frame:GetHeight() - 48)
        frame.log.editBox:SetScript('OnEscapePressed', function() frame:Hide() end)
        self.captureFrame = frame
    end

    local frame = self.captureFrame
    frame.log:SetText(text)
    frame:Show()
    frame.log:SetFocus()
    frame.log:HighlightText()
end

function Logging:Toggle()
    if self.frame then
        if self.frame:IsVisible() then
            self.frame:Hide()
        else
            self.frame:Show()
        end
    end
end
