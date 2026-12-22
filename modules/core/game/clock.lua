-- The game's hour (require("modules.core.game.clock")), for TCK
-- (widgets/tck.lua): 0 to 23, read from the time command's reply and one
-- on at each tick (GMCP comm.tick).
--   time        the game's time; its reply shows as it comes, and is read
-- At login, while the hour isn't known, a quiet time goes out: its lines
-- are hidden (all but the blank before them). The reply read:
--   *  It is 6am in the daytime of the 50th day of the Season of Song, ...
--   *  It is the year of Balance.
--   For offline time information, see 'realtime'.
-- (12am is 0, 12pm 12; "midnight" and "noon" too.) The hour is kept in
-- rune.session, so a /reload keeps it and asks for nothing; a disconnect
-- forgets it (ticks go by unseen), so the next login asks again.
-- Published to the display engine as module aard.clock: clock.hour, nil
-- until read.
-- Cost: one addition per tick. The reply's reader is a disabled group:
-- nothing per line except while a time reply is out (10 s at most).
local util = require("client.util")
local view = require("client.ui.view")
local game = require("modules.core.game")   -- on_login

local V = view.provides("aard.clock", "the game's hour, from time and comm.tick", {
  ["clock.hour"] = { "number", "the game's hour, 0 to 23 (time; one on each tick)" },
})

local KEY = "game_hour"
local SECS = 10
local hour = tonumber(rune.session.get(KEY) or nil)

local function set(h)
  hour = h
  rune.session.set(KEY, h and tostring(h) or "")
  V.set("clock.hour", h)
  V.publish()
end
if hour then V.set("clock.hour", hour); V.publish() end

rune.gmcp.on("comm.tick", function()
  if hour then set((hour + 1) % 24) end
end, { name = "clock_tick", priority = 2 })

rune.hooks.on("disconnected", function() set(nil) end, { name = "clock_forget" })

-- The hour in a reply line ("*  It is 6am in the daytime ..."), or nil
local WORDS = { midnight = 0, noon = 12 }
local function read(clean)
  local n, ap = clean:match("^%s*%*%s+It is (%d+)%s*([ap]m)[%s%.,]")
  if n then
    local h = tonumber(n) % 12
    return ap == "pm" and h + 12 or h
  end
  local w = clean:match("^%s*%*%s+It is (%a+)[%s%.,]")
  return w and WORDS[w:lower()]
end

-- The reply's reader: on from the time sent to the closing line
local cur   -- { quiet, seen } while a reply is out
local g = util.group(false)
local timer = util.slot()
local function finish() g.set(false); timer.stop(); cur = nil end

g.add("starts", "", function(_, ctx)
  local c = cur
  if not c then return end
  local clean = ctx.line:clean()
  local h = read(clean)
  if h then
    c.seen = true
    set(h)
    if c.quiet then return util.hide(ctx) end
    return
  end
  if not c.seen then return end
  if clean:find("^For offline time information") then
    finish()
    if c.quiet then return util.hide(ctx) end
    return
  end
  -- quiet: the reply's other lines ("*  It is the year of ...", blanks),
  -- nothing else that comes meanwhile
  if c.quiet and (util.trim(clean) == "" or clean:match("^%s*%*")) then return false end
end, { name = "clock_reader" })

local function ask(cmd, quiet)
  cur = { quiet = quiet }
  g.set(true)
  timer.start(SECS, function()
    if cur and not cur.seen and not cur.quiet then
      util.warn("[clock] no hour in time's reply in " .. SECS .. " s.")
    end
    finish()
  end)
  rune.send_raw(cmd)
end

rune.alias.exact("time", function(args)
  args = util.trim(args)
  ask(args == "" and "time" or "time " .. args, false)
end)

game.on_login(function()
  if not hour then ask("time", true) end
end)

require("client.help").add("time", "time", "the game's time; its hour shows in TCK after the | (one on each tick)")

return { hour = function() return hour end }
