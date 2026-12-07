-- Bidirectional Crowd-Control (Self + Target) and Stealth Tracker for TigerHUD (dual-mode aware).
local _, TigerHUD = ...
local Safe = TigerHUD.Safe
local DB = TigerHUD.DB

local Control = {}
TigerHUD.Control = Control

local HARD_CONTROL = {
    STUN = true, STUN_MECHANIC = true, FEAR = true, FEAR_MECHANIC = true,
    CONFUSE = true, INCAPACITATE = true, CHARM = true, POSSESS = true,
    PACIFYSILENCE = true, ROOT = true, SILENCE = true,
}

local function timedEffect(kind, name, expiration, clock)
    local now = Safe.call(GetTime)
    local ends = Safe.finite(expiration) and expiration or nil
    if ends and Safe.finite(now) and ends <= now then return end
    if not ends and not clock then return end
    return {kind = kind, name = name, ends = ends, clock = clock}
end

local function auraEffect(unit, filter, kind)
    if not C_UnitAuras or type(C_UnitAuras.GetUnitAuraInstanceIDs) ~= "function" then return end
    local ids = Safe.call(C_UnitAuras.GetUnitAuraInstanceIDs, unit, filter)
    if not Safe.tableOK(ids) then return end
    for _, id in ipairs(ids) do
        local aura = Safe.call(C_UnitAuras.GetAuraDataByAuraInstanceID, unit, id)
        local name, expiration
        if Safe.tableOK(aura) then
            name = Safe.field(aura, "name")
            expiration = Safe.field(aura, "expirationTime")
        end
        local clock = C_UnitAuras.GetAuraDuration and Safe.callRaw(C_UnitAuras.GetAuraDuration, unit, id)
        local effect = timedEffect(kind, type(name) == "string" and name or nil, expiration, clock)
        if effect then return effect end
    end
end

local function playerLoss()
    local api = C_LossOfControl
    if not api or type(api.GetActiveLossOfControlDataCount) ~= "function" then return end
    local count = Safe.call(api.GetActiveLossOfControlDataCount)
    if not Safe.finite(count) then return end
    for index = 1, count do
        local data = Safe.call(api.GetActiveLossOfControlData, index)
        local locType = Safe.tableOK(data) and Safe.field(data, "locType")
        if type(locType) == "string" and HARD_CONTROL[locType] then
            local remaining = Safe.field(data, "timeRemaining")
            local now = Safe.call(GetTime)
            local ends = (Safe.finite(remaining) and Safe.finite(now)) and (now + remaining) or nil
            local spellID = Safe.field(data, "spellID")
            local name = Safe.validID(spellID) and C_Spell and Safe.call(C_Spell.GetSpellName, spellID)
            local clock = api.GetActiveLossOfControlDuration and Safe.callRaw(api.GetActiveLossOfControlDuration, "player", index)
            local effect = timedEffect("Self", type(name) == "string" and name or nil, ends, clock)
            if effect then return effect end
        end
    end
end

local function available(reader, ...)
    local ok, value = pcall(reader, ...)
    if ok then return value end
end

local function selfEffect()
    return available(auraEffect, "player", "HARMFUL|CROWD_CONTROL", "Self") or available(playerLoss)
end

local function targetEffect()
    if Safe.call(UnitExists, "target") == true and Safe.call(UnitCanAttack, "player", "target") == true then
        return available(auraEffect, "target", "HARMFUL|PLAYER|CROWD_CONTROL", "Target")
    end
end

function Control.GetCurrentEffect()
    local selfCC = DB.Get("hud", "selfCC", true) == true
    local targetCC = DB.Get("hud", "targetCC", true) == true
    local selfFirst = DB.Get("hud", "selfCCFirst", true) == true
    if selfCC and selfFirst then
        local effect = selfEffect()
        if effect then return effect end
    end
    if targetCC then
        local effect = targetEffect()
        if effect then return effect end
    end
    if selfCC and not selfFirst then
        return selfEffect()
    end
end

function Control.IsStealthed()
    local state = Safe.call(IsStealthed)
    return state == true
end
