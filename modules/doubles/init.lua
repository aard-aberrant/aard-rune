-- Double XP / double QP: the 2XP and 2QP lights
-- at the end of status row 1 (init.lua loads this after fight/pup) -
-- "2XP 15" bright yellow / "2QP 15" bright red
-- with minutes left (rounded up), a dim label when off, always 6 columns.
-- A bonus going from off to on flashes the info pane yellow for FLASH s
-- (alerts.alert warn, titles 2XP / 2QP - its desktop notification too:
-- "2XP: Double experience for 15 minutes"). The end times are kept in
-- rune.session, so a /reload keeps the lights and its resync doesn't flash.
-- At login (and /reload) a hidden double resyncs both. A double you type
-- resyncs them too, its reply shown as it comes (
-- double QP can start with a "restore" message of no fixed form, so
-- typing double is the way to catch it); double with anything after it
-- (double hist) goes to the game as typed and doesn't touch the lights.
-- There's no GMCP for this - game text (seen in logs unless marked):
--   For the next 15 minutes experience is doubled in honor of the new superhero.
--   Double experience for 10 minutes courtesy of Daimyo.
--   [ N minutes of double exp started courtesy of ... ]       (not in a log)
--   Aardwolf rejoices in the death of another MILLION monsters.  60 min (not in a log)
--   INFO: 5 minutes of bonus experience remaining.  /  INFO: 1 minute of ...
--   INFO: Bonus experience has now expired.
--   INFO: Double experience is running ... - N minutes left.  (not in a log)
--   INFO: N minutes of double quest points remaining.         (not in a log)
--   INFO: Double quest points bonus is running ... - N minutes left. (not in a log)
--   INFO: Double quest points bonus has now expired.          (not in a log)
-- INFO lines came as text in the logs; in case they come as the GMCP info
-- channel here, comm.channel's are read too (unverified).
-- The double reply, as logged:
--   Double exp will expire in roughly 3 minutes.
--   Double exp is running in honor of Gandalf reaching superhero.
-- and, guesses: "Double exp is not currently running.", "Double
-- quest points will expire in roughly N minute(s)." (seen: "Double quest points will expire in roughly 55 minutes." then
-- "Double quest points is running to celebrate 30 years of Aardwolf!"),
-- "Double QP is not currently running." The reply is read as every line
-- starting "Double " up to the first that doesn't (hidden, with the blank
-- after - shown when you typed it).
local util = require("client.util")
local help = require("client.help")
local colors = require("client.ui.colors")
local theme = require("client.ui.theme")
-- This module's colors: theme.double.* - /theme lists them, display/theme.lua
-- changes them (client/ui/theme.lua)
theme.define("double", "2XP / 2QP (status bar)", {
  { "xp",  theme.yellow, "2XP, while on" },
  { "qp",  theme.red,    "2QP, while on" },
})
local game = require("modules.core.game")      -- on_login
local alerts = require("client.alerts")   -- the flash

local FLASH = 3
local MINS = { dxp = "Double experience for %d minutes", dqp = "Double quest points for %d minutes" }
local TITLE = { dxp = "2XP", dqp = "2QP" }

local function load(k) return tonumber(rune.session.get(k) or "") or 0 end
local ends = { dxp = load("dxp_until"), dqp = load("dqp_until") }

-- Published (client/ui/view.lua): when each bonus ends (0: not running)
local view = require("client.ui.view")
local D = view.provides("aard.doubles", "double experience / quest points", {
  ["double.xp"] = { "timestamp", "when double experience ends" },
  ["double.qp"] = { "timestamp", "when double quest points end" },
})
D.set("double.xp", ends.dxp); D.set("double.qp", ends.dqp)
local NAME = { dxp = "double.xp", dqp = "double.qp" }

local function set(k, mins)
  local now = os.time()
  if mins > 0 and ends[k] <= now then
    alerts.alert("warn", FLASH, TITLE[k], string.format(MINS[k], mins))   -- its notification too
  end
  ends[k] = mins > 0 and now + mins * 60 or 0
  rune.session.set(k .. "_until", tostring(ends[k]))
  D.set(NAME[k], ends[k])
  D.publish()
end

-- 2XP / 2QP on the status row: display/status.lua

-- The game's lines -------------------------------------------------------------


rune.trigger.starts("For the next ", function(_, ctx)
  local c = ctx.line:clean()
  local m = c:match("^For the next (%d+) minutes")
  if m and c:find("experience is doubled", 1, true) then set("dxp", tonumber(m)) end
end, { name = "doubles_superhero" })

rune.trigger.starts("Double experience for ", function(_, ctx)
  local m = ctx.line:clean():match("^Double experience for (%d+) minutes courtesy of")
  if m then set("dxp", tonumber(m)) end
end, { name = "doubles_courtesy" })

rune.trigger.contains(" minutes of double exp started courtesy of", function(_, ctx)
  local m = ctx.line:clean():match("^%[%s*(%d+) minutes of double exp started")
  if m then set("dxp", tonumber(m)) end
end, { name = "doubles_started" })

rune.trigger.exact("Aardwolf rejoices in the death of another MILLION monsters.", function()
  set("dxp", 60)
end, { name = "doubles_million" })

local function info_line(c)
  local m = c:match("^INFO: (%d+) minutes? of bonus experience remaining%.")
    or c:match("^INFO: Double experience is running .- %- (%d+) minutes left%.")
  if m then set("dxp", tonumber(m)); return end
  if c:find("^INFO: Bonus experience has now expired%.") then set("dxp", 0); return end
  m = c:match("^INFO: (%d+) minutes? of double quest points remaining%.")
    or c:match("^INFO: Double quest points bonus is running .- %- (%d+) minutes left%.")
  if m then set("dqp", tonumber(m)); return end
  if c:find("^INFO: Double quest points bonus has now expired%.") then set("dqp", 0); return end
end
rune.trigger.starts("INFO: ", function(_, ctx) info_line(ctx.line:clean()) end, { name = "doubles_info" })
rune.gmcp.on("comm.channel", function(d)
  if type(d) == "table" and d.chan == "info" and d.msg then info_line(colors.uncolor(colors.strip(d.msg))) end
end, { name = "doubles_info_chan" })

-- The login resync: a hidden double, its reply read and gagged ---------------

local reader = nil   -- on while a resync's reply is expected

local function reply_line(c)
  local m = c:match("^Double exp will expire in roughly (%d+) minute")
  if m then set("dxp", tonumber(m)); return end
  if c:find("^Double exp is not currently running") then set("dxp", 0); return end
  m = c:match("^Double quest points will expire in roughly (%d+) minute")
    or c:match("^Double QP will expire in roughly (%d+) minute")
  if m then set("dqp", tonumber(m)); return end
  if c:find("^Double QP is not currently running") or c:find("^Double quest points is not currently running") then
    set("dqp", 0)
    return
  end
end

local reader_timeout = util.slot()
local function stop()
  if reader then reader:remove(); reader = nil end
  reader_timeout.stop()
end

-- shown: a double you typed - the reply read, not hidden
local function resync(shown)
  if reader then
    if not shown then return end   -- one already waiting
    stop()                         -- yours replaces it
  end
  local seen = false
  reader = rune.trigger.starts("", function(_, ctx)
    local c = ctx.line:clean()
    -- "in honor of <name> reaching superhero." / "courtesy of ...": a
    -- "running" line's wrapped end
    if c:find("^Double ") or (seen and (c:find("^in honor of ") or c:find("^courtesy of "))) then
      seen = true
      reply_line(c)
      if not shown then return false end
      return
    end
    if not seen then return end
    -- the reply is over
    stop()
    if not shown and util.blank(c) then util.eat_blanks(c); return false end
  end, { name = "doubles_reply", priority = 5 })
  reader_timeout.start(5, stop)
  rune.send_raw("double")
end

game.on_login(function() resync(false) end)

-- TEMPORARY - remove after 2027-01-02: Aardwolf's
-- 30th-birthday restores start doubles with no fixed wording, e.g. (GMCP
-- channel, seen) "Restore: Happy Birthday Aardwolf! Time for
-- some double qpts!". A channel message starting "Restore:" that has
-- "double" in it (any case): a hidden double resyncs the lights - in a
-- fight, at its end. Cost: a text check per channel message; the
-- char.status handler only while waiting for a fight's end.
local restore_wait
rune.gmcp.on("comm.channel", function(d)
  if type(d) ~= "table" or type(d.msg) ~= "string" then return end
  local c = colors.uncolor(colors.strip(d.msg))
  if not (c:find("^%s*Restore:") and c:lower():find("double", 1, true)) then return end
  if game.state ~= 8 then resync(false); return end
  if restore_wait then return end
  restore_wait = rune.gmcp.on("char.status", function()
    if game.state == 8 then return end
    restore_wait:remove(); restore_wait = nil
    resync(false)
  end, { name = "doubles_restore_wait" })
end, { name = "doubles_restore" })
-- END TEMPORARY

rune.alias.exact("double", function(args)
  if util.trim(args) ~= "" then rune.send_raw("double " .. util.trim(args)); return end
  resync(true)
end)
help.add("double", "double", "the game's double, its reply shown - and the 2XP / 2QP lights set from it")
