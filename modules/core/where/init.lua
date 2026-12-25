-- Where (require("modules.core.where")): asks the game where a mob is, out
-- of sight, for any module.
--   where.ask(kw, cb)     sends "where <kw>"; cb(name, room) with the answer,
--                         or cb(nil, why), or cb(nil, why, true) when there's
--                         no use asking another keyword: the area refuses
--                         where, no answer came, or a disconnect (why is
--                         where.DISCONNECTED)
--   where.busy()          a question is still waiting for its answer
--   where.probe(name, cb, kw)   finds a mob by its full name (below)
-- Questions wait their turn: each reply goes to the first one due. The
-- answer's lines are always hidden, and the blank line(s) after them -
-- callers say what came of it. A where you type shows.
-- A slow reply must not be misread or shown, so no timer gives up on one:
-- the reply's {/where} ends it. One with no reply for STALE s stops counting
-- as busy, and is given up at the next ask.
-- Cost: nothing per line but while a reply is read (one catch-all, for its
-- few lines).

local util = require("client.util")
local tags = require("modules.core.tags")   -- the {where} tag

local where = { DISCONNECTED = "disconnected" }

local trim = util.trim
local STALE = 60

local cur    -- the question whose reply is being read: { cb, at }
local got    -- its answer line, held until {/where} closes the reply
local lines = util.group(true)   -- one catch-all, only inside a reply

-- The questions due; data { cb, at }: cb nil for a typed one
local due = util.replies(function(list)
  local reading = cur
  cur, got = nil, nil
  lines.set(false)
  if reading then reading.cb(nil, where.DISCONNECTED, true) end
  for _, r in ipairs(list) do
    if r.data.cb then r.data.cb(nil, where.DISCONNECTED, true) end
  end
end)

-- The reply is over: the blank line(s) after it hidden, cb told. The answer
-- goes out only now - cb may ask the next where at once, and this reply's
-- {/where} must not be taken for that one's
local function done(clean)
  lines.set(false)
  util.eat_blanks(clean)
  local line, cb = got, cur.cb
  cur, got = nil, nil
  if not line then cb(nil, "the game gave no answer."); return end
  line = line:gsub("{/where}%s*$", "")
  local text = trim(line)
  if text:find("^There is no ") then cb(nil, text); return end
  if text:find("^There are too many ") then cb(nil, text, true); return end
  local name, room = trim(line:sub(1, 30)), trim(line:sub(31))
  if room == "" then cb(nil, "can't read the where reply \"" .. text .. "\"."); return end
  cb(name, room)
end

-- The reply's lines after its {where} tag, up to {/where} - all hidden.
-- On only for those few lines
lines.add("starts", "", function(_, ctx)
  local clean = ctx.line:clean()
  if clean:find("^{where}") then return end   -- the tag line that turned it on
  if clean:find("^{/where}") then done(clean); return false end
  got = got or clean
  if clean:find("{/where}", 1, true) then done(clean) end
  return false
end, { name = "where_line", priority = 5 })

-- Before modules/core/tags/init.lua cuts the tag out. Only while one is due. The answer
-- may come on the tag's line, the closing tag too
tags.on("where", function(rest, ctx)
  if not cur then
    local r = due.take()
    if not (r and r.hide) then return end   -- none due, or typed: it shows
    cur = r.data
  end
  got = not util.blank(rest) and rest or nil
  if rest:find("{/where}", 1, true) then done(ctx.line:clean()); return false end
  lines.set(true)
  if got then return false end   -- else modules/core/tags/init.lua hides the bare tag
end)
tags.enable("where")

local function stale(r) return os.time() - r.data.at > STALE end

function where.ask(kw, cb)
  while due.first() and stale(due.first()) do
    local old = due.take().data
    if old.cb then old.cb(nil, "the game gave no answer.", true) end
  end
  due.add(true, { cb = cb, at = os.time() })
  rune.send_raw("where " .. kw)
end

function where.busy()
  local r = due.first()
  return cur ~= nil or (r ~= nil and not stale(r))
end

-- A typed where <mob>: its reply shows. A bare where goes as it is - its
-- reply isn't known to have the tag, and one that never comes would leave
-- the next answer to the wrong question
rune.alias.exact("where", function(args)
  args = trim(args)
  if args ~= "" then due.add(false, { at = os.time() }) end
  rune.send_raw(args ~= "" and ("where " .. args) or "where")
end)

-- Probe: finds a mob by its full name.
-- where is asked with `kw` first if given, then each of
-- util.mob_keywords(name). where shows the FIRST mob a keyword fits, so a
-- try only counts when the answer is this mob - names compared lowercased,
-- cut to where's 30 columns. An answer naming another mob means an earlier
-- one holds the keyword: 2.kw, 3.kw ... are asked (to PROBE_MAX) until this
-- mob or no answer (no more mobs with it). Found as N.kw, kw is "N.kw" -
-- where's count, for the area (k strips it: modules/combat/init.lua). The tries' lines
-- are hidden. cb(kw, room), or cb(nil) when nothing fit, or cb(nil, nil, why)
-- when there's no use trying more (where.ask's third). The room may be a
-- same-named mob's
local PROBE_MAX = 15
function where.probe(name, cb, kw)
  local tries = {}
  if kw then tries[1] = kw end
  for _, k in ipairs(util.mob_keywords(name)) do
    if k ~= kw then tries[#tries + 1] = k end
  end
  local want, i, n = trim(name:sub(1, 30):lower()), 0, 1
  local function next_try(other)
    -- another mob answered: the same keyword's next one, else the next keyword
    if other and n < PROBE_MAX and not tries[i]:find("^%d+%.") then
      n = n + 1
    else
      i, n = i + 1, 1
    end
    local k = tries[i]
    if not k then cb(nil); return end
    if n > 1 then k = n .. "." .. k end
    where.ask(k, function(mob, room, refused)
      if refused then cb(nil, nil, room); return end   -- (room: why)
      if mob and mob:lower() == want then cb(k, room); return end
      next_try(mob ~= nil)
    end)
  end
  next_try()
end

local help = require("client.help")
help.add("where", "where [mob]", "the game's where; its reply shows, also while a hidden one (a target check) is out")

return where
