-- Forever's max bounding box for a player is ~10 yards tall: the camera must not use it
CONFIG = { class = "HUNTER", race = "NightElf", sex = 3, mhSub = 15, hugeMaxBox = true }
dofile("wowmock.lua")
local A = loadAddon()
A.tick(300)
expect(A.VM.height, 2.1, "height from the active box, not the max box")
expect(A.VM.heightSource, "box", "active box used")
assert(A.scene.cam[3] < 2.2, "camera at eye level, z=" .. A.scene.cam[3])

-- if even the active box is absurd, the race height is used
CONFIG = { class = "HUNTER", race = "NightElf", sex = 3, mhSub = 15, hugeMaxBox = true, badActiveBox = true }
dofile("wowmock.lua")
local B = loadAddon()
B.tick(300)
expect(B.VM.height, 2.4, "night elf race height")
expect(B.VM.heightSource, "race", "race height used")
expect(B.VM.base, 0, "standing on the origin")
expect(B.VM.backend, "scene", "a box exists, so the scene renderer stays")
assert(math.abs(B.scene.cam[3] - 2.4 * 0.94) < 0.01, "eye height from race, z=" .. B.scene.cam[3])
