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

    local playerAuras = opts.playerAuras or {}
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
        function f:SetTextInsets() end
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
        if type(a) == "string" and type(b) == "function" then
            hookRegistry[a] = hookRegistry[a] or {}
            table.insert(hookRegistry[a], b)
            local orig = env[a]
            env[a] = function(...)
                if type(orig) == "function" then orig(...) end
                b(...)
            end
        elseif type(a) == "table" and type(b) == "string" and type(c) == "function" then
            local orig = a[b]
            a[b] = function(...)
                if type(orig) == "function" then orig(...) end
                c(...)
            end
        end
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
            local offSpec = false
            if s.nilOffSpec then offSpec = nil end
            return {itemType = s.itemType or 1, spellID = s.id, name = s.name, iconID = 100000 + (s.id or 0), isPassive = s.isPassive == true, isOffSpec = offSpec}
        end,
    }
    env.C_UnitAuras = {
        GetAuraDataByIndex = function() return nil end,
        GetPlayerAuraBySpellID = function(id) return playerAuras[id] end,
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
        setPlayerAura = function(id, aura) playerAuras[id] = aura end,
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

    -- Verify Shaman clickThrough disables totem flyout handle mouse safely OOC
    c.addon.DB.Set("hud", "clickThrough", true)
    if c.env.TigerHUDFrame.totemFlyouts then
        check(c.env.TigerHUDFrame.totemFlyouts[1].handle:IsMouseEnabled() == false, "clickThrough disables Shaman totem flyout mouse")
    end
    c.addon.DB.Set("hud", "clickThrough", false)
end

-- =========================================================================
-- 6. TEST SUITE D: REGRESSION TESTS FOR ZONE 1/2 VISUALS, SWING BAR, COMBO POOL, NATIVEBRIDGE & LAYOUT
-- =========================================================================
do
    local c = makeEnv({
        class = "WARRIOR",
        talents = {17, 34, 0},
        learned = {[23881]=true, [1680]=true, [1240193]=true, [5308]=true, [1719]=true, [12292]=true, [6673]=true, [11597]=true, [6552]=true, [871]=true, [772]=true, [1160]=true, [78]=true, [845]=true, [2687]=true, [100]=true},
        spellNames = {[23881]="嗜血", [1680]="旋风斩", [1240193]="猛击", [5308]="斩杀", [1719]="鲁莽", [12292]="横扫攻击", [6673]="战斗怒吼", [11597]="破甲攻击", [6552]="拳击", [871]="盾墙", [772]="撕裂", [1160]="挫志怒吼", [78]="英勇打击", [845]="顺劈斩", [2687]="血性狂暴", [100]="冲锋"},
        spellBook = {
            {id=99999, name="FlyoutPlaceholder", nilOffSpec=true},
            {id=23881, name="嗜血"}, {id=1680, name="旋风斩"}, {id=1240193, name="猛击"},
            {id=5308, name="斩杀"}, {id=1719, name="鲁莽"}, {id=12292, name="横扫攻击"},
            {id=6673, name="战斗怒吼"}, {id=11597, name="破甲攻击"}, {id=6552, name="拳击"},
            {id=871, name="盾墙"}, {id=772, name="撕裂"}, {id=1160, name="挫志怒吼"},
            {id=78, name="英勇打击"}, {id=845, name="顺劈斩"}, {id=2687, name="血性狂暴"}, {id=100, name="冲锋"},
        },
        actions = {[1] = {"spell", 23881}},
        targetExists = true, targetEnemy = true,
    })
    local ab1 = c.env.CreateFrame("Button", "ActionButton1", c.env.UIParent)
    ab1:SetAttribute("action", 1)

    c.fire("PLAYER_LOGIN")
    c.fire("PLAYER_ENTERING_WORLD")

    -- D1. ClassInfo.isSpellLearned resilience when spellbook contains nil isOffSpec entries + nil name
    check(c.addon.ClassInfo.isSpellLearned(23881) == true, "ClassInfo.isSpellLearned resolves name and skips nil isOffSpec items")

    -- D2. Zone 2 (TargetDebuffZone) MUST NOT double-scale or double-alpha, and syncTargetDebuffVisuals MUST NOT error
    local hud = c.env.TigerHUDFrame
    local z2 = c.addon.getTargetDebuffZoneFrame()
    c.addon.DB.Set("hud", "scale", 1.25)
    c.addon.DB.Set("hud", "visibilityMode", "fade")
    c.addon.DB.Set("hud", "oocAlpha", 0.35)
    local syncOK = pcall(c.addon.syncTargetDebuffVisuals, 1.25, 0.35)
    check(syncOK == true, "syncTargetDebuffVisuals executes cleanly without calling undefined syncVisibility")
    check(z2:GetScale() == 1, "Zone 2 child of HUD keeps local scale=1 (no scale^2 double scaling)")
    check(z2:GetAlpha() == 1, "Zone 2 child of HUD keeps local alpha=1 with hostile target (no alpha^2 darkening)")
    c.setTarget(false, false)
    c.addon.syncTargetDebuffVisuals(1.25, 0.35)
    check(z2:GetAlpha() == 0, "Zone 2 hides cleanly (alpha=0) when target cleared")
    c.setTarget(true, true)
    c.addon.DB.Set("hud", "visibilityMode", "always")
    c.addon.DB.Set("hud", "scale", 1.0)

    -- D3. Zone 1 setHUDZoneSlot multi-return bug fix + smart default kind + proc kind preserved in THUD1 codec + flatSkin in monitorOnly
    local z1Ok, z1Reason = c.addon.setHUDZoneSlot("zone1", 1, 6673)
    check(z1Ok == true and z1Reason == nil, "setHUDZoneSlot('zone1', ...) returns clean (true, nil), never '增益模块不可用'")
    check(c.addon.getBuffWatchKind(6673) == "maintain", "Long class buff Battle Shout (6673) smart-defaults to maintain")
    c.addon.setHUDZoneSlot("zone1", 2, 12292)
    check(c.addon.getBuffWatchKind(12292) == "proc", "Short class buff Sweeping Strikes (12292) smart-defaults to proc")
    c.addon.toggleBuffWatchKind(12292)
    check(c.addon.getBuffWatchKind(12292) == "maintain", "toggleBuffWatchKind switches Zone 1 entry from proc to maintain")
    c.addon.toggleBuffWatchKind(12292)
    check(c.addon.getBuffWatchKind(12292) == "proc", "toggleBuffWatchKind flips back to proc")
    local thudStr = c.addon.DB.ExportHUDString()
    check(thudStr:find("z1k=", 1, true) ~= nil, "THUD1 export encodes z1k proc/maintain metadata")
    c.addon.toggleBuffWatchKind(12292) -- flip to maintain before testing import restore
    check(c.addon.getBuffWatchKind(12292) == "maintain", "toggleBuffWatchKind sets maintain before THUD1 import")
    local impOk = c.addon.DB.ImportHUDString(thudStr)
    check(impOk == true and c.addon.getBuffWatchKind(12292) == "proc", "THUD1 import restores Zone 1 proc kind accurately")

    -- D4. Monitor-Only flatSkin on Zone 1 & Zone 2 + overflow clamp on 8+8 spells at 320px width
    c.addon.DB.SetHUDMode("monitorOnly")
    check(z2.tiles[1].flatBorder:IsShown() == true and z2.tiles[1].border:IsShown() == false, "Zone 2 uses crisp flat obsidian border in monitorOnly")
    check(c.env.TigerHUDBuffMonitor.tiles[1].flatBorder:IsShown() == true, "Zone 1 uses crisp flat obsidian border in monitorOnly")

    c.addon.importHUDZonesTable({
        zone3 = {23881, 1680, 1240193, 5308, 78, 845, 772, 1160},
        zone4 = {1719, 12292, 6673, 11597, 2687, 100, 6552, 871},
    })
    c.addon.DB.Set("hud", "monitorWidth", 320)
    local firstX = hud.zoneSlots.zone3[1].button._points[1].x
    local lastBtn = hud.zoneSlots.zone4[8].button
    local lastRight = lastBtn._points[1].x + lastBtn:GetWidth()
    check(firstX >= 0 and lastRight <= 320, "computeMonitorRowLayout clamps 8+8 tiles strictly inside 320px column (got " .. firstX .. ".." .. lastRight .. ")")

    -- D5. SwingTimer linear bar resets cleanly on combat exit in monitorOnly (never freezes!)
    c.setCombat(true)
    c.fire("PLAYER_REGEN_DISABLED")
    c.fire("PLAYER_ENTER_COMBAT")
    c.tick(0.5)
    check(hud.compactSwing.mainBar:GetValue() > 0, "Linear swing bar progresses during melee combat")
    c.setCombat(false)
    c.fire("PLAYER_LEAVE_COMBAT")
    c.fire("PLAYER_REGEN_ENABLED")
    c.tick(0.1)
    check(hud.compactSwing.mainBar:GetValue() == 0, "Linear swing bar resets to 0 after leaving combat")
    check(hud.compactSwing.spark:IsShown() == false, "Linear swing bar hides spark after leaving combat")
    check(hud.compactSwing.timeText:IsShown() == false, "Linear swing bar hides countdown text after leaving combat")

    -- D6. NativeBridge restores Blizzard PlayerCastingBarFrame when showCastbars is unchecked in fullBronze
    c.addon.DB.SetHUDMode("fullBronze")
    c.addon.DB.Set("hud", "hideNativeFrames", true)
    check(c.env.PlayerCastingBarFrame.showCastbar == false, "NativeBridge hides Blizzard castbar when fullBronze + hideNativeFrames + showCastbars")
    c.addon.DB.Set("hud", "showCastbars", false)
    check(c.env.PlayerCastingBarFrame.showCastbar == true, "NativeBridge restores Blizzard castbar when user disables TigerHUD self-drawn castbars")
    c.addon.DB.Set("hud", "showCastbars", true)
    c.addon.DB.Set("hud", "hideNativeFrames", false)

    -- D7. /thud off hides docked BuffMonitor cleanly and restores on re-enable
    c.addon.DB.SetHUDMode("off")
    check(not c.env.TigerHUDBuffMonitor:IsShown(), "Docked BuffMonitor hides cleanly when HUD mode is set to 'off'")
    c.addon.DB.SetHUDMode("monitorOnly")
    check(c.env.TigerHUDBuffMonitor:IsShown(), "Docked BuffMonitor shows again when HUD re-enabled")

    -- D8. LayoutEdit entering combat immediately hides HUD & BuffMonitor drag handles
    c.addon.LayoutEdit.SetEditing(true)
    check(hud.handle:IsShown() and c.env.TigerHUDBuffMonitor.handle:IsShown(), "LayoutEdit shows both HUD and BuffMonitor drag handles")
    c.setCombat(true)
    c.fire("PLAYER_REGEN_DISABLED")
    check(not hud.handle:IsShown() and not c.env.TigerHUDBuffMonitor.handle:IsShown(), "Entering combat immediately hides drag handles")
    c.setCombat(false)
    c.fire("PLAYER_REGEN_ENABLED")

    -- D9. RotationAdvisor ActionButtonDown Safe.call2 intent backup catches Secret combat casts
    c.setCombat(true)
    c.fire("PLAYER_REGEN_DISABLED")
    c.env.ActionButtonDown(1) -- Bloodthirst (23881)
    c.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", c.secret)
    c.tick(0.25)
    local stIntent = c.addon.getRotationState()
    check(stIntent.recommendedID ~= 23881, "ActionButtonDown intent backup records shadow CD when UNIT_SPELLCAST_SUCCEEDED spellID is Secret")
    check(type(stIntent.aplSource) == "string" and stIntent.aplSource:find("wowsims/forever", 1, true) ~= nil, "getRotationState exposes aplSource with WoWSims provenance")
    c.setCombat(false)
    c.fire("PLAYER_REGEN_ENABLED")
    -- D10. Verify all 5 focused single-module pages mount cleanly (zones / appearance / rot / widgets / compat)
    c.addon.Shell.Open("rot")
    local rotPage = c.env.TigerHUDMainFrame.viewport._children[1]
    check(rotPage and rotPage.statSpecVal and rotPage.statSpecVal:GetText():find("狂暴", 1, true) ~= nil,
        "Rot page displays clean localized spec label in status summary box")
    c.addon.Shell.Open("widgets")
    local widgetsPage = c.env.TigerHUDMainFrame.viewport._children[2]
    check(widgetsPage and widgetsPage.swingEnabled and widgetsPage.totemStyleSeg == nil,
        "Widgets page mounts swing/CC/class widgets and hides Shaman-only totem setting for Warrior")
    c.addon.Shell.Open("appearance")
    local appearancePage = c.env.TigerHUDMainFrame.viewport._children[3]
    check(appearancePage and appearancePage.scaleRow and appearancePage.themeSeg ~= nil,
        "Appearance page mounts scale, width, visibility, theme & display toggles cleanly")
    c.addon.Shell.Open("zones")
    local zonesPage = c.env.TigerHUDMainFrame.viewport._children[4]
    check(zonesPage and zonesPage.pageLabel and zonesPage.pageLabel:GetText() == "1/2",
        "Zones page paginates 16 learned spells cleanly across 2 pages (12 per page)")
    zonesPage.nextPageBtn:Click()
    check(zonesPage.pageLabel:GetText() == "2/2", "Zones page next-page button advances to page 2/2")
    c.addon.Shell.Open("compat")
    local compatPage = c.env.TigerHUDMainFrame.viewport._children[5]
    check(compatPage and compatPage.importTigerBtn and not compatPage.importTigerBtn:IsShown(),
        "Profiles page hides TigerUI migration block when TigerUI data is absent")

    -- D11. Scale-invariant drag persistence (scaled HUD at 1.25 stays pinned to screen center)
    c.addon.DB.Set("hud", "scale", 1.25)
    c.addon.LayoutEdit.SetEditing(true)
    hud.handle._scripts.OnDragStart()
    hud.handle._scripts.OnDragStop()
    local savedX = c.env.TigerHUDAccountDB.hud.characters["Player-1234-0000ABCD"].x
    local savedY = c.env.TigerHUDAccountDB.hud.characters["Player-1234-0000ABCD"].y
    -- Mock GetCenter returns (960, 340) for both frame & UIParent -> at scale 1.25: (960*1.25-960, 340*1.25-340) = (240, 85)
    check(math.abs(savedX - 240) < 0.01 and math.abs(savedY - 85) < 0.01,
        "finishDrag saves scale-invariant UIParent-space offsets (got " .. tostring(savedX) .. "," .. tostring(savedY) .. ")")
    c.addon.LayoutEdit.SetEditing(false)
    c.addon.resetHUDPosition()
    c.addon.DB.Set("hud", "scale", 1.0)
end

-- =========================================================================
-- 7. TEST SUITE E: ROTATION ADVISOR PROC GATING, EXCLUSIVE BUFFS, RAID BUFFS & COMBO POOLING
-- =========================================================================
do
    -- E1. Fire Mage: Raid Arcane Brilliance (23028) satisfies Arcane Intellect (1459) OOC + Pyroblast overlay-only in combat
    local fm = makeEnv({
        class = "MAGE",
        talents = {0, 41, 10},
        learned = {[1459]=true, [6117]=true, [11366]=true, [2136]=true, [2948]=true, [133]=true},
        spellNames = {[1459]="奥术智慧", [6117]="魔甲术", [11366]="炎爆术", [2136]="火焰冲击", [2948]="灼烧", [133]="火球术"},
        playerAuras = {
            [23028] = {spellId = 23028, duration = 3600, expirationTime = 4600}, -- Arcane Brilliance (raid buff family!)
            [6117]  = {spellId = 6117,  duration = 1800, expirationTime = 2800}, -- Mage Armor
        },
        targetExists = true, targetEnemy = true,
    })
    fm.fire("PLAYER_LOGIN")
    fm.fire("PLAYER_ENTERING_WORLD")
    fm.addon.DB.Set("hud", "rotationOnlyOnHUD", false) -- evaluate global APL directly!
    -- OOC check (aurasAreReadable() == true): Arcane Brilliance + Mage Armor active -> MUST NOT nag for AI (1459) or Mage Armor (6117)!
    local oocChosen = fm.addon.RotationAdvisor.Evaluate()
    check(oocChosen == nil or (oocChosen.id ~= 1459 and oocChosen.id ~= 6117),
        "OOC raid Arcane Brilliance (23028) satisfies Arcane Intellect (1459) via rank family")
    -- Now remove Arcane Brilliance -> OOC MUST recommend Arcane Intellect (1459)!
    fm.setPlayerAura(23028, nil)
    local oocMissing = fm.addon.RotationAdvisor.Evaluate()
    check(oocMissing ~= nil and oocMissing.id == 1459, "OOC recommends Arcane Intellect when raid buff is absent")
    fm.setPlayerAura(23028, {spellId = 23028, duration = 3600, expirationTime = 4600})
    fm.addon.RotationAdvisor.Evaluate() -- syncs shadowSelfBuff before combat

    -- Combat check: Pyroblast MUST NOT fire without Hot Streak overlay, MUST fire with overlay
    fm.setCombat(true)
    fm.fire("PLAYER_REGEN_DISABLED")
    fm.tick(0.25)
    local stNoProc = fm.addon.getRotationState()
    check(stNoProc.recommendedID == 2136, "Fire Mage recommends Fire Blast (2136), NOT Pyroblast, without Hot Streak proc (got " .. tostring(stNoProc.recommendedID) .. ")")

    fm.fire("SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", 11366)
    fm.tick(0.25)
    local stWithProc = fm.addon.getRotationState()
    check(stWithProc.recommendedID == 11366, "Fire Mage immediately recommends Pyroblast when overlay glow triggers")

    -- Verify Frost Mage Zone 4/5 preset ID collision fixed (12472 Cold Snap in Z4, 11958 Ice Block in Z5)
    local frostPreset = fm.addon.TalentSpecs.PRESETS.MAGE.frost
    check(frostPreset.zone4[1].id == 12472 and frostPreset.zone4[1].en == "Cold Snap", "Frost Mage Zone 4 has Cold Snap (12472)")
    check(frostPreset.zone5[1].id == 11958 and frostPreset.zone5[1].en == "Ice Block", "Frost Mage Zone 5 has Ice Block (11958)")

    -- E2. Retribution Paladin: Seal of Command + Seal of Righteousness MUST NOT ping-pong (BOTH OOC real aura AND in-combat shadow ledger!)
    local ret = makeEnv({
        class = "PALADIN",
        talents = {0, 0, 51},
        learned = {[19740]=true, [20375]=true, [21084]=true, [20271]=true, [679]=true, [407632]=true},
        spellNames = {[19740]="力量祝福", [20375]="命令圣印", [21084]="正义圣印", [20271]="审判", [679]="神圣打击", [407632]="正义之锤"},
        playerAuras = {
            [25782] = {spellId = 25782, duration = 900, expirationTime = 1900}, -- Greater Blessing of Might
            [20375] = {spellId = 20375, duration = 30,  expirationTime = 1030}, -- Seal of Command active
        },
        targetExists = true, targetEnemy = true,
    })
    ret.fire("PLAYER_LOGIN")
    ret.fire("PLAYER_ENTERING_WORLD")
    ret.addon.DB.Set("hud", "rotationOnlyOnHUD", false)
    -- OOC real-aura check: Greater BoM + Seal of Command active -> MUST NOT ping-pong to Seal of Righteousness (21084)!
    local retOOC = ret.addon.RotationAdvisor.Evaluate()
    check(retOOC == nil or (retOOC.id ~= 19740 and retOOC.id ~= 20375 and retOOC.id ~= 21084),
        "OOC Ret Paladin with Seal of Command active does NOT ping-pong to Seal of Righteousness")
    -- In-combat shadow-ledger check: cast Seal of Command (20375) in combat -> MUST proceed to Judgement (20271), NEVER ping-pong to 21084!
    ret.setCombat(true)
    ret.fire("PLAYER_REGEN_DISABLED")
    ret.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c-seal", 20375)
    ret.tick(0.25)
    local stRet = ret.addon.getRotationState()
    check(stRet.recommendedID == 20271, "Combat Ret Paladin shadow ledger with Seal of Command recommends Judgement (20271), NOT Seal of Righteousness (got " .. tostring(stRet.recommendedID) .. ")")

    -- E3. Elemental Shaman: Water Shield + Lightning Shield MUST NOT ping-pong (BOTH OOC real aura AND in-combat shadow ledger!)
    local ele = makeEnv({
        class = "SHAMAN",
        talents = {41, 0, 10},
        learned = {[408510]=true, [324]=true, [421]=true, [403]=true},
        spellNames = {[408510]="水之护盾", [324]="闪电之盾", [421]="闪电链", [403]="闪电箭"},
        spellBook = {
            {id=408510, name="水之护盾"}, {id=324, name="闪电之盾"},
            {id=421, name="闪电链"}, {id=403, name="闪电箭"},
        },
        playerAuras = {
            [408510] = {spellId = 408510, duration = 600, expirationTime = 1600}, -- Water Shield active
        },
        targetExists = true, targetEnemy = true,
    })
    ele.fire("PLAYER_LOGIN")
    ele.fire("PLAYER_ENTERING_WORLD")
    ele.addon.DB.Set("hud", "rotationOnlyOnHUD", false)
    local eleOOC = ele.addon.RotationAdvisor.Evaluate()
    check(eleOOC == nil or (eleOOC.id ~= 408510 and eleOOC.id ~= 324),
        "OOC Elemental Shaman with Water Shield active does NOT ping-pong to Lightning Shield")
    ele.setCombat(true)
    ele.fire("PLAYER_REGEN_DISABLED")
    ele.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c-ws", 408510)
    ele.tick(0.25)
    local stEle = ele.addon.getRotationState()
    check(stEle.recommendedID == 421, "Combat Elemental Shaman shadow ledger with Water Shield recommends Chain Lightning (421), NOT Lightning Shield (got " .. tostring(stEle.recommendedID) .. ")")

    -- E4. Rogue ComboPoints frame pooling (zero frame leak across monitorWidth slider drags) + Keybind ':Keybind' & punctuation
    local rog = makeEnv({
        class = "ROGUE",
        talents = {15, 36, 0},
        loadedAddons = {ElvUI = true},
        learned = {[1752]=true, [2098]=true},
        spellNames = {[1752]="邪恶攻击", [2098]="刺骨"},
        actions = {[13] = {"spell", 1752}},
        bindings = {["CLICK ElvUI_Bar2Button1:Keybind"] = "SHIFT-`"},
        targetExists = true, targetEnemy = true, combo = 3,
    })
    local elvBar2Btn1 = rog.env.CreateFrame("Button", "ElvUI_Bar2Button1", rog.env.UIParent)
    elvBar2Btn1._state_action = 13
    rog.fire("PLAYER_LOGIN")
    rog.fire("PLAYER_ENTERING_WORLD")
    rog.tick(0.30)
    local initChildren = #rog.env.TigerHUDFrame.compactCombo._children
    for _, w in ipairs({320, 344, 376, 408, 440, 376}) do
        rog.addon.DB.Set("hud", "monitorWidth", w)
    end
    check(#rog.env.TigerHUDFrame.compactCombo._children == initChildren, "ComboPoints reuses pooled frames with zero leak across width drags (" .. initChildren .. " children)")
    local foundBacktick = false
    for _, slot in ipairs(rog.env.TigerHUDFrame.slots) do
        if slot.spellID == 1752 and slot.hotkey:GetText() == "s-`" then foundBacktick = true end
    end
    check(foundBacktick, "KeyBindings v2 supports ElvUI Bar2 :Keybind action and formats 'SHIFT-`' as 's-`'")

    -- E5. Movable standalone recommended-spell badge (default above center orb + LayoutEdit drag/scale/combat/reset)
    local bw = makeEnv({
        class = "WARRIOR",
        talents = {17, 34, 0},
        learned = {[23881]=true, [1680]=true, [6673]=true},
        spellNames = {[23881]="嗜血", [1680]="旋风斩", [6673]="战斗怒吼"},
        targetExists = false, targetEnemy = false,
    })
    bw.fire("PLAYER_LOGIN")
    bw.fire("PLAYER_ENTERING_WORLD")
    bw.addon.DB.Set("hud", "rotationShowBadge", true)
    local hudW = bw.env.TigerHUDFrame
    local badgeW = hudW.rotationControls.badge
    check(badgeW ~= nil, "Standalone rotation badge frame exists on HUD")
    check(not badgeW:IsShown(), "Badge stays hidden OOC with no target when locked")
    check(not badgeW:IsMouseEnabled(), "Badge is click-through (mouse disabled) when locked")
    check(badgeW.label._points[1] and badgeW.label._points[1].p == "BOTTOM" and badgeW.label._points[1].rp == "TOP",
        "Badge spell label sits above badge so it never overlaps center orb")

    -- Enter LayoutEdit mode OOC with no target -> badge preview force-shown above orb (Warrior clears stance crest at +26)
    bw.addon.LayoutEdit.SetEditing(true)
    check(badgeW:IsShown(), "LayoutEdit shows standalone badge preview OOC with no target")
    check(badgeW:IsMouseEnabled(), "LayoutEdit enables mouse for dragging badge")
    check(badgeW.dragOverlay and badgeW.dragOverlay:IsShown(), "LayoutEdit shows drag overlay cue on badge")
    local ptW = badgeW._points[1]
    check(ptW and ptW.p == "BOTTOM" and ptW.rel == hudW.primary and ptW.rp == "TOP" and ptW.y == 26,
        "Warrior fullBronze default badge sits above center orb clearing stance crest (y=26, got " .. tostring(ptW and ptW.y) .. ")")

    -- Top swing countdown text pushes default badge higher if needed
    bw.addon.DB.Set("hud", "swingTimePos", "top")
    bw.addon.DB.Set("hud", "swingTimeSize", 18)
    ptW = badgeW._points[1]
    check(ptW and ptW.rel == hudW.primary and ptW.y == 28,
        "Badge clears top-anchored 18px swing countdown above orb (y=28, got " .. tostring(ptW and ptW.y) .. ")")
    bw.addon.DB.Set("hud", "swingTimePos", "bottom")

    -- MonitorOnly mode places default badge centered above HUD & lifts HUD drag handle clear of it
    bw.addon.DB.SetHUDMode("monitorOnly")
    local ptMon = badgeW._points[1]
    check(ptMon and ptMon.p == "BOTTOM" and ptMon.rel == hudW and ptMon.rp == "TOP" and ptMon.y == 54,
        "monitorOnly default badge sits centered above HUD (y=54, got " .. tostring(ptMon and ptMon.y) .. ")")
    local ptHandle = hudW.handle._points[1]
    check(ptHandle and ptHandle.y == 116, "monitorOnly HUD handle clears standalone badge during LayoutEdit (y=116)")
    bw.addon.DB.SetHUDMode("fullBronze")

    -- Drag badge at HUD scale 1.2 -> saves scale-invariant offset & preserves screen position across scale change
    bw.addon.DB.Set("hud", "scale", 1.2)
    badgeW.GetCenter = function() return 900, 450 end
    if badgeW._scripts.OnDragStart then badgeW._scripts.OnDragStart(badgeW) end
    if badgeW._scripts.OnDragStop then badgeW._scripts.OnDragStop(badgeW) end
    local savedX = bw.addon.DB.Get("hud", "rotationBadgeX")
    local savedY = bw.addon.DB.Get("hud", "rotationBadgeY")
    check(math.abs((savedX or 0) - 120) < 0.01 and math.abs((savedY or 0) - 200) < 0.01,
        "Badge drag saves scale-invariant UIParent offset (expected 120,200 got " .. tostring(savedX) .. "," .. tostring(savedY) .. ")")
    local ptDragged = badgeW._points[1]
    check(ptDragged and ptDragged.p == "CENTER" and ptDragged.rel == bw.env.UIParent
        and math.abs(ptDragged.x - 100) < 0.01 and math.abs(ptDragged.y - (200 / 1.2)) < 0.01,
        "Dragged badge anchors to UIParent scaled by HUD scale 1.2")

    -- Scale change to 0.8 keeps badge at exact same screen position
    bw.addon.DB.Set("hud", "scale", 0.8)
    local ptRescaled = badgeW._points[1]
    check(ptRescaled and ptRescaled.rel == bw.env.UIParent
        and math.abs(ptRescaled.x - 150) < 0.01 and math.abs(ptRescaled.y - 250) < 0.01,
        "HUD scale change preserves dragged badge screen coordinates (150,250)")

    -- Config page shows conditional Reset button when custom badge position is saved
    bw.addon.Shell.Open("rot")
    local rotPage = bw.env.TigerHUDMainFrame.viewport._children[1]
    check(rotPage and rotPage.rotBadgeResetBtn and rotPage.rotBadgeResetBtn:IsShown(),
        "Rotation config page shows Reset Position button when badge has custom coordinates")

    -- Entering combat immediately locks badge & disables mouse
    bw.setCombat(true)
    bw.fire("PLAYER_REGEN_DISABLED")
    check(not badgeW:IsMouseEnabled(), "Entering combat immediately disables badge mouse (click-through)")
    check(not badgeW.dragOverlay:IsShown(), "Entering combat immediately hides badge drag overlay")
    bw.setCombat(false)
    bw.fire("PLAYER_REGEN_ENABLED")

    -- LayoutEdit.ResetAll snaps badge cleanly back above center orb & hides Reset button
    bw.addon.LayoutEdit.SetEditing(true)
    bw.addon.LayoutEdit.ResetAll()
    check(not bw.addon.hasCustomRotationBadgePosition(), "LayoutEdit.ResetAll clears custom badge coordinates")
    local ptReset = badgeW._points[1]
    check(ptReset and ptReset.p == "BOTTOM" and ptReset.rel == hudW.primary and ptReset.rp == "TOP" and ptReset.y == 26,
        "LayoutEdit.ResetAll snaps badge back above center orb")
    check(not rotPage.rotBadgeResetBtn:IsShown(), "Resetting badge hides Reset Position button on config page")

    -- Right-click in LayoutEdit mode also resets custom position
    if badgeW._scripts.OnDragStart then badgeW._scripts.OnDragStart(badgeW) end
    if badgeW._scripts.OnDragStop then badgeW._scripts.OnDragStop(badgeW) end
    check(bw.addon.hasCustomRotationBadgePosition(), "Re-dragging badge sets custom position again")
    if badgeW._scripts.OnMouseUp then badgeW._scripts.OnMouseUp(badgeW, "RightButton") end
    check(not bw.addon.hasCustomRotationBadgePosition(), "Right-click on badge in LayoutEdit resets position to default")
    bw.addon.LayoutEdit.SetEditing(false)

    -- Non-Warrior (Mage) default badge sits cleanly at +14 above center orb
    local bm = makeEnv({class = "MAGE", talents = {0, 0, 51}})
    bm.fire("PLAYER_LOGIN")
    bm.fire("PLAYER_ENTERING_WORLD")
    bm.addon.DB.Set("hud", "rotationShowBadge", true)
    bm.addon.LayoutEdit.SetEditing(true)
    local ptM = bm.env.TigerHUDFrame.rotationControls.badge._points[1]
    check(ptM and ptM.p == "BOTTOM" and ptM.rel == bm.env.TigerHUDFrame.primary and ptM.rp == "TOP" and ptM.y == 14,
        "Non-Warrior (Mage) fullBronze default badge sits cleanly above orb at y=14 (got " .. tostring(ptM and ptM.y) .. ")")
    bm.addon.LayoutEdit.SetEditing(false)

    -- E6. Action button styles (Bronze / Diablo Gothic / Diablo Blood / Cold Steel / Flat) + THUD1 round-trip + UI picker
    local bs = makeEnv({
        class = "WARRIOR",
        talents = {17, 34, 0},
        learned = {[23881]=true, [1680]=true, [6673]=true, [7386]=true},
        spellNames = {[23881]="嗜血", [1680]="旋风斩", [6673]="战斗怒吼", [7386]="破甲攻击"},
        targetExists = true, targetEnemy = true,
    })
    bs.fire("PLAYER_LOGIN")
    bs.fire("PLAYER_ENTERING_WORLD")
    local hudS = bs.env.TigerHUDFrame
    local z3S = hudS.zoneSlots.zone3[1]
    local z2S = bs.addon.getTargetDebuffZoneFrame().tiles[1]
    local z1S = bs.env.TigerHUDBuffMonitor.tiles[1]
    local bdgS = hudS.rotationControls.badge
    bs.addon.DB.Set("hud", "rotationShowBadge", true)
    bs.tick(0.25)

    -- Verify 5 styles registered
    check(#bs.addon.Theme.BUTTON_STYLE_ORDER == 5, "Theme registers 5 action button styles")
    check(bs.addon.Theme.BUTTON_STYLES.diablo ~= nil and bs.addon.Theme.BUTTON_STYLES.diabloBlood ~= nil,
        "Theme includes Diablo Gothic and Diablo Blood button styles")

    -- Switch to Diablo Gothic -> propagates across Z3-6, Z1 Buffs, Z2 Debuffs, and Standalone Badge (in BOTH fullBronze & monitorOnly!)
    bs.addon.DB.Set("hud", "buttonStyle", "diablo")
    bs.tick(0.25)
    check(z3S.rim:GetTexture():find("SlotDiablo.tga", 1, true) ~= nil and z3S.rim:IsShown(),
        "Diablo Gothic applies SlotDiablo.tga to HUD action tiles")
    check(z3S.empty:GetTexture():find("SlotDarkEmpty.tga", 1, true) ~= nil,
        "Diablo Gothic applies SlotDarkEmpty.tga backdrop")
    check(z1S.border:GetTexture():find("SlotDiablo.tga", 1, true) ~= nil and not z1S.flatBorder:IsShown(),
        "Diablo Gothic propagates to BuffMonitor tiles")
    check(z2S.border:GetTexture():find("SlotDiablo.tga", 1, true) ~= nil and not z2S.flatBorder:IsShown(),
        "Diablo Gothic propagates to TargetDebuffZone tiles")
    check(bdgS.frame:GetTexture():find("SlotDiablo.tga", 1, true) ~= nil and bdgS.frame:IsShown(),
        "Diablo Gothic propagates to standalone recommended-spell badge")

    -- Explicit Diablo Gothic stays active even in monitorOnly mode (does not get overridden to flat!)
    bs.addon.DB.SetHUDMode("monitorOnly")
    check(z3S.rim:GetTexture():find("SlotDiablo.tga", 1, true) ~= nil and z3S.rim:IsShown() and not z3S.flatBorder:IsShown(),
        "Explicit Diablo Gothic persists cleanly in monitorOnly mode")
    bs.addon.DB.SetHUDMode("fullBronze")

    -- Diablo Blood & Cold Steel & Flat in fullBronze
    bs.addon.DB.Set("hud", "buttonStyle", "diabloBlood")
    check(z3S.rim:GetTexture():find("SlotDiabloBlood.tga", 1, true) ~= nil, "Diablo Blood applies SlotDiabloBlood.tga")
    bs.addon.DB.Set("hud", "buttonStyle", "steel")
    check(z3S.rim:GetTexture():find("SlotSteel.tga", 1, true) ~= nil, "Cold Steel applies SlotSteel.tga")
    bs.addon.DB.Set("hud", "buttonStyle", "flat")
    check(z3S.flatBorder:IsShown() and not z3S.rim:IsShown(), "Flat style applies crisp 1px black border even in fullBronze")

    -- THUD1 share string round-trip preserves buttonStyle
    bs.addon.DB.Set("hud", "buttonStyle", "diabloBlood")
    local exportedBS = bs.addon.DB.ExportHUDString()
    check(exportedBS:find("bs=diabloBlood", 1, true) ~= nil, "THUD1 export includes buttonStyle (bs=diabloBlood)")
    bs.addon.DB.Set("hud", "buttonStyle", "bronze")
    local okImpBS = bs.addon.DB.ImportHUDString(exportedBS)
    check(okImpBS and bs.addon.DB.Get("hud", "buttonStyle") == "diabloBlood",
        "THUD1 import restores buttonStyle=diabloBlood cleanly")

    -- Appearance page renders 5 visual style cards and clicking Diablo updates DB
    bs.addon.Shell.Open("appearance")
    local appPage = bs.env.TigerHUDMainFrame.viewport._children[1]
    check(appPage and appPage.btnStyleCards and appPage.btnStyleCards.diablo and appPage.btnStyleCards.diabloBlood
        and appPage.btnStyleCards.bronze and appPage.btnStyleCards.steel and appPage.btnStyleCards.flat,
        "Appearance page renders all 5 interactive button style preview cards")
    appPage.btnStyleCards.diablo._scripts.OnClick(appPage.btnStyleCards.diablo)
    check(bs.addon.DB.Get("hud", "buttonStyle") == "diablo", "Clicking Diablo preview card activates Diablo Gothic style")

    -- E7. Warrior Rend (772) TTD / target remaining health coverage gate (readable HP + measured DPS + Dummy + 16001 Secret fallback)
    local curTargetHP, curTargetMaxHP, curTargetCls = 3500, 3500, "normal"
    local wr = makeEnv({
        class = "WARRIOR",
        talents = {17, 34, 0},
        learned = {[6673]=true, [772]=true, [78]=true}, -- Battle Shout, Rend, Heroic Strike (isolate Rend vs Heroic Strike)
        spellNames = {[6673]="战斗怒吼", [772]="撕裂", [78]="英勇打击", [5308]="斩杀"},
        spellBook = {{id=6673, name="战斗怒吼"}, {id=772, name="撕裂"}, {id=78, name="英勇打击"}},
        playerAuras = {[6673] = {spellId = 6673, duration = 120, expirationTime = 1120}},
        targetExists = true, targetEnemy = true,
    })
    wr.env.UnitHealth = function(u) return u == "target" and curTargetHP or 5000 end
    wr.env.UnitHealthMax = function(u) return u == "target" and curTargetMaxHP or 5000 end
    wr.env.UnitClassification = function(u) return u == "target" and curTargetCls or "normal" end
    wr.fire("PLAYER_LOGIN")
    wr.fire("PLAYER_ENTERING_WORLD")
    wr.addon.DB.Set("hud", "rotationOnlyOnHUD", false)
    wr.setCombat(true)
    wr.fire("PLAYER_REGEN_DISABLED")

    -- Verify all 3 Warrior specs have minTTD = 15 on Rend (772)
    for _, sp in ipairs({"protection", "arms", "fury"}) do
        local foundRendTTD = false
        for _, rule in ipairs(wr.addon.RotationAdvisor.ROTATIONS.WARRIOR[sp]) do
            if rule.id == 772 and rule.minTTD == 15 then foundRendTTD = true end
        end
        check(foundRendTTD, "Warrior:" .. sp .. " Rend (772) requires minTTD=15s")
    end

    -- 1) Low-HP Lv60 normal mob (3500 HP, baseline ~461 DPS -> TTD ~7.6s < 15s) -> MUST skip Rend and recommend Heroic Strike (78)
    wr.tick(0.25)
    local stLow = wr.addon.getRotationState()
    check(stLow.recommendedID == 78, "Warrior skips Rend on low-HP mob (3500 HP, TTD<15s) and recommends Heroic Strike (got " .. tostring(stLow.recommendedID) .. ")")

    -- 2) High-HP Elite (20000 HP, baseline ~461 DPS -> TTD ~43s >= 15s) -> MUST recommend Rend (772)
    curTargetHP, curTargetMaxHP, curTargetCls = 20000, 20000, "elite"
    wr.fire("PLAYER_TARGET_CHANGED")
    wr.tick(0.25)
    local stHigh = wr.addon.getRotationState()
    check(stHigh.recommendedID == 772, "Warrior recommends Rend on high-HP elite (20000 HP, TTD>=15s) (got " .. tostring(stHigh.recommendedID) .. ")")

    -- 3) Real measured DPS: 20000 -> 18000 over 2.0s (~1000 DPS -> TTD 18s >= 15s) -> still recommends Rend
    wr.tick(0.25)
    curTargetHP = 19500
    wr.tick(0.25) -- anchors dmgStartHP=20000, dmgStartTime=now-0.25
    curTargetHP = 18000
    wr.tick(1.75) -- dt=2.0s, dmg=2000 -> dps=1000 -> TTD=18s >= 15s
    local stMidOK = wr.addon.getRotationState()
    check(stMidOK.recommendedID == 772, "Warrior maintains Rend when measured TTD=18s >= 15s (got " .. tostring(stMidOK.recommendedID) .. ")")

    -- Target drops to 12000 HP over 8.0s total (dps=1000 -> TTD=12s < 15s) -> MUST skip Rend!
    curTargetHP = 12000
    wr.tick(6.0)
    local stMidLow = wr.addon.getRotationState()
    check(stMidLow.recommendedID == 78, "Warrior stops refreshing Rend when measured TTD=12s < 15s (got " .. tostring(stMidLow.recommendedID) .. ")")

    -- 4) Training Dummy (stays at 100% HP in combat for >2s) -> TTD=inf -> recommends Rend
    curTargetHP, curTargetMaxHP, curTargetCls = 100, 100, "normal"
    wr.fire("PLAYER_TARGET_CHANGED")
    wr.tick(0.25)
    wr.tick(2.25)
    local stDummy = wr.addon.getRotationState()
    check(stDummy.recommendedID == 772 and stDummy.targetTTD == math.huge, "Warrior recommends Rend on undamaged Training Dummy (TTD=inf)")

    -- 5) Interface 16001 Secret target HP fallback:
    local origIsUsable = wr.env.C_Spell.IsSpellUsable
    local executeActive = false
    wr.env.C_Spell.IsSpellUsable = function(id)
        if id == 5308 then return executeActive, false end
        return origIsUsable(id)
    end
    curTargetHP, curTargetMaxHP = wr.secret, wr.secret

    curTargetCls = "worldboss"
    wr.fire("PLAYER_TARGET_CHANGED")
    wr.tick(0.25)
    check(wr.addon.getRotationState().recommendedID == 772, "16001 Secret HP: recommends Rend on worldboss")

    curTargetCls = "normal"
    wr.fire("PLAYER_TARGET_CHANGED")
    wr.tick(0.25)
    check(wr.addon.getRotationState().recommendedID == 78, "16001 Secret HP: skips Rend on normal trash mob")

    curTargetCls = "elite"
    executeActive = false
    wr.fire("PLAYER_TARGET_CHANGED")
    wr.tick(0.25)
    check(wr.addon.getRotationState().recommendedID == 772, "16001 Secret HP: recommends Rend on elite above Execute range")

    executeActive = true
    wr.tick(0.25)
    check(wr.addon.getRotationState().recommendedID == 78, "16001 Secret HP: skips Rend on elite once Execute (<=20% HP) is active")

    -- E8. Individual 6-zone toggles (vitals+orb only) & Standalone Rotation-Only mode (rotationOnly)
    local mz = makeEnv({
        class = "WARRIOR",
        talents = {17, 34, 0},
        learned = {[23881]=true, [1680]=true, [6673]=true, [7386]=true, [871]=true, [6552]=true, [12328]=true},
        spellNames = {[23881]="嗜血", [1680]="旋风斩", [6673]="战斗怒吼", [7386]="破甲攻击", [871]="盾墙", [6552]="拳击", [12328]="死亡之愿"},
        spellBook = {
            {id=23881, name="嗜血"}, {id=1680, name="旋风斩"}, {id=6673, name="战斗怒吼"},
            {id=7386, name="破甲攻击"}, {id=871, name="盾墙"}, {id=6552, name="拳击"}, {id=12328, name="死亡之愿"},
        },
        targetExists = true, targetEnemy = true,
    })
    mz.fire("PLAYER_LOGIN")
    mz.fire("PLAYER_ENTERING_WORLD")
    local hudM = mz.env.TigerHUDFrame
    local function countShownSlots(zoneKey)
        local n = 0
        for _, s in ipairs(hudM.zoneSlots[zoneKey]) do
            if s.button:IsShown() then n = n + 1 end
        end
        return n
    end

    -- Initially all 6 zones have active items / frames shown
    check(countShownSlots("zone3") > 0 and countShownSlots("zone4") > 0, "Initially zone3 & zone4 show slots")
    check(mz.env.TigerHUDBuffMonitor:IsShown(), "Initially zone1 BuffMonitor is shown")

    -- Disable ONLY zone3 -> zone3 hides while zone4/zone5/zone6/zone1 remain visible
    mz.addon.setZoneEnabled("zone3", false)
    check(countShownSlots("zone3") == 0, "Disabling zone3 hides all zone3 action buttons")
    check(countShownSlots("zone4") > 0 and mz.env.TigerHUDBuffMonitor:IsShown(), "Other zones stay visible when only zone3 disabled")

    -- Disable ALL 6 zones ("全关") in fullBronze -> ONLY Player/Target HP bars + Center Orb remain!
    mz.addon.setAllZonesEnabled(false)
    check(hudM:IsShown() and hudM.player:IsShown() and hudM.target:IsShown() and hudM.primary:IsShown(),
        "With all 6 zones disabled in fullBronze, Player/Target health bars + Center Orb stay shown")
    check(not mz.env.TigerHUDBuffMonitor:IsShown(), "All zones off hides Zone 1 BuffMonitor")
    check(mz.addon.getTargetDebuffZoneFrame():GetAlpha() == 0, "All zones off hides Zone 2 TargetDebuffZone")
    check(countShownSlots("zone3") == 0 and countShownSlots("zone4") == 0
        and countShownSlots("zone5") == 0 and countShownSlots("zone6") == 0,
        "All zones off hides all 32 slots across zones 3..6")

    -- Even with all 6 zones off, enabling standalone badge still recommends optimal spells
    mz.addon.DB.Set("hud", "rotationShowBadge", true)
    mz.tick(0.25)
    check(mz.env.TigerHUDRotationBadge:IsShown() and mz.addon.getRotationState().recommendedID ~= nil,
        "Standalone badge continues recommending spells even when all 6 zones are turned off")

    -- THUD1 share string preserves per-zone enabled mask (ze=101010)
    mz.addon.setZoneEnabled("zone1", true)
    mz.addon.setZoneEnabled("zone2", false)
    mz.addon.setZoneEnabled("zone3", true)
    mz.addon.setZoneEnabled("zone4", false)
    mz.addon.setZoneEnabled("zone5", true)
    mz.addon.setZoneEnabled("zone6", false)
    local zeStr = mz.addon.DB.ExportHUDString()
    check(zeStr:find("ze=101010", 1, true) ~= nil, "THUD1 export encodes per-zone enabled bitmask (ze=101010)")
    mz.addon.setAllZonesEnabled(true)
    local okZe = mz.addon.DB.ImportHUDString(zeStr)
    check(okZe and mz.addon.DB.Get("hud", "zone1Enabled") == true and mz.addon.DB.Get("hud", "zone2Enabled") == false
        and mz.addon.DB.Get("hud", "zone3Enabled") == true and mz.addon.DB.Get("hud", "zone4Enabled") == false,
        "THUD1 import restores exact per-zone enabled mask")
    mz.addon.setAllZonesEnabled(true)

    -- Standalone Rotation-Only mode ("rotationOnly" / 独立循环): hides entire HUD + buffs, shows ONLY movable badge + pill!
    mz.addon.DB.Set("hud", "rotationShowBadge", false) -- even if badge checkbox was off, rotationOnly shows it!
    mz.addon.DB.SetHUDMode("rotationOnly")
    mz.tick(0.25)
    check(not hudM:IsShown(), "rotationOnly mode hides main Bronze/Monitor HUD frame")
    check(not mz.env.TigerHUDBuffMonitor:IsShown(), "rotationOnly mode hides BuffMonitor")
    check(mz.env.TigerHUDRotationBadge:IsShown(), "rotationOnly mode shows standalone recommended-spell badge")
    check(mz.env.TigerHUDRotationBadge.standalonePill:IsShown(), "rotationOnly mode shows compact ST/AOE toggle pill below badge")
    check(mz.addon.getRotationState().recommendedID ~= nil, "rotationOnly mode evaluates and recommends spells via standalone loop")

    -- LayoutEdit works cleanly in rotationOnly mode even OOC with no target
    mz.setTarget(false, false)
    mz.fire("PLAYER_TARGET_CHANGED")
    mz.tick(0.25)
    check(not mz.env.TigerHUDRotationBadge:IsShown(), "rotationOnly badge hides cleanly OOC with no target when locked")
    mz.addon.LayoutEdit.SetEditing(true)
    check(mz.env.TigerHUDRotationBadge:IsShown() and mz.env.TigerHUDRotationBadge:IsMouseEnabled(),
        "LayoutEdit in rotationOnly unlocks standalone badge preview for dragging")
    check(not hudM.handle:IsShown(), "LayoutEdit in rotationOnly does NOT show hidden HUD drag handle")
    mz.addon.LayoutEdit.SetEditing(false)

    -- Switching to "off" hides EVERYTHING including standalone badge
    mz.setTarget(true, true)
    mz.fire("PLAYER_TARGET_CHANGED")
    mz.addon.DB.SetHUDMode("off")
    mz.tick(0.25)
    check(not hudM:IsShown() and not mz.env.TigerHUDRotationBadge:IsShown(),
        "HUD mode 'off' cleanly hides both HUD and standalone rotation badge")

    -- Verify UI controls on 技能栏位 & 界面外观
    mz.addon.DB.SetHUDMode("fullBronze")
    mz.addon.Shell.Open("zones")
    local zPage = mz.env.TigerHUDMainFrame.viewport._children[1]
    check(zPage and zPage.zoneEnableToggle ~= nil, "技能栏位 page exposes per-group enable toggle")
    mz.addon.Shell.Open("appearance")
    local aPage = mz.env.TigerHUDMainFrame.viewport._children[2]
    check(aPage and aPage.zoneChecks and aPage.zoneChecks.zone1 and aPage.zoneChecks.zone6
        and aPage.zonesAllOnBtn and aPage.zonesAllOffBtn,
        "界面外观 page exposes all 6 zone toggles plus All-On / All-Off quick buttons")

    -- E9. Context-aware Tactical Combat Layer (Open World interrupts/defensives/CC vs Dungeon vs Raid pure DPS!)
    local curPlayerHP, curPlayerMaxHP = 5000, 5000
    local inInstFlag, instTypeVal = false, "none"
    local castName, castNotInt = nil, false
    local tCls = "normal"
    local wt = makeEnv({
        class = "WARRIOR",
        talents = {17, 34, 0},
        learned = {[6673]=true, [23881]=true, [6552]=true, [871]=true, [5246]=true, [78]=true},
        spellNames = {[6673]="战斗怒吼", [23881]="嗜血", [6552]="拳击", [871]="盾墙", [5246]="破胆怒吼", [78]="英勇打击"},
        spellBook = {
            {id=6673, name="战斗怒吼"}, {id=23881, name="嗜血"}, {id=6552, name="拳击"},
            {id=871, name="盾墙"}, {id=5246, name="破胆怒吼"}, {id=78, name="英勇打击"},
        },
        playerAuras = {[6673] = {spellId = 6673, duration = 120, expirationTime = 1120}},
        targetExists = true, targetEnemy = true,
    })
    wt.env.UnitHealth = function(u) return u == "player" and curPlayerHP or 20000 end
    wt.env.UnitHealthMax = function(u) return u == "player" and curPlayerMaxHP or 20000 end
    wt.env.IsInInstance = function() return inInstFlag, instTypeVal end
    wt.env.UnitClassification = function(u) return u == "target" and tCls or "normal" end
    wt.env.UnitCastingInfo = function(u)
        if u == "target" and castName then
            return castName, castName, 135812, 100000, 102000, false, "cast-1", castNotInt, 133
        end
        return nil
    end
    wt.fire("PLAYER_LOGIN")
    wt.fire("PLAYER_ENTERING_WORLD")
    wt.addon.DB.Set("hud", "rotationOnlyOnHUD", false)
    wt.setCombat(true)
    wt.fire("PLAYER_REGEN_DISABLED")

    -- Verify all 9 classes have non-empty TACTICAL_RULES
    for _, clsName in ipairs({"WARRIOR","PALADIN","HUNTER","ROGUE","PRIEST","SHAMAN","MAGE","WARLOCK","DRUID"}) do
        local tr = wt.addon.RotationAdvisor.TACTICAL_RULES[clsName]
        check(type(tr) == "table" and #tr >= 3, clsName .. " has >= 3 tactical survival/interrupt rules")
    end

    -- 1) Open world healthy + no cast -> pure DPS (Bloodthirst 23881)
    wt.tick(0.25)
    check(wt.addon.getRotationState().recommendedID == 23881 and wt.addon.getRotationState().combatContext == "openWorld",
        "Open world healthy & no enemy cast recommends DPS Bloodthirst (23881)")

    -- 2) Open world target starts interruptible cast -> immediately recommends Pummel (6552)!
    castName, castNotInt = "火球术", false
    wt.fire("UNIT_SPELLCAST_START", "target")
    local stKick = wt.addon.getRotationState()
    check(stKick.recommendedID == 6552 and stKick.recommendedReason == "打断施法",
        "Open world interruptible cast triggers Pummel (6552) immediately (got " .. tostring(stKick.recommendedID) .. ")")

    -- 3) Uninterruptible cast (notInterruptible=true) -> skips Pummel, recommends DPS!
    castNotInt = true
    wt.tick(0.25)
    check(wt.addon.getRotationState().recommendedID == 23881,
        "Uninterruptible enemy cast does NOT waste Pummel")

    -- 4) Secret notInterruptible in 16001 -> safe no-crash fallback to DPS!
    castNotInt = wt.secret
    wt.tick(0.25)
    check(wt.addon.getRotationState().recommendedID == 23881,
        "16001 Secret notInterruptible degrades safely to DPS without error")
    castName, castNotInt = nil, false

    -- 5) Open world low HP (25%) -> recommends Shield Wall (871) emergency save!
    curPlayerHP = 1250
    wt.tick(0.25)
    local stEmerg = wt.addon.getRotationState()
    check(stEmerg.recommendedID == 871 and stEmerg.recommendedReason == "危急保命",
        "Open world 25% HP recommends Shield Wall (871) emergency save")

    -- Cast Shield Wall -> enters cooldown -> still 25% HP on normal mob -> falls through to panic CC Intimidating Shout (5246)!
    wt.setCooldown(871, wt.env.GetTime(), 300, false)
    wt.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c-sw", 871)
    wt.tick(0.25)
    local stCC = wt.addon.getRotationState()
    check(stCC.recommendedID == 5246 and stCC.recommendedReason == "危急控场",
        "Open world 25% HP with Shield Wall on CD recommends panic CC Intimidating Shout (5246)")

    -- On worldboss at 25% HP with Shield Wall on CD -> skips nonBoss panic CC (5246), recommends DPS!
    tCls = "worldboss"
    wt.tick(0.25)
    check(wt.addon.getRotationState().recommendedID == 23881,
        "Never wastes panic CC on immune worldboss")
    tCls = "normal"

    -- 6) 5-man Dungeon ("party"): NEVER recommends AoE fear (5246), STILL recommends Pummel on casts!
    inInstFlag, instTypeVal = true, "party"
    wt.tick(0.25)
    check(wt.addon.getRotationState().recommendedID == 23881,
        "5-man dungeon never recommends open-world AoE fear (5246) that pulls extra packs")
    castName, castNotInt = "暗影箭", false
    wt.tick(0.25)
    check(wt.addon.getRotationState().recommendedID == 6552,
        "5-man dungeon still recommends interrupt Pummel (6552) on interruptible casts")

    -- 7) RAID ("raid"): STRICT PURE DPS APL! Even at 20% HP + enemy casting interruptible spell, ignores tactical overrides!
    inInstFlag, instTypeVal = true, "raid"
    curPlayerHP = 1000
    castName, castNotInt = "暗影箭", false
    wt.tick(0.25)
    local stRaid = wt.addon.getRotationState()
    check(stRaid.combatContext == "raid" and stRaid.recommendedID == 23881,
        "Inside Raid: strictly follows pure DPS APL (Bloodthirst 23881) even at low HP & enemy cast (got " .. tostring(stRaid.recommendedID) .. ")")

    -- 8) User toggle rotationSmartTactics=false disables tactical layer even in open world
    inInstFlag, instTypeVal = false, "none"
    wt.addon.DB.Set("hud", "rotationSmartTactics", false)
    wt.tick(0.25)
    check(wt.addon.getRotationState().recommendedID == 23881,
        "Turning off rotationSmartTactics forces pure DPS APL even in open world")

    -- 9) Open-world Mage defensive shield (Ice Barrier 11426 at 55% HP, skipped once cast/active!)
    local mgHasBarrier = false
    local mg = makeEnv({
        class = "MAGE",
        talents = {0, 0, 51},
        learned = {[1459]=true, [11426]=true, [116]=true},
        spellNames = {[1459]="奥术智慧", [11426]="寒冰护体", [116]="寒冰箭"},
        spellBook = {{id=1459, name="奥术智慧"}, {id=11426, name="寒冰护体"}, {id=116, name="寒冰箭"}},
        playerAuras = {[1459] = {spellId = 1459, duration = 1800, expirationTime = 2800}},
        targetExists = true, targetEnemy = true,
    })
    mg.env.UnitHealth = function(u) return u == "player" and 2750 or 15000 end -- 55% player HP
    mg.env.UnitHealthMax = function(u) return u == "player" and 5000 or 15000 end
    local origGetAura = mg.env.C_UnitAuras.GetPlayerAuraBySpellID
    mg.env.C_UnitAuras.GetPlayerAuraBySpellID = function(id)
        if id == 11426 and mgHasBarrier then return {spellId = 11426, duration = 60, expirationTime = 1060} end
        return origGetAura(id)
    end
    mg.fire("PLAYER_LOGIN")
    mg.fire("PLAYER_ENTERING_WORLD")
    mg.addon.DB.Set("hud", "rotationOnlyOnHUD", false)
    mg.setCombat(true)
    mg.fire("PLAYER_REGEN_DISABLED")
    mg.tick(0.25)
    check(mg.addon.getRotationState().recommendedID == 11426,
        "Open-world Frost Mage at 55% HP without Ice Barrier recommends Ice Barrier (11426)")
    mgHasBarrier = true
    mg.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c-ib", 11426)
    mg.tick(0.25)
    check(mg.addon.getRotationState().recommendedID == 116,
        "Open-world Frost Mage with Ice Barrier already active proceeds cleanly to Frostbolt (116)")

    -- E10. Sidebar 显示模式 page + upgraded health bars + mouseover tooltips across HP bars, Target/Player debuffs, ToT + ToT auras, Z1/Z2
    local ht = makeEnv({
        class = "WARRIOR",
        talents = {17, 34, 0},
        learned = {[6673]=true, [7386]=true, [23881]=true},
        spellNames = {[6673]="战斗怒吼", [7386]="破甲攻击", [23881]="嗜血"},
        targetExists = true, targetEnemy = true, targetHP = 12400, targetHPMax = 15000,
    })
    local tipCalls = {}
    local tipOwner = nil
    ht.env.GameTooltip = {
        SetOwner = function(_, o) tipOwner = o end,
        IsOwned = function(_, o) return tipOwner == o end,
        SetUnit = function(_, u) tipCalls[#tipCalls + 1] = "unit:" .. tostring(u) end,
        SetUnitBuff = function(_, u, i) tipCalls[#tipCalls + 1] = "buff:" .. tostring(u) .. ":" .. tostring(i) end,
        SetUnitDebuff = function(_, u, i) tipCalls[#tipCalls + 1] = "debuff:" .. tostring(u) .. ":" .. tostring(i) end,
        SetUnitAura = function(_, u, i, f) tipCalls[#tipCalls + 1] = "aura:" .. tostring(u) .. ":" .. tostring(i) .. ":" .. tostring(f) end,
        SetSpellByID = function(_, id) tipCalls[#tipCalls + 1] = "spell:" .. tostring(id) end,
        SetText = function() end, AddLine = function() end,
        Show = function() tipCalls[#tipCalls + 1] = "SHOW" end,
        Hide = function() tipCalls[#tipCalls + 1] = "HIDE" end,
    }
    ht.env.UnitExists = function(u)
        return u == "player" or u == "target" or u == "targettarget"
    end
    ht.env.UnitClassification = function(u) return u == "target" and "elite" or "normal" end
    ht.env.C_UnitAuras.GetAuraDataByIndex = function(unit, idx, filter)
        if idx == 1 and (unit == "player" or unit == "target" or unit == "targettarget") then
            return {icon = 132333, duration = 15, expirationTime = 1015}
        end
        return nil
    end

    ht.fire("PLAYER_LOGIN")
    ht.fire("PLAYER_ENTERING_WORLD")
    ht.fire("UNIT_AURA", "player")
    ht.fire("UNIT_AURA", "target")
    ht.fire("UNIT_AURA", "targettarget")
    ht.tick(0.5)

    local hudH = ht.env.TigerHUDFrame
    -- Upgraded health bar text: compact value + % & level/elite tag
    check(hudH.player.text:GetText() == "5000 · 100%", "Player HP bar displays compact value + % (got " .. tostring(hudH.player.text:GetText()) .. ")")
    check(hudH.target.text:GetText() == "12.4k · 83%", "Target HP bar displays compact k-formatted value + % (got " .. tostring(hudH.target.text:GetText()) .. ")")
    check(hudH.target.levelLabel:GetText() == "60+", "Target HP bar displays elite level badge 60+ (got " .. tostring(hudH.target.levelLabel:GetText()) .. ")")

    -- Hover Player & Target HP bars -> unit tooltips
    tipCalls = {}
    hudH.player.clickButton._scripts.OnEnter(hudH.player.clickButton)
    check(tipCalls[1] == "unit:player" and tipCalls[2] == "SHOW", "Hovering Player HP bar displays player unit tooltip")
    hudH.player.clickButton._scripts.OnLeave(hudH.player.clickButton)
    check(tipCalls[3] == "HIDE", "Leaving Player HP bar hides tooltip")

    tipCalls = {}
    hudH.target.clickButton._scripts.OnEnter(hudH.target.clickButton)
    check(tipCalls[1] == "unit:target" and tipCalls[2] == "SHOW", "Hovering Target HP bar displays target unit tooltip")

    -- Hover Target-of-Target & ToT Buff/Debuff icons
    local tot = hudH.targetOfTarget
    check(tot ~= nil and tot.buffSlots and tot.debuffSlots, "ToT frame creates hoverable buff and debuff micro-rows")
    tipCalls = {}
    tot._scripts.OnEnter(tot)
    check(tipCalls[1] == "unit:targettarget" and tipCalls[2] == "SHOW", "Hovering Target-of-Target displays targettarget unit tooltip")
    tipCalls = {}
    tot.buffSlots[1].frame._scripts.OnEnter(tot.buffSlots[1].frame)
    check(tipCalls[1] == "buff:targettarget:1" and tipCalls[2] == "SHOW", "Hovering ToT buff icon displays targettarget buff tooltip")
    tipCalls = {}
    tot.debuffSlots[1].frame._scripts.OnEnter(tot.debuffSlots[1].frame)
    check(tipCalls[1] == "debuff:targettarget:1" and tipCalls[2] == "SHOW", "Hovering ToT debuff icon displays targettarget debuff tooltip")

    -- Hover TargetState Target Debuffs & Player Debuffs
    local ts = hudH.targetState
    check(ts and ts.debuffs and ts.debuffs.player[1].frame:IsMouseEnabled() and ts.debuffs.target[1].frame:IsMouseEnabled(),
        "TargetState player & target debuff slots are hover-enabled frames")
    tipCalls = {}
    ts.debuffs.target[1].frame._scripts.OnEnter(ts.debuffs.target[1].frame)
    check(tipCalls[1] == "debuff:target:1" and tipCalls[2] == "SHOW", "Hovering Target debuff icon displays target debuff tooltip")
    tipCalls = {}
    ts.debuffs.player[1].frame._scripts.OnEnter(ts.debuffs.player[1].frame)
    check(tipCalls[1] == "debuff:player:1" and tipCalls[2] == "SHOW", "Hovering Player debuff icon displays player debuff tooltip")

    -- Hover Zone 1 BuffMonitor & Zone 2 TargetDebuffZone tiles
    local bmTile = ht.env.TigerHUDBuffMonitor.tiles[1]
    local z2Tile = ht.addon.getTargetDebuffZoneFrame().tiles[1]
    check(bmTile:IsMouseEnabled() and z2Tile:IsMouseEnabled(), "Zone 1 BuffMonitor and Zone 2 TargetDebuffZone tiles are hover-enabled")
    tipCalls = {}
    z2Tile._scripts.OnEnter(z2Tile)
    check(tipCalls[1] and tipCalls[1]:find("^spell:") ~= nil and tipCalls[2] == "SHOW", "Hovering Zone 2 debuff tile displays spell tooltip")

    -- Sidebar 显示模式 page + quick presets
    ht.addon.Shell.Open("mode")
    local modePage = ht.env.TigerHUDMainFrame.viewport._children[1]
    check(modePage and modePage.modeCards and modePage.modeCards.fullBronze and modePage.modeCards.monitorOnly
        and modePage.modeCards.rotationOnly and modePage.modeCards.off,
        "Sidebar 显示模式 page mounts all 4 plain-language mode cards")
    modePage.presetVitalsOnly._scripts.OnClick(modePage.presetVitalsOnly)
    check(ht.addon.DB.GetHUDMode() == "fullBronze" and ht.addon.DB.Get("hud", "zone3Enabled") == false
        and ht.addon.DB.Get("hud", "zone1Enabled") == false,
        "Quick preset '仅留血条 / 资源球' switches to fullBronze and disables all 6 skill groups")
    modePage.presetPromptOnly._scripts.OnClick(modePage.presetPromptOnly)
    check(ht.addon.DB.GetHUDMode() == "rotationOnly"
        and ht.env.TigerHUDMainFrame.modePill.caption:GetText() == "当前模式：仅技能提示",
        "Quick preset '纯悬浮下一技能提示' switches to rotationOnly and updates header mode badge")

    -- E11. Phase 1-3 Performance & UX Verification (2-step preview, 3-tier tactical palette,
    -- execute hairline, damage lag trail, center snap, OOC queue badge, Secret-Value passthrough)
    local p3 = makeEnv({
        class = "WARRIOR",
        talents = {17, 34, 0},
        learned = {[6673]=true, [23881]=true, [1680]=true, [6552]=true, [12975]=true, [78]=true},
        spellNames = {[6673]="战斗怒吼", [23881]="嗜血", [1680]="旋风斩", [6552]="拳击", [12975]="破釜沉舟", [78]="英勇打击"},
        spellBook = {
            {id=6673, name="战斗怒吼"}, {id=23881, name="嗜血"}, {id=1680, name="旋风斩"},
            {id=6552, name="拳击"}, {id=12975, name="破釜沉舟"}, {id=78, name="英勇打击"},
        },
        playerAuras = {[6673] = {spellId = 6673, duration = 120, expirationTime = 1120}},
        targetExists = true, targetEnemy = true,
    })
    local p3PlayerHP, p3TargetHP, p3CastName, p3CastNoInt = 5000, 20000, nil, false
    p3.env.UnitHealth = function(u) return u == "player" and p3PlayerHP or p3TargetHP end
    p3.env.UnitHealthMax = function(u) return u == "player" and 5000 or 20000 end
    p3.env.UnitCastingInfo = function(u)
        if u == "target" and p3CastName then return p3CastName, p3CastName, 136197, 999500, 1002500, false, 1, p3CastNoInt, 133 end
        return nil
    end
    p3.env.IsInInstance = function() return false, "none" end
    p3.fire("PLAYER_LOGIN")
    p3.fire("PLAYER_ENTERING_WORLD")
    p3.addon.DB.Set("hud", "rotationShowBadge", true)
    p3.addon.DB.Set("hud", "rotationShowNextPreview", true)
    p3.addon.DB.Set("hud", "rotationOnlyOnHUD", false)
    p3.setCombat(true)
    p3.fire("PLAYER_REGEN_DISABLED")
    p3.tick(0.25)

    -- 1) 2-Step Queue Preview ([Now] + [Next]: Whirlwind 1680 -> Bloodthirst 23881)
    local stP3 = p3.addon.getRotationState()
    local badgeP3 = p3.env.TigerHUDRotationBadge
    check(stP3.recommendedID == 1680 and stP3.nextID == 23881 and stP3.nextID ~= stP3.recommendedID,
        "2-step queue preview tracks distinct next spell Whirlwind(1680) -> Bloodthirst(23881) (got "
            .. tostring(stP3.recommendedID) .. " -> " .. tostring(stP3.nextID) .. ")")
    check(badgeP3 and badgeP3.nextTile and badgeP3.nextTile:IsShown(),
        "Floating skill prompt shows 28x28 next-spell preview tile when rotationShowNextPreview=true")
    p3.addon.DB.Set("hud", "rotationShowNextPreview", false)
    p3.tick(0.25)
    check(not badgeP3.nextTile:IsShown(), "Disabling rotationShowNextPreview hides mini next-spell tile")
    p3.addon.DB.Set("hud", "rotationShowNextPreview", true)

    -- 2) 3-Tier Semantic Tactical Glow Palette (Interrupt=cyan, Survival=crimson, DPS=user palette)
    p3CastName, p3CastNoInt = "暗影箭", false
    p3.fire("UNIT_SPELLCAST_START", "target")
    check(badgeP3.rotationGlow and badgeP3.rotationGlow.appliedStyle == "tacticalInterrupt",
        "Interrupt recommendation overrides glow palette to electric-cyan tacticalInterrupt")
    p3CastName = nil
    p3.fire("UNIT_SPELLCAST_STOP", "target")
    p3PlayerHP = 900 -- 18% HP -> Last Stand / survival
    p3.fire("UNIT_HEALTH", "player")
    p3.tick(0.25)
    check(badgeP3.rotationGlow and badgeP3.rotationGlow.appliedStyle == "tacticalSurvival",
        "Low-HP survival recommendation overrides glow palette to crimson tacticalSurvival")
    p3PlayerHP = 5000
    p3.fire("UNIT_HEALTH", "player")
    p3.tick(0.25)
    check(badgeP3.rotationGlow and badgeP3.rotationGlow.appliedStyle == "gold",
        "Healthy DPS recommendation restores user's chosen glow palette (gold)")

    -- 3) Target Execute Hairline (20% Warrior) & Damage Lag Trail (16001 Secret-Value safe!)
    local p3Hud = p3.env.TigerHUDFrame
    check(p3Hud.target.execTick and p3Hud.target.execTick:IsShown(),
        "Warrior target health bar renders 1px execute-threshold hairline on hostile target")
    check(p3Hud.target.lagFill ~= nil, "Target health bar mounts restrained damage lag trail bar")
    p3TargetHP = 12000 -- 60% HP drop from 100%
    p3.fire("UNIT_HEALTH", "target")
    check(p3Hud.target._lagRatio and p3Hud.target._lagRatio > 0.65 and p3Hud.target._lagTargetRatio == 0.6,
        "Damage trail smoothly trails behind sudden target HP drop")
    for _ = 1, 40 do p3.tick(0.05) end
    check(math.abs((p3Hud.target._lagRatio or 0) - 0.6) < 0.01,
        "Damage trail settles cleanly to target HP ratio and returns to dormant 0 OnUpdate")

    -- 16001 Secret-Value passthrough safety check on dirty-checked Safe widget helpers
    p3TargetHP = p3.secret
    local secretOK = pcall(p3.fire, "UNIT_HEALTH", "target")
    check(secretOK, "Dirty-checked health bar & damage trail survive 16001 Secret UnitHealth without error")

    -- 4) LayoutEdit Center Magnetic Snap
    check(p3.addon.LayoutEdit.SnapCenterX(7, 10) == 0 and p3.addon.LayoutEdit.SnapCenterX(-9, 10) == 0
        and p3.addon.LayoutEdit.SnapCenterX(18, 10) == 18,
        "LayoutEdit.SnapCenterX snaps within +/-10px to center and preserves deliberate offsets")

    -- 5) Combat Queue Pending Badge in Shell
    p3.addon.Shell.Open("mode")
    local okMode, reasonMode = p3.addon.DB.SetHUDMode("monitorOnly")
    check(okMode == false and p3.addon.Events.PendingOOCCount() >= 1
        and p3.env.TigerHUDMainFrame.oocBadge and p3.env.TigerHUDMainFrame.oocBadge:IsShown(),
        "Combat-deferred changes display visible pending badge in Config Shell footer")
    p3.setCombat(false)
    p3.fire("PLAYER_REGEN_ENABLED")
    check(p3.addon.Events.PendingOOCCount() == 0 and not p3.env.TigerHUDMainFrame.oocBadge:IsShown()
        and p3.addon.DB.GetHUDMode() == "monitorOnly",
        "Leaving combat flushes queued mode change and auto-hides pending badge")
end

-- =========================================================================
-- PHASE 4: Error Guard, Queued Spell Glow, Skill Bar Drag, Auto <=30s Self Buffs
-- =========================================================================
do
    local currentSpells = {}
    local oocPlayerAuras = {}
    local p4 = makeEnv({
        class = "WARRIOR",
        talents = {17, 34, 0},
        learned = {[23881]=true, [1680]=true, [78]=true, [845]=true, [6673]=true, [12292]=true, [18499]=true, [871]=true, [6552]=true, [6603]=true},
        spellNames = {
            [23881]="嗜血", [1680]="旋风斩", [78]="英勇打击", [845]="顺劈斩",
            [6673]="战斗怒吼", [12292]="横扫攻击", [18499]="狂暴之怒",
            [871]="盾墙", [6552]="拳击", [6603]="攻击", [10060]="能量灌注", [2565]="盾牌格挡",
        },
        spellBook = {
            {id=23881, name="嗜血"}, {id=1680, name="旋风斩"}, {id=78, name="英勇打击"},
            {id=845, name="顺劈斩"}, {id=6673, name="战斗怒吼"}, {id=12292, name="横扫攻击"},
            {id=18499, name="狂暴之怒"}, {id=871, name="盾墙"}, {id=6552, name="拳击"},
        },
        targetExists = true, targetEnemy = true,
        power = 85, powerMax = 100,
    })
    p4.env.C_Spell.IsCurrentSpell = function(arg) return currentSpells[arg] == true end
    local origGetAuraByIdx = p4.env.C_UnitAuras.GetAuraDataByIndex
    p4.env.C_UnitAuras.GetAuraDataByIndex = function(unit, idx, filter)
        if unit == "player" and filter == "HELPFUL|PLAYER" then
            return oocPlayerAuras[idx]
        end
        return origGetAuraByIdx(unit, idx, filter)
    end
    p4.fire("PLAYER_LOGIN")
    p4.fire("PLAYER_ENTERING_WORLD")

    -- 1) Error boundary & Safe.recordError / wrapScript
    p4.addon.Safe.clearErrors()
    local badScript = p4.addon.Safe.wrapScript("Test.Fault", function() error("boom-16001") end)
    local noCrash = pcall(badScript)
    local errs = p4.addon.Safe.getErrors()
    check(noCrash and #errs == 1 and errs[1].source == "Test.Fault",
        "Safe.wrapScript isolates script errors and records structured diagnostic entries")
    p4.addon.Safe.clearErrors()
    check(#p4.addon.Safe.getErrors() == 0, "Safe.clearErrors empties recorded error ring")

    -- 2) Queued / active-current spell highlight (Heroic Strike 78) + Auto Attack (6603) exclusion + RotationAdvisor awareness
    p4.addon.importHUDZonesTable({
        zone3 = {23881, 1680, 78, 6603},
        zone4 = {12292, 18499},
        zone5 = {871},
        zone6 = {6552},
    })
    local hud4 = p4.env.TigerHUDFrame
    local hsSlot = hud4.zoneSlots.zone3[3]
    local aaSlot = hud4.zoneSlots.zone3[4]
    check(hsSlot.spellID == 78 and hsSlot.queuedFrame and not hsSlot.queuedFrame:IsShown(),
        "Heroic Strike queuedFrame starts hidden before queueing")
    currentSpells[78] = true
    currentSpells[6603] = true
    p4.fire("CURRENT_SPELL_CAST_CHANGED")
    check(hsSlot.queuedFrame:IsShown() and hsSlot.queuedFrame:GetAlpha() == 1,
        "CURRENT_SPELL_CAST_CHANGED lights up Heroic Strike (78) queuedFrame")
    check(not aaSlot.queuedFrame:IsShown(),
        "Auto Attack (6603) is excluded from queuedFrame highlight")

    -- RotationAdvisor skips Heroic Strike (78) when already queued on next melee swing
    p4.env.C_Spell.GetSpellCooldown = function(id)
        if id == 23881 or id == 1680 then return {startTime = 999, duration = 6, isEnabled = true, isOnGCD = false} end
        return {startTime = 0, duration = 0, isEnabled = true, isOnGCD = false}
    end
    p4.setCombat(true)
    p4.fire("PLAYER_REGEN_DISABLED")
    p4.tick(0.25)
    local stQueued = p4.addon.getRotationState()
    check(stQueued.recommendedID ~= 78,
        "RotationAdvisor does not keep recommending Heroic Strike (78) once already queued (got " .. tostring(stQueued.recommendedID) .. ")")

    -- Cancelling / landing Heroic Strike immediately clears queued highlight
    currentSpells[78] = false
    p4.fire("CURRENT_SPELL_CAST_CHANGED")
    check(not hsSlot.queuedFrame:IsShown(),
        "Clearing Heroic Strike current-spell state immediately hides queuedFrame")
    p4.setCombat(false)
    p4.fire("PLAYER_REGEN_ENABLED")

    -- 3) Skill Bar Drag-and-Drop APIs (swap, cross-zone move, cross-zone swap, zone frame detach/reset, cursor spell/macro)
    local okSwap = p4.addon.swapHUDZoneSlots("zone3", 1, 2)
    local zAfterSwap = p4.addon.getHUDZones().zones.zone3
    check(okSwap and zAfterSwap[1] == 1680 and zAfterSwap[2] == 23881,
        "swapHUDZoneSlots swaps slot positions within the same zone")

    local okMove = p4.addon.moveHUDZoneSlot("zone3", 4, "zone5", nil)
    local zAfterMove = p4.addon.getHUDZones().zones
    check(okMove and #zAfterMove.zone3 == 3 and zAfterMove.zone5[2] == 6603,
        "moveHUDZoneSlot moves spell cleanly to another zone")

    local okCrossSwap = p4.addon.moveHUDZoneSlot("zone3", 1, "zone4", 1)
    local zAfterCross = p4.addon.getHUDZones().zones
    check(okCrossSwap and zAfterCross.zone3[1] == 12292 and zAfterCross.zone4[1] == 1680,
        "moveHUDZoneSlot swaps spells cleanly when dropped onto an occupied cross-zone slot")

    check(p4.addon.setHUDZonePosition("zone3", -180, -120) == true
        and p4.addon.getHUDZonePosition("zone3").x == -180,
        "setHUDZonePosition / getHUDZonePosition persists independent zone drag coordinates")
    p4.addon.resetHUDPosition()
    check(p4.addon.getHUDZonePosition("zone3") == nil,
        "resetHUDPosition clears detached zonePositions back to docked default")

    p4.env.GetCursorInfo = function() return "macro", 1 end
    p4.env.GetMacroSpell = function() return 23881 end
    check(p4.addon.resolveCursorSpell() == 23881,
        "resolveCursorSpell resolves spell ID from dragged Blizzard macro")

    -- 4) Auto <=30s Self-Cast Class Buffs + THUD1 ba= roundtrip + smart external buff kind + OOC learner
    check(p4.addon.DB.Get("hud", "buffAutoSelfShort", true) == true,
        "buffAutoSelfShort defaults to true")
    p4.addon.setAutoSelfShortBuffsEnabled(false)
    check(p4.addon.DB.Get("hud", "buffAutoSelfShort") == false,
        "setAutoSelfShortBuffsEnabled(false) updates setting cleanly")
    local sOff = p4.addon.DB.ExportHUDString()
    check(sOff:find("ba=0", 1, true) ~= nil, "THUD1 export encodes ba=0 when auto <=30s self buffs disabled")
    p4.addon.setAutoSelfShortBuffsEnabled(true)
    local sOn = p4.addon.DB.ExportHUDString()
    check(sOn:find("ba=1", 1, true) ~= nil, "THUD1 export encodes ba=1 when auto <=30s self buffs enabled")
    p4.addon.DB.ImportHUDString(sOff)
    check(p4.addon.DB.Get("hud", "buffAutoSelfShort") == false,
        "THUD1 import restores ba=0 accurately")
    p4.addon.DB.ImportHUDString(sOn)
    check(p4.addon.DB.Get("hud", "buffAutoSelfShort") == true,
        "THUD1 import restores ba=1 accurately")

    -- External buff manually added (Power Infusion 10060, unlearned by Warrior) defaults to "proc" (not "maintain")
    local addExtOk = p4.addon.addBuffWatch(10060)
    check(addExtOk == true and p4.addon.getBuffWatchKind(10060) == "proc",
        "Manually added external buff (Power Infusion 10060) defaults to proc mode (no false missing cue)")

    -- OOC learner learns <=30s self class buff (2565 Shield Block) and excludes >30s buff (6673 Battle Shout)
    oocPlayerAuras = {
        [1] = {spellId = 2565, name = "盾牌格挡", duration = 5, expirationTime = 1005, icon = 132110},
        [2] = {spellId = 6673, name = "战斗怒吼", duration = 120, expirationTime = 1120, icon = 132333},
    }
    p4.fire("UNIT_AURA", "player")
    local cache = p4.env.TigerHUDAccountDB.buffWatch and p4.env.TigerHUDAccountDB.buffWatch.autoCache
    check(cache and cache.short and cache.short.WARRIOR and cache.short.WARRIOR[2565] == true,
        "OOC learner caches <=30s player-cast class buff (2565) for combat auto-display")
    check(cache and cache.long and cache.long.WARRIOR and cache.long.WARRIOR[6673] == true,
        "OOC learner excludes >30s buff (6673) into long-buff exclusion cache")
end

-- =========================================================================
-- PHASE 5: Product Audit Fixes (F01-F08)
-- =========================================================================
do
    local p5 = makeEnv({
        class = "WARRIOR",
        talents = {17, 34, 0},
        learned = {[23881]=true, [1680]=true, [6673]=true, [7386]=true, [2565]=true, [999001]=true},
        spellNames = {
            [23881]="嗜血", [1680]="旋风斩", [6673]="战斗怒吼", [7386]="破甲攻击",
            [2565]="盾牌格挡", [999001]="永恒命令怒吼",
        },
        spellBook = {
            {id=23881, name="嗜血"}, {id=1680, name="旋风斩"}, {id=6673, name="战斗怒吼"},
            {id=7386, name="破甲攻击"}, {id=2565, name="盾牌格挡"}, {id=999001, name="永恒命令怒吼"},
        },
        targetExists = false, targetEnemy = false,
    })
    p5.fire("PLAYER_LOGIN")
    p5.fire("PLAYER_ENTERING_WORLD")

    -- F01: Single source of truth for Zone 1 across profile switch & THUD1 import
    p5.addon.DB.CreateProfile("Minimal", "Default")
    p5.addon.setAllZonesEnabled(false)
    check(p5.addon.getBuffMonitorEnabled() == false and not p5.env.TigerHUDBuffMonitor:IsShown(),
        "F01: Disabling all zones in Profile A hides BuffMonitor")
    p5.addon.DB.SwitchProfile("Default")
    check(p5.addon.getBuffMonitorEnabled() == true and p5.env.TigerHUDBuffMonitor:IsShown(),
        "F01: Switching back to Default profile restores Zone 1 cleanly without stale list.enabled lock")
    p5.addon.DB.SwitchProfile("Minimal")
    p5.addon.setZoneEnabled("zone1", false)
    local allOnStr = nil
    p5.addon.DB.SwitchProfile("Default")
    allOnStr = p5.addon.DB.ExportHUDString()
    p5.addon.DB.SwitchProfile("Minimal")
    p5.addon.DB.ImportHUDString(allOnStr)
    check(p5.addon.getBuffMonitorEnabled() == true and p5.env.TigerHUDBuffMonitor:IsShown(),
        "F01: Importing THUD1 with ze=111111 re-enables Zone 1 even after prior character-level disable")
    p5.addon.DB.SwitchProfile("Default")

    -- F02: Detached BuffMonitor obeys mode=="off", hud.scale, and visibilityMode fade
    p5.addon.DB.Set("hud", "scale", 1.25)
    local bm = p5.env.TigerHUDBuffMonitor
    p5.addon.LayoutEdit.SetEditing(true)
    bm.GetCenter = function() return 820, 420 end
    if bm.handle._scripts.OnDragStart then bm.handle._scripts.OnDragStart(bm.handle) end
    if bm.handle._scripts.OnDragStop then bm.handle._scripts.OnDragStop(bm.handle) end
    p5.addon.LayoutEdit.SetEditing(false)
    check(math.abs(bm:GetScale() - 1.25) < 0.01,
        "F02: Detached BuffMonitor preserves HUD scale=1.25 immediately after drag")
    p5.addon.refreshBuffMonitorLayout()
    check(math.abs(bm:GetScale() - 1.25) < 0.01,
        "F02: Detached BuffMonitor keeps HUD scale=1.25 across layout refresh / reload")
    p5.addon.DB.Set("hud", "visibilityMode", "fade")
    p5.addon.DB.Set("hud", "oocAlpha", 0.35)
    p5.addon.refreshHUDVisibility()
    check(math.abs(bm:GetAlpha() - 0.35) < 0.01,
        "F02: Detached BuffMonitor obeys OOC fade visibilityMode (alpha=0.35)")
    p5.addon.DB.SetHUDMode("off")
    check(not bm:IsShown(),
        "F02: Detached BuffMonitor hides completely when HUD mode is set to 'off'")
    p5.addon.DB.SetHUDMode("fullBronze")
    check(bm:IsShown(),
        "F02: Detached BuffMonitor shows again when returning to fullBronze")
    p5.addon.DB.Set("hud", "visibilityMode", "always")
    p5.addon.DB.Set("hud", "scale", 1.0)
    p5.addon.resetBuffMonitorPosition()

    -- F03: THUD1 exports rf= rotation mask AND clears Zone 1 on explicit empty z1=
    p5.addon.setBuffWatchFromPreset({}, false)
    p5.addon.DB.Set("hud", "rotationShowBadge", true)
    p5.addon.DB.Set("hud", "rotationSmartTactics", false)
    local emptyZ1Str = p5.addon.DB.ExportHUDString()
    check(emptyZ1Str:find("rf=111110", 1, true) ~= nil,
        "F03: THUD1 export encodes 6-bit rf= rotation settings mask (" .. tostring(emptyZ1Str:match("rf=[01]+")) .. ")")
    p5.addon.addBuffWatch(6673)
    p5.addon.DB.Set("hud", "rotationShowBadge", false)
    p5.addon.DB.Set("hud", "rotationSmartTactics", true)
    check(#p5.addon.getBuffWatchList() == 1, "F03: Setup populated Zone 1 with 1 manual buff before empty-z1 import")
    local okImpEmpty = p5.addon.DB.ImportHUDString(emptyZ1Str)
    check(okImpEmpty == true and #p5.addon.getBuffWatchList() == 0,
        "F03: Importing THUD1 with explicit empty z1= clears existing Zone 1 manual buffs")
    check(p5.addon.DB.Get("hud", "rotationShowBadge") == true
        and p5.addon.DB.Get("hud", "rotationSmartTactics") == false,
        "F03: Importing THUD1 restores rotationShowBadge and rotationSmartTactics from rf=")

    -- F04: CompatProfilesPage two-step confirmation for Delete & Reset
    p5.addon.Shell.Open("compat")
    local compatPage = p5.env.TigerHUDMainFrame.viewport._children[1]
    local minRow = nil
    for _, row in ipairs(compatPage.profileRows) do
        if row:IsShown() and row.delBtn.profileName == "Minimal" then minRow = row; break end
    end
    check(minRow ~= nil, "F04: Minimal profile row visible on 配置档案 page")
    minRow.delBtn._scripts.OnClick(minRow.delBtn, "LeftButton")
    check(p5.env.TigerHUDAccountDB.profiles["Minimal"] ~= nil and minRow.delBtn.caption:GetText() == "确认删除?",
        "F04: First click on Delete arms confirmation without deleting profile")
    minRow.delBtn._scripts.OnClick(minRow.delBtn, "LeftButton")
    check(p5.env.TigerHUDAccountDB.profiles["Minimal"] == nil,
        "F04: Second click within confirmation window deletes profile")

    p5.addon.DB.Set("hud", "scale", 1.30)
    compatPage.resetBtn._scripts.OnClick(compatPage.resetBtn, "LeftButton")
    check(math.abs(p5.addon.DB.Get("hud", "scale") - 1.30) < 0.01
        and compatPage.resetBtn.caption:GetText() == "再次点击确认恢复默认",
        "F04: First click on Reset arms confirmation without resetting profile")
    compatPage.resetBtn._scripts.OnClick(compatPage.resetBtn, "LeftButton")
    check(math.abs(p5.addon.DB.Get("hud", "scale") - 1.0) < 0.01,
        "F04: Second click resets profile defaults cleanly")

    -- F05: rotationOnly disables fixed toggles + atomic combat preset queue
    p5.addon.DB.SetHUDMode("rotationOnly")
    p5.addon.Shell.Open("rot")
    local rotPg5 = p5.env.TigerHUDMainFrame.viewport._children[2]
    check(rotPg5 and rotPg5.rotBadge._disabled == true and rotPg5.rotEnabled._disabled == true,
        "F05: In rotationOnly mode, rotEnabled and rotBadge toggles are explicitly disabled")
    p5.addon.Shell.Open("mode")
    local modePg5 = p5.env.TigerHUDMainFrame.viewport._children[3]
    p5.setCombat(true)
    p5.fire("PLAYER_REGEN_DISABLED")
    modePg5.presetVitalsOnly._scripts.OnClick(modePg5.presetVitalsOnly, "LeftButton")
    check(p5.addon.Events.PendingOOCCount() >= 1,
        "F05: Clicking 仅留血条/资源球 preset in combat queues atomic OOC transition")
    p5.setCombat(false)
    p5.fire("PLAYER_REGEN_ENABLED")
    check(p5.addon.DB.GetHUDMode() == "fullBronze"
        and p5.addon.DB.Get("hud", "zone3Enabled") == false
        and p5.addon.DB.Get("hud", "zone1Enabled") == false,
        "F05: Leaving combat atomically applies BOTH fullBronze mode and disabled 6 zones")
    p5.addon.setAllZonesEnabled(true)

    -- F06: TargetDebuffZone handle maintains >=88px hitbox even with 1 debuff
    p5.addon.importHUDZonesTable({zone2 = {7386}})
    local z2f = p5.addon.getTargetDebuffZoneFrame()
    check(z2f and z2f.handle and z2f.handle:GetWidth() >= 88,
        "F06: Single-debuff TargetDebuffZone handle maintains >=88px draggable width (got " .. tostring(z2f and z2f.handle and z2f.handle:GetWidth()) .. ")")

    -- F08: Uncurated long-buff name heuristic blocks Forever long buffs from Step 2 before OOC observation
    local diagBefore = p5.addon.getBuffMonitorDiagnostics()
    check(diagBefore.autoSelfShort == true and diagBefore.autoCandidateCount >= 1,
        "F08: Auto short self-buff diagnostics report active candidate set")
    p5.env.C_UnitAuras.GetAuraDataByIndex = function(u, idx, flt)
        if u == "player" and idx == 1 and flt == "HELPFUL" then
            return {spellId = 999001, name = "永恒命令怒吼", duration = 120, expirationTime = 1120, sourceUnit = "player", icon = 132333}
        end
        return nil
    end
    p5.fire("UNIT_AURA", "player")
    check(not p5.env.TigerHUDBuffMonitor.autoTiles[1]:IsShown(),
        "F08: Long-buff name heuristic blocks uncurated 永恒命令怒吼 (999001) from auto short display")

    -- Post-login (+20s) RotationAdvisor.PruneUnusedClasses regression test (eliminates 15s-after-login error storm!)
    p5.tick(20)
    local pruneEvOK = pcall(p5.fire, "SPELL_UPDATE_COOLDOWN")
    check(pruneEvOK == true, "RotationAdvisor.PruneUnusedClasses executes cleanly 15s+ after login without nil global error")
    local rotClassesLeft, tacClassesLeft = 0, 0
    for _ in pairs(p5.addon.RotationAdvisor.ROTATIONS) do rotClassesLeft = rotClassesLeft + 1 end
    for _ in pairs(p5.addon.RotationAdvisor.TACTICAL_RULES) do tacClassesLeft = tacClassesLeft + 1 end
    check(rotClassesLeft == 1 and p5.addon.RotationAdvisor.ROTATIONS.WARRIOR ~= nil,
        "RotationAdvisor.PruneUnusedClasses keeps only active class in ROTATIONS (left=" .. rotClassesLeft .. ")")
    check(tacClassesLeft == 1 and p5.addon.RotationAdvisor.TACTICAL_RULES.WARRIOR ~= nil,
        "RotationAdvisor.PruneUnusedClasses keeps only active class in TACTICAL_RULES (left=" .. tacClassesLeft .. ")")
    local repeatEvOK = pcall(p5.fire, "SPELL_UPDATE_COOLDOWN")
    check(repeatEvOK == true, "Subsequent events after class pruning run cleanly with zero errors")

    -- TargetDebuffZone active-only mode (hide grey missing presets, show only active debuffs)
    do
        local targetDebuffs = {}
        local dz = makeEnv({
            class = "WARRIOR",
            talents = {17, 34, 0},
            learned = {[7386]=true, [772]=true, [1160]=true, [23881]=true},
            spellNames = {[7386]="破甲攻击", [772]="撕裂", [1160]="挫志怒吼", [23881]="嗜血"},
            spellBook = {
                {id=7386, name="破甲攻击"}, {id=772, name="撕裂"},
                {id=1160, name="挫志怒吼"}, {id=23881, name="嗜血"},
            },
            targetExists = true, targetEnemy = true,
        })
        dz.env.C_UnitAuras.GetAuraDataBySpellName = function(unit, name, filter)
            if unit == "target" and filter == "HARMFUL" then return targetDebuffs[name] end
            return nil
        end
        dz.fire("PLAYER_LOGIN")
        dz.fire("PLAYER_ENTERING_WORLD")
        dz.addon.importHUDZonesTable({zone2 = {7386, 772, 1160}})
        local z2 = dz.addon.getTargetDebuffZoneFrame()

        -- Default OFF: all 3 preset debuffs shown as grey missing placeholders with "补"
        check(dz.addon.getTargetDebuffActiveOnly() == false, "zone2ActiveOnly defaults to false")
        check(z2.tiles[1]:IsShown() and z2.tiles[2]:IsShown() and z2.tiles[3]:IsShown(),
            "Default mode shows all 3 configured debuff slots even when missing")
        check(z2.tiles[1].wantMissingCue == true and z2.tiles[2].wantMissingCue == true,
            "Default mode marks missing debuffs with '补' reminder cue")

        -- Enable active-only mode with NO active debuffs on target -> 0 tiles shown, 0 grey placeholders!
        local okSet = dz.addon.setTargetDebuffActiveOnly(true)
        check(okSet == true and dz.addon.getTargetDebuffActiveOnly() == true,
            "setTargetDebuffActiveOnly(true) enables active-only target debuff mode")
        check(not z2.tiles[1]:IsShown() and not z2.tiles[2]:IsShown() and not z2.tiles[3]:IsShown(),
            "Active-only mode hides all grey missing preset tiles when target has no matching debuffs")

        -- Apply ONLY the 2nd preset debuff (撕裂 772) -> packs cleanly into tile[1] with full color & no "补", tiles 2..3 hidden!
        targetDebuffs["撕裂"] = {spellId = 772, name = "撕裂", duration = 15, expirationTime = 1015, applications = 1}
        dz.fire("UNIT_AURA", "target")
        check(z2.tiles[1]:IsShown() and z2.tiles[1].spellID == 772 and z2.tiles[1].wantMissingCue == false,
            "Active-only mode packs active debuff 撕裂 (772) into first visible slot with zero gap and no missing cue")
        check(not z2.tiles[2]:IsShown() and not z2.tiles[3]:IsShown(),
            "Active-only mode keeps inactive preset debuffs (7386, 1160) completely hidden")

        -- Clear debuff -> tile[1] hides immediately
        targetDebuffs["撕裂"] = nil
        dz.fire("UNIT_AURA", "target")
        check(not z2.tiles[1]:IsShown(), "Active-only mode immediately hides tile when debuff expires")

        -- LayoutEdit still displays handle + editBox outline when active-only hides all tiles
        dz.addon.LayoutEdit.SetEditing(true)
        check(z2.handle:IsShown() and z2.editBox and z2.editBox:IsShown(),
            "LayoutEdit shows handle and editBox outline for Zone 2 even in active-only mode with 0 active debuffs")
        dz.addon.LayoutEdit.SetEditing(false)
        check(not z2.editBox:IsShown(), "Exiting LayoutEdit hides Zone 2 editBox outline")

        -- THUD1 share string da= roundtrip
        local sActive = dz.addon.DB.ExportHUDString()
        check(sActive:find("da=1", 1, true) ~= nil, "THUD1 export encodes da=1 when zone2ActiveOnly is enabled")
        dz.addon.setTargetDebuffActiveOnly(false)
        local sNormal = dz.addon.DB.ExportHUDString()
        check(sNormal:find("da=0", 1, true) ~= nil, "THUD1 export encodes da=0 when zone2ActiveOnly is disabled")
        check(z2.tiles[1]:IsShown() and z2.tiles[2]:IsShown() and z2.tiles[3]:IsShown(),
            "Disabling active-only mode restores all 3 preset tiles immediately")
        dz.addon.DB.ImportHUDString(sActive)
        check(dz.addon.getTargetDebuffActiveOnly() == true, "THUD1 import restores da=1 accurately")

        -- ZonesLayoutPage UI toggle visibility & click binding on Zone 2 tab
        dz.addon.Shell.Open("zones")
        local zp = dz.env.TigerHUDMainFrame.viewport._children[1]
        zp.zoneTabs.zone2._scripts.OnClick(zp.zoneTabs.zone2, "LeftButton")
        check(zp.zone2ActiveOnlyToggle and zp.zone2ActiveOnlyToggle:IsShown() and not zp.autoShortBuffToggle:IsShown(),
            "Selecting Zone 2 tab in 技能栏位 shows zone2ActiveOnlyToggle and hides Zone 1 toggle")
        check(zp.zone2ActiveOnlyToggle:GetChecked() == true, "zone2ActiveOnlyToggle reflects current true state")
        zp.zone2ActiveOnlyToggle._scripts.OnClick(zp.zone2ActiveOnlyToggle, "LeftButton")
        check(dz.addon.getTargetDebuffActiveOnly() == false,
            "Clicking zone2ActiveOnlyToggle updates zone2ActiveOnly setting cleanly")
    end

    -- Exact HP display & mouseover tooltip (readable + Interface 16001 Secret Values passthrough)
    do
        local curHP, maxHP = 5000, 5000
        local tgtCur, tgtMax = 12400, 15000
        local totCur, totMax = 3800, 4000
        local hp = makeEnv({
            class = "WARRIOR",
            talents = {17, 34, 0},
            learned = {[23881]=true, [1680]=true},
            spellNames = {[23881]="嗜血", [1680]="旋风斩"},
        })
        hp.env.UnitExists = function(u) return u == "player" or u == "target" or u == "targettarget" end
        hp.env.UnitHealth = function(u)
            if u == "player" then return curHP
            elseif u == "target" then return tgtCur
            elseif u == "targettarget" then return totCur end
            return 0
        end
        hp.env.UnitHealthMax = function(u)
            if u == "player" then return maxHP
            elseif u == "target" then return tgtMax
            elseif u == "targettarget" then return totMax end
            return 0
        end

        local doubleLines = {}
        local tipLineCount = 0
        local rightFSList = {}
        local tipOwner = nil
        local function unwrapVal(v)
            if type(v) == "table" and v.__secret then return v.val end
            return v
        end
        local function makeRightFS()
            local fs = {
                _text = "",
                _shown = false,
                SetText = function(self, t) self._text = tostring(t or "") end,
                GetText = function(self) return self._text end,
                SetFormattedText = function(self, fmt, ...)
                    local args = {...}
                    for i = 1, #args do args[i] = unwrapVal(args[i]) end
                    self._text = string.format(fmt, unpack(args))
                end,
                Show = function(self) self._shown = true end,
                Hide = function(self) self._shown = false end,
                IsShown = function(self) return self._shown end,
            }
            return fs
        end
        hp.env.GameTooltip = {
            GetName = function() return "GameTooltip" end,
            SetOwner = function(_, o) tipOwner = o; tipLineCount = 0; doubleLines = {} end,
            IsOwned = function(_, o) return tipOwner == o end,
            SetUnit = function() tipLineCount = 2 end,
            NumLines = function() return tipLineCount end,
            AddDoubleLine = function(_, left, right)
                -- Simulate WoW rejecting raw secret tables if passed directly to AddDoubleLine
                if type(right) == "table" and right.__secret then error("secret value forbidden") end
                tipLineCount = tipLineCount + 1
                local fs = makeRightFS()
                fs._text = tostring(right or "")
                fs._shown = (right ~= nil and right ~= "")
                rightFSList[tipLineCount] = fs
                hp.env["GameTooltipTextRight" .. tipLineCount] = fs
                doubleLines[#doubleLines + 1] = {left = left, right = right, line = tipLineCount}
            end,
            Show = function() end,
            Hide = function() tipOwner = nil end,
        }

        hp.fire("PLAYER_LOGIN")
        hp.fire("PLAYER_ENTERING_WORLD")
        hp.tick(0.5)

        local frame = hp.env.TigerHUDFrame
        -- 1. Readable HP bar: compact default, exact current/max on hover + tooltip line, live update while hovered
        check(frame.player.text:GetText() == "5000 · 100%",
            "Readable player bar defaults to compact HP + % (got " .. tostring(frame.player.text:GetText()) .. ")")
        check(frame.target.text:GetText() == "12.4k · 83%",
            "Readable target bar defaults to compact k-format HP + % (got " .. tostring(frame.target.text:GetText()) .. ")")

        frame.player.clickButton._scripts.OnEnter(frame.player.clickButton)
        check(frame.player.text:GetText() == "5000 / 5000",
            "Hovering readable player bar switches bar text to exact current / max (got " .. tostring(frame.player.text:GetText()) .. ")")
        check(#doubleLines == 1 and doubleLines[1].left == "生命值" and doubleLines[1].right == "5000 / 5000 (100%)",
            "Hovering readable player bar appends exact 生命值 tooltip row (got " .. tostring(doubleLines[1] and doubleLines[1].right) .. ")")

        -- Live health change while hovered keeps exact format
        curHP = 3240
        hp.fire("UNIT_HEALTH", "player")
        check(frame.player.text:GetText() == "3240 / 5000",
            "UNIT_HEALTH while hovered updates exact current / max live (got " .. tostring(frame.player.text:GetText()) .. ")")

        -- Leaving restores compact format
        frame.player.clickButton._scripts.OnLeave(frame.player.clickButton)
        check(frame.player.text:GetText() == "3240 · 65%",
            "Leaving player bar restores compact HP + % immediately (got " .. tostring(frame.player.text:GetText()) .. ")")

        -- Target hover shows un-abbreviated integer HP + tooltip line
        frame.target.clickButton._scripts.OnEnter(frame.target.clickButton)
        check(frame.target.text:GetText() == "12400 / 15000",
            "Hovering target bar switches from 12.4k to exact 12400 / 15000 (got " .. tostring(frame.target.text:GetText()) .. ")")
        check(#doubleLines == 1 and doubleLines[1].right == "12400 / 15000 (83%)",
            "Hovering target bar appends exact 生命值 tooltip row (got " .. tostring(doubleLines[1] and doubleLines[1].right) .. ")")
        frame.target.clickButton._scripts.OnLeave(frame.target.clickButton)
        check(frame.target.text:GetText() == "12.4k · 83%",
            "Leaving target bar restores 12.4k · 83% (got " .. tostring(frame.target.text:GetText()) .. ")")

        -- Target-of-Target hover also appends 生命值 line to tooltip
        if frame.targetOfTarget then
            frame.targetOfTarget._scripts.OnEnter(frame.targetOfTarget)
            check(#doubleLines == 1 and doubleLines[1].left == "生命值" and doubleLines[1].right == "3800 / 4000 (95%)",
                "Hovering Target-of-Target appends exact 生命值 tooltip row (got " .. tostring(doubleLines[1] and doubleLines[1].right) .. ")")
            frame.targetOfTarget._scripts.OnLeave(frame.targetOfTarget)
        end

        -- Readable 0 / 0 edge case never leaks "0 / 0" onto bar or tooltip
        curHP, maxHP = 0, 0
        hp.fire("UNIT_HEALTH", "player")
        check(frame.player.text:GetText() == "—",
            "Readable 0 / 0 HP falls back to — instead of 0 / 0 (got " .. tostring(frame.player.text:GetText()) .. ")")
        frame.player.clickButton._scripts.OnEnter(frame.player.clickButton)
        check(#doubleLines == 0, "Readable 0 / 0 HP skips adding bogus 0 / 0 tooltip row")
        frame.player.clickButton._scripts.OnLeave(frame.player.clickButton)

        -- 2. Interface 16001 Secret Values C++ SetFormattedText passthrough
        local function mkSecret(val) return {__secret = true, val = val} end
        local origIsSecret = hp.env.issecretvalue
        hp.env.issecretvalue = function(v)
            return (type(v) == "table" and v.__secret == true) or origIsSecret(v)
        end
        hp.env.CurveConstants = {ScaleTo100 = {}}
        hp.env.UnitHealthPercent = function(u)
            if u == "player" then return mkSecret(math.floor(unwrapVal(curHP) / unwrapVal(maxHP) * 100 + 0.5)) end
            if u == "target" then return mkSecret(math.floor(unwrapVal(tgtCur) / unwrapVal(tgtMax) * 100 + 0.5)) end
            return mkSecret(0)
        end
        hp.env.AbbreviateNumbers = function(v)
            local n = unwrapVal(v)
            if n >= 1000000 then return string.format("%.1fM", n / 1000000) end
            if n >= 1000 then return string.format("%.1fk", n / 1000) end
            return tostring(n)
        end
        -- Upgrade player/target FontString:SetFormattedText to mirror C++ secret-number passthrough
        for _, fs in ipairs({frame.player.text, frame.target.text}) do
            fs.SetFormattedText = function(self, fmt, ...)
                local args = {...}
                for i = 1, #args do args[i] = unwrapVal(args[i]) end
                self._text = string.format(fmt, unpack(args))
            end
        end

        curHP, maxHP = mkSecret(4825), mkSecret(5120)
        tgtCur, tgtMax = mkSecret(2400000), mkSecret(2890000)
        hp.fire("UNIT_HEALTH", "player")
        hp.fire("UNIT_HEALTH", "target")

        check(frame.player.text:GetText() == "4825 · 94%",
            "16001 Secret Values: player bar displays exact integer HP + % via C++ SetFormattedText (got " .. tostring(frame.player.text:GetText()) .. ")")
        check(frame.target.text:GetText() == "2.4M · 83%",
            "16001 Secret Values: target bar uses AbbreviateNumbers + % for raid bosses (got " .. tostring(frame.target.text:GetText()) .. ")")

        -- Hover player under Secret Values: bar switches to exact current/max & tooltip right FS renders exact HP + %
        frame.player.clickButton._scripts.OnEnter(frame.player.clickButton)
        check(frame.player.text:GetText() == "4825 / 5120",
            "16001 Secret Values: hovering player bar switches to exact 4825 / 5120 (got " .. tostring(frame.player.text:GetText()) .. ")")
        local tipRight = #doubleLines >= 1 and rightFSList[doubleLines[1].line]
        check(tipRight and tipRight:IsShown() and tipRight:GetText() == "4825 / 5120 (94%)",
            "16001 Secret Values: hovering player bar populates GameTooltip right FontString via C++ SetFormattedText (got " .. tostring(tipRight and tipRight:GetText()) .. ")")

        -- Live secret HP update while hovered stays exact
        curHP = mkSecret(3100)
        hp.fire("UNIT_HEALTH", "player")
        check(frame.player.text:GetText() == "3100 / 5120",
            "16001 Secret Values: live UNIT_HEALTH while hovered updates exact 3100 / 5120 (got " .. tostring(frame.player.text:GetText()) .. ")")

        frame.player.clickButton._scripts.OnLeave(frame.player.clickButton)
        check(frame.player.text:GetText() == "3100 · 61%",
            "16001 Secret Values: leaving player bar restores 3100 · 61% (got " .. tostring(frame.player.text:GetText()) .. ")")

        -- Hover target under Secret Values: switches from 2.4M to exact integer HP + tooltip line
        frame.target.clickButton._scripts.OnEnter(frame.target.clickButton)
        check(frame.target.text:GetText() == "2400000 / 2890000",
            "16001 Secret Values: hovering target bar switches to exact 2400000 / 2890000 (got " .. tostring(frame.target.text:GetText()) .. ")")
        local tgtTipRight = #doubleLines >= 1 and rightFSList[doubleLines[1].line]
        check(tgtTipRight and tgtTipRight:IsShown() and tgtTipRight:GetText() == "2400000 / 2890000 (83%)",
            "16001 Secret Values: hovering target bar populates GameTooltip right FontString (got " .. tostring(tgtTipRight and tgtTipRight:GetText()) .. ")")
        frame.target.clickButton._scripts.OnLeave(frame.target.clickButton)
        check(frame.target.text:GetText() == "2.4M · 83%",
            "16001 Secret Values: leaving target bar restores 2.4M · 83% (got " .. tostring(frame.target.text:GetText()) .. ")")

        local _, hpErrCount = hp.addon.Safe.getErrors()
        check(hpErrCount == 0, "Zero runtime errors during readable & 16001 Secret Values HP hover tests (got " .. tostring(hpErrCount) .. ")")
    end

    -- Redesigned Rogue ComboPoints v2 (arched jewel crown on center orb + beveled glowing monitor strip)
    do
        local curCP = 0
        local cp = makeEnv({
            class = "ROGUE",
            talents = {15, 36, 0},
            learned = {[1752]=true, [2098]=true},
            spellNames = {[1752]="邪恶攻击", [2098]="刺骨"},
            targetExists = true, targetEnemy = true, combo = 0,
        })
        cp.env.GetComboPoints = function() return curCP end
        cp.env.GetMaxComboPoints = function() return 5 end
        cp.fire("PLAYER_LOGIN")
        cp.fire("PLAYER_ENTERING_WORLD")
        cp.tick(0.30)

        local fh = cp.env.TigerHUDFrame
        local crown = fh.tftCombo
        check(crown and crown:IsShown(), "Full Bronze Rogue combo crown is visible when targeting an enemy even at 0/5")
        check(crown._parent == fh.primary, "Combo crown docks onto center orb (hud.primary), NOT occluded inside hud.target")
        check(crown:GetFrameLevel() > fh.primary.fill:GetFrameLevel() + 5,
            "Combo crown frame level sits strictly above orb fill and SwingTimerRing")

        -- Verify 5-point stepped diadem sizing & horizontal clearance within the 118px gap between Zone 3 & Zone 4
        local kids = crown._children
        check(#kids == 5, "Combo crown renders 5 diamond gem sockets (got " .. #kids .. ")")
        check(kids[3]._w == 26 and kids[2]._w == 23 and kids[1]._w == 21,
            "Combo crown uses stepped diadem sizing (21 / 23 / 26 / 23 / 21)")
        check(not kids[1].fill:IsShown() and not kids[1].glow:IsShown(),
            "At 0/5 combo points, sockets remain visible while fills & glows stay hidden")
        check(crown._scripts.OnUpdate == nil, "At 0/5 combo points, zero idle OnUpdate script is attached")

        -- Gain points 0 -> 3: verify color ramp, pop animation attaches & cleanly stops after 0.25s
        curCP = 3
        cp.fire("UNIT_POWER_UPDATE", "player", "COMBO_POINTS")
        check(kids[1].fill:IsShown() and kids[3].fill:IsShown() and not kids[4].fill:IsShown(),
            "At 3/5 combo points, exactly gems 1..3 are lit")
        check(kids[1].glow:IsShown() and kids[3].glow:IsShown() and not kids[4].glow:IsShown(),
            "At 3/5 combo points, additive glows light only active gems 1..3")
        check(type(crown._scripts.OnUpdate) == "function",
            "Gaining combo points triggers brief pop animation OnUpdate")
        cp.tick(0.30)
        check(crown._scripts.OnUpdate == nil,
            "Pop animation cleanly detaches OnUpdate back to nil once settled (<5 CP)")

        -- Hit 5/5 max combo: all gems ignite crimson + breathing pulse activates
        curCP = 5
        cp.fire("UNIT_POWER_UPDATE", "player", "COMBO_POINTS")
        check(kids[5].fill:IsShown() and kids[1].fill._vcolor[2] < 0.25 and kids[1].fill._vcolor[1] == 1.0,
            "At 5/5 max combo, all gems ignite blazing finisher crimson")
        check(type(crown._scripts.OnUpdate) == "function",
            "At 5/5 max combo, breathing glow pulse OnUpdate is active")

        -- Spend back to 0: pulse stops cleanly with zero leftover OnUpdate
        curCP = 0
        cp.fire("UNIT_POWER_UPDATE", "player", "COMBO_POINTS")
        check(not kids[1].fill:IsShown() and crown._scripts.OnUpdate == nil,
            "Spending 5 -> 0 combo points clears gems and detaches OnUpdate immediately")

        -- Monitor-Only mode: beveled glowing strip + specular sheen + zero child leak
        cp.addon.DB.SetHUDMode("monitorOnly")
        curCP = 5
        cp.fire("UNIT_POWER_UPDATE", "player", "COMBO_POINTS")
        local mc = fh.compactCombo
        check(mc and mc:IsShown() and not crown:IsShown(), "MonitorOnly mode shows compact combo strip and hides arched crown")
        local seg1 = mc._children[1]
        check(seg1 and seg1.fill:IsShown() and seg1.sheen:IsShown() and seg1.glow:IsShown(),
            "MonitorOnly lit segments render fill, specular top sheen, and additive glow")
        curCP = 0
        cp.fire("UNIT_POWER_UPDATE", "player", "COMBO_POINTS")
        check(mc._scripts.OnUpdate == nil and not seg1.sheen:IsShown() and not seg1.glow:IsShown(),
            "MonitorOnly spending 5 -> 0 hides sheen/glow and detaches OnUpdate cleanly")

        local _, cpErrCount = cp.addon.Safe.getErrors()
        check(cpErrCount == 0, "Zero runtime errors during ComboPoints v2 crown & monitor strip tests")
    end

    -- Static LuaJIT bytecode undefined-global gate across ALL addon files in TigerHUD.toc
    local okBC, bc = pcall(require, "jit.bc")
    if okBC and bc then
        local allowedGlobals = {}
        for _, g in ipairs({
            "_G","pairs","ipairs","next","type","tostring","tonumber","select","unpack","pcall","xpcall","error","assert",
            "setmetatable","getmetatable","rawget","rawset","rawequal","math","string","table","bit","bit32","print",
            "CreateFrame","UIParent","Minimap","GameTooltip","GameTooltip_SetDefaultAnchor","DEFAULT_CHAT_FRAME",
            "SlashCmdList","UISpecialFrames","SLASH_TIGERHUD1","SLASH_TIGERHUD2","TigerHUDAccountDB","TigerHUDDB",
            "STANDARD_TEXT_FONT","RAID_CLASS_COLORS","CUSTOM_CLASS_COLORS","PowerBarColor","FACTION_BAR_COLORS",
            "Enum","Constants","CurveConstants","NameUtil","Settings","GetTime","InCombatLockdown","issecretvalue",
            "canaccesstable","UnitGUID","UnitClass","UnitFullName","UnitName","GetRealmName","UnitExists","UnitCanAttack",
            "UnitAffectingCombat","CheckInteractDistance","UnitIsUnit","UnitIsDeadOrGhost","UnitIsPlayer","UnitLevel",
            "UnitClassification","UnitHealth","UnitHealthMax","UnitHealthPercent","UnitPowerType","UnitPower",
            "UnitPowerMax","UnitPowerPercent","UnitSelectionColor","UnitReaction","UnitAttackSpeed","UnitRangedDamage",
            "UnitCastingInfo","UnitChannelInfo","UnitCastingDuration","UnitChannelDuration","UnitEmpoweredChannelDuration",
            "UnitIsVisible","IsInInstance","GetNumGroupMembers","GetNumShapeshiftForms","GetShapeshiftFormInfo",
            "GetShapeshiftFormCooldown","GetShapeshiftForm","GetActionBarPage","GetBonusBarOffset","GetNumTalentTabs",
            "GetTalentTabInfo","RegisterUnitWatch","UnregisterUnitWatch","hooksecurefunc","GetCVarBool","GetCursorInfo",
            "ClearCursor","GetCursorPosition","IsShiftKeyDown","GetMacroSpell","GetActionInfo","GetBindingKey",
            "GetBindingAction","GetBindingText","GetActionButtonForID","GetSpellBaseCooldown","GetSpellCooldown",
            "GetSpellInfo","GetSpellTexture","IsCurrentSpell","IsPlayerSpell","IsSpellKnown","IsStealthed",
            "GetWeaponEnchantInfo","GetTotemInfo","GetTotemTimeLeft","GetMultiCastTotemSpells","GetComboPoints",
            "GetMaxComboPoints","CreateUnitHealPredictionCalculator","UnitGetDetailedHealPrediction",
            "GetInventoryItemTexture","GetInventoryItemID","GetItemInfo","GetItemInfoInstant","GetAddOnMetadata","IsAddOnLoaded","LoadAddOn",
            "C_Spell","C_SpellBook","C_UnitAuras","C_LossOfControl","C_Secrets","C_Timer","C_AddOns","C_CVar","C_Item",
            "C_ActionBar","C_AssistedCombat","C_SpellActivationOverlay","C_DurationUtil","C_SpecializationInfo",
            "C_ClassTalents","C_NamePlate","C_StringUtil","C_Traits","GetSpecialization","GetSpecializationInfo",
            "GetActiveTalentGroup","GetActiveSpecGroup","PlayerFrame","TargetFrame","TotemFrame","PlayerCastingBarFrame",
            "OverlayPlayerCastingBarFrame","CastingBarFrame","ActionButtonDown","MultiActionButtonDown",
        }) do allowedGlobals[g] = true end
        local unexpected = {}
        for _, path in ipairs(tocFiles) do
            local chunk = assert(loadfile(path))
            local out = {}
            bc.dump(chunk, {write = function(_, s) out[#out + 1] = s end, flush = function() end}, true)
            for line in table.concat(out):gmatch("[^\n]+") do
                local name = line:match("GGET%s+%d+%s+%d+%s+;%s+\"([^\"]+)\"")
                if name and not allowedGlobals[name] then
                    unexpected[#unexpected + 1] = path .. ":" .. name
                end
            end
        end
        check(#unexpected == 0,
            "Static bytecode audit confirms ZERO unexpected/undefined global reads across all addon files"
                .. (#unexpected > 0 and (" (" .. table.concat(unexpected, ", ") .. ")") or ""))
    end
end

-- =========================================================================
-- SUMMARY
-- =========================================================================
print(string.format("TigerHUD verify_addon.lua: %d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end
