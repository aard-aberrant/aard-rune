-- /alarm (require("client.alarm")): one alarm.
--   /alarm <time> <message>  time: 5m30, 5m30s, 5m, 45 or 45s
--   /alarm / /alarm check    time left
--   /alarm clear             cancel it
-- When it runs out the message shows in the main window and the info pane
-- flashes it black on red for FLASH seconds, with a beep (alerts.alert crit,
-- title ALARM - its desktop notification "ALARM: <message>" too).
-- Nothing shows while it counts down. A running alarm survives /reload, not a restart
-- (rune.session, via util.keep - no disk).

local util = require("client.util")
local alerts = require("client.alerts")   -- the alert

local say, warn = util.say, util.warn

local FLASH = 10
local KEY = "alarm"
local t       -- { ends, msg } while counting down
local due = util.slot()   -- the countdown's end

local function store(v)
  util.keep(KEY, v)
end

local function mmss(secs)
  local m, s = math.floor(secs / 60), secs % 60
  return m > 0 and (m .. "m" .. s .. "s") or (s .. "s")
end

local function fire()
  if not t then return end
  local msg = t.msg
  t = nil
  store(false)
  util.err("[alarm] " .. msg)
  alerts.alert("crit", FLASH, "ALARM", msg)   -- its notification too
end

local function start(ends, msg)
  t = { ends = ends, msg = msg }
  store({ ends = ends, msg = msg })
  due.start(math.max(0, ends - os.time()), fire)
end

rune.command.add("alarm", function(args)
  local text = util.trim(args)
  if text == "" or text == "check" then
    if not t then say("[alarm] none set."); return end
    say("[alarm] " .. mmss(math.max(0, t.ends - os.time())) .. " left: " .. t.msg)
    return
  end
  if text == "clear" then
    local shown = alerts.clear("ALARM")   -- the alert, if it's up
    if not t and not shown then say("[alarm] none set."); return end
    due.stop()
    t = nil
    store(false)
    say("[alarm] cleared.")
    return
  end
  local when, msg = text:match("^(%S+)%s+(.+)$")
  local secs
  if when then
    local m, s = when:match("^(%d+)m(%d*)s?$")
    if m then secs = tonumber(m) * 60 + (tonumber(s) or 0)
    else secs = tonumber(when:match("^(%d+)s?$")) end
  end
  if not secs or secs <= 0 then
    warn("[alarm] /alarm <5m30 | 5m | 45> <message>, /alarm check, /alarm clear.")
    return
  end
  start(os.time() + secs, msg)
  say("[alarm] " .. mmss(secs) .. ": " .. msg)
end, "one alarm: /alarm <5m30 | 5m | 45s> <message> (it flashes on the info pane when the time is up), /alarm (time left), /alarm clear")

-- An alarm that was set before /reload
local saved = util.kept(KEY)
if type(saved) == "table" and tonumber(saved.ends) and saved.msg then
  start(tonumber(saved.ends), saved.msg)
end
