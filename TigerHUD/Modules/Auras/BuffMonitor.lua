-- Universal personal buff & proc monitor (Zone 1 when docked to Bronze Combat HUD).
-- Preserves conservative Forever (Interface 16001) secret-value checks and native AuraContainer combat rendering.
-- Supports both persistent "maintain" buffs (desaturated + "补" cue when missing, live overlay when active)
-- and "proc" buffs (invisible when inactive, pop up bright gold when triggered!).
local _, toolbox = ...
local Safe = toolbox.Safe
local Events = toolbox.Events
local ClassInfo = toolbox.ClassInfo
local DB = toolbox.DB
local LayoutEdit = toolbox.LayoutEdit

local MEDIA = toolbox.Media.BRONZE_DIR
local MAX_WATCH = 8
local DOCKED_MAX_SIZE = 46
local DOCKED_MIN_SIZE = 30
local STANDALONE_SIZE = 42

local monitor
local attachedHUD
local unlocked = false
local dragging = false
local observedAuraIDs = {}
local getDurationFormatter = Safe.getDurationFormatter

local function characterKey()
    local guid = Safe.playerGUID()
    if not guid then return nil, "角色数据暂不可用" end
    return guid
end

local function watchData(create)
    local guid, err = characterKey()
    if not guid then return nil, err end
    local db = DB.GetAccount()
    if type(db) ~= "table" then return nil, "角色数据暂不可用" end
    if type(db.buffWatch) ~= "table" then db.buffWatch = {version = 2, characters = {}} end
    local root = db.buffWatch
    if root == nil and not create then return {} end
    if type(root) ~= "table" or root.version ~= 2 or type(root.characters) ~= "table" then
        return nil, "增益监控数据不可用"
    end
    local list = root.characters[guid]
    if list == nil and not create then return {} end
    if list == nil then
        list = {enabled = true, displayMode = "always", kinds = {}}
        root.characters[guid] = list
    end
    if type(list) ~= "table" or #list > MAX_WATCH then return nil, "增益监控数据不可用" end
    for i = 1, #list do
        if not Safe.validID(list[i]) then return nil, "增益监控数据不可用" end
    end
    if list.kinds ~= nil and type(list.kinds) ~= "table" then list.kinds = {} end
    return list
end

local function kindOf(list, id)
    if type(list) == "table" and type(list.kinds) == "table" and list.kinds[id] == "proc" then
        return "proc"
    end
    return "maintain"
end

local function isDetachedStandalone(list)
    return type(list) == "table" and Safe.finite(list.x) and Safe.finite(list.y)
end

local function isDockedToBronze(list)
    if isDetachedStandalone(list) then
        return false
    end
    return attachedHUD ~= nil and attachedHUD.player ~= nil and attachedHUD:IsShown() == true
end

local function generalAurasRestricted()
    if C_Secrets and type(C_Secrets.ShouldAurasBeSecret) == "function" then
        local restricted = Safe.call(C_Secrets.ShouldAurasBeSecret)
        if type(restricted) == "boolean" then return restricted end
        return nil
    end
    if type(InCombatLockdown) ~= "function" then return true end
    local ok, inCombat = pcall(InCombatLockdown)
    if not ok or not Safe.readable(inCombat) then return true end
    return inCombat ~= false and inCombat ~= nil
end

local function canQueryAura(identifier, generalRestricted)
    if C_Secrets and type(C_Secrets.ShouldSpellAuraBeSecret) == "function" then
        local restricted = Safe.call(C_Secrets.ShouldSpellAuraBeSecret, identifier)
        return type(restricted) == "boolean" and not restricted
    end
    return generalRestricted == false
end

-- true = present, false = definitely absent, nil = unavailable/unknown.
local function auraPresent(id, name)
    local generalRestricted = generalAurasRestricted()
    if not canQueryAura(id, generalRestricted) then return nil end
    if not C_UnitAuras or type(C_UnitAuras.GetPlayerAuraBySpellID) ~= "function" then return nil end
    local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, id)
    if not ok or not Safe.readable(aura) then return nil end
    if aura ~= nil then return true, aura end
    if not name or not canQueryAura(name, generalRestricted)
        or type(C_UnitAuras.GetAuraDataBySpellName) ~= "function" then return nil end
    local namedOK, named = pcall(C_UnitAuras.GetAuraDataBySpellName, "player", name, "HELPFUL")
    if not namedOK or not Safe.readable(named) then return nil end
    if named ~= nil then return true, named end
    if generalRestricted ~= false then
        if generalRestricted ~= true or type(UnitIsVisible) ~= "function" then return nil end
        local visible = Safe.call(UnitIsVisible, "player")
        if visible ~= true then return nil end
    end
    return false
end

-- Retain observed aura IDs outside combat, merge canonical rank families, and include all learned ranks.
local function candidateIDs(id, name, aura)
    local ids = {[id] = true}
    if toolbox.TalentSpecs and type(toolbox.TalentSpecs.GetAllAuraIDs) == "function" then
        local fam = toolbox.TalentSpecs.GetAllAuraIDs(id, name)
        for sid in pairs(fam) do ids[sid] = true end
    end
    local observed = observedAuraIDs[id] or {}
    local auraID = Safe.field(aura, "spellId")
    if Safe.validID(auraID) then observed[auraID] = true end
    observedAuraIDs[id] = observed
    for value in pairs(observed) do ids[value] = true end
    local book = C_SpellBook
    local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player
    local spellType = Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.Spell
    if name and type(book) == "table" and bank ~= nil and spellType ~= nil then
        local count = Safe.call(book.GetNumSpellBookSkillLines)
        if Safe.finite(count) and count >= 0 and count <= 200 then
            for lineIndex = 1, count do
                local line = Safe.call(book.GetSpellBookSkillLineInfo, lineIndex)
                local offset, amount = Safe.field(line, "itemIndexOffset"), Safe.field(line, "numSpellBookItems")
                if Safe.finite(offset) and offset >= 0 and Safe.finite(amount) and amount >= 0 and amount <= 1000 then
                    for index = offset + 1, offset + amount do
                        local item = Safe.call(book.GetSpellBookItemInfo, index, bank)
                        local itemID = Safe.field(item, "spellID")
                        if Safe.field(item, "name") == name and Safe.field(item, "itemType") == spellType
                            and Safe.field(item, "isOffSpec") == false and Safe.validID(itemID) then
                            ids[itemID] = true
                        end
                    end
                end
            end
        end
    end
    return ids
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

local function nativeSlot(tile, id, name, aura, kind)
    if Safe.inCombat() then return tile.nativeID == id and tile.nativeReady == true end
    local ids = candidateIDs(id, name, aura)
    local sorted = {}
    for value in pairs(ids) do sorted[#sorted + 1] = value end
    table.sort(sorted)
    local signature = (kind or "maintain") .. ":" .. table.concat(sorted, ",")
    if tile.nativeReady then
        if tile.nativeID == id and tile.nativeSignature == signature then return true end
        local ok = pcall(tile.nativeContainer.SetAuraSlotCandidateFilters, tile.nativeContainer, "watch",
            {includeSpellIDs = ids})
        if ok then
            tile.nativeID, tile.nativeSignature = id, signature
            if tile.nativeBorder then
                if kind == "proc" then
                    tile.nativeBorder:SetVertexColor(1, 0.86, 0.30, 1)
                else
                    tile.nativeBorder:SetVertexColor(0.95, 0.88, 0.72, 1)
                end
            end
            if tile.nativeFlatInner then
                if kind == "proc" then
                    tile.nativeFlatInner:SetColorTexture(1, 0.86, 0.30, 0.95)
                else
                    tile.nativeFlatInner:SetColorTexture(0.75, 0.62, 0.34, 0.85)
                end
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
        local button = container:AddAuraSlot("watch", "HELPFUL", {
            candidateFilters = {includeSpellIDs = ids},
            initializeFrame = function(frame)
                frame:SetAllPoints(host)
                frame:EnableMouse(true)
                if type(frame.SetMouseClickEnabled) == "function" then frame:SetMouseClickEnabled(false) end
                if type(frame.EnableMouseMotion) == "function" then frame:EnableMouseMotion(true) end
                if type(frame.SetHideTooltipInCombat) == "function" then frame:SetHideTooltipInCombat(false) end
                -- Opaque well completely covers Layer 0 desaturated "补" placeholder when active.
                local bg = frame:CreateTexture(nil, "BACKGROUND")
                bg:SetAllPoints()
                bg:SetColorTexture(0.06, 0.05, 0.04, 1)
                local flatBorder = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
                flatBorder:SetAllPoints()
                flatBorder:SetColorTexture(0.02, 0.02, 0.02, 0.96)
                flatBorder:Hide()
                local flatInner = frame:CreateTexture(nil, "BACKGROUND", nil, 2)
                flatInner:SetPoint("TOPLEFT", 1, -1); flatInner:SetPoint("BOTTOMRIGHT", -1, 1)
                if kind == "proc" then
                    flatInner:SetColorTexture(1, 0.86, 0.30, 0.95)
                else
                    flatInner:SetColorTexture(0.75, 0.62, 0.34, 0.85)
                end
                flatInner:Hide()
                local image = frame:CreateTexture(nil, "ARTWORK")
                image:SetPoint("TOPLEFT", 2, -2); image:SetPoint("BOTTOMRIGHT", -2, 2)
                image:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                frame:SetIcon(image)
                local border = frame:CreateTexture(nil, "OVERLAY")
                border:SetAllPoints()
                border:SetTexture(MEDIA .. "SlotFrame.tga")
                if kind == "proc" then
                    border:SetVertexColor(1, 0.86, 0.30, 1)
                else
                    border:SetVertexColor(0.95, 0.88, 0.72, 1)
                end
                tile.nativeBorder, tile.nativeFlatBorder, tile.nativeFlatInner = border, flatBorder, flatInner
                local cooldown = CreateFrame("Cooldown", nil, frame, "CooldownFrameTemplate")
                cooldown:SetAllPoints(image); cooldown:EnableMouse(false)
                if type(cooldown.SetDrawSwipe) == "function" then cooldown:SetDrawSwipe(false) end
                if type(cooldown.SetDrawEdge) == "function" then cooldown:SetDrawEdge(false) end
                if type(cooldown.SetHideCountdownNumbers) == "function" then cooldown:SetHideCountdownNumbers(true) end
                frame:SetDurationCooldown(cooldown)
                -- Opaque header cap (FrameLevel > tile) physically occludes Layer 0's top "补" cue
                -- the exact instant Blizzard's AuraContainer renders this active aura (100% Secret-Value proof!).
                local headerBg = frame:CreateTexture(nil, "BACKGROUND")
                headerBg:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", -1, 0)
                headerBg:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", 1, 0)
                headerBg:SetHeight(18)
                headerBg:SetColorTexture(0.07, 0.06, 0.05, 1.0)
                local headerTop = frame:CreateTexture(nil, "BORDER")
                headerTop:SetPoint("TOPLEFT", headerBg, "TOPLEFT", 0, 0)
                headerTop:SetPoint("TOPRIGHT", headerBg, "TOPRIGHT", 0, 0)
                headerTop:SetHeight(1)
                if kind == "proc" then
                    headerTop:SetColorTexture(1.0, 0.84, 0.28, 0.95)
                else
                    headerTop:SetColorTexture(0.82, 0.68, 0.38, 0.85)
                end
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
                count:SetTextColor(1, 1, 1)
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
        container:SetUnit("player")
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

local function clearTime(tile)
    tile:SetScript("OnUpdate", nil)
    tile.expirationTime = nil
    tile.time:SetText("")
    local cooldown = tile.cooldown
    if not cooldown then return end
    if type(cooldown.Clear) == "function" then pcall(cooldown.Clear, cooldown)
    elseif type(cooldown.SetCooldown) == "function" then pcall(cooldown.SetCooldown, cooldown, 0, 0) end
    cooldown:Hide()
end

local function showTime(tile, aura)
    clearTime(tile)
    local duration, expires = Safe.field(aura, "duration"), Safe.field(aura, "expirationTime")
    if not Safe.finite(duration) or duration <= 0 or not Safe.finite(expires) or expires <= 0
        or type(GetTime) ~= "function" then return end
    tile.expirationTime = expires
    -- Use C++ Cooldown widget when available for zero-Lua-CPU countdown, falling back to 1 Hz text only when needed
    if tile.cooldown and type(tile.cooldown.SetCooldown) == "function" then
        pcall(tile.cooldown.SetCooldown, tile.cooldown, expires - duration, duration)
        tile.cooldown:Show()
        return
    end
    local elapsed = 1
    local lastSec = nil
    local function update(self, delta)
        elapsed = elapsed + delta
        if elapsed < 0.5 then return end
        elapsed = 0
        local now = GetTime()
        if not Safe.finite(now) then Safe.setText(self.time, ""); return end
        local remaining = self.expirationTime - now
        if remaining > 180 or remaining <= 0 then
            lastSec = nil
            Safe.setText(self.time, "")
            if remaining <= 0 then self:SetScript("OnUpdate", nil) end
        else
            local seconds = math.ceil(remaining)
            if seconds ~= lastSec then
                lastSec = seconds
                if seconds >= 60 then Safe.setText(self.time, string.format("%d:%02d", math.floor(seconds / 60), seconds % 60))
                else Safe.setText(self.time, tostring(seconds)) end
            end
        end
    end
    tile:SetScript("OnUpdate", update)
    update(tile, 0)
end

local function getDockSpec()
    if type(toolbox.getHUDAuraDockSpec) == "function" then
        local spec = toolbox.getHUDAuraDockSpec("left")
        if type(spec) == "table" then return spec end
    end
    local isShaman = Safe.playerClass() == "SHAMAN"
    return {width = 286, x = isShaman and -15 or 15, y = 1, maxSize = DOCKED_MAX_SIZE, minSize = DOCKED_MIN_SIZE, flatSkin = false}
end

local function applyAnchor()
    if not monitor or Safe.inCombat() then return end
    local list = watchData(false)
    monitor:ClearAllPoints()
    if type(list) == "table" and Safe.finite(list.x) and Safe.finite(list.y) then
        monitor:SetScale(1)
        monitor:SetSize(286, STANDALONE_SIZE)
        monitor:SetPoint("CENTER", UIParent, "CENTER", list.x, list.y)
    elseif isDockedToBronze(list) then
        local spec = getDockSpec()
        local scale = DB.Get("hud", "scale", 1.0)
        if Safe.finite(scale) then monitor:SetScale(scale) end
        monitor:SetSize(spec.width, spec.maxSize)
        monitor:SetPoint("BOTTOMLEFT", attachedHUD, "TOPLEFT", spec.x, spec.y)
    else
        monitor:SetScale(1)
        monitor:SetSize(286, STANDALONE_SIZE)
        monitor:SetPoint("CENTER", UIParent, "CENTER", 0, -145)
    end
end

local function layoutVisibleTiles(visibleCount, docked)
    if not monitor or Safe.inCombat() then return end
    if visibleCount <= 0 then return end
    if docked and toolbox.TalentSpecs and type(toolbox.TalentSpecs.ComputeZoneLayout) == "function" then
        local spec = getDockSpec()
        local align = DB.Get("hud", "zoneAlign", "towardCenter")
        local size, _, positions = toolbox.TalentSpecs.ComputeZoneLayout(
            visibleCount, spec.maxSize, spec.minSize, align, "left", 0, spec.width)
        for i = 1, visibleCount do
            local tile = monitor.tiles[i]
            tile:SetSize(size, size)
            tile:ClearAllPoints()
            tile:SetPoint("BOTTOMLEFT", monitor, "BOTTOMLEFT", positions[i], 0)
        end
    else
        local size = (visibleCount <= 6) and STANDALONE_SIZE or math.floor((286 - (visibleCount - 1) * 4) / visibleCount)
        local step = size + 6
        if visibleCount > 6 then step = size + 4 end
        for i = 1, visibleCount do
            local tile = monitor.tiles[i]
            tile:SetSize(size, size)
            tile:ClearAllPoints()
            tile:SetPoint("LEFT", monitor, "LEFT", (i - 1) * step, 0)
        end
    end
end

local function applyBuffTileSkin(tile, styleOrFlat, showBorder)
    if not tile then return end
    local style = type(styleOrFlat) == "table" and styleOrFlat or nil
    local flatSkin = style and (style.flat == true) or (styleOrFlat == true)
    tile.flatSkin = flatSkin
    tile.buttonStyleID = style and style.id or nil
    local visibleBorder = showBorder ~= false
    local frameTex = (style and style.frame) or (MEDIA .. "SlotFrame.tga")
    if tile.flatBorder and tile.flatInner then
        tile.flatBorder:SetShown(flatSkin and visibleBorder)
        tile.flatInner:SetShown(flatSkin and visibleBorder)
    end
    if tile.border then
        tile.border:SetTexture(frameTex)
        tile.border:SetShown((not flatSkin) and visibleBorder)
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

local function setBuffTileAccent(tile, r, g, b, a)
    if tile.border then tile.border:SetVertexColor(r, g, b, a or 1) end
    if tile.flatInner then tile.flatInner:SetColorTexture(r, g, b, a or 0.9) end
end

local function refresh()
    if not monitor then return end
    local list = watchData(false)
    local hudMode = DB and DB.GetHUDMode() or "fullBronze"
    local zone1On = (not DB) or (DB.Get("hud", "zone1Enabled", true) ~= false)
    if not zone1On or hudMode == "rotationOnly" or (hudMode == "off" and not isDetachedStandalone(list)) then
        monitor:Hide()
        return
    end
    monitor:Show()
    local isEnabled = zone1On and (not list or list.enabled ~= false)
    local always = list and list.displayMode ~= "missing"
    local docked = isDockedToBronze(list)
    local dockSpec = docked and getDockSpec() or nil
    local rawStyle = DB and DB.Get("hud", "buttonStyle", "auto") or "auto"
    local tileStyle = (dockSpec and dockSpec.buttonStyle)
        or (toolbox.Theme and type(toolbox.Theme.ResolveButtonStyle) == "function"
            and toolbox.Theme.ResolveButtonStyle(rawStyle, "fullBronze"))
        or false
    local filterLearned = docked and DB.Get("hud", "zoneAutoFilterLearned", true) == true
    local idx = filterLearned and toolbox.TalentSpecs and toolbox.TalentSpecs.BuildSpellIndex()
    local hasBook = idx and (next(idx.byID) ~= nil or next(idx.byName) ~= nil)
    local visible = 0

    if isEnabled then
        for _, id in ipairs(list or {}) do
            local kind = kindOf(list, id)
            local keep = true
            if filterLearned and hasBook and toolbox.TalentSpecs and kind == "maintain" then
                -- Never hide explicitly saved active buffs if they are known in spellbook or currently active.
                keep = toolbox.TalentSpecs.IsSpellIDLearned(id, idx)
            end
            if keep and visible < MAX_WATCH then
                local name, icon = ClassInfo.spellInfo(id)
                local state, aura
                if name and generalAurasRestricted() == false then ClassInfo.isSpellLearned(id, name) end
                if name then state, aura = auraPresent(id, name) end
                if state == false and ClassInfo.isSpellLearned(id, name) ~= true then state = nil end

                local shouldShow
                if kind == "proc" then
                    -- Proc buffs: hidden until active! In combat we mount native AuraContainer invisibly so it pops up on proc.
                    shouldShow = (state == true) or always
                else
                    shouldShow = always or (state == false)
                end

                if shouldShow then
                    visible = visible + 1
                    local tile = monitor.tiles[visible]
                    tile.spellID = id
                    local native = always and nativeSlot(tile, id, name, aura, kind)
                    if native then
                        if not Safe.inCombat() then
                            tile.nativeHost:Show()
                            clearTime(tile)
                            if kind == "proc" then
                                -- Transparent Layer 0: completely invisible when proc is inactive!
                                tile.icon:Hide()
                                tile:EnableMouse(false)
                                applyBuffTileSkin(tile, tileStyle, false)
                                tile.status:SetText("")
                                tile.wantMissingCue = false
                                tile.missingLabel:SetText("")
                                syncMissingLabel(tile, true)
                            else
                                tile.icon:Show()
                                tile:EnableMouse(true)
                                tile.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
                                tile.icon:SetDesaturated(true)
                                tile.icon:SetAlpha(0.78)
                                applyBuffTileSkin(tile, tileStyle, true)
                                setBuffTileAccent(tile, 0.95, 0.34, 0.22, 0.92)
                                tile.status:SetText("")
                                tile.wantMissingCue = true
                                tile.missingLabel:SetText("补")
                                tile.missingLabel:SetTextColor(1, 0.38, 0.24)
                                syncMissingLabel(tile, state == true)
                            end
                            tile:Show()
                        else
                            syncMissingLabel(tile, state == true)
                        end
                    else
                        if tile.nativeHost and not Safe.inCombat() then tile.nativeHost:Hide() end
                        clearTime(tile)
                        if kind == "proc" and state ~= true then
                            -- Proc inactive in fallback mode: keep invisible
                            tile.icon:Hide()
                            applyBuffTileSkin(tile, tileStyle, false)
                            tile.status:SetText("")
                            tile.wantMissingCue = false
                            tile.missingLabel:SetText("")
                            syncMissingLabel(tile, true)
                            tile:Hide()
                            visible = visible - 1
                        else
                            tile.icon:Show()
                            tile:EnableMouse(true)
                            tile.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
                            applyBuffTileSkin(tile, tileStyle, true)
                            if state == false then
                                tile.icon:SetDesaturated(true)
                                tile.icon:SetAlpha(0.78)
                                setBuffTileAccent(tile, 1, 0.25, 0.16, 1)
                                tile.status:SetText("")
                                tile.wantMissingCue = true
                                tile.missingLabel:SetText("补")
                                tile.missingLabel:SetTextColor(1, 0.38, 0.24)
                                syncMissingLabel(tile, false)
                            elseif state == true then
                                tile.icon:SetDesaturated(false)
                                tile.icon:SetAlpha(1)
                                if kind == "proc" then
                                    setBuffTileAccent(tile, 1, 0.86, 0.30, 1)
                                elseif tile.buttonStyleID and tile.buttonStyleID ~= "bronze" and not tile.flatSkin then
                                    setBuffTileAccent(tile, 1, 1, 1, 1)
                                else
                                    setBuffTileAccent(tile, 0.88, 0.78, 0.56, 1)
                                end
                                local stacks = Safe.field(aura, "applications")
                                tile.status:SetText(Safe.finite(stacks) and stacks >= 1 and tostring(stacks) or "")
                                tile.status:SetTextColor(1, 1, 1)
                                tile.wantMissingCue = false
                                tile.missingLabel:SetText("")
                                syncMissingLabel(tile, true)
                                if always then showTime(tile, aura) end
                            else
                                tile.icon:SetDesaturated(false)
                                tile.icon:SetAlpha(1)
                                setBuffTileAccent(tile, 0.55, 0.55, 0.55, 1)
                                tile.status:SetText("")
                                tile.wantMissingCue = false
                                tile.missingLabel:SetText("?")
                                tile.missingLabel:SetTextColor(0.85, 0.85, 0.85)
                                if tile.missingBg then tile.missingBg:Hide() end
                                tile.missingLabel:Show()
                            end
                            tile:Show()
                        end
                    end
                end
            end
        end
    end

    layoutVisibleTiles(visible, docked)

    for index = visible + 1, #monitor.tiles do
        local tile = monitor.tiles[index]
        clearTime(tile)
        if tile.nativeHost and not Safe.inCombat() then tile.nativeHost:Hide() end
        tile.wantMissingCue = false
        tile.spellID = nil
        if tile.missingBg then tile.missingBg:Hide() end
        if tile.missingLabel then tile.missingLabel:SetText(""); tile.missingLabel:Hide() end
        tile:Hide()
    end

    if monitor.handle then
        if unlocked and isEnabled then monitor.handle:Show() else monitor.handle:Hide() end
    end
end

local function finishDrag()
    if not monitor then return end
    monitor:StopMovingOrSizing()
    dragging = false
    local x, y = monitor:GetCenter()
    local px, py = UIParent:GetCenter()
    local s = Safe.call(monitor.GetScale, monitor)
    if not Safe.finite(s) or s <= 0 then s = 1 end
    if Safe.finite(x) and Safe.finite(y) and Safe.finite(px) and Safe.finite(py) then
        local list = watchData(true)
        if list then list.x, list.y = x * s - px, y * s - py end
    end
end

local function ensureMonitor()
    if monitor then return true end
    if not characterKey() then return false end
    local frame = CreateFrame("Frame", "TigerHUDBuffMonitor", UIParent)
    frame:SetSize(286, STANDALONE_SIZE)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(false)

    local handle = CreateFrame("Frame", nil, frame)
    handle:SetAllPoints()
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    local hbg = handle:CreateTexture(nil, "BACKGROUND")
    hbg:SetAllPoints()
    hbg:SetColorTexture(0.14, 0.10, 0.06, 0.82)
    local hlabel = handle:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hlabel:SetPoint("CENTER")
    hlabel:SetText("自身增益栏（拖动可脱离 HUD）")
    handle:SetScript("OnDragStart", function()
        if not Safe.inCombat() and unlocked then frame:StartMoving(); dragging = true end
    end)
    handle:SetScript("OnDragStop", function()
        if dragging then finishDrag() end
    end)
    handle:Hide()
    frame.handle = handle

    frame.tiles = {}
    for index = 1, MAX_WATCH do
        local tile = CreateFrame("Frame", nil, frame)
        tile:SetSize(STANDALONE_SIZE, STANDALONE_SIZE)
        tile:SetPoint("LEFT", frame, "LEFT", (index - 1) * 46, 0)
        tile:EnableMouse(true)
        if type(tile.SetMouseClickEnabled) == "function" then tile:SetMouseClickEnabled(false) end
        tile:SetScript("OnEnter", function(self)
            if not GameTooltip or not self.spellID or not self.icon:IsShown() then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            if type(GameTooltip.SetSpellByID) == "function" and pcall(GameTooltip.SetSpellByID, GameTooltip, self.spellID) then
                GameTooltip:Show()
            else
                GameTooltip:Hide()
            end
        end)
        tile:SetScript("OnLeave", function(self)
            if GameTooltip and (type(GameTooltip.IsOwned) ~= "function" or GameTooltip:IsOwned(self)) then
                GameTooltip:Hide()
            end
        end)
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
        border:SetAllPoints(); border:SetTexture(MEDIA .. "SlotFrame.tga")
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
        local ok, cd = pcall(CreateFrame, "Cooldown", nil, tile, "CooldownFrameTemplate")
        if ok and cd then
            cd:SetAllPoints(icon); cd:EnableMouse(false)
            if type(cd.SetDrawSwipe) == "function" then cd:SetDrawSwipe(false) end
            if type(cd.SetDrawEdge) == "function" then cd:SetDrawEdge(false) end
            if type(cd.SetHideCountdownNumbers) == "function" then cd:SetHideCountdownNumbers(false) end
            cd:Hide(); tile.cooldown = cd
        end
        tile:Hide()
        frame.tiles[index] = tile
    end
    monitor = frame
    applyAnchor()
    refresh()
    return true
end

-- Public API (universal names + Zone 1 helpers + legacy shaman aliases)
function toolbox.getBuffMonitorEnabled()
    local list, err = watchData(false)
    if not list then return nil, err end
    if DB and DB.Get("hud", "zone1Enabled", true) == false then return false end
    return list.enabled ~= false
end

function toolbox.setBuffMonitorEnabled(value)
    if Safe.inCombat() then return false, "战斗中无法调整" end
    if type(value) ~= "boolean" then return false, "设置无效" end
    local list, err = watchData(true)
    if not list then return false, err end
    list.enabled = value
    if DB and DB.Get("hud", "zone1Enabled", true) ~= value then
        DB.Set("hud", "zone1Enabled", value)
    end
    ensureMonitor()
    refresh()
    Events.Emit("BUFF_MONITOR_CHANGED")
    return true
end

function toolbox.getBuffDisplayMode()
    local list, err = watchData(false)
    if not list then return nil, err end
    return list.displayMode == "missing" and "missing" or "always"
end

function toolbox.setBuffDisplayMode(mode)
    if mode ~= "missing" and mode ~= "always" then return false, "设置无效" end
    local list, err = watchData(true)
    if not list then return false, err end
    list.displayMode = mode
    ensureMonitor()
    refresh()
    Events.Emit("BUFF_MONITOR_CHANGED")
    return true
end

function toolbox.getBuffWatchList()
    local list, err = watchData(false)
    if not list then return nil, err end
    local result = {}
    for i, id in ipairs(list) do result[i] = id end
    return result
end

function toolbox.getBuffWatchKind(id)
    local list = watchData(false)
    return kindOf(list, id)
end

function toolbox.addBuffWatchWithKind(id, kind)
    if Safe.inCombat() then return false, "战斗中无法修改增益列表" end
    if not Safe.validID(id) then return false, "法术 ID 无效" end
    if not ClassInfo.spellInfo(id) then return false, "未找到法术，请确认 ID" end
    local list, err = watchData(true)
    if not list then return false, err end
    if type(list.kinds) ~= "table" then list.kinds = {} end
    for _, existing in ipairs(list) do
        if existing == id then
            if kind == "proc" or kind == "maintain" then list.kinds[id] = kind end
            refresh()
            Events.Emit("BUFF_MONITOR_CHANGED")
            return false, "已添加"
        end
    end
    if #list >= MAX_WATCH then return false, "最多监控 " .. MAX_WATCH .. " 个增益" end
    list[#list + 1] = id
    list.kinds[id] = (kind == "proc") and "proc" or "maintain"
    ensureMonitor()
    refresh()
    Events.Emit("BUFF_MONITOR_CHANGED")
    return true
end

function toolbox.addBuffWatch(id)
    return toolbox.addBuffWatchWithKind(id, "maintain")
end

function toolbox.removeBuffWatch(id)
    if Safe.inCombat() then return false, "战斗中无法修改增益列表" end
    if not Safe.validID(id) then return false, "法术 ID 无效" end
    local list, err = watchData(false)
    if not list then return false, err end
    for index, existing in ipairs(list) do
        if existing == id then
            table.remove(list, index)
            if type(list.kinds) == "table" then list.kinds[id] = nil end
            refresh()
            Events.Emit("BUFF_MONITOR_CHANGED")
            return true
        end
    end
    return false, "未找到监控项"
end

function toolbox.setBuffWatchSlot(index, id)
    if Safe.inCombat() then return false, "战斗中无法修改增益列表" end
    if not Safe.finite(index) or index ~= math.floor(index) or index < 1 or index > MAX_WATCH then
        return false, "槽位无效"
    end
    local list, err = watchData(true)
    if not list then return false, err end
    if type(list.kinds) ~= "table" then list.kinds = {} end
    if id == nil then
        if index <= #list then
            local oldID = list[index]
            table.remove(list, index)
            if oldID then list.kinds[oldID] = nil end
        end
        ensureMonitor()
        refresh()
        Events.Emit("BUFF_MONITOR_CHANGED")
        return true
    end
    if not Safe.validID(id) or not ClassInfo.spellInfo(id) then return false, "法术 ID 无效" end
    for i, existing in ipairs(list) do
        if existing == id then
            if i == index then return true end
            table.remove(list, i)
            if i < index then index = index - 1 end
            break
        end
    end
    if index <= #list then
        local oldID = list[index]
        local oldKind = oldID and list.kinds[oldID] or "maintain"
        if oldID then list.kinds[oldID] = nil end
        list[index] = id
        list.kinds[id] = list.kinds[id] or oldKind
    else
        if #list >= MAX_WATCH then return false, "最多监控 " .. MAX_WATCH .. " 个增益" end
        list[#list + 1] = id
        list.kinds[id] = list.kinds[id] or "maintain"
    end
    ensureMonitor()
    refresh()
    Events.Emit("BUFF_MONITOR_CHANGED")
    return true
end

function toolbox.toggleBuffWatchKind(id)
    if Safe.inCombat() then return false, "战斗中无法修改增益类型" end
    if not Safe.validID(id) then return false, "法术 ID 无效" end
    local list, err = watchData(true)
    if not list then return false, err end
    if type(list.kinds) ~= "table" then list.kinds = {} end
    local nextKind = (kindOf(list, id) == "proc") and "maintain" or "proc"
    list.kinds[id] = nextKind
    ensureMonitor()
    refresh()
    Events.Emit("BUFF_MONITOR_CHANGED")
    return true, nextKind == "proc" and "已切换为「触发弹窗」模式" or "已切换为「常驻缺失提醒(补)」模式"
end

function toolbox.setBuffWatchFromPreset(entries, preserveExisting)
    if Safe.inCombat() then return false, "战斗中无法调整" end
    local list, err = watchData(true)
    if not list then return false, err end
    if type(list.kinds) ~= "table" then list.kinds = {} end
    local seen = {}
    if not preserveExisting then
        for i = #list, 1, -1 do list[i] = nil end
        list.kinds = {}
    else
        for _, id in ipairs(list) do seen[id] = true end
    end
    for _, entry in ipairs(entries or {}) do
        local id = type(entry) == "table" and entry.id or entry
        local kind = type(entry) == "table" and entry.kind or "maintain"
        if Safe.validID(id) and not seen[id] and #list < MAX_WATCH then
            seen[id] = true
            list[#list + 1] = id
            list.kinds[id] = (kind == "proc") and "proc" or "maintain"
        end
    end
    ensureMonitor()
    applyAnchor()
    refresh()
    Events.Emit("BUFF_MONITOR_CHANGED")
    return true
end

function toolbox.setBuffMonitorUnlocked(value)
    if Safe.inCombat() then return false, "战斗中无法移动增益监控" end
    if type(value) ~= "boolean" then return false, "设置无效" end
    ensureMonitor()
    if not value and dragging then finishDrag() end
    unlocked = value
    refresh()
    return true
end

function toolbox.resetBuffMonitorPosition()
    if Safe.inCombat() then return false, "战斗中无法复位" end
    local list = watchData(false)
    if type(list) == "table" then list.x, list.y = nil, nil end
    applyAnchor()
    refresh()
    return true
end

function toolbox.attachBuffMonitor(hud)
    attachedHUD = hud
    if not ensureMonitor() then return false end
    applyAnchor()
    if hud and type(hud.HookScript) == "function" and not hud.tftBuffMonitorHooked then
        hud.tftBuffMonitorHooked = true
        pcall(hud.HookScript, hud, "OnShow", function()
            Events.RunOutOfCombat("BuffMonitor.Anchor", function() applyAnchor(); refresh() end)
        end)
        pcall(hud.HookScript, hud, "OnHide", function()
            Events.RunOutOfCombat("BuffMonitor.Anchor", function() applyAnchor(); refresh() end)
        end)
    end
    refresh()
    return true
end

function toolbox.refreshBuffMonitorLayout()
    Events.RunOutOfCombat("BuffMonitor.Relayout", function()
        applyAnchor()
        refresh()
    end)
end

-- Legacy aliases so any external caller keeps working seamlessly.
toolbox.getShamanBuffDisplayMode = toolbox.getBuffDisplayMode
toolbox.setShamanBuffDisplayMode = toolbox.setBuffDisplayMode
toolbox.getShamanBuffWatchList   = toolbox.getBuffWatchList
toolbox.addShamanBuffWatch       = toolbox.addBuffWatch
toolbox.removeShamanBuffWatch    = toolbox.removeBuffWatch
toolbox.attachShamanBuffMonitor  = toolbox.attachBuffMonitor

LayoutEdit.Register("buffMonitor", {
    title = "自身增益栏",
    isEnabled = function()
        local mode = DB and DB.GetHUDMode() or "fullBronze"
        if mode == "rotationOnly" or mode == "off" then return false end
        return toolbox.getBuffMonitorEnabled() == true
    end,
    isUnlocked = function() return unlocked end,
    setUnlocked = toolbox.setBuffMonitorUnlocked,
    reset = toolbox.resetBuffMonitorPosition,
})

local function onAuraEvent(event, unit)
    if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
        ensureMonitor()
        applyAnchor()
        refresh()
        return
    end
    if event == "PLAYER_REGEN_DISABLED" then
        if dragging then pcall(finishDrag) end
        if unlocked then
            unlocked = false
            if monitor and monitor.handle then monitor.handle:Hide() end
        end
    end
    if event == "UNIT_AURA" and (not Safe.readable(unit) or unit ~= "player") then return end
    refresh()
    if monitor and monitor.tiles then
        for i = 1, #monitor.tiles do
            if monitor.tiles[i]:IsShown() then syncMissingLabel(monitor.tiles[i]) end
        end
    end
end

for _, ev in ipairs({"PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "SPELLS_CHANGED"}) do
    Events.RegisterEvent("BuffMonitor", ev, onAuraEvent)
end
Events.RegisterUnitEvent("BuffMonitor", "UNIT_AURA", "player", onAuraEvent)

Events.On("BuffMonitor", "SETTINGS_CHANGED", function(section)
    if section == "hud" then toolbox.refreshBuffMonitorLayout() end
end)
Events.On("BuffMonitor", "PROFILE_CHANGED", toolbox.refreshBuffMonitorLayout)

toolbox.Module.Register("auras.buffMonitor", {domain = "auras", title = "自身增益监控", isEnabled = function() return toolbox.getBuffMonitorEnabled and toolbox.getBuffMonitorEnabled() == true end})


function toolbox.syncBuffMonitorVisuals(scale, alpha)
    if not monitor then return end
    local list = watchData(false)
    if not isDockedToBronze(list) then
        monitor:SetAlpha(1)
        return
    end
    if Safe.finite(alpha) then monitor:SetAlpha(alpha) end
    if Safe.finite(scale) and not Safe.inCombat() then monitor:SetScale(scale) end
end
