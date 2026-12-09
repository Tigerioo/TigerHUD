-- Dual-mode Warrior stance indicator plugin for TigerHUD.
-- Full Bronze: 80x48 crest atop center orb. Monitor-Only (Lulu/WA): sleek 18x18 emblem inside resource bar left cap.
local _, TigerHUD = ...
local Safe = TigerHUD.Safe
local DB = TigerHUD.DB
local ClassPlugins = TigerHUD.ClassPlugins

local MEDIA = TigerHUD.Media.BRONZE_DIR
local WARRIOR_STANCES = {[2457] = true, [71] = true, [2458] = true}

local function activeStanceTexture()
    if type(GetNumShapeshiftForms) ~= "function" or type(GetShapeshiftFormInfo) ~= "function" then return nil end
    local count = Safe.call(GetNumShapeshiftForms)
    if not Safe.finite(count) or count ~= math.floor(count) or count < 1 or count > 100 then return nil end
    local result, found = nil, false
    for index = 1, count do
        local valid, texture, active, _, spellID = pcall(GetShapeshiftFormInfo, index)
        if not valid or not Safe.readable(active) then return nil end
        if active == true or active == 1 then
            if found or not Safe.readable(spellID) or type(spellID) ~= "number" then return nil end
            found = true
            if WARRIOR_STANCES[spellID] and Safe.readable(texture)
                and ((type(texture) == "number" and texture > 0)
                    or (type(texture) == "string" and texture ~= "")) then
                result = texture
            end
        end
    end
    return result
end

local function attachWarriorStance(hud)
    if not hud or not hud.primary or Safe.playerClass() ~= "WARRIOR" then return false end
    if hud.warriorStance then return true end

    -- Full Bronze mode crest
    local badge = CreateFrame("Frame", nil, hud.primary)
    badge:SetSize(80, 48)
    badge:SetPoint("CENTER", hud.primary, "TOP", 0, -4)
    badge:EnableMouse(false)
    if hud.primary.fill and type(hud.primary.fill.GetFrameLevel) == "function"
        and type(badge.SetFrameLevel) == "function" then
        badge:SetFrameLevel(hud.primary.fill:GetFrameLevel() + 6)
    end
    local crest = badge:CreateTexture(nil, "BACKGROUND")
    crest:SetAllPoints()
    crest:SetTexture(MEDIA .. "StanceCrest.tga")
    local icon = badge:CreateTexture(nil, "ARTWORK")
    icon:SetSize(31, 31)
    icon:SetPoint("CENTER", badge, "CENTER", 0, 2)
    icon:SetTexCoord(0.06, 0.94, 0.06, 0.94)
    local masked = false
    if type(badge.CreateMaskTexture) == "function" and type(icon.AddMaskTexture) == "function" then
        masked = pcall(function()
            local mask = badge:CreateMaskTexture()
            mask:SetAllPoints(icon)
            mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            icon:AddMaskTexture(mask)
            badge.mask = mask
        end)
    end
    badge.icon = icon
    badge:SetAlpha(0)
    hud.warriorStance = badge

    -- Monitor-Only compact stance emblem inside resource bar left edge
    local miniParent = hud.compactResource or hud.monitorLayer or hud
    local mini = CreateFrame("Frame", nil, miniParent)
    mini:SetSize(18, 18)
    mini:SetPoint("LEFT", miniParent, "LEFT", 2, 0)
    mini:EnableMouse(false)
    if type(miniParent.GetFrameLevel) == "function" then
        mini:SetFrameLevel(miniParent:GetFrameLevel() + 10)
    end
    local miniBg = mini:CreateTexture(nil, "BACKGROUND")
    miniBg:SetAllPoints()
    miniBg:SetColorTexture(0.05, 0.04, 0.03, 0.95)
    local miniIcon = mini:CreateTexture(nil, "ARTWORK")
    miniIcon:SetPoint("TOPLEFT", 1, -1)
    miniIcon:SetPoint("BOTTOMRIGHT", -1, 1)
    miniIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local miniRim = mini:CreateTexture(nil, "OVERLAY")
    miniRim:SetAllPoints()
    miniRim:SetTexture(MEDIA .. "SlotFrame.tga")
    miniRim:SetVertexColor(0.88, 0.72, 0.36, 0.95)
    mini.icon = miniIcon
    mini:Hide()
    hud.warriorStanceMini = mini

    local function update()
        local enabled = not DB or DB.Get("hud", "showClassPlugins", true) ~= false
        local texture = enabled and activeStanceTexture()
        local isMonitor = hud.activeMode == "monitorOnly"
        if isMonitor then
            badge:SetAlpha(0)
            if texture and hud.compactResource and hud.compactResource:IsShown() and pcall(miniIcon.SetTexture, miniIcon, texture) then
                mini:Show()
            else
                mini:Hide()
            end
        else
            mini:Hide()
            if texture and masked and pcall(icon.SetTexture, icon, texture) then
                badge:SetAlpha(1)
            else
                badge:SetAlpha(0)
            end
        end
    end

    local events = CreateFrame("Frame")
    for _, event in ipairs({"PLAYER_ENTERING_WORLD", "UPDATE_SHAPESHIFT_FORM", "UPDATE_SHAPESHIFT_FORMS",
        "SPELLS_CHANGED", "PLAYER_REGEN_ENABLED"}) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", update)
    if type(hud.HookScript) == "function" then hud:HookScript("OnShow", update) end
    badge.events = events
    hud.updateWarriorStance = update
    update()
    return true
end

TigerHUD.attachWarriorStance = attachWarriorStance

ClassPlugins.Register({
    id = "warriorStance",
    class = "WARRIOR",
    title = "战士当前姿态徽记（双形态）",
    attach = attachWarriorStance,
    onHUDStateChanged = function(hud)
        if hud and type(hud.updateWarriorStance) == "function" then hud.updateWarriorStance() end
    end,
    onModeChanged = function(hud)
        if hud and type(hud.updateWarriorStance) == "function" then hud.updateWarriorStance() end
    end,
})

TigerHUD.Module.Register("classPlugins.stance", {
    domain = "combat",
    title = "战士姿态徽章",
    isEnabled = function()
        return Safe.playerClass() == "WARRIOR" and (not DB or DB.Get("hud", "showClassPlugins", true) ~= false)
    end,
})
