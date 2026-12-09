-- Module registry, metadata container, and diagnostics aggregator.
local addonName, TigerHUD = ...
local Safe = TigerHUD.Safe

local Module = {}
TigerHUD.Module = Module
TigerHUD.addonName = addonName or "TigerHUD"
TigerHUD.PREFIX = "TigerHUD"

local modules = {}
local order = {}

function Module.GetVersion()
    return Safe.getVersion(TigerHUD.addonName) or "1.0.0"
end

function Module.Register(id, spec)
    if type(id) ~= "string" or type(spec) ~= "table" then return nil end
    spec.id = id
    if not modules[id] then order[#order + 1] = id end
    modules[id] = spec
    return spec
end

function Module.Get(id)
    return modules[id]
end

function Module.List(domain)
    local result = {}
    for _, id in ipairs(order) do
        local m = modules[id]
        if not domain or m.domain == domain then result[#result + 1] = m end
    end
    return result
end

function Module.IsEnabled(id)
    local m = modules[id]
    if not m then return false end
    if type(m.isEnabled) == "function" then
        return Safe.call(m.isEnabled) == true
    end
    return m.enabled == true
end

function Module.CollectDiagnostics()
    local report = {}
    for _, id in ipairs(order) do
        local m = modules[id]
        local diag
        if type(m.GetDiagnostics) == "function" then
            diag = Safe.call(m.GetDiagnostics)
        end
        report[#report + 1] = {
            id = id,
            title = m.title or id,
            domain = m.domain or "core",
            enabled = Module.IsEnabled(id),
            detail = diag,
        }
    end
    return report
end
