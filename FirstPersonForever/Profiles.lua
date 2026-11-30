-- First Person Forever — per-race and per-mount camera profiles
--
-- Every race/sex gets its own camera preset (eye height, how far forward the camera sits,
-- arm angle, viewmodel FOV). Every mount gets its own seat/eye preset. When you tune the
-- sliders, the values are saved for the current race (or the current mount) only.
local ADDON, ns = ...
local FPF = ns.FPF

local Profiles = {}
ns.Profiles = Profiles

Profiles.RACE_KEYS  = { "eye", "fwd", "up", "side", "pitch", "vmFov", "headEye", "headFwd" }
Profiles.MOUNT_KEYS = { "mountSeat", "mountEye", "mountFwd", "mountPitch", "mountFov" }

local RACE_SET, MOUNT_SET = {}, {}
for _, k in ipairs(Profiles.RACE_KEYS) do RACE_SET[k] = true end
for _, k in ipairs(Profiles.MOUNT_KEYS) do MOUNT_SET[k] = true end

-- Starting values per race and sex (2 = male, 3 = female).
-- The camera sits at shoulder level inside the body and looks down at the hands, the way a
-- shooter viewmodel is framed: the inside of the torso is not drawn (back faces), so you see
-- your arms coming forward from the screen edges and the weapon in front of you.
-- eye / fwd / up / side are fractions of the model height, pitch and vmFov are degrees (hands mode).
-- headEye / headFwd place the camera at the eyes, just in front of the face (body mode).
-- Big heads lower the shoulders (gnome, dwarf); hunched races carry them forward (orc, troll, tauren).
local MALE, FEMALE = 2, 3
Profiles.RACE_PRESETS = {
    Human    = { [MALE] = { eye = 0.800, fwd = 0.000, pitch = 30, vmFov = 75, headEye = 0.930, headFwd = 0.060 },
                 [FEMALE] = { eye = 0.810, fwd = 0.000, pitch = 30, vmFov = 75, headEye = 0.935, headFwd = 0.055 } },
    Dwarf    = { [MALE] = { eye = 0.720, fwd = 0.020, pitch = 28, vmFov = 78, headEye = 0.880, headFwd = 0.090 },
                 [FEMALE] = { eye = 0.740, fwd = 0.020, pitch = 28, vmFov = 78, headEye = 0.890, headFwd = 0.070 } },
    NightElf = { [MALE] = { eye = 0.810, fwd = 0.000, pitch = 32, vmFov = 72, headEye = 0.935, headFwd = 0.050 },
                 [FEMALE] = { eye = 0.820, fwd = 0.000, pitch = 32, vmFov = 72, headEye = 0.940, headFwd = 0.050 } },
    Gnome    = { [MALE] = { eye = 0.620, fwd = 0.020, pitch = 26, vmFov = 80, headEye = 0.840, headFwd = 0.100 },
                 [FEMALE] = { eye = 0.630, fwd = 0.020, pitch = 26, vmFov = 80, headEye = 0.845, headFwd = 0.095 } },
    Orc      = { [MALE] = { eye = 0.740, fwd = 0.040, pitch = 30, vmFov = 76, headEye = 0.860, headFwd = 0.080 },
                 [FEMALE] = { eye = 0.800, fwd = 0.000, pitch = 30, vmFov = 75, headEye = 0.925, headFwd = 0.060 } },
    Scourge  = { [MALE] = { eye = 0.760, fwd = 0.030, pitch = 30, vmFov = 75, headEye = 0.880, headFwd = 0.070 },
                 [FEMALE] = { eye = 0.800, fwd = 0.000, pitch = 30, vmFov = 75, headEye = 0.925, headFwd = 0.055 } },
    Tauren   = { [MALE] = { eye = 0.740, fwd = 0.060, pitch = 30, vmFov = 76, headEye = 0.860, headFwd = 0.140 },
                 [FEMALE] = { eye = 0.770, fwd = 0.040, pitch = 30, vmFov = 76, headEye = 0.885, headFwd = 0.110 } },
    Troll    = { [MALE] = { eye = 0.700, fwd = 0.060, pitch = 32, vmFov = 76, headEye = 0.840, headFwd = 0.100 },
                 [FEMALE] = { eye = 0.800, fwd = 0.000, pitch = 30, vmFov = 75, headEye = 0.925, headFwd = 0.065 } },
    Skyborne = { [MALE] = { eye = 0.800, fwd = 0.000, pitch = 30, vmFov = 75, headEye = 0.930, headFwd = 0.060 },
                 [FEMALE] = { eye = 0.810, fwd = 0.000, pitch = 30, vmFov = 75, headEye = 0.935, headFwd = 0.055 } },
}

Profiles.MOUNT_DEFAULT = { mountSeat = 0.68, mountEye = 0.34, mountFwd = 0.00, mountPitch = 26, mountFov = 78 }

----------------------------------------------------------------------
-- Race
----------------------------------------------------------------------
local function raceInfo()
    local name, file = UnitRace("player")
    local sex = ns.safe(UnitSex("player"), MALE)
    return file or name or "Unknown", sex
end

function Profiles:RacePreset(file, sex)
    local r = self.RACE_PRESETS[file]
    if not r and type(file) == "string" and file:lower():find("sky") then
        r = self.RACE_PRESETS.Skyborne      -- both Skyborne variants (Alliance / Horde)
    end
    if not r then return nil end
    return r[sex] or r[MALE]
end

function Profiles:LoadRace()
    local db = FPF.db
    db.raceProfiles = db.raceProfiles or {}
    local file, sex = raceInfo()
    self.raceKey = file .. ":" .. sex
    local saved = db.raceProfiles[self.raceKey]
    local preset = self:RacePreset(file, sex) or {}
    for _, k in ipairs(self.RACE_KEYS) do
        local v = saved and saved[k]
        if v == nil then v = preset[k] end
        if v == nil then v = ns.defaults[k] end
        db[k] = v
    end
end

function Profiles:ResetRace()
    local db = FPF.db
    if db.raceProfiles and self.raceKey then db.raceProfiles[self.raceKey] = nil end
    self:LoadRace()
end

----------------------------------------------------------------------
-- Mount (keyed by creature display ID)
----------------------------------------------------------------------
function Profiles:LoadMount(displayID)
    local db = FPF.db
    db.mountProfiles = db.mountProfiles or {}
    self.mountKey = displayID and tostring(displayID) or "default"
    local saved = db.mountProfiles[self.mountKey] or db.mountProfiles.default
    for _, k in ipairs(self.MOUNT_KEYS) do
        local v = saved and saved[k]
        if v == nil then v = self.MOUNT_DEFAULT[k] end
        db[k] = v
    end
end

function Profiles:ResetMount()
    local db = FPF.db
    if db.mountProfiles and self.mountKey then db.mountProfiles[self.mountKey] = nil end
    self:LoadMount(self.mountKey ~= "default" and self.mountKey or nil)
end

----------------------------------------------------------------------
-- Save slider changes into the active profile
----------------------------------------------------------------------
function Profiles:OnChanged(key)
    local db = FPF.db
    if RACE_SET[key] and self.raceKey then
        db.raceProfiles = db.raceProfiles or {}
        local p = db.raceProfiles[self.raceKey] or {}
        p[key] = db[key]
        db.raceProfiles[self.raceKey] = p
    elseif MOUNT_SET[key] then
        db.mountProfiles = db.mountProfiles or {}
        local mk = self.mountKey or "default"
        local p = db.mountProfiles[mk] or {}
        p[key] = db[key]
        db.mountProfiles[mk] = p
    end
end

function Profiles:Describe()
    return tostring(self.raceKey), tostring(self.mountKey)
end
