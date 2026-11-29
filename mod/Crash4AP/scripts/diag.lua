-- THE SHARED TABLE of the game-side mod: every file (diagnostics.lua and the files it loads) adds its functions and
-- settings to this one table, so they can call each other as Diag.<name>. (Lua's require returns the same table to
-- every file that asks for it.)
local Diag = {}

-- The mod's own test keys (F2..F9, F11): like RegisterKeyBind, but they do nothing while the player is typing in
-- one of our text boxes (the connect box sets Diag.typing), so a stray key press there never runs a test.
Diag.typing = false
function Diag.test_key(key, fn)
  return RegisterKeyBind(key, function()
    if Diag.typing then return end
    fn()
  end)
end

return Diag
