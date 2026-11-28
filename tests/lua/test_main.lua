-- Run by tests/test_mod_main.py with texlua: the real main.lua with stand-ins for the UE4SS functions.
-- arg[1] = scripts folder, arg[2] = a temporary bridge folder (ends with a path separator).
local scripts, root = arg[1], arg[2]
package.path = scripts .. "/?.lua;" .. package.path
local loop
LoopAsync = function(ms, fn) loop = fn end
ExecuteInGameThread = function(fn) fn() end
local applied_effects = {}
package.loaded["hooks"] = { register = function() end, kill_player = function() end,
  apply_effect = function(item, AP) table.insert(AP.pending_effects, item.name) end }

local function new_main()
  local src = io.open(scripts .. "/main.lua"):read("*a")
  src = src:gsub('AP%.root = local_appdata%(%) %.%. "\\\\Crash4AP\\\\"', 'AP.root = "' .. root .. '"', 1)
           :gsub('"\\\\"', '"/"') .. "\nreturn AP"
  return assert(load(src, "main"))()
end
local function write(path, text) local f = assert(io.open(path, "w")); f:write(text); f:close() end
local function read(path) local f = io.open(path); if not f then return "" end; local t = f:read("*a"); f:close(); return t end
local function count(text, pat) local n = 0; for _ in text:gmatch(pat) do n = n + 1 end; return n end
local fails = 0
local function check(cond, msg) print((cond and "ok  : " or "FAIL: ") .. msg); if not cond then fails = fails + 1 end end

local dir = root .. "seed_1/"
os.execute('mkdir "' .. dir .. '" 2>nul || mkdir -p "' .. dir .. '"')
write(root .. "active.txt", "seed_1\n")
write(dir .. "slot_data.lua", "return { death_link = true }\n")
write(dir .. "inbox.txt", "SEED seed 1\nSESSION 5\nMISSING 4941100\nMISSING 4941101\nMISSING 4941143\n" ..
  "ITEM 0 4940200\nITEM 1 4940301\n")  -- an Extra Life and a Nitro Trap

local AP = new_main()
loop()
check(#AP.pending_effects == 2, "received filler / trap effects wait in AP.pending_effects")
check(read(dir .. "lua_state.txt"):find("EFFECT 4940200") and read(dir .. "lua_state.txt"):find("EFFECT 4940301"),
  "...and are kept in lua_state.txt")

-- the save re-sync has not run yet for session 5. The save scan finds a clear in the SAVE (maybe another seed's or
-- normal play's progress, which the re-sync is about to take out): it must be neither held nor sent.
AP.check_clear("Rude Awakening", false, true)
check(not AP.held[4941100] and read(dir .. "outbox.txt") == "",
  "a clear read from the save during the pending re-sync is not held (old saves send nothing into a new seed)")
-- a check made by PLAYING now is held, not dropped
AP.check_clear("Rude Awakening", false)
check(read(dir .. "outbox.txt") == "", "a check during the pending re-sync is not written yet")
check(read(dir .. "lua_state.txt"):find("HELD 4941100") ~= nil, "...it is held (kept in lua_state.txt)")

-- game restart before the re-sync: the held check and the effects are still there
AP = new_main()
loop()
check(AP.held[4941100] and #AP.pending_effects == 2, "after a game restart the held check and the effects are back")

-- the re-sync finishes: the held check is written once
AP.synced_session = AP.server.session
loop()
check(count(read(dir .. "outbox.txt"), "LOC 4941100") == 1, "after the re-sync the held check is written once")
loop()
check(count(read(dir .. "outbox.txt"), "LOC 4941100") == 1, "...and not again")
check(not read(dir .. "lua_state.txt"):find("HELD"), "...and is no longer held")

-- GOAL only once
AP.goal(); AP.goal(); AP.goal()
check(count(read(dir .. "outbox.txt"), "GOAL") == 1, "GOAL is written once")
AP = new_main()
loop()
AP.goal()
check(count(read(dir .. "outbox.txt"), "GOAL") == 1, "...also after a game restart")

-- a failed write is retried, not lost
AP.synced_session = AP.server.session
local real_dir = AP.dir
AP.dir = root .. "missing_folder/"   -- writing the outbox fails here
AP.check_gem("Rude Awakening", "40% Fruit", false)
check(AP.held[4941101] and not AP.sent[4941101], "a check whose write failed is held, not marked sent")
AP.dir = real_dir
AP.flush_held()
check(count(read(dir .. "outbox.txt"), "LOC 4941101") == 1 and AP.sent[4941101], "...and written on the next try")

-- a check that is not in this seed is never held forever
AP.check_clear("A Real Grind", false)
check(not next(AP.held), "a location that is not in this seed is not held")

-- active.txt must be a plain folder name
write(root .. "active.txt", "..\\..\\Windows\n")
local before = AP.dir
loop()
check(AP.dir == before, "active.txt holding a path is ignored")

-- the save re-sync treats a held check as done (it must not take a level just finished out of the save)
FindFirstOf = function() return nil end
local Sync = require("sync")
AP.server.checked, AP.server.missing = {}, { [4941143] = true }
AP.server.missing[4941100] = true
AP.held[4941100] = true
check(Sync.wanted(AP)[4941100] == true, "a held level clear counts as done for the save re-sync")

os.exit(fails == 0 and 0 or 1)
