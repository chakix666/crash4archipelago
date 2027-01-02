-- Crash4AP: Archipelago bridge for Crash Bandicoot 4 (UE4SS Lua mod).
--
-- This file does the parts that do NOT depend on Crash 4's internals:
--   * talk to the Python client through the bridge folder (see client.py)
--   * remember which items were already applied, across game restarts
--   * expose AP.check_* / AP.goal / AP.died for the game hooks to call
-- The parts that DO depend on the game (level results, the map, locks, effects, the save) are in hooks.lua and
-- core.lua, which loads one file per feature (see the file list in docs/DEVELOPMENT.md).

local D = require("generated_data")
local Hooks = require("hooks")
local SafeFile = require("safefile") -- checked writes
local U = require("util")

local AP = {}
-- The bridge folder: %LOCALAPPDATA%\Crash4AP (the client uses the same). Fallback when LOCALAPPDATA is missing:
-- %USERPROFILE%\AppData\Local, which is where LOCALAPPDATA normally points (the client falls back the same way).
local function local_appdata()
  local v = os.getenv("LOCALAPPDATA")
  if v and v ~= "" then return v end
  local home = os.getenv("USERPROFILE")
  if home and home ~= "" then return home .. "\\AppData\\Local" end
  return "."
end
AP.root = local_appdata() .. "\\Crash4AP\\"
AP.dir = nil              -- seed folder currently in use
AP.applied = 0            -- ITEM lines already applied
AP.deaths_applied = 0
-- what the player owns
AP.received = { mask = {}, character = {}, collect = {}, progpass = 0, bosskeys = 0, counts = {} }
AP.slot = nil             -- the seed's settings (slot_data.lua from the client); nil = no seed yet
AP.slot_text = nil
AP.server = nil           -- { session, checked = {id=true}, missing = {id=true}, scouts = {id={own,item,flags}} }
AP.synced_session = nil   -- the SESSION whose save re-sync has finished (see sync.lua)
AP.on_slot = {}            -- functions called with (AP.slot) whenever new slot data is loaded
-- The two opening levels. With a seed active the mod marks them COMPLETED in the save, because that is how the
-- game knows the intro is over (otherwise it keeps sending you back into Rude Awakening). So their "completed"
-- flag says nothing about Archipelago: their Level Clear checks come from the finish line instead
-- (level_results.lua), never from the save.
AP.intro_levels = { ["Rude Awakening"] = true, ["N. Sanity Peak"] = true }
AP.sent = {}              -- location ids already written to the outbox
AP.held = {}              -- checks waiting to be written (made during the save re-sync, or the write failed)
AP.goal_sent = false      -- GOAL already written for this seed
AP.pending_effects = {}   -- filler / trap effects waiting for a level (names, oldest first; kept in lua_state.txt)
AP.effect_codes = {}      -- filler / trap name -> item id (to keep pending_effects in lua_state.txt)
for code, item in pairs(D.items) do
  if item.kind == "filler" or item.kind == "trap" then AP.effect_codes[item.name] = code end
end
AP.last_active = nil

-- QUIET MODE: writing a log line costs real time (the UE4SS console is slow), so the chatty per-move
-- debug tags are skipped while AP.quiet is on (developer mode too).
AP.quiet = true
local noisy = { "[cam]", "[lock]", "[overlay]", "[panel]", "[top]", "[title]", "[lockspecial]", "[shuffle]", "probe:" }
-- PLAYER LOG: moment-to-moment traces are written only in developer mode (AP.dev_log, set from
-- dev_mode.txt in hooks.lua); a third of a player's log was these. Kept for everyone, so a player's log still shows
-- what went wrong: a trace line that reports a cost of AP.slow_ms or more ("took N ms", "in N ms", "(N ms)") is
-- written as "[slow] ...", and a trace line naming a failure ("FAILED", "error", "search", "MISSING") is written as it
-- is. Every other line (items, checks, effects, levels, saves, sync, status, unlocks, start-up) is always written.
AP.dev_log = false
AP.slow_ms = 50
local traces = { "[time]", "[mapready]", "[islands]", "[camfix]", "[selkey]", "[rules]", "[ui]",
  "[cinematic] ended", "[cinematic] end hook",
  "[map] LevelSelect finished", "[map] entering a level", "[newsave] map object", "[status] level marker",
  "[items] pictures", "[items] panel drawn" }
local keep_words = { "FAILED", "error", "search", "MISSING" }
-- the largest time a line reports as a cost (nil: none); "+N ms after arrival" and "at N ms" are not costs
local function cost_ms(msg)
  local worst
  for _, pat in ipairs({ "took ([%d%.]+) ms", " in ([%d%.]+) ms", "%(([%d%.]+) ms" }) do
    for v in msg:gmatch(pat) do
      local n = tonumber(v)
      if n and (not worst or n > worst) then worst = n end
    end
  end
  return worst
end
AP.cost_ms = cost_ms -- (for the tests)
local function log(msg)
  msg = tostring(msg)
  if AP.quiet then
    for _, tag in ipairs(noisy) do
      if msg:sub(1, #tag) == tag then return end
    end
  end
  if not AP.dev_log then
    for _, tag in ipairs(traces) do
      if msg:sub(1, #tag) == tag then
        local ms = cost_ms(msg)
        if ms and ms >= AP.slow_ms then msg = "[slow] " .. msg; break end
        local keep = false
        for _, w in ipairs(keep_words) do if msg:find(w, 1, true) then keep = true end end
        if keep then break end
        return
      end
    end
  end
  print("[Crash4AP] " .. msg .. "\n")
end
AP.log = log
-- (developer mode: report slow lookups by name, at most 200 lines per game start; while an item's effect runs
--  (AP.timing_tag set), always, so the time an effect takes can be split up)
-- (an error inside a step of the mod that runs under U.guard, util.lua)
U.set_report_error(function(text) log("[error] " .. text) end)
do
  local reported = 0
  pcall(function()
    U.set_slow_find(function(path, ms, found)
      if not AP.dev_log or (reported >= 200 and not AP.timing_tag) then return end
      reported = reported + 1
      log(string.format("[time] slow lookup by name: %.0f ms (%s)%s %s", ms, found and "found" or "not found",
        AP.timing_tag and (" during " .. AP.timing_tag) or "", path))
    end)
  end)
end

local function read_lines(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local lines = {}
  for line in f:lines() do lines[#lines + 1] = line end
  f:close()
  return lines
end

-- true only when the line really reached the file (the write AND the close worked); see safefile.lua
local function append_line(path, line)
  local ok, err = SafeFile.append_line(path, line)
  if not ok then log("[error] cannot write " .. path .. ": " .. tostring(err)) end
  return ok
end

-- ---------------------------------------------------------------- state --
local function state_path() return AP.dir .. "lua_state.txt" end

-- lua_state.txt ends with an END line: a file without it was cut short. Then the one before it is used if it is whole:
-- lua_state.txt.old (the game was closed in the middle of a save) or lua_state.txt.bak (see safefile.lua). Files from
-- before END existed are still read as they are.
local function state_lines()
  local live = read_lines(state_path())
  if live and live[#live] == "END" then return live end
  for _, ending in ipairs({ ".old", ".bak" }) do
    local before = read_lines(state_path() .. ending)
    if before and before[#before] == "END" then
      log("lua_state.txt is missing or cut short: using the backup (lua_state.txt" .. ending .. ")")
      return before
    end
  end
  return live or {}
end
local function whole_state(text) return text:match("END%s*$") ~= nil end

local function load_state()
  AP.applied, AP.deaths_applied, AP.sent, AP.lives_reset = 0, 0, {}, false
  AP.held, AP.goal_sent, AP.pending_effects = {}, false, {}
  AP.deaths_pending, AP.state_dirty = 0, 0
  AP.received = { mask = {}, character = {}, collect = {}, progpass = 0, bosskeys = 0, counts = {} }
  for _, line in ipairs(state_lines()) do
    local k, v = line:match("^(%S+)%s+(%d+)$")
    if k == "APPLIED" then AP.applied = tonumber(v)
    elseif k == "DEATHS" then AP.deaths_applied = tonumber(v)
    elseif k == "SENT" then AP.sent[tonumber(v)] = true
    elseif k == "LIVES_RESET" then AP.lives_reset = v == "1"
    elseif k == "HELD" then AP.held[tonumber(v)] = true
    elseif k == "GOAL_SENT" then AP.goal_sent = v == "1"
    elseif k == "DEATHS_PENDING" then AP.deaths_pending = tonumber(v)
    elseif k == "EFFECT" then
      local item = D.items[tonumber(v)]
      if item then AP.pending_effects[#AP.pending_effects + 1] = item.name end
    end
  end
  AP.deaths_pending_saved = AP.deaths_pending > 0
end

-- Written whole to lua_state.txt.tmp first and only then put in place (the old one kept as .bak): a crash or a full
-- disk cannot leave an empty or half state file. Returns whether it worked.
local function write_state()
  if not AP.dir then return true end
  local out = { "APPLIED " .. AP.applied, "DEATHS " .. AP.deaths_applied }
  if AP.lives_reset then out[#out + 1] = "LIVES_RESET 1" end
  if AP.goal_sent then out[#out + 1] = "GOAL_SENT 1" end
  if (AP.deaths_pending or 0) > 0 then out[#out + 1] = "DEATHS_PENDING " .. AP.deaths_pending end
  for id in pairs(AP.held) do out[#out + 1] = "HELD " .. id end
  for _, name in ipairs(AP.pending_effects) do
    local code = AP.effect_codes[name]
    if code then out[#out + 1] = "EFFECT " .. code end
  end
  for id in pairs(AP.sent) do out[#out + 1] = "SENT " .. id end
  out[#out + 1] = "END"
  local ok, err = SafeFile.write_whole(state_path(), table.concat(out, "\n") .. "\n", whole_state)
  if not ok and not AP.save_failed then
    log("[error] cannot save lua_state.txt (the previous one is kept, tried again every 2 s): " .. tostring(err))
  elseif ok and AP.save_failed then
    log("[state] lua_state.txt could be saved again")
  end
  AP.save_failed = not ok
  return ok
end
-- (all the work runs on the game thread, so two saves never overlap)
-- AP.state_dirty: how many changes are not in the file yet. It goes back to 0 only when the file was really written, so a
-- save that failed is tried again at every tick (AP.save_if_dirty), also when nothing new arrives.
local function save_state()
  AP.state_dirty = math.max(AP.state_dirty or 0, 1)
  if write_state() then AP.state_dirty = 0 end
end
AP.save_state = save_state

-- ------------------------------------------------------------ game -> AP --
local function location_id(level_index, kind)
  return D.location_base + level_index * 100 + kind
end

local level_by_name = {}
local level_by_index = {}
for _, lv in ipairs(D.levels) do level_by_name[lv.name] = lv; level_by_index[lv.index] = lv end

-- While the save has not been re-synced for this connection, nothing is sent: the save may still hold
-- progress from before (another seed, or no seed at all), and that must not count as checks.
-- A seed folder whose settings (slot_data.lua) or server list (inbox.txt) have not been read yet also counts as
-- pending: otherwise a save scan in that gap (one 2 s poll at most) could send the save's old progress unfiltered.
function AP.sync_pending()
  if AP.dir == nil then return false end -- no seed folder at all (nothing is ever written then)
  if AP.slot == nil or AP.server == nil then return true end
  return AP.server.session ~= AP.synced_session
end

-- The level (data.py name) a check belongs to, when that level is still locked in the seed; else nil.
-- (AP.level_locked comes from locks.lua, set in core.lua: the same rules as the map.)
local function locked_level(id)
  if not AP.level_locked then return nil end
  local lv = level_by_index[math.floor((id - D.location_base) / 100)]
  local key = lv and D.game_keys[lv.name]
  if not key then return nil end
  local ok, locked = pcall(AP.level_locked, key)
  return ok and locked and lv.name or nil
end
-- Say once per level (and game session) why nothing is sent.
local function say_locked(name, what)
  AP.locked_said = AP.locked_said or {}
  if AP.locked_said[name] then return end
  AP.locked_said[name] = true
  log("[locked] " .. name .. " is still locked in the seed: " .. what .. " kept until it opens")
  if AP.say_locked then U.guard(AP.say_locked, name) end
end

-- Write one check to the outbox. A check is HELD instead of lost:
--   * made while the save re-sync is still waiting (connected while already in a level): written once the re-sync
--     is done (see AP.flush_held)
--   * when writing the outbox failed: it is only marked "sent" once written, and retried every 2 s
--   * made in a level that is still LOCKED in the seed (a way in the mod does not block, #20): sent by itself once the
--     level is open there. The server cannot take a check back, and one sent early can break the order of the seed.
-- Held checks are kept in lua_state.txt (HELD lines), so they also survive a game restart.
-- from_save = true: the check was found by reading the SAVE (the save scan). Such a check is never held during the
-- pending re-sync: the save may still hold another seed's or normal play's progress, which the re-sync is about to
-- take out (otherwise an old save would send its progress into a new seed). Checks from PLAYING (level results,
-- tapes, relics, N. Sane, the intro clears at the finish line) are held.
local function send_location(id, from_save)
  if not AP.dir or AP.sent[id] or AP.suppress_checks then return end
  if from_save and AP.sync_pending() then return end
  local srv = AP.server
  if srv and (next(srv.missing) or next(srv.checked)) then
    if srv.checked[id] then AP.sent[id] = true; AP.held[id] = nil; return end -- the server already has it
    if not srv.missing[id] then AP.held[id] = nil; return end -- not a location of this seed (e.g. Wumpa gems off)
  end
  if AP.sync_pending() then
    if not AP.held[id] then AP.held[id] = true; save_state(); log("check " .. id .. " held until the save re-sync is done") end
    return
  end
  local locked = locked_level(id)
  if locked then
    if not AP.held[id] then AP.held[id] = true; save_state(); log("check " .. id .. " held: " .. locked .. " is locked") end
    say_locked(locked, "its checks are")
    return
  end
  if not append_line(AP.dir .. "outbox.txt", "LOC " .. id) then
    if not AP.held[id] then AP.held[id] = true; save_state() end
    log("check " .. id .. " could not be written: will try again")
    return
  end
  AP.sent[id] = true
  AP.held[id] = nil
  -- Saved once at the end of the tick, not once per check: held checks sent together after a re-sync would otherwise
  -- mean a whole-file rewrite for each one, in one game frame. Safe: a check written to the outbox
  -- but not yet saved as SENT is written again after a crash, and the server ignores repeats.
  AP.state_dirty = (AP.state_dirty or 0) + 1
  log("check " .. id)
end

-- Write the held checks (called every 2 s; does nothing while the re-sync is still waiting).
function AP.flush_held()
  if not next(AP.held) or AP.sync_pending() then return end
  local ids = {}
  for id in pairs(AP.held) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do send_location(id) end
  if AP.save_if_dirty then AP.save_if_dirty() end -- (one save for all of them)
end

-- Called by hooks.lua. level = level name exactly as in data.py.
-- from_save: true when found by reading the save (hooks.lua), see send_location
function AP.check_clear(level, n_verted, from_save)
  local lv = level_by_name[level]
  if not lv then return log("unknown level " .. tostring(level)) end
  send_location(location_id(lv.index, n_verted and D.kind.nv_clear or D.kind.clear), from_save)
end

-- objective = one of the names in D.gem_kinds, e.g. "All Crates"
function AP.check_gem(level, objective, n_verted, from_save)
  local lv = level_by_name[level]
  local kind = D.gem_kinds[objective]
  if not lv or not kind then return log("unknown gem " .. tostring(level) .. "/" .. tostring(objective)) end
  send_location(location_id(lv.index, n_verted and (D.nv_gem_offset + kind) or kind), from_save)
end

function AP.check_tape(level, from_save)
  local lv = level_by_name[level]
  if not lv then return log("unknown level " .. tostring(level)) end
  send_location(location_id(lv.index, D.kind.tape), from_save)
end

-- N. Sane Relic (all gems except the hidden one in one run, no deaths)
function AP.check_nsane(level)
  local lv = level_by_name[level]
  if not lv then return log("unknown level " .. tostring(level)) end
  send_location(location_id(lv.index, D.kind.nsane))
end

-- tier = 1 Sapphire, 2 Gold, 3 Platinum, 4 Developer (time-trial relic)
function AP.check_relic(level, tier)
  local lv = level_by_name[level]
  if not lv or not tier or tier < 1 or tier > 4 then return log("unknown relic " .. tostring(level) .. "/" .. tostring(tier)) end
  send_location(location_id(lv.index, D.kind.relic_base + tier - 1))
end

-- GOAL once per seed (the save scan finds the final boss beaten every 10 s; GOAL is written only once)
-- from_save = true: found by reading the save. Like a check from the save, it waits for the save re-sync: otherwise a
-- save where the final boss was beaten (normal play, or an older seed) could send GOAL to a new seed the moment it
-- connected, and the server cannot take that back. After the re-sync the save's
-- final boss clear is only still there if the server (or this game) has that clear, so it is a real one.
function AP.goal(from_save)
  if not AP.dir or AP.goal_sent or AP.slot == nil then return end
  if from_save and AP.sync_pending() then
    local session = AP.server and AP.server.session or "none"
    if AP.goal_wait_logged ~= session then
      AP.goal_wait_logged = session
      log("[goal] ignored: save re-sync pending (the save may still hold another seed's progress)")
    end
    return
  end
  -- beaten without the Final Boss Keys it needs: not yet. (The save scan asks again every 10 s, and the save keeps the
  -- clear as long as its check is held, so GOAL goes out by itself once the keys are there.)
  if locked_level(D.location_base + level_by_name[D.final_level].index * 100) then
    say_locked(D.final_level, "the goal is")
    return
  end
  if append_line(AP.dir .. "outbox.txt", "GOAL") then
    AP.goal_sent = true
    save_state()
    log("goal!")
  end
end

-- A death for DeathLink. If the outbox cannot be written right now it is kept (DEATHS_PENDING in lua_state.txt) and
-- written by the 2 s loop (AP.flush_deaths), instead of being lost.
-- DEATHS WE CAUSE (a received DeathLink) are not sent back, for a window of a few seconds after the kill. (Not a
-- flag cleared by the next death: if the kill did not happen, in a cutscene or an invulnerable moment, the player's
-- next REAL death would never be sent.)
AP.SUPPRESS_DEATH_S = 4
function AP.suppress_next_death(now)
  AP.suppress_death_until = (now or os.time()) + AP.SUPPRESS_DEATH_S
end
-- Called for every death: true when it is the one we caused (the window is used up either way).
function AP.death_is_ours(now)
  local until_s = AP.suppress_death_until
  AP.suppress_death_until = nil
  return until_s ~= nil and (now or os.time()) <= until_s
end
-- Called every 2 s: a window that passed without a death is closed (and said in the log).
function AP.suppress_expire(now)
  if AP.suppress_death_until and (now or os.time()) > AP.suppress_death_until then
    AP.suppress_death_until = nil
    log("[deathlink] the death we caused did not come within " .. AP.SUPPRESS_DEATH_S ..
      " s: your next death is sent as usual")
  end
end

function AP.died()
  if AP.dir then
    AP.deaths_pending = (AP.deaths_pending or 0) + 1
    AP.flush_deaths()
  end
end

function AP.flush_deaths()
  if not AP.dir or (AP.deaths_pending or 0) <= 0 then return end
  local before = AP.deaths_pending
  while AP.deaths_pending > 0 and append_line(AP.dir .. "outbox.txt", "DEATH") do
    AP.deaths_pending = AP.deaths_pending - 1
  end
  if AP.deaths_pending > 0 then
    log("[deathlink] " .. AP.deaths_pending .. " death(s) could not be written yet: will try again")
    save_state() -- kept over a game restart too
  elseif before > 1 or AP.deaths_pending_saved then
    -- a death that had to wait is out now (the log did not say so)
    log("[deathlink] " .. before .. " waiting death(s) written to the outbox: sent to the others now")
    save_state()
  end
  AP.deaths_pending_saved = AP.deaths_pending > 0
end

-- ------------------------------------------------------------ AP -> game --
-- Ownership (passes, masks, characters) is rebuilt from the WHOLE inbox list every time, so it is
-- right again after a game restart. Only effects (filler / traps) use the "already applied" counter.
local RELIC_TIER_KEYS = { "relics_sapphire", "relics_gold", "relics_platinum", "relics_developer" }
-- The lock kinds of the seed (worlds/crash4 LOCK_KINDS) that are not the old count names: a Sapphire relic also
-- counts as "sapphire", a Gold relic as "gold" (the relics_* names are also kept: the debug panel and developer
-- mode's test locks use them).
local TIER_LOCK_KIND = { "sapphire", "gold" }
local function own_item(owned, code)
  local item = D.items[code]
  if not item then return end
  local set = owned[item.kind]
  -- (only the kinds kept as lists: masks and characters, hidden options; owned.triplespin / nvunlock are plain
  --  flags, never indexed: a second copy of one of those must not stop every item after it)
  if type(set) == "table" and item.loc_kind == nil then set[item.name] = true end
  if item.kind == "triplespin" then owned.triplespin = true end -- an item you keep
  if item.kind == "nvunlock" then owned.nvunlock = true end     -- opens N. Verted (N. Brio's Potion)
  -- how many Progressive Dimension Passes / Progressive Final Boss Keys arrived (every copy counts)
  if item.kind == "progpass" then owned.progpass = (owned.progpass or 0) + 1 end
  if item.kind == "bosskey" then owned.bosskeys = (owned.bosskeys or 0) + 1 end
  if item.loc_kind then
    -- gem / relic / N. Sane Relic / tape item: remember WHICH location's collectible it is, and count it
    owned.collect[D.location_base + item.index * 100 + item.loc_kind] = true
    local c = owned.counts
    local function add(k) c[k] = (c[k] or 0) + 1 end
    if item.kind == "gem" then
      -- normal and N. Verted gems are separate lock kinds; "anygems" counts both
      add(item.loc_kind > D.nv_gem_offset and "nvgems" or "gems")
      add("anygems")
    elseif item.kind == "tape" then add("tapes")
    elseif item.kind == "nsane" then add("nsane")
    elseif item.kind == "relic" then
      add("relics")
      local t = item.loc_kind - D.kind.relic_base + 1
      if RELIC_TIER_KEYS[t] then add(RELIC_TIER_KEYS[t]) end
      if TIER_LOCK_KIND[t] then add(TIER_LOCK_KIND[t]) end
    end
  end
end
AP.own_item = own_item -- (for the tests)
local function empty_owned()
  return { mask = {}, character = {}, collect = {}, progpass = 0, bosskeys = 0,
           counts = { gems = 0, nvgems = 0, anygems = 0, relics = 0, sapphire = 0, gold = 0, tapes = 0, nsane = 0,
                      relics_sapphire = 0, relics_gold = 0, relics_platinum = 0, relics_developer = 0 } }
end

-- A readable item name for the log, the same as the generator's (worlds/crash4/items.py), e.g.
-- "Gem (Rude Awakening - Hidden)", "N. Verted Gem (Rude Awakening - Hidden)", "Gold Relic (Stay Frosty)".
local GEM_NAMES = {}
for name, kind in pairs(D.gem_kinds) do GEM_NAMES[kind] = (name:gsub(" Gem$", "")) end
local RELIC_LABELS = { "Sapphire Relic", "Gold Relic", "Platinum Relic", "Developer Relic" }
local function item_label(item)
  local k = item.loc_kind
  if k then
    if k == D.kind.tape then return "Flashback Tape (" .. item.name .. ")" end
    if k == D.kind.nsane then return "N. Sane Relic (" .. item.name .. ")" end
    if k >= D.kind.relic_base then return (RELIC_LABELS[k - D.kind.relic_base + 1] or "Relic") .. " (" .. item.name .. ")" end
    if k > D.nv_gem_offset then return "N. Verted Gem (" .. item.name .. " - " .. (GEM_NAMES[k - D.nv_gem_offset] or "?") .. ")" end
    return "Gem (" .. item.name .. " - " .. (GEM_NAMES[k] or "?") .. ")"
  end
  return item.name
end
AP.item_label = item_label -- (for the tests)

local function apply_item(code)
  local item = D.items[code]
  if not item then return log("unknown item id " .. tostring(code)) end
  log("received " .. item_label(item))
  -- Only extras (filler) and traps are effects. Every other kind (Progressive Dimension Pass, Progressive Final Boss
  -- Key, token, Triple Spin, N. Brio's Potion; masks and characters when shuffled) is something you own: own_item
  -- handles it.
  if item.kind == "filler" or item.kind == "trap" then
    -- (this already runs on the game thread, see the loop at the end: the effect is put on the list NOW, so the
    --  state file saved after this inbox read holds it; a crash in between cannot lose it)
    Hooks.apply_effect(item, AP)
  end
end

-- slot_data.lua is plain Lua written by the client: "return { relic_checks = 2, ... }".
-- Loaded with an empty environment, so it can only build a table.
local function load_slot()
  local f = io.open(AP.dir .. "slot_data.lua", "r")
  if not f then return end
  local text = f:read("*a")
  f:close()
  if not text or text == "" or text == AP.slot_text then return end
  local chunk, err = load(text, "slot_data", "t", {})
  if not chunk then return log("slot_data.lua does not parse: " .. tostring(err)) end
  local ok, t = pcall(chunk)
  if not ok or type(t) ~= "table" then return log("slot_data.lua did not return a table") end
  AP.slot_text = text
  AP.slot = t
  local keys = {}
  for k, v in pairs(t) do if type(v) ~= "table" then keys[#keys + 1] = k .. "=" .. tostring(v) end end
  table.sort(keys)
  log("slot data loaded: " .. table.concat(keys, " "))
  for _, fn in ipairs(AP.on_slot) do
    U.guard(fn, t)
  end
end

local function poll()
  -- 1. which seed is active?
  local active = (read_lines(AP.root .. "active.txt") or {})[1]
  if not active or active == "" then return end
  if not active:match("^[%w_%-]+$") then -- a folder name only (the client cleans it; never follow a path)
    if active ~= AP.bad_active then AP.bad_active = active; log("active.txt does not hold a plain folder name: ignored") end
    return
  end
  if active ~= AP.last_active then
    AP.save_if_dirty() -- (the seed folder left: its last changes)
    AP.last_active = active
    AP.dir = AP.root .. active .. "\\"
    AP.slot_text = nil -- new seed: read its settings again
    AP.slot = nil -- (and until they are read, the old seed's locks do not count)
    AP.inbox_text = nil -- ...and its inbox
    AP.server = nil -- the old seed's server list must not filter this seed's checks (pending until the new inbox)
    load_state()
    log("using seed folder " .. active .. " (already applied " .. AP.applied .. " items)")
  end

  -- 2. the seed's settings (rewritten by the client on every connect)
  load_slot()

  -- 3. apply new inbox lines. Only when the inbox file CHANGED: rebuilding everything from ~700 lines every 2 s made
  --    a lot of throw-away data for Lua to clean up (suspected cause of a small hitch every ~10 s).
  local f = io.open(AP.dir .. "inbox.txt", "r")
  if not f then return end
  local text = f:read("*a")
  f:close()
  if not text or text == AP.inbox_text then return end
  local t0 = os.clock()
  AP.inbox_text = text
  local lines = {}
  for line in text:gmatch("[^\r\n]+") do lines[#lines + 1] = line end
  local changed = false
  local applying_ms = 0 -- time spent applying new items (their effects run from here)
  local new_items, deaths = {}, nil
  -- built in a new table and swapped in at the end: the game thread never sees a half-built list
  local owned = empty_owned()
  local server = { session = "0", checked = {}, missing = {}, scouts = {} }
  for _, line in ipairs(lines) do
    local word, num = line:match("^(%u+) (%d+)$")
    if word == "SESSION" then server.session = num
    elseif word == "CHECKED" then server.checked[tonumber(num)] = true
    elseif word == "MISSING" then server.missing[tonumber(num)] = true end
    -- SCOUT <location> <own 0/1> <item> <flags>: what is behind a location still to do
    local sl, so, si, sf = line:match("^SCOUT (%d+) (%d) (%d+) (%d+)$")
    if sl then server.scouts[tonumber(sl)] = { own = so == "1", item = tonumber(si), flags = tonumber(sf) } end
    local idx, code = line:match("^ITEM (%d+) (%d+)$")
    if idx then own_item(owned, tonumber(code)) end
    if idx and tonumber(idx) >= AP.applied then new_items[#new_items + 1] = { tonumber(idx), tonumber(code) } end
    -- DEATHS n: how many DeathLinks the client has received so far. However much n grew since the last read, Crash
    -- dies ONCE: deaths that arrive together are one event.
    deaths = tonumber(line:match("^DEATHS (%d+)$")) or deaths
  end
  -- first everything the inbox says, then what it makes happen in the game: an effect that fails must not keep the
  -- items (locks would stay shut) and the server's list (no check would go out) from counting
  AP.received = owned
  AP.server = server
  for _, it in ipairs(new_items) do
    local ta = os.clock()
    AP.applied = it[1] + 1 -- (whatever comes of it: an item is never applied twice)
    changed = true
    local ok, err = pcall(apply_item, it[2])
    if not ok then log("item " .. tostring(it[2]) .. " FAILED: " .. tostring(err)) end
    applying_ms = applying_ms + (os.clock() - ta) * 1000
  end
  if deaths and deaths > AP.deaths_applied then
    AP.deaths_applied = deaths
    changed = true
    -- (already on the game thread: poll runs in tick, queued with ExecuteInGameThread; called directly, not a frame
    -- later)
    AP.suppress_next_death()              -- don't echo a DeathLink back out (a few seconds' window)
    local ok, err = pcall(Hooks.kill_player, AP)
    if not ok then log("DeathLink FAILED: " .. tostring(err)) end
  end
  local ts = os.clock()
  if changed then save_state() end
  local save_ms = (os.clock() - ts) * 1000
  local ms = (os.clock() - t0) * 1000
  if ms >= 5 then
    log(string.format("[time] inbox changed: %d lines read in %.1f ms (applying new items %.0f ms, saving the state " ..
      "%.0f ms)", #lines, ms, applying_ms, save_ms))
  end
end

-- Checks sent since the last save (AP.state_dirty, send_location): one save for all of them, at the end of every
-- tick (so at most 2 s after a check; any other save in between takes them along).
function AP.save_if_dirty()
  local n = AP.state_dirty or 0
  if n == 0 then return end
  U.guard(save_state)
  if n > 1 and AP.state_dirty == 0 then log("[state] lua_state.txt saved once for " .. n .. " checks") end
end

-- Every 2 s. The work runs on the GAME THREAD, like every other loop of the mod, not on LoopAsync's own thread
-- (that ran at the same time as the game thread's effects queue and could save lua_state.txt twice at once). One
-- thread = the effects list and the state file are never changed twice at once.
local function tick()
  local t0 = os.clock()
  U.guard(poll)
  U.guard(AP.flush_held)
  U.guard(AP.suppress_expire)
  U.guard(AP.flush_deaths)
  AP.save_if_dirty()
  local ms = (os.clock() - t0) * 1000
  if ms >= 15 then log(string.format("[time] item check took %.0f ms (game thread)", ms)) end
end
AP.tick = tick -- (for the tests)
LoopAsync(2000, function()
  ExecuteInGameThread(tick)
  return false -- keep looping
end)

-- BUG REPORTS: tell the client where the mod and the game's log are (mod_info.txt; the client's
-- /report puts the log in the zip and keeps a copy when the game closes). The scripts folder comes from this file's
-- own path: ...\Win64\Mods\Crash4AP\scripts\main.lua, so the log is three folders up: ...\Win64\UE4SS.log.
function AP.mod_info_text(source)
  local dir = tostring(source or ""):gsub("^@", ""):match("^(.*)[/\\][^/\\]+$")
  if not dir then return nil end
  local win64 = dir:match("^(.*)[/\\][^/\\]+[/\\][^/\\]+[/\\][^/\\]+$")
  local sep = dir:find("/", 1, true) and "/" or "\\"
  AP.game_dir = win64 and (win64 .. sep) or nil -- (the game's Win64 folder: the game check reads the exe's size)
  return "VERSION " .. D.version .. "\nMOD_DIR " .. dir .. "\n" .. (win64 and ("UE4SS_LOG " .. win64 .. sep .. "UE4SS.log\n") or "")
end
do
  local here = debug.getinfo(1, "S")
  local text = AP.mod_info_text(here and here.source)
  if text then
    local ok = SafeFile.write_whole(AP.root .. "mod_info.txt", text, false)
    log("[report] mod_info.txt " .. (ok and "written" or "could NOT be written") .. ": " .. text:gsub("\n", "; "))
  end
end

-- (last: whatever goes wrong here, the client already knows where the log is)
Hooks.register(AP)
log("loaded. bridge root: " .. AP.root .. "; goal: " .. tostring(D.final_level) .. " (" ..
  tostring(D.game_keys[D.final_level]) .. ")")
