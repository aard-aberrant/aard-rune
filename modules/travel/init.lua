-- Travel: routes over the map (modules/map/store.lua), the walk, and the commands
--   g            the home routine - in a no-recall room, after getting to
--                the nearest room allowing home, walking or by portal
--                (T.walk_out; qc too)
--   g <area>     an area (picker if several; runto if the map has no route).
--                From inside it: home, then back to its entrance. No area
--                matches: a labelled room (label starting with it) - in
--                this area as ga (nearest, walked), else the one anywhere;
--                several elsewhere: a picker. A number: that vnum. Else a
--                room name containing it (picker if several)
--   ga <text>    this area: a label starting with it, else a room name. Nearest,
--                walked - never home or a portal
--   map route <text>  (T.route, added to the map command) the
--                route to a label, area, room name or vnum - shown, not
--                walked, and copied to the clipboard as one line; several
--                matches: a picker
--   13s, 3e2n ...              speedwalk (sent as one game "run 3e2n")
-- A walk's plain moves go as the game's run ("run 2n3e"): the game shows
-- only the room a run ends in, and stops it after three failed moves
-- ("Too many run errors.") or at a fight - the rest isn't sent from the
-- wrong room. Doors, portals, home and custom exits are sent as they are.
-- Inside the destination's area the steps go one by one instead, paced by
-- GMCP's room reports (run_cmds, send_paced): the minimap follows you, and
-- a fight stops the walk.
-- An exit with a #arrive among its commands (modules/map/store.lua's M.ARRIVE:
-- a mobprog that moves you after a while) holds the rest of the route until
-- GMCP reports its room; nothing in 10 s stops the walk.
-- For other modules: go_vnum, go_nearest, go_area, go_room and
-- zones_with_rooms (target, quest, campaign use them). Areas and labels
-- are modules/core/areas/init.lua's and modules/map/store.lua's (M.labels).
-- Data: your character's portals.lua and home (characters/<name>/).
--
-- Every route is the cheapest one: a room costs 1, home 1, a portal
-- portal_cost (private/playerdata/characters/<name>/portals.lua). Besides the map's exits, the search can
-- take, from any room the map doesn't mark against it:
--   a portal (one step to its vnum) - not from no-portal rooms (data 1 or 3),
--     only portals your tier level allows, only ones with a vnum. The held
--     default portal costs 1 (it's only "enter")
--   "home" (one step to home.vnum, sending home.cmd) - not from no-recall rooms (data 2 or 3)
-- Exits flagged avoid (2) are never used.

local util = require("client.util")
local colors = require("client.ui.colors")
local theme = require("client.ui.theme")
local game = require("modules.core.game")         -- tier and level (portals)
local tags = require("modules.core.tags")         -- hiding the rooms a walk passes
local M = require("modules.map")          -- the map

local T = {}

local say, warn, trim = util.say, util.warn, util.trim

-- A route step's commands - a list (portals) or a ";"-joined string - as
-- a list (without a #arrive: M.ARRIVE), and as one line (as on the map)
local function step_cmds(s)
  if type(s.cmds) == "table" then return s.cmds end
  local out = {}
  for _, c in ipairs(util.split(s.cmds)) do
    if c:lower() ~= M.ARRIVE then out[#out + 1] = c end
  end
  if #out == 0 then out[1] = s.name end   -- only "#arrive": the exit's name
  return out
end
-- An exit whose cmds hold a #arrive: the rest of the route waits for its room
local function step_waits(s)
  if type(s.cmds) ~= "string" then return false end
  for _, c in ipairs(util.split(s.cmds)) do
    if c:lower() == M.ARRIVE then return true end
  end
  return false
end
local function step_text(s) return type(s.cmds) == "table" and table.concat(s.cmds, ";") or s.cmds end
-- A plain move ("n"), or nil
local function step_dir(s) return type(s.cmds) == "string" and s.cmds:match("^[nsewud]$") end

-- Data -------------------------------------------------------------------

local player = require("modules.core.player")   -- portals, the portal bag, home
-- Your character's portals (characters/<name>/portals.lua), read at use:
-- a fresh start doesn't know who you are until login
local function cfg()
  local c = player.mine("portals")
  c.portals = c.portals or {}
  return c
end

-- Areas and labels are the map's (modules/map/store.lua)
local areas = require("modules.core.areas")   -- areas.data, same_area
local area_zones, area_label = areas.area_zones, areas.area_label

-- Which portals you can use: tier level = tier * 10 + level (modules/core/game/init.lua)
local function tier_level() return (game.tier or 0) * 10 + (game.level or 0) end

-- The search -------------------------------------------------------------

-- (nil: no portalbag in your character's file)
local function portal_cmds(obj, bag)
  local default = cfg().default_portal
  if obj == default then return { "enter" } end
  bag = bag or player.get("portalbag")
  if not bag then return nil end
  return { "get " .. obj .. " " .. bag, "hold " .. obj, "enter", "rem " .. obj,
           "put " .. obj .. " " .. bag, "hold " .. default }
end

-- Portal steps usable now: { { to, name, cmds, cost } }, one per object.
-- Kept until your level, the bag or the character's file changes
local steps_kept, steps_tl, steps_bag, steps_cfg
local function portal_steps()
  local tl, c, bag = tier_level(), cfg(), player.get("portalbag")
  if steps_kept and tl == steps_tl and bag == steps_bag and c == steps_cfg then return steps_kept end
  local steps, seen = {}, {}
  local names = {}
  for name in pairs(c.portals) do names[#names + 1] = name end
  table.sort(names)
  for _, name in ipairs(names) do
    local p = c.portals[name]
    local cmds = p.vnum and not seen[p.obj] and tl >= (p.lvl or 0) and portal_cmds(p.obj, bag)
    if cmds then
      seen[p.obj] = true
      local cost = p.obj == c.default_portal and 1 or (c.portal_cost or 6)
      steps[#steps + 1] = { to = p.vnum, name = "portal " .. name, cmds = cmds, cost = cost }
    end
  end
  steps_kept, steps_tl, steps_bag, steps_cfg = steps, tl, bag, c
  return steps
end

local NO_STEPS = {}
local function blocks(r, a, b)
  local d = r and r.data or ""
  return d == a or d == b
end

-- Two searches, both giving the cheapest route: a room costs 1; a portal
-- portal_cost (1 for the held default portal, which is only "enter"); home 1
-- (your character's home: its cmd, to its vnum). `walk_only`: exits only - no
-- home, no portals (ga; gm and the like inside the area you're in, first).
--   T.nearest(from, set)   to the nearest room of a set you can name
--   T.search(from, goal)   to the first room goal(vnum) accepts, or - goal
--                          counting them as they come, cheapest first - to many
-- Both return found, prev (vnum -> the room before it), how (vnum -> the step
-- into it: an exit's name, or a portal's or home's { name, cmds }) and the
-- cost: T.nearest found's, T.search dist (vnum -> cost). T.path makes the
-- route from prev and how. They read the map's flat exit lists (M.links).

-- A portal or home is best used from the first room that allows it (rooms
-- are taken cheapest first), so each is tried once a search

-- home as a step
local function home_step()
  local h = player.get("home")
  return { to = h.vnum, name = "home", cmds = h.cmd, cost = 1 }
end

-- Dial's algorithm: Dijkstra with whole-number costs, a list of rooms per
-- cost. With no goal, or one never reached, it explores everything
function T.search(from, goal, walk_only)
  local rooms, links = M.rooms, M.links()
  local prev, how, dist = { [from] = false }, {}, { [from] = 0 }
  local portals = walk_only and NO_STEPS or portal_steps()
  local home = not walk_only and home_step()
  local portals_done, home_done = walk_only, walk_only
  local buckets, c, top = { [0] = { from } }, 0, 0
  local function put(v, s)
    local to, nd = s.to, c + s.cost
    if not rooms[to] or (dist[to] and dist[to] <= nd) then return end
    prev[to], how[to], dist[to] = v, s, nd
    local b = buckets[nd]
    if b then b[#b + 1] = to else buckets[nd] = { to } end
    if nd > top then top = nd end
  end
  while c <= top do
    local b = buckets[c]
    if b then
      local nd = c + 1
      local nb = buckets[nd] or {}
      buckets[nd] = nb
      local n = #nb
      for i = 1, #b do
        local v = b[i]
        if dist[v] == c then   -- else a cheaper way was found since
          if goal and goal(v) then return v, prev, how, dist end
          local a = links[v] or NO_STEPS
          for j = 1, #a, 2 do
            local to = a[j]
            local d = dist[to]
            if not d or nd < d then
              prev[to], how[to], dist[to] = v, a[j + 1], nd
              n = n + 1
              nb[n] = to
            end
          end
          if not (portals_done and home_done) then
            local r = rooms[v]
            if not portals_done and not blocks(r, "1", "3") then
              portals_done = true
              for _, p in ipairs(portals) do put(v, p) end
            end
            if not home_done and not blocks(r, "2", "3") then
              home_done = true
              put(v, home)
            end
            n = #nb
          end
        end
      end
      if n > 0 and nd > top then top = nd end
      buckets[c] = nil
    end
    c = c + 1
  end
  return nil, prev, how, dist
end

-- From both ends: outward from `from`, and backward from the set over plain
-- exits, a cost at a time, the end with fewer rooms next. Portals and home
-- are taken from the `from` end only, so once the first rooms that allow
-- them are passed the rest of any route is plain exits. Then every route
-- cheaper than the two depths together has been met, so it stops when the
-- best one met costs no more - or the backward end runs out: nothing else
-- leads there. set: vnum -> true
function T.nearest(from, set, walk_only)
  if set[from] then return from, { [from] = false }, {}, 0 end
  local rooms, links, into = M.rooms, M.links()
  local prev, how, dist = { [from] = false }, {}, { [from] = 0 }
  local portals = walk_only and NO_STEPS or portal_steps()
  local portals_done, home_done = walk_only, walk_only
  local buckets, c, top = { [0] = { from } }, 0, 0   -- forward: c is the next cost
  local next_room, next_how, left = {}, {}, {}       -- backward: left[v], v's cost to the set
  local edge, back = {}, 0                           -- its rooms at cost `back`
  for v in pairs(set) do
    if rooms[v] then left[v] = 0; edge[#edge + 1] = v end
  end
  local best, meet = math.huge, nil
  local function put(to, v, step, nd)
    if not rooms[to] or (dist[to] and dist[to] <= nd) then return end
    prev[to], how[to], dist[to] = v, step, nd
    local b = buckets[nd]
    if b then b[#b + 1] = to else buckets[nd] = { to } end
    if nd > top then top = nd end
    local l = left[to]
    if l and nd + l < best then best, meet = nd + l, to end
  end
  while true do
    local all = (portals_done and home_done) or c > top
    if all and (#edge == 0 or c + back >= best) then break end
    local b = buckets[c]
    if not all or (c <= top and (not b or #b <= #edge)) then
      for i = 1, b and #b or 0 do
        local v = b[i]
        if dist[v] == c then
          local a = links[v] or NO_STEPS
          for j = 1, #a, 2 do put(a[j], v, a[j + 1], c + 1) end
          local r = rooms[v]
          if not portals_done and not blocks(r, "1", "3") then
            portals_done = true
            for _, p in ipairs(portals) do put(p.to, v, p, c + p.cost) end
          end
          if not home_done and not blocks(r, "2", "3") then
            home_done = true
            local h = home_step()
            put(h.to, v, h, c + 1)
          end
        end
      end
      buckets[c] = nil
      c = c + 1
    else
      local nd, further, n = back + 1, {}, 0
      for i = 1, #edge do
        local v = edge[i]
        local a = into[v] or NO_STEPS
        for j = 1, #a, 2 do
          local u = a[j]
          if not left[u] then
            left[u], next_room[u], next_how[u] = nd, v, a[j + 1]
            n = n + 1
            further[n] = u
            local d = dist[u]
            if d and d + nd < best then best, meet = d + nd, u end
          end
        end
      end
      edge, back = further, nd
    end
  end
  if not meet then return nil, prev, how end
  local v = meet   -- the backward half joined on
  while next_room[v] do
    local w = next_room[v]
    prev[w], how[w] = v, next_how[v]
    v = w
  end
  return v, prev, how, best
end

-- The steps ({ name, cmds }) from the search's start to `to`, and the
-- room each step reaches
function T.path(prev, how, to)
  local chain, rooms = {}, {}
  while prev[to] do
    local at, s = prev[to], how[to]
    if type(s) == "string" then   -- an exit's name
      local r = M.rooms[at]
      local e = r and r.exits[s]
      s = { name = s, cmds = e and e.cmds ~= "" and e.cmds or s }
    end
    table.insert(chain, 1, s)
    table.insert(rooms, 1, to)
    to = at
  end
  return chain, rooms
end
-- How many steps that is
local function steps_to(prev, to)
  local n = 0
  while prev[to] do n, to = n + 1, prev[to] end
  return n
end

-- Plain moves run together, for a game run or a speedwalk line: add(dir)
-- each move; take() the moves so far ("3n2e", or "") and start again
local function mover()
  local run, last, count = "", nil, 0
  local m = {}
  local function close()
    if last then run = run .. (count > 1 and count or "") .. last end
    last, count = nil, 0
  end
  function m.add(dir)
    if dir ~= last then close(); last = dir end
    count = count + 1
  end
  function m.take()
    close()
    local r = run
    run = ""
    return r
  end
  return m
end

-- The walk ---------------------------------------------------------------

local function here()
  if not M.here then
    warn("[travel] the game hasn't reported your room yet - asking for it; try again in a moment.")
    rune.gmcp.send("request room")
  end
  return M.here
end

local function describe(chain)
  local used = {}
  for _, s in ipairs(chain) do
    if s.name == "home" or s.name:find("^portal ") then used[#used + 1] = s.name end
  end
  return #used > 0 and (" via " .. table.concat(used, ", ")) or ""
end

-- The walk under way: where it started, its steps and the rooms they should
-- reach, and the rooms GMCP room.info has reported since (one per move) -
-- so a failed step can be named
local plan
-- What waited for a walk (T.walk_out) runs just after the arrival's GMCP
-- room.info, not inside it: the home routine run there took that same
-- message for home's reply ("landed in Calm Air - not home", seen live:
-- the chores dropped)
local function after_arrival(fn) rune.timer.after(0.05, fn) end
local alas = false   -- an "Alas, you cannot go that way." during this walk's run

-- The commands for a route, plain moves run together: each stretch of
-- them is one game "run" ("run 2n3e"), a door, portal, home or custom
-- exit is sent as it is. Also how many of them show a room: a run shows
-- only the room it ends in (the game's, seen live - GMCP still
-- sends room.info for every room on the way), any other step its room.
-- From the first step into the destination's area on, the steps aren't in
-- the commands: they come back as `paced` ({ k, cmds } each), to be sent
-- one at a time as the walk reaches each one's room:
-- each shows its room, so the minimap follows you there (the rooms stay
-- hidden all the same - modules/core/tags/init.lua), and a fight stops the walk where
-- it is. The long way to an area runs, the last stretch inside it you see.
-- After an exit with a #arrive (step_waits) every step is paced too, each
-- held (hold = that step's k) until GMCP reports the exit's room
local function run_cmds(chain, rooms)
  local out, shows = {}, 0
  local last_room = rooms and M.rooms[rooms[#rooms]]
  local dest = last_room and last_room.area
  local paced, moves = {}, mover()
  local hold   -- the last #arrive step so far
  local function close_run()
    local run = moves.take()
    if run ~= "" then
      out[#out + 1] = run:match("^[nsewud]$") and run or ("run " .. run)
      shows = shows + 1
    end
  end
  for k, s in ipairs(chain) do
    local r = rooms and M.rooms[rooms[k]]
    if #paced > 0 or hold or (dest and r and r.area == dest) then
      close_run()
      paced[#paced + 1] = { k = k, cmds = step_cmds(s), hold = hold }
      shows = shows + 1
    elseif step_dir(s) then
      moves.add(s.cmds)
    else
      close_run()
      for _, x in ipairs(step_cmds(s)) do out[#out + 1] = x end
      shows = shows + 1
    end
    if step_waits(s) then hold = k end
  end
  close_run()
  return out, shows, paced
end
T.run_cmds = run_cmds   -- for the offline tests

-- Send a walk: the steps, the rooms they reach
local function send_walk(chain, rooms, what)
  local n = #chain
  say(string.format("[travel] %s: %d step%s%s", what, n, n == 1 and "" or "s", describe(chain)))
  plan = { from = M.here, chain = chain, rooms = rooms, seen = {} }
  alas = false
  local cmds, shows, paced = run_cmds(chain, rooms)
  tags.hide_rooms(shows)   -- show only the room you arrive in; also marks the walk (modules/core/tags/init.lua)
  if #cmds > 0 then rune.send_raw(table.concat(cmds, "\n")) end
  if #paced > 0 then
    plan.paced = paced
    T.send_paced()   -- the first, if it starts where you are
  end
end

-- Walk to `to` using a finished search from the current room
local function walk(prev, how, to, what)
  local chain, rooms = T.path(prev, how, to)
  if #chain == 0 then say("[travel] already at " .. what .. "."); return end
  send_walk(chain, rooms, what)
end

-- g <the area you're in>: home, then the way from home to the area - to
-- its entrance, the room of it nearest home, as from anywhere else
local function walk_from_home(zone, what)
  local r = M.here and M.rooms[M.here]
  if blocks(r, "2", "3") then
    warn("[travel] g: this room doesn't allow home - walk out of it first.")
    return
  end
  local h = player.get("home")
  local home, cmd = h.vnum, h.cmd
  if not M.rooms[home] then warn("[travel] g: home.vnum " .. home .. " isn't on the map."); return end
  local found, prev, how = T.search(home, function(x) return M.rooms[x].area == zone end)
  if not found then warn("[travel] g: no route from home to " .. what .. " on the map."); return end
  local chain, rooms = T.path(prev, how, found)
  table.insert(chain, 1, { name = "home", cmds = cmd })
  table.insert(rooms, 1, home)
  send_walk(chain, rooms, what .. " (" .. found .. ")")
end

-- map route: the route to `to`, printed - not walked. Each step with the room it
-- reaches, then the commands as one line (to type or paste)
-- A route as one line, plain moves run together ("3n2e;open north;north")
local function speedwalk(chain)
  local out, moves = {}, mover()
  local function close_run()
    local run = moves.take()
    if run ~= "" then out[#out + 1] = run end
  end
  for _, s in ipairs(chain) do
    if step_dir(s) then
      moves.add(s.cmds)
    else
      close_run()
      for _, x in ipairs(step_cmds(s)) do out[#out + 1] = x end
    end
  end
  close_run()
  return table.concat(out, ";")
end

-- map route: the route, step by step, and copied to the clipboard as one line
-- (rune.clipboard.set, as inst does)
local function show(prev, how, to, what)
  local chain, rooms = T.path(prev, how, to)
  local n = #chain
  if n == 0 then say("[travel] route: already at " .. what .. "."); return end
  say(string.format("[travel] route %s: %d step%s%s", what, n, n == 1 and "" or "s", describe(chain)))
  local all = {}
  for k, step in ipairs(chain) do
    all[k] = step_text(step)
    local r = M.rooms[rooms[k]]
    rune.echo(string.format("  %2d %-8s %d %s", k, all[k], rooms[k],
      r and theme.muted(colors.strip(r.name) .. ", " .. r.area) or ""))
  end
  rune.echo("  " .. table.concat(all, ";"))
  local line = speedwalk(chain)
  rune.clipboard.set(line)
  rune.echo(theme.muted("  copied: " .. line))
end

local room_desc   -- below

-- A paced walk (run_cmds) stopped: say where, and forget it
local function stop_paced(why)
  local p = plan
  plan = nil
  local left = p.paced[1] and (#p.rooms - p.paced[1].k + 1) or 0
  say(string.format("[travel] %s - the walk stopped, %d step%s short.", why, left, left == 1 and "" or "s"))
end

-- Where `v` is on the route: 0 for the start, k for the room step k
-- reaches, nil if it isn't on it - the first match at or after `from`
local function route_pos(p, v, from)
  for k = from, #p.rooms do
    if (k == 0 and p.from or p.rooms[k]) == v then return k end
  end
  return nil
end

-- Paced by where you are, not by counting rooms (one "n" can take you two
-- rooms on, and a count that never comes would stall a walk). At each room: on the route before the paced stretch
-- (still on the run) - wait; at or past its start - send on from here,
-- dropping steps that were skipped; behind (an old report) - nothing; not
-- on the route - off course, stopped. Nothing is sent while you're
-- fighting (GMCP char.status).
-- AHEAD steps may be on their way at once: each waits for the server to
-- report a room (~80 ms), so one at a time is slow.
-- A fight can find up to AHEAD steps already sent - with 2, one more than
-- one at a time; each later step waits.
-- A room GMCP doesn't report (Sanctum's Clash of the Elements, 15323, seen
-- live - the room shows, but modules/map/store.lua's room stays the one
-- before): no report 2 s after a step, and nothing ended the walk (a wrong
-- way - GMCP room.wrongdir - or a fight would have), so the first step on
-- its way is taken to have got where the map says, and the walk goes on.
-- A step held for a #arrive exit (run_cmds' hold) isn't sent, AHEAD or not,
-- until you're in that exit's room. None is assumed there: no room report
-- for ARRIVE_SECS stops the walk (a mobprog that never moved you)
local AHEAD = 2
local ARRIVE_SECS = 10
local paced_wait = util.slot()

function T.send_paced(assumed)
  local p = plan
  if not (p and p.paced and p.paced[1]) then return end
  local pos = assumed or route_pos(p, M.here, p.pos or 0)
  if not pos and route_pos(p, M.here, 0) then return end   -- behind: an old report
  if not pos then
    plan = nil
    warn("[travel] the walk went off course: you're in " .. room_desc(M.here)
      .. ", not on the route - stopped.")
    return
  end
  p.pos = pos
  if pos >= #p.rooms then plan = nil; if p.done then after_arrival(p.done) end; return end   -- there
  -- steps not sent yet whose room you're already past: skipped
  while p.paced[1] and p.paced[1].k <= pos do table.remove(p.paced, 1) end
  local nxt = p.paced[1]
  while nxt and nxt.k - 1 - pos < AHEAD and pos >= (nxt.hold or 0) do
    if game.state == 8 then stop_paced("you're fighting"); return end
    table.remove(p.paced, 1)
    rune.send_raw(table.concat(nxt.cmds, "\n"))
    p.sent = nxt.k
    nxt = p.paced[1]
  end
  if nxt and pos < (nxt.hold or 0) then
    -- held for a #arrive: no room report in ARRIVE_SECS stops the walk
    local at = p.rooms[nxt.hold]
    paced_wait.start(ARRIVE_SECS, function()
      if plan == p and (p.pos or 0) == pos then
        stop_paced("no arrival in " .. room_desc(at) .. " after " .. ARRIVE_SECS .. " s")
      end
    end)
  elseif (p.sent or 0) > pos then
    -- no report in 2 s: the first step on its way got there
    paced_wait.start(2, function()
      if plan == p and (p.pos or 0) == pos then T.send_paced(pos + 1) end
    end)
  end
end

-- (after modules/map/store.lua's handler, which this file's require ran first)
rune.gmcp.on("room.info", function()
  if not plan then return end
  local v = M.here
  local seen = plan.seen
  if v and v ~= seen[#seen] and v ~= (#seen == 0 and plan.from or nil) then seen[#seen + 1] = v end
  -- arrived: the last room, or as many moves as planned
  if v == plan.rooms[#plan.rooms] or #seen >= #plan.rooms then
    local done = plan.done
    plan = nil
    if done then after_arrival(done) end   -- what waited for the walk (T.walk_out)
    return
  end
  if plan.paced then T.send_paced() end
end, { name = "travel_walk_rooms" })

-- A fight on a paced walk: nothing more is sent
rune.gmcp.on("char.status", function()
  if plan and plan.paced and plan.paced[1] and game.state == 8 then stop_paced("you're fighting") end
end, { name = "travel_walk_fight" })

function room_desc(v)
  local r = v and M.rooms[v]
  return tostring(v) .. (r and r.name ~= "" and (" (" .. colors.strip(r.name) .. ")") or "")
end

-- The first step that didn't go where the map said, as a sentence, or nil
local function bad_step()
  local p = plan
  if not p then return nil end
  for k, want in ipairs(p.rooms) do
    local got = p.seen[k]
    if got ~= want then
      local at = k == 1 and p.from or p.rooms[k - 1]
      local step = p.chain[k]
      local cmd = step_text(step)
      if not got then
        return string.format("step %d of %d, \"%s\" from %s, didn't move you - the map says it leads to %s",
          k, #p.rooms, cmd, room_desc(at), room_desc(want))
      end
      return string.format("step %d of %d, \"%s\" from %s, took you to %s - the map says %s",
        k, #p.rooms, cmd, room_desc(at), room_desc(got), room_desc(want))
    end
  end
end

function T.go_vnum(v, what)
  local from = here()
  if not from then return end
  local found, prev, how = T.nearest(from, { [v] = true })
  if not found then
    warn("[travel] no route to " .. (what or tostring(v)) .. ".")
    return
  end
  walk(prev, how, found, what or ("room " .. v))
end

-- Nearest room in the set (vnum -> true). `mode`: "only" - exits only (see
-- T.nearest); "first" - exits only if the map has such a route, else any
function T.go_nearest(set, what, mode)
  local from = here()
  if not from then return end
  local found, prev, how = T.nearest(from, set, mode ~= nil)
  if not found and mode == "first" then found, prev, how = T.nearest(from, set) end
  if not found then
    warn("[travel] no route to " .. what .. ".")
    return
  end
  local r = M.rooms[found]
  walk(prev, how, found, what .. " (" .. found .. (r and r.name ~= "" and (" " .. r.name) or "") .. ")")
end

-- A move the room doesn't have, during a walk - while modules/core/tags/init.lua still expects
-- rooms of it (a failed step always leaves some). The whole route was sent
-- at once, so the rest can't be called back. If the map has that exit here, the
-- map is wrong; if not, an earlier step failed (a mob, a closed door) and the
-- later moves ran from the wrong room.
rune.gmcp.on("room.wrongdir", function(d)
  if not tags.walking() or tags.walk_owner() then return end   -- not ours: its owner reports it
  tags.walk_stopped()   -- print the room the walk stopped in, if it was hidden
  local bad = bad_step()
  plan = nil
  local dir = type(d) == "table" and (d.dir or d[1]) or d
  dir = tostring(dir or "?")
  local r = M.here and M.rooms[M.here]
  if bad then
    warn("[travel] the walk went wrong: " .. bad .. ".")
    -- The map's exit the game refused: the way to drop it, with the room -
    -- the rest of a run goes on from there, so you're seldom still in it
    -- (seen live: a test exit, and the run's 3s took you away)
    if r and r.exits[dir] then
      warn(string.format("[travel] the map has a %s exit from room %d (%s) that the game refused - if it's wrong, stand there and: map exit unlink %s",
        dir, M.here, colors.strip(r.name), dir))
    end
    return
  end
  if r and r.exits[dir] then
    warn(string.format("[travel] the map has a %s exit from room %d (%s) that the game doesn't. Remove it with: map exit unlink %s",
      dir, M.here, r.name, dir))
  else
    warn(string.format("[travel] the walk went off course: an earlier step didn't happen, so %s was tried from room %s. The map is fine - clear the way and go again.",
      dir, tostring(M.here)))
  end
end, { name = "travel_wrongdir" })

-- A run stopped: after three failed moves - a wall ("Alas, you cannot go
-- that way."), a room that refuses you ("Only a primary class paladin can
-- enter that room.") - the game gives up on it (seen live). A
-- fight stops a run too (modules/core/tags/init.lua shows the room at once). If GMCP's
-- room.wrongdir came first, that reported it and the plan is gone
rune.trigger.exact("Alas, you cannot go that way.", function()
  if plan then alas = true end
end, { name = "travel_run_alas" })
rune.trigger.exact("Too many run errors. Aborting speedwalk.", function()
  local was_alas = alas
  alas = false
  if not plan or tags.walk_owner() then return end
  tags.walk_stopped()
  local bad = bad_step()
  local k = #plan.seen + 1
  local step = plan.chain[k]
  plan = nil
  if not bad then return end
  warn("[travel] the walk stopped: " .. bad .. ".")
  local r = M.here and M.rooms[M.here]
  local dir = step and step_dir(step)
  if was_alas and r and dir and r.exits[dir] then
    warn(string.format("[travel] the game says there's no %s exit here - if so, remove the map's: map exit unlink %s", dir, dir))
  end
end, { name = "travel_run_abort" })

-- Speedwalk: a line of only n s e w u d, each with an optional count
-- before it ("13s", "3e2n", "nnw"), is walked. A word of only those
-- letters ("news") is walked too.
-- An alias wins: su (modules/spellup), dd (a /alias) are not walks -
-- Rune tries exact aliases before regex ones, so they never get here
rune.alias.regex("^((?:[0-9]*[nsewud])+)$", function(m)
  local cmds = {}
  for count, dir in tostring(m[1] or ""):gmatch("(%d*)([nsewud])") do
    for _ = 1, math.min(tonumber(count) or 1, 100) do cmds[#cmds + 1] = dir end
  end
  if #cmds == 0 then return end
  -- One game run: it shows only the room it ends in, and stops at a wall
  -- or a fight with its own message. One step (a plain "s") is just a move
  plan = nil   -- not a planned route: no step to name
  rune.send_raw(#cmds == 1 and cmds[1] or ("run " .. m[1]))
end, { name = "travel_speedwalk" })

-- The game refused a recall or home: mark the room no-recall (2, or 3 with
-- no-portal), so routes from it walk out instead. Both wordings seen: the
-- first for recall and home, the second for home in nynewoods 23576
rune.trigger.regex("^You cannot (recall|return home) from this room\\.$", function()
  local r = M.here and M.rooms[M.here]
  if not r then return end
  if r.data == "" or r.data == "0" then r.data = "2"
  elseif r.data == "1" then r.data = "3"
  else return end
  M.dirty = true
  say("[travel] room " .. M.here .. " marked no-recall on the map - routes from it now walk out first.")
end, { name = "travel_norecall" })

-- Matching ---------------------------------------------------------------

local function contains(hay, needle)
  return (hay or ""):lower():find(needle, 1, true) ~= nil
end

-- Labels starting with `text`: { label = { vnum, ... } }
local function labels_matching(text, zone)
  local out, n = {}, 0
  for name, vnums in pairs(M.labels) do
    if name:sub(1, #text) == text then
      for _, v in ipairs(vnums) do
        local r = M.rooms[v]
        if not zone or (r and r.area == zone) then
          out[name] = out[name] or {}
          table.insert(out[name], v)
        end
      end
      if out[name] then n = n + 1 end
    end
  end
  return out, n
end

-- After "nothing matches": the labels weren't searched if their file is broken
local function no_labels()
  return M.labels_err and " Room labels aren't loaded: private/moduledata/map/labels.lua is broken." or ""
end

-- A room's name without colour codes (a few have them). The find first,
-- since this runs for every room on the map
-- A room's name for matching: colors out, and trailing whitespace - the
-- game sends 30 names with a trailing space ("The Aylorian Temple of Ivar "),
-- which cn's and where's room names lack. The map keeps them as sent.
-- Cost: one byte compare a room; a strip only for those
local function plain_name(r)
  local n = colors.has(r.name) and colors.strip(r.name) or r.name
  local b = n:byte(-1)
  if b == 32 or b == 9 then n = n:match("^(.-)%s+$") end
  return n
end

-- Rooms whose name contains `text` (all rooms if text == ""), in `zone` or
-- anywhere: name -> { [vnum] = true }
local function rooms_matching(text, zone)
  local out = {}
  for v, r in pairs(M.rooms) do
    local name = plain_name(r)
    if name ~= "" and (not zone or r.area == zone) and (text == "" or contains(name, text)) then
      local key = zone and name or (name .. "\t" .. r.area)
      out[key] = out[key] or {}
      out[key][v] = true
    end
  end
  return out
end

local function set_of(list)
  local s = {}
  for _, v in ipairs(list) do s[v] = true end
  return s
end

-- Areas matching `text`: exact zone or keyword first, else part of the
-- zone, keyword or name. Returns a list of zones, and true for an exact match
local function areas_matching(text)
  for zone, a in pairs(areas.data) do
    if zone == text or a.kw == text then return { zone }, true end
  end
  local out = {}
  for zone, a in pairs(areas.data) do
    if contains(zone, text) or contains(a.kw, text) or contains(a.name, text) then
      out[#out + 1] = zone
    end
  end
  table.sort(out)
  return out
end

-- An area as a choice for choose()
local function zone_choice(zone)
  return { text = area_label(zone), desc = "area " .. zone, zone = zone, what = "area " .. zone }
end

-- T.go_then(v, cmds, what): to room v by the map, any route (home,
-- exits, portals), as a walk (a home passed on the way does nothing of its
-- own), then `cmds` once it arrives (at once if you're there). A walk that
-- goes wrong never sends them: what it says is the news. For the runto
-- fallback below, and a zone script's last step the map has no exit for
-- (gnom: boarding the airship)
function T.go_then(v, cmds, what)
  local from = here()
  if not from then return end
  what = what or ("room " .. v)
  local function go() rune.send_raw(cmds) end
  if from == v then go(); return end
  local found, prev, how = T.nearest(from, { [v] = true })
  if not found then warn("[travel] no route to " .. what .. " (" .. v .. ") on the map."); return end
  local chain, rooms = T.path(prev, how, found)
  send_walk(chain, rooms, what)
  if plan then plan.done = go end   -- (none: the walk is over already, and said why)
end

-- No route on the map, the last resort: to Aylor recall by the map, then
-- the game's runto - which knows no portals, home or shortcuts
local AYLOR_RECALL = 32418   -- The Grand City of Aylor's recall room
local function runto(what, rt)
  warn("[travel] no route to " .. what .. " on the map - to Aylor recall, then runto.")
  T.go_then(AYLOR_RECALL, "rt " .. rt, "Aylor recall")
end

-- Choices: { text, desc, what, and set (vnum -> true) or zone }. One set:
-- T.nearest. Else measured with one search from here that stops once every choice is reached (the
-- whole map only when one can't be); unreachable ones are dropped. One
-- goes straight there; several open the picker, nearest first.
-- `act` is walk (the default) or show (map route)
local NONE = {}
local function choose(title, choices, on_none, act)
  act = act or walk
  local from = here()
  if not from then return end
  -- Which choices each zone and room belongs to
  local by_zone, by_room = {}, {}
  for i, c in ipairs(choices) do
    if c.zone then
      by_zone[c.zone] = by_zone[c.zone] or {}
      table.insert(by_zone[c.zone], i)
    else
      for v in pairs(c.set) do
        by_room[v] = by_room[v] or {}
        table.insert(by_room[v], i)
      end
    end
  end
  -- The search hands rooms to the goal cheapest first, each at its final
  -- cost, so the first room of a choice it sees is that choice's nearest
  local best, left = {}, #choices
  local function reach(list, v)
    for _, i in ipairs(list) do
      if not best[i] then best[i] = v; left = left - 1 end
    end
  end
  local function goal(v)
    local r = M.rooms[v]
    if r then reach(by_zone[r.area] or NONE, v) end
    reach(by_room[v] or NONE, v)
    return left == 0
  end
  -- (after an early stop, dist also holds rooms not finished - only best's are final)
  local prev, how, dist, _
  if #choices == 1 and choices[1].set then
    local found, cost
    found, prev, how, cost = T.nearest(from, choices[1].set)
    if found then best[1], dist = found, { [found] = cost } end
  else
    _, prev, how, dist = T.search(from, goal)
  end
  local items, lost = {}, {}
  for i, c in ipairs(choices) do
    local v = best[i]
    if v then
      -- The room you're in is no choice
      if dist[v] > 0 then items[#items + 1] = { c = c, v = v, d = dist[v], steps = steps_to(prev, v) } end
    else
      -- name and area (a room's or a label's; an area choice is its own)
      local v = not c.zone and c.set and next(c.set)
      local r = v and M.rooms[v]
      lost[#lost + 1] = c.text .. "\t" .. (r and area_label(r.area) or "")
    end
  end
  if #items == 0 and #lost == 0 then
    say("[travel] " .. title .. ": you're already there.")
    return
  end
  if #items == 0 then
    if on_none then on_none(); return end
    -- Each name once, with its area and how many rooms (several same-named
    -- rooms are a choice each): "A Jagged Path (8 rooms, Black Claw Crag)"
    local n, names = {}, {}
    for _, t in ipairs(lost) do
      if not n[t] then n[t] = 0; names[#names + 1] = t end
      n[t] = n[t] + 1
    end
    table.sort(names)
    for i, t in ipairs(names) do
      local name, area = t:match("^(.-)\t(.*)$")
      local k = n[t]
      local note = (k > 1 and (k .. " rooms") or "") .. ((k > 1 and area ~= "") and ", " or "") .. area
      names[i] = note ~= "" and (name .. " (" .. note .. ")") or name
    end
    warn("[travel] " .. title .. ": no route from here to " .. table.concat(names, ", ", 1, math.min(#names, 5))
      .. (#names > 5 and ", ..." or "") .. " - not linked to this part of the map. g <area> falls back to the game's runto.")
    return
  end
  -- by the steps the picker shows (sorting by cost -
  -- a portal can cost more than a step - put 17 steps above 16), then cost
  -- A choice's rank (go_area_of's) comes before all that
  table.sort(items, function(a, b)
    local ra, rb = a.c.rank or 0, b.c.rank or 0
    if ra ~= rb then return ra < rb end
    local ha, hb = a.steps, b.steps
    if ha ~= hb then return ha < hb end
    if a.d ~= b.d then return a.d < b.d end
    return a.c.text < b.c.text
  end)
  local function go(it)
    act(prev, how, it.v, it.c.what .. " (" .. it.v .. ")")
  end
  if #items == 1 then go(items[1]); return end
  local list = {}
  for i, it in ipairs(items) do
    list[i] = { text = it.c.text, desc = it.c.desc .. " - " .. it.steps .. " steps", value = i }
  end
  rune.ui.picker.show({
    title = title,
    items = list,
    match_description = true,
    on_select = function(i)
      -- The picker can sit open while you move; search again from wherever you are
      local it = items[tonumber(i)]
      if not it then return end
      if M.here == from then go(it); return end
      if act == walk then T.go_vnum(it.v, it.c.what); return end
      local now = here()
      if not now then return end
      local found, p, h = T.nearest(now, { [it.v] = true })
      if not found then warn("[travel] no route to " .. it.c.what .. " (" .. it.v .. ") on the map."); return end
      act(p, h, it.v, it.c.what .. " (" .. it.v .. ")")
    end,
  })
end

-- Commands ---------------------------------------------------------------

-- ga <text>: a room in this area - a label starting with it, else a room
-- whose name contains it. Nearest
rune.alias.exact("ga", function(args)
  local text = trim(args):lower()
  if text == "" then warn("[travel] ga <text> - a label or room name in this area."); return end
  local from = here()
  if not from then return end
  local r = M.rooms[from]
  local zone = r and r.area ~= "" and r.area or nil
  if not zone then warn("[travel] ga: this room's area isn't known."); return end
  local labs, n = labels_matching(text, zone)
  if n > 0 then
    local set, names = {}, {}
    for name, vnums in pairs(labs) do
      names[#names + 1] = name
      for _, v in ipairs(vnums) do set[v] = true end
    end
    table.sort(names)
    T.go_nearest(set, "label " .. table.concat(names, "/"), "only")
    return
  end
  local set = {}
  for _, vs in pairs(rooms_matching(text, zone)) do
    for v in pairs(vs) do set[v] = true end
  end
  if next(set) == nil then
    warn("[travel] ga: no label or room here matches \"" .. text .. "\" - g " .. text .. " searches everywhere." .. no_labels())
    return
  end
  T.go_nearest(set, "\"" .. text .. "\"", "only")
end)

-- map route <text>: the route there, shown, not walked (g walks it)
local function find(args, title, act)
  local text = trim(args):lower()
  local v = tonumber(text)
  if v then
    if not M.rooms[v] then warn("[travel] room " .. v .. " isn't on the map."); return end
    local from = here()
    if not from then return end
    local found, prev, how = T.nearest(from, { [v] = true })
    if not found then warn("[travel] " .. title .. ": no route to room " .. v .. "."); return end
    act(prev, how, found, "room " .. v)
    return
  end
  local choices = {}
  for name, vnums in pairs(labels_matching(text)) do
    local r = M.rooms[vnums[1]]
    choices[#choices + 1] = { text = name, desc = "label, " .. area_label(r and r.area),
                              set = set_of(vnums), what = "label " .. name }
  end
  local zones = text == "" and {} or areas_matching(text)
  if text == "" then for zone in pairs(areas.data) do zones[#zones + 1] = zone end end
  for _, zone in ipairs(zones) do choices[#choices + 1] = zone_choice(zone) end
  if text ~= "" then
    for key, set in pairs(rooms_matching(text)) do
      local name, area = key:match("^(.*)\t(.*)$")
      choices[#choices + 1] = { text = name, desc = "room, " .. area_label(area), set = set, what = name }
    end
  end
  if #choices == 0 then warn("[travel] " .. title .. ": nothing matches \"" .. text .. "\"." .. no_labels()); return end
  choose(title, choices, nil, act)
end

function T.route(args)
  if trim(args) == "" then warn("[travel] map route <label|area|room|vnum>"); return end
  find(args, "map route", show)
end

-- A limited-use portal (private/playerdata/characters/<name>/portals.lua: zone set, no vnum, so routes never
-- spend it) is tried first by g <its area>, from outside that area: "get" it
-- from the bag, and only on the game's "You get ..." hold and enter it. No
-- such reply within 2 s (none left in the bag): `fallback`, the usual way
local function try_limited(zone, fallback)
  local p
  for _, q in pairs(cfg().portals) do
    if q.zone == zone and not q.vnum then p = q end
  end
  local r = M.here and M.rooms[M.here]
  if not p or not r or r.area == zone or blocks(r, "1", "3") or tier_level() < (p.lvl or 0) then
    fallback()
    return
  end
  local cmds, done = portal_cmds(p.obj), false
  if not cmds then fallback(); return end
  local got = rune.trigger.regex("^You get .* from ", function()
    if done then return end
    done = true
    say("[travel] portal " .. p.obj)
    rune.send_raw(table.concat(cmds, "\n", 2))
  end, { name = "travel_limited", once = true })
  rune.timer.after(2, function()
    if done then return end
    done = true
    got:remove()
    fallback()
  end)
  rune.send_raw(cmds[1])
end

-- Home sent (g, qc) - your character's home.cmd ("home" with a manor,
-- else "recall") - and `extra` after it in the same send
local rdbg = require("client.debug").topic("roomscript", "room scripts (A.on_room, the home chores): each arrival, what ran, what was hidden")
function T.send_home(extra)
  local cmd = player.get("home").cmd
  if rdbg.on then rdbg.log("home: sent " .. cmd .. (extra and (", " .. extra) or "")) end
  rune.send_raw(cmd .. (extra and ("\n" .. extra) or ""))
end

-- One at a time: while something at home hides lines (a private zone
-- script's home chores), a g or qc typed waits (a second hider would show the hidden
-- lines): held here, not sent, and run as it ends. One waits at most; a
-- later one replaces it.
-- T.home_busy(name, fn): fn() is true while that one runs (a second call
-- with the same name replaces it - a zone script loaded again); its owner
-- calls T.home_done() as it ends
local busy = {}
local waiting   -- the g or qc typed while one ran
function T.home_busy(name, fn) busy[name] = fn end
function T.home_running()
  for _, on in pairs(busy) do if on() then return true end end
  return false
end
-- True if fn is held for later (one is running); `who` names it ("[quest] qc")
function T.home_after(fn, who)
  if not T.home_running() then return false end
  waiting = fn
  say(who .. ": waiting for the home chores to finish.")
  return true
end
function T.home_done()
  if not waiting or T.home_running() then return end
  local fn = waiting
  waiting = nil
  fn()
end

-- In a no-recall room (data 2 or 3): the cheapest way to a room that
-- allows home - exits, or a portal where the room allows one (the held
-- default portal is one "enter", to 38701) - then fn() there: a state
-- where the next move can be made (home is never sent where the game
-- refuses it). Returns true if it took
-- over (on the way, or no way out - warned); false: home works here, go on.
-- A walk that goes wrong never calls fn: what it says is the news
function T.walk_out(fn, who)
  local from = M.here
  local r = from and M.rooms[from]
  if not blocks(r, "2", "3") then return false end
  local found, prev, how = T.search(from, function(x)
    local q = M.rooms[x]
    return q and not blocks(q, "2", "3")
  end)
  if not found then
    warn(who .. ": this room doesn't allow home, and the map has no way to one that does.")
    return true
  end
  say(who .. ": no home here - to the nearest room that allows it first.")
  local chain, rooms = T.path(prev, how, found)
  send_walk(chain, rooms, "a room that allows home")
  if plan then plan.done = fn end
  return true
end

local function home_routine()
  if T.home_after(home_routine, "[travel] g") then return end
  if T.walk_out(home_routine, "[travel] g") then return end
  T.send_home()
end
T.home = home_routine   -- g, for other modules

-- To one of `zones`, the nearest (a picker if several reach): one zone's
-- limited portal first; no route on the map: home and the game's runto
-- with `rt`. `what` names it in the message. One zone, and you're in it:
-- home, then to it from there
local function go_zones(zones, rt, what)
  local function route()
    local choices = {}
    for _, zone in ipairs(zones) do choices[#choices + 1] = zone_choice(zone) end
    choose("g", choices, function() runto(what, rt) end)
  end
  if #zones == 1 then
    local r = M.here and M.rooms[M.here]
    if r and r.area == zones[1] then walk_from_home(zones[1], "area " .. zones[1]); return end
    try_limited(zones[1], route)
    return
  end
  route()
end

-- g: the home routine. g <area>: an area - exact zone or keyword, else part
-- of a name (a picker if several). An area the map can't route to (not
-- mapped, or no mapped way in) falls back to the game's runto, from home.
-- No area matches: the rooms with a label starting with it - any in this area: exactly as ga, the nearest of them,
-- walked (no home or portal; others elsewhere ignored); none here: just
-- one elsewhere, there, several, a picker - any route, home and portals.
-- A number: that vnum. Last of all (no area or label): rooms whose name
-- contains it, anywhere - one: there; several: a picker
rune.alias.exact("g", function(args)
  local text = trim(args):lower()
  -- (not "return rune.send_raw": an alias's return value is run as a command)
  if text == "" then
    home_routine()
    return
  end
  -- A vnum on the map: there, any route
  local v = text:match("^%d+$") and tonumber(text)
  if v then
    if not M.rooms[v] then warn("[travel] g: room " .. v .. " isn't on the map."); return end
    T.go_vnum(v, "room " .. v)
    return
  end
  local zones = areas_matching(text)
  if zones[1] then go_zones(zones, text, "\"" .. text .. "\""); return end
  local labs, n = labels_matching(text)
  if n == 0 then
    -- Last: rooms whose name contains it, anywhere - one: there; several: a
    -- picker with a row per room (same-named rooms told apart by vnum), the
    -- ones in this area first, each group nearest first
    local hr = M.here and M.rooms[M.here]
    local zone = hr and hr.area ~= "" and hr.area or nil
    local choices = {}
    for key, set in pairs(rooms_matching(text)) do
      local name, area = key:match("^(.*)\t(.*)$")
      local desc, rank = "room, " .. area_label(area), area == zone and 0 or 1
      for v in pairs(set) do
        choices[#choices + 1] = { text = name, desc = desc .. " (" .. v .. ")", set = { [v] = true },
                                  what = name, rank = rank }
      end
    end
    if #choices == 0 then warn("[travel] g: no area, label or room matches \"" .. text .. "\"." .. no_labels()); return end
    if #choices == 1 then T.go_nearest(choices[1].set, choices[1].what); return end
    choose("g", choices)
    return
  end
  local hr = M.here and M.rooms[M.here]
  local zone = hr and hr.area ~= "" and hr.area or nil
  local here_c, else_c = {}, {}   -- one choice per labelled room
  for name, vnums in pairs(labs) do
    for _, v in ipairs(vnums) do
      local r = M.rooms[v]
      local c = { text = name, desc = "label, " .. area_label(r and r.area) .. " (" .. v .. ")",
                  set = { [v] = true }, what = "label " .. name }
      if zone and r and r.area == zone then here_c[#here_c + 1] = c else else_c[#else_c + 1] = c end
    end
  end
  -- Any in this area: exactly as ga - the nearest, walked (no home or
  -- portal: the map learns no-recall rooms one refusal at a time, and a
  -- route home from an unmarked neighbor can fail - nynewoods' festival).
  -- None here: one elsewhere, any route; several, a picker
  if #here_c > 0 then
    local set, names, seen = {}, {}, {}
    for _, c in ipairs(here_c) do
      for v in pairs(c.set) do set[v] = true end
      if not seen[c.text] then seen[c.text] = true; names[#names + 1] = c.text end
    end
    table.sort(names)
    T.go_nearest(set, "label " .. table.concat(names, "/"), "only")
    return
  end
  if #else_c == 1 then T.go_nearest(else_c[1].set, else_c[1].what); return end
  choose("g", else_c)
end)

-- To an area by zone, as g <area> does (for qx, modules/cpquest/quest.lua)
-- An area of several zones (area_zones) is reached at its nearest room in
-- any of them - a portal into one of them ends the route there
function T.go_area(zone)
  local rt = (areas.data[zone] or {}).kw or zone
  local zones = area_zones(zone)
  if #zones == 1 then go_zones({ zone }, rt, area_label(zone)); return end
  local is, rooms = set_of(zones), {}
  for v, r in pairs(M.rooms) do
    if is[r.area] then rooms[v] = true end
  end
  try_limited(zone, function()
    local c = zone_choice(zone)
    c.zone, c.set = nil, rooms   -- every zone of the area
    choose("g", { c }, function() runto(area_label(zone), rt) end)
  end)
end

-- where -----------------------------------------------------------------
-- For modules/target/init.lua. The where reply (tags where on) is the tag line, ONE
-- answer line - the mob's name in a 30-column field, a space, its room - or
-- "There is no <mob> around here.", then the closing tag. The answer can
-- also come on the tag's own line, the closing tag too. where only covers
-- your own area, and some areas refuse it ("There are too many doors ...").

-- One of `zones`, chosen: each is a choice, measured to its entrance (its
-- room nearest you) - one reachable goes straight there, several open the
-- picker (nearest first, with its steps). It walks to the entrance only;
-- on_pick(zone) runs as the walk is sent. For a campaign room name several
-- areas share (modules/cpquest/campaign.lua). rank (optional): zone -> number, lower
-- listed first, then nearest (campaign: your level in the area's range first)
function T.go_area_of(zones, title, on_pick, rank)
  local choices = {}
  for _, z in ipairs(zones) do
    local c = zone_choice(z)
    c.rank = rank and rank[z]
    choices[#choices + 1] = c
  end
  choose(title, choices, nil, function(prev, how, v, w)
    on_pick(M.rooms[v].area)
    walk(prev, how, v, w)
  end)
end

-- To the room named `room` in `zone` - the nearest, if several share it.
-- In the area you're in: walked when the map has a way on foot, else by
-- any route (home, portals)
function T.go_room(zone, room, what)
  local set = {}
  for v, r in pairs(M.rooms) do
    if areas.same_area(r.area, zone) and plain_name(r):lower() == room:lower() then set[v] = true end
  end
  if next(set) == nil then
    warn("[travel] no room named \"" .. room .. "\" in " .. area_label(zone) .. " on the map.")
    return
  end
  local r = M.here and M.rooms[M.here]
  T.go_nearest(set, what, r and areas.same_area(r.area, zone) and "first" or nil)
end

-- The zones holding a room of each name: names = { [name] = true }, any
-- case. One pass over the map for them all. Returns name -> { zone, ... }
function T.zones_with_rooms(names)
  local want, out = {}, {}
  for n in pairs(names) do want[n:lower()] = n; out[n] = {} end
  local seen = {}
  for _, r in pairs(M.rooms) do
    local n = want[plain_name(r):lower()]
    if n and not seen[n .. "\t" .. r.area] then
      seen[n .. "\t" .. r.area] = true
      table.insert(out[n], r.area)
    end
  end
  return out
end

-- Help (client/help.lua): /help
local help = require("client.help")
help.add("g", "g [area|label|vnum|room]", "universal go - bare: the home routine (in a no-recall room, after getting to the nearest one allowing home - walking, or a portal); with an area: go there (a picker if several match); no area matches: a labelled room - in this area as ga does (nearest, walked), else the one anywhere; several elsewhere: a picker; a number: that vnum; else rooms named with it")
help.add("ga", "ga <text>", "this area: the nearest room labelled or named <text>, walked")
help.add("map route", "map route <text>", "the route to a label, area, room name or vnum - shown, not walked, and copied (3n2e;open north;north)")
help.add("13s", "13s, 3e2n ...", "speedwalk: a count and a direction letter, run together")

-- portal [name]: the portal whose key in
-- private/playerdata/characters/<name>/portals.lua holds <name> (portal gwill: both "... gwillim" keys),
-- got from {portalbag} and worn; several hold it: a picker. Bare: wear the
-- default portal. Whatever was in the portal slot before goes back in the
-- bag - read from invmon (what's worn), not remembered here, so a get the
-- game refuses changes nothing - except the default portal, which comes
-- off into inventory and stays there. Nothing known about the slot yet
-- (before invmon's login eqdata): nothing put back
local invmon = require("modules.core.invmon")   -- what's in the portal slot
local PORTAL_LOC = 31   -- the portal's wear location (modules/eq/init.lua's PORTAL)
local function in_slot()
  for id, loc in pairs(invmon.worn) do
    if tonumber(loc) == PORTAL_LOC then return id end
  end
end
rune.alias.exact("portal", function(args)
  local bag = player.get("portalbag", "[portal]")
  if not bag then return end   -- it said why
  local pcfg = cfg()
  local default_portal = tostring(pcfg.default_portal)
  -- the one in the slot, unless it's the default: back in the bag after
  local function put_back()
    local cur = in_slot()
    return (cur and cur ~= default_portal) and ("\nput " .. cur .. " " .. bag) or ""
  end
  local word = util.trim(args):lower()
  if word == "" then
    if invmon.where(default_portal) then util.say("[portal] already wearing the default portal."); return end
    rune.send_raw("wear " .. default_portal .. put_back())
    return
  end
  local hits = {}
  for name, p in pairs(pcfg.portals) do
    if name:find(word, 1, true) then hits[#hits + 1] = { text = name, desc = p.obj, value = p.obj } end
  end
  local function wear(obj)
    obj = tostring(obj)
    if invmon.where(obj) then util.say("[portal] already wearing it."); return end
    rune.send_raw("get " .. obj .. " " .. bag .. "\nwear " .. obj .. put_back())
  end
  if #hits == 0 then util.warn("[portal] no portal called " .. word); return end
  if #hits == 1 then wear(hits[1].value); return end
  table.sort(hits, function(a, b) return a.text < b.text end)
  rune.ui.picker.show({ title = "portal " .. word, items = hits, on_select = wear })
end)
help.add("portal", "portal [name]", "get the portal named <name> (any part of its key in private/playerdata/characters/<name>/portals.lua; several: a picker) from your portalbag and wear it; bare: wear the default portal. The one it replaces goes back in the bag (the default stays in inventory)")

M.sub("route", T.route)   -- map route <text>

return T
