-- Zero-intrusion entry points for TigerHUD:
--   1. Native Blizzard Settings panel (Esc -> Options -> AddOns -> TigerHUD)
--   2. Toggleable standard Minimap button (compatible with MBB / ElvUI / NDui collectors)
--   3. /thud and /tigerhud slash command router
-- Notice: intentionally NEVER touches CharacterFrame or Blizzard action bars!
local _, TigerHUD = ...
local Safe = TigerHUD.Safe
local Events = TigerHUD.Events
local Shell = TigerHUD.Shell
local LayoutEdit = TigerHUD.LayoutEdit
local DB = TigerHUD.DB
local Media = TigerHUD.Media
local Widgets = TigerHUD.Widgets

-- 1. Toggleable standard Minimap button
do
    local button, attachedMap, pending

    local function updateVisibility()
        if not button then return end
        local show = DB.Get("hud", "minimapButton", true) ~= false
        button:SetShown(show)
    end

    local function setupMinimap()
        if Safe.inCombat() then pending = true; return end
        local map = _G.Minimap
        if not map then pending = true; return end
        if button and attachedMap == map then updateVisibility(); return end
        local ok = pcall(function()
            if not button then
                local f = CreateFrame("Button", "TigerHUDMinimapButton", map)
                button = f
                f:SetSize(30, 30)
                f:SetPoint("BOTTOMLEFT", map, "BOTTOMLEFT", -2, -2)
                f:SetFrameLevel(map:GetFrameLevel() + 14)
                f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
                local bg = f:CreateTexture(nil, "BACKGROUND")
                bg:SetAllPoints(); bg:SetColorTexture(0.12, 0.08, 0.04, 0.95)
                local icon = f:CreateTexture(nil, "ARTWORK")
                icon:SetPoint("TOPLEFT", 3, -3); icon:SetPoint("BOTTOMRIGHT", -3, 3)
                icon:SetTexture("Interface\\Icons\\Ability_Mount_JungleTiger")
                icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                local border = f:CreateTexture(nil, "OVERLAY")
                border:SetAllPoints(); border:SetTexture(Media.Bronze("SlotFrame"))
                border:SetVertexColor(1, 0.86, 0.45, 1)
                f:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
                f:SetScript("OnClick", function(_, mouse)
                    if mouse == "RightButton" then LayoutEdit.Toggle()
                    else Shell.Toggle() end
                end)
                f:SetScript("OnEnter", function(self)
                    if GameTooltip then
                        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
                        GameTooltip:SetText("TigerHUD · 零冲突战斗 HUD")
                        GameTooltip:AddLine("左键：打开 / 关闭配置中心 (/thud)", 0.9, 0.85, 0.72)
                        GameTooltip:AddLine("右键：进入 / 退出布局移动 (/thud layout)", 0.9, 0.85, 0.72)
                        GameTooltip:Show()
                    end
                end)
                f:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
            else
                button:SetParent(map)
            end
            attachedMap = map
            updateVisibility()
        end)
        pending = not ok
    end

    TigerHUD.refreshMinimapButton = updateVisibility
    for _, ev in ipairs({"PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED"}) do
        Events.RegisterEvent("MinimapEntry", ev, function(event)
            if event ~= "PLAYER_REGEN_ENABLED" or pending then setupMinimap() end
        end)
    end
end

-- 2. Native Blizzard Esc -> Options -> AddOns -> TigerHUD canvas registration
do
    local registered = false
    local function registerNativeSettings()
        if registered then return end
        if not Settings or type(Settings.RegisterCanvasLayoutCategory) ~= "function"
            or type(Settings.RegisterAddOnCategory) ~= "function" then
            return
        end
        local ok = pcall(function()
            local panel = CreateFrame("Frame", "TigerHUDBlizzOptionsPanel")
            panel.name = "TigerHUD"
            Widgets.Label(panel, 20, 20, "TigerHUD · 零冲突双形态六区战斗 HUD", "GameFontNormalLarge")
            Widgets.Label(panel, 20, 48, "支持「完整铜金血球」与「露露/WA 极简纯监控」双形态，内置 27 专精官方 WoWSims 1.60.1 战斗循环高亮。", "GameFontHighlight", 540)
            Widgets.Label(panel, 20, 82, "常用命令：/thud（主面板） | /thud mini（极简模式） | /thud full（完整血球） | /thud layout（移动） | /thud rot debug（循环诊断）", "GameFontHighlightSmall", 540)
            local openBtn = Widgets.Button(panel, 180, 28, "打开 TigerHUD 配置中心", function()
                Shell.Open("zones")
            end)
            openBtn:SetPoint("TOPLEFT", 20, -118)
            local layoutBtn = Widgets.Button(panel, 150, 28, "进入 / 退出位置编辑", function()
                LayoutEdit.Toggle()
            end)
            layoutBtn:SetPoint("LEFT", openBtn, "RIGHT", 12, 0)
            local category = Settings.RegisterCanvasLayoutCategory(panel, "TigerHUD")
            Settings.RegisterAddOnCategory(category)
            registered = true
        end)
        if not ok then registered = false end
    end
    Events.RegisterEvent("BlizzSettingsEntry", "PLAYER_LOGIN", registerNativeSettings)
end

-- 3. /thud and /tigerhud slash command router
SLASH_TIGERHUD1 = "/thud"
SLASH_TIGERHUD2 = "/tigerhud"

SlashCmdList.TIGERHUD = function(input)
    local raw = type(input) == "string" and input:match("^%s*(.-)%s*$") or ""
    local cmd, arg = raw:match("^(%S+)%s*(.-)$")
    cmd = cmd and cmd:lower() or ""
    arg = arg and arg:lower() or ""

    if cmd == "" or cmd == "config" or cmd == "ui" then
        Shell.Toggle()
    elseif cmd == "layout" or cmd == "move" or cmd == "edit" then
        local ok, reason = LayoutEdit.Toggle()
        if ok == false and reason then Safe.print(reason) end
    elseif cmd == "full" or cmd == "bronze" then
        local ok, reason = DB.SetHUDMode("fullBronze")
        if ok == false and reason then Safe.print(reason) else Safe.print("已切换至「完整铜金血球」形态。") end
    elseif cmd == "mini" or cmd == "monitor" or cmd == "wa" or cmd == "lulu" then
        local ok, reason = DB.SetHUDMode("monitorOnly")
        if ok == false and reason then Safe.print(reason) else Safe.print("已切换至「极简纯监控（露露/WA风格）」形态。") end
    elseif cmd == "off" then
        local ok, reason = DB.SetHUDMode("off")
        if ok == false and reason then Safe.print(reason) else Safe.print("已隐藏 TigerHUD。") end
    elseif cmd == "rot" or cmd == "rotation" then
        if arg == "auto" or arg == "st" or arg == "aoe" then
            if type(TigerHUD.setRotationMode) == "function" then TigerHUD.setRotationMode(arg) end
            Safe.print("战斗循环模式已切换为：" .. arg)
        elseif arg == "gold" or arg == "cyan" or arg == "crimson" then
            if type(TigerHUD.setRotationGlowStyle) == "function" then TigerHUD.setRotationGlowStyle(arg) end
            Safe.print("循环高亮色系已切换为：" .. arg)
        elseif arg == "debug" then
            if type(TigerHUD.printRotationDebug) == "function" then TigerHUD.printRotationDebug() end
        else
            if type(TigerHUD.toggleRotationMode) == "function" then TigerHUD.toggleRotationMode() end
        end
    elseif cmd == "swing" then
        if arg == "test" and type(TigerHUD.testSwingTimer) == "function" then
            TigerHUD.testSwingTimer()
        else
            local cur = DB.Get("hud", "swingTimer", true) == true
            DB.Set("hud", "swingTimer", not cur)
            Safe.print("攻击计时条已" .. (not cur and "开启" or "关闭") .. "。")
        end
    elseif cmd == "import" then
        local ok, msg = TigerHUD.ConflictGuard.ImportSlotsFromTigerUI()
        Safe.print(msg or (ok and "导入完成" or "导入失败"))
    elseif cmd == "diag" or cmd == "status" then
        if TigerHUD.Diagnostics then TigerHUD.Diagnostics.PrintSummary() end
    elseif cmd == "reset" then
        local ok, reason = LayoutEdit.ResetAll()
        if ok == false and reason then Safe.print(reason) else Safe.print("已复位 TigerHUD 位置。") end
    else
        Safe.print("命令：/thud（配置）| /thud mini（极简WA风）| /thud full（完整血球）| /thud layout（拖拽）| /thud rot [auto|st|aoe|debug] | /thud swing test | /thud import | /thud diag")
    end
end
