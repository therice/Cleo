
local AddOnName, AddOn, Util, C, Player
--- @type Models.List.Configuration
local Configuration
--- @type Models.List.List
local List
--- @type Models.List.ActiveConfiguration
local ActivateConfiguration

describe("Lists", function()
	setup(function()
		AddOnName, AddOn = loadfile("Test/TestSetup.lua")(true, 'Modules_Lists')
		Util, C = AddOn:GetLibrary('Util'), AddOn.Constants
		Configuration, List = AddOn.Package('Models.List').Configuration, AddOn.Package('Models.List').List
		ActivateConfiguration = AddOn.Package('Models.List').ActiveConfiguration
		Player = AddOn.Package('Models').Player
		AddOnLoaded(AddOnName, true)
		SetTime()
		-- PlayerEnteredWorld()
	end)

	teardown(function()
		After()
	end)

	describe("lifecycle", function()
		it("is disabled on startup", function()
			local module = AddOn:ListsModule()
			assert(module)
			assert(module:IsEnabled())
		end)
		it("can be disabled", function()
			AddOn:ToggleModule("Lists")
			local module = AddOn:ListsModule()
			assert(module)
			assert(not module:IsEnabled())
		end)
		it("can be enabled", function()
			AddOn:ToggleModule("Lists")
			local module = AddOn:ListsModule()
			assert(module)
			assert(module:IsEnabled())
		end)
	end)

	describe("functional", function()
		--- @type Lists
		local lists
		--- @type ListsDataPlane
		local listsDp
		local _Send
		local DbDefaults

		setup(function()
			DbDefaults = {
				factionrealm = {
					configurations = {
						["614A4F87-AF52-34B4-E983-B9E8929D44AF"] = {
							["permissions"] = {
								["Player-4372-01D08047"] = {
									["bitfield"] = 5,
								},
								["Player-4372-011C6125"] = {
									["bitfield"] = 5,
								},
								["Player-1-00000001"] = {
									["bitfield"] = 5,
								},
								["Player-4372-01FC8D1A"] = {
									["bitfield"] = 3,
								},
								["Player-4372-0000835A"] = {
									["bitfield"] = 1,
								},
								["Player-4372-000054BB"] = {
									["bitfield"] = 1,
								},
							},
							["name"] = "Tempest Keep",
						},
					},
					lists = {
						["615247A9-311F-57E4-0503-CC3F53E61597"] = {
							["configId"] = "614A4F87-AF52-34B4-E983-B9E8929D44AF",
							["players"] = {
							},
							["name"] = "Chest, Shoulders, and Legs",
							["equipment"] = {
								"INVTYPE_CHEST", -- [1]
								"INVTYPE_SHOULDER", -- [2]
								"INVTYPE_LEGS", -- [3]
							},
						},
						["61534E26-36A0-4F24-51D7-BE511B88B834"] = {
							["configId"] = "614A4F87-AF52-34B4-E983-B9E8929D44AF",
							["equipment"] = {
								"INVTYPE_HEAD", -- [1]
							},
							["name"] = "Head, Feet, Wrist",
							["players"] = {
							},
						},
					},
				}
			}
			local db = NewAceDb(DbDefaults)
			lists = AddOn:ListsModule()
			lists.db = db
			lists:InitializeService()
			listsDp = AddOn:ListsDataPlaneModule()
			_Send = listsDp.Send
			listsDp.Send = function(...)
				_Send(...)
				WoWAPI_FireUpdate(GetTime()+10)
			end
		end)

		teardown(function()
			listsDp.Send = _Send
			listsDp = nil
			lists = nil
		end)

		it("provides configurations", function()
			local configs = lists:GetService():Configurations()
			assert(configs)
			assert.equal(1, Util.Tables.Count(configs))
			local config = Util.Tables.Values(configs)[1]
			assert(config)
			assert.equal("Tempest Keep", config.name)
			assert.equal("Player-4372-01FC8D1A", config:GetOwner().guid)
			local admins = config:GetAdministrators()
			assert.equal(3, #admins)
			assert.equal("Player-4372-01D08047", admins[1].guid)
			assert.equal("Player-4372-011C6125", admins[2].guid)
			assert.equal("Player-1-00000001", admins[3].guid)
		end)

		it("provides lists", function()
			local ls = lists:GetService():Lists("614A4F87-AF52-34B4-E983-B9E8929D44AF")
			assert(ls)
			assert.equal(2, Util.Tables.Count(ls))
			local l = Util.Tables.Values(ls)[1]
			assert(l)
			assert.equal("Chest, Shoulders, and Legs", l.name)
			local e = l:GetEquipment()
			assert.equal(3, Util.Tables.Count(e))
			assert.equal("INVTYPE_CHEST", e[1])
			assert.equal("INVTYPE_SHOULDER", e[2])
			assert.equal("INVTYPE_LEGS", e[3])

			l = Util.Tables.Values(ls)[2]
			assert(l)
			assert.equal("Head, Feet, Wrist", l.name)
			e = l:GetEquipment()
			assert.equal(1, Util.Tables.Count(e))
			assert.equal("INVTYPE_HEAD", e[1])
		end)
		it("provides unassigned equipment", function()
			local _, ua = lists:GetService():UnassignedEquipmentLocations("614A4F87-AF52-34B4-E983-B9E8929D44AF")
			assert.same(
				{'INVTYPE_2HWEAPON', 'INVTYPE_CLOAK', 'INVTYPE_FEET', 'INVTYPE_FINGER', 'INVTYPE_HAND', 'INVTYPE_HOLDABLE',
				 'INVTYPE_NECK', 'INVTYPE_RANGED', 'INVTYPE_RELIC', 'INVTYPE_SHIELD', 'INVTYPE_THROWN', 'INVTYPE_TRINKET',
				 'INVTYPE_WAIST', 'INVTYPE_WAND', 'INVTYPE_WEAPON', 'INVTYPE_WEAPONMAINHAND', 'INVTYPE_WEAPONOFFHAND', 'INVTYPE_WRIST'},
				ua
			)
		end)
		it("keeps the most recently modified default even if another list has a higher revision", function()
			local service = lists:GetService()
			local earlier = service.Configuration:Create()
			local later = service.Configuration:Create()
			earlier.status, later.status = Configuration.Status.Active, Configuration.Status.Active
			earlier.default, later.default = true, true
			local earlierList = service.List:Create(earlier.id)
			local laterList = service.List:Create(later.id)
			local now = GetServerTime()
			earlierList.revision, earlierList.modifiedAt = now + 10, now - 5
			laterList.revision, laterList.modifiedAt = now + 1, now

			finally(function()
				service.List:Remove(earlierList, false)
				service.List:Remove(laterList, false)
				service.Configuration:Remove(earlier, false)
				service.Configuration:Remove(later, false)
			end)

			service.Configuration:Add(earlier, false)
			service.Configuration:Add(later, false)
			service.List:Add(earlierList, false)
			service.List:Add(laterList, false)
			lists:ValidateConfigurations()
			assert.is_false(service.Configuration:Get(earlier.id).default)
			assert.is_true(service.Configuration:Get(later.id).default)
		end)

		it("shows the recorded modification time in list details", function()
			local list = List('tooltip-config', 'tooltip-list', 'Tooltip')
			list.modifiedAt, list.revision = GetServerTime(), GetServerTime() + 60
			local labels = {}
			local tip = {
				AddDoubleLine = function(_, label, value) labels[label] = value end,
				SetOwner = Util.Functions.Noop, AddLine = Util.Functions.Noop, ClearLines = Util.Functions.Noop,
				Show = Util.Functions.Noop, SetAnchorType = Util.Functions.Noop,
				GetHeight = function() return 100 end,
			}
			lists:UpdateMoreInfo({moreInfo = tip, GetName = function() return 'TooltipTest' end}, list)
			local formatter = AddOn.Package('Models').DateFormat('mm/dd/yyyy HH:MM:SS')
			assert.equals(formatter:format(list.modifiedAt), labels[AddOn.Locale.modified])
			assert.equals(list.revision, labels[AddOn.Locale.revision])
			assert.is_nil(labels[AddOn.Locale.replication_status])
			assert.is_nil(labels[AddOn.Locale.local_checkpoints])
		end)

		it("refreshes replication status and local checkpoints in open configuration details", function()
			local updates, hookScript = {}, Frame.HookScript
			Frame.HookScript = function(self, script, handler)
				if script == "OnUpdate" then updates[self] = handler end
				hookScript(self, script, handler)
			end
			finally(function() Frame.HookScript = hookScript end)
			AddOn:PrepareForLaunch()
			Frame.HookScript = hookScript

			local service, tab, locale = lists:GetService(), lists.configTab, AddOn.Locale
			local config = service.Configuration:Create()
			assert.is_true(service.Configuration.ShouldPersist())
			service.Configuration:Add(config, false)
			local settings = AddOn:ModuleSettings(lists:GetName() .. "_Configuration")
			local wasEnabled = settings.moreInfo
			local wasReplicating = AddOn:ReplicationModeEnabled()
			local tip, labels, draws = tab.moreInfo, {}, 0
			local clearLines, addLine = tip.ClearLines, tip.AddDoubleLine
			tip.ClearLines = function()
				labels, draws = {}, draws + 1
			end
			tip.AddDoubleLine = function(_, label, value) labels[label] = value end
			local status, inRaid
			local replication = AddOn.Require('Models.Replication.Engine')
			local getStatus = replication.GetStatus
			replication.GetStatus = function(_, configId)
				assert.equals(config.id, configId)
				return status
			end
			local raid = stub(_G, "IsInRaid", function() return inRaid or false end)
			finally(function()
				replication.GetStatus = getStatus
				raid:revert()
				tip.ClearLines, tip.AddDoubleLine = clearLines, addLine
				settings.moreInfo = wasEnabled
				if wasReplicating then AddOn.mode:Enable(C.Modes.Replication)
				else AddOn.mode:Disable(C.Modes.Replication) end
				service.configurationState[config.id] = nil
				service.Configuration:Remove(config, false)
				tab.configList:ClearSelection()
				tab:Refresh()
			end)

			AddOn.mode:Disable(C.Modes.Replication)
			settings.moreInfo = true
			tab:Refresh(config)
			local index = Util.Tables.FindFn(tab.configList:GetList(), function(entry) return entry.id == config.id end)
			tab.configList:SetTo(index)
			tab:Update()
			assert.is_true(tip:IsShown())
			assert.equals(config.id, labels[locale.configuration_id])
			assert.equals(locale.replication_off, labels[locale.replication_status])
			assert.equals("0", labels[locale.local_checkpoints])
			assert.is_nil(labels[locale.latest_checkpoint])
			assert.is_nil(labels[locale.automatic_guild_pulls])

			local refresh = assert(updates[tip])
			local initialDraws = draws
			refresh(tip, 1)
			assert.equals(initialDraws, draws)

			AddOn.mode:Enable(C.Modes.Replication)
			refresh(tip, 1)
			assert.equals(locale.replication_unavailable, labels[locale.replication_status])
			status = {guildPull = true}
			refresh(tip, 1)
			assert.equals(locale.replication_checking, labels[locale.replication_status])
			status = {guildPull = false}
			refresh(tip, 1)
			assert.equals(locale.replication_idle, labels[locale.replication_status])
			inRaid = true
			refresh(tip, 1)
			assert.equals(locale.replication_paused_in_raid, labels[locale.replication_status])

			AddOn.mode:Disable(C.Modes.Replication)
			assert(service:CreateCheckpoint(config.id))
			assert(service:CreateCheckpoint(config.id))
			service:SetAutomaticPullPaused(config.id, true)
			refresh(tip, 1)
			local formatter = AddOn.Package('Models').DateFormat('mm/dd/yyyy HH:MM:SS')
			local latest = service:GetCheckpoints(config.id)[1]
			assert.equals("2", labels[locale.local_checkpoints])
			assert.equals(formatter:format(latest.timestamp), labels[locale.latest_checkpoint])
			assert.equals(locale.replication_off, labels[locale.replication_status])
			assert.equals(locale.replication_paused_after_recovery, labels[locale.automatic_guild_pulls])
		end)

		it("anchors both configuration and list Details to the Lists page", function()
			AddOn:PrepareForLaunch()
			local config = Configuration.CreateInstance()
			local function check(tab, entity)
				local tip = tab.moreInfo
				lists:UpdateMoreInfo(tab, entity)
				assert.is_true(tip:GetOwner() == lists.interfaceFrame)
				assert.equals("ANCHOR_RIGHT", tip.anchorType)
				lists:UpdateMoreInfo(tab, nil)
				assert.is_false(tip:IsShown())
			end
			check(lists.configTab, config)
			check(lists.listTab, List.CreateInstance(config.id))
		end)

		it("preserves consecutive awards to the same list and a manual edit in one traffic batch", function()
			local service, records, loot = lists:GetService(), {}, {}
			local config = Configuration.CreateInstance()
			local list = List.CreateInstance(config.id)
			list:AddEquipment("INVTYPE_HEAD")
			local players = {}
			for i = 1, 18 do players[i] = GetRaidRosterInfo(i) end
			list:SetPlayers(unpack(players))
			config:SetAlternates(players[4], "Player2")
			service.Configuration:Add(config, false)
			service.List:Add(list, false)
			local active = service:Activate(config)
			local raid = active.listsActive[list.id]
			for _, slot in ipairs({1, 4, 6, 7, 13, 14, 15, 16, 17, 18}) do
				raid:AddPlayer(players[slot], slot)
			end

			local old, process = lists.activeConfig, lists._ProcessEvents
			local ml = stub(AddOn, "IsMasterLooter", true)
			local reactivate = stub(AddOn:MasterLooterModule(), "ReactivateConfiguration")
			local announce = stub(AddOn, "SendAnnouncement")
			local audit = stub(AddOn:TrafficAuditModule(), "Broadcast", function(_, r) table.insert(records, r) end)
			local items = stub(AddOn:LootAuditModule(), "Broadcast", function(_, r) table.insert(loot, r) end)
			finally(function()
				lists.activeConfig, lists._ProcessEvents = old, process
				ml:revert()
				reactivate:revert()
				announce:revert()
				audit:revert()
				items:revert()
			end)
			lists.activeConfig, lists._ProcessEvents = active, function() end
			local function award(player, reason)
				lists:OnAwardItem({
					winner = player, awardReason = reason, equipLoc = "INVTYPE_HEAD", link = "item:1234",
					NormalizedReason = function() return {text = reason, id = 1} end,
					toTable = function() return {} end,
				})
			end
			award(players[1], "minor_upgrade")
			award("Player2", "ms_need") -- the alt of the new first player
			award(players[6], "bank")
			local original = active:GetOriginalList(list.id)
			original:AddPlayer("Player3")
			service.List:Update(original, "players")
			assert.equals(0, #records)
			process(lists, lists:GetListEvents())
			assert.equals(3, #records)
			assert.equals(3, #loot)
			local history = AddOn.Package("Models").CompressedDb({})
			local function checkAward(i, raidAfter, overallAfter, unchanged)
				history:insert(records[i]:toTable())
				local record = AddOn.Package("Models.Audit").TrafficRecord:reconstitute(history:get(i))
				local guid, id = record:GetLootRecord()
				assert.equals(loot[i].id, id)
				assert.equals(Player:Get(loot[i].owner):ForTransmit(), guid)
				local changes = record:GetPriorityChanges()
				assert.same({before = 1, after = raidAfter}, changes.raid)
				assert.same({guid = guid, before = 1, after = overallAfter}, changes.winner)
				assert.equals(record.list.hash, records[i+1].ref.hash)
				assert.is_nil(record.priorities.before[3])
				assert.equals(unchanged, changes.unchanged)
			end
			checkAward(1, 6, 14, 12)
			checkAward(2, 10, 18, 8)
			assert.is_nil(records[3]:GetLootRecord())
			assert.is_nil(records[3]:GetPriorityChanges().raid)
			assert.equals(1, records[3]:GetPriorityChanges().added)
			assert.stub(reactivate).was.called(1)
		end)

		it("handles dao events", function()
			--- @type Models.Audit.TrafficRecord
			local TrafficRecord = AddOn.Package('Models.Audit').TrafficRecord
			local S = lists:GetService()
			--- @type Models.List.Configuration
			local C = Configuration.CreateInstance()
			--- @type Models.List.List
			local L = List.CreateInstance(C.id)

			local records = {
				[TrafficRecord.ResourceType.Configuration] = {
					[TrafficRecord.ActionType.Create] = 0,
					[TrafficRecord.ActionType.Delete] = 0,
					[TrafficRecord.ActionType.Modify] = {

					},
				},
				[TrafficRecord.ResourceType.List] = {
					[TrafficRecord.ActionType.Create] = 0,
					[TrafficRecord.ActionType.Delete] = 0,
					[TrafficRecord.ActionType.Modify] = {

					},
				},
			}

			--- @param record  Models.Audit.TrafficRecord
			local function IncrementAuditCount(record)
				local resourceType = record:GetResourceType()
				if record.action == TrafficRecord.ActionType.Modify then
					local attr = record:GetModifiedAttribute()
					if not records[resourceType][record.action][attr] then
						records[resourceType]
							[record.action]
							[attr] = 0
					end

					records[resourceType][record.action][attr] =
						records[resourceType][record.action][attr] + 1
				else
					records[resourceType][record.action] =
						records[resourceType][record.action] + 1
				end
			end

			local LA = AddOn:TrafficAuditModule()
			local _Broadcast = LA.Broadcast
			LA.Broadcast = function(self, record)
				IncrementAuditCount(record)
			end

			local _ProcessEvents, handlingEvents = lists._ProcessEvents, false
			lists._ProcessEvents = function(self, queue)
				if handlingEvents then
					_ProcessEvents(self, queue)
				end
			end

			S.Configuration:Add(C)
			C.name = "An Updated Name"
			C:RevokePermissions("Player1", Configuration.Permissions.Owner)
			C:GrantPermissions("Player1", Configuration.Permissions.Admin)
			C:GrantPermissions("Player2", Configuration.Permissions.Owner)
			S.Configuration:Update(C, 'name')
			S.Configuration:Update(C, 'permissions')
			handlingEvents = true
			lists:_ProcessEvents(lists:GetConfigurationEvents())
			handlingEvents = false

			L:AddPlayer("Player1")
			L:AddPlayer("Player2")
			L:AddPlayer("Player3")
			S.List:Add(L)
			L:AddEquipment("INVTYPE_WEAPON", "INVTYPE_2HWEAPON")
			S.List:Update(L, 'equipment')
			L:DropPlayer("Player2")
			S.List:Update(L, 'players')
			handlingEvents = true
			lists:_ProcessEvents(lists:GetListEvents())
			handlingEvents = false

			S.List:Remove(L)
			S.Configuration:Remove(C)

			assert.equal(1, records[TrafficRecord.ResourceType.Configuration][TrafficRecord.ActionType.Create])
			assert.equal(0, records[TrafficRecord.ResourceType.Configuration][TrafficRecord.ActionType.Delete])
			assert.equal(1, records[TrafficRecord.ResourceType.Configuration][TrafficRecord.ActionType.Modify]['name'])
			assert.equal(1, records[TrafficRecord.ResourceType.Configuration][TrafficRecord.ActionType.Modify]['permissions'])

			assert.equal(1, records[TrafficRecord.ResourceType.List][TrafficRecord.ActionType.Create])
			assert.equal(0, records[TrafficRecord.ResourceType.List][TrafficRecord.ActionType.Delete])
			assert.equal(1, records[TrafficRecord.ResourceType.List][TrafficRecord.ActionType.Modify]['equipment'])
			assert.equal(1, records[TrafficRecord.ResourceType.List][TrafficRecord.ActionType.Modify]['players'])

			finally(function()
				LA.Broadcast = _Broadcast
				lists._ProcessEvents = _ProcessEvents
			end)
		end)
		it("handles resource requests", function()
			local OnResourceResponse = listsDp.OnResourceResponse
			local response
			listsDp.OnResourceResponse = function(self, sender, payload)
				OnResourceResponse(self, sender, payload)
				response = listsDp:ReconstructResponse(payload)
			end

			listsDp:SendRequest(AddOn.player, nil, listsDp:CreateRequest(Configuration.name, "614A4F87-AF52-34B4-E983-B9E8929D44AF"))

			assert(response)
			local config = response:ResolvePayload()
			assert(config)
			assert.equal("614A4F87-AF52-34B4-E983-B9E8929D44AF", config.id)

			local dao = lists:GetService().List
			local source = dao:Get("615247A9-311F-57E4-0503-CC3F53E61597")
			local now = GetServerTime()
			source:NewRevision(now + 20)
			source:NewRevision(now)
			dao:Add(source, false)
			local cbCalled = false
			response = nil
			listsDp:SendRequest(AddOn.player, function() cbCalled = true end, listsDp:CreateRequest(List.name, source.id))
			assert(response)
			assert(cbCalled)
			local list = response:ResolvePayload()
			assert(list)
			assert.equal(source.id, list.id)
			assert.equals(now, response.modifiedAt)
			assert.is_nil(response.payload.modifiedAt)
			assert.equals(source:hash(), list:hash())
			assert.equals(now, dao:Get(source.id):GetModifiedAt())

			finally(function()
				listsDp.OnResourceResponse =  OnResourceResponse
			end)
		end)
		it("handles broadcast with removed list", function()
			local service = lists:GetService()
			local configs = service:Configurations()
			local config = Util.Tables.Values(configs)[1]
			local listToRemove = service.List:Get("61534E26-36A0-4F24-51D7-BE511B88B834")
			listsDp:Broadcast(config.id, AddOn.Constants.guild)

			service.List:Remove(listToRemove, false)

			local _OnBroadcastReceived = listsDp.OnBroadcastReceived

			listsDp.OnBroadcastReceived = function(self, payload)
				service.List:Add(listToRemove)
				_OnBroadcastReceived(self, payload)
			end


			listsDp:Broadcast(config.id, AddOn.Constants.guild)

			local lists = service:Lists(config.id)
			assert.equal(Util.Tables.Count(lists), 1)

			finally(function()
				-- add removed list back at end to restore to default state
				service.List:Add(listToRemove, false)
				listsDp.OnBroadcastReceived =  _OnBroadcastReceived
			end)
		end)
		it("handles broadcast request", function()
			local service = lists:GetService()
			local configs = service:Configurations()
			local config = Util.Tables.Values(configs)[1]

			local list = Util.Tables.Values(service:Lists(config.id))[1]
			local now = GetServerTime()
			config:NewRevision(now + 10)
			config:NewRevision(now - 1)
			list:NewRevision(now + 10)
			list:NewRevision(now)
			service.Configuration:Add(config, false)
			service.List:Add(list, false)

			local _OnBroadcastRequest, _OnBroadcastReceived = listsDp.OnBroadcastRequest, listsDp.OnBroadcastReceived
			local requestCount, receivedCount = 0, 0

			listsDp.OnBroadcastReceived =  function(self, payload, ...)
				receivedCount = receivedCount + 1
				assert.is_nil(payload.config.modifiedAt)
				assert.is_nil(payload.lists[list.id].modifiedAt)
				assert.equals(now - 1, payload.modifiedAt.config)
				assert.equals(now, payload.modifiedAt.lists[list.id])
				_OnBroadcastReceived(self, payload, ...)
			end

			listsDp.OnBroadcastRequest = function(self, sender, configId, cid)
				requestCount = requestCount + 1
				_OnBroadcastRequest(self, sender, configId, cid)
			end

			listsDp:SendBroadcastRequest(AddOn.player, config.id)

			assert.equal(requestCount, 1)
			assert.equal(receivedCount, 1)
			assert.equals(now - 1, service.Configuration:Get(config.id):GetModifiedAt())
			assert.equals(now, service.List:Get(list.id):GetModifiedAt())
			finally(function()
				listsDp.OnBroadcastRequest =  _OnBroadcastRequest
				listsDp.OnBroadcastReceived =  _OnBroadcastReceived
			end)
		end)
		it("handles configuration activation", function()
			for _ = 1, 3 do
				print("")
			end

			local config = lists:GetService():Configurations()["614A4F87-AF52-34B4-E983-B9E8929D44AF"]
			local masterLooter = AddOn.masterLooter

			AddOn:CallModule("MasterLooter")
			--- @type MasterLooter
			local _ml = AddOn:MasterLooterModule()
			local _IsHandled, _Activate, _ActivateConfiguration = _ml.IsHandled, lists:GetService().Activate, lists.ActivateConfiguration

			AddOn.masterLooter = Player:Get("Player1")
			_ml.IsHandled = function() return true end

			local activeConfig = _ml:BuildActiveConfig(config)

			AddOn.masterLooter = Player:Get("Player2")
			AddOn.player = Player:Get("Player1")

			local activateAttempts, activateConfigAttempts = 0, 0

			lists:GetService().Activate = function(...)
				activateAttempts = activateAttempts + 1
				-- first attempt we will simulate a blanket failure
				if activateAttempts == 1 then
					error("simulating failure")
				end

				return _Activate(...)
			end

			lists.ActivateConfiguration = function(self, idOrConfig, callback)
				activateConfigAttempts = activateConfigAttempts + 1
				local result, _Verify

				Util.Functions.try(
					function()
						local callbackWrapper = function(success, activated)
							if activateConfigAttempts >= 2 and activateConfigAttempts <=4 and activated then
								_Verify = activated.Verify

								if activateConfigAttempts == 2 then
									activated.Verify = function(self, config, lists)
										local verification = _Verify(self, config, lists)
										verification[1].verified = false

										return verification
									end
								elseif activateConfigAttempts == 3 then
									activated.Verify = function(self, config, lists)
										local verification = _Verify(self, config, lists)
										local listResults = verification[2]
										local listsVerifications = listResults[1]
										listsVerifications['615247A9-311F-57E4-0503-CC3F53E61597'].verified = false

										return verification
									end
								elseif activateConfigAttempts == 4 then
									activated.Verify = function(self, config, lists)
										local verification = _Verify(self, config, lists)
										local listResults = verification[2]
										local listsMissing = listResults[3]

										Util.Tables.Push(listsMissing, '615247A9-311F-57E4-0503-CC3F53E61599')

										return verification
									end
								end
							end

							callback(success, activated)
						end

						result = Util.Tables.New(_ActivateConfiguration(self, idOrConfig, callbackWrapper))
					end
				).finally(
					function()
						if _Verify and lists.activeConfig then
							lists.activeConfig.Verify = _Verify
						end
						_Verify = nil
					end
				)


				return Util.Tables.Unpack(result)
			end

			lists:OnActivateConfigReceived(AddOn.masterLooter, activeConfig)

			assert(lists.activeConfig ~= nil)

			finally(function()
				lists:DeactivateConfiguration(config)
				lists:GetService().Activate = _Activate
				lists.ActivateConfiguration = _ActivateConfiguration()
				_ml.IsHandled = _IsHandled
				AddOn.masterLooter = masterLooter
				AddOn:YieldModule("MasterLooter")
			end)
		end)

		it("builds a Forever guild roster from member GUIDs even before the client knows each player", function()
			WoWAPI_SetUnitName("player", "Mira", "Vale", "Player-1-00000001")
			local guild = AddOn:GetLibrary("GuildStorage")
			local roster = {}
			for i = 1, 40 do
				local name = "Guild Member" .. i
				roster[name] = {name = name, guid = format("Player-1-%08X", 1100 + i), classTag = "WARRIOR"}
			end
			roster["Mira Vale"] = {name = "Mira Vale"}
			local secret = {}
			roster["Restricted Member"] = {name = "Restricted Member", guid = secret}
			local restricted = stub(_G, "issecretvalue", function(value) return value == secret end)
			local members = stub(guild, "GetMembers").returns(roster)
			local lookup = spy.on(AddOn, "FindGroupUnit")
			local cache = AddOn.db.global.cache.player
			AddOn.db.global.cache.player = {}
			finally(function()
				AddOn.db.global.cache.player = cache
				restricted:revert()
				members:revert()
				lookup:revert()
				WoWAPI_SetUnitName("player")
			end)

			local players = AddOn:Players(false, true, true)
			assert.equals(41, Util.Tables.Count(players))
			assert.equals("Player-1-00000001", players["Mira Vale"].guid)
			assert.equals(roster["Guild Member40"].guid, players["Guild Member40"].guid)
			assert.equals("WARRIOR", players["Guild Member40"].class)
			-- Only the entry without a GUID should require a name lookup.
			assert.spy(lookup).was.called(1)
		end)

		it("renders priority rows without resolving display names or loading attendance mappings", function()
			AddOn:PrepareForLaunch()
			local service = lists:GetService()
			local config = service.Configuration:Create()
			local list = service.List:Create(config.id)
			local players = {}
			for i = 1, 40 do
				players[i] = Player(format("Player-1-%08X", 900 + i), "Member " .. i, "WARRIOR")
			end
			config:SetAlternates(players[1], players[40])
			service.Configuration:Add(config, false)
			list:SetPlayers(unpack(players))
			service.List:Add(list, false)

			local tab, priority = lists.listTab, lists.listPriorityTab
			local originalGet, byName = Player.Get, 0
			local get = stub(Player, "Get", function(self, key)
				if not Player.ParseGUID(key) then byName = byName + 1 end
				return originalGet(self, key)
			end)
			local mapping = spy.on(service, "PlayerMappingFunction")
			local row = priority.priorityEdits[1]
			local rgba
			local color = stub(row, "SetTextColor", function(_, ...) rgba = {...} end)
			local previousColor = RAID_CLASS_COLORS.WARRIOR
			RAID_CLASS_COLORS.WARRIOR = {r = 0.8, g = 0.6, b = 0.4}
			finally(function()
				RAID_CLASS_COLORS.WARRIOR = previousColor
				color:revert()
				mapping:revert()
				get:revert()
				service.List:Remove(list, false)
				service.Configuration:Remove(config, false)
			end)

			tab.config:SetList({[config.id] = config})
			tab.config:SetViaKey(config.id)
			priority:UpdatePriorities(true, list)
			assert.equals(0, byName)
			assert.spy(mapping).was_not.called()
			assert.same({0.8, 0.6, 0.4, 1}, rgba)
			assert.equals(players[40].guid, priority.priorityEdits[40].guid)
			assert.is_false(priority:HasPendingChanges())
			row:GetScript("OnEnter")(row)
			assert.spy(mapping).was.called(1)
			row:GetScript("OnLeave")(row)
		end)

		it("randomizes Forever guild mains in the selected rank range", function()
			AddOn:PrepareForLaunch()
			local service = lists:GetService()
			local previousPlayer = AddOn.player
			local previousMenuValue = _G.MSA_DROPDOWNMENU_MENU_VALUE
			WoWAPI_SetUnitName("player", "Mira", "Vale", "Player-1-00000001")
			AddOn.player = Player:Get("player")

			local roster, players = {}, {}
			local function AddMember(name, index, rank, level)
				local guid = format("Player-1-%08d", index)
				local player = Player(guid, name, "WARRIOR")
				roster[name] = {name = name, guid = guid, rankIndex = rank, level = level}
				players[name], players[guid], players[player:ForTransmit()] = player, player, player
				return player
			end
			local captain = AddMember("Arin Vale", 201, 1, 60)
			local officer = AddMember("Bela Vale", 202, 2, 60)
			local recruit = AddMember("Cato Vale", 203, 3, 60)
			local alt = AddMember("Dara Vale", 204, 2, 60)
			AddMember("Eli Vale", 205, 1, 59)

			local originalGet = Player.Get
			local get = stub(Player, "Get", function(self, key) return players[key] or originalGet(self, key) end)
			local guild = AddOn:GetLibrary("GuildStorage")
			local members = stub(guild, "GetMembers").returns(roster)
			local config = service.Configuration:Create()
			config:SetAlternates(officer, alt)
			service.Configuration:Add(config)
			local list = service.List:Create(config.id)
			list:SetPlayers(recruit)
			service.List:Add(list)

			local buttons, warning = {}, nil
			local captureMenu = stub(_G, "MSA_DropDownMenu_AddButton", function(info)
				buttons[#buttons + 1] = {text = info.text, func = info.func}
			end)
			local printWarning = stub(AddOn, "PrintWarning", function(_, message) warning = message end)
			finally(function()
				get:revert()
				members:revert()
				captureMenu:revert()
				printWarning:revert()
				_G.MSA_DROPDOWNMENU_MENU_VALUE = previousMenuValue
				service.List:Remove(list, false)
				service.Configuration:Remove(config, false)
				WoWAPI_SetUnitName("player")
				AddOn.player = previousPlayer
			end)

			local tab, priority = lists.listTab, lists.listPriorityTab
			tab.config:SetList(service:Configurations())
			tab.config:SetViaKey(config.id)
			tab.lists:SetTo(1)
			tab.listSettings:SetTo(priority.button.id)
			priority:Update()
			tab.listSettings:SetTo(lists.listEquipmentTab.button.id)

			local function ChooseRank(rank, qualifier)
				buttons = {}
				_G.MSA_DROPDOWNMENU_MENU_VALUE = {"RANK", rank}
				lists.ListActionsMenuInitializer({entry = list, module = lists}, 4)
				local option = buttons[Util.Tables.FindFn(buttons, function(button)
					return button.text:find(AddOn.Locale[qualifier], 1, true)
				end)]
				assert.is_not_nil(option)
				option.func()
			end

			ChooseRank(2, "this_rank_and_higher")
			assert.is_true(priority:IsShown())
			assert.is_true(priority:HasPendingChanges())
			local draft = priority:GetPriorities()
			local names = {}
			for index, player in ipairs(draft) do
				names[#names + 1] = player:GetName()
				assert.equals(player:GetName(), priority.priorityEdits[index]:GetText())
			end
			assert.same({captain:GetName(), officer:GetName()}, Util.Tables.Sort(names))
			assert.equals(recruit.guid, list:GetPlayer(1).guid)

			ChooseRank(2, "this_rank_only")
			assert.equals(1, #priority:GetPriorities())
			assert.equals(officer.guid, priority:GetPriorities()[1].guid)
			ChooseRank(2, "this_rank_and_lower")
			assert.equals(2, #priority:GetPriorities())
			assert.is_true(Util.Tables.ContainsValue(priority:GetPriorities(), recruit))

			draft = priority:GetPriorities()
			ChooseRank(4, "this_rank_only")
			assert.equals(format(AddOn.Locale["no_eligible_guild_priorities"], 60), warning)
			assert.is_true(draft == priority:GetPriorities())
		end)

		describe("list editor permissions", function()
			local service, config, list, first, second
			local menu, buttons
			local get, toggleMenu, addButton, previousMenuValue, wasDevelop

			before_each(function()
				AddOn:PrepareForLaunch()
				wasDevelop = AddOn:DevModeEnabled()
				AddOn.mode:Disable(C.Modes.Develop)
				service = lists:GetService()

				local owner = Player("Player-1-00000801", "Other Owner", "WARRIOR")
				first = Player("Player-1-00000802", "First Member", "WARRIOR")
				second = Player("Player-1-00000803", "Second Member", "WARRIOR")
				local players = {}
				for _, player in ipairs({owner, first, second}) do
					players[player.guid], players[player:ForTransmit()] = player, player
				end
				local originalGet = Player.Get
				get = stub(Player, "Get", function(self, key) return players[key] or originalGet(self, key) end)

				config = Configuration("editor-permissions", "Editor Permissions")
				config:SetOwner(owner)
				config:SetAlternates(first, second)
				service.Configuration:Add(config, false)
				list = List(config.id, "editor-permissions-list", "Editor Permissions List")
				list:SetPlayers(first, second)
				service.List:Add(list, false)

				previousMenuValue = _G.MSA_DROPDOWNMENU_MENU_VALUE
				menu, buttons = nil, {}
				toggleMenu = stub(_G, "MSA_ToggleDropDownMenu", function(_, _, dropdown) menu = dropdown end)
				addButton = stub(_G, "MSA_DropDownMenu_AddButton", function(info)
					buttons[#buttons + 1] = {text = info.text, func = info.func, disabled = info.disabled}
				end)
			end)

			after_each(function()
				toggleMenu:revert()
				addButton:revert()
				get:revert()
				_G.MSA_DROPDOWNMENU_MENU_VALUE = previousMenuValue
				service.List:Remove(list, false)
				service.Configuration:Remove(config, false)
				if wasDevelop then AddOn.mode:Enable(C.Modes.Develop) end
			end)

			local function MenuButtons(initializer, level, value)
				buttons = {}
				_G.MSA_DROPDOWNMENU_MENU_VALUE = value
				initializer(menu, level)
				return buttons
			end

			local function FindButton(menuButtons, label)
				for _, button in ipairs(menuButtons) do
					if button.text == label then return button end
				end
			end

			it("shows occupied raid priorities in order and clears stale alt tooltips", function()
				local tab, raid = lists.listTab, lists.listPriorityRaidTab
				tab.config:SetList({[config.id] = config})
				tab.config:SetViaKey(config.id)
				tab.lists:SetTo(1)
				local active = List(config.id, list.id, list.name)
				active:AddPlayer(second, 14)
				active:AddPlayer(first, 5)
				local current = stub(lists, "GetActiveConfiguration").returns({
					GetActiveList = function() return active end
				})
				finally(function() current:revert() end)

				raid:UpdatePriorities()
				assert.equals(first:GetAmbiguatedName(), raid.priorities[1]:GetText())
				assert.equals(second:GetAmbiguatedName(), raid.priorities[2]:GetText())
				assert.equals(AddOn.Locale.list_alts, raid.priorities[1].tipTitle)
				active = nil
				raid:UpdatePriorities()
				assert.equals("", raid.priorities[1]:GetText())
				assert.is_nil(raid.priorities[1].tipTitle)
			end)

			it("keeps both player identities when swapping priority rows", function()
				local saved = service.Configuration:Get(config.id)
				saved:SetOwner(AddOn.player)
				service.Configuration:Update(saved, "permissions", false)
				local tab, priority = lists.listTab, lists.listPriorityTab
				tab.config:SetList({[config.id] = saved})
				tab.config:SetViaKey(config.id)
				tab.lists:SetTo(1)
				tab.listSettings:SetTo(priority.button.id)
				priority:Update()
				local from, to = priority.priorityEdits[1], priority.priorityEdits[2]
				local mouse = stub(to, "IsMouseOver").returns(true)
				local focus = stub(from, "ClearFocus")
				finally(function()
					mouse:revert()
					focus:revert()
				end)
				from.x, from.y = 10, -20
				from:GetScript("OnDragStop")(from)
				assert.equals(second.guid, priority:GetPriorities()[1].guid)
				assert.equals(first.guid, priority:GetPriorities()[2].guid)
				assert.equals(second:GetAmbiguatedName(), from:GetText())
				assert.equals(first:GetAmbiguatedName(), to:GetText())
			end)

			it("requires a current owner or administrator role to change and save priorities", function()
				local tab, priority = lists.listTab, lists.listPriorityTab
				tab.config:SetList(service:Configurations())
				tab.config:SetViaKey(config.id)
				tab.lists:SetTo(1)
				tab.listSettings:SetTo(priority.button.id)
				priority:Update()

				local row = priority.priorityEdits[1]
				row:GetScript("OnMouseDown")(row, C.Buttons.Right)
				assert.is_nil(menu)
				priority:ClearPriorities()
				assert.is_false(priority:HasPendingChanges())

				local saved = service.Configuration:Get(config.id)
				saved:GrantPermissions(AddOn.player, Configuration.Permissions.Admin)
				service.Configuration:Update(saved, "permissions", false)
				priority:Update()

				row:GetScript("OnMouseDown")(row, C.Buttons.Right)
				assert.is_not_nil(menu)
				local initializer = lists.PriorityActionsMenuInitializer
				local moveAfter = MenuButtons(initializer, 3, "AFTER")[1].func
				moveAfter()
				assert.equals(second.guid, priority:GetPriorities()[1].guid)
				local save = assert(FindButton(MenuButtons(initializer, 2, "ALL"), AddOn.Locale.save))
				assert.is_false(save.disabled)

				menu = {entry = list, module = lists}
				local listButtons = MenuButtons(lists.ListActionsMenuInitializer, 1)
				local clear = assert(FindButton(listButtons, AddOn.Locale.clear))
				local openBulk = assert(FindButton(listButtons, AddOn.Locale.bulk_manage_priorities))
				local bulk = lists.bulkManageFrame
				openBulk.func()
				assert.is_true(bulk:IsShown())
				bulk.players:Options({}, {second})
				bulk.action:SetViaKey("Remove")

				saved:RevokePermissions(AddOn.player, Configuration.Permissions.Admin)
				service.Configuration:Update(saved, "permissions", false)
				local remove = row.xButton
				remove:GetScript("OnClick")(remove)
				priority:SetPriorityRelative(second, first)
				clear.func()
				bulk:Execute()
				bulk:Hide()
				openBulk.func()
				assert.is_false(bulk:IsShown())
				assert.equals(second.guid, priority:GetPriorities()[1].guid)
				assert.equals(first.guid, priority:GetPriorities()[2].guid)
				save.func()
				assert.equals(first.guid, service.List:Get(list.id):GetPlayer(1).guid)

				saved:GrantPermissions(AddOn.player, Configuration.Permissions.Admin)
				service.Configuration:Update(saved, "permissions", false)
				save.func()
				assert.equals(second.guid, service.List:Get(list.id):GetPlayer(1).guid)
			end)

			it("loads alt mappings once without losing unresolved players or reporting edits", function()
				local tab, alts = lists.configTab, lists.configAltsTab
				WoWAPI_SetUnitName("player", "Mira", "Vale", "Player-1-00000001")
				local missing = Player.Unknown("Player-1-00000999")
				config:SetAlternates(missing, Player.Unknown("Player-1-00000998"))
				tab.configList:SetList({config}):SetTo(1)
				local refresh = spy.on(alts, "UpdateAvailablePlayers")
				local row = alts.altEdits[1]
				local setText = row.SetText
				-- Model the synchronous edit callback that the offline widget omits.
				row.SetText = function(self, text)
					setText(self, text)
					local changed = self:GetScript("OnTextChanged")
					if changed then changed(self, false) end
				end
				finally(function()
					row.SetText = setText
					refresh:revert()
					WoWAPI_SetUnitName("player")
				end)

				alts:UpdatePlayers()
				assert.spy(refresh).was.called(1)
				assert.is_false(alts:HasPendingChanges())
				assert.equals(second.guid, alts:ProcessPlayers()[first.guid][1].guid)
				assert.equals("Player-1-00000998", alts:ProcessPlayers()[missing.guid][1].guid)
				row:Set(nil)
				assert.is_nil(alts.altEdits[2].guid)
				assert.is_true(alts:HasPendingChanges())
				alts:UpdatePlayers()
				assert.is_false(alts:HasPendingChanges())
			end)

			it("requires a current owner or administrator role to change and save alts", function()
				local tab, alts = lists.configTab, lists.configAltsTab
				tab:Refresh(config)
				local configs = tab.configList
				configs:SetTo(Util.Tables.FindFn(configs:GetList(), function(entry) return entry.id == config.id end))
				tab.configSettings:SetTo(alts.button.id)
				alts:Update()

				local row = alts.altEdits[2]
				row:GetScript("OnMouseDown")(row, C.Buttons.Right)
				assert.is_nil(menu)
				assert.equals(second.guid, row.guid)

				local saved = service.Configuration:Get(config.id)
				local owner = saved:GetOwner()
				saved:SetOwner(AddOn.player)
				service.Configuration:Update(saved, "permissions", false)
				row:GetScript("OnMouseDown")(row, C.Buttons.Right)
				assert.is_not_nil(menu)
				local remove = row.xButton
				remove:GetScript("OnClick")(remove)
				assert.is_nil(row.guid)
				-- The offline EditBox stub does not dispatch OnTextChanged on SetText.
				row:GetScript("OnTextChanged")(row, false)
				assert.is_true(alts:HasPendingChanges())
				local altButtons = MenuButtons(lists.ConfigAltsMenuInitializer, 1)
				local save = assert(FindButton(altButtons, AddOn.Locale.save))
				assert.is_false(save.disabled)

				saved:SetOwner(owner)
				service.Configuration:Update(saved, "permissions", false)
				save.func()
				assert.equals(second.guid, service.Configuration:Get(config.id):GetAlternates(first)[1].guid)

				saved:SetOwner(AddOn.player)
				service.Configuration:Update(saved, "permissions", false)
				save.func()
				assert.same({}, service.Configuration:Get(config.id):GetAlternates())
			end)
		end)

		it("clears General after deleting the selected configuration", function()
			AddOn:PrepareForLaunch()
			local config = lists:GetService().Configuration:Create()
			lists:GetService().Configuration:Add(config)
			lists.configTab:Refresh(config)
			local configs = lists.configTab.configList
			local index = Util.Tables.FindFn(configs:GetList(), function(entry) return entry.id == config.id end)
			assert.is_not_nil(index)
			configs:SetTo(index)
			lists.configTab:Update()

			local general = lists.configGeneralTab
			assert.equals(config.name, general.name:GetText())
			assert.is_true(general.status:HasValue())
			assert.is_true(general.owner:HasValue())
			lists:DeleteConfigurationOnClickYes(nil, config)

			assert.is_nil(configs:Selected())
			assert.equals("", general.name:GetText())
			assert.is_false(general.status:HasValue())
			assert.is_false(general.owner:HasValue())
			assert.equals(0, #general.admins.available:GetList())
			assert.equals(0, #general.admins.selected:GetList())
		end)
	end)
end)