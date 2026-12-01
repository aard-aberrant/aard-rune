-- Mapper core (phase 2): the Aardwolf room map in Lua - the world's data:
-- rooms and exits (map/aard.map), areas (data/areas.lua) and room labels
-- (data/labels.lua). require("modules.mapper") returns it; travel, minimap and
-- the target modules use it. It requires nothing of theirs.
--
-- The map file is map/aard.map, made from the tt++ map by
-- tools/convert_ttmap.py. Plain text, one record per line, TAB-separated:
--   R  vnum  area  terrain  data  note  name
--   X  from  to    exit     flags cmds
-- data: 1 no portal, 2 no recall, 3 both. note: the rmsg room message.
-- flags: 2 = avoid. cmds: what to send for the exit, ";"-joined, empty when
-- it's just the exit name. name: plain text, no color codes (title() below).
--
-- Updated from GMCP room.info as you walk, with the tt++ automapper's rules
-- (modules/gmcp.tin's ||gmcp_hook_room_info):
--   - vnum -1 is skipped
--   - a room not on the map is added; its name, area and terrain are each
--     filled in while empty (a placeholder - an exit's unvisited end - has
--     none), never overwritten (a different name is logged: map renames)
--   - only NEW exits are added, never changed; a destination not on the map
--     becomes a placeholder
--   - a maze room (details contain "maze") gets its name, area and terrain
--     but no exits - GMCP lists every maze exit as -1
-- Saved a minute after a change (checked every 60 s), before /reload, on
-- disconnect, and by "map save". Rooms by vnum and each room's exits by name,
-- so an unchanged map saves byte for byte the same (a diff shows only what
-- changed; before 2026-11-10 exits came out in pairs() order)
-- Always on - tt++'s $mapping switch was never used by hand, so it's gone.

local util = require("lib.util")
local colors = require("ui.colors")

local M = {}

M.file = rune.config_dir .. "/map/aard.map"
M.rooms = {}        -- vnum -> { area, terrain, data, note, name, exits = { [exit] = { to, flags, cmds } } }
M.count = 0
M.here = nil        -- current vnum
M.dirty = false

-- Areas and labels (the user, 2026-11-11: the world's data lives here,
-- modules/travel.lua moves through it). Both are plain tables in data/:
--   M.areas    zone slug (a room's area) -> { name, kw, from, to, lock }
--   M.labels   label -> { vnum, ... }   (map edit label / unlabel, map labels)
local DATA = rune.config_dir .. "/data"
M.areas = util.load_data(DATA .. "/areas.lua") or {}
M.labels = util.load_data(DATA .. "/labels.lua") or {}

-- An area's full name (as GMCP and the game give it), lowercased -> zone
local zone_by_name = {}
-- Zones that share one full name are one area to qx and the target (soh and
-- sohtwo are both "The School of Horror": GMCP and the quest give only the
-- name). Full name, lowercased -> its zones, for names with more than one
local zones_by_name = {}
for zone, a in pairs(M.areas) do
  if a.name then
    local k = a.name:lower()
    zone_by_name[k] = zone
    zones_by_name[k] = zones_by_name[k] or {}
    table.insert(zones_by_name[k], zone)
  end
end

-- The zones of `zone`'s area: itself and any sharing its name
function M.area_zones(zone)
  local a = M.areas[zone]
  return a and a.name and zones_by_name[a.name:lower()] or { zone }
end

-- Whether two zones are the same area (the same zone, or the same name)
function M.same_area(z1, z2)
  if z1 == z2 then return true end
  local a, b = M.areas[z1 or ""], M.areas[z2 or ""]
  return a ~= nil and b ~= nil and a.name ~= nil and a.name == b.name
end

-- The zone of an area's full name ("The Amazon Nation"), as GMCP gives it
function M.zone_of(name) return zone_by_name[(name or ""):lower()] end

-- An area's full name, else its zone
function M.area_label(zone)
  local a = M.areas[zone]
  return a and a.name or zone or "?"
end

function M.load()
  local t0 = os.clock()
  local fh, err = io.open(M.file, "r")
  if not fh then
    util.err("[map] can't read " .. M.file .. ": " .. tostring(err))
    return false
  end
  -- One pattern per line, captures straight into the room or exit - no
  -- table per line (1.7x faster than splitting on tabs, measured). A
  -- missing field reads as ""
  local rooms, n, x = {}, 0, 0
  local match, sub = string.match, string.sub
  for line in fh:lines() do
    local k = sub(line, 1, 2)
    if k == "X\t" then
      local from, to, exit, rest = match(line, "^X\t(%d+)\t(%-?%d+)\t([^\t]*)(.*)$")
      local r = from and rooms[tonumber(from)]
      if r then
        local flags, cmds = match(rest, "^\t?([^\t]*)\t?([^\t]*)")
        r.exits[exit] = { to = tonumber(to), flags = flags, cmds = cmds }
        x = x + 1
      end
    elseif k == "R\t" then
      local v, area, terrain, data, note, name =
        match(line, "^R\t(%d+)\t([^\t]*)\t?([^\t]*)\t?([^\t]*)\t?([^\t]*)\t?([^\t]*)")
      if v then
        rooms[tonumber(v)] = { area = area, terrain = terrain, data = data, note = note,
                               name = name, exits = {} }
        n = n + 1
      end
    end
  end
  fh:close()
  M.rooms, M.count, M.dirty = rooms, n, false
  util.say(string.format("[map] %d rooms, %d exits loaded in %.2f s",
    n, x, os.clock() - t0))
  return true
end

local function clean(s)
  return (tostring(s or ""):gsub("[\t\r\n]", " "))
end

-- A room title from the game as the map keeps it: no color codes (the user,
-- 2026-11-15 - an immortal's colored title isn't saved, and a colored one
-- compares the same as plain). Used by room.info, for a new room's title
-- and the rename check; the file has none (stripped by hand 2026-11-15).
-- colors.strip takes ANSI escapes (ESC[...m) only; whether the game ever
-- sends Aardwolf @-codes in a GMCP name isn't known, and an @ can be a real
-- character, so those are left alone
local function title(s) return clean(colors.strip(tostring(s or ""))) end

function M.save()
  local vnums = {}
  for v in pairs(M.rooms) do vnums[#vnums + 1] = v end
  table.sort(vnums)
  local ok = util.write_file(M.file, function(fh)
    local names = {}   -- one room's exit names, sorted: the file comes out the same every save
    for _, v in ipairs(vnums) do
      local r = M.rooms[v]
      fh:write(table.concat({ "R", v, clean(r.area), clean(r.terrain), clean(r.data),
                              clean(r.note), clean(r.name) }, "\t"), "\n")
      for i = #names, 1, -1 do names[i] = nil end
      for name in pairs(r.exits) do names[#names + 1] = name end
      table.sort(names)
      for _, name in ipairs(names) do
        local e = r.exits[name]
        fh:write(table.concat({ "X", v, e.to, clean(name), clean(e.flags), clean(e.cmds) }, "\t"), "\n")
      end
    end
  end, "[map]")
  if ok then M.dirty = false end
  return ok
end

local function placeholder(v)
  local r = { area = "", terrain = "", data = "", note = "", name = "", exits = {} }
  M.rooms[v] = r
  M.count = M.count + 1
  M.dirty = true
  return r
end

-- A named room whose name GMCP now sends differently (the user, 2026-11-11:
-- the map keeps what the game sent first, as tt++'s did). Never changed
-- here - a line in map/mapnames.log, beside the map, once per room per
-- session: date, vnum, area, the map's name, the game's, TAB-separated.
-- "map renames" lists them, "map renames apply" takes them (below).
-- Color doesn't count: the game's name is compared without it (title()).
-- Cost: one string compare per room.info (two gsubs only when they differ)
M.names_log = rune.config_dir .. "/map/mapnames.log"
local name_logged = {}   -- vnum -> the game's name logged this session
local function check_name(v, r, sent)
  if sent == nil or sent == r.name then return end
  sent = title(sent)
  if sent == "" or sent == r.name or name_logged[v] == sent then return end
  name_logged[v] = sent
  util.append_file(M.names_log, table.concat({ os.date("%Y-%m-%d %H:%M"), v, r.area, r.name, sent }, "\t"), "[map]")
end

function M.room_info(d)
  local v = tonumber(d.num)
  if not v or v == -1 then return end
  M.here = v
  local r = M.rooms[v] or placeholder(v)
  -- Each empty field filled on its own (a named room with no terrain or
  -- area gets them - the user, 2026-11-30); a set one is never overwritten
  local filled = false
  if r.name == "" then r.name = title(d.name); filled = true
  else check_name(v, r, d.name) end   -- a different name: logged for map renames
  if r.area == "" then r.area = clean(d.zone); filled = true end
  if r.terrain == "" then r.terrain = clean(d.terrain); filled = true end
  if filled then M.dirty = true end
  if tostring(d.details or ""):find("maze", 1, true) then return end
  if type(d.exits) ~= "table" then return end
  for dir, dest in pairs(d.exits) do
    local to = tonumber(dest)
    if to and to ~= -1 and not r.exits[dir] then
      r.exits[dir] = { to = to, flags = "", cmds = "" }
      if not M.rooms[to] then placeholder(to) end
      M.dirty = true
    end
  end
end

-- debug rooms: each GMCP room.info and room.wrongdir as it comes - what
-- the game's "run" sends (one room.info per room - seen live 2026-11-07)
local dbg = require("lib.debug").topic("rooms", "each GMCP room.info (vnum, zone, name) and room.wrongdir as it comes")

rune.gmcp.on("room.info", function(d)
  if type(d) ~= "table" then return end
  if dbg.on then dbg.log(tostring(d.num) .. " " .. tostring(d.zone) .. " " .. colors.strip(tostring(d.name))) end
  M.room_info(d)
end, { name = "aard_mapper" })
rune.gmcp.on("room.wrongdir", function(d)
  if dbg.on then dbg.log("wrongdir " .. (type(d) == "table" and tostring(d.dir or d[1]) or tostring(d))) end
end, { name = "aard_mapper_wrongdir" })

rune.timer.every(60, function()
  if M.dirty then M.save() end
end, { name = "aard_map_save" })

-- Also saved before /reload and when the connection closes, so a change
-- inside the minute isn't lost
rune.hooks.on("reloading", function()
  if M.dirty then M.save() end
end, { name = "aard_map_save_reload" })
rune.hooks.on("disconnected", function()
  if M.dirty then M.save() end
end, { name = "aard_map_save_disconnect" })

-- Room flags (data): bits - 1 no portal, 2 no recall (home is a recall,
-- its help says: "It works in the same manner as the recall ability")
local FLAG = { noportal = 1, norecall = 2 }
local FLAG_ORDER = { "norecall", "noportal" }
local function flags_of(data) return tonumber(data ~= "" and data or "0") end
local function has(n, bit) return math.floor(n / bit) % 2 == 1 end

-- "norecall, noportal" for a room's data, "" for none, nil if it isn't
-- the bits above
function M.flag_names(data)
  local n = flags_of(data or "")
  if not n or n < 0 or n > 3 or n ~= math.floor(n) then return nil end
  local out = {}
  for _, f in ipairs(FLAG_ORDER) do if has(n, FLAG[f]) then out[#out + 1] = f end end
  return table.concat(out, ", ")
end

-- Editing (modules/minimap.lua's map command: map exit, map edit) ---------------

-- Remove exit `dir` from the room you're in. Returns a message, ok
function M.unlink(dir)
  local r = M.here and M.rooms[M.here]
  if not r or dir == "" or not r.exits[dir] then
    return "map exit unlink <exit>: no exit \"" .. dir .. "\" from this room on the map.", false
  end
  r.exits[dir] = nil
  M.dirty = true
  return "[map] removed exit " .. dir .. " from room " .. M.here .. " - walking it again lets GMCP add the real one.", true
end

-- Flag exit `dir` from the room you're in avoid (on) or not: routes
-- (modules/travel.lua) never take an avoided exit. To keep routes out of a
-- room, avoid the exits into it. Returns a message, ok
function M.avoid(dir, on)
  local r = M.here and M.rooms[M.here]
  local e = r and dir ~= "" and r.exits[dir]
  local cmd = on and "map exit avoid" or "map exit unavoid"
  if not e then
    return cmd .. " <exit>: no exit \"" .. dir .. "\" from this room on the map.", false
  end
  local flags = on and "2" or ""
  if e.flags == flags then
    return "[map] exit " .. dir .. " from room " .. M.here .. (on and " is avoided already." or " isn't avoided."), true
  end
  e.flags = flags
  M.dirty = true
  return "[map] exit " .. dir .. " from room " .. M.here .. (on and " avoided - routes won't take it." or " no longer avoided."), true
end

-- Exit `name` from room `from` to room `to`, taken by sending `cmds`
-- (";"-joined; "" or the same as the name means just the name). Replaces
-- an exit of the same name, keeping its flags (avoid) if it went to the
-- same room. Both rooms must be on the map. Returns a message, ok.
-- Used by map exit (below), map edit's editor and map plan apply (modules/maprec.lua)
function M.set_exit(from, name, to, cmds)
  local r = from and M.rooms[from]
  if not r then return "[map] room " .. tostring(from) .. " isn't on the map.", false end
  if not to or not M.rooms[to] then
    return "[map] room " .. tostring(to) .. " isn't on the map - visit it once first.", false
  end
  name = util.trim(name or ""):lower()
  if name == "" then return "[map] an exit needs a name.", false end
  cmds = util.trim(cmds or "")
  if cmds:lower() == name then cmds = "" end
  local old = r.exits[name]
  local flags = old and old.to == to and old.flags or ""
  r.exits[name] = { to = to, flags = flags, cmds = cmds }
  M.dirty = true
  return string.format("[map] exit \"%s\" from room %d to %d (%s)%s %s.", name, from, to,
    colors.strip(M.rooms[to].name), cmds ~= "" and (" sends " .. cmds) or "",
    old and "replaced" or "added"), true
end

-- map exit <dir|vnum> {cmds}: from the room you're in.
--   <dir>: an exit the room has - it sends cmds now, to the same room
--     (map exit n {open n;n})
--   <vnum>: an exit to that room, named after cmds' last (a custom exit -
--     "exits" shows them as Custom, with a Name - or one you only find by
--     trying): map exit 23576 {shake head}. Replaces one of that name
-- cmds: ";"-separated (typed as ";;": Rune splits a line at a single ";"). A direction word as the last is its letter (north: n)
local DIRS = { north = "n", south = "s", east = "e", west = "w", up = "u", down = "d" }
local USAGE_EXIT = "map exit <dir|vnum> {a;;b} | unlink|avoid|unavoid <dir>"
function M.exit_cmds(target, cmds)
  if not M.here or not M.rooms[M.here] then return "[map] where you are isn't on the map yet.", false end
  local list = util.split(cmds or "")
  if target == "" or #list == 0 then return USAGE_EXIT, false end
  local v = target:match("^%d+$") and tonumber(target)
  if v then
    local last = util.trim(list[#list]):lower()
    return M.set_exit(M.here, DIRS[last] or last, v, table.concat(list, ";"))
  end
  local name = DIRS[target:lower()] or target:lower()
  local e = M.rooms[M.here].exits[name]
  if not e then
    return "[map] no exit \"" .. name .. "\" from this room - map exit <vnum> {cmds} adds one to a room.", false
  end
  return M.set_exit(M.here, name, e.to, table.concat(list, ";"))
end

-- map save
function M.save_now()
  if M.save() then util.say("[map] saved, " .. M.count .. " rooms.") end
end

-- Labels (modules/minimap.lua's map command: map edit label / unlabel, map labels)
-- Rewritten whole at each change

local function save_labels()
  local names = {}
  for name in pairs(M.labels) do names[#names + 1] = name end
  table.sort(names)
  return util.write_file(DATA .. "/labels.lua", function(fh)
    fh:write("-- Room labels for g / ga: label -> vnums. Rewritten by map edit label / unlabel.\nreturn {\n")
    for _, name in ipairs(names) do
      local v = M.labels[name]
      table.sort(v)
      fh:write(string.format("  [%q] = { %s },\n", name, table.concat(v, ", ")))
    end
    fh:write("}\n")
  end, "[map]")
end

-- The room you're in, or nil (and asked for) if GMCP hasn't said yet
local function here()
  if not M.here then
    util.warn("[map] the game hasn't reported your room yet - asking for it; try again in a moment.")
    rune.gmcp.send("request room")
  end
  return M.here
end

-- Room notes (modules/minimap.lua's map command: map edit note) - the
-- room's rmsg, saved with the map and shown on the minimap from the next
-- room update
--   map edit note <text>   set the note of the room you're in (replacing any)
--   map edit note          remove it ("" as text)
function M.note(text)
  local v = here()
  if not v then return end
  local r = M.rooms[v]
  if not r then util.warn("[map] room " .. v .. " isn't on the map."); return end
  r.note = text
  M.dirty = true
  util.say(text == "" and ("[map] room " .. v .. "'s note removed.")
    or ("[map] room " .. v .. "'s note: " .. text))
end

--   map edit label <word>    label the room you're in
function M.label(args)
  local name = util.trim(args):lower()
  if name == "" or name:find("%s") then util.warn("[map] map edit label <one word>"); return end
  local v = here()
  if not v then return end
  local list = M.labels[name] or {}
  for _, x in ipairs(list) do
    if x == v then util.say("[map] this room is already labelled " .. name .. "."); return end
  end
  list[#list + 1] = v
  M.labels[name] = list
  if save_labels() then util.say("[map] room " .. v .. " labelled " .. name .. ".") end
end

--   map edit unlabel <word>  remove a label from the room you're in
function M.unlabel(args)
  local name = util.trim(args):lower()
  if name == "" then util.warn("[map] map edit unlabel <label>"); return end
  local v = here()
  if not v then return end
  local list = M.labels[name] or {}
  for i, x in ipairs(list) do
    if x == v then
      table.remove(list, i)
      if #list == 0 then M.labels[name] = nil end
      if save_labels() then util.say("[map] removed label " .. name .. " from room " .. v .. ".") end
      return
    end
  end
  util.warn("[map] this room isn't labelled " .. name .. ".")
end

--   map labels          every label, its rooms and their areas
function M.list_labels()
  local names = {}
  for name in pairs(M.labels) do names[#names + 1] = name end
  table.sort(names)
  for _, name in ipairs(names) do
    local where = {}
    for _, v in ipairs(M.labels[name]) do
      local r = M.rooms[v]
      where[#where + 1] = v .. (r and (" " .. r.name .. ", " .. M.area_label(r.area)) or "")
    end
    rune.echo(string.format("  %-14s %s", name, table.concat(where, "; ")))
  end
end

-- map renames (modules/minimap.lua's map command): the rooms map/mapnames.log
-- says the game names differently, where the map still has the name the
-- log saw (the latest line for a room wins) - so one renamed since, or
-- applied, drops out. Read only when asked. Returns { v, area, old, new,
-- line }s, by vnum (line: the log line as written, for apply's rewrite)
local function renames()
  local fh = io.open(M.names_log, "r")
  if not fh then return {} end
  local by = {}
  for line in fh:lines() do
    local _, v, area, old, new = line:match("^([^\t]*)\t(%d+)\t([^\t]*)\t([^\t]*)\t([^\t]*)$")
    v = tonumber(v)
    local r = v and M.rooms[v]
    if r and r.name == old and new ~= old then by[v] = { v = v, area = area, old = old, new = new, line = line } end
  end
  fh:close()
  local out = {}
  for _, e in pairs(by) do out[#out + 1] = e end
  table.sort(out, function(a, b) return a.v < b.v end)
  return out
end

-- A name quoted, so a trailing space shows
local function quoted(s) return "\"" .. s .. "\"" end

--   map renames                 list them
--   map renames apply <vnum>    take the game's name for that room
--   map renames apply all       for all of them
-- After an apply the log is rewritten with only what's still pending - one
-- line per room, the latest - so applied, stale and repeated lines go (the
-- user, 2026-11-15). The map itself is saved by the next autosave; if Rune
-- dies before that, the room is logged again on the next visit
function M.renames(args)
  local list = renames()
  local what = util.trim(args)
  if what == "" then
    if not list[1] then util.say("[map] renames: none - the map matches every name logged."); return end
    util.say("[map] renames: " .. #list .. " room" .. (#list == 1 and "" or "s")
      .. " the game names differently - map renames apply <vnum|all>:")
    for _, e in ipairs(list) do
      rune.echo(string.format("  %-6d %-11s map %s  game %s", e.v, e.area, quoted(e.old), quoted(e.new)))
    end
    return
  end
  local which = what:match("^apply%s+(%S+)$")
  if not which then util.warn("[map] map renames [apply <vnum|all>]"); return end
  local n, pending = 0, {}
  for _, e in ipairs(list) do
    if which == "all" or tonumber(which) == e.v then
      M.rooms[e.v].name = e.new
      n = n + 1
    else
      pending[#pending + 1] = e.line
    end
  end
  if n == 0 then util.warn("[map] renames: nothing to apply for " .. which .. " - map renames lists them."); return end
  M.dirty = true
  util.write_file(M.names_log, function(fh)
    for _, line in ipairs(pending) do fh:write(line, "\n") end
  end, "[map]")
  util.say("[map] renames: " .. n .. " room name" .. (n == 1 and "" or "s") .. " taken from the game - saved with the map.")
end

-- map info (modules/minimap.lua's map command): where you are on the map, and
-- the map's state
-- map info [vnum]: that room (default: the one you're in). Not visited
-- (a placeholder): so said, with the known exits leading into it
function M.info(v)
  local here_room = not v
  v = v or M.here
  local r = v and M.rooms[v]
  if not r then
    util.warn("[map] " .. (here_room and "current room " or "room ") .. tostring(v) .. " isn't on the map.")
  elseif r.name == "" then
    util.say("[map] " .. v .. " (not visited)" .. (r.data ~= "" and (" data=" .. r.data .. (M.flag_names(r.data) and (" (" .. M.flag_names(r.data) .. ")") or "")) or ""))
    local into = {}
    for from, fr in pairs(M.rooms) do
      for name, e in pairs(fr.exits) do
        if e.to == v then
          into[#into + 1] = from .. (fr.name ~= "" and (" " .. colors.strip(fr.name)) or "") .. " " .. name
            .. (e.cmds ~= "" and (" [" .. e.cmds .. "]") or "")
        end
      end
    end
    table.sort(into)
    rune.echo("      in from: " .. (into[1] and table.concat(into, "  ") or "no known exit"))
  else
    local ex = {}
    for name, e in pairs(r.exits) do
      ex[#ex + 1] = name .. "->" .. e.to .. (e.cmds ~= "" and (" [" .. e.cmds .. "]") or "")
        .. (e.flags == "2" and " (avoid)" or "")
    end
    table.sort(ex)
    util.say(string.format("[map] %d %s (%s, %s)%s%s",
      v, r.name, r.area, r.terrain,
      r.data ~= "" and (" data=" .. r.data .. (M.flag_names(r.data) and (" (" .. M.flag_names(r.data) .. ")") or "")) or "",
      r.note ~= "" and (" note: " .. r.note) or ""))
    rune.echo("      exits: " .. table.concat(ex, "  "))
  end
  rune.echo(string.format("      %d rooms, %s", M.count,
    M.dirty and "unsaved changes" or "saved"))
end

-- map edit norecall|noportal on|off: a flag of the room you're in
function M.set_flag(name, on)
  local v = here()
  if not v then return end
  local r = M.rooms[v]
  if not r then util.warn("[map] room " .. v .. " isn't on the map."); return end
  local n, bit = flags_of(r.data), FLAG[name]
  if not n then util.warn("[map] room " .. v .. "'s data is \"" .. r.data .. "\" - not flags; map edit to fix it."); return end
  if has(n, bit) == on then util.say("[map] room " .. v .. (on and " is " or " isn't ") .. name .. " already."); return end
  n = on and n + bit or n - bit
  r.data = n == 0 and "" or tostring(n)
  M.dirty = true
  local names = M.flag_names(r.data)
  util.say("[map] room " .. v .. ": " .. (names ~= "" and names or "no flags") .. ".")
end

-- The labels a room has, sorted
local function labels_of(v)
  local out = {}
  for name, list in pairs(M.labels) do
    for _, x in ipairs(list) do if x == v then out[#out + 1] = name; break end end
  end
  table.sort(out)
  return out
end

-- map edit: the room you're in as text in $EDITOR (Rune's open_editor);
-- saved, every change is applied - or, if any line can't be read, none
-- (each bad line said). Name, area and terrain come from GMCP and aren't
-- editable. A GMCP exit taken out comes back at your next visit, as with
-- map exit unlink. While the editor is open Rune waits on it.
local EDIT_HEAD = {
  "# map edit - save to apply, quit without saving to change nothing. # lines are ignored.",
  "# norecall / noportal: yes or no. labels: words, space-separated.",
  "# exits, one a line: <name> -> <vnum> [{cmds}] [avoid] - a line taken out removes that exit",
}
local function yes(b) return b and "yes" or "no" end

function M.edit()
  local v = here()
  if not v then return end
  local r = M.rooms[v]
  if not r then util.warn("[map] room " .. v .. " isn't on the map."); return end
  local n = flags_of(r.data)
  if not n or not M.flag_names(r.data) then
    util.warn("[map] room " .. v .. "'s data is \"" .. r.data .. "\" - not flags; the editor sets it from norecall / noportal.")
    n = 0
  end
  local lines = { "# room " .. v .. " " .. colors.strip(r.name) .. " (" .. r.area .. ", " .. r.terrain .. ")" }
  for _, l in ipairs(EDIT_HEAD) do lines[#lines + 1] = l end
  lines[#lines + 1] = "norecall: " .. yes(has(n, FLAG.norecall))
  lines[#lines + 1] = "noportal: " .. yes(has(n, FLAG.noportal))
  lines[#lines + 1] = "note: " .. r.note
  lines[#lines + 1] = "labels: " .. table.concat(labels_of(v), " ")
  lines[#lines + 1] = "exits:"
  local names = {}
  for name in pairs(r.exits) do names[#names + 1] = name end
  table.sort(names)
  for _, name in ipairs(names) do
    local e = r.exits[name]
    lines[#lines + 1] = "  " .. name .. " -> " .. e.to .. (e.cmds ~= "" and (" {" .. e.cmds .. "}") or "")
      .. (e.flags == "2" and " avoid" or "")
  end
  local before = table.concat(lines, "\n") .. "\n"
  local text, ok = rune.input.open_editor(before)
  if not ok then util.warn("[map] editor closed without saving - room " .. v .. " unchanged."); return end
  if text == before then util.say("[map] no change."); return end

  -- Read it all first
  local bad, got, exits, in_exits = {}, {}, {}, false
  for raw in (text .. "\n"):gmatch("([^\n]*)\n") do
    local line = util.trim(raw)
    if line == "" or line:sub(1, 1) == "#" then
      -- nothing
    elseif in_exits and (line:find("->", 1, true) or not line:match("^%a+:")) then
      local name, to, tail = line:match("^(.-)%s*%->%s*(%d+)%s*(.-)$")
      local cmds = tail and tail:match("{(.-)}") or nil
      local rest = tail and util.trim((tail:gsub("{.-}", ""))) or ""
      name = name and util.trim(name):lower()
      if not name or name == "" then bad[#bad + 1] = line .. "  (an exit: <name> -> <vnum> [{cmds}] [avoid])"
      elseif rest ~= "" and rest ~= "avoid" then bad[#bad + 1] = line .. "  (after the vnum: {cmds} and/or avoid)"
      elseif not M.rooms[tonumber(to)] then bad[#bad + 1] = line .. "  (room " .. to .. " isn't on the map)"
      elseif exits[name] then bad[#bad + 1] = line .. "  (a second exit named " .. name .. ")"
      else
        cmds = table.concat(util.split(cmds or ""), ";")
        if cmds:lower() == name then cmds = "" end
        exits[name] = { to = tonumber(to), flags = rest == "avoid" and "2" or "", cmds = cmds }
      end
    else
      local key, val = line:match("^(%a+):%s*(.-)$")
      key = key and key:lower()
      if key == "exits" then in_exits = true
      elseif key == "norecall" or key == "noportal" then
        local b = val:lower()
        if b == "yes" or b == "no" then got[key] = b == "yes" else bad[#bad + 1] = line .. "  (yes or no)" end
      elseif key == "note" then got.note = val
      elseif key == "labels" then
        got.labels = {}
        for w in val:lower():gmatch("%S+") do got.labels[#got.labels + 1] = w end
      else bad[#bad + 1] = line .. "  (not a field)" end
    end
  end
  if bad[1] then
    util.warn("[map] map edit: nothing changed - " .. #bad .. " line" .. (#bad == 1 and "" or "s") .. " not understood:")
    for _, l in ipairs(bad) do rune.echo("  " .. l) end
    return
  end
  if not (got.norecall ~= nil and got.noportal ~= nil and got.note and got.labels and in_exits) then
    util.warn("[map] map edit: nothing changed - norecall, noportal, note, labels and exits: must all be there.")
    return
  end

  -- Apply what changed
  local said = {}
  local nn = (got.norecall and FLAG.norecall or 0) + (got.noportal and FLAG.noportal or 0)
  local data = nn == 0 and "" or tostring(nn)
  if data ~= r.data then
    r.data = data
    said[#said + 1] = "flags " .. (M.flag_names(data) ~= "" and M.flag_names(data) or "none")
  end
  if got.note ~= r.note then
    r.note = got.note
    said[#said + 1] = got.note == "" and "note removed" or ("note: " .. got.note)
  end
  local old, new = {}, {}
  for _, l in ipairs(labels_of(v)) do old[l] = true end
  for _, l in ipairs(got.labels) do new[l] = true end
  local labels_changed = false
  for l in pairs(new) do
    if not old[l] then
      M.labels[l] = M.labels[l] or {}
      table.insert(M.labels[l], v)
      labels_changed = true
      said[#said + 1] = "label " .. l .. " added"
    end
  end
  for l in pairs(old) do
    if not new[l] then
      local list = M.labels[l]
      for i, x in ipairs(list) do if x == v then table.remove(list, i); break end end
      if #list == 0 then M.labels[l] = nil end
      labels_changed = true
      said[#said + 1] = "label " .. l .. " removed"
    end
  end
  if labels_changed then save_labels() end
  local all = {}
  for name in pairs(r.exits) do all[name] = true end
  for name in pairs(exits) do all[name] = true end
  local enames = {}
  for name in pairs(all) do enames[#enames + 1] = name end
  table.sort(enames)
  for _, name in ipairs(enames) do
    local a, b = r.exits[name], exits[name]
    if not b then said[#said + 1] = "exit " .. name .. " removed"
    elseif not a then said[#said + 1] = "exit " .. name .. " added"
    elseif a.to ~= b.to or a.cmds ~= b.cmds or a.flags ~= b.flags then said[#said + 1] = "exit " .. name .. " changed" end
  end
  r.exits = exits
  if not said[1] then util.say("[map] no change."); return end
  M.dirty = true
  util.say("[map] room " .. v .. ": " .. table.concat(said, "; ") .. ".")
end

-- map edit <field> <value>: one change; bare: the editor
local USAGE_EDIT = "map edit [norecall|noportal on|off | note [text] | label|unlabel <word>]"
function M.edit_cmd(args)
  args = util.trim(args)
  if args == "" then M.edit(); return end
  local field, val = args:match("^(%S+)%s*(.-)$")
  field = field:lower()
  if field == "norecall" or field == "noportal" then
    local b = val:lower()
    if b ~= "on" and b ~= "off" then util.warn("[map] " .. USAGE_EDIT); return end
    M.set_flag(field, b == "on")
  elseif field == "note" then M.note(val)
  elseif field == "label" then M.label(val)
  elseif field == "unlabel" then M.unlabel(val)
  else util.warn("[map] " .. USAGE_EDIT) end
end

M.load()

-- Help (lib/help.lua): /help
local help = require("lib.help")
help.add("map info", "map info [vnum]", "a room on the map (default: where you are): room, area, flags (data=3 (norecall, noportal)), exits, and the map's state")
help.add("map edit", "map edit [norecall|noportal on|off | note [text] | label|unlabel <word>]", "change this room: a flag, its note (no text: removed), a label; bare: the room in the editor (flags, note, labels, exits), applied on save")
help.add("map labels", "map labels", "every room label")
help.add("map save", "map save", "save the map now (it saves itself every 60 s and on disconnect)")

return M
