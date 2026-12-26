-- Module 3: 战斗循环 (mountRotationSwingPage)
-- Module 4: 战斗监控 (mountCombatWidgetsPage)
local _, TigerHUD = ...
local Safe = TigerHUD.Safe
local DB = TigerHUD.DB
local Theme = TigerHUD.Theme
local Widgets = TigerHUD.Widgets
local TalentSpecs = TigerHUD.TalentSpecs

-- =========================================================================
-- Page 3: 战斗循环
-- =========================================================================
function TigerHUD.mountRotationSwingPage(parent)
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints(parent)

    local render

    -- Left Card (339 x 477): Rotation Settings
    local _, left = Widgets.Card(p, 0, 0, 339, 477, "循环规则")

    p.rotEnabled = Widgets.Toggle(left, 0, 0, 315, "启用技能高亮推荐", function(self)
        DB.Set("hud", "rotationEnabled", self:GetChecked() == true)
        if TigerHUD.RotationAdvisor then TigerHUD.RotationAdvisor.RefreshControls() end
        render()
    end)

    local modeLbl = Widgets.Label(left, 0, 36, "目标策略", "GameFontHighlightSmall", 315)
    modeLbl:SetTextColor(unpack(Theme.TEXT_MUTED))
    p.rotModeSeg = Widgets.Segmented(left, 0, 54, 315, 24, {
        {"auto", "自动识别"},
        {"st",   "单体"},
        {"aoe",  "群体"},
    }, function(val)
        if type(TigerHUD.setRotationMode) == "function" then TigerHUD.setRotationMode(val)
        else DB.Set("hud", "rotationMode", val) end
        render()
    end)

    local glowLbl = Widgets.Label(left, 0, 92, "高亮配色", "GameFontHighlightSmall", 315)
    glowLbl:SetTextColor(unpack(Theme.TEXT_MUTED))
    p.glowSeg = Widgets.Segmented(left, 0, 110, 315, 24, {
        {"gold",    "暖金"},
        {"cyan",    "冰青"},
        {"crimson", "绯红"},
    }, function(val)
        if type(TigerHUD.setRotationGlowStyle) == "function" then TigerHUD.setRotationGlowStyle(val)
        else DB.Set("hud", "rotationGlowStyle", val) end
        render()
    end)

    Widgets.SubHeader(left, 0, 152, 315, "显示规则")

    p.rotOnlyHUD = Widgets.Toggle(left, 0, 178, 315, "仅高亮技能栏已摆放技能", function(self)
        DB.Set("hud", "rotationOnlyOnHUD", self:GetChecked() == true)
    end)
    p.rotBadge = Widgets.Toggle(left, 0, 206, 236, "悬浮显示下一技能", function(self)
        DB.Set("hud", "rotationShowBadge", self:GetChecked() == true)
        if TigerHUD.RotationAdvisor then TigerHUD.RotationAdvisor.RefreshControls() end
        render()
    end)
    p.rotBadge:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("悬浮显示下一技能")
        GameTooltip:AddLine("在圆球上方额外显示悬浮技能图标，直接提示当前应施放的技能。", 0.90, 0.86, 0.76, true)
        GameTooltip:AddLine("点击左下角「移动位置」可自由拖动，右键复位。", 0.68, 0.65, 0.58, true)
        GameTooltip:Show()
    end)
    p.rotBadge:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    p.rotBadgeResetBtn = Widgets.Button(left, 68, 20, "复位位置", function()
        if type(TigerHUD.resetRotationBadgePosition) == "function" then
            TigerHUD.resetRotationBadgePosition()
        end
        render()
    end)
    p.rotBadgeResetBtn:SetPoint("TOPRIGHT", left, "TOPRIGHT", 0, -207)
    p.rotBadgeResetBtn:Hide()
    p.rotNextPreview = Widgets.Toggle(left, 0, 234, 315, "悬浮提示附带下一手预判", function(self)
        DB.Set("hud", "rotationShowNextPreview", self:GetChecked() == true)
        if TigerHUD.RotationAdvisor then TigerHUD.RotationAdvisor.RefreshControls() end
        render()
    end)
    p.rotPreCombat = Widgets.Toggle(left, 0, 262, 315, "脱战预览起手技能", function(self)
        DB.Set("hud", "rotationPreCombat", self:GetChecked() == true)
    end)
    p.rotSmartTactics = Widgets.Toggle(left, 0, 290, 315, "智能打断 / 保命（团本自动关闭）", function(self)
        DB.Set("hud", "rotationSmartTactics", self:GetChecked() == true)
        render()
    end)

    -- Right Card (339 x 477): Live Rotation Status
    local rightCard, right = Widgets.Card(p, 351, 0, 339, 477, "实时状态")

    p.rotHeaderBadge = rightCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    p.rotHeaderBadge:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -12, -9)
    p.rotHeaderBadge:SetWidth(160)
    p.rotHeaderBadge:SetJustifyH("RIGHT")
    if type(p.rotHeaderBadge.SetWordWrap) == "function" then p.rotHeaderBadge:SetWordWrap(false) end
    p.rotHeaderBadge:SetTextColor(unpack(Theme.TEXT_MUTED))

    local statusBox = CreateFrame("Frame", nil, right)
    statusBox:SetPoint("TOPLEFT", 0, 0)
    statusBox:SetSize(315, 138)
    statusBox:EnableMouse(true)
    local sbg = statusBox:CreateTexture(nil, "BACKGROUND")
    sbg:SetAllPoints()
    sbg:SetColorTexture(0.05, 0.045, 0.04, 0.90)
    Widgets.AddBorder(statusBox, 0.62, 0.47, 0.22, 0.28, 1)

    local function makeStatRow(y, keyText)
        local k = statusBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        k:SetPoint("TOPLEFT", 12, -y)
        k:SetWidth(76); k:SetJustifyH("LEFT")
        k:SetText(keyText)
        local v = statusBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        v:SetPoint("TOPRIGHT", -12, -y)
        v:SetWidth(210); v:SetJustifyH("RIGHT")
        if type(v.SetWordWrap) == "function" then v:SetWordWrap(false) end
        return v
    end

    p.statSpecVal  = makeStatRow(12, "当前专精")
    p.statCtxVal   = makeStatRow(36, "战斗场景")
    p.statModeVal  = makeStatRow(60, "生效策略")
    p.statRulesVal = makeStatRow(84, "已载入规则")
    p.statRecVal   = makeStatRow(108, "当前推荐")
    p.statRecVal:SetTextColor(unpack(Theme.ACCENT_GOLD))

    statusBox:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        local st = type(TigerHUD.getRotationState) == "function" and TigerHUD.getRotationState() or {}
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("循环引擎")
        GameTooltip:AddLine("数据来源：" .. tostring(st.aplSource or "wowsims/forever"), 0.72, 0.88, 1.0)
        GameTooltip:AddLine("输入 /thud rot debug 可打印规则诊断", 0.68, 0.65, 0.58)
        GameTooltip:Show()
    end)
    statusBox:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    p.statusBox = statusBox

    Widgets.SubHeader(right, 0, 158, 315, "使用说明")
    local tip1 = Widgets.Label(right, 0, 184, "1. 点击 HUD 上的策略胶囊可在战斗中瞬切单/群目标。", "GameFontDisableSmall", 315)
    local tip2 = Widgets.Label(right, 0, 210, "2. 自动多目标基于敌对姓名板计数，请开启敌对姓名板。", "GameFontDisableSmall", 315)
    if type(tip1.SetWordWrap) == "function" then tip1:SetWordWrap(true) end
    if type(tip2.SetWordWrap) == "function" then tip2:SetWordWrap(true) end

    render = function()
        local rotOnly = DB.GetHUDMode() == "rotationOnly"
        p.rotEnabled:SetDisabled(rotOnly)
        p.rotEnabled:SetChecked(rotOnly or DB.Get("hud", "rotationEnabled", true) == true)
        p.rotEnabled.label:SetText(rotOnly and "启用技能高亮推荐（本模式固定开启）" or "启用技能高亮推荐")
        p.rotModeSeg:SetValue(DB.Get("hud", "rotationMode", "auto"))
        p.glowSeg:SetValue(DB.Get("hud", "rotationGlowStyle", "gold"))
        p.rotOnlyHUD:SetChecked(DB.Get("hud", "rotationOnlyOnHUD", true) == true)
        p.rotBadge:SetDisabled(rotOnly)
        p.rotBadge:SetChecked(rotOnly or DB.Get("hud", "rotationShowBadge", false) == true)
        p.rotBadge.label:SetText(rotOnly and "悬浮显示下一技能（本模式固定开启）" or "悬浮显示下一技能")
        if p.rotBadgeResetBtn then
            local showReset = (rotOnly or DB.Get("hud", "rotationShowBadge", false) == true)
                and type(TigerHUD.hasCustomRotationBadgePosition) == "function"
                and TigerHUD.hasCustomRotationBadgePosition()
            p.rotBadgeResetBtn:SetShown(showReset)
        end
        if p.rotNextPreview then
            p.rotNextPreview:SetChecked(DB.Get("hud", "rotationShowNextPreview", true) ~= false)
        end
        p.rotPreCombat:SetChecked(DB.Get("hud", "rotationPreCombat", true) == true)
        if p.rotSmartTactics then
            p.rotSmartTactics:SetChecked(DB.Get("hud", "rotationSmartTactics", true) ~= false)
        end

        local st = type(TigerHUD.getRotationState) == "function" and TigerHUD.getRotationState() or {}
        local specLabel = (TalentSpecs and st.specKey and TalentSpecs.GetSpecLabel(st.specKey)) or tostring(st.specKey or "检测中")
        local effStr = st.effectiveMode == "aoe" and "群体" or "单体"
        p.rotHeaderBadge:SetText(effStr .. " · " .. (st.enemyCount or 0) .. " 目标")
        p.statSpecVal:SetText(specLabel)
        if p.statCtxVal then
            local ctxText
            if st.combatContext == "raid" then
                ctxText = "团本（纯输出循环）"
            elseif st.smartTactics == false then
                ctxText = "纯输出循环"
            elseif st.combatContext == "dungeon" or st.combatContext == "pvp" then
                ctxText = "副本（打断 / 危急保命）"
            else
                ctxText = "野外（打断 / 保命 / 控场）"
            end
            p.statCtxVal:SetText(ctxText)
        end
        p.statModeVal:SetText(string.format("%s（%d 敌对目标）", effStr, st.enemyCount or 0))
        p.statRulesVal:SetText(tostring(st.compiledRuleCount or 0) .. " 条")
        local recDisplay = st.recommendedName or "待机中"
        if st.recommendedName and st.nextName then
            recDisplay = st.recommendedName .. " → " .. st.nextName
        end
        p.statRecVal:SetText(recDisplay)
    end

    p.refresh = render
    render()
    return p
end

-- =========================================================================
-- Page 4: 战斗监控
-- =========================================================================
function TigerHUD.mountCombatWidgetsPage(parent)
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints(parent)

    local render

    -- Left Card (339 x 477): Swing Timer
    local leftCard, left = Widgets.Card(p, 0, 0, 339, 477, "攻击计时")

    local testSwingBtn = Widgets.Button(leftCard, 56, 20, "演示", function()
        if type(TigerHUD.testSwingTimer) == "function" then TigerHUD.testSwingTimer() end
    end)
    testSwingBtn:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -10, -5)

    p.swingEnabled = Widgets.Toggle(left, 0, 0, 315, "启用攻击计时条", function(self)
        DB.Set("hud", "swingTimer", self:GetChecked() == true)
        if type(TigerHUD.refreshSwingTimerSettings) == "function" then TigerHUD.refreshSwingTimerSettings() end
    end)
    p.swingOH = Widgets.Toggle(left, 0, 28, 315, "双持显示副手轨", function(self)
        DB.Set("hud", "swingShowOffHand", self:GetChecked() == true)
        if type(TigerHUD.refreshSwingTimerSettings) == "function" then TigerHUD.refreshSwingTimerSettings() end
    end)
    p.swingTime = Widgets.Toggle(left, 0, 56, 315, "显示剩余倒计时", function(self)
        DB.Set("hud", "swingShowTime", self:GetChecked() == true)
        if type(TigerHUD.refreshSwingTimerSettings) == "function" then TigerHUD.refreshSwingTimerSettings() end
    end)

    Widgets.SubHeader(left, 0, 98, 315, "倒计时样式")

    local fmtLbl = Widgets.Label(left, 0, 124, "数字格式", "GameFontHighlightSmall", 315)
    fmtLbl:SetTextColor(unpack(Theme.TEXT_MUTED))
    p.swingFmtSeg = Widgets.Segmented(left, 0, 142, 315, 24, {
        {"decimal", "1.4s"},
        {"plain",   "1.4"},
        {"total",   "1.4 / 2.6"},
    }, function(val)
        DB.Set("hud", "swingTimeFormat", val)
        if type(TigerHUD.refreshSwingTimerSettings) == "function" then TigerHUD.refreshSwingTimerSettings() end
        render()
    end)

    local posLbl = Widgets.Label(left, 0, 180, "完整界面文字位置", "GameFontHighlightSmall", 315)
    posLbl:SetTextColor(unpack(Theme.TEXT_MUTED))
    p.swingPosSeg = Widgets.Segmented(left, 0, 198, 315, 24, {
        {"bottom", "球内"},
        {"below",  "球下"},
        {"top",    "球顶"},
    }, function(val)
        DB.Set("hud", "swingTimePos", val)
        if type(TigerHUD.refreshSwingTimerSettings) == "function" then TigerHUD.refreshSwingTimerSettings() end
        render()
    end)

    p.swingSizeRow = Widgets.SliderRow(left, 0, 238, 315, "倒计时字号", 10, 20, 1,
        function(v) return math.floor(v + 0.5) .. " px" end,
        function(v)
            DB.Set("hud", "swingTimeSize", math.floor(v + 0.5))
            if type(TigerHUD.refreshSwingTimerSettings) == "function" then TigerHUD.refreshSwingTimerSettings() end
        end)

    -- Right Top Card (339 x 232): Crowd Control Alerts
    local _, rt = Widgets.Card(p, 351, 0, 339, 232, "受控告警")

    p.ccOverlay = Widgets.Toggle(rt, 0, 0, 315, "在资源区叠加受控提示", function(self)
        DB.Set("hud", "ccOverlayOnBronze", self:GetChecked() == true)
    end)
    p.ccSelf = Widgets.Toggle(rt, 0, 30, 315, "监控自身受控", function(self)
        DB.Set("hud", "selfCC", self:GetChecked() == true)
    end)
    p.ccTarget = Widgets.Toggle(rt, 0, 60, 315, "监控目标受控", function(self)
        DB.Set("hud", "targetCC", self:GetChecked() == true)
    end)
    p.ccSelfFirst = Widgets.Toggle(rt, 0, 90, 315, "同时受控时优先提示自身", function(self)
        DB.Set("hud", "selfCCFirst", self:GetChecked() == true)
    end)

    -- Right Bottom Card (339 x 233): Class Plugins
    local _, rb = Widgets.Card(p, 351, 244, 339, 233, "职业微件")

    p.classPluginsCheck = Widgets.Toggle(rb, 0, 0, 315, "启用职业专属微件", function(self)
        DB.Set("hud", "showClassPlugins", self:GetChecked() == true)
    end)

    local classHint = Widgets.Label(rb, 22, 26, "自动适配连击点条、战士姿态、萨满图腾及武器附魔。", "GameFontDisableSmall", 293)
    if type(classHint.SetWordWrap) == "function" then classHint:SetWordWrap(true) end

    if Safe.playerClass() == "SHAMAN" then
        local totemLbl = Widgets.Label(rb, 0, 74, "空图腾槽样式", "GameFontHighlightSmall", 315)
        totemLbl:SetTextColor(unpack(Theme.TEXT_MUTED))
        p.totemStyleSeg = Widgets.Segmented(rb, 0, 92, 315, 24, {
            {"text", "元素汉字"},
            {"icon", "图腾雕文"},
        }, function(val)
            if type(TigerHUD.setTotemPlaceholderStyle) == "function" then TigerHUD.setTotemPlaceholderStyle(val) end
            render()
        end)
    end

    render = function()
        p.swingEnabled:SetChecked(DB.Get("hud", "swingTimer", true) == true)
        p.swingOH:SetChecked(DB.Get("hud", "swingShowOffHand", true) == true)
        p.swingTime:SetChecked(DB.Get("hud", "swingShowTime", true) == true)
        p.swingFmtSeg:SetValue(DB.Get("hud", "swingTimeFormat", "decimal"))
        p.swingPosSeg:SetValue(DB.Get("hud", "swingTimePos", "bottom"))
        p.swingSizeRow:SetValue(DB.Get("hud", "swingTimeSize", 13) or 13)

        p.ccOverlay:SetChecked(DB.Get("hud", "ccOverlayOnBronze", true) == true)
        p.ccSelf:SetChecked(DB.Get("hud", "selfCC", true) == true)
        p.ccTarget:SetChecked(DB.Get("hud", "targetCC", true) == true)
        p.ccSelfFirst:SetChecked(DB.Get("hud", "selfCCFirst", true) == true)

        p.classPluginsCheck:SetChecked(DB.Get("hud", "showClassPlugins", true) ~= false)
        if p.totemStyleSeg then
            local ts = type(TigerHUD.getTotemPlaceholderStyle) == "function" and TigerHUD.getTotemPlaceholderStyle() or "text"
            p.totemStyleSeg:SetValue(ts)
        end
    end

    p.refresh = render
    render()
    return p
end
