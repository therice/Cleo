--- @type AddOn
local _, AddOn = ...
local L = AddOn.Locale
--- @type LibLogging
local Logging =  AddOn:GetLibrary("Logging")
--- @type Models.Item.DeferredItemAward
local DeferredItemAward = AddOn.Package('Models.Item').DeferredItemAward

--- @class LootSession
local LootSession = AddOn:NewModule('LootSession', "AceTimer-3.0")

function LootSession:OnInitialize()
	Logging:Debug("OnInitialize(%s)", self:GetName())
end

function LootSession:OnEnable()
	Logging:Debug("OnEnable(%s)", self:GetName())
	---@type MasterLooter
	self.ml = AddOn:MasterLooterModule()
	self.loadingItems = false
	self.showPending  = false
	self.awardLater = false
	self.disableAwardLater = false
	self.pendingAwardLater = nil
end

function LootSession:OnDisable()
	Logging:Debug("OnDisable(%s)", self:GetName())
	self.loadingItems = false
	self.showPending  = false
	self.awardLater = false
	self.disableAwardLater = false
	self.pendingAwardLater = nil
	self:Hide()
end

function LootSession:EnableOnStartup()
	return false
end

function LootSession:IsBusy()
	return self.pendingAwardLater ~= nil or self.ml.pendingLootSend ~= nil
end

function LootSession:Start()
	Logging:Debug("Start()")
	if self:IsBusy() then return end
	if self.loadingItems then
		return AddOn:Print(L["session_items_not_loaded"])
	end

	local lootTable = self.ml:GetLootTable()
	if not lootTable or #lootTable == 0 then
		return AddOn:Print(L["session_no_items"])
	end

	if self.awardLater then
		self:AwardItemsLater(lootTable)
	elseif InCombatLockdown() then
		AddOn:Print(L["session_in_combat"])
	else
		self.ml:StartSession()
	end
end

function LootSession:AwardItemsLater(lootTable)
	local sessions = {}
	for session, entry in ipairs(lootTable) do
		if not entry.sent then sessions[#sessions + 1] = session end
	end
	if #sessions == 0 then return end

	local remaining = #sessions
	local awarded = {}
	local neutral = self.ml.AwardStatus.Neutral
	self.pendingAwardLater = sessions
	self:Refresh()

	local function onAward(_, session, _, status)
		if self.pendingAwardLater ~= sessions then return end
		awarded[session] = status == neutral.AwardLaterFromBags or status == neutral.AwardLaterAlreadyInBags
		remaining = remaining - 1
		if remaining ~= 0 then return end

		C_Timer.After(0, function()
			if self.pendingAwardLater ~= sessions or self.ml:GetLootTable() ~= lootTable then return end
			self.pendingAwardLater = nil

			-- Only remove entries that reached the ledger. Sent entries keep their original indexes.
			local failed = false
			for i = #sessions, 1, -1 do
				local index = sessions[i]
				if awarded[index] then
					self.ml:RemoveLootTableEntry(index)
				else
					failed = true
				end
			end

			if failed then AddOn:PrintWarning(L["award_later_incomplete"]) end
			if not self.ml:HaveUnawardedItems() then
				self.ml:EndSession()
			elseif next(self.ml:GetLootTableForTransmit()) then
				self:Refresh(lootTable)
			else
				self:Disable()
			end
		end)
	end

	for _, session in ipairs(sessions) do
		self.ml:Award(DeferredItemAward(session, lootTable[session]:GetItem().link), onAward)
	end
end

function LootSession:Cancel()
	Logging:Debug("Cancel()")
	if self:IsBusy() then return end
	if self.ml.running then
		-- Cancel only the unsent additions to an active session.
		local lootTable = self.ml:GetLootTable()
		for session = #lootTable, 1, -1 do
			if not lootTable[session].sent then self.ml:RemoveLootTableEntry(session) end
		end
	else
		self.ml:ClearLootTable()
		AddOn.Testing:ResignMasterLooterAndDisable()
	end
	self:Disable()
end
