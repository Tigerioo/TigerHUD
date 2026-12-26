-- Universal personal buff & short self-buff monitor (Zone 1 when docked to Bronze Combat HUD).
-- Preserves conservative Forever (Interface 16001) secret-value checks and native AuraContainer combat rendering.
-- Architecture:
--   1. Auto Short Self-Buffs (default ON): automatically displays active player-cast class buffs & procs
--      with duration <= 30s (strictly HELPFUL|PLAYER; external buffs from other players are ignored).
--   2. Manual Watchlist (optional): user-added buffs (supports ANY caster including other players, and
--      long-duration buffs > 30s), with both "maintain" (desaturated + "补" cue when missing) and "proc"
--      (pops up cleanly when active) modes. Automatically deduplicated against Auto Short Self-Buffs.
local _, toolbox = ...
local Safe = toolbox.Safe
local Events = toolbox.Events
local ClassInfo = toolbox.ClassInfo
local DB = toolbox.DB
local LayoutEdit = toolbox.LayoutEdit

local MEDIA = toolbox.Media.BRONZE_DIR
local MAX_WATCH = 8
local MAX_DYNAMIC = 8
local AUTO_MAX_DURATION = 30.5
local DOCKED_MAX_SIZE = 46
local DOCKED_MIN_SIZE = 30
local STANDALONE_SIZE = 42
local EMPTY_FILTER_SENTINEL = {[1] = true}

local monitor
local attachedHUD
local unlocked = false
local dragging = false
local observedAuraIDs = {}
local getDurationFormatter = Safe.getDurationFormatter

local lastClassCastAt = 0
local classBookCache = nil
local autoSetDirty = true
local cachedAutoShortSet = nil
local cachedAutoShortCount = 0
local cachedAutoSignature = nil
local cachedManualKey = nil

local dynamicNativeReady = false
local dynamicNativeAttempted = false
local dynamicNativeFailed = false
local dynamicHost, dynamicContainer
local dynamicButtons = {}
local dynamicLastManualSig, dynamicLastAutoSig, dynamicLastLayoutSig, dynamicLastStyleSig
local tier2CombatReady = false
local tier2CombatAttempted = false
local tier2CombatHost
local tier2CombatSlots = {}

-- Curated 9-class <=30s self-cast buffs & procs (Classic Era + Forever 1.60.1).
-- Rank families are expanded automatically via TalentSpecs.GetAllAuraIDs at build time.
local SHORT_SELF_CLASS_BUFFS = {
    WARRIOR = {
        2565,                                   -- 盾牌格挡 (5s)
        2687, 29131,                            -- 血性狂暴 (10s)
        18499,                                  -- 狂暴之怒 (10s)
        871,                                    -- 盾墙 (10s)
        12975,                                  -- 破釜沉舟 (20s)
        20230,                                  -- 反击风暴 (15s)
        1719,                                   -- 鲁莽 (15s)
        12328,                                  -- 死亡之愿 (30s)
        12292, 12723,                           -- 横扫攻击 (20s)
        12966, 12967, 12968, 12969, 12970,      -- 乱舞 (15s)
        12880, 14201, 14202, 14203, 14204,      -- 激怒 (12s)
        23885,                                  -- 嗜血回复 (8s)
        16488, 16490, 16491,                    -- 血之狂热 (6s)
        12322,                                  -- 怒不可遏
    },
    PALADIN = {
        642, 1020,                              -- 圣盾术 (10-12s)
        498, 5573,                              -- 圣佑术 (6-8s)
        1044,                                   -- 自由祝福 (10-14s)
        1022, 5599, 10278,                      -- 保护祝福 (6-10s)
        6940, 20729,                            -- 牺牲祝福 (30s)
        20925, 20927, 20928,                    -- 神圣之盾 (10s)
        20216,                                  -- 神恩术 (消耗)
        20050, 20052, 20053, 20054, 20055,      -- 复仇 (8s)
        20128, 20135, 20136, 20137,             -- 盾牌壁垒 (10s)
        20178,                                  -- 清算 (8s)
        21084, 20287, 20288, 20289, 20290, 20291, 20292, 20293, -- 正义圣印 (30s)
        20375, 20915, 20918, 20919, 20920,      -- 命令圣印 (30s)
        21082, 20162, 20305, 20306, 20307, 20308, -- 十字军圣印 (30s)
        20164,                                  -- 公正圣印 (30s)
        20165, 20347, 20348, 20349,             -- 光明圣印 (30s)
        20166, 20356, 20357,                    -- 智慧圣印 (30s)
        20423, 1311649,                         -- 愤怒圣印 (30s)
    },
    HUNTER = {
        3045,                                   -- 急速射击 (15s)
        19263,                                  -- 威慑 (10s)
        19574,                                  -- 狂野怒火 (18s)
        6150,                                   -- 快速射击 / 强化雄鹰守护 (12s)
        5384,                                   -- 假死
    },
    ROGUE = {
        5171, 6774,                             -- 切割 (9-21s)
        5277,                                   -- 闪避 (15s)
        2983, 8696, 11305,                      -- 疾跑 (15s)
        13877,                                  -- 剑刃乱舞 (15s)
        13750,                                  -- 冲动 (15s)
        14278,                                  -- 鬼魅攻击 (7s)
        14177,                                  -- 冷血 (消耗)
        1856, 1857, 11327, 11329,               -- 消失 (10s)
        14143, 14149,                           -- 冷酷攻击 (20s)
    },
    PRIEST = {
        17, 592, 600, 3747, 6065, 6066, 10898, 10899, 10900, 10901, -- 真言术：盾 (30s)
        139, 6074, 6075, 6076, 6077, 6078, 10927, 10928, 10929, 25315, -- 恢复 (15s)
        10060,                                  -- 能量灌注 (15s)
        586, 9578, 9579, 9592, 10941, 10942,    -- 渐隐术 (10s)
        14751,                                  -- 心灵专注 (消耗)
        14893, 15357, 15359,                    -- 灵感 (15s)
        15271,                                  -- 精神分流 (15s)
        14743,                                  -- 专注施法 (6s)
        13896, 19271, 19273, 19274, 19275,      -- 回馈 (15s)
        1240827,                                -- 愈合祷言 (30s)
        552,                                    -- 驱除疾病 (20s)
    },
    SHAMAN = {
        16246,                                  -- 节能施法 (15s)
        16257, 16277, 16278, 16279, 16280,      -- 乱舞 (15s)
        16166,                                  -- 元素掌握 (消耗)
        16188,                                  -- 自然迅捷 (消耗)
        16177, 16236, 16237,                    -- 先祖坚韧 (15s)
        1239243,                                -- 激流 (15s)
    },
    MAGE = {
        12042,                                  -- 奥术强化 (15s)
        12043,                                  -- 气定神闲 (消耗)
        11129,                                  -- 燃烧 (消耗)
        12536,                                  -- 节能施法 (15s)
        11958,                                  -- 寒冰屏障 (10s)
        543, 8457, 8458, 10223, 10225,          -- 防护火焰结界 (30s)
        6143, 8461, 8462, 10177, 28609,         -- 防护冰霜结界 (30s)
        12051,                                  -- 唤醒 (8s)
        130,                                    -- 缓落术 (30s)
        1239700, 400574, 1239696, 1239697, 1239699, -- 奥术冲击
    },
    WARLOCK = {
        17941,                                  -- 暗影冥思 / 夜幕 (10s)
        18708,                                  -- 恶魔支配 (15s)
        6229, 11739, 11740, 28610,              -- 防护暗影结界 (30s)
        18288,                                  -- 诅咒增幅 (30s)
        7812, 19438, 19440, 19441, 19442, 19443, -- 牺牲护盾 (30s)
    },
    DRUID = {
        22812,                                  -- 树皮术 (15s)
        5217, 6793, 9845, 9846,                 -- 猛虎之怒 (6s)
        5229,                                   -- 激怒 (10s)
        22842, 22895, 22896,                    -- 狂暴回复 (10s)
        1850, 9821,                             -- 急奔 (15s)
        16870,                                  -- 节能施法 (15s)
        29166,                                  -- 激活 (20s)
        17116,                                  -- 自然迅捷 (消耗)
        774, 1058, 1430, 2090, 2091, 3627, 8910, 9839, 9840, 9841, 25299, -- 回春术 (12s)
        8936, 8938, 8939, 8940, 8941, 9750, 9856, 9857, 9858, -- 愈合 (21s)
        2893,                                   -- 驱毒术 (8s)
        1238215,                                -- 野性成长 (7s)
    },
}

-- Next-spell active cooldown buffs whose Classic duration is 0 (until consumed):
-- allowed in auto-short display while never permitting arbitrary permanent buffs.
local CURATED_CHARGE_CD_BUFFS = {
    [12043] = true, -- 气定神闲
    [11129] = true, -- 燃烧
    [16166] = true, -- 元素掌握
    [16188] = true, -- 自然迅捷 (萨满)
    [17116] = true, -- 自然迅捷 (德鲁伊)
    [14177] = true, -- 冷血
    [20216] = true, -- 神恩术
    [14751] = true, -- 心灵专注
}

-- Known >30s or permanent class buffs (never auto-included from SpellBook scan).
local LONG_OR_PERM_CLASS_BUFFS = {
    -- Warrior
    6673, 5242, 6192, 11549, 11550, 11551, 25289,       -- 战斗怒吼 (2m)
    2457, 71, 2458,                                     -- 三姿态 (永久)
    -- Paladin
    25780,                                              -- 正义之怒 (30m)
    19740, 19834, 19835, 19836, 19837, 19838, 25291, 25782, -- 力量祝福
    19742, 19850, 19852, 19853, 19854, 25290, 25894,    -- 智慧祝福
    20217, 25898,                                       -- 王者祝福
    20911, 20912, 20913, 20914, 25899,                  -- 庇护祝福
    19977, 19978, 19979, 25890,                         -- 光明祝福
    1038, 25895,                                        -- 拯救祝福
    465, 10290, 643, 10291, 1032, 10292, 10293,         -- 虔诚光环
    7294, 10298, 10299, 10300, 10301,                   -- 惩罚光环
    19746, 19876, 19895, 19896, 19888, 19897, 19898, 19891, 19899, 19900, 20218, -- 各类光环
    -- Hunter
    13165, 14318, 14319, 14320, 14321, 14322, 25296,    -- 雄鹰守护
    13163, 5118, 13159, 13161, 1299447, 20043, 20190,   -- 灵猴/猎豹/豹群/野兽/自然守护
    19506, 20905, 20906,                                -- 强击光环
    -- Rogue
    1784, 1785, 1786, 1787,                             -- 潜行
    -- Priest
    1243, 1244, 1245, 2791, 10937, 10938, 21562, 21564, -- 真言术：韧
    588, 7128, 602, 1006, 10951, 10952,                 -- 心灵之火
    14752, 14818, 14819, 27841, 27681,                  -- 神圣之灵
    976, 10957, 10958, 27683,                           -- 暗影防护
    6346,                                               -- 防护恐惧结界 (10m)
    15473,                                              -- 暗影形态 (永久)
    2652, 19261, 19262, 19264, 19265, 19266,            -- 虚弱之触 (2m)
    1706,                                               -- 漂浮术 (2m)
    -- Shaman
    324, 325, 905, 945, 8134, 10431, 10432,             -- 闪电之盾 (10m)
    408510,                                             -- 水之护盾 (10m)
    2645, 131, 546,                                     -- 幽魂之狼 / 水下呼吸 / 水上行走
    -- Mage
    1459, 1460, 1461, 10156, 10157, 23028,              -- 奥术智慧/光辉
    168, 7300, 7301, 7302, 7320, 10219, 10220,          -- 霜甲/冰甲术
    6117, 22782, 22783,                                 -- 魔甲术
    11426, 13031, 13032, 13033,                         -- 寒冰护体 (60s)
    1463, 8494, 8495, 10191, 10192, 10193,              -- 法力护盾 (60s)
    1008, 8455, 10169, 10170,                           -- 魔法增效 (10m)
    604, 8450, 8451, 10173, 10174,                      -- 魔法抑制 (10m)
    -- Warlock
    687, 696, 706, 1086, 11733, 11734, 11735,           -- 恶魔皮肤/魔甲术
    19028,                                              -- 灵魂链接
    5697, 132, 2970, 11743,                             -- 魔息术 / 侦测隐形
    -- Druid
    1126, 5232, 6756, 5234, 8907, 9884, 9885, 21849, 21850, -- 野性印记/赐福
    467, 782, 1075, 8914, 9756, 9910,                   -- 荆棘术 (10m)
    16864,                                              -- 清晰预兆 (10m，触发为 16870)
    16689, 16810, 16811, 16812, 16813, 17329,           -- 自然之握 (45s)
    5487, 9634, 768, 783, 1066, 24858,                  -- 变形形态
    5215, 6783, 9913,                                   -- 潜行
}

local LONG_OR_PERM_SET = {}
for _, id in ipairs(LONG_OR_PERM_CLASS_BUFFS) do LONG_OR_PERM_SET[id] = true end

local SHORT_CLASS_LOOKUP = {}
for _, list in pairs(SHORT_SELF_CLASS_BUFFS) do
    for _, id in ipairs(list) do SHORT_CLASS_LOOKUP[id] = true end
end

local NON_COMBAT_BLACKLIST_IDS = {
    [430] = true, [431] = true, [432] = true, [433] = true, [434] = true, [435] = true,
    [1127] = true, [1129] = true, [1131] = true, [1133] = true, [1135] = true, [1137] = true,
    [5004] = true, [5005] = true, [5006] = true, [5007] = true, [10256] = true, [10257] = true,
    [22734] = true, [24355] = true, [25690] = true, [26393] = true, [29073] = true,
    [11196] = true, [2479] = true, [15007] = true, -- Recently Bandaged, Honorless Target, Res Sickness
}

local NON_COMBAT_NAME_TOKENS = {
    "进食", "饮水", "食物", "饮料", "包扎", "荣誉目标", "复活虚弱",
    "food", "drink", "well fed", "recently bandaged", "honorless target",
}

-- Name-token heuristic for Step 2 (uncurated SpellBook active spells):
-- Prevents uncurated >30s / permanent class buffs (e.g. Forever-exclusive raid buffs) from leaking
-- into combat auto-short display before OOC observation. Curated <=30s buffs (Step 1) and OOC-learned
-- <=30s buffs (Step 3) bypass this heuristic.
local LONG_BUFF_NAME_TOKENS = {
    "祝福", "光环", "守护", "印记", "赐福", "奥术智慧", "奥术光辉",
    "真言术：韧", "坚韧祷言", "神圣之灵", "精神祷言", "防护暗影", "暗影防护",
    "魔甲术", "冰甲术", "霜甲术", "寒冰护体", "法力护盾", "恶魔皮肤", "邪甲术",
    "形态", "姿态", "潜行", "战斗怒吼", "命令怒吼", "闪电之盾", "水之护盾", "大地之盾",
    "荆棘术", "清晰预兆", "侦测", "漂浮术", "水上行走", "水下呼吸", "灵魂链接",
}

local function looksLikeLongBuffName(name)
    if type(name) ~= "string" or name == "" then return false end
    for _, tok in ipairs(LONG_BUFF_NAME_TOKENS) do
        if name:find(tok, 1, true) then return true end
    end
    return false
end

local function isNonCombatAura(id, name)
    if Safe.validID(id) and NON_COMBAT_BLACKLIST_IDS[id] then return true end
    if type(name) == "string" and name ~= "" then
        local lower = name:lower()
        for _, tok in ipairs(NON_COMBAT_NAME_TOKENS) do
            if lower:find(tok, 1, true) then return true end
        end
    end
    return false
end

local function autoSelfShortEnabled()
    return not DB or DB.Get("hud", "buffAutoSelfShort", true) ~= false
end

local function characterKey()
    local guid = Safe.playerGUID()
    if not guid then return nil, "角色数据暂不可用" end
    return guid
end

local function watchData(create)
    local guid, err = characterKey()
    if not guid then return nil, err end
    local db = DB.GetAccount()
    if type(db) ~= "table" then return nil, "角色数据暂不可用" end
    if type(db.buffWatch) ~= "table" then db.buffWatch = {version = 2, characters = {}} end
    local root = db.buffWatch
    if root == nil and not create then return {} end
    if type(root) ~= "table" or root.version ~= 2 or type(root.characters) ~= "table" then
        return nil, "增益监控数据不可用"
    end
    local list = root.characters[guid]
    if list == nil and not create then return {} end
    if list == nil then
        list = {enabled = true, displayMode = "always", kinds = {}}
        root.characters[guid] = list
    end
    if type(list) ~= "table" or #list > MAX_WATCH then return nil, "增益监控数据不可用" end
    for i = 1, #list do
        if not Safe.validID(list[i]) then return nil, "增益监控数据不可用" end
    end
    if list.kinds ~= nil and type(list.kinds) ~= "table" then list.kinds = {} end
    return list
end

local function autoCacheBuckets(create)
    local cls = Safe.playerClass()
    if not cls then return nil, nil end
    local db = DB.GetAccount()
    if type(db) ~= "table" then return nil, nil end
    if type(db.buffWatch) ~= "table" then
        if not create then return nil, nil end
        db.buffWatch = {version = 2, characters = {}}
    end
    local cache = db.buffWatch.autoCache
    if type(cache) ~= "table" then
        if not create then return nil, nil end
        cache = {version = 1, short = {}, long = {}}
        db.buffWatch.autoCache = cache
    end
    if type(cache.short) ~= "table" then cache.short = {} end
    if type(cache.long) ~= "table" then cache.long = {} end
    if type(cache.short[cls]) ~= "table" then
        if not create then return cache.short[cls], cache.long[cls] end
        cache.short[cls] = {}
    end
    if type(cache.long[cls]) ~= "table" then
        if not create then return cache.short[cls], cache.long[cls] end
        cache.long[cls] = {}
    end
    return cache.short[cls], cache.long[cls]
end

local function kindOf(list, id)
    if type(list) == "table" and type(list.kinds) == "table" and list.kinds[id] == "proc" then
        return "proc"
    end
    return "maintain"
end

local function defaultKindForSpell(id)
    if not Safe.validID(id) then return "maintain" end
    if SHORT_CLASS_LOOKUP[id] or CURATED_CHARGE_CD_BUFFS[id] then return "proc" end
    if toolbox.TalentSpecs and type(toolbox.TalentSpecs.IsSpellIDLearned) == "function" then
        if not toolbox.TalentSpecs.IsSpellIDLearned(id) then
            -- External buff from another class (e.g. Power Infusion / Blessing of Protection / Innervate):
            -- default to popup when active rather than showing a permanent red "补" reminder.
            return "proc"
        end
    end
    return "maintain"
end

local function isDetachedStandalone(list)
    return type(list) == "table" and Safe.finite(list.x) and Safe.finite(list.y)
end

local function isDockedToBronze(list)
    if isDetachedStandalone(list) then
        return false
    end
    return attachedHUD ~= nil and attachedHUD.player ~= nil and attachedHUD:IsShown() == true
end

local function generalAurasRestricted()
    if C_Secrets and type(C_Secrets.ShouldAurasBeSecret) == "function" then
        local restricted = Safe.call(C_Secrets.ShouldAurasBeSecret)
        if type(restricted) == "boolean" then return restricted end
        return nil
    end
    if type(InCombatLockdown) ~= "function" then return true end
    local ok, inCombat = pcall(InCombatLockdown)
    if not ok or not Safe.readable(inCombat) then return true end
    return inCombat ~= false and inCombat ~= nil
end

local function canQueryAura(identifier, generalRestricted)
    if C_Secrets and type(C_Secrets.ShouldSpellAuraBeSecret) == "function" then
        local restricted = Safe.call(C_Secrets.ShouldSpellAuraBeSecret, identifier)
        return type(restricted) == "boolean" and not restricted
    end
    return generalRestricted == false
end

-- true = present, false = definitely absent, nil = unavailable/unknown.
local function auraPresent(id, name)
    local generalRestricted = generalAurasRestricted()
    if not canQueryAura(id, generalRestricted) then return nil end
    if not C_UnitAuras or type(C_UnitAuras.GetPlayerAuraBySpellID) ~= "function" then return nil end
    local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, id)
    if not ok or not Safe.readable(aura) then return nil end
    if aura ~= nil then return true, aura end
    if not name or not canQueryAura(name, generalRestricted)
        or type(C_UnitAuras.GetAuraDataBySpellName) ~= "function" then return nil end
    local namedOK, named = pcall(C_UnitAuras.GetAuraDataBySpellName, "player", name, "HELPFUL")
    if not namedOK or not Safe.readable(named) then return nil end
    if named ~= nil then return true, named end
    if generalRestricted ~= false then
        if generalRestricted ~= true or type(UnitIsVisible) ~= "function" then return nil end
        local visible = Safe.call(UnitIsVisible, "player")
        if visible ~= true then return nil end
    end
    return false
end

-- Scan Class SpellBook tabs (skill lines 2..N, excluding General tab professions/racials).
local function getClassSpellBookInfo()
    if classBookCache then return classBookCache end
    local activeIDs, allIDs, allNames, idToName = {}, {}, {}, {}
    local excludedLongNames = {}

    for _, lid in ipairs(LONG_OR_PERM_CLASS_BUFFS) do
        local nm = select(1, ClassInfo.spellInfo(lid))
        if type(nm) == "string" and nm ~= "" then excludedLongNames[nm] = true end
    end

    local book = C_SpellBook
    local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player
    local spellType = Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.Spell
    if type(book) == "table" and bank ~= nil and spellType ~= nil
        and type(book.GetNumSpellBookSkillLines) == "function"
        and type(book.GetSpellBookSkillLineInfo) == "function"
        and type(book.GetSpellBookItemInfo) == "function" then
        local count = Safe.call(book.GetNumSpellBookSkillLines)
        if Safe.finite(count) and count >= 2 and count <= 200 then
            for lineIndex = 2, count do
                local line = Safe.call(book.GetSpellBookSkillLineInfo, lineIndex)
                local offset, amount = Safe.field(line, "itemIndexOffset"), Safe.field(line, "numSpellBookItems")
                if Safe.finite(offset) and offset >= 0 and Safe.finite(amount) and amount >= 0 and amount <= 1000 then
                    for index = offset + 1, offset + amount do
                        local item = Safe.call(book.GetSpellBookItemInfo, index, bank)
                        local itemID = Safe.field(item, "spellID")
                        local itemName = Safe.field(item, "name")
                        local itemType = Safe.field(item, "itemType")
                        local offSpec = Safe.field(item, "isOffSpec")
                        local passive = Safe.field(item, "isPassive")
                        if itemType == spellType and offSpec == false and Safe.validID(itemID) then
                            allIDs[itemID] = true
                            if type(itemName) == "string" and itemName ~= "" then
                                allNames[itemName] = true
                                idToName[itemID] = itemName
                            end
                            if passive == false then
                                activeIDs[itemID] = true
                            end
                        end
                    end
                end
            end
        end
    end

    classBookCache = {
        activeIDs = activeIDs,
        allIDs = allIDs,
        allNames = allNames,
        idToName = idToName,
        excludedLongNames = excludedLongNames,
    }
    return classBookCache
end

-- Retain observed aura IDs outside combat, merge canonical rank families, and include all learned ranks.
local function candidateIDs(id, name, aura)
    local ids = {[id] = true}
    if toolbox.TalentSpecs and type(toolbox.TalentSpecs.GetAllAuraIDs) == "function" then
        local fam = toolbox.TalentSpecs.GetAllAuraIDs(id, name)
        for sid in pairs(fam) do ids[sid] = true end
    end
    local observed = observedAuraIDs[id] or {}
    local auraID = Safe.field(aura, "spellId")
    if Safe.validID(auraID) then observed[auraID] = true end
    observedAuraIDs[id] = observed
    for value in pairs(observed) do ids[value] = true end
    local book = C_SpellBook
    local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player
    local spellType = Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.Spell
    if name and type(book) == "table" and bank ~= nil and spellType ~= nil then
        local count = Safe.call(book.GetNumSpellBookSkillLines)
        if Safe.finite(count) and count >= 0 and count <= 200 then
            for lineIndex = 1, count do
                local line = Safe.call(book.GetSpellBookSkillLineInfo, lineIndex)
                local offset, amount = Safe.field(line, "itemIndexOffset"), Safe.field(line, "numSpellBookItems")
                if Safe.finite(offset) and offset >= 0 and Safe.finite(amount) and amount >= 0 and amount <= 1000 then
                    for index = offset + 1, offset + amount do
                        local item = Safe.call(book.GetSpellBookItemInfo, index, bank)
                        local itemID = Safe.field(item, "spellID")
                        if Safe.field(item, "name") == name and Safe.field(item, "itemType") == spellType
                            and Safe.field(item, "isOffSpec") == false and Safe.validID(itemID) then
                            ids[itemID] = true
                        end
                    end
                end
            end
        end
    end
    return ids
end

local function sortedIDSignature(idSet)
    if type(idSet) ~= "table" or next(idSet) == nil then return "" end
    local sorted = {}
    for sid in pairs(idSet) do sorted[#sorted + 1] = sid end
    table.sort(sorted)
    return table.concat(sorted, ",")
end

-- Out-of-combat dynamic learner:
-- Discovers new <=30s self-cast class/Forever buffs & procs, and excludes any >30s/permanent buffs.
local function learnSelfBuffsOOC()
    if generalAurasRestricted() ~= false then return false end
    if not C_UnitAuras or type(C_UnitAuras.GetAuraDataByIndex) ~= "function" then return false end
    local shortBucket, longBucket = autoCacheBuckets(true)
    if not shortBucket or not longBucket then return false end

    local cls = Safe.playerClass()
    local classBook = getClassSpellBookInfo()
    local now = Safe.call(GetTime) or 0
    local recentClassCast = (now - lastClassCastAt) <= 1.5
    local changed = false

    for i = 1, 40 do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL|PLAYER")
        if not ok or not Safe.readable(aura) or aura == nil then break end
        local sid = Safe.field(aura, "spellId")
        local dur = Safe.field(aura, "duration")
        local nm = Safe.field(aura, "name")
        if Safe.validID(sid) and Safe.finite(dur) then
            if (dur == 0 or dur > AUTO_MAX_DURATION) and not CURATED_CHARGE_CD_BUFFS[sid] then
                if not longBucket[sid] then
                    longBucket[sid] = true
                    if shortBucket[sid] then shortBucket[sid] = nil end
                    changed = true
                end
            elseif dur > 0 and dur <= AUTO_MAX_DURATION and not isNonCombatAura(sid, nm) then
                if not LONG_OR_PERM_SET[sid] and not longBucket[sid] then
                    local inCurated = cls and SHORT_CLASS_LOOKUP[sid] == true
                    local inClassBook = classBook.allIDs[sid] == true
                        or (type(nm) == "string" and classBook.allNames[nm] == true)
                    if inCurated or inClassBook or recentClassCast then
                        if not shortBucket[sid] then
                            shortBucket[sid] = true
                            changed = true
                        end
                    end
                end
            end
        end
    end

    if changed then autoSetDirty = true end
    return changed
end

local function buildAutoShortSelfSet(manualExcludeSet, manualSig)
    if not autoSetDirty and cachedAutoShortSet and cachedManualKey == manualSig then
        return cachedAutoShortSet, cachedAutoSignature, cachedAutoShortCount
    end
    local cls = Safe.playerClass() or "WARRIOR"
    local classBook = getClassSpellBookInfo()
    local shortBucket, longBucket = autoCacheBuckets(false)
    local out = {}

    local function isExcluded(id, nm)
        if not Safe.validID(id) then return true end
        if manualExcludeSet and manualExcludeSet[id] then return true end
        if LONG_OR_PERM_SET[id] then return true end
        if longBucket and longBucket[id] then return true end
        if nm and classBook.excludedLongNames[nm] then return true end
        if isNonCombatAura(id, nm) then return true end
        return false
    end

    local function addWithFamily(id)
        if not Safe.validID(id) then return end
        local nm = classBook.idToName[id] or select(1, ClassInfo.spellInfo(id))
        if not isExcluded(id, nm) then out[id] = true end
        if toolbox.TalentSpecs and type(toolbox.TalentSpecs.GetAllAuraIDs) == "function" then
            local fam = toolbox.TalentSpecs.GetAllAuraIDs(id, nm)
            for rid in pairs(fam) do
                if not isExcluded(rid, nm) then out[rid] = true end
            end
        end
    end

    -- 1. Curated <=30s self-cast class buffs & procs for current class
    local seed = SHORT_SELF_CLASS_BUFFS[cls]
    if seed then
        for _, id in ipairs(seed) do addWithFamily(id) end
    end

    -- 2. Active spells from current class's SpellBook tabs (lines 2..N), excluding known/long-buff heuristics
    --    (covers Forever-exclusive <=30s class skills on Day 1 while preventing >30s raid-buff leaks)
    for id in pairs(classBook.activeIDs) do
        local nm = classBook.idToName[id]
        if not isExcluded(id, nm) and not looksLikeLongBuffName(nm) then out[id] = true end
    end

    -- 3. Dynamically learned <=30s self-cast combat/class buffs for current class
    if type(shortBucket) == "table" then
        for id in pairs(shortBucket) do
            local nm = select(1, ClassInfo.spellInfo(id))
            if not isExcluded(id, nm) then out[id] = true end
        end
    end

    local count = 0
    for _ in pairs(out) do count = count + 1 end
    cachedAutoShortSet = out
    cachedAutoShortCount = count
    cachedAutoSignature = sortedIDSignature(out)
    cachedManualKey = manualSig
    autoSetDirty = false
    return out, cachedAutoSignature, count
end

local function isNativeFrameVisible(tile)
    local f = tile and tile.nativeFrame
    if not Safe.safeObject(f) then return false end
    if type(f.IsShown) == "function" then
        local shown = Safe.call(f.IsShown, f)
        if Safe.readable(shown) and shown ~= true then return false end
        if not Safe.readable(shown) then return false end
    else
        return false
    end
    if type(f.GetAlpha) == "function" then
        local a = Safe.call(f.GetAlpha, f)
        if Safe.finite(a) and a <= 0.05 then return false end
    end
    return true
end

local function syncMissingLabel(tile, knownActive)
    if not tile or not tile.missingLabel then return end
    if knownActive ~= nil then
        tile.lastKnownActive = knownActive
    elseif Safe.inCombat() then
        tile.lastKnownActive = nil
    end
    local oocActive = (not Safe.inCombat()) and (tile.lastKnownActive == true)
    if not tile.wantMissingCue or knownActive == true or oocActive or (tile.nativeReady and isNativeFrameVisible(tile)) then
        if tile.missingBg then tile.missingBg:Hide() end
        tile.missingLabel:Hide()
    else
        if tile.missingBg then tile.missingBg:Show() end
        tile.missingLabel:Show()
    end
end

local function ensureAuraContainerAddon()
    if C_AddOns and type(C_AddOns.IsAddOnLoaded) == "function"
        and type(C_AddOns.LoadAddOn) == "function"
        and Safe.call(C_AddOns.IsAddOnLoaded, "Blizzard_AuraContainer") ~= true then
        pcall(C_AddOns.LoadAddOn, "Blizzard_AuraContainer")
    end
end

local function applyDynamicButtonSkin(btn, style, isManualProc)
    if not btn then return end
    local flatSkin = type(style) == "table" and style.flat == true
    local frameTex = (type(style) == "table" and style.frame) or (MEDIA .. "SlotFrame.tga")
    if btn.border then
        btn.border:SetTexture(frameTex)
        if type(style) == "table" and style.id ~= "bronze" then
            btn.border:SetVertexColor(1, 1, 1, 1)
        elseif isManualProc then
            btn.border:SetVertexColor(1.0, 0.86, 0.30, 1)
        else
            btn.border:SetVertexColor(0.95, 0.84, 0.56, 1)
        end
        btn.border:SetShown(not flatSkin)
    end
    if btn.flatBorder and btn.flatInner then
        btn.flatBorder:SetShown(flatSkin)
        btn.flatInner:SetShown(flatSkin)
        if isManualProc then
            btn.flatInner:SetColorTexture(1.0, 0.86, 0.30, 0.95)
        else
            btn.flatInner:SetColorTexture(0.90, 0.76, 0.36, 0.90)
        end
    end
end

local function initDynamicNativeButton(frame, isManualProc, currentSize, currentStyle)
    frame:SetSize(currentSize, currentSize)
    pcall(frame.EnableMouse, frame, true)
    if type(frame.SetMouseClickEnabled) == "function" then pcall(frame.SetMouseClickEnabled, frame, false) end
    if type(frame.EnableMouseMotion) == "function" then pcall(frame.EnableMouseMotion, frame, true) end
    if type(frame.SetHideTooltipInCombat) == "function" then pcall(frame.SetHideTooltipInCombat, frame, false) end

    local bg = frame:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.06, 0.05, 0.04, 1)
    local flatBorder = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
    flatBorder:SetAllPoints()
    flatBorder:SetColorTexture(0.02, 0.02, 0.02, 0.96)
    flatBorder:Hide()
    local flatInner = frame:CreateTexture(nil, "BACKGROUND", nil, 2)
    flatInner:SetPoint("TOPLEFT", 1, -1); flatInner:SetPoint("BOTTOMRIGHT", -1, 1)
    flatInner:Hide()

    local image = frame:CreateTexture(nil, "ARTWORK")
    image:SetPoint("TOPLEFT", 2, -2); image:SetPoint("BOTTOMRIGHT", -2, 2)
    image:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    frame:SetIcon(image)

    local border = frame:CreateTexture(nil, "OVERLAY")
    border:SetAllPoints()
    border:SetTexture(MEDIA .. "SlotFrame.tga")

    local cooldown = CreateFrame("Cooldown", nil, frame, "CooldownFrameTemplate")
    cooldown:SetAllPoints(image); cooldown:EnableMouse(false)
    if type(cooldown.SetDrawSwipe) == "function" then cooldown:SetDrawSwipe(false) end
    if type(cooldown.SetDrawEdge) == "function" then cooldown:SetDrawEdge(false) end
    if type(cooldown.SetHideCountdownNumbers) == "function" then cooldown:SetHideCountdownNumbers(true) end
    if type(frame.SetDurationCooldown) == "function" then
        pcall(frame.SetDurationCooldown, frame, cooldown)
    end

    local headerBg = frame:CreateTexture(nil, "BACKGROUND")
    headerBg:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", -1, 0)
    headerBg:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", 1, 0)
    headerBg:SetHeight(18)
    headerBg:SetColorTexture(0.07, 0.06, 0.05, 0.96)
    local headerTop = frame:CreateTexture(nil, "BORDER")
    headerTop:SetPoint("TOPLEFT", headerBg, "TOPLEFT", 0, 0)
    headerTop:SetPoint("TOPRIGHT", headerBg, "TOPRIGHT", 0, 0)
    headerTop:SetHeight(1)
    if isManualProc then
        headerTop:SetColorTexture(1.0, 0.86, 0.30, 0.95)
    else
        headerTop:SetColorTexture(0.86, 0.72, 0.38, 0.90)
    end

    local formatter = getDurationFormatter()
    if formatter and type(frame.SetDurationText) == "function" then
        local duration = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        duration:SetPoint("CENTER", headerBg, "CENTER", 0, 0)
        duration:SetShadowColor(0, 0, 0, 1); duration:SetShadowOffset(1, -1)
        if not pcall(frame.SetDurationText, frame, duration, {textFormatter = formatter}) then
            duration:Hide()
        end
    end

    local count = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    count:SetPoint("BOTTOMRIGHT", -2, 2)
    count:SetTextColor(1, 1, 1)
    count:SetShadowColor(0, 0, 0, 1); count:SetShadowOffset(1, -1)
    if type(frame.SetApplicationCount) == "function" then
        pcall(frame.SetApplicationCount, frame, count, nil)
    end

    frame.border = border
    frame.flatBorder = flatBorder
    frame.flatInner = flatInner
    frame.isManualProc = isManualProc
    applyDynamicButtonSkin(frame, currentStyle, isManualProc)
    dynamicButtons[#dynamicButtons + 1] = frame
end

local currentDynamicSize = 40
local currentDynamicStyle = nil

local function ensureDynamicNativeContainer(anchorPt, growX, offsetX, availW, tileSize, gap, maxPerRow, manualProcSet, hasManualProc, autoShortSet, hasAutoShort)
    if Safe.inCombat() then return dynamicNativeReady end
    if dynamicNativeFailed then return false end

    currentDynamicSize = tileSize
    local manualFilter = hasManualProc and manualProcSet or EMPTY_FILTER_SENTINEL
    local autoFilter = hasAutoShort and autoShortSet or EMPTY_FILTER_SENTINEL
    local manualSig = hasManualProc and sortedIDSignature(manualProcSet) or "OFF"
    local autoSig = hasAutoShort and sortedIDSignature(autoShortSet) or "OFF"
    local layoutSig = string.format("%s:%d:%d:%d:%d:%d:%d", anchorPt, growX, math.floor(offsetX or 0), math.floor(availW), tileSize, gap, maxPerRow)
    local styleSig = type(currentDynamicStyle) == "table" and (currentDynamicStyle.id or "bronze") or "bronze"

    if dynamicNativeReady and dynamicContainer then
        if dynamicLastManualSig ~= manualSig then
            local ok = pcall(dynamicContainer.SetAuraGroupCandidateFilters, dynamicContainer, "manualProc", {includeSpellIDs = manualFilter})
            if not ok then
                pcall(dynamicContainer.SetEnabled, dynamicContainer, false)
                if dynamicHost then dynamicHost:Hide() end
                dynamicNativeReady, dynamicNativeFailed = false, true
                return false
            end
            if type(dynamicContainer.SetAuraGroupEnabled) == "function" then
                pcall(dynamicContainer.SetAuraGroupEnabled, dynamicContainer, "manualProc", hasManualProc)
            end
            dynamicLastManualSig = manualSig
        end
        if dynamicLastAutoSig ~= autoSig then
            local ok = pcall(dynamicContainer.SetAuraGroupCandidateFilters, dynamicContainer, "autoShort", {includeSpellIDs = autoFilter})
            if not ok then
                pcall(dynamicContainer.SetEnabled, dynamicContainer, false)
                if dynamicHost then dynamicHost:Hide() end
                dynamicNativeReady, dynamicNativeFailed = false, true
                return false
            end
            if type(dynamicContainer.SetAuraGroupEnabled) == "function" then
                pcall(dynamicContainer.SetAuraGroupEnabled, dynamicContainer, "autoShort", hasAutoShort)
            end
            dynamicLastAutoSig = autoSig
        end
        if dynamicLastLayoutSig ~= layoutSig then
            dynamicHost:SetSize(math.max(tileSize, availW), tileSize)
            dynamicHost:ClearAllPoints()
            dynamicHost:SetPoint(anchorPt, monitor, anchorPt, offsetX or 0, 0)
            pcall(dynamicContainer.ClearAllPoints, dynamicContainer)
            pcall(dynamicContainer.SetPoint, dynamicContainer, anchorPt, dynamicHost, anchorPt, 0, 0)
            pcall(dynamicContainer.SetFlowLayoutAnchorPoint, dynamicContainer, anchorPt)
            pcall(dynamicContainer.SetFlowLayoutGrowthDirection, dynamicContainer, growX, 1)
            pcall(dynamicContainer.SetFlowLayoutMaximumLineSize, dynamicContainer, availW + 2)
            if type(dynamicContainer.SetAuraGroupLayout) == "function" then
                local lay = {elementWidth = tileSize, elementHeight = tileSize, elementSpacing = gap}
                pcall(dynamicContainer.SetAuraGroupLayout, dynamicContainer, "manualProc", lay)
                pcall(dynamicContainer.SetAuraGroupLayout, dynamicContainer, "autoShort", lay)
            end
            if type(dynamicContainer.SetAuraGroupMaxFrameCount) == "function" then
                pcall(dynamicContainer.SetAuraGroupMaxFrameCount, dynamicContainer, "manualProc", maxPerRow)
                pcall(dynamicContainer.SetAuraGroupMaxFrameCount, dynamicContainer, "autoShort", maxPerRow)
            end
            for i = 1, #dynamicButtons do
                dynamicButtons[i]:SetSize(tileSize, tileSize)
            end
            if type(dynamicContainer.UpdateAllAuras) == "function" then
                pcall(dynamicContainer.UpdateAllAuras, dynamicContainer)
            end
            dynamicLastLayoutSig = layoutSig
        end
        if dynamicLastStyleSig ~= styleSig then
            for i = 1, #dynamicButtons do
                applyDynamicButtonSkin(dynamicButtons[i], currentDynamicStyle, dynamicButtons[i].isManualProc)
            end
            dynamicLastStyleSig = styleSig
        end
        if not hasManualProc and not hasAutoShort then
            pcall(dynamicContainer.SetEnabled, dynamicContainer, false)
            dynamicHost:Hide()
        else
            pcall(dynamicContainer.SetEnabled, dynamicContainer, true)
            dynamicHost:Show()
        end
        return true
    end

    if dynamicNativeAttempted then return false end
    dynamicNativeAttempted = true
    ensureAuraContainerAddon()

    local host, container
    local ok = pcall(function()
        host = CreateFrame("Frame", nil, monitor, "DisableUntrustedLayoutScriptsTemplate")
        host:SetSize(math.max(tileSize, availW), tileSize)
        host:SetPoint(anchorPt, monitor, anchorPt, offsetX or 0, 0)
        host:EnableMouse(false)
        if type(monitor.GetFrameLevel) == "function" then
            host:SetFrameLevel(monitor:GetFrameLevel() + 2)
        end
        container = CreateFrame("AuraContainer", nil, host, "CustomAuraContainerTemplate")
        assert(type(container.AddAuraGroup) == "function"
            and type(container.SetAuraGroupCandidateFilters) == "function"
            and type(container.SetUnit) == "function"
            and type(container.SetEnabled) == "function")
        container:SetPoint(anchorPt, host, anchorPt, 0, 0)
        container:SetFlowLayoutAnchorPoint(anchorPt)
        container:SetFlowLayoutGrowthDirection(growX, 1)
        container:SetFlowLayoutMaximumLineSize(availW + 2)

        local lay = {elementWidth = tileSize, elementHeight = tileSize, elementSpacing = gap}
        container:AddAuraGroup("manualProc", "HELPFUL", {
            maxFrameCount = maxPerRow,
            candidateFilters = {includeSpellIDs = manualFilter},
            layout = lay,
            initializeFrame = function(frame)
                initDynamicNativeButton(frame, true, currentDynamicSize, currentDynamicStyle)
            end,
        })
        container:AddAuraGroup("autoShort", "HELPFUL|PLAYER", {
            maxFrameCount = maxPerRow,
            candidateFilters = {includeSpellIDs = autoFilter},
            layout = lay,
            initializeFrame = function(frame)
                initDynamicNativeButton(frame, false, currentDynamicSize, currentDynamicStyle)
            end,
        })
        -- Verify candidateFilters binding works cleanly on this client build
        container:SetAuraGroupCandidateFilters("manualProc", {includeSpellIDs = manualFilter})
        container:SetAuraGroupCandidateFilters("autoShort", {includeSpellIDs = autoFilter})
        if type(container.SetAuraGroupEnabled) == "function" then
            pcall(container.SetAuraGroupEnabled, container, "manualProc", hasManualProc)
            pcall(container.SetAuraGroupEnabled, container, "autoShort", hasAutoShort)
        end
        container:SetUnit("player")
        container:SetEnabled(hasManualProc or hasAutoShort)
    end)

    if not ok then
        if container then pcall(container.SetEnabled, container, false); pcall(container.Hide, container) end
        if host then pcall(host.Hide, host) end
        dynamicNativeFailed = true
        return false
    end

    dynamicHost, dynamicContainer = host, container
    dynamicNativeReady = true
    dynamicLastManualSig = manualSig
    dynamicLastAutoSig = autoSig
    dynamicLastLayoutSig = layoutSig
    dynamicLastStyleSig = styleSig
    dynamicHost:SetShown(hasManualProc or hasAutoShort)
    return true
end

local function nativeSlot(tile, id, name, aura, kind)
    if Safe.inCombat() then return tile.nativeID == id and tile.nativeReady == true end
    local ids = candidateIDs(id, name, aura)
    local sorted = {}
    for value in pairs(ids) do sorted[#sorted + 1] = value end
    table.sort(sorted)
    local signature = (kind or "maintain") .. ":" .. table.concat(sorted, ",")
    if tile.nativeReady then
        if tile.nativeID == id and tile.nativeSignature == signature then return true end
        local ok = pcall(tile.nativeContainer.SetAuraSlotCandidateFilters, tile.nativeContainer, "watch",
            {includeSpellIDs = ids})
        if ok then
            tile.nativeID, tile.nativeSignature = id, signature
            if tile.nativeBorder then
                if kind == "proc" then
                    tile.nativeBorder:SetVertexColor(1, 0.86, 0.30, 1)
                else
                    tile.nativeBorder:SetVertexColor(0.95, 0.88, 0.72, 1)
                end
            end
            if tile.nativeFlatInner then
                if kind == "proc" then
                    tile.nativeFlatInner:SetColorTexture(1, 0.86, 0.30, 0.95)
                else
                    tile.nativeFlatInner:SetColorTexture(0.75, 0.62, 0.34, 0.85)
                end
            end
            return true
        end
        pcall(tile.nativeContainer.Hide, tile.nativeContainer)
        tile.nativeReady, tile.nativeID = false, nil
        return false
    end
    if tile.nativeAttempted then return false end
    tile.nativeAttempted = true
    ensureAuraContainerAddon()
    local container
    local ok = pcall(function()
        local host = CreateFrame("Frame", nil, tile, "DisableUntrustedLayoutScriptsTemplate")
        host:SetAllPoints(tile)
        host:EnableMouse(false)
        if type(tile.GetFrameLevel) == "function" then
            host:SetFrameLevel(tile:GetFrameLevel() + 2)
        end
        container = CreateFrame("AuraContainer", nil, host, "CustomAuraContainerTemplate")
        container:SetPoint("TOPLEFT", host, "TOPLEFT")
        assert(type(container.AddAuraSlot) == "function" and type(container.SetAuraSlotCandidateFilters) == "function")
        local button = container:AddAuraSlot("watch", "HELPFUL", {
            candidateFilters = {includeSpellIDs = ids},
            initializeFrame = function(frame)
                frame:SetAllPoints(host)
                pcall(frame.EnableMouse, frame, true)
                if type(frame.SetMouseClickEnabled) == "function" then pcall(frame.SetMouseClickEnabled, frame, false) end
                if type(frame.EnableMouseMotion) == "function" then pcall(frame.EnableMouseMotion, frame, true) end
                if type(frame.SetHideTooltipInCombat) == "function" then pcall(frame.SetHideTooltipInCombat, frame, false) end
                local bg = frame:CreateTexture(nil, "BACKGROUND")
                bg:SetAllPoints()
                bg:SetColorTexture(0.06, 0.05, 0.04, 1)
                local flatBorder = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
                flatBorder:SetAllPoints()
                flatBorder:SetColorTexture(0.02, 0.02, 0.02, 0.96)
                flatBorder:Hide()
                local flatInner = frame:CreateTexture(nil, "BACKGROUND", nil, 2)
                flatInner:SetPoint("TOPLEFT", 1, -1); flatInner:SetPoint("BOTTOMRIGHT", -1, 1)
                if kind == "proc" then
                    flatInner:SetColorTexture(1, 0.86, 0.30, 0.95)
                else
                    flatInner:SetColorTexture(0.75, 0.62, 0.34, 0.85)
                end
                flatInner:Hide()
                local image = frame:CreateTexture(nil, "ARTWORK")
                image:SetPoint("TOPLEFT", 2, -2); image:SetPoint("BOTTOMRIGHT", -2, 2)
                image:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                frame:SetIcon(image)
                local border = frame:CreateTexture(nil, "OVERLAY")
                border:SetAllPoints()
                border:SetTexture(MEDIA .. "SlotFrame.tga")
                if kind == "proc" then
                    border:SetVertexColor(1, 0.86, 0.30, 1)
                else
                    border:SetVertexColor(0.95, 0.88, 0.72, 1)
                end
                tile.nativeBorder, tile.nativeFlatBorder, tile.nativeFlatInner = border, flatBorder, flatInner
                local cooldown = CreateFrame("Cooldown", nil, frame, "CooldownFrameTemplate")
                cooldown:SetAllPoints(image); cooldown:EnableMouse(false)
                if type(cooldown.SetDrawSwipe) == "function" then cooldown:SetDrawSwipe(false) end
                if type(cooldown.SetDrawEdge) == "function" then cooldown:SetDrawEdge(false) end
                if type(cooldown.SetHideCountdownNumbers) == "function" then cooldown:SetHideCountdownNumbers(true) end
                frame:SetDurationCooldown(cooldown)
                local headerBg = frame:CreateTexture(nil, "BACKGROUND")
                headerBg:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", -1, 0)
                headerBg:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", 1, 0)
                headerBg:SetHeight(18)
                headerBg:SetColorTexture(0.07, 0.06, 0.05, 1.0)
                local headerTop = frame:CreateTexture(nil, "BORDER")
                headerTop:SetPoint("TOPLEFT", headerBg, "TOPLEFT", 0, 0)
                headerTop:SetPoint("TOPRIGHT", headerBg, "TOPRIGHT", 0, 0)
                headerTop:SetHeight(1)
                if kind == "proc" then
                    headerTop:SetColorTexture(1.0, 0.84, 0.28, 0.95)
                else
                    headerTop:SetColorTexture(0.82, 0.68, 0.38, 0.85)
                end
                local formatter = getDurationFormatter()
                if formatter and type(frame.SetDurationText) == "function" then
                    local duration = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                    duration:SetPoint("CENTER", headerBg, "CENTER", 0, 0)
                    duration:SetShadowColor(0, 0, 0, 1); duration:SetShadowOffset(1, -1)
                    if not pcall(frame.SetDurationText, frame, duration, {textFormatter = formatter}) then
                        duration:Hide()
                    end
                end
                local count = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
                count:SetPoint("BOTTOMRIGHT", -2, 2)
                count:SetTextColor(1, 1, 1)
                count:SetShadowColor(0, 0, 0, 1); count:SetShadowOffset(1, -1)
                frame:SetApplicationCount(count, nil)
                tile.nativeFrame = frame
                tile.nativeHeaderBg = headerBg
                if type(frame.HookScript) == "function" then
                    pcall(frame.HookScript, frame, "OnShow", function()
                        if tile.missingBg then tile.missingBg:Hide() end
                        if tile.missingLabel then tile.missingLabel:Hide() end
                    end)
                    pcall(frame.HookScript, frame, "OnHide", function()
                        if tile.wantMissingCue then
                            if tile.missingBg then tile.missingBg:Show() end
                            if tile.missingLabel then tile.missingLabel:Show() end
                        end
                    end)
                end
            end,
        })
        assert(button)
        container:SetUnit("player")
        container:SetEnabled(true)
        tile.nativeHost, tile.nativeContainer = host, container
    end)
    if not ok then
        if container then pcall(container.Hide, container) end
        return false
    end
    tile.nativeReady, tile.nativeID, tile.nativeSignature = true, id, signature
    return true
end

local function clearTime(tile)
    tile:SetScript("OnUpdate", nil)
    tile.expirationTime = nil
    tile.time:SetText("")
    local cooldown = tile.cooldown
    if not cooldown then return end
    if type(cooldown.Clear) == "function" then pcall(cooldown.Clear, cooldown)
    elseif type(cooldown.SetCooldown) == "function" then pcall(cooldown.SetCooldown, cooldown, 0, 0) end
    cooldown:Hide()
end

local function showTime(tile, aura)
    clearTime(tile)
    local duration, expires = Safe.field(aura, "duration"), Safe.field(aura, "expirationTime")
    if not Safe.finite(duration) or duration <= 0 or not Safe.finite(expires) or expires <= 0
        or type(GetTime) ~= "function" then return end
    tile.expirationTime = expires
    -- Use C++ Cooldown widget when available for zero-Lua-CPU countdown, falling back to 2 Hz text only when needed
    if tile.cooldown and type(tile.cooldown.SetCooldown) == "function" then
        pcall(tile.cooldown.SetCooldown, tile.cooldown, expires - duration, duration)
        tile.cooldown:Show()
        return
    end
    local elapsed = 1
    local lastSec = nil
    local function update(self, delta)
        elapsed = elapsed + delta
        if elapsed < 0.5 then return end
        elapsed = 0
        local now = GetTime()
        if not Safe.finite(now) then Safe.setText(self.time, ""); return end
        local remaining = self.expirationTime - now
        if remaining > 180 or remaining <= 0 then
            lastSec = nil
            Safe.setText(self.time, "")
            if remaining <= 0 then self:SetScript("OnUpdate", nil) end
        else
            local seconds = math.ceil(remaining)
            if seconds ~= lastSec then
                lastSec = seconds
                if seconds >= 60 then Safe.setText(self.time, string.format("%d:%02d", math.floor(seconds / 60), seconds % 60))
                else Safe.setText(self.time, tostring(seconds)) end
            end
        end
    end
    tile:SetScript("OnUpdate", update)
    update(tile, 0)
end

local function getDockSpec()
    if type(toolbox.getHUDAuraDockSpec) == "function" then
        local spec = toolbox.getHUDAuraDockSpec("left")
        if type(spec) == "table" then return spec end
    end
    local isShaman = Safe.playerClass() == "SHAMAN"
    return {width = 286, x = isShaman and -15 or 15, y = 1, maxSize = DOCKED_MAX_SIZE, minSize = DOCKED_MIN_SIZE, flatSkin = false}
end

local function clampedHUDScale()
    local s = DB and DB.Get("hud", "scale", 1.0) or 1.0
    if not Safe.finite(s) or s <= 0 then return 1.0 end
    return math.max(0.70, math.min(1.40, s))
end

local function applyAnchor()
    if not monitor or Safe.inCombat() then return end
    local list = watchData(false)
    local scale = clampedHUDScale()
    monitor:ClearAllPoints()
    if type(list) == "table" and Safe.finite(list.x) and Safe.finite(list.y) then
        monitor:SetScale(scale)
        monitor:SetSize(286, STANDALONE_SIZE)
        monitor:SetPoint("CENTER", UIParent, "CENTER", list.x / scale, list.y / scale)
    elseif isDockedToBronze(list) then
        local spec = getDockSpec()
        monitor:SetScale(scale)
        monitor:SetSize(spec.width, spec.maxSize)
        monitor:SetPoint("BOTTOMLEFT", attachedHUD, "TOPLEFT", spec.x, spec.y)
    else
        monitor:SetScale(scale)
        monitor:SetSize(286, STANDALONE_SIZE)
        monitor:SetPoint("CENTER", UIParent, "CENTER", 0, -145 / scale)
    end
end

local function applyBuffTileSkin(tile, styleOrFlat, showBorder)
    if not tile then return end
    local style = type(styleOrFlat) == "table" and styleOrFlat or nil
    local flatSkin = style and (style.flat == true) or (styleOrFlat == true)
    tile.flatSkin = flatSkin
    tile.buttonStyleID = style and style.id or nil
    local visibleBorder = showBorder ~= false
    local frameTex = (style and style.frame) or (MEDIA .. "SlotFrame.tga")
    if tile.flatBorder and tile.flatInner then
        tile.flatBorder:SetShown(flatSkin and visibleBorder)
        tile.flatInner:SetShown(flatSkin and visibleBorder)
    end
    if tile.border then
        tile.border:SetTexture(frameTex)
        tile.border:SetShown((not flatSkin) and visibleBorder)
    end
    if tile.nativeBorder and tile.nativeFlatBorder and tile.nativeFlatInner then
        tile.nativeBorder:SetTexture(frameTex)
        if style and style.id ~= "bronze" then
            tile.nativeBorder:SetVertexColor(1, 1, 1, 1)
        end
        tile.nativeBorder:SetShown(not flatSkin)
        tile.nativeFlatBorder:SetShown(flatSkin)
        tile.nativeFlatInner:SetShown(flatSkin)
    end
end

local function setBuffTileAccent(tile, r, g, b, a)
    if tile.border then tile.border:SetVertexColor(r, g, b, a or 1) end
    if tile.flatInner then tile.flatInner:SetColorTexture(r, g, b, a or 0.9) end
end

local function computeZoneGeometry(maintainCount, hasDynamic, docked, dockSpec)
    local totalW = (docked and dockSpec and dockSpec.width) or 286
    local maxSz = (docked and dockSpec and dockSpec.maxSize) or STANDALONE_SIZE
    local minSz = (docked and dockSpec and dockSpec.minSize) or 28
    local align = DB and DB.Get("hud", "zoneAlign", "towardCenter") or "towardCenter"

    if not hasDynamic then
        if maintainCount <= 0 then
            return maxSz, 4, {}, nil
        end
        if docked and toolbox.TalentSpecs and type(toolbox.TalentSpecs.ComputeZoneLayout) == "function" then
            local sz, gap, positions = toolbox.TalentSpecs.ComputeZoneLayout(
                maintainCount, maxSz, minSz, align, "left", 0, totalW)
            return sz, gap, positions, nil
        end
        local sz = (maintainCount <= 6) and STANDALONE_SIZE or math.floor((totalW - (maintainCount - 1) * 4) / maintainCount)
        local gap = (maintainCount <= 6) and 6 or 4
        local positions = {}
        for i = 1, maintainCount do positions[i] = (i - 1) * (sz + gap) end
        return sz, gap, positions, nil
    end

    -- Unified size so manual maintain slots and dynamic active flow sit seamlessly side-by-side.
    local gap = (totalW < 220 or maintainCount >= 2) and 3 or 4
    local tileSize
    if totalW < 220 then
        local targetSlots = math.max(5, maintainCount + 3)
        tileSize = math.min(maxSz, math.max(24, math.floor((totalW - (targetSlots - 1) * gap) / targetSlots)))
    elseif maintainCount <= 0 then
        tileSize = math.min(maxSz, 42)
    elseif maintainCount == 1 then
        tileSize = math.min(maxSz, 40)
    elseif maintainCount == 2 then
        tileSize = math.min(maxSz, 38)
    else
        local targetSlots = math.min(8, maintainCount + 3)
        tileSize = math.min(36, math.max(minSz, math.floor((totalW - (targetSlots - 1) * gap) / targetSlots)))
    end

    local maintainPositions = {}
    local maintainUsedW = (maintainCount > 0) and (maintainCount * tileSize + (maintainCount - 1) * gap) or 0
    local dynOffset = (maintainCount > 0) and (maintainUsedW + gap) or 0
    local availW = math.max(tileSize, totalW - dynOffset)
    local maxPerRow = math.min(MAX_DYNAMIC, math.max(1, math.floor((availW + gap) / (tileSize + gap))))

    local dynSpec
    if align == "outward" then
        for i = 1, maintainCount do
            maintainPositions[i] = (i - 1) * (tileSize + gap)
        end
        dynSpec = {
            anchorPt = "BOTTOMLEFT",
            growX = 1,
            offsetX = dynOffset,
            availW = availW,
            maxPerRow = maxPerRow,
        }
    else
        -- Default "towardCenter" (and "center"): anchor to right edge next to center orb, grow left.
        for i = 1, maintainCount do
            maintainPositions[i] = totalW - i * tileSize - (i - 1) * gap
        end
        dynSpec = {
            anchorPt = "BOTTOMRIGHT",
            growX = -1,
            offsetX = -dynOffset,
            availW = availW,
            maxPerRow = maxPerRow,
        }
    end
    return tileSize, gap, maintainPositions, dynSpec
end

-- Tier 2 fallback ONLY when native AddAuraGroup + SetAuraGroupCandidateFilters is unavailable on client.
local function ensureTier2CombatSlots(dynSpec, tileSize, gap, manualProcEntries, autoShortEnabledNow, manualExcludeSet, tileStyle)
    if Safe.inCombat() or tier2CombatReady or tier2CombatAttempted then
        if tier2CombatHost then
            local restricted = generalAurasRestricted() ~= false
            tier2CombatHost:SetAlpha(restricted and 1 or 0)
        end
        return
    end
    tier2CombatAttempted = true
    ensureAuraContainerAddon()

    local candidates = {}
    for _, id in ipairs(manualProcEntries) do
        if #candidates < dynSpec.maxPerRow then
            candidates[#candidates + 1] = {id = id, filter = "HELPFUL", isManual = true}
        end
    end
    if autoShortEnabledNow then
        local cls = Safe.playerClass() or "WARRIOR"
        local seed = SHORT_SELF_CLASS_BUFFS[cls] or {}
        local seenNames = {}
        for _, id in ipairs(seed) do
            if #candidates >= dynSpec.maxPerRow then break end
            if not manualExcludeSet[id] then
                local nm = select(1, ClassInfo.spellInfo(id))
                if nm and not seenNames[nm] then
                    local learned = (not toolbox.TalentSpecs) or toolbox.TalentSpecs.IsSpellIDLearned(id)
                    if learned then
                        seenNames[nm] = true
                        candidates[#candidates + 1] = {id = id, filter = "HELPFUL|PLAYER", isManual = false}
                    end
                end
            end
        end
    end

    if #candidates == 0 then return end
    local host = CreateFrame("Frame", nil, monitor, "DisableUntrustedLayoutScriptsTemplate")
    host:SetSize(dynSpec.availW, tileSize)
    host:SetPoint(dynSpec.anchorPt, monitor, dynSpec.anchorPt, dynSpec.offsetX, 0)
    host:EnableMouse(false)
    if type(monitor.GetFrameLevel) == "function" then host:SetFrameLevel(monitor:GetFrameLevel() + 2) end
    local created = 0
    for idx, spec in ipairs(candidates) do
        local nm = select(1, ClassInfo.spellInfo(spec.id))
        local ids = candidateIDs(spec.id, nm, nil)
        local ok = pcall(function()
            local c = CreateFrame("AuraContainer", nil, host, "CustomAuraContainerTemplate")
            local xOff = (dynSpec.growX < 0) and -((idx - 1) * (tileSize + gap)) or ((idx - 1) * (tileSize + gap))
            c:SetPoint(dynSpec.anchorPt, host, dynSpec.anchorPt, xOff, 0)
            c:AddAuraSlot("t2", spec.filter, {
                candidateFilters = {includeSpellIDs = ids},
                initializeFrame = function(frame)
                    initDynamicNativeButton(frame, spec.isManual, tileSize, tileStyle)
                end,
            })
            c:SetUnit("player")
            c:SetEnabled(true)
            tier2CombatSlots[#tier2CombatSlots + 1] = c
            created = created + 1
        end)
        if not ok then break end
    end
    if created > 0 then
        tier2CombatHost = host
        tier2CombatReady = true
        host:SetAlpha(generalAurasRestricted() ~= false and 1 or 0)
    else
        host:Hide()
    end
end

local function refreshTier2AutoTiles(dynSpec, tileSize, gap, manualProcSet, hasManualProc, autoShortSet, hasAutoShort, manualExcludeSet, tileStyle)
    if not monitor or not monitor.autoTiles then return end
    local restricted = generalAurasRestricted() ~= false
    if restricted or (not hasManualProc and not hasAutoShort)
        or not C_UnitAuras or type(C_UnitAuras.GetAuraDataByIndex) ~= "function" then
        for i = 1, #monitor.autoTiles do
            local t = monitor.autoTiles[i]
            clearTime(t)
            t.auraIndex = nil
            t.auraFilter = nil
            t:Hide()
        end
        return
    end

    local matches = {}
    for i = 1, 40 do
        if #matches >= dynSpec.maxPerRow then break end
        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
        if not ok or not Safe.readable(aura) or aura == nil then break end
        local sid = Safe.field(aura, "spellId")
        local dur = Safe.field(aura, "duration")
        local nm = Safe.field(aura, "name")
        local src = Safe.field(aura, "sourceUnit")
        local fromMe = (src == "player") or (Safe.field(aura, "isFromPlayerOrPlayerPet") == true)
        local isManualMatch = hasManualProc and Safe.validID(sid) and manualProcSet[sid] == true
        local isAutoMatch = false
        if not isManualMatch and hasAutoShort and fromMe and Safe.validID(sid) and not manualExcludeSet[sid] then
            if autoShortSet[sid] == true and not isNonCombatAura(sid, nm) then
                if (Safe.finite(dur) and dur > 0 and dur <= AUTO_MAX_DURATION) or CURATED_CHARGE_CD_BUFFS[sid] then
                    isAutoMatch = true
                end
            end
        end
        if isManualMatch or isAutoMatch then
            matches[#matches + 1] = {aura = aura, index = i, isManual = isManualMatch}
        end
    end

    for i = 1, #monitor.autoTiles do
        local tile = monitor.autoTiles[i]
        local m = matches[i]
        if m then
            local iconTex = Safe.field(m.aura, "icon")
            local stacks = Safe.field(m.aura, "applications")
            if not Safe.inCombat() then
                tile:SetSize(tileSize, tileSize)
                tile:ClearAllPoints()
                local xOff = dynSpec.offsetX + ((dynSpec.growX < 0) and -((i - 1) * (tileSize + gap)) or ((i - 1) * (tileSize + gap)))
                tile:SetPoint(dynSpec.anchorPt, monitor, dynSpec.anchorPt, xOff, 0)
            end
            tile.auraIndex = m.index
            tile.auraFilter = "HELPFUL"
            tile.icon:SetTexture(iconTex or "Interface\\Icons\\INV_Misc_QuestionMark")
            tile.icon:SetDesaturated(false)
            tile.icon:SetAlpha(1)
            tile.icon:Show()
            applyBuffTileSkin(tile, tileStyle, true)
            if m.isManual then
                setBuffTileAccent(tile, 1.0, 0.86, 0.30, 1)
            elseif tile.buttonStyleID and tile.buttonStyleID ~= "bronze" and not tile.flatSkin then
                setBuffTileAccent(tile, 1, 1, 1, 1)
            else
                setBuffTileAccent(tile, 0.95, 0.84, 0.56, 1)
            end
            tile.status:SetText(Safe.finite(stacks) and stacks >= 1 and tostring(stacks) or "")
            tile.status:SetTextColor(1, 1, 1)
            showTime(tile, m.aura)
            tile:Show()
        else
            clearTime(tile)
            tile.auraIndex = nil
            tile.auraFilter = nil
            tile:Hide()
        end
    end
end

local function syncAllMissingLabels()
    if not monitor or not monitor.tiles then return end
    for i = 1, #monitor.tiles do
        local tile = monitor.tiles[i]
        if tile:IsShown() and tile.wantMissingCue then
            syncMissingLabel(tile)
        end
    end
end

local function refresh()
    if not monitor then return end
    local list = watchData(false)
    local hudMode = DB and DB.GetHUDMode() or "fullBronze"
    local zone1On = (not DB) or (DB.Get("hud", "zone1Enabled", true) ~= false)
    if not zone1On or hudMode == "rotationOnly" or hudMode == "off" then
        monitor:Hide()
        return
    end
    monitor:Show()

    local isEnabled = zone1On
    local always = not list or list.displayMode ~= "missing"
    local docked = isDockedToBronze(list)
    local dockSpec = docked and getDockSpec() or nil
    local rawStyle = DB and DB.Get("hud", "buttonStyle", "auto") or "auto"
    local tileStyle = (dockSpec and dockSpec.buttonStyle)
        or (toolbox.Theme and type(toolbox.Theme.ResolveButtonStyle) == "function"
            and toolbox.Theme.ResolveButtonStyle(rawStyle, "fullBronze"))
        or false
    currentDynamicStyle = tileStyle

    -- Learn any newly observed <=30s or >30s self-cast buffs while out of combat.
    if isEnabled and autoSelfShortEnabled() and generalAurasRestricted() == false then
        learnSelfBuffsOOC()
    end

    -- Partition manual watchlist into "maintain" (persistent slots with "补" cue)
    -- and "proc" (dynamic popup slots, supporting any caster including external buffs!).
    local maintainList = {}
    local manualProcEntries = {}
    local manualProcSet = {}
    local manualExcludeSet = {}

    if isEnabled then
        for _, id in ipairs(list or {}) do
            local name = select(1, ClassInfo.spellInfo(id))
            local fam = candidateIDs(id, name, nil)
            for sid in pairs(fam) do manualExcludeSet[sid] = true end
            if kindOf(list, id) == "proc" then
                manualProcEntries[#manualProcEntries + 1] = id
                for sid in pairs(fam) do manualProcSet[sid] = true end
            else
                maintainList[#maintainList + 1] = id
            end
        end
    end

    local hasManualProc = isEnabled and next(manualProcSet) ~= nil
    local autoOn = isEnabled and autoSelfShortEnabled()
    local manualSig = sortedIDSignature(manualExcludeSet)
    local autoShortSet = autoOn and buildAutoShortSelfSet(manualExcludeSet, manualSig) or nil
    local hasAutoShort = autoOn and autoShortSet ~= nil and next(autoShortSet) ~= nil
    local hasDynamic = hasManualProc or hasAutoShort

    -- Determine which maintain tiles are visible before computing layout.
    local visibleMaintain = {}
    for _, id in ipairs(maintainList) do
        local name, icon = ClassInfo.spellInfo(id)
        local state, aura
        if name then state, aura = auraPresent(id, name) end
        if always or state == false then
            visibleMaintain[#visibleMaintain + 1] = {id = id, name = name, icon = icon, state = state, aura = aura}
        end
    end

    local tileSize, gap, maintainPositions, dynSpec = computeZoneGeometry(#visibleMaintain, hasDynamic, docked, dockSpec)
    local anyMissingCue = false

    -- Render Part A: Manual "maintain" tiles
    for i = 1, #visibleMaintain do
        local item = visibleMaintain[i]
        local tile = monitor.tiles[i]
        tile.spellID = item.id
        if not Safe.inCombat() then
            tile:SetSize(tileSize, tileSize)
            tile:ClearAllPoints()
            tile:SetPoint("BOTTOMLEFT", monitor, "BOTTOMLEFT", maintainPositions[i] or 0, 0)
        end
        local native = always and nativeSlot(tile, item.id, item.name, item.aura, "maintain")
        if native then
            if not Safe.inCombat() then
                tile.nativeHost:Show()
                clearTime(tile)
                tile.icon:Show()
                tile:EnableMouse(true)
                tile.icon:SetTexture(item.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
                tile.icon:SetDesaturated(true)
                tile.icon:SetAlpha(0.78)
                applyBuffTileSkin(tile, tileStyle, true)
                setBuffTileAccent(tile, 0.95, 0.34, 0.22, 0.92)
                tile.status:SetText("")
                tile.wantMissingCue = true
                tile.missingLabel:SetText("补")
                tile.missingLabel:SetTextColor(1, 0.38, 0.24)
                syncMissingLabel(tile, item.state == true)
                tile:Show()
            else
                syncMissingLabel(tile, item.state == true)
            end
            anyMissingCue = true
        else
            if tile.nativeHost and not Safe.inCombat() then tile.nativeHost:Hide() end
            clearTime(tile)
            tile.icon:Show()
            tile:EnableMouse(true)
            tile.icon:SetTexture(item.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            applyBuffTileSkin(tile, tileStyle, true)
            if item.state == false then
                tile.icon:SetDesaturated(true)
                tile.icon:SetAlpha(0.78)
                setBuffTileAccent(tile, 1, 0.25, 0.16, 1)
                tile.status:SetText("")
                tile.wantMissingCue = true
                tile.missingLabel:SetText("补")
                tile.missingLabel:SetTextColor(1, 0.38, 0.24)
                syncMissingLabel(tile, false)
                anyMissingCue = true
            elseif item.state == true then
                tile.icon:SetDesaturated(false)
                tile.icon:SetAlpha(1)
                if tile.buttonStyleID and tile.buttonStyleID ~= "bronze" and not tile.flatSkin then
                    setBuffTileAccent(tile, 1, 1, 1, 1)
                else
                    setBuffTileAccent(tile, 0.88, 0.78, 0.56, 1)
                end
                local stacks = Safe.field(item.aura, "applications")
                tile.status:SetText(Safe.finite(stacks) and stacks >= 1 and tostring(stacks) or "")
                tile.status:SetTextColor(1, 1, 1)
                tile.wantMissingCue = false
                tile.missingLabel:SetText("")
                syncMissingLabel(tile, true)
                if always then showTime(tile, item.aura) end
            else
                tile.icon:SetDesaturated(false)
                tile.icon:SetAlpha(1)
                setBuffTileAccent(tile, 0.55, 0.55, 0.55, 1)
                tile.status:SetText("")
                tile.wantMissingCue = false
                tile.missingLabel:SetText("?")
                tile.missingLabel:SetTextColor(0.85, 0.85, 0.85)
                if tile.missingBg then tile.missingBg:Hide() end
                tile.missingLabel:Show()
            end
            tile:Show()
        end
    end

    for index = #visibleMaintain + 1, #monitor.tiles do
        local tile = monitor.tiles[index]
        clearTime(tile)
        if tile.nativeHost and not Safe.inCombat() then tile.nativeHost:Hide() end
        tile.wantMissingCue = false
        tile.spellID = nil
        if tile.missingBg then tile.missingBg:Hide() end
        if tile.missingLabel then tile.missingLabel:SetText(""); tile.missingLabel:Hide() end
        tile:Hide()
    end

    -- Event-driven missing label sync (ZERO idle OnUpdate!)
    syncAllMissingLabels()

    -- Render Part B: Dynamic Active Flow (Manual Procs/Externals + Auto <=30s Self Class Buffs)
    if hasDynamic and dynSpec then
        local tier1OK = ensureDynamicNativeContainer(
            dynSpec.anchorPt, dynSpec.growX, dynSpec.offsetX, dynSpec.availW, tileSize, gap, dynSpec.maxPerRow,
            manualProcSet, hasManualProc, autoShortSet, hasAutoShort)
        if tier1OK then
            -- Keep Tier 2 fallback tiles completely hidden while Tier 1 native FlowLayout is active
            if monitor.autoTiles then
                for i = 1, #monitor.autoTiles do
                    clearTime(monitor.autoTiles[i])
                    monitor.autoTiles[i]:Hide()
                end
            end
        else
            -- Tier 2 fallback: OOC exact <=30s scanner + in-combat pre-mounted AddAuraSlots
            ensureTier2CombatSlots(dynSpec, tileSize, gap, manualProcEntries, hasAutoShort, manualExcludeSet, tileStyle)
            refreshTier2AutoTiles(dynSpec, tileSize, gap, manualProcSet, hasManualProc, autoShortSet, hasAutoShort, manualExcludeSet, tileStyle)
        end
    else
        if dynamicHost and not Safe.inCombat() then
            if dynamicContainer then pcall(dynamicContainer.SetEnabled, dynamicContainer, false) end
            dynamicHost:Hide()
        end
        if tier2CombatHost then tier2CombatHost:SetAlpha(0) end
        if monitor.autoTiles then
            for i = 1, #monitor.autoTiles do
                clearTime(monitor.autoTiles[i])
                monitor.autoTiles[i]:Hide()
            end
        end
    end

    if monitor.handle then
        if unlocked and isEnabled then monitor.handle:Show() else monitor.handle:Hide() end
    end
end

local function finishDrag()
    if not monitor then return end
    monitor:StopMovingOrSizing()
    dragging = false
    local x, y = monitor:GetCenter()
    local px, py = UIParent:GetCenter()
    local s = Safe.call(monitor.GetScale, monitor)
    if not Safe.finite(s) or s <= 0 then s = 1 end
    if Safe.finite(x) and Safe.finite(y) and Safe.finite(px) and Safe.finite(py) then
        local dx = x * s - px
        if LayoutEdit and type(LayoutEdit.SnapCenterX) == "function" then
            dx = LayoutEdit.SnapCenterX(dx, 10)
        end
        local list = watchData(true)
        if list then list.x, list.y = dx, y * s - py end
        applyAnchor()
    end
end

local function createBuffTile(parent, isAutoFallback)
    local tile = CreateFrame("Frame", nil, parent)
    tile:SetSize(STANDALONE_SIZE, STANDALONE_SIZE)
    tile:EnableMouse(true)
    if type(tile.SetMouseClickEnabled) == "function" then tile:SetMouseClickEnabled(false) end
    if isAutoFallback then
        tile:SetScript("OnEnter", Safe.wrapScript("BuffMonitor.AutoTileEnter", function(self)
            if not self.auraIndex or not self.icon:IsShown() then return end
            Safe.setUnitAuraTooltip(self, "player", self.auraIndex, self.auraFilter or "HELPFUL", "ANCHOR_TOP")
        end))
    else
        tile:SetScript("OnEnter", Safe.wrapScript("BuffMonitor.TileEnter", function(self)
            if not self.spellID or not self.icon:IsShown() then return end
            Safe.setSpellTooltip(self, self.spellID, "ANCHOR_TOP")
        end))
    end
    tile:SetScript("OnLeave", function(self)
        Safe.hideTooltipIfOwned(self)
    end)
    local flatBorder = tile:CreateTexture(nil, "BACKGROUND", nil, 1)
    flatBorder:SetAllPoints()
    flatBorder:SetColorTexture(0.02, 0.02, 0.02, 0.96)
    flatBorder:Hide()
    local flatInner = tile:CreateTexture(nil, "BACKGROUND", nil, 2)
    flatInner:SetPoint("TOPLEFT", 1, -1); flatInner:SetPoint("BOTTOMRIGHT", -1, 1)
    flatInner:SetColorTexture(0.95, 0.34, 0.22, 0.92)
    flatInner:Hide()
    local icon = tile:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 2, -2); icon:SetPoint("BOTTOMRIGHT", -2, 2)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local border = tile:CreateTexture(nil, "OVERLAY")
    border:SetAllPoints(); border:SetTexture(MEDIA .. "SlotFrame.tga")
    local status = tile:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    status:SetPoint("BOTTOMRIGHT", -2, 2)
    status:SetShadowColor(0, 0, 0, 1); status:SetShadowOffset(1, -1)
    local missingBg = tile:CreateTexture(nil, "BACKGROUND")
    missingBg:SetPoint("BOTTOMLEFT", tile, "TOPLEFT", 0, 1)
    missingBg:SetPoint("BOTTOMRIGHT", tile, "TOPRIGHT", 0, 1)
    missingBg:SetHeight(16)
    missingBg:SetColorTexture(0.14, 0.05, 0.04, 0.90)
    missingBg:Hide()
    local missingLabel = tile:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    missingLabel:SetPoint("CENTER", missingBg, "CENTER", 0, 0)
    missingLabel:SetShadowColor(0, 0, 0, 1); missingLabel:SetShadowOffset(1, -1)
    missingLabel:Hide()
    local time = tile:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    time:SetPoint("BOTTOM", tile, "TOP", 0, 2)
    time:SetShadowColor(0, 0, 0, 1); time:SetShadowOffset(1, -1)
    tile.icon, tile.border, tile.flatBorder, tile.flatInner = icon, border, flatBorder, flatInner
    tile.status, tile.missingBg, tile.missingLabel, tile.time = status, missingBg, missingLabel, time
    local ok, cd = pcall(CreateFrame, "Cooldown", nil, tile, "CooldownFrameTemplate")
    if ok and cd then
        cd:SetAllPoints(icon); cd:EnableMouse(false)
        if type(cd.SetDrawSwipe) == "function" then cd:SetDrawSwipe(false) end
        if type(cd.SetDrawEdge) == "function" then cd:SetDrawEdge(false) end
        if type(cd.SetHideCountdownNumbers) == "function" then cd:SetHideCountdownNumbers(false) end
        cd:Hide(); tile.cooldown = cd
    end
    tile:Hide()
    return tile
end

local function ensureMonitor()
    if monitor then return true end
    if not characterKey() then return false end
    local frame = CreateFrame("Frame", "TigerHUDBuffMonitor", UIParent)
    frame:SetSize(286, STANDALONE_SIZE)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(false)

    local handle = CreateFrame("Frame", nil, frame)
    handle:SetAllPoints()
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    if type(frame.GetFrameLevel) == "function" then
        handle:SetFrameLevel(frame:GetFrameLevel() + 10)
    end
    local hbg = handle:CreateTexture(nil, "BACKGROUND")
    hbg:SetAllPoints()
    hbg:SetColorTexture(0.14, 0.10, 0.06, 0.82)
    local hlabel = handle:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hlabel:SetPoint("CENTER")
    hlabel:SetText("自身增益（拖移 / 右键复位）")
    handle:SetScript("OnDragStart", function()
        if not Safe.inCombat() and unlocked then frame:StartMoving(); dragging = true end
    end)
    handle:SetScript("OnDragStop", function()
        if dragging then finishDrag() end
    end)
    handle:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" and unlocked and not Safe.inCombat() then
            toolbox.resetBuffMonitorPosition()
        end
    end)
    handle:Hide()
    frame.handle = handle

    frame.tiles = {}
    for index = 1, MAX_WATCH do
        frame.tiles[index] = createBuffTile(frame, false)
    end
    frame.autoTiles = {}
    for index = 1, MAX_DYNAMIC do
        frame.autoTiles[index] = createBuffTile(frame, true)
    end
    monitor = frame
    applyAnchor()
    refresh()
    return true
end

-- === Public API ===

function toolbox.getBuffMonitorEnabled()
    if DB then
        return DB.Get("hud", "zone1Enabled", true) ~= false
    end
    local list, err = watchData(false)
    if not list then return nil, err end
    return list.enabled ~= false
end

function toolbox.setBuffMonitorEnabled(value)
    if Safe.inCombat() then return false, "战斗中无法调整" end
    if type(value) ~= "boolean" then return false, "设置无效" end
    local list = watchData(true)
    if type(list) == "table" then list.enabled = value end
    if DB and DB.Get("hud", "zone1Enabled", true) ~= value then
        DB.Set("hud", "zone1Enabled", value)
    end
    ensureMonitor()
    refresh()
    Events.Emit("BUFF_MONITOR_CHANGED")
    return true
end

function toolbox.getAutoSelfShortBuffsEnabled()
    return autoSelfShortEnabled()
end

function toolbox.setAutoSelfShortBuffsEnabled(value)
    if Safe.inCombat() then return false, "战斗中无法调整增益设置" end
    if type(value) ~= "boolean" then return false, "设置无效" end
    DB.Set("hud", "buffAutoSelfShort", value)
    autoSetDirty = true
    ensureMonitor()
    refresh()
    Events.Emit("BUFF_MONITOR_CHANGED")
    return true
end

function toolbox.getBuffDisplayMode()
    local list, err = watchData(false)
    if not list then return nil, err end
    return list.displayMode == "missing" and "missing" or "always"
end

function toolbox.setBuffDisplayMode(mode)
    if mode ~= "missing" and mode ~= "always" then return false, "设置无效" end
    local list, err = watchData(true)
    if not list then return false, err end
    list.displayMode = mode
    ensureMonitor()
    refresh()
    Events.Emit("BUFF_MONITOR_CHANGED")
    return true
end

function toolbox.getBuffWatchList()
    local list, err = watchData(false)
    if not list then return nil, err end
    local result = {}
    for i, id in ipairs(list) do result[i] = id end
    return result
end

function toolbox.getBuffWatchKind(id)
    local list = watchData(false)
    return kindOf(list, id)
end

function toolbox.addBuffWatchWithKind(id, kind)
    if Safe.inCombat() then return false, "战斗中无法修改增益列表" end
    if not Safe.validID(id) then return false, "法术 ID 无效" end
    if not ClassInfo.spellInfo(id) then return false, "未找到法术，请确认 ID" end
    local list, err = watchData(true)
    if not list then return false, err end
    if type(list.kinds) ~= "table" then list.kinds = {} end
    local resolvedKind = (kind == "proc" or kind == "maintain") and kind or defaultKindForSpell(id)
    for _, existing in ipairs(list) do
        if existing == id then
            if kind == "proc" or kind == "maintain" then list.kinds[id] = kind end
            autoSetDirty = true
            refresh()
            Events.Emit("BUFF_MONITOR_CHANGED")
            return false, "已添加"
        end
    end
    if #list >= MAX_WATCH then return false, "最多手动监控 " .. MAX_WATCH .. " 个增益" end
    list[#list + 1] = id
    list.kinds[id] = resolvedKind
    autoSetDirty = true
    ensureMonitor()
    refresh()
    Events.Emit("BUFF_MONITOR_CHANGED")
    return true
end

function toolbox.addBuffWatch(id)
    return toolbox.addBuffWatchWithKind(id, nil)
end

function toolbox.removeBuffWatch(id)
    if Safe.inCombat() then return false, "战斗中无法修改增益列表" end
    if not Safe.validID(id) then return false, "法术 ID 无效" end
    local list, err = watchData(false)
    if not list then return false, err end
    for index, existing in ipairs(list) do
        if existing == id then
            table.remove(list, index)
            if type(list.kinds) == "table" then list.kinds[id] = nil end
            autoSetDirty = true
            refresh()
            Events.Emit("BUFF_MONITOR_CHANGED")
            return true
        end
    end
    return false, "未找到监控项"
end

function toolbox.setBuffWatchSlot(index, id)
    if Safe.inCombat() then return false, "战斗中无法修改增益列表" end
    if not Safe.finite(index) or index ~= math.floor(index) or index < 1 or index > MAX_WATCH then
        return false, "槽位无效"
    end
    local list, err = watchData(true)
    if not list then return false, err end
    if type(list.kinds) ~= "table" then list.kinds = {} end
    if id == nil then
        if index <= #list then
            local oldID = list[index]
            table.remove(list, index)
            if oldID then list.kinds[oldID] = nil end
        end
        autoSetDirty = true
        ensureMonitor()
        refresh()
        Events.Emit("BUFF_MONITOR_CHANGED")
        return true
    end
    if not Safe.validID(id) or not ClassInfo.spellInfo(id) then return false, "法术 ID 无效" end
    local existingKind = list.kinds[id]
    for i, existing in ipairs(list) do
        if existing == id then
            if i == index then return true end
            table.remove(list, i)
            if i < index then index = index - 1 end
            break
        end
    end
    if index <= #list then
        local oldID = list[index]
        if oldID then list.kinds[oldID] = nil end
        list[index] = id
        list.kinds[id] = existingKind or defaultKindForSpell(id)
    else
        if #list >= MAX_WATCH then return false, "最多手动监控 " .. MAX_WATCH .. " 个增益" end
        list[#list + 1] = id
        list.kinds[id] = existingKind or defaultKindForSpell(id)
    end
    autoSetDirty = true
    ensureMonitor()
    refresh()
    Events.Emit("BUFF_MONITOR_CHANGED")
    return true
end

function toolbox.swapBuffWatchSlots(fromIdx, toIdx)
    if Safe.inCombat() then return false, "战斗中无法修改增益列表" end
    if not Safe.finite(fromIdx) or fromIdx ~= math.floor(fromIdx) or fromIdx < 1 or fromIdx > MAX_WATCH
        or not Safe.finite(toIdx) or toIdx ~= math.floor(toIdx) or toIdx < 1 or toIdx > MAX_WATCH then
        return false, "槽位无效"
    end
    if fromIdx == toIdx then return true end
    local list, err = watchData(true)
    if not list then return false, err end
    if fromIdx > #list then return false, "源槽位为空" end
    if toIdx <= #list then
        list[fromIdx], list[toIdx] = list[toIdx], list[fromIdx]
    else
        local moved = table.remove(list, fromIdx)
        list[#list + 1] = moved
    end
    ensureMonitor()
    refresh()
    Events.Emit("BUFF_MONITOR_CHANGED")
    return true
end

function toolbox.toggleBuffWatchKind(id)
    if Safe.inCombat() then return false, "战斗中无法修改增益类型" end
    if not Safe.validID(id) then return false, "法术 ID 无效" end
    local list, err = watchData(true)
    if not list then return false, err end
    if type(list.kinds) ~= "table" then list.kinds = {} end
    local nextKind = (kindOf(list, id) == "proc") and "maintain" or "proc"
    list.kinds[id] = nextKind
    autoSetDirty = true
    ensureMonitor()
    refresh()
    Events.Emit("BUFF_MONITOR_CHANGED")
    return true, nextKind == "proc" and "已切换为「触发弹窗」模式" or "已切换为「常驻缺失提醒(补)」模式"
end

function toolbox.setBuffWatchFromPreset(entries, preserveExisting)
    if Safe.inCombat() then return false, "战斗中无法调整" end
    local list, err = watchData(true)
    if not list then return false, err end
    if type(list.kinds) ~= "table" then list.kinds = {} end
    local seen = {}
    if not preserveExisting then
        for i = #list, 1, -1 do list[i] = nil end
        list.kinds = {}
    else
        for _, id in ipairs(list) do seen[id] = true end
    end
    for _, entry in ipairs(entries or {}) do
        local id = type(entry) == "table" and entry.id or entry
        local kind = type(entry) == "table" and entry.kind or nil
        if Safe.validID(id) and not seen[id] and #list < MAX_WATCH then
            seen[id] = true
            list[#list + 1] = id
            list.kinds[id] = (kind == "proc" or kind == "maintain") and kind or defaultKindForSpell(id)
        end
    end
    autoSetDirty = true
    ensureMonitor()
    applyAnchor()
    refresh()
    Events.Emit("BUFF_MONITOR_CHANGED")
    return true
end

function toolbox.setBuffMonitorUnlocked(value)
    if Safe.inCombat() then return false, "战斗中无法移动增益监控" end
    if type(value) ~= "boolean" then return false, "设置无效" end
    ensureMonitor()
    if not value and dragging then finishDrag() end
    unlocked = value
    refresh()
    return true
end

function toolbox.resetBuffMonitorPosition()
    if Safe.inCombat() then return false, "战斗中无法复位" end
    local list = watchData(false)
    if type(list) == "table" then list.x, list.y = nil, nil end
    applyAnchor()
    refresh()
    return true
end

function toolbox.attachBuffMonitor(hud)
    attachedHUD = hud
    if not ensureMonitor() then return false end
    applyAnchor()
    if hud and type(hud.HookScript) == "function" and not hud.tftBuffMonitorHooked then
        hud.tftBuffMonitorHooked = true
        pcall(hud.HookScript, hud, "OnShow", function()
            Events.RunOutOfCombat("BuffMonitor.Anchor", function() applyAnchor(); refresh() end)
        end)
        pcall(hud.HookScript, hud, "OnHide", function()
            Events.RunOutOfCombat("BuffMonitor.Anchor", function() applyAnchor(); refresh() end)
        end)
    end
    refresh()
    return true
end

function toolbox.refreshBuffMonitorLayout()
    Events.RunOutOfCombat("BuffMonitor.Relayout", function()
        applyAnchor()
        refresh()
    end)
end

function toolbox.getBuffMonitorDiagnostics()
    local list = watchData(false)
    return {
        enabled = toolbox.getBuffMonitorEnabled() == true,
        autoSelfShort = autoSelfShortEnabled(),
        manualCount = type(list) == "table" and #list or 0,
        autoCandidateCount = cachedAutoShortCount or 0,
        nativeDynamicTier = dynamicNativeReady and "tier1_AddAuraGroup" or (tier2CombatReady and "tier2_FallbackSlots" or "ooc_Fallback"),
    }
end

-- Legacy aliases so any external caller keeps working seamlessly.
toolbox.getShamanBuffDisplayMode = toolbox.getBuffDisplayMode
toolbox.setShamanBuffDisplayMode = toolbox.setBuffDisplayMode
toolbox.getShamanBuffWatchList   = toolbox.getBuffWatchList
toolbox.addShamanBuffWatch       = toolbox.addBuffWatch
toolbox.removeShamanBuffWatch    = toolbox.removeBuffWatch
toolbox.attachShamanBuffMonitor  = toolbox.attachBuffMonitor

LayoutEdit.Register("buffMonitor", {
    title = "自身增益栏",
    isEnabled = function()
        local mode = DB and DB.GetHUDMode() or "fullBronze"
        if mode == "rotationOnly" or mode == "off" then return false end
        return toolbox.getBuffMonitorEnabled() == true
    end,
    isUnlocked = function() return unlocked end,
    setUnlocked = toolbox.setBuffMonitorUnlocked,
    reset = toolbox.resetBuffMonitorPosition,
})

local function onAuraEvent(event, arg1, _, arg3)
    if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
        classBookCache = nil
        autoSetDirty = true
        ensureMonitor()
        applyAnchor()
        refresh()
        return
    end
    if event == "SPELLS_CHANGED" or event == "PLAYER_TALENT_UPDATE"
        or event == "TRAIT_CONFIG_UPDATED" or event == "ACTIVE_COMBAT_CONFIG_CHANGED" then
        classBookCache = nil
        autoSetDirty = true
        refresh()
        return
    end
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        if Safe.readable(arg1) and arg1 == "player" then
            local sid = Safe.readable(arg3) and arg3 or nil
            if Safe.validID(sid) then
                local cb = getClassSpellBookInfo()
                if cb.allIDs[sid] or SHORT_CLASS_LOOKUP[sid] then
                    lastClassCastAt = Safe.call(GetTime) or lastClassCastAt
                end
            end
        end
        return
    end
    if event == "PLAYER_REGEN_DISABLED" then
        if dragging then pcall(finishDrag) end
        if unlocked then
            unlocked = false
            if monitor and monitor.handle then monitor.handle:Hide() end
        end
        if tier2CombatHost then tier2CombatHost:SetAlpha(1) end
        refresh()
        return
    end
    if event == "PLAYER_REGEN_ENABLED" then
        if tier2CombatHost then tier2CombatHost:SetAlpha(0) end
        refresh()
        return
    end
    if event == "UNIT_AURA" and (not Safe.readable(arg1) or arg1 ~= "player") then return end
    refresh()
    syncAllMissingLabels()
end

for _, ev in ipairs({
    "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD",
    "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED",
    "SPELLS_CHANGED", "PLAYER_TALENT_UPDATE",
    "TRAIT_CONFIG_UPDATED", "ACTIVE_COMBAT_CONFIG_CHANGED",
}) do
    Events.RegisterEvent("BuffMonitor", ev, onAuraEvent)
end
Events.RegisterUnitEvent("BuffMonitor", "UNIT_AURA", "player", onAuraEvent)
Events.RegisterUnitEvent("BuffMonitor", "UNIT_SPELLCAST_SUCCEEDED", "player", onAuraEvent)

Events.On("BuffMonitor", "SETTINGS_CHANGED", function(section)
    if section == "hud" then
        autoSetDirty = true
        toolbox.refreshBuffMonitorLayout()
    end
end)
Events.On("BuffMonitor", "PROFILE_CHANGED", function()
    autoSetDirty = true
    toolbox.refreshBuffMonitorLayout()
end)

toolbox.Module.Register("auras.buffMonitor", {
    domain = "auras",
    title = "自身增益监控",
    isEnabled = function() return toolbox.getBuffMonitorEnabled and toolbox.getBuffMonitorEnabled() == true end,
    GetDiagnostics = toolbox.getBuffMonitorDiagnostics,
})

function toolbox.syncBuffMonitorVisuals(scale, alpha)
    if not monitor then return end
    if unlocked then
        monitor:SetAlpha(1)
    elseif Safe.finite(alpha) then
        monitor:SetAlpha(alpha)
    end
    if Safe.finite(scale) and not Safe.inCombat() then
        local cur = Safe.call(monitor.GetScale, monitor)
        if not Safe.finite(cur) or math.abs(cur - scale) > 0.001 then
            applyAnchor()
        end
    end
end
