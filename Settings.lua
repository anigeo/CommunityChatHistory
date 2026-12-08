local _, ns = ...
local title = "Community Chat History"
local panel = CreateFrame("Frame")
panel.name = title
panel:Hide()

local scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
scroll:SetPoint("TOPLEFT", 16, - 12)
scroll:SetPoint("BOTTOMRIGHT", - 32, 12)
local page = CreateFrame("Frame", nil, scroll)
page:SetSize(500, 430)
scroll:SetScrollChild(page)
scroll:HookScript("OnSizeChanged", function(_, width)
    page:SetWidth(math.max(1, width))
end)

local function label(text, y, font)
    local line = page:CreateFontString(nil, "ARTWORK", font or "GameFontNormal")
    line:SetPoint("TOPLEFT", 4, - y)
    line:SetPoint("RIGHT", page, "RIGHT", - 12, 0)
    line:SetJustifyH("LEFT")
    line:SetText(text)
    return line
end

local function button(text, x, y, width, action)
    local b = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
    b:SetPoint("TOPLEFT", x, - y)
    b:SetSize(width, 24)
    b:SetText(text)
    b:SetScript("OnClick", action)
    return b
end

local function field(x, y, width)
    local box = CreateFrame("EditBox", nil, page, "InputBoxTemplate")
    box:SetPoint("TOPLEFT", x, - y)
    box:SetSize(width, 24)
    box:SetAutoFocus(false)
    box:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)
    return box
end

local function copyDiagnostics(y)
    local box = field(8, y + 30, 330)
    box:Hide()
    button("Copy diagnostics", 4, y, 144, function()
        box:Show()
        box:SetText(ns.Diagnostics())
        box:SetFocus()
        box:HighlightText()
    end)
    label("Select Copy diagnostics, then press Ctrl+C or Command+C.", y + 62, "GameFontHighlightSmall")
end

label(title, 2, "GameFontNormalLarge")

local enabled = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
enabled:SetPoint("TOPLEFT", 0, - 42)
local caption = enabled:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
caption:SetPoint("LEFT", enabled, "RIGHT", 4, 0)
caption:SetText("Restore community history on login")
enabled:SetHitRectInsets(0, - caption:GetStringWidth() - 4, 0, 0)
enabled:SetScript("OnClick", function(self)
    ns.SetEnabled(self:GetChecked() and true or false)
end)
label("Restores messages to subscribed chat tabs. The default General tab is skipped.", 82, "GameFontHighlightSmall")
button("Refresh history", 4, 130, 144, ns.Refresh)
copyDiagnostics(184)
label("History status", 286)
local status = label("", 316, "GameFontHighlight")
local whispers = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
local whisperLabel = whispers:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
whisperLabel:SetPoint("LEFT", whispers, "RIGHT", 4, 0)
whisperLabel:SetText("Save Battle.net whisper history on this character")
whispers:SetHitRectInsets(0, -whisperLabel:GetStringWidth() - 4, 0, 0)
whispers:SetPoint("TOPLEFT", status, "BOTTOMLEFT", -4, -12)
whispers:SetScript("OnClick", function(self)
    ns.SetWhispersEnabled(self:GetChecked() and true or false)
end)
local privacy = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
privacy:SetPoint("TOPLEFT", whispers, "BOTTOMLEFT", 4, -4)
privacy:SetText("Keeps up to 128 lines for one day. Turning this off clears saved whispers.")
local function update()
    enabled:SetChecked(ns.Enabled())
    whispers:SetChecked(ns.WhispersEnabled())
    status:SetText(ns.Status())
    page:SetHeight(410 + status:GetStringHeight())
end

local elapsed = 0
panel:SetScript("OnShow", function()
    elapsed = 0
    update()
end)
panel:SetScript("OnUpdate", function(_, delta)
    elapsed = elapsed + delta
    if elapsed >= 1 then
        elapsed = 0
        update()
    end
end)

local category = Settings.RegisterCanvasLayoutCategory(panel, title)
Settings.RegisterAddOnCategory(category)
