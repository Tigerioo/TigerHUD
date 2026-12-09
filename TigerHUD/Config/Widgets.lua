-- Commercial-grade modern UI component kit for TigerHUD Config Center.
-- Strictly pixel-aligned 1px borders, zero text overflow, custom flat toggles/sliders/segmented bars,
-- and automatic live THEME_CHANGED re-skinning across all mounted widgets.
local _, TigerHUD = ...
local Theme = TigerHUD.Theme
local Events = TigerHUD.Events

local Widgets = {}
TigerHUD.Widgets = Widgets

local trackedButtons = {}
local trackedCards = {}
local trackedToggles = {}
local trackedInputs = {}
local trackedSliders = {}
local trackedDividers = {}

local function applyBorder(frame, r, g, b, a)
    if not frame._edges then return end
    for i = 1, 4 do
        frame._edges[i]:SetColorTexture(r, g, b, a)
    end
end

function Widgets.AddBorder(frame, r, g, b, a, thickness)
    local t = thickness or 1
    local edges = frame._edges
    if not edges then
        edges = {}
        local top = frame:CreateTexture(nil, "BORDER")
        top:SetPoint("TOPLEFT", 0, 0); top:SetPoint("TOPRIGHT", 0, 0); top:SetHeight(t)
        local bottom = frame:CreateTexture(nil, "BORDER")
        bottom:SetPoint("BOTTOMLEFT", 0, 0); bottom:SetPoint("BOTTOMRIGHT", 0, 0); bottom:SetHeight(t)
        local left = frame:CreateTexture(nil, "BORDER")
        left:SetPoint("TOPLEFT", 0, 0); left:SetPoint("BOTTOMLEFT", 0, 0); left:SetWidth(t)
        local right = frame:CreateTexture(nil, "BORDER")
        right:SetPoint("TOPRIGHT", 0, 0); right:SetPoint("BOTTOMRIGHT", 0, 0); right:SetWidth(t)
        edges[1], edges[2], edges[3], edges[4] = top, bottom, left, right
        frame._edges = edges
    end
    applyBorder(frame, r, g, b, a)
    return edges
end

local function styleCard(card)
    local t = Theme.Get()
    if card.bg then card.bg:SetColorTexture(unpack(t.BG_CARD)) end
    local br = t.BORDER_GOLD
    applyBorder(card, br[1], br[2], br[3], 0.36)
    if card.headerBg then card.headerBg:SetColorTexture(t.BG_SIDEBAR[1], t.BG_SIDEBAR[2], t.BG_SIDEBAR[3], 0.72) end
    if card.headerLine then card.headerLine:SetColorTexture(br[1], br[2], br[3], 0.30) end
    if card.titleLabel then card.titleLabel:SetTextColor(unpack(t.ACCENT_GOLD)) end
end

local function styleButton(b)
    local t = Theme.Get()
    if b.hover then b.hover:SetColorTexture(unpack(t.BTN_HOVER)) end
    local br = t.BORDER_GOLD
    if b._disabled then
        b.background:SetColorTexture(t.BTN_BG[1] * 0.75, t.BTN_BG[2] * 0.75, t.BTN_BG[3] * 0.75, 0.7)
        b.caption:SetTextColor(0.45, 0.43, 0.40)
        applyBorder(b, br[1], br[2], br[3], 0.16)
    elseif b._active then
        b.background:SetColorTexture(unpack(t.BTN_ACTIVE))
        b.caption:SetTextColor(unpack(t.ACCENT_GOLD))
        applyBorder(b, t.ACCENT_GOLD[1], t.ACCENT_GOLD[2], t.ACCENT_GOLD[3], 0.85)
    elseif b._style == "primary" then
        b.background:SetColorTexture(t.BTN_ACTIVE[1] * 0.85, t.BTN_ACTIVE[2] * 0.85, t.BTN_ACTIVE[3] * 0.85, 0.96)
        b.caption:SetTextColor(unpack(t.ACCENT_GOLD))
        applyBorder(b, br[1], br[2], br[3], 0.72)
    elseif b._style == "danger" then
        b.background:SetColorTexture(0.24, 0.09, 0.08, 0.92)
        b.caption:SetTextColor(0.96, 0.62, 0.56)
        applyBorder(b, 0.76, 0.28, 0.22, 0.55)
    else
        b.background:SetColorTexture(unpack(t.BTN_BG))
        b.caption:SetTextColor(unpack(t.TEXT_NORMAL))
        applyBorder(b, br[1], br[2], br[3], 0.34)
    end
end

local function styleToggle(chk)
    local t = Theme.Get()
    local br = t.BORDER_GOLD
    if chk._disabled then
        chk.boxBg:SetColorTexture(0.08, 0.08, 0.08, 0.6)
        applyBorder(chk.box, 0.35, 0.35, 0.35, 0.3)
        chk.checkFill:Hide()
        chk.label:SetTextColor(0.46, 0.44, 0.40)
        return
    end
    chk.boxBg:SetColorTexture(0.06, 0.05, 0.04, 0.96)
    chk.label:SetTextColor(unpack(t.TEXT_NORMAL))
    if chk._checked then
        applyBorder(chk.box, t.ACCENT_GOLD[1], t.ACCENT_GOLD[2], t.ACCENT_GOLD[3], 0.92)
        chk.checkFill:SetColorTexture(unpack(t.ACCENT_GOLD))
        chk.checkFill:Show()
    else
        applyBorder(chk.box, br[1], br[2], br[3], 0.45)
        chk.checkFill:Hide()
    end
end

local function styleInput(box)
    local t = Theme.Get()
    local br = t.BORDER_GOLD
    if box.bg then box.bg:SetColorTexture(0.05, 0.045, 0.04, 0.96) end
    applyBorder(box, br[1], br[2], br[3], box._focused and 0.90 or 0.38)
end

local function styleSlider(s)
    local t = Theme.Get()
    if s.fill then s.fill:SetColorTexture(t.ACCENT_GOLD[1], t.ACCENT_GOLD[2], t.ACCENT_GOLD[3], 0.85) end
    if s.thumb then s.thumb:SetColorTexture(t.ACCENT_GOLD[1], t.ACCENT_GOLD[2], t.ACCENT_GOLD[3], 1) end
    if s.valueLabel then s.valueLabel:SetTextColor(unpack(t.ACCENT_GOLD)) end
    if s.titleLabel then s.titleLabel:SetTextColor(unpack(t.TEXT_NORMAL)) end
end

function Widgets.Label(parent, x, y, text, font, width)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", x, -y)
    fs:SetJustifyH("LEFT")
    if width then fs:SetWidth(width) end
    fs:SetText(text or "")
    return fs
end

function Widgets.Card(parent, x, y, width, height, title)
    local card = CreateFrame("Frame", nil, parent)
    card:SetPoint("TOPLEFT", x, -y)
    card:SetSize(width, height)
    card.bg = card:CreateTexture(nil, "BACKGROUND")
    card.bg:SetAllPoints()
    Widgets.AddBorder(card, 0.62, 0.47, 0.22, 0.36, 1)

    local bodyTop = 10
    if type(title) == "string" and title ~= "" then
        local headerH = 28
        local hbg = card:CreateTexture(nil, "BACKGROUND", nil, 1)
        hbg:SetPoint("TOPLEFT", 1, -1)
        hbg:SetPoint("TOPRIGHT", -1, -1)
        hbg:SetHeight(headerH)
        card.headerBg = hbg

        local hline = card:CreateTexture(nil, "BORDER")
        hline:SetPoint("TOPLEFT", 1, -(headerH + 1))
        hline:SetPoint("TOPRIGHT", -1, -(headerH + 1))
        hline:SetHeight(1)
        card.headerLine = hline

        local tl = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        tl:SetPoint("LEFT", hbg, "LEFT", 12, 0)
        tl:SetJustifyH("LEFT")
        if type(tl.SetWordWrap) == "function" then tl:SetWordWrap(false) end
        tl:SetText(title)
        card.titleLabel = tl
        bodyTop = headerH + 10
    end

    local body = CreateFrame("Frame", nil, card)
    body:SetPoint("TOPLEFT", 12, -bodyTop)
    body:SetPoint("BOTTOMRIGHT", -12, 10)
    card.body = body

    styleCard(card)
    trackedCards[#trackedCards + 1] = card
    return card, body
end

function Widgets.Button(parent, width, height, text, onClick, style)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width, height)
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    Widgets.AddBorder(b, 0.62, 0.47, 0.22, 0.34, 1)
    local hover = b:CreateTexture(nil, "HIGHLIGHT")
    hover:SetPoint("TOPLEFT", 1, -1); hover:SetPoint("BOTTOMRIGHT", -1, 1)
    local caption = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    caption:SetPoint("CENTER", 0, 0)
    caption:SetWidth(math.max(16, width - 8))
    caption:SetJustifyH("CENTER")
    if type(caption.SetWordWrap) == "function" then caption:SetWordWrap(false) end
    if type(caption.SetMaxLines) == "function" then caption:SetMaxLines(1) end
    caption:SetText(text or "")
    b.background, b.hover, b.caption = bg, hover, caption
    b._active, b._disabled, b._style = false, false, style
    if type(onClick) == "function" then
        b:SetScript("OnClick", function(self, mouse)
            if self._disabled then return end
            onClick(self, mouse)
        end)
    end
    styleButton(b)
    trackedButtons[#trackedButtons + 1] = b
    return b
end

function Widgets.SetButtonActive(button, active)
    if not button then return end
    button._active = active == true
    styleButton(button)
end

function Widgets.SetButtonDisabled(button, disabled)
    if not button then return end
    button._disabled = disabled == true
    styleButton(button)
end

function Widgets.Segmented(parent, x, y, width, height, options, onSelect)
    local container = CreateFrame("Frame", nil, parent)
    container:SetPoint("TOPLEFT", x, -y)
    container:SetSize(width, height)
    local count = #options
    local gap = 4
    local segW = math.floor((width - (count - 1) * gap) / count)
    local buttons = {}
    for i, def in ipairs(options) do
        local val, label = def[1], def[2]
        local w = (i == count) and (width - (count - 1) * (segW + gap)) or segW
        local b = Widgets.Button(container, w, height, label, function()
            if type(onSelect) == "function" then onSelect(val) end
        end)
        b:SetPoint("TOPLEFT", (i - 1) * (segW + gap), 0)
        buttons[val] = b
    end
    container.buttons = buttons
    function container:SetValue(val)
        for k, b in pairs(self.buttons) do
            Widgets.SetButtonActive(b, k == val)
        end
    end
    return container
end

function Widgets.Toggle(parent, x, y, width, text, onClick)
    local row = CreateFrame("Button", nil, parent)
    row:SetPoint("TOPLEFT", x, -y)
    row:SetSize(width or 240, 22)
    row._checked = false
    row._disabled = false

    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.04)

    local box = CreateFrame("Frame", nil, row)
    box:SetSize(14, 14)
    box:SetPoint("LEFT", 0, 0)
    box:EnableMouse(false)
    local boxBg = box:CreateTexture(nil, "BACKGROUND")
    boxBg:SetAllPoints()
    Widgets.AddBorder(box, 0.62, 0.47, 0.22, 0.45, 1)
    local checkFill = box:CreateTexture(nil, "ARTWORK")
    checkFill:SetPoint("TOPLEFT", 3, -3); checkFill:SetPoint("BOTTOMRIGHT", -3, 3)
    checkFill:Hide()

    local lbl = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lbl:SetPoint("LEFT", box, "RIGHT", 8, 0)
    lbl:SetWidth(math.max(40, (width or 240) - 24))
    lbl:SetJustifyH("LEFT")
    if type(lbl.SetWordWrap) == "function" then lbl:SetWordWrap(false) end
    if type(lbl.SetMaxLines) == "function" then lbl:SetMaxLines(1) end
    lbl:SetText(text or "")

    row.box, row.boxBg, row.checkFill, row.label = box, boxBg, checkFill, lbl

    function row:SetChecked(val)
        self._checked = val == true
        styleToggle(self)
    end
    function row:GetChecked()
        return self._checked == true
    end
    function row:SetDisabled(val)
        self._disabled = val == true
        styleToggle(self)
    end

    row:SetScript("OnClick", function(self)
        if self._disabled then return end
        self._checked = not self._checked
        styleToggle(self)
        if type(onClick) == "function" then onClick(self) end
    end)

    styleToggle(row)
    trackedToggles[#trackedToggles + 1] = row
    return row
end

-- Backwards-compatible CheckBox alias routed to modern flat Toggle
function Widgets.CheckBox(parent, x, y, text, onClick, width)
    return Widgets.Toggle(parent, x, y, width or 240, text, onClick)
end

function Widgets.EditBox(parent, width, height, placeholder)
    local box = CreateFrame("EditBox", nil, parent)
    box:SetSize(width or 180, height or 24)
    box:SetAutoFocus(false)
    if type(box.SetFontObject) == "function" then box:SetFontObject("GameFontHighlightSmall") end
    if type(box.SetTextInsets) == "function" then box:SetTextInsets(7, 7, 0, 0) end
    box.bg = box:CreateTexture(nil, "BACKGROUND")
    box.bg:SetAllPoints()
    Widgets.AddBorder(box, 0.62, 0.47, 0.22, 0.38, 1)

    if type(placeholder) == "string" and placeholder ~= "" then
        local ph = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        ph:SetPoint("LEFT", 7, 0)
        ph:SetWidth(math.max(20, (width or 180) - 14))
        ph:SetJustifyH("LEFT")
        if type(ph.SetWordWrap) == "function" then ph:SetWordWrap(false) end
        ph:SetText(placeholder)
        box.placeholder = ph
    end

    local function syncPlaceholder(self)
        if not self.placeholder then return end
        local txt = self:GetText()
        self.placeholder:SetShown(not self._focused and (type(txt) ~= "string" or txt == ""))
    end

    box:SetScript("OnEditFocusGained", function(self)
        self._focused = true
        styleInput(self)
        syncPlaceholder(self)
    end)
    box:SetScript("OnEditFocusLost", function(self)
        self._focused = false
        styleInput(self)
        syncPlaceholder(self)
    end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:HookScript("OnTextChanged", syncPlaceholder)

    styleInput(box)
    trackedInputs[#trackedInputs + 1] = box
    return box
end

function Widgets.SliderRow(parent, x, y, width, title, minVal, maxVal, step, formatFn, onChange)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetPoint("TOPLEFT", x, -y)
    holder:SetSize(width, 36)

    local titleLabel = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    titleLabel:SetPoint("TOPLEFT", 0, 0)
    titleLabel:SetWidth(math.max(60, width - 64))
    titleLabel:SetJustifyH("LEFT")
    if type(titleLabel.SetWordWrap) == "function" then titleLabel:SetWordWrap(false) end
    titleLabel:SetText(title or "")

    local valueLabel = holder:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    valueLabel:SetPoint("TOPRIGHT", 0, 0)
    valueLabel:SetWidth(60)
    valueLabel:SetJustifyH("RIGHT")
    if type(valueLabel.SetWordWrap) == "function" then valueLabel:SetWordWrap(false) end
    valueLabel:SetText("")

    local s = CreateFrame("Slider", nil, holder)
    s:SetSize(width, 14)
    s:SetPoint("TOPLEFT", 0, -18)
    s:SetOrientation("HORIZONTAL")
    s:SetMinMaxValues(minVal or 0, maxVal or 100)
    s:SetValueStep(step or 1)
    if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end

    local track = s:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT", 0, 0); track:SetPoint("RIGHT", 0, 0); track:SetHeight(4)
    track:SetColorTexture(0.16, 0.14, 0.12, 0.96)

    local fill = s:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("LEFT", track, "LEFT", 0, 0)
    fill:SetHeight(4)
    fill:SetWidth(1)

    local thumb = s:CreateTexture(nil, "OVERLAY")
    thumb:SetSize(10, 14)
    thumb:SetColorTexture(1, 0.82, 0, 1)
    s:SetThumbTexture(thumb)

    local lo, hi = minVal or 0, maxVal or 100
    local function updateVisual(val)
        local ratio = (hi > lo) and math.max(0, math.min(1, (val - lo) / (hi - lo))) or 0
        fill:SetWidth(math.max(1, math.floor(width * ratio + 0.5)))
        valueLabel:SetText(type(formatFn) == "function" and formatFn(val) or tostring(math.floor(val + 0.5)))
    end

    s:SetScript("OnValueChanged", function(_, val)
        updateVisual(val)
        if not holder._syncing and type(onChange) == "function" then
            onChange(val)
        end
    end)

    holder.slider, holder.fill, holder.thumb = s, fill, thumb
    holder.titleLabel, holder.valueLabel = titleLabel, valueLabel

    function holder:SetValue(val)
        self._syncing = true
        self.slider:SetValue(val)
        updateVisual(val)
        self._syncing = false
    end

    styleSlider(holder)
    trackedSliders[#trackedSliders + 1] = holder
    return holder
end

function Widgets.SubHeader(parent, x, y, width, text)
    local lbl = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lbl:SetPoint("TOPLEFT", x, -y)
    lbl:SetWidth(width)
    lbl:SetJustifyH("LEFT")
    if type(lbl.SetWordWrap) == "function" then lbl:SetWordWrap(false) end
    lbl:SetText(text or "")
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetPoint("TOPLEFT", x, -(y + 15))
    line:SetSize(width, 1)
    local br = Theme.BORDER_GOLD
    line:SetColorTexture(br[1], br[2], br[3], 0.28)
    trackedDividers[#trackedDividers + 1] = line
    return lbl, line
end

function Widgets.Divider(parent, x, y, width)
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetPoint("TOPLEFT", x, -y)
    line:SetSize(width, 1)
    local br = Theme.BORDER_GOLD
    line:SetColorTexture(br[1], br[2], br[3], 0.28)
    trackedDividers[#trackedDividers + 1] = line
    return line
end

if Events and type(Events.On) == "function" then
    Events.On("Widgets", "THEME_CHANGED", function()
        local br = Theme.BORDER_GOLD
        for i = 1, #trackedCards do styleCard(trackedCards[i]) end
        for i = 1, #trackedButtons do styleButton(trackedButtons[i]) end
        for i = 1, #trackedToggles do styleToggle(trackedToggles[i]) end
        for i = 1, #trackedInputs do styleInput(trackedInputs[i]) end
        for i = 1, #trackedSliders do styleSlider(trackedSliders[i]) end
        for i = 1, #trackedDividers do
            trackedDividers[i]:SetColorTexture(br[1], br[2], br[3], 0.28)
        end
    end)
end
