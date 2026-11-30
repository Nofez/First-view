-- body mode (default): camera at the eyes following the game camera, the whole body visible
CONFIG = { class = "HUNTER", race = "NightElf", sex = 3, mhSub = 15 }
dofile("wowmock.lua")
local A = loadAddon()
local VM, db, scene = A.VM, A.ns.FPF.db, A.scene
expect(db.viewMode, "body", "body mode by default")
expect(db.headEye, 0.940, "night elf female eye height preset")

-- game-accurate stance: sheathed out of combat
A.tick(); expect(A.anim(), 0, "standing, weapon sheathed")
A.ev("PLAYER_REGEN_DISABLED"); A.tick(15); expect(A.anim(), 26, "combat stance in combat")
A.ev("PLAYER_REGEN_ENABLED"); A.tick(15)

-- camera sits at the eyes, just in front of the face
local cam = scene.cam
assert(math.abs(cam[3] - 2.1 * 0.94) < 0.01, "eye height " .. cam[3])
assert(cam[1] > 0.09 and cam[1] < 0.12, "in front of the face " .. cam[1])
expect(scene.orient[2], 0, "looking level at start")

-- FOV matched to the game: 85° horizontal on 16:9 -> ~54.5° vertical
local vfov = math.deg(scene.fov)
assert(math.abs(vfov - 54.5) < 0.5, "matched vertical FOV " .. vfov)

-- learn the mouse ratio from turning, then look down with the mouse
STATE.mouselook = true
STATE.facing = 1.0; A.tick()
for i = 1, 30 do STATE.dx = 10; STATE.facing = STATE.facing - 0.05; A.tick() end  -- 0.005 rad per unit
STATE.dx = 0
assert(math.abs(db.lookRatio - 0.005) < 0.0005, "learned ratio " .. tostring(db.lookRatio))
STATE.dy = -20; A.tick(10); STATE.dy = 0; A.tick()                       -- mouse down 200 units
-- 200 * 0.005 * (90/180) = 0.5 rad down
assert(math.abs(scene.orient[2] - 0.5) < 0.03, "looking down " .. scene.orient[2])

-- the pitch clamps at the game's limit, which re-synchronises it
STATE.dy = -500; A.tick(10); STATE.dy = 0; A.tick()
assert(math.abs(scene.orient[2] - math.rad(88)) < 0.001, "clamped at 88°")
STATE.mouselook = false

-- free look with the left button turns the camera, not the body; moving swings it back
STATE.leftDown = true; STATE.dx = 20; A.tick(5); STATE.dx = 0; STATE.leftDown = false; A.tick()
assert(scene.orient[1] < -0.3, "camera turned right " .. scene.orient[1])
STATE.speed = 7; A.tick(120); STATE.speed = 0
assert(math.abs(scene.orient[1]) < 0.01, "camera back behind after moving")

-- level sync and switching to hands mode
A.slash("level"); A.tick(); expect(scene.orient[2], 0, "levelled")
A.slash("mode hands"); A.tick(15)
expect(db.viewMode, "hands", "hands mode")
expect(A.anim(), 26, "hands mode keeps the weapon ready")
A.slash("mode"); expect(db.viewMode, "body", "toggled back")
