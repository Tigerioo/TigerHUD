-- Independent, per-character Bronze 6-Zone Dynamic Combat HUD core.
-- Zones 3/4/5/6 (Core Rotation, Spec/Tactical, Defensives, Control/Interrupts) live here,
-- strictly bounded to the 286px Player/Target Health Bars with dynamic icon sizing (0..8 slots per zone).
-- Zone 1 (Self Buffs & Procs) docks via BuffMonitor; Zone 2 (Target Debuffs) docks via TargetDebuffZone.
-- Native frame bridging, action key reflection, and class-specific attachments
-- are delegated to HUDNativeBridge, HUDKeyBindings, TalentSpecs, and ClassPlugins.
local _, toolbox = ...
local Safe = toolbox.Safe
local Events = toolbox.Events
local DB = toolbox.DB
local Theme = toolbox.Theme
local ClassInfo = toolbox.ClassInfo
local LayoutEdit = toolbox.LayoutEdit
local NativeBridge = toolbox.HUDNativeBridge
local KeyBindings = toolbox.HUDKeyBindings
local ClassPlugins = toolbox.ClassPlugins
local TalentSpecs = toolbox.TalentSpecs
local RotationAdvisor = toolbox.RotationAdvisor

local driver = CreateFrame("Frame")
local hud, character, dataError, unlocked, pendingInit, dragging, pendingDragStop
local syncHUDTicker, updateHealthValue
local SLOT_COUNT = 16
local MAX_PER_ZONE = 8
local MEDIA = toolbox.Media.BRONZE_DIR

-- 4 Dynamic Action Zones anchored strictly to the 286px Player/Target HP bars:
--   Zone 3 (Left-Mid):    Core Rotation         (max 54px, min 32px, bottom at y=59 -> 5px above Player HP)
--   Zone 4 (Right-Mid):   Spec / Burst / Tact   (max 54px, min 32px, bottom at y=59 -> 5px above Target HP)
--   Zone 5 (Left-Bottom): Defensives / Survival (max 40px, min 28px, top at y=117   -> 5px below Player HP)
--   Zone 6 (Right-Bottom):Control / Interrupt   (max 40px, min 28px, top at y=117   -> 5px below Target HP)
local ACTION_ZONES = {
    {key = "zone3", title = "核心循环", side = "left",  maxSize = 54, minSize = 32, anchor = "bottom", yRef = 59,  xBase = 15,  xShaman = -15},
    {key = "zone4", title = "专精爆发", side = "right", maxSize = 54, minSize = 32, anchor = "bottom", yRef = 59,  xBase = 419, xShaman = 449},
    {key = "zone5", title = "保命应急", side = "left",  maxSize = 40, minSize = 28, anchor = "top",    yRef = 117, xBase = 15,  xShaman = -15},
    {key = "zone6", title = "控制打断", side = "right", maxSize = 40, minSize = 28, anchor = "top",    yRef = 117, xBase = 419, xShaman = 449},
}

local ZONE_TITLES = {
    zone1 = "自身增益",
    zone2 = "目标减益",
    zone3 = "核心循环",
    zone4 = "专精爆发",
    zone5 = "保命应急",
    zone6 = "控制打断",
}

local LEGACY_TO_ZONE = {
    [1]  = {"zone3", 1}, [2]  = {"zone3", 2}, [3]  = {"zone3", 3}, [4]  = {"zone3", 4}, [15] = {"zone3", 5},
    [5]  = {"zone4", 1}, [6]  = {"zone4", 2}, [7]  = {"zone4", 3}, [8]  = {"zone4", 4}, [16] = {"zone4", 5},
    [9]  = {"zone5", 1}, [10] = {"zone5", 2}, [11] = {"zone5", 3},
    [12] = {"zone6", 1}, [13] = {"zone6", 2}, [14] = {"zone6", 3},
}

local function notify()
    if type(toolbox.hudChanged) == "function" then pcall(toolbox.hudChanged) end
end

local function validSlot(value)
    if not Safe.readable(value) then return false end
    return value == nil or Safe.validID(value)
end

local function sanitizeZoneList(list)
    local out = {}
    if type(list) ~= "table" then return out end
    for i = 1, MAX_PER_ZONE do
        local v = list[i]
        if Safe.validID(v) then out[#out + 1] = v end
    end
    return out
end

local function detectCurrentSpec()
    local cls = Safe.playerClass() or "WARRIOR"
    if TalentSpecs and type(TalentSpecs.DetectSpec) == "function" then
        return TalentSpecs.DetectSpec(cls)
    end
    return cls .. ":default", 0, "通用", {0, 0, 0}
end

local function syncLegacyMirror(entry, spec)
    if not entry or not spec then return end
    if type(entry.slots) ~= "table" then entry.slots = {} end
    for i = 1, SLOT_COUNT do entry.slots[i] = nil end
    for legacyIdx, map in pairs(LEGACY_TO_ZONE) do
        local zlist = spec[map[1]]
        if type(zlist) == "table" and Safe.validID(zlist[map[2]]) then
            entry.slots[legacyIdx] = zlist[map[2]]
        end
    end
end

local function hasAnyLegacySlot(slots)
    if type(slots) ~= "table" then return false end
    for i = 1, SLOT_COUNT do
        if Safe.validID(slots[i]) then return true end
    end
    return false
end

local function filterPresetZone1(entries)
    if type(entries) ~= "table" then return {} end
    if DB and DB.Get("hud", "buffAutoSelfShort", true) == false then
        return entries
    end
    local out = {}
    for _, item in ipairs(entries) do
        if type(item) == "table" and item.kind == "maintain" then
            out[#out + 1] = item
        end
    end
    return out
end

local function fillSpecFromPresets(spec, cls, specKey, filterLearned)
    if not TalentSpecs or type(TalentSpecs.ResolveZonePresets) ~= "function" then return nil end
    local resolved = TalentSpecs.ResolveZonePresets(cls, specKey, filterLearned)
    for _, zk in ipairs({"zone2", "zone3", "zone4", "zone5", "zone6"}) do
        local arr = {}
        for _, item in ipairs(resolved[zk] or {}) do
            if Safe.validID(item.id) and #arr < MAX_PER_ZONE then
                arr[#arr + 1] = item.id
            end
        end
        spec[zk] = arr
    end
    return resolved
end

local function ensureActiveSpec(entry)
    if not entry then return nil, nil end
    if type(entry.specs) ~= "table" then entry.specs = {} end
    local cls = Safe.playerClass() or "WARRIOR"
    local specKey, specIdx, specName = detectCurrentSpec()
    local spec = entry.specs[specKey]
    local filterLearned = DB and DB.Get("hud", "zoneAutoFilterLearned", true) == true

    if type(spec) ~= "table" then
        spec = {
            zone2 = {}, zone3 = {}, zone4 = {}, zone5 = {}, zone6 = {},
            customized = false,
        }
        entry.specs[specKey] = spec

        -- Zero-loss automatic migration from v1 16-slot layout (e.g. 陌上猛虎's 10 Warrior spells)
        if entry.zoneVersion ~= 2 and hasAnyLegacySlot(entry.slots) then
            local order = {1, 2, 3, 4, 15, 5, 6, 7, 8, 16, 9, 10, 11, 12, 13, 14}
            local seen = {}
            for _, legacyIdx in ipairs(order) do
                local id = entry.slots[legacyIdx]
                if Safe.validID(id) and not seen[id] then
                    seen[id] = true
                    local targetZone = (TalentSpecs and TalentSpecs.ClassifyLegacySpell)
                        and TalentSpecs.ClassifyLegacySpell(cls, specKey, id, legacyIdx)
                        or "zone3"
                    local zlist = spec[targetZone]
                    if type(zlist) == "table" and #zlist < MAX_PER_ZONE then
                        zlist[#zlist + 1] = id
                    else
                        -- Overflow safeguard: never drop a legacy spell
                        for _, fb in ipairs({"zone3", "zone4", "zone5", "zone6"}) do
                            if #spec[fb] < MAX_PER_ZONE then
                                spec[fb][#spec[fb] + 1] = id
                                break
                            end
                        end
                    end
                end
            end
            -- Populate Zone 2 (Target Debuffs) cleanly from learned spec presets
            if TalentSpecs and type(TalentSpecs.ResolveZonePresets) == "function" then
                local resolved = TalentSpecs.ResolveZonePresets(cls, specKey, filterLearned)
                for _, item in ipairs(resolved.zone2 or {}) do
                    if Safe.validID(item.id) and #spec.zone2 < MAX_PER_ZONE then
                        spec.zone2[#spec.zone2 + 1] = item.id
                    end
                end
                -- Also append learned buffs into Zone 1 while preserving existing buffWatch items
                local z1Seed = filterPresetZone1(resolved.zone1)
                if type(toolbox.setBuffWatchFromPreset) == "function" and #z1Seed > 0 then
                    pcall(toolbox.setBuffWatchFromPreset, z1Seed, true)
                end
            end
            spec.customized = true
        else
            -- Fresh character or first time in this spec: auto-populate learned-only spec presets
            local resolved = fillSpecFromPresets(spec, cls, specKey, filterLearned)
            local z1Seed = resolved and filterPresetZone1(resolved.zone1) or {}
            if #z1Seed > 0
                and type(toolbox.getBuffWatchList) == "function"
                and type(toolbox.setBuffWatchFromPreset) == "function" then
                local existingBuffs = Safe.call(toolbox.getBuffWatchList)
                if type(existingBuffs) == "table" and #existingBuffs == 0 then
                    pcall(toolbox.setBuffWatchFromPreset, z1Seed, false)
                end
            end
        end
    else
        for _, zk in ipairs({"zone2", "zone3", "zone4", "zone5", "zone6"}) do
            spec[zk] = sanitizeZoneList(spec[zk])
        end
    end

    entry.zoneVersion = 2
    entry.activeSpecKey = specKey
    syncLegacyMirror(entry, spec)
    return spec, specKey, specIdx, specName
end

local function initData()
    character, dataError = nil, nil
    local db, guid = DB.GetAccount(), Safe.playerGUID()
    if type(db) ~= "table" or not guid then dataError = "角色数据暂不可用"; return end
    if db.hud == nil then db.hud = {version = 1, characters = {}} end
    if type(db.hud) ~= "table" or db.hud.version ~= 1 or type(db.hud.characters) ~= "table" then
        dataError = "HUD 数据版本不兼容"; return
    end
    local entry = db.hud.characters[guid]
    if entry == nil then
        entry = {enabled = false, slots = {}}
        db.hud.characters[guid] = entry
    end
    if type(entry) ~= "table" or type(entry.enabled) ~= "boolean" or type(entry.slots) ~= "table" then
        dataError = "HUD 数据不可用"; return
    end
    for i = 1, SLOT_COUNT do
        if not validSlot(entry.slots[i]) then dataError = "HUD 技能数据不可用"; return end
    end
    if (entry.x ~= nil and not Safe.finite(entry.x)) or (entry.y ~= nil and not Safe.finite(entry.y)) then
        dataError = "HUD 位置数据不可用"; return
    end
    character = entry
    ensureActiveSpec(character)
end

local function currentData()
    if not character then initData() end
    if not character then return nil, dataError or "角色数据暂不可用" end
    local db, guid = DB.GetAccount(), Safe.playerGUID()
    if type(db) ~= "table" or type(db.hud) ~= "table" or type(db.hud.characters) ~= "table"
        or not guid or db.hud.characters[guid] ~= character then return nil, "角色数据暂不可用" end
    return character
end

local function getBridgeState()
    return hud, character and character.enabled == true
end

local function getKeyState()
    return hud, character and character.slots, validSlot
end

local function updateNativeFrames(replace, keepCast)
    return NativeBridge.update(hud, getBridgeState, replace, keepCast)
end

function toolbox.getHUDConfig()
    local config, err = currentData()
    if not config then return nil, err end
    local spec, specKey = ensureActiveSpec(config)
    local copy = {
        enabled = config.enabled,
        unlocked = not not unlocked,
        nativeFrameNotice = NativeBridge.getNotice(),
        specKey = specKey,
        slots = {},
    }
    for i = 1, SLOT_COUNT do copy.slots[i] = config.slots[i] end
    if spec then
        copy.zones = {
            zone2 = sanitizeZoneList(spec.zone2),
            zone3 = sanitizeZoneList(spec.zone3),
            zone4 = sanitizeZoneList(spec.zone4),
            zone5 = sanitizeZoneList(spec.zone5),
            zone6 = sanitizeZoneList(spec.zone6),
        }
    end
    return copy
end

function toolbox.getHUDZones()
    local config, err = currentData()
    if not config then return nil, err end
    local spec, specKey, specIdx, specName = ensureActiveSpec(config)
    local z1 = (type(toolbox.getBuffWatchList) == "function" and Safe.call(toolbox.getBuffWatchList)) or {}
    return {
        classToken = Safe.playerClass() or "WARRIOR",
        specKey = specKey,
        specIndex = specIdx,
        specName = specName,
        specLabel = TalentSpecs and TalentSpecs.GetSpecLabel(specKey) or specKey,
        align = DB and DB.Get("hud", "zoneAlign", "towardCenter") or "towardCenter",
        customized = spec and spec.customized == true or false,
        zones = {
            zone1 = z1,
            zone2 = spec and sanitizeZoneList(spec.zone2) or {},
            zone3 = spec and sanitizeZoneList(spec.zone3) or {},
            zone4 = spec and sanitizeZoneList(spec.zone4) or {},
            zone5 = spec and sanitizeZoneList(spec.zone5) or {},
            zone6 = spec and sanitizeZoneList(spec.zone6) or {},
        },
    }
end

local function font(parent, template)
    local value = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
    value:SetJustifyH("CENTER")
    return value
end

local function background(parent, r, g, b, a)
    local texture = parent:CreateTexture(nil, "BACKGROUND")
    texture:SetAllPoints()
    texture:SetColorTexture(r, g, b, a)
    return texture
end

local function createCompactResource(parent, width)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(width, 20)
    holder:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    holder:EnableMouse(false)

    local outer = holder:CreateTexture(nil, "BACKGROUND")
    outer:SetAllPoints()
    outer:SetColorTexture(0.02, 0.02, 0.02, 0.96)

    local inner = holder:CreateTexture(nil, "BACKGROUND", nil, 1)
    inner:SetPoint("TOPLEFT", 1, -1)
    inner:SetPoint("BOTTOMRIGHT", -1, 1)
    inner:SetColorTexture(0.10, 0.09, 0.08, 0.92)

    local fill = CreateFrame("StatusBar", nil, holder)
    fill:SetPoint("TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMRIGHT", -1, 1)
    fill:EnableMouse(false)
    fill:SetStatusBarTexture(MEDIA .. "BarFill.tga")
    fill:SetStatusBarColor(1, 0.85, 0.25, 1)
    fill:SetMinMaxValues(0, 1)
    fill:SetValue(0)
    holder.fill = fill

    -- Subtle top sheen highlight (WeakAuras / Lulu polish)
    local sheen = fill:CreateTexture(nil, "ARTWORK", nil, 2)
    sheen:SetPoint("TOPLEFT", fill, "TOPLEFT", 0, 0)
    sheen:SetPoint("TOPRIGHT", fill, "TOPRIGHT", 0, 0)
    sheen:SetHeight(6)
    sheen:SetColorTexture(1, 1, 1, 0.08)

    local overlay = CreateFrame("Frame", nil, holder)
    overlay:SetAllPoints(holder)
    overlay:EnableMouse(false)
    if type(fill.GetFrameLevel) == "function" then
        overlay:SetFrameLevel(fill:GetFrameLevel() + 2)
    end
    holder.value = font(overlay, "NumberFontNormal")
    holder.value:SetPoint("CENTER", overlay, "CENTER", 0, 0)
    holder.value:SetShadowColor(0, 0, 0, 1)
    holder.value:SetShadowOffset(1, -1)
    holder.value:SetText("—")

    -- Inline bidirectional CC alert banner (only visible while self or target is CC'd)
    local ccBanner = CreateFrame("Frame", nil, holder)
    ccBanner:SetPoint("TOPLEFT", 1, -1)
    ccBanner:SetPoint("BOTTOMRIGHT", -1, 1)
    if type(overlay.GetFrameLevel) == "function" then
        ccBanner:SetFrameLevel(overlay:GetFrameLevel() + 4)
    end
    local ccBg = ccBanner:CreateTexture(nil, "BACKGROUND")
    ccBg:SetAllPoints()
    ccBg:SetColorTexture(0.62, 0.12, 0.12, 0.96)
    local ccTxt = ccBanner:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ccTxt:SetPoint("CENTER", 0, 0)
    ccTxt:SetShadowColor(0, 0, 0, 1)
    ccTxt:SetShadowOffset(1, -1)
    ccBanner.bg, ccBanner.text = ccBg, ccTxt
    ccBanner:Hide()
    holder.ccBanner = ccBanner

    return holder
end

-- Luxthos / Lulu WA Unified Equal-Height Dual-Wing Row Layout:
-- Keeps both wings (Zone 3 + Zone 4, or Zone 5 + Zone 6) at identical icon height S,
-- separated by a crisp center divider gap and symmetrically centered within totalW.
local function computeMonitorRowLayout(nLeft, nRight, totalW, maxSize, minSize, gap, midGap)
    local total = nLeft + nRight
    if total <= 0 then return maxSize, {}, {}, nil end
    local effGap = (total >= 10) and math.min(gap, 2) or gap
    local hasBoth = (nLeft > 0 and nRight > 0)
    local gapsW = (nLeft > 1 and (nLeft - 1) * effGap or 0)
        + (nRight > 1 and (nRight - 1) * effGap or 0)
        + (hasBoth and midGap or 0)
    local avail = math.max(total * 16, totalW - gapsW)
    local raw = math.floor(avail / total)
    local size = math.min(maxSize, math.max(minSize, raw))
    if total * size + gapsW > totalW then
        size = math.max(16, math.floor((totalW - gapsW) / total))
    end

    local leftW = nLeft > 0 and (nLeft * size + (nLeft - 1) * effGap) or 0
    local rightW = nRight > 0 and (nRight * size + (nRight - 1) * effGap) or 0
    local usedW = leftW + rightW + (hasBoth and midGap or 0)
    local startX = math.floor((totalW - usedW) / 2 + 0.5)

    local leftPos, rightPos = {}, {}
    for i = 1, nLeft do
        leftPos[i] = startX + (i - 1) * (size + effGap)
    end
    local rightStart = startX + leftW + (hasBoth and midGap or 0)
    for i = 1, nRight do
        rightPos[i] = rightStart + (i - 1) * (size + effGap)
    end
    local divX = hasBoth and (startX + leftW + math.floor(midGap / 2)) or nil
    return size, leftPos, rightPos, divX
end

local function computeTopStripHeight(mode)
    if mode ~= "monitorOnly" then return 0 end
    if DB and DB.Get("hud", "showClassPlugins", true) == false then return 0 end
    local cls = Safe.playerClass()
    if cls == "SHAMAN" then return 30 end
    if cls == "ROGUE" or cls == "DRUID" then return 10 end
    return 0
end

local function getActiveMode()
    if hud and (hud.activeMode == "fullBronze" or hud.activeMode == "monitorOnly") then
        return hud.activeMode
    end
    if DB and type(DB.GetHUDMode) == "function" then
        local m = DB.GetHUDMode()
        if m == "fullBronze" or m == "monitorOnly" then return m end
    end
    return "fullBronze"
end

local function getActiveButtonStyle(mode)
    local raw = DB and DB.Get("hud", "buttonStyle", "auto") or "auto"
    local activeMode = mode or getActiveMode()
    if Theme and type(Theme.ResolveButtonStyle) == "function" then
        return Theme.ResolveButtonStyle(raw, activeMode)
    end
    return {
        id = (activeMode == "monitorOnly") and "flat" or "bronze",
        flat = (activeMode == "monitorOnly"),
        frame = MEDIA .. "SlotFrame.tga",
        empty = MEDIA .. "SlotEmpty.tga",
        inset = 3,
        texCoord = {0.06, 0.94, 0.06, 0.94},
    }
end

function toolbox.getHUDAuraDockSpec(side)
    local mode = getActiveMode()
    local btnStyle = getActiveButtonStyle(mode)
    if mode == "monitorOnly" then
        local monW = (DB and DB.Get("hud", "monitorWidth", 376)) or 376
        local midGap = 8
        local halfW = math.floor((monW - midGap) / 2)
        local topStrip = computeTopStripHeight("monitorOnly")
        return {
            width = halfW,
            x = (side == "right") and (halfW + midGap) or 0,
            y = topStrip + 4,
            maxSize = 34,
            minSize = 24,
            flatSkin = btnStyle.flat == true,
            buttonStyle = btnStyle,
        }
    end
    local isShaman = Safe.playerClass() == "SHAMAN"
    return {
        width = TalentSpecs and TalentSpecs.ZONE_WIDTH or 286,
        x = (side == "right") and (isShaman and 449 or 419) or (isShaman and -15 or 15),
        y = 1,
        maxSize = 46,
        minSize = 30,
        flatSkin = btnStyle.flat == true,
        buttonStyle = btnStyle,
    }
end

local EXECUTE_THRESHOLDS = {
    WARRIOR = 0.20,
    PALADIN = 0.20,
    HUNTER  = 0.20,
    WARLOCK = 0.25,
}

-- Dormant damage-trail animator: zero OnUpdate when no bar is actively decaying!
local lagTickerFrame = CreateFrame("Frame")
local lagActiveBars = {}
local lagActiveCount = 0
local lagTickerArmed = false

local function onLagTick(_, dt)
    if lagActiveCount <= 0 then
        lagTickerArmed = false
        lagTickerFrame:SetScript("OnUpdate", nil)
        return
    end
    local step = (dt or 0.016) * 2.8
    for bar in pairs(lagActiveBars) do
        local cur, target = bar._lagRatio or 0, bar._lagTargetRatio or 0
        if cur <= target + 0.004 or not bar:IsVisible() then
            bar._lagRatio = target
            if bar.lagFill then Safe.setValue(bar.lagFill, target) end
            lagActiveBars[bar] = nil
            lagActiveCount = math.max(0, lagActiveCount - 1)
        else
            local nextR = cur - math.max((cur - target) * step * 3.0, step * 0.12)
            if nextR < target then nextR = target end
            bar._lagRatio = nextR
            if bar.lagFill then Safe.setValue(bar.lagFill, nextR) end
        end
    end
    if lagActiveCount <= 0 then
        lagTickerArmed = false
        lagTickerFrame:SetScript("OnUpdate", nil)
    end
end

local function attachDamageTrail(bar, current, maximum)
    if not bar.lagFill then return end
    if not Safe.finite(current) or not Safe.finite(maximum) or maximum <= 0 then
        Safe.setValue(bar.lagFill, 0)
        bar._lagRatio, bar._lagTargetRatio = 0, 0
        if lagActiveBars[bar] then
            lagActiveBars[bar] = nil
            lagActiveCount = math.max(0, lagActiveCount - 1)
        end
        return
    end
    local ratio = math.max(0, math.min(1, current / maximum))
    local prev = bar._lagRatio
    bar._lagTargetRatio = ratio
    if prev == nil or ratio >= prev or (prev - ratio) > 0.85 then
        bar._lagRatio = ratio
        Safe.setValue(bar.lagFill, ratio)
        if lagActiveBars[bar] then
            lagActiveBars[bar] = nil
            lagActiveCount = math.max(0, lagActiveCount - 1)
        end
    else
        if not lagActiveBars[bar] then
            lagActiveBars[bar] = true
            lagActiveCount = lagActiveCount + 1
        end
        if not lagTickerArmed then
            lagTickerArmed = true
            lagTickerFrame:SetScript("OnUpdate", onLagTick)
        end
    end
end

local function healthBar(parent, unit, x)
    local panel = CreateFrame("Frame", nil, parent)
    panel:SetSize(286, 48)
    panel:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -64)
    panel:EnableMouse(false)
    local back = panel:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetTexture(MEDIA .. "BarPanel.tga")

    -- Restrained damage-loss lag trail (behind main health bar, zero idle CPU!)
    local lagFill = CreateFrame("StatusBar", nil, panel)
    lagFill:SetSize(276, 40)
    lagFill:SetPoint(unit == "player" and "RIGHT" or "LEFT", panel, unit == "player" and "RIGHT" or "LEFT", unit == "player" and -5 or 5, 0)
    lagFill:EnableMouse(false)
    lagFill:SetStatusBarTexture(MEDIA .. "BarFill.tga")
    lagFill:SetStatusBarColor(0.96, 0.86, 0.60, 0.52)
    lagFill:SetMinMaxValues(0, 1)
    lagFill:SetValue(0)
    local lagBg = lagFill:CreateTexture(nil, "BACKGROUND")
    lagBg:SetAllPoints()
    lagBg:SetColorTexture(0.055, 0.048, 0.044, 0.92)

    local bar = CreateFrame("StatusBar", nil, panel)
    bar:SetSize(276, 40)
    bar:SetPoint(unit == "player" and "RIGHT" or "LEFT", panel, unit == "player" and "RIGHT" or "LEFT", unit == "player" and -5 or 5, 0)
    bar:EnableMouse(false)
    if type(lagFill.GetFrameLevel) == "function" then bar:SetFrameLevel(lagFill:GetFrameLevel() + 1) end
    bar:SetStatusBarTexture(MEDIA .. "BarFill.tga")
    bar:SetStatusBarColor(1, 1, 1, 1)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    bar.lagFill = lagFill
    bar._onHealthUpdated = attachDamageTrail
    local gloss = bar:CreateTexture(nil, "ARTWORK", nil, 2)
    gloss:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0)
    gloss:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, 0)
    gloss:SetHeight(14)
    gloss:SetColorTexture(1, 1, 1, 0.08)
    local shade = bar:CreateTexture(nil, "ARTWORK", nil, 2)
    shade:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, 0)
    shade:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 0)
    shade:SetHeight(12)
    shade:SetColorTexture(0, 0, 0, 0.22)
    if unit == "target" then
        local thresh = EXECUTE_THRESHOLDS[Safe.playerClass() or ""]
        if thresh then
            local tick = bar:CreateTexture(nil, "OVERLAY", nil, 2)
            tick:SetSize(1, 40)
            tick:SetPoint("LEFT", bar, "LEFT", math.floor(276 * thresh + 0.5), 0)
            tick:SetColorTexture(0.96, 0.80, 0.34, 0.62)
            tick:Hide()
            bar.execTick = tick
        end
    end

    local textLayer = bar
    if type(CreateUnitHealPredictionCalculator) == "function"
        and type(UnitGetDetailedHealPrediction) == "function"
        and Enum and Enum.UnitIncomingHealClampMode
        and type(Enum.UnitIncomingHealClampMode.MissingHealth) == "number" then
        local prediction, layer
        local ok = pcall(function()
            local calculator = CreateUnitHealPredictionCalculator()
            calculator:SetIncomingHealClampMode(Enum.UnitIncomingHealClampMode.MissingHealth)
            calculator:SetIncomingHealOverflowPercent(1)
            local filled = bar:GetStatusBarTexture()
            if not filled then error("health texture unavailable") end
            prediction = CreateFrame("StatusBar", nil, bar)
            prediction:EnableMouse(false)
            prediction:SetPoint("TOPLEFT", filled, "TOPRIGHT")
            prediction:SetPoint("BOTTOMLEFT", filled, "BOTTOMRIGHT")
            prediction:SetWidth(276)
            prediction:SetStatusBarTexture(MEDIA .. "BarFill.tga")
            prediction:SetStatusBarColor(0.35, 1, 0.55, 0.65)
            prediction:SetMinMaxValues(0, 1)
            prediction:SetValue(0)
            layer = CreateFrame("Frame", nil, bar)
            layer:EnableMouse(false)
            layer:SetAllPoints(bar)
            layer:SetFrameLevel(prediction:GetFrameLevel() + 1)
            bar.healPrediction, bar.healCalculator = prediction, calculator
        end)
        if ok then textLayer = layer
        elseif prediction then pcall(prediction.Hide, prediction) end
    end

    local caption = font(textLayer, "GameFontHighlight")
    caption:SetPoint(unit == "player" and "LEFT" or "RIGHT", bar, unit == "player" and "LEFT" or "RIGHT", unit == "player" and 10 or -10, 5)
    caption:SetWidth(138)
    caption:SetJustifyH(unit == "player" and "LEFT" or "RIGHT")
    if type(caption.SetWordWrap) == "function" then caption:SetWordWrap(false) end
    if type(caption.SetMaxLines) == "function" then caption:SetMaxLines(1) end
    caption:SetText(unit == "target" and "" or "—")
    caption:SetShadowColor(0, 0, 0, 1)
    caption:SetShadowOffset(1, -1)
    bar.nameLabel = caption

    local level = font(textLayer, "GameFontNormalSmall")
    level:SetPoint(unit == "player" and "LEFT" or "RIGHT", bar,
        unit == "player" and "LEFT" or "RIGHT", unit == "player" and 10 or -10, -10)
    level:SetJustifyH(unit == "player" and "LEFT" or "RIGHT")
    level:SetText("")
    level:SetShadowColor(0, 0, 0, 1)
    level:SetShadowOffset(1, -1)
    bar.levelLabel = level

    bar.text = font(textLayer, "GameFontHighlight")
    bar.text:SetPoint(unit == "player" and "RIGHT" or "LEFT", bar,
        unit == "player" and "RIGHT" or "LEFT", unit == "player" and -10 or 10, 0)
    bar.text:SetJustifyH(unit == "player" and "RIGHT" or "LEFT")
    bar.text:SetShadowColor(0, 0, 0, 1)
    bar.text:SetShadowOffset(1, -1)
    bar.text:SetText(unit == "target" and "" or "—")

    if bar.healPrediction then
        local amount = font(textLayer, "GameFontHighlightSmall")
        amount:SetPoint("CENTER", bar, "CENTER", 0, 0)
        amount:SetWidth(80)
        amount:SetTextColor(0.72, 1, 0.75, 1)
        amount:SetShadowColor(0, 0, 0, 1)
        amount:SetShadowOffset(1, -1)
        amount:SetText("")
        bar.healAmount = amount
    end

    local button = CreateFrame("Button", nil, panel, "SecureUnitButtonTemplate")
    button:SetAllPoints(panel)
    if type(textLayer.GetFrameLevel) == "function" and type(button.SetFrameLevel) == "function" then
        button:SetFrameLevel(textLayer:GetFrameLevel() + 1)
    end
    button:EnableMouse(true)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:SetAttribute("*type1", "target")
    button:SetAttribute("*type2", "togglemenu")
    button:SetAttribute("unit", unit)
    local hoverOverlay = button:CreateTexture(nil, "HIGHLIGHT")
    hoverOverlay:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0)
    hoverOverlay:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 0)
    hoverOverlay:SetColorTexture(1, 0.93, 0.72, 0.11)
    button:SetScript("OnEnter", Safe.wrapScript("BronzeHUD.UnitEnter", function(self)
        bar._hovered = true
        if updateHealthValue then updateHealthValue(bar, unit) end
        Safe.setUnitTooltip(self, unit, unit == "player" and "ANCHOR_TOPLEFT" or "ANCHOR_TOPRIGHT", Safe.appendUnitHealthTooltip)
    end))
    button:SetScript("OnLeave", function(self)
        bar._hovered = false
        if updateHealthValue then updateHealthValue(bar, unit) end
        Safe.hideTooltipIfOwned(self)
    end)
    button:SetScript("OnHide", function()
        bar._hovered = false
    end)
    if unit == "target" then RegisterUnitWatch(button) end
    bar.clickButton = button
    return bar
end

local function resource(parent, x)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(110, 110)
    holder:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -33)
    holder:EnableMouse(false)
    local empty = holder:CreateTexture(nil, "BACKGROUND")
    empty:SetAllPoints()
    empty:SetTexture(MEDIA .. "OrbFill.tga")
    empty:SetVertexColor(0.18, 0.18, 0.18, 0.85)
    local fill = CreateFrame("StatusBar", nil, holder)
    fill:SetAllPoints(holder)
    fill:EnableMouse(false)
    fill:SetOrientation("VERTICAL")
    if type(fill.SetRotatesTexture) == "function" then fill:SetRotatesTexture(false) end
    fill:SetStatusBarTexture(MEDIA .. "OrbFill.tga")
    fill:SetStatusBarColor(1, 1, 1, 1)
    fill:SetMinMaxValues(0, 1)
    fill:SetValue(0)
    holder.fill = fill
    local texture = fill:GetStatusBarTexture()
    if texture and type(holder.CreateMaskTexture) == "function" and type(texture.AddMaskTexture) == "function" then
        local mask = holder:CreateMaskTexture()
        mask:SetAllPoints(holder)
        mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        texture:AddMaskTexture(mask)
        holder.mask = mask
    end
    local overlay = CreateFrame("Frame", nil, holder)
    overlay:SetAllPoints(holder)
    overlay:EnableMouse(false)
    if type(overlay.SetFrameLevel) == "function" and type(fill.GetFrameLevel) == "function" then
        overlay:SetFrameLevel(fill:GetFrameLevel() + 1)
    end
    local rim = overlay:CreateTexture(nil, "OVERLAY")
    rim:SetAllPoints()
    rim:SetTexture(MEDIA .. "OrbRing.tga")
    holder.value = font(overlay, "GameFontHighlight")
    if type(holder.value.GetFont) == "function" and type(holder.value.SetFont) == "function" then
        local path, size, flags = holder.value:GetFont()
        if Safe.readable(path) and type(path) == "string" and Safe.finite(size) then
            pcall(holder.value.SetFont, holder.value, path, (size + 4) * 1.5, flags)
        end
    end
    holder.value:SetPoint("CENTER")
    holder.value:SetText("—")
    return holder
end

local function percent(current, maximum)
    if not Safe.finite(current) or not Safe.finite(maximum) or maximum <= 0 then return "—" end
    return string.format("%d%%", math.max(0, math.min(100, math.floor(current / maximum * 100 + 0.5))))
end

local function formatCompactHP(v)
    if not Safe.finite(v) then return nil end
    if v >= 1000000 then
        return string.format("%.2fM", v / 1000000)
    elseif v >= 10000 then
        return string.format("%.1fk", v / 1000)
    end
    return tostring(math.floor(v + 0.5))
end

-- Reusable zero-allocation pcall helpers (eliminate per-event closure churn!)
local secretAbbrevBroken = false
local function callFormatHealthExact(label, current, maximum)
    label:SetFormattedText("%.0f / %.0f", current, maximum)
end
local function callFormatHealthRawAndPct(label, current, unit, curve)
    label:SetFormattedText("%.0f · %.0f%%", current, UnitHealthPercent(unit, true, curve))
end
local function callFormatHealthAbbrevAndPct(label, abbrevFn, current, unit, curve)
    local s = abbrevFn(current)
    if s == nil or (Safe.readable(s) and s == "") then error("abbrev empty") end
    label:SetFormattedText("%s · %.0f%%", s, UnitHealthPercent(unit, true, curve))
end
local function callFormatHealthAbbrevExact(label, abbrevFn, current, maximum)
    local sc, sm = abbrevFn(current), abbrevFn(maximum)
    if sc == nil or sm == nil then error("abbrev nil") end
    if (Safe.readable(sc) and sc == "") or (Safe.readable(sm) and sm == "") then error("abbrev empty") end
    label:SetFormattedText("%s / %s", sc, sm)
end
local function callFormatHealthPct(label, unit, curve)
    label:SetFormattedText("%.0f%%", UnitHealthPercent(unit, true, curve))
end
local function callFormatPowerPct(label, powerType, curve)
    label:SetFormattedText("%.0f", UnitPowerPercent("player", powerType, false, curve))
end
local function readReactionColor(colors, reaction)
    local color = colors[reaction]
    if color then return color.r, color.g, color.b end
end
local function readSurnameSep()
    return Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR
end
local function readHealCalc(unit, calculator)
    UnitGetDetailedHealPrediction(unit, "player", calculator)
    local _, fromPlayer = calculator:GetIncomingHeals()
    local rawVal
    if type(calculator.GetTotalIncomingHealsFromHealer) == "function" then
        rawVal = calculator:GetTotalIncomingHealsFromHealer()
    end
    return fromPlayer, calculator:GetMaximumHealth(), rawVal
end
local function setBarRangeAndValue(bar, maximum, current)
    Safe.setMinMax(bar, 0, maximum)
    Safe.setValue(bar, current)
end
local function readPowerPalette(colors, key)
    local color = colors[key]
    if Safe.tableOK(color) then return color.r, color.g, color.b end
end

local function healthPercentText(label, unit, current, maximum, hovered)
    local visible = percent(current, maximum)
    if visible ~= "—" then
        if hovered then
            Safe.setText(label, string.format("%d / %d", math.floor(current + 0.5), math.floor(maximum + 0.5)))
            return
        end
        local curStr = formatCompactHP(current)
        if curStr then
            Safe.setText(label, curStr .. " · " .. visible)
            return
        end
    end
    -- Interface 16001 Secret Values C++ FontString passthrough (zero Lua arithmetic/comparison on secrets!)
    local hasSecret = (not Safe.readable(current)) or (not Safe.readable(maximum))
    if visible == "—" and hasSecret and type(label.SetFormattedText) == "function" then
        local curve = CurveConstants and CurveConstants.ScaleTo100
        local hasPct = curve and type(UnitHealthPercent) == "function"
        local abbrevFn = (not secretAbbrevBroken) and _G.AbbreviateNumbers
        if type(abbrevFn) ~= "function" then abbrevFn = nil end
        label._thText = nil

        if hovered and current ~= nil and maximum ~= nil then
            if pcall(callFormatHealthExact, label, current, maximum) then return end
            if abbrevFn then
                if pcall(callFormatHealthAbbrevExact, label, abbrevFn, current, maximum) then return end
                secretAbbrevBroken = true
                abbrevFn = nil
            end
        end

        if current ~= nil then
            if unit ~= "player" and abbrevFn and hasPct then
                if pcall(callFormatHealthAbbrevAndPct, label, abbrevFn, current, unit, curve) then return end
                secretAbbrevBroken = true
                abbrevFn = nil
            end
            if hasPct and pcall(callFormatHealthRawAndPct, label, current, unit, curve) then return end
            if maximum ~= nil and pcall(callFormatHealthExact, label, current, maximum) then return end
            if abbrevFn and hasPct then
                if pcall(callFormatHealthAbbrevAndPct, label, abbrevFn, current, unit, curve) then return end
                secretAbbrevBroken = true
            end
        end

        if hasPct and pcall(callFormatHealthPct, label, unit, curve) then return end
    end
    Safe.setText(label, visible)
end

local function powerPercentText(label, powerType, current, maximum)
    local visible = percent(current, maximum)
    if visible ~= "—" then visible = visible:sub(1, -2) end
    local curve = CurveConstants and CurveConstants.ScaleTo100
    if visible == "—" and curve and type(UnitPowerPercent) == "function" and type(label.SetFormattedText) == "function" then
        label._thText = nil
        local ok = pcall(callFormatPowerPct, label, powerType, curve)
        if ok then return end
    end
    Safe.setText(label, visible)
end

local function validColor(r, g, b)
    return Safe.finite(r) and Safe.finite(g) and Safe.finite(b)
        and r >= 0 and r <= 1 and g >= 0 and g <= 1 and b >= 0 and b <= 1
end

local function unitClassColor(unit)
    if Safe.call(UnitIsPlayer, unit) ~= true then return 0.55, 0.55, 0.55 end
    local _, token = Safe.call2(UnitClass, unit)
    if not Safe.readable(token) or type(token) ~= "string" then return 0.55, 0.55, 0.55 end
    return ClassInfo.colorForClass(token)
end

local function applySelectionColor(bar, unit)
    if type(UnitSelectionColor) == "function" then
        local ok, r, g, b = pcall(UnitSelectionColor, unit)
        if ok and (not Safe.readable(r) or not Safe.readable(g) or not Safe.readable(b) or validColor(r, g, b)) then
            if Safe.readable(r) and Safe.readable(g) and Safe.readable(b) then
                Safe.setStatusBarColor(bar, r, g, b, 1)
                return true
            elseif pcall(bar.SetStatusBarColor, bar, r, g, b, 1) then
                bar._thSBR = nil
                return true
            end
        end
    end
    local reaction = Safe.call(UnitReaction, unit, "player")
    local colors = FACTION_BAR_COLORS
    if not Safe.finite(reaction) or reaction ~= math.floor(reaction) or not Safe.tableOK(colors) then return false end
    local ok, r, g, b = pcall(readReactionColor, colors, reaction)
    if ok and validColor(r, g, b) then
        Safe.setStatusBarColor(bar, r, g, b, 1)
        return true
    end
    return false
end

local function showOwnSurname()
    local getter = type(GetCVarBool) == "function" and GetCVarBool or (C_CVar and C_CVar.GetCVarBool)
    return Safe.call(getter, "UnitSurnameOwn") == true
end

local function updateUnitName(label, unit)
    local name, second = Safe.call2(UnitFullName, unit)
    if Safe.readable(name) and (type(name) ~= "string" or name == "") then
        name, second = Safe.call2(UnitName, unit)
    end
    if unit == "player" and not showOwnSurname() then
        local getter = NameUtil and NameUtil.GetUnitFirstName
        if type(getter) == "function" then
            local ok, first = pcall(getter, unit)
            if ok and not Safe.readable(first) then Safe.setText(label, "未知"); return
            elseif ok and type(first) == "string" and first ~= "" then Safe.setText(label, first); return end
        end
        if not Safe.readable(name) or type(name) ~= "string" or name == "" then Safe.setText(label, "未知"); return end
        local ok, separator = pcall(readSurnameSep)
        if not ok or not Safe.readable(separator) or type(separator) ~= "string" or separator == "" then
            Safe.setText(label, "未知"); return
        end
        local index = name:find(separator, 1, true)
        if index == 1 then Safe.setText(label, "未知"); return end
        if index then name = name:sub(1, index - 1) end
        Safe.setText(label, name)
        return
    end
    if not Safe.readable(name) then
        label._thText = nil
        if not pcall(label.SetText, label, name) then Safe.setText(label, "未知") end
        return
    end
    if type(name) ~= "string" or name == "" then Safe.setText(label, "未知"); return end
    if (unit ~= "player" or showOwnSurname())
        and Safe.readable(second) and type(second) == "string" and second ~= "" then
        name = name .. " " .. second
    end
    Safe.setText(label, name)
end

local function clearHealthPrediction(bar)
    if bar.healPrediction then Safe.setValue(bar.healPrediction, 0) end
    if bar.healAmount then Safe.setText(bar.healAmount, "") end
end

local function updateHealthPrediction(bar, unit)
    local prediction, calculator = bar.healPrediction, bar.healCalculator
    if not prediction or not calculator then return end
    local ok, own, maximum, raw = pcall(readHealCalc, unit, calculator)
    if not ok then clearHealthPrediction(bar); return end
    if not pcall(setBarRangeAndValue, prediction, maximum, own) then
        clearHealthPrediction(bar)
        return
    end
    if bar.healAmount then
        if Safe.finite(raw) and raw > 0 then Safe.setText(bar.healAmount, "+" .. tostring(math.floor(raw + 0.5)))
        else Safe.setText(bar.healAmount, "") end
    end
end

local function updateHealthIdentity(bar, unit)
    local present = Safe.call2(UnitExists, unit)
    if not Safe.readable(present) or present ~= true then
        clearHealthPrediction(bar)
        Safe.setStatusBarColor(bar, 0.55, 0.55, 0.55, 1)
        Safe.setMinMax(bar, 0, 1); Safe.setValue(bar, 0)
        if unit == "target" and Safe.readable(present) then
            Safe.setText(bar.nameLabel, ""); Safe.setText(bar.text, "")
        else
            Safe.setText(bar.nameLabel, not Safe.readable(present) and "未知" or "—")
            Safe.setText(bar.text, "—")
        end
        Safe.setText(bar.levelLabel, "")
        if bar.execTick then Safe.setShown(bar.execTick, false) end
        if bar.lagFill then Safe.setValue(bar.lagFill, 0); bar._lagRatio = nil end
        bar._thUnitPresent = false
        return false
    end
    bar._thUnitPresent = true
    if bar.execTick then
        local hostile = Safe.call(UnitCanAttack, "player", unit) == true
        Safe.setShown(bar.execTick, hostile)
    end
    local level = Safe.call(UnitLevel, unit)
    local cls = type(UnitClassification) == "function" and Safe.call(UnitClassification, unit) or nil
    if not Safe.readable(cls) or type(cls) ~= "string" then cls = nil end
    local lvlText, lr, lg, lb
    if cls == "worldboss" or (Safe.finite(level) and level == -1) then
        lvlText, lr, lg, lb = "首领 ??", 1.0, 0.36, 0.28
    elseif Safe.validID(level) then
        if cls == "elite" or cls == "rareelite" then
            lvlText, lr, lg, lb = tostring(level) .. (cls == "rareelite" and "★+" or "+"), 1.0, 0.84, 0.26
        elseif cls == "rare" then
            lvlText, lr, lg, lb = tostring(level) .. "★", 0.76, 0.86, 1.0
        else
            lvlText, lr, lg, lb = "Lv." .. tostring(level), 0.86, 0.82, 0.72
        end
    else
        lvlText = ""
    end
    Safe.setText(bar.levelLabel, lvlText)
    if lr and bar._thLvlC ~= lr then
        bar._thLvlC = lr
        bar.levelLabel:SetTextColor(lr, lg, lb)
    end
    updateUnitName(bar.nameLabel, unit)
    local player = Safe.call(UnitIsPlayer, unit)
    if unit ~= "target" or player == true or not applySelectionColor(bar, unit) then
        local r, g, b = unitClassColor(unit)
        Safe.setStatusBarColor(bar, r, g, b, 1)
    end
    return true
end

updateHealthValue = function(bar, unit)
    if bar._thUnitPresent == false then
        if Safe.call2(UnitExists, unit) ~= true then return end
        updateHealthIdentity(bar, unit)
    elseif bar._thUnitPresent == nil then
        if not updateHealthIdentity(bar, unit) then return end
    end
    local current, maximum = Safe.call2(UnitHealth, unit), Safe.call2(UnitHealthMax, unit)
    local ok = pcall(setBarRangeAndValue, bar, maximum, current)
    if not ok then Safe.setMinMax(bar, 0, 1); Safe.setValue(bar, 0) end
    healthPercentText(bar.text, unit, current, maximum, bar._hovered == true)
    updateHealthPrediction(bar, unit)
    if type(bar._onHealthUpdated) == "function" then
        bar._onHealthUpdated(bar, current, maximum)
    end
end

local function updateHealth(bar, unit)
    if not updateHealthIdentity(bar, unit) then return end
    updateHealthValue(bar, unit)
end

local function paletteColor(key)
    local colors = PowerBarColor
    if not Safe.readable(key) or (type(key) ~= "string" and type(key) ~= "number")
        or not Safe.tableOK(colors) then return end
    local ok, r, g, b = pcall(readPowerPalette, colors, key)
    if ok and validColor(r, g, b) then return r, g, b end
end

local function defaultPowerColor(powerType, token, altR, altG, altB)
    local r, g, b = paletteColor(token)
    if r then return r, g, b end
    if validColor(altR, altG, altB) then return altR, altG, altB end
    r, g, b = paletteColor(powerType)
    if r then return r, g, b end
    return 1, 1, 1
end

local function updateResource(ball, powerType, token, altR, altG, altB)
    local r, g, b = defaultPowerColor(powerType, token, altR, altG, altB)
    Safe.setStatusBarColor(ball.fill, r, g, b, 1)
    if not Safe.finite(powerType) then
        Safe.setMinMax(ball.fill, 0, 1); Safe.setValue(ball.fill, 0)
        Safe.setText(ball.value, "—"); return
    end
    local current, maximum = Safe.call2(UnitPower, "player", powerType), Safe.call2(UnitPowerMax, "player", powerType)
    if (Safe.readable(current) and not Safe.finite(current))
        or (Safe.readable(maximum) and (not Safe.finite(maximum) or maximum <= 0)) then
        Safe.setMinMax(ball.fill, 0, 1); Safe.setValue(ball.fill, 0)
        Safe.setText(ball.value, "—"); return
    end
    local ok = pcall(setBarRangeAndValue, ball.fill, maximum, current)
    if not ok then Safe.setMinMax(ball.fill, 0, 1); Safe.setValue(ball.fill, 0) end
    powerPercentText(ball.value, powerType, current, maximum)
end

local function updatePlayerPower()
    if not hud or not hud:IsShown() then return end
    local activeBall = (hud.activeMode == "monitorOnly") and hud.compactResource or hud.primary
    if not activeBall then return end
    local ok, powerType, token, altR, altG, altB = pcall(UnitPowerType, "player")
    if not ok or not Safe.finite(powerType) then
        updateResource(activeBall, nil)
    else
        updateResource(activeBall, powerType, token, altR, altG, altB)
    end
end

local function computeTargetHUDAlpha()
    if unlocked then return 1.0 end
    local vis = DB and DB.Get("hud", "visibilityMode", "always") or "always"
    if vis == "always" then return 1.0 end
    local inCombat = Safe.inCombat()
    local hasTarget = Safe.call(UnitExists, "target") == true
    local hasCC = hud and hud.lastCCActive == true
    if inCombat or hasTarget or hasCC then return 1.0 end
    if vis == "combatOrTarget" then return 0.0 end
    local ooc = DB and DB.Get("hud", "oocAlpha", 0.35) or 0.35
    if not Safe.finite(ooc) then ooc = 0.35 end
    return math.max(0.0, math.min(1.0, ooc))
end

local function isZoneEnabled(zoneKey)
    if not DB then return true end
    return DB.Get("hud", zoneKey .. "Enabled", true) ~= false
end

local function applyHUDVisibilityAlpha(forceSync)
    if not hud or not hud:IsShown() then return end
    local alpha = computeTargetHUDAlpha()
    local scale = DB and DB.Get("hud", "scale", 1.0) or 1.0
    local changed = forceSync or hud.lastAppliedAlpha ~= alpha or hud.lastSyncedScale ~= scale
    if not changed then return end
    local prevAlpha = hud.lastAppliedAlpha
    hud.lastAppliedAlpha = alpha
    hud.lastSyncedScale = scale
    Safe.setAlpha(hud, alpha)
    if prevAlpha ~= nil and prevAlpha ~= alpha and hud.fadeAnim and hud.fadeAlpha then
        pcall(function()
            hud.fadeAnim:Stop()
            hud.fadeAlpha:SetFromAlpha(prevAlpha)
            hud.fadeAlpha:SetToAlpha(alpha)
            hud.fadeAnim:Play()
        end)
    end
    if type(toolbox.syncBuffMonitorVisuals) == "function" then
        pcall(toolbox.syncBuffMonitorVisuals, scale, alpha)
    end
    if type(toolbox.syncTargetDebuffVisuals) == "function" then
        pcall(toolbox.syncTargetDebuffVisuals, scale, alpha)
    end
    if RotationAdvisor and type(RotationAdvisor.SyncAlpha) == "function" then
        pcall(RotationAdvisor.SyncAlpha, alpha)
    end
end

local function refreshVitals()
    if not hud or not hud:IsShown() then return end
    if hud.activeMode ~= "monitorOnly" then
        updateHealth(hud.player, "player")
        updateHealth(hud.target, "target")
    end
    updatePlayerPower()
    applyHUDVisibilityAlpha()
end

local function stanceForSpell(id)
    if not id or not ClassInfo or type(ClassInfo.stanceForSpell) ~= "function" then return nil, nil end
    return ClassInfo.stanceForSpell(id)
end

local function refreshSlotIcon(slot, id)
    if not slot or not slot.icon or not id then return end
    local _, texture = stanceForSpell(id)
    if not texture then
        texture = ClassInfo and ClassInfo.spellTexture(id) or Safe.call(C_Spell and C_Spell.GetSpellTexture, id)
    end
    if Safe.readable(texture) and (type(texture) == "number" or type(texture) == "string") then
        Safe.setTexture(slot.icon, texture)
        Safe.setShown(slot.icon, true)
    else
        Safe.setShown(slot.icon, false)
    end
end

local function refreshAllSlotIcons()
    if not hud or not character then return end
    for _, slot in ipairs(hud.slots) do
        if slot.spellID then refreshSlotIcon(slot, slot.spellID) end
    end
end

local activeReadySlots = {}
local activeReadyCount = 0

local function removeReadySlot(slot)
    if activeReadySlots[slot] then
        activeReadySlots[slot] = nil
        activeReadyCount = math.max(0, activeReadyCount - 1)
    end
end

local function applyReadyFlashTiming(slot, id, now, start, duration, gcd)
    if not slot or not slot.readyFlash then return end
    if slot.readySpell ~= id then
        slot.readySpell, slot.readyAt = id, nil
        removeReadySlot(slot)
        slot.readyFlash:Stop()
    end
    if not id or not Safe.finite(now) or not Safe.finite(start) or not Safe.finite(duration) or gcd == nil then return end
    if start > 0 and duration > 1.6 and gcd ~= true and start + duration > now then
        slot.readyAt = start + duration
        if not activeReadySlots[slot] then
            activeReadySlots[slot] = true
            activeReadyCount = activeReadyCount + 1
        end
    elseif slot.readyAt then
        local finished = now >= slot.readyAt and now <= slot.readyAt + 1
        slot.readyAt = nil
        removeReadySlot(slot)
        if finished and slot.button:IsShown() then slot.readyFlash:Play() end
    end
end

local function clearCooldownCached(slot)
    if slot._thCdCleared then return end
    slot._thCdCleared = true
    slot._thCdStart, slot._thCdDur = 0, 0
    pcall(slot.cooldown.Clear, slot.cooldown)
end

local function setCooldownCached(slot, start, duration)
    if Safe.finite(start) and Safe.finite(duration) then
        if start == 0 and duration == 0 then
            clearCooldownCached(slot)
            return
        end
        if not slot._thCdCleared and slot._thCdStart == start and slot._thCdDur == duration then return end
        slot._thCdCleared = false
        slot._thCdStart, slot._thCdDur = start, duration
        pcall(slot.cooldown.SetCooldown, slot.cooldown, start, duration)
    else
        slot._thCdCleared = false
        slot._thCdStart, slot._thCdDur = nil, nil
        pcall(slot.cooldown.SetCooldown, slot.cooldown, start, duration)
    end
end

local function refreshCooldown(slot, id, now)
    if not slot or not slot.cooldown then return end
    if not id then
        applyReadyFlashTiming(slot, nil)
        clearCooldownCached(slot)
        return
    end
    local stanceIndex = stanceForSpell(id)
    if stanceIndex and type(GetShapeshiftFormCooldown) == "function" then
        local ok, start, duration = pcall(GetShapeshiftFormCooldown, stanceIndex)
        if ok and Safe.finite(start) and Safe.finite(duration) then
            applyReadyFlashTiming(slot, id, now, start, duration, false)
            setCooldownCached(slot, start, duration)
            return
        end
    end
    local getDuration = C_Spell and C_Spell.GetSpellCooldownDuration
    if type(getDuration) == "function" and type(slot.cooldown.SetCooldownFromDurationObject) == "function" then
        local duration = Safe.call2(getDuration, id, true)
        if not Safe.readable(duration) or duration then
            slot._thCdCleared = false
            slot._thCdStart, slot._thCdDur = nil, nil
            pcall(slot.cooldown.SetCooldownFromDurationObject, slot.cooldown, duration)
        else
            clearCooldownCached(slot)
        end
        -- Only probe numeric CD for readyFlash when slot already tracks a pending readyAt or duration is readable
        local cd = Safe.call(C_Spell and C_Spell.GetSpellCooldown, id)
        if Safe.tableOK(cd) then
            applyReadyFlashTiming(slot, id, now, Safe.field(cd, "startTime"), Safe.field(cd, "duration"), Safe.field(cd, "isOnGCD"))
        end
        return
    end
    -- Single C_Spell.GetSpellCooldown call feeds BOTH readyFlash AND cooldown widget!
    local cd = Safe.call(C_Spell and C_Spell.GetSpellCooldown, id)
    if not Safe.tableOK(cd) then
        applyReadyFlashTiming(slot, id, now)
        clearCooldownCached(slot)
        return
    end
    local start, duration, gcd = Safe.field(cd, "startTime"), Safe.field(cd, "duration"), Safe.field(cd, "isOnGCD")
    applyReadyFlashTiming(slot, id, now, start, duration, gcd)
    if Safe.finite(start) and Safe.finite(duration) then
        setCooldownCached(slot, start, duration)
    else
        clearCooldownCached(slot)
    end
end

local lastCDRefreshNow = -1
local pendingCDRefresh = false
local function refreshCooldowns(allowCoalesce)
    if not hud or not character then return end
    local now = type(GetTime) == "function" and GetTime() or 0
    if allowCoalesce and now > 0 and (now - lastCDRefreshNow) < 0.12 then
        pendingCDRefresh = true
        return
    end
    pendingCDRefresh = false
    lastCDRefreshNow = now
    for _, slot in ipairs(hud.slots) do refreshCooldown(slot, slot.spellID, now) end
    for _, flyout in ipairs(hud.totemFlyouts or {}) do
        for _, button in ipairs(flyout.buttons) do refreshCooldown(button, button.spellID, now) end
    end
end

local function refreshUsability(slot, id)
    if not slot or not slot.icon or not id then return end
    local stanceIndex = stanceForSpell(id)
    if stanceIndex then
        local ok, _, _, castable, spellID = pcall(GetShapeshiftFormInfo, stanceIndex)
        if ok and Safe.readable(spellID) and spellID == id and Safe.readable(castable) and type(castable) == "boolean" then
            local shade = castable and 1 or 0.4
            Safe.setVertexColor(slot.icon, shade, shade, shade)
            return
        end
    end
    local r, g, b = 1, 1, 1
    local api = C_Spell
    local knownUnusable = false
    if api and type(api.IsSpellUsable) == "function" then
        local ok, usable, insufficient = pcall(api.IsSpellUsable, id)
        if ok and Safe.readable(usable) and type(usable) == "boolean" and not usable then
            knownUnusable = true
            if Safe.readable(insufficient) and insufficient == true then r, g, b = 0.5, 0.5, 1
            else r, g, b = 0.4, 0.4, 0.4 end
        end
    end
    if not knownUnusable and api and type(api.IsSpellInRange) == "function" then
        local ok, inRange = pcall(api.IsSpellInRange, id, "target")
        if ok and Safe.readable(inRange) and inRange == false then r, g, b = 1, 0.25, 0.25 end
    end
    Safe.setVertexColor(slot.icon, r, g, b)
end

local function tickActiveReadySlots(now)
    if activeReadyCount == 0 then return end
    for slot in pairs(activeReadySlots) do
        local readyAt = slot.readyAt
        if not readyAt or now >= readyAt then
            local finished = readyAt ~= nil and now <= readyAt + 1
            slot.readyAt = nil
            removeReadySlot(slot)
            if finished and slot.button:IsShown() and slot.readyFlash then
                slot.readyFlash:Play()
            end
        end
    end
end

local lastUsabilityNow = -1
local pendingUsabilityRefresh = false
local function refreshUsabilityAll(allowCoalesce)
    if not hud or not character or not hud:IsShown() then return end
    local now = type(GetTime) == "function" and GetTime() or 0
    if allowCoalesce and now > 0 and (now - lastUsabilityNow) < 0.12 then
        pendingUsabilityRefresh = true
        return
    end
    pendingUsabilityRefresh = false
    lastUsabilityNow = now
    for _, slot in ipairs(hud.slots) do
        if slot.spellID then
            refreshUsability(slot, slot.spellID)
        end
    end
    for _, flyout in ipairs(hud.totemFlyouts or {}) do
        for _, button in ipairs(flyout.buttons) do refreshUsability(button, button.spellID) end
    end
end

local function resolveCursorSpell()
    if type(GetCursorInfo) ~= "function" then return nil end
    local ok, kind, a, b, c = pcall(GetCursorInfo)
    if not ok or not Safe.readable(kind) then return nil end
    if kind == "spell" then
        if Safe.validID(c) then return c end
        if Safe.finite(a) and C_SpellBook and type(C_SpellBook.GetSpellBookItemInfo) == "function" then
            local bank = (b == "pet" and Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Pet)
                or (Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player) or 0
            local info = Safe.call2(C_SpellBook.GetSpellBookItemInfo, a, bank)
            local sid = Safe.field(info, "spellID")
            if Safe.validID(sid) then return sid end
        end
    elseif kind == "macro" and Safe.finite(a) and type(GetMacroSpell) == "function" then
        local mOk, sid = pcall(GetMacroSpell, a)
        if mOk and Safe.validID(sid) then return sid end
    end
    return nil
end
toolbox.resolveCursorSpell = resolveCursorSpell

local function getSavedZonePos(zoneKey)
    local cfg = character or currentData()
    local zpos = cfg and cfg.zonePositions
    if type(zpos) ~= "table" then return nil end
    local entry = zpos[zoneKey]
    if type(entry) == "table" and Safe.finite(entry.x) and Safe.finite(entry.y) then
        return entry
    end
    return nil
end

local function setSavedZonePos(zoneKey, x, y)
    local cfg = character or currentData()
    if type(cfg) ~= "table" then return false end
    if x == nil or y == nil then
        if type(cfg.zonePositions) == "table" then
            cfg.zonePositions[zoneKey] = nil
        end
        return true
    end
    if not Safe.finite(x) or not Safe.finite(y) then return false end
    if type(cfg.zonePositions) ~= "table" then cfg.zonePositions = {} end
    cfg.zonePositions[zoneKey] = {x = x, y = y}
    return true
end

toolbox.getHUDZonePosition = getSavedZonePos
toolbox.setHUDZonePosition = setSavedZonePos

local function checkRawCurrentSpell(arg)
    if not arg then return false end
    local fn = (C_Spell and type(C_Spell.IsCurrentSpell) == "function" and C_Spell.IsCurrentSpell)
        or (type(IsCurrentSpell) == "function" and IsCurrentSpell)
    if not fn then return false end
    local ok, val = pcall(fn, arg)
    if ok then return val end
    return false
end

local function setQueuedVisible(slot, qf, visible)
    if slot._thQueuedState == visible then return end
    slot._thQueuedState = visible
    if visible then
        Safe.setAlpha(qf, 1)
        Safe.setShown(qf, true)
    else
        Safe.setAlpha(qf, 0)
        Safe.setShown(qf, false)
    end
end

local function applyQueuedSecretBool(slot, qf, val)
    slot._thQueuedState = "secret"
    Safe.setShown(qf, true)
    if type(qf.SetAlphaFromBoolean) == "function" then
        qf._thAlpha = nil
        pcall(qf.SetAlphaFromBoolean, qf, val, 1, 0)
    else
        setQueuedVisible(slot, qf, false)
    end
end

local function refreshQueued(slot, id)
    if not slot or not slot.queuedFrame then return end
    local qf = slot.queuedFrame
    -- Exclude Auto Attack (6603) so melee swing toggle never looks stuck as a queued skill
    if not id or id == 6603 then
        setQueuedVisible(slot, qf, false)
        return
    end
    local val = checkRawCurrentSpell(id)
    if not Safe.readable(val) then
        applyQueuedSecretBool(slot, qf, val)
        return
    end
    if val == true then
        setQueuedVisible(slot, qf, true)
        return
    end
    if slot.queuedSpellName then
        local nv = checkRawCurrentSpell(slot.queuedSpellName)
        if not Safe.readable(nv) then
            applyQueuedSecretBool(slot, qf, nv)
            return
        end
        if nv == true then
            setQueuedVisible(slot, qf, true)
            return
        end
    end
    local extra = slot.queuedExtraIDs
    if extra then
        for i = 1, #extra do
            local rv = checkRawCurrentSpell(extra[i])
            if not Safe.readable(rv) then
                applyQueuedSecretBool(slot, qf, rv)
                return
            end
            if rv == true then
                setQueuedVisible(slot, qf, true)
                return
            end
        end
    end
    setQueuedVisible(slot, qf, false)
end

local function refreshQueuedAll()
    if not hud or not character or not hud:IsShown() then return end
    for _, slot in ipairs(hud.slots) do
        if slot.spellID or slot._thQueuedState ~= false then
            refreshQueued(slot, slot.spellID)
        end
    end
end

local hudDragState, hudDragGhost

local function ensureHUDDragGhost()
    if hudDragGhost then return hudDragGhost end
    local g = CreateFrame("Frame", "TigerHUDTileDragGhost", UIParent)
    g:SetSize(38, 38)
    g:SetFrameStrata("TOOLTIP")
    g:EnableMouse(false)
    local bg = g:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(); bg:SetColorTexture(0.05, 0.04, 0.03, 0.92)
    local function edge(p1, p2, w, h)
        local t = g:CreateTexture(nil, "BORDER")
        t:SetColorTexture(1.0, 0.84, 0.26, 0.96)
        t:SetPoint(p1); t:SetPoint(p2)
        if w then t:SetWidth(w) end
        if h then t:SetHeight(h) end
    end
    edge("TOPLEFT", "TOPRIGHT", nil, 1.5)
    edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1.5)
    edge("TOPLEFT", "BOTTOMLEFT", 1.5, nil)
    edge("TOPRIGHT", "BOTTOMRIGHT", 1.5, nil)
    g.icon = g:CreateTexture(nil, "ARTWORK")
    g.icon:SetPoint("TOPLEFT", 2, -2); g.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    g.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    g.tip = g:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    g.tip:SetPoint("TOP", g, "BOTTOM", 0, -3)
    g.tip:SetShadowColor(0, 0, 0, 1); g.tip:SetShadowOffset(1, -1)
    g.tip:SetTextColor(1.0, 0.88, 0.42)
    g:Hide()
    hudDragGhost = g
    return g
end

local function positionHUDDragGhost(g)
    if not g or type(GetCursorPosition) ~= "function" then return end
    local cx, cy = Safe.call2(GetCursorPosition)
    local sc = UIParent and Safe.call(UIParent.GetEffectiveScale, UIParent) or 1
    if not Safe.finite(sc) or sc <= 0 then sc = 1 end
    if Safe.finite(cx) and Safe.finite(cy) then
        g:ClearAllPoints()
        g:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx / sc, cy / sc)
    end
end

local function cancelHUDDrag()
    if hudDragState and hudDragState.slot and hudDragState.slot.icon then
        pcall(hudDragState.slot.icon.SetAlpha, hudDragState.slot.icon, 1)
    end
    hudDragState = nil
    if hudDragGhost then
        hudDragGhost:SetScript("OnUpdate", nil)
        hudDragGhost:Hide()
    end
end

local function startHUDDrag(slotObj)
    if Safe.inCombat() or unlocked or not slotObj or not slotObj.spellID then return end
    cancelHUDDrag()
    Safe.hideTooltipIfOwned(slotObj.button)
    local g = ensureHUDDragGhost()
    local nm, tex = ClassInfo.spellInfo(slotObj.spellID)
    local iconTex = ClassInfo.spellTexture(slotObj.spellID) or tex
    g.icon:SetTexture((Safe.readable(iconTex) and (type(iconTex) == "number" or type(iconTex) == "string"))
        and iconTex or "Interface\\Icons\\INV_Misc_QuestionMark")
    g.tip:SetText(nm or "")
    hudDragState = {
        slot = slotObj,
        zoneKey = slotObj.zoneKey,
        zoneIndex = slotObj.zoneIndex,
        spellID = slotObj.spellID,
        spellName = nm,
    }
    if slotObj.icon then pcall(slotObj.icon.SetAlpha, slotObj.icon, 0.35) end
    positionHUDDragGhost(g)
    g:Show()
    g:SetScript("OnUpdate", function(self)
        if Safe.inCombat() or not hudDragState then cancelHUDDrag(); return end
        positionHUDDragGhost(self)
    end)
end

local function finishHUDDrag(slotObj)
    local state = hudDragState
    cancelHUDDrag()
    if not state or state.slot ~= slotObj or Safe.inCombat() or not hud then return end

    for _, targetSlot in ipairs(hud.slots) do
        if targetSlot.button:IsShown() and targetSlot.button:IsMouseOver() then
            if targetSlot ~= slotObj then
                toolbox.moveHUDZoneSlot(state.zoneKey, state.zoneIndex, targetSlot.zoneKey, targetSlot.zoneIndex)
            end
            return
        end
    end

    if hud.zoneFrames then
        for zk, zf in pairs(hud.zoneFrames) do
            if zf:IsShown() and zf:IsMouseOver() then
                if zk ~= state.zoneKey then
                    toolbox.moveHUDZoneSlot(state.zoneKey, state.zoneIndex, zk, nil)
                end
                return
            end
        end
    end

    if not hud:IsMouseOver() then
        local ok = toolbox.setHUDZoneSlot(state.zoneKey, state.zoneIndex, nil)
        if ok and DEFAULT_CHAT_FRAME and type(DEFAULT_CHAT_FRAME.AddMessage) == "function" then
            DEFAULT_CHAT_FRAME:AddMessage("|cffffcc44TigerHUD:|r 已从技能栏移除「" .. (state.spellName or tostring(state.spellID)) .. "」")
        end
    end
end

local function setSlot(slot, id)
    slot.spellID = id
    if slot.queuedCacheID ~= id then
        slot.queuedCacheID = id
        slot.queuedSpellName = nil
        slot.queuedExtraIDs = nil
        if id then
            local nm = select(1, ClassInfo.spellInfo(id))
            if Safe.readable(nm) and type(nm) == "string" and nm ~= "" then
                slot.queuedSpellName = nm
            end
            if TalentSpecs and type(TalentSpecs.GetAllAuraIDs) == "function" then
                local all = TalentSpecs.GetAllAuraIDs(id, slot.queuedSpellName)
                if type(all) == "table" then
                    local list = {}
                    for sid in pairs(all) do
                        if Safe.validID(sid) and sid ~= id then list[#list + 1] = sid end
                    end
                    if #list > 0 then slot.queuedExtraIDs = list end
                end
            end
        end
    end
    slot.button:SetAttribute("type1", id and "spell" or nil)
    slot.button:SetAttribute("spell1", id)
    if id then
        refreshSlotIcon(slot, id)
    else
        Safe.setShown(slot.icon, false)
    end
    refreshCooldown(slot, id)
    refreshUsability(slot, id)
    refreshQueued(slot, id)
    if id then slot.button:Show() else slot.button:Hide() end
end

local function createSkillTile(frame, defaultSize)
    local tile = CreateFrame("Button", nil, frame, "SecureActionButtonTemplate")
    tile:SetSize(defaultSize, defaultSize)
    tile:RegisterForClicks("AnyUp", "AnyDown")
    tile:RegisterForDrag("LeftButton")
    local empty = tile:CreateTexture(nil, "BACKGROUND")
    empty:SetAllPoints(); empty:SetTexture(MEDIA .. "SlotEmpty.tga")
    local flatBorder = tile:CreateTexture(nil, "BACKGROUND", nil, 1)
    flatBorder:SetAllPoints(); flatBorder:SetColorTexture(0.02, 0.02, 0.02, 0.96); flatBorder:Hide()
    local flatInner = tile:CreateTexture(nil, "BACKGROUND", nil, 2)
    flatInner:SetPoint("TOPLEFT", 1, -1); flatInner:SetPoint("BOTTOMRIGHT", -1, 1)
    flatInner:SetColorTexture(0.36, 0.28, 0.16, 0.72); flatInner:Hide()
    local icon = tile:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 3, -3); icon:SetPoint("BOTTOMRIGHT", -3, 3)
    icon:SetTexCoord(0.06, 0.94, 0.06, 0.94); icon:Hide()
    local mousePressed = tile:CreateTexture(nil, "ARTWORK", nil, 6)
    mousePressed:SetAllPoints(icon); mousePressed:SetColorTexture(0, 0, 0, 0.42)
    tile:SetPushedTexture(mousePressed)
    local keyPressed = tile:CreateTexture(nil, "ARTWORK", nil, 7)
    keyPressed:SetAllPoints(icon); keyPressed:SetColorTexture(0, 0, 0, 0.42); keyPressed:Hide()
    local rim = tile:CreateTexture(nil, "OVERLAY")
    rim:SetAllPoints(); rim:SetTexture(MEDIA .. "SlotFrame.tga")
    local hotkey = tile:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    hotkey:SetPoint("TOPRIGHT", -3, -3); hotkey:SetSize(math.max(12, defaultSize - 6), 10)
    hotkey:SetJustifyH("RIGHT")
    if type(hotkey.SetWordWrap) == "function" then hotkey:SetWordWrap(false) end
    if type(hotkey.SetMaxLines) == "function" then hotkey:SetMaxLines(1) end
    local cooldown = CreateFrame("Cooldown", nil, tile, "CooldownFrameTemplate")
    cooldown:SetAllPoints(icon); cooldown:SetDrawEdge(false)
    cooldown:SetHideCountdownNumbers(false); cooldown:EnableMouse(false)

    -- Queued / Active-Current Spell Highlight (Heroic Strike, Cleave, Maul, Raptor Strike, active casts):
    -- Visually distinct from RotationAdvisor outer breathing glow: Blizzard-style crisp golden active press frame.
    local queuedFrame = CreateFrame("Frame", nil, tile)
    queuedFrame:SetAllPoints(tile)
    queuedFrame:EnableMouse(false)
    if type(tile.GetFrameLevel) == "function" then
        queuedFrame:SetFrameLevel(tile:GetFrameLevel() + 3)
    end
    local qSheen = queuedFrame:CreateTexture(nil, "ARTWORK")
    qSheen:SetPoint("TOPLEFT", 2, -2); qSheen:SetPoint("BOTTOMRIGHT", -2, 2)
    qSheen:SetBlendMode("ADD")
    qSheen:SetColorTexture(1.0, 0.84, 0.22, 0.26)
    local qGlow = queuedFrame:CreateTexture(nil, "OVERLAY", nil, 1)
    qGlow:SetPoint("TOPLEFT", -2, 2); qGlow:SetPoint("BOTTOMRIGHT", 2, -2)
    qGlow:SetTexture("Interface\\Buttons\\CheckButtonHilight")
    qGlow:SetBlendMode("ADD")
    qGlow:SetVertexColor(1.0, 0.88, 0.28, 0.92)
    local function qEdge(p1, p2, w, h)
        local t = queuedFrame:CreateTexture(nil, "OVERLAY", nil, 2)
        t:SetColorTexture(1.0, 0.92, 0.32, 0.98)
        t:SetPoint(p1, queuedFrame, p1, 0, 0)
        t:SetPoint(p2, queuedFrame, p2, 0, 0)
        if w then t:SetWidth(w) end
        if h then t:SetHeight(h) end
    end
    qEdge("TOPLEFT", "TOPRIGHT", nil, 2)
    qEdge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 2)
    qEdge("TOPLEFT", "BOTTOMLEFT", 2, nil)
    qEdge("TOPRIGHT", "BOTTOMRIGHT", 2, nil)
    queuedFrame:SetAlpha(0)
    queuedFrame:Hide()

    local readyFlash, flashTex
    pcall(function()
        local flash = tile:CreateTexture(nil, "OVERLAY", nil, 7)
        flash:Hide()
        flash:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
        flash:SetBlendMode("ADD")
        flash:SetVertexColor(1, 0.82, 0.34, 0.9)
        flash:SetSize(defaultSize * 1.3, defaultSize * 1.3)
        flash:SetPoint("CENTER", tile, "CENTER")
        local group = flash:CreateAnimationGroup()
        local scale = group:CreateAnimation("Scale")
        scale:SetScaleFrom(0.7, 0.7); scale:SetScaleTo(1.4, 1.4); scale:SetDuration(0.36)
        local alpha = group:CreateAnimation("Alpha")
        alpha:SetFromAlpha(0.95); alpha:SetToAlpha(0); alpha:SetDuration(0.36)
        group:SetScript("OnPlay", function() flash:Show() end)
        group:SetScript("OnFinished", function() flash:Hide() end)
        group:SetScript("OnStop", function() flash:Hide() end)
        readyFlash, flashTex = group, flash
    end)

    local slotObj = {
        button = tile,
        icon = icon,
        empty = empty,
        rim = rim,
        flatBorder = flatBorder,
        flatInner = flatInner,
        cooldown = cooldown,
        hotkey = hotkey,
        keyPressed = keyPressed,
        queuedFrame = queuedFrame,
        _thQueuedState = false,
        readyFlash = readyFlash,
        flashTex = flashTex,
        spellID = nil,
    }
    if RotationAdvisor and type(RotationAdvisor.AttachTileGlow) == "function" then
        RotationAdvisor.AttachTileGlow(slotObj, tile)
        if type(tile.HookScript) == "function" and type(RotationAdvisor.NotifyIntentSpell) == "function" then
            pcall(tile.HookScript, tile, "PreClick", function()
                if slotObj.spellID then RotationAdvisor.NotifyIntentSpell(slotObj.spellID) end
            end)
        end
    end
    tile:SetScript("OnReceiveDrag", Safe.wrapScript("BronzeHUD.SlotReceiveDrag", function()
        if Safe.inCombat() then return end
        local id = resolveCursorSpell()
        if not id then return end
        if type(ClearCursor) == "function" then pcall(ClearCursor) end
        toolbox.setHUDZoneSlot(slotObj.zoneKey, slotObj.zoneIndex, id)
    end))
    tile:SetScript("OnDragStart", Safe.wrapScript("BronzeHUD.SlotDragStart", function()
        if Safe.inCombat() or unlocked or not slotObj.spellID then return end
        if type(IsShiftKeyDown) ~= "function" or not IsShiftKeyDown() then return end
        startHUDDrag(slotObj)
    end))
    tile:SetScript("OnDragStop", Safe.wrapScript("BronzeHUD.SlotDragStop", function()
        if hudDragState and hudDragState.slot == slotObj then
            finishHUDDrag(slotObj)
        end
    end))
    tile:SetScript("OnEnter", Safe.wrapScript("BronzeHUD.SlotEnter", function(self)
        if not slotObj.spellID then return end
        Safe.setSpellTooltip(self, slotObj.spellID, "ANCHOR_TOP")
    end))
    tile:SetScript("OnLeave", function(self) Safe.hideTooltipIfOwned(self) end)
    tile:Hide()
    return slotObj
end

local function applyTileStyle(slot, style, clickThrough)
    if type(style) == "boolean" then
        style = getActiveButtonStyle(style and "monitorOnly" or "fullBronze")
    elseif type(style) ~= "table" then
        style = getActiveButtonStyle()
    end
    local flatSkin = style.flat == true
    if flatSkin then
        slot.empty:Hide()
        slot.rim:Hide()
        slot.flatBorder:Show()
        slot.flatInner:Show()
        slot.icon:ClearAllPoints()
        slot.icon:SetPoint("TOPLEFT", 2, -2)
        slot.icon:SetPoint("BOTTOMRIGHT", -2, 2)
        slot.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    else
        slot.flatBorder:Hide()
        slot.flatInner:Hide()
        if style.empty then slot.empty:SetTexture(style.empty) end
        slot.empty:Show()
        if style.frame then slot.rim:SetTexture(style.frame) end
        local rc = style.rimColor
        if rc then slot.rim:SetVertexColor(rc[1], rc[2], rc[3], rc[4] or 1) end
        slot.rim:Show()
        local ins = style.inset or 3
        local tc = style.texCoord or {0.06, 0.94, 0.06, 0.94}
        slot.icon:ClearAllPoints()
        slot.icon:SetPoint("TOPLEFT", ins, -ins)
        slot.icon:SetPoint("BOTTOMRIGHT", -ins, ins)
        slot.icon:SetTexCoord(tc[1], tc[2], tc[3], tc[4])
    end
    if slot.hotkey and style.hotkeyColor then
        slot.hotkey:SetTextColor(style.hotkeyColor[1], style.hotkeyColor[2], style.hotkeyColor[3], style.hotkeyColor[4] or 1)
    end
    slot.button:EnableMouse(not clickThrough)
end

local function updateZoneHandles()
    if not hud or not hud.zoneFrames then return end
    for _, def in ipairs(ACTION_ZONES) do
        local zf = hud.zoneFrames[def.key]
        if zf and zf.handle then
            local show = unlocked and isZoneEnabled(def.key)
                and ((zf.activeCount or 0) > 0 or getSavedZonePos(def.key) ~= nil)
            zf.handle:SetShown(show)
        end
    end
end

local function layoutZoneFrame(zf, ids, btnStyle, clickThrough, hudScale, dockedRect, detachedSize, detachedGap)
    if not zf then return end
    local count = #ids
    zf.activeCount = count
    local tiles = hud.zoneSlots[zf.zoneKey]
    local pos = getSavedZonePos(zf.zoneKey)
    local sc = (Safe.finite(hudScale) and hudScale > 0) and hudScale or 1

    if count == 0 then
        for i = 1, MAX_PER_ZONE do
            local slot = tiles[i]
            applyTileStyle(slot, btnStyle, clickThrough)
            setSlot(slot, nil)
        end
        if pos then
            zf:ClearAllPoints()
            zf:SetSize(88, 24)
            zf:SetPoint("CENTER", UIParent, "CENTER", pos.x / sc, pos.y / sc)
            zf:Show()
        else
            zf:Hide()
        end
        return
    end

    zf:Show()
    local size, tileOffsets
    if pos then
        size = detachedSize
        local gap = detachedGap or 3
        local w = count * size + (count - 1) * gap
        zf:ClearAllPoints()
        zf:SetSize(math.max(w, 24), size)
        zf:SetPoint("CENTER", UIParent, "CENTER", pos.x / sc, pos.y / sc)
        tileOffsets = {}
        for i = 1, count do
            tileOffsets[i] = (i - 1) * (size + gap)
        end
    else
        size = dockedRect.size
        local minX = dockedRect.positions[1]
        local maxX = dockedRect.positions[count] + size
        local w = math.max(size, maxX - minX)
        zf:ClearAllPoints()
        zf:SetSize(w, size)
        zf:SetPoint("TOPLEFT", hud, "TOPLEFT", minX, -dockedRect.y)
        tileOffsets = {}
        for i = 1, count do
            tileOffsets[i] = dockedRect.positions[i] - minX
        end
    end

    for i = 1, MAX_PER_ZONE do
        local slot = tiles[i]
        applyTileStyle(slot, btnStyle, clickThrough)
        local id = ids[i]
        if id then
            slot.button:SetSize(size, size)
            slot.button:ClearAllPoints()
            slot.button:SetPoint("TOPLEFT", zf, "TOPLEFT", tileOffsets[i], 0)
            slot.hotkey:SetSize(math.max(12, size - 4), 10)
            if slot.flashTex then slot.flashTex:SetSize(size * 1.3, size * 1.3) end
            setSlot(slot, id)
        else
            setSlot(slot, nil)
        end
    end
end

-- Dual-Mode Layout Engine (OOC only):
--   "fullBronze":  Classic 720x205 Bronze Combat HUD anchored to 286px Player/Target HP bars.
--   "monitorOnly": Lulu / Luxthos WA style stacked combat block (Resource Bar + Linear Swing Bar
--                  + Unified Equal-Height Primary Row [Z3|Z4] + Compact Secondary Row [Z5|Z6] + Top Z1/Z2).
local function layoutZones()
    if not hud or not character or Safe.inCombat() then return end
    local spec = ensureActiveSpec(character)
    if not spec then return end

    local mode = getActiveMode()
    hud.activeMode = mode
    local isMonitor = (mode == "monitorOnly")
    local btnStyle = getActiveButtonStyle(mode)
    local isShaman = Safe.playerClass() == "SHAMAN"
    local align = DB and DB.Get("hud", "zoneAlign", "towardCenter") or "towardCenter"
    local scale = DB and DB.Get("hud", "scale", 1.0) or 1.0
    local clickThrough = DB and DB.Get("hud", "clickThrough", false) == true
    local showCast = DB and DB.Get("hud", "showCastbars", true) ~= false
    local showExtras = DB and DB.Get("hud", "showTargetExtras", true) ~= false

    local clampedScale = 1.0
    if Safe.finite(scale) then
        clampedScale = math.max(0.70, math.min(1.40, scale))
        hud:SetScale(clampedScale)
        if not dragging then
            hud:ClearAllPoints()
            hud:SetPoint("CENTER", UIParent, "CENTER", (character.x or 0) / clampedScale, (character.y or -200) / clampedScale)
        end
    end

    -- Toggle mode-specific visual layers cleanly
    if hud.fullLayer then hud.fullLayer:SetShown(not isMonitor) end
    if hud.fullCastLayer then hud.fullCastLayer:SetShown(not isMonitor and showCast) end
    if hud.fullExtrasLayer then hud.fullExtrasLayer:SetShown(not isMonitor and showExtras) end
    if hud.monitorLayer then hud.monitorLayer:SetShown(isMonitor) end

    if isMonitor then
        local monW = (DB and DB.Get("hud", "monitorWidth", 376)) or 376
        monW = math.max(320, math.min(440, math.floor(monW + 0.5)))
        hud.monitorWidth = monW
        hud.topStripHeight = computeTopStripHeight("monitorOnly")

        local showRes = DB and DB.Get("hud", "monitorShowResource", true) ~= false
        local showSwing = DB and DB.Get("hud", "monitorShowSwingBar", true) ~= false
            and DB.Get("hud", "swingTimer", true) ~= false

        local curY = 0
        if hud.compactResource then
            hud.compactResource:SetSize(monW, 20)
            hud.compactResource:ClearAllPoints()
            hud.compactResource:SetPoint("TOPLEFT", hud, "TOPLEFT", 0, -curY)
            hud.compactResource:SetShown(showRes)
            if showRes then curY = curY + 22 end
        end
        if hud.compactSwing and hud.compactSwing.root then
            hud.compactSwing.root:SetSize(monW, 6)
            hud.compactSwing.root:ClearAllPoints()
            hud.compactSwing.root:SetPoint("TOPLEFT", hud, "TOPLEFT", 0, -curY)
            if showSwing then curY = curY + 9 end
        end
        if curY > 0 then curY = curY + 2 end

        -- Primary Row: Zone 3 (Core Rotation) | 8px divider | Zone 4 (Spec/Burst)
        local z3 = isZoneEnabled("zone3") and sanitizeZoneList(spec.zone3) or {}
        local z4 = isZoneEnabled("zone4") and sanitizeZoneList(spec.zone4) or {}
        local z3Docked = (getSavedZonePos("zone3") == nil)
        local z4Docked = (getSavedZonePos("zone4") == nil)
        local pSize, pLeft, pRight, pDivX = computeMonitorRowLayout(
            z3Docked and #z3 or 0, z4Docked and #z4 or 0, monW, 46, 26, 3, 8)
        local primaryY = curY
        local z3DetSize = (#z3 > 0) and select(1, computeMonitorRowLayout(#z3, 0, monW, 46, 26, 3, 8)) or 46
        local z4DetSize = (#z4 > 0) and select(1, computeMonitorRowLayout(#z4, 0, monW, 46, 26, 3, 8)) or 46
        layoutZoneFrame(hud.zoneFrames.zone3, z3, btnStyle, clickThrough, clampedScale,
            {size = pSize, y = primaryY, positions = pLeft}, z3DetSize, 3)
        layoutZoneFrame(hud.zoneFrames.zone4, z4, btnStyle, clickThrough, clampedScale,
            {size = pSize, y = primaryY, positions = pRight}, z4DetSize, 3)
        if hud.primaryDivider then
            if pDivX then
                hud.primaryDivider:ClearAllPoints()
                hud.primaryDivider:SetSize(1, math.max(18, pSize - 8))
                hud.primaryDivider:SetPoint("TOPLEFT", hud, "TOPLEFT", pDivX, -(primaryY + 4))
                hud.primaryDivider:Show()
            else
                hud.primaryDivider:Hide()
            end
        end
        if (z3Docked and #z3 > 0) or (z4Docked and #z4 > 0) then curY = primaryY + pSize + 5 end

        -- Secondary Row: Zone 5 (Defensives) | 8px divider | Zone 6 (Control/Interrupts)
        local z5 = isZoneEnabled("zone5") and sanitizeZoneList(spec.zone5) or {}
        local z6 = isZoneEnabled("zone6") and sanitizeZoneList(spec.zone6) or {}
        local z5Docked = (getSavedZonePos("zone5") == nil)
        local z6Docked = (getSavedZonePos("zone6") == nil)
        local sSize, sLeft, sRight, sDivX = computeMonitorRowLayout(
            z5Docked and #z5 or 0, z6Docked and #z6 or 0, monW, 34, 22, 3, 8)
        local secondaryY = curY
        local z5DetSize = (#z5 > 0) and select(1, computeMonitorRowLayout(#z5, 0, monW, 34, 22, 3, 8)) or 34
        local z6DetSize = (#z6 > 0) and select(1, computeMonitorRowLayout(#z6, 0, monW, 34, 22, 3, 8)) or 34
        layoutZoneFrame(hud.zoneFrames.zone5, z5, btnStyle, clickThrough, clampedScale,
            {size = sSize, y = secondaryY, positions = sLeft}, z5DetSize, 3)
        layoutZoneFrame(hud.zoneFrames.zone6, z6, btnStyle, clickThrough, clampedScale,
            {size = sSize, y = secondaryY, positions = sRight}, z6DetSize, 3)
        if hud.secondaryDivider then
            if sDivX then
                hud.secondaryDivider:ClearAllPoints()
                hud.secondaryDivider:SetSize(1, math.max(14, sSize - 8))
                hud.secondaryDivider:SetPoint("TOPLEFT", hud, "TOPLEFT", sDivX, -(secondaryY + 4))
                hud.secondaryDivider:Show()
            else
                hud.secondaryDivider:Hide()
            end
        end
        if (z5Docked and #z5 > 0) or (z6Docked and #z6 > 0) then curY = secondaryY + sSize + 2 end

        hud:SetSize(monW, math.max(96, curY))
        if hud.handle then
            local badgeAbove = DB and DB.Get("hud", "rotationEnabled", true) ~= false
                and DB.Get("hud", "rotationShowBadge", false) == true
                and not (type(toolbox.hasCustomRotationBadgePosition) == "function" and toolbox.hasCustomRotationBadgePosition())
            hud.handle:ClearAllPoints()
            hud.handle:SetPoint("BOTTOM", hud, "TOP", 0, (hud.topStripHeight or 0) + (badgeAbove and 116 or 46))
        end
    else
        hud.topStripHeight = 0
        hud:SetSize(720, 205)
        if hud.primaryDivider then hud.primaryDivider:Hide() end
        if hud.secondaryDivider then hud.secondaryDivider:Hide() end
        if hud.handle then
            hud.handle:ClearAllPoints()
            hud.handle:SetPoint("BOTTOM", hud, "TOP", 0, 66)
        end

        for _, def in ipairs(ACTION_ZONES) do
            local ids = isZoneEnabled(def.key) and sanitizeZoneList(spec[def.key]) or {}
            local zoneX = isShaman and def.xShaman or def.xBase
            local size, gap, positions = TalentSpecs.ComputeZoneLayout(
                #ids, def.maxSize, def.minSize, align, def.side, zoneX, TalentSpecs.ZONE_WIDTH)
            local y = (def.anchor == "bottom") and (def.yRef - size) or def.yRef
            layoutZoneFrame(hud.zoneFrames[def.key], ids, btnStyle, clickThrough, clampedScale,
                {size = size, y = y, positions = positions}, size, gap or 4)
        end
    end

    updateZoneHandles()
    KeyBindings.markDirty()
    ClassPlugins.DispatchModeChanged(hud, mode)
    if RotationAdvisor and type(RotationAdvisor.RefreshControls) == "function" then
        pcall(RotationAdvisor.RefreshControls)
    end
    if type(toolbox.refreshSwingTimerSettings) == "function" then
        pcall(toolbox.refreshSwingTimerSettings)
    end
    if type(toolbox.refreshTargetDebuffZone) == "function" then
        pcall(toolbox.refreshTargetDebuffZone)
    end
    if type(toolbox.refreshBuffMonitorLayout) == "function" then
        pcall(toolbox.refreshBuffMonitorLayout)
    end
    applyHUDVisibilityAlpha()
end

local function finishDrag(frame)
    frame:StopMovingOrSizing()
    dragging, pendingDragStop = false, nil
    local x, y = frame:GetCenter()
    local px, py = UIParent:GetCenter()
    local s = Safe.call(frame.GetScale, frame)
    if not Safe.finite(s) or s <= 0 then s = 1 end
    if character and Safe.finite(x) and Safe.finite(y) and Safe.finite(px) and Safe.finite(py) then
        local dx, dy = x * s - px, y * s - py
        if LayoutEdit and type(LayoutEdit.SnapCenterX) == "function" then
            dx = LayoutEdit.SnapCenterX(dx, 10)
            frame:ClearAllPoints()
            frame:SetPoint("CENTER", UIParent, "CENTER", dx / s, dy / s)
        end
        character.x, character.y = dx, dy
    end
end

local function finishZoneDrag(zf)
    if not zf then return end
    zf:StopMovingOrSizing()
    zf.dragging = false
    local x, y = zf:GetCenter()
    local px, py = UIParent:GetCenter()
    local fs = Safe.call(zf.GetEffectiveScale, zf)
    local us = UIParent and Safe.call(UIParent.GetEffectiveScale, UIParent)
    local ratio = (Safe.finite(fs) and Safe.finite(us) and fs > 0 and us > 0) and (fs / us)
        or (hud and Safe.call(hud.GetScale, hud)) or 1
    if not Safe.finite(ratio) or ratio <= 0 then ratio = 1 end
    if Safe.finite(x) and Safe.finite(y) and Safe.finite(px) and Safe.finite(py) then
        setSavedZonePos(zf.zoneKey, x * ratio - px, y * ratio - py)
        if not Safe.inCombat() then layoutZones() end
    end
end

local function stopAllZoneDrags()
    if not hud or not hud.zoneFrames then return end
    for _, def in ipairs(ACTION_ZONES) do
        local zf = hud.zoneFrames[def.key]
        if zf and zf.dragging then
            if not Safe.inCombat() then
                pcall(finishZoneDrag, zf)
            else
                pcall(zf.StopMovingOrSizing, zf)
                zf.dragging = false
            end
        end
    end
end

local function createZoneContainer(parent, def)
    local zf = CreateFrame("Frame", "TigerHUDZone_" .. def.key, parent)
    zf:SetSize(286, def.maxSize)
    zf:SetMovable(true)
    zf:SetClampedToScreen(true)
    zf:EnableMouse(false)
    zf.zoneKey = def.key
    zf.title = def.title
    zf.activeCount = 0

    local h = CreateFrame("Frame", nil, zf)
    h:SetAllPoints(zf)
    if type(zf.GetFrameLevel) == "function" then
        h:SetFrameLevel(zf:GetFrameLevel() + 14)
    end
    h:EnableMouse(true)
    h:RegisterForDrag("LeftButton")
    background(h, 0.14, 0.10, 0.06, 0.84)
    local function hEdge(p1, p2, w, ht)
        local t = h:CreateTexture(nil, "BORDER")
        t:SetColorTexture(0.92, 0.74, 0.30, 0.90)
        t:SetPoint(p1); t:SetPoint(p2)
        if w then t:SetWidth(w) end
        if ht then t:SetHeight(ht) end
    end
    hEdge("TOPLEFT", "TOPRIGHT", nil, 1)
    hEdge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1)
    hEdge("TOPLEFT", "BOTTOMLEFT", 1, nil)
    hEdge("TOPRIGHT", "BOTTOMRIGHT", 1, nil)
    local label = font(h, "GameFontNormalSmall")
    label:SetPoint("CENTER")
    label:SetText(def.title)
    h:SetScript("OnDragStart", function()
        if not Safe.inCombat() and unlocked then zf:StartMoving(); zf.dragging = true end
    end)
    h:SetScript("OnDragStop", function()
        if zf.dragging then finishZoneDrag(zf) end
    end)
    h:SetScript("OnMouseUp", function(_, btn)
        if btn == "RightButton" and unlocked and not Safe.inCombat() then
            setSavedZonePos(def.key, nil, nil)
            layoutZones()
        end
    end)
    h:SetScript("OnEnter", Safe.wrapScript("BronzeHUD.ZoneHandleEnter", function(self)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(def.title, 1.0, 0.84, 0.32)
            GameTooltip:AddLine("左键拖动：独立移动该技能组", 0.92, 0.90, 0.84)
            GameTooltip:AddLine("右键点击：复位回默认位置", 0.74, 0.70, 0.62)
            GameTooltip:Show()
        end
    end))
    h:SetScript("OnLeave", function(self) Safe.hideTooltipIfOwned(self) end)
    h:Hide()
    zf.handle = h
    return zf
end

local function createHUD()
    local frame = CreateFrame("Frame", "TigerHUDFrame", UIParent)
    frame:SetSize(720, 205)
    frame:SetPoint("CENTER", UIParent, "CENTER", character.x or 0, character.y or -200)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(false)

    local isShaman = Safe.playerClass() == "SHAMAN"
    if type(frame.SetClampRectInsets) == "function" then
        if isShaman then
            pcall(frame.SetClampRectInsets, frame, -15, 15, 68, -32)
        else
            pcall(frame.SetClampRectInsets, frame, 0, 0, 68, -16)
        end
    end

    frame.activeMode = getActiveMode()
    pcall(function()
        if type(frame.CreateAnimationGroup) == "function" then
            local ag = frame:CreateAnimationGroup()
            local a = ag:CreateAnimation("Alpha")
            a:SetDuration(0.22)
            if type(a.SetSmoothing) == "function" then a:SetSmoothing("OUT") end
            frame.fadeAnim, frame.fadeAlpha = ag, a
        end
    end)

    local fullLayer = CreateFrame("Frame", nil, frame)
    fullLayer:SetAllPoints(frame)
    fullLayer:EnableMouse(false)
    frame.fullLayer = fullLayer

    local fullCastLayer = CreateFrame("Frame", nil, frame)
    fullCastLayer:SetAllPoints(frame)
    fullCastLayer:EnableMouse(false)
    frame.fullCastLayer = fullCastLayer

    local fullExtrasLayer = CreateFrame("Frame", nil, frame)
    fullExtrasLayer:SetAllPoints(frame)
    fullExtrasLayer:EnableMouse(false)
    frame.fullExtrasLayer = fullExtrasLayer

    local monitorLayer = CreateFrame("Frame", nil, frame)
    monitorLayer:SetAllPoints(frame)
    monitorLayer:EnableMouse(false)
    frame.monitorLayer = monitorLayer

    frame.player = healthBar(fullLayer, "player", isShaman and -15 or 15)
    frame.target = healthBar(fullLayer, "target", isShaman and 449 or 419)
    frame.primary = resource(fullLayer, 305)
    if type(toolbox.attachSwingTimerRing) == "function" then
        frame.swingRing = toolbox.attachSwingTimerRing(frame.primary, {
            diameter = 110,
            baseFrame = frame.primary.fill,
            levelOffset = 2,
            hud = frame,
        })
    end

    -- Monitor-Only (Lulu / Luxthos WA) compact resource bar + dual-track linear swing bar + subtle row dividers
    local monW = (DB and DB.Get("hud", "monitorWidth", 376)) or 376
    frame.monitorWidth = monW
    frame.compactResource = createCompactResource(monitorLayer, monW)
    if type(toolbox.attachSwingTimerBar) == "function" then
        frame.compactSwing = toolbox.attachSwingTimerBar(monitorLayer, {
            width = monW,
            height = 6,
            hud = frame,
        })
    end
    local pDiv = monitorLayer:CreateTexture(nil, "ARTWORK")
    pDiv:SetColorTexture(0.72, 0.56, 0.28, 0.55)
    pDiv:Hide()
    frame.primaryDivider = pDiv
    local sDiv = monitorLayer:CreateTexture(nil, "ARTWORK")
    sDiv:SetColorTexture(0.72, 0.56, 0.28, 0.45)
    sDiv:Hide()
    frame.secondaryDivider = sDiv

    if RotationAdvisor and type(RotationAdvisor.AttachHUDControls) == "function" then
        RotationAdvisor.AttachHUDControls(frame, frame.primary)
    end

    -- Pre-allocate 4 movable dynamic action zones (Zones 3, 4, 5, 6), 8 secure tiles each (32 total)
    frame.zoneFrames = {}
    frame.zoneSlots = {}
    frame.slots = {}
    for _, def in ipairs(ACTION_ZONES) do
        local zf = createZoneContainer(frame, def)
        frame.zoneFrames[def.key] = zf
        frame.zoneSlots[def.key] = {}
        for i = 1, MAX_PER_ZONE do
            local slot = createSkillTile(zf, def.maxSize)
            slot.zoneKey = def.key
            slot.zoneIndex = i
            frame.zoneSlots[def.key][i] = slot
            frame.slots[#frame.slots + 1] = slot
        end
    end
    frame:SetScript("OnHide", cancelHUDDrag)

    frame.handle = CreateFrame("Frame", nil, frame)
    frame.handle:SetSize(190, 22)
    frame.handle:SetPoint("BOTTOM", frame, "TOP", 0, 66)
    frame.handle:EnableMouse(true)
    frame.handle:RegisterForDrag("LeftButton")
    background(frame.handle, 0.12, 0.09, 0.06, 0.9)
    local title = font(frame.handle, "GameFontNormalSmall")
    title:SetAllPoints(); title:SetText("拖动战斗 HUD")
    frame.handle:SetScript("OnDragStart", function()
        if not Safe.inCombat() and unlocked then frame:StartMoving(); dragging = true end
    end)
    frame.handle:SetScript("OnDragStop", function()
        if Safe.inCombat() then pendingDragStop = true; return end
        finishDrag(frame)
    end)
    frame.handle:Hide()

    local castOK, targetOK = false, false
    if type(toolbox.attachHUDCast) == "function" then
        local ok, ready = pcall(toolbox.attachHUDCast, frame)
        castOK = ok and ready == true
    end
    if isShaman and castOK then
        if frame.tftCast then
            frame.tftCast:ClearAllPoints()
            frame.tftCast:SetPoint("TOPLEFT", frame, "TOPLEFT", -15, -163)
        end
        if frame.tftTargetCast then
            frame.tftTargetCast:ClearAllPoints()
            frame.tftTargetCast:SetPoint("TOPLEFT", frame, "TOPLEFT", 449, -163)
        end
    end
    if type(toolbox.attachHUDTargetState) == "function" then
        local ok, ready = pcall(toolbox.attachHUDTargetState, frame)
        targetOK = ok and ready == true
    end
    if type(toolbox.attachTargetOfTarget) == "function" then
        pcall(toolbox.attachTargetOfTarget, frame)
    end

    -- Attach all matching class plugins (ShamanTotems, ShamanImbue, WarriorStance, ComboPoints, ...)
    ClassPlugins.AttachAll(frame, {getConfig = currentData})

    -- Universal BuffMonitor docks to Zone 1; TargetDebuffZone docks to Zone 2.
    if type(toolbox.attachBuffMonitor) == "function" then
        pcall(toolbox.attachBuffMonitor, frame)
    end
    if type(toolbox.attachTargetDebuffZone) == "function" then
        pcall(toolbox.attachTargetDebuffZone, frame)
    end

    frame.tftReplacementReady = castOK and targetOK and not frame.tftTargetCastUnavailable
    return frame
end

local function ensureHUD()
    if hud then return true end
    if Safe.inCombat() then pendingInit = true; return false, "战斗中无法调整 HUD" end
    if not currentData() then return false, dataError or "角色数据暂不可用" end
    local ok, result = pcall(createHUD)
    if not ok or not result then dataError = "HUD 初始化失败"; return false, dataError end
    hud, pendingInit = result, nil
    layoutZones()
    if not character.enabled then hud:Hide() end
    KeyBindings.markDirty()
    KeyBindings.installHooks(getKeyState)
    refreshVitals(); refreshCooldowns(); refreshUsabilityAll(); refreshQueuedAll()
    if syncHUDTicker then syncHUDTicker() end
    return true
end

-- === Public 6-Zone + Legacy Configuration APIs ===

function toolbox.getTotemPlaceholderStyle()
    local config, err = currentData()
    if not config then return nil, err end
    return config.totemPlaceholderStyle == "icon" and "icon" or "text"
end

function toolbox.setTotemPlaceholderStyle(value)
    if value ~= "text" and value ~= "icon" then return false, "设置无效" end
    local config, err = currentData()
    if not config then return false, err end
    config.totemPlaceholderStyle = value
    if type(toolbox.refreshShamanTotems) == "function" then pcall(toolbox.refreshShamanTotems, hud) end
    notify()
    return true
end

function toolbox.setHUDZoneSlot(zoneKey, index, spellID)
    if Safe.inCombat() then return false, "战斗中无法修改技能" end
    if not validSlot(spellID) then return false, "技能无效" end
    if zoneKey == "zone1" then
        if type(toolbox.setBuffWatchSlot) == "function" then
            return toolbox.setBuffWatchSlot(index, spellID)
        end
        if spellID then
            if type(toolbox.addBuffWatch) ~= "function" then return false, "增益模块不可用" end
            return toolbox.addBuffWatch(spellID)
        else
            local list = toolbox.getBuffWatchList and toolbox.getBuffWatchList()
            local existing = list and list[index]
            if existing and toolbox.removeBuffWatch then return toolbox.removeBuffWatch(existing) end
            return true
        end
    end
    if zoneKey ~= "zone2" and zoneKey ~= "zone3" and zoneKey ~= "zone4"
        and zoneKey ~= "zone5" and zoneKey ~= "zone6" then
        return false, "区域无效"
    end
    if not Safe.finite(index) or index ~= math.floor(index) or index < 1 or index > MAX_PER_ZONE then
        return false, "槽位无效"
    end
    local config, err = currentData()
    if not config then return false, err end
    local spec = ensureActiveSpec(config)
    if not spec then return false, "专精数据暂不可用" end
    local list = sanitizeZoneList(spec[zoneKey])
    if spellID == nil then
        if index <= #list then table.remove(list, index) end
    else
        -- Replace existing index or append cleanly when clicking an empty slot
        if index <= #list then
            list[index] = spellID
        else
            list[#list + 1] = spellID
        end
    end
    spec[zoneKey] = sanitizeZoneList(list)
    spec.customized = true
    syncLegacyMirror(config, spec)
    if hud then layoutZones() end
    notify()
    return true
end

local function isValidZoneKey(zoneKey)
    return zoneKey == "zone1" or zoneKey == "zone2" or zoneKey == "zone3"
        or zoneKey == "zone4" or zoneKey == "zone5" or zoneKey == "zone6"
end

function toolbox.swapHUDZoneSlots(zoneKey, fromIdx, toIdx)
    if Safe.inCombat() then return false, "战斗中无法调整技能顺序" end
    if not isValidZoneKey(zoneKey) then return false, "分组无效" end
    if not Safe.finite(fromIdx) or fromIdx ~= math.floor(fromIdx) or fromIdx < 1 or fromIdx > MAX_PER_ZONE
        or not Safe.finite(toIdx) or toIdx ~= math.floor(toIdx) or toIdx < 1 or toIdx > MAX_PER_ZONE then
        return false, "槽位无效"
    end
    if fromIdx == toIdx then return true end
    if zoneKey == "zone1" then
        if type(toolbox.swapBuffWatchSlots) ~= "function" then return false, "增益模块不可用" end
        local ok, reason = toolbox.swapBuffWatchSlots(fromIdx, toIdx)
        if ok then notify() end
        return ok, reason
    end
    local config, err = currentData()
    if not config then return false, err end
    local spec = ensureActiveSpec(config)
    if not spec then return false, "专精数据暂不可用" end
    local list = sanitizeZoneList(spec[zoneKey])
    if fromIdx > #list then return false, "源槽位为空" end
    if toIdx <= #list then
        list[fromIdx], list[toIdx] = list[toIdx], list[fromIdx]
    else
        local moved = table.remove(list, fromIdx)
        list[#list + 1] = moved
    end
    spec[zoneKey] = sanitizeZoneList(list)
    spec.customized = true
    syncLegacyMirror(config, spec)
    if hud then layoutZones() end
    notify()
    return true
end

function toolbox.moveHUDZoneSlot(fromZone, fromIdx, toZone, toIdx)
    if Safe.inCombat() then return false, "战斗中无法调整技能" end
    if not isValidZoneKey(fromZone) or not isValidZoneKey(toZone) then return false, "分组无效" end
    if not Safe.finite(fromIdx) or fromIdx ~= math.floor(fromIdx) or fromIdx < 1 or fromIdx > MAX_PER_ZONE then
        return false, "源槽位无效"
    end
    if toIdx ~= nil and (not Safe.finite(toIdx) or toIdx ~= math.floor(toIdx) or toIdx < 1 or toIdx > MAX_PER_ZONE) then
        return false, "目标槽位无效"
    end
    if fromZone == toZone then
        if toIdx == nil or toIdx == fromIdx then return true end
        return toolbox.swapHUDZoneSlots(fromZone, fromIdx, toIdx)
    end
    local config, err = currentData()
    if not config then return false, err end
    local spec = ensureActiveSpec(config)
    if not spec then return false, "专精数据暂不可用" end

    local function readZone(zk)
        if zk == "zone1" then
            return (type(toolbox.getBuffWatchList) == "function" and Safe.call(toolbox.getBuffWatchList)) or {}
        end
        return sanitizeZoneList(spec[zk])
    end

    local srcList = readZone(fromZone)
    local srcID = srcList[fromIdx]
    if not Safe.validID(srcID) then return false, "源槽位为空" end

    local dstList = readZone(toZone)
    local dstID = (toIdx ~= nil) and dstList[toIdx] or nil
    local srcName = select(1, ClassInfo.spellInfo(srcID)) or ("#" .. tostring(srcID))
    local dstTitle = ZONE_TITLES[toZone] or toZone

    if Safe.validID(dstID) and toIdx ~= nil then
        if fromZone == "zone1" then
            if type(toolbox.setBuffWatchSlot) ~= "function" then return false, "增益模块不可用" end
            local ok, why = toolbox.setBuffWatchSlot(fromIdx, dstID)
            if not ok then return false, why end
        else
            srcList[fromIdx] = dstID
            spec[fromZone] = sanitizeZoneList(srcList)
        end
        if toZone == "zone1" then
            if type(toolbox.setBuffWatchSlot) ~= "function" then return false, "增益模块不可用" end
            local ok, why = toolbox.setBuffWatchSlot(toIdx, srcID)
            if not ok then return false, why end
        else
            dstList[toIdx] = srcID
            spec[toZone] = sanitizeZoneList(dstList)
        end
        spec.customized = true
        syncLegacyMirror(config, spec)
        if hud then layoutZones() end
        notify()
        return true, "已交换至「" .. dstTitle .. "」"
    end

    local alreadyInDst = false
    for _, existing in ipairs(dstList) do
        if existing == srcID then alreadyInDst = true; break end
    end
    if not alreadyInDst and #dstList >= MAX_PER_ZONE then
        return false, "「" .. dstTitle .. "」已满（最多 " .. MAX_PER_ZONE .. " 个）"
    end

    if toZone == "zone1" then
        if not alreadyInDst then
            if type(toolbox.addBuffWatch) ~= "function" then return false, "增益模块不可用" end
            local ok, why = toolbox.addBuffWatch(srcID)
            if not ok and why ~= "已添加" then return false, why end
        end
    else
        if not alreadyInDst then
            dstList[#dstList + 1] = srcID
            spec[toZone] = sanitizeZoneList(dstList)
        end
    end

    if fromZone == "zone1" then
        if type(toolbox.setBuffWatchSlot) == "function" then
            toolbox.setBuffWatchSlot(fromIdx, nil)
        end
    else
        table.remove(srcList, fromIdx)
        spec[fromZone] = sanitizeZoneList(srcList)
    end

    spec.customized = true
    syncLegacyMirror(config, spec)
    if hud then layoutZones() end
    notify()
    return true, string.format("已将「%s」移至「%s」", srcName, dstTitle)
end

-- Legacy 16-slot setter preserved 100% for backwards compatibility & existing tests.
function toolbox.setHUDSlot(index, spellID)
    if Safe.inCombat() then return false, "战斗中无法修改技能" end
    if not Safe.finite(index) or index ~= math.floor(index) or index < 1 or index > SLOT_COUNT or not validSlot(spellID) then
        return false, "技能无效"
    end
    local config, err = currentData()
    if not config then return false, err end
    local ok, why = ensureHUD()
    if not ok then return false, why end
    local map = LEGACY_TO_ZONE[index]
    if not map then return false, "槽位无效" end
    local spec = ensureActiveSpec(config)
    if not spec then return false, "专精数据暂不可用" end
    local zlist = spec[map[1]] or {}
    if spellID == nil then
        zlist[map[2]] = nil
        spec[map[1]] = sanitizeZoneList(zlist)
    else
        zlist[map[2]] = spellID
        spec[map[1]] = sanitizeZoneList(zlist)
    end
    spec.customized = true
    syncLegacyMirror(config, spec)
    config.slots[index] = spellID
    layoutZones()
    KeyBindings.markDirty()
    notify()
    return true
end

function toolbox.applySpecPresetToHUD()
    if Safe.inCombat() then return false, "战斗中无法重置天赋预设" end
    local config, err = currentData()
    if not config then return false, err end
    local spec, specKey, _, specName = ensureActiveSpec(config)
    if not spec then return false, "专精数据暂不可用" end
    local cls = Safe.playerClass() or "WARRIOR"
    local filterLearned = DB and DB.Get("hud", "zoneAutoFilterLearned", true) == true
    local resolved = fillSpecFromPresets(spec, cls, specKey, filterLearned)
    spec.customized = false
    syncLegacyMirror(config, spec)
    if resolved and resolved.zone1 and type(toolbox.setBuffWatchFromPreset) == "function" then
        pcall(toolbox.setBuffWatchFromPreset, filterPresetZone1(resolved.zone1), false)
    end
    if hud then
        layoutZones()
        refreshCooldowns()
        refreshUsabilityAll()
    end
    notify()
    return true, string.format("已按「%s」一键填充技能栏（仅保留已学技能）。",
        TalentSpecs and TalentSpecs.GetSpecLabel(specKey) or specName or specKey)
end

function toolbox.relayoutBronzeHUDZones()
    if Safe.inCombat() then
        Events.RunOutOfCombat("BronzeHUD.Relayout", toolbox.relayoutBronzeHUDZones)
        return false
    end
    if hud and character then
        layoutZones()
        refreshCooldowns()
        refreshUsabilityAll()
    end
    return true
end

function toolbox.setHUDEnabled(value)
    if Safe.inCombat() then return false, "战斗中无法切换 HUD" end
    if type(value) ~= "boolean" then return false, "设置无效" end
    local config, err = currentData()
    if not config then return false, err end
    local ok, why = ensureHUD()
    if not ok then return false, why end
    if value then
        hud:Show()
        layoutZones()
    else
        cancelHUDDrag()
        stopAllZoneDrags()
        if dragging then finishDrag(hud) end
        KeyBindings.clear(hud)
        unlocked = false; hud.handle:Hide(); updateZoneHandles(); hud:Hide()
    end
    if value then KeyBindings.markDirty(); KeyBindings.installHooks(getKeyState) end
    config.enabled = value
    if value then updateNativeFrames(hud:IsShown()) else updateNativeFrames(false) end
    ClassPlugins.DispatchHUDStateChanged(hud)
    refreshVitals(); refreshCooldowns(); refreshUsabilityAll(); refreshQueuedAll(); notify()
    return true
end

function toolbox.setHUDUnlocked(value)
    if Safe.inCombat() then return false, "战斗中无法移动 HUD" end
    if type(value) ~= "boolean" then return false, "设置无效" end
    local config, err = currentData()
    if not config then return false, err end
    if value and not config.enabled then return false, "请先启用 HUD" end
    local ok, why = ensureHUD()
    if not ok then return false, why end
    if not value then
        stopAllZoneDrags()
        if dragging then finishDrag(hud) end
    else
        cancelHUDDrag()
    end
    unlocked = value
    if unlocked then hud.handle:Show() else hud.handle:Hide() end
    updateZoneHandles()
    applyHUDVisibilityAlpha()
    notify()
    return true
end

function toolbox.reloadBronzeHUDData()
    initData()
    if hud and character and not Safe.inCombat() then
        layoutZones()
        local s = Safe.call(hud.GetScale, hud)
        if not Safe.finite(s) or s <= 0 then s = 1 end
        hud:ClearAllPoints()
        hud:SetPoint("CENTER", UIParent, "CENTER", (character.x or 0) / s, (character.y or -200) / s)
        KeyBindings.markDirty()
        refreshVitals(); refreshCooldowns(); refreshUsabilityAll(); refreshQueuedAll()
    end
    notify()
end

function toolbox.resetHUDPosition()
    if Safe.inCombat() then return false, "战斗中无法复位 HUD" end
    local config = currentData()
    if config then
        config.x, config.y = nil, nil
        config.zonePositions = nil
    end
    if hud then
        local s = Safe.call(hud.GetScale, hud)
        if not Safe.finite(s) or s <= 0 then s = 1 end
        hud:ClearAllPoints()
        hud:SetPoint("CENTER", UIParent, "CENTER", 0, -200 / s)
        layoutZones()
    end
    return true
end

local function handleSpecOrSpellChange()
    if not character or Safe.inCombat() then return end
    local prevSpec = character.activeSpecKey
    local spec, specKey = ensureActiveSpec(character)
    if not spec then return end
    if spec.customized == false then
        local cls = Safe.playerClass() or "WARRIOR"
        local filterLearned = DB and DB.Get("hud", "zoneAutoFilterLearned", true) == true
        fillSpecFromPresets(spec, cls, specKey, filterLearned)
        syncLegacyMirror(character, spec)
    end
    if hud then
        layoutZones()
        refreshCooldowns()
        refreshUsabilityAll()
    end
    if prevSpec ~= specKey then notify() end
end

LayoutEdit.Register("hud", {
    title = "战斗 HUD",
    isEnabled = function()
        local cfg = currentData()
        return cfg ~= nil and cfg.enabled == true
    end,
    isUnlocked = function() return unlocked == true end,
    setUnlocked = toolbox.setHUDUnlocked,
    reset = toolbox.resetHUDPosition,
})

-- C++-filtered unit event drivers + global event driver (eliminates ~96% of 40-man raid event wakeups!)
local vitalsUnitDriver = CreateFrame("Frame")
local playerUnitDriver = CreateFrame("Frame")
local canUnitEvent = type(vitalsUnitDriver.RegisterUnitEvent) == "function"

for _, event in ipairs({"PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED",
    "PLAYER_TARGET_CHANGED", "ADDON_LOADED", "PLAYER_LEVEL_UP", "PLAYER_MAX_LEVEL_UPDATE",
    "UPDATE_EXPANSION_LEVEL", "SPELL_UPDATE_COOLDOWN", "SPELL_UPDATE_USABLE", "SPELLS_CHANGED",
    "UPDATE_SHAPESHIFT_FORMS", "UPDATE_SHAPESHIFT_FORM", "CVAR_UPDATE", "UPDATE_BINDINGS",
    "ACTIONBAR_SLOT_CHANGED", "ACTIONBAR_PAGE_CHANGED", "UPDATE_BONUS_ACTIONBAR"}) do
    pcall(driver.RegisterEvent, driver, event)
end
for _, optional in ipairs({"PLAYER_TOTEM_UPDATE", "UPDATE_MULTI_CAST_ACTIONBAR", "CURRENT_SPELL_CAST_CHANGED",
    "PLAYER_EQUIPMENT_CHANGED", "WEAPON_ENCHANT_CHANGED", "WEAPON_SLOT_CHANGED", "GET_ITEM_INFO_RECEIVED",
    "TRAIT_CONFIG_UPDATED", "ACTIVE_COMBAT_CONFIG_CHANGED", "ACTIVE_PLAYER_SPECIALIZATION_CHANGED",
    "PLAYER_TALENT_UPDATE", "CHARACTER_POINTS_CHANGED", "ACTIVE_TALENT_GROUP_CHANGED"}) do
    pcall(driver.RegisterEvent, driver, optional)
end
for _, uev in ipairs({"UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_HEAL_PREDICTION", "UNIT_HEAL_ABSORB_AMOUNT_CHANGED",
    "UNIT_NAME_UPDATE", "UNIT_FACTION", "UNIT_FLAGS", "UNIT_LEVEL"}) do
    if canUnitEvent then
        pcall(vitalsUnitDriver.RegisterUnitEvent, vitalsUnitDriver, uev, "player", "target")
    else
        pcall(vitalsUnitDriver.RegisterEvent, vitalsUnitDriver, uev)
    end
end
for _, pev in ipairs({"UNIT_POWER_UPDATE", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER",
    "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_INTERRUPTED",
    "UNIT_SPELLCAST_SUCCEEDED", "UNIT_INVENTORY_CHANGED"}) do
    if canUnitEvent then
        pcall(playerUnitDriver.RegisterUnitEvent, playerUnitDriver, pev, "player")
    else
        pcall(playerUnitDriver.RegisterEvent, playerUnitDriver, pev)
    end
end

local function getSlotSpellID(s) return s.spellID end

local lastRotFlushTime = -1
local pendingRotRefresh = false
local function refreshRotationHighlight(allowCoalesce)
    if not hud or not RotationAdvisor or type(RotationAdvisor.UpdateHUD) ~= "function" then return end
    if not hud:IsShown() then
        pendingRotRefresh = false
        for _, slot in ipairs(hud.slots) do RotationAdvisor.SetTileGlowing(slot, false) end
        return
    end
    local now = type(GetTime) == "function" and GetTime() or -2
    if allowCoalesce and now > 0 and (now - lastRotFlushTime) < 0.12 then
        pendingRotRefresh = true
        return
    end
    pendingRotRefresh = false
    if now > 0 then lastRotFlushTime = now end
    RotationAdvisor.UpdateHUD(hud, hud.slots, getSlotSpellID)
end

local onHUDUpdate
local hudTickerArmed = false

local function hudNeedsActiveTicker()
    if not hud or not hud:IsShown() then return false end
    if KeyBindings.isDirty() then return true end
    if activeReadyCount > 0 then return true end
    if Safe.inCombat() then return true end
    if Safe.call(UnitExists, "target") == true and Safe.call(UnitCanAttack, "player", "target") == true then return true end
    if RotationAdvisor and type(RotationAdvisor.HasActiveGlow) == "function"
        and type(RotationAdvisor.NeedsLuaPulse) == "function"
        and RotationAdvisor.HasActiveGlow() and RotationAdvisor.NeedsLuaPulse() then
        return true
    end
    if type(ClassPlugins.NeedsUpdate) == "function" and ClassPlugins.NeedsUpdate(hud) then return true end
    return false
end

syncHUDTicker = function()
    local want = hudNeedsActiveTicker()
    if want and not hudTickerArmed and onHUDUpdate then
        hudTickerArmed = true
        driver:SetScript("OnUpdate", onHUDUpdate)
    elseif not want and hudTickerArmed then
        hudTickerArmed = false
        driver:SetScript("OnUpdate", nil)
    end
end

-- Surgical C-filtered vitals handler (never touches hidden bars, identity, or visibility alpha on HP ticks!)
vitalsUnitDriver:SetScript("OnEvent", function(_, event, unit)
    if not hud or not hud:IsShown() or hud.activeMode == "monitorOnly" then return end
    if not Safe.readable(unit) then return end
    local bar = (unit == "player") and hud.player or ((unit == "target") and hud.target or nil)
    if not bar then return end
    if event == "UNIT_HEALTH" or event == "UNIT_MAXHEALTH" then
        updateHealthValue(bar, unit)
    elseif event == "UNIT_HEAL_PREDICTION" or event == "UNIT_HEAL_ABSORB_AMOUNT_CHANGED" then
        updateHealthPrediction(bar, unit)
    else
        updateHealthIdentity(bar, unit)
    end
end)

-- Surgical C-filtered player power / cast handler (triggers <16ms event-driven rotation!)
playerUnitDriver:SetScript("OnEvent", function(_, event, unit, castGUID, spellID)
    if not hud or not hud:IsShown() then return end
    if event == "UNIT_POWER_UPDATE" or event == "UNIT_MAXPOWER" or event == "UNIT_DISPLAYPOWER" then
        updatePlayerPower()
        refreshUsabilityAll(true)
        refreshRotationHighlight(true)
    elseif event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_STOP" or event == "UNIT_SPELLCAST_INTERRUPTED" then
        refreshQueuedAll()
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" or event == "UNIT_INVENTORY_CHANGED" then
        ClassPlugins.DispatchEvent(hud, event, unit, castGUID, spellID)
        if event == "UNIT_SPELLCAST_SUCCEEDED" then
            refreshQueuedAll()
            refreshRotationHighlight(true)
        end
    end
end)

driver:SetScript("OnEvent", function(_, event, unit, castGUID, spellID)
    if event == "PLAYER_LOGIN" then
        if not character then initData() end
        if character and character.enabled then
            local ready = ensureHUD()
            if ready and hud and hud:IsShown() then updateNativeFrames(true) end
        end
        notify()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pendingDragStop and hud then pcall(finishDrag, hud) end
        if pendingInit and character and character.enabled then ensureHUD() end
        if NativeBridge.isSyncPending() or (character and character.enabled and hud and hud:IsShown()) then
            updateNativeFrames(character and character.enabled and hud and hud:IsShown())
        end
        ClassPlugins.DispatchEvent(hud, event, unit, castGUID, spellID)
        refreshVitals(); refreshCooldowns(); refreshUsabilityAll(); refreshQueuedAll(); notify()
    elseif event == "PLAYER_REGEN_DISABLED" then
        cancelHUDDrag()
        stopAllZoneDrags()
        if dragging then
            if not Safe.inCombat() then pcall(finishDrag, hud) else pendingDragStop = true end
        end
        if unlocked then
            unlocked = false
            if hud and hud.handle then hud.handle:Hide() end
            updateZoneHandles()
        end
        applyHUDVisibilityAlpha()
        refreshRotationHighlight(true)
    elseif event == "CURRENT_SPELL_CAST_CHANGED" then
        refreshQueuedAll()
        refreshRotationHighlight(true)
    elseif event == "CVAR_UPDATE" then
        if not Safe.readable(unit) or type(unit) ~= "string" or unit:lower() == "unitsurnameown" then
            if hud and hud:IsShown() and hud.activeMode ~= "monitorOnly" then
                updateHealthIdentity(hud.player, "player")
            end
        end
    elseif event == "UPDATE_BINDINGS" or event == "ACTIONBAR_SLOT_CHANGED" then
        KeyBindings.clear(hud); KeyBindings.invalidateCache()
    elseif event == "ACTIONBAR_PAGE_CHANGED" or event == "UPDATE_BONUS_ACTIONBAR" then
        KeyBindings.clear(hud); KeyBindings.markDirty()
    elseif event == "TRAIT_CONFIG_UPDATED" or event == "ACTIVE_COMBAT_CONFIG_CHANGED"
        or event == "ACTIVE_PLAYER_SPECIALIZATION_CHANGED" or event == "PLAYER_TALENT_UPDATE"
        or event == "CHARACTER_POINTS_CHANGED" or event == "ACTIVE_TALENT_GROUP_CHANGED" then
        handleSpecOrSpellChange()
    elseif event == "SPELL_UPDATE_COOLDOWN" or event == "SPELLS_CHANGED"
        or event == "UPDATE_SHAPESHIFT_FORMS" or event == "UPDATE_SHAPESHIFT_FORM" then
        if event == "SPELLS_CHANGED" or event == "UPDATE_SHAPESHIFT_FORMS" then
            KeyBindings.clear(hud); KeyBindings.invalidateCache()
        elseif event == "UPDATE_SHAPESHIFT_FORM" then
            KeyBindings.clear(hud); KeyBindings.markDirty()
        end
        if event == "SPELLS_CHANGED" then handleSpecOrSpellChange() end
        if event == "SPELLS_CHANGED" or event == "UPDATE_SHAPESHIFT_FORMS" then refreshAllSlotIcons() end
        ClassPlugins.DispatchEvent(hud, event, unit, castGUID, spellID)
        refreshCooldowns(event == "SPELL_UPDATE_COOLDOWN")
        refreshUsabilityAll(event == "SPELL_UPDATE_COOLDOWN")
        if event ~= "SPELL_UPDATE_COOLDOWN" then refreshQueuedAll() end
        refreshRotationHighlight(true)
    elseif event == "SPELL_UPDATE_USABLE" then
        refreshUsabilityAll(true)
        refreshRotationHighlight(true)
    elseif event == "UPDATE_MULTI_CAST_ACTIONBAR" then
        ClassPlugins.DispatchEvent(hud, event, unit, castGUID, spellID)
        refreshCooldowns(); refreshUsabilityAll()
    elseif event == "PLAYER_TOTEM_UPDATE" then
        ClassPlugins.DispatchEvent(hud, event, unit, castGUID, spellID)
        if NativeBridge.needsTotemRecheck() and character and character.enabled and hud and hud:IsShown() then
            updateNativeFrames(true)
        end
    elseif event == "PLAYER_EQUIPMENT_CHANGED" or event == "WEAPON_ENCHANT_CHANGED"
        or event == "WEAPON_SLOT_CHANGED" or event == "GET_ITEM_INFO_RECEIVED" then
        ClassPlugins.DispatchEvent(hud, event, unit, castGUID, spellID)
    elseif event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_TARGET_CHANGED" or event == "ADDON_LOADED" then
        if event ~= "PLAYER_TARGET_CHANGED" then
            KeyBindings.clear(hud); KeyBindings.markDirty(); KeyBindings.installHooks(getKeyState)
        end
        local previousNotice = NativeBridge.getNotice()
        if character and character.enabled and hud and hud:IsShown() then updateNativeFrames(true) end
        if previousNotice ~= NativeBridge.getNotice() then notify() end
        ClassPlugins.DispatchEvent(hud, event, unit, castGUID, spellID)
        if event == "PLAYER_TARGET_CHANGED" then
            if hud and hud:IsShown() then
                if hud.activeMode ~= "monitorOnly" then updateHealth(hud.target, "target") end
                applyHUDVisibilityAlpha()
            end
        else
            refreshVitals()
        end
        refreshUsabilityAll(); refreshQueuedAll(); refreshRotationHighlight(false)
    elseif event == "PLAYER_LEVEL_UP" or event == "PLAYER_MAX_LEVEL_UPDATE" or event == "UPDATE_EXPANSION_LEVEL" then
        if hud and hud:IsShown() and hud.activeMode ~= "monitorOnly" then
            updateHealthIdentity(hud.player, "player")
        end
    end
    syncHUDTicker()
end)

local pulseElapsed = 0
local usabilityElapsed = 0
local rotationElapsed = 0
onHUDUpdate = function(_, elapsed)
    if not hud or not hud:IsShown() then
        if hud then KeyBindings.clear(hud) end
        hudTickerArmed = false
        driver:SetScript("OnUpdate", nil)
        return
    end
    ClassPlugins.DispatchUpdate(hud, elapsed)
    KeyBindings.tick(hud, elapsed)
    if RotationAdvisor and type(RotationAdvisor.HasActiveGlow) == "function"
        and RotationAdvisor.HasActiveGlow()
        and (type(RotationAdvisor.NeedsLuaPulse) ~= "function" or RotationAdvisor.NeedsLuaPulse()) then
        pulseElapsed = pulseElapsed + elapsed
        if pulseElapsed >= 0.05 then
            pulseElapsed = 0
            local now = type(GetTime) == "function" and GetTime() or nil
            if Safe.finite(now) then RotationAdvisor.PulseGlows(now) end
        end
    end
    if KeyBindings.isDirty() and character then
        KeyBindings.refresh(hud, character.slots, #hud.slots, validSlot)
    end
    local now = type(GetTime) == "function" and GetTime() or 0
    if pendingCDRefresh and (now - lastCDRefreshNow) >= 0.12 then
        refreshCooldowns(false)
    end
    if pendingUsabilityRefresh and (now - lastUsabilityNow) >= 0.12 then
        refreshUsabilityAll(false)
    end
    if pendingRotRefresh and (now - lastRotFlushTime) >= 0.12 then
        refreshRotationHighlight(false)
    end
    rotationElapsed = rotationElapsed + elapsed
    if rotationElapsed >= 0.25 then
        rotationElapsed = 0
        if not pendingRotRefresh and (now - lastRotFlushTime) >= 0.20 then
            refreshRotationHighlight(false)
        end
    end
    usabilityElapsed = usabilityElapsed + elapsed
    if usabilityElapsed < 0.25 then return end
    usabilityElapsed = 0
    tickActiveReadySlots(now)
    ClassPlugins.DispatchTimerTick(hud)
    if (now - lastUsabilityNow) >= 0.20 then
        refreshUsabilityAll(false)
    end
    if not hudNeedsActiveTicker() then
        hudTickerArmed = false
        driver:SetScript("OnUpdate", nil)
    end
end

-- Shared bidirectional CC overlay on the Bronze HUD center resource orb (Decision D1).
local function ensureOrbCCBadge(frame)
    local orb = frame and (frame.primary or frame.orb)
    if not orb or frame.ccBadge then return end
    local badge = CreateFrame("Frame", nil, orb)
    badge:SetSize(92, 18)
    badge:SetPoint("BOTTOM", orb, "BOTTOM", 0, 10)
    if type(orb.GetFrameLevel) == "function" then
        badge:SetFrameLevel(orb:GetFrameLevel() + 8)
    end
    local bg = badge:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.55, 0.34, 0.06, 0.92)
    local txt = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    txt:SetPoint("CENTER", 0, 0)
    txt:SetWidth(88)
    if type(txt.SetWordWrap) == "function" then txt:SetWordWrap(false) end
    badge.bg, badge.text = bg, txt
    badge:Hide()
    frame.ccBadge = badge
end

-- Event-driven CC overlay on Bronze HUD center orb / compact bar (0 idle polling, 0ms reaction!)
local activeCCEffect = nil
local ccTickerFrame = CreateFrame("Frame")
local ccTickerArmed = false
local ccElapsed = 0

local function renderOrbCCOverlay(frame, eff)
    local orb = frame and (frame.primary or frame.orb)
    if not orb then return false end
    ensureOrbCCBadge(frame)
    if not frame.ccBadge then return false end
    local banner = frame.compactResource and frame.compactResource.ccBanner
    local showOverlay = toolbox.DB and toolbox.DB.Get("hud", "ccOverlayOnBronze", true) == true
    if not showOverlay or not frame:IsShown() or not eff then
        Safe.setShown(frame.ccBadge, false)
        if banner then Safe.setShown(banner, false) end
        return false
    end
    local isSelf = eff.kind == "Self"
    local r, g, b = isSelf and 0.62 or 0.58, isSelf and 0.12 or 0.36, isSelf and 0.12 or 0.06
    local label = eff.name or (isSelf and "自身受控" or "目标受控")
    local textStr
    if eff.ends then
        local left = math.max(0, eff.ends - GetTime())
        if left <= 0 then
            Safe.setShown(frame.ccBadge, false)
            if banner then Safe.setShown(banner, false) end
            return false
        end
        textStr = string.format("%s %.1fs", label, left)
    else
        textStr = label
    end
    if frame.activeMode == "monitorOnly" and banner then
        Safe.setShown(frame.ccBadge, false)
        if banner._thR ~= r or banner._thG ~= g or banner._thB ~= b then
            banner._thR, banner._thG, banner._thB = r, g, b
            banner.bg:SetColorTexture(r, g, b, 0.96)
        end
        Safe.setText(banner.text, textStr)
        Safe.setShown(banner, true)
    else
        if banner then Safe.setShown(banner, false) end
        if frame.ccBadge._thR ~= r or frame.ccBadge._thG ~= g or frame.ccBadge._thB ~= b then
            frame.ccBadge._thR, frame.ccBadge._thG, frame.ccBadge._thB = r, g, b
            frame.ccBadge.bg:SetColorTexture(r, g, b, 0.94)
        end
        Safe.setText(frame.ccBadge.text, textStr)
        Safe.setShown(frame.ccBadge, true)
    end
    return eff.ends ~= nil
end

local function stopCCTicker()
    if ccTickerArmed then
        ccTickerArmed = false
        ccTickerFrame:SetScript("OnUpdate", nil)
    end
end

local updateOrbCCOverlay

local function onCCTickerUpdate(_, dt)
    ccElapsed = ccElapsed + (dt or 0)
    if ccElapsed < 0.1 then return end
    ccElapsed = 0
    if not hud or not hud:IsShown() or not activeCCEffect then
        stopCCTicker()
        return
    end
    if not renderOrbCCOverlay(hud, activeCCEffect) then
        updateOrbCCOverlay(hud)
    end
end

updateOrbCCOverlay = function(frame)
    if not frame then stopCCTicker(); return end
    local showOverlay = toolbox.DB and toolbox.DB.Get("hud", "ccOverlayOnBronze", true) == true
    local eff = (showOverlay and toolbox.Control and frame:IsShown()) and toolbox.Control.GetCurrentEffect() or nil
    activeCCEffect = eff
    local ccActive = eff ~= nil
    if frame.lastCCActive ~= ccActive then
        frame.lastCCActive = ccActive
        applyHUDVisibilityAlpha()
    end
    local needCountdown = renderOrbCCOverlay(frame, eff)
    if needCountdown and not ccTickerArmed then
        ccTickerArmed = true
        ccElapsed = 0
        ccTickerFrame:SetScript("OnUpdate", onCCTickerUpdate)
    elseif not needCountdown then
        stopCCTicker()
    end
end

if toolbox.Events then
    local function onCCEvent()
        if hud and hud:IsShown() then updateOrbCCOverlay(hud) else stopCCTicker() end
    end
    for _, ccev in ipairs({"LOSS_OF_CONTROL_ADDED", "LOSS_OF_CONTROL_UPDATE", "PLAYER_TARGET_CHANGED", "PLAYER_ENTERING_WORLD"}) do
        toolbox.Events.RegisterEvent("BronzeHUDCC", ccev, onCCEvent)
    end
    toolbox.Events.RegisterUnitEvent("BronzeHUDCC", "UNIT_AURA", "player", "target", onCCEvent)
    toolbox.Events.On("BronzeHUDZones", "SETTINGS_CHANGED", function(section, key)
        if section == "hud" then
            if key == "mode" then return end
            if (key == "hideNativeFrames" or key == "showCastbars") and hud and not Safe.inCombat() then
                updateNativeFrames(hud:IsShown())
            end
            toolbox.relayoutBronzeHUDZones()
            refreshRotationHighlight(false)
            applyHUDVisibilityAlpha(true)
            onCCEvent()
            syncHUDTicker()
        end
    end)
    toolbox.Events.On("BronzeHUDZones", "PROFILE_CHANGED", function()
        toolbox.relayoutBronzeHUDZones()
        refreshRotationHighlight(false)
        applyHUDVisibilityAlpha(true)
        onCCEvent()
        syncHUDTicker()
    end)
    toolbox.Events.On("BronzeHUDZones", "ROTATION_TACTICAL_PULSE", function()
        refreshRotationHighlight(false)
        syncHUDTicker()
    end)
end

toolbox.Module.Register("hud.bronze", {domain = "hud", title = "战斗 HUD 主框体", isEnabled = function() return character ~= nil and character.enabled == true end})


function toolbox.setHUDLayoutMode(mode)
    if mode ~= "fullBronze" and mode ~= "monitorOnly" then return false, "无效的显示模式" end
    if Safe.inCombat() then return false, "战斗中无法切换显示模式" end
    if hud then
        hud.activeMode = mode
        layoutZones()
        updateNativeFrames(hud:IsShown())
        refreshVitals(); refreshCooldowns(); refreshUsabilityAll(); refreshQueuedAll(); refreshRotationHighlight()
    end
    notify()
    return true
end

function toolbox.getHUDState()
    local z = toolbox.getHUDZones() or {}
    z.mode = getActiveMode()
    z.enabled = character ~= nil and character.enabled == true
    z.scale = DB and DB.Get("hud", "scale", 1.0) or 1.0
    z.monitorWidth = DB and DB.Get("hud", "monitorWidth", 376) or 376
    return z
end

function toolbox.importHUDZonesTable(zonesTbl)
    if Safe.inCombat() then return false, "战斗中无法导入技能栏" end
    if type(zonesTbl) ~= "table" then return false, "导入数据无效" end
    local config, err = currentData()
    if not config then return false, err end
    local spec = ensureActiveSpec(config)
    if not spec then return false, "专精数据暂不可用" end
    for _, zk in ipairs({"zone2", "zone3", "zone4", "zone5", "zone6"}) do
        if type(zonesTbl[zk]) == "table" then
            spec[zk] = sanitizeZoneList(zonesTbl[zk])
        end
    end
    spec.customized = true
    syncLegacyMirror(config, spec)
    if hud then
        layoutZones()
        refreshCooldowns()
        refreshUsabilityAll()
    end
    notify()
    return true
end

function toolbox.setZoneEnabled(zoneKey, value)
    if Safe.inCombat() then return false, "战斗中无法开关分组" end
    if type(zoneKey) ~= "string" or not zoneKey:match("^zone[1-6]$") then return false, "分组无效" end
    value = value == true
    if zoneKey == "zone1" and type(toolbox.setBuffMonitorEnabled) == "function" then
        return toolbox.setBuffMonitorEnabled(value)
    end
    DB.Set("hud", zoneKey .. "Enabled", value)
    return true
end

function toolbox.setAllZonesEnabled(value)
    if Safe.inCombat() then return false, "战斗中无法开关分组" end
    value = value == true
    local hudBucket = DB and DB.Get("hud")
    if type(hudBucket) == "table" then
        for i = 1, 6 do hudBucket["zone" .. i .. "Enabled"] = value end
    end
    if type(toolbox.setBuffMonitorEnabled) == "function" then
        pcall(toolbox.setBuffMonitorEnabled, value)
    end
    DB.Set("hud", "zone2Enabled", value)
    return true
end

function toolbox.refreshHUDVisibility()
    applyHUDVisibilityAlpha()
end
