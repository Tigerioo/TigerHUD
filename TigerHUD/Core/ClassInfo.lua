-- Unified class metadata, cached spellbook queries, and per-class buff presets.
local _, TigerHUD = ...
local Safe = TigerHUD.Safe
local Events = TigerHUD.Events

local ClassInfo = {}
TigerHUD.ClassInfo = ClassInfo

ClassInfo.COLORS = {
    WARRIOR     = {0.78, 0.61, 0.43},
    PALADIN     = {0.96, 0.55, 0.73},
    HUNTER      = {0.67, 0.83, 0.45},
    ROGUE       = {1.00, 0.96, 0.41},
    PRIEST      = {1.00, 1.00, 1.00},
    DEATHKNIGHT = {0.77, 0.12, 0.23},
    SHAMAN      = {0.00, 0.44, 0.87},
    MAGE        = {0.25, 0.78, 0.92},
    WARLOCK     = {0.53, 0.53, 0.93},
    MONK        = {0.00, 1.00, 0.60},
    DRUID       = {1.00, 0.49, 0.04},
    DEMONHUNTER = {0.64, 0.19, 0.79},
    EVOKER      = {0.20, 0.58, 0.50},
}

ClassInfo.NAMES = {
    WARRIOR = "战士", PALADIN = "圣骑士", HUNTER = "猎人", ROGUE = "潜行者",
    PRIEST = "牧师", DEATHKNIGHT = "死亡骑士", SHAMAN = "萨满祭司", MAGE = "法师",
    WARLOCK = "术士", MONK = "武僧", DRUID = "德鲁伊", DEMONHUNTER = "恶魔猎手", EVOKER = "唤魔师",
}

ClassInfo.PORTRAIT_ICONS = {
    WARRIOR = "Interface\\Icons\\Ability_Warrior_BattleShout",
    SHAMAN  = "Interface\\Icons\\Spell_Nature_LightningShield",
    PALADIN = "Interface\\Icons\\Spell_Holy_FistOfJustice",
    HUNTER  = "Interface\\Icons\\Spell_Nature_RavenForm",
    ROGUE   = "Interface\\Icons\\Ability_Rogue_SliceDice",
    PRIEST  = "Interface\\Icons\\Spell_Holy_WordFortitude",
    MAGE    = "Interface\\Icons\\Spell_Holy_MagicalSentry",
    WARLOCK = "Interface\\Icons\\Spell_Shadow_RagingScream",
    DRUID   = "Interface\\Icons\\Spell_Nature_Regeneration",
}

-- Verified Classic/Forever Rank-1 buff spell IDs per class.
ClassInfo.BUFF_PRESETS = {
    SHAMAN  = {324, 408510, 131, 546},
    WARRIOR = {6673, 18499, 2687, 12328},
    MAGE    = {1459, 168, 7302, 6117, 11426},
    PRIEST  = {1243, 588, 17, 14752},
    PALADIN = {19740, 19742, 20217, 21084},
    DRUID   = {1126, 467, 16864, 22812},
    HUNTER  = {13165, 5118, 13161, 19506},
    WARLOCK = {687, 706, 5697, 132},
    ROGUE   = {5171, 5277, 2983, 14177},
}

function ClassInfo.colorForClass(token)
    if type(token) == "string" then
        local custom = type(CUSTOM_CLASS_COLORS) == "table" and CUSTOM_CLASS_COLORS[token]
            or type(RAID_CLASS_COLORS) == "table" and RAID_CLASS_COLORS[token]
        if Safe.tableOK(custom) then
            local r, g, b = Safe.field(custom, "r"), Safe.field(custom, "g"), Safe.field(custom, "b")
            if Safe.finite(r) and Safe.finite(g) and Safe.finite(b) then return r, g, b end
        end
        local fallback = ClassInfo.COLORS[token]
        if fallback then return fallback[1], fallback[2], fallback[3] end
    end
    return 0.9, 0.85, 0.72
end

local spellInfoCache = {}
local spellTextureCache = {}
local learnedCache = {}
local spellBookCache
local stanceMap = {}
local stanceDirty = true

function ClassInfo.spellInfo(id)
    if not Safe.validID(id) then return nil, nil end
    local cached = spellInfoCache[id]
    if cached ~= nil then
        return cached[1], cached[2]
    end
    if C_Spell and type(C_Spell.GetSpellInfo) == "function" then
        local info = Safe.call(C_Spell.GetSpellInfo, id)
        if Safe.tableOK(info) then
            local name, icon = Safe.field(info, "name"), Safe.field(info, "iconID")
            if type(name) == "string" and name ~= "" then
                spellInfoCache[id] = {name, icon}
                if icon then spellTextureCache[id] = icon end
                return name, icon
            end
        end
    end
    if type(GetSpellInfo) == "function" then
        local ok, name, _, icon = pcall(GetSpellInfo, id)
        if ok and Safe.readable(name) and type(name) == "string" and name ~= "" then
            local safeIcon = Safe.readable(icon) and icon or nil
            spellInfoCache[id] = {name, safeIcon}
            if safeIcon then spellTextureCache[id] = safeIcon end
            return name, safeIcon
        end
    end
    return nil, nil
end

function ClassInfo.spellTexture(id)
    if not Safe.validID(id) then return nil end
    local cached = spellTextureCache[id]
    if cached ~= nil then return cached end
    if C_Spell and type(C_Spell.GetSpellTexture) == "function" then
        local tex = Safe.call(C_Spell.GetSpellTexture, id)
        if type(tex) == "number" or type(tex) == "string" then
            spellTextureCache[id] = tex
            return tex
        end
    end
    local _, icon = ClassInfo.spellInfo(id)
    return icon
end

local function rebuildStanceCache()
    stanceDirty = false
    for k in pairs(stanceMap) do stanceMap[k] = nil end
    if type(GetNumShapeshiftForms) ~= "function" or type(GetShapeshiftFormInfo) ~= "function" then return end
    local count = Safe.call(GetNumShapeshiftForms)
    if not Safe.finite(count) or count < 1 or count > 100 then return end
    for i = 1, count do
        local ok, texture, _, _, spellID = pcall(GetShapeshiftFormInfo, i)
        if ok and Safe.validID(spellID) then
            stanceMap[spellID] = {index = i, texture = Safe.readable(texture) and texture or nil}
        end
    end
end

function ClassInfo.stanceForSpell(id)
    if not Safe.validID(id) then return nil, nil end
    if stanceDirty then rebuildStanceCache() end
    local entry = stanceMap[id]
    if entry then return entry.index, entry.texture end
    return nil, nil
end

local function invalidateCaches()
    learnedCache = {}
    spellBookCache = nil
    spellInfoCache = {}
    spellTextureCache = {}
    stanceDirty = true
end

local function invalidateStances()
    stanceDirty = true
end

Events.RegisterEvent("ClassInfo", "SPELLS_CHANGED", invalidateCaches)
Events.RegisterEvent("ClassInfo", "PLAYER_TALENT_UPDATE", invalidateCaches)
Events.RegisterEvent("ClassInfo", "TRAIT_CONFIG_UPDATED", invalidateCaches)
Events.RegisterEvent("ClassInfo", "ACTIVE_COMBAT_CONFIG_CHANGED", invalidateCaches)
Events.RegisterEvent("ClassInfo", "ACTIVE_PLAYER_SPECIALIZATION_CHANGED", invalidateCaches)
Events.RegisterEvent("ClassInfo", "UPDATE_SHAPESHIFT_FORMS", invalidateStances)

function ClassInfo.scanSpellBook(includeSubName)
    if not includeSubName and spellBookCache then return spellBookCache end
    local book = C_SpellBook
    local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player
    local spellType = Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.Spell
    if type(book) ~= "table" or bank == nil or spellType == nil
        or type(book.GetNumSpellBookSkillLines) ~= "function"
        or type(book.GetSpellBookSkillLineInfo) ~= "function"
        or type(book.GetSpellBookItemInfo) ~= "function" then
        return nil
    end
    local count = Safe.call(book.GetNumSpellBookSkillLines)
    if not Safe.finite(count) or count < 0 or count > 200 then return nil end
    local result, seen = {}, {}
    for i = 1, count do
        local line = Safe.call(book.GetSpellBookSkillLineInfo, i)
        if Safe.tableOK(line) then
            local offset, amount = Safe.field(line, "itemIndexOffset"), Safe.field(line, "numSpellBookItems")
            if Safe.finite(offset) and offset >= 0 and offset == math.floor(offset)
                and Safe.finite(amount) and amount >= 0 and amount <= 1000 and amount == math.floor(amount) then
                for index = offset + 1, offset + amount do
                    local info = Safe.call(book.GetSpellBookItemInfo, index, bank)
                    if Safe.tableOK(info) then
                        local kind, id = Safe.field(info, "itemType"), Safe.field(info, "spellID")
                        local passive, offspec = Safe.field(info, "isPassive"), Safe.field(info, "isOffSpec")
                        if kind == spellType and passive == false and offspec == false
                            and Safe.validID(id) and not seen[id] then
                            local name = Safe.text(Safe.field(info, "name"))
                            local icon = Safe.field(info, "iconID")
                            local rank = includeSubName and Safe.text(Safe.field(info, "subName")) or ""
                            if name ~= "" then
                                result[#result + 1] = {
                                    id = id,
                                    name = name,
                                    nameLower = name:lower(),
                                    idStr = tostring(id),
                                    rank = rank,
                                    icon = icon,
                                }
                                seen[id] = true
                            end
                        end
                    end
                end
            end
        end
    end
    table.sort(result, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        if a.rank ~= b.rank then return a.rank < b.rank end
        return a.id < b.id
    end)
    if not includeSubName then spellBookCache = result end
    return result
end

function ClassInfo.isSpellLearned(id, name)
    if not Safe.validID(id) then return false end
    if learnedCache[id] ~= nil then return learnedCache[id] end
    local book = C_SpellBook
    local known = (type(book) == "table" and book.IsSpellKnown) or IsPlayerSpell or IsSpellKnown
    if type(known) == "function" and Safe.call(known, id) == true then
        learnedCache[id] = true
        return true
    end
    if type(name) ~= "string" or name == "" then
        name = select(1, ClassInfo.spellInfo(id))
    end
    if type(name) ~= "string" or name == "" then return nil end
    local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player
    local spellType = Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.Spell
    if type(book) ~= "table" or bank == nil or spellType == nil
        or type(book.GetNumSpellBookSkillLines) ~= "function"
        or type(book.GetSpellBookSkillLineInfo) ~= "function"
        or type(book.GetSpellBookItemInfo) ~= "function" then
        return nil
    end
    local count = Safe.call(book.GetNumSpellBookSkillLines)
    if not Safe.finite(count) or count < 0 or count > 200 then return nil end
    for i = 1, count do
        local line = Safe.call(book.GetSpellBookSkillLineInfo, i)
        if Safe.tableOK(line) then
            local offset, amount = Safe.field(line, "itemIndexOffset"), Safe.field(line, "numSpellBookItems")
            if Safe.finite(offset) and Safe.finite(amount) and offset >= 0 and amount >= 0 and amount <= 1000 then
                for index = offset + 1, offset + amount do
                    local item = Safe.call(book.GetSpellBookItemInfo, index, bank)
                    if Safe.tableOK(item) then
                        local itemName = Safe.field(item, "name")
                        local kind = Safe.field(item, "itemType")
                        local offSpec = Safe.field(item, "isOffSpec")
                        if kind == spellType and offSpec == false and type(itemName) == "string" and itemName == name then
                            learnedCache[id] = true
                            return true
                        end
                    end
                end
            end
        end
    end
    learnedCache[id] = false
    return false
end

function ClassInfo.presetsForCurrentClass()
    local token = Safe.playerClass()
    local list = token and ClassInfo.BUFF_PRESETS[token]
    return list or {}
end
