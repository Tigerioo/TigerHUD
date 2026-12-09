-- Public read-only integration API exposed at _G.TigerHUD_API for sibling addons.
local _, TigerHUD = ...
local Module = TigerHUD.Module
local Theme = TigerHUD.Theme
local DB = TigerHUD.DB
local ConflictGuard = TigerHUD.ConflictGuard

local api = {
    apiLevel = 1,
}

function api.GetVersion()
    return Module.GetVersion()
end

function api.GetHUDMode()
    return DB and DB.GetHUDMode() or "off"
end

function api.IsModuleEnabled(moduleId)
    if type(moduleId) ~= "string" then return false end
    return Module.IsEnabled(moduleId)
end

function api.GetThemeTokens()
    return Theme.CopyTokens()
end

function api.GetConflictSummary()
    return ConflictGuard and ConflictGuard.Scan() or {}
end

function api.OpenConfig(pageKey)
    if TigerHUD.Shell and type(TigerHUD.Shell.Open) == "function" then
        return TigerHUD.Shell.Open(pageKey)
    end
    return false
end

function api.ToggleLayoutEdit()
    if TigerHUD.LayoutEdit and type(TigerHUD.LayoutEdit.Toggle) == "function" then
        return TigerHUD.LayoutEdit.Toggle()
    end
    return false
end

_G.TigerHUD_API = setmetatable({}, {
    __index = api,
    __newindex = function() end,
    __metatable = "TigerHUD_API",
})
