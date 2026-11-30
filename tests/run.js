// Runs every tests/test_*.lua in a fresh Lua VM (fengari) with the mocked WoW API.
const { lua, lauxlib, lualib, to_luastring } = require('fengari');
const fs = require('fs');
const path = require('path');
process.chdir(__dirname);
let failed = 0;
for (const f of fs.readdirSync('.').filter(n => /^test_.*\.lua$/.test(n)).sort()) {
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  const status = lauxlib.luaL_loadfile(L, to_luastring(f));
  if (status !== 0 || lua.lua_pcall(L, 0, 0, 0) !== 0) {
    failed++;
    console.log(`FAIL ${f}: ${lua.lua_tojsstring(L, -1)}`);
  } else {
    console.log(`PASS ${f}`);
  }
}
process.exit(failed ? 1 : 0);
