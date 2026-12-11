Enum = _G.Enum or {}

_G.Enum = Enum

Enum.CompressionMethod = {Deflate = 0, Zlib = 1, Gzip = 2}
Enum.CompressionLevel = {Default = 0, OptimizeForSpeed = 1, OptimizeForSize = 2}
Enum.Base64Variant = {Standard = 0, StandardUrlSafe = 1}

Enum.ItemQuality = {
    Poor = 0,
    Common = 1,
    Uncommon = 2,
    Rare = 3,
    Epic = 4,
    Legendary = 5,
    Artifact = 6,
    Heirloom = 7,
    WoWToken = 8,
}

Enum.ItemClass = {
	Weapon = 2,
	Armor = 4,
	Miscellaneous = 15,
}

Enum.ItemWeaponSubclass = {
	Axe1H = 0,
	Axe2H = 1,
	Bows = 2,
	Guns = 3,
	Mace1H = 4,
	Mace2H = 5,
	Polearm = 6,
	Sword1H = 7,
	Sword2H = 8,
	Warglaive = 9,
	Staff = 10,
	Bearclaw = 11,
	Catclaw = 12,
	Unarmed = 13,
	Generic = 14,
	Dagger = 15,
	Thrown = 16,
	Crossbow = 18,
	Wand = 19,
}

Enum.ItemArmorSubclass = {
	Generic = 0,
	Cloth = 1,
	Leather = 2,
	Mail = 3,
	Plate = 4,
	Cosmetic = 5,
	Shield = 6,
	Libram = 7,
	Idol = 8,
	Totem = 9,
	Sigil = 10,
	Relic = 11,
}

Enum.ItemMiscellaneousSubclass = {
	Junk = 0,
}

-- The game rules read when AceDB derives the Forever realm key.
Enum.GameRule = {
    HardcoreRuleset = 10,
    PvPRuleset = 213,
    RPRuleset = 214,
}

Enum.ItemBind = {
	None = 0,
	OnAcquire = 1,
	OnEquip = 2,
	OnUse = 3,
	Quest = 4,
}

-- https://raw.githubusercontent.com/Gethe/wow-ui-source/forever/Interface/AddOns/Blizzard_APIDocumentationGenerated/RestrictedActionsConstantsDocumentation.lua
Enum.AddOnRestrictionState = {
    Inactive = 0,
    Activating = 1,
    Active = 2,
}

Enum.AddOnRestrictionType = {
    Combat = 0,
    Encounter = 1,
    ChallengeMode = 2,
    PvPMatch = 3,
    Map = 4,
    Chat = 5,
}

-- https://raw.githubusercontent.com/Gethe/wow-ui-source/forever/Interface/AddOns/Blizzard_APIDocumentationGenerated/ChatConstantsDocumentation.lua
Enum.RegisterAddonMessagePrefixResult = {
    Success = 0,
    DuplicatePrefix = 1,
    InvalidPrefix = 2,
    MaxPrefixes = 3,
}

Enum.SendAddonMessageResult = {
    Success = 0,
    InvalidPrefix = 1,
    InvalidMessage = 2,
    AddonMessageThrottle = 3,
    InvalidChatType = 4,
    NotInGroup = 5,
    TargetRequired = 6,
    InvalidChannel = 7,
    ChannelThrottle = 8,
    GeneralError = 9,
    NotInGuild = 10,
    AddOnMessageLockdown = 11,
    TargetOffline = 12,
}

loadfile('Test/API/LootConstants.lua')()
