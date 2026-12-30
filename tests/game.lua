-- The stand-in for Rune with more of a game behind it: text triggers with
-- spans, a logged-in character, and stubs for what the tests don't look at.
-- Used by unit/reply.lua, unit/routes.lua and bench/bench.lua:
--   local H = { rooms = ..., portals = ..., home = ..., zone_of = ...,
--               dir = the config folder (its private/ holds the map) }
--   local R = dofile(T .. "/game.lua")(H)
-- It fills H: login, drop, room, shown, count, game, util, auto.
return function(H)
local R = dofile(T .. "/mock.lua")
if H.dir then rune.config_dir = H.dir end
loadstring = loadstring or load
-- regex triggers this test needs, as Lua matches
local RX = {
  tags_lines = function(s) local t, r = s:match("^{(/?[a-z]+)}(.*)$"); if not t then t, r = s:match("^{(/?[a-z]+ [a-z]+)}(.*)$") end return t and { t, r } end,
  cp_target = function(s) local a, b = s:match("^You still have to kill (.+) %((.+)%)$"); return a and { a, b } end,
  cp_time = function(s) local a, b, c = s:match("^You have (%d+) days?, (%d+) hours? and (%d+) minutes? left to finish this campaign%.$"); return a and { a, b, c } end,
  cp_notes = function(s) return s:find("^Note: Dead means ") and { s } end,
  cp_none = function(s) return s:find("^You are not currently on a campaign%.$") and { s } end,
  cp_kill = function(s) return s:find("^Congratulations, that was one of your CAMPAIGN") and { s } end,
  affects_totem_none = function(s) return s:find("^You don't currently have a totem%.") and { s } end,
  hunt_1 = function(s) local d = s:match("^You are certain that .+ is (%w+) from here%."); return d and { d } end,
  hunt_7 = function(s) return s:find("^Not while you are fighting!$") and { s } end,
  autocast_result = function(s)   -- a group that took no part is "", as in Rune
    if s:find("^You lost your concentration ") or s:find("^Cast .+ on whom%?$") then return { "" } end
    local w = s:match("^%*?%[%d+%] Your (.+)"); return w and { w } end,
  moons_wx_start = function(s) return s:find("^The temperature is .*%.$") and { s } end,
}
local tr = rune.trigger
local function reg(kind, p, fn, o)
  o = o or {}
  if o.name then for _, t in ipairs(R.trigs) do if t.o.name == o.name then t.dead = true end end end
  local t = { k = kind, p = p, fn = fn, o = o, seq = #R.trigs, on = true }
  t.remove = function() t.dead = true end; t.disable = function() t.on = false end; t.enable = function() t.on = true end
  R.trigs[#R.trigs + 1] = t; return t
end
for _, k in ipairs{ "exact", "starts", "contains", "regex" } do tr[k] = function(p, fn, o) return reg(k, p, fn, o) end end
local span
local sorted, sorted_from = {}, nil   -- the triggers in the order they run
local function L(s) return { clean = function() return s end, raw = function() return s end } end
function R.line(s)   -- true: hidden
  if span then
    span.lines[#span.lines + 1] = L(s)
    if s:find(span.to) or #span.lines >= span.t.o.span.max then local sp = span; span = nil; sp.t.fn({}, { lines = sp.lines, line = sp.lines[1] }) end
    return true
  end
  local ts = sorted
  if sorted_from ~= R.trigs or #ts ~= #R.trigs then
    ts = {}; for _, t in ipairs(R.trigs) do ts[#ts + 1] = t end
    table.sort(ts, function(a, b) local x, y = a.o.priority or 50, b.o.priority or 50; if x ~= y then return x < y end return a.seq < b.seq end)
    sorted, sorted_from = ts, R.trigs
  end
  local hidden = false
  for _, t in ipairs(ts) do
    if not t.dead and t.on and t.o.on ~= "prompt" then
      local m = {}
      local hit = t.k == "exact" and s == t.p or t.k == "starts" and s:sub(1, #t.p) == t.p or t.k == "contains" and s:find(t.p, 1, true)
      if t.k == "regex" then m = RX[t.o.name] and RX[t.o.name](s); hit = m end
      if hit then
        if t.o.once then t.dead = true end
        if t.o.span then span = { t = t, lines = { L(s) }, to = t.o.span.to:gsub("\\([{}])", "%1") }; return true end
        if t.fn(m, { line = L(s) }) == false then hidden = true end
      end
    end
  end
  return hidden
end
function H.shown(...) local n = 0; for _, s in ipairs{ ... } do R.said = {}; if not R.line(s) then n = n + 1 end end return n end
local pl = package.preload
local kvs = {}; rune.session = { get = function(k) return kvs[k] end, set = function(k, v) kvs[k] = v end, delete = function(k) kvs[k] = nil end }
rune.hooks.disable = function() end; rune.gmcp.subscribe = function() end; rune.command = { add = function(n, fn) R.al["/" .. n] = fn end }
rune.config = { set = function() end, get = function(k) return k == "command_separator" and ";" or nil end }; rune.history = { add = function() end, get = function() return {} end }; rune.input = { echo = function() end }
rune.alias.regex = function() return { remove = function() end } end; rune.alias.get = function(n) return R.al[n] end
rune.gmcp.on = function(p, fn, o) local e = { p = p, fn = fn, pr = o and o.priority or 50 }; R.gm[#R.gm + 1] = e; table.sort(R.gm, function(a, b) return a.pr < b.pr end); return { remove = function() e.dead = true end } end
local function auto(x) return setmetatable(x or {}, { __index = function() return function() end end }) end
local theme; theme = setmetatable({}, { __index = function(_, k) return setmetatable({}, { __call = function(_, s) return tostring(s or "") end }) end }); rawset(theme, "define", function() return theme end)
pl["client.ui.theme"] = function() return theme end
pl["client.ui.colors"] = function() return setmetatable({ strip = function(s) return s end, uncolor = function(s) return s end }, { __index = function() return function(x) return tostring(x or "") end end }) end
local data = {}
pl["client.ui.view"] = function() return auto{ get = function(k) return data[k] end, provides = function() return auto{ setter = function() return function() end end, toucher = function() return function() end end } end } end
pl["client.help"] = function() return auto{} end
pl["client.util"] = nil; pl["modules.core.game"] = nil
if H.rooms then   -- no map: these rooms, and nothing else of it
  local M = auto{ rooms = H.rooms, here = 1, labels = {} }
  pl["modules.map"] = function() return M end
end
pl["modules.core.player"] = function() return auto{ mine = function(f) return f == "portals" and H.portals or {} end, broken = function() end, data = function() return { track = {}, recoveries = {} } end, get = function(k) if k == "home" then return { vnum = H.home or 99, cmd = "home" } end if k == "portalbag" then return "bag" end return k == "su" and "spellup %0" or nil end, class = function() end, fill = function(s) return s end, name = function() return "fake" end } end
pl["modules.core.areas"] = function() return auto{ data = { za = { name = "Area A" } }, same_area = function(a, b) return a == b end, zone_of = function(p) return H.zone_of and H.zone_of(p) or p == "Area A" and "za" or nil end, mob_keyword = function() end, area_label = function(z) return z end, area_zones = function(z) return { z } end } end
pl["modules.core.invmon"] = function() return auto{ worn = {} } end
pl["client.alerts"] = function() return auto{} end
pl["modules.login"] = function() return auto{} end
pl["modules.group"] = function() return true end
pl["client.ui.format"] = function() return auto{ level = function() return function() return 1 end end } end
H.game, H.util = require("modules.core.game"), require("client.util")
function H.count(s, w) local c = 0; for x in (s .. "|"):gmatch("([^|]*)|") do if x == w then c = c + 1 end end return c end
function H.login(sub) R.gmcp("char.base", { name = "Fake", subclass = sub or "Shaman", tier = 0 }); R.gmcp("char.status", { state = 3, level = 50 }) end
function H.drop() R.fire(R.hk, "disconnected") end
function H.room(z) R.gmcp("room.info", { num = 1, zone = z or "za", name = "Room A" }) end
H.auto = auto
return R
end
