-- hunter with a bow in the main hand
CONFIG = { class = "HUNTER", race = "Dwarf", sex = 3, mhSub = 2, mhLoc = "INVTYPE_RANGED" }
dofile("wowmock.lua")
local A = loadAddon()
expect(A.ns.FPF.db.eye, 0.740, "dwarf female preset")

STATE.sheath = 3; A.tick(15); expect(A.anim(), 29, "bow ready")
A.ev("START_AUTOREPEAT_SPELL"); A.tick(10); expect(A.anim(), 46, "auto shot")
A.ev("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 75)            -- auto shot event is ignored
T = T + 3; A.tick()
A.ev("UNIT_SPELLCAST_START", "player", "g", 19434); A.tick(); expect(A.anim(), 29, "aimed shot draw")
A.ev("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 19434); A.tick(); expect(A.anim(), 46, "aimed shot release")
