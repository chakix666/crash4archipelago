-- THE SHARED TABLE of the game-side mod: every file (diagnostics.lua and the files it loads) adds its functions and
-- settings to this one table, so they can call each other as Diag.<name>. (Lua's require returns the same table to
-- every file that asks for it.)
return {}
