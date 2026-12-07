-- Reusable native-styled UI widgets for TigerHUD Config Center.
local _, TigerHUD = ...
local Theme = TigerHUD.Theme
local Events = TigerHUD.Events

local Widgets = {}
TigerHUD.Widgets = Widgets

local trackedButtons = {}

function Widgets.Label(parent, x, y, text, font, width)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", x, -y)
    fs:SetJustifyH("LEFT")
    if width then fs:SetWidth(width) end
    fs:SetText(text or "")
    return fs
end

function Widgets.Button(parent, width, height, text, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width, height)
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(unpack(Theme.BTN_BG))
    local hover = b:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(unpack(Theme.BTN_HOVER))
    local caption = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    caption:SetPoint("CENTER")
    caption:SetText(text or "")
    b.background, b.hover, b.caption, b._active = bg, hover, caption, false
    if type(onClick) == "function" then b:SetScript("OnClick", onClick) end
    trackedButtons[#trackedButtons + 1] = b
    return b
end

function Widgets.SetButtonActive(button, active)
    if not button then return end
    button._active = active == true
    if button._active then
        button.background:SetColorTexture(unpack(Theme.BTN_ACTIVE))
        button.caption:SetTextColor(unpack(Theme.ACCENT_GOLD))
    else
        button.background:SetColorTexture(unpack(Theme.BTN_BG))
        button.caption:SetTextColor(0.84, 0.82, 0.78)
    end
end

if Events and type(Events.On) == "function" then
    Events.On("Widgets", "THEME_CHANGED", function()
        for i = 1, #trackedButtons do
            local b = trackedButtons[i]
            if b then
                if b.hover then b.hover:SetColorTexture(unpack(Theme.BTN_HOVER)) end
                Widgets.SetButtonActive(b, b._active)
            end
        end
    end)
end

function Widgets.CheckBox(parent, x, y, text, onClick)
    local check = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    check:SetSize(24, 24)
    check:SetPoint("TOPLEFT", x, -y)
    local lbl = Widgets.Label(parent, x + 28, y + 4, text, "GameFontHighlight")
    check.label = lbl
    if type(onClick) == "function" then check:SetScript("OnClick", onClick) end
    return check
end

function Widgets.EditBox(parent, width, height)
    local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    box:SetSize(width or 180, height or 24)
    box:SetAutoFocus(false)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    return box
end

function Widgets.Slider(parent, width, minVal, maxVal, step)
    local s = CreateFrame("Slider", nil, parent)
    s:SetSize(width or 220, 16)
    s:SetOrientation("HORIZONTAL")
    s:SetMinMaxValues(minVal or 0, maxVal or 100)
    s:SetValueStep(step or 1)
    if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
    local track = s:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT", 0, 0)
    track:SetPoint("RIGHT", 0, 0)
    track:SetHeight(4)
    track:SetColorTexture(0.35, 0.30, 0.22, 1)
    s:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    return s
end

function Widgets.Section(parent, x, y, width, height)
    local section = CreateFrame("Frame", nil, parent, "NineSlicePanelTemplate")
    section:SetPoint("TOPLEFT", x, -y)
    section:SetSize(width, height)
    section:SetFrameLevel(parent:GetFrameLevel())
    if NineSliceUtil and type(NineSliceUtil.ApplyLayoutByName) == "function" then
        NineSliceUtil.ApplyLayoutByName(section, "TooltipGluesLayout")
    end
    section:SetAlpha(0.72)
    return section
end

function Widgets.Divider(parent, x, y, width)
    local line = parent:CreateTexture(nil, "ARTWORK")
    if type(line.SetAtlas) == "function" then
        line:SetAtlas("Options_HorizontalDivider", false)
    else
        line:SetColorTexture(unpack(Theme.BORDER_GOLD))
    end
    line:SetPoint("TOPLEFT", x, -y)
    line:SetSize(width, 8)
    return line
end
