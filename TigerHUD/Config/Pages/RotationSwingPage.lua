-- Tab 2: WoWSims 27-Spec Rotation Advisor, Dual-Mode Swing Timer, Bidirectional CC & Class Plugins.
local _, TigerHUD = ...
local Safe = TigerHUD.Safe
local DB = TigerHUD.DB
local Widgets = TigerHUD.Widgets

function TigerHUD.mountRotationSwingPage(parent)
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints(parent)

    Widgets.Label(p, 4, 6, "战斗循环引擎、平砍条与职业微件", "GameFontNormalLarge")

    -- Left Card: WoWSims Rotation Advisor
    Widgets.Section(p, 0, 36, 330, 464)
    local left = CreateFrame("Frame", nil, p)
    left:SetPoint("TOPLEFT", 12, -46)
    left:SetSize(306, 444)

    Widgets.Label(left, 0, 0, "WoWSims 1.60.1 内置战斗循环", "GameFontNormal")
    local render

    p.rotEnabled = Widgets.CheckBox(left, 0, 24, "启用战斗循环技能高亮（零外链，内置27专精）", function(self)
        DB.Set("hud", "rotationEnabled", self:GetChecked() == true)
        if TigerHUD.RotationAdvisor then TigerHUD.RotationAdvisor.RefreshControls() end
        render()
    end)

    Widgets.Label(left, 0, 58, "目标策略（可点击 HUD 胶囊战斗中瞬切）：", "GameFontHighlightSmall")
    p.rotModeBtns = {}
    for idx, def in ipairs({{"auto", "自动识别"}, {"st", "单体 (ST)"}, {"aoe", "群体 (AOE)"}}) do
        local val, txt = def[1], def[2]
        local b = Widgets.Button(left, 96, 22, txt, function()
            if type(TigerHUD.setRotationMode) == "function" then TigerHUD.setRotationMode(val)
            else DB.Set("hud", "rotationMode", val) end
            render()
        end)
        b:SetPoint("TOPLEFT", (idx - 1) * 102, -76)
        p.rotModeBtns[val] = b
    end

    Widgets.Label(left, 0, 110, "技能推荐高亮边框色系（克制高对比）：", "GameFontHighlightSmall")
    p.glowBtns = {}
    for idx, def in ipairs({{"gold", "暖象牙金"}, {"cyan", "冰晶青"}, {"crimson", "炽绯红"}}) do
        local val, txt = def[1], def[2]
        local b = Widgets.Button(left, 96, 22, txt, function()
            if type(TigerHUD.setRotationGlowStyle) == "function" then TigerHUD.setRotationGlowStyle(val)
            else DB.Set("hud", "rotationGlowStyle", val) end
            render()
        end)
        b:SetPoint("TOPLEFT", (idx - 1) * 102, -128)
        p.glowBtns[val] = b
    end

    p.rotOnlyHUD = Widgets.CheckBox(left, 0, 162, "仅推荐已摆放在 HUD 六区中的技能", function(self)
        DB.Set("hud", "rotationOnlyOnHUD", self:GetChecked() == true)
    end)
    p.rotBadge = Widgets.CheckBox(left, 0, 190, "额外显示独立推荐技能小窗", function(self)
        DB.Set("hud", "rotationShowBadge", self:GetChecked() == true)
        if TigerHUD.RotationAdvisor then TigerHUD.RotationAdvisor.RefreshControls() end
    end)
    p.rotPreCombat = Widgets.CheckBox(left, 0, 218, "脱战选中敌对目标时预览起手技能", function(self)
        DB.Set("hud", "rotationPreCombat", self:GetChecked() == true)
    end)

    Widgets.Divider(left, 0, 256, 302)
    Widgets.Label(left, 0, 270, "循环权威来源与实时状态", "GameFontNormal")
    p.rotSourceLabel = Widgets.Label(left, 0, 294, "来源：wowsims/forever", "GameFontHighlightSmall", 300)
    p.rotSourceLabel:SetTextColor(0.72, 0.90, 1.0)
    p.rotStatusLabel = Widgets.Label(left, 0, 336, "", "GameFontHighlightSmall", 300)
    p.rotStatusLabel:SetTextColor(0.84, 0.80, 0.72)

    local debugBtn = Widgets.Button(left, 196, 26, "打印循环诊断 (/thud rot debug)", function()
        if type(TigerHUD.printRotationDebug) == "function" then TigerHUD.printRotationDebug() end
    end)
    debugBtn:SetPoint("TOPLEFT", 0, -396)

    -- Right Card: Swing Timer + Bidirectional CC + Class Plugins
    Widgets.Section(p, 340, 36, 330, 464)
    local right = CreateFrame("Frame", nil, p)
    right:SetPoint("TOPLEFT", 352, -46)
    right:SetSize(306, 444)

    Widgets.Label(right, 0, 0, "平砍与自动射击计时条（双形态自适应）", "GameFontNormal")
    p.swingEnabled = Widgets.CheckBox(right, 0, 24, "启用平砍计时（完整圆环 / 极简双轨条）", function(self)
        DB.Set("hud", "swingTimer", self:GetChecked() == true)
        if type(TigerHUD.refreshSwingTimerSettings) == "function" then TigerHUD.refreshSwingTimerSettings() end
    end)
    p.swingOH = Widgets.CheckBox(right, 0, 50, "双持时显示副手青蓝计时轨", function(self)
        DB.Set("hud", "swingShowOffHand", self:GetChecked() == true)
        if type(TigerHUD.refreshSwingTimerSettings) == "function" then TigerHUD.refreshSwingTimerSettings() end
    end)
    p.swingTime = Widgets.CheckBox(right, 0, 76, "显示剩余倒计时数字", function(self)
        DB.Set("hud", "swingShowTime", self:GetChecked() == true)
        if type(TigerHUD.refreshSwingTimerSettings) == "function" then TigerHUD.refreshSwingTimerSettings() end
    end)

    local testSwingBtn = Widgets.Button(right, 150, 22, "脱战演示攻击条动画", function()
        if type(TigerHUD.testSwingTimer) == "function" then TigerHUD.testSwingTimer() end
    end)
    testSwingBtn:SetPoint("TOPLEFT", 0, -108)

    Widgets.Divider(right, 0, 144, 302)
    Widgets.Label(right, 0, 158, "双向受控监控（昏迷 / 恐惧 / 沉默 / 羊 / 闷）", "GameFontNormal")
    p.ccOverlay = Widgets.CheckBox(right, 0, 182, "在资源球/资源条中央叠加受控告警", function(self)
        DB.Set("hud", "ccOverlayOnBronze", self:GetChecked() == true)
    end)
    p.ccSelf = Widgets.CheckBox(right, 0, 208, "监控自身受控", function(self)
        DB.Set("hud", "selfCC", self:GetChecked() == true)
    end)
    p.ccTarget = Widgets.CheckBox(right, 0, 234, "监控目标受控", function(self)
        DB.Set("hud", "targetCC", self:GetChecked() == true)
    end)
    p.ccSelfFirst = Widgets.CheckBox(right, 0, 260, "同时受控时优先高亮自身（红底警示）", function(self)
        DB.Set("hud", "selfCCFirst", self:GetChecked() == true)
    end)

    Widgets.Divider(right, 0, 296, 302)
    Widgets.Label(right, 0, 310, "全职业专属插件（零暴雪原生冲突）", "GameFontNormal")
    p.classPluginsCheck = Widgets.CheckBox(right, 0, 334, "启用职业微件（连击条/战士姿态/萨满图腾与附魔）", function(self)
        DB.Set("hud", "showClassPlugins", self:GetChecked() == true)
    end)
    Widgets.Label(right, 0, 368, "萨满空图腾槽占位样式：", "GameFontHighlightSmall")
    p.totemStyleBtns = {}
    for idx, def in ipairs({{"text", "元素汉字（火/土/风/水）"}, {"icon", "图腾雕文图标"}}) do
        local val, txt = def[1], def[2]
        local b = Widgets.Button(right, 144, 22, txt, function()
            if type(TigerHUD.setTotemPlaceholderStyle) == "function" then TigerHUD.setTotemPlaceholderStyle(val) end
            render()
        end)
        b:SetPoint("TOPLEFT", (idx - 1) * 152, -388)
        p.totemStyleBtns[val] = b
    end

    render = function()
        p.rotEnabled:SetChecked(DB.Get("hud", "rotationEnabled", true) == true)
        local rm = DB.Get("hud", "rotationMode", "auto")
        for k, b in pairs(p.rotModeBtns) do Widgets.SetButtonActive(b, k == rm) end
        local gs = DB.Get("hud", "rotationGlowStyle", "gold")
        for k, b in pairs(p.glowBtns) do Widgets.SetButtonActive(b, k == gs) end
        p.rotOnlyHUD:SetChecked(DB.Get("hud", "rotationOnlyOnHUD", true) == true)
        p.rotBadge:SetChecked(DB.Get("hud", "rotationShowBadge", false) == true)
        p.rotPreCombat:SetChecked(DB.Get("hud", "rotationPreCombat", true) == true)

        local st = type(TigerHUD.getRotationState) == "function" and TigerHUD.getRotationState() or {}
        p.rotSourceLabel:SetText("当前专精：" .. tostring(st.specKey or "探测中") .. "\n数据来源：" .. tostring(st.aplSource or "wowsims/forever"))
        p.rotStatusLabel:SetText(string.format("生效策略：%s（探测敌对姓名板：%d）\n当前推荐：%s",
            st.effectiveMode == "aoe" and "群体 AOE" or "单体 ST",
            st.enemyCount or 0,
            st.recommendedName or "待机 / 等待进战"))

        p.swingEnabled:SetChecked(DB.Get("hud", "swingTimer", true) == true)
        p.swingOH:SetChecked(DB.Get("hud", "swingShowOffHand", true) == true)
        p.swingTime:SetChecked(DB.Get("hud", "swingShowTime", true) == true)

        p.ccOverlay:SetChecked(DB.Get("hud", "ccOverlayOnBronze", true) == true)
        p.ccSelf:SetChecked(DB.Get("hud", "selfCC", true) == true)
        p.ccTarget:SetChecked(DB.Get("hud", "targetCC", true) == true)
        p.ccSelfFirst:SetChecked(DB.Get("hud", "selfCCFirst", true) == true)

        p.classPluginsCheck:SetChecked(DB.Get("hud", "showClassPlugins", true) ~= false)
        local ts = type(TigerHUD.getTotemPlaceholderStyle) == "function" and TigerHUD.getTotemPlaceholderStyle() or "text"
        for k, b in pairs(p.totemStyleBtns) do Widgets.SetButtonActive(b, k == ts) end
    end

    p.refresh = render
    render()
    return p
end
