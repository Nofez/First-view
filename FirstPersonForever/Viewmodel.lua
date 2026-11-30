-- First Person Forever — viewmodel
-- Renders the player's own 3D model (with the real equipped gear) through a camera placed
-- at the character's eyes, and drives its animations from movement, auto-attack and spell events.
local ADDON, ns = ...
local FPF = ns.FPF
local safe, flag, issecret, call = ns.safe, ns.flag, ns.issecret, ns.call

local VM = {}
ns.VM = VM

local GetTime, math_sin, math_cos, math_abs, math_min, math_max, math_rad, math_pi =
      GetTime, math.sin, math.cos, math.abs, math.min, math.max, math.rad, math.pi

----------------------------------------------------------------------
-- Animation IDs (AnimationData)
----------------------------------------------------------------------
local ANIM = {
    STAND = 0, WALK = 4, RUN = 5, WALKBACK = 13,
    ATTACK  = { unarmed = 16, ["1h"] = 17, ["2h"] = 18, ["2hl"] = 19 },
    SPECIAL = { unarmed = 118, ["1h"] = 57, ["2h"] = 58, ["2hl"] = 58 },
    READY   = { unarmed = 25, ["1h"] = 26, ["2h"] = 27, ["2hl"] = 28, bow = 29, rifle = 48, wand = 51, thrown = 25 },
    ATTACK_OFF = 87, SHIELD_BASH = 59,
    JUMP_START = 37, JUMP = 38, JUMP_END = 39, FALL = 40,
    SWIM_IDLE = 41, SWIM = 42, SWIM_BACK = 45,
    ATTACK_BOW = 46, ATTACK_RIFLE = 49,
    LOOT = 50,
    READY_DIRECTED = 51, READY_OMNI = 52,
    CAST_DIRECTED = 53, CAST_OMNI = 54,
    BATTLE_ROAR = 55,
    CHANNEL_DIRECTED = 124, CHANNEL_OMNI = 125,
    MOUNT = 91,
}
ns.ANIM = ANIM

-- rough one-shot lengths (seconds at speed 1); OnAnimFinished ends them earlier when available
local ONESHOT_LEN = {
    attack = 1.0, special = 1.1, off = 0.9, cast = 0.9, shoot = 0.9,
    roar = 1.6, jumpStart = 0.35, jumpEnd = 0.4, loot = 1.2,
}

-- weapon subclasses (Enum.ItemWeaponSubclass)
local W_TWOH  = { [1] = true, [5] = true, [8] = true }            -- 2H axe, mace, sword
local W_TWOHL = { [6] = true, [10] = true, [20] = true }          -- polearm, staff, fishing pole
local W_BOW   = { [2] = true, [18] = true }                       -- bow, crossbow
local W_GUN   = { [3] = true }
local W_WAND  = { [19] = true }
local W_THROWN = { [16] = true }

-- auto-repeat spells handled by the shot timer (ignored in UNIT_SPELLCAST_SUCCEEDED)
local AUTO_REPEAT_IDS = { [75] = true, [5019] = true, [3018] = true, [7918] = true, [7919] = true, [2764] = true, [6603] = true }

local MELEE_CLASS  = { WARRIOR = true, ROGUE = true }
local CASTER_CLASS = { MAGE = true, PRIEST = true, WARLOCK = true }
local DRUID_MELEE_FORMS = { [1] = true, [5] = true, [8] = true }  -- cat, bear, dire bear

----------------------------------------------------------------------
-- Helpers
----------------------------------------------------------------------
local function clamp(v, lo, hi) if v < lo then return lo elseif v > hi then return hi end return v end
local function approach(cur, target, rate, dt) return cur + (target - cur) * math_min(1, rate * dt) end

local function weaponSubclass(slot)
    local id = call(GetInventoryItemID, "player", slot)
    if issecret(id) or not id then return nil end
    local getInfo = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    local _, _, _, equipLoc, _, classID, subID = call(getInfo, id)
    if classID == 2 then return subID, equipLoc end
    return nil, equipLoc
end

-- every check tests issecret() first: comparing or branching on a secret value raises an error
local function hasTarget()
    local e = call(UnitExists, "target")
    if issecret(e) then return true end
    return e and true or false
end

local function targetAttackable()
    local e = call(UnitExists, "target")
    if not issecret(e) and not e then return false end
    local c = call(UnitCanAttack, "player", "target")
    if not issecret(c) and c == false then return false end
    local d = call(UnitIsDeadOrGhost, "target")
    if not issecret(d) and d == true then return false end
    if C_Spell and C_Spell.IsSpellInRange then
        local r = call(C_Spell.IsSpellInRange, 6603, "target")
        if not issecret(r) and r == false then return false end
    end
    return true
end

-- x, y, z of a vector the client returns: a Vector3D table, a userdata vector, or anything with GetXYZ
local function xyz(v)
    local tv = type(v)
    if tv ~= "table" and tv ~= "userdata" then return nil end
    local ok, x, y, z = pcall(function()
        if v.GetXYZ then return v:GetXYZ() end
        return v.x, v.y, v.z
    end)
    if ok and type(x) == "number" and type(z) == "number" then return x, y, z end
end

-- bounding box of an actor as minX, minY, minZ, maxX, maxY, maxZ.
-- The API docs say two vectors, Blizzard's own code reads six numbers: accept both.
-- The ACTIVE box (current pose) comes first: in Forever the MAX box of a player model spans
-- every animation and effect, about 19 x 19 x 10 yards, which is useless for camera placement.
local function bbox(actor, maxFirst)
    local order = maxFirst and { "GetMaxBoundingBox", "GetActiveBoundingBox" }
        or { "GetActiveBoundingBox", "GetMaxBoundingBox" }
    for _, name in ipairs(order) do
        local a, b, c, d, e, f = call(actor[name], actor)
        if type(a) == "number" and type(f) == "number" then return a, b, c, d, e, f end
        local x0, y0, z0 = xyz(a)
        local x1, y1, z1 = xyz(b)
        if x0 and x1 then return x0, y0, z0, x1, y1, z1 end
    end
end

-- the mount the player is riding: displayID, isSelfMount, riderAnimID, spellVisualKitID
local function activeMount()
    local MJ = C_MountJournal
    if not (MJ and MJ.GetMountIDs and MJ.GetMountInfoByID) then return nil end
    local ids = call(MJ.GetMountIDs)
    if type(ids) ~= "table" then return nil end
    for _, id in ipairs(ids) do
        local _, _, _, isActive = call(MJ.GetMountInfoByID, id)
        if not issecret(isActive) and isActive then
            local displayID, _, _, isSelfMount, _, _, animID, kitID = call(MJ.GetMountInfoExtraByID, id)
            if (not displayID or issecret(displayID)) and MJ.GetMountAllCreatureDisplayInfoByID then
                local all = call(MJ.GetMountAllCreatureDisplayInfoByID, id)
                displayID = type(all) == "table" and all[1] and all[1].creatureDisplayID or nil
            end
            if issecret(isSelfMount) then isSelfMount = false end
            if issecret(animID) then animID = nil end
            if issecret(kitID) then kitID = nil end
            return displayID, isSelfMount, animID, kitID
        end
    end
end

----------------------------------------------------------------------
-- Setup
----------------------------------------------------------------------
-- Approximate model heights (yards) for the "model" backend, which cannot measure the model
local RACE_HEIGHT = {
    Human = 2.0, Dwarf = 1.5, NightElf = 2.4, Gnome = 1.05, Orc = 2.1,
    Scourge = 1.95, Tauren = 2.6, Troll = 2.3, Skyborne = 2.1,
}

local function raceHeight()
    local _, file = UnitRace("player")
    if type(file) == "string" then
        if RACE_HEIGHT[file] then return RACE_HEIGHT[file] end
        if file:lower():find("sky") then return RACE_HEIGHT.Skyborne end
    end
    return 2.0
end

local function setupLayer(frame)
    -- full-screen layer right above the 3D world, below every other UI element
    frame:SetAllPoints(UIParent)
    frame:SetFrameStrata("BACKGROUND")
    frame:SetFrameLevel(0)
    frame:EnableMouse(false)
    call(frame.EnableMouseWheel, frame, false)
end

----------------------------------------------------------------------
-- Backend "scene": ModelScene with actors (real camera, FOV, near clip, mounts)
----------------------------------------------------------------------
local function BuildSceneBackend()
    local scene = CreateFrame("ModelScene", "FirstPersonForeverScene", UIParent)
    setupLayer(scene)
    call(scene.SetCameraNearClip, scene, 0.03)
    call(scene.SetCameraFarClip, scene, 60)
    call(scene.ClearFog, scene)

    local function newActor()
        local ok, a = pcall(scene.CreateActor, scene, nil, "FirstPersonForeverActorTemplate")
        if not ok or not a then a = scene:CreateActor() end
        call(a.SetUseCenterForOrigin, a, false, false, false)
        call(a.SetPosition, a, 0, 0, 0)
        call(a.SetYaw, a, 0)
        return a
    end
    local actor = newActor()
    local mount = newActor()
    mount:Hide()
    return scene, actor, mount
end

----------------------------------------------------------------------
-- Backend "model": classic DressUpModel (the widget behind portraits and the dressing room).
-- Wrapped so it answers the same calls as the scene backend.
----------------------------------------------------------------------
local function delegate(target, overrides)
    return setmetatable(overrides, { __index = function(_, k)
        local f = target[k]
        if type(f) == "function" then return function(_, ...) return f(target, ...) end end
    end })
end

local function BuildModelBackend()
    local m = CreateFrame("DressUpModel", "FirstPersonForeverModel", UIParent)
    setupLayer(m)
    call(m.SetKeepModelOnHide, m, true)
    call(m.SetAutoDress, m, true)
    call(m.UseModelCenterToTransform, m, false)
    local cam = { x = 0, y = 0, z = 1.6 }

    local scene = delegate(m, {
        isModelBackend = true,
        SetCameraPosition = function(_, x, y, z) cam.x, cam.y, cam.z = x, y, z end,
        SetCameraOrientationByYawPitchRoll = function(_, yaw, pitch, roll)
            -- same convention as Vector3D_CalculateNormalFromYawPitch
            local cp = math_cos(-pitch)
            local fx, fy, fz = cp * math_cos(yaw), cp * math_sin(yaw), math_sin(-pitch)
            -- the model frame drops its custom camera whenever the model (re)loads
            local has = call(m.HasCustomCamera, m)
            if not cam.custom or has == false then call(m.MakeCurrentCameraCustom, m); cam.custom = true end
            call(m.SetCameraPosition, m, cam.x, cam.y, cam.z)
            call(m.SetCameraTarget, m, cam.x + fx, cam.y + fy, cam.z + fz)
            call(m.SetCameraRoll, m, roll or 0)
        end,
        SetCameraFieldOfView = function() end,   -- not available on Model frames
        SetCameraNearClip = function() end,
        SetCameraFarClip = function() end,
    })
    local actor = delegate(m, {
        SetModelByUnit = function(_, unit, sheathe)
            local ok = call(m.SetUnit, m, unit)
            call(m.SetPosition, m, 0, 0, 0)
            call(m.SetFacing, m, 0)
            call(m.SetSheathed, m, sheathe and true or false)
            cam.custom = false                    -- SetUnit resets the camera
            return ok
        end,
        SetAnimation = function(_, anim, variation) call(m.SetAnimation, m, anim, variation or 0) end,
        IsLoaded = function() return true end,
        GetMaxBoundingBox = function() return nil end,
        GetActiveBoundingBox = function() return nil end,
        Show = function() end, Hide = function() end,
        SetUseCenterForOrigin = function() end, SetYaw = function() end, SetPosition = function() end,
    })
    local mount = setmetatable({}, { __index = function() return function() end end })   -- no mounts here
    return scene, actor, mount
end

function VM:BuildBackend(kind)
    self.backends = self.backends or {}
    if not self.backends[kind] then
        local scene, actor, mount
        if kind == "model" then scene, actor, mount = BuildModelBackend()
        else scene, actor, mount = BuildSceneBackend() end
        scene:SetScript("OnUpdate", function(_, elapsed)
            local ok, err = pcall(VM.OnUpdate, VM, elapsed)
            if not ok then ns.ReportError("OnUpdate", err) end
        end)
        scene:Hide()
        self.backends[kind] = { scene = scene, actor = actor, mount = mount }
    end
    return self.backends[kind]
end

-- switch between the "scene" and "model" renderers
function VM:SetBackend(kind, announce)
    if kind ~= "model" then kind = "scene" end
    if self.backend == kind and self.scene then return end
    if self.scene then self.scene:Hide() end
    if self.mounted then self.mounted, self.mountOK = false, false end
    local b = self:BuildBackend(kind)
    self.backend = kind
    self.scene, self.actor, self.mountActor = b.scene, b.actor, b.mount
    self.geomCheckAt, self.geomChecked = nil, nil
    if kind == "scene" then self:SetupLights() end
    self:Refresh()
    if announce then FPF:Print(ns.L["BACKEND_" .. kind]) end
end

function VM:Init()
    if self.scene then return end
    local _, class = UnitClass("player")
    self.class = class

    self.mountHeight, self.mountBase, self.mountLen, self.mountCenterX = 2.2, 0, 3, 0
    self.riderHeight = 2.0
    self.height, self.base = 2.0, 0
    self.speed = 0
    self.swayX, self.swayY, self.roll = 0, 0, 0
    self.bobPhase, self.bobAmp, self.landDip = 0, 0, 0
    self.nextSwing, self.nextOff, self.nextShot = 0, 0, 0
    self.sheathPoll, self.lightPoll = 0, 0

    -- events
    local ev = CreateFrame("Frame")
    self.ev = ev
    for _, e in ipairs({
        "PLAYER_EQUIPMENT_CHANGED", "UPDATE_SHAPESHIFT_FORM", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
        "PLAYER_ENTER_COMBAT", "PLAYER_LEAVE_COMBAT", "START_AUTOREPEAT_SPELL", "STOP_AUTOREPEAT_SPELL",
        "LOOT_OPENED", "PLAYER_DEAD", "PLAYER_UNGHOST", "PLAYER_ALIVE",
        "PLAYER_MOUNT_DISPLAY_CHANGED", "COMPANION_UPDATE",
    }) do pcall(ev.RegisterEvent, ev, e) end
    for _, e in ipairs({
        "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED",
        "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_CHANNEL_STOP",
        "UNIT_SPELLCAST_EMPOWER_START", "UNIT_SPELLCAST_EMPOWER_STOP", "UNIT_MODEL_CHANGED",
    }) do pcall(ev.RegisterUnitEvent, ev, e, "player") end
    ev:SetScript("OnEvent", function(_, event, ...)
        local ok, err = pcall(VM.OnEvent, VM, event, ...)
        if not ok then ns.ReportError(event, err) end
    end)

    -- movement hooks (post-hooks, they do not touch secure code paths)
    local function hook(name, fn) if type(_G[name]) == "function" then hooksecurefunc(name, fn) end end
    hook("JumpOrAscendStart", function() VM:OnJump() end)
    hook("MoveBackwardStart", function() VM.backward = true end)
    hook("MoveBackwardStop", function() VM.backward = false end)
    hook("ToggleAutoRun", function() VM.backward = false end)

    -- OnUpdate only runs while shown, so a tiny driver checks visibility while hidden
    local driver = CreateFrame("Frame")
    local acc = 0
    driver:SetScript("OnUpdate", function(_, elapsed)
        acc = acc + elapsed
        if acc < 0.1 then return end
        acc = 0
        local ok, err = pcall(function()
            VM:CheckMount()
            if not VM.scene:IsShown() and VM:ShouldShow() then
                VM.scene:Show()
                VM.curAnim = nil
            end
        end)
        if not ok then ns.ReportError("Driver", err) end
    end)

    self:SetBackend(FPF.db.backend == "model" and "model" or "scene")
end

function VM:SetupLights()
    local scene = self.scene
    call(scene.SetLightVisible, scene, true)
    local dirType = (Enum and Enum.ModelLightType and Enum.ModelLightType.Directional) or 1
    call(scene.SetLightType, scene, dirType)
    -- light comes from behind/above the eyes, the way the world's sun usually hits held weapons
    call(scene.SetLightDirection, scene, 0.55, -0.25, -0.80)
    self:UpdateLighting(true)
end

function VM:UpdateLighting(force)
    local db = FPF.db
    local day = 1
    if db.dynamicLight then
        local h, m = call(GetGameTime)
        h, m = safe(h, 12), safe(m, 0)
        local t = h + m / 60
        -- 1.0 at 13:00, ~0.15 at 01:00
        day = 0.575 + 0.425 * math_cos((t - 13) / 12 * math_pi)
    end
    if not force and self.lastDay and math_abs(self.lastDay - day) < 0.01 then return end
    self.lastDay = day
    local amb = 0.30 + 0.38 * day
    local dif = 0.35 + 0.55 * day
    call(self.scene.SetLightAmbientColor, self.scene, amb, amb, amb * 1.05)
    call(self.scene.SetLightDiffuseColor, self.scene, dif, dif * 0.97, dif * 0.9)
end

----------------------------------------------------------------------
-- Model
----------------------------------------------------------------------
function VM:Refresh()
    if not self.scene then return end
    local db = FPF.db
    call(self.scene.SetCameraFieldOfView, self.scene, math_rad(self.mounted and db.mountFov or db.vmFov))
    self.scene:SetAlpha(db.alpha)
    self:ScanWeapons()
    self:LoadModel()
    self.curAnim = nil
    self.scene:SetShown(self:ShouldShow())
end

----------------------------------------------------------------------
-- Ways to put the player's model into a scene actor, tried in order until one produces geometry:
--   unit    - SetModelByUnit("player"), what Blizzard's dressing room uses
--   display - your creature display ID with your customizations, then every equipped item put on
----------------------------------------------------------------------
local HAND_SLOT = { [16] = "MAINHANDSLOT", [17] = "SECONDARYHANDSLOT" }

local LOADERS = {
    {
        name = "unit",
        load = function(actor, sheathe)
            -- unit, sheatheWeapons, autoDress, hideWeapons, usePlayerNativeForm, holdBowString
            local ok = call(actor.SetModelByUnit, actor, "player", sheathe, true, false, false, true)
            if ok == nil then ok = call(actor.SetModelByUnit, actor, "player") end
            return ok
        end,
    },
    {
        name = "display",
        load = function(actor, sheathe)
            local id = C_PlayerInfo and call(C_PlayerInfo.GetDisplayID)
            if issecret(id) or type(id) ~= "number" or id <= 0 then return false end
            local ok = call(actor.SetModelByCreatureDisplayID, actor, id, true)
            for slot = 1, 19 do
                local link = call(GetInventoryItemLink, "player", slot)
                if not issecret(link) and type(link) == "string" then
                    call(actor.TryOn, actor, link, HAND_SLOT[slot])
                end
            end
            call(actor.SetSheathed, actor, sheathe and true or false)
            return ok
        end,
    },
}
VM.LOADERS = LOADERS

-- loads the player into an actor with the given loader index (scene backend), or SetUnit (model backend)
function VM:LoadPlayerInto(actor, sheathe, index)
    if self.backend == "model" then return call(actor.SetModelByUnit, actor, "player", sheathe) end
    local loader = LOADERS[index] or LOADERS[1]
    return loader.load(actor, sheathe)
end

function VM:LoadModel()
    if self.mounted then
        if self.mountOK then self:SetMountMode(true) end
        return
    end
    self.loaded = false
    self.loaderIndex = self.loaderIndex or FPF.db.loader or 1
    self:LoadPlayerInto(self.actor, self:ShowSheathed(), self.loaderIndex)
    self.loadStart = GetTime()
    self.pendingDress = true
    self:TryFinishLoad()
end

function VM:TryFinishLoad()
    local actor = self.actor
    local isLoaded = call(actor.IsLoaded, actor)
    if isLoaded == false then return end
    local riding = self.mounted and self.mountOK
    if riding and call(self.mountActor.IsLoaded, self.mountActor) == false then return end
    self.loaded = true
    if self.pendingDress then
        self.pendingDress = false
        local db = FPF.db
        if db.hideHelm then call(actor.UndressSlot, actor, 1) end        -- INVSLOT_HEAD
        if db.hideShoulders then call(actor.UndressSlot, actor, 3) end   -- INVSLOT_SHOULDER
        call(actor.SetSheathed, actor, riding or self:ShowSheathed())
    end
    if riding then
        self:ComputeMountBox()
    else
        self:ComputeHeight()
        self.riderHeight = self.height
    end
    self.curAnim = nil
end

function VM:OnModelLoaded(actor)
    if actor ~= self.actor and actor ~= self.mountActor then return end
    self.pendingDress = true
    self:TryFinishLoad()
end

-- Height used to place the camera. A box only counts if it is within reason for the race:
-- otherwise the known race height is used, standing on the model origin.
function VM:ComputeHeight()
    local _, _, bottom, _, _, top = bbox(self.actor)
    local expected = raceHeight()
    self.hasGeometry = (bottom ~= nil and top ~= nil)
    local h = self.hasGeometry and (top - bottom) or 0
    if h >= expected * 0.6 and h <= expected * 1.5 then
        self.base, self.height = bottom, h
        self.heightSource = "box"
    else
        self.base, self.height = 0, expected
        self.heightSource = "race"
    end
end

function VM:ComputeMountBox()
    local x0, _, z0, x1, _, z1 = bbox(self.mountActor)
    if x0 and z1 and (z1 - z0) > 0.5 and (z1 - z0) < 8 and (x1 - x0) < 12 then
        self.mountBase, self.mountHeight = z0, z1 - z0
        self.mountLen, self.mountCenterX = math_max(x1 - x0, 0.5), (x0 + x1) / 2
    else
        self.mountBase, self.mountHeight, self.mountLen, self.mountCenterX = 0, 2.2, 3, 0
    end
end

----------------------------------------------------------------------
-- Mounts: the real mount model with your character attached to it
----------------------------------------------------------------------
function VM:CheckMount(force)
    if not self.scene then return end
    local m = flag(IsMounted and IsMounted())
    if force or m ~= (self.mounted or false) then self:SetMountMode(m) end
end

function VM:SetMountMode(on)
    local mount, rider = self.mountActor, self.actor
    self.oneShot, self.curAnim = nil, nil
    self.loaded = false
    if on then
        self.mounted, self.mountOK = true, false
        if not FPF.db.mountView or self.backend ~= "scene" then return end
        local displayID, isSelfMount, animID, kitID = activeMount()
        if not displayID or isSelfMount then          -- no journal data or shapeshift "mount"
            self.mountDisplay = nil
            return
        end
        self.mountDisplay = displayID
        ns.Profiles:LoadMount(displayID)
        call(self.scene.SetCameraFieldOfView, self.scene, math_rad(FPF.db.mountFov))
        call(mount.SetModelByCreatureDisplayID, mount, displayID, true)
        mount:Show()
        -- unit, sheatheWeapons, autoDress, hideWeapons, usePlayerNativeForm
        self:LoadPlayerInto(rider, true, self.loaderIndex or FPF.db.loader or 1)
        self.pendingDress = true
        local sc = safe(call(mount.CalculateMountScale, mount, rider), nil)
        if type(sc) == "number" and sc > 0 then call(rider.SetScale, rider, 1 / sc) end
        local riderAnim = (type(animID) == "number" and animID > 0) and animID or ANIM.MOUNT
        call(mount.AttachToMount, mount, rider, riderAnim, kitID)
        self.mountOK = true
        self:TryFinishLoad()
    else
        local was = self.mounted
        self.mounted, self.mountOK, self.mountDisplay = false, false, nil
        ns.Profiles:LoadMount(nil)
        if was then
            call(mount.DetachFromMount, mount, rider)
            call(mount.ClearModel, mount)
            mount:Hide()
            call(rider.SetScale, rider, 1)
            call(self.scene.SetCameraFieldOfView, self.scene, math_rad(FPF.db.vmFov))
        end
        self:LoadModel()
    end
end

function VM:MountAnim()
    if self.testAnim then return self.testAnim end
    local speed = self.speed
    if flag(IsSwimming and IsSwimming()) then return speed > 0.1 and ANIM.SWIM or ANIM.SWIM_IDLE end
    if self.falling then return self.jumped and ANIM.JUMP or ANIM.FALL end
    if speed > 0.1 then
        if self.backward then return ANIM.WALKBACK end
        if speed >= 4.0 then return ANIM.RUN end
        return ANIM.WALK
    end
    return ANIM.STAND
end

-- the actor whose animation we drive: the mount while riding, the character otherwise
function VM:AnimActor()
    if self.mounted and self.mountOK then return self.mountActor end
    return self.actor
end

function VM:ScanWeapons()
    local mh = weaponSubclass(16)
    local oh, ohLoc = weaponSubclass(17)
    local rg = weaponSubclass(18)

    local melee, ranged = "unarmed", nil
    if mh then
        if W_BOW[mh] then ranged = "bow"
        elseif W_GUN[mh] then ranged = "rifle"
        elseif W_WAND[mh] then ranged = "wand"
        elseif W_TWOH[mh] then melee = "2h"
        elseif W_TWOHL[mh] then melee = "2hl"
        else melee = "1h" end
    end
    if rg then
        if W_BOW[rg] then ranged = "bow"
        elseif W_GUN[rg] then ranged = "rifle"
        elseif W_WAND[rg] then ranged = "wand"
        elseif W_THROWN[rg] then ranged = "thrown" end
    end
    self.melee = melee
    self.ranged = ranged
    self.rangedInMainHand = mh and (W_BOW[mh] or W_GUN[mh]) and true or false
    self.dualWield = oh ~= nil
    self.shield = (ohLoc == "INVTYPE_SHIELD")
end

----------------------------------------------------------------------
-- Visibility
----------------------------------------------------------------------
function VM:ShouldShow()
    local db = FPF.db
    if not db or not db.enabled then return false end
    if self.outsideView then return true end
    if flag(call(UnitIsDeadOrGhost, "player")) then return false end
    if flag(UnitOnTaxi and UnitOnTaxi("player")) then return false end
    if flag(UnitInVehicle and UnitInVehicle("player")) then return false end
    if flag(UnitHasVehicleUI and UnitHasVehicleUI("player")) then return false end
    if C_PetBattles and flag(call(C_PetBattles.IsInBattle)) then return false end
    -- only when the game camera is actually in first person
    local zoom = safe(call(GetCameraZoom), 0)
    if zoom > 0.75 then return false end
    if self.mounted then return db.mountView and self.mountOK end
    if flag(IsMounted and IsMounted()) then return false end   -- mount not resolved yet
    return true
end

----------------------------------------------------------------------
-- State helpers
----------------------------------------------------------------------
function VM:IsSheathed()
    local s = safe(call(GetSheathState), 1)
    return s == 1
end

-- what the viewmodel shows: with "always ready" the weapon stays in hand even when sheathed in game
function VM:ShowSheathed()
    if FPF.db.alwaysReady and FPF.db.viewMode == "hands" then return false end
    return self:IsSheathed()
end

function VM:InRangedStance()
    if self.autoRepeat then return true end
    local s = safe(call(GetSheathState), 1)
    return s == 3
end

function VM:IsReady()
    if self.inCombat then return true end
    if FPF.db.alwaysReady and FPF.db.viewMode == "hands" then return true end
    return not self:IsSheathed()
end

function VM:ReadyAnim()
    if self.ranged and (self.rangedInMainHand or self:InRangedStance()) then
        return ANIM.READY[self.ranged] or ANIM.READY.unarmed
    end
    return ANIM.READY[self.melee] or ANIM.READY.unarmed
end

function VM:BaseAnim()
    if self.testAnim then return self.testAnim end
    if self.channeling then
        return self.castDirected and ANIM.CHANNEL_DIRECTED or ANIM.CHANNEL_OMNI
    end
    if self.casting then
        if self.castRanged then return ANIM.READY[self.ranged] or ANIM.READY_DIRECTED end
        return self.castDirected and ANIM.READY_DIRECTED or ANIM.READY_OMNI
    end
    local speed = self.speed
    if flag(IsSwimming and IsSwimming()) then
        if speed > 0.1 then return self.backward and ANIM.SWIM_BACK or ANIM.SWIM end
        return ANIM.SWIM_IDLE
    end
    if self.falling then return self.jumped and ANIM.JUMP or ANIM.FALL end
    if speed > 0.1 then
        if self.backward then return ANIM.WALKBACK end
        if speed >= 4.0 then return ANIM.RUN end
        return ANIM.WALK
    end
    if self:IsReady() then return self:ReadyAnim() end
    return ANIM.STAND
end

-- one-shot: plays once, then the state machine returns to the base loop
function VM:PlayOneShot(anim, len, speed)
    if not anim or self.testAnim then return end
    speed = speed or 1
    self.oneShot = anim
    self.oneShotStart = GetTime()
    self.oneShotEnd = self.oneShotStart + (len or 1) / speed
    local target = self:AnimActor()
    call(target.SetAnimation, target, anim, 0, speed, 0)
    self.curAnim = anim
end

function VM:EndOneShot()
    self.oneShot = nil
    self.curAnim = nil
end

function VM:OnAnimFinished(actor)
    if actor ~= self:AnimActor() or not self.oneShot then return end
    if GetTime() - (self.oneShotStart or 0) > 0.15 then self:EndOneShot() end
end

function VM:SetTestAnim(id)
    self.testAnim = id
    self.oneShot = nil
    self.curAnim = nil
end

----------------------------------------------------------------------
-- Combat actions
----------------------------------------------------------------------
local function attackSpeedFactor(swingTime)
    -- speed animations up for fast weapons so a swing never outlasts the swing timer
    swingTime = swingTime or 2
    if swingTime < 1.1 then return 1.1 / math_max(swingTime, 0.4) end
    return 1
end

function VM:Swing(offhand)
    local main, off = call(UnitAttackSpeed, "player")
    main, off = safe(main, 2.0), safe(off, nil)
    if offhand then
        self:PlayOneShot(ANIM.ATTACK_OFF, ONESHOT_LEN.off, attackSpeedFactor(off or main))
    else
        self:PlayOneShot(ANIM.ATTACK[self.melee] or ANIM.ATTACK.unarmed, ONESHOT_LEN.attack, attackSpeedFactor(main))
    end
end

function VM:Shoot()
    local r = self.ranged
    if r == "rifle" then
        self:PlayOneShot(ANIM.ATTACK_RIFLE, ONESHOT_LEN.shoot)
    elseif r == "wand" then
        self:PlayOneShot(ANIM.CAST_DIRECTED, ONESHOT_LEN.cast)
    elseif r == "bow" then
        self:PlayOneShot(ANIM.ATTACK_BOW, ONESHOT_LEN.shoot)
    else
        self:PlayOneShot(ANIM.ATTACK[self.melee] or ANIM.ATTACK.unarmed, ONESHOT_LEN.attack)
    end
end

function VM:ClassifyInstant()
    local class = self.class
    if class == "DRUID" then
        local form = safe(call(GetShapeshiftFormID), nil)
        if form and DRUID_MELEE_FORMS[form] then return "melee" end
    end
    if MELEE_CLASS[class] then return "melee" end
    if class == "HUNTER" then
        if self.autoAttack then return "melee" end
        return self.ranged and "ranged" or "melee"
    end
    if CASTER_CLASS[class] then return "spell" end
    -- paladin, shaman, druid caster: weapon strike while meleeing, spell otherwise
    if self.autoAttack then return "melee" end
    return "spell"
end

function VM:OnInstantSpell()
    local kind = self:ClassifyInstant()
    if kind == "melee" then
        if not targetAttackable() then
            if self.class == "WARRIOR" then self:PlayOneShot(ANIM.BATTLE_ROAR, ONESHOT_LEN.roar) end
            return
        end
        if self.shield and math.random() < 0.2 then
            self:PlayOneShot(ANIM.SHIELD_BASH, ONESHOT_LEN.special)
        else
            self:PlayOneShot(ANIM.SPECIAL[self.melee] or ANIM.SPECIAL.unarmed, ONESHOT_LEN.special)
        end
        -- a special replaces the next white swing visually
        self.nextSwing = math_max(self.nextSwing or 0, GetTime() + 0.6)
    elseif kind == "ranged" then
        self:Shoot()
        self.nextShot = math_max(self.nextShot or 0, GetTime() + 0.6)
    else
        self:PlayOneShot(hasTarget() and ANIM.CAST_DIRECTED or ANIM.CAST_OMNI, ONESHOT_LEN.cast)
    end
end

----------------------------------------------------------------------
-- Events
----------------------------------------------------------------------
function VM:OnEvent(event, unit, castGUID, spellID)
    if event == "PLAYER_EQUIPMENT_CHANGED" or event == "UPDATE_SHAPESHIFT_FORM" or event == "UNIT_MODEL_CHANGED" then
        if not self.reloadQueued then
            self.reloadQueued = true
            C_Timer.After(0.15, function()
                VM.reloadQueued = false
                VM:ScanWeapons()
                VM:LoadModel()
            end)
        end
    elseif event == "PLAYER_REGEN_DISABLED" then
        self.inCombat = true
    elseif event == "PLAYER_REGEN_ENABLED" then
        self.inCombat = false
    elseif event == "PLAYER_ENTER_COMBAT" then
        self.autoAttack = true
        local now = GetTime()
        local main, off = call(UnitAttackSpeed, "player")
        main, off = safe(main, 2.0), safe(off, nil)
        self.nextSwing = now + 0.1
        self.nextOff = (self.dualWield and off) and (now + 0.1 + off * 0.5) or nil
    elseif event == "PLAYER_LEAVE_COMBAT" then
        self.autoAttack = false
        self.nextOff = nil
    elseif event == "START_AUTOREPEAT_SPELL" then
        self.autoRepeat = true
        self.nextShot = GetTime() + 0.1
    elseif event == "STOP_AUTOREPEAT_SPELL" then
        self.autoRepeat = false
    elseif event == "PLAYER_MOUNT_DISPLAY_CHANGED" or event == "COMPANION_UPDATE" then
        C_Timer.After(0.1, function() VM:CheckMount(VM.mounted) end)
    elseif event == "LOOT_OPENED" then
        if not self.inCombat then self:PlayOneShot(ANIM.LOOT, ONESHOT_LEN.loot) end
    elseif event == "PLAYER_DEAD" or event == "PLAYER_UNGHOST" or event == "PLAYER_ALIVE" then
        self.casting, self.channeling, self.autoAttack, self.autoRepeat = false, false, false, false
        C_Timer.After(0.5, function() VM:LoadModel() end)

    elseif event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_EMPOWER_START" then
        self.casting = true
        self.castDirected = hasTarget()
        self.castRanged = (self.class == "HUNTER") and self.ranged ~= nil and self.ranged ~= "wand"
        self.oneShot = nil
        self.curAnim = nil
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        local known = not issecret(spellID) and spellID ~= nil
        if known and AUTO_REPEAT_IDS[spellID] then return end
        if not known and self.autoRepeat and not self.casting then return end
        if self.casting then
            self.casting = false
            if self.castRanged then
                self:Shoot()
            else
                self:PlayOneShot(self.castDirected and ANIM.CAST_DIRECTED or ANIM.CAST_OMNI, ONESHOT_LEN.cast)
            end
        elseif not self.channeling then
            self:OnInstantSpell()
        end
    elseif event == "UNIT_SPELLCAST_STOP" or event == "UNIT_SPELLCAST_FAILED"
        or event == "UNIT_SPELLCAST_INTERRUPTED" or event == "UNIT_SPELLCAST_EMPOWER_STOP" then
        if self.casting then
            self.casting = false
            self.curAnim = nil
        end
    elseif event == "UNIT_SPELLCAST_CHANNEL_START" then
        self.channeling = true
        self.castDirected = hasTarget()
        self.oneShot = nil
        self.curAnim = nil
    elseif event == "UNIT_SPELLCAST_CHANNEL_STOP" then
        self.channeling = false
        self.curAnim = nil
    end
end

function VM:OnJump()
    if flag(IsSwimming and IsSwimming()) or flag(IsFlying and IsFlying()) then return end
    if not self.scene or not self.scene:IsShown() then return end
    self.jumped = true
    if self.mounted or (not self.casting and not self.channeling) then
        self:PlayOneShot(ANIM.JUMP_START, ONESHOT_LEN.jumpStart)
    end
end

function VM:OnLanded(fallTime)
    self.jumped = false
    self.landDip = clamp(0.015 + fallTime * 0.03, 0.015, 0.08)
    if (self.mounted or (not self.casting and not self.channeling)) and self.speed < 0.1 then
        self:PlayOneShot(ANIM.JUMP_END, ONESHOT_LEN.jumpEnd)
    else
        self.curAnim = nil
    end
end

----------------------------------------------------------------------
-- Per-frame update
----------------------------------------------------------------------
function VM:UpdateTimers(now)
    if self.casting or self.channeling then return end
    if self.autoAttack then
        if now >= (self.nextSwing or 0) then
            local main = safe(call(UnitAttackSpeed, "player"), 2.0)
            if targetAttackable() then
                self:Swing(false)
                self.nextSwing = now + main
            else
                self.nextSwing = now + 0.25
            end
        end
        if self.nextOff and now >= self.nextOff then
            local _, off = call(UnitAttackSpeed, "player")
            off = safe(off, nil)
            if off and targetAttackable() then
                if not self.oneShot then self:Swing(true) end
                self.nextOff = now + off
            else
                self.nextOff = now + 0.25
            end
        end
    end
    if self.autoRepeat and now >= (self.nextShot or 0) then
        local spd = safe(call(UnitRangedDamage, "player"), 2.0)
        if spd <= 0 then spd = 2.0 end
        if targetAttackable() then self:Shoot() end
        self.nextShot = now + spd
    end
end

function VM:OnUpdate(elapsed)
    local now = GetTime()
    if not self:ShouldShow() then
        self.scene:Hide()
        return
    end
    if not self.loaded then self:TryFinishLoad() end
    self:CheckGeometry(now)

    self.speed = safe(call(GetUnitSpeed, "player"), 0)

    -- falling / landing
    local falling = flag(IsFalling and IsFalling())
    if falling and not self.falling then self.fallStart = now end
    if self.falling and not falling then self:OnLanded(now - (self.fallStart or now)) end
    self.falling = falling

    -- sheath state & lighting polls
    if not self.mounted and now >= self.sheathPoll then
        self.sheathPoll = now + 0.2
        local sheathed = self:ShowSheathed()
        if sheathed ~= self.lastSheathed then
            self.lastSheathed = sheathed
            call(self.actor.SetSheathed, self.actor, sheathed)
            self.curAnim = nil
        end
    end
    if now >= self.lightPoll then
        self.lightPoll = now + 30
        self:UpdateLighting()
    end

    if not self.mounted then self:UpdateTimers(now) end

    -- animation state machine (mount while riding, character otherwise)
    if self.oneShot and now >= (self.oneShotEnd or 0) then self:EndOneShot() end
    if not self.oneShot then
        local a = self.mounted and self:MountAnim() or self:BaseAnim()
        if a ~= self.curAnim then
            local target = self:AnimActor()
            call(target.SetAnimation, target, a, 0, 1, 0)
            self.curAnim = a
        end
    end

    self:UpdateCamera(elapsed, now)
    FPF:UpdateDynamicFov(self.speed, self.mounted, elapsed)
end

----------------------------------------------------------------------
-- Following the game camera (body mode)
-- WoW gives addons no camera pitch, so it is integrated from mouse movement. The mouse-to-angle
-- ratio is learned live by comparing mouse X movement with the real change in player facing,
-- and the pitch re-synchronises by itself whenever the game camera hits its up/down limit.
----------------------------------------------------------------------
local function cvarNumber(name, default)
    local v = (C_CVar and C_CVar.GetCVar) and call(C_CVar.GetCVar, name) or call(GetCVar, name)
    return tonumber(v) or default
end

local function wrapAngle(a)
    if a > math_pi then return a - 2 * math_pi elseif a < -math_pi then return a + 2 * math_pi end
    return a
end

function VM:IsLeftDragging()
    if not (IsMouseButtonDown and flag(call(IsMouseButtonDown, "LeftButton"))) then return false end
    if GetMouseFoci then
        local foci = call(GetMouseFoci)
        return type(foci) == "table" and foci[1] == WorldFrame
    end
    return true
end

function VM:UpdateLook(dt)
    local db = FPF.db
    self.camPitch = self.camPitch or 0
    self.camYaw = self.camYaw or 0
    local right = flag(IsMouselooking and IsMouselooking())
    local left = not right and self:IsLeftDragging()
    local dx, dy = 0, 0
    if (right or left) and GetCursorDelta then
        local a, b = call(GetCursorDelta)
        dx, dy = safe(a, 0), safe(b, 0)
    end
    if self.lookDebug then
        local rawx, rawy = call(GetCursorDelta)
        local lb = IsMouseButtonDown and call(IsMouseButtonDown, "LeftButton")
        local rb = IsMouseButtonDown and call(IsMouseButtonDown, "RightButton")
        local foci = GetMouseFoci and call(GetMouseFoci)
        local f1 = type(foci) == "table" and foci[1]
        local fname = f1 and ((f1 == WorldFrame and "WorldFrame") or (f1.GetName and f1:GetName()) or "?") or "none"
        if lb or rb or (rawx and rawx ~= 0) or (rawy and rawy ~= 0) then
            local cx, cy = call(GetCursorPosition)
            FPF:Print(("look: ml=%s left=%s lb=%s rb=%s raw=%s,%s cur=%s,%s focus=%s pitch=%.1f"):format(
                tostring(right), tostring(left), tostring(lb), tostring(rb), tostring(rawx), tostring(rawy),
                tostring(cx and math.floor(cx)), tostring(cy and math.floor(cy)), fname, math.deg(self.camPitch)))
        end
    end

    -- learn radians per mouse unit from turning with the right button held
    local facing = call(GetPlayerFacing)
    if issecret(facing) then facing = nil end
    if facing and self.lookFacing and right and math_abs(dx) >= 3 then
        local dFace = math_abs(wrapAngle(facing - self.lookFacing))
        local sample = dFace / math_abs(dx)
        if dFace > 0.0005 and sample > 0.0002 and sample < 0.05 then
            local r = db.lookRatio or 0
            db.lookRatio = (r > 0) and (r * 0.95 + sample * 0.05) or sample
        end
    end
    self.lookFacing = facing

    local ratio = (db.lookRatio and db.lookRatio > 0) and db.lookRatio or 0.0045
    local pitchScale = cvarNumber("cameraPitchMoveSpeed", 90) / cvarNumber("cameraYawMoveSpeed", 180)
    local invert = (cvarNumber("mouseInvertPitch", 0) == 1) ~= (db.lookInvert == true)
    local lim = math_rad(db.pitchLimit or 88)
    if right or left then
        -- mouse up (dy > 0) looks up; our pitch is positive downwards
        local d = dy * ratio * pitchScale
        if invert then d = -d end
        self.camPitch = clamp(self.camPitch - d, -lim, lim)
    end
    if left then
        self.camYaw = wrapAngle(self.camYaw - dx * ratio)         -- free look: camera turns, body does not
    elseif right or self.speed > 0.1 then
        self.camYaw = approach(self.camYaw, 0, 8, dt)              -- the game swings the camera back behind you
    end
end

function VM:SyncLookLevel()
    self.camPitch, self.camYaw = 0, 0
end

-- vertical FOV for the model layer that matches the game camera
function VM:MatchedFov()
    local db = FPF.db
    local h = math_rad(FPF.fovCurrent or db.gameFov or 90)
    local w, hgt = call(GetScreenWidth), call(GetScreenHeight)
    local aspect = (type(w) == "number" and type(hgt) == "number" and hgt > 0) and (w / hgt) or (16 / 9)
    -- WoW's cameraFov is horizontal; the model layer takes a vertical angle
    local v = 2 * math.atan(math.tan(h / 2) / aspect)
    return clamp(v * (db.fovMatch or 1), math_rad(20), math_rad(150))
end

function VM:BodyCamera(fx, fy, baseYaw)
    local db, scene = FPF.db, self.scene
    local fwd, cz
    if self.mounted then
        fwd = self.mountCenterX + self.mountLen * db.mountFwd
        cz  = self.mountBase + self.mountHeight * db.mountSeat + self.riderHeight * (db.mountEye + 0.14)
    else
        local h = self.height
        fwd = h * db.headFwd
        cz  = self.base + h * db.headEye
    end
    -- the head stays where it is on the model; only the look direction turns
    scene:SetCameraPosition(fx * fwd, fy * fwd, cz)
    scene:SetCameraOrientationByYawPitchRoll(baseYaw + (self.camYaw or 0),
        (self.camPitch or 0) + math_rad(db.pitchTrim or 0), 0)
    -- set every frame: other code paths (refresh, mounting) may have changed them
    call(scene.SetCameraFieldOfView, scene, self:MatchedFov())
    call(scene.SetCameraNearClip, scene, (self.mounted and self.riderHeight or self.height) * (db.headClip or 0.05))
    self.bodyCamActive = true
end

function VM:IsBodyMode()
    return FPF.db.viewMode ~= "hands"
end

function VM:UpdateCamera(dt, now)
    local db = FPF.db
    local scene = self.scene
    dt = math_max(dt, 0.001)
    self:UpdateLook(dt)
    if self:IsBodyMode() and not self.outsideView then
        local yaw = db.flip and math_pi or 0
        self:BodyCamera(math_cos(yaw), math_sin(yaw), yaw)
        return
    end
    if self.bodyCamActive then
        self.bodyCamActive = false
        call(scene.SetCameraNearClip, scene, 0.03)
        call(scene.SetCameraFieldOfView, scene, math_rad(self.mounted and db.mountFov or db.vmFov))
    end

    -- turn input: facing delta when available, mouse delta otherwise
    local yawRate, pitchRate = 0, 0
    local facing = call(GetPlayerFacing)
    if not issecret(facing) and facing then
        if self.lastFacing then
            local d = facing - self.lastFacing
            if d > math_pi then d = d - 2 * math_pi elseif d < -math_pi then d = d + 2 * math_pi end
            yawRate = d / dt
        end
        self.lastFacing = facing
    else
        self.lastFacing = nil
    end
    if GetCursorDelta and flag(IsMouselooking and IsMouselooking()) then
        local dx, dy = call(GetCursorDelta)
        dx, dy = safe(dx, 0), safe(dy, 0)
        if yawRate == 0 then yawRate = -dx * 0.004 / dt end
        pitchRate = dy * 0.004 / dt
    end

    -- weapon lags behind the view (sway) and rolls a little into the turn
    local s = db.sway
    local tSwayX = clamp(yawRate * 0.010, -0.045, 0.045) * s
    local tSwayY = clamp(-pitchRate * 0.010, -0.06, 0.06) * s
    self.swayX = approach(self.swayX, tSwayX, 7, dt)
    self.swayY = approach(self.swayY, tSwayY, 7, dt)
    self.roll  = approach(self.roll, clamp(yawRate * 0.02, -0.08, 0.08) * s, 5, dt)

    -- head bob while moving, breathing while idle
    local moving = self.speed > 0.1 and not self.falling
    local spd = moving and self.speed or 0
    if self.mounted then spd = spd * 0.55 end   -- gallop: slower, heavier bob
    self.bobPhase = (self.bobPhase + dt * (1.2 + spd * 1.05)) % (2 * math_pi)
    self.bobAmp = approach(self.bobAmp, db.bob * math_min(spd / 7, 1.3), 6, dt)
    local bobZ = (math_abs(math_sin(self.bobPhase)) - 0.5) * 0.030 * self.bobAmp
    local bobY = math_sin(self.bobPhase) * 0.014 * self.bobAmp
    local breathe = math_sin(now * 1.7) * 0.0035 * db.bob
    self.landDip = approach(self.landDip, 0, 6, dt)

    -- camera at the eyes, looking where the model faces
    local yaw = db.flip and math_pi or 0
    local fx, fy = math_cos(yaw), math_sin(yaw)       -- forward
    local lx, ly = -fy, fx                            -- left
    local fwd, left, cz, pitch
    if self.outsideView then
        -- diagnostic: look at the character from the front, like the character window
        local big = self.mounted and math_max(self.mountLen, self.mountHeight) or self.height
        local tz = self.mounted and (self.mountBase + self.mountHeight * 0.6) or (self.base + self.height * 0.55)
        local d = big * 1.9
        scene:SetCameraPosition(fx * d, fy * d, tz + big * 0.15)
        scene:SetCameraOrientationByYawPitchRoll(yaw + math_pi, math_rad(5), 0)
        return
    end
    if self.mounted then
        fwd   = self.mountCenterX + self.mountLen * db.mountFwd
        left  = self.swayX + bobY
        cz    = self.mountBase + self.mountHeight * db.mountSeat + self.riderHeight * db.mountEye
                + bobZ + breathe - self.landDip
        pitch = db.mountPitch
    else
        local h = self.height
        fwd   = h * db.fwd
        left  = h * db.side + self.swayX + bobY
        cz    = self.base + h * (db.eye + db.up) + bobZ + breathe - self.landDip
        pitch = db.pitch
        if self.backend == "model" then
            -- the model renderer has a fixed, narrow camera FOV: step back and down inside
            -- the torso and look further down so hands and weapon still fit in the frame
            fwd   = fwd - h * 0.10
            cz    = cz - h * 0.08
            pitch = pitch + 10
        end
    end
    scene:SetCameraPosition(fx * fwd + lx * left, fy * fwd + ly * left, cz)
    scene:SetCameraOrientationByYawPitchRoll(yaw, math_rad(pitch) + self.swayY, self.roll)
end

----------------------------------------------------------------------
-- Settings & diagnostics
----------------------------------------------------------------------
function VM:OnSettingChanged(key)
    if not self.scene then return end
    if key == "vmFov" or key == "mountFov" then
        local db = FPF.db
        call(self.scene.SetCameraFieldOfView, self.scene, math_rad(self.mounted and db.mountFov or db.vmFov))
    elseif key == "mountView" then
        local riding = flag(IsMounted and IsMounted())
        self:SetMountMode(false)
        if riding then self:SetMountMode(true) end
    elseif key == "alpha" then
        self.scene:SetAlpha(FPF.db.alpha)
    elseif key == "hideHelm" or key == "hideShoulders" then
        self:LoadModel()
    elseif key == "viewMode" then
        self.lastSheathed = nil
        self:Refresh()
    elseif key == "backend" then
        self.geomChecked = true
        self:SetBackend(FPF.db.backend == "model" and "model" or "scene", true)
    elseif key == "dynamicLight" then
        self:UpdateLighting(true)
    elseif key == "enabled" or key == "lockCamera" then
        self:Refresh()
    end
    self.curAnim = nil
end

-- If the scene backend never gets real geometry for the character, fall back to the model backend
-- Is there a real model in the scene actor? The client's IsLoaded, or a bounding box, will tell.
function VM:ActorHasModel()
    if call(self.actor.IsLoaded, self.actor) == true then return true end
    self:ComputeHeight()
    return self.hasGeometry
end

-- Scene backend: try each loader for 3 s of visible time; remember the one that works.
-- Only when every loader fails does the addon fall back to the model backend.
function VM:CheckGeometry(now)
    if self.backend ~= "scene" or self.mounted or self.geomChecked then return end
    if not self.geomCheckAt then self.geomCheckAt = now + 3 return end
    if self:ActorHasModel() then
        self.geomChecked = true
        local name = LOADERS[self.loaderIndex or 1].name
        self:LogLoad(name .. ":ok")
        FPF.db.loader = self.loaderIndex or 1
        self:ComputeHeight()
        self.curAnim = nil
        return
    end
    if now < self.geomCheckAt then return end
    self:LogLoad(LOADERS[self.loaderIndex or 1].name .. ":fail")
    local nextIndex = (self.loaderIndex or 1) + 1
    if LOADERS[nextIndex] then
        self.loaderIndex = nextIndex
        self.geomCheckAt = now + 3
        self:LoadModel()
        return
    end
    self.geomChecked = true
    self.loaderIndex, FPF.db.loader = 1, nil
    if FPF.db.backend ~= "scene" then self:SetBackend("model", true) end
end

function VM:LogLoad(entry)
    self.loadLog = self.loadLog or {}
    table.insert(self.loadLog, entry)
    if #self.loadLog > 6 then table.remove(self.loadLog, 1) end
end

function VM:SetOutsideView(on)
    self.outsideView = on and true or false
    if self.scene then
        if self.outsideView then self.scene:Show() end
        self.curAnim = nil
    end
end

function VM:Status()
    return self.loaded and true or false, self.scene and self.scene:IsShown() or false,
        self.backend, self.hasGeometry, self.height, math.deg(self.camPitch or 0)
end

function VM:Debug()
    local p = function(...) FPF:Print(string.format(...)) end
    p("backend=%s loaded=%s geometry=%s height=%.2f base=%.2f zoom=%.2f shown=%s",
        tostring(self.backend), tostring(self.loaded), tostring(self.hasGeometry), self.height or -1,
        self.base or -1, safe(call(GetCameraZoom), -1), tostring(self.scene and self.scene:IsShown()))
    local a = self.actor
    local function box(maxFirst)
        local x0, _, z0, x1, _, z1 = bbox(a, maxFirst)
        if not x0 then return "nil" end
        return ("x %.2f..%.2f z %.2f..%.2f"):format(x0, x1, z0, z1)
    end
    p("isLoaded=%s modelFile=%s heightFrom=%s active=[%s] max=[%s]",
        tostring((call(a.IsLoaded, a))), tostring(call(a.GetModelFileID, a) or call(a.GetModelPath, a)),
        tostring(self.heightSource), box(false), box(true))
    p("loader=%s tries=%s displayID=%s",
        tostring(self.loaderIndex and LOADERS[self.loaderIndex] and LOADERS[self.loaderIndex].name),
        table.concat(self.loadLog or {}, " "), tostring((C_PlayerInfo and call(C_PlayerInfo.GetDisplayID))))
    local sw, sh = call(self.scene.GetWidth, self.scene), call(self.scene.GetHeight, self.scene)
    local cx, cy, cz = call(self.scene.GetCameraPosition, self.scene)
    p("layer=%sx%s alpha=%s strata=%s cam=%s,%s,%s",
        tostring(sw and math.floor(sw)), tostring(sh and math.floor(sh)),
        tostring((call(self.scene.GetEffectiveAlpha, self.scene))), tostring((call(self.scene.GetFrameStrata, self.scene))),
        tostring(cx), tostring(cy), tostring(cz))
    p("melee=%s ranged=%s dual=%s shield=%s sheathed=%s combat=%s auto=%s repeat=%s",
        tostring(self.melee), tostring(self.ranged), tostring(self.dualWield), tostring(self.shield),
        tostring(self:IsSheathed()), tostring(self.inCombat), tostring(self.autoAttack), tostring(self.autoRepeat))
    p("race=%s mountProfile=%s mounted=%s mountOK=%s display=%s mountH=%.2f len=%.2f riderH=%.2f fovCap=%s",
        ns.Profiles.raceKey or "?", ns.Profiles.mountKey or "?", tostring(self.mounted), tostring(self.mountOK),
        tostring(self.mountDisplay), self.mountHeight or -1, self.mountLen or -1, self.riderHeight or -1,
        tostring(FPF.fovCap))
    p("mode=%s camPitch=%.1f camYaw=%.1f lookRatio=%s fov=%.1f",
        tostring(FPF.db.viewMode), math.deg(self.camPitch or 0), math.deg(self.camYaw or 0),
        tostring(FPF.db.lookRatio), math.deg(self:MatchedFov()))
    p("anim=%s oneShot=%s casting=%s channel=%s speed=%.1f",
        tostring(self.curAnim), tostring(self.oneShot), tostring(self.casting), tostring(self.channeling), self.speed or 0)
end
