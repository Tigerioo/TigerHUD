-- Third-party UI conflict detector, auto-mode recommender, and read-only TigerUI slot importer.
-- Guarantees zero Blizzard unit-frame conflicts with ElvUI, NDui, SUF, PitBull4, Tukui, etc.
local _, TigerHUD = ...
local Safe = TigerHUD.Safe
local Events = TigerHUD.Events

local ConflictGuard = {}
TigerHUD.ConflictGuard = ConflictGuard

local UNIT_FRAME_ADDONS = {
    "ElvUI",
    "NDui",
    "ShadowedUnitFrames",
    "PitBull4",
    "Tukui",
    "ZPerl",
    "ZPerl_Player",
    "Perl_Player",
    "oUF",
    "EasyFrames",
    "GW2_UI",
    "Cell_UnitFrames",
}

local ACTION_BAR_ADDONS = {
    "ElvUI",
    "NDui",
    "Bartender4",
    "Dominos",
    "ConsolePort",
}

local FRIENDLY_UI_ADDONS = {
    "Plater",
    "Cell",
    "Grid2",
    "VuhDo",
    "Polestar",
    "Details",
    "DBM-Core",
    "BigWigs",
}

local function collectLoaded(list)
    local out = {}
    for _, name in ipairs(list) do
        if Safe.isAddonLoaded(name) then
            out[#out + 1] = name
        end
    end
    return out
end

function ConflictGuard.IsTigerUIHUDActive()
    if not Safe.isAddonLoaded("TigerUI") then return false end
    local api = _G.TigerUI_API
    if api and type(api.IsModuleEnabled) == "function" then
        local active = Safe.call(api.IsModuleEnabled, "hud.bronze")
        if active == true then return true end
    end
    local adb = _G.TigerUIAccountDB
    local guid = Safe.playerGUID()
    if Safe.tableOK(adb) and Safe.tableOK(adb.hud) and Safe.tableOK(adb.hud.characters) and guid then
        local entry = adb.hud.characters[guid]
        if Safe.tableOK(entry) and entry.enabled == true then return true end
    end
    return false
end

local scanCache

function ConflictGuard.InvalidateCache()
    scanCache = nil
end

Events.RegisterEvent("ConflictGuard", "ADDON_LOADED", function()
    scanCache = nil
end)

function ConflictGuard.Scan(force)
    if scanCache and not force then return scanCache end
    local uf = collectLoaded(UNIT_FRAME_ADDONS)
    local ab = collectLoaded(ACTION_BAR_ADDONS)
    local friendly = collectLoaded(FRIENDLY_UI_ADDONS)
    local tigerUILoaded = Safe.isAddonLoaded("TigerUI")
    local tigerUIHUDActive = tigerUILoaded and ConflictGuard.IsTigerUIHUDActive() or false
    local hasThirdPartyUF = #uf > 0
    scanCache = {
        unitFrameAddons = uf,
        actionBarAddons = ab,
        friendlyAddons = friendly,
        hasThirdPartyUF = hasThirdPartyUF,
        tigerUILoaded = tigerUILoaded,
        tigerUIHUDActive = tigerUIHUDActive,
        allowNativeBridge = not hasThirdPartyUF and not tigerUIHUDActive,
        recommendedMode = hasThirdPartyUF and "monitorOnly" or "fullBronze",
    }
    return scanCache
end

function ConflictGuard.AllowNativeBridge()
    return ConflictGuard.Scan().allowNativeBridge == true
end

function ConflictGuard.RecommendedMode()
    return ConflictGuard.Scan().recommendedMode
end

function ConflictGuard.CanImportFromTigerUI()
    local adb = _G.TigerUIAccountDB
    local guid = Safe.playerGUID()
    if not Safe.tableOK(adb) or not guid then return false end
    if Safe.tableOK(adb.hud) and Safe.tableOK(adb.hud.characters) then
        local entry = adb.hud.characters[guid]
        if Safe.tableOK(entry) and (Safe.tableOK(entry.specs) or Safe.tableOK(entry.slots)) then
            return true
        end
    end
    local cdb = _G.TigerUIDB
    if Safe.tableOK(cdb) and Safe.tableOK(cdb.buffWatch) and Safe.tableOK(cdb.buffWatch.spells)
        and #cdb.buffWatch.spells > 0 then
        return true
    end
    return false
end

local function copyValidIDs(src, limit)
    local out = {}
    if not Safe.tableOK(src) then return out end
    for i = 1, math.min(#src, limit or 8) do
        local id = src[i]
        if Safe.validID(id) then out[#out + 1] = id end
    end
    return out
end

function ConflictGuard.ImportSlotsFromTigerUI()
    if Safe.inCombat() then return false, "战斗中无法导入 TigerUI 槽位" end
    if not ConflictGuard.CanImportFromTigerUI() then
        return false, "未检测到当前角色的 TigerUI 技能栏配置"
    end
    local srcAdb = _G.TigerUIAccountDB
    local srcCdb = _G.TigerUIDB
    local guid = Safe.playerGUID()
    local dstAdb = TigerHUD.DB and TigerHUD.DB.GetAccount()
    local dstCdb = TigerHUD.DB and TigerHUD.DB.GetChar()
    if not Safe.tableOK(dstAdb) or not Safe.tableOK(dstCdb) or not guid then
        return false, "TigerHUD 存档尚未就绪"
    end

    local importedSpecs, importedBuffs = 0, 0
    if Safe.tableOK(srcAdb) and Safe.tableOK(srcAdb.hud) and Safe.tableOK(srcAdb.hud.characters) then
        local srcEntry = srcAdb.hud.characters[guid]
        if Safe.tableOK(srcEntry) then
            if type(dstAdb.hud) ~= "table" then dstAdb.hud = {version = 1, characters = {}} end
            if type(dstAdb.hud.characters) ~= "table" then dstAdb.hud.characters = {} end
            local dstEntry = dstAdb.hud.characters[guid]
            if type(dstEntry) ~= "table" then
                dstEntry = {enabled = true, slots = {}, specs = {}, zoneVersion = 2}
                dstAdb.hud.characters[guid] = dstEntry
            end
            if type(dstEntry.specs) ~= "table" then dstEntry.specs = {} end
            if Safe.tableOK(srcEntry.specs) then
                for specKey, spec in pairs(srcEntry.specs) do
                    if type(specKey) == "string" and Safe.tableOK(spec) then
                        dstEntry.specs[specKey] = {
                            zone2 = copyValidIDs(spec.zone2, 8),
                            zone3 = copyValidIDs(spec.zone3, 8),
                            zone4 = copyValidIDs(spec.zone4, 8),
                            zone5 = copyValidIDs(spec.zone5, 8),
                            zone6 = copyValidIDs(spec.zone6, 8),
                            customized = spec.customized == true,
                        }
                        importedSpecs = importedSpecs + 1
                    end
                end
            end
            if Safe.tableOK(srcEntry.slots) then
                dstEntry.slots = {}
                for i = 1, 16 do
                    if Safe.validID(srcEntry.slots[i]) then dstEntry.slots[i] = srcEntry.slots[i] end
                end
            end
            dstEntry.zoneVersion = 2
        end
    end

    local srcBw = Safe.tableOK(srcAdb) and Safe.tableOK(srcAdb.buffWatch)
        and Safe.tableOK(srcAdb.buffWatch.characters) and srcAdb.buffWatch.characters[guid]
    if Safe.tableOK(srcBw) and #srcBw > 0 then
        local spells = copyValidIDs(srcBw, 8)
        if #spells > 0 then
            if type(dstAdb.buffWatch) ~= "table" then dstAdb.buffWatch = {version = 2, characters = {}} end
            if type(dstAdb.buffWatch.characters) ~= "table" then dstAdb.buffWatch.characters = {} end
            local dstList = {enabled = srcBw.enabled ~= false, displayMode = srcBw.displayMode or "always", kinds = {}}
            for i, id in ipairs(spells) do dstList[i] = id end
            if Safe.tableOK(srcBw.kinds) then
                for id, kind in pairs(srcBw.kinds) do
                    if Safe.validID(id) and (kind == "proc" or kind == "maintain") then
                        dstList.kinds[id] = kind
                    end
                end
            end
            dstAdb.buffWatch.characters[guid] = dstList
            importedBuffs = #spells
        end
    elseif Safe.tableOK(srcCdb) and Safe.tableOK(srcCdb.buffWatch) and Safe.tableOK(srcCdb.buffWatch.spells) then
        local spells = copyValidIDs(srcCdb.buffWatch.spells, 8)
        if #spells > 0 then
            if type(dstAdb.buffWatch) ~= "table" then dstAdb.buffWatch = {version = 2, characters = {}} end
            if type(dstAdb.buffWatch.characters) ~= "table" then dstAdb.buffWatch.characters = {} end
            local dstList = {enabled = true, displayMode = "always", kinds = {}}
            for i, id in ipairs(spells) do dstList[i] = id end
            dstAdb.buffWatch.characters[guid] = dstList
            importedBuffs = #spells
        end
    end

    if type(TigerHUD.reloadBronzeHUDData) == "function" then pcall(TigerHUD.reloadBronzeHUDData) end
    if type(TigerHUD.refreshBuffMonitorLayout) == "function" then pcall(TigerHUD.refreshBuffMonitorLayout) end
    Events.Emit("PROFILE_CHANGED")
    return true, string.format("已从 TigerUI 导入 %d 套专精技能栏及 %d 个自身增益（未修改原数据）。", importedSpecs, importedBuffs)
end

TigerHUD.Module.Register("core.conflictGuard", {
    domain = "core",
    title = "主流 UI 零冲突守卫",
    isEnabled = function() return true end,
    GetDiagnostics = ConflictGuard.Scan,
})
