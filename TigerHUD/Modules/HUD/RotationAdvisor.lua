-- Built-in Combat Rotation Advisor & Next-Spell Molten-Gold Highlight Engine.
-- 100% Interface 16001 (WoW Forever 1.60.1) compliant: ZERO COMBAT_LOG_EVENT_UNFILTERED,
-- full Secret-Value resilience via 4-tier hybrid signals:
--   Tier 0: C_AssistedCombat.GetNextCastSpell (when available & source == "auto")
--   Tier 1: Native SPELL_ACTIVATION_OVERLAY_GLOW + C_Spell.IsSpellUsable + IsSpellInRange
--   Tier 2: Self-Cast Shadow Ledger (UNIT_SPELLCAST_SUCCEEDED + PLAYER_TARGET_CHANGED)
--           with automatic OOC / non-secret reconciliation against real CDs & auras
--   Tier 3: Forever 1.60.1 9-Class x 27-Spec ST/AOE Priority Rules (learned-only filtered)
local _, TigerHUD = ...
local Safe = TigerHUD.Safe
local Events = TigerHUD.Events
local DB = TigerHUD.DB
local ClassInfo = TigerHUD.ClassInfo
local TalentSpecs = TigerHUD.TalentSpecs

local RotationAdvisor = {}
TigerHUD.RotationAdvisor = RotationAdvisor

local MEDIA = TigerHUD.Media.BRONZE_DIR

-- Rule constructor:
--   when: "opener" | "reactive" | "proc" | "selfBuffMissing" | "debuffMissing" | "debuffStacks" | "cdReady" | "filler"
--   mode: "both" | "st" | "aoe"
local function R(id, zh, en, when, opts)
    opts = opts or {}
    return {
        id = id,
        zh = zh,
        en = en,
        when = when,
        mode = opts.mode or "both",
        cd = opts.cd or 0,
        dur = opts.dur or 0,
        refresh = opts.refresh or 3,
        maxStacks = opts.maxStacks or 1,
        requireID = opts.requireID,
        anyOf = opts.anyOf,
    }
end

local PALADIN_SEALS = {20375, 21084, 20423, 20165, 20166, 20164}
local SHAMAN_SHIELDS = {408510, 324}

-- === Complete Forever 1.60.1 9-Class x 27-Spec Action Priority Lists ===
-- Primary authoritative source: github.com/wowsims/forever @ commit 97ea16a7 (2026-12-07)
-- All 22 DPS/Tank specs are directly aligned to official WoWSims Forever APLs;
-- 5 pure healer specs (no DPS sim in WoWSims) are explicitly labeled as DungeonsForeverClass 1.60.1 solo/off-DPS.
-- Audit & re-sync script: tools/audit_wowsims_apls.py
RotationAdvisor.WOWSIMS_COMMIT = "97ea16a7"
RotationAdvisor.SOURCES = {
    ["WARRIOR:arms"]         = "wowsims/forever@97ea16a7 (warrior/dps/apls/arms.apl.json)",
    ["WARRIOR:fury"]         = "wowsims/forever@97ea16a7 (warrior/dps/apls/fury.apl.json)",
    ["WARRIOR:protection"]   = "wowsims/forever@97ea16a7 (warrior/protection/apls/default.apl.json)",
    ["PALADIN:protection"]   = "wowsims/forever@97ea16a7 (paladin/protection/apls/default.apl.siml)",
    ["PALADIN:retribution"]  = "wowsims/forever@97ea16a7 (paladin/retribution/apls/default.apl.siml)",
    ["PALADIN:holy"]         = "DungeonsForeverClass 1.60.1 (solo/off-DPS; WoWSims无治疗输出模拟)",
    ["HUNTER:beastmastery"]  = "wowsims/forever@97ea16a7 (hunter/dps/apls/turret_hawk.apl.siml)",
    ["HUNTER:marksmanship"]  = "wowsims/forever@97ea16a7 (hunter/dps/apls/turret.apl.siml)",
    ["HUNTER:survival"]      = "wowsims/forever@97ea16a7 (hunter/dps/apls/melee.apl.siml)",
    ["ROGUE:assassination"]  = "wowsims/forever@97ea16a7 (rogue/dps/apls/default.apl.json)",
    ["ROGUE:combat"]         = "wowsims/forever@97ea16a7 (rogue/dps/apls/default.apl.json)",
    ["ROGUE:subtlety"]       = "wowsims/forever@97ea16a7 (rogue/dps/apls/default.apl.json)",
    ["PRIEST:shadow"]        = "wowsims/forever@97ea16a7 (priest/dps/defaults.siml)",
    ["PRIEST:discipline"]    = "DungeonsForeverClass 1.60.1 (solo/off-DPS; WoWSims无治疗输出模拟)",
    ["PRIEST:holy"]          = "DungeonsForeverClass 1.60.1 (solo/off-DPS; WoWSims无治疗输出模拟)",
    ["SHAMAN:elemental"]     = "wowsims/forever@97ea16a7 (shaman/elemental/defaults.siml)",
    ["SHAMAN:enhancement"]   = "wowsims/forever@97ea16a7 (shaman/enhancement/builds/default.build.json)",
    ["SHAMAN:restoration"]   = "DungeonsForeverClass 1.60.1 (solo/off-DPS; WoWSims无治疗输出模拟)",
    ["MAGE:arcane"]          = "wowsims/forever@97ea16a7 (mage/dps/apls/arcane.apl.json)",
    ["MAGE:fire"]            = "wowsims/forever@97ea16a7 (mage/dps/apls/deepFire.apl.json)",
    ["MAGE:frost"]           = "wowsims/forever@97ea16a7 (mage/dps/apls/frost.apl.json)",
    ["WARLOCK:affliction"]   = "wowsims/forever@97ea16a7 (warlock/dps/builds/aff_wrack.build.json)",
    ["WARLOCK:demonology"]   = "wowsims/forever@97ea16a7 (warlock/dps/builds/demo_fire_brand.build.json)",
    ["WARLOCK:destruction"]  = "wowsims/forever@97ea16a7 (warlock/dps/builds/destro.build.json)",
    ["DRUID:balance"]        = "wowsims/forever@97ea16a7 (druid/balance/defaults.siml)",
    ["DRUID:feral"]          = "wowsims/forever@97ea16a7 (druid/feralcat + feralbear adaptive.apl.siml)",
    ["DRUID:restoration"]    = "DungeonsForeverClass 1.60.1 (solo/off-DPS; WoWSims无治疗输出模拟)",
}

RotationAdvisor.ROTATIONS = {
    WARRIOR = {
        -- Source: wowsims/forever@97ea16a7 ui/specs/warrior/protection/apls/default.apl.json
        protection = {
            R(6673,   "战斗怒吼", "Battle Shout",       "selfBuffMissing", {dur = 180, refresh = 10}),
            R(100,    "冲锋",     "Charge",             "opener",          {cd = 15}),
            R(402927, "乘胜追击", "Victory Rush",       "reactive",        {cd = 0}),
            R(2565,   "盾牌格挡", "Shield Block",       "cdReady",         {cd = 5, dur = 5}),
            R(12292,  "横扫攻击", "Sweeping Strikes",   "cdReady",         {mode = "aoe", cd = 30}),
            R(6343,   "雷霆一击", "Thunder Clap",       "cdReady",         {mode = "aoe", cd = 4, dur = 30}),
            R(5308,   "斩杀",     "Execute",            "reactive",        {mode = "st"}),
            R(6572,   "复仇",     "Revenge",            "reactive",        {cd = 5}),
            R(23922,  "盾牌猛击", "Shield Slam",        "cdReady",         {cd = 6}),
            R(6343,   "雷霆一击", "Thunder Clap",       "debuffMissing",   {mode = "st", cd = 4, dur = 30, refresh = 4}),
            R(7386,   "破甲攻击", "Sunder Armor",       "debuffStacks",    {mode = "st", dur = 30, refresh = 6, maxStacks = 5}),
            R(1160,   "挫志怒吼", "Demoralizing Shout", "debuffMissing",   {dur = 45, refresh = 5}),
            R(772,    "撕裂",     "Rend",               "debuffMissing",   {dur = 15, refresh = 2}),
            R(845,    "顺劈斩",   "Cleave",             "filler",          {mode = "aoe"}),
            R(78,     "英勇打击", "Heroic Strike",      "filler",          {mode = "st"}),
            R(2687,   "血性狂暴", "Bloodrage",          "cdReady",         {cd = 60}),
        },
        -- Source: wowsims/forever@97ea16a7 ui/specs/warrior/dps/apls/arms.apl.json
        arms = {
            R(6673,    "战斗怒吼", "Battle Shout",     "selfBuffMissing", {dur = 180, refresh = 10}),
            R(100,     "冲锋",     "Charge",           "opener",          {cd = 15}),
            R(402927,  "乘胜追击", "Victory Rush",     "reactive",        {cd = 0}),
            R(12328,   "死亡之愿", "Death Wish",       "cdReady",         {cd = 180}),
            R(12292,   "横扫攻击", "Sweeping Strikes", "cdReady",         {mode = "aoe", cd = 30}),
            R(7384,    "压制",     "Overpower",        "reactive",        {cd = 5}),
            R(1680,    "旋风斩",   "Whirlwind",        "cdReady",         {cd = 10}),
            R(12294,   "致死打击", "Mortal Strike",    "cdReady",         {cd = 6}),
            R(1464,    "猛击",     "Slam",             "cdReady",         {mode = "st", cd = 15}),
            R(772,     "撕裂",     "Rend",             "debuffMissing",   {mode = "st", dur = 15, refresh = 2}),
            R(1310222, "穿刺打击", "Spearing Strike",  "cdReady",         {cd = 8}),
            R(5308,    "斩杀",     "Execute",          "reactive",        {mode = "st"}),
            R(845,     "顺劈斩",   "Cleave",           "filler",          {mode = "aoe"}),
            R(78,      "英勇打击", "Heroic Strike",    "filler",          {mode = "st"}),
            R(2687,    "血性狂暴", "Bloodrage",        "cdReady",         {cd = 60}),
        },
        -- Source: wowsims/forever@97ea16a7 ui/specs/warrior/dps/apls/fury.apl.json
        fury = {
            R(6673,    "战斗怒吼", "Battle Shout",     "selfBuffMissing", {dur = 180, refresh = 10}),
            R(100,     "冲锋",     "Charge",           "opener",          {cd = 15}),
            R(402927,  "乘胜追击", "Victory Rush",     "reactive",        {cd = 0}),
            R(12328,   "死亡之愿", "Death Wish",       "cdReady",         {cd = 180}),
            R(12292,   "横扫攻击", "Sweeping Strikes", "cdReady",         {mode = "aoe", cd = 30}),
            R(1680,    "旋风斩",   "Whirlwind",        "cdReady",         {mode = "aoe", cd = 10}),
            R(7384,    "压制",     "Overpower",        "reactive",        {cd = 5}),
            R(1310222, "穿刺打击", "Spearing Strike",  "cdReady",         {cd = 8}),
            R(5308,    "斩杀",     "Execute",          "reactive",        {mode = "st"}),
            R(1680,    "旋风斩",   "Whirlwind",        "cdReady",         {mode = "st", cd = 10}),
            R(845,     "顺劈斩",   "Cleave",           "filler",          {mode = "aoe"}),
            R(23881,   "嗜血",     "Bloodthirst",      "cdReady",         {cd = 6}),
            R(1464,    "猛击",     "Slam",             "cdReady",         {mode = "st", cd = 15}),
            R(772,     "撕裂",     "Rend",             "debuffMissing",   {mode = "st", dur = 15, refresh = 2}),
            R(78,      "英勇打击", "Heroic Strike",    "filler",          {mode = "st"}),
            R(2687,    "血性狂暴", "Bloodrage",        "cdReady",         {cd = 60}),
        },
    },

    PALADIN = {
        -- Source: wowsims/forever@97ea16a7 ui/specs/paladin/protection/apls/default.apl.siml
        protection = {
            R(25780,   "正义之怒", "Righteous Fury",         "selfBuffMissing", {dur = 1800, refresh = 30}),
            R(20271,   "审判",     "Judgement",              "cdReady",         {cd = 8}),
            R(1310994, "迅捷审判", "Swift Judgement",        "cdReady",         {cd = 8}),
            R(20423,   "愤怒圣印", "Seal of Fury",           "selfBuffMissing", {dur = 30, refresh = 4, anyOf = PALADIN_SEALS}),
            R(26573,   "奉献",     "Consecration",           "cdReady",         {cd = 8}),
            R(20473,   "神圣震击", "Holy Shock",             "cdReady",         {cd = 15}),
            R(20925,   "神圣之盾", "Holy Shield",            "cdReady",         {cd = 10, dur = 10}),
            R(679,     "神圣打击", "Holy Strike",            "cdReady",         {cd = 6}),
            R(407632,  "正义之锤", "Hammer of the Righteous","cdReady",         {cd = 6}),
            R(879,     "驱邪术",   "Exorcism",               "cdReady",         {cd = 15}),
            R(26573,   "奉献",     "Consecration",           "filler",          {cd = 8}),
        },
        -- Source: wowsims/forever@97ea16a7 ui/specs/paladin/retribution/apls/default.apl.siml
        retribution = {
            R(19740,  "力量祝福", "Blessing of Might",      "selfBuffMissing", {dur = 300, refresh = 15}),
            R(20375,  "命令圣印", "Seal of Command",        "selfBuffMissing", {dur = 30, refresh = 4, anyOf = PALADIN_SEALS}),
            R(21084,  "正义圣印", "Seal of Righteousness",  "selfBuffMissing", {dur = 30, refresh = 4, anyOf = PALADIN_SEALS}),
            R(20271,  "审判",     "Judgement",              "cdReady",         {cd = 8}),
            R(24275,  "愤怒之锤", "Hammer of Wrath",        "reactive",        {cd = 6}),
            R(679,    "神圣打击", "Holy Strike",            "cdReady",         {cd = 6}),
            R(26573,  "奉献",     "Consecration",           "cdReady",         {mode = "aoe", cd = 8}),
            R(407632, "正义之锤", "Hammer of the Righteous","cdReady",         {cd = 6}),
            R(879,    "驱邪术",   "Exorcism",               "cdReady",         {cd = 15}),
        },
        -- Source: DungeonsForeverClass 1.60.1 (solo/off-DPS; no WoWSims healer DPS sim)
        holy = {
            R(19742, "智慧祝福", "Blessing of Wisdom",     "selfBuffMissing", {dur = 300, refresh = 15}),
            R(21084, "正义圣印", "Seal of Righteousness",  "selfBuffMissing", {dur = 30, refresh = 4, anyOf = PALADIN_SEALS}),
            R(24275, "愤怒之锤", "Hammer of Wrath",        "reactive",        {cd = 6}),
            R(20271, "审判",     "Judgement",              "cdReady",         {cd = 8}),
            R(679,   "神圣打击", "Holy Strike",            "cdReady",         {cd = 6}),
            R(20473, "神圣震击", "Holy Shock",             "cdReady",         {cd = 15}),
            R(26573, "奉献",     "Consecration",           "filler",          {cd = 8}),
        },
    },

    HUNTER = {
        -- Source: wowsims/forever@97ea16a7 ui/specs/hunter/dps/apls/turret_hawk.apl.siml
        beastmastery = {
            R(13165,   "雄鹰守护", "Aspect of the Hawk", "selfBuffMissing", {dur = 1800, refresh = 30}),
            R(1130,    "猎人印记", "Hunter's Mark",      "debuffMissing",   {dur = 120, refresh = 10}),
            R(19574,   "狂野怒火", "Bestial Wrath",      "cdReady",         {cd = 120}),
            R(3045,    "急速射击", "Rapid Fire",         "cdReady",         {cd = 180}),
            R(1510,    "乱射",     "Volley",             "cdReady",         {mode = "aoe", cd = 60}),
            R(2643,    "多重射击", "Multi-Shot",         "cdReady",         {mode = "aoe", cd = 10}),
            R(1978,    "毒蛇钉刺", "Serpent Sting",      "debuffMissing",   {mode = "st", dur = 15, refresh = 2}),
            R(1293527, "召唤雄鹰", "Summon Hawk",        "cdReady",         {cd = 15}),
            R(3044,    "奥术射击", "Arcane Shot",        "cdReady",         {cd = 6}),
            R(19434,   "瞄准射击", "Aimed Shot",         "cdReady",         {cd = 6}),
            R(2643,    "多重射击", "Multi-Shot",         "filler",          {cd = 10}),
        },
        -- Source: wowsims/forever@97ea16a7 ui/specs/hunter/dps/apls/turret.apl.siml
        marksmanship = {
            R(19506,   "强击光环", "Trueshot Aura",      "selfBuffMissing", {dur = 1800, refresh = 30}),
            R(13165,   "雄鹰守护", "Aspect of the Hawk", "selfBuffMissing", {dur = 1800, refresh = 30}),
            R(1130,    "猎人印记", "Hunter's Mark",      "debuffMissing",   {dur = 120, refresh = 10}),
            R(3045,    "急速射击", "Rapid Fire",         "cdReady",         {cd = 180}),
            R(1510,    "乱射",     "Volley",             "cdReady",         {mode = "aoe", cd = 60}),
            R(2643,    "多重射击", "Multi-Shot",         "cdReady",         {mode = "aoe", cd = 10}),
            R(1978,    "毒蛇钉刺", "Serpent Sting",      "debuffMissing",   {dur = 15, refresh = 2}),
            R(1293527, "召唤雄鹰", "Summon Hawk",        "cdReady",         {cd = 15}),
            R(3044,    "奥术射击", "Arcane Shot",        "cdReady",         {cd = 6}),
            R(19434,   "瞄准射击", "Aimed Shot",         "cdReady",         {cd = 6}),
            R(2643,    "多重射击", "Multi-Shot",         "cdReady",         {mode = "st", cd = 10}),
            R(1310786, "狙击",     "Sniper Shot",        "filler",          {cd = 10}),
        },
        -- Source: wowsims/forever@97ea16a7 ui/specs/hunter/dps/apls/melee.apl.siml
        survival = {
            R(13165,   "雄鹰守护",   "Aspect of the Hawk", "selfBuffMissing", {dur = 1800, refresh = 30}),
            R(13813,   "爆炸陷阱",   "Explosive Trap",     "cdReady",         {mode = "aoe", cd = 15}),
            R(1510,    "乱射",       "Volley",             "cdReady",         {mode = "aoe", cd = 60}),
            R(2973,    "猛禽一击",   "Raptor Strike",      "cdReady",         {cd = 6}),
            R(1130,    "猎人印记",   "Hunter's Mark",      "debuffMissing",   {dur = 120, refresh = 10}),
            R(13795,   "献祭陷阱",   "Immolation Trap",    "cdReady",         {mode = "st", cd = 15}),
            R(19306,   "反击",       "Counterattack",      "reactive",        {cd = 5}),
            R(1495,    "猫鼬撕咬",   "Mongoose Bite",      "reactive",        {cd = 5}),
            R(1317257, "陆行鸟踢击", "Strider Kick",       "cdReady",         {cd = 6}),
            R(1299332, "割伤",       "Lacerate",           "debuffMissing",   {dur = 15, refresh = 2}),
            R(1293527, "召唤雄鹰",   "Summon Hawk",        "cdReady",         {cd = 15}),
            R(2974,    "摔绊",       "Wing Clip",          "filler",          {}),
        },
    },

    ROGUE = {
        -- Source: wowsims/forever@97ea16a7 ui/specs/rogue/dps/apls/default.apl.json
        assassination = {
            R(1943,    "割裂",     "Rupture",         "debuffMissing",   {mode = "st", dur = 12, refresh = 2}),
            R(5171,    "切割",     "Slice and Dice",  "selfBuffMissing", {dur = 15, refresh = 3}),
            R(14177,   "冷血",     "Cold Blood",      "cdReady",         {cd = 180}),
            R(1241584, "毁伤",     "Mutilate",        "filler",          {}),
            R(53,      "背刺",     "Backstab",        "filler",          {}),
            R(1752,    "邪恶攻击", "Sinister Strike", "filler",          {}),
            R(2098,    "剔骨",     "Eviscerate",      "filler",          {}),
        },
        -- Source: wowsims/forever@97ea16a7 ui/specs/rogue/dps/apls/default.apl.json
        combat = {
            R(13877, "剑刃乱舞", "Blade Flurry",    "cdReady",         {mode = "aoe", cd = 120}),
            R(13750, "冲动",     "Adrenaline Rush", "cdReady",         {cd = 300}),
            R(14251, "还击",     "Riposte",         "reactive",        {cd = 6}),
            R(1943,  "割裂",     "Rupture",         "debuffMissing",   {mode = "st", dur = 12, refresh = 2}),
            R(5171,  "切割",     "Slice and Dice",  "selfBuffMissing", {dur = 15, refresh = 3}),
            R(1752,  "邪恶攻击", "Sinister Strike", "filler",          {}),
            R(2098,  "剔骨",     "Eviscerate",      "filler",          {}),
        },
        -- Source: wowsims/forever@97ea16a7 ui/specs/rogue/dps/apls/default.apl.json
        subtlety = {
            R(13877, "剑刃乱舞", "Blade Flurry",    "cdReady",         {mode = "aoe", cd = 120}),
            R(14183, "预谋",     "Premeditation",   "cdReady",         {cd = 120}),
            R(1943,  "割裂",     "Rupture",         "debuffMissing",   {mode = "st", dur = 12, refresh = 2}),
            R(5171,  "切割",     "Slice and Dice",  "selfBuffMissing", {dur = 15, refresh = 3}),
            R(14278, "鬼魅攻击", "Ghostly Strike",  "cdReady",         {cd = 20}),
            R(16511, "出血",     "Hemorrhage",      "debuffMissing",   {dur = 15, refresh = 3}),
            R(53,    "背刺",     "Backstab",        "filler",          {}),
            R(1752,  "邪恶攻击", "Sinister Strike", "filler",          {}),
            R(2098,  "剔骨",     "Eviscerate",      "filler",          {}),
        },
    },

    PRIEST = {
        -- Source: wowsims/forever@97ea16a7 ui/specs/priest/dps/defaults.siml
        shadow = {
            R(15473,   "暗影形态",   "Shadowform",         "selfBuffMissing", {dur = 1800, refresh = 30}),
            R(588,     "心灵之火",   "Inner Fire",         "selfBuffMissing", {dur = 600, refresh = 20}),
            R(589,     "暗言术：痛", "Shadow Word: Pain",  "debuffMissing",   {dur = 18, refresh = 2}),
            R(2944,    "噬灵瘟疫",   "Devouring Plague",   "debuffMissing",   {cd = 180, dur = 24, refresh = 3}),
            R(8092,    "心灵震爆",   "Mind Blast",         "cdReady",         {cd = 8}),
            R(1309595, "暗言术：灭", "Shadow Word: Death", "cdReady",         {cd = 12}),
            R(15407,   "精神鞭笞",   "Mind Flay",          "filler",          {}),
            R(585,     "惩击",       "Smite",              "filler",          {}),
        },
        -- Source: DungeonsForeverClass 1.60.1 (solo/off-DPS; no WoWSims healer DPS sim)
        discipline = {
            R(588,     "心灵之火",   "Inner Fire",        "selfBuffMissing", {dur = 600, refresh = 20}),
            R(1316995, "苦修",       "Penance",           "cdReady",         {cd = 9}),
            R(589,     "暗言术：痛", "Shadow Word: Pain", "debuffMissing",   {dur = 18, refresh = 2}),
            R(14914,   "神圣之火",   "Holy Fire",         "cdReady",         {cd = 10}),
            R(8092,    "心灵震爆",   "Mind Blast",        "cdReady",         {cd = 8}),
            R(585,     "惩击",       "Smite",             "filler",          {}),
        },
        -- Source: DungeonsForeverClass 1.60.1 (solo/off-DPS; no WoWSims healer DPS sim)
        holy = {
            R(588,   "心灵之火",   "Inner Fire",        "selfBuffMissing", {dur = 600, refresh = 20}),
            R(15237, "神圣新星",   "Holy Nova",         "cdReady",         {mode = "aoe", cd = 0}),
            R(14914, "神圣之火",   "Holy Fire",         "cdReady",         {cd = 10}),
            R(589,   "暗言术：痛", "Shadow Word: Pain", "debuffMissing",   {dur = 18, refresh = 2}),
            R(8092,  "心灵震爆",   "Mind Blast",        "cdReady",         {cd = 8}),
            R(585,   "惩击",       "Smite",             "filler",          {}),
        },
    },

    SHAMAN = {
        -- Source: wowsims/forever@97ea16a7 ui/specs/shaman/elemental/defaults.siml
        elemental = {
            R(408510,  "水之护盾", "Water Shield",      "selfBuffMissing", {dur = 600, refresh = 20, anyOf = SHAMAN_SHIELDS}),
            R(324,     "闪电之盾", "Lightning Shield",  "selfBuffMissing", {dur = 600, refresh = 20, anyOf = SHAMAN_SHIELDS}),
            R(16166,   "元素掌握", "Elemental Mastery", "cdReady",         {cd = 180}),
            R(421,     "闪电链",   "Chain Lightning",   "cdReady",         {cd = 6}),
            R(408345,  "火焰新星", "Fire Nova",         "cdReady",         {mode = "aoe", cd = 10}),
            R(8050,    "烈焰震击", "Flame Shock",       "debuffMissing",   {cd = 6, dur = 12, refresh = 2}),
            R(1326047, "熔岩爆裂", "Lava Burst",        "cdReady",         {cd = 8}),
            R(403,     "闪电箭",   "Lightning Bolt",    "filler",          {}),
        },
        -- Source: wowsims/forever@97ea16a7 ui/specs/shaman/enhancement/builds/default.build.json
        enhancement = {
            R(408510, "水之护盾", "Water Shield",     "selfBuffMissing", {dur = 600, refresh = 20, anyOf = SHAMAN_SHIELDS}),
            R(324,    "闪电之盾", "Lightning Shield", "selfBuffMissing", {dur = 600, refresh = 20, anyOf = SHAMAN_SHIELDS}),
            R(421,    "闪电链",   "Chain Lightning",  "cdReady",         {mode = "aoe", cd = 6}),
            R(408345, "火焰新星", "Fire Nova",        "cdReady",         {mode = "aoe", cd = 10}),
            R(8050,   "烈焰震击", "Flame Shock",      "debuffMissing",   {cd = 6, dur = 12, refresh = 2}),
            R(17364,  "风暴打击", "Stormstrike",      "cdReady",         {cd = 6}),
            R(8042,   "地震术",   "Earth Shock",      "cdReady",         {cd = 6}),
            R(403,    "闪电箭",   "Lightning Bolt",   "proc",            {}),
            R(408345, "火焰新星", "Fire Nova",        "cdReady",         {mode = "st", cd = 10}),
        },
        -- Source: DungeonsForeverClass 1.60.1 (solo/off-DPS; no WoWSims healer DPS sim)
        restoration = {
            R(408510, "水之护盾", "Water Shield",  "selfBuffMissing", {dur = 600, refresh = 20, anyOf = SHAMAN_SHIELDS}),
            R(8050,   "烈焰震击", "Flame Shock",   "debuffMissing",   {cd = 6, dur = 12, refresh = 2}),
            R(408345, "火焰新星", "Fire Nova",     "cdReady",         {mode = "aoe", cd = 10}),
            R(403,    "闪电箭",   "Lightning Bolt","filler",          {}),
        },
    },

    MAGE = {
        -- Source: wowsims/forever@97ea16a7 ui/specs/mage/dps/apls/arcane.apl.json
        arcane = {
            R(1459,    "奥术智慧", "Arcane Intellect", "selfBuffMissing", {dur = 1800, refresh = 30}),
            R(6117,    "魔甲术",   "Mage Armor",       "selfBuffMissing", {dur = 1800, refresh = 30}),
            R(1449,    "魔爆术",   "Arcane Explosion", "filler",          {mode = "aoe"}),
            R(5143,    "奥术飞弹", "Arcane Missiles",  "proc",            {}),
            R(12043,   "气定神闲", "Presence of Mind", "cdReady",         {cd = 180}),
            R(1326082, "奥术愤怒", "Arcane Wrath",     "cdReady",         {cd = 12}),
            R(2136,    "火焰冲击", "Fire Blast",       "cdReady",         {cd = 8}),
            R(1239700, "奥术冲击", "Arcane Blast",     "filler",          {}),
            R(5143,    "奥术飞弹", "Arcane Missiles",  "filler",          {}),
            R(133,     "火球术",   "Fireball",         "filler",          {}),
        },
        -- Source: wowsims/forever@97ea16a7 ui/specs/mage/dps/apls/deepFire.apl.json
        fire = {
            R(1459,    "奥术智慧", "Arcane Intellect", "selfBuffMissing", {dur = 1800, refresh = 30}),
            R(6117,    "魔甲术",   "Mage Armor",       "selfBuffMissing", {dur = 1800, refresh = 30}),
            R(11366,   "炎爆术",   "Pyroblast",        "proc",            {}),
            R(2120,    "烈焰风暴", "Flamestrike",      "cdReady",         {mode = "aoe", cd = 8}),
            R(11113,   "冲击波",   "Blast Wave",       "cdReady",         {mode = "aoe", cd = 30}),
            R(2136,    "火焰冲击", "Fire Blast",       "cdReady",         {cd = 8}),
            R(2948,    "灼烧",     "Scorch",           "debuffStacks",    {mode = "st", dur = 30, refresh = 5, maxStacks = 5}),
            R(133,     "火球术",   "Fireball",         "filler",          {}),
        },
        -- Source: wowsims/forever@97ea16a7 ui/specs/mage/dps/apls/frost.apl.json
        frost = {
            R(1459,    "奥术智慧", "Arcane Intellect", "selfBuffMissing", {dur = 1800, refresh = 30}),
            R(168,     "霜甲术",   "Frost Armor",      "selfBuffMissing", {dur = 1800, refresh = 30}),
            R(120,     "冰锥术",   "Cone of Cold",     "cdReady",         {cd = 10}),
            R(1240047, "冰枪术",   "Ice Lance",        "proc",            {}),
            R(12472,   "急速冷却", "Cold Snap",        "cdReady",         {cd = 180}),
            R(10,      "暴风雪",   "Blizzard",         "filler",          {mode = "aoe"}),
            R(116,     "寒冰箭",   "Frostbolt",        "filler",          {}),
        },
    },

    WARLOCK = {
        -- Source: wowsims/forever@97ea16a7 ui/specs/warlock/dps/builds/aff_wrack.build.json
        affliction = {
            R(687,     "恶魔皮肤", "Demon Skin",    "selfBuffMissing", {dur = 1800, refresh = 30}),
            R(18288,   "诅咒增幅", "Amplify Curse", "cdReady",         {cd = 180}),
            R(1949,    "地狱烈焰", "Hellfire",      "filler",          {mode = "aoe"}),
            R(172,     "腐蚀术",   "Corruption",    "debuffMissing",   {dur = 18, refresh = 2}),
            R(980,     "痛苦灾祸", "Bane of Agony", "debuffMissing",   {dur = 24, refresh = 3}),
            R(18265,   "生命虹吸", "Siphon Life",   "debuffMissing",   {mode = "st", dur = 30, refresh = 3}),
            R(686,     "暗影箭",   "Shadow Bolt",   "proc",            {}),
            R(6789,    "死亡缠绕", "Death Coil",    "cdReady",         {cd = 120}),
            R(1316697, "折磨",     "Wrack",         "filler",          {}),
            R(686,     "暗影箭",   "Shadow Bolt",   "filler",          {}),
        },
        -- Source: wowsims/forever@97ea16a7 ui/specs/warlock/dps/builds/demo_fire_brand.build.json
        demonology = {
            R(687,   "恶魔皮肤", "Demon Skin",    "selfBuffMissing", {dur = 1800, refresh = 30}),
            R(5676,  "灼热之痛", "Searing Pain",  "debuffMissing",   {mode = "st", dur = 6, refresh = 1}),
            R(980,   "痛苦灾祸", "Bane of Agony", "debuffMissing",   {dur = 24, refresh = 3}),
            R(348,   "献祭",     "Immolate",      "debuffMissing",   {dur = 15, refresh = 2}),
            R(172,   "腐蚀术",   "Corruption",    "debuffMissing",   {dur = 18, refresh = 2}),
            R(1949,  "地狱烈焰", "Hellfire",      "filler",          {mode = "aoe"}),
            R(6353,  "灵魂之火", "Soul Fire",     "cdReady",         {cd = 60}),
            R(6789,  "死亡缠绕", "Death Coil",    "cdReady",         {cd = 120}),
            R(5676,  "灼热之痛", "Searing Pain",  "filler",          {}),
            R(686,   "暗影箭",   "Shadow Bolt",   "filler",          {}),
        },
        -- Source: wowsims/forever@97ea16a7 ui/specs/warlock/dps/builds/destro.build.json
        destruction = {
            R(687,     "恶魔皮肤", "Demon Skin",    "selfBuffMissing", {dur = 1800, refresh = 30}),
            R(1225228, "浩劫灾祸", "Bane of Havoc", "cdReady",         {mode = "aoe", cd = 45}),
            R(18288,   "诅咒增幅", "Amplify Curse", "cdReady",         {cd = 180}),
            R(980,     "痛苦灾祸", "Bane of Agony", "debuffMissing",   {dur = 24, refresh = 3}),
            R(348,     "献祭",     "Immolate",      "debuffMissing",   {dur = 15, refresh = 2}),
            R(172,     "腐蚀术",   "Corruption",    "debuffMissing",   {dur = 18, refresh = 2}),
            R(17962,   "燃烧",     "Conflagrate",   "cdReady",         {cd = 10}),
            R(17877,   "暗影灼烧", "Shadowburn",    "cdReady",         {cd = 15}),
            R(1949,    "地狱烈焰", "Hellfire",      "filler",          {mode = "aoe"}),
            R(1293813, "烧尽",     "Incinerate",    "filler",          {}),
            R(686,     "暗影箭",   "Shadow Bolt",   "filler",          {}),
        },
    },

    DRUID = {
        -- Source: wowsims/forever@97ea16a7 ui/specs/druid/balance/defaults.siml
        balance = {
            R(1126,  "野性印记", "Mark of the Wild", "selfBuffMissing", {dur = 1800, refresh = 30}),
            R(24858, "枭兽形态", "Moonkin Form",     "selfBuffMissing", {dur = 1800, refresh = 30}),
            R(16914, "飓风",     "Hurricane",        "cdReady",         {mode = "aoe", cd = 60}),
            R(8921,  "月火术",   "Moonfire",         "debuffMissing",   {dur = 12, refresh = 2}),
            R(5570,  "虫群",     "Insect Swarm",     "debuffMissing",   {dur = 12, refresh = 2}),
            R(2912,  "星火术",   "Starfire",         "filler",          {}),
            R(5176,  "愤怒",     "Wrath",            "filler",          {}),
        },
        -- Source: wowsims/forever@97ea16a7 ui/specs/druid/feralcat + feralbear adaptive.apl.siml
        feral = {
            R(1126,    "野性印记",         "Mark of the Wild",    "selfBuffMissing", {dur = 1800, refresh = 30}),
            R(16857,   "精灵之火（野性）", "Faerie Fire (Feral)", "debuffMissing",   {cd = 6, dur = 40, refresh = 5}),
            R(99,      "挫志咆哮",         "Demoralizing Roar",   "debuffMissing",   {dur = 30, refresh = 4}),
            R(1322605, "变形之力",         "Shifting Power",      "cdReady",         {cd = 20}),
            R(1238073, "原始撕咬",         "Primal Bite",         "cdReady",         {cd = 6}),
            R(1235827, "割伤",             "Lacerate",            "debuffStacks",    {mode = "st", dur = 15, refresh = 3, maxStacks = 5}),
            R(779,     "横扫",             "Swipe",               "filler",          {mode = "aoe"}),
            R(1079,    "割裂",             "Rip",                 "debuffMissing",   {mode = "st", dur = 12, refresh = 2}),
            R(1822,    "斜掠",             "Rake",                "debuffMissing",   {mode = "st", dur = 9, refresh = 2}),
            R(5221,    "撕碎",             "Shred",               "filler",          {}),
            R(1082,    "爪击",             "Claw",                "filler",          {}),
            R(6807,    "重殴",             "Maul",                "filler",          {}),
        },
        -- Source: DungeonsForeverClass 1.60.1 (solo/off-DPS; no WoWSims healer DPS sim)
        restoration = {
            R(1126,  "野性印记", "Mark of the Wild", "selfBuffMissing", {dur = 1800, refresh = 30}),
            R(16914, "飓风",     "Hurricane",        "cdReady",         {mode = "aoe", cd = 60}),
            R(8921,  "月火术",   "Moonfire",         "debuffMissing",   {dur = 12, refresh = 2}),
            R(5570,  "虫群",     "Insect Swarm",     "debuffMissing",   {dur = 12, refresh = 2}),
            R(5176,  "愤怒",     "Wrath",            "filler",          {}),
        },
    },
}

-- === Runtime State (Zero-Allocation Hot Path + Compiled Rule Cache) ===
local overlayActive = {}       -- [spellID or name] = true
local shadowCD = {}            -- [ruleBaseID] = readyTimestamp
local shadowSelfBuff = {}      -- [ruleBaseID] = expiresTimestamp
local shadowTargetDebuff = {}  -- [ruleBaseID] = {expires = ts, stacks = n}
local lastRecommended = nil    -- {id, baseID, name, icon, reason, source, auraIDs}
local attachedControls = {}    -- mode pill + optional preview badge widgets
local registeredGlows = {}     -- glowing tile widgets for calm alpha breathing
local activeGlowCount = 0      -- O(1) fast-path skip for PulseGlows when 0

-- Compiled per-spec learned rules cache (rebuilt ONLY on SPELLS_CHANGED / talent / login!)
local compiledDirty = true
local compiledSpecKey = nil
local compiledRules = {}       -- array of {rule, castID, name, icon, baseCD, auraIDs}

-- Event-driven nameplate tracker for zero-allocation Auto Multi-Target (AOE) detection
local activeNameplates = {}    -- [unitToken] = true
local cachedEnemyCount = 0
local lastEnemyScan = -1

-- Dual cast-intent tracker (backup when 16001 UNIT_SPELLCAST_SUCCEEDED spellID is Secret)
local lastSentSpellID, lastSentAt = nil, 0
local lastIntentSpellID, lastIntentAt = nil, 0
local pressHooksInstalled = false

-- Reusable lookup tables to avoid per-tick GC churn
local reusableSlotByID = {}
local reusableSlotByName = {}
local reusableSlotObjByID = {}
local reusableSlotObjByName = {}
local reusableSlotLookup = {byID = reusableSlotByID, byName = reusableSlotByName}

local function wipeTable(t)
    for k in pairs(t) do t[k] = nil end
end

local function getNow()
    if type(GetTime) ~= "function" then return 0 end
    local now = Safe.call(GetTime)
    return Safe.finite(now) and now or 0
end

local function isEnabled()
    return DB.Get("hud", "rotationEnabled", true) == true
end

local function getMode()
    local m = DB.Get("hud", "rotationMode", "auto")
    if m == "st" or m == "aoe" or m == "auto" then return m end
    return "auto"
end

local function getSource()
    return DB.Get("hud", "rotationSource", "auto") == "tigerhud" and "tigerhud" or "auto"
end

local function onlyOnHUDEnabled()
    return DB.Get("hud", "rotationOnlyOnHUD", true) == true
end

local function showBadgeEnabled()
    return DB.Get("hud", "rotationShowBadge", false) == true
end

local function preCombatEnabled()
    return DB.Get("hud", "rotationPreCombat", true) == true
end

local function hasHostileTarget()
    if Safe.call(UnitExists, "target") ~= true then return false end
    if Safe.call(UnitIsDeadOrGhost, "target") == true then return false end
    if type(UnitCanAttack) == "function" then
        local can = Safe.call(UnitCanAttack, "player", "target")
        if Safe.readable(can) and type(can) == "boolean" then return can == true end
    end
    return true
end

local function isPlayerInCombat()
    if type(UnitAffectingCombat) == "function" then
        local c = Safe.call(UnitAffectingCombat, "player")
        if Safe.readable(c) and type(c) == "boolean" then return c end
    end
    return Safe.inCombat()
end

local function aurasAreReadable()
    if C_Secrets and type(C_Secrets.ShouldAurasBeSecret) == "function" then
        local sec = Safe.call(C_Secrets.ShouldAurasBeSecret)
        if type(sec) == "boolean" then return not sec end
        return false
    end
    return not Safe.inCombat()
end

local function isMeleeSpec(specKey)
    local cls = Safe.playerClass() or "WARRIOR"
    if cls == "WARRIOR" or cls == "ROGUE" or cls == "PALADIN" then return true end
    if specKey == "DRUID:feral" or specKey == "SHAMAN:enhancement" then return true end
    return false
end

local function readBaseCooldownSeconds(castID, fallbackCD)
    local cdSec = fallbackCD or 0
    if type(GetSpellBaseCooldown) == "function" and Safe.validID(castID) then
        local ms = Safe.call(GetSpellBaseCooldown, castID)
        if Safe.finite(ms) and ms > 1500 then
            local apiSec = ms / 1000
            if apiSec > cdSec then cdSec = apiSec end
        end
    end
    return cdSec
end

local function getActiveSpecRawRules()
    local cls = Safe.playerClass() or "WARRIOR"
    local specKey = TalentSpecs and select(1, TalentSpecs.DetectSpec(cls)) or (cls .. ":default")
    local slug = type(specKey) == "string" and specKey:match(":([a-z]+)$")
    local clsTbl = RotationAdvisor.ROTATIONS[cls]
    if not clsTbl then return {}, specKey end
    if slug and clsTbl[slug] then return clsTbl[slug], specKey end
    local defs = TalentSpecs and TalentSpecs.CLASS_SPECS[cls]
    if defs and defs[1] and clsTbl[defs[1].slug] then return clsTbl[defs[1].slug], specKey end
    return {}, specKey
end

local function ensureCompiledRules()
    if not compiledDirty and compiledSpecKey ~= nil then
        return compiledRules, compiledSpecKey
    end
    compiledDirty = false
    local rawRules, specKey = getActiveSpecRawRules()
    compiledSpecKey = specKey
    wipeTable(compiledRules)

    local idx = TalentSpecs and TalentSpecs.BuildSpellIndex()
    local hasBook = idx and (next(idx.byID) ~= nil or next(idx.byName) ~= nil)

    for _, rule in ipairs(rawRules) do
        local resolved = TalentSpecs and TalentSpecs.ResolveEntry(rule, idx, hasBook)
        if resolved then
            local castID = resolved.id
            local baseCD = readBaseCooldownSeconds(castID, rule.cd)
            local groupAuraIDs
            if type(rule.anyOf) == "table" and #rule.anyOf > 0 then
                groupAuraIDs = {}
                for _, gid in ipairs(rule.anyOf) do
                    local fam = TalentSpecs.GetAllAuraIDs(gid, nil, idx)
                    for sid in pairs(fam) do groupAuraIDs[sid] = true end
                end
            end
            compiledRules[#compiledRules + 1] = {
                rule = rule,
                castID = castID,
                name = resolved.name,
                icon = resolved.icon,
                auraIDs = resolved.auraIDs,
                groupAuraIDs = groupAuraIDs,
                baseCD = baseCD,
            }
        end
    end
    return compiledRules, compiledSpecKey
end

function RotationAdvisor.InvalidateCache()
    compiledDirty = true
end

-- Event-driven Auto Multi-Target Detection via visible enemy Nameplates (zero GetNamePlates polling!)
local function countNearbyEnemies(now, specKey)
    if lastEnemyScan >= 0 and (now - lastEnemyScan) < 0.25 then
        return cachedEnemyCount
    end
    lastEnemyScan = now

    local melee = isMeleeSpec(specKey)
    local count = 0
    local sawTarget = false

    for unit in pairs(activeNameplates) do
        if Safe.call(UnitExists, unit) == true
            and Safe.call(UnitIsDeadOrGhost, unit) ~= true then
            local canAttack = true
            if type(UnitCanAttack) == "function" then
                local can = Safe.call(UnitCanAttack, "player", unit)
                if Safe.readable(can) and type(can) == "boolean" then canAttack = can end
            end
            if canAttack then
                local isTgt = (type(UnitIsUnit) == "function") and (Safe.call(UnitIsUnit, unit, "target") == true)
                local inMobCombat = false
                if type(UnitAffectingCombat) == "function" then
                    local c = Safe.call(UnitAffectingCombat, unit)
                    if Safe.readable(c) and type(c) == "boolean" then inMobCombat = c end
                end
                local nearEnough = true
                if melee and type(CheckInteractDistance) == "function" then
                    local near = Safe.call(CheckInteractDistance, unit, 3) -- ~10yd melee/cleave range
                    if Safe.readable(near) and type(near) == "boolean" then nearEnough = near end
                end
                if isTgt then sawTarget = true end
                if (isTgt or inMobCombat) and nearEnough then
                    count = count + 1
                end
            end
        end
    end

    if not sawTarget and hasHostileTarget() then
        count = count + 1
    end
    cachedEnemyCount = count
    return count
end

local function getEffectiveMode(now, specKey)
    local m = getMode()
    if m == "st" or m == "aoe" then return m, cachedEnemyCount end
    local enemies = countNearbyEnemies(now or getNow(), specKey or compiledSpecKey)
    return (enemies >= 2) and "aoe" or "st", enemies
end

local function compiledEntryMatchesSpell(entry, spellID, spellName)
    if not entry or not Safe.validID(spellID) then return false end
    local rule = entry.rule
    if entry.castID == spellID or rule.id == spellID then return true end
    if entry.auraIDs and entry.auraIDs[spellID] then return true end
    if spellName and spellName ~= "" then
        if spellName == entry.name or spellName == rule.zh or spellName == rule.en then return true end
    end
    return false
end

-- Probe Blizzard cooldown APIs for one concrete spellID.
-- Returns: "onCD" (confirmed on CD), "ready" (confirmed completely off CD & off GCD), or "unknown" (Secret/GCD/unreadable)
local function probeRealCooldown(id, ruleID, now)
    if not Safe.validID(id) then return "unknown" end

    -- Signal 1: C_Spell.GetSpellCharges (0 charges == 100% on CD)
    if C_Spell and type(C_Spell.GetSpellCharges) == "function" then
        local ch = Safe.call(C_Spell.GetSpellCharges, id)
        if Safe.tableOK(ch) then
            local cur = Safe.field(ch, "currentCharges")
            local maxC = Safe.field(ch, "maxCharges")
            if Safe.finite(cur) and Safe.finite(maxC) and maxC > 0 and cur <= 0 then
                local st = Safe.field(ch, "cooldownStartTime")
                local dur = Safe.field(ch, "cooldownDuration")
                if Safe.finite(st) and Safe.finite(dur) and st > 0 and dur > 0 then
                    shadowCD[ruleID] = st + dur
                end
                return "onCD"
            end
        end
    end

    -- Signal 2: C_Spell.GetSpellCooldown (16001 primary API)
    if C_Spell and type(C_Spell.GetSpellCooldown) == "function" then
        local cd = Safe.call(C_Spell.GetSpellCooldown, id)
        if Safe.tableOK(cd) then
            local start = Safe.field(cd, "startTime")
            local dur = Safe.field(cd, "duration")
            local gcd = Safe.field(cd, "isOnGCD")
            local active = Safe.field(cd, "isActive")
            if Safe.finite(start) and Safe.finite(dur) then
                if start > 0 and dur > 1.6 and gcd ~= true then
                    local ends = start + dur
                    if ends > now + 0.35 then
                        shadowCD[ruleID] = ends
                        return "onCD"
                    end
                    shadowCD[ruleID] = nil
                    return "ready"
                elseif start == 0 and dur == 0 then
                    -- Explicitly off BOTH real cooldown AND GCD!
                    shadowCD[ruleID] = nil
                    return "ready"
                else
                    -- During 1.5s GCD (dur <= 1.6 or gcd == true): NEVER wipe shadowCD!
                    return "unknown"
                end
            elseif Safe.readable(active) and active == true and Safe.readable(gcd) and gcd == false then
                return "onCD"
            end
        end
    elseif type(GetSpellCooldown) == "function" then
        -- Signal 3: Classic GetSpellCooldown fallback
        local ok, start, dur = pcall(GetSpellCooldown, id)
        if ok and Safe.finite(start) and Safe.finite(dur) then
            if start > 0 and dur > 1.6 then
                local ends = start + dur
                if ends > now + 0.35 then
                    shadowCD[ruleID] = ends
                    return "onCD"
                end
                shadowCD[ruleID] = nil
                return "ready"
            elseif start == 0 and dur == 0 then
                shadowCD[ruleID] = nil
                return "ready"
            end
        end
    end
    return "unknown"
end

-- Sync all readable cooldowns into shadowCD (called on SPELL_UPDATE_COOLDOWN & PLAYER_REGEN_DISABLED)
local function syncReadableCooldowns(now)
    local rules = ensureCompiledRules()
    for i = 1, #rules do
        local entry = rules[i]
        probeRealCooldown(entry.castID, entry.rule.id, now)
    end
end

-- Strict multi-signal cooldown check: NEVER highlights a spell known to be on CD!
local function isEntryOnCooldown(entry, now, matchedSlot)
    local rule = entry.rule
    local ruleID = rule.id

    -- 1. Check real cooldown for compiled highest-rank castID
    local st1 = probeRealCooldown(entry.castID, ruleID, now)
    if st1 == "onCD" then return true end

    -- 2. If HUD tile holds a different rank spellID, check that ID too!
    local slotID = matchedSlot and matchedSlot.spellID
    if Safe.validID(slotID) and slotID ~= entry.castID then
        local st2 = probeRealCooldown(slotID, ruleID, now)
        if st2 == "onCD" then return true end
    end

    -- 3. Check BronzeCombatHUD's own tracked slot.readyAt & Cooldown widget (when readable)
    if matchedSlot then
        if Safe.finite(matchedSlot.readyAt) and matchedSlot.readyAt > now + 0.35 then
            shadowCD[ruleID] = math.max(shadowCD[ruleID] or 0, matchedSlot.readyAt)
            return true
        end
        local cdFrame = matchedSlot.cooldown
        if cdFrame and type(cdFrame.GetCooldownTimes) == "function" then
            local ok, startMs, durMs = pcall(cdFrame.GetCooldownTimes, cdFrame)
            if ok and Safe.finite(startMs) and Safe.finite(durMs) and durMs > 1600 then
                local ends = (startMs + durMs) / 1000
                if ends > now + 0.35 then
                    shadowCD[ruleID] = math.max(shadowCD[ruleID] or 0, ends)
                    return true
                end
            end
        end
    end

    -- 4. Self-Cast Shadow Cooldown Ledger (covers 16001 Combat Secret Cooldowns!)
    local readyAt = shadowCD[ruleID]
    if Safe.finite(readyAt) then
        if now >= readyAt - 0.35 then
            shadowCD[ruleID] = nil
            return false
        end
        return true
    end
    return false
end

local function isSpellOverlayGlowing(entry)
    local rule = entry.rule
    if overlayActive[entry.castID] or overlayActive[rule.id] then return true end
    if entry.name and overlayActive[entry.name] then return true end
    if C_SpellActivationOverlay and type(C_SpellActivationOverlay.IsSpellOverlayed) == "function" then
        local ov = Safe.call(C_SpellActivationOverlay.IsSpellOverlayed, entry.castID)
        if Safe.readable(ov) and ov == true then return true end
    end
    return false
end

-- Returns: usable (boolean|nil), insufficientPower (boolean)
local function checkSpellUsable(castID)
    if C_Spell and type(C_Spell.IsSpellUsable) == "function" then
        local ok, usable, insuff = pcall(C_Spell.IsSpellUsable, castID)
        if ok and Safe.readable(usable) and type(usable) == "boolean" then
            return usable, (Safe.readable(insuff) and insuff == true)
        end
    end
    return nil, false
end

-- Returns: true (in range), false (out of range), nil (unknown/no range check)
local function checkSpellInRange(castID)
    if C_Spell and type(C_Spell.IsSpellInRange) == "function" then
        local ok, inR = pcall(C_Spell.IsSpellInRange, castID, "target")
        if ok and Safe.readable(inR) then
            if type(inR) == "boolean" then return inR end
            if type(inR) == "number" then return inR == 1 end
        end
    end
    return nil
end

local function findPlayerAuraInSet(idSet)
    if not idSet or not C_UnitAuras or type(C_UnitAuras.GetPlayerAuraBySpellID) ~= "function" then return nil end
    for sid in pairs(idSet) do
        local ok, a = pcall(C_UnitAuras.GetPlayerAuraBySpellID, sid)
        if ok and Safe.readable(a) and a ~= nil then return a end
    end
    return nil
end

local function isSelfBuffNeedingRefresh(entry, now)
    local rule = entry.rule
    local refresh = rule.refresh or 5
    if aurasAreReadable() and C_UnitAuras then
        local aura
        if type(C_UnitAuras.GetPlayerAuraBySpellID) == "function" then
            local ok, a = pcall(C_UnitAuras.GetPlayerAuraBySpellID, entry.castID)
            if ok and Safe.readable(a) and a ~= nil then aura = a end
            if not aura then aura = findPlayerAuraInSet(entry.auraIDs) end
            if not aura then aura = findPlayerAuraInSet(entry.groupAuraIDs) end
        end
        if not aura and entry.name and type(C_UnitAuras.GetAuraDataBySpellName) == "function" then
            local ok, a = pcall(C_UnitAuras.GetAuraDataBySpellName, "player", entry.name, "HELPFUL")
            if ok and Safe.readable(a) and a ~= nil then aura = a end
        end
        if aura ~= nil then
            local exp = Safe.field(aura, "expirationTime")
            local dur = Safe.field(aura, "duration")
            if Safe.finite(dur) and dur == 0 then
                shadowSelfBuff[rule.id] = now + 1800
                return false
            end
            if Safe.finite(exp) and exp > 0 then
                shadowSelfBuff[rule.id] = exp
                return (exp - now) <= refresh
            end
            return false
        else
            shadowSelfBuff[rule.id] = nil
            return true
        end
    end
    local exp = shadowSelfBuff[rule.id]
    if type(rule.anyOf) == "table" then
        for _, gid in ipairs(rule.anyOf) do
            local gexp = shadowSelfBuff[gid]
            if Safe.finite(gexp) and (not Safe.finite(exp) or gexp > exp) then
                exp = gexp
            end
        end
    end
    if not Safe.finite(exp) then return true end
    return (exp - now) <= refresh
end

local function getTargetDebuffState(entry, now)
    local rule = entry.rule
    if aurasAreReadable() and C_UnitAuras then
        local aura
        if entry.name and type(C_UnitAuras.GetAuraDataBySpellName) == "function" then
            local ok, a = pcall(C_UnitAuras.GetAuraDataBySpellName, "target", entry.name, "HARMFUL")
            if ok and Safe.readable(a) and a ~= nil then aura = a end
        end
        if not aura and type(C_UnitAuras.GetDebuffDataByIndex) == "function" then
            for i = 1, 40 do
                local ok, a = pcall(C_UnitAuras.GetDebuffDataByIndex, "target", i)
                if not ok or not Safe.readable(a) or a == nil then break end
                local sid = Safe.field(a, "spellId")
                local nm = Safe.field(a, "name")
                if (entry.auraIDs and Safe.validID(sid) and entry.auraIDs[sid])
                    or (entry.name and nm == entry.name) then
                    aura = a
                    break
                end
            end
        end
        if aura ~= nil then
            local exp = Safe.field(aura, "expirationTime")
            local stacks = Safe.field(aura, "applications")
            stacks = (Safe.finite(stacks) and stacks >= 1) and stacks or 1
            local rem = (Safe.finite(exp) and exp > 0) and (exp - now) or (rule.dur or 15)
            local rec = shadowTargetDebuff[rule.id]
            if not rec then rec = {}; shadowTargetDebuff[rule.id] = rec end
            rec.expires = Safe.finite(exp) and exp or (now + rem)
            rec.stacks = stacks
            return true, rem, stacks
        else
            shadowTargetDebuff[rule.id] = nil
            return false, 0, 0
        end
    end
    local rec = shadowTargetDebuff[rule.id]
    if not rec then return false, 0, 0 end
    local rem = rec.expires - now
    if rem <= 0 then
        shadowTargetDebuff[rule.id] = nil
        return false, 0, 0
    end
    return true, rem, rec.stacks or 1
end

local function findMatchingSlotObj(entry, slotObjByID, slotObjByName)
    if not slotObjByID then return nil end
    local rule = entry.rule
    local s = slotObjByID[entry.castID] or slotObjByID[rule.id]
    if s then return s end
    if entry.name and slotObjByName[entry.name] then return slotObjByName[entry.name] end
    if rule.zh and slotObjByName[rule.zh] then return slotObjByName[rule.zh] end
    if entry.auraIDs then
        for aid in pairs(entry.auraIDs) do
            if slotObjByID[aid] then return slotObjByID[aid] end
        end
    end
    return nil
end

local function slotSetMatchesEntry(hudSlotSet, entry)
    if not hudSlotSet then return true end
    local rule = entry.rule
    if hudSlotSet.byID[entry.castID] or hudSlotSet.byID[rule.id] then return true end
    if entry.name and hudSlotSet.byName[entry.name] then return true end
    if rule.zh and hudSlotSet.byName[rule.zh] then return true end
    if entry.auraIDs then
        for aid in pairs(entry.auraIDs) do
            if hudSlotSet.byID[aid] then return true end
        end
    end
    return false
end

function RotationAdvisor.BuildSlotLookup(slotSpellIDs, outLookup)
    local byID = outLookup and outLookup.byID or {}
    local byName = outLookup and outLookup.byName or {}
    if outLookup then wipeTable(byID); wipeTable(byName) end
    for i = 1, #(slotSpellIDs or {}) do
        local id = slotSpellIDs[i]
        if Safe.validID(id) then
            byID[id] = true
            local name = select(1, ClassInfo.spellInfo(id))
            if type(name) == "string" and name ~= "" then byName[name] = true end
        end
    end
    return outLookup or {byID = byID, byName = byName}
end

-- Evaluate Tier 0 (C_AssistedCombat) + Tier 1-3 (Forever 1.60.1 APL) with zero spellbook rescans.
function RotationAdvisor.Evaluate(slotSpellIDs, slotObjByID, slotObjByName)
    if not isEnabled() then
        lastRecommended = nil
        return nil
    end
    if not hasHostileTarget() then
        lastRecommended = nil
        return nil
    end
    local inCombat = isPlayerInCombat()
    if not inCombat and not preCombatEnabled() then
        lastRecommended = nil
        return nil
    end

    local now = getNow()
    local hudSet
    if slotSpellIDs then
        hudSet = RotationAdvisor.BuildSlotLookup(slotSpellIDs, reusableSlotLookup)
    end
    local onlyHUD = onlyOnHUDEnabled() and hudSet ~= nil

    -- Tier 0: Optional Blizzard native C_AssistedCombat when available & source == "auto"
    if getSource() == "auto" and C_AssistedCombat and type(C_AssistedCombat.GetNextCastSpell) == "function" then
        local avail = true
        if type(C_AssistedCombat.IsAvailable) == "function" then
            local a = Safe.call(C_AssistedCombat.IsAvailable)
            avail = Safe.readable(a) and a == true
        end
        if avail then
            local nativeID = Safe.call(C_AssistedCombat.GetNextCastSpell, false)
            if Safe.validID(nativeID) then
                local nm, ic = ClassInfo.spellInfo(nativeID)
                local onHUD = (not onlyHUD) or hudSet.byID[nativeID] or (nm and hudSet.byName[nm])
                if onHUD then
                    lastRecommended = {
                        id = nativeID,
                        baseID = nativeID,
                        name = nm or tostring(nativeID),
                        icon = ic,
                        reason = "暴雪原生推荐",
                        source = "native",
                    }
                    return lastRecommended, lastRecommended
                end
            end
        end
    end

    -- Tier 1 + Tier 2 + Tier 3: Compiled Forever 1.60.1 APL (ZERO SpellBook scan!)
    local rules, specKey = ensureCompiledRules()
    local effMode = getEffectiveMode(now, specKey)

    local globalBest, hudBest

    for i = 1, #rules do
        local entry = rules[i]
        local rule = entry.rule
        if rule.mode == "both" or rule.mode == effMode then
            local castID = entry.castID
            local matchedSlot = findMatchingSlotObj(entry, slotObjByID, slotObjByName)
            local onCD = isEntryOnCooldown(entry, now, matchedSlot)
            local overlay = not onCD and isSpellOverlayGlowing(entry) or false
            local usable, insuff
            if not onCD then usable, insuff = checkSpellUsable(castID) end
            local inRange
            if not onCD and rule.when ~= "selfBuffMissing" then
                inRange = checkSpellInRange(castID)
            end

            local pass = false
            local reason = ""

            if not onCD and (rule.when == "selfBuffMissing" or inRange ~= false) then
                if rule.when == "opener" then
                    local inMelee = (type(CheckInteractDistance) == "function")
                        and Safe.call(CheckInteractDistance, "target", 3) == true
                    if inRange == true and not inMelee and usable ~= false then
                        pass = true
                        reason = "起手接怪"
                    end
                elseif rule.when == "reactive" then
                    if overlay or (usable == true and not insuff) then
                        pass = true
                        reason = overlay and "触发高亮" or "斩杀/可用"
                    end
                elseif rule.when == "proc" then
                    if overlay and usable ~= false then
                        pass = true
                        reason = "触发高亮"
                    end
                elseif rule.when == "selfBuffMissing" then
                    if usable ~= false and isSelfBuffNeedingRefresh(entry, now) then
                        pass = true
                        reason = "补自身增益"
                    end
                elseif rule.when == "debuffMissing" then
                    if usable ~= false then
                        local active, rem = getTargetDebuffState(entry, now)
                        if not active or rem <= (rule.refresh or 3) then
                            pass = true
                            reason = "补目标减益"
                        end
                    end
                elseif rule.when == "debuffStacks" then
                    if usable ~= false then
                        local active, rem, stacks = getTargetDebuffState(entry, now)
                        if not active or stacks < (rule.maxStacks or 5) or rem <= (rule.refresh or 5) then
                            pass = true
                            reason = "叠层"
                        end
                    end
                elseif rule.when == "cdReady" then
                    if usable ~= false and (inCombat or overlay) then
                        pass = true
                        reason = "核心冷却就绪"
                    end
                elseif rule.when == "filler" then
                    if usable ~= false and inCombat then
                        pass = true
                        reason = "常规填充"
                    end
                end
            end

            if pass then
                local rec = {
                    id = castID,
                    baseID = rule.id,
                    name = entry.name,
                    icon = entry.icon,
                    reason = reason,
                    source = "tigerhud",
                    auraIDs = entry.auraIDs,
                }
                if not globalBest then globalBest = rec end
                if hudSet and not hudBest and slotSetMatchesEntry(hudSet, entry) then
                    hudBest = rec
                end
                if globalBest and (not onlyHUD or hudBest) then break end
            end
        end
    end

    local chosen
    if onlyHUD then
        chosen = hudBest
    else
        chosen = globalBest
    end
    lastRecommended = chosen
    return chosen, globalBest
end

function RotationAdvisor.MatchesTile(rec, tileSpellID)
    if not rec or not Safe.validID(tileSpellID) then return false end
    if rec.id == tileSpellID or rec.baseID == tileSpellID then return true end
    if rec.auraIDs and rec.auraIDs[tileSpellID] then return true end
    local tileName = select(1, ClassInfo.spellInfo(tileSpellID))
    if tileName and rec.name and tileName == rec.name then return true end
    return false
end

-- === Restrained, Crisp High-Clarity Glow (Zero Per-Frame Layout Mutations = Zero Lag!) ===

local GLOW_PALETTES = {
    gold = {
        label = "温润亮金",
        rim   = {1.00, 0.93, 0.56},
        core  = {1.00, 0.98, 0.84},
        bloom = {1.00, 0.78, 0.24},
    },
    cyan = {
        label = "清冷青蓝",
        rim   = {0.26, 0.90, 0.98},
        core  = {0.82, 0.99, 1.00},
        bloom = {0.14, 0.78, 0.96},
    },
    crimson = {
        label = "暗绯红",
        rim   = {0.98, 0.38, 0.24},
        core  = {1.00, 0.86, 0.72},
        bloom = {0.96, 0.28, 0.14},
    },
}

local function getGlowStyle()
    local s = DB.Get("hud", "rotationGlowStyle", "gold")
    return GLOW_PALETTES[s] and s or "gold"
end

local function applyGlowPalette(glow)
    if not glow then return end
    local style = getGlowStyle()
    local pal = GLOW_PALETTES[style] or GLOW_PALETTES.gold
    if glow.halo then glow.halo:SetVertexColor(pal.bloom[1], pal.bloom[2], pal.bloom[3], 0.60) end
    if glow.bars then
        for i = 1, #glow.bars do
            glow.bars[i]:SetColorTexture(pal.rim[1], pal.rim[2], pal.rim[3], 0.98)
        end
    end
    if glow.corners then
        for i = 1, #glow.corners do
            glow.corners[i]:SetColorTexture(pal.core[1], pal.core[2], pal.core[3], 0.95)
        end
    end
    glow.appliedStyle = style
end

function RotationAdvisor.AttachTileGlow(slot, button)
    if not slot or not button or slot.rotationGlow then return slot and slot.rotationGlow end
    local glow = CreateFrame("Frame", nil, button)
    glow:SetAllPoints(button)
    glow:EnableMouse(false)
    if type(button.GetFrameLevel) == "function" then
        glow:SetFrameLevel(button:GetFrameLevel() + 5)
    end

    -- Layer 1: Subtle 1px dark outer hairline separating highlight cleanly from SlotFrame.tga
    local function shadowEdge(p1, p2, ox1, oy1, ox2, oy2, w, h)
        local s = glow:CreateTexture(nil, "OVERLAY", nil, 4)
        s:SetColorTexture(0, 0, 0, 0.78)
        s:SetPoint(p1, glow, p1, ox1, oy1)
        s:SetPoint(p2, glow, p2, ox2, oy2)
        if w then s:SetWidth(w) end
        if h then s:SetHeight(h) end
    end
    shadowEdge("TOPLEFT", "TOPRIGHT", -2, 2, 2, 2, nil, 3.5)
    shadowEdge("BOTTOMLEFT", "BOTTOMRIGHT", -2, -2, 2, -2, nil, 3.5)
    shadowEdge("TOPLEFT", "BOTTOMLEFT", -2, 2, -2, -2, 3.5, nil)
    shadowEdge("TOPRIGHT", "BOTTOMRIGHT", 2, 2, 2, -2, 3.5, nil)

    -- Layer 2: Restrained soft outer aura (-10/+10px, calm breathing, zero neon glare)
    local halo = glow:CreateTexture(nil, "OVERLAY", nil, 5)
    halo:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    halo:SetBlendMode("ADD")
    halo:SetPoint("TOPLEFT", glow, "TOPLEFT", -10, 10)
    halo:SetPoint("BOTTOMRIGHT", glow, "BOTTOMRIGHT", 10, -10)

    -- Layer 3: Crisp 2.5px high-clarity outer border rim (scales cleanly to any icon size!)
    local bars = {}
    local function rimEdge(p1, p2, ox1, oy1, ox2, oy2, w, h)
        local t = glow:CreateTexture(nil, "OVERLAY", nil, 6)
        t:SetPoint(p1, glow, p1, ox1, oy1)
        t:SetPoint(p2, glow, p2, ox2, oy2)
        if w then t:SetWidth(w) end
        if h then t:SetHeight(h) end
        bars[#bars + 1] = t
    end
    rimEdge("TOPLEFT", "TOPRIGHT", -1, 1, 1, 1, nil, 2.5)
    rimEdge("BOTTOMLEFT", "BOTTOMRIGHT", -1, -1, 1, -1, nil, 2.5)
    rimEdge("TOPLEFT", "BOTTOMLEFT", -1, 1, -1, -1, 2.5, nil)
    rimEdge("TOPRIGHT", "BOTTOMRIGHT", 1, 1, 1, -1, 2.5, nil)

    -- Layer 4: Subtle bright corner ticks (5x2px)
    local corners = {}
    local function cornerCap(pt, ox, oy, w, h)
        local c = glow:CreateTexture(nil, "OVERLAY", nil, 7)
        c:SetPoint(pt, glow, pt, ox, oy)
        c:SetSize(w, h)
        corners[#corners + 1] = c
    end
    cornerCap("TOPLEFT", -1, 1, 5, 2);     cornerCap("TOPLEFT", -1, 1, 2, 5)
    cornerCap("TOPRIGHT", 1, 1, 5, 2);     cornerCap("TOPRIGHT", 1, 1, 2, 5)
    cornerCap("BOTTOMLEFT", -1, -1, 5, 2); cornerCap("BOTTOMLEFT", -1, -1, 2, 5)
    cornerCap("BOTTOMRIGHT", 1, -1, 5, 2); cornerCap("BOTTOMRIGHT", 1, -1, 2, 5)

    glow.halo = halo
    glow.bars = bars
    glow.corners = corners
    applyGlowPalette(glow)
    glow:Hide()
    slot.rotationGlow = glow
    registeredGlows[#registeredGlows + 1] = glow
    return glow
end

function RotationAdvisor.SetTileGlowing(slot, active)
    if not slot or not slot.rotationGlow then return end
    local glow = slot.rotationGlow
    if active then
        if glow.appliedStyle ~= getGlowStyle() then applyGlowPalette(glow) end
        if not glow:IsShown() then
            glow:Show()
            activeGlowCount = activeGlowCount + 1
        end
    else
        if glow:IsShown() then
            glow:Hide()
            activeGlowCount = math.max(0, activeGlowCount - 1)
        end
    end
end

function RotationAdvisor.HasActiveGlow()
    return activeGlowCount > 0
end

-- Pure SetAlpha breathing (ZERO ClearAllPoints/SetPoint/SetSize calls = zero C++ layout cost!)
function RotationAdvisor.PulseGlows(now)
    if activeGlowCount <= 0 then return end
    local wave = 0.5 + 0.5 * math.sin((now or 0) * 3.2)
    local haloAlpha = 0.34 + 0.32 * wave
    local rimAlpha = 0.76 + 0.24 * wave
    local curStyle = getGlowStyle()
    for i = 1, #registeredGlows do
        local glow = registeredGlows[i]
        if glow:IsShown() then
            if glow.appliedStyle ~= curStyle then applyGlowPalette(glow) end
            if glow.halo then glow.halo:SetAlpha(haloAlpha) end
            if glow.bars then
                for j = 1, #glow.bars do glow.bars[j]:SetAlpha(rimAlpha) end
            end
        end
    end
end

-- === Compact Auto / ST / AOE Toggle Pill Below Center Orb + Optional Preview Badge ===

local function styleControlWidget(ctrl, globalBest)
    if not ctrl then return end
    local enabled = isEnabled()
    local mode = getMode()
    local effMode, enemies = getEffectiveMode(getNow(), compiledSpecKey)
    local swingBelow = DB.Get("hud", "swingShowTime", true) == true
        and DB.Get("hud", "swingTimePos", "bottom") == "below"

    if ctrl.pill then
        ctrl.pill:SetShown(enabled)
        if enabled then
            local isMonitor = ctrl.hud and ctrl.hud.activeMode == "monitorOnly"
            local anchorKey = isMonitor and (ctrl.hud.compactResource and ctrl.hud.compactResource:IsShown() and "monBar" or "monTop") or (swingBelow and "orbLow" or "orbHi")
            if ctrl.lastAnchorKey ~= anchorKey then
                ctrl.lastAnchorKey = anchorKey
                ctrl.pill:ClearAllPoints()
                if anchorKey == "monBar" and ctrl.hud.compactResource then
                    ctrl.pill:SetSize(34, 16)
                    ctrl.pill:SetPoint("RIGHT", ctrl.hud.compactResource, "RIGHT", -2, 0)
                    if type(ctrl.hud.compactResource.GetFrameLevel) == "function" then
                        ctrl.pill:SetFrameLevel(ctrl.hud.compactResource:GetFrameLevel() + 10)
                    end
                elseif anchorKey == "monTop" then
                    ctrl.pill:SetSize(34, 16)
                    ctrl.pill:SetPoint("BOTTOMRIGHT", ctrl.hud, "TOPRIGHT", 0, 2)
                else
                    ctrl.pill:SetSize(36, 18)
                    ctrl.pill:SetPoint("TOP", ctrl.orb, "BOTTOM", 0, swingBelow and -18 or -3)
                    if type(ctrl.orb.GetFrameLevel) == "function" then
                        ctrl.pill:SetFrameLevel(ctrl.orb:GetFrameLevel() + 8)
                    end
                end
                ctrl.badgeAnchored = false
            end
            local label, rBg, gBg, bBg, rTxt, gTxt, bTxt
            if mode == "auto" then
                if effMode == "aoe" then
                    label = "群" .. tostring(math.min(9, enemies))
                    rBg, gBg, bBg = 0.42, 0.17, 0.06
                    rTxt, gTxt, bTxt = 1.0, 0.76, 0.36
                else
                    label = "自"
                    rBg, gBg, bBg = 0.13, 0.12, 0.09
                    rTxt, gTxt, bTxt = 0.84, 0.92, 0.76
                end
            elseif mode == "aoe" then
                label = "群"
                rBg, gBg, bBg = 0.45, 0.16, 0.06
                rTxt, gTxt, bTxt = 1.0, 0.72, 0.35
            else
                label = "单"
                rBg, gBg, bBg = 0.14, 0.11, 0.07
                rTxt, gTxt, bTxt = 1.0, 0.88, 0.56
            end
            if ctrl.lastPillLabel ~= label then
                ctrl.lastPillLabel = label
                ctrl.pill.bg:SetColorTexture(rBg, gBg, bBg, 0.90)
                ctrl.pill.text:SetText(label)
                ctrl.pill.text:SetTextColor(rTxt, gTxt, bTxt)
            end
        end
    end

    if ctrl.badge then
        local show = enabled and showBadgeEnabled() and globalBest ~= nil
        ctrl.badge:SetShown(show)
        RotationAdvisor.SetTileGlowing(ctrl.badge, show)
        if show then
            if not ctrl.badgeAnchored then
                ctrl.badgeAnchored = true
                ctrl.badge:ClearAllPoints()
                if ctrl.hud and ctrl.hud.activeMode == "monitorOnly" then
                    ctrl.badge:SetPoint("RIGHT", ctrl.hud, "LEFT", -10, 0)
                else
                    ctrl.badge:SetPoint("TOP", ctrl.pill, "BOTTOM", 0, -6)
                end
            end
            if ctrl.lastBadgeID ~= globalBest.id then
                ctrl.lastBadgeID = globalBest.id
                ctrl.badge.icon:SetTexture(globalBest.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
                ctrl.badge.label:SetText(globalBest.name or "")
            end
            local pal = GLOW_PALETTES[getGlowStyle()] or GLOW_PALETTES.gold
            if ctrl.badge.frame then
                ctrl.badge.frame:SetVertexColor(pal.rim[1], pal.rim[2], pal.rim[3], 1)
            end
        else
            ctrl.lastBadgeID = nil
        end
    end
end

function RotationAdvisor.AttachHUDControls(hud, orb)
    if not hud or not orb then return nil end
    if hud.rotationControls then return hud.rotationControls end

    -- Plain non-secure Button so player can cycle Auto / ST / AOE even IN COMBAT with zero taint!
    local pill = CreateFrame("Button", nil, hud)
    pill:SetSize(36, 18)
    pill:SetPoint("TOP", orb, "BOTTOM", 0, -3)
    if type(orb.GetFrameLevel) == "function" then
        pill:SetFrameLevel(orb:GetFrameLevel() + 8)
    end
    pill:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local bg = pill:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.14, 0.11, 0.07, 0.90)
    local border = pill:CreateTexture(nil, "OVERLAY")
    border:SetAllPoints()
    border:SetTexture(MEDIA .. "SlotFrame.tga")
    border:SetVertexColor(0.92, 0.76, 0.42, 0.95)
    local text = pill:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("CENTER", 0, 0)
    text:SetText("自")
    pill.bg, pill.text = bg, text
    pill:SetScript("OnClick", function()
        TigerHUD.toggleRotationMode()
    end)
    pill:SetScript("OnEnter", function(self)
        if GameTooltip then
            local m = getMode()
            local eff, cnt = getEffectiveMode(getNow(), compiledSpecKey)
            local modeText = (m == "auto")
                and ("自动识别（当前：" .. (eff == "aoe" and "群体" or "单体") .. "，探测 " .. cnt .. " 敌）")
                or (m == "aoe" and "手动群体 (AOE)" or "手动单体 (ST)")
            local src = RotationAdvisor.SOURCES[compiledSpecKey] or "wowsims/forever"
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:SetText("TigerHUD 战斗循环：" .. modeText)
            GameTooltip:AddLine("数据来源：" .. src, 0.72, 0.90, 1.00)
            GameTooltip:AddLine("点击循环切换：自动 → 单体 → 群体", 0.92, 0.86, 0.72)
            GameTooltip:AddLine("自动多目标基于可见敌对姓名板（需按 V 开启）", 0.76, 0.72, 0.62)
            GameTooltip:AddLine("命令：/thud rot [auto|st|aoe|debug]", 0.68, 0.64, 0.54)
            GameTooltip:Show()
        end
    end)
    pill:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

    local badge = CreateFrame("Frame", nil, hud)
    badge:SetSize(42, 42)
    badge:EnableMouse(false)
    local bbg = badge:CreateTexture(nil, "BACKGROUND")
    bbg:SetAllPoints(); bbg:SetColorTexture(0.06, 0.05, 0.05, 0.95)
    local icon = badge:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 3, -3); icon:SetPoint("BOTTOMRIGHT", -3, 3)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local bframe = badge:CreateTexture(nil, "OVERLAY")
    bframe:SetAllPoints(); bframe:SetTexture(MEDIA .. "SlotFrame.tga")
    bframe:SetVertexColor(1.0, 0.93, 0.56, 1)
    local label = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("TOP", badge, "BOTTOM", 0, -3)
    label:SetShadowColor(0, 0, 0, 1); label:SetShadowOffset(1, -1)
    badge.icon, badge.label, badge.frame = icon, label, bframe
    RotationAdvisor.AttachTileGlow(badge, badge)
    badge:Hide()

    local ctrl = {hud = hud, orb = orb, pill = pill, badge = badge}
    hud.rotationControls = ctrl
    attachedControls[#attachedControls + 1] = ctrl
    styleControlWidget(ctrl, nil)
    return ctrl
end

local reusableSlotIDs = {}

function RotationAdvisor.UpdateHUD(hud, slots, getSpellIDFn)
    if not hud or not slots then return nil end
    wipeTable(reusableSlotIDs)
    wipeTable(reusableSlotObjByID)
    wipeTable(reusableSlotObjByName)

    for i = 1, #slots do
        local slot = slots[i]
        local id = getSpellIDFn(slot)
        if Safe.validID(id) then
            reusableSlotIDs[#reusableSlotIDs + 1] = id
            reusableSlotObjByID[id] = slot
            local nm = select(1, ClassInfo.spellInfo(id))
            if type(nm) == "string" and nm ~= "" then reusableSlotObjByName[nm] = slot end
        end
    end

    local chosen, globalBest = RotationAdvisor.Evaluate(reusableSlotIDs, reusableSlotObjByID, reusableSlotObjByName)
    local highlighted = false
    for i = 1, #slots do
        local slot = slots[i]
        local id = getSpellIDFn(slot)
        local match = (not highlighted) and chosen ~= nil and RotationAdvisor.MatchesTile(chosen, id)
        if match then highlighted = true end
        RotationAdvisor.SetTileGlowing(slot, match)
    end
    if hud.rotationControls then
        styleControlWidget(hud.rotationControls, globalBest)
    end
    return chosen, globalBest
end

function RotationAdvisor.RefreshControls()
    for i = 1, #registeredGlows do
        applyGlowPalette(registeredGlows[i])
    end
    for i = 1, #attachedControls do
        attachedControls[i].lastPillLabel = nil
        attachedControls[i].lastAnchorKey = nil
        styleControlWidget(attachedControls[i], lastRecommended)
    end
end

-- Read-only cast-intent recorder (for Secret spellID backup in 16001 combat)
function RotationAdvisor.NotifyIntentSpell(spellID)
    if Safe.validID(spellID) then
        lastIntentSpellID = spellID
        lastIntentAt = getNow()
    end
end

local function installActionPressHooks()
    if pressHooksInstalled or type(hooksecurefunc) ~= "function" then return end
    pressHooksInstalled = true
    local function recordAction(action)
        if not Safe.finite(action) or action <= 0 then return end
        local getInfo = (C_ActionBar and type(C_ActionBar.GetActionInfo) == "function" and C_ActionBar.GetActionInfo)
            or (type(GetActionInfo) == "function" and GetActionInfo)
        if type(getInfo) ~= "function" then return end
        local kind, id = Safe.call2(getInfo, action)
        if not Safe.readable(kind) then return end
        if kind == "spell" and Safe.validID(id) then
            RotationAdvisor.NotifyIntentSpell(id)
        elseif kind == "macro" and Safe.validID(id) and type(GetMacroSpell) == "function" then
            local macroSpell = Safe.call(GetMacroSpell, id)
            if Safe.validID(macroSpell) then
                RotationAdvisor.NotifyIntentSpell(macroSpell)
            end
        end
    end
    if type(_G.ActionButtonDown) == "function" then
        pcall(hooksecurefunc, "ActionButtonDown", function(index)
            if not Safe.finite(index) then return end
            local btn = _G["ActionButton" .. index]
            local act = btn and Safe.call(btn.GetAttribute, btn, "action")
            if Safe.finite(act) then recordAction(act) end
        end)
    end
    if type(_G.MultiActionButtonDown) == "function" then
        pcall(hooksecurefunc, "MultiActionButtonDown", function(barName, index)
            if not Safe.readable(barName) or not Safe.finite(index) then return end
            local btn = _G[barName .. "Button" .. index]
            local act = btn and Safe.call(btn.GetAttribute, btn, "action")
            if Safe.finite(act) then recordAction(act) end
        end)
    end
end

-- === Public API ===

function TigerHUD.setRotationGlowStyle(style)
    if not GLOW_PALETTES[style] then return false end
    DB.Set("hud", "rotationGlowStyle", style)
    RotationAdvisor.RefreshControls()
    return true
end

function TigerHUD.getRotationGlowStyle()
    return getGlowStyle()
end

function TigerHUD.setRotationMode(mode)
    if mode ~= "auto" and mode ~= "st" and mode ~= "aoe" then return false end
    DB.Set("hud", "rotationMode", mode)
    lastEnemyScan = -1
    RotationAdvisor.RefreshControls()
    return true
end

function TigerHUD.toggleRotationMode()
    local cur = getMode()
    local nextMode = (cur == "auto" and "st") or (cur == "st" and "aoe") or "auto"
    TigerHUD.setRotationMode(nextMode)
    local names = {
        auto = "|cffb4f0a0自动识别多目标 (Auto)|r",
        st   = "|cffffd166手动单体 (ST)|r",
        aoe  = "|cffff9040手动群体 (AOE)|r",
    }
    Safe.print("战斗循环模式已切换为：" .. (names[nextMode] or nextMode))
    return nextMode
end

function TigerHUD.getRotationState()
    local _, specKey = ensureCompiledRules()
    local effMode, enemies = getEffectiveMode(getNow(), specKey)
    return {
        enabled = isEnabled(),
        mode = getMode(),
        effectiveMode = effMode,
        enemyCount = enemies,
        source = getSource(),
        glowStyle = getGlowStyle(),
        onlyOnHUD = onlyOnHUDEnabled(),
        showBadge = showBadgeEnabled(),
        specKey = specKey,
        aplSource = RotationAdvisor.SOURCES[specKey] or "unknown",
        wowsimsCommit = RotationAdvisor.WOWSIMS_COMMIT,
        compiledRuleCount = #compiledRules,
        recommendedID = lastRecommended and lastRecommended.id or nil,
        recommendedName = lastRecommended and lastRecommended.name or nil,
        recommendedReason = lastRecommended and lastRecommended.reason or nil,
        recommendedSource = lastRecommended and lastRecommended.source or nil,
    }
end

function TigerHUD.printRotationDebug()
    local now = getNow()
    local rules, specKey = ensureCompiledRules()
    local effMode, enemies = getEffectiveMode(now, specKey)
    Safe.print(string.format("循环诊断 · 专精=%s | 来源=%s", tostring(specKey), tostring(RotationAdvisor.SOURCES[specKey] or "unknown")))
    Safe.print(string.format("  模式=%s(生效:%s, 敌对姓名板=%d) | 已学规则=%d | 当前推荐=%s",
        getMode(), effMode, enemies, #rules,
        lastRecommended and (lastRecommended.name .. "(" .. tostring(lastRecommended.id) .. ")") or "无"))
    for i = 1, #rules do
        local e = rules[i]
        local realSt = probeRealCooldown(e.castID, e.rule.id, now)
        local shRem = shadowCD[e.rule.id] and math.max(0, shadowCD[e.rule.id] - now) or 0
        local usable = checkSpellUsable(e.castID)
        Safe.print(string.format("  [%d] %s(%d) mode=%s baseCD=%.1fs realCD=%s shadow=%.1fs usable=%s",
            i, e.name, e.castID, e.rule.mode, e.baseCD or 0, realSt, shRem, tostring(usable)))
    end
end

-- === Event Handling (Compiled Cache + Cooldown Sync + Cast Ledger + Nameplate Counter) ===

local function commitCastToLedger(spellID, now)
    if not Safe.validID(spellID) then return end
    local spellName = select(1, ClassInfo.spellInfo(spellID))
    local rules = ensureCompiledRules()
    for i = 1, #rules do
        local entry = rules[i]
        local rule = entry.rule
        if compiledEntryMatchesSpell(entry, spellID, spellName) then
            local cdSec = entry.baseCD or rule.cd or 0
            if cdSec > 0 then
                shadowCD[rule.id] = now + cdSec
            end
            if rule.when == "selfBuffMissing" and rule.dur and rule.dur > 0 then
                shadowSelfBuff[rule.id] = now + rule.dur
            elseif (rule.when == "debuffMissing" or rule.when == "debuffStacks") and rule.dur and rule.dur > 0 then
                local prev = shadowTargetDebuff[rule.id]
                local prevStacks = (prev and prev.expires > now) and (prev.stacks or 1) or 0
                local nextStacks = math.min(rule.maxStacks or 1, prevStacks + 1)
                if not prev then prev = {}; shadowTargetDebuff[rule.id] = prev end
                prev.expires = now + rule.dur
                prev.stacks = nextStacks
            end
            if rule.when == "reactive" or rule.when == "proc" then
                overlayActive[spellID] = nil
                overlayActive[rule.id] = nil
                if spellName then overlayActive[spellName] = nil end
            end
        end
    end
end

local driver = CreateFrame("Frame")
for _, ev in ipairs({
    "PLAYER_LOGIN",
    "PLAYER_ENTERING_WORLD",
    "SPELLS_CHANGED",
    "PLAYER_LEVEL_UP",
    "TRAIT_CONFIG_UPDATED",
    "ACTIVE_COMBAT_CONFIG_CHANGED",
    "PLAYER_TALENT_UPDATE",
    "SPELL_UPDATE_COOLDOWN",
    "PLAYER_TARGET_CHANGED",
    "PLAYER_REGEN_DISABLED",
    "PLAYER_REGEN_ENABLED",
    "PLAYER_DEAD",
    "SPELL_ACTIVATION_OVERLAY_GLOW_SHOW",
    "SPELL_ACTIVATION_OVERLAY_GLOW_HIDE",
    "NAME_PLATE_UNIT_ADDED",
    "NAME_PLATE_UNIT_REMOVED",
}) do
    pcall(driver.RegisterEvent, driver, ev)
end
if type(driver.RegisterUnitEvent) == "function" then
    pcall(driver.RegisterUnitEvent, driver, "UNIT_SPELLCAST_SUCCEEDED", "player")
    pcall(driver.RegisterUnitEvent, driver, "UNIT_SPELLCAST_SENT", "player")
else
    pcall(driver.RegisterEvent, driver, "UNIT_SPELLCAST_SUCCEEDED")
    pcall(driver.RegisterEvent, driver, "UNIT_SPELLCAST_SENT")
end

driver:SetScript("OnEvent", function(_, event, arg1, arg2, arg3, arg4)
    local now = getNow()

    if event == "PLAYER_LOGIN" then
        compiledDirty = true
        installActionPressHooks()
        syncReadableCooldowns(now)
    elseif event == "PLAYER_ENTERING_WORLD" then
        compiledDirty = true
        wipeTable(activeNameplates)
        lastEnemyScan = -1
        syncReadableCooldowns(now)
    elseif event == "SPELLS_CHANGED" or event == "PLAYER_LEVEL_UP"
        or event == "TRAIT_CONFIG_UPDATED" or event == "ACTIVE_COMBAT_CONFIG_CHANGED"
        or event == "PLAYER_TALENT_UPDATE" then
        compiledDirty = true
    elseif event == "SPELL_UPDATE_COOLDOWN" or event == "PLAYER_REGEN_DISABLED" then
        syncReadableCooldowns(now)
    elseif event == "UNIT_SPELLCAST_SENT" then
        if Safe.readable(arg1) and arg1 == "player" and Safe.validID(arg4) then
            lastSentSpellID = arg4
            lastSentAt = now
        end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if not Safe.readable(arg1) or arg1 ~= "player" then return end
        local spellID = Safe.readable(arg3) and arg3 or nil
        if not Safe.validID(spellID) then
            -- Backup when 16001 combat marks UNIT_SPELLCAST_SUCCEEDED spellID Secret!
            if Safe.validID(lastSentSpellID) and (now - lastSentAt) <= 0.6 then
                spellID = lastSentSpellID
            elseif Safe.validID(lastIntentSpellID) and (now - lastIntentAt) <= 0.6 then
                spellID = lastIntentSpellID
            end
        end
        if Safe.validID(spellID) then
            commitCastToLedger(spellID, now)
        end
        syncReadableCooldowns(now)
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        if Safe.readable(arg1) and type(arg1) == "string" then
            activeNameplates[arg1] = true
            lastEnemyScan = -1
        end
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        if Safe.readable(arg1) and type(arg1) == "string" then
            activeNameplates[arg1] = nil
            lastEnemyScan = -1
        end
    elseif event == "PLAYER_TARGET_CHANGED" then
        wipeTable(shadowTargetDebuff)
        lastEnemyScan = -1
    elseif event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_DEAD" then
        wipeTable(shadowTargetDebuff)
        wipeTable(overlayActive)
        if event == "PLAYER_DEAD" then wipeTable(shadowSelfBuff) end
        syncReadableCooldowns(now)
    elseif event == "SPELL_ACTIVATION_OVERLAY_GLOW_SHOW" then
        local sid = Safe.readable(arg1) and arg1 or nil
        if Safe.validID(sid) then
            overlayActive[sid] = true
            local nm = select(1, ClassInfo.spellInfo(sid))
            if nm then overlayActive[nm] = true end
        end
    elseif event == "SPELL_ACTIVATION_OVERLAY_GLOW_HIDE" then
        local sid = Safe.readable(arg1) and arg1 or nil
        if Safe.validID(sid) then
            overlayActive[sid] = nil
            local nm = select(1, ClassInfo.spellInfo(sid))
            if nm then overlayActive[nm] = nil end
        end
    end
end)

Events.On("RotationAdvisor", "SETTINGS_CHANGED", function(section)
    if section == "hud" then RotationAdvisor.RefreshControls() end
end)
Events.On("RotationAdvisor", "PROFILE_CHANGED", function()
    compiledDirty = true
    RotationAdvisor.RefreshControls()
end)

TigerHUD.Module.Register("hud.rotation", {
    domain = "hud",
    title = "内置战斗循环与下一步高亮",
    isEnabled = isEnabled,
    GetDiagnostics = TigerHUD.getRotationState,
})
