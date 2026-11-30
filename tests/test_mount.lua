FirstPersonForeverDB = { schema = 3, viewMode = "hands" }   -- shooter-style hands mode
CONFIG = { class = "PALADIN", race = "Human", sex = 2, mhSub = 7 }
dofile("wowmock.lua")
local A = loadAddon()
local VM = A.VM

A.tick(); expect(A.anim(), 26, "1H ready before mounting")
local rider = VM.actor

STATE.mounted = true; A.tick()
expect(VM.mounted, true, "mounted")
expect(VM.mountOK, true, "mount resolved from journal")
expect(VM.mountActor.displayID, 5555, "mount model loaded")
expect(VM.mountActor.rider, rider, "rider attached to mount")
expect(VM.mountActor.riderAnim, 91, "rider uses Mount animation")
expect(A.scene.shown, true, "scene visible while riding")
expect(A.ns.Profiles.mountKey, "5555", "mount profile key")

A.tick(); expect(A.animActor(), VM.mountActor, "animations go to the mount")
expect(A.anim(), 0, "mount idle")
STATE.speed = 14; A.tick(5); expect(A.anim(), 5, "mount gallop")

-- camera at the rider's shoulders: saddle 2.4 * 0.68 + rider 2.1 * 0.34
local cz = A.scene.cam[3]
assert(cz > 2.2 and cz < 2.5, "mount camera height " .. cz)

-- per-mount tuning
A.slash("set mountPitch 30")
expect(A.ns.FPF.db.mountProfiles["5555"].mountPitch, 30, "mount tuning saved per mount")

-- dynamic FOV on a galloping mount
A.tick(120)
assert(getFov() > 85, "mount FOV boost, got " .. getFov())

-- dismount: back to the character view
STATE.speed = 0; STATE.mounted = false; A.tick(2)
expect(VM.mounted, false, "dismounted")
expect(VM.mountActor.shown, false, "mount hidden")
expect(A.animActor(), rider, "animations back on the character")

-- mount view disabled: nothing drawn while riding
A.slash("set mountView off"); STATE.mounted = true; A.tick(2)
expect(A.scene.shown, false, "hidden on mount when mountView is off")
