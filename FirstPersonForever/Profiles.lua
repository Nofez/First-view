-- First Person Forever — per-race and per-mount camera profiles
--
-- Every race/sex gets its own camera preset (eye height, how far forward the camera sits,
-- arm angle, viewmodel FOV). Every mount gets its own seat/eye preset. When you tune the
-- sliders, the values are saved for the current race (or the current mount) only.
local ADDON, ns = ...
local FPF = ns.FPF

local Profiles = {}
ns.Profiles = Profiles

Profiles.RACE_KEYS  = { "eye", "fwd", "up", "side", "pitch", "vmFov" }
Profiles.MOUNT_KEYS = { "mountSeat", "mountEye", "mountFwd", "mountPitch", "mountFov" }

local RACE_SET, MOUNT_SET = {}, {}
for _, k in ipairs(Profiles.RACE_KEYS) do RACE_SET[k] = true end
for _, k in ipairs(Profiles.MOUNT_KEYS) do MOUNT_SET[k] = true end

-- Starting values per race and sex (2 = male, 3 = female).
-- eye / fwd / up / side are fractions of the model height, pitch and vmFov are degrees.
-- Big heads, beards, snouts and hunched postures push the camera forward and lower.
local MALE, FEMALE = 2, 3
Profiles.RACE_PRESETS = {
    Human    = { [MALE] = { eye = 0.900, fwd = 0.075, pitch = 14, vmFov = 68 },
                 [FEMALE] = { eye = 0.910, fwd = 0.070, pitch = 14, vmFov = 68 } },
    Dwarf    = { [MALE] = { eye = 0.860, fwd = 0.105, pitch = 10, vmFov = 72 },   -- beard
                 [FEMALE] = { eye = 0.880, fwd = 0.085, pitch = 12, vmFov = 70 } },
    NightElf = { [MALE] = { eye = 0.905, fwd = 0.065, pitch = 16, vmFov = 66 },   -- tall, long arms
                 [FEMALE] = { eye = 0.915, fwd = 0.060, pitch = 16, vmFov = 66 } },
    Gnome    = { [MALE] = { eye = 0.800, fwd = 0.120, pitch = 10, vmFov = 76 },   -- huge head, short arms
                 [FEMALE] = { eye = 0.810, fwd = 0.115, pitch = 10, vmFov = 76 } },
    Orc      = { [MALE] = { eye = 0.860, fwd = 0.110, pitch = 14, vmFov = 70 },   -- hunched, tusks
                 [FEMALE] = { eye = 0.900, fwd = 0.075, pitch = 14, vmFov = 68 } },
    Scourge  = { [MALE] = { eye = 0.870, fwd = 0.090, pitch = 14, vmFov = 70 },   -- hunched
                 [FEMALE] = { eye = 0.900, fwd = 0.070, pitch = 14, vmFov = 68 } },
    Tauren   = { [MALE] = { eye = 0.840, fwd = 0.160, pitch = 12, vmFov = 72 },   -- snout, horns, hump
                 [FEMALE] = { eye = 0.870, fwd = 0.130, pitch = 12, vmFov = 70 } },
    Troll    = { [MALE] = { eye = 0.820, fwd = 0.130, pitch = 14, vmFov = 70 },   -- deep hunch, tusks
                 [FEMALE] = { eye = 0.900, fwd = 0.080, pitch = 14, vmFov = 68 } },
    Skyborne = { [MALE] = { eye = 0.900, fwd = 0.080, pitch = 14, vmFov = 68 },
                 [FEMALE] = { eye = 0.910, fwd = 0.075, pitch = 14, vmFov = 68 } },
}

Profiles.MOUNT_DEFAULT = { mountSeat = 0.80, mountEye = 0.52, mountFwd = 0.02, mountPitch = 20, mountFov = 74 }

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
