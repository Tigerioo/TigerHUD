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
                f:SetScript("OnEnter", Safe.wrapScript("Minimap.Enter", function(self)
                    if GameTooltip and pcall(GameTooltip.SetOwner, GameTooltip, self, "ANCHOR_LEFT") then
                        pcall(GameTooltip.SetText, GameTooltip, "TigerHUD")
                        pcall(GameTooltip.AddLine, GameTooltip, "左键：打开配置", 0.9, 0.86, 0.76)
                        pcall(GameTooltip.AddLine, GameTooltip, "右键：移动位置", 0.9, 0.86, 0.76)
                        pcall(GameTooltip.Show, GameTooltip)
                    end
                end))
                f:SetScript("OnLeave", function(self) Safe.hideTooltipIfOwned(self) end)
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
            Widgets.Label(panel, 20, 20, "TigerHUD", "GameFontNormalLarge")
            Widgets.Label(panel, 20, 48, "多形态战斗 HUD 与技能循环插件。", "GameFontHighlight", 520)
            Widgets.Label(panel, 20, 74, "快捷命令：/thud  |  /thud full  |  /thud mini  |  /thud badge  |  /thud layout", "GameFontDisableSmall", 520)
            local openBtn = Widgets.Button(panel, 136, 28, "打开配置面板", function()
                Shell.Open("mode")
            end, "primary")
            openBtn:SetPoint("TOPLEFT", 20, -108)
            local layoutBtn = Widgets.Button(panel, 116, 28, "移动位置", function()
                LayoutEdit.Toggle()
            end)
            layoutBtn:SetPoint("LEFT", openBtn, "RIGHT", 10, 0)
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
        if ok == false and reason then Safe.print(reason) else Safe.print("已切换至「完整界面」模式。") end
    elseif cmd == "mini" or cmd == "monitor" or cmd == "wa" or cmd == "lulu" then
        local ok, reason = DB.SetHUDMode("monitorOnly")
        if ok == false and reason then Safe.print(reason) else Safe.print("已切换至「极简监控」模式。") end
    elseif cmd == "badge" or cmd == "rotonly" then
        local ok, reason = DB.SetHUDMode("rotationOnly")
        if ok == false and reason then Safe.print(reason) else Safe.print("已切换至「仅技能提示」模式。") end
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
    elseif cmd == "errors" or cmd == "err" then
        if arg == "clear" or arg == "reset" then
            if Safe.clearErrors then Safe.clearErrors() end
            Safe.print("已清空 TigerHUD 内部异常记录。")
        elseif TigerHUD.Diagnostics and type(TigerHUD.Diagnostics.PrintErrors) == "function" then
            TigerHUD.Diagnostics.PrintErrors()
        end
    elseif cmd == "reset" then
        local ok, reason = LayoutEdit.ResetAll()
        if ok == false and reason then Safe.print(reason) else Safe.print("已复位 TigerHUD 位置。") end
    else
        Safe.print("命令：/thud（配置）| /thud full（完整界面）| /thud mini（极简监控）| /thud badge（仅技能提示）| /thud layout（拖拽）| /thud rot [auto|st|aoe|debug] | /thud swing test | /thud diag | /thud errors")
    end
end
