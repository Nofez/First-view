-- settings saved by v1.1 (old eye-level framing) are migrated once to the new framing
FirstPersonForeverDB = { viewMode = "hands", enabled = true, eye = 0.9, fwd = 0.075, pitch = 14, alwaysReady = false,
    raceProfiles = { ["Human:2"] = { eye = 0.95 } }, gameFov = 88 }
CONFIG = { class = "PRIEST", race = "Human", sex = 2, mhSub = 10, mhLoc = "INVTYPE_2HWEAPON" }
dofile("wowmock.lua")
local A = loadAddon()
local db = A.ns.FPF.db
expect(db.schema, 3, "schema bumped")
expect(db.eye, 0.800, "old eye-level value replaced by preset")
expect(db.pitch, 30, "old pitch replaced")
expect(db.alwaysReady, true, "always ready on")
expect(db.gameFov, 88, "unrelated user setting kept")

-- calibration panel: +/- buttons change the active race profile live
A.slash("calib")
local C = A.ns.Calib
expect(C.frame.shown, true, "calibration panel open")
C:Change(1, 1)                          -- camera height +0.01
expect(db.eye, 0.81, "height increased")
expect(db.raceProfiles["Human:2"].eye, 0.81, "saved to race profile")
C:Change(4, 1, true)                   -- pitch +10 (shift-click)
expect(db.pitch, 40, "pitch big step")
for _ = 1, 100 do C:Change(4, 1) end
expect(db.pitch, 60, "pitch clamped")

-- outside view shows the layer even when the game camera is zoomed out
STATE.zoom = 10
C.outside:SetChecked(true)
A.VM:SetOutsideView(true); A.tick()
expect(A.scene.shown, true, "outside view visible while zoomed out")
local cam = A.scene.cam
assert(cam[1] > 1, "outside camera in front of the character, x=" .. cam[1])
A.VM:SetOutsideView(false); A.tick()
expect(A.scene.shown, false, "hidden again in third person")

-- errors are reported in chat instead of failing silently
A.ns.ReportError("Test", "boom")
assert(CHAT[#CHAT]:find("boom"), "error printed")
