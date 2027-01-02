-- Dual-mode target-bound combo points plugin for Rogue / Cat Druid on TigerHUD.
-- Full Bronze mode: forged-bronze arched jewel crown hugging the upper rim of the center orb.
-- Monitor-Only (Lulu/WA) mode: beveled glowing horizontal combo strip flush atop the resource bar.
local _, TigerHUD = ...
local Safe = TigerHUD.Safe
local DB = TigerHUD.DB
local ClassPlugins = TigerHUD.ClassPlugins

local MEDIA = TigerHUD.Media.BRONZE_DIR
local TEX_SOCKET = MEDIA .. "ComboGemSocket.tga"
local TEX_FILL   = MEDIA .. "ComboGemFill.tga"
local TEX_GLOW   = MEDIA .. "ComboGemGlow.tga"
local TEX_BAR    = MEDIA .. "BarFill.tga"

local MAX_SLOTS, DEFAULT_SLOTS = 8, 5
local ARC_RADIUS = 69
local DEG_TO_RAD = math.pi / 180

-- Dynamic color progression curve (peripheral-vision readability: gold -> amber -> blazing orange -> crimson)
local COLOR_STEP = {
    {1.00, 0.90, 0.36}, -- 1: solar gold
    {1.00, 0.78, 0.22}, -- 2: rich amber gold
    {1.00, 0.62, 0.14}, -- 3: molten amber
    {1.00, 0.42, 0.10}, -- 4: blazing orange
    {1.00, 0.18, 0.14}, -- 5: finisher crimson
}
local COLOR_MAX = {1.00, 0.18, 0.14}
local COLOR_HIGH = {1.00, 0.42, 0.10}
local RIM_IDLE = {0.02, 0.02, 0.02, 0.96}
local RIM_LIT = {0.58, 0.44, 0.22, 0.95}
local RIM_MAX = {1.00, 0.38, 0.20, 0.98}

local function comboColor(index, current, maxPts)
    if current >= maxPts and current > 0 then
        return COLOR_MAX[1], COLOR_MAX[2], COLOR_MAX[3]
    end
    if maxPts >= 2 and current == maxPts - 1 and current >= 3 then
        return COLOR_HIGH[1], COLOR_HIGH[2], COLOR_HIGH[3]
    end
    local c = COLOR_STEP[index] or COLOR_STEP[#COLOR_STEP]
    return c[1], c[2], c[3]
end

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

local function arcGeometry(index, total)
    -- Graceful stepped diadem sizing: keystone gem at center is largest & crowns the orb
    local center = (total + 1) * 0.5
    local distFromCenter = math.abs(index - center)
    local size
    if total <= 5 then
        local halfSpan = (total <= 1) and 0 or (total == 5 and 40 or math.min(36, (total - 1) * 18))
        local angle = 90 + (center - index) * (total <= 1 and 0 or (halfSpan / ((total - 1) * 0.5)))
        if distFromCenter < 0.25 then size = 26
        elseif distFromCenter < 1.25 then size = 23
        else size = 21 end
        return angle, size
    end
    local halfSpan = math.min(48, 36 + (total - 5) * 4)
    local step = (halfSpan * 2) / (total - 1)
    local angle = 90 + halfSpan - (index - 1) * step
    if distFromCenter < 0.6 then size = 21
    elseif distFromCenter < 1.6 then size = 19
    else size = 17 end
    return angle, size
end

local function createGemSlot(parent)
    local slot = CreateFrame("Frame", nil, parent)
    slot:SetSize(24, 24)
    slot:EnableMouse(false)

    -- Soft radial additive bloom behind the socket (expands ~1.95x socket size)
    local glow = slot:CreateTexture(nil, "BACKGROUND")
    glow:SetPoint("CENTER", slot, "CENTER", 0, 0)
    glow:SetSize(46, 46)
    glow:SetTexture(TEX_GLOW)
    if type(glow.SetBlendMode) == "function" then glow:SetBlendMode("ADD") end
    glow:SetVertexColor(1.0, 0.78, 0.22, 0.55)
    glow:Hide()

    -- Forged bronze beveled diamond socket with dark obsidian recessed cavity
    local socket = slot:CreateTexture(nil, "BORDER")
    socket:SetAllPoints()
    socket:SetTexture(TEX_SOCKET)

    -- Faceted white crystal fill tinted dynamically by combo tier
    local fill = slot:CreateTexture(nil, "ARTWORK")
    fill:SetAllPoints()
    fill:SetTexture(TEX_FILL)
    fill:SetVertexColor(1.0, 0.78, 0.22, 1.0)
    fill:Hide()

    -- Crisp additive inner sheen flare triggered on point gain / 5-point max
    local flare = slot:CreateTexture(nil, "OVERLAY")
    flare:SetAllPoints()
    flare:SetTexture(TEX_GLOW)
    if type(flare.SetBlendMode) == "function" then flare:SetBlendMode("ADD") end
    flare:SetVertexColor(1.0, 0.92, 0.68, 0.0)
    flare:Hide()

    slot.glow = glow
    slot.socket = socket
    slot.fill = fill
    slot.flare = flare
    slot.baseSize = 24
    slot:Hide()
    return slot
end

local function createBarSegment(parent)
    local seg = CreateFrame("Frame", nil, parent)
    seg:SetSize(72, 10)
    seg:EnableMouse(false)

    -- Subtle additive under-glow bleeding softly into the 4px margin when lit
    local glow = seg:CreateTexture(nil, "BACKGROUND", nil, -1)
    glow:SetPoint("TOPLEFT", -3, 3)
    glow:SetPoint("BOTTOMRIGHT", 3, -3)
    glow:SetTexture(TEX_GLOW)
    if type(glow.SetBlendMode) == "function" then glow:SetBlendMode("ADD") end
    glow:SetVertexColor(1.0, 0.78, 0.22, 0.45)
    glow:Hide()

    -- Crisp dark iron frame + bronze inner edge highlight
    local border = seg:CreateTexture(nil, "BACKGROUND")
    border:SetAllPoints()
    border:SetColorTexture(RIM_IDLE[1], RIM_IDLE[2], RIM_IDLE[3], RIM_IDLE[4])

    local bg = seg:CreateTexture(nil, "BACKGROUND", nil, 1)
    bg:SetPoint("TOPLEFT", 1, -1)
    bg:SetPoint("BOTTOMRIGHT", -1, 1)
    bg:SetColorTexture(0.09, 0.075, 0.065, 0.95)

    local fill = seg:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMRIGHT", -1, 1)
    fill:SetTexture(TEX_BAR)
    fill:SetVertexColor(1.0, 0.78, 0.22, 1.0)
    fill:Hide()

    -- Razor specular top glint giving flat WA bars tactile depth
    local sheen = seg:CreateTexture(nil, "OVERLAY")
    sheen:SetPoint("TOPLEFT", fill, "TOPLEFT", 0, 0)
    sheen:SetPoint("TOPRIGHT", fill, "TOPRIGHT", 0, 0)
    sheen:SetHeight(2)
    sheen:SetColorTexture(1.0, 0.97, 0.88, 0.36)
    sheen:Hide()

    seg.glow = glow
    seg.border = border
    seg.fill = fill
    seg.sheen = sheen
    seg:Hide()
    return seg
end

local function attachHUDCombo(hud)
    if not hud or not hud.target then return false end
    local class = Safe.playerClass()
    if class ~= "ROGUE" and class ~= "DRUID" then return false end

    -- Full Bronze: anchor crown directly to the center resource orb (same hero throne as Warrior stance crest),
    -- strictly ABOVE the orb fill, SwingTimerRing, and both health bars so ZERO occlusion ever happens!
    local crownParent = hud.primary or hud.fullExtrasLayer or hud.fullLayer or hud
    local fullHolder = CreateFrame("Frame", nil, crownParent)
    fullHolder:SetSize(128, 96)
    if hud.primary then
        fullHolder:SetPoint("BOTTOM", hud.primary, "CENTER", 0, 0)
        local baseLvl = (hud.primary.fill and type(hud.primary.fill.GetFrameLevel) == "function" and hud.primary.fill:GetFrameLevel())
            or (type(hud.primary.GetFrameLevel) == "function" and hud.primary:GetFrameLevel())
        if Safe.finite(baseLvl) and type(fullHolder.SetFrameLevel) == "function" then
            fullHolder:SetFrameLevel(baseLvl + 7)
        end
    else
        fullHolder:SetPoint("TOP", hud.target, "TOP", 0, 12)
    end
    fullHolder:EnableMouse(false)
    fullHolder:Hide()

    local monHolder = CreateFrame("Frame", nil, hud.monitorLayer or hud)
    monHolder:SetSize(376, 10)
    monHolder:EnableMouse(false)
    monHolder:Hide()

    local orbSlots, barSegs, orbCount, barCount, barWidth = {}, {}, 0, 0, 0
    local prevCurrent = 0
    local animActive, popStart, pulsePhase = false, 0, 0
    local popFromIndex = 0
    local animMode = nil
    local animIsMax = false

    local function applyGemScale(slot, mult)
        local sz = slot.baseSize * mult
        slot:SetSize(sz, sz)
        slot.glow:SetSize(sz * 1.95, sz * 1.95)
    end

    local function ensureOrbSlots(targetCount)
        if orbCount == targetCount then return end
        orbCount = targetCount
        for i = 1, orbCount do
            local slot = orbSlots[i]
            if not slot then
                slot = createGemSlot(fullHolder)
                orbSlots[i] = slot
            end
            local angleDeg, sz = arcGeometry(i, orbCount)
            local rad = angleDeg * DEG_TO_RAD
            local gx = math.cos(rad) * ARC_RADIUS
            local gy = math.sin(rad) * ARC_RADIUS
            slot.baseSize = sz
            applyGemScale(slot, 1.0)
            slot:ClearAllPoints()
            slot:SetPoint("CENTER", fullHolder, "BOTTOM", gx, gy)
            slot:Show()
        end
        for i = orbCount + 1, #orbSlots do
            orbSlots[i]:Hide()
        end
    end

    local function ensureBarSegs(targetCount, width)
        if barCount == targetCount and barWidth == width then return end
        barCount, barWidth = targetCount, width
        monHolder:SetSize(width, 10)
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
            seg:SetSize(segW, 10)
            seg:ClearAllPoints()
            seg:SetPoint("BOTTOMLEFT", monHolder, "BOTTOMLEFT", startX + (i - 1) * (segW + gap), 0)
            seg:Show()
        end
        for i = barCount + 1, #barSegs do
            barSegs[i]:Hide()
        end
    end

    local function stopAnim()
        if not animActive then return end
        animActive = false
        fullHolder:SetScript("OnUpdate", nil)
        monHolder:SetScript("OnUpdate", nil)
        for i = 1, orbCount do
            local s = orbSlots[i]
            if s then
                applyGemScale(s, 1.0)
                s.flare:Hide()
            end
        end
    end

    local function onAnimTick(_, delta)
        if not animActive then return end
        local now = type(GetTime) == "function" and Safe.call(GetTime) or 0
        if not Safe.finite(now) then now = 0 end
        local dt = (Safe.finite(delta) and delta > 0 and delta < 0.2) and delta or 0.016
        local popAge = now - popStart
        local popping = (popFromIndex > 0) and (popAge >= 0 and popAge < 0.20)

        if animMode == "full" then
            if not fullHolder:IsShown() then stopAnim(); return end
            pulsePhase = pulsePhase + dt * 4.2
            local pulse = animIsMax and (0.70 + 0.30 * math.sin(pulsePhase)) or 1.0
            for i = 1, orbCount do
                local s = orbSlots[i]
                if i >= popFromIndex and popping then
                    local t = popAge / 0.20
                    local ease = 1.0 - t
                    applyGemScale(s, 1.0 + 0.26 * ease * ease)
                    s.flare:SetVertexColor(1.0, 0.94, 0.72, 0.78 * ease)
                    s.flare:Show()
                elseif i >= popFromIndex and popFromIndex > 0 then
                    applyGemScale(s, 1.0)
                    s.flare:Hide()
                end
                if animIsMax then
                    local r, g, b = COLOR_MAX[1], COLOR_MAX[2], COLOR_MAX[3]
                    s.glow:SetVertexColor(r, g, b, 0.88 * pulse)
                end
            end
            if not popping and popFromIndex > 0 then popFromIndex = 0 end
            if not popping and not animIsMax then stopAnim() end
        else
            if not monHolder:IsShown() then stopAnim(); return end
            pulsePhase = pulsePhase + dt * 4.2
            local pulse = animIsMax and (0.68 + 0.32 * math.sin(pulsePhase)) or 1.0
            if animIsMax then
                local r, g, b = COLOR_MAX[1], COLOR_MAX[2], COLOR_MAX[3]
                for i = 1, barCount do
                    barSegs[i].glow:SetVertexColor(r, g, b, 0.72 * pulse)
                end
            else
                stopAnim()
            end
        end
    end

    local function syncAnim(mode, current, maxPts, gained)
        local isMax = current >= maxPts and current > 0
        if gained then
            popStart = type(GetTime) == "function" and (Safe.call(GetTime) or 0) or 0
            popFromIndex = math.max(1, prevCurrent + 1)
        elseif not isMax then
            popFromIndex = 0
        end
        animMode = mode
        animIsMax = isMax
        local needTick = isMax or (mode == "full" and popFromIndex > 0)
        if needTick then
            animActive = true
            if mode == "full" then
                monHolder:SetScript("OnUpdate", nil)
                fullHolder:SetScript("OnUpdate", onAnimTick)
            else
                fullHolder:SetScript("OnUpdate", nil)
                monHolder:SetScript("OnUpdate", onAnimTick)
            end
        else
            stopAnim()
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
            stopAnim()
            fullHolder:Hide(); monHolder:Hide()
            prevCurrent = 0
            return
        end
        local isMonitor = hud.activeMode == "monitorOnly"
        local hasTarget = Safe.call(UnitExists, "target") == true
        local current = hasTarget and points() or 0
        if not current then current = 0 end
        local maxPts = math.max(slotCount(), current)
        local isMax = current >= maxPts and current > 0
        local gained = (current > prevCurrent) and (current > 0)
        local showBar = hasTarget or Safe.inCombat() or current > 0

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
            monHolder:SetShown(showBar)
            if showBar then
                local rim = isMax and RIM_MAX or (current > 0 and RIM_LIT or RIM_IDLE)
                local glowA = isMax and 0.72 or (current >= maxPts - 1 and current >= 3 and 0.56 or 0.42)
                for i = 1, barCount do
                    local seg = barSegs[i]
                    if i <= current then
                        local r, g, b = comboColor(i, current, maxPts)
                        seg.fill:SetVertexColor(r, g, b, 1.0)
                        seg.glow:SetVertexColor(r, g, b, glowA)
                        seg.border:SetColorTexture(rim[1], rim[2], rim[3], rim[4])
                        seg.fill:Show()
                        seg.sheen:Show()
                        seg.glow:Show()
                    else
                        seg.border:SetColorTexture(RIM_IDLE[1], RIM_IDLE[2], RIM_IDLE[3], RIM_IDLE[4])
                        seg.fill:Hide()
                        seg.sheen:Hide()
                        seg.glow:Hide()
                    end
                end
                syncAnim("monitor", current, maxPts, gained)
            else
                stopAnim()
            end
        else
            monHolder:Hide()
            if not showBar then
                stopAnim()
                fullHolder:Hide()
                prevCurrent = current
                return
            end
            ensureOrbSlots(maxPts)
            fullHolder:Show()
            local glowA = isMax and 0.88 or (current >= maxPts - 1 and current >= 3 and 0.68 or 0.54)
            for i = 1, orbCount do
                local slot = orbSlots[i]
                if i <= current then
                    local r, g, b = comboColor(i, current, maxPts)
                    slot.fill:SetVertexColor(r, g, b, 1.0)
                    slot.glow:SetVertexColor(r, g, b, glowA)
                    slot.fill:Show()
                    slot.glow:Show()
                else
                    slot.fill:Hide()
                    slot.glow:Hide()
                    slot.flare:Hide()
                    applyGemScale(slot, 1.0)
                end
            end
            syncAnim("full", current, maxPts, gained)
        end
        prevCurrent = current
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
    hud:HookScript("OnHide", stopAnim)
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
