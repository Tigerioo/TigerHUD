-- Diagnostics printer for TigerHUD (/thud diag).
local _, TigerHUD = ...
local Safe = TigerHUD.Safe
local Module = TigerHUD.Module
local DB = TigerHUD.DB
local ConflictGuard = TigerHUD.ConflictGuard

local Diagnostics = {}
TigerHUD.Diagnostics = Diagnostics

function Diagnostics.PrintSummary()
    local scan = ConflictGuard and ConflictGuard.Scan() or {}
    local ufList = (#(scan.unitFrameAddons or {}) > 0) and table.concat(scan.unitFrameAddons, ", ") or "无（暴雪原生）"
    local abList = (#(scan.actionBarAddons or {}) > 0) and table.concat(scan.actionBarAddons, ", ") or "无（暴雪原生）"
    Safe.print(string.format("v%s | 形态=%s | 缩放=%.0f%% | 单位框体插件=%s | 动作条插件=%s | NativeBridge=%s",
        Module.GetVersion(),
        tostring(DB.GetHUDMode()),
        (DB.Get("hud", "scale", 1.0) or 1.0) * 100,
        ufList, abList,
        (DB.Get("hud", "hideNativeFrames", false) and scan.allowNativeBridge) and "已启用" or "关闭（零冲突）"))
    local report = Module.CollectDiagnostics()
    local enabled = 0
    for _, item in ipairs(report) do
        if item.enabled then enabled = enabled + 1 end
    end
    Safe.print(string.format("已注册模块 %d 个，已激活 %d 个。", #report, enabled))
    if scan.tigerUIHUDActive then
        Safe.print("提示：检测到 TigerUI 的 HUD 同时开启，建议仅保留其中一个以避免重叠。")
    end
end
