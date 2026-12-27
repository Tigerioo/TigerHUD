-- Shared secret-value, combat, protection, and client API safety primitives.
-- Single source of truth for Interface 16001 (WoW: Forever) defensive checks.
local _, TigerHUD = ...

local Safe = {}
TigerHUD.Safe = Safe

local type = type
local pcall = pcall
local tostring = tostring
local math_floor = math.floor
local math_huge = math.huge
local math_max = math.max
local math_min = math.min
local string_format = string.format

-- Reusable zero-allocation pcall helpers (eliminate per-call inline closures!)
local function indexField(t, k) return t[k] end
local function callIsForbidden(obj)
    local fn = obj.IsForbidden
    if type(fn) == "function" then return fn(obj) end
    return false
end
local function callStringFmtHealthExactPct(current, maximum, unit, curve)
    return string_format("%.0f / %.0f (%.0f%%)", current, maximum, UnitHealthPercent(unit, true, curve))
end
local function callStringFmtHealthExact(current, maximum)
    return string_format("%.0f / %.0f", current, maximum)
end
local function callSetFmtHealthExactPct(fs, current, maximum, unit, curve)
    fs:SetFormattedText("%.0f / %.0f (%.0f%%)", current, maximum, UnitHealthPercent(unit, true, curve))
end
local function callSetFmtHealthExact(fs, current, maximum)
    fs:SetFormattedText("%.0f / %.0f", current, maximum)
end
local function callSetFmtHealthAbbrevExact(fs, abbrevFn, current, maximum)
    local sc, sm = abbrevFn(current), abbrevFn(maximum)
    if sc == nil or sm == nil then error("abbrev nil") end
    if (Safe.readable(sc) and sc == "") or (Safe.readable(sm) and sm == "") then error("abbrev empty") end
    fs:SetFormattedText("%s / %s", sc, sm)
end
local function callSetFmtHealthPct(fs, unit, curve)
    fs:SetFormattedText("%.0f%%", UnitHealthPercent(unit, true, curve))
end

local cachedPlayerGUID
local cachedClassToken, cachedClassLocalized
local cachedPlayerKey

function Safe.invalidateIdentity()
    cachedPlayerGUID = nil
    cachedClassToken, cachedClassLocalized = nil, nil
    cachedPlayerKey = nil
end

local errorLog = {}
local errorIndex = {}
local errorTotalCount = 0
local MAX_ERROR_LOG = 20

function Safe.recordError(source, err)
    errorTotalCount = errorTotalCount + 1
    local src = type(source) == "string" and source or "unknown"
    local msg = tostring(err or "unknown error")
    local key = src .. ":" .. msg
    local now = type(GetTime) == "function" and select(2, pcall(GetTime)) or 0
    if type(now) ~= "number" then now = 0 end
    local existing = errorIndex[key]
    if existing then
        existing.count = existing.count + 1
        existing.lastAt = now
        return existing
    end
    local entry = {source = src, message = msg, count = 1, firstAt = now, lastAt = now}
    if #errorLog >= MAX_ERROR_LOG then
        local dropped = table.remove(errorLog, 1)
        if dropped then errorIndex[dropped.source .. ":" .. dropped.message] = nil end
    end
    errorLog[#errorLog + 1] = entry
    errorIndex[key] = entry
    return entry
end

function Safe.getErrors()
    return errorLog, errorTotalCount
end

function Safe.clearErrors()
    for i = #errorLog, 1, -1 do errorLog[i] = nil end
    for k in pairs(errorIndex) do errorIndex[k] = nil end
    errorTotalCount = 0
end

function Safe.pcallRecord(source, fn, ...)
    if type(fn) ~= "function" then return false end
    local ok, a, b, c, d = pcall(fn, ...)
    if not ok then
        Safe.recordError(source, a)
        return false
    end
    return true, a, b, c, d
end

function Safe.wrapScript(source, fn)
    if type(fn) ~= "function" then return nil end
    return function(a, b, c, d, e, f)
        local ok, err = pcall(fn, a, b, c, d, e, f)
        if not ok then
            Safe.recordError(source, err)
        end
    end
end

function Safe.hideTooltipIfOwned(owner)
    if not GameTooltip then return end
    if owner ~= nil and type(GameTooltip.IsOwned) == "function" then
        local ok, owned = pcall(GameTooltip.IsOwned, GameTooltip, owner)
        if not ok or not Safe.readable(owned) or owned ~= true then return end
    end
    if type(GameTooltip.Hide) == "function" then
        pcall(GameTooltip.Hide, GameTooltip)
    end
end

function Safe.setUnitTooltip(owner, unit, anchor, postHook)
    if not GameTooltip or not owner or type(unit) ~= "string" then return false end
    if Safe.call(UnitExists, unit) ~= true then return false end
    if type(GameTooltip.SetOwner) ~= "function" then return false end
    if not pcall(GameTooltip.SetOwner, GameTooltip, owner, anchor or "ANCHOR_RIGHT") then return false end
    if type(GameTooltip.SetUnit) == "function" then
        if not pcall(GameTooltip.SetUnit, GameTooltip, unit) then
            pcall(GameTooltip.Hide, GameTooltip)
            return false
        end
    end
    if type(postHook) == "function" then
        pcall(postHook, GameTooltip, unit)
    end
    if type(GameTooltip.Show) == "function" then
        pcall(GameTooltip.Show, GameTooltip)
    end
    return true
end

function Safe.appendUnitHealthTooltip(tip, unit)
    if not tip or type(unit) ~= "string" or type(tip.AddDoubleLine) ~= "function" then return end
    local current, maximum = Safe.call2(UnitHealth, unit), Safe.call2(UnitHealthMax, unit)
    if current == nil or maximum == nil then return end
    if Safe.readable(current) and Safe.readable(maximum) then
        if Safe.finite(current) and Safe.finite(maximum) and maximum > 0 then
            local pct = math_max(0, math_min(100, math_floor(current / maximum * 100 + 0.5)))
            pcall(tip.AddDoubleLine, tip, "生命值",
                string_format("%d / %d (%d%%)", math_floor(current + 0.5), math_floor(maximum + 0.5), pct),
                0.72, 0.92, 0.72, 1, 1, 1)
        end
        return
    end
    -- Interface 16001 Secret Values tooltip passthrough: try secret-safe string.format,
    -- then fall back to direct C++ FontString:SetFormattedText on the newly added right cell.
    local curve = CurveConstants and CurveConstants.ScaleTo100
    local hasPct = curve and type(UnitHealthPercent) == "function"
    if hasPct then
        local okFmt, formatted = pcall(callStringFmtHealthExactPct, current, maximum, unit, curve)
        if okFmt and formatted ~= nil and pcall(tip.AddDoubleLine, tip, "生命值", formatted, 0.72, 0.92, 0.72, 1, 1, 1) then
            return
        end
    end
    local okFmt, formatted = pcall(callStringFmtHealthExact, current, maximum)
    if okFmt and formatted ~= nil and pcall(tip.AddDoubleLine, tip, "生命值", formatted, 0.72, 0.92, 0.72, 1, 1, 1) then
        return
    end
    if pcall(tip.AddDoubleLine, tip, "生命值", "—", 0.72, 0.92, 0.72, 1, 1, 1) then
        local numLines = type(tip.NumLines) == "function" and Safe.call(tip.NumLines, tip)
        local tipName = type(tip.GetName) == "function" and Safe.call(tip.GetName, tip)
        local rightFS = (Safe.finite(numLines) and type(tipName) == "string") and _G[tipName .. "TextRight" .. numLines] or nil
        if rightFS and type(rightFS.SetFormattedText) == "function" then
            local updated = (hasPct and pcall(callSetFmtHealthExactPct, rightFS, current, maximum, unit, curve))
                or pcall(callSetFmtHealthExact, rightFS, current, maximum)
            if not updated then
                local abbrevFn = _G.AbbreviateNumbers
                if type(abbrevFn) == "function" then
                    updated = pcall(callSetFmtHealthAbbrevExact, rightFS, abbrevFn, current, maximum)
                end
            end
            if not updated and hasPct then
                pcall(callSetFmtHealthPct, rightFS, unit, curve)
            end
            if type(rightFS.Show) == "function" then pcall(rightFS.Show, rightFS) end
        end
    end
end

function Safe.setSpellTooltip(owner, spellID, anchor)
    if not GameTooltip or not owner or not Safe.validID(spellID) then return false end
    if type(GameTooltip.SetOwner) ~= "function" then return false end
    if not pcall(GameTooltip.SetOwner, GameTooltip, owner, anchor or "ANCHOR_TOP") then return false end
    if type(GameTooltip.SetSpellByID) == "function" and pcall(GameTooltip.SetSpellByID, GameTooltip, spellID) then
        if type(GameTooltip.Show) == "function" then pcall(GameTooltip.Show, GameTooltip) end
        return true
    end
    if type(GameTooltip.Hide) == "function" then pcall(GameTooltip.Hide, GameTooltip) end
    return false
end

function Safe.setUnitAuraTooltip(owner, unit, index, filter, anchor)
    if not GameTooltip or not owner or type(unit) ~= "string" or not Safe.validID(index) then return false end
    if type(GameTooltip.SetOwner) ~= "function" then return false end
    if not pcall(GameTooltip.SetOwner, GameTooltip, owner, anchor or "ANCHOR_RIGHT") then return false end
    local method = (filter == "HELPFUL" and GameTooltip.SetUnitBuff)
        or (filter == "HARMFUL" and GameTooltip.SetUnitDebuff)
        or GameTooltip.SetUnitAura
    if type(method) == "function" and pcall(method, GameTooltip, unit, index, filter) then
        if type(GameTooltip.Show) == "function" then pcall(GameTooltip.Show, GameTooltip) end
        return true
    end
    if type(GameTooltip.Hide) == "function" then pcall(GameTooltip.Hide, GameTooltip) end
    return false
end

function Safe.readable(value)
    local fn = issecretvalue
    if type(fn) ~= "function" then return true end
    return not fn(value)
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
    local fn = canaccesstable
    if type(fn) ~= "function" then return true end
    local allowed = fn(value)
    return Safe.readable(allowed) and allowed == true
end

function Safe.field(value, key)
    if not Safe.readable(value) then return nil end
    local tv = type(value)
    if tv ~= "table" and tv ~= "userdata" then return nil end
    local ok, result = pcall(indexField, value, key)
    if ok and Safe.readable(result) then return result end
end

function Safe.fieldOK(value, key)
    if not Safe.readable(value) then return nil, false end
    local tv = type(value)
    if tv ~= "table" and tv ~= "userdata" then return nil, false end
    local ok, result = pcall(indexField, value, key)
    if ok and Safe.readable(result) then return result, true end
    return nil, false
end

function Safe.finite(value)
    return Safe.readable(value) and type(value) == "number" and value == value
        and value > -math_huge and value < math_huge
end

function Safe.validID(id)
    return Safe.finite(id) and id > 0 and id == math_floor(id)
end

function Safe.inCombat()
    local fn = InCombatLockdown
    if type(fn) ~= "function" then return true end
    local locked = fn()
    if not Safe.readable(locked) then return true end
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
    local ok, forbidden = pcall(callIsForbidden, object)
    return ok and Safe.readable(forbidden) and not forbidden
end

function Safe.isProtected(object)
    if not Safe.safeObject(object) then return true end
    local fn = object.IsProtected
    if type(fn) ~= "function" then return false end
    local ok, protected = pcall(fn, object)
    if not ok or not Safe.readable(protected) then return true end
    return protected == true
end

function Safe.playerGUID()
    if cachedPlayerGUID then return cachedPlayerGUID end
    local guid = Safe.call(UnitGUID, "player")
    if type(guid) == "string" and guid:match("^Player%-") then
        cachedPlayerGUID = guid
        return guid
    end
end

function Safe.playerClass()
    if cachedClassToken then return cachedClassToken, cachedClassLocalized end
    local fn = UnitClass
    if type(fn) ~= "function" then return nil, nil end
    local ok, localized, token = pcall(fn, "player")
    if ok and Safe.readable(token) and type(token) == "string" and token ~= "" then
        cachedClassToken = token
        cachedClassLocalized = Safe.readable(localized) and localized or token
        return cachedClassToken, cachedClassLocalized
    end
end

function Safe.playerKey()
    if cachedPlayerKey then return cachedPlayerKey end
    local name = Safe.call(UnitName, "player")
    local realm = Safe.call(GetRealmName)
    if type(name) == "string" and name ~= "" then
        if type(realm) == "string" and realm ~= "" then
            cachedPlayerKey = name .. "-" .. realm
        else
            cachedPlayerKey = name
        end
        return cachedPlayerKey
    end
end

-- === 16001 Secret-Safe Dirty-Checked Widget Helpers ===
-- Eliminates redundant C++ widget mutations while transparently passing Secret Values through.
function Safe.setShown(obj, show)
    if not obj then return end
    local want = show == true
    local cur = obj._thShown
    if cur == nil then
        cur = obj.IsShown and (obj:IsShown() == true) or false
    end
    if cur == want then return end
    obj._thShown = want
    if want then obj:Show() else obj:Hide() end
end

function Safe.setText(fs, text)
    if not fs then return end
    if Safe.readable(text) then
        local s = text == nil and "" or text
        if fs._thText == s then return end
        fs._thText = s
        fs:SetText(s)
    else
        fs._thText = nil
        fs:SetText(text)
    end
end

function Safe.setVertexColor(tex, r, g, b, a)
    if not tex then return end
    local alpha = a == nil and 1 or a
    if tex._thR == r and tex._thG == g and tex._thB == b and tex._thA == alpha then return end
    tex._thR, tex._thG, tex._thB, tex._thA = r, g, b, alpha
    if a == nil then tex:SetVertexColor(r, g, b) else tex:SetVertexColor(r, g, b, a) end
end

function Safe.setStatusBarColor(sb, r, g, b, a)
    if not sb then return end
    local alpha = a == nil and 1 or a
    if sb._thSBR == r and sb._thSBG == g and sb._thSBB == b and sb._thSBA == alpha then return end
    sb._thSBR, sb._thSBG, sb._thSBB, sb._thSBA = r, g, b, alpha
    if a == nil then sb:SetStatusBarColor(r, g, b) else sb:SetStatusBarColor(r, g, b, a) end
end

function Safe.setTexture(tex, path)
    if not tex then return end
    if Safe.readable(path) then
        if tex._thTex == path then return end
        tex._thTex = path
        tex:SetTexture(path)
    else
        tex._thTex = nil
        tex:SetTexture(path)
    end
end

function Safe.setMinMax(sb, mn, mx)
    if not sb then return end
    if Safe.readable(mn) and Safe.readable(mx) then
        if sb._thMin == mn and sb._thMax == mx then return end
        sb._thMin, sb._thMax = mn, mx
        sb:SetMinMaxValues(mn, mx)
    else
        sb._thMin, sb._thMax = nil, nil
        sb:SetMinMaxValues(mn, mx)
    end
end

function Safe.setValue(sb, v)
    if not sb then return end
    if Safe.readable(v) then
        if sb._thVal == v then return end
        sb._thVal = v
        sb:SetValue(v)
    else
        sb._thVal = nil
        sb:SetValue(v)
    end
end

function Safe.setAlpha(obj, a)
    if not obj then return end
    if Safe.readable(a) then
        if obj._thAlpha == a then return end
        obj._thAlpha = a
        obj:SetAlpha(a)
    else
        obj._thAlpha = nil
        obj:SetAlpha(a)
    end
end

function Safe.setDesaturated(tex, flag)
    if not tex or type(tex.SetDesaturated) ~= "function" then return end
    local want = flag == true
    if tex._thDesat == want then return end
    tex._thDesat = want
    tex:SetDesaturated(want)
end

function Safe.setHeight(obj, h)
    if not obj or not Safe.finite(h) then return end
    if obj._thH == h then return end
    obj._thH = h
    obj:SetHeight(h)
end

function Safe.setWidth(obj, w)
    if not obj or not Safe.finite(w) then return end
    if obj._thW == w then return end
    obj._thW = w
    obj:SetWidth(w)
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
