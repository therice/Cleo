-- https://raw.githubusercontent.com/Gethe/wow-ui-source/forever/Interface/AddOns/Blizzard_APIDocumentationGenerated/AddOnsDocumentation.lua
--
-- partial implementation of https://warcraft.wiki.gg/wiki/World_of_Warcraft_API#C_AddOns
--
C_AddOns = {}

local loadedAddOns = {}

function WoWAPI_SetAddOnLoaded(name)
	loadedAddOns[name] = true
end

function C_AddOns.GetAddOnMetadata(name, attr)
	if string.lower(attr) == 'version' then
		return "2021.1.0-dev"
	else
		return nil
	end
end

function C_AddOns.IsAddOnLoaded(name)
	local loaded = loadedAddOns[name] or false
	return loaded, loaded
end


_G.C_AddOns = C_AddOns
