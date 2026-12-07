-- TigerHUD v1.0 bootstrap & coexistence coordinator.
local _, TigerHUD = ...
local Safe = TigerHUD.Safe
local Events = TigerHUD.Events
local DB = TigerHUD.DB
local ConflictGuard = TigerHUD.ConflictGuard

local initialSynced = false
local announcedCoexist = false

local function runInitialSync()
    if initialSynced then return end
    if Safe.inCombat() then
        Events.RunOutOfCombat("Init.ApplyProfile", runInitialSync)
        return
    end
    initialSynced = true
    DB.ApplyProfileToModules()

    if not announcedCoexist and ConflictGuard then
        announcedCoexist = true
        local scan = ConflictGuard.Scan()
        if scan.tigerUIHUDActive then
            Safe.print("检测到 TigerUI 内置 HUD 同时处于开启状态；建议在 TigerUI 中关闭 HUD，或输入 /thud 进入「兼容与档案」一键导入槽位并切换形态。")
        elseif scan.hasThirdPartyUF and DB.GetHUDMode() == "monitorOnly" then
            Safe.print("检测到 " .. table.concat(scan.unitFrameAddons, "/") .. "，已自动匹配「极简纯监控（露露/WA风格）」且不修改原生头像框。输入 /thud 打开配置。")
        end
    end
end

Events.RegisterEvent("Init", "PLAYER_LOGIN", function()
    DB.Ensure()
    if TigerHUD.Theme then
        TigerHUD.Theme.Set(DB.Get("theme", nil, "foreverBronze"))
    end
    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(0, runInitialSync)
    end
end)

Events.RegisterEvent("Init", "PLAYER_ENTERING_WORLD", function()
    if not initialSynced then
        runInitialSync()
    end
end)
