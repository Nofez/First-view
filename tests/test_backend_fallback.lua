FirstPersonForeverDB = { schema = 3, viewMode = "hands" }   -- shooter-style hands mode
-- neither loader puts the character into the ModelScene -> automatic switch to DressUpModel
CONFIG = { class = "DRUID", race = "NightElf", sex = 3, mhSub = 10, mhLoc = "INVTYPE_2HWEAPON", noGeometry = true, noDisplay = true }
dofile("wowmock.lua")
local A = loadAddon()
local VM = A.VM
expect(VM.backend, "scene", "starts on the scene renderer")
A.tick(10)
expect(VM.backend, "scene", "still waiting")
A.tick(500)                                   -- both loaders tried, 3 s each
expect(VM.backend, "model", "fell back to the model renderer")
assert(CHAT[#CHAT]:find("DressUpModel"), "fallback announced")
local model = FirstPersonForeverModel
expect(model.kind, "DressUpModel", "model frame created")
expect(model.unit, "player", "player model loaded")
expect(FirstPersonForeverScene.shown, false, "scene layer hidden")
A.tick(2)
expect(model.shown, true, "model layer shown")
assert(model.customCam and model.customCam >= 1, "custom camera enabled")
-- camera looks forward and down from the shoulders: target is ahead (+x) and lower (z)
local p, t = model.cam, model.camTarget
assert(t[1] > p[1] and t[3] < p[3], "camera looks forward-down")
expect(VM.height, 2.4, "night elf height from the race table")
expect(model.anim, 28, "staff ready stance on the model renderer")

-- manual switch back and forth
A.slash("backend scene"); expect(VM.backend, "scene", "manual scene")
A.slash("backend"); expect(VM.backend, "model", "toggle back to model")
-- no mount view on the model renderer: hidden while riding
STATE.mounted = true; A.tick(3)
expect(model.shown, false, "model renderer hides on mounts")
