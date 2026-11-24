-- Crash4AP: Archipelago bridge for Crash Bandicoot 4 (UE4SS Lua mod).
--
-- This file does the parts that do NOT depend on Crash 4's internals:
--   * talk to the Python client through the bridge folder (see client.py)
--   * remember which items were already applied, across game restarts
--   * expose AP.check_* / AP.goal / AP.died for the game hooks to call
-- The parts that DO depend on the game (which function fires when a level is
-- cleared, how to add a life, ...) live in hooks.lua and are still to be found.

local D = require("generated_data")
local Hooks = require("hooks")

local AP = {}
AP.root = (os.getenv("LOCALAPPDATA") or ".") .. "\\Crash4AP\\"
AP.dir = nil              -- seed folder currently in use
AP.applied = 0            -- ITEM lines already applied
AP.deaths_applied = 0
AP.received = { pass = {}, mask = {} }  -- what the player owns (for gating)
AP.sent = {}              -- location ids already written to the outbox
AP.last_active = nil

-- QUIET MODE: writing a log line costs real time (the UE4SS console is slow), so the chatty per-move
-- debug tags are skipped while AP.quiet is on. Errors and "[time]" lines are always written.
AP.quiet = true
local noisy = { "[cam]", "[lock]", "[overlay]", "[panel]", "[top]", "[title]", "[lockspecial]", "[shuffle]", "probe:" }
local function log(msg)
  msg = tostring(msg)
  if AP.quiet then
    for _, tag in ipairs(noisy) do
      if msg:sub(1, #tag) == tag then return end
    end
  end
  print("[Crash4AP] " .. msg .. "\n")
end
AP.log = log

local function read_lines(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local lines = {}
  for line in f:lines() do lines[#lines + 1] = line end
  f:close()
  return lines
end

local function append_line(path, line)
  local f = io.open(path, "a")
  if not f then log("cannot write " .. path); return false end
  f:write(line .. "\n")
  f:close()
  return true
end

-- ---------------------------------------------------------------- state --
local function state_path() return AP.dir .. "lua_state.txt" end

local function load_state()
  AP.applied, AP.deaths_applied, AP.sent = 0, 0, {}
  AP.received = { pass = {}, mask = {} }
  for _, line in ipairs(read_lines(state_path()) or {}) do
    local k, v = line:match("^(%S+)%s+(%d+)$")
    if k == "APPLIED" then AP.applied = tonumber(v)
    elseif k == "DEATHS" then AP.deaths_applied = tonumber(v)
    elseif k == "SENT" then AP.sent[tonumber(v)] = true end
  end
end

local function save_state()
  local f = io.open(state_path(), "w")
  if not f then return end
  f:write("APPLIED " .. AP.applied .. "\nDEATHS " .. AP.deaths_applied .. "\n")
  for id in pairs(AP.sent) do f:write("SENT " .. id .. "\n") end
  f:close()
end

-- ------------------------------------------------------------ game -> AP --
local function location_id(level_index, kind)
  return D.location_base + level_index * 100 + kind
end

local level_by_name = {}
for _, lv in ipairs(D.levels) do level_by_name[lv.name] = lv end

local function send_location(id)
  if not AP.dir or AP.sent[id] or AP.suppress_checks then return end
  AP.sent[id] = true
  append_line(AP.dir .. "outbox.txt", "LOC " .. id)
  save_state()
  log("check " .. id)
end

-- Called by hooks.lua. level = level name exactly as in data.py.
function AP.check_clear(level, n_verted)
  local lv = level_by_name[level]
  if not lv then return log("unknown level " .. tostring(level)) end
  send_location(location_id(lv.index, n_verted and D.kind.nv_clear or D.kind.clear))
end

-- objective = one of the names in D.gem_kinds, e.g. "All Crates"
function AP.check_gem(level, objective, n_verted)
  local lv = level_by_name[level]
  local kind = D.gem_kinds[objective]
  if not lv or not kind then return log("unknown gem " .. tostring(level) .. "/" .. tostring(objective)) end
  send_location(location_id(lv.index, n_verted and (D.nv_gem_offset + kind) or kind))
end

function AP.check_tape(level)
  local lv = level_by_name[level]
  if not lv then return log("unknown level " .. tostring(level)) end
  send_location(location_id(lv.index, D.kind.tape))
end

function AP.goal()
  if AP.dir then append_line(AP.dir .. "outbox.txt", "GOAL"); log("goal!") end
end

function AP.died()
  if AP.dir and not AP.suppress_death_report then
    append_line(AP.dir .. "outbox.txt", "DEATH")
  end
end

-- ------------------------------------------------------------ AP -> game --
local function apply_item(code)
  local item = D.items[code]
  if not item then return log("unknown item id " .. tostring(code)) end
  log("received " .. item.name)
  if item.kind == "pass" then AP.received.pass[item.name] = true
  elseif item.kind == "mask" then AP.received.mask[item.name] = true
  else
    -- filler / trap: touches live game state, so it runs on the game thread
    ExecuteInGameThread(function() Hooks.apply_effect(item, AP) end)
  end
end

local function poll()
  -- 1. which seed is active?
  local active = (read_lines(AP.root .. "active.txt") or {})[1]
  if not active or active == "" then return end
  if active ~= AP.last_active then
    AP.last_active = active
    AP.dir = AP.root .. active .. "\\"
    load_state()
    log("using seed folder " .. active .. " (already applied " .. AP.applied .. " items)")
  end

  -- 2. apply new inbox lines
  local lines = read_lines(AP.dir .. "inbox.txt")
  if not lines then return end
  local changed = false
  for _, line in ipairs(lines) do
    local idx, code = line:match("^ITEM (%d+) (%d+)$")
    if idx and tonumber(idx) >= AP.applied then
      apply_item(tonumber(code))
      AP.applied = tonumber(idx) + 1
      changed = true
    end
    local n = line:match("^DEATHS (%d+)$")
    if n and tonumber(n) > AP.deaths_applied then
      AP.deaths_applied = tonumber(n)
      changed = true
      ExecuteInGameThread(function()
        AP.suppress_death_report = true       -- don't echo a DeathLink back out
        Hooks.kill_player(AP)
      end)
    end
  end
  if changed then save_state() end
end

LoopAsync(2000, function()
  local ok, err = pcall(poll)
  if not ok then log("poll error: " .. tostring(err)) end
  return false -- keep looping
end)

Hooks.register(AP)
log("loaded. bridge root: " .. AP.root)
