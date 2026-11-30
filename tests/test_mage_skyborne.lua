-- mage with a staff, Skyborne race (race file name unknown in advance: matched by "sky")
CONFIG = { class = "MAGE", race = "SkyborneHorde", sex = 2, mhSub = 10, mhLoc = "INVTYPE_2HWEAPON" }
dofile("wowmock.lua")
local A = loadAddon()
expect(A.ns.FPF.db.eye, 0.800, "skyborne preset")

STATE.sheath = 2; A.tick(15); expect(A.anim(), 28, "staff ready (2HL)")
A.ev("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 122); A.tick(); expect(A.anim(), 53, "instant spell, directed")
STATE.target = false; T = T + 2
A.ev("UNIT_SPELLCAST_START", "player", "g", 1); A.tick(); expect(A.anim(), 52, "cast without target -> omni")
A.ev("UNIT_SPELLCAST_STOP", "player"); T = T + 2
A.ev("UNIT_SPELLCAST_CHANNEL_START", "player"); A.tick(); expect(A.anim(), 125, "channel omni")
