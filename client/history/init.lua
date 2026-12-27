-- Command history across restarts (require("client.history")). Rune keeps
-- the last 10,000 commands (Up/Down) and they survive a /reload, but not
-- quitting Rune - there's no history file. So it's kept in history.log in
-- util.state_dir (~/.local/state/rune). The folder isn't made: missing,
-- each save is an error.
--   history.size(n)   keep the last n (at most 10,000, Rune's own limit);
--                     0: off - nothing read or written, the file left as
--                     it is. The first call starts it: init.lua makes it
--                     at load from modules.lua's history setting; a later
--                     call changes n (a smaller n trims the file at the next
--                     save)
-- Read at the start (only into an empty history - after a /reload it's
-- still there). Once a minute the lines typed since are appended; before a
-- /reload and at a disconnect the whole file is rewritten from Rune's
-- history. Rune has no hook for quitting, so at worst the last minute is
-- lost.
-- One command a line, with \ and newlines escaped (a multi-line entry).
-- Everything you type, as plain text - outside the repo; never a line typed
-- while the game hides input (a password: context.hidden).

local util = require("client.util")

local history = {}

local FILE = util.state_dir .. "/history.log"
local MAX = 10000   -- Rune's own limit
local keep = 0      -- 0: off

local function esc(s) return (s:gsub("\\", "\\\\"):gsub("\n", "\\n")) end
local function unesc(s)
  return (s:gsub("\\(.)", function(c) return c == "n" and "\n" or c end))
end

-- The lines typed since the last write, from Rune's input hook (each line
-- as it runs, after history expansion). The minute's save appends them, so
-- it never copies the whole history out of Go: that copy and a rewrite of
-- 10,000 lines cost ~56 ms live (/profile); an append, well
-- under 1 ms. The full rewrite, from Rune's own history, comes before a
-- /reload and at a disconnect, and puts right the small ways the appended
-- lines can differ from it: a multi-line submission is one entry in Rune
-- and separate lines here; a repeat Rune doesn't keep, or a line another
-- hook drops, is here (Rune drops a repeat again on load)
local pending = {}
local dirty = false   -- typed since the last full rewrite
local trim = false    -- the file holds more than keep: the next save rewrites it
local lines_in_file = 0

local function rewrite()
  if keep == 0 or (not dirty and not trim) then return end
  local h = rune.history.get()
  if util.write_file(FILE, function(fh)
    for i = math.max(1, #h - keep + 1), #h do
      local ok, err = fh:write(esc(h[i]), "\n")
      if not ok then return nil, err end
    end
    return true
  end, "[history]") then
    pending, dirty, trim, lines_in_file = {}, false, false, math.min(#h, keep)
  end
end

local function append()
  if keep == 0 then return end
  if trim then rewrite(); return end
  if not pending[1] then return end
  if util.append_log("history.log", table.concat(pending, "\n"), "[history]") then
    lines_in_file = lines_in_file + #pending
    pending = {}
    trim = lines_in_file > keep   -- grown past it (appends with no rewrite between runs)
  end
end

-- (a read error mustn't stop init.lua: everything after this file would be missing)
local function read()
  if #rune.history.get() > 0 then return end
  local fh = io.open(FILE, "r")
  if not fh then return end
  local ok, err = pcall(function()   -- the last keep lines
    local t = {}
    for l in fh:lines() do if l ~= "" then t[#t + 1] = l end end
    lines_in_file = #t
    for i = math.max(1, #t - keep + 1), #t do rune.history.add(unesc(t[i])) end
  end)
  fh:close()
  if not ok then util.err("[history] can't read " .. FILE .. ": " .. tostring(err)) end
end

local started = false
local function start()
  started = true
  read()
  rune.hooks.on("input", function(text, ctx)
    -- hidden: the game is hiding what you type (a password) - Rune keeps it
    -- out of its own history too
    if keep > 0 and type(text) == "string" and not (ctx and ctx.hidden) then
      pending[#pending + 1] = esc(text)
      dirty = true
    end
  end, { name = "history_typed" })
  rune.timer.every(60, append, { name = "history_save" })
  rune.hooks.on("reloading", rewrite, { name = "history_save_reload" })
  rune.hooks.on("disconnected", rewrite, { name = "history_save_disconnect" })
end

function history.size(n)
  n = math.floor(tonumber(n) or MAX)
  keep = math.max(0, math.min(n, MAX))
  if keep == 0 then pending, dirty = {}, false; return end
  if not started then start() end
  trim = lines_in_file > keep
end

return history
