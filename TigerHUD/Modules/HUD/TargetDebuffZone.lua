-- Zone 2 (Right-Top): Spec-Required Target Debuff Tracker.
-- Anchored strictly to the 286px Target Health Bar width above Zone 4, mirror-aligned toward the center orb.
-- Uses Interface 16001 two-layer sandwich architecture:
--   Layer 0: Desaturated missing placeholder + amber-red frame + "补" cue.
--   Layer 1: Blizzard native CustomAuraContainerTemplate (target / HARMFUL / includeSpellIDs = allRanks)
--            so active debuffs show live full-color icon, stack count (e.g. 5x Sunder Armor), and countdown
--            even under combat Secret Values, and immediately reveal "补" the instant the debuff drops.
-- Hides cleanly via SetAlpha(0) (combat-safe, zero taint) whenever there is no attackable living target.
local _, TigerHUD = ...
local Safe = TigerHUD.Safe
local Events = TigerHUD.Events
local ClassInfo = TigerHUD.ClassInfo
local DB = TigerHUD.DB
local TalentSpecs = TigerHUD.TalentSpecs
local LayoutEdit = TigerHUD.LayoutEdit

local MEDIA = TigerHUD.Media.BRONZE_DIR
local MAX_DEBUFFS = 8
local MAX_SIZE = 46
local MIN_SIZE = 30

local containerFrame
local attachedHUD
local unlocked, dragging = false, false
local getDurationFormatter = Safe.getDurationFormatter

local function getSavedPos()
    if type(TigerHUD.getHUDZonePosition) == "function" then
        return TigerHUD.getHUDZonePosition("zone2")
    end
    return nil
end

local function setSavedPos(x, y)
    if type(TigerHUD.setHUDZonePosition) == "function" then
        return TigerHUD.setHUDZonePosition("zone2", x, y)
    end
    return false
end

local function isEnabled()
    return DB.Get("hud", "zone2Enabled", true) == true
end

local function hasHostileTarget()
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

local function targetDebuffPresentFallback(id, name, auraIDs)
    if C_Secrets and type(C_Secrets.ShouldAurasBeSecret) == "function" then
        local restricted = Safe.call(C_Secrets.ShouldAurasBeSecret)
        if restricted == true then return nil end
    elseif Safe.inCombat() then
        return nil
    end
    if not C_UnitAuras then return nil end
    if name and type(C_UnitAuras.GetAuraDataBySpellName) == "function" then
        local ok, aura = pcall(C_UnitAuras.GetAuraDataBySpellName, "target", name, "HARMFUL")
        if ok and Safe.readable(aura) and aura ~= nil then return true, aura end
    end
    if type(C_UnitAuras.GetDebuffDataByIndex) == "function" then
        for i = 1, 40 do
            local ok, aura = pcall(C_UnitAuras.GetDebuffDataByIndex, "target", i)
            if not ok or not Safe.readable(aura) then return nil end
            if aura == nil then break end
            local sid = Safe.field(aura, "spellId")
            local aname = Safe.field(aura, "name")
            if (Safe.validID(sid) and (sid == id or (auraIDs and auraIDs[sid])))
                or (name and type(aname) == "string" and aname == name) then
                return true, aura
            end
        end
    end
    return false, nil
end

local function isNativeFrameVisible(tile)
    local f = tile and tile.nativeFrame
    if not Safe.safeObject(f) then return false end
    if type(f.IsShown) == "function" then
        local shown = Safe.call(f.IsShown, f)
        if Safe.readable(shown) and shown ~= true then return false end
        if not Safe.readable(shown) then return false end
    else
        return false
    end
    if type(f.GetAlpha) == "function" then
        local a = Safe.call(f.GetAlpha, f)
        if Safe.finite(a) and a <= 0.05 then return false end
    end
    return true
end

local function syncMissingLabel(tile, knownActive)
    if not tile or not tile.missingLabel then return end
    if knownActive ~= nil then
        tile.lastKnownActive = knownActive
    elseif Safe.inCombat() then
        tile.lastKnownActive = nil
    end
    local oocActive = (not Safe.inCombat()) and (tile.lastKnownActive == true)
    if not tile.wantMissingCue or knownActive == true or oocActive or (tile.nativeReady and isNativeFrameVisible(tile)) then
        if tile.missingBg then tile.missingBg:Hide() end
        tile.missingLabel:Hide()
    else
        if tile.missingBg then tile.missingBg:Show() end
        tile.missingLabel:Show()
    end
end

local function ensureNativeSlot(tile, id, auraIDs)
    if Safe.inCombat() then return tile.nativeID == id and tile.nativeReady == true end
    local sorted = {}
    for sid in pairs(auraIDs) do sorted[#sorted + 1] = sid end
    table.sort(sorted)
    local signature = table.concat(sorted, ",")

    if tile.nativeReady then
        if tile.nativeID == id and tile.nativeSignature == signature then return true end
        local ok = pcall(tile.nativeContainer.SetAuraSlotCandidateFilters, tile.nativeContainer, "debuffWatch",
            {includeSpellIDs = auraIDs})
        if ok then
            tile.nativeID, tile.nativeSignature = id, signature
            if type(tile.nativeContainer.UpdateAllAuras) == "function" then
                pcall(tile.nativeContainer.UpdateAllAuras, tile.nativeContainer)
            end
            return true
        end
        pcall(tile.nativeContainer.Hide, tile.nativeContainer)
        tile.nativeReady, tile.nativeID = false, nil
        return false
    end

    if tile.nativeAttempted then return false end
    tile.nativeAttempted = true
    if C_AddOns and type(C_AddOns.IsAddOnLoaded) == "function"
        and type(C_AddOns.LoadAddOn) == "function"
        and Safe.call(C_AddOns.IsAddOnLoaded, "Blizzard_AuraContainer") ~= true then
        pcall(C_AddOns.LoadAddOn, "Blizzard_AuraContainer")
    end

    local container
    local ok = pcall(function()
        local host = CreateFrame("Frame", nil, tile, "DisableUntrustedLayoutScriptsTemplate")
        host:SetAllPoints(tile)
        host:EnableMouse(false)
        if type(tile.GetFrameLevel) == "function" then
            host:SetFrameLevel(tile:GetFrameLevel() + 2)
        end
        container = CreateFrame("AuraContainer", nil, host, "CustomAuraContainerTemplate")
        container:SetPoint("TOPLEFT", host, "TOPLEFT")
        assert(type(container.AddAuraSlot) == "function" and type(container.SetAuraSlotCandidateFilters) == "function")
        local button = container:AddAuraSlot("debuffWatch", "HARMFUL", {
            candidateFilters = {includeSpellIDs = auraIDs},
            initializeFrame = function(frame)
                frame:SetAllPoints(host)
                pcall(frame.EnableMouse, frame, true)
                if type(frame.SetMouseClickEnabled) == "function" then pcall(frame.SetMouseClickEnabled, frame, false) end
                if type(frame.EnableMouseMotion) == "function" then pcall(frame.EnableMouseMotion, frame, true) end
                if type(frame.SetHideTooltipInCombat) == "function" then pcall(frame.SetHideTooltipInCombat, frame, false) end
                local bg = frame:CreateTexture(nil, "BACKGROUND")
                bg:SetAllPoints()
                bg:SetColorTexture(0.06, 0.05, 0.04, 1)
                local flatBorder = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
                flatBorder:SetAllPoints()
                flatBorder:SetColorTexture(0.02, 0.02, 0.02, 0.96)
                flatBorder:Hide()
                local flatInner = frame:CreateTexture(nil, "BACKGROUND", nil, 2)
                flatInner:SetPoint("TOPLEFT", 1, -1); flatInner:SetPoint("BOTTOMRIGHT", -1, 1)
                flatInner:SetColorTexture(0.75, 0.62, 0.34, 0.85)
                flatInner:Hide()
                local image = frame:CreateTexture(nil, "ARTWORK")
                image:SetPoint("TOPLEFT", 2, -2); image:SetPoint("BOTTOMRIGHT", -2, 2)
                image:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                frame:SetIcon(image)
                local border = frame:CreateTexture(nil, "OVERLAY")
                border:SetAllPoints()
                border:SetTexture(MEDIA .. "SlotFrame.tga")
                border:SetVertexColor(0.95, 0.84, 0.56, 1)
                tile.nativeBorder, tile.nativeFlatBorder, tile.nativeFlatInner = border, flatBorder, flatInner
                local cooldown = CreateFrame("Cooldown", nil, frame, "CooldownFrameTemplate")
                cooldown:SetAllPoints(image); cooldown:EnableMouse(false)
                if type(cooldown.SetDrawSwipe) == "function" then cooldown:SetDrawSwipe(false) end
                if type(cooldown.SetDrawEdge) == "function" then cooldown:SetDrawEdge(false) end
                if type(cooldown.SetHideCountdownNumbers) == "function" then cooldown:SetHideCountdownNumbers(true) end
                frame:SetDurationCooldown(cooldown)
                -- Opaque header cap (FrameLevel > tile) physically occludes Layer 0's top "补" cue
                -- whenever Blizzard's AuraContainer shows this active target debuff (100% Secret-Value proof!).
                local headerBg = frame:CreateTexture(nil, "BACKGROUND")
                headerBg:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", -1, 0)
                headerBg:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", 1, 0)
                headerBg:SetHeight(18)
                headerBg:SetColorTexture(0.07, 0.06, 0.05, 1.0)
                local headerTop = frame:CreateTexture(nil, "BORDER")
                headerTop:SetPoint("TOPLEFT", headerBg, "TOPLEFT", 0, 0)
                headerTop:SetPoint("TOPRIGHT", headerBg, "TOPRIGHT", 0, 0)
                headerTop:SetHeight(1)
                headerTop:SetColorTexture(0.95, 0.80, 0.42, 0.90)
                local formatter = getDurationFormatter()
                if formatter and type(frame.SetDurationText) == "function" then
                    local duration = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                    duration:SetPoint("CENTER", headerBg, "CENTER", 0, 0)
                    duration:SetShadowColor(0, 0, 0, 1); duration:SetShadowOffset(1, -1)
                    if not pcall(frame.SetDurationText, frame, duration, {textFormatter = formatter}) then
                        duration:Hide()
                    end
                end
                local count = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
                count:SetPoint("BOTTOMRIGHT", -2, 2)
                count:SetTextColor(1, 0.95, 0.72)
                count:SetShadowColor(0, 0, 0, 1); count:SetShadowOffset(1, -1)
                frame:SetApplicationCount(count, nil)
                tile.nativeFrame = frame
                tile.nativeHeaderBg = headerBg
                if type(frame.HookScript) == "function" then
                    pcall(frame.HookScript, frame, "OnShow", function()
                        if tile.missingBg then tile.missingBg:Hide() end
                        if tile.missingLabel then tile.missingLabel:Hide() end
                    end)
                    pcall(frame.HookScript, frame, "OnHide", function()
                        if tile.wantMissingCue then
                            if tile.missingBg then tile.missingBg:Show() end
                            if tile.missingLabel then tile.missingLabel:Show() end
                        end
                    end)
                end
            end,
        })
        assert(button)
        container:SetUnit("target")
        container:SetEnabled(true)
        tile.nativeHost, tile.nativeContainer = host, container
    end)
    if not ok then
        if container then pcall(container.Hide, container) end
        return false
    end
    tile.nativeReady, tile.nativeID, tile.nativeSignature = true, id, signature
    return true
end

local function clearFallbackTime(tile)
    tile:SetScript("OnUpdate", nil)
    tile.expirationTime = nil
    tile.time:SetText("")
end

local function showFallbackTime(tile, aura)
    clearFallbackTime(tile)
    local duration, expires = Safe.field(aura, "duration"), Safe.field(aura, "expirationTime")
    if not Safe.finite(duration) or duration <= 0 or not Safe.finite(expires) or expires <= 0
        or type(GetTime) ~= "function" then return end
    tile.expirationTime = expires
    local elapsed = 1
    local function update(self, delta)
        elapsed = elapsed + delta
        if elapsed < 0.2 then return end
        elapsed = 0
        local now = Safe.call(GetTime)
        if not Safe.finite(now) then self.time:SetText(""); return end
        local rem = self.expirationTime - now
        if rem > 300 or rem <= 0 then self.time:SetText("")
        elseif rem >= 60 then
            local s = math.ceil(rem)
            self.time:SetText(string.format("%d:%02d", math.floor(s / 60), s % 60))
        else
            self.time:SetText(tostring(math.ceil(rem)))
        end
    end
    tile:SetScript("OnUpdate", update)
    update(tile, 0)
end

local function getConfiguredDebuffIDs()
    if type(TigerHUD.getHUDZones) == "function" then
        local info = Safe.call(TigerHUD.getHUDZones)
        if Safe.tableOK(info) and Safe.tableOK(info.zones) and Safe.tableOK(info.zones.zone2) then
            return info.zones.zone2
        end
    end
    return {}
end

local function applyDebuffTileSkin(tile, styleOrFlat)
    if not tile then return end
    local style = type(styleOrFlat) == "table" and styleOrFlat or nil
    local flatSkin = style and (style.flat == true) or (styleOrFlat == true)
    tile.flatSkin = flatSkin
    tile.buttonStyleID = style and style.id or nil
    local frameTex = (style and style.frame) or (MEDIA .. "SlotFrame.tga")
    if tile.flatBorder and tile.flatInner then
        tile.flatBorder:SetShown(flatSkin)
        tile.flatInner:SetShown(flatSkin)
    end
    if tile.border then
        tile.border:SetTexture(frameTex)
        tile.border:SetShown(not flatSkin)
    end
    if tile.nativeBorder and tile.nativeFlatBorder and tile.nativeFlatInner then
        tile.nativeBorder:SetTexture(frameTex)
        if style and style.id ~= "bronze" then
            tile.nativeBorder:SetVertexColor(1, 1, 1, 1)
        end
        tile.nativeBorder:SetShown(not flatSkin)
        tile.nativeFlatBorder:SetShown(flatSkin)
        tile.nativeFlatInner:SetShown(flatSkin)
    end
end

local function setDebuffTileAccent(tile, r, g, b, a)
    if tile.border then tile.border:SetVertexColor(r, g, b, a or 1) end
    if tile.flatInner then tile.flatInner:SetColorTexture(r, g, b, a or 0.9) end
end

local function refreshVisibilityOnly()
    if not containerFrame then return end
    local enabled = isEnabled()
    local hudShown = attachedHUD and attachedHUD:IsShown()
    local editVisible = unlocked and enabled and hudShown
        and ((containerFrame.activeCount or 0) > 0 or getSavedPos() ~= nil)
    local show = editVisible or (enabled and hudShown
        and hasHostileTarget() and (containerFrame.activeCount or 0) > 0)
    -- Child of attachedHUD: inherits HUD's alpha & scale 1:1 (avoid alpha^2 / scale^2 multiplication).
    containerFrame:SetAlpha(show and 1 or 0)
    if containerFrame.handle then
        containerFrame.handle:SetShown(editVisible)
    end
    if show then
        for i = 1, containerFrame.activeCount do
            local tile = containerFrame.tiles[i]
            if tile and tile.nativeContainer and type(tile.nativeContainer.UpdateAllAuras) == "function" then
                pcall(tile.nativeContainer.UpdateAllAuras, tile.nativeContainer)
            end
            syncMissingLabel(tile)
        end
    end
end

function TigerHUD.refreshTargetDebuffZone()
    if not containerFrame or not attachedHUD then return end
    local enabled = isEnabled()
    local ids = enabled and getConfiguredDebuffIDs() or {}
    local filterLearned = DB.Get("hud", "zoneAutoFilterLearned", true) == true
    local idx = TalentSpecs and TalentSpecs.BuildSpellIndex()
    local hasBook = idx and (next(idx.byID) ~= nil or next(idx.byName) ~= nil)

    local activeList = {}
    for _, id in ipairs(ids) do
        if Safe.validID(id) and #activeList < MAX_DEBUFFS then
            if not filterLearned or not hasBook or not TalentSpecs or TalentSpecs.IsSpellIDLearned(id, idx) then
                activeList[#activeList + 1] = id
            end
        end
    end

    containerFrame.activeCount = #activeList

    -- Reposition and resize tiles OOC using dual-mode HUD dock spec
    if not Safe.inCombat() then
        local spec
        if type(TigerHUD.getHUDAuraDockSpec) == "function" then
            spec = TigerHUD.getHUDAuraDockSpec("right")
        end
        if type(spec) ~= "table" then
            local isShaman = Safe.playerClass() == "SHAMAN"
            spec = {width = TalentSpecs.ZONE_WIDTH, x = isShaman and 449 or 419, y = 1, maxSize = MAX_SIZE, minSize = MIN_SIZE}
        end
        local align = DB.Get("hud", "zoneAlign", "towardCenter")
        local size, gap, positions = TalentSpecs.ComputeZoneLayout(
            #activeList, spec.maxSize, spec.minSize, align, "right", 0, spec.width)
        local pos = getSavedPos()

        containerFrame:ClearAllPoints()
        -- Parented to attachedHUD: keep local scale at 1 so HUD scale is never squared.
        containerFrame:SetScale(1)
        local finalBoxW
        if pos then
            local effGap = gap or 4
            local count = #activeList
            local boxW = (count > 0) and (count * size + (count - 1) * effGap) or spec.width
            local boxH = (count > 0) and size or spec.maxSize
            finalBoxW = math.max(40, boxW)
            containerFrame:SetSize(finalBoxW, math.max(24, boxH))
            containerFrame:SetPoint("CENTER", attachedHUD, "CENTER", pos.x, pos.y)
            positions = {}
            for i = 1, count do
                positions[i] = (i - 1) * (size + effGap)
            end
        elseif #activeList > 0 then
            local minX, maxX = positions[1], positions[1] + size
            for i = 2, #activeList do
                local px = positions[i]
                if px < minX then minX = px end
                if px + size > maxX then maxX = px + size end
            end
            finalBoxW = math.max(40, maxX - minX)
            containerFrame:SetSize(finalBoxW, math.max(24, size))
            containerFrame:SetPoint("BOTTOMLEFT", attachedHUD, "TOPLEFT", spec.x + minX, spec.y)
            for i = 1, #activeList do
                positions[i] = positions[i] - minX
            end
        else
            finalBoxW = spec.width
            containerFrame:SetSize(spec.width, spec.maxSize)
            containerFrame:SetPoint("BOTTOMLEFT", attachedHUD, "TOPLEFT", spec.x, spec.y)
        end
        if containerFrame.handle then
            containerFrame.handle:SetWidth(math.max(finalBoxW or 88, 88))
        end
        local tileStyle = spec.buttonStyle or (spec.flatSkin == true)

        for i = 1, MAX_DEBUFFS do
            local tile = containerFrame.tiles[i]
            local id = activeList[i]
            if id then
                tile:SetSize(size, size)
                tile:ClearAllPoints()
                tile:SetPoint("BOTTOMLEFT", containerFrame, "BOTTOMLEFT", positions[i], 0)
                local name, icon = ClassInfo.spellInfo(id)
                local auraIDs = TalentSpecs.GetAllAuraIDs(id, name, idx)
                tile.spellID = id
                tile.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
                local native = ensureNativeSlot(tile, id, auraIDs)
                applyDebuffTileSkin(tile, tileStyle)
                if native then
                    tile.nativeHost:Show()
                    clearFallbackTime(tile)
                    tile.icon:SetDesaturated(true)
                    tile.icon:SetAlpha(0.78)
                    setDebuffTileAccent(tile, 0.95, 0.34, 0.22, 0.92)
                    tile.status:SetText("")
                    tile.wantMissingCue = true
                    tile.missingLabel:SetText("补")
                    tile.missingLabel:SetTextColor(1, 0.38, 0.24)
                    local knownAct = hasHostileTarget() and (targetDebuffPresentFallback(id, name, auraIDs) == true) or false
                    syncMissingLabel(tile, knownAct)
                else
                    if tile.nativeHost then tile.nativeHost:Hide() end
                end
                tile:Show()
            else
                clearFallbackTime(tile)
                if tile.nativeHost then tile.nativeHost:Hide() end
                tile.wantMissingCue = false
                if tile.missingBg then tile.missingBg:Hide() end
                if tile.missingLabel then tile.missingLabel:SetText(""); tile.missingLabel:Hide() end
                tile.spellID = nil
                tile:Hide()
            end
        end
    end

    -- Fallback state refresh for tiles without native AuraContainer (or OOC / unit tests)
    local hostile = hasHostileTarget()
    for i = 1, #activeList do
        local tile = containerFrame.tiles[i]
        local id = activeList[i]
        if tile and not tile.nativeReady and id then
            local name = select(1, ClassInfo.spellInfo(id))
            local auraIDs = TalentSpecs.GetAllAuraIDs(id, name, idx)
            local state, aura
            if hostile then
                state, aura = targetDebuffPresentFallback(id, name, auraIDs)
            end
            clearFallbackTime(tile)
            if state == true then
                tile.icon:SetDesaturated(false)
                tile.icon:SetAlpha(1)
                if tile.buttonStyleID and tile.buttonStyleID ~= "bronze" and not tile.flatSkin then
                    setDebuffTileAccent(tile, 1, 1, 1, 1)
                else
                    setDebuffTileAccent(tile, 0.95, 0.84, 0.56, 1)
                end
                local stacks = Safe.field(aura, "applications")
                tile.status:SetText(Safe.finite(stacks) and stacks >= 1 and tostring(stacks) or "")
                tile.status:SetTextColor(1, 0.95, 0.72)
                tile.wantMissingCue = false
                tile.missingLabel:SetText("")
                syncMissingLabel(tile, true)
                showFallbackTime(tile, aura)
            else
                tile.icon:SetDesaturated(true)
                tile.icon:SetAlpha(0.78)
                setDebuffTileAccent(tile, 0.95, 0.34, 0.22, 0.92)
                tile.status:SetText("")
                tile.wantMissingCue = true
                tile.missingLabel:SetText("补")
                tile.missingLabel:SetTextColor(1, 0.38, 0.24)
                syncMissingLabel(tile, false)
            end
        end
    end

    refreshVisibilityOnly()
end

local function finishZone2Drag()
    if not containerFrame or not attachedHUD then dragging = false; return end
    pcall(containerFrame.StopMovingOrSizing, containerFrame)
    dragging = false
    local x, y = Safe.call2(containerFrame.GetCenter, containerFrame)
    local hx, hy = Safe.call2(attachedHUD.GetCenter, attachedHUD)
    if Safe.finite(x) and Safe.finite(y) and Safe.finite(hx) and Safe.finite(hy) then
        setSavedPos(math.floor((x - hx) + 0.5), math.floor((y - hy) + 0.5))
        TigerHUD.refreshTargetDebuffZone()
    end
end

function TigerHUD.setTargetDebuffZoneUnlocked(value)
    if Safe.inCombat() then return false, "战斗中无法移动目标减益" end
    if type(value) ~= "boolean" then return false, "设置无效" end
    if not value and dragging then finishZone2Drag() end
    unlocked = value
    refreshVisibilityOnly()
    return true
end

function TigerHUD.resetTargetDebuffZonePosition()
    if Safe.inCombat() then return false, "战斗中无法复位目标减益" end
    setSavedPos(nil, nil)
    TigerHUD.refreshTargetDebuffZone()
    return true
end

function TigerHUD.attachTargetDebuffZone(hud)
    if not hud then return false end
    attachedHUD = hud
    if containerFrame then
        TigerHUD.refreshTargetDebuffZone()
        return true
    end

    local f = CreateFrame("Frame", "TigerHUDTargetDebuffZone", hud)
    f:SetSize(TalentSpecs.ZONE_WIDTH, MAX_SIZE)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(false)
    if type(hud.GetFrameLevel) == "function" then
        f:SetFrameLevel(hud:GetFrameLevel() + 4)
    end
    f:SetAlpha(0)
    f.tiles = {}
    f.activeCount = 0

    local handle = CreateFrame("Frame", nil, f)
    handle:SetPoint("BOTTOM", f, "TOP", 0, 2)
    handle:SetSize(88, 18)
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    if type(f.GetFrameLevel) == "function" then
        handle:SetFrameLevel(f:GetFrameLevel() + 10)
    end
    local hbg = handle:CreateTexture(nil, "BACKGROUND")
    hbg:SetAllPoints()
    hbg:SetColorTexture(0.14, 0.10, 0.06, 0.90)
    local hborder = handle:CreateTexture(nil, "BORDER")
    hborder:SetPoint("TOPLEFT", 0, 0); hborder:SetPoint("TOPRIGHT", 0, 0); hborder:SetHeight(1)
    hborder:SetColorTexture(0.95, 0.78, 0.34, 0.85)
    local hlabel = handle:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hlabel:SetAllPoints()
    hlabel:SetJustifyH("CENTER")
    if type(hlabel.SetWordWrap) == "function" then hlabel:SetWordWrap(false) end
    hlabel:SetText("目标减益")
    hlabel:SetTextColor(1, 0.88, 0.56)
    handle:SetScript("OnDragStart", function()
        if not Safe.inCombat() and unlocked then
            f:StartMoving()
            dragging = true
        end
    end)
    handle:SetScript("OnDragStop", function()
        if dragging then finishZone2Drag() end
    end)
    handle:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" and unlocked and not Safe.inCombat() then
            TigerHUD.resetTargetDebuffZonePosition()
        end
    end)
    handle:SetScript("OnEnter", Safe.wrapScript("TargetDebuffZone.HandleEnter", function(self)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("目标减益", 1.0, 0.84, 0.32)
            GameTooltip:AddLine("左键拖动：独立移动该技能组", 0.92, 0.90, 0.84)
            GameTooltip:AddLine("右键点击：复位回默认位置", 0.74, 0.70, 0.62)
            GameTooltip:Show()
        end
    end))
    handle:SetScript("OnLeave", function(self) Safe.hideTooltipIfOwned(self) end)
    handle:Hide()
    f.handle = handle

    for i = 1, MAX_DEBUFFS do
        local tile = CreateFrame("Frame", nil, f)
        tile:SetSize(MAX_SIZE, MAX_SIZE)
        tile:EnableMouse(true)
        if type(tile.SetMouseClickEnabled) == "function" then tile:SetMouseClickEnabled(false) end
        tile:SetScript("OnEnter", Safe.wrapScript("TargetDebuffZone.TileEnter", function(self)
            if not self.spellID or f:GetAlpha() <= 0 then return end
            Safe.setSpellTooltip(self, self.spellID, "ANCHOR_TOP")
        end))
        tile:SetScript("OnLeave", function(self)
            Safe.hideTooltipIfOwned(self)
        end)
        local bg = tile:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.08, 0.06, 0.05, 0.85)
        local flatBorder = tile:CreateTexture(nil, "BACKGROUND", nil, 1)
        flatBorder:SetAllPoints()
        flatBorder:SetColorTexture(0.02, 0.02, 0.02, 0.96)
        flatBorder:Hide()
        local flatInner = tile:CreateTexture(nil, "BACKGROUND", nil, 2)
        flatInner:SetPoint("TOPLEFT", 1, -1); flatInner:SetPoint("BOTTOMRIGHT", -1, 1)
        flatInner:SetColorTexture(0.95, 0.34, 0.22, 0.92)
        flatInner:Hide()
        local icon = tile:CreateTexture(nil, "ARTWORK")
        icon:SetPoint("TOPLEFT", 2, -2); icon:SetPoint("BOTTOMRIGHT", -2, 2)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        local border = tile:CreateTexture(nil, "OVERLAY")
        border:SetAllPoints()
        border:SetTexture(MEDIA .. "SlotFrame.tga")
        local status = tile:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        status:SetPoint("BOTTOMRIGHT", -2, 2)
        status:SetShadowColor(0, 0, 0, 1); status:SetShadowOffset(1, -1)
        local missingBg = tile:CreateTexture(nil, "BACKGROUND")
        missingBg:SetPoint("BOTTOMLEFT", tile, "TOPLEFT", 0, 1)
        missingBg:SetPoint("BOTTOMRIGHT", tile, "TOPRIGHT", 0, 1)
        missingBg:SetHeight(16)
        missingBg:SetColorTexture(0.14, 0.05, 0.04, 0.90)
        missingBg:Hide()
        local missingLabel = tile:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        missingLabel:SetPoint("CENTER", missingBg, "CENTER", 0, 0)
        missingLabel:SetShadowColor(0, 0, 0, 1); missingLabel:SetShadowOffset(1, -1)
        missingLabel:Hide()
        local time = tile:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        time:SetPoint("BOTTOM", tile, "TOP", 0, 2)
        time:SetShadowColor(0, 0, 0, 1); time:SetShadowOffset(1, -1)
        tile.icon, tile.border, tile.flatBorder, tile.flatInner = icon, border, flatBorder, flatInner
        tile.status, tile.missingBg, tile.missingLabel, tile.time = status, missingBg, missingLabel, time
        tile:Hide()
        f.tiles[i] = tile
    end

    containerFrame = f
    hud.zone2 = f
    if type(hud.HookScript) == "function" then
        pcall(hud.HookScript, hud, "OnShow", refreshVisibilityOnly)
        pcall(hud.HookScript, hud, "OnHide", refreshVisibilityOnly)
    end
    TigerHUD.refreshTargetDebuffZone()
    return true
end

function TigerHUD.getTargetDebuffZoneFrame()
    return containerFrame
end

local function syncAllMissingLabels()
    if not containerFrame or not containerFrame.tiles then return end
    local n = containerFrame.activeCount or 0
    for i = 1, n do syncMissingLabel(containerFrame.tiles[i]) end
end

local function onEvent(event, unit)
    if not containerFrame then return end
    if event == "PLAYER_REGEN_DISABLED" then
        if dragging then pcall(finishZone2Drag) end
        if unlocked then
            unlocked = false
            refreshVisibilityOnly()
        end
        return
    end
    if event == "PLAYER_TARGET_CHANGED" or event == "UNIT_FACTION" or event == "UNIT_FLAGS" then
        refreshVisibilityOnly()
        if not Safe.inCombat() then TigerHUD.refreshTargetDebuffZone() end
        syncAllMissingLabels()
    elseif event == "UNIT_AURA" then
        if Safe.readable(unit) and unit == "target" then
            if not Safe.inCombat() then
                TigerHUD.refreshTargetDebuffZone()
            else
                refreshVisibilityOnly()
            end
            syncAllMissingLabels()
        end
    elseif event == "PLAYER_REGEN_ENABLED" or event == "SPELLS_CHANGED"
        or event == "PLAYER_ENTERING_WORLD" or event == "TRAIT_CONFIG_UPDATED"
        or event == "ACTIVE_COMBAT_CONFIG_CHANGED" or event == "PLAYER_TALENT_UPDATE" then
        if not Safe.inCombat() then TigerHUD.refreshTargetDebuffZone() end
    end
end

for _, ev in ipairs({
    "PLAYER_TARGET_CHANGED", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "SPELLS_CHANGED",
    "TRAIT_CONFIG_UPDATED", "ACTIVE_COMBAT_CONFIG_CHANGED", "PLAYER_TALENT_UPDATE",
}) do
    Events.RegisterEvent("TargetDebuffZone", ev, onEvent)
end
for _, uev in ipairs({"UNIT_AURA", "UNIT_FACTION", "UNIT_FLAGS"}) do
    Events.RegisterUnitEvent("TargetDebuffZone", uev, "target", onEvent)
end

Events.On("TargetDebuffZone", "SETTINGS_CHANGED", function(section)
    if section == "hud" then
        Events.RunOutOfCombat("TargetDebuffZone.Settings", TigerHUD.refreshTargetDebuffZone)
    end
end)
Events.On("TargetDebuffZone", "PROFILE_CHANGED", function()
    Events.RunOutOfCombat("TargetDebuffZone.Profile", TigerHUD.refreshTargetDebuffZone)
end)

if LayoutEdit and type(LayoutEdit.Register) == "function" then
    LayoutEdit.Register("targetDebuffZone", {
        title = "目标减益栏",
        isEnabled = function()
            local mode = DB and DB.GetHUDMode() or "fullBronze"
            if mode == "rotationOnly" or mode == "off" then return false end
            return isEnabled()
        end,
        isUnlocked = function() return unlocked end,
        setUnlocked = TigerHUD.setTargetDebuffZoneUnlocked,
        reset = TigerHUD.resetTargetDebuffZonePosition,
    })
end

TigerHUD.Module.Register("hud.targetDebuffs", {
    domain = "hud",
    title = "目标减益监控",
    isEnabled = isEnabled,
})


function TigerHUD.syncTargetDebuffVisuals()
    if not containerFrame then return end
    if not Safe.inCombat() then containerFrame:SetScale(1) end
    refreshVisibilityOnly()
end
