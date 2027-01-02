-- Shared by the tests/lua/load_*.lua files (run by tools/lua_check.py, each in its own Lua): loads the whole mod (main.lua ->
-- hooks.lua -> core.lua and the rest) with stand-ins for the UE4SS API, then runs its set-up, the 2 s loops, the "game
-- flow created" events of a level and of the map, and the delayed callbacks they start. The game objects do not exist
-- here (every search finds nothing), so these tests cannot show what the mod does in game; they catch errors in the code
-- paths themselves: a call to a missing function, arithmetic on nil, a module that does not load.
-- arg[1] = the scripts folder, arg[2] = this folder. What is shared is global here (check, delayed, hooks ...); each test file
-- ends with finish().
scripts = arg[1]
package.path = scripts .. "/?.lua;" .. package.path

-- make a folder (never with "2>nul": on Linux that writes a real file named nul, which Windows cannot check out)
function make_dir(path)
  if package.config:sub(1, 1) == "\\" then os.execute('mkdir "' .. path .. '"') else os.execute('mkdir -p "' .. path .. '"') end
end
local fails = 0
function temp_name() local n = os.tmpname(); os.remove(n); return n end
function check(cond, msg) print((cond and "ok  : " or "FAIL: ") .. msg); if not cond then fails = fails + 1 end end

-- ---------------------------------------------------------------- UE4SS stand-ins
loops, delayed, notify, hooks, keys = {}, {}, {}, {}, {}
errors = {}
function guard(where, fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then errors[#errors + 1] = where .. ": " .. tostring(err) end
end
LoopAsync = function(ms, fn) loops[#loops + 1] = fn end
ExecuteInGameThread = function(fn) guard("game thread", fn) end
ExecuteWithDelay = function(ms, fn) delayed[#delayed + 1] = fn end
ExecuteAsync = function(fn) delayed[#delayed + 1] = fn end
NotifyOnNewObject = function(cls, fn) notify[cls] = fn end
RegisterHook = function(path, fn) hooks[path] = fn; return 1, 2 end
RegisterKeyBind = function(...) keys[#keys + 1] = { ... } end
FindFirstOf = function() return nil end
FindAllOf = function() return nil end
FindObject = function() return nil end
-- objects found by name (StaticFindObject): stand-ins put themselves here with test_object(path, obj)
test_objects = {}
StaticFindObject = function(path) return test_objects[path] end
function test_object(path, o)
  o.GetFullName = function() return "TestClass " .. path end
  test_objects[path] = o
  return o
end
-- The game deletes an object: it is not found by name any more, and whoever kept it and asks it anything breaks the crash
-- rule (in the game that can be a crash). Noted in `touched`, as the mod's own pcalls would hide an error.
touched = {}
function delete_object(path)
  local o = test_objects[path]
  test_objects[path] = nil
  for k in pairs(o) do o[k] = nil end
  setmetatable(o, { __index = function(_, k)
    touched[#touched + 1] = path .. "." .. tostring(k)
    error("a deleted object was asked for " .. tostring(k))
  end })
end
StaticConstructObject = function() return nil end
ForEachUObject = function() end
FName = function(s) return s end
FText = function(s) return s end
local enum = { __index = function(_, k) return k end }
Key = setmetatable({}, enum)
ModifierKey = setmetatable({}, enum)

-- a game object stand-in: any field is another stand-in, any method call returns nil
function fake(name)
  local o = {}
  return setmetatable(o, { __index = function(_, k)
    if k == "GetFullName" then return function() return name end end
    if k == "IsValid" then return function() return true end end
    return function() return nil end
  end })
end

function run_delayed(rounds)
  for _ = 1, rounds do
    local now = delayed
    delayed = {}
    for _, fn in ipairs(now) do guard("delayed callback", fn) end
    if #delayed == 0 then return end
  end
end

-- ---------------------------------------------------------------- load
-- main.lua writes mod_info.txt while it loads: into a temporary folder, never next to the project's files (Linux has no
-- LOCALAPPDATA) or into the real one of the person who runs the tests (Windows)
local real_getenv, bridge_parent = os.getenv, temp_name()
os.getenv = function(name) return name == "LOCALAPPDATA" and bridge_parent or real_getenv(name) end
load_ok, load_error = pcall(require, "main")
bound_at_load, loops_at_load, hooked_at_load = #keys, #loops, next(hooks) ~= nil

-- ---------------------------------------------------------------- run the moving parts once
-- the mod's bridge folder: a temporary one (on Linux there is no LOCALAPPDATA, and the loops write files such as the
-- game's heartbeat game.txt; it must never land in the repository)
do
  local root = temp_name() .. "_root/"
  make_dir(root)
  if require("diag").AP then require("diag").AP.root = root end
end
-- in the order of their names: pairs() gives another order on every run, and what was called last would differ
local function in_order(t, fn)
  local names = {}
  for name in pairs(t) do names[#names + 1] = name end
  table.sort(names)
  for _, name in ipairs(names) do fn(name, t[name]) end
end
for i = 1, 3 do for _, fn in ipairs(loops) do guard("loop", fn) end end
in_order(notify, function(cls, fn)
  guard("notify " .. cls, fn, fake("LavaSPGameFlow /L057/Maps/L057_MASTER.L057_MASTER:PersistentLevel.LavaSPGameFlow_1"))
end)
run_delayed(6)
for _, fn in ipairs(loops) do guard("loop", fn) end
in_order(notify, function(cls, fn)
  guard("notify " .. cls, fn, fake("BP_GameFlow_MapCrash_C /L111/Maps/L111_MASTER.L111_MASTER:PersistentLevel.Map_1"))
end)
run_delayed(6)
for _, fn in ipairs(loops) do guard("loop", fn) end
in_order(hooks, function(path, fn) guard("hook " .. path, fn, fake("self")) end)
run_delayed(6)
-- (the hooks above also started and finished a time trial)
require("diag").tt_active, require("diag").tt_completed = false, false

-- errors the mod's own error handling caught from here on (util.lua, guard): a test fails on them too. The set-up
-- above calls every hook with an empty stand-in, where errors are normal.
caught = {}
local set_report = require("util").set_report_error -- (nil in a mod before 1.0.4: tools/compare_visit.py runs those too)
if set_report then set_report(function(text) caught[#caught + 1] = text end) end

function finish()
  check(#errors == 0, "no errors outside the mod's own error handling (" .. #errors .. ")")
  for i = 1, math.min(#errors, 15) do print("      " .. errors[i]) end
  check(#caught == 0, "no error inside a step of the mod (" .. #caught .. ")")
  for i = 1, math.min(#caught, 15) do print("      " .. caught[i]) end
  check(#touched == 0, "no deleted game object was touched (" .. #touched .. ")")
  for i = 1, math.min(#touched, 15) do print("      " .. touched[i]) end
  os.exit(fails == 0 and 0 or 1)
end
