-- Dual-mode aware ClassPlugins registry for TigerHUD (totems, imbue, stances, combo points).
local _, TigerHUD = ...
local Safe = TigerHUD.Safe

local ClassPlugins = {}
TigerHUD.ClassPlugins = ClassPlugins

local plugins = {}
local order = {}
local cachedClass

local function currentClass()
    if not cachedClass then cachedClass = Safe.playerClass() end
    return cachedClass
end

function ClassPlugins.Register(spec)
    if type(spec) ~= "table" or type(spec.id) ~= "string" then return false end
    if not plugins[spec.id] then order[#order + 1] = spec.id end
    plugins[spec.id] = spec
    return true
end

function ClassPlugins.MatchesClass(spec, classToken)
    if not spec then return false end
    if spec.class == nil then return true end
    if type(spec.class) == "string" then return classToken == spec.class end
    if type(spec.class) == "table" then
        for _, c in ipairs(spec.class) do
            if c == classToken then return true end
        end
    end
    return false
end

function ClassPlugins.ListForCurrentClass()
    local classToken = currentClass()
    local result = {}
    for _, id in ipairs(order) do
        local spec = plugins[id]
        if ClassPlugins.MatchesClass(spec, classToken) then
            result[#result + 1] = spec
        end
    end
    return result
end

function ClassPlugins.AttachAll(hud, ctx)
    local classToken = currentClass()
    for _, id in ipairs(order) do
        local spec = plugins[id]
        if ClassPlugins.MatchesClass(spec, classToken) and type(spec.attach) == "function" then
            pcall(spec.attach, hud, ctx)
        end
    end
end

function ClassPlugins.DispatchEvent(hud, event, ...)
    if not hud then return end
    local classToken = currentClass()
    for _, id in ipairs(order) do
        local spec = plugins[id]
        if ClassPlugins.MatchesClass(spec, classToken) and type(spec.onEvent) == "function" then
            pcall(spec.onEvent, hud, event, ...)
        end
    end
end

function ClassPlugins.DispatchUpdate(hud, elapsed)
    if not hud then return end
    local classToken = currentClass()
    for _, id in ipairs(order) do
        local spec = plugins[id]
        if ClassPlugins.MatchesClass(spec, classToken) and type(spec.onUpdate) == "function" then
            pcall(spec.onUpdate, hud, elapsed)
        end
    end
end

function ClassPlugins.DispatchTimerTick(hud)
    if not hud then return end
    local classToken = currentClass()
    for _, id in ipairs(order) do
        local spec = plugins[id]
        if ClassPlugins.MatchesClass(spec, classToken) and type(spec.onTimerTick) == "function" then
            pcall(spec.onTimerTick, hud)
        end
    end
end

function ClassPlugins.DispatchHUDStateChanged(hud)
    if not hud then return end
    local classToken = currentClass()
    for _, id in ipairs(order) do
        local spec = plugins[id]
        if ClassPlugins.MatchesClass(spec, classToken) and type(spec.onHUDStateChanged) == "function" then
            pcall(spec.onHUDStateChanged, hud)
        end
    end
end

function ClassPlugins.DispatchModeChanged(hud, mode)
    if not hud then return end
    local classToken = currentClass()
    for _, id in ipairs(order) do
        local spec = plugins[id]
        if ClassPlugins.MatchesClass(spec, classToken) and type(spec.onModeChanged) == "function" then
            pcall(spec.onModeChanged, hud, mode)
        end
    end
end

TigerHUD.Module.Register("classPlugins.registry", {domain = "combat", title = "职业插件注册中心", isEnabled = function() return true end})
