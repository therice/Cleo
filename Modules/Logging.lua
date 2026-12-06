--- @type AddOn
local _, AddOn = ...
local L = AddOn.Locale
--- @type LibLogging
local Log = AddOn:GetLibrary("Logging")
--- @type LibUtil
local Util = AddOn:GetLibrary("Util")
--- @class Logging
local Logging = AddOn:NewModule("Logging")

local LoggingLevels = {
    [Log:GetThreshold(Log.Level.Disabled)] = Log.Level.Disabled,
    [Log:GetThreshold(Log.Level.Fatal)]    = Log.Level.Fatal,
    [Log:GetThreshold(Log.Level.Error)]    = Log.Level.Error,
    [Log:GetThreshold(Log.Level.Warn)]     = Log.Level.Warn,
    [Log:GetThreshold(Log.Level.Info)]     = Log.Level.Info,
    [Log:GetThreshold(Log.Level.Debug)]    = Log.Level.Debug,
    [Log:GetThreshold(Log.Level.Trace)]    = Log.Level.Trace,
}

local AllLevels = Log:GetThreshold(Log.Level.Trace)
Logging.MaxMessages = 10000
Logging.messages = {}
Logging.nextMessage = 1
Logging.displayThreshold = AllLevels

Logging.defaults = {
    profile = {
        history = {

        }
    }
}

function Logging:OnInitialize()
    Log:Debug("OnInitialize(%s)", self:GetName())
    self.db = AddOn.Libs.AceDB:New(AddOn:Qualify('LogAudit'), Logging.defaults)

    self:BuildFrame()
    self:SetDisplayThreshold(self.displayThreshold)
    --@debug@
    -- self:Toggle()
    --@end-debug@
end

function Logging:OnEnable()
    Log:Debug("OnEnable(%s)", self:GetName())
end

function Logging:EnableOnStartup()
    return true
end

function Logging.GetLoggingLevels()
    return Util.Tables.Copy(LoggingLevels)
end

local function ForEachMessage(self, fn)
    local count = #self.messages
    local first = count == self.MaxMessages and self.nextMessage or 1
    for offset = 0, count - 1 do
        local index = (first + offset - 1) % self.MaxMessages + 1
        fn(self.messages[index], index)
    end
end

function Logging:Record(message, threshold)
    local index = self.nextMessage
    local previous = self.messages[index]
    self.messages[index] = {text = message, threshold = threshold}
    self.nextMessage = index % self.MaxMessages + 1

    local display = self.frame and self.frame.msg
    if display then
        local show = threshold <= self.displayThreshold
        -- The frame evicts its oldest line on append when displaying the full buffer.
        if previous and previous.threshold <= self.displayThreshold and self.displayThreshold < AllLevels then
            display:RemoveMessagesByPredicate(function(_, _, _, _, _, accessID) return accessID == index end)
        end
        if show then display:AddMessage(message, 1, 1, 1, 0, index) end
    end
end

function Logging:SetDisplayThreshold(threshold)
    self.displayThreshold = threshold
    local display = self.frame.msg
    display:Clear()
    ForEachMessage(self, function(entry, index)
        if entry.threshold <= threshold then display:AddMessage(entry.text, 1, 1, 1, 0, index) end
    end)
end

function Logging:Clear()
    Util.Tables.Wipe(self.messages)
    self.nextMessage = 1
    self.frame.msg:Clear()
end

function Logging:Capture(clear)
    local history, displayed = {}, {}
    ForEachMessage(self, function(entry)
        history[#history + 1] = entry.text
        if entry.threshold <= self.displayThreshold then
            displayed[#displayed + 1] = C_StringUtil.StripHyperlinks(entry.text, false, true)
        end
    end)

    self.db.profile.history[AddOn.GetDateTime()] = history
    self:ShowCapture(table.concat(displayed, '\n'))
    if clear then self:Clear() end
end

function Logging:SetLoggingThreshold(threshold)
    AddOn:SetDbValue(AddOn.db.profile, {'logThreshold'}, threshold)
    Log:SetRootThreshold(threshold)
end

function Logging:ConfigSupplement()
    return L["logging"], function(container) self:LayoutConfigSettings(container) end
end

if not AddOn._IsTestContext() then
    Log:SetWriter(function(message, threshold) Logging:Record(message, threshold) end)
end
