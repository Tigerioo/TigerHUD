-- A secure, compact unit frame attached to the target health bar.
local _, toolbox = ...
local Safe = toolbox.Safe
local DB = toolbox.DB
local MEDIA = toolbox.Media.BRONZE_DIR

local readable, call, finite, tableOK, field = Safe.readable, Safe.callRaw, Safe.finite, Safe.tableOK, Safe.field
local TOT_AURA_COUNT = 3
local TOT_AURA_SIZE = 13

local function updateToTAuraRow(slots, filter)
    if not slots then return end
    for i = 1, #slots do
        local s = slots[i]
        if GameTooltip and (type(GameTooltip.IsOwned) ~= "function" or GameTooltip:IsOwned(s.frame)) then
            GameTooltip:Hide()
        end
        s.frame.auraIndex = nil
        s.frame:Hide()
    end
    if not C_UnitAuras or type(C_UnitAuras.GetAuraDataByIndex) ~= "function" then return end
    for index = 1, #slots do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "targettarget", index, filter)
        if not ok or not readable(aura) or aura == nil or not tableOK(aura) then break end
        local texture = field(aura, "icon")
        if (type(texture) == "number" and texture > 0) or (type(texture) == "string" and texture ~= "") then
            slots[index].icon:SetTexture(texture)
            slots[index].frame.auraIndex = index
            slots[index].frame:Show()
        end
    end
end

local function update(panel)
    local unit, bar = "targettarget", panel.bar
    local exists = call(UnitExists, unit)
    if readable(exists) and not exists then
        updateToTAuraRow(panel.buffSlots, "HELPFUL")
        updateToTAuraRow(panel.debuffSlots, "HARMFUL")
        return
    end

    local name, second = call(UnitFullName, unit)
    if readable(name) and (type(name) ~= "string" or name == "") then name, second = call(UnitName, unit) end
    if not readable(name) then
        if not pcall(panel.name.SetText, panel.name, name) then panel.name:SetText("") end
    elseif type(name) == "string" and name ~= "" then
        local self = call(UnitIsUnit, unit, "player")
        local surname = call(GetCVarBool, "UnitSurnameOwn")
        if not (readable(self) and self == true and readable(surname) and surname == false)
            and readable(second) and type(second) == "string" and second ~= "" then
            name = name .. " " .. second
        end
        panel.name:SetText(name)
    else panel.name:SetText("") end

    local isPlayer = call(UnitIsPlayer, unit)
    local colored = false
    if readable(isPlayer) and isPlayer == true then
        local _, class = call(UnitClass, unit)
        local color = readable(class) and type(class) == "string" and type(RAID_CLASS_COLORS) == "table" and RAID_CLASS_COLORS[class]
        if type(color) == "table" and finite(color.r) and finite(color.g) and finite(color.b) then
            bar:SetStatusBarColor(color.r, color.g, color.b, 1); colored = true
        end
    elseif readable(isPlayer) and type(UnitSelectionColor) == "function" then
        local ok, r, g, b = pcall(UnitSelectionColor, unit)
        if ok and pcall(bar.SetStatusBarColor, bar, r, g, b, 1) then colored = true end
    end
    if not colored then bar:SetStatusBarColor(0.55, 0.55, 0.55, 1) end

    local current, maximum = call(UnitHealth, unit), call(UnitHealthMax, unit)
    if not pcall(function() bar:SetMinMaxValues(0, maximum); bar:SetValue(current) end) then
        bar:SetMinMaxValues(0, 1); bar:SetValue(0)
    end
    if finite(current) and finite(maximum) and maximum > 0 then
        panel.health:SetText(string.format("%d%%", math.max(0, math.min(100, math.floor(current / maximum * 100 + 0.5)))))
    else
        local curve = CurveConstants and CurveConstants.ScaleTo100
        if not curve or type(UnitHealthPercent) ~= "function" or not pcall(function()
            panel.health:SetFormattedText("%.0f%%", UnitHealthPercent(unit, true, curve))
        end) then panel.health:SetText("") end
    end
    updateToTAuraRow(panel.buffSlots, "HELPFUL")
    updateToTAuraRow(panel.debuffSlots, "HARMFUL")
end

function toolbox.attachTargetOfTarget(hud)
    if not hud or not hud.target or hud.targetOfTarget or type(RegisterUnitWatch) ~= "function" then return false end
    if type(InCombatLockdown) ~= "function" or InCombatLockdown() then return false end

    local targetPanel = hud.target:GetParent() or hud.target
    local panel = CreateFrame("Button", nil, hud.fullExtrasLayer or hud, "SecureUnitButtonTemplate")
    panel:SetSize(126, 28)
    -- Dock cleanly to the right wing of the Target Health bar (symmetric with Player debuffs on the left wing),
    -- leaving Zone 6 (Control/Interrupts) directly below Target HP 100% unobstructed.
    panel:SetPoint("LEFT", targetPanel, "RIGHT", 8, 0)
    panel:SetAttribute("unit", "targettarget")
    panel:SetAttribute("*type1", "target")
    panel:SetAttribute("*type2", "togglemenu")
    panel:RegisterForClicks("AnyUp")

    local background = panel:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints(); background:SetTexture(MEDIA .. "BarPanel.tga")
    local bar = CreateFrame("StatusBar", nil, panel)
    bar:SetSize(116, 20); bar:SetPoint("LEFT", panel, "LEFT", 5, 0)
    bar:SetStatusBarTexture(MEDIA .. "BarFill.tga")
    bar:SetMinMaxValues(0, 1); bar:SetValue(0)
    local barBg = bar:CreateTexture(nil, "BACKGROUND")
    barBg:SetAllPoints()
    barBg:SetColorTexture(0.055, 0.048, 0.044, 0.92)
    local gloss = bar:CreateTexture(nil, "ARTWORK", nil, 2)
    gloss:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0)
    gloss:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, 0)
    gloss:SetHeight(8)
    gloss:SetColorTexture(1, 1, 1, 0.08)
    panel.bar = bar
    local hover = panel:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints(bar)
    hover:SetColorTexture(1, 0.93, 0.72, 0.12)
    panel:SetScript("OnEnter", function(self)
        if not GameTooltip or call(UnitExists, "targettarget") ~= true then return end
        if type(GameTooltip_SetDefaultAnchor) == "function" then
            pcall(GameTooltip_SetDefaultAnchor, GameTooltip, self)
        else
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        end
        if type(GameTooltip.SetUnit) == "function" then
            pcall(GameTooltip.SetUnit, GameTooltip, "targettarget")
        end
        GameTooltip:Show()
    end)
    panel:SetScript("OnLeave", function(self)
        if GameTooltip and (type(GameTooltip.IsOwned) ~= "function" or GameTooltip:IsOwned(self)) then
            GameTooltip:Hide()
        end
    end)

    local function makeAuraRow(yOffset, filter, rB, gB, bB)
        local row = {}
        for i = 1, TOT_AURA_COUNT do
            local slot = CreateFrame("Frame", nil, panel)
            slot:SetSize(TOT_AURA_SIZE, TOT_AURA_SIZE)
            slot:SetPoint("LEFT", panel, "RIGHT", 4 + (i - 1) * (TOT_AURA_SIZE + 2), yOffset)
            slot:EnableMouse(true)
            if type(slot.SetMouseClickEnabled) == "function" then slot:SetMouseClickEnabled(false) end
            local bg = slot:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints(); bg:SetColorTexture(rB, gB, bB, 0.95)
            local icon = slot:CreateTexture(nil, "ARTWORK")
            icon:SetPoint("TOPLEFT", 1, -1); icon:SetPoint("BOTTOMRIGHT", -1, 1)
            icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            slot:SetScript("OnEnter", function(self)
                if not GameTooltip or not self.auraIndex then return end
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                local method = (filter == "HELPFUL" and GameTooltip.SetUnitBuff)
                    or (filter == "HARMFUL" and GameTooltip.SetUnitDebuff)
                    or GameTooltip.SetUnitAura
                if type(method) == "function" and pcall(method, GameTooltip, "targettarget", self.auraIndex, filter) then
                    GameTooltip:Show()
                else
                    GameTooltip:Hide()
                end
            end)
            slot:SetScript("OnLeave", function(self)
                if GameTooltip and (type(GameTooltip.IsOwned) ~= "function" or GameTooltip:IsOwned(self)) then
                    GameTooltip:Hide()
                end
            end)
            slot:Hide()
            row[i] = {frame = slot, icon = icon}
        end
        return row
    end
    panel.buffSlots = makeAuraRow(7, "HELPFUL", 0.38, 0.62, 0.34)
    panel.debuffSlots = makeAuraRow(-7, "HARMFUL", 0.78, 0.24, 0.18)
    local name = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    name:SetPoint("RIGHT", bar, "RIGHT", -5, 0); name:SetWidth(74); name:SetJustifyH("RIGHT")
    if type(name.SetWordWrap) == "function" then name:SetWordWrap(false) end
    if type(name.SetMaxLines) == "function" then name:SetMaxLines(1) end
    name:SetShadowColor(0, 0, 0, 1); name:SetShadowOffset(1, -1)
    panel.name = name
    local health = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    health:SetPoint("LEFT", bar, "LEFT", 7, 0)
    health:SetShadowColor(0, 0, 0, 1); health:SetShadowOffset(1, -1)
    panel.health = health

    local events = CreateFrame("Frame", nil, hud)
    local canUnitEvent = type(events.RegisterUnitEvent) == "function"
    events:RegisterEvent("PLAYER_ENTERING_WORLD")
    events:RegisterEvent("PLAYER_TARGET_CHANGED")
    if canUnitEvent then
        pcall(events.RegisterUnitEvent, events, "UNIT_TARGET", "target")
        for _, event in ipairs({"UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_NAME_UPDATE", "UNIT_FACTION", "UNIT_FLAGS", "UNIT_CONNECTION", "UNIT_AURA"}) do
            pcall(events.RegisterUnitEvent, events, event, "targettarget")
        end
    else
        for _, event in ipairs({"UNIT_TARGET", "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_NAME_UPDATE", "UNIT_FACTION", "UNIT_FLAGS", "UNIT_CONNECTION", "UNIT_AURA"}) do
            events:RegisterEvent(event)
        end
    end
    local elapsed = 0
    local function onToTUpdate(_, delta)
        if not panel:IsVisible() then
            events:SetScript("OnUpdate", nil)
            elapsed = 0
            return
        end
        elapsed = elapsed + (delta or 0)
        if elapsed >= 0.4 then
            elapsed = 0
            update(panel)
        end
    end
    local function syncToTTicker()
        if panel:IsVisible() and call(UnitExists, "target") == true then
            elapsed = 0
            events:SetScript("OnUpdate", onToTUpdate)
        else
            events:SetScript("OnUpdate", nil)
        end
    end
    panel:Hide()
    panel:HookScript("OnShow", function()
        update(panel)
        syncToTTicker()
    end)
    panel:HookScript("OnHide", function()
        events:SetScript("OnUpdate", nil)
    end)
    if not pcall(RegisterUnitWatch, panel) then panel:Hide(); return false end
    hud.targetOfTarget = panel

    events:SetScript("OnEvent", function(_, event, unit)
        if event == "PLAYER_TARGET_CHANGED" or event == "PLAYER_ENTERING_WORLD" then
            syncToTTicker()
        end
        if not panel:IsVisible() then
            events:SetScript("OnUpdate", nil)
            return
        end
        if event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_TARGET_CHANGED"
            or (readable(unit) and ((event == "UNIT_TARGET" and unit == "target") or unit == "targettarget")) then
            update(panel)
        end
    end)
    update(panel)
    syncToTTicker()
    return true
end

toolbox.Module.Register("unitFrames.tot", {
    domain = "combat",
    title = "目标的目标框体",
    isEnabled = function()
        return DB and DB.GetHUDMode() == "fullBronze" and DB.Get("hud", "showTargetExtras", true) ~= false
    end,
})
