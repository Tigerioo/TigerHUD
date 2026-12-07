#!/usr/bin/env luajit
-- Comprehensive LuaJIT 16001 offline verification suite for TigerHUD.
-- Tests: static zero-conflict audit, 36-file TOC boot, Dual-Mode layout (Full Bronze + Lulu/WA Monitor-Only),
-- ConflictGuard (ElvUI/NDui/TigerUI), KeyBindings v2 (ElvUI/BT4/Dominos + Macros), WoWSims 27-spec Rotation,
-- SwingTimer (ring + linear bar), THUD1 share codec, 3-tab Config UI, and combat-safety OOC queues.

local passed, failed = 0, 0
local function check(cond, msg)
    if cond then
        passed = passed + 1
    else
        failed = failed + 1
        io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
    end
end

local function readFile(path)
    local f = assert(io.open(path, "r"), "cannot open " .. path)
    local s = f:read("*a")
    f:close()
    return s
end

-- =========================================================================
-- 1. STATIC ZERO-CONFLICT & SECURITY AUDIT (ALL 36 TOC FILES)
-- =========================================================================
local tocText = readFile("TigerHUD/TigerHUD.toc")
local tocFiles = {}
for line in tocText:gmatch("[^\r\n]+") do
    local s = line:match("^%s*(.-)%s*$")
    if s ~= "" and not s:match("^#") then
        tocFiles[#tocFiles + 1] = "TigerHUD/" .. s:gsub("\\", "/")
    end
end
check(#tocFiles == 36, "TOC should list exactly 36 Lua files (got " .. #tocFiles .. ")")

local forbiddenNativePatterns = {
    "PlayerFrame", "TargetFrame", "MainMenuBar", "MicroMenu", "BagsBar",
    "ChatFrame", "CharacterFrame%.", "CompactParty", "PlayerCastingBarFrame", "TotemFrame",
}
for _, path in ipairs(tocFiles) do
    local rawBody = readFile(path)
    local body = rawBody:gsub("%-%-[^\r\n]*", "")
    check(not body:find("COMBAT_LOG_EVENT_UNFILTERED", 1, true), "Zero CLEU in " .. path)
    check(not body:find("Interface\\\\AddOns\\\\TigerUI", 1, true), "Zero hardcoded TigerUI media in " .. path)
    if path ~= "TigerHUD/Core/ConflictGuard.lua" then
        check(not body:find("TigerUIAccountDB", 1, true), "Zero TigerUIAccountDB ref outside ConflictGuard: " .. path)
    end
    if path ~= "TigerHUD/Modules/Companions/NativeBridge.lua" then
        for _, pat in ipairs(forbiddenNativePatterns) do
            check(not body:match(pat), "Zero Blizzard native frame touch (" .. pat .. ") in " .. path)
        end
    end
end

-- =========================================================================
-- 2. SIMULATED WOW INTERFACE 16001 RUNTIME ENVIRONMENT
-- =========================================================================
local function makeEnv(opts)
    opts = opts or {}
    local now = 1000.0
    local inCombat = false
    local loadedAddons = opts.loadedAddons or {}
    local playerClass = opts.class or "WARRIOR"
    local playerGUID = opts.guid or "Player-1234-0000ABCD"
    local targetExists = opts.targetExists or false
    local targetEnemy = opts.targetEnemy or false
    local targetHP = opts.targetHP or 100
    local targetHPMax = opts.targetHPMax or 100
    local playerPower = opts.power or 60
    local playerPowerMax = opts.powerMax or 100
    local comboPts = opts.combo or 3
    local cooldowns = opts.cooldowns or {}
    local learned = opts.learned or {}
    local spellBook = opts.spellBook or {}
    local actions = opts.actions or {}
    local macros = opts.macros or {}
    local bindings = opts.bindings or {}
    local bindingActions = {}
    for cmd, key in pairs(bindings) do bindingActions[key] = cmd end

    local allFrames = {}
    local eventFrames = {}
    local hookRegistry = {}
    local printed = {}
    local secretSentinel = setmetatable({}, {__tostring = function() return "<SECRET>" end})

    local function newRegion(kind, parent)
        local r = {
            _kind = kind, _parent = parent, _shown = true, _alpha = 1,
            _w = 0, _h = 0, _points = {}, _text = "", _tex = nil, _color = {1,1,1,1},
        }
        function r:Show() self._shown = true end
        function r:Hide() self._shown = false end
        function r:SetShown(v) self._shown = not not v end
        function r:IsShown() return self._shown end
        function r:IsVisible() return self._shown and (not self._parent or self._parent:IsVisible()) end
        function r:SetAlpha(a) self._alpha = a end
        function r:GetAlpha() return self._alpha end
        function r:SetAlphaFromBoolean(v, a, b) self._alpha = v and (a or 1) or (b or 0) end
        function r:SetSize(w, h) self._w, self._h = w, h end
        function r:SetWidth(w) self._w = w end
        function r:SetHeight(h) self._h = h end
        function r:GetWidth() return self._w end
        function r:GetHeight() return self._h end
        function r:ClearAllPoints() self._points = {} end
        function r:SetPoint(p, rel, rp, x, y)
            if type(rel) == "number" then x, y, rel, rp = rel, rp, self._parent, p end
            self._points[#self._points + 1] = {p = p, rel = rel, rp = rp, x = x or 0, y = y or 0}
        end
        function r:SetAllPoints(rel) self._points = {{p = "ALL", rel = rel or self._parent, x = 0, y = 0}} end
        function r:SetTexture(t) self._tex = t end
        function r:GetTexture() return self._tex end
        function r:SetColorTexture(cr, g, b, a) self._color = {cr, g, b, a or 1} end
        function r:SetVertexColor(cr, g, b, a) self._vcolor = {cr, g, b, a or 1} end
        function r:SetTexCoord(...) self._tc = {...} end
        function r:SetBlendMode(m) self._blend = m end
        function r:SetDesaturated(d) self._desat = d end
        function r:SetAtlas(a) self._atlas = a end
        function r:AddMaskTexture(m) self._mask = m end
        function r:SetText(t) self._text = tostring(t or "") end
        function r:GetText() return self._text end
        function r:SetFormattedText(fmt, ...) self._text = string.format(fmt, ...) end
        function r:SetTextColor(...) self._txtColor = {...} end
        function r:SetJustifyH() end
        function r:SetJustifyV() end
        function r:SetWordWrap() end
        function r:SetMaxLines() end
        function r:SetShadowColor() end
        function r:SetShadowOffset() end
        function r:SetFontObject() end
        function r:GetFont() return "Fonts\\FRIZQT__.TTF", 12, "" end
        function r:SetFont() end
        function r:CreateAnimationGroup()
            local ag = {}
            function ag:CreateAnimation()
                local a = {}
                function a:SetScaleFrom() end; function a:SetScaleTo() end
                function a:SetFromAlpha() end; function a:SetToAlpha() end
                function a:SetDuration() end
                return a
            end
            function ag:SetScript() end
            function ag:Play() end; function ag:Stop() end
            return ag
        end
        return r
    end

    local env = {}
    setmetatable(env, {__index = _G})
    env._G = env

    local function createFrame(ftype, name, parent, template)
        local f = newRegion(ftype, parent)
        f._name = name
        f._template = template
        f._level = parent and ((parent._level or 1) + 1) or 1
        f._scale = 1
        f._mouse = true
        f._scripts = {}
        f._attrs = {}
        f._events = {}
        f._val, f._min, f._max = 0, 0, 1
        f._checked = false
        f._children = {}
        if parent and parent._children then parent._children[#parent._children + 1] = f end
        function f:GetParent() return self._parent end
        function f:SetParent(p) self._parent = p end
        function f:GetName() return self._name end
        function f:IsForbidden() return false end
        function f:IsProtected() return false end
        function f:SetScale(s) self._scale = s end
        function f:GetScale() return self._scale end
        function f:SetFrameLevel(l) self._level = l end
        function f:GetFrameLevel() return self._level end
        function f:SetFrameStrata(s) self._strata = s end
        function f:EnableMouse(v) self._mouse = not not v end
        function f:IsMouseEnabled() return self._mouse end
        function f:SetMovable() end
        function f:SetClampedToScreen() end
        function f:SetClampRectInsets() end
        function f:RegisterForClicks() end
        function f:RegisterForDrag() end
        function f:StartMoving() end
        function f:StopMovingOrSizing() end
        function f:GetCenter() return 960, 340 end
        function f:GetLeft() return 100 end
        function f:GetBottom() return 100 end
        function f:SetTitle(t) self._title = t end
        function f:SetPortraitTextureRaw() end
        function f:SetAttribute(k, v) self._attrs[k] = v end
        function f:GetAttribute(k) return self._attrs[k] end
        function f:SetFrameRef(k, v) self._attrs["ref:" .. k] = v end
        function f:CreateTexture(_, layer) return newRegion("Texture", self) end
        function f:CreateMaskTexture() return newRegion("MaskTexture", self) end
        function f:CreateFontString(_, layer, tmpl) return newRegion("FontString", self) end
        function f:SetPushedTexture(t) self._pushed = t end
        function f:SetHighlightTexture(t) self._hl = t end
        function f:SetOrientation() end
        function f:SetRotatesTexture() end
        function f:SetStatusBarTexture(t) self._sbTex = newRegion("Texture", self); self._sbTex:SetTexture(t) end
        function f:GetStatusBarTexture() return self._sbTex end
        function f:SetStatusBarColor(r, g, b, a) self._sbColor = {r, g, b, a} end
        function f:SetMinMaxValues(lo, hi) self._min, self._max = lo, hi end
        function f:SetValue(v) self._val = v end
        function f:GetValue() return self._val end
        function f:SetValueStep() end
        function f:SetObeyStepOnDrag() end
        function f:SetThumbTexture() end
        function f:SetAutoFocus() end
        function f:ClearFocus() end
        function f:SetFocus() end
        function f:HighlightText() end
        function f:SetChecked(v) self._checked = not not v end
        function f:GetChecked() return self._checked end
        function f:SetCooldown(s, d) self._cdStart, self._cdDur = s, d end
        function f:SetCooldownFromDurationObject() end
        function f:Clear() self._cdStart, self._cdDur = 0, 0 end
        function f:SetSwipeTexture() end
        function f:SetSwipeColor() end
        function f:SetDrawSwipe() end
        function f:SetDrawEdge() end
        function f:SetDrawBling() end
        function f:SetReverse() end
        function f:SetHideCountdownNumbers() end
        function f:SetScript(ev, fn) self._scripts[ev] = fn end
        function f:GetScript(ev) return self._scripts[ev] end
        function f:HookScript(ev, fn)
            local prev = self._scripts[ev]
            self._scripts[ev] = function(...)
                if prev then prev(...) end
                fn(...)
            end
        end
        function f:RegisterEvent(ev) self._events[ev] = true; eventFrames[self] = true end
        function f:RegisterUnitEvent(ev) self._events[ev] = true; eventFrames[self] = true end
        function f:UnregisterEvent(ev) self._events[ev] = nil end
        function f:UnregisterAllEvents() self._events = {} end
        function f:Click(btn)
            if self._scripts.PreClick then self._scripts.PreClick(self, btn or "LeftButton") end
            if self._scripts.OnClick then self._scripts.OnClick(self, btn or "LeftButton") end
        end
        if ftype == "Frame" and template == "PortraitFrameTemplate" then
            f.Bg = newRegion("Texture", f)
            f.PortraitContainer = {portrait = newRegion("Texture", f)}
        end
        if name then env[name] = f end
        allFrames[#allFrames + 1] = f
        return f
    end

    env.UIParent = createFrame("Frame", "UIParent", nil)
    env.UIParent:SetSize(1920, 1080)
    env.Minimap = createFrame("Frame", "Minimap", env.UIParent)
    env.PlayerFrame = createFrame("Frame", "PlayerFrame", env.UIParent)
    env.TargetFrame = createFrame("Frame", "TargetFrame", env.UIParent)
    env.PlayerCastingBarFrame = createFrame("Frame", "PlayerCastingBarFrame", env.UIParent)
    env.PlayerCastingBarFrame.showCastbar = true
    function env.PlayerCastingBarFrame:SetAndUpdateShowCastbar(v) self.showCastbar = v end

    env.CreateFrame = createFrame
    env.UISpecialFrames = {}
    env.SlashCmdList = {}
    env.DEFAULT_CHAT_FRAME = {AddMessage = function(_, m) printed[#printed + 1] = m end}
    env.GameTooltip = {SetOwner = function() end, IsOwned = function() return false end, SetText = function() end, AddLine = function() end, Show = function() end, Hide = function() end, SetSpellByID = function() end}
    env.Settings = {
        categories = {},
        RegisterCanvasLayoutCategory = function(panel, name) return {panel = panel, name = name} end,
        RegisterAddOnCategory = function(cat) env.Settings.categories[cat.name] = cat end,
    }
    env.PowerBarColor = {
        RAGE = {r = 1, g = 0, b = 0},
        ENERGY = {r = 1, g = 1, b = 0},
        MANA = {r = 0, g = 0, b = 1},
    }
    env.RAID_CLASS_COLORS = {
        WARRIOR = {r = 0.78, g = 0.61, b = 0.43},
        ROGUE   = {r = 1.00, g = 0.96, b = 0.41},
        SHAMAN  = {r = 0.00, g = 0.44, b = 0.87},
    }
    env.Enum = {
        SpellBookSpellBank = {Player = 0},
        SpellBookItemType = {Spell = 1},
        PowerType = {Mana = 0, Rage = 1, Energy = 3, ComboPoints = 4},
        WeaponSlot = {MainHand = 1, OffHand = 2},
        ItemEnchantType = {Imbue = 1},
    }
    env.issecretvalue = function(v) return v == secretSentinel end
    env.canaccesstable = function(t) return type(t) == "table" and t ~= secretSentinel end
    env.InCombatLockdown = function() return inCombat end
    env.GetTime = function() return now end
    env.UnitGUID = function(u) return u == "player" and playerGUID or (u == "target" and targetExists and "Creature-0-0-0-0-1234-0" or nil) end
    env.UnitClass = function() return playerClass, playerClass end
    env.UnitName = function(u) return u == "player" and "Tester" or (targetExists and "TargetDummy" or nil) end
    env.GetRealmName = function() return "ForeverCN" end
    local nameplates = {}
    env.UnitExists = function(u)
        if u == "player" then return true end
        if u == "target" then return targetExists end
        if nameplates[u] then return true end
        return false
    end
    env.UnitCanAttack = function(a, b)
        if b == "target" then return targetExists and targetEnemy end
        if nameplates[b] then return true end
        return false
    end
    env.UnitAffectingCombat = function(u)
        if u == "player" then return inCombat end
        if nameplates[u] then return true end
        return inCombat
    end
    env.CheckInteractDistance = function(u, dist) return u == "target" or nameplates[u] == true end
    env.UnitIsUnit = function(a, b) return a == b end
    env.UnitIsDeadOrGhost = function() return false end
    env.UnitIsDead = function() return false end
    env.UnitIsPlayer = function(u) return u == "player" end
    env.UnitLevel = function() return 60 end
    env.UnitHealth = function(u) return u == "target" and targetHP or 5000 end
    env.UnitHealthMax = function(u) return u == "target" and targetHPMax or 5000 end
    env.UnitPowerType = function()
        if playerClass == "WARRIOR" then return 1, "RAGE"
        elseif playerClass == "ROGUE" then return 3, "ENERGY"
        else return 0, "MANA" end
    end
    env.UnitPower = function(_, pt)
        if pt == 4 then return comboPts end
        return playerPower
    end
    env.UnitPowerMax = function(_, pt)
        if pt == 4 then return 5 end
        return playerPowerMax
    end
    env.GetComboPoints = function() return comboPts end
    env.GetMaxComboPoints = function() return 5 end
    env.UnitCastingInfo = function() return nil end
    env.UnitChannelInfo = function() return nil end
    env.UnitAttackSpeed = function() return 2.6, 1.8 end
    env.RegisterUnitWatch = function() end
    env.UnregisterUnitWatch = function() end
    env.hooksecurefunc = function(a, b, c)
        if type(a) == "string" then hookRegistry[a] = b end
    end
    env.ActionButtonDown = function() end
    env.ActionButtonUp = function() end
    env.MultiActionButtonDown = function() end
    env.MultiActionButtonUp = function() end
    env.GetActionInfo = function(slot)
        local a = actions[slot]
        if a then return a[1], a[2] end
        return nil
    end
    env.GetMacroSpell = function(id) return macros[id] end
    env.GetBindingKey = function(cmd) return bindings[cmd] end
    env.GetBindingAction = function(key) return bindingActions[key] end
    env.GetBindingText = function(key) return key end
    env.GetSpellBaseCooldown = function(id)
        if id == 1240193 or id == 1464 then return 15000 end
        if id == 23881 then return 6000 end
        if id == 1680 then return 10000 end
        return 0
    end
    env.C_AddOns = {
        IsAddOnLoaded = function(name) return loadedAddons[name] == true end,
        GetAddOnMetadata = function(_, field) return field == "Version" and "1.0.0" or nil end,
    }
    env.C_Timer = {After = function(_, fn) fn() end}
    env.C_Spell = {
        GetSpellInfo = function(id)
            local name = (opts.spellNames and opts.spellNames[id]) or ("Spell" .. tostring(id))
            return {name = name, iconID = 100000 + id}
        end,
        GetSpellTexture = function(id) return 100000 + id end,
        GetSpellCooldown = function(id)
            local cd = cooldowns[id]
            if cd then return cd end
            return {startTime = 0, duration = 0, isOnGCD = false}
        end,
        IsSpellUsable = function(id) return true, false end,
        IsSpellInRange = function() return true end,
    }
    env.C_SpellBook = {
        IsSpellKnown = function(id) return learned[id] == true end,
        GetNumSpellBookSkillLines = function() return #spellBook > 0 and 1 or 0 end,
        GetSpellBookSkillLineInfo = function() return {itemIndexOffset = 0, numSpellBookItems = #spellBook} end,
        GetSpellBookItemInfo = function(idx)
            local s = spellBook[idx]
            if not s then return nil end
            return {itemType = 1, spellID = s.id, name = s.name, iconID = 100000 + s.id, isPassive = false, isOffSpec = false}
        end,
    }
    env.C_UnitAuras = {
        GetAuraDataByIndex = function() return nil end,
        GetPlayerAuraBySpellID = function() return nil end,
    }
    env.C_Secrets = {ShouldAurasBeSecret = function() return inCombat end}
    env.GetNumTalentTabs = function() return 3 end
    env.GetTalentTabInfo = function(tab)
        local pts = opts.talents or {17, 34, 0}
        return "Tab" .. tab, nil, pts[tab] or 0
    end
    env.GetNumShapeshiftForms = function() return playerClass == "WARRIOR" and 3 or 0 end
    env.GetShapeshiftFormInfo = function(i)
        local ids = {2457, 71, 2458}
        return 132349, i == 3, true, ids[i]
    end
    env.GetTotemInfo = function(slot)
        if opts.secretTotems then return secretSentinel, "Totem", now, 60, secretSentinel end
        return false
    end

    local addon = {}
    for _, path in ipairs(tocFiles) do
        local chunk, err = loadfile(path)
        assert(chunk, "Load error in " .. path .. ": " .. tostring(err))
        setfenv(chunk, env)
        local ok, rerr = pcall(chunk, "TigerHUD", addon)
        assert(ok, "Exec error in " .. path .. ": " .. tostring(rerr))
    end

    local ctrl = {
        env = env,
        addon = addon,
        printed = printed,
        secret = secretSentinel,
        fire = function(ev, ...)
            for f in pairs(eventFrames) do
                if f._events[ev] and f._scripts.OnEvent then
                    f._scripts.OnEvent(f, ev, ...)
                end
            end
        end,
        tick = function(dt)
            now = now + dt
            for _, f in ipairs(allFrames) do
                if f._scripts.OnUpdate then f._scripts.OnUpdate(f, dt) end
            end
        end,
        setCombat = function(v) inCombat = v end,
        setTarget = function(exists, enemy, hp, hpMax)
            targetExists = exists
            targetEnemy = enemy ~= false
            targetHP = hp or 100
            targetHPMax = hpMax or 100
        end,
        setCooldown = function(id, start, dur, gcd)
            cooldowns[id] = {startTime = start, duration = dur, isOnGCD = gcd == true}
        end,
        addNameplate = function(u) nameplates[u] = true end,
        removeNameplate = function(u) nameplates[u] = nil end,
        setNow = function(t) now = t end,
        getNow = function() return now end,
    }
    return ctrl
end

-- =========================================================================
-- 3. TEST SUITE A: BLIZZARD NATIVE USER -> FULL BRONZE DEFAULT + ZERO TOUCHES
-- =========================================================================
do
    local c = makeEnv({
        class = "WARRIOR",
        talents = {17, 34, 0}, -- Fury Warrior
        learned = {[23881]=true, [1680]=true, [1240193]=true, [5308]=true, [1719]=true, [12292]=true, [6673]=true, [11597]=true, [6552]=true, [871]=true},
        spellNames = {[23881]="嗜血", [1680]="旋风斩", [1240193]="猛击", [5308]="斩杀", [1719]="鲁莽", [12292]="横扫攻击", [6673]="战斗怒吼", [11597]="破甲攻击", [6552]="拳击", [871]="盾墙"},
        spellBook = {
            {id=23881, name="嗜血"}, {id=1680, name="旋风斩"}, {id=1240193, name="猛击"},
            {id=5308, name="斩杀"}, {id=1719, name="鲁莽"}, {id=12292, name="横扫攻击"},
            {id=6673, name="战斗怒吼"}, {id=11597, name="破甲攻击"}, {id=6552, name="拳击"}, {id=871, name="盾墙"},
        },
        targetExists = true, targetEnemy = true,
    })
    c.fire("PLAYER_LOGIN")
    c.fire("PLAYER_ENTERING_WORLD")

    check(c.addon.DB.GetHUDMode() == "fullBronze", "Blizzard native defaults to fullBronze")
    check(c.addon.DB.Get("hud", "hideNativeFrames") == false, "hideNativeFrames defaults strictly to false")
    check(c.env.PlayerFrame:GetParent() == c.env.UIParent, "Zero touch on PlayerFrame by default")
    check(c.env.TargetFrame:GetParent() == c.env.UIParent, "Zero touch on TargetFrame by default")
    check(c.env.PlayerCastingBarFrame.showCastbar == true, "Zero touch on PlayerCastingBarFrame by default")
    check(c.env.Settings.categories["TigerHUD"] ~= nil, "Registered cleanly in native Blizzard ESC AddOns settings")
    check(c.env.TigerHUDFrame ~= nil and c.env.TigerHUDFrame:IsShown(), "Main HUD frame created and shown")
    check(c.env.TigerHUDFrame:GetWidth() == 720, "fullBronze width is 720px")
    check(c.env.TigerHUDFrame.fullLayer:IsShown(), "fullLayer shown in fullBronze")
    check(not c.env.TigerHUDFrame.monitorLayer:IsShown(), "monitorLayer hidden in fullBronze")

    -- Verify WoWSims 27-spec commit & Fury Warrior rotation + strict CD guard
    check(c.addon.RotationAdvisor.WOWSIMS_COMMIT == "97ea16a7", "WoWSims commit pinned to 97ea16a7")
    c.setCombat(true)
    c.fire("PLAYER_REGEN_DISABLED")
    c.tick(0.25)
    local st1 = c.addon.getRotationState()
    check(st1.specKey == "WARRIOR:fury", "Detected Fury Warrior spec")
    check(st1.recommendedID ~= nil, "Recommended spell active in combat")
    -- Put Bloodthirst (23881) on 6s real CD and verify it is NEVER recommended!
    c.setCooldown(23881, c.getNow(), 6.0, false)
    c.fire("SPELL_UPDATE_COOLDOWN")
    c.tick(0.25)
    local st2 = c.addon.getRotationState()
    check(st2.recommendedID ~= 23881, "Bloodthirst on real 6s CD must NOT be recommended")

    -- Verify Auto Multi-Target via NAME_PLATE_UNIT_ADDED
    c.addNameplate("nameplate1"); c.fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    c.addNameplate("nameplate2"); c.fire("NAME_PLATE_UNIT_ADDED", "nameplate2")
    c.tick(0.25)
    local st3 = c.addon.getRotationState()
    check(st3.effectiveMode == "aoe" and st3.enemyCount >= 2, "Auto multi-target switches to AOE at >=2 enemy nameplates")

    -- Verify combat-lockout OOC deferral when switching HUD mode in combat
    local combatSwitchOk = c.addon.DB.SetHUDMode("monitorOnly")
    check(combatSwitchOk == false, "SetHUDMode in combat returns false and queues OOC")
    check(c.env.TigerHUDFrame.activeMode == "fullBronze", "Active HUD mode stays untouched during combat")

    -- Drop combat -> queued switch to monitorOnly applies automatically!
    c.setCombat(false)
    c.fire("PLAYER_REGEN_ENABLED")
    local hud = c.env.TigerHUDFrame
    check(hud.activeMode == "monitorOnly", "OOC flush applies queued monitorOnly switch cleanly")

    -- Verify opt-in NativeBridge works ONLY in fullBronze when explicitly enabled, and restores in monitorOnly
    c.addon.DB.SetHUDMode("fullBronze")
    c.addon.DB.Set("hud", "hideNativeFrames", true)
    check(c.env.PlayerFrame:GetParent() ~= c.env.UIParent, "Opt-in NativeBridge hides PlayerFrame in fullBronze when no 3rd-party UF loaded")
    c.addon.DB.SetHUDMode("monitorOnly")
    check(c.env.PlayerFrame:GetParent() == c.env.UIParent, "Switching to monitorOnly cleanly restores Blizzard PlayerFrame")
    c.addon.DB.Set("hud", "hideNativeFrames", false)

    -- Verify all 9 classes x 27 specs exist in RotationAdvisor.ROTATIONS & SOURCES
    local specCount = 0
    for cls, specs in pairs(c.addon.RotationAdvisor.ROTATIONS) do
        for specSlug, rules in pairs(specs) do
            local specKey = cls .. ":" .. specSlug
            specCount = specCount + 1
            check(type(rules) == "table" and #rules > 0, "Non-empty WoWSims rules for " .. specKey)
            check(type(c.addon.RotationAdvisor.SOURCES[specKey]) == "string", "Provenance source recorded for " .. specKey)
        end
    end
    check(specCount == 27, "All 27 specs present in WoWSims RotationAdvisor (got " .. specCount .. ")")

    -- Verify LayoutEdit unlock overrides combatOrTarget alpha=0 so user can always drag HUD
    c.setTarget(false, false)
    c.addon.DB.Set("hud", "visibilityMode", "combatOrTarget")
    c.addon.refreshHUDVisibility()
    check(hud:GetAlpha() == 0, "combatOrTarget hides HUD (alpha=0) when idle OOC")
    c.addon.LayoutEdit.SetEditing(true)
    check(hud:GetAlpha() == 1, "LayoutEdit unlock forces alpha=1 so HUD is visible to drag")
    c.addon.LayoutEdit.SetEditing(false)
    c.addon.DB.Set("hud", "visibilityMode", "always")
    c.setTarget(true, true)
    c.addon.refreshHUDVisibility()
    check(hud:GetWidth() == 376, "monitorOnly default column width is 376px")
    check(not hud.fullLayer:IsShown(), "fullLayer hidden in monitorOnly")
    check(not hud.fullCastLayer:IsShown(), "fullCastLayer hidden in monitorOnly")
    check(not hud.fullExtrasLayer:IsShown(), "fullExtrasLayer hidden in monitorOnly")
    check(hud.monitorLayer:IsShown(), "monitorLayer shown in monitorOnly")
    check(hud.compactResource:IsShown() and hud.compactResource:GetWidth() == 376, "compactResource shown at 376px")

    -- Verify Luxthos/Lulu Unified Equal-Height Primary Row (Zone 3 & Zone 4 share exact same icon height!)
    local z3Tile = hud.zoneSlots.zone3[1]
    local z4Tile = hud.zoneSlots.zone4[1]
    if z3Tile.spellID and z4Tile.spellID then
        check(z3Tile.button:GetHeight() == z4Tile.button:GetHeight(), "Zone 3 & Zone 4 share identical icon height in monitorOnly")
        check(z3Tile.rim:IsShown() == false and z3Tile.flatBorder:IsShown() == true, "monitorOnly applies crisp flat WA border")
    end

    -- Verify Zone 1 & Zone 2 dock spec adapts cleanly to monitorOnly half-width
    local dL = c.addon.getHUDAuraDockSpec("left")
    local dR = c.addon.getHUDAuraDockSpec("right")
    check(dL.width == 184 and dR.width == 184 and dR.x == 192, "Zone 1/2 split 376px cleanly into 184px + 8px + 184px")

    -- Verify Width Slider (400px), Scale (1.20), Click-Through & Visibility Fade!
    c.addon.DB.Set("hud", "monitorWidth", 400)
    check(hud:GetWidth() == 400, "monitorWidth slider live-updates HUD width to 400px")
    c.addon.DB.Set("hud", "scale", 1.2)
    check(math.abs(hud:GetScale() - 1.2) < 0.001, "hudScale updates HUD scale to 1.20")
    c.addon.DB.Set("hud", "clickThrough", true)
    check(z3Tile.button:IsMouseEnabled() == false, "clickThrough disables mouse on skill tiles")
    c.addon.DB.Set("hud", "clickThrough", false)
    check(z3Tile.button:IsMouseEnabled() == true, "disabling clickThrough restores tile clicking")

    -- OOC Fade check
    c.setTarget(false, false)
    c.addon.DB.Set("hud", "visibilityMode", "fade")
    c.addon.DB.Set("hud", "oocAlpha", 0.30)
    c.addon.refreshHUDVisibility()
    check(math.abs(hud:GetAlpha() - 0.30) < 0.01, "OOC fade lowers HUD alpha to 0.30 when idle")
    c.setTarget(true, true)
    c.addon.refreshHUDVisibility()
    check(math.abs(hud:GetAlpha() - 1.0) < 0.01, "Selecting target instantly restores HUD alpha to 1.0")

    -- Swing Timer linear bar test in monitorOnly!
    c.addon.testSwingTimer()
    c.tick(0.3)
    check(hud.compactSwing.root:IsShown(), "Compact linear swing bar renders during swing in monitorOnly")
    check(hud.compactSwing.mainBar:GetValue() > 0, "Compact linear swing bar progresses smoothly")

    -- THUD1 Share String round-trip + tamper rejection!
    local exported = c.addon.DB.ExportHUDString()
    check(exported:match("^THUD1:[0-9A-F]+:") ~= nil, "ExportHUDString produces valid THUD1 checksum string")
    local badOk = c.addon.DB.ImportHUDString(exported .. "X")
    check(badOk == false, "Tampered THUD1 string rejected by Adler32 checksum")
    c.addon.DB.Set("hud", "scale", 0.85)
    local impOk = c.addon.DB.ImportHUDString(exported)
    check(impOk == true and math.abs(c.addon.DB.Get("hud", "scale") - 1.2) < 0.01, "Valid THUD1 import restores scale & zones")

    -- Test 3-Tab Config Shell + Theme switching (including DB.Set("theme", nil, ...)) + Slash commands
    c.env.SlashCmdList.TIGERHUD("")
    check(c.env.TigerHUDMainFrame ~= nil and c.env.TigerHUDMainFrame:IsShown(), "/thud opens Config Shell")
    c.addon.Shell.SelectPage("rot")
    c.addon.Shell.SelectPage("compat")
    c.addon.DB.Set("theme", nil, "tigerObsidian")
    c.addon.Theme.Set("tigerObsidian")
    check(c.addon.DB.Get("theme") == "tigerObsidian", "Theme persists cleanly via DB.Set('theme', nil, id)")
    c.env.SlashCmdList.TIGERHUD("diag")
    c.env.SlashCmdList.TIGERHUD("rot debug")
    check(#c.printed >= 3, "Diagnostics and /thud rot debug output cleanly")
end

-- =========================================================================
-- 4. TEST SUITE B: ELVUI + BARTENDER4 + MACRO REFLECTION + NATIVEBRIDGE LOCK
-- =========================================================================
do
    local c = makeEnv({
        class = "ROGUE",
        talents = {15, 36, 0}, -- Combat Rogue
        loadedAddons = {ElvUI = true, Bartender4 = true, Plater = true},
        learned = {[1752]=true, [5171]=true, [2098]=true, [13877]=true, [13750]=true, [1766]=true, [5277]=true},
        spellNames = {[1752]="邪恶攻击", [5171]="切割", [2098]="刺骨", [13877]="剑刃乱舞", [13750]="冲动", [1766]="脚踢", [5277]="闪避"},
        actions = {
            [1] = {"spell", 1752},   -- ElvUI Bar1 Button1 -> Sinister Strike
            [25] = {"macro", 7},     -- BT4 Button25 -> Macro #7 -> Eviscerate (2098)
            [30] = {"spell", 1766},  -- Dominos Button30 -> Kick (1766)
        },
        macros = {[7] = 2098},
        bindings = {
            ["CLICK ElvUI_Bar1Button1:LeftButton"] = "Q",
            ["CLICK BT4Button25:LeftButton"] = "SHIFT-E",
            ["CLICK DominosActionButton30:LeftButton"] = "F",
        },
        targetExists = true, targetEnemy = true, combo = 4,
    })

    -- Create mock 3rd-party action bar buttons (ElvUI / BT4 / Dominos)
    local elvBtn = c.env.CreateFrame("Button", "ElvUI_Bar1Button1", c.env.UIParent)
    elvBtn._state_action = 1
    local bt4Btn = c.env.CreateFrame("Button", "BT4Button1", c.env.UIParent)
    bt4Btn._state_action = 99
    local bt4Btn25 = c.env.CreateFrame("Button", "BT4Button25", c.env.UIParent)
    bt4Btn25._state_action = 25
    local domBtn1 = c.env.CreateFrame("Button", "DominosActionButton1", c.env.UIParent)
    domBtn1.action = 99
    local domBtn30 = c.env.CreateFrame("Button", "DominosActionButton30", c.env.UIParent)
    domBtn30.action = 30

    c.fire("PLAYER_LOGIN")
    c.fire("PLAYER_ENTERING_WORLD")
    c.tick(0.30)

    -- ElvUI detected -> auto monitorOnly + NativeBridge hard-locked OFF!
    check(c.addon.DB.GetHUDMode() == "monitorOnly", "ElvUI auto-selects monitorOnly Lulu/WA mode on first run")
    check(c.addon.ConflictGuard.AllowNativeBridge() == false, "ConflictGuard locks NativeBridge off when ElvUI loaded")

    -- Even if user forces fullBronze + hideNativeFrames=true, NativeBridge MUST NOT touch PlayerFrame!
    c.addon.DB.Set("hud", "hideNativeFrames", true)
    c.addon.DB.SetHUDMode("fullBronze")
    check(c.env.PlayerFrame:GetParent() == c.env.UIParent, "NativeBridge refuses to hide PlayerFrame while ElvUI is loaded")

    -- Switch back to monitorOnly and verify Rogue 5-segment horizontal combo bar + topStripHeight clearance!
    c.addon.DB.SetHUDMode("monitorOnly")
    local dL = c.addon.getHUDAuraDockSpec("left")
    check(dL.y == 14, "Rogue monitorOnly reserves 10px topStripHeight + 4px gap for horizontal combo bar")
    check(c.env.TigerHUDFrame.compactCombo and c.env.TigerHUDFrame.compactCombo:IsShown(), "Rogue compact 5-segment combo bar visible in monitorOnly")

    -- Verify KeyBindings v2 reflected ElvUI ("Q"), BT4 Macro ("s-E"), and Dominos ("F")!
    c.addon.HUDKeyBindings.markDirty()
    c.tick(0.30)
    local foundQ, foundMacroSE, foundDomF = false, false, false
    for _, slot in ipairs(c.env.TigerHUDFrame.slots) do
        if slot.spellID == 1752 and slot.hotkey:GetText() == "Q" then foundQ = true end
        if slot.spellID == 2098 and slot.hotkey:GetText() == "s-E" then foundMacroSE = true end
        if slot.spellID == 1766 and slot.hotkey:GetText() == "F" then foundDomF = true end
    end
    check(foundQ, "KeyBindings v2 reflects ElvUI button hotkey 'Q'")
    check(foundMacroSE, "KeyBindings v2 unwraps Bartender4 macro spell and reflects 's-E'")
    check(foundDomF, "KeyBindings v2 reflects Dominos button hotkey 'F'")
end

-- =========================================================================
-- 5. TEST SUITE C: TIGERUI COEXISTENCE & READ-ONLY SLOT IMPORT + SHAMAN SECRETS
-- =========================================================================
do
    local c = makeEnv({
        class = "SHAMAN",
        talents = {0, 41, 10},
        loadedAddons = {TigerUI = true},
        secretTotems = true,
        learned = {[17364]=true, [8042]=true, [8050]=true, [324]=true},
        spellNames = {[17364]="风暴打击", [8042]="大地震击", [8050]="烈焰震击", [324]="闪电之盾"},
    })
    -- Seed mock TigerUI SavedVariables (read-only source)
    local origZ3 = {17364, 8042}
    c.env.TigerUIAccountDB = {
        hud = {
            version = 1,
            characters = {
                ["Player-1234-0000ABCD"] = {
                    enabled = true,
                    specs = {
                        ["SHAMAN:enhancement"] = {
                            zone2 = {8050}, zone3 = origZ3, zone4 = {}, zone5 = {}, zone6 = {}, customized = true,
                        },
                    },
                },
            },
        },
        buffWatch = {
            version = 2,
            characters = {
                ["Player-1234-0000ABCD"] = {324, enabled = true, kinds = {[324] = "maintain"}},
            },
        },
    }
    c.fire("PLAYER_LOGIN")
    c.fire("PLAYER_ENTERING_WORLD")

    local scan = c.addon.ConflictGuard.Scan()
    check(scan.tigerUILoaded == true and scan.tigerUIHUDActive == true, "Detects active TigerUI HUD coexistence")
    check(c.addon.ConflictGuard.CanImportFromTigerUI() == true, "Detects importable TigerUI character zones")
    local impOk, impMsg = c.addon.ConflictGuard.ImportSlotsFromTigerUI()
    check(impOk == true, "Read-only import from TigerUI succeeds: " .. tostring(impMsg))
    local zInfo = c.addon.getHUDZones()
    check(zInfo.zones.zone3[1] == 17364 and zInfo.zones.zone3[2] == 8042, "Imported TigerUI Zone 3 spells accurately")
    check(zInfo.zones.zone1[1] == 324, "Imported TigerUI Zone 1 buff accurately")
    check(c.env.TigerUIAccountDB.hud.characters["Player-1234-0000ABCD"].specs["SHAMAN:enhancement"].zone3 == origZ3, "TigerUIAccountDB untouched (strictly read-only)")

    -- Shaman monitorOnly reserves 30px topStripHeight for compact 4-slot totem bar without secret errors
    c.addon.DB.SetHUDMode("monitorOnly")
    local dL = c.addon.getHUDAuraDockSpec("left")
    check(dL.y == 34, "Shaman monitorOnly reserves 30px topStripHeight + 4px gap for compact totem strip")
end

-- =========================================================================
-- SUMMARY
-- =========================================================================
print(string.format("TigerHUD verify_addon.lua: %d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end
