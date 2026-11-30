FirstPersonForeverDB = { schema = 3, viewMode = "hands" }   -- shooter-style hands mode
CONFIG = { class = "WARRIOR", race = "Orc", sex = 2, mhSub = 8, mhLoc = "INVTYPE_2HWEAPON" }
dofile("wowmock.lua")
local A = loadAddon()
local tick, ev = A.tick, A.ev

expect(SETTINGS_REGISTERED, 26, "settings registered")
expect(A.ns.Profiles.raceKey, "Orc:2", "race profile key")
expect(A.ns.FPF.db.fwd, 0.040, "orc male preset fwd")
expect(A.ns.FPF.db.eye, 0.740, "orc male preset camera height")

-- always-ready (default): weapon in hand and ready stance even with the weapon sheathed in game
tick(); expect(A.anim(), 27, "ready stance by default")
A.slash("set alwaysReady off"); tick(15); expect(A.anim(), 0, "idle with sheathed weapon")
STATE.speed = 7; tick(5); expect(A.anim(), 5, "running")
STATE.speed = 0; STATE.sheath = 2; tick(15); expect(A.anim(), 27, "2H ready stance")

ev("PLAYER_REGEN_DISABLED"); ev("PLAYER_ENTER_COMBAT"); tick(10)
expect(A.anim(), 18, "2H auto-attack swing")
T = T + 1.5; tick(); expect(A.anim(), 27, "back to ready after swing")

ev("UNIT_SPELLCAST_SUCCEEDED", "player", "g", "SECRET"); tick()
expect(A.anim(), 58, "instant ability (secret spell id) -> Special2H")

JumpOrAscendStart(); tick(); expect(A.anim(), 37, "jump start")
STATE.falling = true; T = T + 0.5; tick(); expect(A.anim(), 38, "in the air")
STATE.falling = false; tick(); expect(A.anim(), 39, "landing")

-- tuning is saved per race
A.slash("set fwd 0.2")
expect(A.ns.FPF.db.raceProfiles["Orc:2"].fwd, 0.2, "race tuning saved")
A.slash("preset")
expect(A.ns.FPF.db.fwd, 0.040, "race preset restored")

-- dynamic FOV: running widens the game FOV
STATE.speed = 7; tick(120)
assert(getFov() > 85 and getFov() <= 90, "run FOV boost, got " .. tostring(getFov()))
STATE.speed = 0; tick(120)
expect(getFov(), 85, "FOV back to base")

-- FOV above the client cap is clamped and reported
A.slash("set gameFov 110"); tick(2)
expect(getFov(), 90, "client caps FOV")
expect(A.ns.FPF.fovCap, 90, "cap detected")

A.slash("anim 69"); tick(); expect(A.anim(), 69, "animation test")
A.slash("anim"); A.slash("debug")
STATE.zoom = 10; tick(); expect(A.scene.shown, false, "hidden in third person")
A.slash("off"); A.slash("reset")
