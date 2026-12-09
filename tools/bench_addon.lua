-- Automated Performance & Allocation Regression Gate for TigerHUD (Interface 16001)
-- Run via: luajit tools/bench_addon.lua
-- Enforces hard budgets across Idle OOC, Solo Combat, 40-Man Raid Storm,
-- DB.Get scaling, Safe.field zero-alloc, and ElvUI 10-bar Stance Dance KeyBindings.

local ADDON_DIR = "TigerHUD"
local tocFile = assert(io.open(ADDON_DIR .. "/TigerHUD.toc", "r"))
local tocFiles = {}
for line in tocFile:lines() do
    line = line:gsub("\r$", "")
    if not line:match("^%s*#") and not line:match("^%s*$") then
        tocFiles[#tocFiles + 1] = ADDON_DIR .. "/" .. line:gsub("\\", "/")
    end
end
tocFile:close()

local passed, failed = 0, 0
local function assertBudget(cond, label, detail)
    if cond then
        passed = passed + 1
        print(string.format("  [PASS] %-44s %s", label, detail or ""))
    else
        failed = failed + 1
        print(string.format("  [FAIL] %-44s %s", label, detail or ""))
    end
end

local function buildEnv()
    local stats = {
        pcalls = 0,
        api = {},
        widgetTotal = 0,
        widgetRedundant = 0,
        onUpdateCalls = 0,
        eventDispatches = 0,
    }
    local function resetStats()
        stats.pcalls = 0
        stats.api = {}
        stats.widgetTotal = 0
        stats.widgetRedundant = 0
        stats.onUpdateCalls = 0
        stats.eventDispatches = 0
    end
    local function cAPI(name) stats.api[name] = (stats.api[name] or 0) + 1 end
    local function cWid(redundant)
        stats.widgetTotal = stats.widgetTotal + 1
        if redundant then stats.widgetRedundant = stats.widgetRedundant + 1 end
    end

    local now = 1000.0
    local inCombat, targetExists, targetEnemy, isRaid = false, false, false, false
    local allFrames, eventFrames, unitEventFrames = {}, {}, {}

    local env = {}
    setmetatable(env, {__index = _G})
    env._G = env

    local real_pcall = _G.pcall
    env.pcall = function(fn, ...)
        stats.pcalls = stats.pcalls + 1
        return real_pcall(fn, ...)
    end

    local function newRegion(kind, parent)
        local r = {
            _kind = kind, _parent = parent, _shown = true, _alpha = 1,
            _w = 100, _h = 20, _text = "", _tex = nil, _val = 0, _min = 0, _max = 1,
        }
        function r:Show() cWid(self._shown == true); self._shown = true end
        function r:Hide() cWid(self._shown == false); self._shown = false end
        function r:SetShown(v) v = not not v; cWid(self._shown == v); self._shown = v end
        function r:IsShown() return self._shown end
        function r:IsVisible() return self._shown and (not self._parent or self._parent:IsVisible()) end
        function r:SetAlpha(a) cWid(self._alpha == a); self._alpha = a end
        function r:GetAlpha() return self._alpha end
        function r:SetAlphaFromBoolean(v, a, b) self._alpha = v and (a or 1) or (b or 0) end
        function r:SetSize(w, h) cWid(self._w == w and self._h == h); self._w, self._h = w, h end
        function r:SetWidth(w) cWid(self._w == w); self._w = w end
        function r:SetHeight(h) cWid(self._h == h); self._h = h end
        function r:GetWidth() return self._w end
        function r:GetHeight() return self._h end
        function r:ClearAllPoints() cWid(false) end
        function r:SetPoint() cWid(false) end
        function r:SetAllPoints() end
        function r:SetTexture(t) cWid(self._tex == t); self._tex = t end
        function r:GetTexture() return self._tex end
        function r:SetColorTexture() cWid(false) end
        function r:SetVertexColor(cr, cg, cb, ca)
            local same = self._vr == cr and self._vg == cg and self._vb == cb and self._va == (ca or 1)
            cWid(same)
            self._vr, self._vg, self._vb, self._va = cr, cg, cb, (ca or 1)
        end
        function r:SetTexCoord() end
        function r:SetBlendMode() end
        function r:SetDesaturated() end
        function r:SetAtlas() end
        function r:AddMaskTexture() end
        function r:SetText(t) t = tostring(t or ""); cWid(self._text == t); self._text = t end
        function r:GetText() return self._text end
        function r:SetFormattedText(fmt, ...) local s = string.format(fmt, ...); cWid(self._text == s); self._text = s end
        function r:SetTextColor() cWid(false) end
        function r:SetJustifyH() end; function r:SetJustifyV() end
        function r:SetWordWrap() end; function r:SetMaxLines() end
        function r:SetShadowColor() end; function r:SetShadowOffset() end
        function r:SetFontObject() end; function r:GetFont() return "Fonts\\FRIZQT__.TTF", 12, "" end; function r:SetFont() end
        function r:CreateAnimationGroup()
            local ag = {_playing = false}
            function ag:SetLooping() end
            function ag:CreateAnimation()
                local a = {}
                function a:SetScaleFrom() end; function a:SetScaleTo() end
                function a:SetFromAlpha() end; function a:SetToAlpha() end
                function a:SetDuration() end; function a:SetSmoothing() end
                return a
            end
            function ag:SetScript() end
            function ag:Play() self._playing = true end
            function ag:Stop() self._playing = false end
            function ag:IsPlaying() return self._playing end
            return ag
        end
        return r
    end

    local function createFrame(ftype, name, parent)
        local f = newRegion(ftype, parent)
        f._name = name; f._level = 1; f._scale = 1; f._mouse = true
        f._scripts = {}; f._attrs = {}; f._events = {}
        function f:GetParent() return self._parent end; function f:SetParent(p) self._parent = p end
        function f:GetName() return self._name end
        function f:IsForbidden() return false end; function f:IsProtected() return false end
        function f:SetScale(s) self._scale = s end; function f:GetScale() return self._scale end
        function f:SetFrameLevel(l) self._level = l end; function f:GetFrameLevel() return self._level end
        function f:SetFrameStrata() end; function f:EnableMouse(v) self._mouse = not not v end
        function f:IsMouseEnabled() return self._mouse end
        function f:SetMouseClickEnabled() end; function f:EnableMouseMotion() end; function f:SetHideTooltipInCombat() end
        function f:SetMovable() end; function f:SetClampedToScreen() end; function f:SetClampRectInsets() end
        function f:RegisterForClicks() end; function f:RegisterForDrag() end
        function f:StartMoving() end; function f:StopMovingOrSizing() end
        function f:GetCenter() return 960, 340 end; function f:GetLeft() return 100 end; function f:GetBottom() return 100 end
        function f:SetAttribute(k, v) self._attrs[k] = v end; function f:GetAttribute(k) return self._attrs[k] end
        function f:CreateTexture() return newRegion("Texture", self) end
        function f:CreateMaskTexture() return newRegion("MaskTexture", self) end
        function f:CreateFontString() return newRegion("FontString", self) end
        function f:SetPushedTexture() end; function f:SetHighlightTexture() end
        function f:SetOrientation() end; function f:SetRotatesTexture() end
        function f:SetStatusBarTexture() self._sbTex = newRegion("Texture", self) end
        function f:GetStatusBarTexture() return self._sbTex end
        function f:SetStatusBarColor(cr, cg, cb, ca)
            local same = self._sr == cr and self._sg == cg and self._sb == cb and self._sa == (ca or 1)
            cWid(same)
            self._sr, self._sg, self._sb, self._sa = cr, cg, cb, (ca or 1)
        end
        function f:SetMinMaxValues(mn, mx) cWid(self._min == mn and self._max == mx); self._min, self._max = mn, mx end
        function f:SetValue(v) cWid(self._val == v); self._val = v end
        function f:GetValue() return self._val end
        function f:SetValueStep() end; function f:SetObeyStepOnDrag() end; function f:SetThumbTexture() end
        function f:SetAutoFocus() end; function f:SetTextInsets() end
        function f:ClearFocus() end; function f:SetFocus() end; function f:HighlightText() end
        function f:SetChecked(v) self._checked = not not v end; function f:GetChecked() return self._checked end
        function f:SetCooldown() cWid(false) end; function f:SetCooldownFromDurationObject() cWid(false) end
        function f:Clear() cWid(false) end
        function f:SetDrawEdge() end; function f:SetDrawSwipe() end; function f:SetDrawBling() end
        function f:SetReverse() end; function f:SetSwipeTexture() end; function f:SetSwipeColor() end
        function f:SetHideCountdownNumbers() end; function f:GetCooldownTimes() return 0, 0 end
        function f:RegisterEvent(ev) self._events[ev] = true; eventFrames[self] = true; return true end
        function f:RegisterUnitEvent(ev, u1, u2)
            self._events[ev] = true; eventFrames[self] = true
            unitEventFrames[self] = unitEventFrames[self] or {}
            unitEventFrames[self][ev] = {u1 = u1, u2 = u2}
            return true
        end
        function f:UnregisterEvent(ev)
            self._events[ev] = nil
            if unitEventFrames[self] then unitEventFrames[self][ev] = nil end
        end
        function f:UnregisterAllEvents() self._events = {}; unitEventFrames[self] = nil end
        function f:SetScript(ev, fn) self._scripts[ev] = fn end
        function f:GetScript(ev) return self._scripts[ev] end
        function f:HookScript(ev, fn)
            local prev = self._scripts[ev]
            self._scripts[ev] = prev and function(...) prev(...); fn(...) end or fn
        end
        if name then env[name] = f end
        allFrames[#allFrames + 1] = f
        return f
    end

    env.CreateFrame = createFrame
    env.UIParent = createFrame("Frame", "UIParent", nil)
    env.Minimap = createFrame("Frame", "Minimap", env.UIParent)
    env.PlayerFrame = createFrame("Frame", "PlayerFrame", env.UIParent)
    env.TargetFrame = createFrame("Frame", "TargetFrame", env.UIParent)
    env.CastingBarFrame = createFrame("Frame", "CastingBarFrame", env.UIParent)
    env.GameTooltip = createFrame("GameTooltip", "GameTooltip", env.UIParent)
    env.GameTooltip.SetOwner = function() end; env.GameTooltip.IsOwned = function() return false end
    env.SlashCmdList = {}; env.UISpecialFrames = {}
    env.RAID_CLASS_COLORS = {WARRIOR = {r = 0.78, g = 0.61, b = 0.43}}
    env.PowerBarColor = {RAGE = {r = 1, g = 0, b = 0}, [1] = {r = 1, g = 0, b = 0}}
    env.FACTION_BAR_COLORS = {[2] = {r = 1, g = 0, b = 0}}
    env.Enum = {SpellBookSpellBank = {Player = 0}, SpellBookItemType = {Spell = 1}}
    env.GetTime = function() cAPI("GetTime"); return now end
    env.InCombatLockdown = function() cAPI("InCombatLockdown"); return inCombat end
    env.issecretvalue = function() cAPI("issecretvalue"); return false end
    env.canaccesstable = function() cAPI("canaccesstable"); return true end
    env.UnitGUID = function(u)
        cAPI("UnitGUID")
        return u == "player" and "Player-1234-0001" or (u == "target" and targetExists and "Creature-0-0-0-0-999-0" or nil)
    end
    env.UnitClass = function() return "WARRIOR", "WARRIOR" end
    env.UnitFullName = function(u) return u == "player" and "Moshang" or "Ragnaros", nil end
    env.UnitName = env.UnitFullName
    env.GetRealmName = function() return "ForeverCN" end
    env.UnitExists = function(u) return u == "player" or ((u == "target" or u == "targettarget") and targetExists) end
    env.UnitCanAttack = function(_, b) return b == "target" and targetExists and targetEnemy end
    env.UnitAffectingCombat = function() return inCombat end
    env.CheckInteractDistance = function() return targetExists end
    env.UnitIsUnit = function(a, b) return a == b end
    env.UnitIsDeadOrGhost = function() return false end
    env.UnitIsPlayer = function(u) return u == "player" end
    env.UnitLevel = function() return 60 end
    env.UnitClassification = function() return "worldboss" end
    env.UnitHealth = function() return 5000 end
    env.UnitHealthMax = function() return 5000 end
    env.UnitPowerType = function() return 1, "RAGE" end
    env.UnitPower = function() return 60 end
    env.UnitPowerMax = function() return 100 end
    env.UnitSelectionColor = function() return 1, 0.1, 0.1 end
    env.UnitAttackSpeed = function() return 2.6, 1.8 end
    env.UnitCastingInfo = function() return nil end
    env.UnitChannelInfo = function() return nil end
    env.IsInInstance = function() return isRaid, isRaid and "raid" or "none" end
    env.GetNumGroupMembers = function() return isRaid and 40 or 1 end
    env.GetNumShapeshiftForms = function() cAPI("GetNumShapeshiftForms"); return 3 end
    env.GetShapeshiftFormInfo = function(i) cAPI("GetShapeshiftFormInfo"); return 132349, i == 3, true, ({2457,71,2458})[i] end
    env.GetShapeshiftForm = function() return 3 end
    env.GetActionBarPage = function() return 1 end
    env.GetBonusBarOffset = function() return 7 end
    env.GetNumTalentTabs = function() return 3 end
    env.GetTalentTabInfo = function(i) return "Tab"..i, "", ({17,34,0})[i] end
    env.RegisterUnitWatch = function() end; env.UnregisterUnitWatch = function() end
    env.hooksecurefunc = function() end; env.GetCVarBool = function() return false end

    local spellNames = {
        [6673]="战斗怒吼",[100]="冲锋",[402927]="乘胜追击",[12328]="死亡之愿",[12292]="横扫攻击",
        [1680]="旋风斩",[7384]="压制",[1310222]="穿刺打击",[5308]="斩杀",[845]="顺劈斩",
        [23881]="嗜血",[1464]="猛击",[772]="撕裂",[78]="英勇打击",[2687]="血性狂暴",
        [871]="盾墙",[12975]="破釜沉舟",[6552]="拳击",[7386]="破甲攻击",[1160]="挫志怒吼",
    }
    local spellBook = {}
    for id, nm in pairs(spellNames) do spellBook[#spellBook + 1] = {id = id, name = nm} end
    env.C_Spell = {
        GetSpellInfo = function(id) cAPI("C_Spell.GetSpellInfo"); return spellNames[id] and {name = spellNames[id], iconID = 132333, spellID = id} or nil end,
        GetSpellTexture = function() return 132333 end,
        GetSpellCooldown = function() cAPI("C_Spell.GetSpellCooldown"); return {startTime = 0, duration = 0, isEnabled = true, isOnGCD = false, isActive = false} end,
        GetSpellCharges = function() return nil end,
        IsSpellUsable = function(id) return id ~= 5308 and id ~= 402927 and id ~= 7384, false end,
        IsSpellInRange = function() return true end,
        IsCurrentSpell = function() return inCombat end,
    }
    env.C_SpellBook = {
        IsSpellKnown = function(id) return spellNames[id] ~= nil end,
        GetNumSpellBookSkillLines = function() return 1 end,
        GetSpellBookSkillLineInfo = function() return {itemIndexOffset = 0, numSpellBookItems = #spellBook} end,
        GetSpellBookItemInfo = function(idx) local e = spellBook[idx]; return e and {itemType=1,spellID=e.id,name=e.name,iconID=132333,isPassive=false,isOffSpec=false} or nil end,
    }
    env.C_UnitAuras = {
        GetPlayerAuraBySpellID = function(id) return id == 6673 and {spellId=6673,duration=120,expirationTime=now+90} or nil end,
        GetAuraDataBySpellName = function() return nil end, GetAuraDataByIndex = function() return nil end,
        GetDebuffDataByIndex = function() return nil end, GetUnitAuraInstanceIDs = function() return {} end,
    }
    env.C_LossOfControl = {GetActiveLossOfControlDataCount = function() return 0 end}
    env.C_Secrets = {ShouldAurasBeSecret = function() return isRaid and inCombat end}
    env.C_Timer = {After = function(_, fn) fn() end}
    env.C_AddOns = {IsAddOnLoaded = function() return false end, GetAddOnMetadata = function() return "1.0.0" end}
    env.GetActionInfo = function() return nil end
    env.GetBindingKey = function() return nil end
    env.GetBindingAction = function() return nil end
    env.GetSpellBaseCooldown = function() return 0 end

    local addon = {}
    for _, path in ipairs(tocFiles) do
        local chunk = assert(loadfile(path))
        setfenv(chunk, env)
        assert(real_pcall(chunk, "TigerHUD", addon))
    end

    local function fire(ev, a1, a2, a3, a4)
        for f in pairs(eventFrames) do
            if f._events[ev] and f._scripts.OnEvent then
                local umap = unitEventFrames[f] and unitEventFrames[f][ev]
                if not umap or a1 == umap.u1 or a1 == umap.u2 then
                    stats.eventDispatches = stats.eventDispatches + 1
                    f._scripts.OnEvent(f, ev, a1, a2, a3, a4)
                end
            end
        end
    end

    local function tick(dt)
        now = now + dt
        for i = 1, #allFrames do
            local fn = allFrames[i]._scripts.OnUpdate
            if fn then
                stats.onUpdateCalls = stats.onUpdateCalls + 1
                fn(allFrames[i], dt)
            end
        end
    end

    return {
        env = env, addon = addon, stats = stats, resetStats = resetStats,
        fire = fire, tick = tick, eventFrames = eventFrames, unitEventFrames = unitEventFrames,
        setState = function(c, te, ten, r) inCombat, targetExists, targetEnemy, isRaid = c, te, ten, r end,
    }
end

print("=== TigerHUD Automated Performance Regression Gate ===")
local s = buildEnv()
s.fire("PLAYER_LOGIN")
s.fire("PLAYER_ENTERING_WORLD")
for _ = 1, 30 do s.tick(1/60) end

-- 1. Check Zero Global UNIT_* Subscriptions
local globalUnitCount, filteredUnitCount = 0, 0
for f in pairs(s.eventFrames) do
    for ev in pairs(f._events) do
        if ev:match("^UNIT_") then
            local umap = s.unitEventFrames[f] and s.unitEventFrames[f][ev]
            if umap then filteredUnitCount = filteredUnitCount + 1
            else globalUnitCount = globalUnitCount + 1 end
        end
    end
end
assertBudget(globalUnitCount == 0, "Zero global UNIT_* subscriptions",
    string.format("(global=%d, C-filtered=%d)", globalUnitCount, filteredUnitCount))

-- 2. Check Idle OOC (3 seconds @ 60 FPS)
s.resetStats()
collectgarbage("collect"); collectgarbage("stop")
local m0 = collectgarbage("count")
for _ = 1, 180 do s.tick(1/60) end
local idleKBPerSec = (collectgarbage("count") - m0) / 3
collectgarbage("restart")
assertBudget(s.stats.onUpdateCalls == 0, "Idle OOC active OnUpdate == 0",
    string.format("(calls=%d/s)", s.stats.onUpdateCalls / 3))
assertBudget(s.stats.pcalls == 0, "Idle OOC pcall == 0/s",
    string.format("(pcalls=%.0f/s)", s.stats.pcalls / 3))
assertBudget(s.stats.widgetTotal == 0, "Idle OOC C++ widget writes == 0/s",
    string.format("(writes=%.0f/s)", s.stats.widgetTotal / 3))
assertBudget(idleKBPerSec < 1.0, "Idle OOC Lua heap alloc < 1 KB/s",
    string.format("(alloc=%.2f KB/s)", idleKBPerSec))

-- 3. Check 40-Man Raid Storm (300 unit ev/s + 20 CD/s @ 60 FPS x 3s)
s.setState(true, true, true, true)
s.fire("PLAYER_TARGET_CHANGED")
s.fire("PLAYER_REGEN_DISABLED")
s.fire("PLAYER_ENTER_COMBAT")
s.addon.DB.Set("hud", "rotationShowBadge", true)
s.resetStats()
collectgarbage("collect"); collectgarbage("stop")
local rm0 = collectgarbage("count")
for f = 1, 180 do
    local r1 = "raid" .. ((f % 40) + 1)
    local r2 = "raid" .. (((f + 13) % 40) + 1)
    s.fire("UNIT_HEALTH", r1); s.fire("UNIT_AURA", r2); s.fire("UNIT_POWER_UPDATE", r1); s.fire("UNIT_HEAL_PREDICTION", r2)
    if f % 3 == 0 then
        s.fire("UNIT_HEALTH", "target"); s.fire("UNIT_POWER_UPDATE", "player"); s.fire("SPELL_UPDATE_COOLDOWN")
    else
        s.fire("UNIT_HEALTH", "raidpet" .. ((f % 15) + 1))
    end
    s.tick(1/60)
end
local raidKBPerSec = (collectgarbage("count") - rm0) / 3
collectgarbage("restart")
local raidPcalls = s.stats.pcalls / 3
local raidGuid = (s.stats.api["UnitGUID"] or 0) / 3
local raidStance = (s.stats.api["GetShapeshiftFormInfo"] or 0) / 3
local raidSpInfo = (s.stats.api["C_Spell.GetSpellInfo"] or 0) / 3
local raidRedundantPct = s.stats.widgetTotal > 0 and (s.stats.widgetRedundant / s.stats.widgetTotal * 100) or 0
assertBudget(raidKBPerSec < 600, "40-Man Raid alloc < 600 KB/s (vs 17,951 KB/s)",
    string.format("(alloc=%.1f KB/s)", raidKBPerSec))
assertBudget(raidPcalls < 2000, "40-Man Raid pcall < 2,000/s (vs 78,632/s)",
    string.format("(pcalls=%.0f/s)", raidPcalls))
assertBudget(raidGuid == 0, "40-Man Raid UnitGUID == 0/s (vs 3,556/s)",
    string.format("(UnitGUID=%.0f/s)", raidGuid))
assertBudget(raidStance == 0, "40-Man Raid GetShapeshiftFormInfo == 0/s",
    string.format("(stance=%.0f/s)", raidStance))
assertBudget(raidSpInfo == 0, "40-Man Raid C_Spell.GetSpellInfo == 0/s",
    string.format("(spellInfo=%.0f/s)", raidSpInfo))
assertBudget(raidRedundantPct < 5.0, "40-Man Raid redundant widget writes < 5%",
    string.format("(redundant=%.1f%%, total=%.0f/s)", raidRedundantPct, s.stats.widgetTotal / 3))

-- 4. DB.Get 5-Profile Micro-Benchmark
s.env.TigerHUDAccountDB.profiles = { Default = s.addon.DB.DefaultProfile() }
for i = 2, 5 do s.env.TigerHUDAccountDB.profiles["P" .. i] = s.addon.DB.DefaultProfile() end
s.addon.DB.Ensure(true)
collectgarbage("collect")
local dm0 = collectgarbage("count")
local dt0 = os.clock()
for _ = 1, 20000 do local _ = s.addon.DB.Get("hud", "swingTimer", true) end
local dbUs = (os.clock() - dt0) * 1e6 / 20000
local dbBytes = (collectgarbage("count") - dm0) * 1024 / 20000
assertBudget(dbUs < 0.25 and dbBytes < 1.0, "DB.Get (5 profiles) < 0.25 us & 0 B alloc",
    string.format("(%.4f us/call, %.2f B/call)", dbUs, dbBytes))

-- 5. Safe.field Zero-Alloc Micro-Benchmark
local sample = { x = 42 }
collectgarbage("collect")
local fm0 = collectgarbage("count")
local ft0 = os.clock()
for _ = 1, 50000 do local _ = s.addon.Safe.field(sample, "x") end
local fUs = (os.clock() - ft0) * 1e6 / 50000
local fBytes = (collectgarbage("count") - fm0) * 1024 / 50000
assertBudget(fUs < 0.15 and fBytes < 1.0, "Safe.field zero-alloc < 0.15 us & 0 B",
    string.format("(%.4f us/call, %.2f B/call)", fUs, fBytes))

-- 6. ElvUI 10-Bar Stance Dance KeyBindings.refresh
s.env.C_AddOns.IsAddOnLoaded = function(n) return n == "ElvUI" end
local spellArr = {23881,1680,6552,5308,7384,772,6673,12328,871,12975}
s.env.GetActionInfo = function(slot) return "spell", spellArr[(slot - 1) % #spellArr + 1] end
s.env.GetBindingKey = function(cmd) return cmd:match("1$") and "1" or nil end
s.env.GetBindingAction = function(k) return k == "1" and "ACTIONBUTTON1" or "" end
for bar = 1, 10 do
    for idx = 1, 12 do
        local b = s.env.CreateFrame("CheckButton", "ElvUI_Bar" .. bar .. "Button" .. idx, s.env.UIParent)
        b._state_action = (bar - 1) * 12 + idx
    end
end
s.addon.HUDKeyBindings.invalidateCache()
s.addon.HUDKeyBindings.refresh(s.env.TigerHUDFrame, nil, 32, function(id) return type(id) == "number" and id > 0 end)
collectgarbage("collect")
local km0 = collectgarbage("count")
local kt0 = os.clock()
for _ = 1, 50 do
    s.addon.HUDKeyBindings.refresh(s.env.TigerHUDFrame, nil, 32, function(id) return type(id) == "number" and id > 0 end)
end
local kbMs = (os.clock() - kt0) * 1000 / 50
local kbAlloc = (collectgarbage("count") - km0) / 50
assertBudget(kbMs < 0.05 and kbAlloc < 2.0, "ElvUI 10-bar stance dance < 0.05ms & < 2KB",
    string.format("(%.4f ms/call, %.2f KB/call)", kbMs, kbAlloc))

-- 7. Static 8-Class Preset Pruning Check
local remainingClasses = 0
for _ in pairs(s.addon.TalentSpecs.PRESETS) do remainingClasses = remainingClasses + 1 end
assertBudget(remainingClasses == 1, "TalentSpecPresets pruned to active class only",
    string.format("(classes in RAM=%d/9)", remainingClasses))

print(string.format("\nTigerHUD bench_addon.lua: %d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end
