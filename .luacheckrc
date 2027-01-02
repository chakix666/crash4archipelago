-- luacheck, a linter for Lua: unused and shadowed names, values that are set and never read. Run: luacheck mod
-- (undefined names are tools/lua_check.py's job, with UE4SS's own functions)
std = "lua54"
global = false
max_line_length = false
unused_args = false -- (hooks get arguments by position; naming them all says what they are)
