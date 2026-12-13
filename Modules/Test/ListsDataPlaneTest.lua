local AddOn, C, Configuration, List, listsDp, service
local peer = 'Testpeer-Realm1'

describe("List resource replies", function()
    setup(function()
        local name
        name, AddOn = loadfile("Test/TestSetup.lua")(true, 'ListsDataPlane')
        AddOnLoaded(name, true)
        C = AddOn.Constants
        local models = AddOn.Package('Models.List')
        Configuration, List = models.Configuration, models.List
        listsDp = AddOn:ListsDataPlaneModule()
        service = AddOn:ListsModule():GetService()
    end)

    teardown(function() After() end)

    local function Reply(request, data)
        return {cid = request.cid, type = request.type, id = request.id, payload = data}
    end

    local function RequestResource(resourceType, id, callback, target)
        target = target or peer
        local send = stub(listsDp, 'Send')
        finally(function() send:revert() end)
        local request = listsDp:CreateRequest(resourceType, id)
        listsDp:SendRequest(target, callback, request)
        assert.stub(send).was.called_with(listsDp, target, C.Commands.ConfigResourceRequest, request)
        return request
    end

    it("binds a reply to its sender, resource type, and resource ID", function()
        local calls = 0
        local request = RequestResource(List.name, 'bound-list', function() calls = calls + 1 end)
        local list = List('bound-config', request.id, 'Expected list')
        local reply = Reply(request, list:toTable())

        listsDp:OnResourceResponse('Testpeer-Realm2', reply)
        reply.type = 'Configuration'
        listsDp:OnResourceResponse(peer, reply)
        reply.type, reply.id = List.name, 'other-list'
        listsDp:OnResourceResponse(peer, reply)
        reply.id, reply.payload.id = request.id, 'other-list'
        listsDp:OnResourceResponse(peer, reply)
        assert.is_nil(service.List:Get(request.id))
        assert.is_nil(service.List:Get('other-list'))
        assert.equals(0, calls)

        reply.payload.id = request.id
        listsDp:OnResourceResponse(peer, reply)
        listsDp:OnResourceResponse(peer, reply)
        assert.equals('Expected list', service.List:Get(request.id).name)
        assert.equals(1, calls)
    end)

    it("preserves surnames when matching Forever senders", function()
        local regionalNames = stub(_G, 'RegionalUniqueNamesEnabled', function() return true end)
        finally(function() regionalNames:revert() end)
        local request = RequestResource(List.name, 'surname-list', nil, 'Mira Birch')
        local list = List('surname-config', request.id, 'Expected list')
        local reply = Reply(request, list:toTable())

        listsDp:OnResourceResponse('Mira Ash-Realm1', reply)
        assert.is_nil(service.List:Get(request.id))
        listsDp:OnResourceResponse('mira birch-Realm1', reply)
        assert.equals('Expected list', service.List:Get(request.id).name)
    end)

    it("preserves a newer local edit when a reply arrives late", function()
        local list = List('delayed-config', 'delayed-list', 'Original')
        service.List:Add(list, false)
        local request = RequestResource(List.name, list.id)
        local reply = Reply(request, list:toTable())

        list.name = 'Local edit'
        service.List:Update(list, 'name', false)
        listsDp:OnResourceResponse(peer, reply)
        assert.equals('Local edit', service.List:Get(list.id).name)
        assert.equals(list.revision, service.List:Get(list.id).revision)
    end)

    it("advances the persisted revision when updating from an older loaded instance", function()
        local list = List('revision-config', 'revision-list', 'Original')
        service.List:Add(list, false)
        local older = service.List:Get(list.id)
        local latest = service.List:Get(list.id)
        -- Keep the stored revision ahead of the clock throughout this test.
        latest.revision = latest.revision + 30
        service.List:Update(latest, 'name', false)

        older:AddEquipment('INVTYPE_CHEST')
        service.List:Update(older, 'equipment', false)
        local updated = service.List:Get(list.id)
        assert.equals(latest.revision + 1, updated.revision)
        assert.same({'INVTYPE_CHEST'}, updated.equipment)
        assert.is_true(updated:GetModifiedAt() < updated.revision)
        assert.equals(older.modifiedAt, updated:GetModifiedAt())
    end)

    it("accepts the requested master looter copy when the raid cache stayed unchanged", function()
        local list = List('raid-config', 'raid-list', 'Local cache')
        service.List:Add(list, false)
        local request = RequestResource(List.name, list.id)
        local incoming = list:toTable()
        incoming.name, incoming.revision = 'Master looter copy', list.revision - 1
        listsDp:OnResourceResponse(peer, Reply(request, incoming))
        assert.equals('Master looter copy', service.List:Get(list.id).name)
    end)

    it('keeps known dates on unchanged legacy updates and clears dates on changed records', function()
        local config = Configuration('legacy-dates', 'Raid')
        local list = List(config.id, 'legacy-dates-list', 'Original')
        config:NewRevision(40)
        list:NewRevision(50)
        service:AddConfiguration(config)
        service.List:Add(list, false)
        service:SetListSetModifiedAt(config.id, 25)

        local request = RequestResource(List.name, list.id)
        listsDp:OnResourceResponse(peer, Reply(request, list:toTable()))
        assert.equals(50, service.List:Get(list.id).modifiedAt)

        listsDp:OnBroadcastReceived({config = config:toTable(), lists = {[list.id] = list:toTable()}})
        assert.equals(40, service.Configuration:Get(config.id).modifiedAt)
        assert.equals(50, service.List:Get(list.id).modifiedAt)
        assert.equals(25, service:GetListSetModifiedAt(config.id))

        local unchanged = assert(service:CaptureConfigurationSnapshot(config.id))
        local newer = AddOn.Package('Models.List').Service(
            {AddOn:ListsModule(), {}}, {AddOn:ListsModule(), {}})
        newer.Configuration:Add(config, false)
        newer.List:Add(list, false)
        newer:SetListSetModifiedAt(config.id, 25)
        list.name = 'Newer authoritative list'
        local clock = stub(_G, 'GetServerTime', function() return 60 end)
        finally(function() clock:revert() end)
        newer.List:Update(list, 'name', false)
        local snapshot = assert(newer:CapturePublishableConfigurationSnapshot(config.id))
        assert(service:ApplyConfigurationSnapshot(config.id, snapshot, unchanged, true))
        assert.equals(list.name, service.List:Get(list.id).name)

        config.name = 'Changed in older client'
        list.name = 'Changed list in older client'
        listsDp:OnBroadcastReceived({config = config:toTable(), lists = {[list.id] = list:toTable()}})
        assert.is_nil(service.Configuration:Get(config.id).modifiedAt)
        assert.is_nil(service.List:Get(list.id).modifiedAt)
        assert.equals(25, service:GetListSetModifiedAt(config.id))

        listsDp:OnBroadcastReceived({config = config:toTable(), lists = {}})
        assert.is_nil(service:GetListSetModifiedAt(config.id))
    end)

    it('keeps newer dates on matching records and list IDs received from current clients', function()
        local config = Configuration('matching-dates', 'Raid')
        local list = List(config.id, 'matching-dates-list', 'Original')
        config:NewRevision(30)
        list:NewRevision(30)
        service:AddConfiguration(config)
        service:AddList(list)
        service:SetListSetModifiedAt(config.id, 30)

        local request = RequestResource(List.name, list.id)
        local reply = Reply(request, list:toTable())
        reply.modifiedAt = 10
        listsDp:OnResourceResponse(peer, reply)
        assert.equals(30, service.List:Get(list.id).modifiedAt)

        local broadcast = {
            config = config:toTable(), lists = {[list.id] = list:toTable()},
            modifiedAt = {config = 10, lists = {[list.id] = 10}, listSet = 10},
        }
        listsDp:OnBroadcastReceived(broadcast)
        assert.equals(30, service.Configuration:Get(config.id).modifiedAt)
        assert.equals(30, service.List:Get(list.id).modifiedAt)
        assert.equals(30, service:GetListSetModifiedAt(config.id))

        local older = AddOn.Package('Models.List').Service(
            {AddOn:ListsModule(), {}}, {AddOn:ListsModule(), {}})
        older.Configuration:Add(config, false)
        older:SetListSetModifiedAt(config.id, 30)
        list.name = 'Older edit'
        list:NewRevision(20)
        older.List:Add(list, false)
        local snapshot = assert(older:CapturePublishableConfigurationSnapshot(config.id))
        local saved = assert(service:CaptureConfigurationSnapshot(config.id))
        local applied, reason = service:ApplyConfigurationSnapshot(config.id, snapshot, saved, true)
        assert.is_nil(applied)
        assert.matches('older than the local copy', reason)
        assert.equals('Original', service.List:Get(list.id).name)

        broadcast.modifiedAt = {config = 40, lists = {[list.id] = 40}, listSet = 40}
        listsDp:OnBroadcastReceived(broadcast)
        assert.equals(40, service.Configuration:Get(config.id).modifiedAt)
        assert.equals(40, service.List:Get(list.id).modifiedAt)
        assert.equals(40, service:GetListSetModifiedAt(config.id))
    end)

    it('preserves the date for the same set of lists and clears it after a partial change to the list set', function()
        local config = Configuration('list-set-config', 'Raid')
        local list = List(config.id, 'list-set-existing', 'Existing list')
        service.Configuration:Add(config, false)
        service.List:Add(list, false)
        service:SetListSetModifiedAt(config.id, 10)

        local configRequest = RequestResource(Configuration.name, config.id)
        listsDp:OnResourceResponse(peer, Reply(configRequest, config:toTable()))
        assert.equals(10, service:GetListSetModifiedAt(config.id))

        local listRequest = RequestResource(List.name, list.id)
        listsDp:OnResourceResponse(peer, Reply(listRequest, list:toTable()))
        assert.equals(10, service:GetListSetModifiedAt(config.id))

        local added = List(config.id, 'list-set-added', 'Added list')
        local addedRequest = RequestResource(List.name, added.id)
        listsDp:OnResourceResponse(peer, Reply(addedRequest, added:toTable()))
        assert.is_not_nil(service.List:Get(added.id))
        assert.is_nil(service:GetListSetModifiedAt(config.id))
    end)
end)
