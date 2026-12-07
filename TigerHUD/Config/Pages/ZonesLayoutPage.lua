-- Tab 1: Six-Zone Slot Editor, Dual-Form Mode Switcher & Lulu/WA Visual Tuning.
local _, TigerHUD = ...
local Safe = TigerHUD.Safe
local DB = TigerHUD.DB
local ClassInfo = TigerHUD.ClassInfo
local Media = TigerHUD.Media
local Widgets = TigerHUD.Widgets

local selectedZoneKey = "zone3"
local selectedZoneSlot = 1
local spellPage = 1
local SPELL_ROWS_PER_PAGE = 8

local ZONE_META = {
    {key = "zone1", title = "1区 · 自身增益/触发", row = 1, col = 1},
    {key = "zone2", title = "2区 · 目标必备减益", row = 1, col = 2},
    {key = "zone3", title = "3区 · 核心循环技能", row = 2, col = 1},
    {key = "zone4", title = "4区 · 专精与爆发技", row = 2, col = 2},
    {key = "zone5", title = "5区 · 保命与应急技", row = 3, col = 1},
    {key = "zone6", title = "6区 · 控制/打断/嘲讽", row = 3, col = 2},
}

local function spellTexture(id)
    if not Safe.validID(id) then return nil end
    if C_Spell and type(C_Spell.GetSpellTexture) == "function" then
        local tex = Safe.call(C_Spell.GetSpellTexture, id)
        if type(tex) == "number" or type(tex) == "string" then return tex end
    end
    return select(2, ClassInfo.spellInfo(id))
end

function TigerHUD.mountZonesLayoutPage(parent)
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints(parent)

    local statusMsg = nil
    local render

    local function perform(fn, ...)
        if Safe.inCombat() then statusMsg = "战斗中无法修改布局或槽位"; render(); return false end
        local ok, success, reason = pcall(fn, ...)
        if not ok or success == false then
            statusMsg = Safe.text(reason, "操作失败")
            render()
            return false
        end
        statusMsg = (Safe.readable(reason) and type(reason) == "string" and reason ~= "") and Safe.text(reason) or nil
        render()
        return true
    end

    -- Top Mode Switcher Bar
    Widgets.Label(p, 4, 6, "HUD 形态：", "GameFontNormal")
    p.modeBtns = {}
    local modes = {
        {"fullBronze",  "完整铜金血球（原生推荐）", 174},
        {"monitorOnly", "极简纯监控（露露/WA风）", 174},
        {"off",         "关闭 HUD",               86},
    }
    local mx = 84
    for _, def in ipairs(modes) do
        local key, txt, w = def[1], def[2], def[3]
        local b = Widgets.Button(p, w, 24, txt, function() perform(DB.SetHUDMode, key) end)
        b:SetPoint("TOPLEFT", mx, -2)
        p.modeBtns[key] = b
        mx = mx + w + 8
    end

    p.statusLabel = Widgets.Label(p, 4, 30, "", "GameFontNormalSmall", 650)
    p.statusLabel:SetTextColor(1, 0.82, 0.35)

    -- Left Card: 6-Zone Visual Editor
    Widgets.Section(p, 0, 48, 396, 452)
    local left = CreateFrame("Frame", nil, p)
    left:SetPoint("TOPLEFT", 10, -56)
    left:SetSize(376, 436)

    p.specBadge = Widgets.Label(left, 0, 2, "当前专精：探测中...", "GameFontNormal", 210)
    local fillBtn = Widgets.Button(left, 158, 22, "按天赋一键填充(仅已学)", function()
        perform(TigerHUD.applySpecPresetToHUD)
    end)
    fillBtn:SetPoint("TOPRIGHT", 0, 0)

    -- 2x3 Zone Tabs
    p.zoneTabs = {}
    for _, meta in ipairs(ZONE_META) do
        local zk = meta.key
        local b = Widgets.Button(left, 184, 21, meta.title, function()
            selectedZoneKey = zk
            selectedZoneSlot = 1
            render()
        end)
        b:SetPoint("TOPLEFT", meta.col == 1 and 0 or 192, -(28 + (meta.row - 1) * 24))
        p.zoneTabs[zk] = b
    end

    p.zoneHint = Widgets.Label(left, 0, 104, "拖入技能或点击下方技能书添加（右键移除）", "GameFontHighlightSmall", 374)
    p.zoneHint:SetTextColor(0.76, 0.72, 0.62)

    p.slotBtns = {}
    for i = 1, 8 do
        local slotIndex = i
        local b = CreateFrame("Button", nil, left)
        b:SetSize(40, 40)
        b:SetPoint("TOPLEFT", (i - 1) * 47, -122)
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        local bg = b:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(); bg:SetColorTexture(0.08, 0.07, 0.06, 0.95)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetPoint("TOPLEFT", 3, -3); b.icon:SetPoint("BOTTOMRIGHT", -3, 3)
        b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        b.border = b:CreateTexture(nil, "OVERLAY")
        b.border:SetAllPoints(); b.border:SetTexture(Media.Bronze("SlotFrame"))
        b.empty = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        b.empty:SetPoint("CENTER"); b.empty:SetText("+")
        b.kindBadge = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        b.kindBadge:SetPoint("BOTTOMRIGHT", -2, 2)
        b.kindBadge:SetTextColor(1, 0.86, 0.28)
        b.kindBadge:SetText("")
        b:SetScript("OnReceiveDrag", function()
            if Safe.inCombat() then return end
            local ok, kind, _, _, id = pcall(GetCursorInfo)
            if ok and kind == "spell" and Safe.validID(id) then
                if type(ClearCursor) == "function" then pcall(ClearCursor) end
                perform(TigerHUD.setHUDZoneSlot, selectedZoneKey, slotIndex, id)
            end
        end)
        b:SetScript("OnClick", function(_, mouse)
            if Safe.inCombat() then statusMsg = "战斗中无法修改"; render(); return end
            if mouse == "RightButton" then
                perform(TigerHUD.setHUDZoneSlot, selectedZoneKey, slotIndex, nil)
                return
            end
            local ok, kind, _, _, id = pcall(GetCursorInfo)
            if ok and kind == "spell" and Safe.validID(id) then
                if type(ClearCursor) == "function" then pcall(ClearCursor) end
                perform(TigerHUD.setHUDZoneSlot, selectedZoneKey, slotIndex, id)
            else
                selectedZoneSlot = slotIndex
                render()
            end
        end)
        b:SetScript("OnEnter", function(self)
            if self.spellID and GameTooltip then
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                if type(GameTooltip.SetSpellByID) == "function" then GameTooltip:SetSpellByID(self.spellID) end
                GameTooltip:Show()
            end
        end)
        b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        p.slotBtns[i] = b
    end

    Widgets.Label(left, 0, 172, "点击下方已学技能填入当前区：", "GameFontHighlightSmall", 220)
    p.searchBox = Widgets.EditBox(left, 146, 20)
    p.searchBox:SetPoint("TOPRIGHT", -2, -168)
    p.searchBox:SetScript("OnTextChanged", function()
        spellPage = 1
        render()
    end)

    p.spellRows = {}
    for row = 1, SPELL_ROWS_PER_PAGE do
        local rb = CreateFrame("Button", nil, left)
        rb:SetSize(374, 24)
        rb:SetPoint("TOPLEFT", 0, -(196 + (row - 1) * 26))
        local rbg = rb:CreateTexture(nil, "BACKGROUND")
        rbg:SetAllPoints(); rbg:SetColorTexture(0.11, 0.09, 0.07, 0.78)
        local hl = rb:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(); hl:SetColorTexture(0.92, 0.72, 0.25, 0.22)
        rb.icon = rb:CreateTexture(nil, "ARTWORK")
        rb.icon:SetSize(20, 20); rb.icon:SetPoint("LEFT", 4, 0)
        rb.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        rb.nameText = rb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        rb.nameText:SetPoint("LEFT", rb.icon, "RIGHT", 6, 0)
        rb.idText = rb:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        rb.idText:SetPoint("RIGHT", -6, 0)
        rb:SetScript("OnClick", function(self)
            if self.spellID then
                perform(TigerHUD.setHUDZoneSlot, selectedZoneKey, selectedZoneSlot, self.spellID)
            end
        end)
        rb:Hide()
        p.spellRows[row] = rb
    end

    p.zone1KindBtn = Widgets.Button(left, 172, 22, "当前槽：常驻(补) ⇄ 触发", function()
        local btn = p.slotBtns[selectedZoneSlot]
        if btn and btn.spellID and type(TigerHUD.toggleBuffWatchKind) == "function" then
            perform(TigerHUD.toggleBuffWatchKind, btn.spellID)
        end
    end)
    p.zone1KindBtn:SetPoint("TOPLEFT", 0, -410)
    p.zone1KindBtn:Hide()

    p.prevPageBtn = Widgets.Button(left, 56, 22, "< 上页", function()
        if spellPage > 1 then spellPage = spellPage - 1; render() end
    end)
    p.prevPageBtn:SetPoint("TOPRIGHT", -114, -410)
    p.pageLabel = left:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    p.pageLabel:SetPoint("TOPRIGHT", -58, -414)
    p.pageLabel:SetWidth(52)
    p.pageLabel:SetJustifyH("CENTER")
    p.pageLabel:SetText("1/1")
    p.nextPageBtn = Widgets.Button(left, 56, 22, "下页 >", function()
        spellPage = spellPage + 1
        render()
    end)
    p.nextPageBtn:SetPoint("TOPRIGHT", 0, -410)

    -- Right Card: Visual Scale, Lulu/WA Width, Visibility & Interaction
    Widgets.Section(p, 404, 48, 266, 452)
    local right = CreateFrame("Frame", nil, p)
    right:SetPoint("TOPLEFT", 414, -56)
    right:SetSize(246, 436)

    Widgets.Label(right, 0, 2, "视觉形态与交互调校", "GameFontNormal")

    -- Scale Slider (70%..140%)
    p.scaleLabel = Widgets.Label(right, 0, 26, "整体缩放：100%", "GameFontHighlightSmall", 240)
    p.scaleSlider = Widgets.Slider(right, 236, 70, 140, 5)
    p.scaleSlider:SetPoint("TOPLEFT", 2, -44)
    p.scaleSlider:SetScript("OnValueChanged", function(_, val)
        local pct = math.floor(val + 0.5)
        p.scaleLabel:SetText("整体缩放：" .. pct .. "%")
        if p.syncing then return end
        DB.Set("hud", "scale", pct / 100)
    end)

    -- Monitor Width Slider (320..440px)
    p.widthLabel = Widgets.Label(right, 0, 72, "极简模式列宽（露露/WA）：376px", "GameFontHighlightSmall", 240)
    p.widthSlider = Widgets.Slider(right, 236, 320, 440, 8)
    p.widthSlider:SetPoint("TOPLEFT", 2, -90)
    p.widthSlider:SetScript("OnValueChanged", function(_, val)
        local px = math.floor(val + 0.5)
        p.widthLabel:SetText("极简模式列宽（露露/WA）：" .. px .. "px")
        if p.syncing then return end
        DB.Set("hud", "monitorWidth", px)
    end)

    -- Visibility Mode
    Widgets.Label(right, 0, 120, "显示策略：", "GameFontHighlightSmall")
    p.visBtns = {}
    for idx, def in ipairs({{"always", "始终"}, {"fade", "脱战渐隐"}, {"combatOrTarget", "仅战/目标"}}) do
        local val, txt = def[1], def[2]
        local b = Widgets.Button(right, 78, 22, txt, function()
            DB.Set("hud", "visibilityMode", val)
            if type(TigerHUD.refreshHUDVisibility) == "function" then TigerHUD.refreshHUDVisibility() end
            render()
        end)
        b:SetPoint("TOPLEFT", (idx - 1) * 82, -138)
        p.visBtns[val] = b
    end

    p.oocLabel = Widgets.Label(right, 0, 168, "脱战渐隐透明度：35%", "GameFontHighlightSmall", 240)
    p.oocSlider = Widgets.Slider(right, 236, 0, 100, 5)
    p.oocSlider:SetPoint("TOPLEFT", 2, -186)
    p.oocSlider:SetScript("OnValueChanged", function(_, val)
        local pct = math.floor(val + 0.5)
        p.oocLabel:SetText("脱战渐隐透明度：" .. pct .. "%")
        if p.syncing then return end
        DB.Set("hud", "oocAlpha", pct / 100)
        if type(TigerHUD.refreshHUDVisibility) == "function" then TigerHUD.refreshHUDVisibility() end
    end)

    -- Zone Alignment (for Zone 1/2 and Full Bronze 3-6)
    Widgets.Label(right, 0, 214, "增益/减益与完整区对齐：", "GameFontHighlightSmall")
    p.alignBtns = {}
    for idx, def in ipairs({{"towardCenter", "靠中心"}, {"outward", "靠外侧"}, {"center", "居中"}}) do
        local val, txt = def[1], def[2]
        local b = Widgets.Button(right, 78, 20, txt, function()
            DB.Set("hud", "zoneAlign", val)
            render()
        end)
        b:SetPoint("TOPLEFT", (idx - 1) * 82, -232)
        p.alignBtns[val] = b
    end

    -- Checkboxes
    p.clickThroughCheck = Widgets.CheckBox(right, 0, 260, "鼠标穿透（纯监控防误触）", function(self)
        DB.Set("hud", "clickThrough", self:GetChecked() == true)
    end)
    p.zone2Check = Widgets.CheckBox(right, 0, 288, "启用 2区目标减益监控", function(self)
        DB.Set("hud", "zone2Enabled", self:GetChecked() == true)
        if type(TigerHUD.refreshTargetDebuffZone) == "function" then TigerHUD.refreshTargetDebuffZone() end
    end)
    p.monResCheck = Widgets.CheckBox(right, 0, 316, "极简模式显示紧凑资源条", function(self)
        DB.Set("hud", "monitorShowResource", self:GetChecked() == true)
    end)
    p.monSwingCheck = Widgets.CheckBox(right, 0, 344, "极简模式显示双轨平砍条", function(self)
        DB.Set("hud", "monitorShowSwingBar", self:GetChecked() == true)
    end)
    p.castCheck = Widgets.CheckBox(right, 0, 372, "完整形态显示自绘施法条", function(self)
        DB.Set("hud", "showCastbars", self:GetChecked() == true)
    end)
    p.extrasCheck = Widgets.CheckBox(right, 0, 400, "完整形态显示 ToT 与目标光环", function(self)
        DB.Set("hud", "showTargetExtras", self:GetChecked() == true)
    end)

    render = function()
        p.syncing = true
        local mode = DB.GetHUDMode()
        for k, b in pairs(p.modeBtns) do Widgets.SetButtonActive(b, k == mode) end
        p.statusLabel:SetText(statusMsg or "")

        local zInfo = type(TigerHUD.getHUDZones) == "function" and TigerHUD.getHUDZones() or {zones = {}}
        p.specBadge:SetText("当前专精：" .. tostring(zInfo.specLabel or "检测中"))
        for k, b in pairs(p.zoneTabs) do Widgets.SetButtonActive(b, k == selectedZoneKey) end

        local list = (zInfo.zones and zInfo.zones[selectedZoneKey]) or {}
        for i = 1, 8 do
            local btn = p.slotBtns[i]
            local id = list[i]
            btn.spellID = id
            if id then
                btn.icon:SetTexture(spellTexture(id) or "Interface\\Icons\\INV_Misc_QuestionMark")
                btn.icon:Show()
                btn.empty:Hide()
                if selectedZoneKey == "zone1" and type(TigerHUD.getBuffWatchKind) == "function"
                    and TigerHUD.getBuffWatchKind(id) == "proc" then
                    btn.kindBadge:SetText("触")
                else
                    btn.kindBadge:SetText("")
                end
            else
                btn.icon:Hide()
                btn.empty:Show()
                btn.kindBadge:SetText("")
            end
            if i == selectedZoneSlot then
                btn.border:SetVertexColor(1, 0.85, 0.25, 1)
            else
                btn.border:SetVertexColor(0.75, 0.65, 0.45, 0.9)
            end
        end

        local selID = list[selectedZoneSlot]
        if selectedZoneKey == "zone1" and selID and type(TigerHUD.getBuffWatchKind) == "function" then
            local k = TigerHUD.getBuffWatchKind(selID)
            p.zone1KindBtn.caption:SetText(k == "proc" and "当前槽：触发弹窗 ⇄ 常驻" or "当前槽：常驻(补) ⇄ 触发")
            p.zone1KindBtn:Show()
        else
            p.zone1KindBtn:Hide()
        end

        -- Spellbook search rows with pagination
        local query = Safe.text(p.searchBox:GetText()):lower()
        local book = ClassInfo.scanSpellBook(false) or {}
        local filtered = {}
        for _, entry in ipairs(book) do
            if query == "" or entry.name:lower():find(query, 1, true) or tostring(entry.id):find(query, 1, true) then
                filtered[#filtered + 1] = entry
            end
        end
        local totalPages = math.max(1, math.ceil(#filtered / SPELL_ROWS_PER_PAGE))
        if spellPage > totalPages then spellPage = totalPages end
        if spellPage < 1 then spellPage = 1 end
        local startIdx = (spellPage - 1) * SPELL_ROWS_PER_PAGE
        local shown = 0
        for row = 1, SPELL_ROWS_PER_PAGE do
            local entry = filtered[startIdx + row]
            local rb = p.spellRows[row]
            if entry then
                shown = shown + 1
                rb.spellID = entry.id
                rb.icon:SetTexture(entry.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
                rb.nameText:SetText(entry.name)
                rb.idText:SetText("#" .. tostring(entry.id))
                rb:Show()
            else
                rb:Hide()
            end
        end
        p.pageLabel:SetText(string.format("%d/%d", spellPage, totalPages))
        p.prevPageBtn:SetShown(totalPages > 1)
        p.nextPageBtn:SetShown(totalPages > 1)
        p.pageLabel:SetShown(totalPages > 1)

        -- Sliders & toggles
        local sc = math.floor((DB.Get("hud", "scale", 1.0) or 1.0) * 100 + 0.5)
        p.scaleSlider:SetValue(sc)
        p.scaleLabel:SetText("整体缩放：" .. sc .. "%")

        local mw = DB.Get("hud", "monitorWidth", 376) or 376
        p.widthSlider:SetValue(mw)
        p.widthLabel:SetText("极简模式列宽（露露/WA）：" .. mw .. "px")

        local vis = DB.Get("hud", "visibilityMode", "always")
        for k, b in pairs(p.visBtns) do Widgets.SetButtonActive(b, k == vis) end

        local oa = math.floor((DB.Get("hud", "oocAlpha", 0.35) or 0.35) * 100 + 0.5)
        p.oocSlider:SetValue(oa)
        p.oocLabel:SetText("脱战渐隐透明度：" .. oa .. "%")

        local al = DB.Get("hud", "zoneAlign", "towardCenter")
        for k, b in pairs(p.alignBtns) do Widgets.SetButtonActive(b, k == al) end

        p.clickThroughCheck:SetChecked(DB.Get("hud", "clickThrough", false) == true)
        p.zone2Check:SetChecked(DB.Get("hud", "zone2Enabled", true) == true)
        p.monResCheck:SetChecked(DB.Get("hud", "monitorShowResource", true) ~= false)
        p.monSwingCheck:SetChecked(DB.Get("hud", "monitorShowSwingBar", true) ~= false)
        p.castCheck:SetChecked(DB.Get("hud", "showCastbars", true) ~= false)
        p.extrasCheck:SetChecked(DB.Get("hud", "showTargetExtras", true) ~= false)
        p.syncing = false
    end

    p.refresh = render
    render()
    return p
end
