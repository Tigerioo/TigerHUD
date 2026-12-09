-- Action bar hotkey reflection & press feedback for TigerHUD skill slots.
-- Mass-market v2: read-only support for Blizzard native bars, ElvUI, Bartender4, Dominos, NDui,
-- plus #showtooltip / /startattack macro spell unwrapping and spell-name rank-family fallback!
local _, TigerHUD = ...
local Safe = TigerHUD.Safe
local ClassInfo = TigerHUD.ClassInfo

local KeyBindings = {}
TigerHUD.HUDKeyBindings = KeyBindings

local HUD_ACTION_BARS = {
    {nil, "ACTIONBUTTON"},
    {"MultiBarBottomLeft", "MULTIACTIONBAR1BUTTON"},
    {"MultiBarBottomRight", "MULTIACTIONBAR2BUTTON"},
    {"MultiBarRight", "MULTIACTIONBAR3BUTTON"},
    {"MultiBarLeft", "MULTIACTIONBAR4BUTTON"},
    {"MultiBar5", "MULTIACTIONBAR5BUTTON"},
    {"MultiBar6", "MULTIACTIONBAR6BUTTON"},
    {"MultiBar7", "MULTIACTIONBAR7BUTTON"},
}

local hooksInstalled = {}
local heldKeys = {}
local dirty = true
local pageLabelCache = {} -- [pageKey] = { [spellID] = formattedLabel }

local MOD_NAMES = {SHIFT = "s-", CTRL = "c-", ALT = "a-", META = "m-"}
local SPECIAL_KEYS = {
    MOUSEWHEELUP = "MWU", MOUSEWHEELDOWN = "MWD", SPACE = "空格", TAB = "Tab",
    ENTER = "回车", PAGEUP = "Pg↑", PAGEDOWN = "Pg↓", UP = "↑", DOWN = "↓", LEFT = "←", RIGHT = "→",
}

local function currentPageKey()
    local barPage = (type(GetActionBarPage) == "function" and Safe.call(GetActionBarPage)) or 1
    local bonusBar = (type(GetBonusBarOffset) == "function" and Safe.call(GetBonusBarOffset)) or 0
    local stance = (type(GetShapeshiftForm) == "function" and Safe.call(GetShapeshiftForm)) or 0
    return tostring(barPage) .. ":" .. tostring(bonusBar) .. ":" .. tostring(stance)
end

function KeyBindings.invalidateCache()
    for k in pairs(pageLabelCache) do pageLabelCache[k] = nil end
    dirty = true
end

local function resolveActionSlotSpell(action)
    if not Safe.finite(action) or action < 1 or action ~= math.floor(action) then return nil end
    local getInfo = type(GetActionInfo) == "function" and GetActionInfo or (C_ActionBar and C_ActionBar.GetActionInfo)
    if type(getInfo) ~= "function" then return nil end
    local kind, id = Safe.call2(getInfo, action)
    if not Safe.readable(kind) then return nil end
    if kind == "spell" and Safe.validID(id) then
        return id
    elseif kind == "macro" and Safe.validID(id) and type(GetMacroSpell) == "function" then
        local macroSpell = Safe.call(GetMacroSpell, id)
        if Safe.validID(macroSpell) then return macroSpell end
    end
    return nil
end

local function buttonActionSlot(button)
    if not button or not Safe.readable(button) then return nil end
    local calculate = Safe.field(button, "CalculateAction")
    if type(calculate) == "function" then
        local action = Safe.call(calculate, button, "LeftButton")
        if Safe.finite(action) and action >= 1 and action == math.floor(action) then return action end
    end
    local stateAction = Safe.field(button, "_state_action")
    if Safe.finite(stateAction) and stateAction >= 1 and stateAction == math.floor(stateAction) then
        return stateAction
    end
    local directAction = Safe.field(button, "action")
    if Safe.finite(directAction) and directAction >= 1 and directAction == math.floor(directAction) then
        return directAction
    end
    return nil
end

local function nativeButton(row, index)
    if row == 1 then
        if type(GetActionButtonForID) == "function" then return Safe.call(GetActionButtonForID, index) end
        return _G["ActionButton" .. index]
    end
    local def = HUD_ACTION_BARS[row]
    if not def then return nil end
    local bar = _G[def[1]]
    if not Safe.readable(bar) or not bar then return nil end
    local list = Safe.field(bar, "actionButtons")
    if type(list) == "table" then
        local button = Safe.field(list, index)
        if button then return button end
    end
    return _G[def[1] .. "Button" .. index]
end

local function actionSpell(row, index)
    local button = nativeButton(row, index)
    if not button then return nil end
    return resolveActionSlotSpell(buttonActionSlot(button))
end

local function bindingKey(command)
    if type(GetBindingKey) ~= "function" or type(GetBindingAction) ~= "function" then return nil end
    local ok, first, second = pcall(GetBindingKey, command)
    if not ok then return nil end
    local function matches(key)
        if Safe.readable(key) and type(key) == "string" and key ~= "" then
            local actual = Safe.call(GetBindingAction, key, true)
            if actual == command then return key end
        end
    end
    return matches(first) or matches(second)
end

local function clickBindingKey(frameName, fallbackCommand)
    local key = bindingKey("CLICK " .. frameName .. ":LeftButton")
    if key then return key end
    key = bindingKey("CLICK " .. frameName .. ":Keybind")
    if key then return key end
    if fallbackCommand then return bindingKey(fallbackCommand) end
    return nil
end

local function keyLabel(key)
    if not Safe.readable(key) or type(key) ~= "string" or key == "" then return "" end
    local localized = Safe.call(GetBindingText, key, 1)
    if type(localized) ~= "string" or localized == "" then localized = key end
    local prefix, rest = "", key
    while true do
        local modifier, tail = rest:match("^([A-Z]+)%-(.+)$")
        local short = modifier and MOD_NAMES[modifier]
        if not short then break end
        prefix, rest = prefix .. short, tail
    end
    local base = SPECIAL_KEYS[rest]
    if not base then
        local mouse, pad = rest:match("^BUTTON(%d+)$"), rest:match("^NUMPAD(%d)$")
        if mouse then base = "M" .. mouse elseif pad then base = "N" .. pad
        elseif rest:match("^[A-Z0-9]$") or rest:match("^F%d%d?$")
            or rest == "-" or rest == "=" or rest == "`" or rest == "~"
            or rest == "[" or rest == "]" or rest == ";" or rest == "'"
            or rest == "," or rest == "." or rest == "/" or rest == "\\" then
            base = rest
        end
    end
    return (base and (prefix .. base) or localized):gsub("|", "||"):gsub("[\r\n]", " ")
end

-- Check if we even want this spell BEFORE paying 2-3x GetBindingKey/GetBindingAction C++ calls!
local function needsSpellBinding(spellID, wantedByID, wantedByName, foundByID, foundByName)
    if not spellID then return false, nil end
    if wantedByID[spellID] and not foundByID[spellID] then
        local name = ClassInfo and select(1, ClassInfo.spellInfo(spellID))
        return true, name
    end
    local name = ClassInfo and select(1, ClassInfo.spellInfo(spellID))
    if type(name) == "string" and name ~= "" and wantedByName[name] and not foundByName[name] then
        return true, name
    end
    return false, nil
end

local function recordBinding(spellID, spellName, key, wantedByID, wantedByName, foundByID, foundByName, state)
    if not spellID or not key then return end
    if wantedByID[spellID] and not foundByID[spellID] then
        foundByID[spellID] = key
        state.remainingID = state.remainingID - 1
    end
    if type(spellName) == "string" and spellName ~= "" and wantedByName[spellName] and not foundByName[spellName] then
        foundByName[spellName] = key
        state.remainingName = state.remainingName - 1
    end
end

-- Read-only scan of mainstream 3rd-party action bar buttons (ElvUI / Bartender4 / Dominos / NDui)
-- Inverted filter + early exit: skips GetBindingKey on unwanted spells and stops once all HUD slots resolve!
local function scanThirdPartyBars(wantedByID, wantedByName, foundByID, foundByName, state)
    local foundThirdParty = false
    -- 1. ElvUI: ElvUI_Bar1Button1 .. ElvUI_Bar15Button12
    if Safe.isAddonLoaded("ElvUI") or _G.ElvUI_Bar1Button1 then
        foundThirdParty = true
        for bar = 1, 15 do
            if state.remainingID <= 0 and state.remainingName <= 0 then return true end
            if _G["ElvUI_Bar" .. bar .. "Button1"] then
                for idx = 1, 12 do
                    if state.remainingID <= 0 and state.remainingName <= 0 then return true end
                    local btnName = "ElvUI_Bar" .. bar .. "Button" .. idx
                    local btn = _G[btnName]
                    if btn then
                        local spell = resolveActionSlotSpell(buttonActionSlot(btn))
                        local want, spName = needsSpellBinding(spell, wantedByID, wantedByName, foundByID, foundByName)
                        if want then
                            local key = clickBindingKey(btnName, bar == 1 and ("ACTIONBUTTON" .. idx) or nil)
                            recordBinding(spell, spName, key, wantedByID, wantedByName, foundByID, foundByName, state)
                        end
                    end
                end
            end
        end
    end

    -- 2. Bartender4: BT4Button1 .. BT4Button144
    if Safe.isAddonLoaded("Bartender4") or _G.BT4Button1 then
        foundThirdParty = true
        for idx = 1, 144 do
            if state.remainingID <= 0 and state.remainingName <= 0 then return true end
            local btnName = "BT4Button" .. idx
            local btn = _G[btnName]
            if btn then
                local spell = resolveActionSlotSpell(buttonActionSlot(btn))
                local want, spName = needsSpellBinding(spell, wantedByID, wantedByName, foundByID, foundByName)
                if want then
                    local key = clickBindingKey(btnName, idx <= 12 and ("ACTIONBUTTON" .. idx) or nil)
                    recordBinding(spell, spName, key, wantedByID, wantedByName, foundByID, foundByName, state)
                end
            end
        end
    end

    -- 3. Dominos: DominosActionButton1 .. DominosActionButton120
    if Safe.isAddonLoaded("Dominos") or _G.DominosActionButton1 then
        foundThirdParty = true
        for idx = 1, 120 do
            if state.remainingID <= 0 and state.remainingName <= 0 then return true end
            local btnName = "DominosActionButton" .. idx
            local btn = _G[btnName]
            if btn then
                local spell = resolveActionSlotSpell(buttonActionSlot(btn))
                local want, spName = needsSpellBinding(spell, wantedByID, wantedByName, foundByID, foundByName)
                if want then
                    local key = clickBindingKey(btnName, idx <= 12 and ("ACTIONBUTTON" .. idx) or nil)
                    recordBinding(spell, spName, key, wantedByID, wantedByName, foundByID, foundByName, state)
                end
            end
        end
    end

    -- 4. NDui: NDui_ActionBar1Button1 .. NDui_ActionBar8Button12
    if Safe.isAddonLoaded("NDui") or _G.NDui_ActionBar1Button1 then
        foundThirdParty = true
        for bar = 1, 8 do
            if state.remainingID <= 0 and state.remainingName <= 0 then return true end
            if _G["NDui_ActionBar" .. bar .. "Button1"] then
                for idx = 1, 12 do
                    if state.remainingID <= 0 and state.remainingName <= 0 then return true end
                    local btnName = "NDui_ActionBar" .. bar .. "Button" .. idx
                    local btn = _G[btnName]
                    if btn then
                        local spell = resolveActionSlotSpell(buttonActionSlot(btn))
                        local want, spName = needsSpellBinding(spell, wantedByID, wantedByName, foundByID, foundByName)
                        if want then
                            local key = clickBindingKey(btnName, bar == 1 and ("ACTIONBUTTON" .. idx) or nil)
                            recordBinding(spell, spName, key, wantedByID, wantedByName, foundByID, foundByName, state)
                        end
                    end
                end
            end
        end
    end
    return foundThirdParty
end

function KeyBindings.markDirty()
    dirty = true
end

function KeyBindings.isDirty()
    return dirty
end

function KeyBindings.repaint(hud)
    if not hud or not hud.slots then return end
    local visible = {}
    for _, held in pairs(heldKeys) do
        for _, slot in ipairs(held.slots) do visible[slot] = true end
    end
    for _, slot in ipairs(hud.slots) do
        Safe.setShown(slot.keyPressed, visible[slot] == true)
    end
end

function KeyBindings.clear(hud)
    if not next(heldKeys) then return end
    heldKeys = {}
    KeyBindings.repaint(hud)
end

function KeyBindings.refresh(hud, slots, slotCount, validSlot)
    if not hud or not hud.slots then return end
    local pageKey = currentPageKey()
    local cached = pageLabelCache[pageKey]
    if cached then
        local allCached = true
        for i, slot in ipairs(hud.slots) do
            local id = slot.spellID or (slots and slots[i])
            if validSlot(id) and id and cached[id] == nil then
                allCached = false
                break
            end
        end
        if allCached then
            for i, slot in ipairs(hud.slots) do
                local id = slot.spellID or (slots and slots[i])
                local lbl = (validSlot(id) and id) and cached[id] or ""
                Safe.setText(slot.hotkey, lbl)
            end
            dirty = false
            return
        end
    end

    local wantedByID, wantedByName = {}, {}
    local foundByID, foundByName = {}, {}
    local remID, remName = 0, 0
    for i, slot in ipairs(hud.slots) do
        local id = slot.spellID or (slots and slots[i])
        if validSlot(id) and id then
            if not wantedByID[id] then wantedByID[id] = true; remID = remID + 1 end
            local name = ClassInfo and select(1, ClassInfo.spellInfo(id))
            if type(name) == "string" and name ~= "" and not wantedByName[name] then
                wantedByName[name] = true
                remName = remName + 1
            end
        end
    end

    if remID > 0 or remName > 0 then
        local state = {remainingID = remID, remainingName = remName}
        -- 1. Scan 3rd-party bars first (ElvUI / BT4 / Dominos / NDui)
        scanThirdPartyBars(wantedByID, wantedByName, foundByID, foundByName, state)

        -- 2. Scan Blizzard native bars ONLY if unresolved HUD spells remain!
        if state.remainingID > 0 or state.remainingName > 0 then
            for row, def in ipairs(HUD_ACTION_BARS) do
                if state.remainingID <= 0 and state.remainingName <= 0 then break end
                for index = 1, 12 do
                    if state.remainingID <= 0 and state.remainingName <= 0 then break end
                    local spell = actionSpell(row, index)
                    local want, spName = needsSpellBinding(spell, wantedByID, wantedByName, foundByID, foundByName)
                    if want then
                        local key = bindingKey(def[2] .. index)
                        recordBinding(spell, spName, key, wantedByID, wantedByName, foundByID, foundByName, state)
                    end
                end
            end
        end
    end

    local newCache = {}
    for i, slot in ipairs(hud.slots) do
        local id = slot.spellID or (slots and slots[i])
        local key
        if validSlot(id) and id then
            key = foundByID[id]
            if not key and ClassInfo then
                local name = select(1, ClassInfo.spellInfo(id))
                if type(name) == "string" and name ~= "" then key = foundByName[name] end
            end
            local lbl = keyLabel(key)
            newCache[id] = lbl
            Safe.setText(slot.hotkey, lbl)
        else
            Safe.setText(slot.hotkey, "")
        end
    end
    pageLabelCache[pageKey] = newCache
    dirty = false
end

function KeyBindings.tick(hud, elapsed)
    if not next(heldKeys) then return end
    local changed = false
    for token, held in pairs(heldKeys) do
        held.age = held.age + elapsed
        if held.age >= 2 then heldKeys[token] = nil; changed = true end
    end
    if changed then KeyBindings.repaint(hud) end
end

function KeyBindings.installHooks(getState)
    if type(hooksecurefunc) ~= "function" then return end
    local function mark(row, index, down)
        if not Safe.finite(index) or index < 1 or index > 12 or index ~= math.floor(index) then return end
        local hud, slots, validSlot = getState()
        local token = row .. ":" .. index
        if not down then heldKeys[token] = nil; KeyBindings.repaint(hud); return end
        if not hud or not slots or not hud:IsShown() then return end
        local spell = actionSpell(row, index)
        if not spell then return end
        local spellName = ClassInfo and select(1, ClassInfo.spellInfo(spell))
        local matches = {}
        for i, slot in ipairs(hud.slots) do
            local id = slot.spellID or (slots and slots[i])
            if validSlot(id) and id then
                local same = (id == spell)
                if not same and spellName and ClassInfo then
                    local slotName = select(1, ClassInfo.spellInfo(id))
                    same = (slotName == spellName)
                end
                if same then matches[#matches + 1] = slot end
            end
        end
        if #matches > 0 then heldKeys[token] = {slots = matches, age = 0}; KeyBindings.repaint(hud) end
    end
    local function hook(name, fn)
        if hooksInstalled[name] or type(_G[name]) ~= "function" then return end
        if pcall(hooksecurefunc, name, fn) then hooksInstalled[name] = true end
    end
    hook("ActionButtonDown", function(index) mark(1, index, true) end)
    hook("ActionButtonUp", function(index) mark(1, index, false) end)
    local function multi(barName, index, down)
        if not Safe.readable(barName) or type(barName) ~= "string" then return end
        for row = 2, #HUD_ACTION_BARS do
            if HUD_ACTION_BARS[row][1] == barName then mark(row, index, down); return end
        end
    end
    hook("MultiActionButtonDown", function(barName, index) multi(barName, index, true) end)
    hook("MultiActionButtonUp", function(barName, index) multi(barName, index, false) end)
end

TigerHUD.Module.Register("hud.keyBindings", {
    domain = "combat",
    title = "全动作条与宏快捷键反射",
    isEnabled = function() return true end,
})
