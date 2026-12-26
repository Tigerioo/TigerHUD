-- Diagnostics printer for TigerHUD (/thud diag).
local _, TigerHUD = ...
local Safe = TigerHUD.Safe
local Module = TigerHUD.Module
local DB = TigerHUD.DB
local ConflictGuard = TigerHUD.ConflictGuard

local Diagnostics = {}
TigerHUD.Diagnostics = Diagnostics

local MODE_LABELS = {
    fullBronze   = "完整界面",
    monitorOnly  = "极简监控",
    rotationOnly = "仅技能提示",
    off          = "已关闭",
}

function Diagnostics.PrintSummary()
    local scan = ConflictGuard and ConflictGuard.Scan() or {}
    local ufList = (#(scan.unitFrameAddons or {}) > 0) and table.concat(scan.unitFrameAddons, ", ") or "无（暴雪原生）"
    local abList = (#(scan.actionBarAddons or {}) > 0) and table.concat(scan.actionBarAddons, ", ") or "无（暴雪原生）"
    local modeKey = tostring(DB.GetHUDMode())
    Safe.print(string.format("v%s | 模式=%s | 缩放=%.0f%% | 单位框体插件=%s | 动作条插件=%s | 原生头像隐藏=%s",
        Module.GetVersion(),
        MODE_LABELS[modeKey] or modeKey,
        (DB.Get("hud", "scale", 1.0) or 1.0) * 100,
        ufList, abList,
        (DB.Get("hud", "hideNativeFrames", false) and scan.allowNativeBridge) and "已启用" or "关闭（零冲突）"))
    local report = Module.CollectDiagnostics()
    local enabled = 0
    for _, item in ipairs(report) do
        if item.enabled then enabled = enabled + 1 end
    end
    Safe.print(string.format("已注册模块 %d 个，已激活 %d 个。", #report, enabled))
    if Safe.getErrors then
        local list, total = Safe.getErrors()
        if total and total > 0 then
            Safe.print(string.format("内部已拦截异常 %d 次（%d 类），输入 /thud errors 查看详情。", total, #list))
        else
            Safe.print("内部异常捕获：0 次（运行健康）。")
        end
    end
    if scan.tigerUIHUDActive then
        Safe.print("提示：检测到 TigerUI 的 HUD 同时开启，建议仅保留其中一个以避免重叠。")
    end
end

function Diagnostics.PrintErrors()
    if not Safe.getErrors then
        Safe.print("错误记录器未初始化。")
        return
    end
    local list, total = Safe.getErrors()
    if not total or total == 0 then
        Safe.print("本次会话未捕获到 TigerHUD 内部异常（0 次）。")
        return
    end
    Safe.print(string.format("本次会话共拦截 %d 次内部异常（去重后 %d 条）：", total, #list))
    for i = 1, #list do
        local e = list[i]
        Safe.print(string.format("  [%d] x%d | %s -> %s", i, e.count or 1, tostring(e.source), tostring(e.message)))
    end
    Safe.print("提示：输入 /thud errors clear 可清空计数。")
end
