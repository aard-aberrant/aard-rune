-- Smaller fixes: map plan, login actions, su, the disabled alert, the area
-- picker, campaign order
-- scenarios: plan login su alerts travel camp
T, ROOT = arg[1], arg[2]; local WHICH, TMP = arg[3], arg[4]
package.path = ROOT .. "/?.lua;" .. ROOT .. "/?/init.lua"
local fails, n = 0, 0
local function ok(c, m) n = n + 1; if not c then fails = fails + 1; print("  FAIL " .. m) end end
local R = dofile(T .. "/mock.lua")
-- names, removal, session, picker
rune.gmcp.on = function(p, fn, o) R.gm[#R.gm+1] = { p = p, fn = fn, name = o and o.name }; return { remove = function() end } end
rune.gmcp.remove = function(nm) for _, h in ipairs(R.gm) do if h.name == nm then h.dead = true end end end
rune.gmcp.send = function(s) R.sent[#R.sent+1] = "gmcp:" .. s end
local ses = {}; rune.session = { get = function(k) return ses[k] end, set = function(k, v) ses[k] = v end }
rune.ui.picker = { show = function(o) R.pick = o end }
local function auto(extra)
  return setmetatable(extra or {}, { __index = function(t, k) return function() end end })
end
local pl = package.preload
local function handle() return { remove = function() end, enable = function() end, disable = function() end, cancel = function() end } end
rune.trigger.regex = function() return handle() end
rune.hooks.enable, rune.hooks.disable = function() end, function() end
setmetatable(rune.alias, { __index = function() return function() return handle() end end })
rune.gmcp.subscribe = function() end
local kv = {}
pl["client.ui.view"] = function() return auto{ provides = function() return auto{ setter = function() return function() end end, toucher = function() return function() end end, set = function(k, v) kv[k] = v end } end, data = function() end, get = function() end } end
pl["client.help"] = function() return auto{} end
local function up(fn, name, v)   -- an upvalue read, or set
  for i = 1, 250 do local k, x = debug.getupvalue(fn, i); if not k then return end
    if k == name then if v ~= nil then debug.setupvalue(fn, i, v) end return x, true end end
end
-- map: 1-2-3-4 in a line; zone a:1,2 b:3 c:4 ; 9 alone in zone z; 5 off 1 in zone d
local rooms = {}
local function room(v, zone, exits) local e = {}; for d, to in pairs(exits) do e[d] = { to = to, cmds = "", flags = "" } end
  rooms[v] = { name = "room" .. v, area = zone, exits = e, flags = "", noportal="", norecall="" } end
room(1, "a", { e = 2, s = 5 }); room(2, "a", { w = 1, e = 3 }); room(3, "b", { w = 2, e = 4 }); room(4, "c", { w = 3 })
room(5, "d", { n = 1 }); room(9, "z", {}); room(8, "y", {})
local function links() local o, i = {}, {}
  for v, r in pairs(rooms) do for d, e in pairs(r.exits) do if rooms[e.to] and e.flags ~= "2" then
    o[v] = o[v] or {}; i[e.to] = i[e.to] or {}; table.insert(o[v], e.to); table.insert(o[v], d); table.insert(i[e.to], v); table.insert(i[e.to], d) end end end
  return o, i end
local M = auto{ links = links, rooms = rooms, here = 1, sub = function() end, areas = {} }
pl["modules.map"] = function() return M end; pl["modules.map.store"] = function() return M end
local P = auto{ mine = function() return {} end, data = function() return {} end, get = function(k) if k == "home" then return { vnum = 99, cmd = "home" } end return R.su end, class = function() end, fill = function(s) return s end, home = 99 }
pl["modules.core.player"] = function() return P end
pl["modules.core.tags"] = function() return auto{} end
pl["modules.core.areas"] = function() return auto{ data = {} } end
pl["modules.core.invmon"] = function() return auto{ wear = {}, equipped = function() end } end

if WHICH == "plan" then
  local m = require("modules.map.plan")
  local raw = rune.send_raw
  M.set_exit = function() end
  m.command("record"); rune.send_raw("enter hole"); R.gmcp("room.info", { num = 2 })
  rune.send_raw("pending")
  R.took(); R.words()
  R.fire(R.hk, "disconnected")
  local w = R.words()
  ok(w:find("recording stopped", 1, true), "says recording stopped")
  ok(rune.send_raw == raw, "wrapper off")
  rune.send_raw("fakename"); rune.send_raw("fakepass"); R.gmcp("room.info", { num = 4 })
  ok(R.took() == "fakename|fakepass", "login lines still go out")
  R.words(); m.command("show"); w = R.words()
  ok(not w:find("fakepass", 1, true), "password not in the plan")
  ok(w:find("enter hole", 1, true), "plan kept")
  ok(not w:find("pending", 1, true), "unfinished lines gone")
  m.command("record"); ok(rune.send_raw ~= raw, "can record again"); m.command("record cancel")
  R.words(); R.fire(R.hk, "disconnected"); ok(R.words() == "", "silent when not recording")
elseif WHICH == "login" then
  R.game = nil; pl["modules.core.game"] = nil
  local g = require("modules.core.game")
  local ran = {}
  g.on_login(function() ran[#ran+1] = 1 end)
  g.on_login(function() error("boom") end)
  g.on_login(function() ran[#ran+1] = 3; g.on_login(function() ran[#ran+1] = 4 end) end)
  g.on_login(function() error("second") end)
  local good, err = pcall(R.gmcp, "char.base", { name = "Fake" })
  ok(table.concat(ran, ",") == "1,3,4", "later and added ones run: " .. table.concat(ran, ","))
  ok(not good and tostring(err):find("boom") and not tostring(err):find("second"), "first error raised")
  ok(pcall(R.gmcp, "char.base", {}), "not again at the next char.base")
elseif WHICH == "su" then
  R.su = "spellup %0"
  local real_game = R.game; real_game.defer = function() end; real_game.defer_cancel = function() end
  local s = require("modules.spellup")
  s.su(""); R.pass(61); ok(R.words():find("no spellups sent", 1, true), "first reply lost: not sent")
  R.took(); s.su("", nil, function() end); R.gmcp("config", { autoassist = "NO" })
  ok(R.took():find("spellup", 1, true), "sent"); R.words(); R.pass(301); local w = R.words()
  ok(w:find("spellups were sent", 1, true) and not w:find("no spellups", 1, true), "marker lost: says sent: " .. w)
  ok(w:find("300 s", 1, true), "right seconds")
  s.su(""); ok(R.took():find("config", 1, true), "works after")
elseif WHICH == "alerts" then
  require("client.alerts")
  local order = {}
  local util = require("client.util")
  R.words(); R.fire(R.hk, "quarantined", { label = "bar x", reason = "errors" })
  local w = R.words(); ok(w:find("bar x", 1, true) and w:find("/reload", 1, true), "red line")
  ok(kv["alert.crit.title"] == "DISABLED" and kv["alert.crit.text"] == "bar x - 3 errors in a row", "alert too")
  R.fire(R.hk, "quarantined", { label = "y", reason = "watchdog" }); ok(R.words():find("ran too long", 1, true), "watchdog")
elseif WHICH == "travel" then
  local T_ = require("modules.travel")
  R.took(); R.words()
  -- picker, moved while open, act not walk
  local got; local base = T_.go_area_of
  T_.go_area_of({ "b", "c" }, "cn", function(z) got = z end)
  ok(R.pick, "picker open"); M.here = 5; R.took(); R.pick.on_select(1)
  local s = R.took(); ok(got == "b" and s:find("n", 1, true), "moved: route from the new room, sent " .. s)
  ok(s == "run ne", "moved: exact route " .. s)
  -- not moved
  M.here = 1; R.pick = nil; T_.go_area_of({ "b", "c" }, "cn", function(z) got = z end); R.took(); R.pick.on_select(2)
  s = R.took(); ok(got == "c" and s ~= "", "not moved: " .. s)
  -- unreachable after moving
  M.here = 1; R.pick = nil; got = nil; T_.go_area_of({ "b", "c" }, "cn", function(z) got = z end); R.took(); R.words(); M.here = 9
  local good, e = pcall(R.pick.on_select, 1); ok(good and got == nil and R.words():find("no route", 1, true), "no route from there: " .. tostring(e))
  -- go_then with the walk ended inside send_walk
  M.here = 1; R.took()
  local sw; for i = 1, 60 do local k, v = debug.getupvalue(T_.go_then, i); if k == "send_walk" then sw = i end end
  local name, orig = debug.getupvalue(T_.go_then, sw)
  local function clear() for i = 1, 60 do local k = debug.getupvalue(orig, i); if k == "plan" then debug.setupvalue(orig, i, nil) end end end
  debug.setupvalue(T_.go_then, sw, function(...) orig(...); clear() end)
  good, e = pcall(T_.go_then, 4, "board", "x"); ok(good, "go_then with no plan: " .. tostring(e))
  debug.setupvalue(T_.go_then, sw, orig)
  ok(pcall(T_.go_then, 4, "board", "x"), "go_then normally")
  local pv; for i = 1, 60 do local k, v = debug.getupvalue(orig, i); if k == "plan" then pv = v end end
  ok(pv and type(pv.done) == "function", "done set")
elseif WHICH == "camp" then
  local searches = 0
  local TR = require("modules.travel"); local real_s = TR.search
  TR.search = function(...) searches = searches + 1; return real_s(...) end
  pl["modules.target"] = function() return auto{} end
  local captured = {}
  local src = io.open(ROOT .. "/modules/cpquest/campaign.lua"):read("a")
  src = src:gsub("local function targets%(%)", "TEST = { measure = measure, order = area_order, list = function(l) list = l end, dist = function() return dist end }\nlocal function targets()", 1)
  local good, e = pcall(assert(load(src, "@campaign")))
  ok(TEST, "loaded " .. tostring(e))
  R.game.room.zone = "a"; M.here = 1
  TEST.list({ { mob = "m", zone = "z" }, { mob = "m", zone = "c" }, { mob = "m", zone = "b" } })
  searches = 0; TEST.measure(); local s1 = searches
  local r = TEST.order(); ok(r.b == 1 and r.c == 2 and r.z == 3, ("order b%s c%s z%s"):format(r.b, r.c, r.z))
  M.here = 5; R.game.room.zone = "d"; searches = 0; TEST.measure()
  print("  searches: first " .. s1 .. ", then in a new area " .. searches)
  ok(searches == 1, "only the new area measured, searches " .. searches)
  r = TEST.order(); ok(r.b == 1 and r.c == 2 and r.z == 3, "order after")
  -- first check in a room with no links, then out: areas get measured
  TEST.dist().a, TEST.dist().b, TEST.dist().c, TEST.dist().z, TEST.dist().d = nil
  R.game.room.zone = "y"; M.here = 8; TEST.list({ { mob = "m", zone = "c" }, { mob = "m", zone = "d" } }); TEST.measure()
  M.here = 1; R.game.room.zone = "a"; TEST.measure(); r = TEST.order()
  ok(r.d == 1 and r.c == 2, "isolated start heals: d" .. tostring(r.d) .. " c" .. tostring(r.c))
end
print(("%s: %d checks, %d failed"):format(WHICH, n, fails))
os.exit(fails == 0 and 0 or 1)
