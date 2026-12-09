-- Lightweight target details; all unit data remains client-provided.
local _, toolbox = ...
local Safe = toolbox.Safe
local DB = toolbox.DB
local MEDIA = toolbox.Media.BRONZE_DIR
-- Player debuffs center on the left wing of the 48-pixel player health panel;
-- Target ordinary buffs and misc debuffs tuck compactly above/below the right-wing ToT
-- so Zones 2, 4, and 6 remain 100% unobstructed.
local DEBUFF_SIZE, DEBUFF_SPACING, DEBUFF_COUNT = 32, 4, 4
local TARGET_DEBUFF_SIZE, TARGET_DEBUFF_SPACING = 28, 3
local DEBUFF_TOP_OFFSET = (DEBUFF_SIZE - 48) / 2
local BUFF_SIZE, BUFF_SPACING, BUFF_COUNT = 24, 3, 4

local readable, call, tableOK, field, finite = Safe.readable, Safe.call2, Safe.tableOK, Safe.field, Safe.finite

local function createAuraCooldown(parent, relative)
    local cooldown = CreateFrame("Cooldown", nil, parent, "CooldownFrameTemplate")
    cooldown:SetAllPoints(relative)
    if type(cooldown.SetDrawEdge) == "function" then cooldown:SetDrawEdge(false) end
    if type(cooldown.SetDrawSwipe) == "function" then cooldown:SetDrawSwipe(false) end
    if type(cooldown.SetHideCountdownNumbers) == "function" then cooldown:SetHideCountdownNumbers(false) end
    cooldown:EnableMouse(false)
    return cooldown
end

local function clearAuraCooldown(cooldown)
    if type(cooldown.Clear) == "function" then pcall(cooldown.Clear, cooldown)
    elseif type(cooldown.SetCooldown) == "function" then pcall(cooldown.SetCooldown, cooldown, 0, 0) end
end

local function updateAuraCooldown(cooldown, unit, aura)
    clearAuraCooldown(cooldown)
    local id = field(aura, "auraInstanceID")
    if finite(id) and C_UnitAuras and type(C_UnitAuras.GetAuraDuration) == "function"
        and type(cooldown.SetCooldownFromDurationObject) == "function" then
        local ok, duration = pcall(C_UnitAuras.GetAuraDuration, unit, id)
        if ok and (not readable(duration) or duration ~= nil)
            and pcall(cooldown.SetCooldownFromDurationObject, cooldown, duration) then return end
    end
    local duration, expires = field(aura, "duration"), field(aura, "expirationTime")
    if finite(duration) and duration > 0 and finite(expires) and expires > 0
        and type(cooldown.SetCooldown) == "function" then
        pcall(cooldown.SetCooldown, cooldown, expires - duration, duration)
    end
end

function toolbox.attachHUDTargetState(hud)
    if not hud or not hud.target or not hud.player then return false, "单位框不可用" end
    if hud.targetState then return true end
    if type(UnitExists) ~= "function" or type(UnitLevel) ~= "function"
        or (type(UnitFullName) ~= "function" and type(UnitName) ~= "function") then
        return false, "目标信息接口不可用"
    end
    local events = CreateFrame("Frame")
    local canUnitEvent = type(events.RegisterUnitEvent) == "function"
    local function regEvent(ev, u1, u2)
        if u1 and canUnitEvent then
            return pcall(events.RegisterUnitEvent, events, ev, u1, u2)
        end
        return pcall(events.RegisterEvent, events, ev)
    end
    for _, spec in ipairs({
        {"PLAYER_TARGET_CHANGED"},
        {"PLAYER_ENTERING_WORLD"},
        {"UNIT_NAME_UPDATE", "target"},
        {"UNIT_LEVEL", "target"},
    }) do
        local ok, result = regEvent(spec[1], spec[2], spec[3])
        if not ok or result == false then
            if type(events.UnregisterAllEvents) == "function" then pcall(events.UnregisterAllEvents, events) end
            return false, "目标信息事件不可用"
        end
    end
    local auraEventsAvailable = false
    for _, spec in ipairs({
        {"UNIT_CLASSIFICATION_CHANGED", "target"},
        {"UNIT_FACTION", "target"},
        {"UNIT_FLAGS", "target"},
        {"UNIT_CONNECTION", "target"},
        {"UNIT_AURA", "target", "player"},
        {"PLAYER_REGEN_ENABLED"},
    }) do
        local ok, result = regEvent(spec[1], spec[2], spec[3])
        if spec[1] == "UNIT_AURA" then auraEventsAvailable = ok and result ~= false end
    end
    local state = CreateFrame("Frame", nil, hud.fullExtrasLayer or hud)
    state:SetAllPoints(hud)
    state:EnableMouse(false)
    local targetPanel = hud.target:GetParent()
    if not targetPanel then return false, "目标框不可用" end
    local icons = {}
    for i = 1, BUFF_COUNT do
        local slot = CreateFrame("Frame", nil, state)
        slot:SetSize(BUFF_SIZE, BUFF_SIZE)
        -- Right wing, tucked directly above compact ToT (zero overlap with Zone 6 or Zone 4).
        slot:SetPoint("BOTTOMLEFT", targetPanel, "RIGHT", 8 + (i - 1) * (BUFF_SIZE + BUFF_SPACING), 17)
        slot:EnableMouse(true)
        if type(slot.SetMouseClickEnabled) == "function" then slot:SetMouseClickEnabled(false) end
        local image = slot:CreateTexture(nil, "ARTWORK")
        image:SetPoint("TOPLEFT", 2, -2)
        image:SetPoint("BOTTOMRIGHT", -2, 2)
        local border = slot:CreateTexture(nil, "OVERLAY")
        border:SetAllPoints(slot)
        border:SetTexture(MEDIA .. "SlotFrame.tga")
        slot:SetScript("OnEnter", function(self)
            if not GameTooltip or not self.auraIndex then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            local method = GameTooltip.SetUnitBuff or GameTooltip.SetUnitAura
            if type(method) == "function" and pcall(method, GameTooltip, "target", self.auraIndex, "HELPFUL") then
                GameTooltip:Show()
            else GameTooltip:Hide() end
        end)
        slot:SetScript("OnLeave", function(self)
            if GameTooltip and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
        end)
        slot:Hide()
        icons[i] = {frame = slot, image = image}
    end
    state.icons = icons
    local debuffs = {player = {}, target = {}}
    for _, unit in ipairs({"player", "target"}) do
        local sz = (unit == "player") and DEBUFF_SIZE or TARGET_DEBUFF_SIZE
        local sp = (unit == "player") and DEBUFF_SPACING or TARGET_DEBUFF_SPACING
        for i = 1, DEBUFF_COUNT do
            local slot = CreateFrame("Frame", nil, state)
            slot:SetSize(sz, sz)
            if unit == "player" then
                local offset = 8 + (i - 1) * (sz + sp)
                slot:SetPoint("TOPRIGHT", hud.player, "TOPLEFT", -offset, DEBUFF_TOP_OFFSET)
            else
                -- Right wing, tucked directly below compact ToT (core debuffs live in Zone 2 above Zone 4).
                local offset = 8 + (i - 1) * (sz + sp)
                slot:SetPoint("TOPLEFT", targetPanel, "RIGHT", offset, -17)
            end
            slot:EnableMouse(true)
            if type(slot.SetMouseClickEnabled) == "function" then slot:SetMouseClickEnabled(false) end
            slot.unit = unit
            local image = slot:CreateTexture(nil, "ARTWORK")
            image:SetPoint("TOPLEFT", 3, -3)
            image:SetPoint("BOTTOMRIGHT", -3, 3)
            if type(image.SetTexCoord) == "function" then image:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
            local border = slot:CreateTexture(nil, "OVERLAY")
            border:SetAllPoints(slot)
            border:SetTexture(MEDIA .. "SlotFrame.tga")
            border:SetVertexColor(0.95, 0.36, 0.28, 1)
            local cooldown = createAuraCooldown(slot, image)
            slot:SetScript("OnEnter", function(self)
                if not GameTooltip or not self.auraIndex then return end
                GameTooltip:SetOwner(self, self.unit == "player" and "ANCHOR_LEFT" or "ANCHOR_RIGHT")
                local method = GameTooltip.SetUnitDebuff or GameTooltip.SetUnitAura
                if type(method) == "function" and pcall(method, GameTooltip, self.unit, self.auraIndex, "HARMFUL") then
                    GameTooltip:Show()
                else GameTooltip:Hide() end
            end)
            slot:SetScript("OnLeave", function(self)
                if GameTooltip and (type(GameTooltip.IsOwned) ~= "function" or GameTooltip:IsOwned(self)) then
                    GameTooltip:Hide()
                end
            end)
            slot:Hide()
            debuffs[unit][i] = {frame = slot, image = image, border = border, cooldown = cooldown}
        end
    end
    state.debuffs = debuffs
    local targetAuraContainer, targetBuffContainer
    local targetAuraSetupAttempted = false
    local function setupTargetAuraContainer()
        if targetAuraSetupAttempted or targetAuraContainer then return end
        if type(InCombatLockdown) == "function" and InCombatLockdown() then return end
        targetAuraSetupAttempted = true
        -- This Blizzard module may not be loaded yet on older clients. Failure
        -- is harmless: creating the template below will fall back if unavailable.
        if C_AddOns and type(C_AddOns.IsAddOnLoaded) == "function"
            and type(C_AddOns.LoadAddOn) == "function" then
            local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, "Blizzard_AuraContainer")
            if ok and not loaded then pcall(C_AddOns.LoadAddOn, "Blizzard_AuraContainer") end
        end
        -- Build behind a hidden parent so a failed setup cannot overlap the fallback.
        local holder = CreateFrame("Frame", nil, state)
        holder:Hide()
        holder:SetAllPoints(state)
        local initialized = false
        local ok, container = pcall(function()
            local frame = CreateFrame("AuraContainer", nil, holder, "CustomAuraContainerTemplate")
            assert(type(frame.AddAuraGroup) == "function" and type(frame.SetUnit) == "function"
                and type(frame.SetEnabled) == "function")
            frame:SetPoint("TOPLEFT", targetPanel, "RIGHT", 8, -17)
            frame:SetFlowLayoutAnchorPoint("TOPLEFT")
            frame:SetFlowLayoutGrowthDirection(1, -1)
            frame:SetFlowLayoutMaximumLineSize(DEBUFF_COUNT * TARGET_DEBUFF_SIZE + (DEBUFF_COUNT - 1) * TARGET_DEBUFF_SPACING)
            frame:AddAuraGroup("debuffs", "HARMFUL", {
                maxFrameCount = DEBUFF_COUNT,
                layout = {elementWidth = TARGET_DEBUFF_SIZE, elementHeight = TARGET_DEBUFF_SIZE, elementSpacing = TARGET_DEBUFF_SPACING},
                initializeFrame = function(button)
                    button:SetSize(TARGET_DEBUFF_SIZE, TARGET_DEBUFF_SIZE)
                    button:EnableMouse(true)
                    if type(button.SetMouseClickEnabled) == "function" then button:SetMouseClickEnabled(false) end
                    if type(button.EnableMouseMotion) == "function" then button:EnableMouseMotion(true) end
                    if type(button.SetHideTooltipInCombat) == "function" then button:SetHideTooltipInCombat(false) end
                    local image = button:CreateTexture(nil, "ARTWORK")
                    image:SetPoint("TOPLEFT", button, "TOPLEFT", 2, -2)
                    image:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -2, 2)
                    image:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                    local border = button:CreateTexture(nil, "OVERLAY")
                    border:SetAllPoints(button)
                    border:SetTexture(MEDIA .. "SlotFrame.tga")
                    button:SetIcon(image)
                    if type(button.SetDurationCooldown) == "function" then
                        -- A timer incompatibility must not disable the target aura container.
                        pcall(function()
                            local cooldown = createAuraCooldown(button, image)
                            button:SetDurationCooldown(cooldown)
                        end)
                    end
                    initialized = true
                end,
            })
            assert(initialized)
            frame:SetUnit("target")
            frame:SetEnabled(true)
            return frame
        end)
        if ok then
            targetAuraContainer = container
            for _, icon in ipairs(debuffs.target) do
                icon.frame.auraIndex = nil
                icon.frame:Hide()
                clearAuraCooldown(icon.cooldown)
            end
            holder:Show()
        end
        local buffHolder = CreateFrame("Frame", nil, state)
        buffHolder:SetAllPoints(state); buffHolder:Hide()
        local buffInitialized = false
        local buffOK, buffs = pcall(function()
            local frame = CreateFrame("AuraContainer", nil, buffHolder, "CustomAuraContainerTemplate")
            assert(type(frame.AddAuraGroup) == "function" and type(frame.SetUnit) == "function"
                and type(frame.SetEnabled) == "function")
            frame:SetPoint("BOTTOMLEFT", targetPanel, "RIGHT", 8, 17)
            frame:SetFlowLayoutAnchorPoint("BOTTOMLEFT")
            frame:SetFlowLayoutGrowthDirection(1, 1)
            frame:SetFlowLayoutMaximumLineSize(BUFF_COUNT * BUFF_SIZE + (BUFF_COUNT - 1) * BUFF_SPACING)
            frame:AddAuraGroup("buffs", "HELPFUL", {
                maxFrameCount = BUFF_COUNT,
                layout = {elementWidth = BUFF_SIZE, elementHeight = BUFF_SIZE, elementSpacing = BUFF_SPACING},
                initializeFrame = function(button)
                    button:SetSize(BUFF_SIZE, BUFF_SIZE)
                    button:EnableMouse(true)
                    if type(button.SetMouseClickEnabled) == "function" then button:SetMouseClickEnabled(false) end
                    if type(button.EnableMouseMotion) == "function" then button:EnableMouseMotion(true) end
                    if type(button.SetHideTooltipInCombat) == "function" then button:SetHideTooltipInCombat(false) end
                    local image = button:CreateTexture(nil, "ARTWORK")
                    image:SetPoint("TOPLEFT", 2, -2); image:SetPoint("BOTTOMRIGHT", -2, 2)
                    image:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                    local border = button:CreateTexture(nil, "OVERLAY")
                    border:SetAllPoints(button); border:SetTexture(MEDIA .. "SlotFrame.tga")
                    button:SetIcon(image)
                    buffInitialized = true
                end,
            })
            assert(buffInitialized)
            frame:SetUnit("target")
            frame:SetEnabled(true)
            return frame
        end)
        if buffOK and buffs then targetBuffContainer = buffs; buffHolder:Show() end
    end
    local auraStatus = state:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    auraStatus:SetPoint("BOTTOMLEFT", targetPanel, "RIGHT", 8, 17)
    auraStatus:SetText("")
    state.auraStatus = auraStatus

    local function clearAuras()
        for _, icon in ipairs(icons) do
            if GameTooltip and GameTooltip:IsOwned(icon.frame) then GameTooltip:Hide() end
            icon.frame.auraIndex = nil
            icon.frame:Hide()
        end
        auraStatus:SetText("")
    end

    local function updateDebuffs(unit)
        local slots = debuffs[unit]
        for _, icon in ipairs(slots) do
            if GameTooltip and (type(GameTooltip.IsOwned) ~= "function" or GameTooltip:IsOwned(icon.frame)) then
                GameTooltip:Hide()
            end
            icon.frame.auraIndex = nil
            icon.frame:Hide()
            clearAuraCooldown(icon.cooldown)
        end
        if unit == "target" and targetAuraContainer then return end
        local exists = call(UnitExists, unit)
        if not readable(exists) or exists ~= true or not auraEventsAvailable
            or not C_UnitAuras or type(C_UnitAuras.GetAuraDataByIndex) ~= "function" then return end
        for index = 1, #slots do
            local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, index, "HARMFUL")
            if not ok or not readable(aura) or aura == nil or not tableOK(aura) then break end
            local texture = field(aura, "icon")
            if (type(texture) == "number" and texture > 0) or (type(texture) == "string" and texture ~= "") then
                slots[index].image:SetTexture(texture)
                slots[index].frame.auraIndex = index
                updateAuraCooldown(slots[index].cooldown, unit, aura)
                slots[index].cooldown:Show()
                slots[index].frame:Show()
            end
        end
    end

    local function updateAuras()
        clearAuras()
        if targetBuffContainer then return end
        if not auraEventsAvailable or not C_UnitAuras or type(C_UnitAuras.GetAuraDataByIndex) ~= "function" then
            auraStatus:SetText("状态未知")
            return
        end
        local count, limited = 0, false
        for _, filter in ipairs({"HELPFUL"}) do
            for index = 1, BUFF_COUNT do
                local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "target", index, filter)
                if not ok or not readable(aura) then limited = true; break end
                if aura == nil then break end
                if not tableOK(aura) then limited = true; break end
                local texture = field(aura, "icon")
                if (type(texture) == "number" and texture > 0) or (type(texture) == "string" and texture ~= "") then
                    count = count + 1
                    icons[count].image:SetTexture(texture)
                    icons[count].frame.auraIndex = index
                    icons[count].frame:Show()
                else
                    limited = true
                end
            end
        end
        if limited then auraStatus:SetText(count == 0 and "状态未知" or "部分未知") end
    end

    local function update()
        local exists = call(UnitExists, "target")
        if not readable(exists) or exists ~= true then
            clearAuras()
            updateDebuffs("target")
            return
        end
        updateAuras()
        updateDebuffs("target")
    end

    events:SetScript("OnEvent", function(_, event, unit)
        if event == "PLAYER_REGEN_ENABLED" then setupTargetAuraContainer() end
        if not state:IsVisible() then return end
        -- The unit token stays "target" across target changes; ask the client
        -- container to rebuild rather than reading or hiding its restricted frames.
        if event == "PLAYER_TARGET_CHANGED" and targetAuraContainer then
            pcall(targetAuraContainer.UpdateAllAuras, targetAuraContainer)
        end
        if event == "PLAYER_TARGET_CHANGED" and targetBuffContainer then
            pcall(targetBuffContainer.UpdateAllAuras, targetBuffContainer)
        end
        if event == "UNIT_AURA" and readable(unit) and unit == "player" then
            updateDebuffs("player")
            return
        end
        if event:match("^UNIT_") and (not readable(unit) or unit ~= "target") then return end
        update()
        if event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_REGEN_ENABLED" then updateDebuffs("player") end
    end)
    if type(state.HookScript) == "function" then
        state:HookScript("OnShow", function()
            update()
            updateDebuffs("player")
        end)
    end
    hud.targetState = state
    toolbox.onTargetServiceChanged = update
    setupTargetAuraContainer()
    update()
    updateDebuffs("player")
    return true
end

toolbox.Module.Register("unitFrames.targetState", {
    domain = "combat",
    title = "目标状态与放大光环",
    isEnabled = function()
        return DB and DB.GetHUDMode() == "fullBronze" and DB.Get("hud", "showTargetExtras", true) ~= false
    end,
})
