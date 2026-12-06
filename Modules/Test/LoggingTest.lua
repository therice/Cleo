describe("Logging window", function()
    local AddOn, logging, log, frame
    local originalThreshold

    setup(function()
        local name
        name, AddOn = loadfile("Test/TestSetup.lua")(true, "Modules_Logging")
        AddOnLoaded(name, true)
        logging, log = AddOn:GetModule("Logging"), AddOn:GetLibrary("Logging")
        frame = logging.frame
    end)

    teardown(function()
        After()
    end)

    before_each(function()
        originalThreshold = log:GetRootThreshold()
        log:SetRootThreshold(log.Level.Trace)
        log:SetWriter(function(message, threshold) logging:Record(message, threshold) end)
        logging:Clear()
        logging:SetDisplayThreshold(log:GetThreshold(log.Level.Trace))
    end)

    after_each(function()
        log:ResetWriter()
        log:SetRootThreshold(originalThreshold)
    end)

    local function SelectFilter(level)
        local choice = frame.filter:GetViaKey(log:GetThreshold(level))
        frame.filter.Props:HandleClick(nil, nil, choice)
    end

    local function Click(button)
        button:GetScript("OnClick")(button)
    end

    it("filters existing and incoming messages without changing the recording level", function()
        log:Trace("old trace")
        log:Warn("old warning")
        SelectFilter(log.Level.Warn)
        log:Info("hidden info")
        log:Error("new error")

        assert.equals(log:GetThreshold(log.Level.Trace), log:GetRootThreshold())
        assert.equals(2, frame.msg:GetNumMessages())
        assert.matches("old warning", (frame.msg:GetMessageInfo(1)), 1, true)
        assert.matches("new error", (frame.msg:GetMessageInfo(2)), 1, true)

        SelectFilter(log.Level.Trace)
        assert.equals(4, frame.msg:GetNumMessages())
        assert.matches("old trace", (frame.msg:GetMessageInfo(1)), 1, true)
        assert.matches("hidden info", (frame.msg:GetMessageInfo(3)), 1, true)
    end)

    it("saves the complete capture and selects the filtered plain text for copying", function()
        local now = stub(AddOn, "GetDateTime").returns("logging test capture")
        finally(function() now:revert() end)
        log:Debug("hidden debug")
        log:Warn("an item: %s", "|cffa335ee|Hitem:12952|h[Item]|h|r")
        SelectFilter(log.Level.Warn)

        Click(frame.capture)

        local history = logging.db.profile.history[AddOn.GetDateTime()]
        assert.equals(2, #history)
        assert.matches("|Hitem:12952|h[Item]|h", history[2], 1, true)
        assert.equals(1, frame.msg:GetNumMessages())

        local copy = logging.captureFrame.log
        local content = copy:GetText()
        assert.is_true(logging.captureFrame:IsShown())
        assert.matches("an item: [Item]", content, 1, true)
        assert.is_nil(content:find("|", 1, true))
        assert.is_nil(content:find("hidden debug", 1, true))
        assert.is_true(copy.editBox.focused)
        assert.same({0, #content}, copy.editBox.highlight)

        Click(frame.captureAndClear)
        SelectFilter(log.Level.Trace)
        assert.equals(0, frame.msg:GetNumMessages())
        assert.equals(content, copy:GetText())
        assert.same(history, logging.db.profile.history[AddOn.GetDateTime()])
    end)

    it("evicts old messages from the filtered view and keeps the log in order", function()
        local originalMax = logging.MaxMessages
        logging.MaxMessages = 3
        frame.msg:SetMaxLines(3)
        finally(function()
            logging.MaxMessages = originalMax
            frame.msg:SetMaxLines(originalMax)
        end)

        SelectFilter(log.Level.Warn)
        log:Warn("expired warning")
        log:Trace("first trace")
        log:Warn("current warning")
        log:Trace("second trace")
        assert.equals(1, frame.msg:GetNumMessages())
        assert.matches("current warning", (frame.msg:GetMessageInfo(1)), 1, true)

        SelectFilter(log.Level.Trace)
        assert.equals(3, frame.msg:GetNumMessages())
        assert.matches("first trace", (frame.msg:GetMessageInfo(1)), 1, true)
        assert.matches("second trace", (frame.msg:GetMessageInfo(3)), 1, true)

        Click(frame.clear)
        SelectFilter(log.Level.Warn)
        assert.equals(0, frame.msg:GetNumMessages())
    end)
end)
