-- https://raw.githubusercontent.com/Gethe/wow-ui-source/forever/Interface/AddOns/Blizzard_APIDocumentationGenerated/PartyInfoDocumentation.lua
C_PartyInfo = {}

local lootMethod = Enum.LootMethod.Masterlooter
local masterLootPartyID, masterLooterRaidID = nil, 1

function C_PartyInfo.GetLootMethod()
    return lootMethod, masterLootPartyID, masterLooterRaidID
end

local function IsNamedUnit(unit, name)
    local firstName, surname = UnitName(unit)
    local fullName = surname and (firstName .. " " .. surname) or firstName
    return fullName == name
end

function C_PartyInfo.SetLootMethod(method, lootMaster)
    if not UnitIsGroupLeader("player") or GetNumGroupMembers() == 0 then
        return false
    end

    local partyID, raidID
    if method == Enum.LootMethod.Masterlooter then
        local inRaid = IsInRaid()
        if not lootMaster then
            return false
        end
        if IsNamedUnit("player", lootMaster) then
            if inRaid then
                raidID = 1
            else
                partyID = 0
            end
        else
            local unitPrefix = inRaid and "raid" or "party"
            local groupSize = inRaid and GetNumGroupMembers() or GetNumGroupMembers() - 1
            for index = 1, groupSize do
                local unit = unitPrefix .. index
                if IsNamedUnit(unit, lootMaster) then
                    if inRaid then
                        raidID = index
                    else
                        partyID = index
                    end
                    break
                end
            end
        end
        if not partyID and not raidID then
            return false
        end
    end

    lootMethod, masterLootPartyID, masterLooterRaidID = method, partyID, raidID
    return true
end
