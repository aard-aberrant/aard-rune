-- Route search, against a simple reference search written from the rules, on a
-- made-up map that's edited as it goes; and the commands that use it
-- scenarios: check1 check2 check3 (a seed each) commands
T, ROOT = arg[1], arg[2]; local WHICH, TMP = arg[3], arg[4]
package.path = ROOT .. "/?.lua;" .. ROOT .. "/?/init.lua"
local fails, n = 0, 0
local function ok(c, m) n = n + 1; if not c then fails = fails + 1; if fails <= 10 then print("  FAIL " .. m) end end end

local H = { dir = TMP, home = 1005, portals = { default_portal = "obj1", portal_cost = 6, portals = {} } }
local R = dofile(T .. "/game.lua")(H)
os.execute("mkdir -p '" .. TMP .. "/private/moduledata/map'")
dofile(T .. "/fake_map.lua")(TMP .. "/private/moduledata/map/aard.map", 3000)
local M, N = require("modules.map"), require("modules.travel")
local rooms, game, echo = M.rooms, H.game, rune.echo
H.login()
game.level, game.tier = 100, 0

math.randomseed(tonumber(WHICH:match("%d")) or 1)
local function pick(t) return t[math.random(#t)] end
local all, blocked, by_area = {}, {}, {}
for v, r in pairs(rooms) do
  all[#all + 1] = v
  if r.data ~= "" then blocked[#blocked + 1] = v end
  by_area[r.area] = by_area[r.area] or {}
  table.insert(by_area[r.area], v)
end
table.sort(all); table.sort(blocked)
for _, l in pairs(by_area) do table.sort(l) end
for i = 1, 12 do H.portals.portals["p" .. i] = { obj = "obj" .. i, vnum = all[i * 230], lvl = i == 7 and 150 or 10 } end
H.portals.portals.once = { obj = "obj20", zone = "area4" }   -- no room: routes never use it

-- The rules, put simply: every step out of a room, { to, cost }
local function steps(v, walk_only)
  local out, r = {}, rooms[v]
  for _, e in pairs(r.exits) do
    if e.flags ~= "2" and rooms[e.to] then out[#out + 1] = { e.to, 1 } end
  end
  if not walk_only then
    if r.data ~= "1" and r.data ~= "3" then
      for _, p in pairs(H.portals.portals) do
        if p.vnum and p.lvl <= 100 then out[#out + 1] = { p.vnum, p.obj == "obj1" and 1 or 6 } end
      end
    end
    if r.data ~= "2" and r.data ~= "3" then out[#out + 1] = { H.home, 1 } end
  end
  return out
end
-- vnum -> its cost from `from`
local function reference(from, walk_only)
  local dist, at, c, top = { [from] = 0 }, { [0] = { from } }, 0, 0
  while c <= top do
    for _, v in ipairs(at[c] or {}) do
      if dist[v] == c then
        for _, s in ipairs(steps(v, walk_only)) do
          local d = c + s[2]
          if not dist[s[1]] or d < dist[s[1]] then
            dist[s[1]] = d; at[d] = at[d] or {}; table.insert(at[d], s[1]); top = math.max(top, d)
          end
        end
      end
    end
    c = c + 1
  end
  return dist
end
-- A route walked step by step on the map: its cost and last room, or nil and what's wrong
local function walk(from, chain, rs, walk_only)
  local at, c = from, 0
  for k, s in ipairs(chain) do
    local to, d = rs[k], rooms[at].data
    local pname = s.name:match("^portal (.+)$")
    if s.name == "home" and type(s.cmds) == "string" and to == H.home then
      if walk_only or d == "2" or d == "3" then return nil, "home where it can't be used" end
      c = c + 1
    elseif pname then
      local p = H.portals.portals[pname]
      if walk_only or d == "1" or d == "3" or p.vnum ~= to or p.lvl > 100 then return nil, "portal " .. pname .. " can't be used" end
      c = c + (p.obj == "obj1" and 1 or 6)
    else
      local e = rooms[at].exits[s.name]
      if not e or e.to ~= to or e.flags == "2" then return nil, "no exit " .. s.name .. " from " .. at end
      if s.cmds ~= (e.cmds ~= "" and e.cmds or s.name) then return nil, "wrong commands for " .. s.name end
      c = c + 1
    end
    at = to
  end
  return c, at
end
local function compare(what, from, set, walk_only)
  local dist, want = reference(from, walk_only), nil
  for v in pairs(set) do if dist[v] and (not want or dist[v] < want) then want = dist[v] end end
  local f1, p1, h1, c1 = N.nearest(from, set, walk_only)
  local f2, p2, h2, d2 = N.search(from, function(v) return set[v] end, walk_only)
  what = what .. " from " .. from .. ": "
  ok((f1 and c1) == want, what .. "nearest costs " .. tostring(f1 and c1) .. ", should be " .. tostring(want))
  ok((f2 and d2[f2]) == want, what .. "search costs " .. tostring(f2 and d2[f2]) .. ", should be " .. tostring(want))
  for name, x in pairs{ nearest = { f1, p1, h1 }, search = { f2, p2, h2 } } do
    if x[1] and want then
      local c, at = walk(from, select(1, N.path(x[2], x[3], x[1])), select(2, N.path(x[2], x[3], x[1])), walk_only)
      ok(c == want and at == x[1] and set[at], what .. name .. "'s route: " .. tostring(c) .. " " .. tostring(at))
    end
  end
end
-- The kept exit lists hold exactly the exits routes may take
local function lists_right()
  local count, bad = 0, 0
  local out, into = M.links()
  for v, l in pairs(out) do
    for i = 1, #l, 2 do
      count = count + 1
      local e = rooms[v].exits[l[i + 1]]
      if not e or e.to ~= l[i] or e.flags == "2" then bad = bad + 1 end
    end
  end
  for _, l in pairs(into) do count = count - #l / 2 end
  for v, r in pairs(rooms) do
    local have = {}
    for i = 1, #(out[v] or {}), 2 do have[out[v][i + 1]] = true end
    for name, e in pairs(r.exits) do if e.flags ~= "2" and rooms[e.to] and not have[name] then bad = bad + 1 end end
  end
  return bad == 0 and count == 0
end

if WHICH:find("check", 1, true) then
  local fresh = 900000
  rune.echo = function() end
  for round = 1, 6 do
    for _ = 1, 8 do
      local a = pick(all)
      compare("a room", a, { [pick(all)] = true })
      compare("from a blocked room", pick(blocked), { [pick(all)] = true })
      compare("walking", a, { [pick(by_area[rooms[a].area])] = true }, true)
      local set = {}; for _ = 1, 5 do set[pick(all)] = true end
      compare("nearest of 5", a, set)
    end
    ok(lists_right(), "exit lists, round " .. round)
    for _ = 1, 25 do   -- edits, through the map's own calls
      local k, a, b = math.random(6), pick(all), pick(all)
      local name = next(rooms[a].exits)
      M.here = a
      if k == 1 then M.set_exit(a, "enter hole" .. math.random(99), b, "")
      elseif k == 2 and name then M.avoid(name, true)
      elseif k == 3 and name then M.avoid(name, false)
      elseif k == 4 and name then M.unlink(name)
      elseif k == 5 then   -- an exit to a room not seen yet, then the room
        fresh = fresh + 1
        M.room_info({ num = a, name = rooms[a].name, zone = rooms[a].area, terrain = "x", exits = { ["x" .. fresh] = fresh } })
        M.room_info({ num = fresh, name = "new", zone = "area2", terrain = "x", exits = { s = a } })
        all[#all + 1] = fresh; table.insert(by_area.area2, fresh)
      else M.room_info({ num = a, name = "", zone = rooms[a].area, terrain = "x", exits = { ["y" .. round] = b } }) end
      if k >= 5 then compare("just after GMCP's exits", a, { [pick(all)] = true }) end
    end
    ok(lists_right(), "exit lists after edits, round " .. round)
  end
elseif WHICH == "commands" then
  R.took(); R.words()
  rune.clipboard = { set = function(s) R.clip = s end }
  rune.ui.picker = { show = function(o) R.pick = o end }
  local from = by_area.area1[1]; M.here = from
  local dist, far = reference(from), nil
  for _, v in ipairs(all) do if dist[v] and (not far or dist[v] > dist[far]) then far = v end end
  local lone; for _, v in ipairs(all) do if not dist[v] then lone = v; break end end
  R.al.g(tostring(far)); ok(#R.sent > 0, "g <vnum> walks"); R.took(); R.words()
  M.here = from
  R.al.g(tostring(from)); ok(R.words():find("already", 1, true) and R.took() == "", "g to where you are")
  R.al.g("999999"); ok(R.words():find("isn't on the map", 1, true), "g to a room not on the map")
  R.al.map("route " .. far); ok(R.clip and R.took() == "" and #R.said > 2, "map route shows and copies, sends nothing"); R.words()
  R.al.map("route " .. lone); ok(R.words():find("no route", 1, true), "map route with no way there")
  R.al.map("route of area 5"); ok(R.pick and #R.pick.items > 1 and R.pick.items[1].desc:find("%d+ steps"), "several matches open the picker")
  R.clip = nil; R.pick.on_select(1); ok(R.clip, "picking one shows its route")
  M.here = from; R.took(); R.al.ga("hall " .. by_area.area1[40]); ok(#R.sent > 0 or #R.said > 0, "ga answers")
else error("no such scenario: " .. tostring(WHICH)) end
rune.echo = echo
print(("%s: %d checks, %d failed"):format(WHICH, n, fails))
os.exit(fails == 0 and 0 or 1)
