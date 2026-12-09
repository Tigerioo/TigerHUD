-- Lightweight Layout Edit Mode for TigerHUD: unlock/lock, alignment crosshair grid, and one-click reset.
local _, TigerHUD = ...
local Safe = TigerHUD.Safe
local Events = TigerHUD.Events

local LayoutEdit = {}
TigerHUD.LayoutEdit = LayoutEdit

local registry = {}
local order = {}
local editing = false
local gridShown = true
local banner, gridFrame

function LayoutEdit.Register(id, spec)
    if type(id) ~= "string" or type(spec) ~= "table" then return false end
    spec.id = id
    if not registry[id] then order[#order + 1] = id end
    registry[id] = spec
    return true
end

function LayoutEdit.List()
    local list = {}
    for _, id in ipairs(order) do list[#list + 1] = registry[id] end
    return list
end

function LayoutEdit.IsEditing()
    return editing
end

function LayoutEdit.SnapCenterX(dx, threshold)
    if not Safe.finite(dx) then return dx, false end
    local snap = threshold or 10
    if math.abs(dx) <= snap then return 0, true end
    return dx, false
end

local function ensureGrid()
    if gridFrame then return gridFrame end
    local ok, f = pcall(function()
        local g = CreateFrame("Frame", "TigerHUDLayoutGrid", UIParent)
        g:SetAllPoints(UIParent)
        g:SetFrameStrata("BACKGROUND")
        g:EnableMouse(false)
        local w = Safe.call(UIParent.GetWidth, UIParent) or 1920
        local h = Safe.call(UIParent.GetHeight, UIParent) or 1080
        local step = 64
        local cx, cy = w / 2, h / 2
        local vCenter = g:CreateTexture(nil, "BACKGROUND")
        vCenter:SetColorTexture(1, 0.82, 0.25, 0.35)
        vCenter:SetSize(2, h)
        vCenter:SetPoint("CENTER", g, "CENTER", 0, 0)
        local hCenter = g:CreateTexture(nil, "BACKGROUND")
        hCenter:SetColorTexture(1, 0.82, 0.25, 0.35)
        hCenter:SetSize(w, 2)
        hCenter:SetPoint("CENTER", g, "CENTER", 0, 0)
        for dx = step, math.floor(cx), step do
            for _, sign in ipairs({-1, 1}) do
                local l = g:CreateTexture(nil, "BACKGROUND")
                l:SetColorTexture(0.75, 0.58, 0.26, 0.14)
                l:SetSize(1, h)
                l:SetPoint("CENTER", g, "CENTER", sign * dx, 0)
            end
        end
        for dy = step, math.floor(cy), step do
            for _, sign in ipairs({-1, 1}) do
                local l = g:CreateTexture(nil, "BACKGROUND")
                l:SetColorTexture(0.75, 0.58, 0.26, 0.14)
                l:SetSize(w, 1)
                l:SetPoint("CENTER", g, "CENTER", 0, sign * dy)
            end
        end
        g:Hide()
        return g
    end)
    if ok and f then gridFrame = f end
    return gridFrame
end

local function createBanner()
    local f = CreateFrame("Frame", "TigerHUDLayoutBanner", UIParent)
    f:SetSize(540, 42)
    f:SetPoint("TOP", UIParent, "TOP", 0, -24)
    f:SetFrameStrata("DIALOG")
    f:EnableMouse(true)
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.10, 0.075, 0.055, 0.95)
    local borderTop = f:CreateTexture(nil, "BORDER")
    borderTop:SetPoint("TOPLEFT"); borderTop:SetPoint("TOPRIGHT"); borderTop:SetHeight(1)
    borderTop:SetColorTexture(0.76, 0.57, 0.26, 0.95)
    local borderBottom = f:CreateTexture(nil, "BORDER")
    borderBottom:SetPoint("BOTTOMLEFT"); borderBottom:SetPoint("BOTTOMRIGHT"); borderBottom:SetHeight(1)
    borderBottom:SetColorTexture(0.76, 0.57, 0.26, 0.95)

    local text = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    text:SetPoint("LEFT", 14, 0)
    text:SetText("TigerHUD 布局编辑模式")
    f.text = text

    local function makeBtn(xOffset, width, caption, onClick)
        local b = CreateFrame("Button", nil, f)
        b:SetSize(width, 24)
        b:SetPoint("RIGHT", xOffset, 0)
        local bbg = b:CreateTexture(nil, "BACKGROUND")
        bbg:SetAllPoints(); bbg:SetColorTexture(0.22, 0.16, 0.10, 0.96)
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(); hl:SetColorTexture(0.9, 0.67, 0.25, 0.22)
        local label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        label:SetPoint("CENTER"); label:SetText(caption)
        b.caption = label
        b:SetScript("OnClick", onClick)
        return b
    end

    makeBtn(-12, 86, "完成并锁定", function() LayoutEdit.SetEditing(false) end)
    makeBtn(-104, 72, "全部复位", function() LayoutEdit.ResetAll() end)
    f.gridBtn = makeBtn(-182, 74, "隐藏网格", function()
        gridShown = not gridShown
        local g = ensureGrid()
        if g then g:SetShown(editing and gridShown) end
        f.gridBtn.caption:SetText(gridShown and "隐藏网格" or "显示网格")
    end)
    f:Hide()
    return f
end

function LayoutEdit.SetEditing(enable)
    enable = enable == true
    if enable and Safe.inCombat() then return false, "战斗中无法进入布局编辑模式" end
    if not enable and Safe.inCombat() then
        Events.RunOutOfCombat("LayoutEdit.Lock", function() LayoutEdit.SetEditing(false) end)
    end
    editing = enable
    local activeCount = 0
    for _, id in ipairs(order) do
        local item = registry[id]
        if item and type(item.setUnlocked) == "function" then
            if enable then
                local enabled = type(item.isEnabled) ~= "function" or Safe.call(item.isEnabled) == true
                if enabled then
                    local ok, res = pcall(item.setUnlocked, true)
                    if ok and res ~= false then activeCount = activeCount + 1 end
                end
            else
                pcall(item.setUnlocked, false)
            end
        end
    end
    local g = ensureGrid()
    if enable then
        if not banner then banner = createBanner() end
        banner.text:SetText(activeCount > 0
            and ("TigerHUD 布局编辑 · 已解锁 " .. activeCount .. " 个框体")
            or "TigerHUD 布局编辑 · 暂无已启用的可移动框体")
        banner:Show()
        if g then g:SetShown(gridShown) end
    else
        if banner then banner:Hide() end
        if g then g:Hide() end
    end
    Events.Emit("LAYOUT_EDIT_CHANGED", editing)
    return true
end

function LayoutEdit.Toggle()
    return LayoutEdit.SetEditing(not editing)
end

function LayoutEdit.ResetAll()
    if Safe.inCombat() then return false, "战斗中无法复位布局" end
    for _, id in ipairs(order) do
        local item = registry[id]
        if item and type(item.reset) == "function" then
            pcall(item.reset)
        end
    end
    Events.Emit("LAYOUT_EDIT_CHANGED", editing)
    return true
end

Events.RegisterEvent("LayoutEdit", "PLAYER_REGEN_DISABLED", function()
    if editing then
        editing = false
        if banner then banner:Hide() end
        if gridFrame then gridFrame:Hide() end
        Events.RunOutOfCombat("LayoutEdit.LockAfterCombat", function()
            for _, id in ipairs(order) do
                local item = registry[id]
                if item and type(item.setUnlocked) == "function" then pcall(item.setUnlocked, false) end
            end
            Events.Emit("LAYOUT_EDIT_CHANGED", false)
        end)
        Events.Emit("LAYOUT_EDIT_CHANGED", false)
    end
end)
