-- Rune's /log, wrapped (require("client.log")): where its files go, the
-- path copied at the end, and log.open published (REC on the status bar).
--
-- /log's files (Rune's /log start [raw] [file]): in util.state_dir's
-- userlogs/ (~/.local/state/rune/userlogs), not Rune's config_dir/logs.
-- The path is taken as if userlogs/ were the root (a chroot): "/tmp/x"
-- and "tmp/x" both give userlogs/tmp/x.log, "~/y" userlogs/y.log, and ".."
-- goes up only as far as userlogs/ ("../../etc/passwd" is
-- userlogs/etc/passwd.log). "\\" splits as "/" does; leading dots go from
-- every part (no hidden files). No name left: <date>_<time>.log; .log
-- added if the name has no extension; says whether the file is new or
-- being appended to (Rune opens it to append). The folder must exist - Rune's Go
-- side would make it, so a missing one is refused here first, an error
-- /log shows. Rune's /log calls rune.log.start, so wrapping it covers both.
-- At /log stop, the file's path goes to the clipboard, to paste where it's
-- wanted.
--
-- /log minimap [on|off] (bare: toggle): an open /log gets each minimap too,
-- whole, as the game sent it - Rune's log leaves it out, as the block is
-- hidden (modules/minimap). Colors in a raw log only (/log start raw).
-- Nothing in a comms-only one. On stays on across /reload (rune.session),
-- off when Rune quits.
local util = require("client.util")
local colors = require("client.ui.colors")
local view = require("client.ui.view")

local LOG = view.provides("rune.log", "Rune's /log", {
  ["log.open"] = { "boolean", "a /log file is open" },
})
LOG.set("log.open", rune.log.status() ~= nil)

local log_start = rune.log.start
function rune.log.start(path, opts)
  local parts = {}
  for part in tostring(path or ""):gmatch("[^/\\]+") do
    if part == ".." then
      parts[#parts] = nil
    elseif not (part == "~" and #parts == 0) then
      local p = part:gsub("^%.+", "")
      if p ~= "" then parts[#parts + 1] = p end
    end
  end
  if #parts == 0 then parts[1] = os.date("%Y-%m-%d_%H-%M-%S") end
  if not parts[#parts]:find(".", 1, true) then parts[#parts] = parts[#parts] .. ".log" end
  local rel = table.concat(parts, "/")   -- what the message shows: the path under userlogs/
  local file = table.remove(parts)
  local dir = util.state_dir .. "/userlogs" .. (parts[1] and ("/" .. table.concat(parts, "/")) or "")
  if not util.dir_exists(dir) then return nil, dir .. " doesn't exist - make it first (mkdir -p)." end
  local path = dir .. "/" .. file
  local fh = io.open(path, "r")
  if fh then fh:close() end
  local ok, err = log_start(path, opts)
  if ok then LOG.set("log.open", true); LOG.publish() end
  if ok then util.say("[log] " .. (fh and "appending to the existing " or "new file ") .. "userlogs/" .. rel .. ".") end
  return ok, err
end

-- rune.log.stop is what /log stop calls, so wrapping it covers it
local log_stop = rune.log.stop
function rune.log.stop()
  local path = rune.log.status()
  local ok = log_stop()
  if ok then LOG.set("log.open", rune.log.status() ~= nil); LOG.publish() end
  if ok and path then
    rune.clipboard.set(path)
    util.say("[log] path copied to the clipboard.")
  end
  return ok
end

-- The minimap -----------------------------------------------------------------

local M = {}
local MINIMAP = "log_minimap"   -- rune.session: "1" while on

-- modules/minimap/init.lua: each map block's lines (raw) and its room
function M.minimap(lines, room)
  if not rune.session.get(MINIMAP) or not rune.log.status()
    or rune.session.get("log_comms_only") then return end   -- modules/comms/init.lua's
  local raw = rune.session.get("log_raw")   -- as Rune's own log hooks read it
  rune.log.write(string.format("<MAPSTART> room %s %s", tostring(room), os.date("%H:%M:%S")))
  for _, l in ipairs(lines) do rune.log.write(raw and l.raw or colors.strip(l.raw)) end
  rune.log.write("<MAPEND>")
end

-- /log, wrapped for "minimap"; the rest goes on to Rune's
-- (modules/comms/init.lua wraps this one for "start comms")
local rune_log = rune.command.get("log")
rune_log = rune_log and rune_log:action()
if rune_log then
  rune.command.add("log", function(args)
    local sub, arg = (args or ""):match("^%s*(%S*)%s*(.-)%s*$")
    if sub ~= "minimap" then rune_log(args); return end
    if arg ~= "" and arg ~= "on" and arg ~= "off" then util.warn("[log] /log minimap [on|off]"); return end
    local on = arg == "on" or (arg == "" and not rune.session.get(MINIMAP))
    if on then rune.session.set(MINIMAP, "1") else rune.session.delete(MINIMAP) end
    util.say("[log] minimaps " .. (on and "go into the log." or "stay out of the log.")
      .. (on and not rune.log.status() and " No log is open: /log start raw <file> keeps their colors." or "")
      .. (on and rune.log.status() and not rune.session.get("log_raw") and " This log isn't raw: no colors." or ""))
  end, "Log the session to a file (/log start [raw] [file], /log stop); /log minimap [on|off]: the minimaps too")
end

return M
