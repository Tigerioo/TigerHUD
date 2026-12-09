-- Multi-theme visual token system for TigerHUD (Forever Bronze / Tiger Obsidian / Classic Steel).
local _, TigerHUD = ...

local PRESETS = {
    foreverBronze = {
        id           = "foreverBronze",
        name         = "无限铜金（默认）",
        BG_MAIN      = {30 / 255, 23 / 255, 18 / 255, 0.96},
        BG_SIDEBAR   = {20 / 255, 15 / 255, 12 / 255, 0.96},
        BG_CARD      = {16 / 255, 12 / 255, 10 / 255, 0.88},
        BTN_BG       = {0.14, 0.105, 0.075, 0.95},
        BTN_ACTIVE   = {0.35, 0.25, 0.11, 1.0},
        BTN_HOVER    = {0.90, 0.67, 0.25, 0.18},
        BORDER_GOLD  = {0.62, 0.47, 0.22, 0.78},
        ACCENT_GOLD  = {1.00, 0.82, 0.00, 1.0},
        TEXT_NORMAL  = {0.92, 0.88, 0.80, 1.0},
        TEXT_MUTED   = {0.68, 0.63, 0.55, 1.0},
        TEXT_DIM     = {0.50, 0.47, 0.42, 1.0},
        ICON_PATH    = "Interface\\Icons\\Ability_Mount_JungleTiger",
        ICON_COORDS  = {0.08, 0.92, 0.08, 0.92},
    },
    tigerObsidian = {
        id           = "tigerObsidian",
        name         = "暗夜曜石（ElvUI/NDui 搭色）",
        BG_MAIN      = {14 / 255, 15 / 255, 18 / 255, 0.96},
        BG_SIDEBAR   = {10 / 255, 11 / 255, 14 / 255, 0.96},
        BG_CARD      = {18 / 255, 19 / 255, 23 / 255, 0.90},
        BTN_BG       = {0.11, 0.12, 0.15, 0.95},
        BTN_ACTIVE   = {0.22, 0.26, 0.34, 1.0},
        BTN_HOVER    = {0.55, 0.72, 0.96, 0.18},
        BORDER_GOLD  = {0.42, 0.48, 0.58, 0.82},
        ACCENT_GOLD  = {0.96, 0.82, 0.34, 1.0},
        TEXT_NORMAL  = {0.92, 0.93, 0.95, 1.0},
        TEXT_MUTED   = {0.66, 0.70, 0.76, 1.0},
        TEXT_DIM     = {0.48, 0.51, 0.56, 1.0},
        ICON_PATH    = "Interface\\Icons\\Ability_Mount_JungleTiger",
        ICON_COORDS  = {0.08, 0.92, 0.08, 0.92},
    },
    classicSteel = {
        id           = "classicSteel",
        name         = "经典冷钢",
        BG_MAIN      = {22 / 255, 21 / 255, 21 / 255, 0.96},
        BG_SIDEBAR   = {15 / 255, 15 / 255, 15 / 255, 0.96},
        BG_CARD      = {19 / 255, 19 / 255, 20 / 255, 0.90},
        BTN_BG       = {0.13, 0.13, 0.14, 0.95},
        BTN_ACTIVE   = {0.29, 0.24, 0.16, 1.0},
        BTN_HOVER    = {0.82, 0.72, 0.46, 0.18},
        BORDER_GOLD  = {0.55, 0.48, 0.34, 0.80},
        ACCENT_GOLD  = {0.95, 0.78, 0.36, 1.0},
        TEXT_NORMAL  = {0.91, 0.90, 0.87, 1.0},
        TEXT_MUTED   = {0.67, 0.65, 0.61, 1.0},
        TEXT_DIM     = {0.48, 0.47, 0.44, 1.0},
        ICON_PATH    = "Interface\\Icons\\Ability_Mount_JungleTiger",
        ICON_COORDS  = {0.08, 0.92, 0.08, 0.92},
    },
}

local Theme = {}
TigerHUD.Theme = Theme
Theme.PRESETS = PRESETS
Theme.ORDER = {"foreverBronze", "tigerObsidian", "classicSteel"}

local MEDIA = (TigerHUD.Media and TigerHUD.Media.BRONZE_DIR) or "Interface\\AddOns\\TigerHUD\\Media\\Bronze\\"

local BUTTON_STYLES = {
    bronze = {
        id          = "bronze",
        name        = "铜金经典",
        flat        = false,
        frame       = MEDIA .. "SlotFrame.tga",
        empty       = MEDIA .. "SlotEmpty.tga",
        inset       = 3,
        texCoord    = {0.06, 0.94, 0.06, 0.94},
        rimColor    = {1, 1, 1, 1},
        hotkeyColor = {0.95, 0.90, 0.78, 1},
    },
    diablo = {
        id          = "diablo",
        name        = "暗黑哥特",
        flat        = false,
        frame       = MEDIA .. "SlotDiablo.tga",
        empty       = MEDIA .. "SlotDarkEmpty.tga",
        inset       = 3,
        texCoord    = {0.08, 0.92, 0.08, 0.92},
        rimColor    = {1, 1, 1, 1},
        hotkeyColor = {0.94, 0.85, 0.68, 1},
    },
    diabloBlood = {
        id          = "diabloBlood",
        name        = "暗黑血狱",
        flat        = false,
        frame       = MEDIA .. "SlotDiabloBlood.tga",
        empty       = MEDIA .. "SlotDarkEmpty.tga",
        inset       = 3,
        texCoord    = {0.08, 0.92, 0.08, 0.92},
        rimColor    = {1, 1, 1, 1},
        hotkeyColor = {0.98, 0.80, 0.72, 1},
    },
    steel = {
        id          = "steel",
        name        = "寒铁雕纹",
        flat        = false,
        frame       = MEDIA .. "SlotSteel.tga",
        empty       = MEDIA .. "SlotDarkEmpty.tga",
        inset       = 3,
        texCoord    = {0.08, 0.92, 0.08, 0.92},
        rimColor    = {1, 1, 1, 1},
        hotkeyColor = {0.88, 0.94, 1.00, 1},
    },
    flat = {
        id          = "flat",
        name        = "极简黑边",
        flat        = true,
        frame       = nil,
        empty       = nil,
        inset       = 2,
        texCoord    = {0.08, 0.92, 0.08, 0.92},
        rimColor    = {0.36, 0.28, 0.16, 0.72},
        hotkeyColor = {0.96, 0.96, 0.96, 1},
    },
}

Theme.BUTTON_STYLES = BUTTON_STYLES
Theme.BUTTON_STYLE_ORDER = {"bronze", "diablo", "diabloBlood", "steel", "flat"}

function Theme.ResolveButtonStyle(styleID, hudMode)
    if type(styleID) == "string" and BUTTON_STYLES[styleID] then
        return BUTTON_STYLES[styleID]
    end
    if hudMode == "monitorOnly" then
        return BUTTON_STYLES.flat
    end
    return BUTTON_STYLES.bronze
end

local activeID = "foreverBronze"

local function syncTopFields(preset)
    for k, v in pairs(preset) do Theme[k] = v end
end

syncTopFields(PRESETS[activeID])

function Theme.Get(id)
    if id and PRESETS[id] then return PRESETS[id] end
    return PRESETS[activeID] or PRESETS.foreverBronze
end

function Theme.Set(id)
    if type(id) ~= "string" or not PRESETS[id] then return false end
    activeID = id
    syncTopFields(PRESETS[id])
    if TigerHUD.Events then TigerHUD.Events.Emit("THEME_CHANGED", id) end
    return true
end

function Theme.GetActiveID()
    return activeID
end

function Theme.CopyTokens()
    local src = Theme.Get()
    local copy = {}
    for k, v in pairs(src) do
        if type(v) == "table" then
            local t = {}
            for i = 1, #v do t[i] = v[i] end
            copy[k] = t
        else
            copy[k] = v
        end
    end
    return copy
end
