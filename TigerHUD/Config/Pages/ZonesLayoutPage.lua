-- Module 0: 显示模式 (mountModePage)
-- Module 1: 技能栏位 (mountZonesLayoutPage)
-- Module 2: 界面外观 (mountAppearancePage)
local _, TigerHUD = ...
local Safe = TigerHUD.Safe
local DB = TigerHUD.DB
local ClassInfo = TigerHUD.ClassInfo
local Theme = TigerHUD.Theme
local ConflictGuard = TigerHUD.ConflictGuard
local LayoutEdit = TigerHUD.LayoutEdit
local Widgets = TigerHUD.Widgets
local Shell = TigerHUD.Shell

local selectedZoneKey = "zone3"
local selectedZoneSlot = 1
local spellPage = 1
local SPELL_ROWS_PER_PAGE = 12

local ZONE_META = {
    {key = "zone1", title = "自身增益", row = 1, col = 1},
    {key = "zone2", title = "目标减益", row = 1, col = 2},
    {key = "zone3", title = "核心循环", row = 2, col = 1},
    {key = "zone4", title = "专精爆发", row = 2, col = 2},
    {key = "zone5", title = "保命应急", row = 3, col = 1},
    {key = "zone6", title = "控制打断", row = 3, col = 2},
}

-- Common party/raid buffs from other classes that players may want to manually add to Zone 1.
local COMMON_EXTERNAL_BUFF_IDS = {
    10060, -- 能量灌注
    1022,  -- 保护祝福
    1044,  -- 自由祝福
    1038,  -- 拯救祝福
    6940,  -- 牺牲祝福
    29166, -- 激活
    17,    -- 真言术：盾
    139,   -- 恢复
    774,   -- 回春术
    8936,  -- 愈合
    6673,  -- 战斗怒吼
    1243,  -- 真言术：韧
    14752, -- 神圣之灵
    6346,  -- 防护恐惧结界
    1126,  -- 野性印记
    467,   -- 荆棘术
    1459,  -- 奥术智慧
    20217, -- 王者祝福
    19740, -- 力量祝福
    19742, -- 智慧祝福
    20911, -- 庇护祝福
    20707, -- 灵魂石复活
}

local function getCursorSpellID()
    if type(TigerHUD.resolveCursorSpell) == "function" then
        return TigerHUD.resolveCursorSpell()
    end
    if type(GetCursorInfo) ~= "function" then return nil end
    local ok, kind, a, _, c = pcall(GetCursorInfo)
    if not ok or not Safe.readable(kind) then return nil end
    if kind == "spell" and Safe.validID(c) then return c end
    if kind == "macro" and Safe.finite(a) and type(GetMacroSpell) == "function" then
        local mOk, sid = pcall(GetMacroSpell, a)
        if mOk and Safe.validID(sid) then return sid end
    end
    return nil
end

local function spellTexture(id)
    if not Safe.validID(id) then return nil end
    if C_Spell and type(C_Spell.GetSpellTexture) == "function" then
        local tex = Safe.call(C_Spell.GetSpellTexture, id)
        if type(tex) == "number" or type(tex) == "string" then return tex end
    end
    return select(2, ClassInfo.spellInfo(id))
end

local MODE_CARDS = {
    {
        id   = "fullBronze",
        name = "完整界面",
        icon = "Interface\\Icons\\Ability_Warrior_DefensiveStance",
        desc = "玩家 / 目标双血条、中央资源球、施法条、技能栏，可替代默认头像。",
    },
    {
        id   = "monitorOnly",
        name = "极简监控",
        icon = "Interface\\Icons\\Spell_Holy_MindVision",
        desc = "紧凑 WA 风格，仅保留资源条、平砍条、技能监控，适合搭配 ElvUI / NDui。",
    },
    {
        id   = "rotationOnly",
        name = "仅技能提示",
        icon = "Interface\\Icons\\INV_Sword_04",
        desc = "隐藏整个 HUD，只在屏幕上悬浮提示下一个推荐施放的技能（可自由拖动）。",
    },
    {
        id   = "off",
        name = "关闭",
        icon = "Interface\\Icons\\Spell_Shadow_SacrificialShield",
        desc = "完全隐藏全部 TigerHUD 框体，恢复暴雪原生界面。",
    },
}

-- =========================================================================
-- Page 0: 显示模式
-- =========================================================================
function TigerHUD.mountModePage(parent)
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints(parent)

    local render, renderSpellList

    local function advanceToNextEmptySlot()
        local zInfo = type(TigerHUD.getHUDZones) == "function" and TigerHUD.getHUDZones() or {zones = {}}
        local list = (zInfo.zones and zInfo.zones[selectedZoneKey]) or {}
        for offset = 1, 8 do
            local idx = ((selectedZoneSlot - 1 + offset) % 8) + 1
            if not list[idx] then
                selectedZoneSlot = idx
                return
            end
        end
        selectedZoneSlot = (selectedZoneSlot % 8) + 1
    end

    local function applyMode(mode)
        local ok, reason = DB.SetHUDMode(mode)
        if Shell then
            Shell.SetStatus((ok == false and reason) and reason or nil)
            Shell.RefreshActivePage()
        end
        render()
        return ok ~= false
    end

    -- Left Card (344 x 477): Visual 4-Mode Selector
    local _, left = Widgets.Card(p, 0, 0, 344, 477, "选择显示模式")

    p.modeCards = {}
    for idx, spec in ipairs(MODE_CARDS) do
        local mID = spec.id
        local c = CreateFrame("Button", nil, left)
        c:SetSize(320, 96)
        c:SetPoint("TOPLEFT", 0, -((idx - 1) * 106))
        c.bg = c:CreateTexture(nil, "BACKGROUND")
        c.bg:SetAllPoints()
        c.bar = c:CreateTexture(nil, "BORDER")
        c.bar:SetPoint("TOPLEFT", 0, -1); c.bar:SetPoint("BOTTOMLEFT", 0, 1); c.bar:SetWidth(3)
        c.bar:Hide()
        local hl = c:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(); hl:SetColorTexture(1, 0.85, 0.35, 0.10)

        local icFrame = CreateFrame("Frame", nil, c)
        icFrame:SetSize(34, 34)
        icFrame:SetPoint("TOPLEFT", 12, -14)
        icFrame:EnableMouse(false)
        Widgets.AddBorder(icFrame, 0.62, 0.47, 0.22, 0.55, 1)
        local ic = icFrame:CreateTexture(nil, "ARTWORK")
        ic:SetPoint("TOPLEFT", 1, -1); ic:SetPoint("BOTTOMRIGHT", -1, 1)
        ic:SetTexture(spec.icon); ic:SetTexCoord(0.08, 0.92, 0.08, 0.92)

        c.title = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        c.title:SetPoint("TOPLEFT", icFrame, "TOPRIGHT", 10, -1)
        c.title:SetText(spec.name)

        c.activeTag = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        c.activeTag:SetPoint("TOPRIGHT", -12, -15)
        c.activeTag:SetText("当前使用")
        c.activeTag:Hide()

        c.desc = c:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        c.desc:SetPoint("TOPLEFT", icFrame, "TOPRIGHT", 10, -21)
        c.desc:SetWidth(248)
        c.desc:SetJustifyH("LEFT")
        if type(c.desc.SetWordWrap) == "function" then c.desc:SetWordWrap(true) end
        c.desc:SetText(spec.desc)

        c:SetScript("OnClick", function() applyMode(mID) end)
        p.modeCards[mID] = c
    end

    -- Right Card (334 x 477): Quick Presets & Environment
    local _, right = Widgets.Card(p, 356, 0, 334, 477, "快捷场景预设")

    local function makePresetCard(y, title, sub, onClick)
        local b = CreateFrame("Button", nil, right)
        b:SetSize(310, 52)
        b:SetPoint("TOPLEFT", 0, -y)
        b.bg = b:CreateTexture(nil, "BACKGROUND")
        b.bg:SetAllPoints()
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(); hl:SetColorTexture(1, 0.85, 0.35, 0.12)
        b.title = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        b.title:SetPoint("TOPLEFT", 12, -10)
        b.title:SetText(title)
        b.sub = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        b.sub:SetPoint("TOPLEFT", 12, -29)
        b.sub:SetWidth(286)
        b.sub:SetJustifyH("LEFT")
        if type(b.sub.SetWordWrap) == "function" then b.sub:SetWordWrap(false) end
        b.sub:SetText(sub)
        b:SetScript("OnClick", onClick)
        return b
    end

    p.presetFull = makePresetCard(0, "标准完整战斗界面", "显示血条、资源球、全部 6 组技能栏", function()
        if applyMode("fullBronze") then
            if type(TigerHUD.setAllZonesEnabled) == "function" then TigerHUD.setAllZonesEnabled(true) end
            if Shell then Shell.SetStatus("已应用：标准完整战斗界面") end
            render()
        end
    end)

    p.presetVitalsOnly = makePresetCard(62, "仅留血条 / 资源球", "关闭 6 组技能栏，清爽显示玩家目标血条及资源球", function()
        if applyMode("fullBronze") then
            if type(TigerHUD.setAllZonesEnabled) == "function" then TigerHUD.setAllZonesEnabled(false) end
            if Shell then Shell.SetStatus("已应用：仅留血条 / 资源球") end
            render()
        end
    end)

    p.presetPromptOnly = makePresetCard(124, "纯悬浮下一技能提示", "关闭全部 HUD 框体，仅留可拖动的下一技能提示", function()
        if applyMode("rotationOnly") then
            if Shell then Shell.SetStatus("已应用：仅技能提示模式") end
            render()
        end
    end)

    Widgets.SubHeader(right, 0, 200, 310, "当前运行环境")

    local envBox = CreateFrame("Frame", nil, right)
    envBox:SetPoint("TOPLEFT", 0, -226)
    envBox:SetSize(310, 92)
    local ebg = envBox:CreateTexture(nil, "BACKGROUND")
    ebg:SetAllPoints(); ebg:SetColorTexture(0.05, 0.045, 0.04, 0.88)
    Widgets.AddBorder(envBox, 0.62, 0.47, 0.22, 0.28, 1)

    local function makeEnvRow(y, kText)
        local k = envBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        k:SetPoint("TOPLEFT", 12, -y); k:SetText(kText)
        local v = envBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        v:SetPoint("TOPRIGHT", -12, -y); v:SetWidth(190); v:SetJustifyH("RIGHT")
        if type(v.SetWordWrap) == "function" then v:SetWordWrap(false) end
        return v
    end
    p.envUIVal = makeEnvRow(14, "界面环境")
    p.envProfVal = makeEnvRow(40, "当前方案")
    p.envZonesVal = makeEnvRow(66, "已开启分组")

    p.layoutActionBtn = Widgets.Button(right, 310, 28, "进入位置编辑（拖动框体 / 悬浮技能）", function()
        if LayoutEdit then
            local ok, reason = LayoutEdit.Toggle()
            if ok == false and reason and Shell then Shell.SetStatus(reason) end
        end
        render()
    end, "primary")
    p.layoutActionBtn:SetPoint("TOPLEFT", 0, -334)

    renderSpellList = function()
        local query = Safe.text(p.searchBox:GetText()):lower():match("^%s*(.-)%s*$") or ""
        local book = ClassInfo.scanSpellBook(false) or {}
        local filtered = {}
        local seenIDs, seenNames = {}, {}

        if selectedZoneKey == "zone1" and query:match("^%d+$") then
            local typedID = tonumber(query)
            if Safe.validID(typedID) then
                local nm, ic = ClassInfo.spellInfo(typedID)
                if type(nm) == "string" and nm ~= "" then
                    local learned = not (TigerHUD.TalentSpecs and type(TigerHUD.TalentSpecs.IsSpellIDLearned) == "function")
                        or TigerHUD.TalentSpecs.IsSpellIDLearned(typedID)
                    filtered[#filtered + 1] = {id = typedID, name = nm, icon = ic, external = not learned}
                    seenIDs[typedID] = true
                    seenNames[nm] = true
                end
            end
        end

        for i = 1, #book do
            local entry = book[i]
            local nl = entry.nameLower or (entry.name and entry.name:lower()) or ""
            local ids = entry.idStr or tostring(entry.id)
            if not seenIDs[entry.id] and (query == "" or nl:find(query, 1, true) or ids:find(query, 1, true)) then
                filtered[#filtered + 1] = entry
                seenIDs[entry.id] = true
                if entry.name then seenNames[entry.name] = true end
            end
        end

        if selectedZoneKey == "zone1" then
            for _, extID in ipairs(COMMON_EXTERNAL_BUFF_IDS) do
                if not seenIDs[extID] then
                    local nm, ic = ClassInfo.spellInfo(extID)
                    if type(nm) == "string" and nm ~= "" and not seenNames[nm] then
                        if query == "" or nm:lower():find(query, 1, true) or tostring(extID):find(query, 1, true) then
                            filtered[#filtered + 1] = {id = extID, name = nm, icon = ic, external = true}
                            seenIDs[extID] = true
                            seenNames[nm] = true
                        end
                    end
                end
            end
        end

        local totalPages = math.max(1, math.ceil(#filtered / SPELL_ROWS_PER_PAGE))
        if spellPage > totalPages then spellPage = totalPages end
        if spellPage < 1 then spellPage = 1 end
        local startIdx = (spellPage - 1) * SPELL_ROWS_PER_PAGE
        for row = 1, SPELL_ROWS_PER_PAGE do
            local entry = filtered[startIdx + row]
            local rb = p.spellRows[row]
            if entry then
                rb.spellID = entry.id
                Safe.setTexture(rb.icon, entry.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
                Safe.setText(rb.nameText, entry.external and ("|cff88c4ff[他人]|r " .. entry.name) or entry.name)
                Safe.setText(rb.idText, "#" .. (entry.idStr or tostring(entry.id)))
                Safe.setShown(rb, true)
            else
                Safe.setShown(rb, false)
            end
        end
        Safe.setText(p.pageLabel, string.format("%d/%d", spellPage, totalPages))
        Safe.setShown(p.prevPageBtn, totalPages > 1)
        Safe.setShown(p.nextPageBtn, totalPages > 1)
        Safe.setShown(p.pageLabel, totalPages > 1)
    end

    render = function()
        local t = Theme.Get()
        local curMode = DB.GetHUDMode()
        for mID, c in pairs(p.modeCards) do
            local on = (mID == curMode)
            if on then
                c.bg:SetColorTexture(unpack(t.BTN_ACTIVE))
                c.bar:SetColorTexture(unpack(t.ACCENT_GOLD))
                c.bar:Show()
                Widgets.AddBorder(c, t.ACCENT_GOLD[1], t.ACCENT_GOLD[2], t.ACCENT_GOLD[3], 0.92, 1)
                c.title:SetTextColor(unpack(t.ACCENT_GOLD))
                c.activeTag:SetTextColor(unpack(t.ACCENT_GOLD))
                c.activeTag:Show()
            else
                c.bg:SetColorTexture(t.BTN_BG[1], t.BTN_BG[2], t.BTN_BG[3], 0.78)
                c.bar:Hide()
                Widgets.AddBorder(c, t.BORDER_GOLD[1], t.BORDER_GOLD[2], t.BORDER_GOLD[3], 0.30, 1)
                c.title:SetTextColor(unpack(t.TEXT_NORMAL))
                c.activeTag:Hide()
            end
        end

        for _, b in ipairs({p.presetFull, p.presetVitalsOnly, p.presetPromptOnly}) do
            b.bg:SetColorTexture(t.BTN_BG[1], t.BTN_BG[2], t.BTN_BG[3], 0.85)
            Widgets.AddBorder(b, t.BORDER_GOLD[1], t.BORDER_GOLD[2], t.BORDER_GOLD[3], 0.38, 1)
            b.title:SetTextColor(unpack(t.TEXT_NORMAL))
        end

        local scan = ConflictGuard and ConflictGuard.Scan() or {unitFrameAddons = {}}
        if scan.unitFrameAddons and #scan.unitFrameAddons > 0 then
            p.envUIVal:SetText("已适配 " .. scan.unitFrameAddons[1])
            p.envUIVal:SetTextColor(0.55, 0.88, 0.65)
        else
            p.envUIVal:SetText("暴雪原生界面")
            p.envUIVal:SetTextColor(unpack(t.TEXT_NORMAL))
        end
        p.envProfVal:SetText(DB.GetActiveProfileName())

        local enabledCount = 0
        for i = 1, 6 do
            if DB.Get("hud", "zone" .. i .. "Enabled", true) ~= false then
                enabledCount = enabledCount + 1
            end
        end
        p.envZonesVal:SetText(tostring(enabledCount) .. " / 6 组")
        if p.layoutActionBtn and LayoutEdit then
            p.layoutActionBtn.caption:SetText(LayoutEdit.IsEditing() and "完成并锁定位置" or "进入位置编辑（拖动框体 / 悬浮技能）")
        end
    end

    p.refresh = render
    render()
    return p
end

-- =========================================================================
-- Page 1: 技能栏位
-- =========================================================================
function TigerHUD.mountZonesLayoutPage(parent)
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints(parent)

    local render, renderSpellList

    local function advanceToNextEmptySlot()
        local zInfo = type(TigerHUD.getHUDZones) == "function" and TigerHUD.getHUDZones() or {zones = {}}
        local list = (zInfo.zones and zInfo.zones[selectedZoneKey]) or {}
        for offset = 1, 8 do
            local idx = ((selectedZoneSlot - 1 + offset) % 8) + 1
            if not list[idx] then
                selectedZoneSlot = idx
                return
            end
        end
        selectedZoneSlot = (selectedZoneSlot % 8) + 1
    end

    local function perform(fn, ...)
        if Safe.inCombat() then
            if Shell then Shell.SetStatus("战斗中无法修改槽位") end
            return false
        end
        local ok, success, reason = pcall(fn, ...)
        if not ok or success == false then
            if Shell then Shell.SetStatus(Safe.text(reason, "操作失败")) end
            render()
            return false
        end
        if Shell then
            Shell.SetStatus((Safe.readable(reason) and type(reason) == "string" and reason ~= "") and reason or nil)
        end
        render()
        return true
    end

    -- Left Card (344 x 477): Skill Group Selector & 8-Slot Editor
    local leftCard, left = Widgets.Card(p, 0, 0, 344, 477, "技能分组")

    -- Lightweight internal drag-and-drop ghost (zero idle OnUpdate, OOC only)
    local dragState = nil
    local dragGhost = CreateFrame("Frame", nil, UIParent)
    dragGhost:SetSize(36, 36)
    dragGhost:SetFrameStrata("TOOLTIP")
    dragGhost:EnableMouse(false)
    local gbg = dragGhost:CreateTexture(nil, "BACKGROUND")
    gbg:SetAllPoints(); gbg:SetColorTexture(0.05, 0.04, 0.03, 0.94)
    Widgets.AddBorder(dragGhost, 1.0, 0.84, 0.28, 0.96, 1)
    dragGhost.icon = dragGhost:CreateTexture(nil, "ARTWORK")
    dragGhost.icon:SetPoint("TOPLEFT", 2, -2); dragGhost.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    dragGhost.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    dragGhost.hint = dragGhost:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    dragGhost.hint:SetPoint("TOP", dragGhost, "BOTTOM", 0, -3)
    dragGhost.hint:SetShadowColor(0, 0, 0, 1); dragGhost.hint:SetShadowOffset(1, -1)
    dragGhost.hint:SetTextColor(1.0, 0.88, 0.42)
    dragGhost:Hide()

    local function clearDropHighlights()
        for i = 1, 8 do
            local sb = p.slotBtns and p.slotBtns[i]
            if sb and sb.dropHL then sb.dropHL:Hide() end
        end
        for _, meta in ipairs(ZONE_META) do
            local tb = p.zoneTabs and p.zoneTabs[meta.key]
            if tb and tb.dropHL then tb.dropHL:Hide() end
        end
    end

    local function cancelConfigDrag()
        if dragState and dragState.btn and dragState.btn.icon then
            dragState.btn.icon:SetAlpha(1)
        end
        dragState = nil
        clearDropHighlights()
        dragGhost:SetScript("OnUpdate", nil)
        dragGhost:Hide()
    end

    local function updateDragGhostFrame(self)
        if Safe.inCombat() or not dragState or not p:IsShown() then
            cancelConfigDrag()
            return
        end
        if type(GetCursorPosition) == "function" then
            local cx, cy = Safe.call2(GetCursorPosition)
            local sc = UIParent and Safe.call(UIParent.GetEffectiveScale, UIParent) or 1
            if not Safe.finite(sc) or sc <= 0 then sc = 1 end
            if Safe.finite(cx) and Safe.finite(cy) then
                self:ClearAllPoints()
                self:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx / sc, cy / sc)
            end
        end
        clearDropHighlights()
        local hintText = dragState.spellName or ""
        for i = 1, 8 do
            local sb = p.slotBtns[i]
            if sb and sb:IsMouseOver() then
                if sb.dropHL then sb.dropHL:Show() end
                if dragState.kind == "slot" then
                    hintText = (i == dragState.index) and hintText or ("换位至槽位 " .. i)
                else
                    hintText = "放入槽位 " .. i
                end
                self.hint:SetText(hintText)
                return
            end
        end
        for _, meta in ipairs(ZONE_META) do
            local tb = p.zoneTabs[meta.key]
            if tb and tb:IsMouseOver() then
                if tb.dropHL then tb.dropHL:Show() end
                if dragState.kind == "slot" then
                    hintText = (meta.key == dragState.zone) and hintText or ("移至「" .. meta.title .. "」")
                else
                    hintText = "加入「" .. meta.title .. "」"
                end
                self.hint:SetText(hintText)
                return
            end
        end
        if dragState.kind == "slot" and not leftCard:IsMouseOver() then
            hintText = "松手清空槽位"
        end
        self.hint:SetText(hintText)
    end

    local function startConfigDrag(kind, spellID, zoneKey, slotIndex, srcBtn)
        if Safe.inCombat() or not Safe.validID(spellID) then return end
        cancelConfigDrag()
        if srcBtn then Safe.hideTooltipIfOwned(srcBtn) end
        local nm = select(1, ClassInfo.spellInfo(spellID)) or ("#" .. tostring(spellID))
        dragState = {
            kind = kind,
            spellID = spellID,
            spellName = nm,
            zone = zoneKey,
            index = slotIndex,
            btn = srcBtn,
        }
        if srcBtn and srcBtn.icon then srcBtn.icon:SetAlpha(0.35) end
        dragGhost.icon:SetTexture(spellTexture(spellID) or "Interface\\Icons\\INV_Misc_QuestionMark")
        dragGhost.hint:SetText(nm)
        dragGhost:Show()
        updateDragGhostFrame(dragGhost)
        dragGhost:SetScript("OnUpdate", updateDragGhostFrame)
    end

    local function finishConfigDrag()
        local state = dragState
        cancelConfigDrag()
        if not state or Safe.inCombat() then return end

        for i = 1, 8 do
            local sb = p.slotBtns[i]
            if sb and sb:IsMouseOver() then
                if state.kind == "slot" then
                    if i ~= state.index then
                        selectedZoneSlot = i
                        perform(TigerHUD.swapHUDZoneSlots, state.zone, state.index, i)
                    end
                else
                    selectedZoneSlot = i
                    perform(TigerHUD.setHUDZoneSlot, selectedZoneKey, i, state.spellID)
                end
                return
            end
        end

        for _, meta in ipairs(ZONE_META) do
            local zk = meta.key
            local tb = p.zoneTabs[zk]
            if tb and tb:IsMouseOver() then
                if state.kind == "slot" then
                    if zk ~= state.zone then
                        perform(TigerHUD.moveHUDZoneSlot, state.zone, state.index, zk, nil)
                    end
                else
                    local zInfo = type(TigerHUD.getHUDZones) == "function" and TigerHUD.getHUDZones() or {zones = {}}
                    local targetList = (zInfo.zones and zInfo.zones[zk]) or {}
                    for _, existing in ipairs(targetList) do
                        if existing == state.spellID then
                            if Shell then Shell.SetStatus("「" .. state.spellName .. "」已在「" .. meta.title .. "」中") end
                            return
                        end
                    end
                    if #targetList >= 8 then
                        if Shell then Shell.SetStatus("「" .. meta.title .. "」已满（最多 8 个）") end
                        return
                    end
                    if perform(TigerHUD.setHUDZoneSlot, zk, #targetList + 1, state.spellID) and Shell then
                        Shell.SetStatus(string.format("已将「%s」加入「%s」", state.spellName, meta.title))
                    end
                end
                return
            end
        end

        if state.kind == "slot" and not leftCard:IsMouseOver() then
            perform(TigerHUD.setHUDZoneSlot, state.zone, state.index, nil)
        end
    end

    p:HookScript("OnHide", cancelConfigDrag)
    if Events and type(Events.RegisterEvent) == "function" then
        Events.RegisterEvent("ZonesLayoutDrag", "PLAYER_REGEN_DISABLED", cancelConfigDrag)
    end

    local fillBtn = Widgets.Button(leftCard, 86, 20, "按专精填充", function()
        perform(TigerHUD.applySpecPresetToHUD)
    end, "primary")
    fillBtn:SetPoint("TOPRIGHT", leftCard, "TOPRIGHT", -10, -5)

    p.specBadge = leftCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    p.specBadge:SetPoint("RIGHT", fillBtn, "LEFT", -10, 0)
    p.specBadge:SetWidth(138)
    p.specBadge:SetJustifyH("RIGHT")
    if type(p.specBadge.SetWordWrap) == "function" then p.specBadge:SetWordWrap(false) end
    p.specBadge:SetTextColor(unpack(Theme.TEXT_MUTED))

    -- 2x3 Zone Selector Grid (320px wide)
    p.zoneTabs = {}
    for _, meta in ipairs(ZONE_META) do
        local zk = meta.key
        local b = Widgets.Button(left, 156, 26, meta.title, function()
            selectedZoneKey = zk
            selectedZoneSlot = 1
            render()
        end)
        b:SetPoint("TOPLEFT", meta.col == 1 and 0 or 164, -((meta.row - 1) * 32))
        b.dropHL = b:CreateTexture(nil, "OVERLAY")
        b.dropHL:SetAllPoints()
        b.dropHL:SetColorTexture(1.0, 0.86, 0.28, 0.28)
        b.dropHL:Hide()
        p.zoneTabs[zk] = b
    end

    Widgets.SubHeader(left, 0, 108, 320, "槽位编辑（拖动换位 · 右键清）")

    p.zoneEnableToggle = Widgets.Toggle(left, 212, 104, 108, "启用该分组", function(self)
        if Safe.inCombat() then
            if Shell then Shell.SetStatus("战斗中无法开关分组") end
            render()
            return
        end
        local on = self:GetChecked() == true
        if type(TigerHUD.setZoneEnabled) == "function" then
            TigerHUD.setZoneEnabled(selectedZoneKey, on)
        else
            DB.Set("hud", selectedZoneKey .. "Enabled", on)
        end
        render()
    end)

    -- Spacious 4x2 Slot Grid (56x56 tiles, centered within 320px)
    p.slotBtns = {}
    local slotSize, slotGap = 56, 16
    local rowWidth = 4 * slotSize + 3 * slotGap -- 272px
    local startX = math.floor((320 - rowWidth) / 2)
    for i = 1, 8 do
        local slotIndex = i
        local col = (i - 1) % 4
        local row = math.floor((i - 1) / 4)
        local b = CreateFrame("Button", nil, left)
        b:SetSize(slotSize, slotSize)
        b:SetPoint("TOPLEFT", startX + col * (slotSize + slotGap), -(138 + row * (slotSize + 14)))
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b:RegisterForDrag("LeftButton")
        local bg = b:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(); bg:SetColorTexture(0.06, 0.05, 0.045, 0.96)
        Widgets.AddBorder(b, 0.45, 0.36, 0.22, 0.55, 1)
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetPoint("TOPLEFT", 1, -1); hl:SetPoint("BOTTOMRIGHT", -1, 1)
        hl:SetColorTexture(1, 0.85, 0.35, 0.14)
        b.dropHL = b:CreateTexture(nil, "OVERLAY")
        b.dropHL:SetPoint("TOPLEFT", 1, -1); b.dropHL:SetPoint("BOTTOMRIGHT", -1, 1)
        b.dropHL:SetColorTexture(1.0, 0.88, 0.28, 0.34)
        b.dropHL:Hide()
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetPoint("TOPLEFT", 3, -3); b.icon:SetPoint("BOTTOMRIGHT", -3, 3)
        b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        b.empty = b:CreateFontString(nil, "OVERLAY", "GameFontDisableLarge")
        b.empty:SetPoint("CENTER"); b.empty:SetText("+")
        b.indexTag = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        b.indexTag:SetPoint("TOPLEFT", 4, -3); b.indexTag:SetText(tostring(i))
        b.kindBadge = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        b.kindBadge:SetPoint("BOTTOMRIGHT", -3, 3)
        b.kindBadge:SetTextColor(1, 0.86, 0.28)
        b.kindBadge:SetText("")

        b:SetScript("OnReceiveDrag", function()
            if Safe.inCombat() then return end
            local id = getCursorSpellID()
            if id then
                if type(ClearCursor) == "function" then pcall(ClearCursor) end
                perform(TigerHUD.setHUDZoneSlot, selectedZoneKey, slotIndex, id)
            end
        end)
        b:SetScript("OnDragStart", function(self)
            if Safe.inCombat() or not self.spellID then return end
            startConfigDrag("slot", self.spellID, selectedZoneKey, slotIndex, self)
        end)
        b:SetScript("OnDragStop", function()
            finishConfigDrag()
        end)
        b:SetScript("OnClick", function(_, mouse)
            if Safe.inCombat() then
                if Shell then Shell.SetStatus("战斗中无法修改") end
                return
            end
            if mouse == "RightButton" then
                perform(TigerHUD.setHUDZoneSlot, selectedZoneKey, slotIndex, nil)
                return
            end
            local id = getCursorSpellID()
            if id then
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
                if selectedZoneKey == "zone1" and type(TigerHUD.getBuffWatchKind) == "function" then
                    local k = TigerHUD.getBuffWatchKind(self.spellID)
                    GameTooltip:AddLine(k == "proc"
                        and "模式：触发弹窗（支持他人释放）"
                        or "模式：常驻提醒（缺失显示“补”）", 0.96, 0.84, 0.42)
                end
                GameTooltip:AddLine("拖动换位/跨组 · 拖出或右键清空", 0.72, 0.68, 0.60)
                GameTooltip:Show()
            end
        end)
        b:SetScript("OnLeave", function(self) Safe.hideTooltipIfOwned(self) end)
        p.slotBtns[i] = b
    end

    -- Selected Slot Inspector Box (y = 280..364)
    local infoBox = CreateFrame("Frame", nil, left)
    infoBox:SetPoint("TOPLEFT", 0, -280)
    infoBox:SetSize(320, 84)
    local ibg = infoBox:CreateTexture(nil, "BACKGROUND")
    ibg:SetAllPoints(); ibg:SetColorTexture(0.05, 0.045, 0.04, 0.88)
    Widgets.AddBorder(infoBox, 0.62, 0.47, 0.22, 0.28, 1)

    p.selSlotTitle = infoBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    p.selSlotTitle:SetPoint("TOPLEFT", 10, -10)
    p.selSlotTitle:SetWidth(298); p.selSlotTitle:SetJustifyH("LEFT")
    if type(p.selSlotTitle.SetWordWrap) == "function" then p.selSlotTitle:SetWordWrap(false) end

    p.selSlotSub = infoBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    p.selSlotSub:SetPoint("TOPLEFT", 10, -28)
    p.selSlotSub:SetWidth(298); p.selSlotSub:SetJustifyH("LEFT")
    if type(p.selSlotSub.SetWordWrap) == "function" then p.selSlotSub:SetWordWrap(false) end

    p.zone1KindBtn = Widgets.Button(infoBox, 146, 24, "常驻(补) ⇄ 触发", function()
        local btn = p.slotBtns[selectedZoneSlot]
        if btn and btn.spellID and type(TigerHUD.toggleBuffWatchKind) == "function" then
            perform(TigerHUD.toggleBuffWatchKind, btn.spellID)
        end
    end)
    p.zone1KindBtn:SetPoint("BOTTOMLEFT", 10, 10)
    p.zone1KindBtn:Hide()

    p.clearSlotBtn = Widgets.Button(infoBox, 96, 24, "清空当前槽", function()
        perform(TigerHUD.setHUDZoneSlot, selectedZoneKey, selectedZoneSlot, nil)
    end, "danger")
    p.clearSlotBtn:SetPoint("BOTTOMRIGHT", -10, 10)
    p.clearSlotBtn:Hide()

    p.autoShortBuffToggle = Widgets.Toggle(left, 0, 372, 320, "自动显示本职业 ≤30秒 自身增益", function(self)
        if Safe.inCombat() then
            if Shell then Shell.SetStatus("战斗中无法调整增益设置") end
            render()
            return
        end
        local on = self:GetChecked() == true
        if type(TigerHUD.setAutoSelfShortBuffsEnabled) == "function" then
            TigerHUD.setAutoSelfShortBuffsEnabled(on)
        else
            DB.Set("hud", "buffAutoSelfShort", on)
        end
        render()
    end)
    p.autoShortBuffToggle:Hide()

    local dragNote = Widgets.Label(left, 0, 380, "", "GameFontDisableSmall", 320)
    if type(dragNote.SetWordWrap) == "function" then dragNote:SetWordWrap(true) end
    p.dragNote = dragNote

    -- Right Card (334 x 477): Learned Spellbook Picker
    local _, right = Widgets.Card(p, 356, 0, 334, 477, "已学技能")

    p.searchBox = Widgets.EditBox(right, 310, 24, "搜索技能名或 ID...")
    p.searchBox:SetPoint("TOPLEFT", 0, 0)
    p.searchBox:HookScript("OnTextChanged", function()
        spellPage = 1
        if renderSpellList then renderSpellList() else render() end
    end)

    p.spellRows = {}
    for row = 1, SPELL_ROWS_PER_PAGE do
        local rb = CreateFrame("Button", nil, right)
        rb:SetSize(310, 26)
        rb:SetPoint("TOPLEFT", 0, -(34 + (row - 1) * 29))
        rb:RegisterForDrag("LeftButton")
        local rbg = rb:CreateTexture(nil, "BACKGROUND")
        rbg:SetAllPoints()
        local shade = (row % 2 == 1) and 0.095 or 0.070
        rbg:SetColorTexture(shade, shade * 0.88, shade * 0.78, 0.88)
        local hl = rb:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(); hl:SetColorTexture(0.95, 0.78, 0.28, 0.16)
        rb.icon = rb:CreateTexture(nil, "ARTWORK")
        rb.icon:SetSize(20, 20); rb.icon:SetPoint("LEFT", 6, 0)
        rb.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        rb.nameText = rb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        rb.nameText:SetPoint("LEFT", rb.icon, "RIGHT", 8, 0)
        rb.nameText:SetWidth(202)
        rb.nameText:SetJustifyH("LEFT")
        if type(rb.nameText.SetWordWrap) == "function" then rb.nameText:SetWordWrap(false) end
        rb.idText = rb:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        rb.idText:SetPoint("RIGHT", -8, 0)
        rb.idText:SetWidth(64)
        rb.idText:SetJustifyH("RIGHT")
        rb:SetScript("OnClick", function(self)
            if self.spellID then
                if perform(TigerHUD.setHUDZoneSlot, selectedZoneKey, selectedZoneSlot, self.spellID) then
                    advanceToNextEmptySlot()
                    render()
                end
            end
        end)
        rb:SetScript("OnDragStart", function(self)
            if Safe.inCombat() or not self.spellID then return end
            startConfigDrag("book", self.spellID, nil, nil, self)
        end)
        rb:SetScript("OnDragStop", function()
            finishConfigDrag()
        end)
        rb:SetScript("OnEnter", function(self)
            if self.spellID then Safe.setSpellTooltip(self, self.spellID, "ANCHOR_LEFT") end
        end)
        rb:SetScript("OnLeave", function(self)
            Safe.hideTooltipIfOwned(self)
        end)
        rb:Hide()
        p.spellRows[row] = rb
    end

    p.prevPageBtn = Widgets.Button(right, 60, 22, "< 上页", function()
        if spellPage > 1 then spellPage = spellPage - 1; if renderSpellList then renderSpellList() else render() end end
    end)
    p.prevPageBtn:SetPoint("BOTTOMRIGHT", -116, 2)
    p.pageLabel = right:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    p.pageLabel:SetPoint("BOTTOMRIGHT", -62, 7)
    p.pageLabel:SetWidth(52)
    p.pageLabel:SetJustifyH("CENTER")
    p.pageLabel:SetText("1/1")
    p.nextPageBtn = Widgets.Button(right, 60, 22, "下页 >", function()
        spellPage = spellPage + 1
        if renderSpellList then renderSpellList() else render() end
    end)
    p.nextPageBtn:SetPoint("BOTTOMRIGHT", 0, 2)

    renderSpellList = function()
        local query = Safe.text(p.searchBox:GetText()):lower():match("^%s*(.-)%s*$") or ""
        local book = ClassInfo.scanSpellBook(false) or {}
        local filtered = {}
        local seenIDs, seenNames = {}, {}

        if selectedZoneKey == "zone1" and query:match("^%d+$") then
            local typedID = tonumber(query)
            if Safe.validID(typedID) then
                local nm, ic = ClassInfo.spellInfo(typedID)
                if type(nm) == "string" and nm ~= "" then
                    local learned = not (TigerHUD.TalentSpecs and type(TigerHUD.TalentSpecs.IsSpellIDLearned) == "function")
                        or TigerHUD.TalentSpecs.IsSpellIDLearned(typedID)
                    filtered[#filtered + 1] = {id = typedID, name = nm, icon = ic, external = not learned}
                    seenIDs[typedID] = true
                    seenNames[nm] = true
                end
            end
        end

        for i = 1, #book do
            local entry = book[i]
            local nl = entry.nameLower or (entry.name and entry.name:lower()) or ""
            local ids = entry.idStr or tostring(entry.id)
            if not seenIDs[entry.id] and (query == "" or nl:find(query, 1, true) or ids:find(query, 1, true)) then
                filtered[#filtered + 1] = entry
                seenIDs[entry.id] = true
                if entry.name then seenNames[entry.name] = true end
            end
        end

        if selectedZoneKey == "zone1" then
            for _, extID in ipairs(COMMON_EXTERNAL_BUFF_IDS) do
                if not seenIDs[extID] then
                    local nm, ic = ClassInfo.spellInfo(extID)
                    if type(nm) == "string" and nm ~= "" and not seenNames[nm] then
                        if query == "" or nm:lower():find(query, 1, true) or tostring(extID):find(query, 1, true) then
                            filtered[#filtered + 1] = {id = extID, name = nm, icon = ic, external = true}
                            seenIDs[extID] = true
                            seenNames[nm] = true
                        end
                    end
                end
            end
        end

        local totalPages = math.max(1, math.ceil(#filtered / SPELL_ROWS_PER_PAGE))
        if spellPage > totalPages then spellPage = totalPages end
        if spellPage < 1 then spellPage = 1 end
        local startIdx = (spellPage - 1) * SPELL_ROWS_PER_PAGE
        for row = 1, SPELL_ROWS_PER_PAGE do
            local entry = filtered[startIdx + row]
            local rb = p.spellRows[row]
            if entry then
                rb.spellID = entry.id
                Safe.setTexture(rb.icon, entry.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
                Safe.setText(rb.nameText, entry.external and ("|cff88c4ff[他人]|r " .. entry.name) or entry.name)
                Safe.setText(rb.idText, "#" .. (entry.idStr or tostring(entry.id)))
                Safe.setShown(rb, true)
            else
                Safe.setShown(rb, false)
            end
        end
        Safe.setText(p.pageLabel, string.format("%d/%d", spellPage, totalPages))
        Safe.setShown(p.prevPageBtn, totalPages > 1)
        Safe.setShown(p.nextPageBtn, totalPages > 1)
        Safe.setShown(p.pageLabel, totalPages > 1)
    end

    render = function()
        local t = Theme.Get()
        local zInfo = type(TigerHUD.getHUDZones) == "function" and TigerHUD.getHUDZones() or {zones = {}}
        p.specBadge:SetText(tostring(zInfo.specLabel or ""))
        for _, meta in ipairs(ZONE_META) do
            local k = meta.key
            local b = p.zoneTabs[k]
            if b then
                local enabled = DB.Get("hud", k .. "Enabled", true) ~= false
                b.caption:SetText(enabled and meta.title or (meta.title .. " (关)"))
                Widgets.SetButtonActive(b, k == selectedZoneKey)
                if not enabled and k ~= selectedZoneKey then
                    b.caption:SetTextColor(unpack(t.TEXT_DIM))
                end
            end
        end
        if p.zoneEnableToggle then
            p.zoneEnableToggle:SetChecked(DB.Get("hud", selectedZoneKey .. "Enabled", true) ~= false)
        end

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
                Widgets.AddBorder(btn, t.ACCENT_GOLD[1], t.ACCENT_GOLD[2], t.ACCENT_GOLD[3], 0.96, 1)
            else
                Widgets.AddBorder(btn, t.BORDER_GOLD[1], t.BORDER_GOLD[2], t.BORDER_GOLD[3], 0.36, 1)
            end
        end

        local selID = list[selectedZoneSlot]
        if selID then
            local nm = select(1, ClassInfo.spellInfo(selID)) or ("法术 #" .. tostring(selID))
            p.selSlotTitle:SetText(string.format("槽位 %d：%s", selectedZoneSlot, nm))
            p.selSlotTitle:SetTextColor(unpack(t.ACCENT_GOLD))
            p.selSlotSub:SetText("法术 ID：" .. tostring(selID))
            p.clearSlotBtn:Show()
        else
            p.selSlotTitle:SetText(string.format("槽位 %d：空", selectedZoneSlot))
            p.selSlotTitle:SetTextColor(unpack(t.TEXT_MUTED))
            p.selSlotSub:SetText("点击右侧技能即可填入此槽位")
            p.clearSlotBtn:Hide()
        end

        if selectedZoneKey == "zone1" and selID and type(TigerHUD.getBuffWatchKind) == "function" then
            local k = TigerHUD.getBuffWatchKind(selID)
            p.zone1KindBtn.caption:SetText(k == "proc" and "触发弹窗 ⇄ 常驻" or "常驻(补) ⇄ 触发")
            p.zone1KindBtn:Show()
        else
            p.zone1KindBtn:Hide()
        end

        if p.autoShortBuffToggle then
            local isZ1 = (selectedZoneKey == "zone1")
            p.autoShortBuffToggle:SetShown(isZ1)
            if isZ1 then
                p.autoShortBuffToggle:SetChecked(DB.Get("hud", "buffAutoSelfShort", true) ~= false)
            end
        end
        if p.dragNote then
            p.dragNote:ClearAllPoints()
            if selectedZoneKey == "zone1" then
                p.dragNote:SetPoint("TOPLEFT", left, "TOPLEFT", 0, -400)
                p.dragNote:SetText("他人释放的增益默认不自动显示；上方槽位可手动加入他人增益或长时增益（右侧支持输法术 ID 搜索）。")
            else
                p.dragNote:SetPoint("TOPLEFT", left, "TOPLEFT", 0, -380)
                p.dragNote:SetText("点击或拖入右侧技能 / 法术书 / 宏；拖动槽位可换位、跨组或拖出清空。\n屏幕技能栏按住 Shift + 左键拖动亦可直接换位或拖出移除。")
            end
        end

        renderSpellList()
    end

    p.refresh = render
    render()
    return p
end

-- =========================================================================
-- Page 2: 界面外观
-- =========================================================================
function TigerHUD.mountAppearancePage(parent)
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints(parent)

    local render, renderSpellList

    local function advanceToNextEmptySlot()
        local zInfo = type(TigerHUD.getHUDZones) == "function" and TigerHUD.getHUDZones() or {zones = {}}
        local list = (zInfo.zones and zInfo.zones[selectedZoneKey]) or {}
        for offset = 1, 8 do
            local idx = ((selectedZoneSlot - 1 + offset) % 8) + 1
            if not list[idx] then
                selectedZoneSlot = idx
                return
            end
        end
        selectedZoneSlot = (selectedZoneSlot % 8) + 1
    end

    -- Left Card (339 x 477): Size, Layout & Theme
    local _, left = Widgets.Card(p, 0, 0, 339, 477, "尺寸布局")

    p.scaleRow = Widgets.SliderRow(left, 0, 0, 315, "整体缩放", 70, 140, 5,
        function(v) return math.floor(v + 0.5) .. "%" end,
        function(v) DB.Set("hud", "scale", math.floor(v + 0.5) / 100) end)

    p.widthRow = Widgets.SliderRow(left, 0, 44, 315, "极简列宽", 320, 440, 8,
        function(v) return math.floor(v + 0.5) .. " px" end,
        function(v) DB.Set("hud", "monitorWidth", math.floor(v + 0.5)) end)

    local visTitle = Widgets.Label(left, 0, 90, "显示时机", "GameFontHighlightSmall", 315)
    visTitle:SetTextColor(unpack(Theme.TEXT_MUTED))
    p.visSeg = Widgets.Segmented(left, 0, 108, 315, 24, {
        {"always",         "始终"},
        {"fade",           "脱战渐隐"},
        {"combatOrTarget", "战斗/目标"},
    }, function(val)
        DB.Set("hud", "visibilityMode", val)
        if type(TigerHUD.refreshHUDVisibility) == "function" then TigerHUD.refreshHUDVisibility() end
        render()
    end)

    p.oocRow = Widgets.SliderRow(left, 0, 142, 315, "脱战透明度", 0, 100, 5,
        function(v) return math.floor(v + 0.5) .. "%" end,
        function(v)
            DB.Set("hud", "oocAlpha", math.floor(v + 0.5) / 100)
            if type(TigerHUD.refreshHUDVisibility) == "function" then TigerHUD.refreshHUDVisibility() end
        end)

    local alignTitle = Widgets.Label(left, 0, 188, "图标对齐", "GameFontHighlightSmall", 315)
    alignTitle:SetTextColor(unpack(Theme.TEXT_MUTED))
    p.alignSeg = Widgets.Segmented(left, 0, 206, 315, 24, {
        {"towardCenter", "靠中心"},
        {"outward",      "靠外侧"},
        {"center",       "居中"},
    }, function(val)
        DB.Set("hud", "zoneAlign", val)
        render()
    end)

    Widgets.SubHeader(left, 0, 242, 315, "面板主题")
    p.themeSeg = Widgets.Segmented(left, 0, 266, 315, 24, {
        {"foreverBronze", "无限铜金"},
        {"tigerObsidian", "暗夜曜石"},
        {"classicSteel",  "经典冷钢"},
    }, function(id)
        DB.Set("theme", nil, id)
        Theme.Set(id)
        render()
    end)

    Widgets.SubHeader(left, 0, 304, 315, "动作条按钮风格")
    p.btnStyleCards = {}
    local styleOrder = Theme.BUTTON_STYLE_ORDER or {"bronze", "diablo", "diabloBlood", "steel", "flat"}
    local cls = Safe.playerClass() or "WARRIOR"
    local sampleIcon = (ClassInfo and ClassInfo.PORTRAIT_ICONS and ClassInfo.PORTRAIT_ICONS[cls])
        or "Interface\\Icons\\Ability_Warrior_BattleShout"
    local cardW, cardH, cardGap = 59, 76, 5
    for idx, sid in ipairs(styleOrder) do
        local st = Theme.BUTTON_STYLES and Theme.BUTTON_STYLES[sid]
        if st then
            local c = CreateFrame("Button", nil, left)
            c:SetSize(cardW, cardH)
            c:SetPoint("TOPLEFT", (idx - 1) * (cardW + cardGap), -330)
            c.bg = c:CreateTexture(nil, "BACKGROUND")
            c.bg:SetAllPoints()
            local hl = c:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints(); hl:SetColorTexture(1, 0.85, 0.35, 0.14)

            local pv = CreateFrame("Frame", nil, c)
            pv:SetSize(40, 40)
            pv:SetPoint("TOP", 0, -7)
            pv:EnableMouse(false)
            if st.flat then
                local fb = pv:CreateTexture(nil, "BACKGROUND")
                fb:SetAllPoints(); fb:SetColorTexture(0.02, 0.02, 0.02, 0.98)
                local fi = pv:CreateTexture(nil, "BACKGROUND", nil, 1)
                fi:SetPoint("TOPLEFT", 1, -1); fi:SetPoint("BOTTOMRIGHT", -1, 1)
                fi:SetColorTexture(0.36, 0.28, 0.16, 0.78)
                local ic = pv:CreateTexture(nil, "ARTWORK")
                ic:SetPoint("TOPLEFT", 2, -2); ic:SetPoint("BOTTOMRIGHT", -2, 2)
                ic:SetTexture(sampleIcon); ic:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            else
                local ic = pv:CreateTexture(nil, "ARTWORK")
                local ins = st.inset or 3
                ic:SetPoint("TOPLEFT", ins, -ins); ic:SetPoint("BOTTOMRIGHT", -ins, ins)
                ic:SetTexture(sampleIcon)
                local tc = st.texCoord or {0.08, 0.92, 0.08, 0.92}
                ic:SetTexCoord(tc[1], tc[2], tc[3], tc[4])
                local fr = pv:CreateTexture(nil, "OVERLAY")
                fr:SetAllPoints(); fr:SetTexture(st.frame)
            end

            c.label = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            c.label:SetPoint("BOTTOM", 0, 7)
            c.label:SetWidth(cardW - 4)
            c.label:SetJustifyH("CENTER")
            if type(c.label.SetWordWrap) == "function" then c.label:SetWordWrap(false) end
            c.label:SetText(st.name)
            c.styleID = sid

            c:SetScript("OnClick", function()
                if Safe.inCombat() then
                    if Shell then Shell.SetStatus("战斗中无法切换按钮风格") end
                    return
                end
                DB.Set("hud", "buttonStyle", sid)
                render()
            end)
            p.btnStyleCards[sid] = c
        end
    end

    -- Right Card (339 x 477): Display Toggles & Native Frame Compatibility
    local rightCard, right = Widgets.Card(p, 351, 0, 339, 477, "显示开关")

    p.compatBadge = rightCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    p.compatBadge:SetPoint("TOPRIGHT", rightCard, "TOPRIGHT", -12, -9)
    p.compatBadge:SetWidth(176)
    p.compatBadge:SetJustifyH("RIGHT")
    if type(p.compatBadge.SetWordWrap) == "function" then p.compatBadge:SetWordWrap(false) end

    Widgets.SubHeader(right, 0, 2, 315, "技能分组显示")

    p.zonesAllOffBtn = Widgets.Button(right, 44, 18, "全关", function()
        if Safe.inCombat() then
            if Shell then Shell.SetStatus("战斗中无法开关分组") end
            return
        end
        if type(TigerHUD.setAllZonesEnabled) == "function" then
            TigerHUD.setAllZonesEnabled(false)
        end
        render()
    end)
    p.zonesAllOffBtn:SetPoint("TOPRIGHT", right, "TOPRIGHT", 0, -1)

    p.zonesAllOnBtn = Widgets.Button(right, 44, 18, "全开", function()
        if Safe.inCombat() then
            if Shell then Shell.SetStatus("战斗中无法开关分组") end
            return
        end
        if type(TigerHUD.setAllZonesEnabled) == "function" then
            TigerHUD.setAllZonesEnabled(true)
        end
        render()
    end)
    p.zonesAllOnBtn:SetPoint("RIGHT", p.zonesAllOffBtn, "LEFT", -6, 0)

    p.zoneChecks = {}
    for _, meta in ipairs(ZONE_META) do
        local zk = meta.key
        local x = (meta.col == 1) and 0 or 162
        local y = 26 + (meta.row - 1) * 26
        p.zoneChecks[zk] = Widgets.Toggle(right, x, y, 152, meta.title, function(self)
            if Safe.inCombat() then
                if Shell then Shell.SetStatus("战斗中无法开关分组") end
                render()
                return
            end
            local on = self:GetChecked() == true
            if type(TigerHUD.setZoneEnabled) == "function" then
                TigerHUD.setZoneEnabled(zk, on)
            else
                DB.Set("hud", zk .. "Enabled", on)
            end
            render()
        end)
    end
    p.zone2Check = p.zoneChecks.zone2

    Widgets.SubHeader(right, 0, 114, 315, "常规")
    p.clickThroughCheck = Widgets.Toggle(right, 0, 138, 152, "鼠标穿透", function(self)
        DB.Set("hud", "clickThrough", self:GetChecked() == true)
    end)
    p.minimapCheck = Widgets.Toggle(right, 162, 138, 152, "显示小地图按钮", function(self)
        DB.Set("hud", "minimapButton", self:GetChecked() == true)
        if type(TigerHUD.refreshMinimapButton) == "function" then TigerHUD.refreshMinimapButton() end
    end)

    Widgets.SubHeader(right, 0, 174, 315, "极简监控形态")
    p.monResCheck = Widgets.Toggle(right, 0, 198, 315, "显示紧凑资源条", function(self)
        DB.Set("hud", "monitorShowResource", self:GetChecked() == true)
    end)
    p.monSwingCheck = Widgets.Toggle(right, 0, 224, 315, "显示线性平砍条", function(self)
        DB.Set("hud", "monitorShowSwingBar", self:GetChecked() == true)
    end)

    Widgets.SubHeader(right, 0, 260, 315, "完整界面专属")
    p.castCheck = Widgets.Toggle(right, 0, 284, 315, "显示自绘施法条", function(self)
        DB.Set("hud", "showCastbars", self:GetChecked() == true)
    end)
    p.extrasCheck = Widgets.Toggle(right, 0, 310, 315, "显示目标的目标（ToT）", function(self)
        DB.Set("hud", "showTargetExtras", self:GetChecked() == true)
    end)
    p.nativeCheck = Widgets.Toggle(right, 0, 336, 315, "隐藏暴雪原生头像", function(self)
        if not ConflictGuard.AllowNativeBridge() then
            self:SetChecked(false)
            if Shell then Shell.SetStatus("检测到第三方单位框体插件，原生隐藏已自动禁用") end
            render()
            return
        end
        DB.Set("hud", "hideNativeFrames", self:GetChecked() == true)
        render()
    end)
    p.nativeHint = Widgets.Label(right, 22, 360, "", "GameFontDisableSmall", 293)
    if type(p.nativeHint.SetWordWrap) == "function" then p.nativeHint:SetWordWrap(false) end

    renderSpellList = function()
        local query = Safe.text(p.searchBox:GetText()):lower():match("^%s*(.-)%s*$") or ""
        local book = ClassInfo.scanSpellBook(false) or {}
        local filtered = {}
        local seenIDs, seenNames = {}, {}

        if selectedZoneKey == "zone1" and query:match("^%d+$") then
            local typedID = tonumber(query)
            if Safe.validID(typedID) then
                local nm, ic = ClassInfo.spellInfo(typedID)
                if type(nm) == "string" and nm ~= "" then
                    local learned = not (TigerHUD.TalentSpecs and type(TigerHUD.TalentSpecs.IsSpellIDLearned) == "function")
                        or TigerHUD.TalentSpecs.IsSpellIDLearned(typedID)
                    filtered[#filtered + 1] = {id = typedID, name = nm, icon = ic, external = not learned}
                    seenIDs[typedID] = true
                    seenNames[nm] = true
                end
            end
        end

        for i = 1, #book do
            local entry = book[i]
            local nl = entry.nameLower or (entry.name and entry.name:lower()) or ""
            local ids = entry.idStr or tostring(entry.id)
            if not seenIDs[entry.id] and (query == "" or nl:find(query, 1, true) or ids:find(query, 1, true)) then
                filtered[#filtered + 1] = entry
                seenIDs[entry.id] = true
                if entry.name then seenNames[entry.name] = true end
            end
        end

        if selectedZoneKey == "zone1" then
            for _, extID in ipairs(COMMON_EXTERNAL_BUFF_IDS) do
                if not seenIDs[extID] then
                    local nm, ic = ClassInfo.spellInfo(extID)
                    if type(nm) == "string" and nm ~= "" and not seenNames[nm] then
                        if query == "" or nm:lower():find(query, 1, true) or tostring(extID):find(query, 1, true) then
                            filtered[#filtered + 1] = {id = extID, name = nm, icon = ic, external = true}
                            seenIDs[extID] = true
                            seenNames[nm] = true
                        end
                    end
                end
            end
        end

        local totalPages = math.max(1, math.ceil(#filtered / SPELL_ROWS_PER_PAGE))
        if spellPage > totalPages then spellPage = totalPages end
        if spellPage < 1 then spellPage = 1 end
        local startIdx = (spellPage - 1) * SPELL_ROWS_PER_PAGE
        for row = 1, SPELL_ROWS_PER_PAGE do
            local entry = filtered[startIdx + row]
            local rb = p.spellRows[row]
            if entry then
                rb.spellID = entry.id
                Safe.setTexture(rb.icon, entry.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
                Safe.setText(rb.nameText, entry.external and ("|cff88c4ff[他人]|r " .. entry.name) or entry.name)
                Safe.setText(rb.idText, "#" .. (entry.idStr or tostring(entry.id)))
                Safe.setShown(rb, true)
            else
                Safe.setShown(rb, false)
            end
        end
        Safe.setText(p.pageLabel, string.format("%d/%d", spellPage, totalPages))
        Safe.setShown(p.prevPageBtn, totalPages > 1)
        Safe.setShown(p.nextPageBtn, totalPages > 1)
        Safe.setShown(p.pageLabel, totalPages > 1)
    end

    render = function()
        local sc = math.floor((DB.Get("hud", "scale", 1.0) or 1.0) * 100 + 0.5)
        p.scaleRow:SetValue(sc)
        p.widthRow:SetValue(DB.Get("hud", "monitorWidth", 376) or 376)
        p.visSeg:SetValue(DB.Get("hud", "visibilityMode", "always"))
        local oa = math.floor((DB.Get("hud", "oocAlpha", 0.35) or 0.35) * 100 + 0.5)
        p.oocRow:SetValue(oa)
        p.alignSeg:SetValue(DB.Get("hud", "zoneAlign", "towardCenter"))
        p.themeSeg:SetValue(Theme.GetActiveID())

        local t = Theme.Get()
        local activeStyle = Theme.ResolveButtonStyle(DB.Get("hud", "buttonStyle", "auto"), DB.GetHUDMode())
        local activeStyleID = activeStyle and activeStyle.id or "bronze"
        for sid, c in pairs(p.btnStyleCards or {}) do
            local on = (sid == activeStyleID)
            if on then
                c.bg:SetColorTexture(unpack(t.BTN_ACTIVE))
                Widgets.AddBorder(c, t.ACCENT_GOLD[1], t.ACCENT_GOLD[2], t.ACCENT_GOLD[3], 0.96, 1)
                c.label:SetTextColor(unpack(t.ACCENT_GOLD))
            else
                c.bg:SetColorTexture(t.BTN_BG[1], t.BTN_BG[2], t.BTN_BG[3], 0.72)
                Widgets.AddBorder(c, t.BORDER_GOLD[1], t.BORDER_GOLD[2], t.BORDER_GOLD[3], 0.28, 1)
                c.label:SetTextColor(unpack(t.TEXT_MUTED))
            end
        end

        for _, meta in ipairs(ZONE_META) do
            local cb = p.zoneChecks and p.zoneChecks[meta.key]
            if cb then
                cb:SetChecked(DB.Get("hud", meta.key .. "Enabled", true) ~= false)
            end
        end
        p.clickThroughCheck:SetChecked(DB.Get("hud", "clickThrough", false) == true)
        p.minimapCheck:SetChecked(DB.Get("hud", "minimapButton", true) ~= false)
        p.monResCheck:SetChecked(DB.Get("hud", "monitorShowResource", true) ~= false)
        p.monSwingCheck:SetChecked(DB.Get("hud", "monitorShowSwingBar", true) ~= false)
        p.castCheck:SetChecked(DB.Get("hud", "showCastbars", true) ~= false)
        p.extrasCheck:SetChecked(DB.Get("hud", "showTargetExtras", true) ~= false)

        local scan = ConflictGuard.Scan()
        if scan.tigerUIHUDActive then
            p.compatBadge:SetText("冲突：TigerUI HUD 已开启")
            p.compatBadge:SetTextColor(1.0, 0.45, 0.35)
        elseif #scan.unitFrameAddons > 0 then
            p.compatBadge:SetText("已适配 " .. scan.unitFrameAddons[1])
            p.compatBadge:SetTextColor(0.55, 0.88, 0.65)
        else
            p.compatBadge:SetText("原生界面")
            p.compatBadge:SetTextColor(unpack(Theme.TEXT_MUTED))
        end

        local allowNative = scan.allowNativeBridge == true
        p.nativeCheck:SetDisabled(not allowNative)
        p.nativeCheck:SetChecked(allowNative and DB.Get("hud", "hideNativeFrames", false) == true)
        if allowNative then
            p.nativeHint:SetText("默认关闭，仅完整界面模式生效")
            p.nativeHint:SetTextColor(unpack(Theme.TEXT_DIM))
        else
            p.nativeHint:SetText("已由第三方单位框体接管，自动禁用")
            p.nativeHint:SetTextColor(0.95, 0.56, 0.36)
        end
    end

    p.refresh = render
    render()
    return p
end
