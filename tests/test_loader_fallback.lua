-- SetModelByUnit gives no model in the scene, the display-ID loader does: stay on the scene renderer
CONFIG = { class = "HUNTER", race = "NightElf", sex = 3, mhSub = 15, noGeometry = true }
dofile("wowmock.lua")
local A = loadAddon()
local VM = A.VM
A.tick(500)
expect(VM.backend, "scene", "still on the scene renderer")
expect(VM.loaderIndex, 2, "display loader in use")
expect(A.ns.FPF.db.loader, 2, "working loader remembered")
expect(VM.actor.displayID, 4321, "player display ID loaded")
expect(VM.loadLog[1], "unit:fail", "unit loader logged as failed")
expect(VM.loadLog[2], "display:ok", "display loader logged as ok")
A.slash("debug")
local found = false
for _, m in ipairs(CHAT) do if m:find("tries=unit:fail display:ok", 1, true) then found = true end end
assert(found, "debug shows the loader results")

-- next session starts with the remembered loader right away
local saved = A.ns.FPF.db
FirstPersonForeverDB = saved
dofile("wowmock.lua")
local B = loadAddon()
B.tick(10)
expect(B.VM.loaderIndex, 2, "starts with the display loader")
expect(B.VM.actor.displayID, 4321, "display model loaded immediately")
