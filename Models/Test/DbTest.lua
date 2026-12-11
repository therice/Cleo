local AddOnName, AddOn
---@type Models.CompressedDb
local CompressedDb
---@type Models.MasterLooterDb
local MasterLooterDb
---@type MasterLooterDb
local MasterLooterDbInstance
---@type LibUtil
local Util
local C, Player

local function NewDb(data)
    -- need to add random # to end or it will have the same data
    local db = NewAceDb()
    if data then
        for k, v in pairs(data) do
            db.factionrealm[k] = v
        end
    end
    return db, CompressedDb(db.factionrealm)
end

describe("DB", function()
    setup(function()
        AddOnName, AddOn = loadfile("Test/TestSetup.lua")(true, 'Models_Db')
        loadfile('Models/Test/DbTestData.lua')()
        C, Util = AddOn.Constants,AddOn:GetLibrary('Util')
        Player = AddOn.Package('Models').Player
        CompressedDb = AddOn.Package('Models').CompressedDb
        MasterLooterDb = AddOn.Package('Models').MasterLooterDb
        MasterLooterDbInstance = AddOn.Require('MasterLooterDb')
        AddOn.player = Player:Get("Player1")
    end)

    teardown(function()
        After()
        AddOn.player = nil
    end)

    describe("CompressedDb", function()
        it("handles compress and decompress", function()
            for _, v in pairs(TestData) do
                local c = CompressedDb.static:compress(v)
                --print(c)
                local d = CompressedDb.static:decompress(c)
                assert.is.same(v, d)
            end
        end)
        describe("audit codec compatibility", function()
            -- Captured from C_EncodingUtil on Forever 1.60.1 (71346).
            local clientBlob =
                'a1ubmpecX5pXklrkl5ibuto5PyU1WSGgKD8pdXlxaXJyanHxoTWJpSmZJWGpRcWZ+XnNS3Mz8' ..
                '/KLGJbmJmblFzEuLUgsSc5gWJSZsjYZpFW3AKRV13BlSWZuanFJYm7BudTgjwzLC3ISK4EGTJrEuNEts6i4RCEEKKsQABadxLQpODU5Py8FWRAA'
            local record = {
                id = 'codec-probe-1',
                timestamp = 1700000000,
                auditVersion = {major = 1, minor = 0, patch = 0},
                encounterName = 'Codec Probe',
                players = {{1, 'First Test Player'}, {2, 'Second Test Player'}},
                success = false,
            }

            local encoding
            before_each(function()
                encoding = _G.C_EncodingUtil
            end)

            after_each(function()
                _G.C_EncodingUtil = encoding
            end)

            it("reads a client-produced record with the offline Lua codecs", function()
                _G.C_EncodingUtil = nil
                local _, db = NewDb({record = clientBlob})
                assert.same(record, db:get('record'))
            end)

            it("prefers the client API and exchanges records with the Lua codecs", function()
                local _, db = NewDb()
                _G.C_EncodingUtil = nil
                db:put('lua', record)
                _G.C_EncodingUtil = encoding

                local compress = spy.on(encoding, 'CompressString')
                local decompress = spy.on(encoding, 'DecompressString')
                local encode = spy.on(encoding, 'EncodeBase64')
                local decode = spy.on(encoding, 'DecodeBase64')
                finally(function()
                    compress:revert()
                    decompress:revert()
                    encode:revert()
                    decode:revert()
                end)

                db:put('client', record)
                assert.same(record, db:get('lua'))
                assert.spy(compress).was.called(1)
                assert.spy(encode).was.called(1)
                assert.spy(decode).was.called(1)
                assert.spy(decompress).was.called(1)

                _G.C_EncodingUtil = nil
                assert.same(record, db:get('client'))
            end)

            it("falls back to Lua when client encoding returns nothing or decoding raises an error", function()
                _G.C_EncodingUtil = {
                    CompressString = encoding.CompressString,
                    EncodeBase64 = function() end,
                    DecodeBase64 = encoding.DecodeBase64,
                    DecompressString = function() error('Client decompression failed') end,
                }

                local _, db = NewDb({record = clientBlob})
                db:put('fallback', record)
                assert.same(record, db:get('fallback'))
                assert.same(record, db:get('record'))
            end)
        end)

        it("handles single-value set/get via key", function()
            local _, db = NewDb()
            for k, v in pairs(TestData) do
                db:put(k, v)
            end

            -- print('Length=' .. #db)

            local c_ipairs = CompressedDb.static.ipairs

            for k, _ in c_ipairs(db) do
                assert(db:get(k))
                -- print(format("ipairs(%d)/get(%d)", k, k) .. ' =>'  .. Util.Objects.ToString(db:get(k)))
            end

            for _, v in c_ipairs(db) do
                assert(v)
                -- print("ipairs/v" .. ' =>'  .. Util.Objects.ToString(v))
            end

        end)
        it("handles single-value get/set via insert", function()
            local _, db = NewDb()
            for _, v in pairs(TestData) do
                db:insert(v)
            end

            --print('Length=' .. #db)

            local c_pairs = CompressedDb.static.pairs

            for k, _ in c_pairs(db) do
                assert(db:get(k))
                -- print(format("pairs(%d)/get(%d)", k, k) .. ' =>'  .. Util.Objects.ToString(db:get(k)))
            end

            for _, v in c_pairs(db) do
                assert(v)
                -- print("pairs/v" .. ' =>'  .. Util.Objects.ToString(v))
            end
        end)
        it("handles table set/get via key", function()
            local _, db = NewDb()
            for _, k in pairs({'a', 'b', 'c'}) do
                db:put(k, {})
                -- print(Util.Objects.ToString(db:get(k)))
            end

            for _, v in pairs({{a='a', b=1, c= true}, {c='c', d=10.6, e=false}}) do
                for _, k in pairs({'a', 'b', 'c'}) do
                    db:insert(v, k)
                end
            end

            --print('Length_1=' .. #db.db)
            --print('Length_2=' .. #db)

            local c_pairs = CompressedDb.static.pairs

            for k, _ in c_pairs(db) do
                assert(db:get(k))
                -- print(format("pairs(%s)/get(%s)", k, k) .. ' =>' .. Util.Objects.ToString(db:get(k)))
            end

            for _, v in c_pairs(db) do
                assert(v)
                --print("pairs/v" .. ' =>'  .. Util.Objects.ToString(v))
            end
        end)
        it("handles delete via key", function()
            local db, cdb = NewDb()
            local values = {"a", "b", "c", "1", "2", "3"}

            for _, v in Util.Objects.Each(values) do
                cdb:insert(v)
            end

            for k, v in pairs(db['factionrealm']) do
                if k ~= CompressedDb.static.CompressionSettingsKey then
                    assert.Is.Not.Nil(v)
                end
            end

            cdb:del(2)
            cdb:del(5)

            assert(#db['factionrealm'] == 4)
            local values2 = Util(values):Copy()()
            Util.Tables.Remove(values2, 2)
            Util.Tables.Remove(values2, 5)

            local c_pairs = CompressedDb.static.pairs
            for k, v in c_pairs(cdb) do
                assert(v == values2[k])
            end
        end)
        it("handles delete via key and index", function()
            local _, cdb = NewDb()
            local values = {["a"] = {1, 2}, ["b"] = {}, ["c"] = {3, 4}, ["1"] = {"a", "z"}}

            for k, _ in pairs(values) do
                cdb:put(k, values[k])
            end

            cdb:del('b')
            cdb:del('a', 2)
            cdb:del('1', 1)


            local values2 = Util(values):Copy()()
            Util.Tables.Remove(values2, 'b')
            Util.Tables.Remove(values2['a'], 2)
            Util.Tables.Remove(values2['1'], 1)

            local c_pairs = CompressedDb.static.pairs
            for k, v in c_pairs(cdb) do
                assert.Is.Not.Nil(values2[k])
                assert(Util.Tables.Equals(v, values2[k], true))
            end
        end)
        it("handles filtered pairs", function()

            local _, cdb = NewDb()
            local values = {["a"] = {1}, ["b"] = {2}, ["c"] = {3, 4}, ["1"] = {2, "a", "z"}, ["2"] = {}}
            for k, _ in pairs(values) do
                cdb:put(k, values[k])
            end

            local function eval(k, v)
                --print('eval : ' .. tostring(k) .. ' = ' .. Util.Objects.ToString(v))
                return Util.Tables.ContainsValue(v, 2)
            end

            local c_pairs, count = CompressedDb.static.pairs, 0
            for k, v in c_pairs(cdb, eval) do
                --print('Here : ' .. k .. ' -> ' .. Util.Objects.ToString(v))
                assert(Util.Tables.ContainsKey(values, k))
                assert(Util.Tables.ContainsValue(values[k], 2))
                count = count + 1
            end

            assert(count == 2)
        end)

        --[[
        it("detects and removes nil values (numeric index)", function()
            local db, cdb = NewDb(TestSparseData)

            local c_pairs = CompressedDb.static.pairs

            local count = 0
            for k, _ in c_pairs(cdb) do
                assert(cdb:get(k))
                -- print(format("cdb pairs(%s)/get(%s)", tostring(k), tostring(k)) .. ' =>'.. Util.Objects.ToString(cdb:get(k)))
                count = count +1
            end
            assert(count == 6)

            for k, v in pairs(db.factionrealm) do
                assert(v)
                --print( Util.Objects.ToString(k) .. ' = ' .. Util.Objects.ToString(v))
            end
        end)
        it("detects and removes nil values (string index)", function()
            local _, cdb = NewDb(TestSparseData2)
            local c_pairs = CompressedDb.static.pairs

            local count = 0
            for k, _ in c_pairs(cdb) do
                assert(cdb:get(k))
                -- print(format("cdb pairs(%s)/get(%s)", tostring(k), tostring(k)) .. ' =>'.. Util.Objects.ToString(cdb:get(k)))
                count = count +1
            end
            assert(count == 6)

        end)
        --]]
    end)

    describe("MasterLooterDb", function()
        it("is created (empty)", function()
            local mldb = MasterLooterDb()
            assert(mldb)
            assert.equal(0, #mldb.db)
            assert(not mldb:IsInitialized())
        end)
        it("is populated (empty)", function()
            local mldb = MasterLooterDb()
            assert(mldb)
            mldb:Build({})
            assert(mldb:IsInitialized())
            assert.is.Nil(mldb.db.outOfRaid)
            assert.is.Nil(mldb.db.timeout)
            assert.is.Nil(mldb.db.showLootResponses)
            assert.are.same({ numButtons = 0}, mldb.db.buttons)
        end)
        it("is populated", function()
            local mldb = MasterLooterDb()
            assert(mldb)
            local mlSettings = NewAceDb(AddOn:MasterLooterModule().defaults)
            mldb:Build(
                    { db = mlSettings }
            )
            assert(mldb:IsInitialized())
            assert.is.Not.Nil(mldb.db.outOfRaid)
            assert.is.Not.Nil(mldb.db.timeout)
            assert.is.Not.Nil(mldb.db.timeout.enabled)
            assert.is.Not.Nil(mldb.db.timeout.duration)
            assert.is.Not.Nil(mldb.db.showLootResponses)
            assert(mldb.db.buttons.numButtons == 3)
        end)
        it("for transmit", function()
            local mldb = MasterLooterDb()
            assert(mldb)
            mldb:Build(
                {
                    db = {
                        profile = {
                            outOfRaid = true,
                            timeout   = {enabled = true, timeout = 120},
                            buttons   = {numButtons = 3}
                        }
                    }
                }
            )
            assert.are.same(
                    {db = {outOfRaid = true, timeout = {enabled = true, timeout = 120}, buttons = {numButtons = 3}}},
                    mldb:ForTransmit()
            )
        end)
    end)

    describe("MasterLooterDb (singleton)", function()
        local Comm = AddOn.Require('Core.Comm')
        local mlSettings = NewAceDb(AddOn:MasterLooterModule().defaults)

        it("Get(error)", function()
            assert.has.error(function() MasterLooterDbInstance:Get() end)
        end)
        it("Get(success)", function()
            AddOn:MasterLooterModule().db = mlSettings
            MasterLooterDbInstance:Get()
            MasterLooterDbInstance:Get(true)
        end)
        it("Send", function()
            AddOn:MasterLooterModule().db = mlSettings
            MasterLooterDbInstance:Send('Player1-Realm1')
        end)
        it("Set(error)", function()
            assert.has.error(function() MasterLooterDbInstance:Set() end)
            assert.has.error(function() MasterLooterDbInstance:Set(true) end)
        end)
        it("Set(success)", function()
            Comm:RegisterPrefix(C.CommPrefixes.Main)
            AddOn:MasterLooterModule().db = mlSettings

            local rcvd, before, after
            local subscription =
                Comm:Subscribe(
                        C.CommPrefixes.Main,
                        C.Commands.MasterLooterDb,
                        function(data) rcvd = unpack(data) end
                )
            before = MasterLooterDbInstance:Get()
            MasterLooterDbInstance:Send(AddOn.player)
            WoWAPI_FireUpdate(GetTime()+10)

            MasterLooterDbInstance:Set(rcvd)
            after = MasterLooterDbInstance:Get()

            assert.are.same(before, after)
            subscription:unsubscribe()
        end)
    end)
end)