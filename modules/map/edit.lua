-- Editing the map (require("modules.map.edit")): the commands that change
-- a room or show it. Each adds to the map's table (modules/map/store.lua) and
-- registers its word with the map command (M.sub):
--   map info [vnum]                a room on the map, default this one
--   map edit [<field> <value>]     norecall|noportal on|off, note [text],
--                                  label|unlabel <word>; bare: the editor
--   map exit <dir|vnum> {a;;b}     set an exit's commands, or add one to a room
--                                  (;; between them: a typed ; splits the line)
--   map exit unlink|avoid|unavoid <dir>
--   map link {a;;b} | from | to {a;;b}   an exit made by doing it
--   map renames [apply <vnum|all>]
--   me <dir>                       this room's exit dir opens its door first

local util = require("client.util")
local colors = require("client.ui.colors")
local M = require("modules.map.store")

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

-- Exits ------------------------------------------------------------------

-- Remove exit `dir` from the room you're in. Returns a message, ok
function M.unlink(dir)
  local r = M.here and M.rooms[M.here]
  if not r or dir == "" or not r.exits[dir] then
    return "map exit unlink <exit>: no exit \"" .. dir .. "\" from this room on the map.", false
  end
  r.exits[dir] = nil
  M.exits_changed()
  M.dirty = true
  return "[map] removed exit " .. dir .. " from room " .. M.here .. " - walking it again lets GMCP add the real one.", true
end

-- Flag exit `dir` from the room you're in avoid (on) or not: routes
-- (modules/travel/init.lua) never take an avoided exit. To keep routes out of a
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
  M.exits_changed()
  M.dirty = true
  return "[map] exit " .. dir .. " from room " .. M.here .. (on and " avoided - routes won't take it." or " no longer avoided."), true
end

-- Exit `name` from room `from` to room `to`, taken by sending `cmds`
-- (";"-joined; "" or the same as the name means just the name). Replaces
-- an exit of the same name, keeping its flags (avoid) if it went to the
-- same room. Both rooms must be on the map. Returns a message, ok.
-- Used by map exit (below), map edit's editor and map plan apply (modules/map/plan.lua)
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
  M.exits_changed()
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
-- A #arrive among them (M.ARRIVE) isn't the last for the name: map exit 32418 {buy rock;;drop rock;;#arrive}
local DIRS = { north = "n", south = "s", east = "e", west = "w", up = "u", down = "d" }
local USAGE_EXIT = "map exit <dir|vnum> {a;;b} | unlink|avoid|unavoid <dir>"

-- An exit's name from its cmds: the last that isn't #arrive, a direction word as its letter
local function name_of(list)
  for i = #list, 1, -1 do
    local c = util.trim(list[i]):lower()
    if c ~= M.ARRIVE then return DIRS[c] or c end
  end
  return ""
end

function M.exit_cmds(target, cmds)
  if not M.here or not M.rooms[M.here] then return "[map] where you are isn't on the map yet.", false end
  local list = util.split(cmds or "")
  if target == "" or #list == 0 then return USAGE_EXIT, false end
  local v = target:match("^%d+$") and tonumber(target)
  if v then
    return M.set_exit(M.here, name_of(list), v, table.concat(list, ";"))
  end
  local name = DIRS[target:lower()] or target:lower()
  local e = M.rooms[M.here].exits[name]
  if not e then
    return "[map] no exit \"" .. name .. "\" from this room - map exit <vnum> {cmds} adds one to a room.", false
  end
  return M.set_exit(M.here, name, e.to, table.concat(list, ";"))
end

-- map link: an exit made by doing it, with no vnums to look up first. Only
-- the commands typed are kept.
--   map link {a;;b}    sends a and b (raw, as a walk sends an exit's cmds)
--     and waits for GMCP to report another room - the first one reported:
--     the exit from here to it sends a;b, named as map exit <vnum> names it.
--     Arrived after LINK_SLOW s (a mobprog): #arrive added, so a walk waits
--     for the room. No new room in LINK_SECS: nothing saved
--   map link from      marks this room
--   map link to {a;;b} at the far end: the exit from the marked room to here
--     sends a;b. Nothing is sent; a slow one needs its #arrive typed
-- Not from or to a maze room (its exits change).
-- Cost: one GMCP room.info handler, only while a link waits
local LINK_SECS, LINK_SLOW = 15, 1
local LINK_FROM = "map_link_from"   -- rune.session (util.keep): survives /reload
local link_wait = util.slot()

local function here_ok(what)
  if not M.here or not M.rooms[M.here] then return "[map] " .. what .. ": where you are isn't on the map yet." end
  if M.in_maze then return "[map] " .. what .. ": not in a maze room - its exits change." end
  return nil
end

local function link_end()
  link_wait.stop()
  rune.gmcp.remove("mapper_link")
end

function M.link(cmds)
  local bad = here_ok("map link")
  if bad then return bad, false end
  if link_wait.running() then return "[map] link: still waiting for the last one's room.", false end
  local list = util.split(cmds or "")
  if #list == 0 then return "map link {a;;b} | from | to {a;;b}", false end
  local from, t0 = M.here, rune.time()
  local typed_arrive = false
  local send = {}
  for _, c in ipairs(list) do
    if c:lower() == M.ARRIVE then typed_arrive = true else send[#send + 1] = c end
  end
  -- after the mapper's own handler (priority 50): the new room is on the map
  rune.gmcp.on("room.info", function(d)
    local v = type(d) == "table" and tonumber(d.num)
    if not v or v == -1 or v == from then return end
    link_end()
    if tostring(d.details or ""):find("maze", 1, true) then
      util.warn("[map] link: you're in a maze room - its exits change, nothing saved.")
      return
    end
    local secs = rune.time() - t0
    local added = secs > LINK_SLOW and not typed_arrive
    if added then list[#list + 1] = M.ARRIVE end
    local msg, ok = M.set_exit(from, name_of(list), v, table.concat(list, ";"))
    if ok and added then
      msg = msg .. string.format(" Arrived after %.1f s: #arrive added, a walk waits for the room.", secs)
    end
    (ok and util.say or util.warn)(msg)
  end, { name = "mapper_link", priority = 60 })
  link_wait.start(LINK_SECS, function()
    rune.gmcp.remove("mapper_link")
    util.warn("[map] link: no new room in " .. LINK_SECS .. " s - nothing saved.")
  end)
  if #send > 0 then rune.send_raw(table.concat(send, "\n")) end
  return "[map] link: sent " .. table.concat(send, "; ") .. " - waiting for the room.", true
end

function M.link_from()
  local bad = here_ok("map link from")
  if bad then return bad, false end
  util.keep(LINK_FROM, M.here)
  return "[map] link from room " .. M.here .. " (" .. colors.strip(M.rooms[M.here].name)
    .. ") - go there, then map link to {cmds}.", true
end

function M.link_to(cmds)
  local bad = here_ok("map link to")
  if bad then return bad, false end
  local from = util.kept(LINK_FROM)
  if not from then return "[map] link to: no room marked - map link from, in the room it starts from.", false end
  if from == M.here then return "[map] link to: you're in the marked room - go to the far end first.", false end
  local list = util.split(cmds or "")
  if #list == 0 then return "map link to {a;;b}", false end
  local msg, ok = M.set_exit(from, name_of(list), M.here, table.concat(list, ";"))
  if ok then util.keep(LINK_FROM, nil) end
  return msg, ok
end

-- Notes, renames, info, flags --------------------------------------------

-- Room notes (map edit note) - the room's rmsg, saved with the map and
-- shown on the minimap at once (M.show_note)
--   map edit note <text>   set the note of the room you're in (replacing any)
--   map edit note          remove it ("" as text)
function M.note(text)
  local v = M.here_or_ask()
  if not v then return end
  local r = M.rooms[v]
  if not r then util.warn("[map] room " .. v .. " isn't on the map."); return end
  r.note = text
  M.dirty = true
  M.show_note()
  util.say(text == "" and ("[map] room " .. v .. "'s note removed.")
    or ("[map] room " .. v .. "'s note: " .. text))
end

-- map renames: the rooms private/moduledata/map/mapnames.log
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
-- line per room, the latest - so applied, stale and repeated lines go. The
-- map itself is saved by the next autosave; if Rune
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
    for _, line in ipairs(pending) do
      local ok, err = fh:write(line, "\n")
      if not ok then return nil, err end
    end
    return true
  end, "[map]")
  util.say("[map] renames: " .. n .. " room name" .. (n == 1 and "" or "s") .. " taken from the game - saved with the map.")
end

-- map info: where you are on the map, and
-- the map's state
-- map info [vnum]: that room (default: the one you're in). Not visited
-- (a placeholder): so said, with the known exits leading into it
-- The labels that include room v, sorted, or nil
local function labels_of(v)
  local out = {}
  for name, list in pairs(M.labels or {}) do
    for _, lv in ipairs(list) do
      if lv == v then out[#out + 1] = name; break end
    end
  end
  table.sort(out)
  return out[1] and out or nil
end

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
  local labels = r and labels_of(v)
  if labels then rune.echo("      labels: " .. table.concat(labels, ", ")) end
  rune.echo(string.format("      %d rooms, %s", M.count,
    M.dirty and "unsaved changes" or "saved"))
end

-- map edit norecall|noportal on|off: a flag of the room you're in
function M.set_flag(name, on)
  local v = M.here_or_ask()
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
  local v = M.here_or_ask()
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
  if got.labels[1] and M.labels_broken() then
    util.warn("[map] map edit: nothing changed - leave labels: empty until the labels file is fixed.")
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
    M.show_note()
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
  if labels_changed then M.save_labels() end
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
  M.exits_changed()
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

-- The commands ------------------------------------------------------------

local function result(msg, ok) (ok and util.say or util.warn)(msg) end

-- {a;;b}: Rune splits a typed line at each ";" before the alias sees it
-- (";;" is a literal ";"), so "{open u; u}" arrives as "{open u" - a "{"
-- with no "}" is refused, not saved (seen live). The cmds, or
-- nil after a warning; text without braces is the cmds as it is
local function braced(more, example)
  local cmds = more:match("^{(.*)}$")
  if not cmds and (more:find("{", 1, true) or more:find("}", 1, true)) then
    util.warn("[map] no closing } - type ;; between commands: " .. example)
    return nil
  end
  return cmds or more
end

M.sub("info", function(rest)
  if rest ~= "" and not rest:match("^%d+$") then util.warn("[map] map info [vnum]"); return end
  M.info(tonumber(rest))
end)
M.sub("edit", M.edit_cmd)
M.sub("renames", M.renames)

local EXIT_SUBS = { unlink = true, avoid = true, unavoid = true }
M.sub("exit", function(rest)
  local what, more = rest:match("^(%S*)%s*(.-)$")
  local w = what:lower()
  if EXIT_SUBS[w] then
    local dir = more:lower()
    if w == "unlink" then result(M.unlink(dir))
    else result(M.avoid(dir, w == "avoid")) end
    return
  end
  local cmds = braced(more, "map exit " .. what .. " {open u;;u}")
  if cmds then result(M.exit_cmds(what, cmds)) end
end)

M.sub("link", function(rest)
  local what, more = rest:match("^(%S*)%s*(.-)$")
  local w = what:lower()
  if w == "from" and more == "" then result(M.link_from()); return end
  local cmds
  if w == "to" then cmds = braced(more, "map link to {open n;;n}")
  else cmds = braced(rest, "map link {open n;;n}") end
  if not cmds then return end
  if w == "to" then result(M.link_to(cmds)) else result(M.link(cmds)) end
end)

-- me <dir>: this room's exit dir opens its door first - sends open <dir>;<dir>
local ME_DIRS = { n = true, s = true, e = true, w = true, u = true, d = true,
  north = true, south = true, east = true, west = true, up = true, down = true }
rune.alias.exact("me", function(args)
  local dir = util.trim(args):lower()
  if not ME_DIRS[dir] then util.warn("[map] me <dir>: n, s, e, w, u or d (or north ...)."); return end
  result(M.exit_cmds(dir, "open " .. dir .. ";" .. dir))
end)

-- Help (client/help.lua): /help
local help = require("client.help")
help.add("map info", "map info [vnum]", "a room on the map (default: where you are): room, area, flags (data=3 (norecall, noportal)), exits, and the map's state")
help.add("map edit", "map edit [norecall|noportal on|off | note [text] | label|unlabel <word>]", "change this room: a flag, its note (no text: removed), a label; bare: the room in the editor (flags, note, labels, exits), applied on save")
help.add("map exit", "map exit <dir|vnum> {cmds}", "an exit of this room sends cmds - type ;; between them (map exit u {open u;;u}: a single ; splits what you type) - <dir>: one it has, same room; <vnum>: a new one to that room, named after the last command")
help.add("map exit unlink", "map exit unlink <exit>", "remove a wrong exit from this room")
help.add("map exit avoid", "map exit avoid <exit>", "routes never take this exit from this room (avoid the exits into a room to keep routes out of it)")
help.add("map exit unavoid", "map exit unavoid <exit>", "routes may take this exit from this room again")
help.add("map link", "map link {cmds}", "sends cmds (;; between them) and makes the exit from here to the room you land in, named after the last command - no vnums; a slow arrival (over 1 s) gets #arrive so walks wait for it")
help.add("map link from", "map link from / map link to {cmds}", "mark this room; then, in the room it leads to, the exit from the marked room to here sends cmds (nothing is sent)")
help.add("map renames", "map renames [apply <vnum|all>]", "rooms the game now names differently from the map (private/moduledata/map/mapnames.log); apply takes the game's name")
help.add("me", "me <dir>", "this room's exit dir opens its door first: sends open <dir>;<dir>")

return true
