-- One version of the code, timed: bench.lua <tests dir> <code root> <empty folder>
-- Prints "name <tab> value <tab> unit" lines; compare.py runs it on several
-- versions and compares them. Everything goes in the way the game and you put
-- it in (GMCP, lines, commands), so that older versions can run it too; what
-- a version can't do is left out, and compare.py says so.
-- Rune itself is a stand-in here: its own work (regex triggers, drawing the
-- screen, printing) isn't in these numbers.
T, ROOT = arg[1], arg[2]; local TMP = arg[3]
package.path = ROOT .. "/?.lua;" .. ROOT .. "/?/init.lua"
local clock = os.clock
io.stdout:setvbuf("line")
local function out(name, value, unit) print(("%s\t%.6g\t%s"):format(name, value, unit)) end

local MAPDIR = TMP .. "/private/moduledata/map"
os.execute("mkdir -p '" .. MAPDIR .. "' '" .. TMP .. "/private/moduledata/inviter'")
dofile(T .. "/fake_map.lua")(MAPDIR .. "/aard.map", 35000)

local H = { dir = TMP, home = 1005, portals = { default_portal = "obj1", portal_cost = 6, portals = {} },
            zone_of = function(p) return p:match("^Area (%d+)$") and "area" .. p:match("%d+") end }
for i = 1, 40 do H.portals.portals["p" .. i] = { obj = "obj" .. i, vnum = 1000 + i * 800, lvl = 1 } end
local R = dofile(T .. "/game.lua")(H)
package.preload["modules.target"] = function() return H.auto{ get = function() end } end
collectgarbage(); collectgarbage()
local mem, t0 = collectgarbage("count"), clock()
local M = require("modules.map")
for _, m in ipairs{ "core.tags", "travel", "cpquest.campaign", "affects", "moons", "queueheal", "spellup", "defer", "inviter" } do
  m = "modules." .. m
  local good, err = pcall(require, m)
  if not good then   -- an older version may not have it; anything else is a failure
    if not tostring(err):find("module '" .. m .. "' not found", 1, true) then error(err, 0) end
    io.stderr:write("no ", m, " in this version\n")
  end
end
out("load the modules and the map", (clock() - t0) * 1000, "ms")
rune.echo = function() end; rune.send_raw = function() end; rune.gmcp.send = function() end
rune.clipboard = { set = function() end }
R.gmcp("char.base", { name = "Fake", subclass = "Shaman", tier = 9 })
R.gmcp("char.status", { state = 3, level = 201 })
M.here = 1001
collectgarbage(); collectgarbage()
out("memory after loading", (collectgarbage("count") - mem) / 1024, "MB")
for _ = 1, 3 do   -- answer what a login asks
  for _, l in ipairs{ "You are not currently on a campaign.", "{spellheaders affected}", "{/spellheaders}", "{recoveries affected}",
    "{/recoveries}", "You don't currently have a totem.", "You need to be outside to check the weather." } do R.line(l) end
end
R.pass(400)
local live = 0
for _, t in ipairs(R.trigs) do if not t.dead and t.on then live = live + 1 end end
out("triggers on while idle", live, "count")

-- The best of several batches: the least disturbed one
local function bench(name, unit, scale, reps, fn)
  local good, err = pcall(function()
    fn(1)
    local best = math.huge
    for _ = 1, 5 do
      collectgarbage()
      local t = clock()
      for i = 1, reps do fn(i) end
      best = math.min(best, (clock() - t) / reps)
    end
    out(name, best * scale, unit)
  end)
  if not good then io.stderr:write(name, ": ", tostring(err), "\n") end
end

-- Handlers of a GMCP package, called straight: the stand-in's own work left out
local function gmcp(p)
  local fns = {}
  for _, h in ipairs(R.gm) do if h.p == p and not h.dead then fns[#fns + 1] = h.fn end end
  return function(d) for i = 1, #fns do fns[i](d) end end
end
local walks, vnums = {}, {}
for v in pairs(M.rooms) do vnums[#vnums + 1] = v end
table.sort(vnums)
for i = 1, 300 do
  local v = vnums[i]; local r, exits = M.rooms[v], {}
  for name, e in pairs(r.exits) do if #name == 1 then exits[name] = e.to end end
  walks[i] = { num = v, zone = r.area, name = r.name, terrain = r.terrain, exits = exits }
end
local on_room, on_status = gmcp("room.info"), gmcp("char.status")
bench("enter a room", "us", 1e6, 20000, function(i) on_room(walks[i % #walks + 1]) end)
local status = { { state = 3, level = 201, tnl = 100, align = 5, enemy = "", enemypct = 0 }, { state = 3, level = 201, tnl = 99, align = 5, enemy = "", enemypct = 0 } }
bench("char.status", "us", 1e6, 50000, function(i) on_status(status[i % 2 + 1]) end)
local SL = { "{spellheaders affected}" }
for i = 1, 40 do SL[#SL + 1] = i .. ",spell " .. i .. ",2,221,100,-1,1" end
for _, l in ipairs{ "{/spellheaders}", "{recoveries affected}", "{/recoveries}" } do SL[#SL + 1] = l end
bench("an slist reply, 40 spells", "us", 1e6, 100, function() for _, l in ipairs(SL) do R.line(l) end end)

-- Routes, by command. The same rooms for every version: spread over the map
local function each(l, from) local i = 0; return function() i = i % #l + 1; M.here = from or l[(i * 7) % #l + 1]; R.al.map("route " .. l[i]) end end
local far, near = {}, {}
for i = 1, 20 do far[i] = vnums[(i * 7919) % #vnums + 1]; near[i] = vnums[i * 12] end
bench("map route, anywhere", "ms", 1e3, 20, each(far))
bench("map route, near", "ms", 1e3, 20, each(near, 1001))
rune.ui.picker = { show = function() end }
bench("map route to a room by name", "ms", 1e3, 5, function(i) M.here = 1001; R.al.map("route hall " .. far[i]) end)
bench("map route after a map edit", "ms", 1e3, 5, function(i)
  M.set_exit(vnums[900], "enter hole" .. i, vnums[901], ""); M.here = 1001; R.al.map("route " .. far[i])
end)

-- A campaign seen for the first time: its areas measured from each other
local round = 0
bench("cp check, 10 new areas", "ms", 1e3, 1, function()
  round = round + 1
  local v = vnums[1]; M.here = v
  R.gmcp("room.info", { num = v, zone = "area1", name = "", terrain = "", exits = {} })
  R.al.cp("check")
  for i = 1, 10 do R.line(("You still have to kill a rat (Area %d)"):format(round * 10 + i)) end
  R.line("Note: Dead means that the target is dead."); R.line("You have 1 days, 2 hours and 3 minutes left to finish this campaign.")
  R.pass(10)
end)
bench("save the map", "ms", 1e3, 1, function() assert(M.save()) end)
