local AddOnName, AddOn, Util, ItemRef, Player, C


describe("Loot", function()
	setup(function()
		AddOnName, AddOn = loadfile("Test/TestSetup.lua")(true, 'Modules_Loot')
		C = AddOn.Constants
		Util, ItemRef, Player =
			AddOn:GetLibrary('Util'),
			AddOn.Package('Models.Item').ItemRef,
			AddOn.Package('Models').Player
		AddOnLoaded(AddOnName, true)
	end)

	teardown(function()
		After()
	end)

	describe("lifecycle", function()
		teardown(function()
			AddOn:YieldModule("Loot")
		end)

		it("is disabled on startup", function()
			local loot = AddOn:LootModule()
			assert(loot)
			assert(not loot:IsEnabled())
		end)
		it("can be enabled", function()
			AddOn:ToggleModule("Loot")
			local loot = AddOn:LootModule()
			assert(loot)
			assert(loot:IsEnabled())
		end)
		it("can be disabled", function()
			AddOn:ToggleModule("Loot")
			local loot = AddOn:LootModule()
			assert(loot)
			assert(not loot:IsEnabled())
		end)
	end)

	describe("functional", function()
		--- @type Loot
		local loot

		setup(function()
			AddOn:MasterLooterModule().db.profile.showLootResponses = true
			AddOn:MasterLooterModule():UpdateDb()
			AddOn:ToggleModule("Loot")
			loot = AddOn:LootModule()
			WoWAPI_FireUpdate()
		end)

		teardown(function()
			AddOn:YieldModule("Loot")
		end)

		it("starts session", function()
			local ir = ItemRef('item:18831')
			ir.autoPass = true

			local lt = {
				ItemRef('item:18832'),
				ItemRef('item:18833'),
				ir
			}
			loot:Start(lt, false)
			assert.equal(#loot.items, 3)
			loot:Stop()
		end)
		it("adds single item", function()
			loot:AddSingleItem(ItemRef('item:18835'))
			local ir = ItemRef('item:18836')
			ir.autoPass = true
			loot:AddSingleItem(ir)
			assert.equal(#loot.items, 2)
			loot:Stop()
		end)
		it("handles duplicates", function()
			local lt = {
				ItemRef('item:18833'),
				ItemRef('item:18833'),
			}
			loot:Start(lt, false)
			assert.equal(#loot.items, 2)
			assert.are.same(loot.items[1].sessions, {1, 2})
			loot:Stop()
		end)
		it("anchors response buttons to their own row below the item details", function()
			loot:Start({ItemRef('item:18832')}, false)
			local entry = loot.EntryManager:GetEntry(loot.items[1])
			local button = entry.buttons[1]
			local setPoint = button.SetPoint
			local anchor, target, offset
			button.SetPoint = function(self, point, relativeTo, relativePoint, x, y)
				anchor, target, offset = relativePoint, relativeTo, y
				setPoint(self, point, relativeTo, relativePoint, x, y)
			end
			finally(function()
				button.SetPoint = setPoint
				loot:Stop()
			end)

			entry:UpdateButtons()
			assert.equals("BOTTOMLEFT", anchor)
			assert.is_true(rawequal(entry.frame, target))
			assert.is_true(offset > 0)
			assert.is_true(rawequal(entry.frame, entry.timer:GetParent()))
			assert.is_true(rawequal(entry.timer, entry.timeoutBar:GetParent()))
		end)

		it("handles response(s)", function()
			local lt = {
				ItemRef('item:18832'),
				ItemRef('item:18835'),
			}
			loot:Start(lt, false)
			AddOn:SendResponse(C.group, 1, 1)
			WoWAPI_FireUpdate(GetTime() + 10)
			assert(loot.items[1].responders[1][1] == 'Player1-Realm1')
			loot:Stop()
		end)
		it("handles event(s)", function()
			_G.UnitIsUnit = function(unit1, unit2) return true end
			AddOn.handleLoot = true
			AddOn.player = Player:Get("Player1")
			AddOn.masterLooter = AddOn.player

			local lt = {
				ItemRef('item:18832'),
				ItemRef('item:18835'),
			}
			loot:Start(lt, false)

			local item = loot.items[1]
			item.isRoll = true

			local entry = loot.EntryManager:GetEntry(item)
			loot.EntryManager:Recycle(entry)
			entry = loot.EntryManager:GetEntry(item)

			loot:OnRoll(entry, C.Responses.Roll)
			WoWAPI_FireUpdate(GetTime() + 10)
			assert.equal(#loot.awaitingRolls, 0)
			assert(tonumber(entry.rollResult:GetText()) >= 0)
		end)
		it("keeps a rejected response visible and allows a retry", function()
			local blocked = true
			local lockdown = stub(C_ChatInfo, "InChatMessagingLockdown", function() return blocked end)
			finally(function()
				lockdown:revert()
				loot:Stop()
			end)

			loot:Start({ItemRef('item:18832')}, false)
			local item = loot.items[1]
			local entry = loot.EntryManager:GetEntry(item)
			local button = entry.buttons[1]
			button:GetScript("OnClick")(button)
			WoWAPI_FireUpdate(GetTime() + 10)

			assert.is_falsy(item.rolled)
			assert.is_true(entry.frame:IsShown())
			assert.is_truthy(button:IsEnabled())
			assert.equals(AddOn.Locale.response_send_failed, entry.timeoutBar.text:GetText())
			assert.is_nil(item.responders[1])

			-- An expired countdown must leave the prompt available after a failed send.
			item.timeLeft = 0
			entry.timer:GetScript("OnUpdate")(entry.timer, 1)
			assert.is_falsy(item.responsePending)
			assert.is_falsy(item.rolled)

			blocked = false
			button:GetScript("OnClick")(button)
			WoWAPI_FireUpdate(GetTime() + 10)

			assert.is_true(item.rolled)
			assert.is_false(entry.frame:IsShown())
			assert.same({AddOn.player:GetName()}, item.responders[1])
		end)

		it("retries only the rejected copy when responding to identical items", function()
			local requests = {}
			local send = stub(AddOn, "SendResponse", function(_, target, session, response, _, callback)
				assert.equals(C.group, target)
				assert.equals(C.Responses.Pass, response)
				requests[#requests + 1] = {session = session, complete = callback}
			end)
			finally(function()
				send:revert()
				loot:Stop()
			end)

			loot:Start({ItemRef('item:18832'), ItemRef('item:18832')}, false)
			local item = loot.items[1]
			local entry = loot.EntryManager:GetEntry(item)
			loot:OnRoll(entry, C.Responses.Pass)

			assert.equals(2, #requests)
			assert.is_true(item.responsePending)
			loot:OnRoll(entry, C.Responses.Pass)
			assert.equals(2, #requests)

			requests[1].complete(true)
			requests[2].complete(false)
			assert.is_falsy(item.rolled)
			assert.is_true(entry.frame:IsShown())

			loot:OnRoll(entry, C.Responses.Pass)
			assert.equals(3, #requests)
			assert.equals(requests[2].session, requests[3].session)
			requests[3].complete(true)
			assert.is_true(item.rolled)
		end)

		it("ignores send results from an ended session", function()
			local complete
			local send = stub(AddOn, "SendResponse", function(_, _, _, _, _, callback) complete = callback end)
			finally(function()
				send:revert()
				loot:Stop()
			end)

			loot:Start({ItemRef('item:18832')}, false)
			local oldItem = loot.items[1]
			loot:OnRoll(loot.EntryManager:GetEntry(oldItem), C.Responses.Pass)
			loot:Stop()

			loot:Start({ItemRef('item:18835')}, false)
			local newItem = loot.items[1]
			local currentEntry = loot.EntryManager:GetEntry(newItem)

			complete(true)
			assert.is_falsy(oldItem.rolled)
			assert.is_falsy(newItem.rolled)
			assert.is_true(currentEntry.frame:IsShown())
			assert.equals(1, loot.EntryManager.numEntries)
		end)

		it("handles non-rolls", function()
			local lt = {
				ItemRef('item:18832'),
				ItemRef('item:18835'),
			}
			loot:Start(lt, false)
			local i1, i2 = loot.items[1], loot.items[2]
			loot:OnRoll(loot.EntryManager:GetEntry(i1), 1)
			loot:OnRoll(loot.EntryManager:GetEntry(i2), 3)
			WoWAPI_FireUpdate(GetTime() + 10)
			assert(i1.rolled)
			assert(i2.rolled)
		end)
	end)
end)