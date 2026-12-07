-- Tab 3: Zero-Conflict Guard Status, Opt-In Native Bridge, Share String Codec, TigerUI Import & Profiles.
local _, TigerHUD = ...
local Safe = TigerHUD.Safe
local DB = TigerHUD.DB
local Theme = TigerHUD.Theme
local ConflictGuard = TigerHUD.ConflictGuard
local Widgets = TigerHUD.Widgets

function TigerHUD.mountCompatProfilesPage(parent)
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints(parent)

    Widgets.Label(p, 4, 6, "零冲突兼容检测、配置串分享与多方案档案", "GameFontNormalLarge")

    local statusMsg = nil
    local profilePage = 1
    local PROFILES_PER_PAGE = 5
    local render

    -- Top-Left Card: Conflict Guard & Native Bridge
    Widgets.Section(p, 0, 36, 330, 236)
    local tl = CreateFrame("Frame", nil, p)
    tl:SetPoint("TOPLEFT", 12, -46)
    tl:SetSize(306, 216)

    Widgets.Label(tl, 0, 0, "第三方插件零冲突守卫", "GameFontNormal")
    p.scanText = Widgets.Label(tl, 0, 22, "正在扫描已加载 UI 插件...", "GameFontHighlightSmall", 302)
    p.scanText:SetTextColor(0.84, 0.88, 0.78)

    p.nativeCheck = Widgets.CheckBox(tl, 0, 88, "隐藏暴雪原生头像与施法条（仅完整血球模式）", function(self)
        if not ConflictGuard.AllowNativeBridge() then
            self:SetChecked(false)
            statusMsg = "检测到第三方单位框体插件，原生桥接已自动锁死禁用以防冲突。"
            render()
            return
        end
        DB.Set("hud", "hideNativeFrames", self:GetChecked() == true)
        render()
    end)
    p.nativeHint = Widgets.Label(tl, 26, 114, "默认关闭，确保 0 侵入暴雪原生界面", "GameFontDisableSmall", 276)

    p.minimapCheck = Widgets.CheckBox(tl, 0, 136, "显示小地图 TigerHUD 快捷按钮", function(self)
        DB.Set("hud", "minimapButton", self:GetChecked() == true)
        if type(TigerHUD.refreshMinimapButton) == "function" then TigerHUD.refreshMinimapButton() end
    end)

    p.importTigerBtn = Widgets.Button(tl, 214, 24, "从 TigerUI 一键导入本角色六区", function()
        local ok, msg = ConflictGuard.ImportSlotsFromTigerUI()
        statusMsg = msg or (ok and "导入成功" or "导入失败")
        render()
    end)
    p.importTigerBtn:SetPoint("TOPLEFT", 0, -172)

    -- Bottom-Left Card: Share String Import / Export
    Widgets.Section(p, 0, 280, 330, 220)
    local bl = CreateFrame("Frame", nil, p)
    bl:SetPoint("TOPLEFT", 12, -290)
    bl:SetSize(306, 200)

    Widgets.Label(bl, 0, 0, "六区与形态配置串分享（THUD1）", "GameFontNormal")
    Widgets.Label(bl, 0, 22, "可复制分享给 NGA / B站 / 公会好友，或粘贴导入：", "GameFontHighlightSmall", 302)

    p.shareBox = Widgets.EditBox(bl, 298, 24)
    p.shareBox:SetPoint("TOPLEFT", 2, -46)

    local expBtn = Widgets.Button(bl, 144, 24, "生成并选中导出串", function()
        local str = DB.ExportHUDString()
        p.shareBox:SetText(str)
        p.shareBox:SetFocus()
        if type(p.shareBox.HighlightText) == "function" then p.shareBox:HighlightText() end
        statusMsg = "已生成 THUD1 配置串（按 Ctrl+C / Cmd+C 复制）。"
        render()
    end)
    expBtn:SetPoint("TOPLEFT", 0, -82)

    local impBtn = Widgets.Button(bl, 144, 24, "导入框内配置串", function()
        local ok, msg = DB.ImportHUDString(p.shareBox:GetText())
        statusMsg = msg or (ok and "导入成功" or "导入失败")
        render()
    end)
    impBtn:SetPoint("LEFT", expBtn, "RIGHT", 12, 0)

    p.statusText = Widgets.Label(bl, 0, 120, "", "GameFontNormalSmall", 302)
    p.statusText:SetTextColor(1, 0.84, 0.36)

    -- Right Card: Themes & Profiles
    Widgets.Section(p, 340, 36, 330, 464)
    local right = CreateFrame("Frame", nil, p)
    right:SetPoint("TOPLEFT", 352, -46)
    right:SetSize(306, 444)

    Widgets.Label(right, 0, 0, "配置面板外观主题", "GameFontNormal")
    p.themeBtns = {}
    for idx, id in ipairs(Theme.ORDER) do
        local b = Widgets.Button(right, 96, 22, id == "foreverBronze" and "无限铜金" or (id == "tigerObsidian" and "暗夜曜石" or "经典冷钢"), function()
            DB.Set("theme", nil, id)
            Theme.Set(id)
            render()
        end)
        b:SetPoint("TOPLEFT", (idx - 1) * 102, -24)
        p.themeBtns[id] = b
    end

    Widgets.Divider(right, 0, 58, 302)
    Widgets.Label(right, 0, 72, "多方案配置档案（Profiles）", "GameFontNormal")
    p.activeProfileLabel = Widgets.Label(right, 0, 96, "当前方案：Default", "GameFontHighlightSmall", 300)

    p.profileRows = {}
    for i = 1, PROFILES_PER_PAGE do
        local row = CreateFrame("Frame", nil, right)
        row:SetSize(302, 26)
        row:SetPoint("TOPLEFT", 0, -(120 + (i - 1) * 30))
        row.switchBtn = Widgets.Button(row, 218, 24, "", function(self)
            local ok, msg = DB.SwitchProfile(self.profileName)
            statusMsg = msg or (ok and ("已切换至方案：" .. self.profileName) or "切换失败")
            render()
        end)
        row.switchBtn:SetPoint("LEFT", 0, 0)
        row.delBtn = Widgets.Button(row, 74, 24, "删除", function(self)
            local ok, msg = DB.DeleteProfile(self.profileName)
            statusMsg = msg or (ok and ("已删除方案：" .. self.profileName) or "删除失败")
            render()
        end)
        row.delBtn:SetPoint("RIGHT", 0, 0)
        row:Hide()
        p.profileRows[i] = row
    end

    p.profPrevBtn = Widgets.Button(right, 56, 20, "< 上页", function()
        if profilePage > 1 then profilePage = profilePage - 1; render() end
    end)
    p.profPrevBtn:SetPoint("TOPLEFT", 0, -274)
    p.profPageLabel = right:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    p.profPageLabel:SetPoint("LEFT", p.profPrevBtn, "RIGHT", 6, 0)
    p.profPageLabel:SetWidth(48)
    p.profPageLabel:SetJustifyH("CENTER")
    p.profNextBtn = Widgets.Button(right, 56, 20, "下页 >", function()
        profilePage = profilePage + 1
        render()
    end)
    p.profNextBtn:SetPoint("LEFT", p.profPageLabel, "RIGHT", 6, 0)

    Widgets.Label(right, 0, 312, "新建方案名称：", "GameFontHighlightSmall")
    p.newProfileBox = Widgets.EditBox(right, 176, 22)
    p.newProfileBox:SetPoint("TOPLEFT", 2, -334)
    local createBtn = Widgets.Button(right, 112, 24, "基于当前新建", function()
        local ok, msg = DB.CreateProfile(p.newProfileBox:GetText(), DB.GetActiveProfileName())
        if ok then p.newProfileBox:SetText("") end
        statusMsg = msg or (ok and "已新建并切换配置方案" or "新建失败")
        render()
    end)
    createBtn:SetPoint("LEFT", p.newProfileBox, "RIGHT", 10, 0)

    local resetBtn = Widgets.Button(right, 146, 24, "重置当前方案默认", function()
        local ok, msg = DB.ResetProfile()
        statusMsg = msg or (ok and "已恢复当前方案默认设置" or "重置失败")
        render()
    end)
    resetBtn:SetPoint("TOPLEFT", 0, -374)

    local diagBtn = Widgets.Button(right, 146, 24, "输出零冲突自检报告", function()
        if TigerHUD.Diagnostics then TigerHUD.Diagnostics.PrintSummary() end
        statusMsg = "已在聊天框输出完整零冲突与模块诊断。"
        render()
    end)
    diagBtn:SetPoint("LEFT", resetBtn, "RIGHT", 10, 0)

    render = function()
        local scan = ConflictGuard.Scan()
        local ufStr = (#scan.unitFrameAddons > 0) and table.concat(scan.unitFrameAddons, ", ") or "无（暴雪原生）"
        local abStr = (#scan.actionBarAddons > 0) and table.concat(scan.actionBarAddons, ", ") or "原生动作条"
        local recStr = (scan.recommendedMode == "monitorOnly") and "极简纯监控（露露/WA风）" or "完整铜金血球"
        p.scanText:SetText(string.format("单位框体插件：%s\n动作条反射：%s + 宏解析\n系统推荐形态：%s%s",
            ufStr, abStr, recStr,
            scan.tigerUIHUDActive and "\n警告：TigerUI HUD 同时开启！" or ""))

        local allowNative = scan.allowNativeBridge == true
        p.nativeCheck:SetChecked(allowNative and DB.Get("hud", "hideNativeFrames", false) == true)
        if allowNative then
            p.nativeHint:SetText("当前未检测到第三方头像框体，可按需开启")
            p.nativeHint:SetTextColor(0.68, 0.64, 0.56)
        else
            p.nativeHint:SetText("已检测到第三方框体/TigerUI，自动锁死防冲突")
            p.nativeHint:SetTextColor(1.0, 0.48, 0.36)
        end

        p.minimapCheck:SetChecked(DB.Get("hud", "minimapButton", true) ~= false)
        Widgets.SetButtonActive(p.importTigerBtn, ConflictGuard.CanImportFromTigerUI())
        p.statusText:SetText(statusMsg or "")

        local activeTheme = Theme.GetActiveID()
        for id, b in pairs(p.themeBtns) do Widgets.SetButtonActive(b, id == activeTheme) end

        local activeName = DB.GetActiveProfileName()
        p.activeProfileLabel:SetText("当前生效方案：" .. activeName)
        local names = DB.ListProfiles()
        local totalProfPages = math.max(1, math.ceil(#names / PROFILES_PER_PAGE))
        if profilePage > totalProfPages then profilePage = totalProfPages end
        if profilePage < 1 then profilePage = 1 end
        local offset = (profilePage - 1) * PROFILES_PER_PAGE
        for i = 1, PROFILES_PER_PAGE do
            local row = p.profileRows[i]
            local name = names[offset + i]
            if name then
                row.switchBtn.profileName = name
                row.switchBtn.caption:SetText(name == activeName and ("● " .. name .. "（当前）") or name)
                Widgets.SetButtonActive(row.switchBtn, name == activeName)
                row.delBtn.profileName = name
                row.delBtn:SetShown(name ~= "Default")
                row:Show()
            else
                row:Hide()
            end
        end
        p.profPageLabel:SetText(string.format("%d/%d", profilePage, totalProfPages))
        p.profPrevBtn:SetShown(totalProfPages > 1)
        p.profNextBtn:SetShown(totalProfPages > 1)
        p.profPageLabel:SetShown(totalProfPages > 1)
    end

    p.refresh = render
    render()
    return p
end
