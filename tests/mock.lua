-- A stand-in for Rune, for the module tests: triggers, timers, GMCP, hooks and
-- aliases, on a clock the test moves (R.pass). What a module sends and echoes
-- is kept: R.took() and R.words() return it and start over.
-- It behaves as Rune is believed to; only the real client can prove that.
-- Set the globals ROOT (the code under test) and T (this folder) first.
unpack = unpack or table.unpack
local R = { sent = {}, said = {}, trigs = {}, timers = {}, gm = {}, hk = {}, al = {}, now = 0 }
local function handle(list, e)
  e.on = true; list[#list+1] = e
  e.remove = function() e.dead = true end; e.cancel = e.remove
  e.disable = function() e.on = false end; e.enable = function() e.on = true end
  return e
end
local tr = {}
for _, k in ipairs{"exact","starts","contains","regex"} do tr[k] = function(p, fn, o)
  o = o or {}
  if o.name then for _, t in ipairs(R.trigs) do if t.o.name == o.name then t.dead = true end end end
  return handle(R.trigs, { k = k, p = p, fn = fn, o = o, seq = #R.trigs }) end end
rune = { trigger = tr, config_dir = "/nowhere", state_dir = "/nowhere", version = "0.15.0",
  send_raw = function(s) for l in (s.."\n"):gmatch("(.-)\n") do R.sent[#R.sent+1] = l end end,
  echo = function(s) R.said[#R.said+1] = s end, time = function() return R.now end,
  timer = { after = function(s, fn) return handle(R.timers, { at = R.now + s, fn = fn }) end,
            every = function(s, fn) return handle(R.timers, { at = R.now + s, every = s, fn = fn }) end },
  gmcp = { on = function(p, fn) return handle(R.gm, { p = p, fn = fn }) end, send = function() end },
  hooks = { on = function(p, fn) return handle(R.hk, { p = p, fn = fn }) end },
  alias = { exact = function(n, fn) R.al[n] = fn; return handle({}, {}) end }, ui = {}, session = {} }
rune.send = rune.send_raw
function R.fire(list, p, d) for _, h in ipairs({ unpack(list) }) do if h.p == p and not h.dead then h.fn(d) end end end
function R.line(s)
  local ts = {}
  for _, t in ipairs(R.trigs) do ts[#ts+1] = t end
  table.sort(ts, function(a, b) local x, y = a.o.priority or 50, b.o.priority or 50; if x ~= y then return x < y end return a.seq < b.seq end)
  local L = { clean = function() return s end, raw = function() return s end }
  local hidden = false
  for _, t in ipairs(ts) do
    if not t.dead and t.on and t.o.on ~= "prompt" then
      local hit = t.k == "exact" and s == t.p or t.k == "starts" and s:sub(1, #t.p) == t.p or t.k == "contains" and s:find(t.p, 1, true)
      if hit then if t.o.once then t.dead = true end
        if t.fn(nil, { line = L }) == false then hidden = true; break end end
    end
  end
  return hidden
end
function R.pass(secs)
  local stop = R.now + secs
  while true do
    local best
    for _, t in ipairs(R.timers) do if not t.dead and t.at <= stop and (not best or t.at < best.at) then best = t end end
    if not best then break end
    R.now = best.at
    if best.every then best.at = best.at + best.every else best.dead = true end
    best.fn()
  end
  R.now = stop
end
function R.took() local s = table.concat(R.sent, "|"); R.sent = {}; return s end
function R.words() local s = table.concat(R.said, "\n"); R.said = {}; return s end
os.time = function(t) return math.floor(1000 + R.now) end
local pl = package.preload
local id = setmetatable({}, { __call = function(_, s) return s end })
pl["client.ui.theme"] = function() return setmetatable({}, { __index = function() return id end }) end
pl["client.ui.colors"] = function() return { strip = function(s) return s end, uncolor = function(s) return s end } end
pl["client.debug"] = function() return { topic = function() return { on = false, log = function() end } end } end
R.game = { state = 3, room = { num = 0, zone = "", name = "" }, tick = function() return 20 end, tick_exact = function() return 20 end }
pl["modules.core.game"] = function() return R.game end
R.A = { trigger = tr, timer = rune.timer, gmcp = rune.gmcp, hooks = rune.hooks, alias = rune.alias,
  help = function() end, on_room = function(v, fn) R.arrive = fn end, on_unload = function(fn) R.unload = fn end }
function R.gmcp(p, d) R.fire(R.gm, p, d or {}) end
function R.room(v) R.game.room.num = v; R.gmcp("room.info", { num = v }) end
return R
