-- Compact 3-tab Config Shell for TigerHUD (/thud).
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

local SHELL_WIDTH, SHELL_HEIGHT = 860, 560
local SIDEBAR_WIDTH = 166

local NAV_ITEMS = {
    {key = "zones",  name = "六区与形态",   icon = "Interface\\Icons\\Ability_Warrior_BattleShout", method = "mountZonesLayoutPage"},
    {key = "rot",    name = "循环与战斗微件", icon = "Interface\\Icons\\INV_Sword_04",               method = "mountRotationSwingPage"},
    {key = "compat", name = "兼容与档案",   icon = "Interface\\Icons\\INV_Scroll_03",              method = "mountCompatProfilesPage"},
}

local itemIndex = {}
for _, item in ipairs(NAV_ITEMS) do itemIndex[item.key] = item end

local shellFrame
local navButtons = {}
local mountedPages = {}
local activePage = nil
local lastPage = "zones"

local function updateChrome()
    if not shellFrame then return end
    local t = Theme.Get()
    if shellFrame.Bg then shellFrame.Bg:SetColorTexture(unpack(t.BG_MAIN)) end
    if shellFrame.sidebarBg then shellFrame.sidebarBg:SetColorTexture(unpack(t.BG_SIDEBAR)) end
    if shellFrame.sidebarSep then shellFrame.sidebarSep:SetColorTexture(unpack(t.BORDER_GOLD)) end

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
            btn.caption:SetTextColor(0.84, 0.80, 0.72)
            btn.icon:SetAlpha(0.8)
        end
    end

    if shellFrame.layoutBtn then
        local editing = LayoutEdit.IsEditing()
        shellFrame.layoutBtn.caption:SetText(editing and "锁定布局" or "移动位置")
        Widgets.SetButtonActive(shellFrame.layoutBtn, editing)
    end
    if shellFrame.modeQuickBtn then
        local m = DB.GetHUDMode()
        shellFrame.modeQuickBtn.caption:SetText(m == "monitorOnly" and "形态：极简监控" or (m == "fullBronze" and "形态：完整血球" or "形态：已关闭"))
    end
    if shellFrame.profileBadge then
        shellFrame.profileBadge.caption:SetText("方案：" .. DB.GetActiveProfileName())
    end
end

local function ensureShell()
    if shellFrame then return shellFrame end
    local t = Theme.Get()

    local f = CreateFrame("Frame", "TigerHUDMainFrame", UIParent, "PortraitFrameTemplate")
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
    if type(f.SetTitle) == "function" then f:SetTitle("TigerHUD · 零冲突双形态战斗 HUD") end

    if f.Bg then f.Bg:SetColorTexture(unpack(t.BG_MAIN)) end
    if type(f.SetPortraitTextureRaw) == "function" then
        f:SetPortraitTextureRaw(t.ICON_PATH)
        if f.PortraitContainer and f.PortraitContainer.portrait and t.ICON_COORDS then
            pcall(f.PortraitContainer.portrait.SetTexCoord, f.PortraitContainer.portrait, unpack(t.ICON_COORDS))
        end
    end

    local ver = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ver:SetPoint("TOPRIGHT", f, "TOPRIGHT", -34, -6)
    ver:SetText("v" .. Module.GetVersion() .. " · WoWSims 1.60.1")

    -- Sidebar
    local sidebar = CreateFrame("Frame", nil, f)
    sidebar:SetPoint("TOPLEFT", 8, -60)
    sidebar:SetPoint("BOTTOMLEFT", 8, 10)
    sidebar:SetWidth(SIDEBAR_WIDTH)
    local sbg = sidebar:CreateTexture(nil, "BACKGROUND")
    sbg:SetAllPoints()
    sbg:SetColorTexture(unpack(t.BG_SIDEBAR))
    f.sidebarBg = sbg
    local sep = sidebar:CreateTexture(nil, "BORDER")
    sep:SetPoint("TOPRIGHT", 0, 0)
    sep:SetPoint("BOTTOMRIGHT", 0, 0)
    sep:SetWidth(1)
    sep:SetColorTexture(unpack(t.BORDER_GOLD))
    f.sidebarSep = sep

    local y = 12
    for _, item in ipairs(NAV_ITEMS) do
        local key = item.key
        local btn = CreateFrame("Button", nil, sidebar)
        btn:SetSize(SIDEBAR_WIDTH - 10, 34)
        btn:SetPoint("TOPLEFT", 5, -y)
        local bg = btn:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        local ind = btn:CreateTexture(nil, "BORDER")
        ind:SetPoint("TOPLEFT", 0, -4); ind:SetPoint("BOTTOMLEFT", 0, 4); ind:SetWidth(3); ind:Hide()
        local hl = btn:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(); hl:SetColorTexture(unpack(t.BTN_HOVER))
        local icon = btn:CreateTexture(nil, "ARTWORK")
        icon:SetSize(20, 20); icon:SetPoint("LEFT", 10, 0)
        icon:SetTexture(item.icon); icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        local cap = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        cap:SetPoint("LEFT", icon, "RIGHT", 8, 0); cap:SetText(item.name)
        btn.background, btn.indicator, btn.icon, btn.caption = bg, ind, icon, cap
        btn:SetScript("OnClick", function() Shell.SelectPage(key) end)
        navButtons[key] = btn
        y = y + 40
    end

    -- Sidebar bottom quick controls
    local modeBtn = Widgets.Button(sidebar, SIDEBAR_WIDTH - 14, 26, "形态：极简监控", function()
        if Safe.inCombat() then Safe.print("战斗中无法切换形态"); return end
        local cur = DB.GetHUDMode()
        DB.SetHUDMode(cur == "monitorOnly" and "fullBronze" or "monitorOnly")
        updateChrome()
        Shell.RefreshActivePage()
    end)
    modeBtn:SetPoint("BOTTOMLEFT", 7, 74)
    f.modeQuickBtn = modeBtn

    local layoutBtn = Widgets.Button(sidebar, SIDEBAR_WIDTH - 14, 26, "移动位置", function()
        LayoutEdit.Toggle()
        updateChrome()
    end)
    layoutBtn:SetPoint("BOTTOMLEFT", 7, 42)
    f.layoutBtn = layoutBtn

    local profileBadge = Widgets.Button(sidebar, SIDEBAR_WIDTH - 14, 24, "方案：Default", function()
        Shell.SelectPage("compat")
    end)
    profileBadge:SetPoint("BOTTOMLEFT", 7, 10)
    f.profileBadge = profileBadge

    -- Viewport
    local viewport = CreateFrame("Frame", nil, f)
    viewport:SetPoint("TOPLEFT", SIDEBAR_WIDTH + 12, -32)
    viewport:SetPoint("BOTTOMRIGHT", -10, 10)
    f.viewport = viewport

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
Events.On("Shell", "LAYOUT_EDIT_CHANGED", updateChrome)
Events.On("Shell", "SETTINGS_CHANGED", function(section)
    if section == "hud" then updateChrome() end
end)
