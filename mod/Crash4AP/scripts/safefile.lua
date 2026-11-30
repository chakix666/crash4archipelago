-- SAFE FILE WRITES for the bridge files (code review 2026-11-29, round 5). Plain Lua, no game calls: main.lua and the
-- UI files use it, and the tests run it as it is.
--
-- Before, the mod opened a file, wrote, closed it and said "done" without checking that the write or the close
-- worked (a full disk, a file another program holds). A check could then be marked as sent although it never
-- reached the outbox, and the state file (lua_state.txt) was emptied before the new one was written, so a crash at
-- that moment lost it.
local F = {}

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
-- (every write and the close checked), and only then takes the old file's place. keep_backup: the old file is kept
-- as <path>.bak (the state file: loaded when the real one is missing or cut short). Windows cannot rename onto an
-- existing file, so the old one is moved away first; if the last step fails it is put back.
-- Returns true, or false and why (the old file is then still there).
function F.write_whole(path, text, keep_backup)
  local tmp = path .. ".tmp"
  local f, err = io.open(tmp, "w")
  if not f then return false, err end
  local ok, werr = f:write(text)
  local cok, cerr = f:close()
  if not (ok and cok) then
    os.remove(tmp)
    return false, werr or cerr
  end
  local aside = path .. (keep_backup and ".bak" or ".old")
  os.remove(aside)
  local moved = os.rename(path, aside) -- nil when there was no file yet
  local rok, rerr = os.rename(tmp, path)
  if not rok then
    if moved then os.rename(aside, path) end -- put the old one back
    os.remove(tmp)
    return false, rerr
  end
  if not keep_backup then os.remove(aside) end
  return true
end

return F
