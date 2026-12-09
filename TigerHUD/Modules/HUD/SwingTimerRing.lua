-- Circular Rim Swing Timer Ring around the center HUD orb (Bronze & Classic HUDs).
-- Uses native WoW Cooldown radial swipe (SwingRing.tga, SetReverse=true) + smooth orbiting
-- leading spark (SwingSpark.tga) + optional concentric Off-Hand inner ring for dual-wielders.
-- 100% Interface 16001 compliant: ZERO COMBAT_LOG_EVENT_UNFILTERED (BlizzardOnly in 12.x/16001).
-- Strict anti-idle-spin state machine: verifies combat state, attackable living target,
-- melee range, and IsCurrentSpell(6603) so the ring NEVER spins when idle or out of range.
local _, TigerHUD = ...
local Safe = TigerHUD.Safe
local Events = TigerHUD.Events
local DB = TigerHUD.DB

local MEDIA = TigerHUD.Media.BRONZE_DIR
local TWO_PI = math.pi * 2
local AUTO_ATTACK_SPELL_ID = 6603

-- Classic / Forever on-next-melee & ranged auto spell IDs (plus localized name fallbacks).
local MELEE_RESET_SPELLS = {
    -- Heroic Strike (Ranks 1-9)
    [78] = true, [284] = true, [285] = true, [1608] = true, [11564] = true,
    [11565] = true, [11566] = true, [11567] = true, [25286] = true,
    -- Cleave (Ranks 1-5)
    [845] = true, [7369] = true, [11608] = true, [11609] = true, [20569] = true,
    -- Slam (Ranks 1-4 + Forever Rank 1)
    [1240193] = true, [1464] = true, [8820] = true, [11604] = true, [11605] = true,
    -- Maul (Ranks 1-7)
    [6807] = true, [6808] = true, [6809] = true, [8972] = true, [9745] = true, [9880] = true, [9881] = true,
    -- Raptor Strike (Ranks 1-8)
    [2973] = true, [14260] = true, [14261] = true, [14262] = true, [14263] = true, [14264] = true, [14265] = true, [14266] = true,
}

local MELEE_RESET_NAMES = {
    ["英勇打击"] = true, ["Heroic Strike"] = true,
    ["顺劈斩"]   = true, ["Cleave"]        = true,
    ["猛击"]     = true, ["Slam"]          = true,
    ["重殴"]     = true, ["Maul"]          = true,
    ["猛禽一击"] = true, ["Raptor Strike"] = true,
}

local RANGED_SWING_SPELLS = {
    [75] = true,    -- Auto Shot
    [5019] = true,  -- Shoot (Wand)
    [3018] = true,  -- Shoot (Bow/Gun/Crossbow)
    [2764] = true,  -- Throw
}

local RANGED_SWING_NAMES = {
    ["自动射击"] = true, ["Auto Shot"] = true,
    ["射击"]     = true, ["Shoot"]     = true,
}

local SLAM_SPELLS = {[1240193] = true, [1464] = true, [8820] = true, [11604] = true, [11605] = true}
local SLAM_NAMES = {["猛击"] = true, ["Slam"] = true}

local COLOR_MELEE   = {1.00, 0.78, 0.18, 0.96}
local COLOR_RANGED  = {0.32, 0.88, 1.00, 0.96}
local COLOR_OFFHAND = {0.36, 0.80, 1.00, 0.90}

local widgets = {}
local barWidgets = {}
local autoAttacking = false
local autoShooting = false
local demoCyclesLeft = 0
local lastMainEventTime = 0
local slamCasting = false

local mainState = {active = false, start = 0, duration = 0, kind = "melee", flashUntil = 0}
local offState  = {active = false, start = 0, duration = 0, flashUntil = 0}

local function isEnabled()
    return DB.Get("hud", "swingTimer", true) == true
end

local function showOffHandEnabled()
    return DB.Get("hud", "swingShowOffHand", true) == true
end

local function showTimeEnabled()
    return DB.Get("hud", "swingShowTime", true) == true
end

local function getTimePosition()
    local pos = DB.Get("hud", "swingTimePos", "bottom")
    if pos == "below" or pos == "top" or pos == "bottom" then return pos end
    return "bottom"
end

local function getTimeFormat()
    local fmt = DB.Get("hud", "swingTimeFormat", "decimal")
    if fmt == "decimal" or fmt == "plain" or fmt == "total" then return fmt end
    return "decimal"
end

local function getTimeFontSize()
    local sz = DB.Get("hud", "swingTimeSize", 13)
    if not Safe.finite(sz) then return 13 end
    return math.max(10, math.min(20, math.floor(sz + 0.5)))
end

-- === Strict Anti-Idle-Spin Predicates ===

local function isPlayerInCombat()
    if type(UnitAffectingCombat) == "function" then
        local c = Safe.call(UnitAffectingCombat, "player")
        if Safe.readable(c) and type(c) == "boolean" then return c end
    end
    if type(InCombatLockdown) == "function" then
        local c = Safe.call(InCombatLockdown)
        if Safe.readable(c) and type(c) == "boolean" then return c end
    end
    return false
end

local function hasAttackableTarget()
    if Safe.call(UnitExists, "target") ~= true then return false end
    if Safe.call(UnitIsDeadOrGhost, "target") == true then return false end
    if type(UnitCanAttack) == "function" then
        local can = Safe.call(UnitCanAttack, "player", "target")
        if Safe.readable(can) and type(can) == "boolean" then
            return can == true
        end
    end
    return true
end

local function isAutoAttackReallyOn()
    if not autoAttacking then return false end
    if C_Spell and type(C_Spell.IsCurrentSpell) == "function" then
        local cur = Safe.call(C_Spell.IsCurrentSpell, AUTO_ATTACK_SPELL_ID)
        if Safe.readable(cur) and type(cur) == "boolean" then
            if not cur then autoAttacking = false; return false end
            return true
        end
    elseif type(IsCurrentSpell) == "function" then
        local cur = Safe.call(IsCurrentSpell, AUTO_ATTACK_SPELL_ID)
        if Safe.readable(cur) and type(cur) == "boolean" then
            if not cur then autoAttacking = false; return false end
            return true
        end
    end
    return autoAttacking
end

local function isInMeleeRange()
    -- CheckInteractDistance(target, 3) is ~9.9 yd (generous enough for large raid boss hitboxes,
    -- while cleanly rejecting distant targets at 15-40 yards).
    if type(CheckInteractDistance) == "function" then
        local near = Safe.call(CheckInteractDistance, "target", 3)
        if Safe.readable(near) and type(near) == "boolean" then
            if near then return true end
            -- Also allow large boss models where a known melee ability reports in-range.
            if C_Spell and type(C_Spell.IsSpellInRange) == "function" then
                for _, probeID in ipairs({78, 772, 1752, 2973, 6807, 17364, 35395, 679, 407632}) do
                    local inR = Safe.call(C_Spell.IsSpellInRange, probeID, "target")
                    if Safe.readable(inR) and inR == true then return true end
                end
            end
            return false
        end
    end
    return true
end

local function isActivelyAttackingMelee()
    return isAutoAttackReallyOn()
        and isPlayerInCombat()
        and hasAttackableTarget()
        and isInMeleeRange()
end

local function isActivelyShootingRanged()
    return autoShooting
        and isPlayerInCombat()
        and hasAttackableTarget()
end

-- === Styling & Formatting ===

local function applyTimeStyle(w)
    if not w or not w.timeText then return end
    local pos = getTimePosition()
    local size = getTimeFontSize()
    local fontPath = (STANDARD_TEXT_FONT and type(STANDARD_TEXT_FONT) == "string")
        and STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
    if type(w.timeText.GetFont) == "function" then
        local existing = Safe.call(w.timeText.GetFont, w.timeText)
        if type(existing) == "string" and existing ~= "" then fontPath = existing end
    end
    if type(w.timeText.SetFont) == "function" then
        pcall(w.timeText.SetFont, w.timeText, fontPath, size, "OUTLINE")
    end
    w.timeText:ClearAllPoints()
    if pos == "below" then
        w.timeText:SetPoint("TOP", w.root, "BOTTOM", 0, -2)
    elseif pos == "top" then
        w.timeText:SetPoint("BOTTOM", w.root, "TOP", 0, 4)
    else
        w.timeText:SetPoint("BOTTOM", w.root, "BOTTOM", 0, 14)
    end
end

local function formatSwingTime(rem, total, ohRem)
    local fmt = getTimeFormat()
    local mainStr
    if fmt == "plain" then
        mainStr = string.format("%.1f", rem)
    elseif fmt == "total" then
        mainStr = string.format("%.1f / %.1f", rem, total)
    else
        mainStr = string.format("%.1fs", rem)
    end
    if ohRem and fmt ~= "total" then
        if fmt == "plain" then
            return string.format("%.1f / %.1f", rem, ohRem)
        end
        return string.format("%.1fs / %.1fs", rem, ohRem)
    end
    return mainStr
end

local function getMeleeSpeeds()
    if type(UnitAttackSpeed) ~= "function" then return nil, nil end
    local ok, mainSpeed, offSpeed = pcall(UnitAttackSpeed, "player")
    if not ok then return nil, nil end
    mainSpeed = (Safe.finite(mainSpeed) and mainSpeed > 0.2 and mainSpeed < 20) and mainSpeed or nil
    offSpeed = (Safe.finite(offSpeed) and offSpeed > 0.2 and offSpeed < 20) and offSpeed or nil
    return mainSpeed, offSpeed
end

local function getRangedSpeed()
    if type(UnitRangedDamage) ~= "function" then return nil end
    local ok, speed = pcall(UnitRangedDamage, "player")
    if ok and Safe.finite(speed) and speed > 0.2 and speed < 20 then return speed end
    return nil
end

local function spellNameOf(spellID)
    if not Safe.validID(spellID) then return nil end
    if C_Spell and type(C_Spell.GetSpellInfo) == "function" then
        local info = Safe.call(C_Spell.GetSpellInfo, spellID)
        local n = Safe.tableOK(info) and Safe.field(info, "name")
        if type(n) == "string" and n ~= "" then return n end
    end
    if type(GetSpellInfo) == "function" then
        local n = Safe.call(GetSpellInfo, spellID)
        if type(n) == "string" and n ~= "" then return n end
    end
    return nil
end

local function applyCooldown(cd, start, duration, color)
    if not cd then return end
    if color and type(cd.SetSwipeColor) == "function" then
        pcall(cd.SetSwipeColor, cd, color[1], color[2], color[3], color[4])
    end
    if start and duration and duration > 0 then
        pcall(cd.SetCooldown, cd, start, duration)
        cd:Show()
    else
        if type(cd.Clear) == "function" then pcall(cd.Clear, cd)
        else pcall(cd.SetCooldown, cd, 0, 0) end
        cd:Hide()
    end
end

local function syncCooldownVisuals()
    local on = isEnabled()
    local showOH = showOffHandEnabled()
    local mainColor = (mainState.kind == "ranged") and COLOR_RANGED or COLOR_MELEE
    for _, w in ipairs(widgets) do
        applyTimeStyle(w)
        if on then
            if mainState.active and mainState.duration > 0 then
                applyCooldown(w.mainCD, mainState.start, mainState.duration, mainColor)
                if w.mainSpark then
                    if mainState.kind == "ranged" then
                        w.mainSpark:SetVertexColor(0.55, 0.94, 1.0, 1)
                    else
                        w.mainSpark:SetVertexColor(1.0, 0.88, 0.45, 1)
                    end
                end
            else
                applyCooldown(w.mainCD, nil, nil)
            end
            if showOH and offState.active and offState.duration > 0 then
                applyCooldown(w.offCD, offState.start, offState.duration, COLOR_OFFHAND)
            else
                applyCooldown(w.offCD, nil, nil)
            end
        else
            applyCooldown(w.mainCD, nil, nil)
            applyCooldown(w.offCD, nil, nil)
            w.root:Hide()
        end
    end
end

local function startMainSwing(duration, kind, now, fromEvent)
    now = now or (type(GetTime) == "function" and Safe.call(GetTime)) or 0
    if not Safe.finite(duration) or duration <= 0.2 then
        duration = (kind == "ranged") and getRangedSpeed() or select(1, getMeleeSpeeds())
    end
    if not Safe.finite(duration) or duration <= 0.2 then return end
    if fromEvent then lastMainEventTime = now end
    mainState.active = true
    mainState.start = now
    mainState.duration = duration
    mainState.kind = kind or "melee"
    mainState.flashUntil = now + 0.18
    syncCooldownVisuals()
end

local function startOffSwing(duration, now)
    now = now or (type(GetTime) == "function" and Safe.call(GetTime)) or 0
    if not Safe.finite(duration) or duration <= 0.2 then
        duration = select(2, getMeleeSpeeds())
    end
    if not Safe.finite(duration) or duration <= 0.2 then return end
    offState.active = true
    offState.start = now
    offState.duration = duration
    offState.flashUntil = now + 0.15
    syncCooldownVisuals()
end

local driver = CreateFrame("Frame")
local swingTickerArmed = false
local onSwingUpdate

local function stopSwingTicker()
    if swingTickerArmed then
        swingTickerArmed = false
        driver:SetScript("OnUpdate", nil)
    end
end

local function armSwingTicker()
    if not swingTickerArmed and onSwingUpdate and (#widgets > 0 or #barWidgets > 0) then
        swingTickerArmed = true
        driver:SetScript("OnUpdate", onSwingUpdate)
    end
end

local function resetBarWidgets(hideRoot)
    local monBarAllowed = isEnabled() and (not DB or DB.Get("hud", "monitorShowSwingBar", true) ~= false)
    for _, b in ipairs(barWidgets) do
        local hostVisible = b.host and b.host:IsVisible() == true
        if b.mainBar then
            Safe.setValue(b.mainBar, 0)
            local h = (b.root and b.root.GetHeight and b.root:GetHeight()) or 6
            Safe.setHeight(b.mainBar, math.max(3, h - 2))
        end
        if b.offBar then Safe.setValue(b.offBar, 0); Safe.setShown(b.offBar, false) end
        if b.spark then Safe.setShown(b.spark, false) end
        if b.timeText then Safe.setText(b.timeText, ""); Safe.setShown(b.timeText, false) end
        Safe.setShown(b.root, not hideRoot and hostVisible and monBarAllowed)
    end
end

local function clearSwings()
    mainState.active = false
    mainState.start = 0
    mainState.duration = 0
    offState.active = false
    offState.start = 0
    offState.duration = 0
    demoCyclesLeft = 0
    syncCooldownVisuals()
    for _, w in ipairs(widgets) do
        if w.mainSpark then Safe.setShown(w.mainSpark, false) end
        if w.offSpark then Safe.setShown(w.offSpark, false) end
        if w.flash then Safe.setShown(w.flash, false) end
        if w.timeText then Safe.setText(w.timeText, ""); Safe.setShown(w.timeText, false) end
        if w.root then Safe.setShown(w.root, false) end
    end
    resetBarWidgets(false)
    if not autoAttacking and not autoShooting then
        stopSwingTicker()
    end
end

local function rescaleTimer(state, newSpeed, now)
    if not state.active or not Safe.finite(newSpeed) or newSpeed <= 0.2 or state.duration <= 0.2 then return end
    if math.abs(newSpeed - state.duration) < 0.01 then return end
    local remaining = (state.start + state.duration) - now
    if remaining <= 0 then return end
    local ratio = remaining / state.duration
    local newRemaining = math.max(0.05, newSpeed * ratio)
    state.duration = newSpeed
    state.start = now - (newSpeed - newRemaining)
end

local function updateSparkPosition(spark, center, radius, progress)
    if not spark then return end
    local angle = progress * TWO_PI
    local x = math.floor(radius * math.sin(angle) * 2 + 0.5) * 0.5
    local y = math.floor(radius * math.cos(angle) * 2 + 0.5) * 0.5
    if spark._thX ~= x or spark._thY ~= y then
        spark._thX, spark._thY = x, y
        spark:ClearAllPoints()
        spark:SetPoint("CENTER", center, "CENTER", x, y)
    end
    Safe.setShown(spark, true)
end

local swingAntiIdleAt = 0
local function updateWidgets(now)
    local on = isEnabled()
    if not on then
        for _, w in ipairs(widgets) do Safe.setShown(w.root, false) end
        for _, b in ipairs(barWidgets) do Safe.setShown(b.root, false) end
        stopSwingTicker()
        return
    end

    -- Anti-idle guard checked at 4 Hz instead of 60 Hz (cuts UnitExists/UnitCanAttack/IsCurrentSpell by 15x!)
    if demoCyclesLeft == 0 and (now - swingAntiIdleAt >= 0.25 or now < swingAntiIdleAt) then
        swingAntiIdleAt = now
        if mainState.active then
            if mainState.kind == "melee" then
                if not isPlayerInCombat() or not hasAttackableTarget() or not isAutoAttackReallyOn() then
                    clearSwings()
                    return
                end
            elseif mainState.kind == "ranged" then
                if not isPlayerInCombat() or not hasAttackableTarget() then
                    clearSwings()
                    return
                end
            end
        elseif autoAttacking and isActivelyAttackingMelee() and not slamCasting then
            local mainSpeed, offSpeed = getMeleeSpeeds()
            if mainSpeed then startMainSwing(mainSpeed, "melee", now, false) end
            if offSpeed and showOffHandEnabled() then startOffSwing(offSpeed, now) end
        end
    end

    -- Handle timer completion & strictly-gated looping while actively attacking / shooting / demo.
    if mainState.active and mainState.duration > 0 then
        if now >= mainState.start + mainState.duration then
            if demoCyclesLeft > 0 then
                demoCyclesLeft = demoCyclesLeft - 1
                startMainSwing(mainState.duration, mainState.kind, now, false)
            elseif mainState.kind == "melee" and not slamCasting and isActivelyAttackingMelee() then
                startMainSwing(select(1, getMeleeSpeeds()) or mainState.duration, "melee", now, false)
            elseif mainState.kind == "ranged" and isActivelyShootingRanged() then
                startMainSwing(getRangedSpeed() or mainState.duration, "ranged", now, false)
            else
                mainState.active = false
                syncCooldownVisuals()
            end
        end
    end

    if offState.active and offState.duration > 0 then
        if now >= offState.start + offState.duration then
            local _, offSpeed = getMeleeSpeeds()
            if demoCyclesLeft > 0 and offSpeed then
                startOffSwing(offSpeed, now)
            elseif offSpeed and isActivelyAttackingMelee() then
                startOffSwing(offSpeed, now)
            else
                offState.active = false
                syncCooldownVisuals()
            end
        end
    end

    local showOH = showOffHandEnabled()
    local showTime = showTimeEnabled()
    local timePos = getTimePosition()
    local anyActive = mainState.active or (showOH and offState.active)

    if not anyActive and not autoAttacking and not autoShooting and demoCyclesLeft == 0 then
        for _, w in ipairs(widgets) do Safe.setShown(w.root, false) end
        resetBarWidgets(false)
        stopSwingTicker()
        return
    end

    for _, w in ipairs(widgets) do
        local hostVisible = w.host and w.host:IsVisible() == true
        if not hostVisible or not anyActive then
            Safe.setShown(w.root, false)
        else
            Safe.setShown(w.root, true)
            if w.track then
                Safe.setAlpha(w.track, mainState.active and 0.65 or 0.25)
            end

            -- Main-Hand / Ranged spark & impact flash
            if mainState.active and mainState.duration > 0 then
                local progress = math.max(0, math.min(1, (now - mainState.start) / mainState.duration))
                updateSparkPosition(w.mainSpark, w.root, w.outerRadius, progress)
                if w.flash then
                    local flashLeft = mainState.flashUntil - now
                    if flashLeft > 0 then
                        Safe.setAlpha(w.flash, (flashLeft / 0.18) * 0.65)
                        Safe.setShown(w.flash, true)
                    else
                        Safe.setShown(w.flash, false)
                    end
                end
                if w.timeText then
                    local ccShown = w.hud and w.hud.ccBadge and w.hud.ccBadge:IsShown() == true
                    local classicBottomBlocked = w.allowInnerBottom == false and timePos == "bottom"
                    if showTime and not (ccShown and timePos == "bottom") and not classicBottomBlocked then
                        local rem = math.max(0, (mainState.start + mainState.duration) - now)
                        local ohRem
                        local ohBucket = -1
                        if showOH and offState.active and offState.duration > 0 then
                            ohRem = math.max(0, (offState.start + offState.duration) - now)
                            ohBucket = math.floor(ohRem * 10 + 0.5)
                        end
                        local remBucket = math.floor(rem * 10 + 0.5)
                        if w._lastRemBucket ~= remBucket or w._lastOhBucket ~= ohBucket or w._lastDur ~= mainState.duration then
                            w._lastRemBucket, w._lastOhBucket, w._lastDur = remBucket, ohBucket, mainState.duration
                            Safe.setText(w.timeText, formatSwingTime(rem, mainState.duration, ohRem))
                        end
                        Safe.setShown(w.timeText, true)
                        local cKey = rem <= 0.35 and 1 or (mainState.kind == "ranged" and 2 or 3)
                        if w._lastColorKey ~= cKey then
                            w._lastColorKey = cKey
                            if cKey == 1 then w.timeText:SetTextColor(1, 0.98, 0.85, 1)
                            elseif cKey == 2 then w.timeText:SetTextColor(0.55, 0.94, 1.0, 0.98)
                            else w.timeText:SetTextColor(1, 0.88, 0.56, 0.96) end
                        end
                    else
                        w._lastRemBucket = nil
                        Safe.setText(w.timeText, "")
                        Safe.setShown(w.timeText, false)
                    end
                end
            else
                if w.mainSpark then Safe.setShown(w.mainSpark, false) end
                if w.flash then Safe.setShown(w.flash, false) end
                if w.timeText then w._lastRemBucket = nil; Safe.setText(w.timeText, ""); Safe.setShown(w.timeText, false) end
            end

            -- Off-Hand concentric inner spark
            if showOH and offState.active and offState.duration > 0 then
                local ohProgress = math.max(0, math.min(1, (now - offState.start) / offState.duration))
                updateSparkPosition(w.offSpark, w.root, w.innerRadius, ohProgress)
            elseif w.offSpark then
                Safe.setShown(w.offSpark, false)
            end
        end
    end

    -- Linear compact swing bars (Monitor-Only Lulu/WA HUD mode)
    local monBarAllowed = not DB or DB.Get("hud", "monitorShowSwingBar", true) ~= false
    for _, b in ipairs(barWidgets) do
        local hostVisible = b.host and b.host:IsVisible() == true
        if not hostVisible or not monBarAllowed or not on then
            Safe.setShown(b.root, false)
        else
            Safe.setShown(b.root, true)
            local w = (b.root.GetWidth and b.root:GetWidth()) or 376
            if mainState.active and mainState.duration > 0 then
                local progress = math.max(0, math.min(1, (now - mainState.start) / mainState.duration))
                Safe.setValue(b.mainBar, progress)
                local col = (mainState.kind == "ranged") and COLOR_RANGED or COLOR_MELEE
                Safe.setStatusBarColor(b.mainBar, col[1], col[2], col[3], 0.96)
                Safe.setShown(b.mainBar, true)
                if b.spark then
                    local sx = math.floor(math.max(2, math.min(w - 2, w * progress)) + 0.5)
                    if b._lastSparkX ~= sx then
                        b._lastSparkX = sx
                        b.spark:ClearAllPoints()
                        b.spark:SetPoint("CENTER", b.mainBar, "LEFT", sx, 0)
                    end
                    Safe.setShown(b.spark, true)
                end
                if b.timeText then
                    if showTime then
                        local rem = math.max(0, (mainState.start + mainState.duration) - now)
                        local remBucket = math.floor(rem * 10 + 0.5)
                        if b._lastRemBucket ~= remBucket then
                            b._lastRemBucket = remBucket
                            if type(b.timeText.SetFormattedText) == "function" then
                                b.timeText:SetFormattedText("%.1fs", rem)
                            else
                                Safe.setText(b.timeText, string.format("%.1fs", rem))
                            end
                        end
                        Safe.setShown(b.timeText, true)
                    else
                        b._lastRemBucket = nil
                        Safe.setText(b.timeText, ""); Safe.setShown(b.timeText, false)
                    end
                end
            else
                Safe.setValue(b.mainBar, 0)
                if b.spark then Safe.setShown(b.spark, false) end
                if b.timeText then b._lastRemBucket = nil; Safe.setText(b.timeText, ""); Safe.setShown(b.timeText, false) end
            end

            local ohVisible = showOH and offState.active and offState.duration > 0
            local h = (b.root.GetHeight and b.root:GetHeight()) or 6
            Safe.setHeight(b.mainBar, ohVisible and math.max(3, h - 3) or math.max(3, h - 2))
            if ohVisible then
                local ohProg = math.max(0, math.min(1, (now - offState.start) / offState.duration))
                Safe.setValue(b.offBar, ohProg)
                Safe.setShown(b.offBar, true)
            else
                b.offBar:SetValue(0)
                b.offBar:Hide()
            end
        end
    end
end

function TigerHUD.attachSwingTimerBar(host, opts)
    if not host then return nil end
    opts = opts or {}
    local width = opts.width or 376
    local height = opts.height or 6

    local root = CreateFrame("Frame", nil, host)
    root:SetSize(width, height)
    root:EnableMouse(false)

    local border = root:CreateTexture(nil, "BACKGROUND")
    border:SetAllPoints()
    border:SetColorTexture(0.02, 0.02, 0.02, 0.94)

    local bg = root:CreateTexture(nil, "BACKGROUND", nil, 1)
    bg:SetPoint("TOPLEFT", 1, -1)
    bg:SetPoint("BOTTOMRIGHT", -1, 1)
    bg:SetColorTexture(0.09, 0.08, 0.06, 0.88)

    local mainBar = CreateFrame("StatusBar", nil, root)
    mainBar:SetPoint("TOPLEFT", 1, -1)
    mainBar:SetPoint("TOPRIGHT", -1, -1)
    mainBar:SetHeight(math.max(3, height - 3))
    mainBar:SetStatusBarTexture(MEDIA .. "BarFill.tga")
    mainBar:SetMinMaxValues(0, 1)
    mainBar:SetValue(0)
    mainBar:SetStatusBarColor(COLOR_MELEE[1], COLOR_MELEE[2], COLOR_MELEE[3], 0.95)

    local offBar = CreateFrame("StatusBar", nil, root)
    offBar:SetPoint("BOTTOMLEFT", 1, 1)
    offBar:SetPoint("BOTTOMRIGHT", -1, 1)
    offBar:SetHeight(2)
    offBar:SetStatusBarTexture(MEDIA .. "BarFill.tga")
    offBar:SetMinMaxValues(0, 1)
    offBar:SetValue(0)
    offBar:SetStatusBarColor(COLOR_OFFHAND[1], COLOR_OFFHAND[2], COLOR_OFFHAND[3], 0.92)
    offBar:Hide()

    local spark = mainBar:CreateTexture(nil, "OVERLAY")
    spark:SetSize(10, height + 6)
    spark:SetTexture(MEDIA .. "SwingSpark.tga")
    spark:SetBlendMode("ADD")
    spark:SetVertexColor(1, 0.90, 0.52, 0.95)
    spark:Hide()

    local timeText = root:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    timeText:SetPoint("RIGHT", root, "RIGHT", -3, 0)
    timeText:SetTextColor(1, 0.92, 0.68, 0.95)
    timeText:SetShadowColor(0, 0, 0, 1)
    timeText:SetShadowOffset(1, -1)
    timeText:SetText("")
    timeText:Hide()

    local b = {
        host = host,
        hud = opts.hud,
        root = root,
        mainBar = mainBar,
        offBar = offBar,
        spark = spark,
        timeText = timeText,
    }
    barWidgets[#barWidgets + 1] = b
    return b
end

-- === Public Widget Attachment API ===

function TigerHUD.attachSwingTimerRing(host, opts)
    if not host then return nil end
    opts = opts or {}
    local diameter = opts.diameter or 110
    local levelBase = opts.baseFrame or host
    local levelOffset = opts.levelOffset or 2

    local root = CreateFrame("Frame", nil, host)
    root:SetSize(diameter, diameter)
    root:SetPoint("CENTER", host, "CENTER", opts.offsetX or 0, opts.offsetY or 0)
    root:EnableMouse(false)
    if type(levelBase.GetFrameLevel) == "function" then
        root:SetFrameLevel(levelBase:GetFrameLevel() + levelOffset)
    end
    root:Hide()

    local track = root:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints()
    track:SetTexture(MEDIA .. "SwingTrack.tga")
    track:SetVertexColor(0.92, 0.72, 0.32, 0.65)

    local mainCD = CreateFrame("Cooldown", nil, root, "CooldownFrameTemplate")
    mainCD:SetAllPoints()
    mainCD:EnableMouse(false)
    if type(mainCD.SetSwipeTexture) == "function" then
        pcall(mainCD.SetSwipeTexture, mainCD, MEDIA .. "SwingRing.tga")
    end
    if type(mainCD.SetDrawSwipe) == "function" then pcall(mainCD.SetDrawSwipe, mainCD, true) end
    if type(mainCD.SetDrawEdge) == "function" then pcall(mainCD.SetDrawEdge, mainCD, false) end
    if type(mainCD.SetDrawBling) == "function" then pcall(mainCD.SetDrawBling, mainCD, false) end
    if type(mainCD.SetReverse) == "function" then pcall(mainCD.SetReverse, mainCD, true) end
    if type(mainCD.SetHideCountdownNumbers) == "function" then pcall(mainCD.SetHideCountdownNumbers, mainCD, true) end
    if type(mainCD.SetSwipeColor) == "function" then
        pcall(mainCD.SetSwipeColor, mainCD, COLOR_MELEE[1], COLOR_MELEE[2], COLOR_MELEE[3], COLOR_MELEE[4])
    end
    mainCD:Hide()

    local offCD = CreateFrame("Cooldown", nil, root, "CooldownFrameTemplate")
    offCD:SetAllPoints()
    offCD:EnableMouse(false)
    if type(offCD.SetSwipeTexture) == "function" then
        pcall(offCD.SetSwipeTexture, offCD, MEDIA .. "SwingRingInner.tga")
    end
    if type(offCD.SetDrawSwipe) == "function" then pcall(offCD.SetDrawSwipe, offCD, true) end
    if type(offCD.SetDrawEdge) == "function" then pcall(offCD.SetDrawEdge, offCD, false) end
    if type(offCD.SetDrawBling) == "function" then pcall(offCD.SetDrawBling, offCD, false) end
    if type(offCD.SetReverse) == "function" then pcall(offCD.SetReverse, offCD, true) end
    if type(offCD.SetHideCountdownNumbers) == "function" then pcall(offCD.SetHideCountdownNumbers, offCD, true) end
    if type(offCD.SetSwipeColor) == "function" then
        pcall(offCD.SetSwipeColor, offCD, COLOR_OFFHAND[1], COLOR_OFFHAND[2], COLOR_OFFHAND[3], COLOR_OFFHAND[4])
    end
    offCD:Hide()

    local fx = CreateFrame("Frame", nil, root)
    fx:SetAllPoints()
    fx:EnableMouse(false)
    if type(mainCD.GetFrameLevel) == "function" then
        fx:SetFrameLevel(mainCD:GetFrameLevel() + 2)
    end

    local flash = fx:CreateTexture(nil, "OVERLAY")
    flash:SetAllPoints()
    flash:SetTexture(MEDIA .. "SwingRing.tga")
    flash:SetBlendMode("ADD")
    flash:SetVertexColor(1, 0.92, 0.62, 0.65)
    flash:Hide()

    local sparkSize = math.max(14, math.floor(diameter * 0.17 + 0.5))
    local mainSpark = fx:CreateTexture(nil, "OVERLAY")
    mainSpark:SetSize(sparkSize, sparkSize)
    mainSpark:SetTexture(MEDIA .. "SwingSpark.tga")
    mainSpark:SetBlendMode("ADD")
    mainSpark:SetVertexColor(1, 0.88, 0.45, 1)
    mainSpark:Hide()

    local offSpark = fx:CreateTexture(nil, "OVERLAY")
    offSpark:SetSize(math.max(10, math.floor(sparkSize * 0.72 + 0.5)), math.max(10, math.floor(sparkSize * 0.72 + 0.5)))
    offSpark:SetTexture(MEDIA .. "SwingSpark.tga")
    offSpark:SetBlendMode("ADD")
    offSpark:SetVertexColor(0.55, 0.92, 1.0, 0.95)
    offSpark:Hide()

    local timeText = fx:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    timeText:SetPoint("BOTTOM", root, "BOTTOM", 0, 14)
    timeText:SetShadowColor(0, 0, 0, 1)
    timeText:SetShadowOffset(1, -1)
    timeText:SetText("")

    local w = {
        host = host,
        hud = opts.hud,
        allowInnerBottom = opts.allowInnerBottom ~= false,
        root = root,
        track = track,
        mainCD = mainCD,
        offCD = offCD,
        flash = flash,
        mainSpark = mainSpark,
        offSpark = offSpark,
        timeText = timeText,
        outerRadius = (diameter / 2) * 0.885,
        innerRadius = (diameter / 2) * 0.775,
    }
    applyTimeStyle(w)
    widgets[#widgets + 1] = w
    syncCooldownVisuals()
    return w
end

function TigerHUD.refreshSwingTimerSettings()
    syncCooldownVisuals()
    local now = type(GetTime) == "function" and Safe.call(GetTime) or 0
    if Safe.finite(now) then updateWidgets(now) end
end

function TigerHUD.testSwingTimer()
    if not isEnabled() then
        DB.Set("hud", "swingTimer", true)
    end
    local now = type(GetTime) == "function" and Safe.call(GetTime) or 0
    local mainSpeed, offSpeed = getMeleeSpeeds()
    demoCyclesLeft = 1 -- runs 2 complete clockwise laps out of combat, then stops cleanly
    startMainSwing(mainSpeed or 2.6, "melee", now, false)
    if offSpeed and showOffHandEnabled() then
        startOffSwing(offSpeed, now)
    end
    updateWidgets(now)
    Safe.print(string.format("正在演示攻击计时条（主手 %.2fs%s）。",
        mainSpeed or 2.6, (offSpeed and showOffHandEnabled()) and string.format(" / 副手 %.2fs", offSpeed) or ""))
    return true
end

function TigerHUD.getSwingTimerState()
    return {
        enabled = isEnabled(),
        autoAttacking = autoAttacking,
        autoShooting = autoShooting,
        mainActive = mainState.active,
        mainDuration = mainState.duration,
        mainKind = mainState.kind,
        offActive = offState.active,
        offDuration = offState.duration,
        demoCyclesLeft = demoCyclesLeft,
        attachedCount = #widgets,
    }
end

-- === Event Handling (100% Interface 16001 Safe — ZERO BlizzardOnly CLEU Events) ===

for _, ev in ipairs({
    "PLAYER_ENTER_COMBAT",
    "PLAYER_LEAVE_COMBAT",
    "START_AUTOREPEAT_SPELL",
    "STOP_AUTOREPEAT_SPELL",
    "PLAYER_TARGET_CHANGED",
    "PLAYER_EQUIPMENT_CHANGED",
    "PLAYER_REGEN_DISABLED",
    "PLAYER_REGEN_ENABLED",
    "PLAYER_DEAD",
}) do
    pcall(driver.RegisterEvent, driver, ev)
end
for _, uev in ipairs({
    "UNIT_SPELLCAST_SUCCEEDED",
    "UNIT_SPELLCAST_START",
    "UNIT_SPELLCAST_INTERRUPTED",
    "UNIT_ATTACK_SPEED",
}) do
    if type(driver.RegisterUnitEvent) == "function" then
        pcall(driver.RegisterUnitEvent, driver, uev, "player")
    else
        pcall(driver.RegisterEvent, driver, uev)
    end
end
if type(driver.RegisterUnitEvent) == "function" then
    pcall(driver.RegisterUnitEvent, driver, "UNIT_COMBAT", "target")
else
    pcall(driver.RegisterEvent, driver, "UNIT_COMBAT")
end

driver:SetScript("OnEvent", function(_, event, arg1, arg2, arg3)
    local now = type(GetTime) == "function" and Safe.call(GetTime) or 0
    if event == "PLAYER_ENTER_COMBAT" then
        autoAttacking = true
        -- Only start spinning immediately when ACTUALLY engaged in melee combat;
        -- right-clicking a distant mob 35yd away must NOT spin the ring while idle/running!
        if isEnabled() and not mainState.active and isActivelyAttackingMelee() then
            local mainSpeed, offSpeed = getMeleeSpeeds()
            if mainSpeed then startMainSwing(mainSpeed, "melee", now, false) end
            if offSpeed and showOffHandEnabled() then
                startOffSwing(offSpeed, now)
            end
        end
    elseif event == "PLAYER_LEAVE_COMBAT" then
        autoAttacking = false
        if demoCyclesLeft == 0 and mainState.kind == "melee" then
            clearSwings()
        end
    elseif event == "PLAYER_REGEN_DISABLED" then
        if isEnabled() and not mainState.active and isActivelyAttackingMelee() then
            local mainSpeed, offSpeed = getMeleeSpeeds()
            if mainSpeed then startMainSwing(mainSpeed, "melee", now, false) end
            if offSpeed and showOffHandEnabled() then
                startOffSwing(offSpeed, now)
            end
        end
    elseif event == "START_AUTOREPEAT_SPELL" then
        autoShooting = true
        if isEnabled() and not mainState.active and isActivelyShootingRanged() then
            local rSpeed = getRangedSpeed()
            if rSpeed then startMainSwing(rSpeed, "ranged", now, false) end
        end
    elseif event == "STOP_AUTOREPEAT_SPELL" then
        autoShooting = false
        if demoCyclesLeft == 0 and mainState.kind == "ranged" then
            clearSwings()
        end
    elseif event == "PLAYER_TARGET_CHANGED" then
        if demoCyclesLeft == 0 and not hasAttackableTarget() then
            clearSwings()
        elseif isEnabled() and not mainState.active and isActivelyAttackingMelee() then
            local mainSpeed, offSpeed = getMeleeSpeeds()
            if mainSpeed then startMainSwing(mainSpeed, "melee", now, false) end
            if offSpeed and showOffHandEnabled() then startOffSwing(offSpeed, now) end
        end
    elseif event == "PLAYER_EQUIPMENT_CHANGED" then
        local mainSpeed, offSpeed = getMeleeSpeeds()
        if mainState.active and mainState.kind == "melee" and mainSpeed then
            rescaleTimer(mainState, mainSpeed, now)
        end
        if not offSpeed then
            offState.active = false
        elseif offState.active then
            rescaleTimer(offState, offSpeed, now)
        end
        syncCooldownVisuals()
    elseif event == "UNIT_SPELLCAST_START" then
        if Safe.readable(arg1) and arg1 == "player" then
            local spellID = Safe.readable(arg3) and arg3 or nil
            local name = spellNameOf(spellID)
            if (Safe.validID(spellID) and SLAM_SPELLS[spellID]) or (name and SLAM_NAMES[name]) then
                slamCasting = true
            end
        end
    elseif event == "UNIT_SPELLCAST_INTERRUPTED" then
        if Safe.readable(arg1) and arg1 == "player" then slamCasting = false end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if not isEnabled() or not Safe.readable(arg1) or arg1 ~= "player" then return end
        local spellID = Safe.readable(arg3) and arg3 or nil
        local name = spellNameOf(spellID)
        if (Safe.validID(spellID) and RANGED_SWING_SPELLS[spellID]) or (name and RANGED_SWING_NAMES[name]) then
            if hasAttackableTarget() and now - lastMainEventTime > 0.12 then
                startMainSwing(nil, "ranged", now, true)
            end
        elseif (Safe.validID(spellID) and MELEE_RESET_SPELLS[spellID]) or (name and MELEE_RESET_NAMES[name]) then
            slamCasting = false
            if hasAttackableTarget() and now - lastMainEventTime > 0.12 then
                startMainSwing(nil, "melee", now, true)
            end
        end
    elseif event == "UNIT_ATTACK_SPEED" then
        if Safe.readable(arg1) and arg1 == "player" then
            local mainSpeed, offSpeed = getMeleeSpeeds()
            if mainState.active and mainState.kind == "melee" and mainSpeed then
                rescaleTimer(mainState, mainSpeed, now)
            end
            if offState.active and offSpeed then
                rescaleTimer(offState, offSpeed, now)
            elseif not offSpeed then
                offState.active = false
            end
            syncCooldownVisuals()
        end
    elseif event == "UNIT_COMBAT" then
        -- Phase-sync swing cycle ONLY when actively melee-attacking our hostile target in combat.
        if isEnabled() and isActivelyAttackingMelee() and Safe.readable(arg1) and arg1 == "target"
            and Safe.readable(arg2) and (arg2 == "WOUND" or arg2 == "MISS" or arg2 == "DODGE" or arg2 == "PARRY" or arg2 == "BLOCK") then
            if mainState.active and mainState.duration > 0 then
                local progress = (now - mainState.start) / mainState.duration
                if progress >= 0.72 then
                    startMainSwing(nil, "melee", now, false)
                end
            else
                startMainSwing(nil, "melee", now, false)
            end
        end
    elseif event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_DEAD" then
        autoAttacking = false
        autoShooting = false
        slamCasting = false
        if demoCyclesLeft == 0 or event == "PLAYER_DEAD" then
            clearSwings()
        end
    end
    if mainState.active or offState.active or autoAttacking or autoShooting or demoCyclesLeft > 0 then
        armSwingTicker()
    end
end)

local swingFrameAcc = 0
onSwingUpdate = function(_, dt)
    if #widgets == 0 and #barWidgets == 0 then
        stopSwingTicker()
        return
    end
    if not mainState.active and not offState.active and not autoAttacking and not autoShooting and demoCyclesLeft == 0 then
        for _, w in ipairs(widgets) do Safe.setShown(w.root, false) end
        resetBarWidgets(false)
        stopSwingTicker()
        return
    end
    swingFrameAcc = swingFrameAcc + (dt or 0.033)
    if swingFrameAcc < 0.030 then return end -- ~30 Hz butter-smooth spark motion, 50% fewer layout calls!
    swingFrameAcc = 0
    local now = type(GetTime) == "function" and GetTime() or 0
    if Safe.finite(now) then updateWidgets(now) end
end

local origTestSwing = TigerHUD.testSwingTimer
TigerHUD.testSwingTimer = function(...)
    local res = origTestSwing(...)
    armSwingTicker()
    return res
end

Events.On("SwingTimerRing", "SETTINGS_CHANGED", function(section)
    if section == "hud" then TigerHUD.refreshSwingTimerSettings() end
end)
Events.On("SwingTimerRing", "PROFILE_CHANGED", TigerHUD.refreshSwingTimerSettings)

TigerHUD.Module.Register("hud.swingTimer", {
    domain = "hud",
    title = "圆球边缘环形攻击条",
    isEnabled = isEnabled,
    GetDiagnostics = TigerHUD.getSwingTimerState,
})
