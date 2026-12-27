-- Slim Dual-Track SavedVariables, Profile Engine & Share String Codec for TigerHUD v1.0.
-- Account-wide profiles & per-character HUD zone layouts live in TigerHUDAccountDB.
-- Per-character buff watchlists & class options live in TigerHUDDB.
local _, TigerHUD = ...
local Safe = TigerHUD.Safe
local Events = TigerHUD.Events
local Theme = TigerHUD.Theme
local ConflictGuard = TigerHUD.ConflictGuard

local DB = {}
TigerHUD.DB = DB

local ACCOUNT_SCHEMA = 1
local CHAR_SCHEMA = 1
local DEFAULT_PROFILE = "Default"
local initialized = false
local ensuredWithGUID = false
local cachedADB, cachedCDB
local cachedProfileName, cachedProfile, cachedHUD, cachedHUDMode

local function copyTable(src)
    if type(src) ~= "table" then return src end
    local out = {}
    for k, v in pairs(src) do out[k] = copyTable(v) end
    return out
end

local function mergeDefaults(target, defaults)
    if type(target) ~= "table" then return copyTable(defaults) end
    for k, v in pairs(defaults) do
        if type(v) == "table" then
            if type(target[k]) ~= "table" then
                target[k] = copyTable(v)
            else
                mergeDefaults(target[k], v)
            end
        elseif target[k] == nil then
            target[k] = v
        end
    end
    return target
end

function DB.DefaultProfile()
    return {
        theme = "foreverBronze",
        hud = {
            mode = "auto",               -- "auto" (resolves on first run) | "fullBronze" | "monitorOnly" | "off"
            scale = 1.0,                 -- 0.70..1.40
            visibilityMode = "always",   -- "always" | "fade" | "combatOrTarget"
            oocAlpha = 0.35,             -- 0.0..1.0
            clickThrough = false,        -- true = pure WeakAuras mouse-through (no click capture)
            hideNativeFrames = false,    -- STRICTLY opt-in, auto-locked off if ElvUI/NDui/SUF detected
            showCastbars = true,         -- fullBronze only
            showTargetExtras = true,     -- fullBronze only (TargetState + TargetOfTarget)
            showClassPlugins = true,     -- both modes (ComboPoints / Totems / Imbue / Stance)
            monitorShowResource = true,  -- monitorOnly: 376x20 compact resource bar
            monitorShowSwingBar = true,  -- monitorOnly: 376x6 dual-track linear swing bar
            monitorWidth = 376,          -- 320..440 (Lulu/Luxthos compact column width)
            selfCC = true,
            targetCC = true,
            selfCCFirst = true,
            ccOverlayOnBronze = true,
            swingTimer = true,
            swingShowOffHand = true,
            swingShowTime = true,
            swingTimePos = "bottom",     -- "bottom" | "below" | "top"
            swingTimeFormat = "decimal", -- "decimal" | "plain" | "total"
            swingTimeSize = 13,          -- 10..20
            zoneAlign = "towardCenter",  -- "towardCenter" | "outward" | "center"
            buttonStyle = "auto",        -- "auto" | "bronze" | "diablo" | "diabloBlood" | "steel" | "flat"
            zoneAutoFilterLearned = true,
            buffAutoSelfShort = true,    -- Zone 1: auto-display own class buffs with duration <= 30s
            zone2ActiveOnly = false,     -- Zone 2: show only active target debuffs (hide desaturated missing placeholders)
            zone1Enabled = true,
            zone2Enabled = true,
            zone3Enabled = true,
            zone4Enabled = true,
            zone5Enabled = true,
            zone6Enabled = true,
            rotationEnabled = true,
            rotationMode = "auto",       -- "auto" | "st" | "aoe"
            rotationSource = "auto",     -- "auto" | "tigerhud"
            rotationGlowStyle = "gold",  -- "gold" | "cyan" | "crimson"
            rotationOnlyOnHUD = true,
            rotationShowBadge = false,
            rotationShowNextPreview = true,
            rotationPreCombat = true,
            rotationSmartTactics = true, -- Open-world/non-raid interrupts, defensives, self-heals & panic CC (OFF in raids)
            minimapButton = true,
        },
    }
end

function DB.DefaultChar()
    return {
        schemaVersion = CHAR_SCHEMA,
    }
end

local function normalizeMode(mode)
    if mode == "fullBronze" or mode == "monitorOnly" or mode == "rotationOnly" or mode == "off" then
        return mode
    end
    if mode == "bronzeCombat" then return "fullBronze" end
    if ConflictGuard and type(ConflictGuard.RecommendedMode) == "function" then
        return ConflictGuard.RecommendedMode()
    end
    return "fullBronze"
end

local function refreshProfileCache(adb, cdb)
    cachedADB = adb
    cachedCDB = cdb
    local guid = Safe.playerGUID()
    local name = guid and adb.profileKeys[guid]
    if type(name) ~= "string" or type(adb.profiles[name]) ~= "table" then
        name = DEFAULT_PROFILE
    end
    cachedProfileName = name
    cachedProfile = adb.profiles[name]
    cachedHUD = cachedProfile and cachedProfile.hud or nil
    cachedHUDMode = cachedHUD and normalizeMode(cachedHUD.mode) or "fullBronze"
end

function DB.Ensure(force)
    if initialized and not force
        and cachedADB == TigerHUDAccountDB and cachedCDB == TigerHUDDB
        and cachedProfile ~= nil then
        if ensuredWithGUID or not Safe.playerGUID() then
            return cachedADB, cachedCDB
        end
    end
    if type(TigerHUDAccountDB) ~= "table" then TigerHUDAccountDB = {} end
    if type(TigerHUDDB) ~= "table" then TigerHUDDB = {} end
    local adb = TigerHUDAccountDB
    local cdb = TigerHUDDB
    local guid = Safe.playerGUID()

    if type(adb.profiles) ~= "table" then adb.profiles = {} end
    if type(adb.profileKeys) ~= "table" then adb.profileKeys = {} end

    local firstRun = not adb.profiles[DEFAULT_PROFILE]
    if firstRun then
        adb.profiles[DEFAULT_PROFILE] = DB.DefaultProfile()
    end

    local defaultProto = DB.DefaultProfile()
    for name, profile in pairs(adb.profiles) do
        adb.profiles[name] = mergeDefaults(profile, defaultProto)
        local hudCfg = adb.profiles[name].hud
        if hudCfg.mode == "auto" or hudCfg.mode == "bronzeCombat" then
            hudCfg.mode = normalizeMode(hudCfg.mode)
        end
        if not Safe.finite(hudCfg.scale) then hudCfg.scale = 1.0 end
        hudCfg.scale = math.max(0.70, math.min(1.40, hudCfg.scale))
        if not Safe.finite(hudCfg.oocAlpha) then hudCfg.oocAlpha = 0.35 end
        hudCfg.oocAlpha = math.max(0.0, math.min(1.0, hudCfg.oocAlpha))
        if not Safe.finite(hudCfg.monitorWidth) then hudCfg.monitorWidth = 376 end
        hudCfg.monitorWidth = math.max(320, math.min(440, math.floor(hudCfg.monitorWidth + 0.5)))
    end

    if guid then
        local chosen = adb.profileKeys[guid]
        if type(chosen) ~= "string" or not adb.profiles[chosen] then
            adb.profileKeys[guid] = DEFAULT_PROFILE
        end
        ensuredWithGUID = true
    end
    adb.schemaVersion = ACCOUNT_SCHEMA

    mergeDefaults(cdb, DB.DefaultChar())
    cdb.schemaVersion = CHAR_SCHEMA

    initialized = true
    refreshProfileCache(adb, cdb)
    return adb, cdb
end

function DB.GetAccount()
    local adb = DB.Ensure()
    return adb
end

function DB.GetChar()
    local _, cdb = DB.Ensure()
    return cdb
end

function DB.GetActiveProfileName()
    if initialized and cachedADB == TigerHUDAccountDB and cachedProfileName and (ensuredWithGUID or not Safe.playerGUID()) then
        return cachedProfileName
    end
    DB.Ensure()
    return cachedProfileName or DEFAULT_PROFILE
end

function DB.GetProfile(name)
    if name == nil and initialized and cachedADB == TigerHUDAccountDB and cachedProfile and (ensuredWithGUID or not Safe.playerGUID()) then
        return cachedProfile, cachedProfileName
    end
    local adb = DB.Ensure()
    local target = name or cachedProfileName or DEFAULT_PROFILE
    if type(adb.profiles[target]) ~= "table" then target = DEFAULT_PROFILE end
    return adb.profiles[target], target
end

function DB.HUD()
    if initialized and cachedADB == TigerHUDAccountDB and cachedHUD and (ensuredWithGUID or not Safe.playerGUID()) then
        return cachedHUD
    end
    DB.Ensure()
    return cachedHUD
end

function DB.ListProfiles()
    local adb = DB.Ensure()
    local names = {}
    for name in pairs(adb.profiles) do names[#names + 1] = name end
    table.sort(names, function(a, b)
        if a == DEFAULT_PROFILE then return true end
        if b == DEFAULT_PROFILE then return false end
        return a < b
    end)
    return names
end

function DB.Get(section, key, fallback)
    local profile = cachedProfile
    if not profile or cachedADB ~= TigerHUDAccountDB or (not ensuredWithGUID and Safe.playerGUID()) then
        profile = DB.GetProfile()
    end
    if section == nil then return profile end
    local bucket = profile[section]
    if key == nil then return bucket end
    if type(bucket) == "table" then
        local v = bucket[key]
        if v ~= nil then return v end
    end
    return fallback
end

local function clampHudSetting(key, value)
    if key == "scale" then
        if not Safe.finite(value) then return 1.0 end
        return math.max(0.70, math.min(1.40, value))
    elseif key == "oocAlpha" then
        if not Safe.finite(value) then return 0.35 end
        return math.max(0.0, math.min(1.0, value))
    elseif key == "monitorWidth" then
        if not Safe.finite(value) then return 376 end
        return math.max(320, math.min(440, math.floor(value + 0.5)))
    elseif key == "swingTimeSize" then
        if not Safe.finite(value) then return 13 end
        return math.max(10, math.min(20, math.floor(value + 0.5)))
    end
    return value
end

function DB.Set(section, key, value)
    local profile = DB.GetProfile()
    if key == nil then
        profile[section] = value
        if section == "hud" then
            cachedHUD = type(value) == "table" and value or nil
            cachedHUDMode = cachedHUD and normalizeMode(cachedHUD.mode) or "fullBronze"
        end
    else
        if type(profile[section]) ~= "table" then
            profile[section] = {}
            if section == "hud" then cachedHUD = profile[section] end
        end
        if section == "hud" then value = clampHudSetting(key, value) end
        profile[section][key] = value
        if section == "hud" and key == "mode" then
            cachedHUDMode = normalizeMode(value)
        end
    end
    if initialized then
        Events.Emit("SETTINGS_CHANGED", section, key, value)
    end
    return true
end

function DB.GetHUDMode()
    if initialized and cachedADB == TigerHUDAccountDB and cachedHUDMode and (ensuredWithGUID or not Safe.playerGUID()) then
        return cachedHUDMode
    end
    local mode = DB.Get("hud", "mode", "fullBronze")
    cachedHUDMode = normalizeMode(mode)
    return cachedHUDMode
end

function DB.SetHUDMode(mode)
    if mode ~= "fullBronze" and mode ~= "monitorOnly" and mode ~= "rotationOnly" and mode ~= "off" then
        return false, "无效的显示模式"
    end
    if Safe.inCombat() then
        Events.RunOutOfCombat("DB.SetHUDMode", function() DB.SetHUDMode(mode) end)
        return false, "战斗中无法切换显示模式，已加入脱战队列"
    end
    if mode == "rotationOnly" and DB.Get("hud", "rotationEnabled", true) == false then
        DB.Set("hud", "rotationEnabled", true)
    end
    DB.Set("hud", "mode", mode)
    if type(TigerHUD.applyHUDMode) == "function" then
        return TigerHUD.applyHUDMode(mode)
    end
    return true
end

function DB.ApplyProfileToModules()
    if Safe.inCombat() then
        Events.RunOutOfCombat("DB.ApplyProfileToModules", DB.ApplyProfileToModules)
        return false, "战斗中已加入脱战队列"
    end
    local adb, cdb = DB.Ensure(true)
    refreshProfileCache(adb, cdb)
    local profile = cachedProfile
    if Theme and type(profile.theme) == "string" then
        Theme.Set(profile.theme)
    end
    if type(TigerHUD.applyHUDMode) == "function" then
        pcall(TigerHUD.applyHUDMode, DB.GetHUDMode())
    end
    if type(TigerHUD.refreshBuffMonitorLayout) == "function" then
        pcall(TigerHUD.refreshBuffMonitorLayout)
    end
    if type(TigerHUD.refreshTargetDebuffZone) == "function" then
        pcall(TigerHUD.refreshTargetDebuffZone)
    end
    if type(TigerHUD.refreshSwingTimerSettings) == "function" then
        pcall(TigerHUD.refreshSwingTimerSettings)
    end
    if type(TigerHUD.refreshMinimapButton) == "function" then
        pcall(TigerHUD.refreshMinimapButton)
    end
    Events.Emit("PROFILE_CHANGED", DB.GetActiveProfileName())
    return true
end

function DB.SwitchProfile(name)
    if Safe.inCombat() then return false, "战斗中无法切换配置方案" end
    local adb = DB.Ensure()
    if type(name) ~= "string" or name == "" or not adb.profiles[name] then return false, "配置方案不存在" end
    local guid = Safe.playerGUID()
    if not guid then return false, "角色标识暂不可用" end
    adb.profileKeys[guid] = name
    return DB.ApplyProfileToModules()
end

function DB.CreateProfile(name, copyFrom)
    if Safe.inCombat() then return false, "战斗中无法新建配置方案" end
    local adb = DB.Ensure()
    if type(name) ~= "string" then return false, "方案名称无效" end
    name = name:match("^%s*(.-)%s*$")
    if name == "" or #name > 32 then return false, "方案名称需为 1-32 个字符" end
    if adb.profiles[name] then return false, "同名配置方案已存在" end
    local source = copyFrom and adb.profiles[copyFrom] or DB.DefaultProfile()
    adb.profiles[name] = mergeDefaults(copyTable(source), DB.DefaultProfile())
    return DB.SwitchProfile(name)
end

function DB.CopyProfile(sourceName)
    if Safe.inCombat() then return false, "战斗中无法复制配置方案" end
    local adb = DB.Ensure()
    if type(sourceName) ~= "string" or not adb.profiles[sourceName] then return false, "源方案不存在" end
    local active = DB.GetActiveProfileName()
    if active == sourceName then return false, "源方案与当前方案相同" end
    adb.profiles[active] = mergeDefaults(copyTable(adb.profiles[sourceName]), DB.DefaultProfile())
    return DB.ApplyProfileToModules()
end

function DB.DeleteProfile(name)
    if Safe.inCombat() then return false, "战斗中无法删除配置方案" end
    local adb = DB.Ensure()
    if type(name) ~= "string" or name == DEFAULT_PROFILE or not adb.profiles[name] then
        return false, "默认方案不可删除"
    end
    adb.profiles[name] = nil
    for guid, chosen in pairs(adb.profileKeys) do
        if chosen == name then adb.profileKeys[guid] = DEFAULT_PROFILE end
    end
    return DB.ApplyProfileToModules()
end

function DB.ResetProfile()
    if Safe.inCombat() then return false, "战斗中无法重置配置方案" end
    local adb = DB.Ensure()
    local active = DB.GetActiveProfileName()
    local fresh = DB.DefaultProfile()
    fresh.hud.mode = normalizeMode("auto")
    adb.profiles[active] = fresh
    return DB.ApplyProfileToModules()
end

-- === Compact Pure-Lua Profile Share String Codec (THUD1:<checksum>:<payload>) ===
-- Zero external dependencies; safe for NGA / B站 / QQ / in-game chat paste.

local function adler32(str)
    local a, b = 1, 0
    for i = 1, #str do
        a = (a + string.byte(str, i)) % 65521
        b = (b + a) % 65521
    end
    return string.format("%04X%04X", b, a)
end

local function joinIDs(list)
    if type(list) ~= "table" then return "" end
    local parts = {}
    for i = 1, math.min(#list, 12) do
        if Safe.validID(list[i]) then parts[#parts + 1] = tostring(list[i]) end
    end
    return table.concat(parts, ",")
end

local function parseIDs(raw, limit)
    local out = {}
    if type(raw) ~= "string" or raw == "" then return out end
    for token in raw:gmatch("[^,]+") do
        local n = tonumber(token)
        if Safe.validID(n) and #out < (limit or 8) then
            out[#out + 1] = n
        end
    end
    return out
end

function DB.ExportHUDString()
    local profile = DB.GetProfile()
    local hudCfg = profile.hud or {}
    local state = type(TigerHUD.getHUDState) == "function" and TigerHUD.getHUDState() or {}
    local zones = state.zones or {}
    local z1Kinds = {}
    if type(zones.zone1) == "table" and type(TigerHUD.getBuffWatchKind) == "function" then
        for i = 1, math.min(#zones.zone1, 8) do
            local id = zones.zone1[i]
            if Safe.validID(id) then
                z1Kinds[#z1Kinds + 1] = (TigerHUD.getBuffWatchKind(id) == "proc") and "p" or "m"
            end
        end
    end
    local zeMask = table.concat({
        hudCfg.zone1Enabled ~= false and "1" or "0",
        hudCfg.zone2Enabled ~= false and "1" or "0",
        hudCfg.zone3Enabled ~= false and "1" or "0",
        hudCfg.zone4Enabled ~= false and "1" or "0",
        hudCfg.zone5Enabled ~= false and "1" or "0",
        hudCfg.zone6Enabled ~= false and "1" or "0",
    })
    local rotMask = table.concat({
        hudCfg.rotationEnabled ~= false and "1" or "0",
        hudCfg.rotationOnlyOnHUD ~= false and "1" or "0",
        hudCfg.rotationShowBadge == true and "1" or "0",
        hudCfg.rotationShowNextPreview ~= false and "1" or "0",
        hudCfg.rotationPreCombat ~= false and "1" or "0",
        hudCfg.rotationSmartTactics ~= false and "1" or "0",
    })
    local fields = {
        "m=" .. tostring(DB.GetHUDMode()),
        "s=" .. string.format("%.2f", hudCfg.scale or 1.0),
        "w=" .. tostring(hudCfg.monitorWidth or 376),
        "a=" .. tostring(hudCfg.zoneAlign or "towardCenter"),
        "v=" .. tostring(hudCfg.visibilityMode or "always"),
        "o=" .. string.format("%.2f", hudCfg.oocAlpha or 0.35),
        "c=" .. (hudCfg.clickThrough and "1" or "0"),
        "r=" .. tostring(hudCfg.rotationMode or "auto"),
        "g=" .. tostring(hudCfg.rotationGlowStyle or "gold"),
        "rf=" .. rotMask,
        "bs=" .. tostring(hudCfg.buttonStyle or "auto"),
        "ba=" .. (hudCfg.buffAutoSelfShort ~= false and "1" or "0"),
        "da=" .. (hudCfg.zone2ActiveOnly == true and "1" or "0"),
        "ze=" .. zeMask,
        "z1=" .. joinIDs(zones.zone1),
        "z1k=" .. table.concat(z1Kinds, ","),
        "z2=" .. joinIDs(zones.zone2),
        "z3=" .. joinIDs(zones.zone3),
        "z4=" .. joinIDs(zones.zone4),
        "z5=" .. joinIDs(zones.zone5),
        "z6=" .. joinIDs(zones.zone6),
    }
    local payload = table.concat(fields, ";")
    return "THUD1:" .. adler32(payload) .. ":" .. payload
end

function DB.ImportHUDString(encoded)
    if Safe.inCombat() then return false, "战斗中无法导入配置串" end
    if type(encoded) ~= "string" then return false, "配置串无效" end
    local trimmed = encoded:gsub("^%s+", ""):gsub("%s+$", "")
    local sum, payload = trimmed:match("^THUD1:([0-9A-Fa-f]+):(.+)$")
    if not sum or not payload then
        return false, "格式无效（需以 THUD1: 开头）"
    end
    if sum:upper() ~= adler32(payload) then
        return false, "校验和失败，请确认配置串复制完整"
    end
    local kv = {}
    for pair in payload:gmatch("[^;]+") do
        local k, v = pair:match("^([a-z0-9]+)=(.*)$")
        if k then kv[k] = v end
    end

    local profile = DB.GetProfile()
    local hudCfg = profile.hud
    if kv.m == "fullBronze" or kv.m == "monitorOnly" or kv.m == "rotationOnly" or kv.m == "off" then
        hudCfg.mode = kv.m
        cachedHUDMode = kv.m
    end
    local sc = tonumber(kv.s)
    if Safe.finite(sc) then hudCfg.scale = math.max(0.70, math.min(1.40, sc)) end
    local mw = tonumber(kv.w)
    if Safe.finite(mw) then hudCfg.monitorWidth = math.max(320, math.min(440, math.floor(mw + 0.5))) end
    if kv.a == "towardCenter" or kv.a == "outward" or kv.a == "center" then hudCfg.zoneAlign = kv.a end
    if kv.v == "always" or kv.v == "fade" or kv.v == "combatOrTarget" then hudCfg.visibilityMode = kv.v end
    local oa = tonumber(kv.o)
    if Safe.finite(oa) then hudCfg.oocAlpha = math.max(0.0, math.min(1.0, oa)) end
    if kv.c == "1" or kv.c == "0" then hudCfg.clickThrough = (kv.c == "1") end
    if kv.r == "auto" or kv.r == "st" or kv.r == "aoe" then hudCfg.rotationMode = kv.r end
    if kv.g == "gold" or kv.g == "cyan" or kv.g == "crimson" then hudCfg.rotationGlowStyle = kv.g end
    if type(kv.rf) == "string" and #kv.rf == 6 then
        local rotKeys = {
            "rotationEnabled", "rotationOnlyOnHUD", "rotationShowBadge",
            "rotationShowNextPreview", "rotationPreCombat", "rotationSmartTactics",
        }
        for ri = 1, 6 do
            local ch = kv.rf:sub(ri, ri)
            if ch == "0" or ch == "1" then
                hudCfg[rotKeys[ri]] = (ch == "1")
            end
        end
    end
    if kv.bs == "auto" or kv.bs == "bronze" or kv.bs == "diablo" or kv.bs == "diabloBlood" or kv.bs == "steel" or kv.bs == "flat" then
        hudCfg.buttonStyle = kv.bs
    end
    if kv.ba == "1" or kv.ba == "0" then hudCfg.buffAutoSelfShort = (kv.ba == "1") end
    if kv.da == "1" or kv.da == "0" then hudCfg.zone2ActiveOnly = (kv.da == "1") end
    if type(kv.ze) == "string" and #kv.ze == 6 then
        for zi = 1, 6 do
            local ch = kv.ze:sub(zi, zi)
            if ch == "0" or ch == "1" then
                hudCfg["zone" .. zi .. "Enabled"] = (ch == "1")
            end
        end
    end

    -- Apply imported 6-zone spell lists into active spec & BuffMonitor
    -- Distinguish explicit empty "z1=" (clear Zone 1) from legacy strings omitting "z1" (preserve).
    local z1 = parseIDs(kv.z1, 8)
    local z1Kinds = {}
    if type(kv.z1k) == "string" and kv.z1k ~= "" then
        for tok in kv.z1k:gmatch("[^,]+") do
            z1Kinds[#z1Kinds + 1] = (tok == "p") and "proc" or "maintain"
        end
    end
    if kv.z1 ~= nil and type(TigerHUD.setBuffWatchFromPreset) == "function" then
        local presetItems = {}
        for i, id in ipairs(z1) do
            presetItems[#presetItems + 1] = {id = id, kind = z1Kinds[i] or "maintain"}
        end
        pcall(TigerHUD.setBuffWatchFromPreset, presetItems, false)
    end
    if type(TigerHUD.importHUDZonesTable) == "function" then
        pcall(TigerHUD.importHUDZonesTable, {
            zone2 = parseIDs(kv.z2, 8),
            zone3 = parseIDs(kv.z3, 8),
            zone4 = parseIDs(kv.z4, 8),
            zone5 = parseIDs(kv.z5, 8),
            zone6 = parseIDs(kv.z6, 8),
        })
    end

    DB.ApplyProfileToModules()
    return true, "已导入配置串并刷新技能栏。"
end
