-- Multi-Form Combat HUD 4-way orchestrator ("fullBronze" | "monitorOnly" | "rotationOnly" | "off").
local _, TigerHUD = ...
local Safe = TigerHUD.Safe
local Events = TigerHUD.Events
local DB = TigerHUD.DB

local HUDCore = {}
TigerHUD.HUDCore = HUDCore

function TigerHUD.applyHUDMode(mode)
    if Safe.inCombat() then
        Events.RunOutOfCombat("HUDCore.applyHUDMode", function() TigerHUD.applyHUDMode(DB.GetHUDMode()) end)
        return false, "战斗中已加入脱战队列"
    end
    mode = mode or DB.GetHUDMode()
    if mode == "fullBronze" or mode == "monitorOnly" then
        local st = type(TigerHUD.getHUDState) == "function" and TigerHUD.getHUDState() or nil
        if st and st.enabled and _G.TigerHUDFrame and _G.TigerHUDFrame:IsShown() then
            if type(TigerHUD.setHUDLayoutMode) == "function" then
                local ok, reason = TigerHUD.setHUDLayoutMode(mode)
                if TigerHUD.RotationAdvisor then pcall(TigerHUD.RotationAdvisor.RefreshControls) end
                return ok, reason
            end
        else
            if type(TigerHUD.setHUDEnabled) == "function" then
                local ok, reason = TigerHUD.setHUDEnabled(true)
                if ok == false then return false, reason end
            end
            if type(TigerHUD.setHUDLayoutMode) == "function" then
                local ok, reason = TigerHUD.setHUDLayoutMode(mode)
                if ok == false then return false, reason end
            end
        end
    else
        if type(TigerHUD.setHUDEnabled) == "function" then pcall(TigerHUD.setHUDEnabled, false) end
    end
    if type(TigerHUD.refreshBuffMonitorLayout) == "function" then
        pcall(TigerHUD.refreshBuffMonitorLayout)
    end
    if TigerHUD.RotationAdvisor and type(TigerHUD.RotationAdvisor.RefreshControls) == "function" then
        pcall(TigerHUD.RotationAdvisor.RefreshControls)
    end
    return true
end

Events.RegisterEvent("HUDCore", "PLAYER_LOGIN", function()
    TigerHUD.applyHUDMode(DB.GetHUDMode())
end)
