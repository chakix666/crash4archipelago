-- THE SHARED TABLE of the game-side mod: every file (diagnostics.lua and the files it loads) adds its functions and
-- settings to this one table, so they can call each other as Diag.<name>. (Lua's require returns the same table to
-- every file that asks for it.)
local Diag = {}

-- DEVELOPER MODE: off for players. The test keys (F4..F9, Ctrl+O), the debug panel file and
-- the made-up test locks only work when %LOCALAPPDATA%\Crash4AP\dev_mode.txt exists when the game starts (any
-- content; delete it and restart the game to switch back). F1 (connect) and F2 (chat) always work.
Diag.dev_mode = false
Diag.DEV_MODE_FILE = "dev_mode.txt"
-- TEST SWITCHES (developer mode only; slow starts research 2026-12-12): %LOCALAPPDATA%\Crash4AP\test_off.txt lists
-- parts of the mod to switch off for a test, one word each: "hold" (the map start-up hold), "widgets" (the mod's
-- watch on every new UI widget). Read when the game starts.
Diag.test_off = {}
function Diag.dev_mode_load(root)
  local f = root and io.open(root .. Diag.DEV_MODE_FILE, "r")
  Diag.dev_mode = f ~= nil
  if f then f:close() end
  Diag.test_off = {}
  local t = Diag.dev_mode and root and io.open(root .. "test_off.txt", "r")
  if t then
    for word in (t:read("a") or ""):gmatch("%a+") do Diag.test_off[word:lower()] = true end
    t:close()
  end
  return Diag.dev_mode
end

-- The mod's own test keys: like RegisterKeyBind, but only in developer mode, and they do nothing while the player
-- is typing in one of our text boxes (the boxes set Diag.typing), so a stray key press there never runs a test.
-- Returns false (nothing registered) outside developer mode.
Diag.typing = false
-- mods (optional): modifier keys, e.g. { ModifierKey.CONTROL } for Ctrl + key
function Diag.test_key(key, fn, mods)
  if not Diag.dev_mode then return false end
  local function run()
    if Diag.typing then return end
    fn()
  end
  if mods then return RegisterKeyBind(key, mods, run) end
  return RegisterKeyBind(key, run)
end

-- THE SAVE MANAGER (Branch 3, item 2): searching for it (FindFirstOf) costs ~28 ms, and the mod did that in many
-- places on every level and map change (the owner's log: "unlocks 28", "save items 30"). Its NAME is kept, and it is
-- looked up by that name for every use (StaticFindObject, a direct lookup): the rule in docs/FINDING_HOOKS.md, never
-- keep a game object itself. Keeping the object crashed the game when leaving a level (owner's test 2026-12-11,
-- UE4SS+87a0d4, the same crash as the kept finish line in Branch 1). The name is forgotten at the main menu, where
-- another save may be loaded (Diag.save_may_change). A new search is logged once per name found.
function Diag.save_manager()
  local path = Diag.save_mgr_path
  if path then
    local sm, ok
    pcall(function() sm = StaticFindObject(path) end)
    pcall(function() ok = sm ~= nil and sm:IsValid() end)
    if ok then return sm end
  end
  local sm, ok, full = FindFirstOf("LavaSaveManager"), false, nil
  pcall(function() ok = sm ~= nil and sm:IsValid() end)
  if not ok then Diag.save_mgr_path = nil; return nil end
  pcall(function() full = sm:GetFullName() end)
  Diag.save_mgr_path = full and full:match("^%S+%s+(.+)$") or nil
  if Diag.AP and Diag.AP.log and Diag.save_mgr_path ~= path then
    Diag.AP.log("[save] save manager found by a search: " .. tostring(Diag.save_mgr_path))
  end
  return sm
end

return Diag
