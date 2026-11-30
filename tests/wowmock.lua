-- Minimal mock of the WoW: Forever (Mainline 12.x style) API, enough to run the addon offline.
-- Configure CONFIG before dofile("wowmock.lua"); then call loadAddon().
CONFIG = CONFIG or {}
local cfg = CONFIG
cfg.class      = cfg.class or "WARRIOR"
cfg.race       = cfg.race or "Human"
cfg.sex        = cfg.sex or 2
cfg.mhSub      = cfg.mhSub           -- main hand weapon subclass (nil = unarmed)
cfg.mhLoc      = cfg.mhLoc or "INVTYPE_WEAPON"
cfg.locale     = cfg.locale or "ruRU"
cfg.fovCap     = cfg.fovCap or 90

unpack = unpack or table.unpack
T = 100
LOG, CHAT, FRAMES = {}, {}, {}
STATE = { speed = 0, falling = false, sheath = 1, target = true, mounted = false, zoom = 0 }
local CVARS = { cameraFov = "90", cameraPitchMoveSpeed = "90", cameraYawMoveSpeed = "180", mouseInvertPitch = "0" }

function GetTime() return T end
function GetLocale() return cfg.locale end
issecretvalue = function(v) return v == "SECRET" end

local function newObj(kind)
    local o = { shown = true, scripts = {}, kind = kind, scale = 1 }
    return setmetatable(o, { __index = function(_, k)
        return function(self, ...)
            local a1, a2 = ...
            if k == "SetScript" then self.scripts[a1] = a2
            elseif k == "IsShown" then return self.shown
            elseif k == "Show" then self.shown = true
            elseif k == "Hide" then self.shown = false
            elseif k == "SetShown" then self.shown = not not a1
            elseif k == "CreateActor" then local a = newObj("actor"); return a
            elseif k == "CreateFontString" or k == "CreateTexture" then return newObj("region")
            elseif k == "SetText" then self.text = a1
            elseif k == "SetChecked" then self.checked = a1
            elseif k == "GetChecked" then return self.checked
            elseif k == "IsLoaded" then return not cfg.noGeometry
            elseif k == "SetModelByCreatureDisplayID" then self.displayID = a1; return true
            elseif k == "ClearModel" then self.displayID = nil
            elseif k == "SetModelByUnit" then self.unit = a1; return true
            elseif k == "GetMaxBoundingBox" and cfg.hugeMaxBox and not rawget(self, "displayID") then
                -- what Forever really returns for a player model: every animation, ~19 x 19 x 10 yards
                return { x = -9.34, y = -9.83, z = -1.10 }, { x = 9.15, y = 9.73, z = 8.93 }
            elseif k == "GetActiveBoundingBox" and cfg.badActiveBox and not rawget(self, "displayID") then
                return { x = -9.34, y = -9.83, z = -1.10 }, { x = 9.15, y = 9.73, z = 8.93 }
            elseif k == "GetMaxBoundingBox" or k == "GetActiveBoundingBox" then
                if cfg.noGeometry and not rawget(self, "displayID") then return nil end
                if rawget(self, "displayID") then return { x = -1.6, y = -0.5, z = 0 }, { x = 1.4, y = 0.5, z = 2.4 } end
                if cfg.bboxNumbers then return -0.4, -0.4, 0, 0.4, 0.4, 2.1 end
                if cfg.bboxVectors then
                    local V = { GetXYZ = function(v) return v[1], v[2], v[3] end }
                    V.__index = V
                    return setmetatable({ -0.4, -0.4, 0 }, V), setmetatable({ 0.4, 0.4, 2.1 }, V)
                end
                return { x = -0.4, y = -0.4, z = 0 }, { x = 0.4, y = 0.4, z = 2.1 }
            elseif k == "CalculateMountScale" then return 1.25
            elseif k == "SetScale" then self.scale = a1
            elseif k == "AttachToMount" then self.rider = a1; self.riderAnim = a2; return true
            elseif k == "DetachFromMount" then self.rider = nil; return true
            elseif k == "SetAnimation" then self.anim = a1; LOG[#LOG + 1] = { actor = self, anim = a1 }
            elseif k == "SetCameraPosition" then self.cam = { ... }
            elseif k == "SetCameraTarget" then self.camTarget = { ... }
            elseif k == "MakeCurrentCameraCustom" then self.customCam = (rawget(self, "customCam") or 0) + 1
            elseif k == "SetUnit" then self.unit = a1; return true
            elseif k == "SetCameraOrientationByYawPitchRoll" then self.orient = { ... }
            elseif k == "SetCameraFieldOfView" then self.fov = a1
            elseif k == "UndressSlot" then self.undressed = self.undressed or {}; self.undressed[a1] = true
            end
        end
    end })
end

function CreateFrame(kind, name)
    local f = newObj(kind); FRAMES[#FRAMES + 1] = f
    if name then _G[name] = f end
    return f
end
WorldFrame, UIParent = newObj("Frame"), newObj("Frame")
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) CHAT[#CHAT + 1] = m end }
C_Timer = { After = function(_, f) f() end }
C_CVar = {
    GetCVar = function(k) return CVARS[k] end,
    SetCVar = function(k, v)
        if k == "cameraFov" then v = tostring(math.min(tonumber(v), cfg.fovCap)) end
        CVARS[k] = v
    end,
}
function getFov() return tonumber(CVARS.cameraFov) end
SlashCmdList = {}
function hooksecurefunc(name, f) local o = _G[name]; _G[name] = function(...) o(...); f(...) end end
function CameraZoomIn() STATE.zoom = 0 end
function CameraZoomOut(n) STATE.zoom = n or 10 end
function GetCameraZoom() return STATE.zoom end
function UnitClass() return cfg.class, cfg.class end
function UnitRace() return cfg.race, cfg.race end
function UnitSex() return cfg.sex end
function GetUnitSpeed() return STATE.speed end
function IsFalling() return STATE.falling end
function IsSwimming() return false end
function IsFlying() return false end
function IsMounted() return STATE.mounted end
function UnitOnTaxi() return false end
function UnitInVehicle() return false end
function UnitIsDeadOrGhost() return false end
function UnitExists() return STATE.target end
function UnitCanAttack() return "SECRET" end
function GetSheathState() return STATE.sheath end
function UnitAttackSpeed() return 2.6, nil end
function UnitRangedDamage() return 2.0 end
function GetShapeshiftFormID() return nil end
function GetInventoryItemID(_, slot) if slot == 16 and cfg.mhSub then return 1234 end end
C_Item = { GetItemInfoInstant = function() return 1234, "Weapon", "x", cfg.mhLoc, 0, 2, cfg.mhSub end }
C_Spell = { IsSpellInRange = function() return nil end }
C_PlayerInfo = { GetDisplayID = function() if cfg.noDisplay then return nil end return 4321 end }
function GetInventoryItemLink(_, slot) if slot == 16 and cfg.mhSub then return "|Hitem:1234::|h[Weapon]|h" end end
C_MountJournal = {
    GetMountIDs = function() return { 10, 20 } end,
    GetMountInfoByID = function(id) return "Mount" .. id, 1, 1, (id == 20 and STATE.mounted) end,
    GetMountInfoExtraByID = function(id) return 5555, "", "", false, 230, 0, 0, nil end,
}
function GetPlayerFacing() return STATE.facing end
function IsMouselooking() return STATE.mouselook == true end
function GetCursorDelta() return STATE.dx or 0, STATE.dy or 0 end
function IsMouseButtonDown(b) return b == "LeftButton" and STATE.leftDown == true end
function GetMouseFoci() return { WorldFrame } end
function GetScreenWidth() return 1920 end
function GetScreenHeight() return 1080 end
function GetGameTime() return 22, 30 end
function JumpOrAscendStart() end
function MoveBackwardStart() end
function MoveBackwardStop() end
function ToggleAutoRun() end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
tinsert = table.insert
UISpecialFrames = {}
SHIFT = false
function IsShiftKeyDown() return SHIFT end

SETTINGS_REGISTERED = 0
Settings = {
    VarType = { Boolean = "boolean", Number = "number" },
    RegisterVerticalLayoutCategory = function()
        return { GetID = function() return 1 end }, { AddInitializer = function() end }
    end,
    RegisterAddOnSetting = function(_, _, key, tbl, _, name, def)
        SETTINGS_REGISTERED = SETTINGS_REGISTERED + 1
        assert(type(name) == "string" and not name:find("^OPT_"), "missing label for " .. key)
        assert(tbl[key] ~= nil, "db has no value for " .. key)
        return { SetValueChangedCallback = function() end }
    end,
    CreateCheckbox = function() end,
    CreateSlider = function() end,
    CreateSliderOptions = function() return { SetLabelFormatter = function() end } end,
    RegisterAddOnCategory = function() end,
    OpenToCategory = function() end,
}
CreateSettingsListSectionHeaderInitializer = function(t) return t end

-- load the addon files in .toc order and fire the startup events
function loadAddon()
    local ns = {}
    local dir = "../FirstPersonForever/"
    local toc = io and io.open and io.open(dir .. "FirstPersonForever.toc")
    local files = {}
    if toc then
        for line in toc:lines() do
            if line:match("%.lua%s*$") then files[#files + 1] = line:match("^%s*(.-)%s*$") end
        end
        toc:close()
    else
        files = { "Locale.lua", "Core.lua", "Profiles.lua", "Viewmodel.lua", "Calib.lua", "Options.lua" }
    end
    for _, f in ipairs(files) do assert(loadfile(dir .. f))("FirstPersonForever", ns) end
    local boot = FRAMES[1]
    boot.scripts.OnEvent(boot, "ADDON_LOADED", "FirstPersonForever")
    boot.scripts.OnEvent(boot, "PLAYER_LOGIN")
    boot.scripts.OnEvent(boot, "PLAYER_ENTERING_WORLD")
    local VM = ns.VM
    local api = { ns = ns, VM = VM, scene = VM.scene }
    function api.tick(n, dt)
        dt = dt or 0.016
        for _ = 1, (n or 1) do
            T = T + dt
            VM:CheckMount()
            if not VM.scene:IsShown() and VM:ShouldShow() then VM.scene:Show() end
            if VM.scene:IsShown() then
                -- the model renderer is a wrapper; its scripts live on the real frame
                local frame = VM.backend == "model" and FirstPersonForeverModel or VM.scene
                frame.scripts.OnUpdate(frame, dt)
            end
        end
    end
    function api.ev(...) VM.ev.scripts.OnEvent(VM.ev, ...) end
    function api.anim() return LOG[#LOG] and LOG[#LOG].anim end
    function api.animActor() return LOG[#LOG] and LOG[#LOG].actor end
    function api.slash(s) SlashCmdList.FIRSTPERSONFOREVER(s) end
    return api
end

function expect(got, want, what)
    if got ~= want then error(("%s: expected %s, got %s"):format(what, tostring(want), tostring(got)), 2) end
end
