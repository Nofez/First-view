-- First Person Forever — options panel (Esc > Options > AddOns)
local ADDON, ns = ...
local L = ns.L
local FPF = ns.FPF

local category, layout

-- { "header", textKey } | { key, "bool" } | { key, "num", min, max, step, format }
local LAYOUT = {
    { "header", "HDR_GENERAL" },
    { "enabled",       "bool" },
    { "lockCamera",    "bool" },
    { "alwaysReady",   "bool" },

    { "header", "HDR_FOV" },
    { "gameFov",       "num", 50, 120, 1,   "%d°" },
    { "fovRun",        "num", 0, 20, 1,     "+%d°" },
    { "fovMount",      "num", 0, 20, 1,     "+%d°" },

    { "header", "HDR_RACE" },
    { "vmFov",         "num", 30, 130, 1,   "%d°" },
    { "pitch",         "num", -10, 45, 1,   "%d°" },
    { "eye",           "num", 0.70, 1.05, 0.005, "%.3f" },
    { "fwd",           "num", -0.10, 0.30, 0.005, "%.3f" },
    { "up",            "num", -0.20, 0.20, 0.005, "%.3f" },
    { "side",          "num", -0.20, 0.20, 0.005, "%.3f" },

    { "header", "HDR_MOUNT" },
    { "mountView",     "bool" },
    { "mountFov",      "num", 30, 130, 1,   "%d°" },
    { "mountPitch",    "num", -10, 60, 1,   "%d°" },
    { "mountSeat",     "num", 0.30, 1.30, 0.01, "%.2f" },
    { "mountEye",      "num", 0.10, 1.00, 0.01, "%.2f" },
    { "mountFwd",      "num", -0.40, 0.40, 0.01, "%.2f" },

    { "header", "HDR_LOOK" },
    { "sway",          "num", 0, 3, 0.1,    "%.1f" },
    { "bob",           "num", 0, 3, 0.1,    "%.1f" },
    { "alpha",         "num", 0.2, 1, 0.05, "%.2f" },
    { "hideHelm",      "bool" },
    { "hideShoulders", "bool" },
    { "dynamicLight",  "bool" },
    { "headMove",      "bool" },
    { "flip",          "bool" },
}

local function addHeader(text)
    if not layout or not CreateSettingsListSectionHeaderInitializer then return end
    pcall(function() layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(text)) end)
end

function ns.BuildOptions()
    if not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterAddOnSetting) then return end
    local db = FPF.db
    category, layout = Settings.RegisterVerticalLayoutCategory(L.OPT_TITLE)

    for _, row in ipairs(LAYOUT) do
        local key, kind = row[1], row[2]
        if key == "header" then
            addHeader(L[kind])
        else
            local default = ns.defaults[key]
            local varType = (Settings.VarType and (kind == "bool" and Settings.VarType.Boolean or Settings.VarType.Number))
                or type(default)
            local setting = Settings.RegisterAddOnSetting(category, "FPF_" .. key, key, db, varType,
                L["OPT_" .. key], default)
            setting:SetValueChangedCallback(function() FPF:OnSettingChanged(key) end)
            local tooltip = rawget(L, "OPT_" .. key .. "_T")
            if kind == "bool" then
                Settings.CreateCheckbox(category, setting, tooltip)
            else
                local min, max, step, fmt = row[3], row[4], row[5], row[6]
                local options = Settings.CreateSliderOptions(min, max, step)
                if MinimalSliderWithSteppersMixin and MinimalSliderWithSteppersMixin.Label then
                    options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(v)
                        return fmt:format(v)
                    end)
                end
                Settings.CreateSlider(category, setting, options, tooltip)
            end
        end
    end

    Settings.RegisterAddOnCategory(category)
end

function ns.OpenOptions()
    if category and Settings and Settings.OpenToCategory then
        local ok = pcall(Settings.OpenToCategory, category:GetID())
        if ok then return end
    end
    FPF:Print(L.SETTINGS_FAIL)
end
