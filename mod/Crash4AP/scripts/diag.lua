-- THE SHARED TABLE of the game-side mod: every file (diagnostics.lua and the files it loads) adds its functions and
-- settings to this one table, so they can call each other as Diag.<name>. (Lua's require returns the same table to
-- every file that asks for it.)
local Diag = {}

-- DEVELOPER MODE: off for players. The test keys (F3..F9, F11), the debug panel file and
-- the made-up test locks only work when %LOCALAPPDATA%\Crash4AP\dev_mode.txt exists when the game starts (any
-- content; delete it and restart the game to switch back). F1 (connect) and F2 (chat) always work.
Diag.dev_mode = false
Diag.DEV_MODE_FILE = "dev_mode.txt"
function Diag.dev_mode_load(root)
  local f = root and io.open(root .. Diag.DEV_MODE_FILE, "r")
  Diag.dev_mode = f ~= nil
  if f then f:close() end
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

-- THE SAVE MANAGER (Branch 3, item 2): one game object for the whole game session. Searching for it (FindFirstOf)
-- costs ~28 ms, and the mod did that in many places on every level and map change (the owner's log: "unlocks 28",
-- "save items 30" in each return to the map). Found once and kept while it is valid; forgotten at the main menu,
-- where another save may be loaded (Diag.save_may_change).
function Diag.save_manager()
  local sm, ok = Diag.save_mgr, false
  pcall(function() ok = sm ~= nil and sm:IsValid() end)
  if ok then return sm end
  sm = FindFirstOf("LavaSaveManager")
  pcall(function() ok = sm ~= nil and sm:IsValid() end)
  Diag.save_mgr = ok and sm or nil
  return Diag.save_mgr
end

return Diag
