-- Run by tests/test_mod_main.py with texlua: the real main.lua with stand-ins for the UE4SS functions.
-- arg[1] = scripts folder, arg[2] = a temporary bridge folder (ends with a path separator).
local scripts, root = arg[1], arg[2]:gsub("\\", "/") -- (Windows takes / in a path too, and it needs no care inside Lua text)
package.path = scripts .. "/?.lua;" .. package.path
local loop
LoopAsync = function(ms, fn) loop = fn end
ExecuteInGameThread = function(fn) fn() end
local applied_effects = {}
local kills = 0 -- received DeathLinks that made Crash die (Hooks.kill_player)
package.loaded["hooks"] = { register = function() end, kill_player = function() kills = kills + 1 end,
  apply_effect = function(item, AP) table.insert(AP.pending_effects, item.name) end }

local registered = function() end
package.loaded["hooks"].register = function(...) registered(...) end
local function new_main()
  local src = io.open(scripts .. "/main.lua"):read("*a")
  src = src:gsub('AP%.root = local_appdata%(%) %.%. "\\\\Crash4AP\\\\"', 'AP.root = "' .. root .. '"', 1)
           :gsub('"\\\\"', '"/"') .. "\nreturn AP"
  return assert(load(src, "main"))()
end
local function write(path, text) local f = assert(io.open(path, "w")); f:write(text); f:close() end
local function read(path) local f = io.open(path); if not f then return "" end; local t = f:read("*a"); f:close(); return t end
local function count(text, pat) local n = 0; for _ in text:gmatch(pat) do n = n + 1 end; return n end
-- make a folder (never with "2>nul": on Linux that writes a real file named nul, which Windows cannot check out)
local function make_dir(path)
  if package.config:sub(1, 1) == "\\" then
    os.execute('mkdir "' .. path:gsub("/$", ""):gsub("/", "\\") .. '"')
  else
    os.execute('mkdir -p "' .. path .. '"')
  end
end
local fails = 0
local function check(cond, msg) print((cond and "ok  : " or "FAIL: ") .. msg); if not cond then fails = fails + 1 end end

local dir = root .. "seed_1/"
make_dir(dir)
write(root .. "active.txt", "seed_1\n")
write(dir .. "slot_data.lua", "return { death_link = true }\n")
write(dir .. "inbox.txt", "SEED seed 1\nSESSION 5\nMISSING 4941100\nMISSING 4941101\nMISSING 4941143\n" ..
  "ITEM 0 4940200\nITEM 1 4940302\n")  -- an Extra Life and a Lose Aku Aku Trap

local AP = new_main()
loop()
check(#AP.pending_effects == 2, "received filler / trap effects wait in AP.pending_effects")
check(read(dir .. "lua_state.txt"):find("EFFECT 4940200") and read(dir .. "lua_state.txt"):find("EFFECT 4940302"),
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

-- progressive passes and keys are counted; gems are split into normal / N. Verted / any;
-- the log names items like the generator does
do
  local D = require("generated_data")
  local owned = { pass = {}, mask = {}, character = {}, collect = {}, progpass = 0, bosskeys = 0, counts = {} }
  for _, code in ipairs({ 4940070, 4940070, 4940071, 4950106, 4950117, 4950141, 4950140, 4950430 }) do
    AP.own_item(owned, code)
  end
  local c = owned.counts
  check(owned.progpass == 2 and owned.bosskeys == 1, "2 Progressive Dimension Passes and 1 key are counted")
  check(c.gems == 1 and c.nvgems == 1 and c.anygems == 2, "a gem and an N. Verted gem: gems 1, nvgems 1, anygems 2")
  check(c.relics == 2 and c.gold == 1 and c.sapphire == 1 and c.relics_gold == 1 and c.tapes == 1,
    "a Gold and a Sapphire relic: relics 2, gold 1, sapphire 1 (old names too), a tape")
  check(AP.item_label(D.items[4950106]) == "Gem (Rude Awakening - Hidden)"
    and AP.item_label(D.items[4950117]) == "N. Verted Gem (Rude Awakening - Hidden)"
    and AP.item_label(D.items[4950131]) == "N. Sane Relic (Rude Awakening)"
    and AP.item_label(D.items[4950141]) == "Gold Relic (Rude Awakening)"
    and AP.item_label(D.items[4940061]) == "N. Brio's Potion",
    "item names in the log match the generator's: " .. AP.item_label(D.items[4950106]))
end
-- the Triple Spin and N. Verted Pass items are remembered as flags
check(AP.received.triplespin ~= true and AP.received.nvunlock ~= true, "no Triple Spin / N. Verted Pass at the start")
do
  local dirB = root .. "seed_items/"
  make_dir(dirB)
  write(root .. "active.txt", "seed_items\n")
  write(dirB .. "slot_data.lua", "return { include_nverted = true }\n")
  -- (a second Triple Spin / N. Verted Pass, e.g. sent twice, must not stop every item after it)
  write(dirB .. "inbox.txt", "SEED seed items\nSESSION 1\nITEM 0 4940060\nITEM 1 4940061\nITEM 2 4940060\n" ..
    "ITEM 3 4940061\nITEM 4 4940200\n")
  local apB = new_main()
  loop()
  check(apB.received.triplespin == true and apB.received.nvunlock == true,
    "the Triple Spin and N. Verted Pass items are remembered once received")
  check(#(apB.pending_effects or {}) == 1 and apB.pending_effects[1] == "Extra Life",
    "...they are not effects, and a second copy of each does not stop the items after it (the Extra Life)")
  write(root .. "active.txt", "seed_1\n")
  AP = new_main()
  loop()
end

-- the save scan finds the final boss beaten (an old save) while the re-sync is pending:
-- no GOAL (the server could never take it back)
AP.goal(true)
check(count(read(dir .. "outbox.txt"), "GOAL") == 0 and not AP.goal_sent,
  "GOAL from the save waits while the re-sync is pending (an old save never finishes a new seed)")

-- the re-sync finishes: the held check is written once
AP.synced_session = AP.server.session
loop()
check(count(read(dir .. "outbox.txt"), "LOC 4941100") == 1, "after the re-sync the held check is written once")
loop()
check(count(read(dir .. "outbox.txt"), "LOC 4941100") == 1, "...and not again")
check(not read(dir .. "lua_state.txt"):find("HELD"), "...and is no longer held")

-- GOAL only once (from the save too, now that the re-sync is done)
AP.goal(true); AP.goal(true); AP.goal()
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

-- A level still locked in the seed (#20: started some other way than from the map): its checks are kept, not sent,
-- and go out by themselves once it is open.
local o_missing = AP.server.missing
AP.server.missing = { [4945300] = true, [4941000] = true, [4941101] = true, [4941103] = true }
local open_levels, said = { ["1-1"] = true }, {}
AP.level_locked = function(key) return not open_levels[key] end
AP.say_locked = function(name) said[#said + 1] = name end
AP.goal_sent = false
local goals = count(read(dir .. "outbox.txt"), "GOAL")
AP.check_clear("The Past Unmasked", false)
AP.check_clear("The Past Unmasked", false, true) -- (the save scan finds it too)
AP.goal(true)
check(count(read(dir .. "outbox.txt"), "LOC 4945300") == 0 and AP.held[4945300] and not AP.sent[4945300],
  "a locked level's check is kept, not sent")
check(count(read(dir .. "outbox.txt"), "GOAL") == goals and not AP.goal_sent,
  "...the final boss beaten without enough keys: no GOAL")
check(#said == 1 and said[1] == "The Past Unmasked", "...the player is told once")
check(read(dir .. "lua_state.txt"):find("HELD 4945300") ~= nil, "...it is kept over a game restart")
AP.check_gem("Rude Awakening", "80% Fruit", false)
check(count(read(dir .. "outbox.txt"), "LOC 4941103") == 1, "...an open level's check goes out as usual")
AP.flush_held(); AP.goal(true)
check(count(read(dir .. "outbox.txt"), "LOC 4945300") == 0 and not AP.goal_sent, "...still locked: still kept")
open_levels["10-BOSS"] = true
AP.flush_held(); AP.goal(true); AP.goal(true)
check(count(read(dir .. "outbox.txt"), "LOC 4945300") == 1 and not AP.held[4945300] and
  count(read(dir .. "outbox.txt"), "GOAL") == goals + 1, "...the last key arrives: the check and GOAL go out, once")
AP.level_locked = function() error("locks not ready") end
AP.sent[4941103] = nil
AP.check_gem("Rude Awakening", "80% Fruit", false)
check(count(read(dir .. "outbox.txt"), "LOC 4941103") == 2, "...the lock rules cannot answer: sent as before, never lost")
AP.level_locked, AP.say_locked, AP.server.missing = nil, nil, o_missing

-- a write that FAILS after the file opened (full disk) is not taken as done
do
  local real_open = io.open
  io.open = function(path, mode)
    if path:find("outbox.txt", 1, true) and mode == "a" then
      return { write = function() return nil, "disk full" end, close = function() return true end }
    end
    return real_open(path, mode)
  end
  AP.server.missing[4941102] = true -- (60% Fruit of Rude Awakening: a location of this seed for this test)
  AP.check_gem("Rude Awakening", "60% Fruit", false)
  AP.goal_sent = false
  AP.goal()
  AP.died()
  io.open = real_open
  check(AP.held[4941102] and not AP.sent[4941102], "a check whose write broke off is held, not marked sent")
  check(not AP.goal_sent, "...GOAL too (tried again by the next scan)")
  check(AP.deaths_pending == 1 and read(dir .. "lua_state.txt"):find("DEATHS_PENDING 1"),
    "...and a death is kept (DEATHS_PENDING in lua_state.txt), not lost")
  local deaths_before = count(read(dir .. "outbox.txt"), "DEATH")
  AP.flush_deaths()
  check(count(read(dir .. "outbox.txt"), "DEATH") == deaths_before + 1 and AP.deaths_pending == 0
    and not read(dir .. "lua_state.txt"):find("DEATHS_PENDING"), "the waiting death is written on the next try")
  AP.goal_sent = true
end
-- a line that broke off half-way: the next line still starts on a line of its own
do
  local f = io.open(dir .. "outbox.txt", "a"); f:write("LO"); f:close()
  AP.flush_held()
  local text = read(dir .. "outbox.txt")
  check(text:find("\nLO\nLOC 4941102\n", 1, true) ~= nil, "after a broken-off line the next one starts on a new line")
end
-- lua_state.txt is written whole (END at the end); a cut-short one falls back to the backup
do
  local st = read(dir .. "lua_state.txt")
  check(st:sub(-4) == "END\n" and read(dir .. "lua_state.txt.bak"):sub(-4) == "END\n",
    "lua_state.txt ends with END, and the one before is kept as lua_state.txt.bak")
  write(dir .. "lua_state.txt.bak", st)
  write(dir .. "lua_state.txt", "APPLIED 0\nDEA")  -- cut short (a crash in the middle of writing, before the fix)
  local sent_before = 0
  for _ in pairs(AP.sent) do sent_before = sent_before + 1 end
  AP = new_main()
  loop() -- (the state is read when the seed folder is picked)
  local n = 0
  for _ in pairs(AP.sent) do n = n + 1 end
  check(n == sent_before and AP.goal_sent, "a cut-short lua_state.txt: the backup is loaded (nothing re-sent)")
end
-- a whole-file write that fails keeps the old file
do
  local SF = require("safefile")
  write(root .. "keep.txt", "old\n")
  local real_open = io.open
  io.open = function(path, mode)
    if path:find("keep.txt.tmp", 1, true) then
      return { write = function() return nil, "disk full" end, close = function() return true end }
    end
    return real_open(path, mode)
  end
  local ok = SF.write_whole(root .. "keep.txt", "new\n", false)
  io.open = real_open
  check(not ok and read(root .. "keep.txt") == "old\n", "a whole-file write that fails leaves the old file as it was")
  check(SF.write_whole(root .. "keep.txt", "new\n", false) and read(root .. "keep.txt") == "new\n"
    and read(root .. "keep.txt.old") == "" and read(root .. "keep.txt.tmp") == "", "...and when it works, the new one is in place, nothing left over")
end

-- the "don't send back the death we caused" is a window of a few seconds
do
  AP.suppress_next_death(1000)
  check(AP.death_is_ours(1002), "a death 2 s after our DeathLink kill: ours, not sent back")
  check(not AP.death_is_ours(1003), "...the window is used up by it: the next death is sent")
  AP.suppress_next_death(1000)
  check(not AP.death_is_ours(1000 + AP.SUPPRESS_DEATH_S + 1), "a death after the window: sent (the kill never happened)")
  AP.suppress_next_death(1000)
  AP.suppress_expire(1000 + AP.SUPPRESS_DEATH_S + 1)
  check(AP.suppress_death_until == nil, "a window that passed without a death is closed by the 2 s loop")
end

-- a check that is not in this seed is never held forever
AP.check_clear("A Real Grind", false)
check(not next(AP.held), "a location that is not in this seed is not held")

-- active.txt must be a plain folder name
write(root .. "active.txt", "..\\..\\Windows\n")
local before = AP.dir
loop()
check(AP.dir == before, "active.txt holding a path is ignored")

-- 20 checks held during the re-sync are written in one tick with ONE save of
-- lua_state.txt (it was a whole-file rewrite per check, in one game frame), and all 20 are in it as SENT
do
  local SF = require("safefile")
  local real_write, saves = SF.write_whole, 0
  SF.write_whole = function(path, ...)
    if path:find("lua_state.txt", 1, true) then saves = saves + 1 end
    return real_write(path, ...)
  end
  local ids = {}
  for i = 0, 19 do
    local id = 4942000 + i
    ids[#ids + 1] = id
    AP.server.missing[id] = true
    AP.held[id] = true
  end
  AP.synced_session = AP.server.session
  loop()
  SF.write_whole = real_write
  local state = read(dir .. "lua_state.txt")
  local all = true
  for _, id in ipairs(ids) do if not (AP.sent[id] and state:find("SENT " .. id, 1, true)) then all = false end end
  check(saves == 1 and all, "20 held checks sent in one tick: lua_state.txt saved once (" .. saves .. "), all 20 SENT")
end

-- the save re-sync treats a held check as done (it must not take a level just finished out of the save)
FindFirstOf = function() return nil end
local Sync = require("sync")
AP.server.checked, AP.server.missing = {}, { [4941143] = true }
AP.server.missing[4941100] = true
AP.held[4941100] = true
check(Sync.wanted(AP)[4941100] == true, "a held level clear counts as done for the save re-sync")

-- kinds.lua builds its tables from generated_data.lua (not typed in by hand).
-- These are the old hand-written tables: the built ones must match them exactly, in the same order.
local Kinds = require("kinds")
local old_kinds = {
  { "clear", 0 }, { "nvclear", 11 },
  { "g1", 1 }, { "g2", 2 }, { "g3", 3 }, { "g4", 4 }, { "g5", 5 }, { "g6", 6 },
  { "n1", 12 }, { "n2", 13 }, { "n3", 14 }, { "n4", 15 }, { "n5", 16 }, { "n6", 17 },
  { "tape", 30 }, { "nsane", 31 }, { "r1", 40 }, { "r2", 41 }, { "r3", 42 }, { "r4", 43 },
}
local same = #Kinds.check_kinds == #old_kinds
for i, ck in ipairs(old_kinds) do
  local got = Kinds.check_kinds[i]
  same = same and got ~= nil and got[1] == ck[1] and got[2] == ck[2]
end
check(same, "check kinds built from generated_data match the old hand-written list (20, same order)")
local old_flags = {
  { "bHasWumpaLowPctGem", "40% Fruit", false }, { "bHasWumpaMediumPctGem", "60% Fruit", false },
  { "bHasWumpaHighPctGem", "80% Fruit", false }, { "bHasCratesGem", "All Crates", false },
  { "bHasLowDeathsGem", "Deaths 3 or Fewer", false }, { "bHasHiddenGem", "Hidden Gem", false },
  { "bHasBZWumpaLowPctGem", "40% Fruit", true }, { "bHasBZWumpaMediumPctGem", "60% Fruit", true },
  { "bHasBZWumpaHighPctGem", "80% Fruit", true }, { "bHasBZCratesGem", "All Crates", true },
  { "bHasBZLowDeathsGem", "Deaths 3 or Fewer", true }, { "bHasBZHiddenGem", "Hidden Gem", true },
}
same = #Kinds.save_gem_flags == #old_flags
for i, f in ipairs(old_flags) do
  local got = Kinds.save_gem_flags[i]
  same = same and got ~= nil and got[1] == f[1] and got[2] == f[2] and got[3] == f[3]
end
check(same, "save gem fields built from generated_data match the old hand-written list (12, same order)")
check(Kinds.by_key.tape[2] == 30 and Kinds.by_key.r4[2] == 43 and Kinds.relic(2) == 41 and Kinds.nv_gem(6) == 17,
  "named kind lookups: tape 30, Developer relic 43, Gold relic 41, N. Verted Hidden Gem 17")

-- a new seed folder whose inbox has not been read yet counts as "re-sync pending".
-- Otherwise checks from the save would be sent with no server list to filter them.
do
  local dir2 = root .. "seed_2/"
  make_dir(dir2)
  write(dir2 .. "slot_data.lua", "return { death_link = false }\n")
  write(root .. "active.txt", "seed_2\n")
  local AP2 = new_main()
  loop()
  check(AP2.slot ~= nil and AP2.server == nil and AP2.sync_pending(),
    "seed settings read, inbox not yet: the re-sync counts as pending")
  AP2.check_clear("Rude Awakening", false, true)
  AP2.goal(true)
  check(read(dir2 .. "outbox.txt") == "" and not AP2.held[4941100] and not AP2.goal_sent,
    "...a clear or GOAL read from the save sends nothing")
  AP2.check_clear("Rude Awakening", false)
  check(read(dir2 .. "outbox.txt") == "" and AP2.held[4941100], "...a clear made by playing is held, not lost")
  -- switching seeds forgets the old seed's server list (it must not filter the new seed's checks)
  write(dir2 .. "inbox.txt", "SEED s2 1\nSESSION 9\nMISSING 4941100\n")
  loop()
  check(AP2.server ~= nil and AP2.server.session == "9", "the new seed's inbox is read")
  local dir3 = root .. "seed_3/"
  make_dir(dir3)
  write(dir3 .. "slot_data.lua", "return { death_link = false }\n")
  write(root .. "active.txt", "seed_3\n")
  loop()
  check(AP2.server == nil and AP2.sync_pending(), "a seed switch forgets the old server list: pending again")
  -- with no seed folder at all nothing is pending (and nothing is ever written)
  local AP3 = new_main()
  write(root .. "active.txt", "")
  check(AP3.dir == nil and not AP3.sync_pending(), "no seed folder: nothing pending")
  write(root .. "active.txt", "seed_1\n")
end

-- received DeathLinks that arrive together are ONE death
do
  local dir4 = root .. "seed_4/"
  make_dir(dir4)
  write(dir4 .. "slot_data.lua", "return { death_link = true }\n")
  write(dir4 .. "inbox.txt", "SEED s4 1\nSESSION 1\nDEATHS 2\n")
  write(root .. "active.txt", "seed_4\n")
  local AP4 = new_main()
  loop()
  local before = kills
  write(dir4 .. "inbox.txt", "SEED s4 1\nSESSION 1\nDEATHS 5\n")
  loop()
  check(kills == before + 1 and AP4.deaths_applied == 5,
    "DeathLink: the count jumps from 2 to 5 (three deaths together): Crash dies once")
  write(dir4 .. "inbox.txt", "SEED s4 1\nSESSION 1\nDEATHS 5 \nSESSION 1\n")
  loop()
  check(kills == before + 1, "...and the same count again kills nobody")
  write(root .. "active.txt", "seed_1\n")
end

-- the save overlap detector is gone; a save is plain and complete
do
  local AP5 = new_main()
  loop()
  local lines, o_print = {}, print
  print = function(m) lines[#lines + 1] = m end
  AP5.save_state()
  print = o_print
  check(#lines == 0 and AP5.saving_by == nil and read(dir .. "lua_state.txt"):find("END") ~= nil,
    "save_state: no overlap check any more, the state file still written in full")
end

-- a level the re-sync could not read (or a change that failed) is tried again, up to a limit
do
  local Sync = require("sync")
  local D = require("generated_data")
  local n = 0
  for _ in pairs(Sync.by_id) do n = n + 1 end
  check(n == #D.levels * 20, "re-sync: one entry per level and check kind (" .. n .. "), not 100 per level")
  local fail_reads = 2 -- the save manager fails for Rude Awakening this many times, then answers
  local row = { bCompleted = true } -- an old clear in the save that this seed has not checked
  local writes = 0
  local sm = { IsValid = function() return true end,
    GetLevelCompletionData = function(_, key)
      if key == "1-1" and fail_reads > 0 then fail_reads = fail_reads - 1; error("not ready") end
      return key == "1-1" and row or {}
    end,
    SetLevelComplete = function(_, key, v) writes = writes + 1; if key == "1-1" then row.bCompleted = v end end }
  local o_find = FindFirstOf
  FindFirstOf = function(cls)
    if cls == "LavaSaveManager" then return sm end
    return { IsValid = function() return true end } -- the map is loaded
  end
  local logs = {}
  local fake = { slot = {}, received = { collect = {} }, sent = {}, held = {},
    server = { session = 77, checked = {}, missing = { [4941100] = true } },
    sync_pending = function() return true end, log = function(m) logs[#logs + 1] = m end }
  local base_tries = Sync.max_tries
  Sync.tick(fake)
  check(fake.synced_session == nil and logs[#logs]:find("trying again in 2 s (try 1 of " .. base_tries, 1, true),
    "re-sync: Rude Awakening could not be read: sending stays paused and it tries again")
  Sync.tick(fake)
  check(fake.synced_session == nil, "...still not readable on the second try: still paused")
  Sync.tick(fake)
  check(fake.synced_session == 77 and row.bCompleted == false and writes == 1,
    "...the third try reads it: the old clear is taken out of the save and sending starts again")
  -- a level that never answers: after the limit the re-sync carries on, so checks are not stopped for good
  fail_reads, logs = 1000, {}
  fake.server.session = 78
  for _ = 1, base_tries do Sync.tick(fake) end
  local gave_up = table.concat(logs, "\n"):find("after " .. base_tries .. " tries: carrying on", 1, true)
  check(fake.synced_session == 78 and gave_up,
    "...a level that never answers: after " .. base_tries .. " tries it carries on (logged)")
  FindFirstOf = o_find
end

-- level clears the server has (sent by hand) go into the save at once: the game opens a level's time trials and its
-- N. Verted version only for a level the save calls beaten
do
  local Sync = require("sync")
  local D = require("generated_data")
  local function id(name, kind)
    for _, lv in ipairs(D.levels) do if lv.name == name then return D.location_base + lv.index * 100 + kind end end
  end
  local save, writes = { ["3-3"] = { bCompleted = true } }, {}
  local sm = { IsValid = function() return true end,
    GetLevelCompletionData = function(_, key) save[key] = save[key] or {}; return save[key] end,
    SetLevelComplete = function(_, key, v) writes[#writes + 1] = key .. "=" .. tostring(v); save[key].bCompleted = v end,
    SetBizarroLevelComplete = function(_, key, v) writes[#writes + 1] = key .. " nv=" .. tostring(v) end }
  local o_sm = require("diag").save_manager
  require("diag").save_manager = function() return sm end
  local logs = {}
  local booty, jetty, boss = id("Booty Calls", D.kind.clear), id("Jetboard Jetty", D.kind.clear), id(D.final_level, D.kind.clear)
  local fake = { slot = {}, received = { collect = {} }, sent = {}, held = {},
    server = { session = 5, checked = {}, missing = { [booty] = true, [jetty] = true, [boss] = true } },
    sync_pending = function() return false end, log = function(m) logs[#logs + 1] = m end }
  local before = Sync.state_sig(fake)
  Sync.enforce(fake)
  check(#writes == 0, "a clear the server does not have is left alone (one just made may not be sent yet)")
  fake.server.checked, fake.server.missing = { [booty] = true, [boss] = true }, { [jetty] = true }
  check(Sync.state_sig(fake) ~= before, "a clear sent by hand: the save is checked again")
  Sync.enforce(fake)
  check(table.concat(writes, ", ") == "3-1=true" and logs[#logs]:find("beaten on the server, put into the save: Booty Calls", 1, true),
    "...and the level is beaten in the save at once (" .. table.concat(writes, ", ") .. ")")
  check(not Sync.wanted(fake)[boss], "...but not the final boss: that would send the goal without beating it")
  fake.sent[boss] = true
  check(Sync.wanted(fake)[boss] == true, "...unless this game sent it itself")
  -- a received tape hidden for the run that is about to start (chosen in Level Stats) is not put back before it
  local tape, tape_writes = id("Booty Calls", D.kind.tape), 0
  sm.SetHasVHSFlashbackCollectible = function() tape_writes = tape_writes + 1 end
  fake.received.collect, fake.server.missing[tape] = { [tape] = true }, true
  require("diag").tape_hidden_for = "3-1"
  Sync.enforce(fake)
  check(tape_writes == 0, "a tape hidden for the run: an item arriving on the level preview does not put it back")
  require("diag").tape_hidden_for = nil
  Sync.enforce(fake)
  check(tape_writes == 1, "...it comes back after the run")
  -- a write the game refuses, or a level that cannot be read, is reported
  check(#Sync.enforce(fake) == 0, "the save could be brought up to date: nothing reported")
  sm.SetHasVHSFlashbackCollectible = function() error("refused") end
  local failed = Sync.enforce(fake)
  check(#failed == 1 and failed[1]:find("Booty Calls (flashback tape", 1, true), "a write that fails is reported: "
    .. tostring(failed[1]))
  sm.GetLevelCompletionData = function() return nil end
  failed = Sync.enforce(fake)
  check(#failed > 0 and failed[1]:find("not read", 1, true), "...and a level that cannot be read: " .. tostring(failed[1]))
  require("diag").save_manager = function() return nil end
  check(Sync.enforce(fake) == nil, "...no save yet: not possible now")
  require("diag").save_manager = o_sm
end

-- the 2 s loop only hands its work to the game thread (so lua_state.txt is never saved twice at once), and a received
-- extra is on the effects list before the state file is saved
do
  local dir6 = root .. "seed_6/"
  make_dir(dir6)
  write(dir6 .. "slot_data.lua", "return { death_link = false }\n")
  write(dir6 .. "inbox.txt", "SEED s6 1\nSESSION 1\n")
  write(root .. "active.txt", "seed_6\n")
  local o_exec = ExecuteInGameThread
  local queued = {}
  ExecuteInGameThread = function(fn) queued[#queued + 1] = fn end -- the game runs these later, on its own thread
  local AP6 = new_main()
  loop()
  check(#queued == 1 and AP6.dir == nil, "2 s loop: nothing runs on the loop's own thread; one job for the game thread")
  table.remove(queued, 1)()
  check(AP6.dir ~= nil, "...the game thread runs it (the seed folder is read)")
  write(dir6 .. "inbox.txt", "SEED s6 1\nSESSION 1\nITEM 0 4940200\n") -- an Extra Life
  loop()
  table.remove(queued, 1)()
  local st = read(dir6 .. "lua_state.txt")
  check(#queued == 0 and #AP6.pending_effects == 1 and st:find("APPLIED 1", 1, true)
    and st:find("EFFECT 4940200", 1, true),
    "...a received Extra Life is on the list in the same step, so the saved state already holds it")
  ExecuteInGameThread = o_exec
  write(root .. "active.txt", "seed_1\n")
end

-- an item whose effect fails does not stop the items after it, the server's list or a DeathLink; a new seed whose
-- settings cannot be read does not keep the old seed's
do
  local dir7 = root .. "seed_7/"
  make_dir(dir7)
  write(dir7 .. "slot_data.lua", "return { death_link = true }\n")
  write(dir7 .. "inbox.txt", "SEED s7 1\nSESSION 3\nMISSING 4941100\nITEM 0 4940302\nITEM 1 4940200\nITEM 2 4940070\nDEATHS 1\n")
  write(root .. "active.txt", "seed_7\n")
  local hooks = package.loaded["hooks"]
  local o_apply, o_kill, tried, lines, o_print = hooks.apply_effect, hooks.kill_player, {}, {}, print
  hooks.apply_effect = function(item, AP) tried[#tried + 1] = item.name; if #tried == 1 then error("boom") end end
  hooks.kill_player = function() error("no Crash") end
  print = function(m) lines[#lines + 1] = m end
  local A = new_main()
  loop()
  loop()
  print = o_print
  local text = table.concat(lines, "\n")
  check(#tried == 2 and A.applied == 3 and A.received.progpass == 1 and A.server.session == "3",
    "an item whose effect fails: the others still count, and it is not applied twice")
  check(select(2, text:gsub("item 4940302 FAILED", "")) == 1 and text:find("DeathLink FAILED", 1, true),
    "...logged once, with the item")
  hooks.apply_effect, hooks.kill_player = o_apply, o_kill
  make_dir(root .. "seed_8/")
  write(root .. "seed_8/slot_data.lua", "return {{{\n")
  write(root .. "active.txt", "seed_8\n")
  loop()
  check(A.slot == nil, "a new seed whose settings cannot be read: the old seed's are not used for it")
  write(root .. "active.txt", "seed_1\n")
end

-- a player's log keeps what diagnoses a problem and drops the moment-to-moment traces
do
  local A = new_main()
  local lines, o_print = {}, print
  print = function(m) lines[#lines + 1] = m end
  A.dev_log = false
  local samples = {
    "[time] our DataUpdate work took 1.0 ms",                               -- trace: dropped
    "[time] title 'OFF BEAT' (vis 4, opacity 1.00) | top 'x' +1309 ms after arrival", -- not a cost: dropped
    "[time]   step 'after overlay' at 2.0 ms",                               -- dropped
    "[mapready] opened 0 paths (106 drawn) and 0 nodes",                     -- dropped
    "[rules] ObjectRules_Wumpa: from the level's rules list (0 ms)",         -- dropped
    "[time] background check took 164.0 ms (on map) [re-sync 103]",          -- slow: kept as [slow]
    "[items] pictures (LoadAsset available): Akano=loaded (673 ms in 5 steps, 9 loaded)", -- slow: kept
    "[rules] PlayerController: not on the controller: searched (3 ms)",     -- a fallback: kept
    "[items] pictures (LoadAsset available): Akano=MISSING (3 ms in 1 steps, 0 loaded)", -- missing: kept
    "received Extra Life",                                                   -- never a trace: kept
    "[sync] save is in sync with Archipelago; sending checks again",         -- kept
  }
  for _, m in ipairs(samples) do A.log(m) end
  A.dev_log = true
  A.log("[time] our DataUpdate work took 1.0 ms")
  print = o_print
  local all = table.concat(lines, "\n")
  check(#lines == 7, "player log: 5 traces dropped, 6 lines kept (" .. #lines .. " written, 1 in developer mode)")
  check(all:find("[slow] [time] background check took 164.0 ms", 1, true)
    and all:find("[slow] [items] pictures", 1, true), "...a slow step (50 ms or more) is kept as [slow]")
  check(all:find("searched (3 ms)", 1, true) and all:find("Akano=MISSING", 1, true),
    "...a fallback search and a missing picture are kept")
  local data_updates = 0
  for _, l in ipairs(lines) do if l:find("DataUpdate", 1, true) then data_updates = data_updates + 1 end end
  check(not all:find("OFF BEAT", 1, true) and data_updates == 1 and lines[#lines]:find("DataUpdate", 1, true),
    "...traces only in developer mode")
  check(A.cost_ms("x took 12 ms (40 ms)") == 40 and A.cost_ms("+1309 ms after arrival") == nil,
    "...the cost of a line: the largest time it reports; time since arrival is not a cost")
end

-- mod_info.txt tells the client where the mod and the game's log are
do
  local A = new_main()
  local t = A.mod_info_text("@C:\\Steam\\Crash Bandicoot 4\\Lava\\Binaries\\Win64\\Mods\\Crash4AP\\scripts\\main.lua")
  -- (new_main swaps the "\\" separator for "/" in main.lua, so the log's separator may be either here)
  check(t:find("^VERSION %d+%.%d+%.%d+\nMOD_DIR C:\\Steam\\Crash Bandicoot 4\\Lava\\Binaries\\Win64\\Mods\\Crash4AP\\scripts\n") ~= nil
    and t:find("\nUE4SS_LOG C:\\Steam\\Crash Bandicoot 4\\Lava\\Binaries\\Win64[\\/]UE4SS%.log\n$") ~= nil,
    "mod_info.txt: the mod's version, the scripts folder, and the game's log three folders up (Win64\\UE4SS.log)")
  check(A.mod_info_text(nil) == nil, "...no path known: nothing written")
end

-- the game hooks fail to load: the client knows where the log is all the same (a bug report needs it)
do
  write(root .. "mod_info.txt", "")
  local seen
  registered = function() seen = read(root .. "mod_info.txt"); error("a hook failed") end
  local ok = pcall(new_main)
  registered = function() end
  local real_source = debug.getinfo -- (the stand-in main.lua has no path: give it one)
  debug.getinfo = function(f, what, ...)
    if f == 1 and what == "S" then return { source = "@/g/Win64/Mods/Crash4AP/scripts/main.lua" } end
    return real_source(f, what, ...)
  end
  registered = function() seen = read(root .. "mod_info.txt"); error("a hook failed") end
  ok = pcall(new_main)
  registered, debug.getinfo = function() end, real_source
  check(not ok and tostring(seen):find("UE4SS_LOG /g/Win64/UE4SS.log", 1, true),
    "mod_info.txt is written before the game hooks: there also when they fail")
end

-- files as on Windows: a rename onto a file that exists is refused
local real_rename = os.rename
local function windows_rename(refuse)
  os.rename = function(from, to)
    local f = io.open(to, "r")
    if f then f:close(); return nil, "file exists" end
    if refuse and refuse(from, to) then return nil, "held" end
    return real_rename(from, to)
  end
end
do
  local SF = require("safefile")
  local P = root .. "state.txt"
  local function whole(text) return text:find("END", 1, true) ~= nil end
  local function files() return read(P) .. "|" .. read(P .. ".bak") .. "|" .. read(P .. ".old") .. "|" .. read(P .. ".tmp") end
  local function set(live, bak) write(P, live); write(P .. ".bak", bak); os.remove(P .. ".old") end
  windows_rename()
  set("1 END", "0 END")
  check(SF.write_whole(P, "2 END", whole) and files() == "2 END|1 END||", "a save: the one before it is the backup")
  set("1 E", "0 END")
  check(SF.write_whole(P, "2 END", whole) and files() == "2 END|0 END||", "...a damaged file never takes the place of a good backup")
  windows_rename(function(from) return from == P .. ".tmp" end)
  set("1 END", "0 END")
  check(not SF.write_whole(P, "2 END", whole) and files() == "1 END|0 END||", "...the last step fails: both are as before")
  set("1 E", "0 END")
  check(not SF.write_whole(P, "2 END", whole) and files() == "1 E|0 END||", "...also with a damaged file: the backup is still there")
  windows_rename(function(from) return from == P end)
  set("1 END", "0 END")
  check(not SF.write_whole(P, "2 END", whole) and files() == "1 END|0 END||", "...the old file is held: nothing changes")
  windows_rename()
  set("1 END", "0 END")
  check(SF.write_whole(P, "2 END") and files() == "2 END|0 END||", "...a file without a backup: the .bak is left alone")
  for _, ending in ipairs({ "", ".bak" }) do os.remove(P .. ending) end
end

-- lua_state.txt cannot be written for a while: tried again at every tick, also when nothing new arrives
do
  local SF = require("safefile")
  local d = root .. "seed_9/"
  make_dir(d)
  write(root .. "active.txt", "seed_9\n")
  write(d .. "slot_data.lua", "return { death_link = true }\n")
  write(d .. "inbox.txt", "SESSION 9\nDEATHS 2\nITEM 0 4940200\n")
  local lines, o_print = {}, print
  local A = new_main()
  A.on_slot[1] = function() end
  local held, real_write = true, SF.write_whole
  SF.write_whole = function(...) if held then return false, "held" end; return real_write(...) end
  print = function(s) lines[#lines + 1] = s end
  local k = kills
  loop(); loop(); loop()
  local failed = count(table.concat(lines), "cannot save lua_state.txt")
  check(read(d .. "lua_state.txt") == "" and A.state_dirty > 0 and #A.pending_effects == 1 and kills == k + 1,
    "a save that fails: the item and the death count once, and are still to be saved")
  check(failed == 1, "...and the log says it once (" .. failed .. ")")
  held = false
  loop()
  print = o_print
  local state = read(d .. "lua_state.txt")
  check(state:find("APPLIED 1", 1, true) and state:find("DEATHS 2", 1, true) and A.state_dirty == 0,
    "...saved as soon as it works, though the inbox did not change")
  SF.write_whole = real_write
  k = kills
  A = new_main()
  loop()
  check(#A.pending_effects == 1 and A.applied == 1 and kills == k, "...so the next game start gives nothing twice")
  -- closed in the middle of a save: the one before it is used
  real_rename(d .. "lua_state.txt", d .. "lua_state.txt.old")
  A = new_main()
  loop()
  check(A.applied == 1 and kills == k, "the game closed in the middle of a save: nothing is lost")
  -- an error in one step of the tick: logged, the others still run
  lines, print = {}, function(s) lines[#lines + 1] = s end
  A.flush_held = function() error("held boom") end
  loop(); loop()
  print = o_print
  check(count(table.concat(lines), "%[error%] [^\n]*held boom") == 1, "an error in the 2 s loop is logged as [error], once")
end
os.rename = real_rename

os.exit(fails == 0 and 0 or 1)
