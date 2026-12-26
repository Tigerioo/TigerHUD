-- Centralized event dispatch (with unit-event support), internal pub/sub bus,
-- out-of-combat deferred execution queue, and shared throttled ticker.
local _, TigerHUD = ...
local Safe = TigerHUD.Safe

local Events = {}
TigerHUD.Events = Events

local frame = CreateFrame("Frame")
local deferFrame = CreateFrame("Frame")
local listeners = {}
local unitFrames = {}
local topics = {}
local tickers = {}
local oocQueue = {}
local oocCount = 0
local tickerActive = false
local deferQueue = {}
local deferOrder = {}
local deferBatch = {}
local deferCount = 0
local deferArmed = false

local function onTickerUpdate(_, delta)
    if type(delta) ~= "number" or delta < 0 then return end
    for i = #tickers, 1, -1 do
        local item = tickers[i]
        if item and not item.cancelled then
            item.elapsed = item.elapsed + delta
            if item.elapsed >= item.interval then
                local elapsed = item.elapsed
                item.elapsed = 0
                local ok, err = pcall(item.fn, elapsed)
                if not ok and Safe.recordError then
                    Safe.recordError("Ticker:" .. tostring(item.owner), err)
                end
            end
        end
    end
end

local function updateTickerScript()
    if #tickers > 0 and not tickerActive then
        tickerActive = true
        frame:SetScript("OnUpdate", onTickerUpdate)
    elseif #tickers == 0 and tickerActive then
        tickerActive = false
        frame:SetScript("OnUpdate", nil)
    end
end

local function flushDeferred()
    deferArmed = false
    deferFrame:SetScript("OnUpdate", nil)
    local n = deferCount
    if n == 0 then return end
    -- Drain snapshot cleanly using reusable table (zero heap allocation!)
    deferCount = 0
    local bCount = 0
    for i = 1, n do
        local key = deferOrder[i]
        deferOrder[i] = nil
        local fn = deferQueue[key]
        deferQueue[key] = nil
        if fn then
            bCount = bCount + 1
            deferBatch[bCount] = fn
        end
    end
    for i = 1, bCount do
        local fn = deferBatch[i]
        deferBatch[i] = nil
        local ok, err = pcall(fn)
        if not ok and Safe.recordError then
            Safe.recordError("DeferFrame", err)
        end
    end
end

function Events.DeferFrame(key, fn)
    if not key or type(fn) ~= "function" then return false end
    if not deferQueue[key] then
        deferCount = deferCount + 1
        deferOrder[deferCount] = key
    end
    deferQueue[key] = fn
    if not deferArmed then
        deferArmed = true
        deferFrame:SetScript("OnUpdate", flushDeferred)
    end
    return true
end

local function flushOOC()
    if Safe.inCombat() or oocCount == 0 then return end
    local pending = {}
    for key, fn in pairs(oocQueue) do pending[#pending + 1] = {key = key, fn = fn} end
    oocQueue = {}
    oocCount = 0
    for _, entry in ipairs(pending) do
        if Safe.inCombat() then
            if not oocQueue[entry.key] then oocCount = oocCount + 1 end
            oocQueue[entry.key] = entry.fn
        else
            local ok, err = pcall(entry.fn)
            if not ok and Safe.recordError then
                Safe.recordError("OOC:" .. tostring(entry.key), err)
            end
        end
    end
    Events.Emit("OOC_QUEUE_CHANGED", oocCount)
end

-- Copy-on-Write bucket helpers so hot-path Emit & OnEvent do ZERO table allocations
local function cowAppend(bucket, entry)
    if not bucket then return {entry} end
    local nextB = {}
    for i = 1, #bucket do nextB[i] = bucket[i] end
    nextB[#nextB + 1] = entry
    return nextB
end

local function cowRemoveOwner(bucket, owner)
    if not bucket then return nil end
    local nextB
    for i = 1, #bucket do
        if bucket[i].owner == owner then
            if not nextB then
                nextB = {}
                for j = 1, i - 1 do nextB[j] = bucket[j] end
            end
        elseif nextB then
            nextB[#nextB + 1] = bucket[i]
        end
    end
    if not nextB then return bucket end
    if #nextB == 0 then return nil end
    return nextB
end

function Events.RegisterEvent(owner, event, fn)
    if not owner or type(event) ~= "string" or type(fn) ~= "function" then return false end
    local bucket = listeners[event]
    if not bucket then
        listeners[event] = {{owner = owner, fn = fn}}
        pcall(frame.RegisterEvent, frame, event)
        return true
    end
    for i = 1, #bucket do
        if bucket[i].owner == owner and bucket[i].fn == fn then return true end
    end
    listeners[event] = cowAppend(bucket, {owner = owner, fn = fn})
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
        local ok, err = pcall(fn, ev, ...)
        if not ok and Safe.recordError then
            Safe.recordError("UnitEvent:" .. key, err)
        end
    end)
    return true
end

function Events.UnregisterEvent(owner, event)
    local bucket = listeners[event]
    if bucket then
        local nextB = cowRemoveOwner(bucket, owner)
        listeners[event] = nextB
        if not nextB and event ~= "PLAYER_REGEN_ENABLED" then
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
    if bucket then
        for i = 1, #bucket do
            if bucket[i].owner == owner and bucket[i].fn == fn then return true end
        end
    end
    topics[topic] = cowAppend(bucket, {owner = owner, fn = fn})
    return true
end

function Events.Emit(topic, ...)
    local bucket = topics[topic]
    if not bucket then return end
    for i = 1, #bucket do
        local ok, err = pcall(bucket[i].fn, ...)
        if not ok and Safe.recordError then
            Safe.recordError("Topic:" .. tostring(topic) .. ":" .. tostring(bucket[i].owner), err)
        end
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
        local nextB = cowRemoveOwner(bucket, owner)
        listeners[event] = nextB
        if not nextB and event ~= "PLAYER_REGEN_ENABLED" then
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
        topics[topic] = cowRemoveOwner(bucket, owner)
    end
    for i = #tickers, 1, -1 do
        if tickers[i].owner == owner then
            tickers[i].cancelled = true
            table.remove(tickers, i)
        end
    end
    updateTickerScript()
end

function Events.PendingOOCCount()
    return oocCount
end

function Events.RunOutOfCombat(key, fn)
    if type(fn) ~= "function" then return false end
    if not Safe.inCombat() then
        pcall(fn)
        return true
    end
    local k = key or fn
    if not oocQueue[k] then oocCount = oocCount + 1 end
    oocQueue[k] = fn
    Events.Emit("OOC_QUEUE_CHANGED", oocCount)
    return false
end

pcall(frame.RegisterEvent, frame, "PLAYER_REGEN_ENABLED")
frame:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_REGEN_ENABLED" then flushOOC() end
    local bucket = listeners[event]
    if not bucket then return end
    for i = 1, #bucket do
        local ok, err = pcall(bucket[i].fn, event, ...)
        if not ok and Safe.recordError then
            Safe.recordError("Event:" .. tostring(event) .. ":" .. tostring(bucket[i].owner), err)
        end
    end
end)
