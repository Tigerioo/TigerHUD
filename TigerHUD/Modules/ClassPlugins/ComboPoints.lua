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

local function createOrbSlot(parent)
    local slot = CreateFrame("Frame", nil, parent)
    slot:SetSize(16, 16)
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
    slot:Hide()
    return slot
end

local function createBarSegment(parent)
    local seg = CreateFrame("Frame", nil, parent)
    seg:SetSize(72, 8)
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
    seg:Hide()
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
        orbCount = targetCount
        local size, gap = 16, 4
        local total = orbCount * size + (orbCount - 1) * gap
        for i = 1, orbCount do
            local slot = orbSlots[i]
            if not slot then
                slot = createOrbSlot(fullHolder)
                orbSlots[i] = slot
            end
            slot:ClearAllPoints()
            slot:SetPoint("LEFT", fullHolder, "CENTER", -total / 2 + (i - 1) * (size + gap), 0)
            slot:Show()
        end
        for i = orbCount + 1, #orbSlots do
            orbSlots[i]:Hide()
        end
    end

    local function ensureBarSegs(targetCount, width)
        if barCount == targetCount and barWidth == width then return end
        barCount, barWidth = targetCount, width
        monHolder:SetSize(width, 8)
        local gap = 3
        local segW = math.max(8, math.floor((width - (barCount - 1) * gap) / barCount))
        local actualW = segW * barCount + (barCount - 1) * gap
        local startX = math.floor((width - actualW) / 2)
        for i = 1, barCount do
            local seg = barSegs[i]
            if not seg then
                seg = createBarSegment(monHolder)
                barSegs[i] = seg
            end
            seg:SetSize(segW, 8)
            seg:ClearAllPoints()
            seg:SetPoint("BOTTOMLEFT", monHolder, "BOTTOMLEFT", startX + (i - 1) * (segW + gap), 0)
            seg:Show()
        end
        for i = barCount + 1, #barSegs do
            barSegs[i]:Hide()
        end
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
                for i = 1, barCount do
                    local seg = barSegs[i]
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
            for i = 1, orbCount do
                local slot = orbSlots[i]
                if i <= current then slot.fill:Show() else slot.fill:Hide() end
            end
        end
    end

    local events = CreateFrame("Frame")
    local canUnit = type(events.RegisterUnitEvent) == "function"
    for _, event in ipairs({"PLAYER_ENTERING_WORLD", "PLAYER_TARGET_CHANGED",
        "UPDATE_SHAPESHIFT_FORM", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED"}) do
        pcall(events.RegisterEvent, events, event)
    end
    for _, uev in ipairs({"UNIT_POWER_UPDATE", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER"}) do
        if canUnit then pcall(events.RegisterUnitEvent, events, uev, "player")
        else pcall(events.RegisterEvent, events, uev) end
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

TigerHUD.Module.Register("classPlugins.combo", {
    domain = "combat",
    title = "连击点插件",
    isEnabled = function()
        local c = Safe.playerClass()
        return (c == "ROGUE" or c == "DRUID") and (not DB or DB.Get("hud", "showClassPlugins", true) ~= false)
    end,
})
