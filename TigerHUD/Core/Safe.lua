-- Shared secret-value, combat, protection, and client API safety primitives.
-- Single source of truth for Interface 16001 (WoW: Forever) defensive checks.
local _, TigerHUD = ...

local Safe = {}
TigerHUD.Safe = Safe

function Safe.readable(value)
    if type(issecretvalue) ~= "function" then return true end
    local ok, secret = pcall(issecretvalue, value)
    return ok and not secret
end

function Safe.call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, ...)
    if ok and Safe.readable(value) then return value end
end

function Safe.call2(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if not ok then return nil end
    return a, b
end

function Safe.callRaw(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d = pcall(fn, ...)
    if ok then return a, b, c, d end
end

function Safe.tableOK(value)
    if not Safe.readable(value) or type(value) ~= "table" then return false end
    if type(canaccesstable) ~= "function" then return true end
    local ok, allowed = pcall(canaccesstable, value)
    return ok and Safe.readable(allowed) and allowed == true
end

function Safe.field(value, key)
    if not Safe.readable(value) or (type(value) ~= "table" and type(value) ~= "userdata") then return nil end
    local ok, result = pcall(function() return value[key] end)
    if ok and Safe.readable(result) then return result end
end

function Safe.fieldOK(value, key)
    if not Safe.readable(value) or (type(value) ~= "table" and type(value) ~= "userdata") then return nil, false end
    local ok, result = pcall(function() return value[key] end)
    if ok and Safe.readable(result) then return result, true end
    return nil, false
end

function Safe.finite(value)
    return Safe.readable(value) and type(value) == "number" and value == value
        and value > -math.huge and value < math.huge
end

function Safe.validID(id)
    return Safe.finite(id) and id > 0 and id == math.floor(id)
end

function Safe.inCombat()
    if type(InCombatLockdown) ~= "function" then return true end
    local ok, locked = pcall(InCombatLockdown)
    if not ok or not Safe.readable(locked) then return true end
    return locked ~= nil and locked ~= false
end

function Safe.text(value, fallback)
    if not Safe.readable(value) or type(value) ~= "string" then return fallback or "" end
    local cleaned = value:gsub("|", "||"):gsub("[\r\n]", " ")
    if cleaned == "" and fallback ~= nil then return fallback end
    return cleaned
end

function Safe.safeObject(object)
    if not Safe.readable(object) or not object then return false end
    local ok, forbidden = pcall(function()
        if type(object.IsForbidden) == "function" then return object:IsForbidden() end
        return false
    end)
    return ok and Safe.readable(forbidden) and not forbidden
end

function Safe.isProtected(object)
    if not Safe.safeObject(object) then return true end
    if type(object.IsProtected) ~= "function" then return false end
    local ok, protected = pcall(object.IsProtected, object)
    if not ok or not Safe.readable(protected) then return true end
    return protected == true
end

function Safe.playerGUID()
    local guid = Safe.call(UnitGUID, "player")
    if type(guid) == "string" and guid:match("^Player%-") then return guid end
end

function Safe.playerClass()
    if type(UnitClass) ~= "function" then return nil, nil end
    local ok, localized, token = pcall(UnitClass, "player")
    if ok and Safe.readable(token) and type(token) == "string" and token ~= "" then
        return token, Safe.readable(localized) and localized or token
    end
end

function Safe.playerKey()
    local name = Safe.call(UnitName, "player")
    local realm = Safe.call(GetRealmName)
    if type(name) == "string" and name ~= "" then
        if type(realm) == "string" and realm ~= "" then return name .. "-" .. realm end
        return name
    end
end

function Safe.isAddonLoaded(name)
    local fn = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    if type(fn) ~= "function" then return false end
    local ok, loaded = pcall(fn, name)
    return ok and Safe.readable(loaded) and (loaded == true or loaded == 1)
end

function Safe.getVersion(addonName)
    local function read(fn)
        if type(fn) ~= "function" then return nil end
        local ok, value = pcall(fn, addonName, "Version")
        if ok and Safe.readable(value) and type(value) == "string" and value ~= "" then
            return Safe.text(value)
        end
    end
    return read(C_AddOns and C_AddOns.GetAddOnMetadata) or read(GetAddOnMetadata)
end

function Safe.print(text)
    local msg = "|cffffd100[TigerHUD]|r " .. tostring(text or "")
    if DEFAULT_CHAT_FRAME and type(DEFAULT_CHAT_FRAME.AddMessage) == "function" then
        pcall(DEFAULT_CHAT_FRAME.AddMessage, DEFAULT_CHAT_FRAME, msg)
    elseif type(print) == "function" then
        print(msg)
    end
end

local durationFormatter

function Safe.getDurationFormatter()
    if durationFormatter ~= nil then return durationFormatter or nil end
    durationFormatter = false
    if not C_StringUtil or type(C_StringUtil.CreateNumericRuleFormatter) ~= "function" then return nil end
    local rounding = Enum and Enum.NumericRuleFormatRounding or {}
    local function tryRules(rules, expect600)
        local ok, formatter = pcall(C_StringUtil.CreateNumericRuleFormatter)
        if not ok or not formatter then return nil end
        if not pcall(formatter.SetBreakpoints, formatter, rules) then return nil end
        local ok180, s180 = pcall(formatter.FormatNumber, formatter, 180)
        if not (ok180 and s180 == "3:00") then return nil end
        if expect600 ~= nil then
            local ok600, s600 = pcall(formatter.FormatNumber, formatter, 600)
            if not (ok600 and s600 == expect600) then return nil end
        end
        return formatter
    end
    local extended = tryRules({
        {threshold = 0, format = ""},
        {threshold = 0.000001, step = 1, rounding = rounding.Up or 1, format = "%d"},
        {threshold = 60, step = 1, rounding = rounding.Up or 1, format = "%d:%02d",
            components = {{div = 60, step = 1, rounding = rounding.Down or 2},
                {mod = 60, step = 1, rounding = rounding.Down or 2}}},
        {threshold = 180.000001, step = 60, rounding = rounding.Up or 1, format = "%dm",
            components = {{div = 60, step = 1, rounding = rounding.Up or 1}}},
        {threshold = 3600.000001, step = 3600, rounding = rounding.Up or 1, format = "%dh",
            components = {{div = 3600, step = 1, rounding = rounding.Up or 1}}},
    }, "10m")
    durationFormatter = extended or tryRules({
        {threshold = 0, format = ""},
        {threshold = 0.000001, step = 1, rounding = rounding.Up or 1, format = "%d"},
        {threshold = 60, step = 1, rounding = rounding.Up or 1, format = "%d:%02d",
            components = {{div = 60, step = 1, rounding = rounding.Down or 2},
                {mod = 60, step = 1, rounding = rounding.Down or 2}}},
        {threshold = 180.000001, format = ""},
    }, "") or false
    return durationFormatter or nil
end
