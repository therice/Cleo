local AddOn, C, List, listsDp, service
local peer = 'Testpeer-Realm1'

describe("List resource replies", function()
    setup(function()
        local name
        name, AddOn = loadfile("Test/TestSetup.lua")(true, 'ListsDataPlane')
        AddOnLoaded(name, true)
        C = AddOn.Constants
        List = AddOn.Package('Models.List').List
        listsDp = AddOn:ListsDataPlaneModule()
        service = AddOn:ListsModule():GetService()
    end)

    teardown(function() After() end)

    local function Reply(request, data)
        return {cid = request.cid, type = request.type, id = request.id, payload = data}
    end

    local function RequestList(id, callback, target)
        target = target or peer
        local send = stub(listsDp, 'Send')
        finally(function() send:revert() end)
        local request = listsDp:CreateRequest(List.name, id)
        listsDp:SendRequest(target, callback, request)
        assert.stub(send).was.called_with(listsDp, target, C.Commands.ConfigResourceRequest, request)
        return request
    end

    it("binds a reply to its sender, resource type, and resource ID", function()
        local calls = 0
        local request = RequestList('bound-list', function() calls = calls + 1 end)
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
        local request = RequestList('surname-list', nil, 'Mira Birch')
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
        local request = RequestList(list.id)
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
        local request = RequestList(list.id)
        local incoming = list:toTable()
        incoming.name, incoming.revision = 'Master looter copy', list.revision - 1
        listsDp:OnResourceResponse(peer, Reply(request, incoming))
        assert.equals('Master looter copy', service.List:Get(list.id).name)
    end)
end)
