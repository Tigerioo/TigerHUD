-- Centralized event dispatch (with unit-event support), internal pub/sub bus,
-- out-of-combat deferred execution queue, and shared throttled ticker.
local _, TigerHUD = ...
local Safe = TigerHUD.Safe

local Events = {}
TigerHUD.Events = Events

local frame = CreateFrame("Frame")
local listeners = {}
local unitFrames = {}
local topics = {}
local tickers = {}
local oocQueue = {}
local tickerActive = false

local function updateTickerScript()
    if #tickers > 0 and not tickerActive then
        tickerActive = true
        frame:SetScript("OnUpdate", function(_, delta)
            if not Safe.finite(delta) or delta < 0 then return end
            for i = #tickers, 1, -1 do
                local item = tickers[i]
                if item and not item.cancelled then
                    item.elapsed = item.elapsed + delta
                    if item.elapsed >= item.interval then
                        local elapsed = item.elapsed
                        item.elapsed = 0
                        pcall(item.fn, elapsed)
                    end
                end
            end
        end)
    elseif #tickers == 0 and tickerActive then
        tickerActive = false
        frame:SetScript("OnUpdate", nil)
    end
end

local function flushOOC()
    if Safe.inCombat() then return end
    local pending = {}
    for key, fn in pairs(oocQueue) do pending[#pending + 1] = {key = key, fn = fn} end
    oocQueue = {}
    for _, entry in ipairs(pending) do
        if Safe.inCombat() then
            oocQueue[entry.key] = entry.fn
        else
            pcall(entry.fn)
        end
    end
end

function Events.RegisterEvent(owner, event, fn)
    if not owner or type(event) ~= "string" or type(fn) ~= "function" then return false end
    local bucket = listeners[event]
    if not bucket then
        bucket = {}
        listeners[event] = bucket
        pcall(frame.RegisterEvent, frame, event)
    end
    for _, item in ipairs(bucket) do
        if item.owner == owner and item.fn == fn then return true end
    end
    bucket[#bucket + 1] = {owner = owner, fn = fn}
    return true
end

function Events.RegisterUnitEvent(owner, event, unit1, unit2, fn)
    if type(unit2) == "function" then fn, unit2 = unit2, nil end
    if not owner or type(event) ~= "string" or type(unit1) ~= "string" or type(fn) ~= "function" then
        return false
    end
    local key = tostring(owner) .. ":" .. event
    local uf = unitFrames[key]
    if not uf then
        uf = CreateFrame("Frame")
        unitFrames[key] = uf
    end
    if type(uf.RegisterUnitEvent) == "function" then
        pcall(uf.RegisterUnitEvent, uf, event, unit1, unit2)
    else
        pcall(uf.RegisterEvent, uf, event)
    end
    uf:SetScript("OnEvent", function(_, ev, ...)
        pcall(fn, ev, ...)
    end)
    return true
end

function Events.UnregisterEvent(owner, event)
    local bucket = listeners[event]
    if bucket then
        for i = #bucket, 1, -1 do
            if bucket[i].owner == owner then table.remove(bucket, i) end
        end
        if #bucket == 0 and event ~= "PLAYER_REGEN_ENABLED" then
            listeners[event] = nil
            pcall(frame.UnregisterEvent, frame, event)
        end
    end
    local key = tostring(owner) .. ":" .. tostring(event)
    local uf = unitFrames[key]
    if uf then
        pcall(uf.UnregisterAllEvents, uf)
        uf:SetScript("OnEvent", nil)
        unitFrames[key] = nil
    end
end

function Events.On(owner, topic, fn)
    if not owner or type(topic) ~= "string" or type(fn) ~= "function" then return false end
    local bucket = topics[topic]
    if not bucket then bucket = {}; topics[topic] = bucket end
    for _, item in ipairs(bucket) do
        if item.owner == owner and item.fn == fn then return true end
    end
    bucket[#bucket + 1] = {owner = owner, fn = fn}
    return true
end

function Events.Emit(topic, ...)
    local bucket = topics[topic]
    if not bucket then return end
    local snapshot = {}
    for i = 1, #bucket do snapshot[i] = bucket[i] end
    for _, item in ipairs(snapshot) do
        pcall(item.fn, ...)
    end
end

function Events.ScheduleInterval(owner, interval, fn)
    if not owner or not Safe.finite(interval) or interval <= 0 or type(fn) ~= "function" then return nil end
    local entry = {owner = owner, interval = interval, elapsed = 0, fn = fn, cancelled = false}
    tickers[#tickers + 1] = entry
    updateTickerScript()
    return entry
end

function Events.CancelOwner(owner)
    if not owner then return end
    for event, bucket in pairs(listeners) do
        for i = #bucket, 1, -1 do
            if bucket[i].owner == owner then table.remove(bucket, i) end
        end
        if #bucket == 0 and event ~= "PLAYER_REGEN_ENABLED" then
            listeners[event] = nil
            pcall(frame.UnregisterEvent, frame, event)
        end
    end
    local prefix = tostring(owner) .. ":"
    for key, uf in pairs(unitFrames) do
        if key:sub(1, #prefix) == prefix then
            pcall(uf.UnregisterAllEvents, uf)
            uf:SetScript("OnEvent", nil)
            unitFrames[key] = nil
        end
    end
    for topic, bucket in pairs(topics) do
        for i = #bucket, 1, -1 do
            if bucket[i].owner == owner then table.remove(bucket, i) end
        end
        if #bucket == 0 then topics[topic] = nil end
    end
    for i = #tickers, 1, -1 do
        if tickers[i].owner == owner then
            tickers[i].cancelled = true
            table.remove(tickers, i)
        end
    end
    updateTickerScript()
end

function Events.RunOutOfCombat(key, fn)
    if type(fn) ~= "function" then return false end
    if not Safe.inCombat() then
        pcall(fn)
        return true
    end
    oocQueue[key or fn] = fn
    return false
end

pcall(frame.RegisterEvent, frame, "PLAYER_REGEN_ENABLED")
frame:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_REGEN_ENABLED" then flushOOC() end
    local bucket = listeners[event]
    if not bucket then return end
    local snapshot = {}
    for i = 1, #bucket do snapshot[i] = bucket[i] end
    for _, item in ipairs(snapshot) do
        pcall(item.fn, event, ...)
    end
end)
