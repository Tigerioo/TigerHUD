-- Dual-mode target-bound combo points plugin for Rogue / Cat Druid on TigerHUD.
-- Full Bronze mode: bronze orbs on Target HP bar.
-- Monitor-Only (Lulu/WA) mode: sleek 5-segment horizontal combo bar flush atop the resource bar.
local _, TigerHUD = ...
local Safe = TigerHUD.Safe
local DB = TigerHUD.DB
local ClassPlugins = TigerHUD.ClassPlugins

local MEDIA = TigerHUD.Media.BRONZE_DIR
local MAX_SLOTS, DEFAULT_SLOTS = 8, 5

local function slotCount()
    local maximum = Safe.call(GetMaxComboPoints, "player")
    if not Safe.finite(maximum) or maximum < 1 or maximum > MAX_SLOTS or maximum ~= math.floor(maximum) then
        local token = Enum and Enum.PowerType and Enum.PowerType.ComboPoints
        maximum = token and Safe.call(UnitPowerMax, "player", token) or nil
    end
    if Safe.finite(maximum) and maximum >= 1 and maximum <= MAX_SLOTS and maximum == math.floor(maximum) then
        return maximum
    end
    return DEFAULT_SLOTS
end

local function createOrbSlot(parent, index, count)
    local size, gap = 16, 4
    local total = count * size + (count - 1) * gap
    local slot = CreateFrame("Frame", nil, parent)
    slot:SetSize(size, size)
    slot:SetPoint("LEFT", parent, "CENTER", -total / 2 + (index - 1) * (size + gap), 0)
    local back = slot:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetTexture(MEDIA .. "OrbFill.tga")
    back:SetVertexColor(0.14, 0.11, 0.08, 0.92)
    local fill = slot:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT", 2, -2)
    fill:SetPoint("BOTTOMRIGHT", -2, 2)
    fill:SetTexture(MEDIA .. "OrbFill.tga")
    fill:SetVertexColor(0.95, 0.72, 0.18, 1)
    fill:Hide()
    local rim = slot:CreateTexture(nil, "OVERLAY")
    rim:SetAllPoints()
    rim:SetTexture(MEDIA .. "OrbRing.tga")
    rim:SetVertexColor(0.84, 0.68, 0.42, 0.95)
    slot.fill = fill
    return slot
end

local function createBarSegment(parent, index, count, totalW)
    local gap = 3
    local segW = math.floor((totalW - (count - 1) * gap) / count)
    local actualW = segW * count + (count - 1) * gap
    local startX = math.floor((totalW - actualW) / 2)
    local seg = CreateFrame("Frame", nil, parent)
    seg:SetSize(segW, 8)
    seg:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", startX + (index - 1) * (segW + gap), 0)
    local border = seg:CreateTexture(nil, "BACKGROUND")
    border:SetAllPoints()
    border:SetColorTexture(0.02, 0.02, 0.02, 0.95)
    local bg = seg:CreateTexture(nil, "BACKGROUND", nil, 1)
    bg:SetPoint("TOPLEFT", 1, -1)
    bg:SetPoint("BOTTOMRIGHT", -1, 1)
    bg:SetColorTexture(0.12, 0.10, 0.08, 0.88)
    local fill = seg:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMRIGHT", -1, 1)
    fill:SetTexture(MEDIA .. "BarFill.tga")
    fill:SetVertexColor(0.96, 0.78, 0.22, 1)
    fill:Hide()
    seg.fill = fill
    return seg
end

local function attachHUDCombo(hud)
    if not hud or not hud.target then return false end
    local class = Safe.playerClass()
    if class ~= "ROGUE" and class ~= "DRUID" then return false end

    local fullHolder = CreateFrame("Frame", nil, hud.fullLayer or hud)
    fullHolder:SetSize(160, 18)
    fullHolder:SetPoint("TOP", hud.target, "TOP", 0, 2)
    fullHolder:EnableMouse(false)

    local monHolder = CreateFrame("Frame", nil, hud.monitorLayer or hud)
    monHolder:SetSize(376, 8)
    monHolder:EnableMouse(false)
    monHolder:Hide()

    local orbSlots, barSegs, orbCount, barCount, barWidth = {}, {}, 0, 0, 0

    local function ensureOrbSlots(targetCount)
        if orbCount == targetCount then return end
        for _, slot in ipairs(orbSlots) do slot:Hide() end
        orbSlots, orbCount = {}, targetCount
        for i = 1, orbCount do orbSlots[i] = createOrbSlot(fullHolder, i, orbCount) end
    end

    local function ensureBarSegs(targetCount, width)
        if barCount == targetCount and barWidth == width then return end
        for _, seg in ipairs(barSegs) do seg:Hide() end
        barSegs, barCount, barWidth = {}, targetCount, width
        monHolder:SetSize(width, 8)
        for i = 1, barCount do barSegs[i] = createBarSegment(monHolder, i, barCount, width) end
    end

    local function activeClass()
        local c = Safe.playerClass()
        if c == "ROGUE" then return true end
        if c ~= "DRUID" then return false end
        local power = Safe.call(UnitPowerType, "player")
        return Safe.finite(power) and power == 3
    end

    local function points()
        local value = Safe.call(GetComboPoints, "player", "target")
        if Safe.finite(value) and value >= 0 and value <= MAX_SLOTS then return math.floor(value) end
        local token = Enum and Enum.PowerType and Enum.PowerType.ComboPoints
        local power = token and Safe.call(UnitPower, "player", token) or nil
        if Safe.finite(power) and power >= 0 and power <= MAX_SLOTS then return math.floor(power) end
    end

    local function update()
        local pluginEnabled = not DB or DB.Get("hud", "showClassPlugins", true) ~= false
        if not pluginEnabled or not hud:IsShown() or not activeClass() then
            fullHolder:Hide(); monHolder:Hide(); return
        end
        local isMonitor = hud.activeMode == "monitorOnly"
        local hasTarget = Safe.call(UnitExists, "target") == true
        local current = hasTarget and points() or 0
        if not current then current = 0 end
        local maxPts = math.max(slotCount(), current)

        if isMonitor then
            fullHolder:Hide()
            local w = hud.monitorWidth or 376
            ensureBarSegs(maxPts, w)
            monHolder:ClearAllPoints()
            if hud.compactResource and hud.compactResource:IsShown() then
                monHolder:SetPoint("BOTTOMLEFT", hud.compactResource, "TOPLEFT", 0, 2)
            else
                monHolder:SetPoint("BOTTOMLEFT", hud, "TOPLEFT", 0, 2)
            end
            -- In Lulu/WA style, show empty dark frame segments while in combat or targeting so the silhouette stays rock steady!
            local showBar = hasTarget or Safe.inCombat() or current > 0
            monHolder:SetShown(showBar)
            if showBar then
                local isMax = current >= maxPts and current > 0
                for i, seg in ipairs(barSegs) do
                    if i <= current then
                        if isMax then
                            seg.fill:SetVertexColor(1.00, 0.56, 0.16, 1)
                        elseif i == maxPts then
                            seg.fill:SetVertexColor(0.98, 0.64, 0.20, 1)
                        else
                            seg.fill:SetVertexColor(0.96, 0.80, 0.24, 1)
                        end
                        seg.fill:Show()
                    else
                        seg.fill:Hide()
                    end
                end
            end
        else
            monHolder:Hide()
            if not hasTarget then fullHolder:Hide(); return end
            ensureOrbSlots(maxPts)
            fullHolder:Show()
            for i, slot in ipairs(orbSlots) do
                if i <= current then slot.fill:Show() else slot.fill:Hide() end
            end
        end
    end

    local events = CreateFrame("Frame")
    for _, event in ipairs({"PLAYER_ENTERING_WORLD", "PLAYER_TARGET_CHANGED", "UNIT_POWER_UPDATE",
        "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER", "UPDATE_SHAPESHIFT_FORM", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED"}) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", function(_, event, unit)
        if event:match("^UNIT_") and (not Safe.readable(unit) or unit ~= "player") then return end
        update()
    end)
    hud:HookScript("OnShow", update)
    hud.tftCombo = fullHolder
    hud.compactCombo = monHolder
    hud.updateComboPoints = update
    update()
    return true
end

TigerHUD.attachHUDCombo = attachHUDCombo

ClassPlugins.Register({
    id = "comboPoints",
    class = {"ROGUE", "DRUID"},
    title = "目标连击点显示（双形态）",
    attach = attachHUDCombo,
    onHUDStateChanged = function(hud)
        if hud and type(hud.updateComboPoints) == "function" then hud.updateComboPoints() end
    end,
    onModeChanged = function(hud)
        if hud and type(hud.updateComboPoints) == "function" then hud.updateComboPoints() end
    end,
})

TigerHUD.Module.Register("classPlugins.combo", {domain = "combat", title = "连击点插件", isEnabled = function() return true end})
