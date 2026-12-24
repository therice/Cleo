-- Both the current addon and the baseline release run this scenario in their own Lua processes.
local phase = assert(os.getenv('CLEO_COMPAT_PHASE'))
local transcriptPath = assert(os.getenv('CLEO_COMPAT_TRANSCRIPT'))
local isMaster = phase == 'announce' or phase == 'award'
local firstItem, addedItem = 18832, 278943
local addedLink = "|cnIQ4:|Hitem:278943::::::::60:1484::::1:28:181:::::|h[Bracers of Elsewhere]|h|r"
local configId, listId = 'compat-raid', 'compat-weapons'
local masterName, raiderName = 'Mira Ash', 'Mira Birch'
local masterGuid, raiderGuid = 'Player-12345-00000001', 'Player-12345-00000002'

local AddOn, C, comm, service, dataPlane, master, sent

local function ReadTranscript()
    local file = assert(io.open(transcriptPath, 'rb'))
    local ok, transcript = AddOn:Deserialize(file:read('*a'))
    file:close()
    assert.is_true(ok)
    return transcript
end

local function WriteTranscript(transcript)
    local file = assert(io.open(transcriptPath, 'wb'))
    file:write(AddOn:Serialize(transcript))
    file:close()
end

local function Deliver(packet)
    assert.is_table(packet)
    if packet.channel == C.Channels.Whisper then
        assert.is_true(AddOn.UnitIsUnit(packet.target, AddOn.player))
    else
        assert.equals(C.Channels.Raid, packet.channel)
    end
    comm:ReceiveComm(packet.prefix, packet.message, packet.channel, packet.sender)
end

local function OpenSession()
    local models = AddOn.Package('Models.List')
    local players = AddOn.Package('Models').Player
    local config = models.Configuration(configId, 'Compatibility raid')
    config.status = models.Configuration.Status.Active
    config:GrantPermissions(AddOn.player, models.Configuration.Permissions.Owner)
    local list = models.List(configId, listId, 'Weapons')
    list:AddEquipment('INVTYPE_WEAPON')
    list:SetPlayers(players:Get(raiderGuid), AddOn.player)
    -- Save two edits at the same server time to exercise logical revisions and optional timestamps.
    local now = GetServerTime()
    list:NewRevision(now)
    list:NewRevision(now)
    service.Configuration:Add(config, false)
    service.List:Add(list, false)
    if service.SetListSetModifiedAt then service:SetListSetModifiedAt(configId, now) end

    AddOn:CallModule('MasterLooter')
    master:UpdateDb()
    dataPlane:Broadcast(configId, C.group)
    master:ActivateConfiguration(config)
    assert.is_true(AddOn:ListsModule():HasActiveConfiguration())
    if service.GetListSetModifiedAt then
        local valid, _, args = comm:ProcessReceived(sent[C.Commands.ActivateConfig].message)
        assert.is_true(valid)
        assert.equals(now, args[1].listSetModifiedAt)
        valid, _, args = comm:ProcessReceived(sent[C.Commands.ConfigBroadcast].message)
        assert.is_true(valid)
        assert.equals(now, args[1].modifiedAt.listSet)
    end

    master:AddLootTableItem(firstItem, AddOn.Testing.LootSource)
    master:StartSession()
    Deliver(sent[C.Commands.LootTable])
    if master.NewResponseTimer then
        local ok, _, args = comm:ProcessReceived(sent[C.Commands.LootTable].message)
        assert.is_true(ok)
        local timer = args[1][1].responseTimer
        assert.is_number(timer.deadline)
        assert.equals(AddOn:MasterLooterDbValue('timeout.duration'), timer.duration)
        assert.equals(timer.deadline, AddOn:LootModule().items[1].responseDeadline)
    end
    master:AddLootTableItem(addedLink, AddOn.Testing.LootSource)
    master:StartSession()
    Deliver(sent[C.Commands.LootTableAdd])
    assert.equals(2, #AddOn:LootAllocateModule().lootTable)
end

local function EnterSession(transcript)
    local commands = C.Commands
    Deliver(transcript.config)
    Deliver(transcript.activation)
    local active = AddOn:ListsModule():GetActiveConfiguration()
    assert.is_table(active)
    assert.equals(configId, active.config.id)
    assert.equals(raiderName, active:GetOriginalList(listId):GetPlayer(1):GetName())

    local ok, _, args = comm:ProcessReceived(transcript.activation.message)
    assert.is_true(ok)
    local preferred = args[1]
    if service.GetListSetModifiedAt then
        assert.equals(preferred.listSetModifiedAt, service:GetListSetModifiedAt(configId))
    end
    local verification = active:Verify(preferred.config, preferred.lists)
    assert.is_true(verification[1].verified)
    assert.is_true(verification[2][1][listId].verified)

    Deliver(transcript.settings)
    assert.is_true(AddOn:HaveMasterLooterDb())
    Deliver(transcript.loot)
    assert.equals(firstItem, AddOn.lootTable[1]:GetItem().id)
    transcript.ack = sent[commands.LootAck]
    Deliver(transcript.addition)
    -- Preserve the sender's actual reference even if that build formats it differently.
    local valid, _, addition = comm:ProcessReceived(transcript.addition.message)
    assert.is_true(valid)
    assert.equals("item:" .. addition[1][2].ref, AddOn.lootTable[2].item)
    assert.equals(addedItem, AddOn.lootTable[2]:GetItem().id)
    local loot = AddOn:LootModule()
    assert.is_true(loot:IsEnabled())
    for index, item in ipairs(loot.items) do
        local timer = AddOn.lootTable[index].responseTimer
        if master.NewResponseTimer and timer then
            assert.equals(timer.deadline, item.responseDeadline)
        else
            assert.is_nil(item.responseDeadline)
            assert.is_number(item.timeLeft)
        end
    end
end

local function RequestFullConfiguration(transcript)
    local extraId = 'compat-extra'
    local extra = AddOn.Package('Models.List').List(configId, extraId, 'Extra local list')
    service.List:Add(extra, false)
    local retry
    if dataPlane.CancelBroadcastRequest then
        -- Keep the request pending between phases instead of running the retry timer synchronously.
        local timer = stub(AddOn:ListsModule(), 'ScheduleTimer', function(_, callback)
            retry = callback
            return callback
        end)
        finally(function() timer:revert() end)
        Deliver(transcript.activation)
        timer:revert()
    else
        -- This is the fallback used once the old activation retries have run.
        dataPlane:SendBroadcastRequest(AddOn.masterLooter, configId)
    end
    return extraId, assert(sent[C.Commands.ConfigBroadcastRequest]), retry
end

describe('Mixed-version raid protocol', function()
    setup(function()
        local name
        name, AddOn = loadfile('Test/TestSetup.lua')(true, 'RaidProtocolCompatibility')
        WoWAPI_SetUnitName('player', 'Mira', isMaster and 'Ash' or 'Birch', isMaster and masterGuid or raiderGuid)
        WoWAPI_SetUnitName('raid1', 'Mira', 'Ash', masterGuid)
        WoWAPI_SetUnitName('raid2', 'Mira', 'Birch', raiderGuid)
        _G.IsInGroupVal = true
        _G.IsInRaidVal = true
        _G.GetNumGroupMembers = function() return 2 end
        _G.GetRaidRosterInfo = function(index)
            return index == 1 and masterName or raiderName, nil, nil, nil, nil, 'WARRIOR', 'ZONE', true
        end
        AddOnLoaded(name, true)

        C = AddOn.Constants
        local players = AddOn.Package('Models').Player
        AddOn.masterLooter = players:Get(masterGuid)
        AddOn.handleLoot = true
        AddOn:UpdateGroupMembers()
        assert.equals(isMaster and masterName or raiderName, AddOn.player:GetName())
        assert.equals(masterName, AddOn.masterLooter:GetName())
        assert.equals(isMaster, AddOn:IsMasterLooter())
        comm = AddOn.Require('Core.Comm').private
        service = AddOn:ListsModule():GetService()
        dataPlane = AddOn:ListsDataPlaneModule()
        master = AddOn:MasterLooterModule()
        sent = {}
    end)

    teardown(function() After() end)

    it(phase, function()
        -- Intercept after serialization so the other build consumes the actual addon-message bytes.
        local send = stub(comm.AceComm, 'SendCommMessage', function(_, prefix, message, channel, target, _, callback, arg)
            local ok, command = comm:ProcessReceived(message)
            assert.is_true(ok)
            sent[command] = {
                prefix = prefix, message = message, channel = channel,
                target = target, sender = AddOn.player:GetName(),
            }
            if callback then callback(arg, #message, #message, true) end
        end)
        finally(function() send:revert() end)

        local commands = C.Commands
        if phase == 'announce' then
            OpenSession()
            WriteTranscript({
                config = assert(sent[commands.ConfigBroadcast]),
                activation = assert(sent[commands.ActivateConfig]),
                settings = assert(sent[commands.MasterLooterDb]),
                loot = assert(sent[commands.LootTable]),
                addition = assert(sent[commands.LootTableAdd]),
            })
        elseif phase == 'respond' then
            local transcript = ReadTranscript()
            EnterSession(transcript)
            local loot = AddOn:LootModule()
            local item = loot.items[1]
            loot:SendItemResponse(assert(loot.EntryManager.entries[item]), 1)
            assert.is_true(item.rolled)
            transcript.response = assert(sent[commands.Response])
            dataPlane:SendRequest(AddOn.masterLooter, nil, dataPlane:CreateRequest('List', listId))
            transcript.request = assert(sent[commands.ConfigResourceRequest])
            local _, fullRequest = RequestFullConfiguration(transcript)
            transcript.fullRequest = fullRequest
            WriteTranscript(transcript)
        elseif phase == 'award' then
            local transcript = ReadTranscript()
            OpenSession()
            Deliver(transcript.ack)
            local allocation = AddOn:LootAllocateModule()
            assert.equals(C.Responses.Wait, allocation:GetCandidateResponse(1, raiderName).response)
            Deliver(transcript.response)
            assert.equals(1, allocation:GetCandidateResponse(1, raiderName).response)
            Deliver(transcript.request)
            transcript.reply = assert(sent[commands.ConfigResourceResponse])
            Deliver(transcript.fullRequest)
            transcript.fullReply = assert(sent[commands.ConfigBroadcast])

            -- Model a successful game award at the point where Cleo publishes it.
            master:RegisterAndAnnounceAward(allocation:GetItemAward(1, raiderName))
            transcript.award = assert(sent[commands.Awarded])
            transcript.traffic = assert(sent[commands.TrafficAuditAdd])
            if AddOn.Package('Models.Audit').TrafficRecord.GetPriorityChanges then
                local ok, _, args = comm:ProcessReceived(transcript.traffic.message)
                assert.is_true(ok)
                assert.equals(2, args[1].priorities.size)
                assert.same({raidBefore = 1, raidAfter = 2, overallBefore = 1, overallAfter = 2}, args[1].priorities.award)
            end
            transcript.lootAudit = assert(sent[commands.LootAuditAdd])
            Deliver(transcript.award)
            assert.equals(raiderName, allocation:GetEntry(1).awarded)
            assert.equals(raiderName, master:GetLootTableEntry(1).awarded)
            assert.equals(raiderName, service.List:Get(listId):GetPlayer(2):GetName())
            master:EndSession(true)
            transcript.close = assert(sent[commands.LootSessionEnd])
            WriteTranscript(transcript)
        elseif phase == 'close' then
            local transcript = ReadTranscript()
            EnterSession(transcript)
            -- Reopen the same pending request when replaying this client's session in a new process.
            local requestOk, _, requestArgs = comm:ProcessReceived(transcript.request.message)
            assert.is_true(requestOk)
            service.List:Remove(service.List:Get(listId), false)
            local request = dataPlane:CreateRequest('List', listId)
            request.cid = requestArgs[1].cid
            local receivedList
            dataPlane:SendRequest(AddOn.masterLooter, function(list) receivedList = list end, request)
            Deliver(transcript.reply)
            assert.is_table(receivedList)
            assert.equals(listId, receivedList.id)
            assert.equals(receivedList:hash(), service.List:Get(listId):hash())

            local extraId, _, retry = RequestFullConfiguration(transcript)
            if dataPlane.broadcastRequest then
                -- Restore the full request's correlation ID across the process boundary too.
                local valid, _, fullArgs = comm:ProcessReceived(transcript.fullRequest.message)
                assert.is_true(valid)
                dataPlane.broadcastRequest.cid = assert(fullArgs[2])
            end
            Deliver(transcript.fullReply)
            assert.is_nil(service.List:Get(extraId))
            if retry then
                retry()
                assert.equals(1, #service:GetCheckpoints(configId))
                assert.is_nil(AddOn:ListsModule():GetActiveConfiguration():GetOriginalList(extraId))
            end

            local ok, command, args = comm:ProcessReceived(transcript.award.message)
            assert.is_true(ok)
            assert.equals(commands.Awarded, command)
            assert.equals(1, args[1])
            assert.equals(raiderName, args[2])
            Deliver(transcript.award)
            Deliver(transcript.lootAudit)
            Deliver(transcript.traffic)
            -- Both clients must still be able to parse the original per-slot patch.
            local history = AddOn:TrafficAuditModule():GetHistory()
            local record = AddOn.Package('Models.Audit').TrafficRecord:reconstitute(history:get(1))
            local positions = {}
            record:ParseModification(function(slot, player) positions[slot] = player:GetName() end)
            assert.same({masterName, raiderName}, positions)
            if record.priorities then
                assert.equals(2, record.priorities.size)
                local _, awardId = record:GetLootRecord()
                assert.equals(AddOn:LootAuditModule():GetHistory():get(raiderName)[1].id, awardId)
            elseif record.GetPriorityChanges then
                assert.is_nil(record:GetPriorityChanges(nil))
            end
            Deliver(transcript.close)
            assert.same({}, AddOn.lootTable)
            assert.is_false(AddOn:LootModule():IsEnabled())
        else
            error('Unknown raid compatibility phase ' .. phase)
        end
    end)
end)
