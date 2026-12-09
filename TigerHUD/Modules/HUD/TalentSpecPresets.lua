-- Talent Spec Detector (Interface 16001 C_Traits + C_SpecializationInfo + Classic fallback),
-- Bounded 286px Dynamic 6-Zone Layout Math, 9-Class x 27-Spec Forever Preset Matrix,
-- Learned-Only Spell/Rank Resolver, and Zero-Loss Legacy Bronze Slot Classifier.
local _, TigerHUD = ...
local Safe = TigerHUD.Safe
local ClassInfo = TigerHUD.ClassInfo

local TalentSpecs = {}
TigerHUD.TalentSpecs = TalentSpecs

TalentSpecs.ZONE_WIDTH = 286
TalentSpecs.MAX_PER_ZONE = 8

-- Left-to-right talent tree metadata per class (matches Forever C_Traits column order).
TalentSpecs.CLASS_SPECS = {
    WARRIOR = {
        {slug = "arms",       name = "武器"},
        {slug = "fury",       name = "狂暴"},
        {slug = "protection", name = "防护"},
    },
    PALADIN = {
        {slug = "holy",        name = "神圣"},
        {slug = "protection",  name = "防护"},
        {slug = "retribution", name = "惩戒"},
    },
    HUNTER = {
        {slug = "beastmastery", name = "野兽控制"},
        {slug = "marksmanship", name = "射击"},
        {slug = "survival",     name = "生存"},
    },
    ROGUE = {
        {slug = "assassination", name = "刺杀"},
        {slug = "combat",        name = "战斗"},
        {slug = "subtlety",      name = "敏锐"},
    },
    PRIEST = {
        {slug = "discipline", name = "戒律"},
        {slug = "holy",       name = "神圣"},
        {slug = "shadow",     name = "暗影"},
    },
    SHAMAN = {
        {slug = "elemental",   name = "元素"},
        {slug = "enhancement", name = "增强"},
        {slug = "restoration", name = "恢复"},
    },
    MAGE = {
        {slug = "arcane", name = "奥术"},
        {slug = "fire",   name = "火焰"},
        {slug = "frost",  name = "冰霜"},
    },
    WARLOCK = {
        {slug = "affliction",  name = "痛苦"},
        {slug = "demonology",  name = "恶魔"},
        {slug = "destruction", name = "毁灭"},
    },
    DRUID = {
        {slug = "balance",     name = "平衡"},
        {slug = "feral",       name = "野性"},
        {slug = "restoration", name = "恢复"},
    },
}

-- Canonical multi-rank / aura-variant ID families so Zone 1 & Zone 2 AuraContainers match
-- every rank applied by self or party/raid members in Interface 16001 combat.
local RANK_FAMILIES = {
    -- Warrior
    [6673]  = {6673, 5242, 6192, 11549, 11550, 11551, 25289},            -- 战斗怒吼
    [7386]  = {7386, 7405, 8380, 11596, 11597},                          -- 破甲攻击
    [6343]  = {6343, 8198, 8204, 8205, 11580, 11581},                    -- 雷霆一击
    [1160]  = {1160, 6190, 11554, 11555, 11556},                         -- 挫志怒吼
    [772]   = {772, 6546, 6547, 6548, 11572, 11573, 11574},              -- 撕裂
    [12294] = {12294, 21551, 21552, 21553},                              -- 致死打击
    [1715]  = {1715, 7372, 7373},                                        -- 断筋
    [100]   = {100, 6178, 11578},                                        -- 冲锋
    [20252] = {20252, 20616, 20617},                                     -- 拦截
    [5308]  = {5308, 20658, 20660, 20661, 20662},                        -- 斩杀
    [6572]  = {6572, 6574, 7379, 11600, 11601, 25288},                   -- 复仇
    [7384]  = {7384, 7887, 11584, 11585},                                -- 压制
    [23922] = {23922, 23923, 23924, 23925},                              -- 盾牌猛击
    [23881] = {23881, 23892, 23893, 23894},                              -- 嗜血
    [1464]  = {1240193, 1464, 8820, 11604, 11605},                       -- 猛击 (含无限服 1 级 ID)
    [12292] = {12292, 12723},                                            -- 横扫攻击 (含 WoWSims ID)
    [78]    = {78, 284, 285, 1608, 11564, 11565, 11566, 11567, 25286},   -- 英勇打击
    [845]   = {845, 7369, 11608, 11609, 20569},                          -- 顺劈斩
    [72]    = {72, 1671, 1672},                                          -- 盾击
    [694]   = {694, 7400, 7402, 20559, 20560},                           -- 惩戒痛击
    [12966] = {12966, 12967, 12968, 12969, 12970},                       -- 乱舞 (proc)
    [12880] = {12880, 14201, 14202, 14203, 14204},                       -- 激怒 (proc)
    [2565]  = {2565},                                                    -- 盾牌格挡
    -- Paladin
    [25780] = {25780},                                                   -- 正义之怒
    [19740] = {19740, 19834, 19835, 19836, 19837, 19838, 25291, 25782},  -- 力量祝福
    [19742] = {19742, 19850, 19852, 19853, 19854, 25290, 25894},         -- 智慧祝福
    [20217] = {20217, 25898},                                            -- 王者祝福
    [20911] = {20911, 20912, 20913, 20914, 25899},                       -- 庇护祝福
    [20925] = {20925, 20927, 20928},                                     -- 神圣之盾
    [20186] = {20186, 20354, 20355},                                     -- 智慧审判
    [20185] = {20185, 20344, 20345, 20346},                              -- 光明审判
    [21183] = {21183, 20188, 20300, 20301, 20302, 20303},                -- 十字军审判
    [1310994] = {1310994},                                               -- 迅捷审判
    [20473] = {1311606, 20473, 20929, 20930, 25903},                     -- 神圣震击
    [679]   = {679, 10333},                                              -- 神圣打击
    [20423] = {20423, 1311649},                                          -- 愤怒圣印
    -- Hunter
    [1130]  = {1130, 14323, 14324, 14325},                               -- 猎人印记
    [1978]  = {1978, 13549, 13550, 13551, 13552, 13553, 13554, 13555, 25295}, -- 毒蛇钉刺
    [3034]  = {3034, 14279, 14280},                                      -- 蝰蛇钉刺
    [13165] = {13165, 14318, 14319, 14320, 14321, 14322, 25296},         -- 雄鹰守护
    [19506] = {19506, 20905, 20906},                                     -- 强击光环
    [1293527] = {1293241, 1293525, 1293526, 1293527},                    -- 召唤雄鹰
    [1310786] = {1310687, 1310785, 1310786},                             -- 狙击
    [1317257] = {1317257},                                               -- 陆行鸟踢击
    -- Rogue
    [5171]  = {5171, 6774},                                              -- 切割
    [1943]  = {1943, 8639, 8640, 11273, 11274, 11275},                   -- 割裂
    [8647]  = {8647, 8649, 8650, 11197, 11198},                          -- 破甲
    [703]   = {703, 8631, 8632, 8633, 11289, 11290},                     -- 绞喉
    [16511] = {16511, 17347, 17348},                                     -- 出血
    [1241584] = {1310707, 399956, 1241582, 1241584},                     -- 毁伤
    -- Priest
    [1243]  = {1243, 1244, 1245, 2791, 10937, 10938, 21562, 21564},      -- 真言术：韧
    [588]   = {588, 7128, 602, 1006, 10951, 10952},                      -- 心灵之火
    [14752] = {14752, 14818, 14819, 27841, 27681},                       -- 神圣之灵
    [589]   = {589, 594, 970, 992, 2767, 10892, 10893, 10894},           -- 暗言术：痛
    [15286] = {15286},                                                   -- 吸血鬼的拥抱
    [2944]  = {2944, 19276, 19277, 19278, 19279, 19280},                 -- 噬灵瘟疫
    [14914] = {14914, 15262, 15263, 15264, 15265, 15266, 15267, 15261},  -- 神圣之火
    [1309595] = {1309595, 1309633, 1309635, 1309636},                    -- 暗言术：灭
    -- Shaman
    [324]   = {324, 325, 905, 945, 8134, 10431, 10432},                  -- 闪电之盾
    [408510]= {408510},                                                  -- 水之护盾
    [8050]  = {8050, 8052, 8053, 10447, 10448, 29228},                   -- 烈焰震击
    [8056]  = {8056, 8058, 10472, 10473},                                -- 冰霜震击
    [16246] = {16246},                                                   -- 节能施法 (萨满)
    [16257] = {16257, 16277, 16278, 16279, 16280},                       -- 乱舞 (萨满)
    [1326047] = {408490, 1238299, 1238300, 1326047},                     -- 熔岩爆裂
    [408345]  = {408341, 408342, 408343, 408344, 408345},                -- 火焰新星
    -- Mage
    [1459]  = {1459, 1460, 1461, 10156, 10157, 23028},                   -- 奥术智慧
    [168]   = {168, 7300, 7301, 7302, 7320, 10219, 10220},               -- 霜甲/冰甲术
    [6117]  = {6117, 22782, 22783},                                      -- 魔甲术
    [11426] = {11426, 13031, 13032, 13033},                              -- 寒冰护体
    [12536] = {12536},                                                   -- 节能施法 (法师)
    [22959] = {22959},                                                   -- 火焰易伤
    [12579] = {12579},                                                   -- 深冬之寒
    [12654] = {12654},                                                   -- 点燃
    [1326082] = {1326079, 1326080, 1326081, 1326082},                    -- 奥术愤怒
    [1239700] = {400574, 1239696, 1239697, 1239699, 1239700},            -- 奥术冲击
    [1240047] = {1312002, 400640, 1240044, 1240045, 1240046, 1240047},   -- 冰枪术
    -- Warlock
    [687]   = {687, 696, 706, 1086, 11733, 11734, 11735},                -- 恶魔皮肤/魔甲术
    [172]   = {172, 6222, 6223, 7648, 11671, 11672, 25311},              -- 腐蚀术
    [980]   = {980, 1014, 6217, 11711, 11712, 11713},                    -- 痛苦灾祸
    [348]   = {348, 707, 1094, 2941, 11665, 11667, 11668, 25309},        -- 献祭
    [18265] = {18265, 18879, 18880, 18881},                              -- 生命虹吸
    [1490]  = {1490, 11721, 11722, 1311680},                             -- 元素诅咒 (含无限服ID)
    [17862] = {17862, 17937},                                            -- 暗影诅咒
    [17941] = {17941},                                                   -- 暗影冥思 (夜幕)
    [1293813] = {412758, 1293812, 1293813},                              -- 烧尽
    [1316697] = {1316697},                                               -- 折磨 (Wrack)
    [1225228] = {1225228},                                               -- 浩劫灾祸
    -- Druid
    [1126]  = {1126, 5232, 6756, 5234, 8907, 9884, 9885, 21849, 21850},  -- 野性印记
    [467]   = {467, 782, 1075, 8914, 9756, 9910},                        -- 荆棘术
    [8921]  = {8921, 8924, 8925, 8926, 8927, 8928, 8929, 9833, 9834, 9835}, -- 月火术
    [5570]  = {5570, 24974, 24975, 24976, 24977},                        -- 虫群
    [770]   = {770, 778, 9749, 9907, 16857, 17390, 17391, 17392},        -- 精灵之火 (含野性)
    [1079]  = {1079, 9492, 9493, 9752, 9894, 9896},                      -- 割裂 (猫德)
    [1822]  = {1822, 1823, 1824, 9904},                                  -- 斜掠
    [99]    = {99, 1735, 9490, 9747, 9898},                              -- 挫志咆哮
    [16870] = {16870},                                                   -- 节能施法 (清晰预兆)
    [1238073] = {407995, 1238069, 1238070, 1238073},                     -- 原始撕咬
    [1235827] = {414644, 1235826, 1235827},                              -- 割伤 (熊德)
}

-- Build reverse map so any rank spellID can immediately look up its entire rank family.
local ID_TO_FAMILY = {}
for baseID, list in pairs(RANK_FAMILIES) do
    for _, member in ipairs(list) do
        ID_TO_FAMILY[member] = list
    end
end

-- Helper constructor for concise readable preset definitions.
local function S(id, zh, en, kind, requireID, altIDs)
    return {id = id, zh = zh, en = en, kind = kind, requireID = requireID, altIDs = altIDs}
end

-- === Complete 9-Class x 27-Spec Forever Preset Table ===
TalentSpecs.PRESETS = {
    WARRIOR = {
        protection = {
            zone1 = {
                S(6673, "战斗怒吼", "Battle Shout", "maintain"),
                S(2565, "盾牌格挡", "Shield Block", "proc"),
                S(18499, "狂暴之怒", "Berserker Rage", "proc"),
                S(871, "盾墙", "Shield Wall", "proc"),
                S(12975, "破釜沉舟", "Last Stand", "proc"),
            },
            zone2 = {
                S(7386, "破甲攻击", "Sunder Armor", "debuff"),
                S(6343, "雷霆一击", "Thunder Clap", "debuff"),
                S(1160, "挫志怒吼", "Demoralizing Shout", "debuff"),
                S(772, "撕裂", "Rend", "debuff"),
            },
            zone3 = {
                S(23922, "盾牌猛击", "Shield Slam"),
                S(6572, "复仇", "Revenge"),
                S(7386, "破甲攻击", "Sunder Armor"),
                S(6343, "雷霆一击", "Thunder Clap"),
                S(772, "撕裂", "Rend"),
                S(78, "英勇打击", "Heroic Strike"),
            },
            zone4 = {
                S(100, "冲锋", "Charge"),
                S(2687, "血性狂暴", "Bloodrage"),
                S(402927, "乘胜追击", "Victory Rush"),
                S(6673, "战斗怒吼", "Battle Shout"),
                S(1160, "挫志怒吼", "Demoralizing Shout"),
                S(845, "顺劈斩", "Cleave"),
            },
            zone5 = {
                S(2565, "盾牌格挡", "Shield Block"),
                S(871, "盾墙", "Shield Wall"),
                S(12975, "破釜沉舟", "Last Stand"),
                S(20230, "反击风暴", "Retaliation"),
                S(18499, "狂暴之怒", "Berserker Rage"),
            },
            zone6 = {
                S(72, "盾击", "Shield Bash"),
                S(355, "嘲讽", "Taunt"),
                S(694, "惩戒痛击", "Mocking Blow"),
                S(676, "缴械", "Disarm"),
                S(12809, "震荡猛击", "Concussion Blow"),
                S(1161, "挑战怒吼", "Challenging Shout"),
                S(5246, "破胆怒吼", "Intimidating Shout"),
            },
        },
        arms = {
            zone1 = {
                S(6673, "战斗怒吼", "Battle Shout", "maintain"),
                S(12292, "横扫攻击", "Sweeping Strikes", "proc"),
                S(18499, "狂暴之怒", "Berserker Rage", "proc"),
                S(20230, "反击风暴", "Retaliation", "proc"),
            },
            zone2 = {
                S(12294, "致死打击", "Mortal Strike", "debuff"),
                S(772, "撕裂", "Rend", "debuff"),
                S(7386, "破甲攻击", "Sunder Armor", "debuff"),
                S(1715, "断筋", "Hamstring", "debuff"),
                S(6343, "雷霆一击", "Thunder Clap", "debuff"),
            },
            zone3 = {
                S(12294, "致死打击", "Mortal Strike"),
                S(7384, "压制", "Overpower"),
                S(772, "撕裂", "Rend"),
                S(1680, "旋风斩", "Whirlwind"),
                S(1464, "猛击", "Slam"),
                S(5308, "斩杀", "Execute"),
            },
            zone4 = {
                S(100, "冲锋", "Charge"),
                S(12292, "横扫攻击", "Sweeping Strikes"),
                S(2687, "血性狂暴", "Bloodrage"),
                S(402927, "乘胜追击", "Victory Rush"),
                S(6673, "战斗怒吼", "Battle Shout"),
                S(78, "英勇打击", "Heroic Strike"),
            },
            zone5 = {
                S(20230, "反击风暴", "Retaliation"),
                S(871, "盾墙", "Shield Wall"),
                S(18499, "狂暴之怒", "Berserker Rage"),
                S(2565, "盾牌格挡", "Shield Block"),
            },
            zone6 = {
                S(6552, "拳击", "Pummel"),
                S(72, "盾击", "Shield Bash"),
                S(1715, "断筋", "Hamstring"),
                S(20252, "拦截", "Intercept"),
                S(5246, "破胆怒吼", "Intimidating Shout"),
                S(676, "缴械", "Disarm"),
            },
        },
        fury = {
            zone1 = {
                S(6673, "战斗怒吼", "Battle Shout", "maintain"),
                S(12966, "乱舞", "Flurry", "proc", 12319),
                S(12328, "死亡之愿", "Death Wish", "proc"),
                S(12880, "激怒", "Enrage", "proc", 12317),
                S(18499, "狂暴之怒", "Berserker Rage", "proc"),
            },
            zone2 = {
                S(7386, "破甲攻击", "Sunder Armor", "debuff"),
                S(772, "撕裂", "Rend", "debuff"),
                S(1160, "挫志怒吼", "Demoralizing Shout", "debuff"),
                S(1715, "断筋", "Hamstring", "debuff"),
            },
            zone3 = {
                S(23881, "嗜血", "Bloodthirst"),
                S(1680, "旋风斩", "Whirlwind"),
                S(78, "英勇打击", "Heroic Strike"),
                S(5308, "斩杀", "Execute"),
                S(845, "顺劈斩", "Cleave"),
                S(1464, "猛击", "Slam"),
            },
            zone4 = {
                S(12328, "死亡之愿", "Death Wish"),
                S(1719, "鲁莽", "Recklessness"),
                S(2687, "血性狂暴", "Bloodrage"),
                S(402927, "乘胜追击", "Victory Rush"),
                S(100, "冲锋", "Charge"),
                S(6673, "战斗怒吼", "Battle Shout"),
            },
            zone5 = {
                S(18499, "狂暴之怒", "Berserker Rage"),
                S(871, "盾墙", "Shield Wall"),
                S(20230, "反击风暴", "Retaliation"),
                S(12975, "破釜沉舟", "Last Stand"),
            },
            zone6 = {
                S(6552, "拳击", "Pummel"),
                S(20252, "拦截", "Intercept"),
                S(12323, "刺耳怒吼", "Piercing Howl"),
                S(1715, "断筋", "Hamstring"),
                S(5246, "破胆怒吼", "Intimidating Shout"),
                S(355, "嘲讽", "Taunt"),
            },
        },
    },

    PALADIN = {
        holy = {
            zone1 = {
                S(19742, "智慧祝福", "Blessing of Wisdom", "maintain"),
                S(20217, "王者祝福", "Blessing of Kings", "maintain"),
                S(20216, "神恩术", "Divine Favor", "proc"),
            },
            zone2 = {
                S(20186, "智慧审判", "Judgement of Wisdom", "debuff", 20166),
                S(20185, "光明审判", "Judgement of Light", "debuff", 20165),
            },
            zone3 = {
                S(19750, "圣光闪现", "Flash of Light"),
                S(635, "圣光术", "Holy Light"),
                S(20473, "神圣震击", "Holy Shock"),
                S(4987, "清洁术", "Cleanse"),
                S(1311595, "圣光守望", "Beacon of Light"),
            },
            zone4 = {
                S(20216, "神恩术", "Divine Favor"),
                S(24275, "愤怒之锤", "Hammer of Wrath"),
                S(26573, "奉献", "Consecration"),
                S(20271, "审判", "Judgement"),
                S(20166, "智慧圣印", "Seal of Wisdom"),
            },
            zone5 = {
                S(642, "圣盾术", "Divine Shield"),
                S(633, "圣疗术", "Lay on Hands"),
                S(1022, "保护祝福", "Blessing of Protection"),
                S(1044, "自由祝福", "Blessing of Freedom"),
                S(498, "圣佑术", "Divine Protection"),
            },
            zone6 = {
                S(853, "制裁之锤", "Hammer of Justice"),
                S(20066, "忏悔", "Repentance"),
                S(2878, "超度亡灵", "Turn Undead"),
            },
        },
        protection = {
            zone1 = {
                S(25780, "正义之怒", "Righteous Fury", "maintain"),
                S(20925, "神圣之盾", "Holy Shield", "proc"),
                S(20911, "庇护祝福", "Blessing of Sanctuary", "maintain"),
                S(20217, "王者祝福", "Blessing of Kings", "maintain"),
            },
            zone2 = {
                S(20186, "智慧审判", "Judgement of Wisdom", "debuff", 20166),
                S(21183, "十字军审判", "Judgement of the Crusader", "debuff", 21082),
                S(20185, "光明审判", "Judgement of Light", "debuff", 20165),
            },
            zone3 = {
                S(407632, "正义之锤", "Hammer of the Righteous"),
                S(26573, "奉献", "Consecration"),
                S(20925, "神圣之盾", "Holy Shield"),
                S(20271, "审判", "Judgement"),
                S(879, "驱邪术", "Exorcism"),
                S(24275, "愤怒之锤", "Hammer of Wrath"),
            },
            zone4 = {
                S(21084, "正义圣印", "Seal of Righteousness"),
                S(20166, "智慧圣印", "Seal of Wisdom"),
                S(1311595, "圣光守望", "Beacon of Light"),
                S(4987, "清洁术", "Cleanse"),
                S(2812, "神圣愤怒", "Holy Wrath"),
            },
            zone5 = {
                S(642, "圣盾术", "Divine Shield"),
                S(633, "圣疗术", "Lay on Hands"),
                S(1022, "保护祝福", "Blessing of Protection"),
                S(1044, "自由祝福", "Blessing of Freedom"),
                S(498, "圣佑术", "Divine Protection"),
            },
            zone6 = {
                S(853, "制裁之锤", "Hammer of Justice"),
                S(20164, "公正圣印", "Seal of Justice"),
                S(20066, "忏悔", "Repentance"),
            },
        },
        retribution = {
            zone1 = {
                S(19740, "力量祝福", "Blessing of Might", "maintain"),
                S(20375, "命令圣印", "Seal of Command", "maintain"),
                S(21084, "正义圣印", "Seal of Righteousness", "maintain"),
                S(20050, "复仇", "Vengeance", "proc", 20049),
            },
            zone2 = {
                S(21183, "十字军审判", "Judgement of the Crusader", "debuff", 21082),
                S(20186, "智慧审判", "Judgement of Wisdom", "debuff", 20166),
            },
            zone3 = {
                S(20271, "审判", "Judgement"),
                S(407632, "正义之锤", "Hammer of the Righteous"),
                S(26573, "奉献", "Consecration"),
                S(24275, "愤怒之锤", "Hammer of Wrath"),
                S(879, "驱邪术", "Exorcism"),
            },
            zone4 = {
                S(20375, "命令圣印", "Seal of Command"),
                S(21084, "正义圣印", "Seal of Righteousness"),
                S(4987, "清洁术", "Cleanse"),
                S(19750, "圣光闪现", "Flash of Light"),
                S(2812, "神圣愤怒", "Holy Wrath"),
            },
            zone5 = {
                S(642, "圣盾术", "Divine Shield"),
                S(633, "圣疗术", "Lay on Hands"),
                S(1022, "保护祝福", "Blessing of Protection"),
                S(1044, "自由祝福", "Blessing of Freedom"),
                S(498, "圣佑术", "Divine Protection"),
            },
            zone6 = {
                S(853, "制裁之锤", "Hammer of Justice"),
                S(20066, "忏悔", "Repentance"),
                S(20164, "公正圣印", "Seal of Justice"),
            },
        },
    },

    HUNTER = {
        beastmastery = {
            zone1 = {
                S(13165, "雄鹰守护", "Aspect of the Hawk", "maintain"),
                S(1299447, "野兽守护", "Aspect of the Beast", "maintain"),
                S(19574, "狂野怒火", "Bestial Wrath", "proc"),
                S(3045, "急速射击", "Rapid Fire", "proc"),
            },
            zone2 = {
                S(1130, "猎人印记", "Hunter's Mark", "debuff"),
                S(1978, "毒蛇钉刺", "Serpent Sting", "debuff"),
                S(1299332, "割伤", "Lacerate", "debuff"),
            },
            zone3 = {
                S(2643, "多重射击", "Multi-Shot"),
                S(3044, "奥术射击", "Arcane Shot"),
                S(19434, "瞄准射击", "Aimed Shot"),
                S(1978, "毒蛇钉刺", "Serpent Sting"),
                S(2973, "猛禽一击", "Raptor Strike"),
            },
            zone4 = {
                S(19574, "狂野怒火", "Bestial Wrath"),
                S(3045, "急速射击", "Rapid Fire"),
                S(1293527, "召唤雄鹰", "Summon Hawk"),
                S(1130, "猎人印记", "Hunter's Mark"),
                S(136, "治疗宠物", "Mend Pet"),
            },
            zone5 = {
                S(5384, "假死", "Feign Death"),
                S(19263, "威慑", "Deterrence"),
                S(5118, "猎豹守护", "Aspect of the Cheetah"),
                S(781, "逃脱", "Disengage"),
            },
            zone6 = {
                S(19577, "胁迫", "Intimidation"),
                S(5116, "震荡射击", "Concussive Shot"),
                S(1499, "冰冻陷阱", "Freezing Trap"),
                S(19503, "驱散射击", "Scatter Shot"),
                S(2974, "摔绊", "Wing Clip"),
                S(19801, "宁神射击", "Tranquilizing Shot"),
            },
        },
        marksmanship = {
            zone1 = {
                S(19506, "强击光环", "Trueshot Aura", "maintain"),
                S(13165, "雄鹰守护", "Aspect of the Hawk", "maintain"),
                S(3045, "急速射击", "Rapid Fire", "proc"),
            },
            zone2 = {
                S(1130, "猎人印记", "Hunter's Mark", "debuff"),
                S(1978, "毒蛇钉刺", "Serpent Sting", "debuff"),
                S(3034, "蝰蛇钉刺", "Viper Sting", "debuff"),
            },
            zone3 = {
                S(19434, "瞄准射击", "Aimed Shot"),
                S(2643, "多重射击", "Multi-Shot"),
                S(1310786, "狙击", "Sniper Shot"),
                S(3044, "奥术射击", "Arcane Shot"),
                S(1978, "毒蛇钉刺", "Serpent Sting"),
            },
            zone4 = {
                S(3045, "急速射击", "Rapid Fire"),
                S(1130, "猎人印记", "Hunter's Mark"),
                S(1293527, "召唤雄鹰", "Summon Hawk"),
                S(1510, "乱射", "Volley"),
                S(136, "治疗宠物", "Mend Pet"),
            },
            zone5 = {
                S(5384, "假死", "Feign Death"),
                S(19263, "威慑", "Deterrence"),
                S(5118, "猎豹守护", "Aspect of the Cheetah"),
                S(781, "逃脱", "Disengage"),
            },
            zone6 = {
                S(19503, "驱散射击", "Scatter Shot"),
                S(5116, "震荡射击", "Concussive Shot"),
                S(1499, "冰冻陷阱", "Freezing Trap"),
                S(2974, "摔绊", "Wing Clip"),
                S(19801, "宁神射击", "Tranquilizing Shot"),
                S(19386, "翼龙钉刺", "Wyvern Sting"),
            },
        },
        survival = {
            zone1 = {
                S(13165, "雄鹰守护", "Aspect of the Hawk", "maintain"),
                S(13163, "灵猴守护", "Aspect of the Monkey", "maintain"),
                S(19263, "威慑", "Deterrence", "proc"),
                S(3045, "急速射击", "Rapid Fire", "proc"),
            },
            zone2 = {
                S(1130, "猎人印记", "Hunter's Mark", "debuff"),
                S(1299332, "割伤", "Lacerate", "debuff"),
                S(1978, "毒蛇钉刺", "Serpent Sting", "debuff"),
                S(2974, "摔绊", "Wing Clip", "debuff"),
            },
            zone3 = {
                S(2973, "猛禽一击", "Raptor Strike"),
                S(1495, "猫鼬撕咬", "Mongoose Bite"),
                S(19306, "反击", "Counterattack"),
                S(2643, "多重射击", "Multi-Shot"),
                S(1299332, "割伤", "Lacerate"),
                S(13813, "爆炸陷阱", "Explosive Trap"),
            },
            zone4 = {
                S(1130, "猎人印记", "Hunter's Mark"),
                S(3045, "急速射击", "Rapid Fire"),
                S(13795, "献祭陷阱", "Immolation Trap"),
                S(1543, "照明弹", "Flare"),
                S(136, "治疗宠物", "Mend Pet"),
            },
            zone5 = {
                S(19263, "威慑", "Deterrence"),
                S(5384, "假死", "Feign Death"),
                S(5118, "猎豹守护", "Aspect of the Cheetah"),
                S(781, "逃脱", "Disengage"),
            },
            zone6 = {
                S(19386, "翼龙钉刺", "Wyvern Sting"),
                S(1499, "冰冻陷阱", "Freezing Trap"),
                S(13809, "冰霜陷阱", "Frost Trap"),
                S(19503, "驱散射击", "Scatter Shot"),
                S(5116, "震荡射击", "Concussive Shot"),
                S(2974, "摔绊", "Wing Clip"),
            },
        },
    },

    ROGUE = {
        assassination = {
            zone1 = {
                S(5171, "切割", "Slice and Dice", "proc"),
                S(14177, "冷血", "Cold Blood", "proc"),
                S(5277, "闪避", "Evasion", "proc"),
                S(2983, "疾跑", "Sprint", "proc"),
            },
            zone2 = {
                S(1943, "割裂", "Rupture", "debuff"),
                S(8647, "破甲", "Expose Armor", "debuff"),
                S(703, "绞喉", "Garrote", "debuff"),
            },
            zone3 = {
                S(1241584, "毁伤", "Mutilate"),
                S(53, "背刺", "Backstab"),
                S(1752, "邪恶攻击", "Sinister Strike"),
                S(2098, "剔骨", "Eviscerate"),
                S(5171, "切割", "Slice and Dice"),
                S(1943, "割裂", "Rupture"),
            },
            zone4 = {
                S(14177, "冷血", "Cold Blood"),
                S(8676, "伏击", "Ambush"),
                S(1784, "潜行", "Stealth"),
                S(703, "绞喉", "Garrote"),
                S(8647, "破甲", "Expose Armor"),
            },
            zone5 = {
                S(5277, "闪避", "Evasion"),
                S(1856, "消失", "Vanish"),
                S(2983, "疾跑", "Sprint"),
                S(1966, "佯攻", "Feint"),
            },
            zone6 = {
                S(1766, "脚踢", "Kick"),
                S(408, "肾击", "Kidney Shot"),
                S(1833, "偷袭", "Cheap Shot"),
                S(1776, "凿击", "Gouge"),
                S(2094, "致盲", "Blind"),
                S(6770, "闷棍", "Sap"),
            },
        },
        combat = {
            zone1 = {
                S(5171, "切割", "Slice and Dice", "proc"),
                S(13877, "剑刃乱舞", "Blade Flurry", "proc"),
                S(13750, "冲动", "Adrenaline Rush", "proc"),
                S(5277, "闪避", "Evasion", "proc"),
            },
            zone2 = {
                S(1943, "割裂", "Rupture", "debuff"),
                S(8647, "破甲", "Expose Armor", "debuff"),
            },
            zone3 = {
                S(1752, "邪恶攻击", "Sinister Strike"),
                S(14251, "还击", "Riposte"),
                S(2098, "剔骨", "Eviscerate"),
                S(5171, "切割", "Slice and Dice"),
                S(1943, "割裂", "Rupture"),
                S(53, "背刺", "Backstab"),
            },
            zone4 = {
                S(13877, "剑刃乱舞", "Blade Flurry"),
                S(13750, "冲动", "Adrenaline Rush"),
                S(1784, "潜行", "Stealth"),
                S(1833, "偷袭", "Cheap Shot"),
                S(8647, "破甲", "Expose Armor"),
            },
            zone5 = {
                S(5277, "闪避", "Evasion"),
                S(1856, "消失", "Vanish"),
                S(2983, "疾跑", "Sprint"),
                S(1966, "佯攻", "Feint"),
            },
            zone6 = {
                S(1766, "脚踢", "Kick"),
                S(408, "肾击", "Kidney Shot"),
                S(1776, "凿击", "Gouge"),
                S(2094, "致盲", "Blind"),
                S(6770, "闷棍", "Sap"),
                S(14251, "还击", "Riposte"),
            },
        },
        subtlety = {
            zone1 = {
                S(5171, "切割", "Slice and Dice", "proc"),
                S(14278, "鬼魅攻击", "Ghostly Strike", "proc"),
                S(5277, "闪避", "Evasion", "proc"),
                S(2983, "疾跑", "Sprint", "proc"),
            },
            zone2 = {
                S(16511, "出血", "Hemorrhage", "debuff"),
                S(1943, "割裂", "Rupture", "debuff"),
                S(703, "绞喉", "Garrote", "debuff"),
            },
            zone3 = {
                S(16511, "出血", "Hemorrhage"),
                S(53, "背刺", "Backstab"),
                S(14278, "鬼魅攻击", "Ghostly Strike"),
                S(1752, "邪恶攻击", "Sinister Strike"),
                S(2098, "剔骨", "Eviscerate"),
                S(5171, "切割", "Slice and Dice"),
            },
            zone4 = {
                S(14183, "预谋", "Premeditation"),
                S(14185, "伺机待发", "Preparation"),
                S(8676, "伏击", "Ambush"),
                S(1784, "潜行", "Stealth"),
                S(1943, "割裂", "Rupture"),
            },
            zone5 = {
                S(1856, "消失", "Vanish"),
                S(5277, "闪避", "Evasion"),
                S(2983, "疾跑", "Sprint"),
                S(1966, "佯攻", "Feint"),
            },
            zone6 = {
                S(1766, "脚踢", "Kick"),
                S(408, "肾击", "Kidney Shot"),
                S(1833, "偷袭", "Cheap Shot"),
                S(1776, "凿击", "Gouge"),
                S(2094, "致盲", "Blind"),
                S(6770, "闷棍", "Sap"),
            },
        },
    },

    PRIEST = {
        discipline = {
            zone1 = {
                S(1243, "真言术：韧", "Power Word: Fortitude", "maintain"),
                S(588, "心灵之火", "Inner Fire", "maintain"),
                S(14752, "神圣之灵", "Divine Spirit", "maintain"),
                S(10060, "能量灌注", "Power Infusion", "proc"),
            },
            zone2 = {
                S(589, "暗言术：痛", "Shadow Word: Pain", "debuff"),
                S(14914, "神圣之火", "Holy Fire", "debuff"),
            },
            zone3 = {
                S(1316995, "苦修", "Penance"),
                S(17, "真言术：盾", "Power Word: Shield"),
                S(2061, "快速治疗", "Flash Heal"),
                S(1240827, "愈合祷言", "Prayer of Mending"),
                S(139, "恢复", "Renew"),
                S(585, "惩击", "Smite"),
            },
            zone4 = {
                S(10060, "能量灌注", "Power Infusion"),
                S(14751, "心灵专注", "Inner Focus"),
                S(527, "驱散魔法", "Dispel Magic"),
                S(552, "驱除疾病", "Abolish Disease"),
                S(589, "暗言术：痛", "Shadow Word: Pain"),
            },
            zone5 = {
                S(19236, "绝望祷言", "Desperate Prayer"),
                S(1277640, "应急方案", "Contingency Plan"),
                S(586, "渐隐术", "Fade"),
                S(6346, "防护恐惧结界", "Fear Ward"),
            },
            zone6 = {
                S(8122, "心灵尖啸", "Psychic Scream"),
                S(1277455, "迷惑闪光", "Blinding Flash"),
                S(8129, "法力燃烧", "Mana Burn"),
                S(9484, "束缚亡灵", "Shackle Undead"),
                S(605, "精神控制", "Mind Control"),
            },
        },
        holy = {
            zone1 = {
                S(1243, "真言术：韧", "Power Word: Fortitude", "maintain"),
                S(588, "心灵之火", "Inner Fire", "maintain"),
                S(14752, "神圣之灵", "Divine Spirit", "maintain"),
            },
            zone2 = {
                S(589, "暗言术：痛", "Shadow Word: Pain", "debuff"),
                S(14914, "神圣之火", "Holy Fire", "debuff"),
            },
            zone3 = {
                S(2061, "快速治疗", "Flash Heal"),
                S(2060, "强效治疗术", "Greater Heal"),
                S(596, "治疗祷言", "Prayer of Healing"),
                S(139, "恢复", "Renew"),
                S(1240827, "愈合祷言", "Prayer of Mending"),
                S(1240774, "联结治疗", "Binding Heal"),
            },
            zone4 = {
                S(15237, "神圣新星", "Holy Nova"),
                S(724, "光明之泉", "Lightwell"),
                S(527, "驱散魔法", "Dispel Magic"),
                S(552, "驱除疾病", "Abolish Disease"),
                S(585, "惩击", "Smite"),
            },
            zone5 = {
                S(17, "真言术：盾", "Power Word: Shield"),
                S(19236, "绝望祷言", "Desperate Prayer"),
                S(1277640, "应急方案", "Contingency Plan"),
                S(586, "渐隐术", "Fade"),
            },
            zone6 = {
                S(8122, "心灵尖啸", "Psychic Scream"),
                S(1277455, "迷惑闪光", "Blinding Flash"),
                S(9484, "束缚亡灵", "Shackle Undead"),
                S(605, "精神控制", "Mind Control"),
            },
        },
        shadow = {
            zone1 = {
                S(15473, "暗影形态", "Shadowform", "maintain"),
                S(588, "心灵之火", "Inner Fire", "maintain"),
                S(1243, "真言术：韧", "Power Word: Fortitude", "maintain"),
            },
            zone2 = {
                S(589, "暗言术：痛", "Shadow Word: Pain", "debuff"),
                S(15286, "吸血鬼的拥抱", "Vampiric Embrace", "debuff"),
                S(2944, "噬灵瘟疫", "Devouring Plague", "debuff"),
            },
            zone3 = {
                S(8092, "心灵震爆", "Mind Blast"),
                S(15407, "精神鞭笞", "Mind Flay"),
                S(589, "暗言术：痛", "Shadow Word: Pain"),
                S(1309636, "暗言术：灭", "Shadow Word: Death"),
                S(585, "惩击", "Smite"),
            },
            zone4 = {
                S(15286, "吸血鬼的拥抱", "Vampiric Embrace"),
                S(14751, "心灵专注", "Inner Focus"),
                S(1277328, "黑暗献祭", "Dark Offering"),
                S(527, "驱散魔法", "Dispel Magic"),
                S(15473, "暗影形态", "Shadowform"),
            },
            zone5 = {
                S(17, "真言术：盾", "Power Word: Shield"),
                S(586, "渐隐术", "Fade"),
                S(1277640, "应急方案", "Contingency Plan"),
                S(19236, "绝望祷言", "Desperate Prayer"),
            },
            zone6 = {
                S(15487, "沉默", "Silence"),
                S(8122, "心灵尖啸", "Psychic Scream"),
                S(1277455, "迷惑闪光", "Blinding Flash"),
                S(605, "精神控制", "Mind Control"),
                S(8129, "法力燃烧", "Mana Burn"),
            },
        },
    },

    SHAMAN = {
        elemental = {
            zone1 = {
                S(408510, "水之护盾", "Water Shield", "maintain"),
                S(324, "闪电之盾", "Lightning Shield", "maintain"),
                S(16246, "节能施法", "Clearcasting", "proc", 16164),
                S(16166, "元素掌握", "Elemental Mastery", "proc"),
            },
            zone2 = {
                S(8050, "烈焰震击", "Flame Shock", "debuff"),
                S(8056, "冰霜震击", "Frost Shock", "debuff"),
            },
            zone3 = {
                S(403, "闪电箭", "Lightning Bolt"),
                S(1326047, "熔岩爆裂", "Lava Burst"),
                S(421, "闪电链", "Chain Lightning"),
                S(8050, "烈焰震击", "Flame Shock"),
                S(408345, "火焰新星", "Fire Nova"),
            },
            zone4 = {
                S(16166, "元素掌握", "Elemental Mastery"),
                S(16188, "自然迅捷", "Nature's Swiftness"),
                S(370, "净化术", "Purge"),
                S(437009, "图腾投射", "Totemic Projection"),
                S(3599, "灼热图腾", "Searing Totem"),
            },
            zone5 = {
                S(8004, "次级治疗波", "Lesser Healing Wave"),
                S(331, "治疗波", "Healing Wave"),
                S(5730, "石爪图腾", "Stoneclaw Totem"),
                S(8177, "根基图腾", "Grounding Totem"),
                S(8143, "战栗图腾", "Tremor Totem"),
            },
            zone6 = {
                S(8042, "地震术", "Earth Shock"),
                S(8056, "冰霜震击", "Frost Shock"),
                S(2484, "地缚图腾", "Earthbind Totem"),
                S(370, "净化术", "Purge"),
            },
        },
        enhancement = {
            zone1 = {
                S(324, "闪电之盾", "Lightning Shield", "maintain"),
                S(408510, "水之护盾", "Water Shield", "maintain"),
                S(16257, "乱舞", "Flurry", "proc", 16256),
                S(16246, "节能施法", "Clearcasting", "proc", 16164),
            },
            zone2 = {
                S(8050, "烈焰震击", "Flame Shock", "debuff"),
                S(8056, "冰霜震击", "Frost Shock", "debuff"),
            },
            zone3 = {
                S(17364, "风暴打击", "Stormstrike"),
                S(8042, "地震术", "Earth Shock"),
                S(8050, "烈焰震击", "Flame Shock"),
                S(408345, "火焰新星", "Fire Nova"),
                S(421, "闪电链", "Chain Lightning"),
                S(1326047, "熔岩爆裂", "Lava Burst"),
            },
            zone4 = {
                S(437009, "图腾投射", "Totemic Projection"),
                S(370, "净化术", "Purge"),
                S(8232, "风怒武器", "Windfury Weapon"),
                S(8024, "火舌武器", "Flametongue Weapon"),
                S(1325256, "法力之潮图腾", "Mana Tide Totem"),
            },
            zone5 = {
                S(8004, "次级治疗波", "Lesser Healing Wave"),
                S(5730, "石爪图腾", "Stoneclaw Totem"),
                S(8177, "根基图腾", "Grounding Totem"),
                S(8143, "战栗图腾", "Tremor Totem"),
                S(2645, "幽魂之狼", "Ghost Wolf"),
            },
            zone6 = {
                S(8042, "地震术", "Earth Shock"),
                S(8056, "冰霜震击", "Frost Shock"),
                S(2484, "地缚图腾", "Earthbind Totem"),
                S(370, "净化术", "Purge"),
            },
        },
        restoration = {
            zone1 = {
                S(408510, "水之护盾", "Water Shield", "maintain"),
                S(324, "闪电之盾", "Lightning Shield", "maintain"),
                S(16188, "自然迅捷", "Nature's Swiftness", "proc"),
            },
            zone2 = {
                S(8050, "烈焰震击", "Flame Shock", "debuff"),
            },
            zone3 = {
                S(1064, "治疗链", "Chain Heal"),
                S(1239243, "激流", "Riptide"),
                S(8004, "次级治疗波", "Lesser Healing Wave"),
                S(331, "治疗波", "Healing Wave"),
                S(526, "消毒术", "Cure Poison"),
            },
            zone4 = {
                S(16188, "自然迅捷", "Nature's Swiftness"),
                S(1325256, "法力之潮图腾", "Mana Tide Totem"),
                S(370, "净化术", "Purge"),
                S(437009, "图腾投射", "Totemic Projection"),
                S(2870, "祛病术", "Cure Disease"),
            },
            zone5 = {
                S(8177, "根基图腾", "Grounding Totem"),
                S(8143, "战栗图腾", "Tremor Totem"),
                S(5730, "石爪图腾", "Stoneclaw Totem"),
                S(2645, "幽魂之狼", "Ghost Wolf"),
            },
            zone6 = {
                S(8042, "地震术", "Earth Shock"),
                S(8056, "冰霜震击", "Frost Shock"),
                S(2484, "地缚图腾", "Earthbind Totem"),
                S(370, "净化术", "Purge"),
            },
        },
    },

    MAGE = {
        arcane = {
            zone1 = {
                S(1459, "奥术智慧", "Arcane Intellect", "maintain"),
                S(6117, "魔甲术", "Mage Armor", "maintain"),
                S(12536, "节能施法", "Clearcasting", "proc", 11213),
                S(12042, "奥术强化", "Arcane Power", "proc"),
                S(12043, "气定神闲", "Presence of Mind", "proc"),
            },
            zone2 = {
                S(22959, "火焰易伤", "Fire Vulnerability", "debuff", 2948),
                S(12579, "深冬之寒", "Winter's Chill", "debuff", 11180),
            },
            zone3 = {
                S(1239700, "奥术冲击", "Arcane Blast"),
                S(5143, "奥术飞弹", "Arcane Missiles"),
                S(1326082, "奥术愤怒", "Arcane Wrath"),
                S(133, "火球术", "Fireball"),
                S(116, "寒冰箭", "Frostbolt"),
                S(1449, "魔爆术", "Arcane Explosion"),
            },
            zone4 = {
                S(12042, "奥术强化", "Arcane Power"),
                S(12043, "气定神闲", "Presence of Mind"),
                S(12051, "唤醒", "Evocation"),
                S(2136, "火焰冲击", "Fire Blast"),
                S(475, "解除次级诅咒", "Remove Lesser Curse"),
            },
            zone5 = {
                S(1953, "闪现术", "Blink"),
                S(11958, "寒冰屏障", "Ice Block"),
                S(11426, "寒冰护体", "Ice Barrier"),
                S(1463, "法力护盾", "Mana Shield"),
            },
            zone6 = {
                S(2139, "法术反制", "Counterspell"),
                S(118, "变形术", "Polymorph"),
                S(122, "冰霜新星", "Frost Nova"),
                S(120, "冰锥术", "Cone of Cold"),
            },
        },
        fire = {
            zone1 = {
                S(1459, "奥术智慧", "Arcane Intellect", "maintain"),
                S(6117, "魔甲术", "Mage Armor", "maintain"),
                S(11129, "燃烧", "Combustion", "proc"),
                S(12536, "节能施法", "Clearcasting", "proc", 11213),
            },
            zone2 = {
                S(22959, "火焰易伤", "Fire Vulnerability", "debuff", 2948),
                S(12654, "点燃", "Ignite", "debuff", 11119),
            },
            zone3 = {
                S(133, "火球术", "Fireball"),
                S(2948, "灼烧", "Scorch"),
                S(2136, "火焰冲击", "Fire Blast"),
                S(1237313, "霜火之箭", "Frostfire Bolt"),
                S(11366, "炎爆术", "Pyroblast"),
                S(11113, "冲击波", "Blast Wave"),
            },
            zone4 = {
                S(11129, "燃烧", "Combustion"),
                S(2120, "烈焰风暴", "Flamestrike"),
                S(12051, "唤醒", "Evocation"),
                S(1449, "魔爆术", "Arcane Explosion"),
                S(475, "解除次级诅咒", "Remove Lesser Curse"),
            },
            zone5 = {
                S(1953, "闪现术", "Blink"),
                S(11958, "寒冰屏障", "Ice Block"),
                S(1463, "法力护盾", "Mana Shield"),
                S(543, "防护火焰结界", "Fire Ward"),
            },
            zone6 = {
                S(2139, "法术反制", "Counterspell"),
                S(118, "变形术", "Polymorph"),
                S(122, "冰霜新星", "Frost Nova"),
                S(11113, "冲击波", "Blast Wave"),
                S(120, "冰锥术", "Cone of Cold"),
            },
        },
        frost = {
            zone1 = {
                S(1459, "奥术智慧", "Arcane Intellect", "maintain"),
                S(168, "霜甲术", "Frost Armor", "maintain"),
                S(11426, "寒冰护体", "Ice Barrier", "proc"),
                S(12536, "节能施法", "Clearcasting", "proc", 11213),
            },
            zone2 = {
                S(12579, "深冬之寒", "Winter's Chill", "debuff", 11180),
                S(122, "冰霜新星", "Frost Nova", "debuff"),
                S(120, "冰锥术", "Cone of Cold", "debuff"),
            },
            zone3 = {
                S(116, "寒冰箭", "Frostbolt"),
                S(1240047, "冰枪术", "Ice Lance"),
                S(1326055, "冰霜冲击", "Frost Strike"),
                S(1237313, "霜火之箭", "Frostfire Bolt"),
                S(2136, "火焰冲击", "Fire Blast"),
                S(10, "暴风雪", "Blizzard"),
            },
            zone4 = {
                S(12472, "急速冷却", "Cold Snap"),
                S(12051, "唤醒", "Evocation"),
                S(1449, "魔爆术", "Arcane Explosion"),
                S(475, "解除次级诅咒", "Remove Lesser Curse"),
            },
            zone5 = {
                S(11958, "寒冰屏障", "Ice Block"),
                S(11426, "寒冰护体", "Ice Barrier"),
                S(1953, "闪现术", "Blink"),
                S(1463, "法力护盾", "Mana Shield"),
                S(6143, "防护冰霜结界", "Frost Ward"),
            },
            zone6 = {
                S(2139, "法术反制", "Counterspell"),
                S(122, "冰霜新星", "Frost Nova"),
                S(118, "变形术", "Polymorph"),
                S(120, "冰锥术", "Cone of Cold"),
            },
        },
    },

    WARLOCK = {
        affliction = {
            zone1 = {
                S(687, "恶魔皮肤", "Demon Skin", "maintain"),
                S(17941, "暗影冥思", "Shadow Trance", "proc", 18094),
                S(19028, "灵魂链接", "Soul Link", "maintain"),
            },
            zone2 = {
                S(172, "腐蚀术", "Corruption", "debuff"),
                S(980, "痛苦灾祸", "Bane of Agony", "debuff"),
                S(18265, "生命虹吸", "Siphon Life", "debuff"),
                S(348, "献祭", "Immolate", "debuff"),
                S(1490, "元素诅咒", "Curse of the Elements", "debuff"),
            },
            zone3 = {
                S(172, "腐蚀术", "Corruption"),
                S(980, "痛苦灾祸", "Bane of Agony"),
                S(686, "暗影箭", "Shadow Bolt"),
                S(689, "吸取生命", "Drain Life"),
                S(1120, "吸取灵魂", "Drain Soul"),
                S(18265, "生命虹吸", "Siphon Life"),
            },
            zone4 = {
                S(1454, "生命分流", "Life Tap"),
                S(18220, "黑暗契约", "Dark Pact"),
                S(1490, "元素诅咒", "Curse of the Elements"),
                S(1714, "语言诅咒", "Curse of Tongues"),
                S(348, "献祭", "Immolate"),
            },
            zone5 = {
                S(6789, "死亡缠绕", "Death Coil"),
                S(6229, "防护暗影结界", "Shadow Ward"),
                S(755, "生命通道", "Health Funnel"),
            },
            zone6 = {
                S(5782, "恐惧术", "Fear"),
                S(5484, "恐惧嚎叫", "Howl of Terror"),
                S(710, "放逐术", "Banish"),
                S(18223, "疲劳诅咒", "Curse of Exhaustion"),
            },
        },
        demonology = {
            zone1 = {
                S(687, "恶魔皮肤", "Demon Skin", "maintain"),
                S(19028, "灵魂链接", "Soul Link", "maintain"),
                S(18708, "恶魔支配", "Fel Domination", "proc"),
            },
            zone2 = {
                S(172, "腐蚀术", "Corruption", "debuff"),
                S(348, "献祭", "Immolate", "debuff"),
                S(980, "痛苦灾祸", "Bane of Agony", "debuff"),
                S(1490, "元素诅咒", "Curse of the Elements", "debuff"),
            },
            zone3 = {
                S(686, "暗影箭", "Shadow Bolt"),
                S(1293813, "烧尽", "Incinerate"),
                S(172, "腐蚀术", "Corruption"),
                S(348, "献祭", "Immolate"),
                S(689, "吸取生命", "Drain Life"),
            },
            zone4 = {
                S(1454, "生命分流", "Life Tap"),
                S(18708, "恶魔支配", "Fel Domination"),
                S(18788, "恶魔牺牲", "Demonic Sacrifice"),
                S(755, "生命通道", "Health Funnel"),
                S(1490, "元素诅咒", "Curse of the Elements"),
            },
            zone5 = {
                S(6789, "死亡缠绕", "Death Coil"),
                S(19028, "灵魂链接", "Soul Link"),
                S(6229, "防护暗影结界", "Shadow Ward"),
            },
            zone6 = {
                S(5782, "恐惧术", "Fear"),
                S(5484, "恐惧嚎叫", "Howl of Terror"),
                S(710, "放逐术", "Banish"),
                S(1098, "奴役恶魔", "Enslave Demon"),
            },
        },
        destruction = {
            zone1 = {
                S(687, "恶魔皮肤", "Demon Skin", "maintain"),
                S(17941, "暗影冥思", "Shadow Trance", "proc", 18094),
            },
            zone2 = {
                S(348, "献祭", "Immolate", "debuff"),
                S(1490, "元素诅咒", "Curse of the Elements", "debuff"),
                S(17862, "暗影诅咒", "Curse of Shadow", "debuff"),
                S(172, "腐蚀术", "Corruption", "debuff"),
            },
            zone3 = {
                S(686, "暗影箭", "Shadow Bolt"),
                S(1293813, "烧尽", "Incinerate"),
                S(17877, "暗影灼烧", "Shadowburn"),
                S(17962, "燃烧", "Conflagrate"),
                S(348, "献祭", "Immolate"),
                S(5676, "灼热之痛", "Searing Pain"),
            },
            zone4 = {
                S(1454, "生命分流", "Life Tap"),
                S(5740, "火焰之雨", "Rain of Fire"),
                S(1949, "地狱烈焰", "Hellfire"),
                S(1490, "元素诅咒", "Curse of the Elements"),
                S(6353, "灵魂之火", "Soul Fire"),
            },
            zone5 = {
                S(6789, "死亡缠绕", "Death Coil"),
                S(6229, "防护暗影结界", "Shadow Ward"),
                S(755, "生命通道", "Health Funnel"),
            },
            zone6 = {
                S(5782, "恐惧术", "Fear"),
                S(5484, "恐惧嚎叫", "Howl of Terror"),
                S(710, "放逐术", "Banish"),
                S(1714, "语言诅咒", "Curse of Tongues"),
            },
        },
    },

    DRUID = {
        balance = {
            zone1 = {
                S(1126, "野性印记", "Mark of the Wild", "maintain"),
                S(467, "荆棘术", "Thorns", "maintain"),
                S(24858, "枭兽形态", "Moonkin Form", "maintain"),
                S(16870, "节能施法", "Clearcasting", "proc", 16864),
            },
            zone2 = {
                S(8921, "月火术", "Moonfire", "debuff"),
                S(5570, "虫群", "Insect Swarm", "debuff"),
                S(770, "精灵之火", "Faerie Fire", "debuff"),
            },
            zone3 = {
                S(2912, "星火术", "Starfire"),
                S(5176, "愤怒", "Wrath"),
                S(8921, "月火术", "Moonfire"),
                S(5570, "虫群", "Insect Swarm"),
                S(16914, "飓风", "Hurricane"),
            },
            zone4 = {
                S(29166, "激活", "Innervate"),
                S(770, "精灵之火", "Faerie Fire"),
                S(16689, "自然之握", "Nature's Grasp"),
                S(2782, "解除诅咒", "Remove Curse"),
                S(2893, "驱毒术", "Abolish Poison"),
            },
            zone5 = {
                S(22812, "树皮术", "Barkskin"),
                S(774, "回春术", "Rejuvenation"),
                S(8936, "愈合", "Regrowth"),
                S(5185, "治疗之触", "Healing Touch"),
            },
            zone6 = {
                S(339, "纠缠根须", "Entangling Roots"),
                S(2637, "休眠", "Hibernate"),
                S(5211, "重击", "Bash"),
            },
        },
        feral = {
            zone1 = {
                S(1126, "野性印记", "Mark of the Wild", "maintain"),
                S(467, "荆棘术", "Thorns", "maintain"),
                S(16870, "节能施法", "Clearcasting", "proc", 16864),
                S(5217, "猛虎之怒", "Tiger's Fury", "proc"),
                S(5229, "激怒", "Enrage", "proc"),
            },
            zone2 = {
                S(1079, "割裂", "Rip", "debuff"),
                S(1822, "斜掠", "Rake", "debuff"),
                S(1235827, "割伤", "Lacerate", "debuff"),
                S(16857, "精灵之火（野性）", "Faerie Fire (Feral)", "debuff"),
                S(99, "挫志咆哮", "Demoralizing Roar", "debuff"),
            },
            zone3 = {
                S(5221, "撕碎", "Shred"),
                S(1082, "爪击", "Claw"),
                S(1238073, "原始撕咬", "Primal Bite"),
                S(22568, "凶猛撕咬", "Ferocious Bite"),
                S(6807, "重殴", "Maul"),
                S(779, "横扫", "Swipe"),
            },
            zone4 = {
                S(16857, "精灵之火（野性）", "Faerie Fire (Feral)"),
                S(5217, "猛虎之怒", "Tiger's Fury"),
                S(5229, "激怒", "Enrage"),
                S(1079, "割裂", "Rip"),
                S(29166, "激活", "Innervate"),
            },
            zone5 = {
                S(22812, "树皮术", "Barkskin"),
                S(22842, "狂暴回复", "Frenzied Regeneration"),
                S(1850, "急奔", "Dash"),
                S(774, "回春术", "Rejuvenation"),
            },
            zone6 = {
                S(5211, "重击", "Bash"),
                S(6795, "低吼", "Growl"),
                S(16979, "野性冲锋", "Feral Charge"),
                S(5209, "挑战咆哮", "Challenging Roar"),
                S(339, "纠缠根须", "Entangling Roots"),
                S(9005, "突袭", "Pounce"),
            },
        },
        restoration = {
            zone1 = {
                S(1126, "野性印记", "Mark of the Wild", "maintain"),
                S(467, "荆棘术", "Thorns", "maintain"),
                S(16870, "节能施法", "Clearcasting", "proc", 16864),
                S(17116, "自然迅捷", "Nature's Swiftness", "proc"),
            },
            zone2 = {
                S(770, "精灵之火", "Faerie Fire", "debuff"),
                S(8921, "月火术", "Moonfire", "debuff"),
                S(5570, "虫群", "Insect Swarm", "debuff"),
            },
            zone3 = {
                S(5185, "治疗之触", "Healing Touch"),
                S(774, "回春术", "Rejuvenation"),
                S(8936, "愈合", "Regrowth"),
                S(1238215, "野性成长", "Wild Growth"),
                S(18562, "迅捷治愈", "Swiftmend"),
                S(740, "宁静", "Tranquility"),
            },
            zone4 = {
                S(29166, "激活", "Innervate"),
                S(17116, "自然迅捷", "Nature's Swiftness"),
                S(2893, "驱毒术", "Abolish Poison"),
                S(2782, "解除诅咒", "Remove Curse"),
                S(1237951, "起死回生", "Revive"),
            },
            zone5 = {
                S(22812, "树皮术", "Barkskin"),
                S(16689, "自然之握", "Nature's Grasp"),
                S(1850, "急奔", "Dash"),
            },
            zone6 = {
                S(339, "纠缠根须", "Entangling Roots"),
                S(2637, "休眠", "Hibernate"),
                S(5211, "重击", "Bash"),
                S(16979, "野性冲锋", "Feral Charge"),
            },
        },
    },
}

-- === Bounded 286px Dynamic Zone Layout Math (Shared by Zones 1..6) ===

function TalentSpecs.ComputeZoneLayout(count, maxSize, minSize, align, side, zoneX, zoneWidth)
    zoneWidth = zoneWidth or TalentSpecs.ZONE_WIDTH
    zoneX = zoneX or 0
    count = math.max(0, math.min(TalentSpecs.MAX_PER_ZONE, math.floor(count or 0)))
    if count == 0 then
        return maxSize or 40, 4, {}
    end
    local gap = (count >= 7) and 3 or 4
    local raw = math.floor((zoneWidth - (count - 1) * gap) / count)
    local size = math.max(minSize or 24, math.min(maxSize or 54, raw))
    local totalW = count * size + (count - 1) * gap
    if totalW > zoneWidth then
        size = math.max(16, math.floor((zoneWidth - (count - 1) * gap) / count))
        totalW = count * size + (count - 1) * gap
    end

    align = align or "towardCenter"
    local positions = {}
    if align == "center" then
        local startX = zoneX + math.floor((zoneWidth - totalW) / 2)
        for k = 1, count do
            positions[k] = startX + (k - 1) * (size + gap)
        end
    elseif align == "outward" then
        if side == "right" then
            -- Right side outward: anchor to right edge, grow leftwards
            for k = 1, count do
                positions[k] = zoneX + zoneWidth - k * size - (k - 1) * gap
            end
        else
            -- Left side outward: anchor to left edge, grow rightwards
            for k = 1, count do
                positions[k] = zoneX + (k - 1) * (size + gap)
            end
        end
    else
        -- "towardCenter" (default D2): index 1 sits closest to the center orb, growing outward
        if side == "left" then
            for k = 1, count do
                positions[k] = zoneX + zoneWidth - k * size - (k - 1) * gap
            end
        else
            for k = 1, count do
                positions[k] = zoneX + (k - 1) * (size + gap)
            end
        end
    end
    return size, gap, positions, totalW
end

-- === Interface 16001 Multi-Tier Talent Spec Detector ===

local function detectViaCTraits()
    local T = C_Traits
    if type(T) ~= "table" or type(T.GetConfigInfo) ~= "function" then return nil end

    local configs = {}
    local S = C_SpecializationInfo
    if type(S) == "table" and type(S.GetActiveSpecGroup) == "function"
        and type(S.GetCombatConfigIDForSpecGroup) == "function" then
        local group = Safe.call(S.GetActiveSpecGroup)
        if Safe.finite(group) then
            local cfg = Safe.call(S.GetCombatConfigIDForSpecGroup, group)
            if Safe.finite(cfg) and cfg > 0 then configs[#configs + 1] = cfg end
        end
    end
    local CT = C_ClassTalents
    if type(CT) == "table" and type(CT.GetActiveConfigID) == "function" then
        local cfg = Safe.call(CT.GetActiveConfigID)
        if Safe.finite(cfg) and cfg > 0 and cfg ~= configs[1] then configs[#configs + 1] = cfg end
    end
    if #configs == 0 then return nil end

    for _, configID in ipairs(configs) do
        local info = Safe.call(T.GetConfigInfo, configID)
        local treeIDs = Safe.tableOK(info) and Safe.field(info, "treeIDs")
        local treeID = Safe.tableOK(treeIDs) and Safe.field(treeIDs, 1)
        if Safe.finite(treeID) then
            local cols = {}
            if type(T.GetGroupDisplayInfoByTreeID) == "function" then
                local shown = Safe.call(T.GetGroupDisplayInfoByTreeID, treeID)
                if Safe.tableOK(shown) then
                    for i, d in ipairs(shown) do
                        local gid = Safe.tableOK(d) and Safe.field(d, "groupID")
                        if gid ~= nil then
                            local ord = Safe.field(d, "orderIndex")
                            cols[#cols + 1] = {
                                id = gid,
                                name = Safe.field(d, "displayName"),
                                order = Safe.finite(ord) and ord or i,
                                seq = i,
                            }
                        end
                    end
                    table.sort(cols, function(a, b)
                        if a.order ~= b.order then return a.order < b.order end
                        return a.seq < b.seq
                    end)
                end
            end

            -- Fast path: GetGroupCurrencyInfo (matches Blizzard Camelot talent headers directly)
            if #cols >= 3 and type(T.GetGroupCurrencyInfo) == "function" then
                local ids = {}
                for i = 1, #cols do ids[i] = cols[i].id end
                local groups = Safe.call(T.GetGroupCurrencyInfo, configID, ids)
                if Safe.tableOK(groups) then
                    local spentByID = {}
                    for _, g in ipairs(groups) do
                        local gid = Safe.tableOK(g) and Safe.field(g, "groupID")
                        local curList = Safe.tableOK(g) and Safe.field(g, "currencyInfos")
                        local cur1 = Safe.tableOK(curList) and Safe.field(curList, 1)
                        local spent = Safe.tableOK(cur1) and Safe.field(cur1, "spent")
                        if gid ~= nil and Safe.finite(spent) then
                            spentByID[gid] = spent
                        end
                    end
                    local pts, total = {0, 0, 0}, 0
                    for i = 1, 3 do
                        pts[i] = spentByID[cols[i].id] or 0
                        total = total + pts[i]
                    end
                    if total > 0 then return pts end
                end
            end

            -- Node-sum path: GetTreeNodes + GetNodeInfo ranksPurchased
            if type(T.GetTreeNodes) == "function" and type(T.GetNodeInfo) == "function" then
                local nodeIDs = Safe.call(T.GetTreeNodes, treeID)
                if Safe.tableOK(nodeIDs) and #nodeIDs > 0 then
                    local colOf = {}
                    for i, c in ipairs(cols) do colOf[c.id] = i end
                    local pts, total = {0, 0, 0}, 0
                    for _, nid in ipairs(nodeIDs) do
                        local ninfo = Safe.call(T.GetNodeInfo, configID, nid)
                        if Safe.tableOK(ninfo) then
                            local rank = Safe.field(ninfo, "ranksPurchased")
                            if not Safe.finite(rank) then rank = Safe.field(ninfo, "activeRank") end
                            if Safe.finite(rank) and rank > 0 then
                                local gids = Safe.field(ninfo, "groupIDs")
                                local col
                                if Safe.tableOK(gids) then
                                    for _, g in ipairs(gids) do
                                        if colOf[g] then col = colOf[g]; break end
                                    end
                                end
                                if col and col >= 1 and col <= 3 then
                                    pts[col] = pts[col] + rank
                                    total = total + rank
                                end
                            end
                        end
                    end
                    if total > 0 then return pts end
                end
            end
        end
    end
    return nil
end

local function detectViaSpecInfo()
    local S = C_SpecializationInfo
    if type(S) ~= "table" then return nil, nil end
    if type(S.GetSpecialization) == "function" then
        local idx = Safe.call(S.GetSpecialization)
        if Safe.finite(idx) and idx >= 1 and idx <= 3 then
            return nil, math.floor(idx)
        end
    end
    if type(S.GetSpecializationInfo) == "function" then
        local pts, total = {0, 0, 0}, 0
        for i = 1, 3 do
            local ok, _, _, _, _, _, _, spent = pcall(S.GetSpecializationInfo, i)
            if ok and Safe.finite(spent) and spent > 0 then
                pts[i] = spent
                total = total + spent
            end
        end
        if total > 0 then return pts, nil end
    end
    return nil, nil
end

local function detectViaClassicTabs()
    if type(GetTalentTabInfo) ~= "function" then return nil end
    local pts, total = {0, 0, 0}, 0
    for i = 1, 3 do
        local ok, a, b, c, d, e = pcall(GetTalentTabInfo, i)
        if ok then
            -- Classic 1.15 uses (name, icon, pointsSpent); TBC/Wrath/Cata uses (id, name, desc, icon, pointsSpent)
            local spent = (Safe.finite(c) and c) or (Safe.finite(e) and e) or 0
            if spent > 0 then
                pts[i] = spent
                total = total + spent
            end
        end
    end
    if total > 0 then return pts end
    return nil
end

function TalentSpecs.DetectSpec(classToken)
    classToken = classToken or Safe.playerClass() or "WARRIOR"
    local defs = TalentSpecs.CLASS_SPECS[classToken]
    if not defs then
        return classToken .. ":default", 0, "通用", {0, 0, 0}
    end

    local pts, explicitIdx
    pts = detectViaCTraits()
    if not pts then
        local sPts, sIdx = detectViaSpecInfo()
        pts, explicitIdx = sPts, sIdx
    end
    if not pts and not explicitIdx then
        pts = detectViaClassicTabs()
    end

    local bestIdx = 0
    if explicitIdx and defs[explicitIdx] then
        bestIdx = explicitIdx
    elseif pts then
        local bestPts = 0
        for i = 1, 3 do
            if (pts[i] or 0) > bestPts then
                bestPts = pts[i]
                bestIdx = i
            end
        end
    end

    -- If no talent points spent yet (Lv.1-9), default to the class's primary tree (index 1)
    -- while keeping specIndex = 0 so UI displays "通用" clearly.
    if bestIdx == 0 then
        return classToken .. ":" .. defs[1].slug, 0, defs[1].name .. "（未点天赋默认）", pts or {0, 0, 0}
    end
    local d = defs[bestIdx]
    return classToken .. ":" .. d.slug, bestIdx, d.name, pts or {0, 0, 0}
end

function TalentSpecs.GetSpecLabel(specKey)
    if type(specKey) ~= "string" then return "通用" end
    local cls, slug = specKey:match("^([A-Z]+):([a-z]+)$")
    local defs = cls and TalentSpecs.CLASS_SPECS[cls]
    if defs then
        for _, d in ipairs(defs) do
            if d.slug == slug then
                return (ClassInfo.NAMES[cls] or cls) .. " · " .. d.name
            end
        end
    end
    return specKey
end

-- === Learned-Only Spell Index & Highest-Rank Resolver ===

function TalentSpecs.BuildSpellIndex()
    local byName = {}
    local byID = {}
    local passiveNames = {}
    local passiveIDs = {}

    local book = C_SpellBook
    local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player
    local spellType = Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.Spell
    if type(book) == "table" and bank ~= nil and spellType ~= nil
        and type(book.GetNumSpellBookSkillLines) == "function"
        and type(book.GetSpellBookSkillLineInfo) == "function"
        and type(book.GetSpellBookItemInfo) == "function" then
        local count = Safe.call(book.GetNumSpellBookSkillLines)
        if Safe.finite(count) and count >= 0 and count <= 200 then
            for i = 1, count do
                local line = Safe.call(book.GetSpellBookSkillLineInfo, i)
                if Safe.tableOK(line) then
                    local offset = Safe.field(line, "itemIndexOffset")
                    local amount = Safe.field(line, "numSpellBookItems")
                    if Safe.finite(offset) and offset >= 0 and Safe.finite(amount) and amount >= 0 and amount <= 1000 then
                        for index = offset + 1, offset + amount do
                            local item = Safe.call(book.GetSpellBookItemInfo, index, bank)
                            if Safe.tableOK(item) then
                                local kind = Safe.field(item, "itemType")
                                local id = Safe.field(item, "spellID")
                                local offSpec = Safe.field(item, "isOffSpec")
                                local passive = Safe.field(item, "isPassive")
                                local name = Safe.text(Safe.field(item, "name"))
                                local icon = Safe.field(item, "iconID")
                                if kind == spellType and offSpec == false and Safe.validID(id) and name ~= "" then
                                    if passive == true then
                                        passiveIDs[id] = true
                                        passiveNames[name] = true
                                    else
                                        byID[id] = {id = id, name = name, icon = icon}
                                        local bucket = byName[name]
                                        if not bucket then
                                            bucket = {highestID = id, icon = icon, ids = {[id] = true}}
                                            byName[name] = bucket
                                        else
                                            bucket.ids[id] = true
                                            -- Higher rank spells generally appear later in the book or have higher IDs
                                            bucket.highestID = id
                                            if icon then bucket.icon = icon end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    return {
        byName = byName,
        byID = byID,
        passiveNames = passiveNames,
        passiveIDs = passiveIDs,
    }
end

local function isKnownRaw(id)
    if not Safe.validID(id) then return false end
    local book = C_SpellBook
    local fn = (type(book) == "table" and book.IsSpellKnown) or IsPlayerSpell or IsSpellKnown
    if type(fn) == "function" and Safe.call(fn, id) == true then return true end
    return false
end

function TalentSpecs.GetAllAuraIDs(spellID, localizedName, idx)
    local set = {}
    if Safe.validID(spellID) then
        set[spellID] = true
        local fam = ID_TO_FAMILY[spellID]
        if fam then
            for _, member in ipairs(fam) do set[member] = true end
        end
    end
    local name = localizedName
    if (not name or name == "") and Safe.validID(spellID) then
        name = select(1, ClassInfo.spellInfo(spellID))
    end
    idx = idx or TalentSpecs.BuildSpellIndex()
    if name and idx.byName[name] then
        for rid in pairs(idx.byName[name].ids) do set[rid] = true end
    end
    return set
end

function TalentSpecs.ResolveEntry(entry, idx, filterLearned)
    if not entry or not Safe.validID(entry.id) then return nil end
    idx = idx or TalentSpecs.BuildSpellIndex()

    local apiName, apiIcon = ClassInfo.spellInfo(entry.id)
    local namesToTry = {}
    if type(apiName) == "string" and apiName ~= "" then namesToTry[#namesToTry + 1] = apiName end
    if type(entry.zh) == "string" and entry.zh ~= "" then namesToTry[#namesToTry + 1] = entry.zh end
    if type(entry.en) == "string" and entry.en ~= "" then namesToTry[#namesToTry + 1] = entry.en end

    local matchedBucket
    for _, nm in ipairs(namesToTry) do
        if idx.byName[nm] then matchedBucket = idx.byName[nm]; break end
    end

    local learned = false
    local castID = entry.id
    local icon = apiIcon

    if matchedBucket then
        learned = true
        castID = matchedBucket.highestID
        icon = matchedBucket.icon or icon
    elseif idx.byID[entry.id] then
        learned = true
        castID = entry.id
        icon = idx.byID[entry.id].icon or icon
    elseif isKnownRaw(entry.id) then
        learned = true
        castID = entry.id
    end

    -- Check family ranks for active spells (e.g. Battle Shout Rank 3 known when entry.id is Rank 1)
    if not learned then
        local fam = ID_TO_FAMILY[entry.id]
        if fam then
            for _, rid in ipairs(fam) do
                if idx.byID[rid] then
                    learned = true
                    castID = rid
                    icon = idx.byID[rid].icon or icon
                elseif isKnownRaw(rid) then
                    learned = true
                    castID = rid
                end
            end
        end
    end

    -- For proc/debuff entries driven by a talent or prerequisite spell (e.g. Flurry, Clearcasting, Nightfall)
    if not learned and entry.requireID then
        local reqName = select(1, ClassInfo.spellInfo(entry.requireID))
        if idx.byID[entry.requireID] or idx.passiveIDs[entry.requireID] or isKnownRaw(entry.requireID)
            or (reqName and (idx.byName[reqName] or idx.passiveNames[reqName])) then
            learned = true
            castID = entry.id
        end
    end

    if filterLearned and not learned then return nil end

    local auraIDs = TalentSpecs.GetAllAuraIDs(castID, apiName or entry.zh, idx)
    auraIDs[entry.id] = true
    if entry.altIDs then
        for _, aid in ipairs(entry.altIDs) do auraIDs[aid] = true end
    end
    local fam = ID_TO_FAMILY[entry.id]
    if fam then
        for _, rid in ipairs(fam) do auraIDs[rid] = true end
    end

    return {
        id = castID,
        baseID = entry.id,
        name = apiName or entry.zh or entry.en or tostring(entry.id),
        icon = icon,
        kind = entry.kind or "skill",
        learned = learned,
        auraIDs = auraIDs,
    }
end

function TalentSpecs.IsSpellIDLearned(spellID, idx)
    if not Safe.validID(spellID) then return false end
    idx = idx or TalentSpecs.BuildSpellIndex()
    if idx.byID[spellID] or idx.passiveIDs[spellID] or isKnownRaw(spellID) then return true end
    local name = select(1, ClassInfo.spellInfo(spellID))
    if name and (idx.byName[name] or idx.passiveNames[name]) then return true end
    local fam = ID_TO_FAMILY[spellID]
    if fam then
        for _, rid in ipairs(fam) do
            if idx.byID[rid] or isKnownRaw(rid) then return true end
        end
    end
    return false
end

function TalentSpecs.GetRawPreset(classToken, specKey)
    classToken = classToken or Safe.playerClass() or "WARRIOR"
    local classTable = TalentSpecs.PRESETS[classToken]
    if not classTable then return nil end
    local slug = type(specKey) == "string" and specKey:match(":([a-z]+)$")
    if slug and classTable[slug] then return classTable[slug] end
    local defs = TalentSpecs.CLASS_SPECS[classToken]
    return defs and defs[1] and classTable[defs[1].slug] or nil
end

function TalentSpecs.ResolveZonePresets(classToken, specKey, filterLearned)
    if filterLearned == nil then filterLearned = true end
    local raw = TalentSpecs.GetRawPreset(classToken, specKey)
    local out = {zone1 = {}, zone2 = {}, zone3 = {}, zone4 = {}, zone5 = {}, zone6 = {}}
    if not raw then return out end
    local idx = TalentSpecs.BuildSpellIndex()
    for _, zk in ipairs({"zone1", "zone2", "zone3", "zone4", "zone5", "zone6"}) do
        local seen = {}
        for _, entry in ipairs(raw[zk] or {}) do
            local resolved = TalentSpecs.ResolveEntry(entry, idx, filterLearned)
            if resolved and not seen[resolved.id] and #out[zk] < TalentSpecs.MAX_PER_ZONE then
                seen[resolved.id] = true
                out[zk][#out[zk] + 1] = resolved
            end
        end
    end
    return out
end

-- === Zero-Loss Legacy 16-Slot Semantic Classifier ===

local function entryMatchesSpell(entry, spellID, spellName)
    if not entry then return false end
    if entry.id == spellID then return true end
    local fam = ID_TO_FAMILY[entry.id]
    if fam then
        for _, rid in ipairs(fam) do
            if rid == spellID then return true end
        end
    end
    if spellName and spellName ~= "" then
        if entry.zh == spellName or entry.en == spellName then return true end
        local eName = select(1, ClassInfo.spellInfo(entry.id))
        if eName == spellName then return true end
    end
    return false
end

function TalentSpecs.ClassifyLegacySpell(classToken, specKey, spellID, legacyIndex)
    classToken = classToken or Safe.playerClass() or "WARRIOR"
    local spellName = select(1, ClassInfo.spellInfo(spellID))
    local raw = TalentSpecs.GetRawPreset(classToken, specKey)

    -- Check current spec preset first, then all specs of the class, prioritizing Zone 5 (defensives)
    -- and Zone 6 (control/interrupt/taunt), then Zone 3 (core) and Zone 4 (spec/tactical).
    local tables = {}
    if raw then tables[#tables + 1] = raw end
    local clsPresets = TalentSpecs.PRESETS[classToken]
    if clsPresets then
        for _, tbl in pairs(clsPresets) do
            if tbl ~= raw then tables[#tables + 1] = tbl end
        end
    end
    for _, tbl in ipairs(tables) do
        for _, zk in ipairs({"zone5", "zone6", "zone3", "zone4"}) do
            for _, entry in ipairs(tbl[zk] or {}) do
                if entryMatchesSpell(entry, spellID, spellName) then
                    return zk
                end
            end
        end
    end

    -- Fallback by original Bronze HUD slot region so ZERO user-bound spells are ever lost.
    if legacyIndex then
        if legacyIndex <= 4 or legacyIndex == 15 then return "zone3" end
        if legacyIndex <= 8 or legacyIndex == 16 then return "zone4" end
        if legacyIndex <= 11 then return "zone5" end
        return "zone6"
    end
    return "zone3"
end

-- Prune the 8 non-player classes after PLAYER_ENTERING_WORLD to reclaim ~89% static preset RAM!
local presetsPruned = false
function TalentSpecs.PruneUnusedClasses()
    if presetsPruned then return false end
    local cls = Safe.playerClass()
    if type(cls) ~= "string" or cls == "" or not TalentSpecs.PRESETS[cls] then return false end
    presetsPruned = true
    for k in pairs(TalentSpecs.PRESETS) do
        if k ~= cls then TalentSpecs.PRESETS[k] = nil end
    end
    return true
end

if TigerHUD.Events and type(TigerHUD.Events.RegisterEvent) == "function" then
    TigerHUD.Events.RegisterEvent("TalentSpecPresets", "PLAYER_ENTERING_WORLD", function()
        TalentSpecs.PruneUnusedClasses()
    end)
end

TigerHUD.Module.Register("hud.talentPresets", {
    domain = "hud",
    title = "全职业专精技能预设",
    isEnabled = function() return true end,
})
