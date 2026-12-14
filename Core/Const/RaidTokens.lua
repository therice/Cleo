--- @type AddOn
local _, AddOn = ...
local ItemUtil = LibStub("LibItemUtil-1.2")
local Epic = Enum.ItemQuality.Epic

-- Slot order is head, shoulders, chest, hands, legs, feet.
-- Each row is a class's reward set for one role, as listed by Forever Dungeon Journal.
local rewardsByClass = {
    WARRIOR = {
        {280904, 280903, 280902, 280899, 280901, 280900},
        {280910, 280909, 280908, 280905, 280907, 280906},
    },
    PALADIN = {
        {280930, 280929, 280928, 280925, 280927, 280926},
        {280936, 280935, 280934, 280931, 280933, 280932},
        {280937, 280942, 280941, 280938, 280940, 280939},
    },
    HUNTER = {
        {280898, 280897, 280896, 280893, 280895, 280894},
    },
    ROGUE = {
        {280877, 280876, 280879, 280875, 280872, 280878},
    },
    PRIEST = {
        {280918, 280917, 280912, 280913, 280915, 280914},
        {280924, 280923, 280919, 280920, 280922, 280921},
    },
    SHAMAN = {
        {280951, 280944, 280950, 280949, 280947, 280945},
        {280957, 280956, 280955, 280952, 280954, 280953},
        {280963, 280962, 280961, 280958, 280960, 280959},
    },
    MAGE = {
        {280455, 280454, 280450, 280451, 280453, 280452},
    },
    WARLOCK = {
        {280887, 280882, 280883, 280888, 280886, 280889},
    },
    DRUID = {
        {280977, 280976, 280974, 280965, 280971, 280967},
        {280986, 280987, 280988, 280991, 280989, 280990},
        {280998, 280999, 281000, 281003, 281001, 281002},
        {280992, 280993, 280994, 280997, 280995, 280996},
    },
}

-- Warden, Sentinel, Harbinger
local groups = {
    {"DRUID", "HUNTER", "MAGE"},
    {"PALADIN", "PRIEST", "ROGUE"},
    {"SHAMAN", "WARLOCK", "WARRIOR"},
}

local slots = {
    {equipLocation = "INVTYPE_HEAD", tokens = {279031, 279032, 279033}},
    {equipLocation = "INVTYPE_SHOULDER", tokens = {279028, 279029, 279030}},
    {equipLocation = "INVTYPE_CHEST", tokens = {279024, 279025, 279026}},
    {equipLocation = "INVTYPE_HAND", tokens = {279034, 279035, 279036}},
    {equipLocation = "INVTYPE_LEGS", tokens = {279037, 279038, 279039}},
    {equipLocation = "INVTYPE_FEET", tokens = {279040, 279041, 279042}},
}

for slotIndex, slot in ipairs(slots) do
    for groupIndex, tokenId in ipairs(slot.tokens) do
        local token = {
            rarity = Epic,
            item_level = 65,
            equip_location = slot.equipLocation,
            rewardsByClass = {},
            classes = 0,
        }
        local allRewards = {}
        for _, class in ipairs(groups[groupIndex]) do
            local classRewards = {}
            for _, set in ipairs(rewardsByClass[class]) do
                local rewardId = set[slotIndex]
                classRewards[#classRewards + 1] = rewardId
                allRewards[#allRewards + 1] = rewardId
            end
            token.rewardsByClass[class] = classRewards
            local classId = ItemUtil.ClassTagNameToId[class]
            if classId then token.classes = bit.bor(token.classes, bit.lshift(1, classId - 1)) end
        end
        ItemUtil.TierTokens[tokenId] = token
        ItemUtil.TokenEquipmentLocations[tokenId] = ItemUtil:GetGearSlots(slot.equipLocation)
        ItemUtil.TokenItems[tokenId] = allRewards
        AddOn.DefaultCustomItems[tokenId] = {token.rarity, token.item_level, token.equip_location}
    end
end

-- Head of Onyxia has ring, neck, and trinket rewards for every class.
-- Route the head by its own item ID so it can be assigned to a list.
local onyxiaRewards = {18403, 18404, 18406}
ItemUtil.TokenItems[18422] = onyxiaRewards
ItemUtil.TokenItems[18423] = onyxiaRewards
AddOn.DefaultCustomItems[18422] = {Epic, 65, ItemUtil.CustomItemInvTypeSelf, "Horde"}
AddOn.DefaultCustomItems[18423] = {Epic, 65, ItemUtil.CustomItemInvTypeSelf, "Alliance"}
