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
local LayoutEdit = TigerHUD.LayoutEdit
local Theme = TigerHUD.Theme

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
        minTTD = opts.minTTD,
    }
end

-- Tactical survival / interrupt / panic-CC rule constructor (auto-disabled inside Raids!).
--   kind:  "emergency" | "interrupt" | "defensive" | "selfHeal" | "panicCC"
--   scope: "openWorld" (open world only) | "nonRaid" (open world + 5-man dungeon/PvP, NEVER raid)
local function T(id, zh, en, kind, opts)
    opts = opts or {}
    return {
        id = id,
        zh = zh,
        en = en,
        kind = kind,
        scope = opts.scope or ((kind == "interrupt" or kind == "emergency") and "nonRaid" or "openWorld"),
        hpBelow = opts.hpBelow,
        cd = opts.cd or 0,
        buffDur = opts.buffDur or 0,
        nonBoss = opts.nonBoss == true or (kind == "panicCC"),
        minEnemies = opts.minEnemies or 1,
        requireID = opts.requireID,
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
            R(772,    "撕裂",     "Rend",               "debuffMissing",   {dur = 15, refresh = 2, minTTD = 15}),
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
            R(772,     "撕裂",     "Rend",             "debuffMissing",   {mode = "st", dur = 15, refresh = 2, minTTD = 15}),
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
            R(772,     "撕裂",     "Rend",             "debuffMissing",   {mode = "st", dur = 15, refresh = 2, minTTD = 15}),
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

-- Tactical survival / interrupt / panic-CC priority lists per class (all 9 Forever 1.60.1 classes).
-- Evaluated ONLY outside Raids (instanceType ~= "raid") when rotationSmartTactics is enabled.
RotationAdvisor.TACTICAL_RULES = {
    WARRIOR = {
        T(12975, "破釜沉舟", "Last Stand",         "emergency", {hpBelow = 0.30, cd = 180}),
        T(871,   "盾墙",     "Shield Wall",        "emergency", {hpBelow = 0.28, cd = 300}),
        T(6552,  "拳击",     "Pummel",             "interrupt", {cd = 10}),
        T(72,    "盾击",     "Shield Bash",        "interrupt", {cd = 12}),
        T(12809, "震荡猛击", "Concussion Blow",    "interrupt", {cd = 45, scope = "openWorld", nonBoss = true}),
        T(2565,  "盾牌格挡", "Shield Block",       "defensive", {hpBelow = 0.52, cd = 5, buffDur = 5}),
        T(20230, "反击风暴", "Retaliation",        "defensive", {hpBelow = 0.42, cd = 300, minEnemies = 2}),
        T(12809, "震荡猛击", "Concussion Blow",    "panicCC",   {hpBelow = 0.38, cd = 45}),
        T(5246,  "破胆怒吼", "Intimidating Shout", "panicCC",   {hpBelow = 0.28, cd = 180}),
    },
    PALADIN = {
        T(633,   "圣疗术",   "Lay on Hands",       "emergency", {hpBelow = 0.22, cd = 1200}),
        T(642,   "圣盾术",   "Divine Shield",      "emergency", {hpBelow = 0.28, cd = 300}),
        T(498,   "圣佑术",   "Divine Protection",  "defensive", {hpBelow = 0.38, cd = 300}),
        T(853,   "制裁之锤", "Hammer of Justice",  "interrupt", {cd = 60, nonBoss = true}),
        T(853,   "制裁之锤", "Hammer of Justice",  "panicCC",   {hpBelow = 0.40, cd = 60}),
    },
    HUNTER = {
        T(19263, "威慑",     "Deterrence",         "emergency", {hpBelow = 0.35, cd = 300}),
        T(19503, "驱散射击", "Scatter Shot",       "interrupt", {cd = 30, nonBoss = true}),
        T(19577, "胁迫",     "Intimidation",       "interrupt", {cd = 60, nonBoss = true}),
        T(19577, "胁迫",     "Intimidation",       "panicCC",   {hpBelow = 0.40, cd = 60}),
        T(19503, "驱散射击", "Scatter Shot",       "panicCC",   {hpBelow = 0.35, cd = 30}),
    },
    ROGUE = {
        T(5277,  "闪避",     "Evasion",            "emergency", {hpBelow = 0.38, cd = 300, buffDur = 15}),
        T(1766,  "脚踢",     "Kick",               "interrupt", {cd = 10}),
        T(1776,  "凿击",     "Gouge",              "interrupt", {cd = 10, scope = "openWorld", nonBoss = true}),
        T(408,   "肾击",     "Kidney Shot",        "panicCC",   {hpBelow = 0.35, cd = 20}),
        T(1776,  "凿击",     "Gouge",              "panicCC",   {hpBelow = 0.30, cd = 10}),
    },
    PRIEST = {
        T(19236, "绝望祷言", "Desperate Prayer",   "emergency", {hpBelow = 0.35, cd = 600}),
        T(15487, "沉默",     "Silence",            "interrupt", {cd = 45}),
        T(17,    "真言术：盾","Power Word: Shield","defensive", {hpBelow = 0.55, cd = 4, buffDur = 30}),
        T(8122,  "心灵尖啸", "Psychic Scream",     "panicCC",   {hpBelow = 0.32, cd = 30}),
    },
    SHAMAN = {
        T(8042,  "地震术",   "Earth Shock",        "interrupt", {cd = 6}),
        T(8004,  "次级治疗波","Lesser Healing Wave","selfHeal", {hpBelow = 0.42, cd = 0}),
        T(331,   "治疗波",   "Healing Wave",       "selfHeal",  {hpBelow = 0.35, cd = 0}),
        T(5730,  "石爪图腾", "Stoneclaw Totem",    "defensive", {hpBelow = 0.45, cd = 30}),
    },
    MAGE = {
        T(11958, "寒冰屏障", "Ice Block",          "emergency", {hpBelow = 0.22, cd = 300}),
        T(2139,  "法术反制", "Counterspell",       "interrupt", {cd = 30}),
        T(11426, "寒冰护体", "Ice Barrier",        "defensive", {hpBelow = 0.65, cd = 30, buffDur = 60}),
        T(122,   "冰霜新星", "Frost Nova",         "panicCC",   {hpBelow = 0.42, cd = 25}),
        T(1463,  "法力护盾", "Mana Shield",        "defensive", {hpBelow = 0.32, cd = 0, buffDur = 60}),
    },
    WARLOCK = {
        T(6789,  "死亡缠绕", "Death Coil",         "emergency", {hpBelow = 0.38, cd = 120, nonBoss = true}),
        T(6789,  "死亡缠绕", "Death Coil",         "interrupt", {cd = 120, scope = "openWorld", nonBoss = true}),
        T(5484,  "恐惧嚎叫", "Howl of Terror",     "panicCC",   {hpBelow = 0.30, cd = 40}),
    },
    DRUID = {
        T(22812, "树皮术",   "Barkskin",           "emergency", {hpBelow = 0.38, cd = 60, buffDur = 12}),
        T(22842, "狂暴回复", "Frenzied Regeneration","emergency",{hpBelow = 0.35, cd = 180, buffDur = 10}),
        T(16979, "野性冲锋", "Feral Charge",       "interrupt", {cd = 15}),
        T(5211,  "重击",     "Bash",               "interrupt", {cd = 60, nonBoss = true}),
        T(8936,  "愈合",     "Regrowth",           "selfHeal",  {hpBelow = 0.42, cd = 0, buffDur = 21}),
        T(774,   "回春术",   "Rejuvenation",       "selfHeal",  {hpBelow = 0.50, cd = 0, buffDur = 12}),
        T(5211,  "重击",     "Bash",               "panicCC",   {hpBelow = 0.38, cd = 60}),
    },
}

-- === Runtime State (Zero-Allocation Hot Path + Compiled Rule Cache) ===
local overlayActive = {}       -- [spellID or name] = true
local shadowCD = {}            -- [ruleBaseID] = readyTimestamp
local shadowSelfBuff = {}      -- [ruleBaseID] = expiresTimestamp
local shadowTargetDebuff = {}  -- [ruleBaseID] = {expires = ts, stacks = n}
local lastRecommended = nil    -- {id, baseID, name, icon, reason, source, auraIDs}
local lastGlobalBest = nil     -- global best recommendation (used by standalone badge even if action zones hidden)
local lastSecondBest = nil     -- next-in-queue preview recommendation for 2-step floating prompt
local attachedControls = {}    -- mode pill + optional preview badge widgets
local standaloneCtrl = nil     -- singleton standalone badge control (works even when HUD is off / rotationOnly!)
local registeredGlows = {}     -- glowing tile widgets for calm alpha breathing
local activeGlowCount = 0      -- O(1) fast-path skip for PulseGlows when 0
local badgeUnlocked = false    -- LayoutEdit drag state for standalone recommended icon
local badgeDragging = false
local badgePendingDragStop = false

-- Compiled per-spec learned rules cache (rebuilt ONLY on SPELLS_CHANGED / talent / login!)
local compiledDirty = true
local compiledSpecKey = nil
local compiledRules = {}       -- array of {rule, castID, name, icon, baseCD, auraIDs}
local compiledTacticalRules = {} -- learned class tactical rules (interrupts / defensives / self-heals / panic CC)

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

-- Zero-allocation Target Time-To-Die (TTD) & health coverage tracker (Interface 16001 Secret-safe)
local targetTTD = {
    guid = nil,
    combatStartAt = nil,
    dmgStartTime = nil,
    dmgStartHP = nil,
    lastTime = 0,
    lastHP = nil,
    maxHP = nil,
    measuredDPS = nil,
    lastTTD = nil,
    cachedDPS = nil,
    cachedDPSAt = 0,
    cachedGroupSize = 1,
}

local function resetTargetTTDSample()
    targetTTD.guid = nil
    targetTTD.combatStartAt = nil
    targetTTD.dmgStartTime = nil
    targetTTD.dmgStartHP = nil
    targetTTD.lastTime = 0
    targetTTD.lastHP = nil
    targetTTD.maxHP = nil
    targetTTD.measuredDPS = nil
    targetTTD.lastTTD = nil
end

local function getGroupMemberCount()
    if type(GetNumGroupMembers) == "function" then
        local n = Safe.call(GetNumGroupMembers)
        if Safe.finite(n) and n >= 1 then return math.floor(n) end
    end
    return 1
end

local function estimateBaselineDPS(groupSize)
    local lvl = 60
    if type(UnitLevel) == "function" then
        local l = Safe.call(UnitLevel, "player")
        if Safe.finite(l) and l >= 1 and l <= 80 then lvl = l end
    end
    -- Smooth Classic/Forever 1.60.1 solo DPS curve (lv10 ~26, lv20 ~67, lv40 ~218, lv60 ~461)
    local soloDPS = 8 + 0.65 * lvl + 0.115 * lvl * lvl
    local members = math.max(1, groupSize or getGroupMemberCount())
    return soloDPS * (1 + (members - 1) * 0.65)
end

local cachedTargetGUID = nil
local function updateTargetTTD(now, inCombat)
    local guid = cachedTargetGUID
    if guid == nil and type(UnitGUID) == "function" then
        local g = Safe.call(UnitGUID, "target")
        if Safe.readable(g) and type(g) == "string" then
            cachedTargetGUID = g
            guid = g
        end
    end
    if type(guid) == "string" then
        if targetTTD.guid and targetTTD.guid ~= guid then
            resetTargetTTDSample()
        end
        targetTTD.guid = guid
    end

    local curHP = type(UnitHealth) == "function" and Safe.call(UnitHealth, "target") or nil
    local maxHP = type(UnitHealthMax) == "function" and Safe.call(UnitHealthMax, "target") or nil
    if not Safe.finite(curHP) or not Safe.finite(maxHP) or maxHP <= 0 then
        targetTTD.lastTTD = nil
        return nil, nil, nil
    end
    if curHP <= 0 then
        targetTTD.lastTTD = 0
        return 0, curHP, maxHP
    end

    if targetTTD.maxHP ~= maxHP or (targetTTD.dmgStartHP and curHP > targetTTD.dmgStartHP) then
        targetTTD.combatStartAt = inCombat and now or nil
        targetTTD.dmgStartTime = nil
        targetTTD.dmgStartHP = nil
        targetTTD.lastTime = now
        targetTTD.lastHP = curHP
        targetTTD.maxHP = maxHP
        targetTTD.measuredDPS = nil
    else
        if inCombat and not targetTTD.combatStartAt then
            targetTTD.combatStartAt = now
        elseif not inCombat then
            targetTTD.combatStartAt = nil
        end
        if not targetTTD.dmgStartTime and targetTTD.lastHP and curHP < targetTTD.lastHP then
            -- Anchor damage clock to the exact sample right before health began falling (avoids OOC staring skew)
            local span = math.max(0.2, math.min(1.0, now - targetTTD.lastTime))
            targetTTD.dmgStartTime = now - span
            targetTTD.dmgStartHP = targetTTD.lastHP
        end
        targetTTD.lastTime = now
        targetTTD.lastHP = curHP
    end

    if targetTTD.dmgStartTime and targetTTD.dmgStartHP then
        local dt = now - targetTTD.dmgStartTime
        local dmg = targetTTD.dmgStartHP - curHP
        if dt >= 1.5 and dmg > 0 then
            local dps = dmg / dt
            targetTTD.measuredDPS = dps
            local gSize = getGroupMemberCount()
            targetTTD.cachedDPS = dps
            targetTTD.cachedDPSAt = now
            targetTTD.cachedGroupSize = gSize
            local ttd = curHP / dps
            targetTTD.lastTTD = ttd
            return ttd, curHP, maxHP
        end
    elseif inCombat and targetTTD.combatStartAt and (now - targetTTD.combatStartAt) >= 2.0 and curHP >= maxHP then
        -- Target taking hits in combat without losing HP (e.g. Training Dummy) -> infinite TTD
        targetTTD.lastTTD = math.huge
        return math.huge, curHP, maxHP
    end

    -- Pull opener / early sample (<1.5s): prefer recent session DPS of same group size, else level baseline
    local gSize = getGroupMemberCount()
    local estDPS
    if targetTTD.cachedDPS and targetTTD.cachedDPS > 0
        and (now - targetTTD.cachedDPSAt) <= 300
        and targetTTD.cachedGroupSize == gSize then
        estDPS = targetTTD.cachedDPS
    else
        estDPS = estimateBaselineDPS(gSize)
    end
    local ttd = curHP / estDPS
    targetTTD.lastTTD = ttd
    return ttd, curHP, maxHP
end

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

local function isRotationOnlyMode()
    return DB and DB.GetHUDMode() == "rotationOnly"
end

local function isHUDModeOff()
    return DB and DB.GetHUDMode() == "off"
end

local function showBadgeEnabled()
    if isHUDModeOff() then return false end
    if isRotationOnlyMode() then return true end
    return DB.Get("hud", "rotationShowBadge", false) == true
end

local function preCombatEnabled()
    return DB.Get("hud", "rotationPreCombat", true) == true
end

local function smartTacticsEnabled()
    return DB.Get("hud", "rotationSmartTactics", true) ~= false
end

local function getCombatContext()
    if type(IsInInstance) == "function" then
        local inInst, instType = Safe.call2(IsInInstance)
        if Safe.readable(inInst) and inInst == true and Safe.readable(instType) and type(instType) == "string" then
            if instType == "raid" then return "raid" end
            if instType == "party" then return "dungeon" end
            if instType == "pvp" or instType == "arena" then return "pvp" end
            if instType ~= "none" then return "dungeon" end
        end
    end
    return "openWorld"
end

local function getPlayerHealthPct()
    if type(UnitHealth) ~= "function" or type(UnitHealthMax) ~= "function" then return nil end
    local cur = Safe.call(UnitHealth, "player")
    local maxHP = Safe.call(UnitHealthMax, "player")
    if Safe.finite(cur) and Safe.finite(maxHP) and maxHP > 0 then
        return math.max(0, math.min(1, cur / maxHP))
    end
    return nil
end

local function isTargetCastingInterruptible()
    if type(UnitCastingInfo) == "function" then
        local ok, name, _, _, _, _, _, _, notInterruptible = pcall(UnitCastingInfo, "target")
        if ok and name ~= nil then
            local active = (not Safe.readable(name)) or (type(name) == "string" and name ~= "")
            if active and Safe.readable(notInterruptible) and notInterruptible ~= true then
                return true
            end
        end
    end
    if type(UnitChannelInfo) == "function" then
        local ok, name, _, _, _, _, _, notInterruptible = pcall(UnitChannelInfo, "target")
        if ok and name ~= nil then
            local active = (not Safe.readable(name)) or (type(name) == "string" and name ~= "")
            if active and Safe.readable(notInterruptible) and notInterruptible ~= true then
                return true
            end
        end
    end
    return false
end

local function isTargetBoss()
    local cls = type(UnitClassification) == "function" and Safe.call(UnitClassification, "target") or nil
    if Safe.readable(cls) and cls == "worldboss" then return true end
    local lvl = type(UnitLevel) == "function" and Safe.call(UnitLevel, "target") or nil
    if Safe.finite(lvl) and lvl == -1 then return true end
    return false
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
    wipeTable(compiledTacticalRules)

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

    local cls = Safe.playerClass() or "WARRIOR"
    local rawTactics = RotationAdvisor.TACTICAL_RULES[cls] or {}
    for _, rule in ipairs(rawTactics) do
        local resolved = TalentSpecs and TalentSpecs.ResolveEntry(rule, idx, hasBook)
        if resolved then
            local castID = resolved.id
            compiledTacticalRules[#compiledTacticalRules + 1] = {
                rule = rule,
                castID = castID,
                name = resolved.name,
                icon = resolved.icon,
                auraIDs = resolved.auraIDs,
                baseCD = readBaseCooldownSeconds(castID, rule.cd),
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

local lastCDSyncNow = -1
-- Sync readable long-CD spells into shadowCD (leading-edge 150ms coalesced, skips raid-unused tactical rules!)
local function syncReadableCooldowns(now)
    if not isEnabled() then return end
    if now and now > 0 and (now - lastCDSyncNow) < 0.15 then return end
    lastCDSyncNow = now or -1
    local rules = ensureCompiledRules()
    for i = 1, #rules do
        local entry = rules[i]
        local cdSec = entry.baseCD or (entry.rule and entry.rule.cd) or 0
        if cdSec > 1.5 or shadowCD[entry.rule.id] ~= nil then
            probeRealCooldown(entry.castID, entry.rule.id, now)
        end
    end
    if smartTacticsEnabled() and getCombatContext() ~= "raid" then
        for i = 1, #compiledTacticalRules do
            local entry = compiledTacticalRules[i]
            probeRealCooldown(entry.castID, entry.rule.id, now)
        end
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

-- On-next-melee attack modifiers (Warrior Heroic Strike / Cleave, Bear Maul, Hunter Raptor Strike):
-- When already queued (C_Spell.IsCurrentSpell == true), avoid nagging the player to re-press it.
local ON_NEXT_MELEE_BASE_IDS = {
    [78]   = true, -- Heroic Strike
    [845]  = true, -- Cleave
    [6807] = true, -- Maul
    [2973] = true, -- Raptor Strike
}

local function isOnNextMeleeQueued(entry)
    if not entry or not entry.rule or not ON_NEXT_MELEE_BASE_IDS[entry.rule.id] then return false end
    local fn = (C_Spell and type(C_Spell.IsCurrentSpell) == "function" and C_Spell.IsCurrentSpell)
        or (type(IsCurrentSpell) == "function" and IsCurrentSpell)
    if not fn then return false end
    local function checkArg(arg)
        if not arg then return false end
        local ok, val = pcall(fn, arg)
        return ok and Safe.readable(val) and val == true
    end
    if checkArg(entry.castID) then return true end
    if entry.name and checkArg(entry.name) then return true end
    if entry.auraIDs then
        for sid in pairs(entry.auraIDs) do
            if sid ~= entry.castID and checkArg(sid) then return true end
        end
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

local function isTargetInExecuteRange()
    -- Execute (5308) is only usable at <=20% target HP; both usable==true AND insuff==true (lack of rage)
    -- prove Execute range even when UnitHealth("target") is a Secret Value in 16001 combat.
    if Safe.playerClass() ~= "WARRIOR" then return false end
    local usable, insuff = checkSpellUsable(5308)
    return usable == true or insuff == true
end

local function hasEnoughTargetDuration(minSeconds, ttd, curHP, maxHP)
    if not Safe.finite(minSeconds) or minSeconds <= 0 then return true end

    local cls = type(UnitClassification) == "function" and Safe.call(UnitClassification, "target") or nil
    if not Safe.readable(cls) or type(cls) ~= "string" then cls = nil end
    local tLvl = type(UnitLevel) == "function" and Safe.call(UnitLevel, "target") or nil
    if not Safe.finite(tLvl) then tLvl = nil end
    local isBoss = (cls == "worldboss") or (tLvl == -1)

    if cls == "trivial" or cls == "minus" then
        return false
    end

    if Safe.finite(ttd) or ttd == math.huge then
        if isBoss and not targetTTD.measuredDPS and Safe.finite(curHP) and Safe.finite(maxHP) and maxHP > 0 then
            local pct = curHP / maxHP
            if pct <= 0.05 then return false end
            if ttd >= minSeconds then return true end
            return pct >= 0.25
        end
        return ttd >= minSeconds
    end

    -- Fallback when Interface 16001 combat hides UnitHealth("target") behind Secret Values
    if isBoss then
        return true
    end
    if cls == "normal" then
        return false
    end
    if isTargetInExecuteRange() then
        return false
    end
    return true
end

local TACTICAL_REASONS = {
    emergency = "危急保命",
    interrupt = "打断施法",
    defensive = "保命减伤",
    selfHeal  = "低血回血",
    panicCC   = "危急控场",
}

local function isSelfBuffActiveForTactic(entry, now)
    local rule = entry.rule
    if not rule.buffDur or rule.buffDur <= 0 then return false end
    if aurasAreReadable() and C_UnitAuras then
        local aura
        if type(C_UnitAuras.GetPlayerAuraBySpellID) == "function" then
            local ok, a = pcall(C_UnitAuras.GetPlayerAuraBySpellID, entry.castID)
            if ok and Safe.readable(a) and a ~= nil then aura = a end
            if not aura then aura = findPlayerAuraInSet(entry.auraIDs) end
        end
        if not aura and entry.name and type(C_UnitAuras.GetAuraDataBySpellName) == "function" then
            local ok, a = pcall(C_UnitAuras.GetAuraDataBySpellName, "player", entry.name, "HELPFUL")
            if ok and Safe.readable(a) and a ~= nil then aura = a end
        end
        if aura ~= nil then
            local exp = Safe.field(aura, "expirationTime")
            shadowSelfBuff[rule.id] = (Safe.finite(exp) and exp > 0) and exp or (now + rule.buffDur)
            return true
        end
        shadowSelfBuff[rule.id] = nil
        return false
    end
    local exp = shadowSelfBuff[rule.id]
    return Safe.finite(exp) and exp > now + 1.5
end

-- Evaluate non-raid tactical survival / interrupt / panic-CC layer (NEVER fires in Raids!).
local function evaluateTacticalLayer(now, inCombat, context, enemies, hudSet, onlyHUD, slotObjByID, slotObjByName)
    if not inCombat or context == "raid" or not smartTacticsEnabled() then return nil, nil end
    if #compiledTacticalRules == 0 then return nil, nil end

    local hpPct = getPlayerHealthPct()
    local targetCasting = isTargetCastingInterruptible()
    local targetBoss = isTargetBoss()
    local isOpenWorld = (context == "openWorld")

    -- Fast skip when player is healthy (or unreadable) and target isn't casting
    if (not targetCasting) and (hpPct == nil or hpPct > 0.65) then
        return nil, nil
    end

    local tGlobalBest, tHudBest
    for i = 1, #compiledTacticalRules do
        local entry = compiledTacticalRules[i]
        local rule = entry.rule
        local allowed = (rule.scope == "nonRaid") or (rule.scope == "openWorld" and isOpenWorld)
        if allowed and (not rule.nonBoss or not targetBoss) and (enemies >= (rule.minEnemies or 1)) then
            local triggered = false
            if rule.kind == "interrupt" then
                triggered = targetCasting
            elseif hpPct ~= nil and Safe.finite(rule.hpBelow) then
                -- In 5-man dungeons/PvP, restrict emergency CDs to critical <=25% HP (healer covers normal dips)
                local threshold = (not isOpenWorld and rule.kind == "emergency")
                    and math.min(rule.hpBelow, 0.25) or rule.hpBelow
                triggered = (hpPct <= threshold) and (not isSelfBuffActiveForTactic(entry, now))
            end

            if triggered then
                local castID = entry.castID
                local matchedSlot = findMatchingSlotObj(entry, slotObjByID, slotObjByName)
                if not isEntryOnCooldown(entry, now, matchedSlot) then
                    local usable = checkSpellUsable(castID)
                    local needsRange = (rule.kind == "interrupt" or rule.kind == "panicCC" or rule.id == 6789)
                    local inRange = needsRange and checkSpellInRange(castID) or true
                    if usable ~= false and inRange ~= false then
                        local rec = {
                            id = castID,
                            baseID = rule.id,
                            name = entry.name,
                            icon = entry.icon,
                            reason = TACTICAL_REASONS[rule.kind] or "战术保命",
                            source = "tactical",
                            auraIDs = entry.auraIDs,
                        }
                        if not tGlobalBest then tGlobalBest = rec end
                        if hudSet and not tHudBest and slotSetMatchesEntry(hudSet, entry) then
                            tHudBest = rec
                        end
                        if tGlobalBest and (not onlyHUD or tHudBest) then break end
                    end
                end
            end
        end
    end
    return tGlobalBest, tHudBest
end

-- Evaluate Tactical Layer (non-raid) + Tier 0 (C_AssistedCombat) + Tier 1-3 (Forever 1.60.1 APL).
function RotationAdvisor.Evaluate(slotSpellIDs, slotObjByID, slotObjByName)
    if not isEnabled() then
        lastRecommended = nil
        lastGlobalBest = nil
        return nil
    end
    if not hasHostileTarget() then
        lastRecommended = nil
        lastGlobalBest = nil
        return nil
    end
    local inCombat = isPlayerInCombat()
    if not inCombat and not preCombatEnabled() then
        lastRecommended = nil
        lastGlobalBest = nil
        return nil
    end

    local now = getNow()
    local currentTTD, currentHP, currentMaxHP = updateTargetTTD(now, inCombat)
    local hudSet
    if slotSpellIDs then
        hudSet = RotationAdvisor.BuildSlotLookup(slotSpellIDs, reusableSlotLookup)
    end
    local onlyHUD = onlyOnHUDEnabled() and hudSet ~= nil
    local rules, specKey = ensureCompiledRules()
    local effMode, enemies = getEffectiveMode(now, specKey)
    local context = getCombatContext()

    -- Tactical Layer: Open-world / non-raid interrupts, emergency defensives, self-heals & panic CC.
    -- Strictly bypassed inside Raids (context == "raid") so raid output follows pure APL!
    local tGlobal, tHud = evaluateTacticalLayer(now, inCombat, context, enemies or 1, hudSet, onlyHUD, slotObjByID, slotObjByName)
    if tGlobal then
        local chosenTactic
        if onlyHUD and #(slotSpellIDs or {}) > 0 then
            chosenTactic = tHud
        else
            chosenTactic = tGlobal
        end
        if chosenTactic or showBadgeEnabled() then
            lastGlobalBest = tGlobal
            if chosenTactic then
                lastRecommended = chosenTactic
                return chosenTactic, tGlobal
            end
        end
    end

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
                    lastGlobalBest = tGlobal or lastRecommended
                    return lastRecommended, lastGlobalBest
                end
            end
        end
    end

    -- Tier 1 + Tier 2 + Tier 3: Compiled Forever 1.60.1 APL (ZERO SpellBook scan!)
    local globalBest, hudBest = tGlobal, tHud
    local secondBest = nil
    local wantNextPreview = showBadgeEnabled() and DB.Get("hud", "rotationShowNextPreview", true) ~= false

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
                        if (not active or rem <= (rule.refresh or 3))
                            and (not rule.minTTD or hasEnoughTargetDuration(rule.minTTD, currentTTD, currentHP, currentMaxHP)) then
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
                    if usable ~= false and inCombat and not isOnNextMeleeQueued(entry) then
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
                if not globalBest then
                    globalBest = rec
                elseif wantNextPreview and not secondBest
                    and rec.id ~= globalBest.id and rec.baseID ~= globalBest.baseID
                    and rec.name ~= globalBest.name then
                    secondBest = rec
                end
                if hudSet and not hudBest and slotSetMatchesEntry(hudSet, entry) then
                    hudBest = rec
                end
                if globalBest and (not onlyHUD or hudBest) and (not wantNextPreview or secondBest) then break end
            end
        end
    end

    local chosen
    if onlyHUD and #(slotSpellIDs or {}) > 0 then
        chosen = hudBest
    else
        chosen = globalBest
    end
    lastGlobalBest = globalBest
    lastSecondBest = secondBest
    lastRecommended = chosen or (showBadgeEnabled() and globalBest or nil)
    return chosen, globalBest, secondBest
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

local TACTICAL_PALETTES = {
    tacticalInterrupt = {
        rim   = {0.18, 0.96, 1.00},
        core  = {0.88, 1.00, 1.00},
        bloom = {0.10, 0.86, 1.00},
    },
    tacticalSurvival = {
        rim   = {1.00, 0.24, 0.18},
        core  = {1.00, 0.88, 0.78},
        bloom = {0.98, 0.16, 0.12},
    },
}

local function semanticStyleForRec(rec)
    if not rec or rec.source ~= "tactical" then return nil end
    if rec.reason == "打断施法" then return "tacticalInterrupt" end
    return "tacticalSurvival"
end

local function getGlowStyle()
    local s = DB.Get("hud", "rotationGlowStyle", "gold")
    return GLOW_PALETTES[s] and s or "gold"
end

local function applyGlowPalette(glow, overrideKey)
    if not glow then return end
    local style = overrideKey or getGlowStyle()
    local pal = TACTICAL_PALETTES[style] or GLOW_PALETTES[style] or GLOW_PALETTES.gold
    if glow.halo then Safe.setVertexColor(glow.halo, pal.bloom[1], pal.bloom[2], pal.bloom[3], 0.60) end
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
    -- Native C++ AnimationGroup pulse (0.000 ms Lua CPU, full monitor refresh rate!)
    local animOK, animGroup = pcall(function()
        if type(halo.CreateAnimationGroup) ~= "function" then return nil end
        local ag = halo:CreateAnimationGroup()
        if type(ag.SetLooping) ~= "function" then return nil end
        ag:SetLooping("BOUNCE")
        local a = ag:CreateAnimation("Alpha")
        a:SetFromAlpha(0.36)
        a:SetToAlpha(0.76)
        a:SetDuration(0.55)
        if type(a.SetSmoothing) == "function" then a:SetSmoothing("IN_OUT") end
        return ag
    end)
    if animOK and animGroup then
        glow.pulseAnim = animGroup
    end
    applyGlowPalette(glow)
    glow:Hide()
    slot.rotationGlow = glow
    registeredGlows[#registeredGlows + 1] = glow
    return glow
end

function RotationAdvisor.SetTileGlowing(slot, active, semanticKey)
    if not slot or not slot.rotationGlow then return end
    local glow = slot.rotationGlow
    if active then
        local desiredStyle = semanticKey or getGlowStyle()
        if glow.appliedStyle ~= desiredStyle then applyGlowPalette(glow, semanticKey) end
        if not glow:IsShown() then
            glow:Show()
            if glow.pulseAnim and type(glow.pulseAnim.Play) == "function" then
                pcall(glow.pulseAnim.Play, glow.pulseAnim)
            end
            activeGlowCount = activeGlowCount + 1
        end
    else
        if glow:IsShown() then
            if glow.pulseAnim and type(glow.pulseAnim.Stop) == "function" then
                pcall(glow.pulseAnim.Stop, glow.pulseAnim)
            end
            glow:Hide()
            activeGlowCount = math.max(0, activeGlowCount - 1)
        end
    end
end

function RotationAdvisor.HasActiveGlow()
    return activeGlowCount > 0
end

function RotationAdvisor.NeedsLuaPulse()
    for i = 1, #registeredGlows do
        local g = registeredGlows[i]
        if g:IsShown() and not g.pulseAnim then return true end
    end
    return false
end

-- Fallback SetAlpha breathing when C++ AnimationGroup looping is unavailable
function RotationAdvisor.PulseGlows(now)
    if activeGlowCount <= 0 then return end
    local wave = 0.5 + 0.5 * math.sin((now or 0) * 3.2)
    local haloAlpha = 0.34 + 0.32 * wave
    local rimAlpha = 0.76 + 0.24 * wave
    local curStyle = getGlowStyle()
    for i = 1, #registeredGlows do
        local glow = registeredGlows[i]
        if glow:IsShown() and not glow.pulseAnim then
            if glow.appliedStyle ~= curStyle then applyGlowPalette(glow) end
            if glow.halo then Safe.setAlpha(glow.halo, haloAlpha) end
            if glow.bars then
                for j = 1, #glow.bars do Safe.setAlpha(glow.bars[j], rimAlpha) end
            end
        end
    end
end

-- === Compact Auto / ST / AOE Toggle Pill Below Center Orb + Movable Standalone Badge ===

local function getSavedBadgePos()
    local bx = DB.Get("hud", "rotationBadgeX")
    local by = DB.Get("hud", "rotationBadgeY")
    if Safe.finite(bx) and Safe.finite(by) then
        return bx, by
    end
    return nil, nil
end

local function getBadgeEffectiveScale(ctrl)
    if ctrl and ctrl.badge then
        local bs = Safe.call(ctrl.badge.GetScale, ctrl.badge)
        if Safe.finite(bs) and bs > 0 then return bs end
    end
    local hs = DB and DB.Get("hud", "scale", 1.0) or 1.0
    if not Safe.finite(hs) or hs <= 0 then hs = 1 end
    return math.max(0.70, math.min(1.40, hs))
end

local function applyBadgeScale(ctrl)
    if not ctrl or not ctrl.badge then return 1 end
    local s
    if ctrl.hud and ctrl.hud:IsShown() then
        s = Safe.call(ctrl.hud.GetScale, ctrl.hud)
    end
    if not Safe.finite(s) or s <= 0 then
        s = DB and DB.Get("hud", "scale", 1.0) or 1.0
    end
    if not Safe.finite(s) or s <= 0 then s = 1 end
    s = math.max(0.70, math.min(1.40, s))
    ctrl.badge:SetScale(s)
    return s
end

local function getDefaultBadgeOffsetY()
    -- Sit cleanly above the center orb, clearing Warrior's 80x48 stance crest (+26px),
    -- Rogue/Druid's arched combo jewel crown (+34px), and optional top-anchored swing countdown text.
    local yOff = 14
    if DB.Get("hud", "showClassPlugins", true) ~= false then
        local cls = Safe.playerClass()
        if cls == "WARRIOR" then
            yOff = 26
        elseif cls == "ROGUE" then
            yOff = 34
        elseif cls == "DRUID" then
            local pt = Safe.call(UnitPowerType, "player")
            if Safe.finite(pt) and pt == 3 then yOff = 34 end
        end
    end
    if DB.Get("hud", "swingTimer", true) ~= false
        and DB.Get("hud", "swingShowTime", true) == true
        and DB.Get("hud", "swingTimePos", "bottom") == "top" then
        local sz = DB.Get("hud", "swingTimeSize", 13)
        if not Safe.finite(sz) then sz = 13 end
        local swingClear = math.max(22, math.floor(sz + 10.5))
        if swingClear > yOff then yOff = swingClear end
    end
    return yOff
end

local function applyBadgeAnchor(ctrl)
    if not ctrl or not ctrl.badge then return end
    local badge = ctrl.badge
    local s = applyBadgeScale(ctrl)
    badge:ClearAllPoints()
    local bx, by = getSavedBadgePos()
    local hudShown = ctrl.hud and ctrl.hud:IsShown() and not isRotationOnlyMode()
    if bx and by then
        badge:SetPoint("CENTER", UIParent, "CENTER", bx / s, by / s)
    elseif not hudShown then
        badge:SetPoint("CENTER", UIParent, "CENTER", 0, -120 / s)
    elseif ctrl.hud.activeMode == "monitorOnly" then
        local topStrip = (ctrl.hud and ctrl.hud.topStripHeight) or 0
        badge:SetPoint("BOTTOM", ctrl.hud, "TOP", 0, topStrip + 54)
    elseif ctrl.orb then
        badge:SetPoint("BOTTOM", ctrl.orb, "TOP", 0, getDefaultBadgeOffsetY())
    else
        badge:SetPoint("CENTER", UIParent, "CENTER", 0, -120 / s)
    end
    if hudShown and ctrl.orb and type(ctrl.orb.GetFrameLevel) == "function" and type(badge.SetFrameLevel) == "function" then
        badge:SetFrameLevel(ctrl.orb:GetFrameLevel() + 10)
    elseif type(badge.SetFrameLevel) == "function" then
        badge:SetFrameLevel(20)
    end
    ctrl.badgeAnchored = true
end

local function finishBadgeDrag(ctrl)
    if not ctrl or not ctrl.badge then return end
    local badge = ctrl.badge
    pcall(badge.StopMovingOrSizing, badge)
    badgeDragging = false
    badgePendingDragStop = false
    local x, y = Safe.call2(badge.GetCenter, badge)
    local px, py = Safe.call2(UIParent.GetCenter, UIParent)
    local s = getBadgeEffectiveScale(ctrl)
    if Safe.finite(x) and Safe.finite(y) and Safe.finite(px) and Safe.finite(py) then
        local dx = x * s - px
        local dy = y * s - py
        if LayoutEdit and type(LayoutEdit.SnapCenterX) == "function" then
            dx = LayoutEdit.SnapCenterX(dx, 10)
        end
        local hudBucket = DB.Get("hud")
        if type(hudBucket) == "table" then
            hudBucket.rotationBadgeX = dx
            hudBucket.rotationBadgeY = dy
        end
        DB.Set("hud", "rotationBadgeX", dx)
        applyBadgeAnchor(ctrl)
    end
end

local function getBadgePreviewIcon()
    local rules = ensureCompiledRules()
    if rules and rules[1] and rules[1].icon then
        return rules[1].icon
    end
    local cls = Safe.playerClass() or "WARRIOR"
    return (ClassInfo and ClassInfo.PORTRAIT_ICONS and ClassInfo.PORTRAIT_ICONS[cls])
        or "Interface\\Icons\\Ability_Mount_JungleTiger"
end

local function styleControlWidget(ctrl, globalBest)
    if not ctrl then return end
    local enabled = isEnabled()
    local mode = getMode()
    local effMode, enemies = getEffectiveMode(getNow(), compiledSpecKey)
    local swingBelow = DB.Get("hud", "swingShowTime", true) == true
        and DB.Get("hud", "swingTimePos", "bottom") == "below"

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

    if ctrl.pill then
        local showHudPill = enabled and ctrl.hud and ctrl.hud:IsShown() and not isRotationOnlyMode() and not isHUDModeOff()
        Safe.setShown(ctrl.pill, showHudPill)
        if showHudPill then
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
            if ctrl.lastPillLabel ~= label then
                ctrl.lastPillLabel = label
                ctrl.pill.bg:SetColorTexture(rBg, gBg, bBg, 0.90)
                Safe.setText(ctrl.pill.text, label)
                ctrl.pill.text:SetTextColor(rTxt, gTxt, bTxt)
            end
        end
    end

    if ctrl.badge then
        local rotOnly = isRotationOnlyMode()
        local badgeFeatureOn = enabled and showBadgeEnabled() and not isHUDModeOff()
        if badgeFeatureOn and not badgeUnlocked and not Safe.inCombat()
            and LayoutEdit and type(LayoutEdit.IsEditing) == "function" and LayoutEdit.IsEditing() then
            badgeUnlocked = true
        elseif not badgeFeatureOn and badgeUnlocked then
            if badgeDragging and not Safe.inCombat() then finishBadgeDrag(ctrl) end
            badgeUnlocked = false
        end

        local editingNow = badgeFeatureOn and badgeUnlocked and not Safe.inCombat()
        local show = badgeFeatureOn and (globalBest ~= nil or editingNow)
        Safe.setShown(ctrl.badge, show)
        if ctrl.badge._thMouse ~= editingNow then
            ctrl.badge._thMouse = editingNow
            ctrl.badge:EnableMouse(editingNow)
        end
        if ctrl.badge.dragOverlay then Safe.setShown(ctrl.badge.dragOverlay, editingNow) end
        local semKey = semanticStyleForRec(globalBest)
        RotationAdvisor.SetTileGlowing(ctrl.badge, show and globalBest ~= nil, semKey)

        if ctrl.badge.standalonePill then
            local sp = ctrl.badge.standalonePill
            local showSP = show and rotOnly
            Safe.setShown(sp, showSP)
            if showSP and ctrl.lastStandalonePillLabel ~= label then
                ctrl.lastStandalonePillLabel = label
                sp.bg:SetColorTexture(rBg, gBg, bBg, 0.90)
                Safe.setText(sp.text, label)
                sp.text:SetTextColor(rTxt, gTxt, bTxt)
            end
        end

        if show then
            if not ctrl.badgeAnchored and not badgeDragging then
                applyBadgeAnchor(ctrl)
            end
            if editingNow or rotOnly or not ctrl.hud or not ctrl.hud:IsShown() then
                Safe.setAlpha(ctrl.badge, 1)
            else
                local ha = Safe.call(ctrl.hud.GetAlpha, ctrl.hud)
                Safe.setAlpha(ctrl.badge, Safe.finite(ha) and ha or 1)
            end
            if globalBest ~= nil then
                if ctrl.lastBadgeID ~= globalBest.id then
                    ctrl.lastBadgeID = globalBest.id
                    Safe.setTexture(ctrl.badge.icon, globalBest.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
                    Safe.setText(ctrl.badge.label, globalBest.name or "")
                end
            else
                if ctrl.lastBadgeID ~= "__edit_preview__" then
                    ctrl.lastBadgeID = "__edit_preview__"
                    Safe.setTexture(ctrl.badge.icon, getBadgePreviewIcon())
                    Safe.setText(ctrl.badge.label, "下一技能")
                end
            end
            local pal = (semKey and TACTICAL_PALETTES[semKey]) or GLOW_PALETTES[getGlowStyle()] or GLOW_PALETTES.gold
            local rawBtnStyle = DB.Get("hud", "buttonStyle", "auto")
            local hudMode = (rotOnly and "fullBronze") or (ctrl.hud and ctrl.hud.activeMode) or "fullBronze"
            local bStyle = (Theme and type(Theme.ResolveButtonStyle) == "function")
                and Theme.ResolveButtonStyle(rawBtnStyle, hudMode) or nil
            if ctrl.badge.frame then
                if bStyle and bStyle.flat then
                    Safe.setShown(ctrl.badge.frame, false)
                else
                    if bStyle and bStyle.frame then Safe.setTexture(ctrl.badge.frame, bStyle.frame) end
                    if bStyle and bStyle.id ~= "bronze" and not semKey then
                        Safe.setVertexColor(ctrl.badge.frame, 1, 1, 1, 1)
                    else
                        Safe.setVertexColor(ctrl.badge.frame, pal.rim[1], pal.rim[2], pal.rim[3], 1)
                    end
                    Safe.setShown(ctrl.badge.frame, true)
                end
            end
            if ctrl.badge.flatBorder then
                Safe.setShown(ctrl.badge.flatBorder, bStyle ~= nil and bStyle.flat == true)
            end
            if ctrl.badge.nextTile then
                local nextRec = lastSecondBest
                local showNext = (DB.Get("hud", "rotationShowNextPreview", true) ~= false)
                    and globalBest ~= nil and nextRec ~= nil and not editingNow
                Safe.setShown(ctrl.badge.nextTile, showNext)
                if showNext then
                    if ctrl.lastNextID ~= nextRec.id then
                        ctrl.lastNextID = nextRec.id
                        Safe.setTexture(ctrl.badge.nextTile.icon, nextRec.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
                    end
                    if ctrl.badge.nextTile.frame then
                        if bStyle and bStyle.flat then
                            Safe.setShown(ctrl.badge.nextTile.frame, false)
                        else
                            if bStyle and bStyle.frame then Safe.setTexture(ctrl.badge.nextTile.frame, bStyle.frame) end
                            Safe.setShown(ctrl.badge.nextTile.frame, true)
                        end
                    end
                    if ctrl.badge.nextTile.flatBorder then
                        Safe.setShown(ctrl.badge.nextTile.flatBorder, bStyle ~= nil and bStyle.flat == true)
                    end
                else
                    ctrl.lastNextID = nil
                end
            end
        else
            ctrl.lastBadgeID = nil
            ctrl.lastNextID = nil
            if ctrl.badge.nextTile then Safe.setShown(ctrl.badge.nextTile, false) end
        end
    end
end

local function createModePill(parent)
    local pill = CreateFrame("Button", nil, parent)
    pill:SetSize(36, 18)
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
                and ("自动识别（当前：" .. (eff == "aoe" and "群体" or "单体") .. "，" .. cnt .. " 敌对目标）")
                or (m == "aoe" and "手动群体" or "手动单体")
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:SetText("战斗循环：" .. modeText)
            GameTooltip:AddLine("点击切换：自动 → 单体 → 群体", 0.92, 0.86, 0.72)
            GameTooltip:AddLine("自动多目标需开启敌对姓名板（按 V）", 0.74, 0.70, 0.62)
            GameTooltip:Show()
        end
    end)
    pill:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    return pill
end

local function ensureStandaloneControl()
    if standaloneCtrl then return standaloneCtrl end

    local badge = CreateFrame("Frame", "TigerHUDRotationBadge", UIParent)
    badge:SetSize(42, 42)
    badge:SetMovable(true)
    badge:SetClampedToScreen(true)
    badge:EnableMouse(false)
    badge:RegisterForDrag("LeftButton")
    if type(badge.SetFrameLevel) == "function" then badge:SetFrameLevel(20) end
    local bbg = badge:CreateTexture(nil, "BACKGROUND")
    bbg:SetAllPoints(); bbg:SetColorTexture(0.04, 0.04, 0.04, 0.96)
    local flatBorder = badge:CreateTexture(nil, "BACKGROUND", nil, 1)
    flatBorder:SetAllPoints(); flatBorder:SetColorTexture(0.01, 0.01, 0.01, 0.98); flatBorder:Hide()
    local icon = badge:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 3, -3); icon:SetPoint("BOTTOMRIGHT", -3, 3)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local bframe = badge:CreateTexture(nil, "OVERLAY")
    bframe:SetAllPoints(); bframe:SetTexture(MEDIA .. "SlotFrame.tga")
    bframe:SetVertexColor(1.0, 0.93, 0.56, 1)
    local label = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("BOTTOM", badge, "TOP", 0, 3)
    label:SetShadowColor(0, 0, 0, 1); label:SetShadowOffset(1, -1)

    local standalonePill = createModePill(badge)
    standalonePill:SetSize(34, 16)
    standalonePill:SetPoint("TOP", badge, "BOTTOM", 0, -4)
    standalonePill:Hide()

    -- Crisp 28x28 mini next-in-queue preview tile tucked neatly beside the main floating icon
    local nextTile = CreateFrame("Frame", nil, badge)
    nextTile:SetSize(28, 28)
    nextTile:SetPoint("LEFT", badge, "RIGHT", 5, -4)
    nextTile:SetAlpha(0.78)
    nextTile:EnableMouse(false)
    local nbg = nextTile:CreateTexture(nil, "BACKGROUND")
    nbg:SetAllPoints(); nbg:SetColorTexture(0.04, 0.04, 0.04, 0.94)
    local nFlat = nextTile:CreateTexture(nil, "BACKGROUND", nil, 1)
    nFlat:SetAllPoints(); nFlat:SetColorTexture(0.01, 0.01, 0.01, 0.96); nFlat:Hide()
    local nIcon = nextTile:CreateTexture(nil, "ARTWORK")
    nIcon:SetPoint("TOPLEFT", 2, -2); nIcon:SetPoint("BOTTOMRIGHT", -2, 2)
    nIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local nFrame = nextTile:CreateTexture(nil, "OVERLAY")
    nFrame:SetAllPoints(); nFrame:SetTexture(MEDIA .. "SlotFrame.tga")
    nFrame:SetVertexColor(0.82, 0.72, 0.48, 0.92)
    nextTile.icon, nextTile.frame, nextTile.flatBorder = nIcon, nFrame, nFlat
    nextTile:Hide()
    badge.nextTile = nextTile

    -- Subtle drag cue visible ONLY in Layout Edit mode (zero clutter in gameplay)
    local dragOverlay = CreateFrame("Frame", nil, badge)
    dragOverlay:SetAllPoints(badge)
    dragOverlay:EnableMouse(false)
    if type(badge.GetFrameLevel) == "function" then
        dragOverlay:SetFrameLevel(badge:GetFrameLevel() + 6)
    end
    local function addDragEdge(p1, p2, w, h)
        local e = dragOverlay:CreateTexture(nil, "OVERLAY")
        e:SetColorTexture(0.96, 0.80, 0.34, 0.95)
        e:SetPoint(p1, dragOverlay, p1, 0, 0)
        e:SetPoint(p2, dragOverlay, p2, 0, 0)
        if w then e:SetWidth(w) end
        if h then e:SetHeight(h) end
    end
    addDragEdge("TOPLEFT", "TOPRIGHT", nil, 1)
    addDragEdge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1)
    addDragEdge("TOPLEFT", "BOTTOMLEFT", 1, nil)
    addDragEdge("TOPRIGHT", "BOTTOMRIGHT", 1, nil)
    local dragStrip = dragOverlay:CreateTexture(nil, "ARTWORK")
    dragStrip:SetPoint("BOTTOMLEFT", 1, 1)
    dragStrip:SetPoint("BOTTOMRIGHT", -1, 1)
    dragStrip:SetHeight(14)
    dragStrip:SetColorTexture(0.10, 0.08, 0.05, 0.88)
    local dragText = dragOverlay:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    dragText:SetPoint("CENTER", dragStrip, "CENTER", 0, 0)
    dragText:SetText("拖动")
    dragText:SetTextColor(1.0, 0.86, 0.42)
    dragOverlay:Hide()

    badge.icon, badge.label, badge.frame, badge.flatBorder, badge.dragOverlay, badge.standalonePill =
        icon, label, bframe, flatBorder, dragOverlay, standalonePill
    RotationAdvisor.AttachTileGlow(badge, badge)
    badge:Hide()

    local ctrl = {hud = nil, orb = nil, pill = nil, badge = badge}
    badge:SetScript("OnDragStart", function(self)
        if not Safe.inCombat() and badgeUnlocked then
            self:StartMoving()
            badgeDragging = true
        end
    end)
    badge:SetScript("OnDragStop", function()
        if not badgeDragging then return end
        if Safe.inCombat() then
            badgePendingDragStop = true
            return
        end
        finishBadgeDrag(ctrl)
    end)
    badge:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" and badgeUnlocked and not badgeDragging and not Safe.inCombat() then
            TigerHUD.resetRotationBadgePosition()
        end
    end)
    badge:SetScript("OnEnter", function(self)
        if not badgeUnlocked or not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("悬浮技能提示")
        GameTooltip:AddLine("左键拖动调整位置", 0.92, 0.86, 0.72)
        GameTooltip:AddLine("右键复位至默认位置", 0.72, 0.70, 0.64)
        GameTooltip:Show()
    end)
    badge:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

    standaloneCtrl = ctrl
    attachedControls[#attachedControls + 1] = ctrl
    return ctrl
end

function RotationAdvisor.AttachHUDControls(hud, orb)
    if not hud or not orb then return nil end
    if hud.rotationControls then return hud.rotationControls end

    local ctrl = ensureStandaloneControl()
    local pill = createModePill(hud)
    pill:SetPoint("TOP", orb, "BOTTOM", 0, -3)
    if type(orb.GetFrameLevel) == "function" then
        pill:SetFrameLevel(orb:GetFrameLevel() + 8)
    end

    ctrl.hud = hud
    ctrl.orb = orb
    ctrl.pill = pill
    ctrl.badgeAnchored = false
    hud.rotationControls = ctrl
    styleControlWidget(ctrl, lastGlobalBest)
    return ctrl
end

function RotationAdvisor.SyncAlpha(alpha)
    if not standaloneCtrl or not standaloneCtrl.badge then return end
    if badgeUnlocked or isRotationOnlyMode() then
        standaloneCtrl.badge:SetAlpha(1)
        return
    end
    if Safe.finite(alpha) then
        standaloneCtrl.badge:SetAlpha(alpha)
    end
end

local reusableSlotIDs = {}

function RotationAdvisor.UpdateHUD(hud, slots, getSpellIDFn)
    if not hud or not slots then return nil end
    -- Fast short-circuit BEFORE scanning 32 slots when disabled or completely idle without a hostile target!
    if not isEnabled() or (not hasHostileTarget() and not Safe.inCombat()) then
        lastRecommended, lastGlobalBest, lastSecondBest = nil, nil, nil
        if activeGlowCount > 0 then
            for i = 1, #slots do RotationAdvisor.SetTileGlowing(slots[i], false) end
        end
        if hud.rotationControls then
            styleControlWidget(hud.rotationControls, nil)
        end
        return nil, nil
    end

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
    local semKey = semanticStyleForRec(chosen)
    local highlighted = false
    for i = 1, #slots do
        local slot = slots[i]
        local id = getSpellIDFn(slot)
        local match = (not highlighted) and chosen ~= nil and RotationAdvisor.MatchesTile(chosen, id)
        if match then highlighted = true end
        RotationAdvisor.SetTileGlowing(slot, match, match and semKey or nil)
    end
    if hud.rotationControls then
        styleControlWidget(hud.rotationControls, globalBest)
    end
    return chosen, globalBest
end

function RotationAdvisor.RefreshControls()
    if isRotationOnlyMode() or showBadgeEnabled() then
        ensureStandaloneControl()
    end
    for i = 1, #registeredGlows do
        applyGlowPalette(registeredGlows[i])
    end
    for i = 1, #attachedControls do
        attachedControls[i].lastPillLabel = nil
        attachedControls[i].lastStandalonePillLabel = nil
        attachedControls[i].lastAnchorKey = nil
        attachedControls[i].badgeAnchored = false
        styleControlWidget(attachedControls[i], lastGlobalBest or lastRecommended)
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

function TigerHUD.setRotationBadgeUnlocked(value)
    if type(value) ~= "boolean" then return false, "设置无效" end
    if value and Safe.inCombat() then return false, "战斗中无法移动悬浮技能提示" end
    if value and not (isEnabled() and showBadgeEnabled()) then
        return false, "请先启用悬浮显示下一技能"
    end
    if not value and badgeDragging then
        if Safe.inCombat() then
            badgePendingDragStop = true
        else
            for i = 1, #attachedControls do finishBadgeDrag(attachedControls[i]) end
        end
    end
    badgeUnlocked = value
    RotationAdvisor.RefreshControls()
    return true
end

function TigerHUD.resetRotationBadgePosition()
    if Safe.inCombat() then return false, "战斗中无法复位悬浮技能提示" end
    local hudBucket = DB.Get("hud")
    if type(hudBucket) == "table" then
        hudBucket.rotationBadgeX = nil
        hudBucket.rotationBadgeY = nil
    end
    DB.Set("hud", "rotationBadgeX", nil)
    RotationAdvisor.RefreshControls()
    return true
end

function TigerHUD.hasCustomRotationBadgePosition()
    local bx, by = getSavedBadgePos()
    return bx ~= nil and by ~= nil
end

if LayoutEdit and type(LayoutEdit.Register) == "function" then
    LayoutEdit.Register("rotationBadge", {
        title = "悬浮技能提示",
        isEnabled = function() return isEnabled() and showBadgeEnabled() end,
        isUnlocked = function() return badgeUnlocked == true end,
        setUnlocked = TigerHUD.setRotationBadgeUnlocked,
        reset = TigerHUD.resetRotationBadgePosition,
    })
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
        nextID = lastSecondBest and lastSecondBest.id or nil,
        nextName = lastSecondBest and lastSecondBest.name or nil,
        targetTTD = targetTTD.lastTTD,
        combatContext = getCombatContext(),
        smartTactics = smartTacticsEnabled(),
    }
end

function TigerHUD.printRotationDebug()
    local now = getNow()
    local rules, specKey = ensureCompiledRules()
    local effMode, enemies = getEffectiveMode(now, specKey)
    local ctx = getCombatContext()
    Safe.print(string.format("循环诊断 · 专精=%s | 来源=%s", tostring(specKey), tostring(RotationAdvisor.SOURCES[specKey] or "unknown")))
    Safe.print(string.format("  场景=%s(智能保命/打断:%s) | 模式=%s(生效:%s, 敌对姓名板=%d) | 当前推荐=%s",
        ctx, tostring(smartTacticsEnabled() and ctx ~= "raid"),
        getMode(), effMode, enemies,
        lastRecommended and (lastRecommended.name .. "(" .. tostring(lastRecommended.id) .. ")") or "无"))
    local ttdStr = targetTTD.lastTTD == math.huge and "∞"
        or (Safe.finite(targetTTD.lastTTD) and string.format("%.1fs", targetTTD.lastTTD) or "未知(Secret)")
    Safe.print(string.format("  目标预计存活(TTD)=%s | 实测DPS=%s",
        ttdStr, Safe.finite(targetTTD.measuredDPS) and string.format("%.0f", targetTTD.measuredDPS) or "估算中"))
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
    for i = 1, #compiledTacticalRules do
        local entry = compiledTacticalRules[i]
        local rule = entry.rule
        if compiledEntryMatchesSpell(entry, spellID, spellName) then
            local cdSec = entry.baseCD or rule.cd or 0
            if cdSec > 0 then shadowCD[rule.id] = now + cdSec end
            if rule.buffDur and rule.buffDur > 0 then shadowSelfBuff[rule.id] = now + rule.buffDur end
        end
    end
end

local loginTimestamp = nil
local unusedClassesPruned = false

function RotationAdvisor.PruneUnusedClasses()
    if unusedClassesPruned then return false end
    local cls = Safe.playerClass()
    local rots = RotationAdvisor.ROTATIONS
    if type(cls) ~= "string" or cls == "" or type(rots) ~= "table" or not rots[cls] then return false end
    unusedClassesPruned = true
    for k in pairs(rots) do
        if k ~= cls then rots[k] = nil end
    end
    local tactics = RotationAdvisor.TACTICAL_RULES
    if type(tactics) == "table" then
        for k in pairs(tactics) do
            if k ~= cls then tactics[k] = nil end
        end
    end
    return true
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
    "SPELL_UPDATE_USABLE",
    "CURRENT_SPELL_CAST_CHANGED",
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
    pcall(driver.RegisterUnitEvent, driver, "UNIT_POWER_UPDATE", "player")
    pcall(driver.RegisterUnitEvent, driver, "UNIT_SPELLCAST_SUCCEEDED", "player")
    pcall(driver.RegisterUnitEvent, driver, "UNIT_SPELLCAST_SENT", "player")
    pcall(driver.RegisterUnitEvent, driver, "UNIT_SPELLCAST_START", "target")
    pcall(driver.RegisterUnitEvent, driver, "UNIT_SPELLCAST_STOP", "target")
    pcall(driver.RegisterUnitEvent, driver, "UNIT_SPELLCAST_INTERRUPTED", "target")
    pcall(driver.RegisterUnitEvent, driver, "UNIT_SPELLCAST_CHANNEL_START", "target")
    pcall(driver.RegisterUnitEvent, driver, "UNIT_SPELLCAST_CHANNEL_STOP", "target")
else
    pcall(driver.RegisterEvent, driver, "UNIT_POWER_UPDATE")
    pcall(driver.RegisterEvent, driver, "UNIT_SPELLCAST_SUCCEEDED")
    pcall(driver.RegisterEvent, driver, "UNIT_SPELLCAST_SENT")
    pcall(driver.RegisterEvent, driver, "UNIT_SPELLCAST_START")
    pcall(driver.RegisterEvent, driver, "UNIT_SPELLCAST_STOP")
    pcall(driver.RegisterEvent, driver, "UNIT_SPELLCAST_INTERRUPTED")
    pcall(driver.RegisterEvent, driver, "UNIT_SPELLCAST_CHANNEL_START")
    pcall(driver.RegisterEvent, driver, "UNIT_SPELLCAST_CHANNEL_STOP")
end

local tickStandaloneRotation
local syncStandaloneTicker
local onStandaloneUpdate
local standaloneTickerArmed = false

driver:SetScript("OnEvent", function(_, event, arg1, arg2, arg3, arg4)
    local now = getNow()
    if not unusedClassesPruned and loginTimestamp and (now - loginTimestamp) >= 15 then
        RotationAdvisor.PruneUnusedClasses()
    end

    if event == "PLAYER_LOGIN" then
        loginTimestamp = now
        compiledDirty = true
        installActionPressHooks()
        syncReadableCooldowns(now)
    elseif event == "PLAYER_ENTERING_WORLD" then
        if not loginTimestamp then loginTimestamp = now end
        compiledDirty = true
        wipeTable(activeNameplates)
        lastEnemyScan = -1
        resetTargetTTDSample()
        syncReadableCooldowns(now)
    elseif event == "SPELLS_CHANGED" or event == "PLAYER_LEVEL_UP"
        or event == "TRAIT_CONFIG_UPDATED" or event == "ACTIVE_COMBAT_CONFIG_CHANGED"
        or event == "PLAYER_TALENT_UPDATE" then
        compiledDirty = true
    elseif event == "SPELL_UPDATE_COOLDOWN" then
        syncReadableCooldowns(now)
    elseif event == "PLAYER_REGEN_DISABLED" then
        if badgeDragging then
            if not Safe.inCombat() then
                for i = 1, #attachedControls do finishBadgeDrag(attachedControls[i]) end
            else
                badgePendingDragStop = true
            end
        end
        if badgeUnlocked then
            badgeUnlocked = false
            RotationAdvisor.RefreshControls()
        end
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
        cachedTargetGUID = nil
        wipeTable(shadowTargetDebuff)
        resetTargetTTDSample()
        lastEnemyScan = -1
    elseif event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_DEAD" then
        if event == "PLAYER_REGEN_ENABLED" and badgePendingDragStop then
            for i = 1, #attachedControls do finishBadgeDrag(attachedControls[i]) end
        end
        wipeTable(shadowTargetDebuff)
        wipeTable(overlayActive)
        resetTargetTTDSample()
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
    elseif event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_STOP"
        or event == "UNIT_SPELLCAST_INTERRUPTED" or event == "UNIT_SPELLCAST_CHANNEL_START"
        or event == "UNIT_SPELLCAST_CHANNEL_STOP" then
        if Safe.readable(arg1) and arg1 == "target" and smartTacticsEnabled() and getCombatContext() ~= "raid" then
            if isRotationOnlyMode() and type(tickStandaloneRotation) == "function" then
                tickStandaloneRotation()
            else
                Events.Emit("ROTATION_TACTICAL_PULSE")
            end
        end
    end

    if isRotationOnlyMode() and type(tickStandaloneRotation) == "function"
        and (event == "PLAYER_TARGET_CHANGED" or event == "UNIT_SPELLCAST_SUCCEEDED"
            or event == "SPELL_UPDATE_COOLDOWN" or event == "SPELL_UPDATE_USABLE"
            or event == "CURRENT_SPELL_CAST_CHANGED"
            or event == "UNIT_POWER_UPDATE" or event == "PLAYER_REGEN_DISABLED"
            or event == "PLAYER_REGEN_ENABLED" or event == "SPELL_ACTIVATION_OVERLAY_GLOW_SHOW"
            or event == "SPELL_ACTIVATION_OVERLAY_GLOW_HIDE" or event == "PLAYER_LOGIN") then
        tickStandaloneRotation()
    elseif event == "SPELL_ACTIVATION_OVERLAY_GLOW_SHOW" or event == "SPELL_ACTIVATION_OVERLAY_GLOW_HIDE" then
        Events.Emit("ROTATION_TACTICAL_PULSE")
    end
    syncStandaloneTicker()
end)

tickStandaloneRotation = function()
    if not isRotationOnlyMode() then return end
    local ctrl = ensureStandaloneControl()
    local _, globalBest = RotationAdvisor.Evaluate(nil)
    styleControlWidget(ctrl, globalBest)
end

local standaloneEvalElapsed = 0
local standalonePulseElapsed = 0

onStandaloneUpdate = function(_, elapsed)
    if not isRotationOnlyMode() then
        standaloneTickerArmed = false
        driver:SetScript("OnUpdate", nil)
        return
    end
    if activeGlowCount > 0 and RotationAdvisor.NeedsLuaPulse() then
        standalonePulseElapsed = standalonePulseElapsed + elapsed
        if standalonePulseElapsed >= 0.05 then
            standalonePulseElapsed = 0
            RotationAdvisor.PulseGlows(getNow())
        end
    end
    standaloneEvalElapsed = standaloneEvalElapsed + elapsed
    if standaloneEvalElapsed >= 0.25 then
        standaloneEvalElapsed = 0
        tickStandaloneRotation()
        syncStandaloneTicker()
    end
end

syncStandaloneTicker = function()
    local want = isRotationOnlyMode() and isEnabled()
        and (Safe.inCombat() or hasHostileTarget() or (activeGlowCount > 0 and RotationAdvisor.NeedsLuaPulse()))
    if want and not standaloneTickerArmed then
        standaloneTickerArmed = true
        standaloneEvalElapsed = 0
        driver:SetScript("OnUpdate", onStandaloneUpdate)
    elseif not want and standaloneTickerArmed then
        standaloneTickerArmed = false
        driver:SetScript("OnUpdate", nil)
    end
end

Events.On("RotationAdvisor", "SETTINGS_CHANGED", function(section)
    if section == "hud" then
        RotationAdvisor.RefreshControls()
        if isRotationOnlyMode() then tickStandaloneRotation() end
        syncStandaloneTicker()
    end
end)
Events.On("RotationAdvisor", "PROFILE_CHANGED", function()
    compiledDirty = true
    RotationAdvisor.RefreshControls()
    if isRotationOnlyMode() then tickStandaloneRotation() end
    syncStandaloneTicker()
end)

TigerHUD.Module.Register("hud.rotation", {
    domain = "hud",
    title = "内置战斗循环与下一步高亮",
    isEnabled = isEnabled,
    GetDiagnostics = TigerHUD.getRotationState,
})
