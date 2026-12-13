-- qx: go to the quest target. Makes the quest
-- mob the target - name, area and room, as the quest gives them - and goes
-- (target.go): to its area, then on a second qx to its room. The room is
-- the quest's own, never where's (a same-named mob may answer). The
-- keyword k needs is found by modules/target/init.lua's check on arriving in the area.
-- The quest comes from GMCP comm.quest: "start" (and the "status" reply on
-- a reload) gives targ (the mob), room and area (the full name, "The
-- Amazon Nation" - matched to a zone in modules/core/areas/data.lua). The mob dying, or
-- the quest ending, drops the target - only if qx set it.
-- Also the quest's data for the info pane (row, below), QST on the status
-- pane, qc, and a line for each quest event (comm.quest action):
--   start    [Quest Requested]: Target=a rogue. Room=Hall. Area=The Amazon Nation.
--   comp     [Quest Completed] [Qp: 34] 412 secs [Bonus: 2 prac, 1 train, 1 tp]
--   timeout  {-=Quest Timed Out=-}
--   fail     {-=Quest Failed=-}
--   ready    {-=Quest Time=-}, with the terminal bell and a desktop
--            notification (util.notify)
-- comp's time is from the quest's start, kept in rune.session so a /reload
-- doesn't lose it (a restart does: comp then shows no time; nothing goes to disk).

local util = require("client.util")
local colors = require("client.ui.colors")
local theme = require("client.ui.theme")
local mix, bg = colors.mix, colors.bg
-- This module's colors: theme.quest.* - /theme lists them, display/theme.lua
-- changes them (client/ui/theme.lua)
local T = theme.define("quest", "QST and the quest lines", {
  { "ready",   mix(theme.black_tc, bg(theme.green)), "QST RD: a quest can be had" },
  { "active",  theme.yellow,                         "QST AC: on a quest" },
  { "frame",   theme.yellow,                         "the quest request / complete lines: brackets" },
  { "text",    theme.red,                            "the same: the values" },
  { "label",   theme.white,                          "the same: labels" },
})
local target = require("modules.target")   -- qx sets it, a kill or the end drops it
local travel = require("modules.travel")   -- qx goes
local areas = require("modules.core.areas")   -- areas.data, zone_of, same_area, mob_room, mob_keyword

local warn = util.warn

local q   -- { targ, room, area, ends, killed } while on a quest
local START_KEY = "quest_start"   -- os.time() the quest began

-- QST, status row 1: minutes until you can quest again
-- (red under 3), RD when you can, AC on a quest (red once the game warns
-- time is running out); "--" until known - asked for at load and each tick.
-- From comm.quest: "status" is the reply to "request quest" - on a quest
-- (its target alive - targ - or dead - target = "killed"), ready, or a
-- wait in minutes. The wait comes in whole minutes, so one number is only
-- good to a minute (seen live: the game was ready while QST still showed
-- 1). So during a wait "request quest" goes out each tick (GMCP, nothing
-- shows): when the answer drops (3 to 2), a minute has just turned, and the
-- countdown is reset from it - good to a tick. The game's "ready" wins.
-- Offline the countdown is forgotten ("--"): the game's wait doesn't run
-- while you're logged out, and an answer that hasn't dropped would keep a
-- ready time already past. The login request starts it again
local qst = { state = nil, ready_at = 0, warn = false, last = nil }   -- state: nil, "wait", "ready", "active"

-- Published (client/ui/view.lua) for QST and any other display of it
local view = require("client.ui.view")
local Q = view.provides("aard.quest", "your quest timer, from GMCP comm.quest", {
  ["quest.state"]    = { "text", "wait, ready or active; nil until known" },
  ["quest.ready_at"] = { "timestamp", "when you can quest again (while waiting)" },
  ["quest.warn"]     = { "boolean", "the game warned time is running out" },
  -- the quest you're on (the info pane shows it)
  ["quest.on"]       = { "boolean", "on a quest (its target alive or killed)" },
  ["quest.ends"]     = { "timestamp", "when the quest times out; nil when not known" },
  ["quest.killed"]   = { "boolean", "the target is killed: back to the questmaster" },
  ["quest.area"]     = { "text", "the target's area, as the quest names it" },
  ["quest.room"]     = { "text", "the target's room" },
  ["quest.mob"]      = { "text", "the target" },
  ["quest.keyword"]  = { "text", "its keyword to target it by (areas.mob_keyword, from an area module); nil: none" },
  ["quest.maze"]     = { "number", "the target's maze room (areas.mob_room, from an area module); nil: none" },
})
local function publish()
  Q.set("quest.state", qst.state)
  Q.set("quest.ready_at", qst.state == "wait" and qst.ready_at or nil)
  Q.set("quest.warn", qst.warn)
  Q.publish()
end

-- The quest you're on, for the info pane
local function row()
  Q.set("quest.on", q ~= nil)
  Q.set("quest.ends", q and not q.killed and q.ends or nil)
  Q.set("quest.killed", q and q.killed or nil)
  Q.set("quest.area", q and q.area)
  Q.set("quest.room", q and q.room)
  Q.set("quest.mob", q and q.targ)
  local targ = q and q.targ
  local zone = targ and areas.zone_of(q.area)
  Q.set("quest.keyword", targ and areas.mob_keyword(targ, zone) or nil)
  Q.set("quest.maze", targ and areas.mob_room(targ, zone) or nil)
  Q.publish()
end

-- QST (display/status.lua) shows it

local function qst_update(d)
  local function wait(m, polled)
    m = tonumber(m) or 0
    qst.warn = false
    if m <= 0 then qst.state, qst.last = "ready", nil; return end
    local at = os.time() + m * 60
    -- No drop since the last answer: it can only bring the estimate forward
    if polled and qst.state == "wait" and not (qst.last and m < qst.last) then
      at = math.min(at, qst.ready_at)
    end
    qst.state, qst.ready_at, qst.last = "wait", at, m
  end
  local a = d.action
  if a == "start" then
    qst.state, qst.warn = "active", false
  elseif a == "warning" then
    qst.warn = true
  elseif a == "timeout" or a == "fail" or a == "comp" then
    wait(d.wait)
  elseif a == "ready" then   -- the game's word wins over our countdown (seen live: it came at 1)
    wait(0)
  elseif a == "status" then
    if ((d.targ or "") ~= "" and d.targ ~= "killed") or d.target == "killed" then
      qst.state = "active"
    elseif d.status == "ready" then
      wait(0)
    elseif d.wait then
      wait(d.wait, true)
    end
  end
  publish()
end

rune.gmcp.on("comm.tick", function()
  -- the wait run out: ready (QST shows RD from that second on)
  if qst.state == "wait" and os.time() >= qst.ready_at then qst.state = "ready"; publish() end
  if not qst.state or qst.state == "wait" then rune.gmcp.send("request quest") end
end, { name = "quest_tick" })

rune.hooks.on("disconnected", function()
  qst.state, qst.ready_at, qst.warn, qst.last = nil, 0, false, nil
  publish()
end, { name = "quest_offline" })

-- The event lines (red brackets and numbers,
-- yellow words, white labels)
local R, Y, W, X = T.text.on, T.frame.on, T.label.on, colors.RESET
local function banner(text) rune.echo(W .. "{-=" .. R .. text .. W .. "=-}" .. X) end

local function started(d)
  rune.echo(Y .. "[" .. R .. "Quest Requested" .. Y .. "]" .. X .. ": "
    .. Y .. "Target" .. X .. "=" .. R .. (d.targ or "?") .. X .. ". "
    .. Y .. "Room" .. X .. "=" .. R .. (d.room or "?") .. X .. ". "
    .. Y .. "Area" .. X .. "=" .. R .. (d.area or "?") .. X .. ".")
end

local function completed(d)
  local start = tonumber(rune.session.get(START_KEY))
  local secs = start and (os.time() - start) or nil
  local bonus = {}
  for _, k in ipairs({ { "pracs", "prac" }, { "trains", "train" }, { "tp", "tp" } }) do
    local n = tonumber(d[k[1]]) or 0
    if n ~= 0 then bonus[#bonus + 1] = R .. n .. " " .. k[2] end
  end
  rune.echo(R .. "[" .. Y .. "Quest Completed" .. R .. "] " .. Y .. "[" .. W .. "Qp: " .. R .. (d.totqp or "?")
    .. Y .. "]" .. X .. (secs and (" " .. secs .. " secs") or "")
    .. (#bonus > 0 and (" " .. Y .. "[" .. W .. "Bonus: " .. table.concat(bonus, W .. ", ") .. Y .. "]" .. X) or ""))
end

rune.gmcp.on("comm.quest", function(d)
  if type(d) ~= "table" then return end
  qst_update(d)
  local a = d.action
  if a == "start" then rune.session.set(START_KEY, tostring(os.time())); started(d)
  elseif a == "comp" then completed(d)
  elseif a == "timeout" then banner("Quest Timed Out")
  elseif a == "fail" then banner("Quest Failed")
  elseif a == "ready" then banner("Quest Time"); util.beep(); util.notify("Quest time") end
  if a == "comp" or a == "fail" or a == "timeout" then rune.session.delete(START_KEY) end
  if a == "start" or (a == "status" and (d.targ or "") ~= "" and d.targ ~= "killed") then
    q = { targ = d.targ, room = d.room, area = d.area,
          ends = os.time() + (tonumber(d.timer) or 0) * 60 }
    row()
    return
  end
  if a == "killed" or (a == "status" and d.target == "killed") then
    q = q or {}
    q.killed = true
  elseif a == "comp" or a == "fail" or a == "timeout" or a == "status" then
    q = nil
  else
    return
  end
  target.clear("quest")
  row()
end, { name = "quest_target" })

rune.alias.exact("qx", function()
  if not q or q.killed or (q.room or "") == "" then warn("[quest] qx: no quest target."); return end
  local zone = areas.zone_of(q.area)
  if not zone then
    warn("[quest] qx: area \"" .. tostring(q.area) .. "\" isn't in modules/core/areas/data.lua - "
      .. q.targ .. " is in " .. q.room .. ".")
    return
  end
  local t = target.get()
  -- Already this quest's target: keep it (and the keyword it learned)
  if not (t and t.src == "quest" and t.name == q.targ and t.room == q.room) then
    target.set({ name = q.targ, zone = zone, room = q.room, src = "quest" })
  end
  target.go()
end)

-- qc: home, then quest complete, its reply shown.
-- Home's own things (a private zone script's home chores, hidden) run on arrival, or
-- on "You are already in your home!". While something there hides lines,
-- a qc waits for it (travel.home_after). In a
-- no-recall room: to the nearest room allowing home first (travel.walk_out)
local function qc()
  if travel.home_after(qc, "[quest] qc") then return end
  if travel.walk_out(qc, "[quest] qc") then return end
  travel.send_home("quest complete")
end
rune.alias.exact("qc", function() qc() end)

-- QST's state at each login (and after a /reload): the "status" reply
require("modules.core.game").on_login(function() rune.gmcp.send("request quest") end)

-- Help (client/help.lua): /help
local help = require("client.help")
help.add("qx", "qx", "go to the quest mob: makes it the target, goes to its area, then its room")
help.add("qc", "qc", "home, then quest complete; in a no-recall room it gets to the nearest one allowing home first (walking, or a portal)")
