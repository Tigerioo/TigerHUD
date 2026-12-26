-- Module 5: 配置档案 (mountCompatProfilesPage)
-- Pure profile management + THUD1 share string import/export (+ conditional TigerUI migration).
local _, TigerHUD = ...
local DB = TigerHUD.DB
local Theme = TigerHUD.Theme
local ConflictGuard = TigerHUD.ConflictGuard
local Widgets = TigerHUD.Widgets
local Shell = TigerHUD.Shell

function TigerHUD.mountCompatProfilesPage(parent)
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints(parent)

    local profilePage = 1
    local PROFILES_PER_PAGE = 7
    local confirmDeleteName = nil
    local confirmReset = false
    local confirmToken = 0
    local confirmExpiresAt = 0
    local render

    local function nowTime()
        return (type(GetTime) == "function" and GetTime()) or 0
    end

    local function setFeedback(msg)
        if Shell then Shell.SetStatus(msg) end
    end

    local function clearConfirmations()
        confirmDeleteName = nil
        confirmReset = false
        confirmExpiresAt = 0
        confirmToken = confirmToken + 1
    end

    local function armTimeout()
        confirmToken = confirmToken + 1
        local token = confirmToken
        confirmExpiresAt = nowTime() + 4
        if C_Timer and type(C_Timer.After) == "function" then
            C_Timer.After(4, function()
                if confirmToken == token and nowTime() >= confirmExpiresAt - 0.05
                    and (confirmDeleteName ~= nil or confirmReset) then
                    confirmDeleteName = nil
                    confirmReset = false
                    if p:IsShown() then render() end
                end
            end)
        end
    end

    p:HookScript("OnHide", clearConfirmations)

    -- =====================================================================
    -- Left Card (339 x 477): Profiles Manager
    -- =====================================================================
    local leftCard, left = Widgets.Card(p, 0, 0, 339, 477, "方案管理")

    p.activeProfileBadge = leftCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    p.activeProfileBadge:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -12, -9)
    p.activeProfileBadge:SetWidth(170)
    p.activeProfileBadge:SetJustifyH("RIGHT")
    if type(p.activeProfileBadge.SetWordWrap) == "function" then p.activeProfileBadge:SetWordWrap(false) end
    p.activeProfileBadge:SetTextColor(unpack(Theme.TEXT_MUTED))

    p.profileRows = {}
    for i = 1, PROFILES_PER_PAGE do
        local row = CreateFrame("Frame", nil, left)
        row:SetSize(315, 26)
        row:SetPoint("TOPLEFT", 0, -((i - 1) * 30))
        row.switchBtn = Widgets.Button(row, 236, 26, "", function(self)
            clearConfirmations()
            local ok, msg = DB.SwitchProfile(self.profileName)
            setFeedback(msg or (ok and ("已切换至方案：" .. self.profileName) or "切换失败"))
            render()
        end)
        row.switchBtn:SetPoint("LEFT", 0, 0)
        row.delBtn = Widgets.Button(row, 72, 26, "删除", function(self)
            local target = self.profileName
            if confirmDeleteName ~= target or nowTime() > confirmExpiresAt then
                confirmReset = false
                confirmDeleteName = target
                armTimeout()
                setFeedback("再次点击确认删除方案「" .. tostring(target) .. "」（使用该方案的角色将切回 Default）")
                render()
                return
            end
            clearConfirmations()
            local ok, msg = DB.DeleteProfile(target)
            setFeedback(msg or (ok and ("已删除方案：" .. target) or "删除失败"))
            render()
        end, "danger")
        row.delBtn:SetPoint("RIGHT", 0, 0)
        row:Hide()
        p.profileRows[i] = row
    end

    p.profPrevBtn = Widgets.Button(left, 60, 22, "< 上页", function()
        if profilePage > 1 then profilePage = profilePage - 1; render() end
    end)
    p.profPrevBtn:SetPoint("TOPLEFT", 0, -218)
    p.profPageLabel = left:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    p.profPageLabel:SetPoint("LEFT", p.profPrevBtn, "RIGHT", 6, 0)
    p.profPageLabel:SetWidth(48)
    p.profPageLabel:SetJustifyH("CENTER")
    p.profNextBtn = Widgets.Button(left, 60, 22, "下页 >", function()
        profilePage = profilePage + 1
        render()
    end)
    p.profNextBtn:SetPoint("LEFT", p.profPageLabel, "RIGHT", 6, 0)

    Widgets.SubHeader(left, 0, 326, 315, "新建方案")

    p.newProfileBox = Widgets.EditBox(left, 225, 26, "输入新方案名称...")
    p.newProfileBox:SetPoint("TOPLEFT", 0, -352)
    local createBtn = Widgets.Button(left, 82, 26, "新建方案", function()
        clearConfirmations()
        local ok, msg = DB.CreateProfile(p.newProfileBox:GetText(), DB.GetActiveProfileName())
        if ok then p.newProfileBox:SetText("") end
        setFeedback(msg or (ok and "已新建并切换配置方案" or "新建失败"))
        render()
    end, "primary")
    createBtn:SetPoint("TOPRIGHT", 0, -352)

    p.resetBtn = Widgets.Button(left, 315, 26, "恢复当前方案默认设置", function()
        if not confirmReset or nowTime() > confirmExpiresAt then
            confirmDeleteName = nil
            confirmReset = true
            armTimeout()
            setFeedback("再次点击确认恢复默认（仅重置界面与循环设置，保留角色技能栏与位置）")
            render()
            return
        end
        clearConfirmations()
        local ok, msg = DB.ResetProfile()
        setFeedback(msg or (ok and "已恢复当前方案默认设置（角色技能栏已保留）" or "重置失败"))
        render()
    end, "danger")
    p.resetBtn:SetPoint("TOPLEFT", 0, -392)

    -- =====================================================================
    -- Right Card (339 x 477): Import / Export Share String (+ Conditional Migration)
    -- =====================================================================
    local _, right = Widgets.Card(p, 351, 0, 339, 477, "导入导出")

    local shareLbl = Widgets.Label(right, 0, 0, "配置字符串（THUD1）", "GameFontHighlightSmall", 315)
    shareLbl:SetTextColor(unpack(Theme.TEXT_MUTED))

    p.shareBox = Widgets.EditBox(right, 315, 26, "粘贴 THUD1 配置串...")
    p.shareBox:SetPoint("TOPLEFT", 0, -20)

    local expBtn = Widgets.Button(right, 152, 26, "导出配置串", function()
        local str = DB.ExportHUDString()
        p.shareBox:SetText(str)
        p.shareBox:SetFocus()
        if type(p.shareBox.HighlightText) == "function" then p.shareBox:HighlightText() end
        setFeedback("已生成配置串，按 Ctrl+C / Cmd+C 复制")
    end, "primary")
    expBtn:SetPoint("TOPLEFT", 0, -58)

    local impBtn = Widgets.Button(right, 152, 26, "导入配置串", function()
        local ok, msg = DB.ImportHUDString(p.shareBox:GetText())
        setFeedback(msg or (ok and "导入成功" or "导入失败"))
        render()
    end)
    impBtn:SetPoint("TOPRIGHT", 0, -58)

    local shareNote = Widgets.Label(right, 0, 98, "包含技能栏位、显示模式、按钮风格、缩放及全部循环设置。", "GameFontDisableSmall", 315)
    if type(shareNote.SetWordWrap) == "function" then shareNote:SetWordWrap(true) end

    -- Conditional TigerUI migration block (hidden unless TigerUI character data exists)
    local migHeader, migLine = Widgets.SubHeader(right, 0, 336, 315, "旧版数据迁移")
    p.migHeader, p.migLine = migHeader, migLine
    p.importTigerBtn = Widgets.Button(right, 315, 26, "从 TigerUI 导入当前角色技能栏", function()
        local ok, msg = ConflictGuard.ImportSlotsFromTigerUI()
        setFeedback(msg or (ok and "导入成功" or "导入失败"))
        render()
    end, "primary")
    p.importTigerBtn:SetPoint("TOPLEFT", 0, -364)
    p.migNote = Widgets.Label(right, 0, 398, "仅只读复制当前角色技能槽位，不会修改 TigerUI 原配置。", "GameFontDisableSmall", 315)
    if type(p.migNote.SetWordWrap) == "function" then p.migNote:SetWordWrap(true) end

    render = function()
        local activeName = DB.GetActiveProfileName()
        p.activeProfileBadge:SetText("当前：" .. activeName)
        local names = DB.ListProfiles()
        local totalProfPages = math.max(1, math.ceil(#names / PROFILES_PER_PAGE))
        if profilePage > totalProfPages then profilePage = totalProfPages end
        if profilePage < 1 then profilePage = 1 end
        local offset = (profilePage - 1) * PROFILES_PER_PAGE
        for i = 1, PROFILES_PER_PAGE do
            local row = p.profileRows[i]
            local name = names[offset + i]
            if name then
                local isDefault = (name == "Default")
                row.switchBtn.profileName = name
                row.switchBtn:SetWidth(isDefault and 315 or 236)
                row.switchBtn.caption:SetWidth(isDefault and 300 or 222)
                row.switchBtn.caption:SetText(name == activeName and (name .. "（使用中）") or name)
                Widgets.SetButtonActive(row.switchBtn, name == activeName)
                row.delBtn.profileName = name
                row.delBtn.caption:SetText(confirmDeleteName == name and "确认删除?" or "删除")
                row.delBtn:SetShown(not isDefault)
                row:Show()
            else
                row:Hide()
            end
        end
        if p.resetBtn then
            p.resetBtn.caption:SetText(confirmReset and "再次点击确认恢复默认" or "恢复当前方案默认设置")
        end
        p.profPageLabel:SetText(string.format("%d/%d", profilePage, totalProfPages))
        p.profPrevBtn:SetShown(totalProfPages > 1)
        p.profNextBtn:SetShown(totalProfPages > 1)
        p.profPageLabel:SetShown(totalProfPages > 1)

        local canImport = ConflictGuard.CanImportFromTigerUI()
        p.migHeader:SetShown(canImport)
        p.migLine:SetShown(canImport)
        p.importTigerBtn:SetShown(canImport)
        p.migNote:SetShown(canImport)
    end

    p.refresh = render
    render()
    return p
end
