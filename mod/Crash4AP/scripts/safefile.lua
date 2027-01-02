-- SAFE FILE WRITES for the bridge files. Plain Lua, no game calls: main.lua and the
-- UI files use it, and the tests run it as it is.
--
-- Every write and close is checked (a full disk, a file another program holds): a check must not count as sent when it
-- never reached the outbox, and a crash while the state file (lua_state.txt) is written must not lose it.
local F = {}

-- The lines of a file, or nil when it cannot be opened.
function F.read_lines(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local lines = {}
  for line in f:lines() do lines[#lines + 1] = line end
  f:close()
  return lines
end

-- Append one line. Returns true, or false and why. When the file does not end with a line break (an earlier write
-- that broke off half-way), a line break goes first, so the new line is never glued to the broken one (the client
-- only reads whole lines, and "LOLOC 123" would be lost).
function F.append_line(path, line)
  local lead = ""
  local r = io.open(path, "rb")
  if r then
    local size = r:seek("end")
    if size and size > 0 then
      r:seek("set", size - 1)
      if r:read(1) ~= "\n" then lead = "\n" end
    end
    r:close()
  end
  local f, err = io.open(path, "a")
  if not f then return false, err end
  local ok, werr = f:write(lead .. line .. "\n")
  local cok, cerr = f:close()
  if not ok then return false, werr end
  if not cok then return false, cerr end
  return true
end

-- Write a whole file without ever leaving a half-written one in its place: the new text goes to <path>.tmp first
-- (every write and the close checked), and only then takes the old file's place. Windows cannot rename onto an existing
-- file, so the old one is moved away first (<path>.old); if the last step fails it is put back.
-- is_whole (optional, for the state file): is_whole(text) says whether a file's text is complete. A complete old file is
-- then kept as <path>.bak, which is used when the real one is missing or cut short. A damaged one never takes the place
-- of a good backup, and the backup stays until the new file is in place.
-- Returns true, or false and why (the old file is then still there).
function F.write_whole(path, text, is_whole)
  local tmp, aside = path .. ".tmp", path .. ".old"
  local f, err = io.open(tmp, "w")
  if not f then return false, err end
  local ok, werr = f:write(text)
  local cok, cerr = f:close()
  if not (ok and cok) then
    os.remove(tmp)
    return false, werr or cerr
  end
  local keep = false
  local old = is_whole and io.open(path, "r")
  if old then
    keep = is_whole(old:read("*a") or "")
    old:close()
  end
  os.remove(aside)
  local moved = os.rename(path, aside) -- nil when there was no file yet
  local rok, rerr = os.rename(tmp, path)
  if not rok then
    if moved then os.rename(aside, path) end -- put the old one back
    os.remove(tmp)
    return false, rerr
  end
  if moved and keep then
    os.remove(path .. ".bak")
    os.rename(aside, path .. ".bak")
  else
    os.remove(aside)
  end
  return true
end

return F
