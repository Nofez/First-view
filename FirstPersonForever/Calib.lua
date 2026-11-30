-- First Person Forever — live calibration panel (/fpf calib)
-- Small movable window with -/+ buttons that move the viewmodel camera in real time.
-- Values are saved for the current race (or the current mount while riding).
local ADDON, ns = ...
local L = ns.L
local FPF = ns.FPF

local Calib = {}
ns.Calib = Calib

-- label, key, step, min, max, format
local RACE_ROWS = {
    { "CALIB_HEIGHT", "eye",   0.01, 0.40, 1.05, "%.2f" },
    { "CALIB_FWD",    "fwd",   0.01, -0.10, 0.30, "%.2f" },
    { "CALIB_SIDE",   "side",  0.01, -0.20, 0.20, "%.2f" },
    { "CALIB_PITCH",  "pitch", 2,    -10, 60,    "%d°" },
    { "CALIB_FOV",    "vmFov", 3,    30, 130,    "%d°" },
}
local MOUNT_ROWS = {
    { "CALIB_HEIGHT",  "mountEye",   0.02, 0.10, 1.00, "%.2f" },
    { "CALIB_FWD",     "mountFwd",   0.02, -0.40, 0.40, "%.2f" },
    { "OPT_mountSeat", "mountSeat",  0.02, 0.30, 1.30, "%.2f" },
    { "CALIB_PITCH",   "mountPitch", 2,    -10, 60,   "%d°" },
    { "CALIB_FOV",     "mountFov",   3,    30, 130,   "%d°" },
}

-- body mode: camera at the eyes, following the game camera
local BODY_ROWS = {
    { "CALIB_EYE",      "headEye",   0.005, 0.50, 1.10, "%.3f" },
    { "CALIB_FWD",      "headFwd",   0.005, -0.10, 0.30, "%.3f" },
    { "CALIB_FOVMATCH", "fovMatch",  0.02,  0.50, 2.00, "%.2f" },
    { "CALIB_TRIM",     "pitchTrim", 1,     -30, 30,    "%+d°" },
    { "CALIB_CLIP",     "headClip",  0.005, 0.00, 0.25, "%.3f" },
}
local BODY_MOUNT_ROWS = {
    { "CALIB_EYE",      "mountEye",  0.02,  0.10, 1.00, "%.2f" },
    { "CALIB_FWD",      "mountFwd",  0.02,  -0.40, 0.40, "%.2f" },
    { "OPT_mountSeat",  "mountSeat", 0.02,  0.30, 1.30, "%.2f" },
    { "CALIB_TRIM",     "pitchTrim", 1,     -30, 30,    "%+d°" },
    { "CALIB_FOVMATCH", "fovMatch",  0.02,  0.50, 2.00, "%.2f" },
}

local function rows()
    local riding = ns.VM and ns.VM.mounted and ns.VM.mountOK
    if FPF.db.viewMode ~= "hands" then return riding and BODY_MOUNT_ROWS or BODY_ROWS end
    return riding and MOUNT_ROWS or RACE_ROWS
end

local function round(v, step)
    return math.floor(v / step + 0.5) * step
end

function Calib:Change(i, dir, big)
    local r = rows()[i]
    if not r then return end
    local _, key, step, min, max = unpack(r)
    local db = FPF.db
    local v = round((db[key] or 0) + dir * step * (big and 5 or 1), step)
    if v < min then v = min elseif v > max then v = max end
    db[key] = v
    FPF:OnSettingChanged(key)
    self:Update()
end

function Calib:Build()
    if self.frame then return end
    local f = CreateFrame("Frame", "FirstPersonForeverCalibFrame", UIParent, "BackdropTemplate")
    f:SetSize(310, 362)
    f:SetPoint("RIGHT", UIParent, "RIGHT", -60, 40)
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        f:SetBackdropColor(0.05, 0.05, 0.08, 0.92)
    end
    tinsert(UISpecialFrames, "FirstPersonForeverCalibFrame")   -- Esc closes it

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -10)
    title:SetText(L.CALIB_TITLE)

    local sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sub:SetPoint("TOP", title, "BOTTOM", 0, -4)
    self.sub = sub

    self.rowWidgets = {}
    for i = 1, #RACE_ROWS do
        local y = -50 - (i - 1) * 28
        local label = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        label:SetPoint("TOPLEFT", 14, y - 4)
        label:SetWidth(140)
        label:SetJustifyH("LEFT")

        local minus = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        minus:SetSize(28, 22)
        minus:SetPoint("TOPLEFT", 160, y)
        minus:SetText("-")
        minus:SetScript("OnClick", function() Calib:Change(i, -1, IsShiftKeyDown()) end)

        local value = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        value:SetPoint("LEFT", minus, "RIGHT", 4, 0)
        value:SetWidth(64)

        local plus = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        plus:SetSize(28, 22)
        plus:SetPoint("LEFT", value, "RIGHT", 4, 0)
        plus:SetText("+")
        plus:SetScript("OnClick", function() Calib:Change(i, 1, IsShiftKeyDown()) end)

        self.rowWidgets[i] = { label = label, value = value }
    end

    local function toggle(text, y, getter, setter)
        local b = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
        b:SetSize(24, 24)
        b:SetPoint("TOPLEFT", 12, y)
        local t = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        t:SetPoint("LEFT", b, "RIGHT", 2, 0)
        t:SetText(text)
        b:SetScript("OnClick", function(self)
            local ok, err = pcall(setter, self:GetChecked() and true or false)
            if not ok then ns.ReportError("Calib", err) end
            Calib:Update()
        end)
        b.Refresh = function(self) self:SetChecked(getter()) end
        return b
    end
    self.outside = toggle(L.CALIB_OUTSIDE, -192,
        function() return ns.VM and ns.VM.outsideView end,
        function(on) if ns.VM then ns.VM:SetOutsideView(on) end end)
    self.flip = toggle(L.CALIB_FLIP, -192,
        function() return FPF.db.flip end,
        function(on) FPF.db.flip = on; FPF:OnSettingChanged("flip") end)
    self.flip:ClearAllPoints()
    self.flip:SetPoint("TOPLEFT", 176, -192)

    self.invert = toggle(L.CALIB_INVERT, -218,
        function() return FPF.db.lookInvert end,
        function(on) FPF.db.lookInvert = on end)
    local level = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    level:SetSize(120, 22)
    level:SetPoint("TOPLEFT", 176, -218)
    level:SetText(L.CALIB_LEVEL)
    level:SetScript("OnClick", function()
        if ns.VM then ns.VM:SyncLookLevel() end
        Calib:Update()
    end)

    local status = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    status:SetPoint("BOTTOMLEFT", 14, 104)
    status:SetWidth(282)
    status:SetJustifyH("LEFT")
    self.status = status

    local mode = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    mode:SetSize(282, 24)
    mode:SetPoint("BOTTOMLEFT", 14, 72)
    mode:SetScript("OnClick", function()
        FPF.db.viewMode = (FPF.db.viewMode == "hands") and "body" or "hands"
        FPF:OnSettingChanged("viewMode")
        FPF:Print(L["MODE_" .. FPF.db.viewMode])
        Calib:Update()
    end)
    self.modeButton = mode

    local backend = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    backend:SetSize(282, 24)
    backend:SetPoint("BOTTOMLEFT", 14, 40)
    backend:SetText(L.CALIB_BACKEND)
    backend:SetScript("OnClick", function()
        local vm = ns.VM
        if not vm then return end
        FPF.db.backend = (vm.backend == "scene") and "model" or "scene"
        vm.geomChecked = true
        vm:SetBackend(FPF.db.backend, true)
        Calib:Update()
    end)

    local preset = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    preset:SetSize(120, 24)
    preset:SetPoint("BOTTOMLEFT", 14, 10)
    preset:SetText(L.CALIB_PRESET)
    preset:SetScript("OnClick", function()
        if ns.VM and ns.VM.mounted and ns.VM.mountOK then
            ns.Profiles:ResetMount()
            FPF:OnSettingChanged("mountFov")
        else
            ns.Profiles:ResetRace()
            if ns.VM then ns.VM:Refresh() end
        end
        Calib:Update()
    end)

    local close = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    close:SetSize(120, 24)
    close:SetPoint("BOTTOMRIGHT", -14, 10)
    close:SetText(L.CALIB_CLOSE)
    close:SetScript("OnClick", function() f:Hide() end)

    f:SetScript("OnHide", function() if ns.VM then ns.VM:SetOutsideView(false) end end)
    local acc = 0
    f:SetScript("OnUpdate", function(_, elapsed)
        acc = acc + elapsed
        if acc > 0.2 then acc = 0; Calib:Update() end
    end)
    f:Hide()
    self.frame = f
end

function Calib:Update()
    if not self.frame then return end
    local riding = ns.VM and ns.VM.mounted and ns.VM.mountOK
    self.sub:SetText(riding and L.CALIB_FOR_MOUNT:format(ns.Profiles.mountKey or "?")
        or L.CALIB_FOR_RACE:format(ns.Profiles.raceKey or "?"))
    local list = rows()
    for i, w in ipairs(self.rowWidgets) do
        local r = list[i]
        w.label:SetText(L[r[1]])
        w.value:SetText(r[6]:format(FPF.db[r[2]] or 0))
    end
    self.outside:Refresh()
    self.flip:Refresh()
    self.invert:Refresh()
    self.modeButton:SetText(FPF.db.viewMode == "hands" and L.CALIB_MODE_HANDS or L.CALIB_MODE_BODY)
    local loaded, shown, backend, geometry, height, look = false, false, "?", false, 0, 0
    if ns.VM and ns.VM.Status then loaded, shown, backend, geometry, height, look = ns.VM:Status() end
    local model
    if backend == "model" then
        model = loaded and L.YES or L.NO
    elseif geometry then
        model = ("|cff55ff55%.2f|r"):format(height or 0)
    else
        model = loaded and L.GEOM_NONE or L.NO
    end
    local text = L.CALIB_STATUS2:format(tostring(backend), model, shown and L.YES or L.NO)
    if FPF.db.viewMode ~= "hands" then text = text .. L.CALIB_PITCHNOW:format(math.floor((look or 0) + 0.5)) end
    self.status:SetText(text)
end

function Calib:Toggle()
    self:Build()
    if self.frame:IsShown() then
        self.frame:Hide()
    else
        if not FPF.db.enabled then FPF:SetEnabled(true) end
        self.frame:Show()
        self:Update()
    end
end
