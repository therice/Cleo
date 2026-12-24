--- @type string
local AddOnName
--- @type AddOn
local AddOn
--- @type LibUtil
local Util
--- @type Models.Player
local Player
local C

local function stubItemBindings(bindings)
	local getInfo = C_Item.GetItemInfo
	stub(C_Item, "GetItemInfo", function(item)
		if bindings[item] == nil then return getInfo(item) end
		local info = {getInfo(item)}
		info[14] = bindings[item]
		return unpack(info, 1, 18)
	end)
end

describe("MasterLooter", function()
	setup(function()
		AddOnName, AddOn = loadfile("Test/TestSetup.lua")(true, 'Modules_MasterLooter')
		loadfile('Modules/Test/MasterLooterTestData.lua')()
		C = AddOn.Constants
		Util, Player = AddOn:GetLibrary('Util'), AddOn.Package('Models').Player
		AddOnLoaded(AddOnName, true)
		SetTime()
	end)

	teardown(function()
		--print(Util.Objects.ToString( AddOn.Require('Core.Event').private.metricsRcv:Summarize()))
		--print(Util.Objects.ToString( AddOn.Require('Core.Comm').private.metricsSend:Summarize()))
		--print(Util.Objects.ToString( AddOn.Require('Core.Comm').private.metricsRecv:Summarize()))
		--print(Util.Objects.ToString( AddOn.Require('Core.Comm').private.metricsFired:Summarize()))
		After()
	end)

	describe("lifecycle", function()
		teardown(function()
			AddOn:YieldModule("LootSession")
			AddOn:YieldModule("MasterLooter")
		end)

		it("is disabled on startup", function()
			local module = AddOn:MasterLooterModule()
			assert(module)
			assert(not module:IsEnabled())
		end)
		it("can be enabled", function()
			AddOn:ToggleModule("MasterLooter")
			local module = AddOn:MasterLooterModule()
			assert(module)
			assert(module:IsEnabled())
		end)
		it("can be disabled", function()
			AddOn:ToggleModule("MasterLooter")
			local module = AddOn:MasterLooterModule()
			assert(module)
			assert(not module:IsEnabled())
		end)
	end)

	describe("setup", function()
		local module, LM, Send

		before_each(function()
			_G.IsInRaidVal = true
			Send = AddOn.Send
			AddOn.player = Player:Get("Player1")
			AddOn:CallModule("MasterLooter")
			AddOn:CallModule("Lists")
			LM = AddOn:ListsModule()
			module = AddOn:MasterLooterModule()
			module.db.profile.usage = {
				state  = 1,
				whenLeader = true,
			}
			module.db.profile.lcSelectionMethod = 1
			_G.UnitIsUnit = function(unit1, unit2) return true end
			AddOn.Send = function(...)
				Send(...)
				WoWAPI_FireUpdate(GetTime()+10)
			end
		end)

		after_each(function()
			AddOn:YieldModule("LootSession")
			AddOn:YieldModule("Lists")
			AddOn:YieldModule("MasterLooter")
			AddOn:StopHandleLoot()
			AddOn.Send = Send
			AddOn.masterLooter = nil
			AddOn.player = nil
			module, LM = nil, nil
		end)

		it("when no configuration is specified", function()
			PlayerEnteredWorld()
			assert(module:IsDisabled())
		end)

		it("when ml is not configuration admin/owner", function()
			local db = NewAceDb(ListDataConfigNoAdmin)
			LM.db = db
			LM:InitializeService()
			PlayerEnteredWorld()
			assert(module:IsDisabled())
		end)

		it("when configuration has no lists", function()
			local db = NewAceDb(ListDataConfigAdminNoLists)
			LM.db = db
			LM:InitializeService()
			PlayerEnteredWorld()
			assert(module:IsDisabled())
		end)

		it("with valid configuration", function()
			local db = NewAceDb(ListDataComplete)
			LM.db = db
			LM:InitializeService()
			PlayerEnteredWorld()
			assert(module:IsEnabled())
		end)

		it("ignores a delayed roster update after configuration deactivation", function()
			LM.db = NewAceDb(ListDataComplete)
			LM:InitializeService()
			PlayerEnteredWorld()
			LM:DeactivateConfiguration(LM:GetActiveConfiguration().config)
			assert.is_true(module:IsHandled())
			module:OnPlayerEvent(C.Messages.PlayerLeftGroup, "Player2")
			assert.is_nil(LM:GetActiveConfiguration())
		end)

		describe("chest awards", function()
			local state, slots, award, give, announce, onAward, messages, endSession
			local link, other, source, recipients
			before_each(function()
				state = assert:snapshot()
				WoWAPI_SetUnitName("player", "Jack", "Burten")
				WoWAPI_SetUnitName("raid2", "Xenocide", "Zek")
				link = select(2, C_Item.GetItemInfo(278665))
				other = select(2, C_Item.GetItemInfo(18832))
				slots = {other, link}
				stub(_G, "GetNumLootItems", function() return #slots end)
				stub(_G, "LootSlotHasItem", function(slot) return not not slots[slot] end)
				stub(_G, "GetLootSlotLink", function(slot) return slots[slot] end)
				stub(_G, "GetLootSlotInfo", 101, "Loot", 1, nil, 4)
				source = "GameObject-0-4379-3052-1065-999999-00076A3954"
				stub(_G, "GetLootSourceInfo", function() return source end)
				stub(_G, "UnitIsConnected", true)
				recipients = {[2] = "Xenocide Zek"}
				stub(_G, "GetMasterLootCandidate", function(_, index) return recipients[index] end)
				give = stub(_G, "GiveMasterLoot")
				stub(module, "IsHandled", true)
				stub(AddOn:LootAllocateModule(), "GetCandidateData")
				announce = stub(module, "AnnounceAward")
				onAward = stub(LM, "OnAwardItem")
				messages = {}
				stub(module, "Send", function(_, channel, command)
					messages[#messages + 1] = {channel, command}
				end)
				endSession = nil
				stub(module, "ScheduleTimer", function(_, callback, delay)
					if delay == 1 then endSession = callback end
					return callback
				end)
				module:OnLootReady()
				module:AddLootTableItem(link, module:GetLootSlot(2).source)
				module.lootTable[1].sent = true
				module.running = true
				award = {session = 1, winner = "Xenocide Zek", link = link,
					NormalizedReason = function() return {text = "Major Upgrade"} end}
			end)

			after_each(function()
				state:revert()
				WoWAPI_SetUnitName("player", nil)
				WoWAPI_SetUnitName("raid2", nil)
			end)

			describe("loot and display links", function()
				-- The loot window and the allocation UI returned these different links for one drop.
				local cached, binding
				local raw = "|cnIQ4:|Hitem:278943::::::::60:1484::::1:28:181:::::|h[Bracers of Elsewhere]|h|r"
				local display = "|cnIQ4:|Hitem:278943::::::::60:1484:::::::::|h[Bracers of Elsewhere]|h|r"

				before_each(function()
					WoWAPI_SetUnitName("raid2", "Modi", "Prime")
					recipients[2] = "Modi Prime"
					slots = {false, raw}
					cached, binding = true, Enum.ItemBind.OnAcquire
					module.lootTable, module.running = {}, false
					local getInfo = C_Item.GetItemInfo
					stub(C_Item, "GetItemInfo", function(item)
						if tostring(item):find("item:278943:") then
							if not cached then return nil end
							return "Bracers of Elsewhere", display, 4, 70, 60, "Armor", "Mail", 1,
								"INVTYPE_WRIST", 1, 0, Enum.ItemClass.Armor, 3, binding
						end
						return getInfo(item)
					end)
					module:OnLootReady()
				end)

				local function prepareAward()
					module:AddLootTableItem(slots[2], module:GetLootSlot(2).source)
					local entry = module:GetLootTableEntry(1)
					entry.sent, module.running = true, true
					local items = AddOn.Package("Models.Item")
					local ref = items.LootTableEntry.ItemRefFromTransmit(entry:ForTransmit(), 1)
					local allocation = items.LootAllocateEntry.FromItemRef(ref, 1)
					allocation.candidates["Modi Prime"] = {class = "WARLOCK", response = 1}
					award = allocation:GetItemAward("Modi Prime", {key = "disenchant", text = "Disenchant", sort = 401})
					assert.equals(display, award.link)
				end

				it("opens the session once the client recognizes the resolved wrist armor link", function()
					stub(C_Item, "IsEquippableItem", function(item) return item == display end)
					cached = false
					module:OnLootOpened()
					assert.equals(0, #module.lootTable)
					assert.is_not_nil(module.lootOpenRetry)
					cached = true
					module.lootOpenRetry()
					assert.is_nil(module.lootOpenRetry)
					assert.is_true(AddOn:LootSessionModule():IsRunning())
					assert.equals(1, #module.lootTable)
					assert.equals(raw, module.lootTable[1].item)
					assert.equals(2, module.lootTable[1]:GetSlot():get())
					assert.stub(give).was_not.called()
				end)

				it("respects equipment, BoE and quality filters for resolved links", function()
					local equippable = false
					stub(C_Item, "IsEquippableItem", function(item) return equippable and item == display end)
					assert.is_false(module:ShouldAddItem(raw, 4))
					equippable = true
					assert.is_true(module:ShouldAddItem(raw, 4))
					assert.is_false(module:ShouldAddItem(raw, 1))
					binding = Enum.ItemBind.OnEquip
					assert.is_false(module:ShouldAddItem(raw, 4))
				end)

				it("awards the original drop for disenchant and waits for the chest slot to clear", function()
					prepareAward()
					module:Award(award)
					assert.stub(give).was.called_with(2, 2)
					assert.stub(onAward).was_not.called()
					module:OnLootSlotCleared(2)
					assert.stub(onAward).was.called(1)
					assert.equals("Modi Prime", module.lootTable[1].awarded)
					endSession()
					assert.is_false(module.running)
				end)

				it("accepts a client-resolved link for unfamiliar fields on a corpse", function()
					source = "Creature-0-4379-3052-1065-999999-00076A3954"
					slots[2] = raw:gsub("1:28:181", "2:999:45:2:76:11:87:0")
					module:OnLootReady()
					prepareAward()
					slots = {slots[2]}
					module:Award(award)
					assert.stub(give).was.called_with(1, 2)
				end)

				it("rejects a changed unknown modifier even if both drops resolve to the same display", function()
					slots[2] = raw:gsub("1:28:181", "1:99:97")
					module:OnLootReady()
					prepareAward()
					slots[2] = slots[2]:gsub("1:99:97", "1:99:98")
					assert.is_false(module:Award(award))
					assert.stub(give).was_not.called()
				end)

				it("still checks the original drop after a slot move for Award Later", function()
					prepareAward()
					slots = {raw}
					recipients[3] = "Jack Burten"
					stub(AddOn.player, "GetName", "Jack Burten")
					stub(module, "HaveFreeSpaceForItem", true)
					local bagged = stub(module, "RegisterAndAnnounceLootedToBags")
					module:Award(AddOn.Package("Models.Item").DeferredItemAward(1, display))
					assert.stub(give).was.called_with(1, 3)
					assert.stub(bagged).was_not.called()
					module:OnLootSlotCleared(1)
					assert.stub(bagged).was.called(1)
				end)

				it("rejects a replacement even when the new slot link matches the display link", function()
					prepareAward()
					slots[2] = display
					assert.is_false(module:Award(award))
					assert.stub(give).was_not.called()
					assert.is_true(module:HaveUnawardedItems())
				end)

				it("rejects a stale award for a different variant and explains the failure", function()
					prepareAward()
					award.link = display:gsub("278943::::::", "278943::::::409")
					local printed
					stub(AddOn, "Print", function(_, message) printed = message end)
					assert.is_false(module:Award(award))
					assert.stub(give).was_not.called()
					assert.matches("Bracers of Elsewhere", printed)
					assert.matches("Modi Prime", printed)
					assert.matches("loot window", printed)
				end)
			end)

			it("uses the new slot and ends the session only after that slot clears", function()
				slots = {link, other}
				module:Award(award)
				assert.stub(give).was.called_with(1, 2)
				WoWAPI_FireEvent("CHAT_MSG_LOOT", "Xenocide Zek receives loot: " .. link .. ".")
				module:OnLootSlotCleared(2)
				assert.stub(announce).was_not.called()
				assert.is_true(module:HaveUnawardedItems())
				module:OnLootClosed()
				module:OnLootSlotCleared(1)
				assert.stub(announce).was.called(1)
				assert.stub(onAward).was.called(1)
				assert.is_false(module:HaveUnawardedItems())
				endSession()
				assert.is_false(module.running)
				assert.same({{C.group, C.Commands.Awarded}, {C.group, C.Commands.LootSessionEnd}}, messages)
			end)

			it("does not give out a replacement item or credit its removal", function()
				slots[2] = other
				assert.is_false(module:Award(award))
				assert.stub(give).was_not.called()
				module:OnLootSlotCleared(2)
				assert.stub(announce).was_not.called()
				assert.stub(onAward).was_not.called()
				assert.is_true(module:HaveUnawardedItems())
			end)

			it("refreshes a vanished slot for Award Later and waits for the new one", function()
				slots = {link}
				stub(AddOn.player, "GetName", "Jack Burten")
				stub(module, "HaveFreeSpaceForItem", true)
				local bagged = stub(module, "RegisterAndAnnounceLootedToBags")
				award.winner = nil
				-- The master looter is not in the candidate list yet.
				assert.is_false(module:Award(award))
				assert.equals(0, #module.lootQueue)
				assert.stub(give).was_not.called()
				recipients[3] = "Jack Burten"
				module:Award(award)
				assert.stub(give).was.called_with(1, 3)
				WoWAPI_FireEvent("CHAT_MSG_LOOT", "You receive loot: " .. link .. ".")
				assert.stub(bagged).was_not.called()
				module:OnLootSlotCleared(1)
				assert.stub(bagged).was.called(1)
			end)

			it("does not dispatch when the chest source cannot be verified", function()
				source = nil
				assert.is_false(module:Award(award))
				assert.stub(give).was_not.called()
				assert.equals(0, #module.lootQueue)
			end)

			it("cannot confirm a pending award from a reused slot in a new window", function()
				module:Award(award)
				assert.is_false(module:Award(award))
				assert.stub(give).was.called(1)
				local pending = module.lootQueue[1]
				module:OnLootClosed()
				module:OnLootReady()
				module:OnLootOpened()
				module:OnLootSlotCleared(2)
				assert.stub(announce).was_not.called()
				assert.stub(onAward).was_not.called()
				assert.is_true(module:HaveUnawardedItems())
				module:OnGiveLootTimeout(pending)
				assert.equals(0, #module.lootQueue)
			end)

			it("keeps a timed out award retryable without crediting a later clear", function()
				module:Award(award)
				local pending = module.lootQueue[1]
				assert.is_not_nil(pending)
				local printMessage = stub(AddOn, "Print")
				module:OnGiveLootTimeout(pending)
				assert.stub(printMessage).was.called(1)
				assert.is_true(module:HaveUnawardedItems())
				assert.equals(0, #module.lootQueue)
				module:OnLootSlotCleared(2)
				assert.stub(announce).was_not.called()
				assert.stub(onAward).was_not.called()
				assert.is_nil(endSession)
				module:OnLootClosed()
				module:OnLootReady()
				module:OnLootOpened()
				module:Award(award)
				assert.stub(give).was.called(2)
				module:OnGiveLootTimeout(pending)
				assert.stub(printMessage).was.called(1)
				module:OnLootSlotCleared(2)
				assert.stub(announce).was.called(1)
				assert.stub(onAward).was.called(1)
			end)
		end)

		describe("automatic award confirmation", function()
			local state, link, count, source, give, announce, printMessage
			local function receipt()
				return "Missed Shift receives loot: " .. link .. (count > 1 and "x" .. count or "") .. "."
			end

			before_each(function()
				state = assert:snapshot()
				WoWAPI_SetUnitName("player", "Jack", "Burten")
				WoWAPI_SetUnitName("raid2", "Missed", "Shift")
				link = "|cff1eff00|Hitem:15215::::::409:::::::::|h[Robes of Spirit]|h|r"
				count = 1
				source = "Creature-0-4379-3052-1065-259902-00076A3954"
				stub(module, "IsHandled", true)
				stub(_G, "UnitIsConnected", true)
				stub(_G, "GetMasterLootCandidate", function(_, index)
					if index == 2 then return "Missed Shift" end
				end)
				stub(_G, "GetNumLootItems", 1)
				stub(_G, "GetLootSlotInfo", function() return 101, "Robes", count, nil, 2 end)
				stub(_G, "GetLootSlotLink", link)
				stub(_G, "GetLootSourceInfo", function() return source end)
				stubItemBindings({[link] = Enum.ItemBind.OnEquip})
				stub(module, "ShouldAutoAward", true, "normal", "Missed Shift")
				give = stub(_G, "GiveMasterLoot")
				announce = stub(module, "AnnounceAward")
				printMessage = stub(AddOn, "Print")
			end)

			after_each(function()
				state:revert()
				WoWAPI_SetUnitName("player", nil)
				WoWAPI_SetUnitName("raid2", nil)
			end)

			it("accepts an immediate receipt exactly once even if the slot clears later", function()
				give:revert()
				local timeout, cancelled
				stub(AddOn, "_IsTestContext", false)
				stub(module, "ScheduleTimer", function(_, callback)
					timeout = callback
					return "awardTimer"
				end)
				stub(module, "CancelTimer", function(_, timer) cancelled = timer end)
				stub(_G, "GiveMasterLoot", function()
					WoWAPI_FireEvent("CHAT_MSG_LOOT", receipt())
				end)
				module:OnLootReady()
				module:OnLootOpened()
				assert.equals("awardTimer", cancelled)
				assert.equals(0, #module.lootQueue)
				assert.is_true(module:GetLootSlot(1).looted)
				module:OnLootSlotCleared(1)
				timeout()
				assert.stub(announce).was.called(1)
				assert.stub(printMessage).was_not.called()
			end)

			it("matches the recipient, variant and quantity after closing without consuming a replacement slot", function()
				count = 3
				module:OnLootReady()
				module:OnLootOpened()
				local pending = module.lootQueue[1]
				module:OnLootClosed()
				source = "Creature-0-4379-3052-1065-259902-00076A3955"
				module:OnLootReady()
				local secret = {}
				stub(_G, "issecretvalue", function(value) return value == secret end)
				WoWAPI_FireEvent("CHAT_MSG_LOOT", secret)
				WoWAPI_FireEvent("CHAT_MSG_LOOT", (receipt():gsub("Missed Shift", "Another Player")))
				WoWAPI_FireEvent("CHAT_MSG_LOOT", (receipt():gsub("15215", "17056")))
				WoWAPI_FireEvent("CHAT_MSG_LOOT", (receipt():gsub(":409:", ":410:")))
				WoWAPI_FireEvent("CHAT_MSG_LOOT", (receipt():gsub("x3", "")))
				assert.equals(1, #module.lootQueue)
				assert.stub(announce).was_not.called()
				WoWAPI_FireEvent("CHAT_MSG_LOOT", receipt())
				module:OnGiveLootTimeout(pending)
				assert.equals(0, #module.lootQueue)
				assert.is_false(module:GetLootSlot(1).looted)
				assert.stub(announce).was.called(1)
				assert.stub(printMessage).was_not.called()
			end)

			it("does not dispatch a second award when the same pending drop is read again", function()
				module:OnLootReady()
				module:OnLootOpened()
				module:OnLootReady()
				module:OnLootOpened()
				assert.stub(give).was.called(1)
				assert.equals(1, #module.lootQueue)
				WoWAPI_FireEvent("CHAT_MSG_LOOT", receipt())
				assert.equals(0, #module.lootQueue)
				assert.stub(announce).was.called(1)
				assert.stub(printMessage).was_not.called()
			end)

			it("waits for slot clears when two sources send identical drops to the same player", function()
				module:OnLootReady()
				module:OnLootOpened()
				module:OnLootClosed()
				source = "Creature-0-4379-3052-1065-259902-00076A3955"
				module:OnLootReady()
				module:OnLootOpened()
				assert.stub(give).was.called(2)
				module:OnLootSlotCleared(1)
				-- The receipt can belong to the award that just cleared.
				WoWAPI_FireEvent("CHAT_MSG_LOOT", receipt())
				assert.stub(announce).was.called(1)
				assert.equals(1, #module.lootQueue)
			end)

			it("still reports a timeout without confirmation and ignores late receipts", function()
				module:OnLootReady()
				module:OnLootOpened()
				local pending = module.lootQueue[1]
				WoWAPI_FireEvent("CHAT_MSG_LOOT", "Smoovies Forever receives loot: |Hitem:17056|h[Light Feather]|h.")
				module:OnGiveLootTimeout(pending)
				WoWAPI_FireEvent("CHAT_MSG_LOOT", receipt())
				assert.stub(announce).was_not.called()
				assert.stub(printMessage).was.called(1)
				assert.is_false(pending.lootSlot.looted)
			end)
		end)

		it("routes matching supplies to the configured raid member without adding them to the session", function()
			local state, db = assert:snapshot(), module.db
			module.db = {profile = Util.Tables.Copy(db.profile)}
			finally(function()
				state:revert()
				module.db = db
				WoWAPI_SetUnitName("player", nil)
				WoWAPI_SetUnitName("raid2", nil)
			end)
			local profile = module.db.profile
			profile.autoAward, profile.autoAwardType = true, 2
			profile.autoAwardTo, profile.autoAwardReason = "Missed Shift", "bank"
			profile.autoAddNonEquipable = true
			WoWAPI_SetUnitName("player", "Jack", "Burten")
			WoWAPI_SetUnitName("raid2", "Missed", "Shift")
			stub(module, "IsHandled", true)
			stub(_G, "UnitIsConnected", true)
			stub(_G, "GetMasterLootCandidate", function(_, index)
				if index == 2 then return "Missed Shift" end
			end)
			local give = stub(_G, "GiveMasterLoot")
			local announcement
			stub(AddOn, "SendAnnouncement", function(_, message) announcement = message end)
			local _, link = C_Item.GetItemInfo(2592)
			local _, weapon = C_Item.GetItemInfo(15215)
			local _, token = C_Item.GetItemInfo(279031)
			stubItemBindings({[link] = Enum.ItemBind.None, [weapon] = Enum.ItemBind.OnEquip})
			local class
			stub(C_Item, "IsEquippableItem", function(item) return item == weapon end)
			stub(C_Item, "GetItemInfoInstant", function() return 2592, nil, nil, "", 1, class, 1 end)
			stub(_G, "GetNumLootItems", 1)
			stub(_G, "GetLootSlotInfo", 101, "Supplies", 3, nil, 2)
			stub(_G, "GetLootSlotLink", link)
			stub(_G, "GetLootSourceInfo", "Creature-0-4379-3052-1065-259902-00076A3954")

			for i, itemClass in ipairs({7, 5, 0, 15}) do
				class = itemClass
				module.running = i > 1
				assert.is_false(module:ShouldAddItem(link, 2))
				announcement = nil
				module:OnLootReady()
				module:OnLootOpened()
				assert.stub(give).was.called(i)
				assert.stub(give).was.called_with(1, 2)
				assert.equals(0, #module.lootTable)
				module:OnLootSlotCleared(1)
				assert.equals(0, #module.lootQueue)
				assert.matches("Missed Shift", announcement)
				assert.matches(AddOn.Locale.bank, announcement)
				module:OnLootClosed()
			end
			module.running = false

			assert.is_false(module:ShouldAutoAward(weapon, 2))
			assert.is_false(module:ShouldAutoAward(token, 2))
			assert.is_false(module:ShouldAutoAward(link, 3))
			profile.autoAwardType = module.AutoAwardType.Equipable
			assert.is_true(module:ShouldAutoAward(weapon, 2))
			assert.is_false(module:ShouldAutoAward(token, 2)) -- Bind on Pickup
			assert.is_false(module:ShouldAutoAward(link, 2))
			profile.autoAwardType = module.AutoAwardType.All
			assert.is_true(module:ShouldAutoAward(link, 2))
			assert.is_true(module:ShouldAutoAward(weapon, 2))
			profile.autoAwardUpperThreshold = 3
			stub(_G, "GetLootThreshold", 3)
			assert.is_true(module:ShouldAutoAward(link, 3))
			assert.is_false(module:ShouldAutoAward(link, 2))
			profile.autoAward = false
			assert.is_false(module:ShouldAutoAward(link, 3))
			profile.autoAward = true
			WoWAPI_SetUnitName("raid2", nil)
			assert.is_false(module:ShouldAutoAward(link, 3))
		end)

		it("shows saved automatic award categories, explains each option and saves all checkbox combinations", function()
			local db, previousTab = module.db, module.autoAwardsTab
			module.db = {profile = Util.Tables.Copy(db.profile)}
			finally(function() module.db, module.autoAwardsTab = db, previousTab end)
			local profile = module.db.profile
			profile.autoAward, profile.autoAwardType = true, 2 -- previously Not Equipable
			local tab = CreateFrame("Frame")
			module:LayoutAutoAwardsTab(tab)
			local dropdown = tab.itemsAAType
			dropdown:OpenMenu()
			local entries = dropdown:GetMenuDescription().entries
			assert.equals(3, #entries)
			local examples = {"weapons", "reagents", "recipes"}
			for i, entry in ipairs(entries) do
				local lines = {}
				entry.tooltipFunc({
					SetText = function(_, title) assert.equals(entry.text, title) end,
					AddLine = function(_, text) lines[#lines + 1] = text end,
				})
				assert.matches(examples[i], lines[1])
				assert.matches("Bind on Pickup", lines[2])
			end

			local function check(id, label, equipment, materials, other)
				assert.equals(id, profile.autoAwardType)
				assert.equals(label, dropdown:GetText())
				assert.equals(id ~= 0, module:AutoAwardsEnabled())
				for i, selected in ipairs({equipment, materials, other}) do
					assert.equals(selected, entries[i].isSelected(entries[i].data))
				end
			end
			local function toggle(index)
				local entry = entries[index]
				entry.callback(entry.data)
			end
			check(2, "All Except Equipment", false, true, true)
			toggle(1)
			check(99, "All Items", true, true, true)
			toggle(3)
			check(3, "Equipment & Materials", true, true, false)
			toggle(2)
			check(1, "Equipment Only", true, false, false)
			toggle(3)
			check(module.AutoAwardType.EquipmentAndOther, "Equipment & Other Items", true, false, true)
			toggle(1)
			check(module.AutoAwardType.Other, "Other Items Only", false, false, true)
			toggle(3)
			check(0, "None", false, false, false)
			toggle(2)
			check(module.AutoAwardType.Materials, "Materials Only", false, true, false)
			module:LayoutAutoAwardsTab(CreateFrame("Frame"))
			assert.equals("Materials Only", module.autoAwardsTab.itemsAAType:GetText())
		end)

		it("limits Equipment & Materials to eligible equipment, trade goods and reagents of the selected quality", function()
			local state, db = assert:snapshot(), module.db
			module.db = {profile = Util.Tables.Copy(db.profile)}
			finally(function()
				state:revert()
				module.db = db
			end)
			local profile = module.db.profile
			profile.autoAward, profile.autoAwardType = true, module.AutoAwardType.MaterialsAndGear
			stub(AddOn, "FindGroupUnit", "raid2")
			local _, item = C_Item.GetItemInfo(15215)
			local bindings = {[item] = Enum.ItemBind.None}
			stubItemBindings(bindings)
			local class, subclass
			stub(C_Item, "IsEquippableItem", function() return class == Enum.ItemClass.Weapon end)
			stub(C_Item, "GetItemInfoInstant", function() return 15215, nil, nil, "", 1, class, subclass end)
			for _, id in ipairs({5, 7, 15}) do
				class, subclass = id, 1
				assert.is_true(module:ShouldAutoAward(item, 2))
			end
			for _, id in ipairs({0, 9, 15}) do -- consumables, recipes, misc junk
				class, subclass = id, 0
				assert.is_false(module:ShouldAutoAward(item, 2))
			end
			class, bindings[item] = Enum.ItemClass.Weapon, Enum.ItemBind.OnEquip
			assert.is_true(module:ShouldAutoAward(item, 2))
			assert.is_false(module:ShouldAutoAward(item, 1))
			assert.is_false(module:ShouldAutoAward(item, 3))

			profile.autoAwardType = module.AutoAwardType.Other
			assert.is_false(module:ShouldAutoAward(item, 2))
			class = 7
			assert.is_false(module:ShouldAutoAward(item, 2))
			class = 9
			assert.is_true(module:ShouldAutoAward(item, 2))
			profile.autoAwardType = module.AutoAwardType.None
			assert.is_false(module:ShouldAutoAward(item, 2))
		end)

		it("keeps BoP and unknown bindings out of every automatic award type, including during a session", function()
			local state, db = assert:snapshot(), module.db
			module.db = {profile = Util.Tables.Copy(db.profile)}
			finally(function()
				module:OnLootClosed()
				module.running = false
				state:revert()
				module.db = db
			end)
			local profile = module.db.profile
			profile.autoAward, profile.autoAdd = true, true
			local _, gear = C_Item.GetItemInfo(18832)
			local _, material = C_Item.GetItemInfo(2592)
			local bindings = {[material] = Enum.ItemBind.OnAcquire}
			stubItemBindings(bindings)
			stub(AddOn, "FindGroupUnit", "raid2")
			stub(C_Item, "IsEquippableItem", function(item) return item == gear end)
			stub(C_Item, "GetItemInfoInstant", function(item)
				return 2592, nil, nil, "", 1, item == gear and 2 or 7, 1
			end)
			for _, awardType in pairs(module.AutoAwardType) do
				profile.autoAwardType = awardType
				assert.is_false(module:ShouldAutoAward(gear, 2))
				assert.is_false(module:ShouldAutoAward(material, 2))
			end

			profile.autoAwardType = module.AutoAwardType.All
			assert.is_true(module:ShouldAddItem(gear, 2))
			assert.is_false(module:AutoAward(gear, 1, 2, "Missed Shift", "normal"))
			local secret = {}
			stub(_G, "issecretvalue", function(value) return value == secret end)
			bindings[material] = secret
			assert.is_false(module:ShouldAutoAward(material, 2))
			stub(module, "IsHandled", true)
			stub(_G, "GetNumLootItems", 1)
			stub(_G, "GetLootSlotInfo", 101, "Supplies", 1, nil, 2)
			stub(_G, "GetLootSlotLink", material)
			stub(_G, "GetLootSourceInfo", "Creature-0-4379-3052-1065-259902-00076A3954")
			stub(module, "ScheduleTimer", function(_, callback) return callback end)
			local award = stub(module, "AutoAward")
			module.running = true
			bindings[material] = nil -- uncached
			module:OnLootReady()
			module:OnLootOpened()
			assert.is_not_nil(module.lootOpenRetry)
			assert.is_false(module:ShouldAutoAward(material, 2))
			bindings[material] = Enum.ItemBind.OnAcquire
			module.lootOpenRetry()
			assert.is_nil(module.lootOpenRetry)
			assert.stub(award).was_not.called()
			bindings[material] = Enum.ItemBind.None
			module:OnLootOpened()
			assert.stub(award).was.called(1)
		end)

		local function lootButton(parent, id)
			local button = CreateFrame("Button", nil, parent)
			if id then button:SetID(id) end
			button:SetScript("PreClick", function() end)
			function button:HookScript(script, callback)
				assert.equals("PreClick", script)
				assert.is_nil(self.click)
				self.click = callback
			end
			return button
		end

		it("adds loot from a second corpse with Alt-click on recycled Forever loot buttons", function()
			local state = assert:snapshot()
			local lootFrame, mixin = _G.LootFrame, _G.ScrollBoxListMixin
			finally(function()
				module:Disable()
				_G.LootFrame, _G.ScrollBoxListMixin = lootFrame, mixin
				state:revert()
			end)

			local function lootRow(slot)
				local row = CreateFrame("Frame")
				row.slot = slot
				function row:GetSlotIndex() return self.slot end
				row.Item = lootButton(row)
				return row
			end

			local row, box = lootRow(1), {}
			function box:ForEachFrame(callback) callback(row) end
			function box:RegisterCallback(event, callback, owner)
				assert.equals("OnInitializedFrame", event)
				assert.equals(module, owner)
				self.initialize = function(frame) callback(owner, frame) end
			end
			function box:UnregisterCallback(event, owner)
				assert.equals("OnInitializedFrame", event)
				assert.equals(module, owner)
				self.initialize = nil
			end
			_G.LootFrame = {ScrollBox = box}
			_G.ScrollBoxListMixin = {Event = {OnInitializedFrame = "OnInitializedFrame"}}
			local ravus = "Creature-0-4379-3052-1065-259905-00076A3954"
			local darlissa = "Creature-0-4379-3052-1065-259906-00076A3955"
			local guid = ravus
			local names = {[ravus] = "Ravus", [darlissa] = "Darlissa"}
			stub(_G, "UnitNameFromGUID", function(source) return names[source] end)
			local _, link = C_Item.GetItemInfo(18832)
			stub(module, "IsHandled", true)
			stub(_G, "GetLootSourceInfo", function() return guid end)
			stub(_G, "GetLootSlotLink", link)
			stub(_G, "GetNumLootItems", 1)
			local alt, shift = false, true
			stub(_G, "IsAltKeyDown", function() return alt end)
			stub(_G, "IsShiftKeyDown", function() return shift end)
			stub(_G, "IsControlKeyDown", false)

			module:OnLootReady()
			module:OnLootOpened()
			local session = AddOn:LootSessionModule()
			assert.is_true(session:IsRunning())
			assert.equals("Ravus", module.lootTable[1]:ForTransmit().owner)
			module:OnLootClosed()
			module:OnLootReady()
			-- The source changes between the first slot read and LOOT_OPENED.
			guid = darlissa
			module:OnLootOpened()
			box.initialize(row)
			row.Item:click("LeftButton")
			assert.equals(1, #module.lootTable)
			alt, shift = true, false
			local lateRow = lootRow(2)
			box.initialize(lateRow)
			lateRow.Item:click("LeftButton")
			assert.equals(1, #module.lootTable)
			lateRow.slot = 1
			lateRow.Item:click("LeftButton")
			row.Item:click("RightButton")
			assert.equals(2, #module.lootTable)
			assert.equals(2, #session.frame.rows)
			assert.equals("Ravus", module.lootTable[1]:ForTransmit().owner)
			assert.equals("Darlissa", module.lootTable[2]:ForTransmit().owner)
			module:Disable()
			assert.is_nil(box.initialize)
		end)

		it("hooks new ElvUI slots in either LOOT_OPENED order and leaves reused buttons intact", function()
			local state = assert:snapshot()
			local frame, first, second = _G.ElvLootFrame, _G.ElvLootSlot1, _G.ElvLootSlot2
			finally(function()
				_G.ElvLootFrame, _G.ElvLootSlot1, _G.ElvLootSlot2 = frame, first, second
				state:revert()
			end)
			_G.ElvLootFrame = CreateFrame("Button")

			local afterOpen
			stub(module, "ScheduleTimer", function(_, method)
				afterOpen = function()
					afterOpen = nil
					module[method](module)
				end
			end)
			stub(module, "IsHandled", true)
			stub(module, "ShouldAddItem", false)
			stub(_G, "GetLootSourceInfo", "Creature-0-4379-3052-1065-259905-00076A3954")
			local _, link = C_Item.GetItemInfo(18832)
			stub(_G, "GetLootSlotLink", link)
			local count = stub(_G, "GetNumLootItems", 1)
			stub(_G, "LootSlotHasItem", true)
			stub(_G, "IsAltKeyDown", true)
			stub(_G, "IsShiftKeyDown", false)
			stub(_G, "IsControlKeyDown", false)

			-- ElvUI runs first. Its first button is reused on subsequent opens.
			_G.ElvLootSlot1, _G.ElvLootSlot2 = lootButton(_G.ElvLootFrame, 1), nil
			module:OnLootOpened()
			afterOpen()
			assert.is_function(_G.ElvLootSlot1.click)
			module:OnLootClosed()

			-- Cleo runs first when the next corpse needs a second button.
			count.returns(2)
			module:OnLootOpened()
			_G.ElvLootSlot2 = lootButton(_G.ElvLootFrame, 2)
			afterOpen()
			assert.is_function(_G.ElvLootSlot2.click)
			_G.ElvLootSlot2:click("LeftButton")
			assert.equals(1, #module.lootTable)
			assert.equals(2, module.lootTable[1]:GetSlot():orElse(nil))

			module:OnLootClosed()
			module:OnLootOpened()
			_G.ElvLootSlot2 = lootButton(_G.ElvLootFrame, 2)
			module:OnLootClosed()
			afterOpen()
			assert.is_nil(_G.ElvLootSlot2.click)
		end)

		it("defers a bag item from an active allocation using its existing GUID", function()
			LM.db = NewAceDb(ListDataComplete)
			LM:InitializeService()
			PlayerEnteredWorld()
			assert.is_true(module:IsHandled())
			local items = AddOn.Package("Models.Item")
			local storage = AddOn:LootLedgerModule():GetStorage()
			local guid = "Item-1-0-0000000000000001"
			local _, link = C_Item.GetItemInfo(18832)
			local previousSend, announceAwards = module.Send, module.db.profile.announceAwards
			local notified, result
			module.Send = function(_, target, command, session, player)
				if command == C.Commands.LootedToBags then notified = {target, session, player} end
			end
			module.db.profile.announceAwards = false
			finally(function()
				module.Send = previousSend
				module.db.profile.announceAwards = announceAwards
				local entry = storage:GetByItemGUID(guid)
				if entry then storage:Remove(entry) end
				module.running = false
				module:ClearLootTable()
			end)

			module:ClearLootTable()
			module:AddLootTableItem(link, items.PlayerLootSource(AddOn.player.guid, guid))
			module.running = true
			module:Award(items.DeferredItemAward(1, link), function(_, _, _, status) result = status end)

			assert.equals(module.AwardStatus.Neutral.AwardLaterAlreadyInBags, result)
			assert.same({C.group, 1, AddOn.player:GetName()}, notified)
			local entry = storage:GetByItemGUID(guid)
			assert.is_true(entry:IsAwardLater())
			assert.equals(link, entry.item)
		end)

		it("announces items without global escapePatternSymbols", function()
			local db = NewAceDb(ListDataComplete)
			LM.db = db
			LM:InitializeService()
			PlayerEnteredWorld()

			module.db.profile.announceItems = true
			module.db.profile.announceItemPrefix = ""
			module.db.profile.announceItemText = { channel = "group", text = "&s: &i (&ln)"}

			local escapePatternSymbols = _G.escapePatternSymbols
			_G.escapePatternSymbols = nil

			local announcements = {}
			local SendAnnouncement = AddOn.SendAnnouncement
			AddOn.SendAnnouncement = function(_, msg)
				Util.Tables.Push(announcements, msg)
			end

			local ok, err = pcall(function()
				module:AnnounceItems({
					{
						ref = "18832",
						session = 1,
					}
				})
			end)

			AddOn.SendAnnouncement = SendAnnouncement
			_G.escapePatternSymbols = escapePatternSymbols

			assert(ok, err)
			assert.equal("1: |cffa335ee|Hitem:18832:::::::::::::::::|h[Brutality Blade]|h|r (Weapon)", announcements[2])
		end)
	end)

	describe("events", function()
		local module, LM, Send

		setup(function()
			_G.IsInRaidVal = true
			AddOn.player = Player:Get("Player1")
			Send = AddOn.Send
			AddOn.Send = function(...)
				Send(...)
				WoWAPI_FireUpdate(GetTime()+10)
			end
			AddOn:CallModule("Lists")
			LM = AddOn:ListsModule()
			LM.db = NewAceDb(ListDataComplete)
			LM:InitializeService()
			AddOn:CallModule("MasterLooter")
			module = AddOn:MasterLooterModule()
			module.db.profile.usage = {
				state  = 1,
				whenLeader = true,
			}
			module.db.profile.lcSelectionMethod = 1
			_G.UnitIsUnit = function(unit1, unit2) return true end
			PlayerEnteredWorld()
		end)

		teardown(function()
			AddOn:YieldModule("LootSession")
			AddOn:YieldModule("Lists")
			AddOn:StopHandleLoot()
			AddOn.Send = Send
			AddOn.masterLooter = nil
			module = nil
		end)

		--
		-- FYI regarding semantics of testing and stubbed WOW API calls (see Testing/WowApi.lua)
		--
		-- GetNumLootItems returns 3
		-- LootSlotHasItem returns true if mod 2 is not 0 (slot 1 and 3 returns true, 2 is false)
		-- GetLootSourceInfo returns a random creature, independent of the slot
		it("handles LOOT_READY", function()
			WoWAPI_FireEvent("LOOT_READY", false)
			assert(module:IsEnabled())
			assert(module:GetLootSlot(1))
			assert(not module:GetLootSlot(2))
			assert(module:GetLootSlot(3))
		end)

		it("handles LOOT_OPENED", function()
			WoWAPI_FireEvent("LOOT_OPENED", false, false)
			assert(module:IsEnabled())
			assert(module:GetLootSlot(1))
			assert(not module:GetLootSlot(2))
			assert(module:GetLootSlot(3))
			assert(module:GetLootTableEntry(1))
			assert(module:GetLootTableEntry(2))
			assert(not module:GetLootTableEntry(3))
			local lt = module:GetLootTableForTransmit()
			assert(#lt == 2)
			for _, e in pairs(lt) do
				assert(e.ref)
				assert(e.owner)
				assert(not e.awarded)
				assert(not e.sent)
			end
		end)
		it("handles LOOT_SLOT_CLEARED", function()
			WoWAPI_FireEvent("LOOT_SLOT_CLEARED", 1)
			assert(module:IsEnabled())
			assert(module:GetLootSlot(1).looted)
		end)

		it("handles LOOT_CLOSED", function()
			WoWAPI_FireEvent("LOOT_CLOSED")
			assert(module:IsEnabled())
			assert(module.lootOpen == false)
		end)
		it("retries incomplete LOOT_OPENED data and cancels the retry when loot closes", function()
			local getLootSlotInfo = GetLootSlotInfo
			finally(function()
				_G.GetLootSlotInfo = getLootSlotInfo
				module:OnLootClosed()
			end)
			_G.GetLootSlotInfo = function() end

			WoWAPI_FireEvent("LOOT_READY", true)
			WoWAPI_FireEvent("LOOT_OPENED", true, true)
			assert.is_not_nil(module.lootOpenRetry)

			WoWAPI_FireEvent("LOOT_CLOSED")
			assert.is_nil(module.lootOpenRetry)
		end)
	end)

	describe("functionality", function()
		--- @type MasterLooter
		local ml
		--- @type LootAllocate
		local la
		local LM, Send, state
		setup(function()
			-- The default harness randomizes the item and source on every read.
			state = assert:snapshot()
			stub(_G, "GetLootSourceInfo", "Creature-0-4379-34-1065-46383-00076A3954")
			stub(_G, "GetLootSlotLink", function(slot) return (select(2, C_Item.GetItemInfo(50000 + slot))) end)
			_G.IsInRaidVal = true
			_G.UnitIsGroupLeaderVal = true
			_G.UnitIsUnit = function(unit1, unit2) return true end
			AddOn.player = Player:Get("Player1")
			Send = AddOn.Send
			AddOn.Send = function(...)
				Send(...)
				WoWAPI_FireUpdate(GetTime()+10)
			end
			AddOn:CallModule("Lists")
			LM = AddOn:ListsModule()
			LM.db = NewAceDb(ListDataComplete)
	        LM:InitializeService()
			-- AddOn.masterLooter = AddOn.player
			AddOn:CallModule("MasterLooter")
			ml = AddOn:MasterLooterModule()
			ml.db.profile.autoStart = true
			ml.db.profile.autoAdd = true
			ml.db.profile.outOfRaid = true
			ml.db.profile.acceptWhispers = true
			-- there is an edge case in the testing framework where OnUpdate
			-- is called repeatedly for timeout bar which results in endless loop
			-- just disable it, the functionality is tested elsewhere
			ml.db.profile.timeout.enabled = false
			ml.db.profile.usage = {
				state  = 1,
				whenLeader = true,
			}
			ml.db.profile.lcSelectionMethod = 1
			ml.db.profile.announceItemText = { channel = "group", text = "&s: &i Item Level (&l) Item Type (&t) Owner(&o) List(&ln)"}
			la = AddOn:LootAllocateModule()
			PlayerEnteredWorld()
			assert(ml:IsEnabled())
			assert(AddOn:IsMasterLooter())
			GuildRosterUpdate()
		end)

		teardown(function()
			AddOn:YieldModule("MasterLooter")
			AddOn:StopHandleLoot()
			AddOn:YieldModule("Loot")
			AddOn:YieldModule("LootAllocate")
			AddOn:YieldModule("Lists")
			AddOn.Send = Send
			AddOn.masterLooter = nil
			AddOn.player = nil
			AddOn.handleLoot = false
			state:revert()
			ml, la = nil, nil
		end)

		it("sends LootTable", function()
			-- override testing behavior for test suite
			_G.LootSlotHasItem = function() return true end
			WoWAPI_FireEvent("LOOT_READY", false)
			WoWAPI_FireEvent("LOOT_OPENED", false, false)
			WoWAPI_FireUpdate(GetTime()+10)
			assert(AddOn.lootTable)
			assert(#AddOn.lootTable >= 1)
		end)

		it("handles Reconnect", function ()
			AddOn:Send(AddOn.masterLooter, C.Commands.Reconnect)
			_G.UnitIsUnit = function(unit1, unit2) return false end
			WoWAPI_FireUpdate(GetTime()+10)
			_G.UnitIsUnit = function(unit1, unit2) return true end
		end)

		it("HaveUnawardedItems", function()
			assert(ml:HaveUnawardedItems())
		end)

		it("UpdateLootSlots (with no changes)", function()
			ml:UpdateLootSlots()
		end)

		it("CanGiveLoot", function()
			ml.lootOpen = false
			local ok, cause = ml:CanGiveLoot(nil, 1, AddOn.player:GetName())
			assert(not ok)
			assert(cause == ml.AwardStatus.Failure.LootNotOpen)

			ml.lootOpen = true
			ok, cause = ml:CanGiveLoot( nil, 5, AddOn.player:GetName())
			assert(not ok)
			assert.equal(cause, ml.AwardStatus.Failure.LootGone)

			local getSource = GetLootSourceInfo
			local originalGetFreeSlots = C_Container.GetContainerNumFreeSlots
			local originalUnitIsUnit = UnitIsUnit
			local originalUnitIsConnected = UnitIsConnected
			finally(function()
				_G.GetLootSourceInfo = getSource
				_G.C_Container.GetContainerNumFreeSlots = originalGetFreeSlots
				_G.UnitIsUnit = originalUnitIsUnit
				_G.UnitIsConnected = originalUnitIsConnected
			end)
			_G.GetLootSourceInfo = function() return "Creature-0-4379-34-1065-46382-00076A3954" end
			ok, cause = ml:CanGiveLoot(nil, 1,  AddOn.player:GetName())
			assert(not ok)
			assert.equal(cause, ml.AwardStatus.Failure.LootSourceMismatch)

			local lootSlotInfo = ml:GetLootSlot(1)

			_G.GetLootSourceInfo = getSource
			ok, cause = ml:CanGiveLoot("item:999999:0:0:0:0:0:0:0:233", 1, AddOn.player:GetName())
			assert(not ok)
			assert.equal(cause, ml.AwardStatus.Failure.LootGone)

			_G.C_Container.GetContainerNumFreeSlots = function(container)
				return 0, 0
			end
			lootSlotInfo = ml:GetLootSlot(1)
			ok, cause = ml:CanGiveLoot(lootSlotInfo.item, 1, AddOn.player:GetName())
			assert(not ok)
			assert.equal(cause, ml.AwardStatus.Failure.MLInventoryFull)

			_G.C_Container.GetContainerNumFreeSlots = function(container)
				return 4, 0
			end
			_G.UnitIsUnit = function(unit1, unit2) return unit1 == "player504" and unit2 == "raid2" end
			_G.UnitIsConnected = function(unit) return false end
			lootSlotInfo = ml:GetLootSlot(1)
			ok, cause = ml:CanGiveLoot(lootSlotInfo.item, 1, "Player504-Realm1")
			assert(not ok)
			assert.equal(cause, ml.AwardStatus.Failure.Offline)

			_G.UnitIsConnected = function(unit) return true end
			lootSlotInfo = ml:GetLootSlot(1)
			ok, cause = ml:CanGiveLoot(lootSlotInfo.item, 1, "Player504-Realm1")
			assert(not ok)
			assert.equal(cause, ml.AwardStatus.Failure.NotBop)

			_G.UnitIsUnit = function(unit1, unit2) return true end
			lootSlotInfo = ml:GetLootSlot(1)
			ok, cause = ml:CanGiveLoot( lootSlotInfo.item, 1,  AddOn.player:GetName())
			assert(ok)
			assert(cause == nil)

		end)

		it("Award", function()
			local cbFired = false
			local function Cb(awarded, session, winner, status, award, ...)
				cbFired = true
				assert(awarded)
				assert.equal(1, session)
				assert.equal("Player1-Realm1", winner)
				assert.equal("Normal", status)
				assert(award)
				--print(Util.Objects.ToString(award:toTable()))
				assert.equal("ms_need", award.awardReason)
			end

			WoWAPI_FireUpdate(GetTime() + 10)

			-- partial suicide workflow
			la:OnResponseReceived(2, "Player504-Realm1", {response = 3})
			local award = AddOn:LootAllocateModule():GetItemAward(2, "Player504-Realm1")
			ml:Award(award, Util.Functions.Noop, award)
			WoWAPI_FireEvent("LOOT_SLOT_CLEARED", 2)
			WoWAPI_FireUpdate(GetTime() + 10)

			-- normal suicide workflow
			AddOn:SendResponse(C.group, 1, 1)
			WoWAPI_FireUpdate(GetTime() + 10)
			award = AddOn:LootAllocateModule():GetItemAward(1, AddOn.player:GetName())
			ml:Award(award, Cb, award)
			WoWAPI_FireEvent("LOOT_SLOT_CLEARED", 1)
			assert(cbFired)
			WoWAPI_FireUpdate(GetTime() + 10)

			-- this handles the testing of alt mapping
			la:OnResponseReceived(3, "Player525-Realm1", {response = 1})
			award = AddOn:LootAllocateModule():GetItemAward(3, "Player525-Realm1")
			ml:Award(award, Util.Functions.Noop, award)
			WoWAPI_FireEvent("LOOT_SLOT_CLEARED", 3)
		end)

		it("Auto Award", function()
			local state = assert:snapshot()
			finally(function() state:revert() end)
			ml.db.profile.autoAward = true
			ml.db.profile.autoAwardReason = 'bank'
			ml.db.profile.autoAwardUpperThreshold = 3
			ml.db.profile.autoAwardType = ml.AutoAwardType.All
			ml.db.profile.autoAwardTo = AddOn.player:GetShortName()
			ml:AddLootSlot(2)

			local loot = ml:GetLootSlot(2)
			loot.quality = 3
			stubItemBindings({[loot.item] = Enum.ItemBind.OnEquip})

			local shouldAutoAward, _, awardTo = ml:ShouldAutoAward(loot.item, loot.quality)
			assert(shouldAutoAward)
			assert.equal(ml.db.profile.autoAwardTo, awardTo)

			local awarded = ml:AutoAward(loot.item, 2, loot.quality, ml.db.profile.autoAwardTo, "normal")
			assert(awarded)
		end)

		it("handles whispers", function()
			WoWAPI_FireEvent("LOOT_READY", false)
			WoWAPI_FireEvent("LOOT_OPENED", false, false)
			WoWAPI_FireUpdate(GetTime()+10)

			WoWAPI_FireEvent("CHAT_MSG_WHISPER", "!help", AddOn.player:GetName(), "Common")
			WoWAPI_FireEvent("CHAT_MSG_WHISPER", "!items", AddOn.player:GetName(), "Common")
			WoWAPI_FireEvent("CHAT_MSG_WHISPER", "!item 2 1", AddOn.player:GetName(), "Common")
			WoWAPI_FireUpdate(GetTime() + 10)

			local cr2 = la:GetCandidateResponse(2, AddOn.player:GetName())
			assert(cr2)
			assert.equal(cr2.response, 1)
		end)

		it("UpdateLootSlots (with potential changes)", function()
			local _ItemIsItem = AddOn.ItemIsItem
			AddOn.ItemIsItem = function() return true end

			ml:UpdateLootSlots()

			finally(function()
				AddOn.ItemIsItem = _ItemIsItem
			end)
		end)

		it("ends session", function()
			ml:EndSession()
			assert(not ml.running)
		end)
	end)
end)
