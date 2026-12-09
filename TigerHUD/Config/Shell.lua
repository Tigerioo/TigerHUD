-- Modern frameless commercial Config Shell for TigerHUD (/thud).
-- Clean obsidian/bronze header with single unified HUD mode switcher, crisp sidebar, and 3 focused tabs.
local _, TigerHUD = ...
local Safe = TigerHUD.Safe
local Events = TigerHUD.Events
local Module = TigerHUD.Module
local DB = TigerHUD.DB
local LayoutEdit = TigerHUD.LayoutEdit
local Theme = TigerHUD.Theme
local Widgets = TigerHUD.Widgets

local Shell = {}
TigerHUD.Shell = Shell

local SHELL_WIDTH, SHELL_HEIGHT = 880, 560
local HEADER_HEIGHT = 42
local SIDEBAR_WIDTH = 164

local NAV_ITEMS = {
    {key = "mode",       name = "显示模式", icon = "Interface\\Icons\\INV_Misc_Map_01",              method = "mountModePage"},
    {key = "zones",      name = "技能栏位", icon = "Interface\\Icons\\Ability_Warrior_BattleShout",  method = "mountZonesLayoutPage"},
    {key = "appearance", name = "界面外观", icon = "Interface\\Icons\\Trade_Engineering",            method = "mountAppearancePage"},
    {key = "rot",        name = "战斗循环", icon = "Interface\\Icons\\INV_Sword_04",                 method = "mountRotationSwingPage"},
    {key = "widgets",    name = "战斗监控", icon = "Interface\\Icons\\Ability_DualWield",            method = "mountCombatWidgetsPage"},
    {key = "compat",     name = "配置档案", icon = "Interface\\Icons\\INV_Scroll_03",                method = "mountCompatProfilesPage"},
}

local MODE_NAMES = {
    fullBronze   = "完整界面",
    monitorOnly  = "极简监控",
    rotationOnly = "仅技能提示",
    off          = "已关闭",
}

local itemIndex = {}
for _, item in ipairs(NAV_ITEMS) do itemIndex[item.key] = item end

local shellFrame
local navButtons = {}
local mountedPages = {}
local activePage = nil
local lastPage = "mode"

local function updateChrome()
    if not shellFrame then return end
    local t = Theme.Get()
    local br = t.BORDER_GOLD
    if shellFrame.Bg then shellFrame.Bg:SetColorTexture(unpack(t.BG_MAIN)) end
    if shellFrame.headerBg then shellFrame.headerBg:SetColorTexture(unpack(t.BG_SIDEBAR)) end
    if shellFrame.headerSep then shellFrame.headerSep:SetColorTexture(br[1], br[2], br[3], 0.55) end
    if shellFrame.sidebarBg then shellFrame.sidebarBg:SetColorTexture(unpack(t.BG_SIDEBAR)) end
    if shellFrame.sidebarSep then shellFrame.sidebarSep:SetColorTexture(br[1], br[2], br[3], 0.40) end
    Widgets.AddBorder(shellFrame, br[1], br[2], br[3], 0.72, 1)
    if shellFrame.titleText then shellFrame.titleText:SetTextColor(unpack(t.ACCENT_GOLD)) end
    if shellFrame.verText then shellFrame.verText:SetTextColor(unpack(t.TEXT_DIM)) end
    if shellFrame.modeLabel then shellFrame.modeLabel:SetTextColor(unpack(t.TEXT_MUTED)) end

    for key, btn in pairs(navButtons) do
        local selected = (key == activePage)
        if selected then
            btn.background:SetColorTexture(unpack(t.BTN_ACTIVE))
            btn.indicator:SetColorTexture(unpack(t.ACCENT_GOLD))
            btn.indicator:Show()
            btn.caption:SetTextColor(unpack(t.ACCENT_GOLD))
            btn.icon:SetAlpha(1)
        else
            btn.background:SetColorTexture(0, 0, 0, 0)
            btn.indicator:Hide()
            btn.caption:SetTextColor(unpack(t.TEXT_MUTED))
            btn.icon:SetAlpha(0.75)
        end
    end

    if shellFrame.modePill then
        local m = DB.GetHUDMode()
        shellFrame.modePill.caption:SetText("当前模式：" .. (MODE_NAMES[m] or m))
        shellFrame.modePill.bg:SetColorTexture(unpack(t.BTN_BG))
        Widgets.AddBorder(shellFrame.modePill, br[1], br[2], br[3], 0.45, 1)
        shellFrame.modePill.caption:SetTextColor(m == "off" and t.TEXT_DIM[1] or t.ACCENT_GOLD[1],
            m == "off" and t.TEXT_DIM[2] or t.ACCENT_GOLD[2],
            m == "off" and t.TEXT_DIM[3] or t.ACCENT_GOLD[3])
    end
    if shellFrame.layoutBtn then
        local editing = LayoutEdit.IsEditing()
        shellFrame.layoutBtn.caption:SetText(editing and "锁定位置" or "移动位置")
        Widgets.SetButtonActive(shellFrame.layoutBtn, editing)
    end
    if shellFrame.profileFooter then
        shellFrame.profileFooter.label:SetText("当前方案：" .. DB.GetActiveProfileName())
        shellFrame.profileFooter.label:SetTextColor(unpack(t.TEXT_DIM))
    end
    if shellFrame.oocBadge then
        local pending = (Events and type(Events.PendingOOCCount) == "function") and Events.PendingOOCCount() or 0
        if pending > 0 then
            shellFrame.oocBadge:SetText(string.format("待脱战生效：%d 项", pending))
            shellFrame.oocBadge:Show()
        else
            shellFrame.oocBadge:Hide()
        end
    end
end

function Shell.SetStatus(msg)
    if not shellFrame or not shellFrame.toastLabel then return end
    if type(msg) == "string" and msg ~= "" then
        shellFrame.toastLabel:SetText(Safe.text(msg))
        shellFrame.toastLabel:Show()
    else
        shellFrame.toastLabel:SetText("")
        shellFrame.toastLabel:Hide()
    end
end

local function ensureShell()
    if shellFrame then return shellFrame end
    local t = Theme.Get()

    local f = CreateFrame("Frame", "TigerHUDMainFrame", UIParent)
    f:Hide()
    f:SetSize(SHELL_WIDTH, SHELL_HEIGHT)
    f:SetPoint("CENTER")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:SetFrameStrata("DIALOG")
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)

    f.Bg = f:CreateTexture(nil, "BACKGROUND")
    f.Bg:SetAllPoints()
    Widgets.AddBorder(f, t.BORDER_GOLD[1], t.BORDER_GOLD[2], t.BORDER_GOLD[3], 0.72, 1)

    -- Top Header Bar (42px)
    local header = CreateFrame("Frame", nil, f)
    header:SetPoint("TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(HEADER_HEIGHT)
    f.headerBg = header:CreateTexture(nil, "BACKGROUND")
    f.headerBg:SetAllPoints()
    f.headerSep = header:CreateTexture(nil, "BORDER")
    f.headerSep:SetPoint("BOTTOMLEFT", 0, 0)
    f.headerSep:SetPoint("BOTTOMRIGHT", 0, 0)
    f.headerSep:SetHeight(1)

    -- Brand Mark
    local logoFrame = CreateFrame("Frame", nil, header)
    logoFrame:SetSize(22, 22)
    logoFrame:SetPoint("LEFT", 14, 0)
    Widgets.AddBorder(logoFrame, t.ACCENT_GOLD[1], t.ACCENT_GOLD[2], t.ACCENT_GOLD[3], 0.70, 1)
    local logo = logoFrame:CreateTexture(nil, "ARTWORK")
    logo:SetPoint("TOPLEFT", 1, -1); logo:SetPoint("BOTTOMRIGHT", -1, 1)
    logo:SetTexture(t.ICON_PATH)
    logo:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    local title = header:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("LEFT", logoFrame, "RIGHT", 9, 0)
    title:SetText("TigerHUD")
    f.titleText = title

    local ver = header:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    ver:SetPoint("LEFT", title, "RIGHT", 8, -1)
    ver:SetText("v" .. Module.GetVersion())
    f.verText = ver

    -- Clean clickable current-mode badge in header (jumps directly to 显示模式 tab)
    local modePill = CreateFrame("Button", nil, header)
    modePill:SetSize(148, 24)
    modePill:SetPoint("RIGHT", header, "RIGHT", -46, 0)
    modePill.bg = modePill:CreateTexture(nil, "BACKGROUND")
    modePill.bg:SetAllPoints()
    local modeHl = modePill:CreateTexture(nil, "HIGHLIGHT")
    modeHl:SetAllPoints(); modeHl:SetColorTexture(unpack(t.BTN_HOVER))
    modePill.caption = modePill:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    modePill.caption:SetPoint("CENTER")
    modePill:SetScript("OnClick", function() Shell.SelectPage("mode") end)
    f.modePill = modePill

    -- Crisp Custom Close Button
    local closeBtn = CreateFrame("Button", nil, header)
    closeBtn:SetSize(24, 24)
    closeBtn:SetPoint("RIGHT", header, "RIGHT", -10, 0)
    local closeHl = closeBtn:CreateTexture(nil, "HIGHLIGHT")
    closeHl:SetAllPoints()
    closeHl:SetColorTexture(0.78, 0.22, 0.18, 0.35)
    local closeTxt = closeBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    closeTxt:SetPoint("CENTER", 0, 1)
    closeTxt:SetText("×")
    closeTxt:SetTextColor(0.78, 0.74, 0.68)
    closeBtn:SetScript("OnClick", function() f:Hide() end)

    -- Left Navigation Sidebar
    local sidebar = CreateFrame("Frame", nil, f)
    sidebar:SetPoint("TOPLEFT", 1, -(HEADER_HEIGHT + 1))
    sidebar:SetPoint("BOTTOMLEFT", 1, 1)
    sidebar:SetWidth(SIDEBAR_WIDTH)
    f.sidebarBg = sidebar:CreateTexture(nil, "BACKGROUND")
    f.sidebarBg:SetAllPoints()
    f.sidebarSep = sidebar:CreateTexture(nil, "BORDER")
    f.sidebarSep:SetPoint("TOPRIGHT", 0, 0)
    f.sidebarSep:SetPoint("BOTTOMRIGHT", 0, 0)
    f.sidebarSep:SetWidth(1)

    local y = 14
    for _, item in ipairs(NAV_ITEMS) do
        local key = item.key
        local btn = CreateFrame("Button", nil, sidebar)
        btn:SetSize(SIDEBAR_WIDTH - 14, 36)
        btn:SetPoint("TOPLEFT", 7, -y)
        local bg = btn:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        local ind = btn:CreateTexture(nil, "BORDER")
        ind:SetPoint("TOPLEFT", 0, -5); ind:SetPoint("BOTTOMLEFT", 0, 5); ind:SetWidth(3); ind:Hide()
        local hl = btn:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(); hl:SetColorTexture(unpack(t.BTN_HOVER))
        local icon = btn:CreateTexture(nil, "ARTWORK")
        icon:SetSize(18, 18); icon:SetPoint("LEFT", 12, 0)
        icon:SetTexture(item.icon); icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        local cap = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        cap:SetPoint("LEFT", icon, "RIGHT", 10, 0)
        cap:SetWidth(SIDEBAR_WIDTH - 56)
        cap:SetJustifyH("LEFT")
        if type(cap.SetWordWrap) == "function" then cap:SetWordWrap(false) end
        cap:SetText(item.name)
        btn.background, btn.indicator, btn.icon, btn.caption = bg, ind, icon, cap
        btn:SetScript("OnClick", function() Shell.SelectPage(key) end)
        navButtons[key] = btn
        y = y + 42
    end

    -- Sidebar bottom controls (minimal: layout unlock + subtle profile link)
    local layoutBtn = Widgets.Button(sidebar, SIDEBAR_WIDTH - 20, 28, "移动位置", function()
        local ok, reason = LayoutEdit.Toggle()
        if ok == false and reason then Shell.SetStatus(reason) else Shell.SetStatus(nil) end
        updateChrome()
    end)
    layoutBtn:SetPoint("BOTTOMLEFT", 10, 38)
    f.layoutBtn = layoutBtn

    local profileFooter = CreateFrame("Button", nil, sidebar)
    profileFooter:SetSize(SIDEBAR_WIDTH - 20, 20)
    profileFooter:SetPoint("BOTTOMLEFT", 10, 12)
    profileFooter.label = profileFooter:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    profileFooter.label:SetAllPoints()
    profileFooter.label:SetJustifyH("CENTER")
    if type(profileFooter.label.SetWordWrap) == "function" then profileFooter.label:SetWordWrap(false) end
    profileFooter:SetScript("OnClick", function() Shell.SelectPage("compat") end)
    f.profileFooter = profileFooter

    -- Main Content Viewport (692 x 484 usable area)
    local viewport = CreateFrame("Frame", nil, f)
    viewport:SetPoint("TOPLEFT", SIDEBAR_WIDTH + 13, -(HEADER_HEIGHT + 13))
    viewport:SetPoint("BOTTOMRIGHT", -13, 28)
    f.viewport = viewport

    -- Quiet bottom feedback bar (only appears after user actions, zero layout shift)
    local toast = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    toast:SetPoint("BOTTOMLEFT", SIDEBAR_WIDTH + 14, 9)
    toast:SetWidth(SHELL_WIDTH - SIDEBAR_WIDTH - 28)
    toast:SetJustifyH("LEFT")
    if type(toast.SetWordWrap) == "function" then toast:SetWordWrap(false) end
    toast:SetTextColor(1, 0.84, 0.36)
    toast:Hide()
    f.toastLabel = toast

    local oocBadge = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    oocBadge:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 9)
    oocBadge:SetJustifyH("RIGHT")
    oocBadge:SetTextColor(1, 0.72, 0.24)
    oocBadge:Hide()
    f.oocBadge = oocBadge

    if type(UISpecialFrames) == "table" then
        local exists = false
        for _, name in ipairs(UISpecialFrames) do
            if name == "TigerHUDMainFrame" then exists = true; break end
        end
        if not exists then table.insert(UISpecialFrames, "TigerHUDMainFrame") end
    end

    shellFrame = f
    updateChrome()
    return f
end

function Shell.SelectPage(key)
    local f = ensureShell()
    local item = itemIndex[key] or NAV_ITEMS[1]
    key = item.key
    for k, page in pairs(mountedPages) do
        if k ~= key and page then page:Hide() end
    end
    local page = mountedPages[key]
    if not page and type(TigerHUD[item.method]) == "function" then
        page = TigerHUD[item.method](f.viewport)
        mountedPages[key] = page
    end
    activePage, lastPage = key, key
    Shell.SetStatus(nil)
    if page then
        page:Show()
        if type(page.refresh) == "function" then pcall(page.refresh) end
    end
    updateChrome()
end

function Shell.RefreshActivePage()
    if not shellFrame or not shellFrame:IsShown() then return end
    local page = activePage and mountedPages[activePage]
    if page and type(page.refresh) == "function" then pcall(page.refresh) end
    updateChrome()
end

function Shell.Open(pageKey)
    local f = ensureShell()
    f:Show()
    Shell.SelectPage(pageKey or lastPage or "zones")
    return true
end

function Shell.Close()
    if shellFrame then shellFrame:Hide() end
end

function Shell.Toggle(pageKey)
    if shellFrame and shellFrame:IsShown() and (not pageKey or pageKey == activePage) then
        shellFrame:Hide()
        return false
    end
    return Shell.Open(pageKey)
end

Events.On("Shell", "THEME_CHANGED", function() updateChrome(); Shell.RefreshActivePage() end)
Events.On("Shell", "PROFILE_CHANGED", function() updateChrome(); Shell.RefreshActivePage() end)
Events.On("Shell", "LAYOUT_EDIT_CHANGED", function() updateChrome(); Shell.RefreshActivePage() end)
Events.On("Shell", "OOC_QUEUE_CHANGED", function() updateChrome() end)
Events.On("Shell", "SETTINGS_CHANGED", function(section, key)
    if section == "hud" then
        updateChrome()
        if key == "rotationBadgeX" then Shell.RefreshActivePage() end
    end
end)
