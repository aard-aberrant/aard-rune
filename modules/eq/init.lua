-- eqwear: puts on the pieces of an equipment set
-- you aren't wearing, from the eq bag, and puts what they replace back in it.
--   eqwear          the set for your level: the highest saved level at or
--                   below it (named sets are never picked this way)
--   eqwear <level>  the set for that level
--   eqwear <name>   a named set (eqwear bcc)
--   eqsave [level | name]  what you wear now, saved as that set (default:
--                   your level) - replaces one of that name
--   eqcheck [level | name]  the set's pieces you aren't wearing
--   eqsets          the sets, yours marked; eqsets <set> its items;
--                   eqsets del <set> removes one
--   dt <type> | next | reset, d1 .. d6   damage-type weapons (below)
-- The sets are private/playerdata/characters/<name>/eqsets.lua: set -> wear
-- location -> { id, name },
-- rewritten by eqsave.
-- What you wear comes from a hidden eqdata, asked for each time - the
-- reply is {eqdata}, one row per item (id,flags,name,level,type,unique,
-- wearloc,...), {/eqdata}. For 5 s after the commands go, every item the
-- game's invmon tag says came off (modules/core/invmon/init.lua) goes into the eq bag (the
-- portal slot's into the portal bag) - that
-- includes anything a two-handed weapon pushed off. At load a hidden
-- modules/core/invmon keeps what's worn (its own eqdata at login).

local util = require("client.util")
local colors = require("client.ui.colors")
local theme = require("client.ui.theme")
local invmon = require("modules.core.invmon")   -- what's worn; what came off (into the bag)
local game = require("modules.core.game")       -- your level (the set for it)

local say, warn = util.say, util.warn

local player = require("modules.core.player")   -- the bags, the regen ring, eqsets, weapons
local function bag() return player.get("eqbag", "[eq]") end
-- Paired slots need the slot named, or the game may replace the other one
-- (confirmed for ears; the others assumed to follow)
local SLOT_KW = { [3] = "lear", [4] = "rear", [5] = "neck1", [6] = "neck2",
  [16] = "lwrist", [17] = "rwrist", [19] = "lfinger", [20] = "rfinger" }
local OFFHAND = 25   -- wear would wield it in the main hand: dual instead

-- Your character's sets (characters/<name>/eqsets.lua), read at use: a
-- fresh start doesn't know who you are until login
local function sets() return player.mine("eqsets") end
-- true, after the error line, if that file is broken: the sets aren't
-- known, and a save would write over it
local function sets_broken()
  local err = player.mine_broken("eqsets")
  if err then util.err("[eq] " .. err) end
  return err ~= nil
end

-- The set for `want` (a name, a level, or "" for yours) and its key
local function pick(want)
  if want ~= "" and not want:match("^%d+$") then return sets()[want], want end
  local lvl, best = tonumber(want) or game.level or 0, nil
  for k in pairs(sets()) do
    if type(k) == "number" and k <= lvl and (not best or k > best) then best = k end
  end
  return best and sets()[best], best
end

-- eqdata, hidden -------------------------------------------------------

-- Ask for eqdata, hidden (modules/core/invmon's); cb(worn) with the reply,
-- worn = id -> { name, loc }. false if one is out
local function eqdata(cb, what) return invmon.eqdata(cb, "[eq] " .. what .. ":") end

-- Removed items back in the bag ----------------------------------------

-- The bag for a wear location's piece: the portal slot's is the portal bag
-- (portalbag), else - or with none set - the eq bag
local PORTAL = 31
local function bag_for(loc)
  return loc == PORTAL and player.get("portalbag") or bag()
end

local bag_until = 0
invmon.on(function(action, id, loc)
  if action ~= 1 or os.time() > bag_until then return end
  local into = bag_for(loc)
  if into then rune.send_raw("put " .. id .. " " .. into) end
end)

-- For 5 s from now, everything that comes off goes into the eq bag
local function bag_removed() bag_until = os.time() + 5 end

-- The set's wear locations whose item isn't worn, in order
local function missing(set, now)
  local locs = {}
  for loc, item in pairs(set) do
    if not now[tostring(item.id)] then locs[#locs + 1] = loc end
  end
  table.sort(locs)
  return locs
end

local function no_set(cmd, want)
  warn("[eq] " .. cmd .. ": no set called " .. (want ~= "" and want or "for your level") .. ".")
end

-- eqwear -----------------------------------------------------------------

rune.alias.exact("eqwear", function(args)
  if sets_broken() then return end
  local want = util.trim(args):lower()
  local set, key = pick(want)
  if not set then no_set("eqwear", want); return end
  if not bag() then return end   -- it said why
  eqdata(function(now)
    local locs = missing(set, now)
    if #locs == 0 then say("[eq] eqwear: already wearing the whole " .. key .. " set."); return end
    -- A piece whose slot holds another piece of the set (a pair worn on
    -- the other side) goes in that piece's slot instead, so it isn't bumped
    local at, home = {}, {}
    for id, w in pairs(now) do if w.loc then at[w.loc] = id end end
    for l, item in pairs(set) do home[tostring(item.id)] = l end
    local cmds = {}
    for _, loc in ipairs(locs) do
      local id = tostring(set[loc].id)
      local slot = home[at[loc] or ""] or loc
      cmds[#cmds + 1] = "get " .. id .. " " .. bag_for(loc)
      if slot == OFFHAND then cmds[#cmds + 1] = "dual " .. id
      else cmds[#cmds + 1] = "wear " .. id .. (SLOT_KW[slot] and (" " .. SLOT_KW[slot]) or "") end
    end
    say("[eq] eqwear: putting on " .. #locs .. (#locs == 1 and " piece" or " pieces") .. " of the " .. key .. " set.")
    bag_removed()
    rune.send_raw(table.concat(cmds, "\n"))
  end, "eqwear")
end)

-- eqsave -----------------------------------------------------------------

-- The sets' keys: levels in order, then names
local function set_keys()
  local keys = {}
  for k in pairs(sets()) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b)
    if type(a) ~= type(b) then return type(a) == "number" end
    return a < b
  end)
  return keys
end

local function save()
  local keys = set_keys()
  local out = { "-- Equipment sets for eqwear: set -> wear location -> { id, name }. A set is",
    "-- a level (used from that level up to the next saved one) or a name (only",
    "-- when asked for: eqwear titan). Rewritten by eqsave; hand-editable.", "return {" }
  for _, k in ipairs(keys) do
    out[#out + 1] = type(k) == "number" and ("  [" .. k .. "] = {") or string.format("  [%q] = {", k)
    local locs = {}
    for loc in pairs(sets()[k]) do locs[#locs + 1] = loc end
    table.sort(locs)
    for _, loc in ipairs(locs) do
      local it = sets()[k][loc]
      out[#out + 1] = string.format("    [%d] = { id = %s, name = %q },", loc, tostring(it.id), it.name or "")
    end
    out[#out + 1] = "  },"
  end
  out[#out + 1] = "}"
  local file = player.mine_path("eqsets")
  if not file then warn("[eq] eqsave: not logged in yet - not saved."); return false end
  return util.write_file(file, function(fh) return fh:write(table.concat(out, "\n"), "\n") end, "[eq]")
end

-- eqsave [level | name]: what you wear now, as that set (default: your level)
rune.alias.exact("eqsave", function(args)
  if sets_broken() then return end
  local want = util.trim(args):lower()
  if want == "" then want = tostring(game.level or "") end
  if not want:match("^[a-z0-9_-]+$") then
    warn("[eq] eqsave: a level or a name (letters, digits, _ and -).")
    return
  end
  local key = tonumber(want) or want
  eqdata(function(now)
    local set, n = {}, 0
    for id, it in pairs(now) do
      if it.loc and it.loc >= 0 then
        set[it.loc] = { id = tonumber(id), name = it.name }
        n = n + 1
      end
    end
    if n == 0 then warn("[eq] eqsave: nothing worn was read - not saved."); return end
    local had = sets()[key] ~= nil
    sets()[key] = set
    if save() then
      say("[eq] eqsave: " .. n .. " items saved as the " .. key .. " set" .. (had and " (replacing the old one)." or "."))
    end
  end, "eqsave")
end)

-- eqcheck ----------------------------------------------------------------

-- eqcheck [level | name]: the set's pieces you aren't wearing
rune.alias.exact("eqcheck", function(args)
  if sets_broken() then return end
  local want = util.trim(args):lower()
  local set, key = pick(want)
  if not set then no_set("eqcheck", want); return end
  eqdata(function(now)
    local locs = missing(set, now)
    if #locs == 0 then say("[eq] eqcheck: wearing the whole " .. key .. " set."); return end
    say("[eq] eqcheck: not wearing these from the " .. key .. " set:")
    for _, loc in ipairs(locs) do
      local it = set[loc]
      rune.echo(string.format("  %2d %s %s", loc, it.name or "?", theme.muted("(" .. tostring(it.id) .. ")")))
    end
  end, "eqcheck")
end)

-- eqsets -----------------------------------------------------------------

-- eqsets: the sets, the one for your level marked. eqsets <set>: its items.
-- eqsets del <set>: removes it
rune.alias.exact("eqsets", function(args)
  if sets_broken() then return end
  local a, b = util.trim(args):lower():match("^(%S*)%s*(.-)$")
  if a == "del" then
    local key = tonumber(b) or b
    if b == "" or not sets()[key] then warn("[eq] eqsets: no set saved as " .. b .. "."); return end
    sets()[key] = nil
    if save() then say("[eq] eqsets: removed the " .. b .. " set.") end
    return
  end
  if a ~= "" then
    local set = sets()[tonumber(a) or a]
    if not set then warn("[eq] eqsets: no set saved as " .. a .. "."); return end
    local locs = {}
    for loc in pairs(set) do locs[#locs + 1] = loc end
    table.sort(locs)
    for _, loc in ipairs(locs) do
      rune.echo(string.format("  %2d %s %s", loc, set[loc].name or "?", theme.muted("(" .. tostring(set[loc].id) .. ")")))
    end
    return
  end
  local keys = set_keys()
  if #keys == 0 then say("[eq] no equipment sets yet - wear one and eqsave [level | name]."); return end
  local _, mine = pick("")
  for _, k in ipairs(keys) do
    local n = 0
    for _ in pairs(sets()[k]) do n = n + 1 end
    rune.echo("  " .. theme.value(tostring(k)) .. ": " .. n .. " items"
      .. (k == mine and theme.found("  <- your level") or ""))
  end
end)

-- dt ---------------------------------------------------------------------
-- dt <type>  wield that damage type's weapon from the eq bag (a unique start of
--            the name works: dt elec); the one it replaces goes back in
-- dt n(ext)  the next type, alphabetically, wrapping; from the primary
--            weapon, the first
-- dt r(eset) back to the primary weapon
-- dt         the types.   d1 .. d6: dt <type>, from private/playerdata/characters/<name>/weapons.lua
-- What's wielded: modules/core/invmon/init.lua's worn list, at the wield slot (24 - assumed:
-- the saved sets hold a shard there, 25 is the off hand); else what dt
-- last wielded. A swap just asked for counts as done until the game says so
-- (ASKED_SECS at most: it may fail) - else a second dt before the reply, as in
-- "#10 dt next" or the seaking pylon's line twice, asks for the same one.

-- Your character's weapons (characters/<name>/weapons.lua), read at use
local function W()
  local w = player.mine("weapons")
  w.types, w.keys = w.types or {}, w.keys or {}   -- a file without them: no types
  return w
end
local WIELD = 24
local last_dt          -- what dt last wielded, until invmon says
local ASKED_SECS = 5
local asked, asked_until = nil, 0   -- the swap on its way
invmon.on(function(action, id, loc)
  if asked and action == 2 and loc == WIELD and id == asked then asked = nil end
end)

-- The id in the wield slot, as a string, if known
local function wielded()
  if asked and os.time() <= asked_until then return asked end
  for id, loc in pairs(invmon.worn) do
    if loc == WIELD then return id end
  end
  return last_dt
end

local function weapon_types()
  local types = {}
  for t in pairs(W().types) do types[#types + 1] = t end
  table.sort(types)
  return types
end

local function type_of(id)
  for t, wid in pairs(W().types) do
    if tostring(wid) == id then return t end
  end
end

local function wield(id, what)
  id = tostring(id)
  if wielded() == id then say("[eq] dt: " .. what .. " is already wielded."); return end
  if not bag() then return end   -- it said why
  say("[eq] dt: " .. what .. " -> " .. id)
  bag_removed()
  last_dt = id
  asked, asked_until = id, os.time() + ASKED_SECS
  rune.send_raw("get " .. id .. " " .. bag() .. "\nwield " .. id)
end

local function dt(arg)
  arg = util.trim(arg):lower()
  local types = weapon_types()
  if arg == "" then
    say("[eq] dt types: " .. table.concat(types, " ") .. " | also dt next, dt reset")
    return
  end
  if arg == "r" or arg == "reset" then
    local primary = W().primary
    if not primary then warn("[eq] dt: no primary weapon in your character's weapons.lua."); return end
    wield(primary, "primary weapon")
    return
  end
  if arg == "n" or arg == "next" then
    local w = wielded()
    local cur = w and type_of(w)
    local nxt = types[1]
    for i, t in ipairs(types) do
      if t == cur then nxt = types[i % #types + 1] end
    end
    if not nxt then warn("[eq] dt: no weapons in your character's weapons.lua."); return end
    wield(W().types[nxt], nxt)
    return
  end
  local hits = {}
  for _, t in ipairs(types) do
    if t == arg then hits = { t }; break end
    if t:sub(1, #arg) == arg then hits[#hits + 1] = t end
  end
  if #hits == 1 then wield(W().types[hits[1]], hits[1]); return end
  if #hits > 1 then warn("[eq] dt: several types start with " .. arg .. ": " .. table.concat(hits, " ")); return end
  warn("[eq] dt: no weapon for " .. arg .. ".")
  dt("")
end

rune.alias.exact("dt", function(args) dt(args) end)
-- d1, d2 ...: weapons.lua's keys, made at login (the character known) -
-- once: another character is a reload
local keys_made = false
game.on_login(function()
  if keys_made then return end
  keys_made = true
  for i, t in ipairs(W().keys) do
    rune.alias.exact("d" .. i, function() dt(t) end)
  end
end)

-- Beating the idle logout: at the
-- game's idle warning, a hidden eqdata - any command resets the idle clock,
-- and this one's reply is hidden already. The line, "Your eyes glaze over.",
-- isn't in a log: the wording is from a gossip tip ("just trigger
-- "Your eyes glaze over." to look or score") and others going idle in the
-- room ("X's eyes glaze over and he appears to be somewhere else."). Anchored, so a channel quoting it can't set it off
rune.trigger.starts("Your eyes glaze over.", function() invmon.check() end, { name = "afk_glaze" })

-- Help (client/help.lua): /help
local help = require("client.help")
help.add("eqwear", "eqwear [level | name]", "wear the set for your level (or that level / named set) from the eq bag; what it replaces goes in the bag")
help.add("eqsave", "eqsave [level | name]", "save what you wear now as a set (default: your level)")
help.add("eqcheck", "eqcheck [level | name]", "the set's pieces you aren't wearing")
help.add("eqsets", "eqsets [set | del <set>]", "the saved sets (yours marked), one set's items, or delete one")
help.add("dt", "dt <type> | next | reset", "wield the damage-type weapon for <type> (a unique start works), the next type, or back to your primary")
help.add("d1", "d1 .. d6", "dt for the damage types in data's order")

-- The regen ring: the sleep / wake / stand / sit /
-- rest aliases (below; also batch, rh and prh):
--   sleep()      asleep already: a plain sleep. Else the regen ring on if it
--                isn't (from the eq bag - the ring it pushes off stays in
--                your inventory), then sleep
--   up(cmd)      cmd (wake, stand, sit, rest - with its words) as is; asleep
--                with the regen ring on: then the ring off, back in the eq
--                bag, and the ring it pushed off worn again
-- The pushed-off ring: invmon's tags - a finger's ring off, then the regen
-- ring on at that finger - its id in rune.session (memory: survives /reload,
-- not a restart; no disk). Asleep is GMCP's state; worn, invmon's.
-- Cost: one invmon listener (a few compares per invmon line); nothing else
-- runs between the commands
local RING_KEY = "eq_regen_back"
local FINGERS = { [19] = true, [20] = true }
local off_at = {}   -- finger -> the ring that came off it since one went on

invmon.on(function(action, id, loc)
  if not FINGERS[loc] then return end
  if action == 1 then off_at[loc] = id; return end
  if action ~= 2 then return end
  if id == tostring(player.get("regen_ring")) then
    local back = off_at[loc]
    if back and back ~= id then rune.session.set(RING_KEY, back) else rune.session.delete(RING_KEY) end
  end
  off_at[loc] = nil
end)

local function regen_on()
  local ring, b = player.get("regen_ring", "[eq]"), bag()
  if not (ring and b) or invmon.where(ring) then return end
  rune.send_raw("get " .. ring .. " " .. b .. "\nwear " .. ring)
end

local function regen_off()
  local ring, b = player.get("regen_ring", "[eq]"), bag()
  if not (ring and b) or not invmon.where(ring) then return end
  local back = rune.session.get(RING_KEY)
  rune.send_raw("remove " .. ring .. "\nput " .. ring .. " " .. b .. (back and ("\nwear " .. back) or ""))
end

local function sleep(args)
  local cmd = "sleep" .. (args ~= "" and (" " .. args) or "")
  if game.state ~= 9 then regen_on() end
  rune.send_raw(cmd)
end

local function up(cmd, args)
  local asleep = game.state == 9
  rune.send_raw(cmd .. (args ~= "" and (" " .. args) or ""))
  if asleep then regen_off() end
end

-- sleep / wake / stand / sit / rest: the regen ring on to sleep, off when
-- you get up (sleep / up above)
rune.alias.exact("sleep", function(args) sleep(util.trim(args)) end)
for _, cmd in ipairs({ "wake", "stand", "sit", "rest" }) do
  rune.alias.exact(cmd, function(args) up(cmd, util.trim(args)) end)
end
help.add("sleep", "sleep", "asleep: a plain sleep; else the regen ring on (from the eq bag, if it isn't on), then sleep")
help.add("wake", "wake / stand / sit / rest", "the game's command; from sleep with the regen ring on, then the ring back in the eq bag and the ring it replaced worn again")

return { sleep = sleep, up = up }
