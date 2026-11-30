-- the bounding box can come back as six numbers or as vector objects: both must count as geometry
for _, mode in ipairs({ "bboxNumbers", "bboxVectors" }) do
    CONFIG = { class = "HUNTER", race = "NightElf", sex = 3, mhSub = 15, [mode] = true }
    dofile("wowmock.lua")
    local A = loadAddon()
    A.tick(400)                                  -- well past the 5 s geometry check
    expect(A.VM.backend, "scene", mode .. ": stays on the scene renderer")
    expect(A.VM.hasGeometry, true, mode .. ": geometry read")
    expect(A.VM.height, 2.1, mode .. ": height from the box")
end

-- settings from 1.3.0 that ended on the model renderer and flipped are reset once
FirstPersonForeverDB = { schema = 2, enabled = true, backend = "model", flip = true, eye = 0.82 }
CONFIG = { class = "HUNTER", race = "NightElf", sex = 3, mhSub = 15 }
dofile("wowmock.lua")
local A = loadAddon()
expect(A.ns.FPF.db.backend, "auto", "backend back to auto")
expect(A.ns.FPF.db.flip, false, "flip off")
expect(A.ns.FPF.db.eye, 0.82, "race tuning kept")
expect(A.VM.backend, "scene", "scene renderer")
