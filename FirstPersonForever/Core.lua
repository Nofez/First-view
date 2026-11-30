-- First Person Forever — core: settings, game camera, events, slash commands
local ADDON, ns = ...
local L = ns.L

local FPF = {}
ns.FPF = FPF
_G.FirstPersonForever = FPF

----------------------------------------------------------------------
-- Secret-value-safe helpers (WoW Forever runs the Midnight-style API)
----------------------------------------------------------------------
local issecret = issecretvalue or function() return false end
ns.issecret = issecret

-- returns v, or default when v is nil or a secret value
-- (issecret is checked FIRST: comparing a secret value, even with nil, raises an error)
function ns.safe(v, default)
    if issecret(v) or v == nil then return default end
    return v
end

-- booleans: secret / nil => false
function ns.flag(v)
    if issecret(v) or v == nil then return false end
    return v and true or false
end

-- report the first runtime error of each kind in chat (Lua errors are hidden by default)
local reported = {}
function ns.ReportError(where, err)
    local key = where .. tostring(err)
    if reported[key] then return end
    reported[key] = true
    DEFAULT_CHAT_FRAME:AddMessage(ns.L.PREFIX .. "|cffff5555" .. ns.L.ERROR_PREFIX .. "|r " .. where .. ": " .. tostring(err))
end

local function passOk(ok, ...)
    if ok then return ... end
end

-- pcall wrapper that returns all results of fn (or nothing on error)
local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    return passOk(pcall(fn, ...))
end
ns.call = call

----------------------------------------------------------------------
-- Settings
----------------------------------------------------------------------
ns.defaults = {
    enabled       = true,
    viewMode      = "body",  -- "body": true first person, whole body from the eyes | "hands": shooter viewmodel
    lockCamera    = true,
    gameFov       = 85,     -- game camera FOV (CVar cameraFov), degrees
    fovRun        = 5,      -- extra game FOV while running/sprinting, degrees
    fovMount      = 6,      -- extra game FOV at full mount speed, degrees
    vmFov         = 75,     -- viewmodel camera FOV, degrees (per race)
    eye           = 0.80,   -- camera height, fraction of model height (shoulder level)
    fwd           = 0.00,   -- camera forward offset, fraction of model height
    up            = 0.00,   -- extra vertical camera offset, fraction of height
    side          = 0.00,   -- lateral camera offset, fraction of height
    pitch         = 30,     -- look-down angle, degrees
    sway          = 1.0,
    bob           = 1.0,
    alwaysReady   = true,   -- weapon always in hands, like a shooter viewmodel
    hideHelm      = true,
    hideShoulders = false,
    headMove      = false,
    dynamicLight  = true,
    flip          = false,
    alpha         = 1.0,
    -- mounts (per mount display ID, see Profiles.lua)
    backend       = "auto",  -- "auto" | "scene" | "model"
    -- body mode
    headEye       = 0.93,   -- eye height, fraction of model height (per race)
    headFwd       = 0.06,   -- camera in front of the face, fraction of model height (per race)
    headClip      = 0.05,   -- near clip, fraction of model height: cuts the head away
    fovMatch      = 1.0,    -- multiplier on the FOV matched to the game camera
    pitchTrim     = 0,      -- degrees added to the tracked camera pitch
    pitchLimit    = 88,     -- the game camera's up/down limit, degrees
    lookInvert    = false,
    lookRatio     = 0,      -- learned radians per mouse unit (0 = not learned yet)
    mountView     = true,
    mountSeat     = 0.68,   -- saddle height, fraction of mount height
    mountEye      = 0.34,   -- rider camera above saddle, fraction of rider height (shoulders)
    mountFwd      = 0.00,   -- camera forward offset, fraction of mount length
    mountPitch    = 26,
    mountFov      = 78,
}

-- saved state that is not a user setting
local INTERNAL = { savedFov = true, prevZoom = true, savedHead = true, calibHintShown = true }
local NOT_SETTINGS = { raceProfiles = true, mountProfiles = true, schema = true, lookRatio = true, loader = true }
local SCHEMA = 4
-- settings whose meaning changed in schema 2 (new camera framing): reset them once
local SCHEMA2_RESET = { "eye", "fwd", "up", "side", "pitch", "vmFov", "alwaysReady",
    "mountSeat", "mountEye", "mountFwd", "mountPitch", "mountFov" }

function FPF:InitDB()
    FirstPersonForeverDB = FirstPersonForeverDB or {}
    local db = FirstPersonForeverDB
    if next(db) ~= nil and (db.schema or 1) < 2 then
        for _, k in ipairs(SCHEMA2_RESET) do db[k] = nil end
        db.raceProfiles, db.mountProfiles = nil, nil
    end
    if next(db) ~= nil and (db.schema or 1) < 3 then
        -- 1.3.0 could fall back to the model renderer by mistake; start again on auto, unflipped
        db.backend, db.flip = nil, nil
    end
    if next(db) ~= nil and (db.schema or 1) < 4 then
        -- 1.5.1 adds a second way to load the player into the scene: give the scene another try
        db.backend, db.loader = nil, nil
    end
    db.schema = SCHEMA
    for k, v in pairs(ns.defaults) do
        if db[k] == nil or type(db[k]) ~= type(v) then db[k] = v end
    end
    self.db = db
end

function FPF:Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage(L.PREFIX .. tostring(msg))
end

----------------------------------------------------------------------
-- Game camera: first person zoom, FOV, optional head-follow
----------------------------------------------------------------------
local HEAD_CVARS = {
    test_cameraHeadMovementStrength = "1",
    test_cameraHeadMovementStandingStrength = "0.4",
    test_cameraHeadMovementMovingStrength = "0.8",
}

local function getCVar(name)
    if C_CVar and C_CVar.GetCVar then return call(C_CVar.GetCVar, name) end
    return call(GetCVar, name)
end

local function setCVar(name, value)
    if C_CVar and C_CVar.SetCVar then return call(C_CVar.SetCVar, name, tostring(value)) end
    return call(SetCVar, name, tostring(value))
end

function FPF:ZoomToFirstPerson()
    self.zoomingIn = true
    call(CameraZoomIn, 50)
    self.zoomingIn = false
end

-- Sets the game FOV. Detects the client's upper limit (Blizzard caps cameraFov, 90 on
-- current clients) by reading the value back, and warns once if the request was clamped.
function FPF:SetGameFov(v)
    v = math.floor(v * 2 + 0.5) / 2
    if self.fovCap and v > self.fovCap then v = self.fovCap end
    if self.fovCurrent and math.abs(self.fovCurrent - v) < 0.25 then return end
    setCVar("cameraFov", v)
    self.fovCurrent = v
    local back = tonumber(getCVar("cameraFov") or "")
    if back and back < v - 0.5 then
        self.fovCap, self.fovCurrent = back, back
        if not self.fovCapWarned then
            self.fovCapWarned = true
            self:Print(L.FOV_CAPPED:format(back))
        end
    end
end

function FPF:ApplyFov()
    local db = self.db
    if db.enabled then
        if not db.savedFov then db.savedFov = getCVar("cameraFov") end
        self.fovSmooth = db.gameFov
        self:SetGameFov(db.gameFov)
    elseif db.savedFov then
        setCVar("cameraFov", db.savedFov)
        db.savedFov = nil
        self.fovCurrent = nil
    end
end

-- Dynamic FOV: widens while running and on a galloping mount, smoothly, throttled to 20 Hz
function FPF:UpdateDynamicFov(speed, mounted, dt)
    local db = self.db
    if not db.enabled then return end
    local target = db.gameFov
    if mounted then
        target = target + db.fovMount * math.min(math.max(speed / 14, 0), 1)
    else
        target = target + db.fovRun * math.min(math.max((speed - 2.5) / 4.5, 0), 1)
    end
    local cur = self.fovSmooth or target
    self.fovSmooth = cur + (target - cur) * math.min(1, dt * 4)
    self.fovAcc = (self.fovAcc or 0) + dt
    if self.fovAcc >= 0.05 then
        self.fovAcc = 0
        self:SetGameFov(self.fovSmooth)
    end
end

function FPF:ApplyHeadMove()
    local db = self.db
    if db.enabled and db.headMove then
        -- suppress the "experimental features" popup the client shows for Action Cam CVars
        if UIParent and UIParent.UnregisterEvent then
            call(UIParent.UnregisterEvent, UIParent, "EXPERIMENTAL_CVAR_CONFIRMATION_NEEDED")
        end
        if not db.savedHead then
            db.savedHead = {}
            for k in pairs(HEAD_CVARS) do db.savedHead[k] = getCVar(k) or "0" end
        end
        for k, v in pairs(HEAD_CVARS) do setCVar(k, v) end
    elseif db.savedHead then
        for k, v in pairs(db.savedHead) do setCVar(k, v) end
        db.savedHead = nil
    end
end

function FPF:SetEnabled(on)
    local db = self.db
    db.enabled = on and true or false
    if db.enabled then
        local z = ns.safe(call(GetCameraZoom), nil)
        if z and z > 1 then db.prevZoom = z end
        self:ZoomToFirstPerson()
    else
        if db.lockCamera then
            call(CameraZoomOut, db.prevZoom or 12)
        end
    end
    self:ApplyFov()
    self:ApplyHeadMove()
    if ns.VM then ns.VM:Refresh() end
    self:Print(db.enabled and L.ENABLED or L.DISABLED)
end

function FPF:Toggle()
    self:SetEnabled(not self.db.enabled)
end

-- called when any setting changes (from the options panel or /fpf set)
function FPF:OnSettingChanged(key)
    local db = self.db
    if key == "enabled" then
        -- the panel already wrote the value; run the side effects
        db.enabled = not db.enabled
        self:SetEnabled(not db.enabled)
        return
    end
    if ns.Profiles then ns.Profiles:OnChanged(key) end
    if key == "gameFov" then self.fovCap = nil; self:ApplyFov() end
    if key == "headMove" then self:ApplyHeadMove() end
    if key == "lockCamera" and db.enabled and db.lockCamera then self:ZoomToFirstPerson() end
    if ns.VM then ns.VM:OnSettingChanged(key) end
end

-- keep the camera in first person while locked
local function hookZoom()
    if type(CameraZoomOut) ~= "function" then return end
    hooksecurefunc("CameraZoomOut", function()
        local db = FPF.db
        if db and db.enabled and db.lockCamera and not FPF.zoomingIn then
            C_Timer.After(0, function() FPF:ZoomToFirstPerson() end)
        end
    end)
end

----------------------------------------------------------------------
-- Globals used by XML, bindings and the addon compartment
----------------------------------------------------------------------
BINDING_HEADER_FIRSTPERSONFOREVER = "First Person Forever"
BINDING_NAME_FIRSTPERSONFOREVER_TOGGLE = L.TOGGLE_BINDING

function FirstPersonForever_Toggle()
    if FPF.db then FPF:Toggle() end
end

function FirstPersonForever_OnCompartmentClick()
    if ns.OpenOptions then ns.OpenOptions() end
end

function FirstPersonForever_OnAnimFinished(actor)
    if ns.VM then ns.VM:OnAnimFinished(actor) end
end

function FirstPersonForever_OnModelLoaded(actor)
    if ns.VM then ns.VM:OnModelLoaded(actor) end
end

----------------------------------------------------------------------
-- Slash commands
----------------------------------------------------------------------
local function parseValue(old, s)
    if type(old) == "boolean" then
        s = (s or ""):lower()
        return s == "1" or s == "on" or s == "true" or s == "да" or s == "вкл"
    elseif type(old) == "number" then
        return tonumber(s and s:gsub(",", ".") or nil)
    end
    return s
end

SLASH_FIRSTPERSONFOREVER1 = "/fpf"
SLASH_FIRSTPERSONFOREVER2 = "/firstperson"
SlashCmdList.FIRSTPERSONFOREVER = function(msg)
    msg = strtrim(msg or "")
    local cmd, rest = msg:match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()
    local db = FPF.db

    if cmd == "" or cmd == "toggle" then
        FPF:Toggle()
    elseif cmd == "on" then
        FPF:SetEnabled(true)
    elseif cmd == "off" then
        FPF:SetEnabled(false)
    elseif cmd == "options" or cmd == "opt" or cmd == "config" then
        if ns.OpenOptions then ns.OpenOptions() else FPF:Print(L.SETTINGS_FAIL) end
    elseif cmd == "set" then
        local key, val = rest:match("^(%S+)%s*(.-)$")
        if not key or ns.defaults[key] == nil or NOT_SETTINGS[key] then
            FPF:Print(L.UNKNOWN_KEY .. tostring(key))
            return
        end
        local v = parseValue(ns.defaults[key], val)
        if v == nil then FPF:Print(L.UNKNOWN_KEY .. tostring(val)) return end
        if key == "enabled" then
            FPF:SetEnabled(v)
        else
            db[key] = v
            FPF:OnSettingChanged(key)
        end
        FPF:Print(L.SET_DONE:format(key, tostring(v)))
    elseif cmd == "anim" then
        local id = tonumber(rest)
        if ns.VM then ns.VM:SetTestAnim(id) end
        if id then FPF:Print(L.ANIM_TEST:format(id)) else FPF:Print(L.ANIM_TEST_OFF) end
    elseif cmd == "preset" then
        ns.Profiles:ResetRace()
        if ns.VM then ns.VM:Refresh() end
        FPF:Print(L.PRESET_DONE:format(ns.Profiles.raceKey or "?"))
    elseif cmd == "mountpreset" then
        ns.Profiles:ResetMount()
        if ns.VM then ns.VM:OnSettingChanged("mountFov") end
        FPF:Print(L.MOUNT_PRESET_DONE:format(ns.Profiles.mountKey or "?"))
    elseif cmd == "mode" then
        local m = (rest or ""):lower()
        if m ~= "body" and m ~= "hands" then m = (db.viewMode == "hands") and "body" or "hands" end
        db.viewMode = m
        FPF:OnSettingChanged("viewMode")
        FPF:Print(L["MODE_" .. m])
    elseif cmd == "outside" then
        if ns.VM then ns.VM:SetOutsideView(not ns.VM.outsideView) end
        FPF:Print("outside=" .. tostring(ns.VM and ns.VM.outsideView))
    elseif cmd == "probe" then
        -- standalone test: a small ModelScene in the middle of the screen showing the player from
        -- the front, independent of the first-person layer (checks that the client draws scenes at all)
        local p = FPF.probe
        if p and p:IsShown() then p:Hide() return end
        if not p then
            p = CreateFrame("ModelScene", nil, UIParent)
            p:SetSize(360, 460)
            p:SetPoint("CENTER", -250, 0)
            p:SetFrameStrata("DIALOG")
            local bg = p:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints()
            bg:SetColorTexture(0, 0, 0, 0.5)
            p.actor = p:CreateActor()
            FPF.probe = p
        end
        p:Show()
        local ok = p.actor:SetModelByUnit("player")
        p:SetCameraFieldOfView(math.rad(40))
        p:SetCameraPosition(6, 0, 1.2)
        p:SetCameraOrientationByYawPitchRoll(math.pi, 0, 0)
        p:SetLightVisible(true)
        FPF:Print("probe shown, SetModelByUnit=" .. tostring(ok))
    elseif cmd == "mltest" then
        -- test helper: mouselook (what holding the right button does) for 4 seconds
        if ns.VM then ns.VM.lookDebug = true end
        local ok, err = pcall(MouselookStart)
        FPF:Print("mltest start ok=" .. tostring(ok) .. " " .. tostring(err))
        C_Timer.After(4, function() pcall(MouselookStop); if ns.VM then ns.VM.lookDebug = false end; FPF:Print("mltest stop") end)
    elseif cmd == "lookdebug" then
        if ns.VM then ns.VM.lookDebug = not ns.VM.lookDebug end
        FPF:Print("lookdebug=" .. tostring(ns.VM and ns.VM.lookDebug))
    elseif cmd == "level" then
        if ns.VM then ns.VM:SyncLookLevel() end
        FPF:Print(L.LEVEL_DONE)
    elseif cmd == "backend" then
        local kind = (rest or ""):lower()
        if kind ~= "scene" and kind ~= "model" then
            kind = (ns.VM and ns.VM.backend == "scene") and "model" or "scene"
        end
        db.backend = kind
        if ns.VM then ns.VM.geomChecked = true; ns.VM:SetBackend(kind, true) end
    elseif cmd == "calib" or cmd == "calibrate" then
        if ns.Calib then ns.Calib:Toggle() end
    elseif cmd == "debug" then
        if ns.VM then ns.VM:Debug() end
    elseif cmd == "reset" then
        local keep = {}
        for k in pairs(INTERNAL) do keep[k] = db[k] end
        wipe(db)
        for k, v in pairs(keep) do db[k] = v end
        FPF:InitDB()
        ns.Profiles:LoadRace()
        ns.Profiles:LoadMount(ns.VM and ns.VM.mountDisplay)
        FPF:ApplyFov()
        FPF:ApplyHeadMove()
        if ns.VM then ns.VM:Refresh() end
        FPF:Print(L.RESET_DONE)
    else
        FPF:Print(L.HELP)
    end
end

----------------------------------------------------------------------
-- Bootstrapping
----------------------------------------------------------------------
local boot = CreateFrame("Frame")
boot:RegisterEvent("ADDON_LOADED")
boot:RegisterEvent("PLAYER_LOGIN")
boot:RegisterEvent("PLAYER_ENTERING_WORLD")
boot:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" and arg1 == ADDON then
        FPF:InitDB()
        if ns.BuildOptions then call(ns.BuildOptions) end
    elseif event == "PLAYER_LOGIN" then
        hookZoom()
        local ok, err = pcall(function()
            ns.Profiles:LoadRace()
            ns.Profiles:LoadMount(nil)
            ns.VM:Init()
        end)
        if not ok then ns.ReportError("Init", err) end
        if FPF.db.enabled and not FPF.db.calibHintShown then
            FPF.db.calibHintShown = true
            C_Timer.After(3, function() FPF:Print(L.CALIB_HINT) end)
        end
    elseif event == "PLAYER_ENTERING_WORLD" then
        if FPF.db.enabled then
            FPF:ApplyFov()
            FPF:ApplyHeadMove()
            if FPF.db.lockCamera then
                C_Timer.After(0.2, function() FPF:ZoomToFirstPerson() end)
            end
        end
        if ns.VM then ns.VM:Refresh() end
    end
end)
