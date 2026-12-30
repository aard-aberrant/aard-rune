-- map plan record: record what you do to get from one room to the next,
-- then write the exits it needs (require("modules.map.plan"); its commands
-- are the map command's, all under map plan).
--   map plan record            start recording (on already: the plan so far)
--   map plan record stop       stop, and show the plan
--   map plan record cancel     stop, and throw the recording and plan away
--   map plan [show]            show the plan: numbered changes to the map
--   map plan edit <n> {a; b}   change an entry's commands (client/alias/braces.lua);
--                              the exit's name is the last one
--   map plan drop <n|all>      take an entry (or all) out of the plan
--   map plan import <file>     add the exits in private/moduledata/map/<file>.csv
--                              to the plan (below)
--   map plan apply             write the plan to the map. An
--                         entry whose room already has other exits to the
--                         same place opens a picker: the exit you choose
--                         sends the commands, the others are removed (a
--                         plain direction is flagged avoid instead - GMCP
--                         would add it back)
--
-- While recording, rune.send_raw is wrapped: every line sent to the game
-- (typed, from an alias, or sent by a module - Rune's own rune.send and
-- the input line call rune.send_raw by name, lua/core/75_input.lua) is
-- kept with the room it was sent from. When GMCP room.info shows a new
-- room, the lines sent in the old one are one move, A -> B, checked
-- against A's exits on the map:
--   - one exit name the map already has going to B: a plain move, nothing
--   - more lines ending in such an exit ("open n", "n"): update that
--     exit to send them all
--   - no lines (a run's middle rooms, pushed, followed): nothing
--   - a run, home or recall: nothing (the route search has its own)
--   - anything else: a custom exit named after the last line, sending
--     all of them ("look field;enter field"); "replaces" if A has an exit
--     of that name going somewhere else
-- Bare "look", "l", "exits", "map", "scan" and blank lines are left out.
-- A line a module sent (a heal, a spell) or a chat can get in: the plan
-- shows every entry's commands, and map plan edit fixes them before map
-- plan apply.
-- Rooms with vnum -1 and maze rooms (GMCP details "maze") never get
-- exits, as in modules/map/store.lua.
--
-- import reads a CSV, an exit per line: from,to,commands
--   142,163,say hav
--   1,2,open n;n
-- commands: ";"-separated, commas allowed; the last one names the exit. Blank
-- lines and those starting with # are skipped. Left out, and said: a line
-- that isn't this, and one whose first room isn't on the map. A
-- destination that isn't is added, unvisited, by apply. An exit the map has
-- already, sending the same, is skipped.
--
-- A /reload ends the recording and throws it and the plan away: the new
-- Lua state starts with Rune's own send_raw and without the room handler.
-- A disconnect ends the recording too, so the name and password sent at the
-- next login never reach it; the plan so far is kept.
-- Cost: no triggers. Nothing at all while not recording; while recording,
-- one Lua call per line sent and one per GMCP room.info.

local util = require("client.util")
local braces = require("client.alias.braces")
local colors = require("client.ui.colors")
local mapper = require("modules.map.store")

local R = {}

local say, warn, trim = util.say, util.warn, util.trim

local IGNORE = { [""] = true, look = true, l = true, exits = true, map = true, scan = true }
local DIRS = { north = "n", south = "s", east = "e", west = "w", up = "u", down = "d" }
local DIRSET = { n = true, s = true, e = true, w = true, u = true, d = true }
local NOROUTE = { home = true, recall = true }

-- The recording: on, the room you're in, the lines sent there since you
-- came in, and the plan ({ from, to, name, cmds })
local S = { on = false, room = nil, lines = {}, plan = {} }

local function room_label(v)
  local r = mapper.rooms[v]
  local name = r and colors.strip(r.name or "") or ""
  return tostring(v) .. (name ~= "" and (" " .. name) or "")
end

local function exit_name(cmd)
  local c = trim(cmd):lower()
  return DIRS[c] or c
end

-- The map has some exit from room a to room b
local function has_way(a, b)
  for _, e in pairs(mapper.rooms[a].exits) do
    if e.to == b then return true end
  end
  return false
end

-- An entry, or the same exit's entry replaced (walked twice)
local function plan_add(entry)
  for i, p in ipairs(S.plan) do
    if p.from == entry.from and p.name == entry.name then
      S.plan[i] = entry
      return
    end
  end
  S.plan[#S.plan + 1] = entry
end

-- One move: the lines sent in room a, then room b
local function move(a, b, lines)
  local r = mapper.rooms[a]
  if not r or not mapper.rooms[b] then return end
  if #lines == 0 then return end
  local last = exit_name(lines[#lines])
  if NOROUTE[last] then return end
  if last:match("^run ") and has_way(a, b) then return end
  local cmds = table.concat(lines, ";")
  local e = r.exits[last]
  if e and e.to == b then
    if #lines == 1 then return end
    if e.cmds:lower() == cmds:lower() then return end
  end
  plan_add({ from = a, to = b, name = last, cmds = cmds })
end

-- The wrapper on rune.send_raw ------------------------------------------

local orig_send = nil

local function record(text)
  if text:find("[\r\n]") then return end   -- send_raw calls itself for each line
  local c = trim(text)
  if IGNORE[c:lower()] then return end
  S.lines[#S.lines + 1] = c
end

local function room_info(d)
  if not S.on or type(d) ~= "table" then return end
  local v = tonumber(d.num)
  if not v or v == -1 or v == S.room then return end
  local a, lines = S.room, S.lines
  S.room, S.lines = v, {}
  if tostring(d.details or ""):find("maze", 1, true) then return end
  if a then move(a, v, lines) end
end

local function hook(on)
  if on and not orig_send then
    orig_send = rune.send_raw
    rune.send_raw = function(text)
      if type(text) == "string" then record(text) end
      return orig_send(text)
    end
    -- after the mapper's (priority 50), so room b is on the map already
    rune.gmcp.on("room.info", room_info, { name = "maprec_room", priority = 60 })
  elseif not on and orig_send then
    rune.send_raw = orig_send
    orig_send = nil
    rune.gmcp.remove("maprec_room")
  end
end

rune.hooks.on("disconnected", function()
  if not S.on then return end
  S.on, S.lines = false, {}
  hook(false)
  warn("[map] disconnected - recording stopped; the plan so far is kept (map plan).")
end, { name = "maprec_disconnected" })

-- The plan ----------------------------------------------------------------

-- The other exits from p.from that also go to p.to, sorted
local function others(p)
  local out = {}
  local r = mapper.rooms[p.from]
  if not r then return out end
  for name, e in pairs(r.exits) do
    if e.to == p.to and name ~= p.name then out[#out + 1] = name end
  end
  table.sort(out)
  return out
end

local function show_plan()
  if #S.plan == 0 then say("[map] the plan is empty."); return end
  say("[map] plan - map plan apply writes it, map plan edit / drop change it:")
  for i, p in ipairs(S.plan) do
    local r = mapper.rooms[p.from]
    local e = r and r.exits[p.name]
    local kind = not e and "add" or e.to == p.to and "update" or ("replace (was -> " .. e.to .. ")")
    rune.echo(string.format("  %2d  %s  %s -> %s  exit \"%s\"%s", i, kind, room_label(p.from),
      room_label(p.to), p.name, p.cmds:lower() ~= p.name and ("  sends " .. p.cmds) or ""))
    local o = others(p)
    if #o > 0 then
      rune.echo("        also there from here: " .. table.concat(o, ", ") .. " - map plan apply asks which one to keep")
    end
  end
end

local cmd = {}

function cmd.record(rest)
  if rest == "stop" then
    if not S.on then warn("[map] not recording."); return end
    S.on = false
    hook(false)
    say("[map] recording stopped.")
    show_plan()
    return
  elseif rest == "cancel" then
    S.on = false
    hook(false)
    S.plan, S.lines = {}, {}
    say("[map] recording and plan thrown away.")
    return
  elseif rest ~= "" then
    warn("[map] map plan record [stop|cancel]")
    return
  end
  if S.on then
    say(string.format("[map] recording, in %s, %d line(s) sent here.", room_label(S.room), #S.lines))
    show_plan()
    return
  end
  if not mapper.here then warn("[map] where you are isn't known yet - move once first."); return end
  S.on, S.room, S.lines = true, mapper.here, {}
  hook(true)
  say("[map] recording from " .. room_label(S.room) .. ".")
end

function cmd.show() show_plan() end

function cmd.edit(rest)
  local n, cmds = rest:match("^(%d+)%s+(.+)$")
  local p = S.plan[tonumber(n or "")]
  if not p then warn("[map] map plan edit <n> {cmds} - n from map plan: map plan edit 2 {open n; n}"); return end
  local err
  cmds, err = braces.inner(cmds)
  if not cmds then warn("[map] map plan edit: " .. err .. "."); return end
  local list = util.split(cmds)
  if #list == 0 then warn("[map] map plan edit: no commands."); return end
  p.cmds, p.name = table.concat(list, ";"), exit_name(list[#list])
  show_plan()
end

function cmd.drop(rest)
  if rest == "all" then
    S.plan = {}
    say("[map] plan emptied.")
    return
  end
  local i = tonumber(rest)
  if not i or not S.plan[i] then warn("[map] map plan drop <n|all> - n from map plan"); return end
  table.remove(S.plan, i)
  show_plan()
end

function cmd.import(rest)
  local file = rest:gsub("%.csv$", "")
  if not file:match("^[%w_-]+$") then warn("[map] map plan import <file> - private/moduledata/map/<file>.csv"); return end
  local path = util.moduledata("map") .. "/" .. file .. ".csv"
  local fh, err = io.open(path, "r")
  if not fh then warn("[map] import: can't read " .. path .. ": " .. tostring(err)); return end
  local n, added, had = 0, 0, 0
  for raw in fh:lines() do
    n = n + 1
    local line = trim(raw)
    if line ~= "" and line:sub(1, 1) ~= "#" then
      local from, to, rest_ = line:match("^(%d+)%s*,%s*(%d+)%s*,(.*)$")
      from, to = tonumber(from), tonumber(to)
      local list = util.split(rest_ or "")
      local last = #list
      while last > 1 and list[last]:lower() == mapper.ARRIVE do last = last - 1 end
      local r = from and mapper.rooms[from]
      if not from or #list == 0 then
        warn("[map] import: line " .. n .. " isn't from,to,commands - left out: " .. line)
      elseif not r then
        warn("[map] import: line " .. n .. ": room " .. from .. " isn't on the map - left out.")
      else
        local name, cmds = exit_name(list[last]), table.concat(list, ";")
        local e = r.exits[name]
        if e and e.to == to and (e.cmds ~= "" and e.cmds or name):lower() == cmds:lower() then
          had = had + 1
        else
          plan_add({ from = from, to = to, name = name, cmds = cmds, new = true })
          added = added + 1
        end
      end
    end
  end
  fh:close()
  say(string.format("[map] import: %d put in the plan, %d on the map already.", added, had))
  if added > 0 then show_plan() end
end

local function remove_entry(p)
  for i, q in ipairs(S.plan) do
    if q == p then table.remove(S.plan, i); return end
  end
end

-- Write entry p as exit `keep`. Every other exit from that room to the
-- same place goes - except a plain direction, which GMCP lists and the
-- mapper would add again at your next visit: that one is flagged avoid (2)
-- so routes don't take it
local function write(p, keep)
  if p.new and mapper.rooms[p.from] then mapper.ensure(p.to) end   -- imported: maybe never visited
  local msg, ok = mapper.set_exit(p.from, keep, p.to, p.cmds)
  if ok then say(msg) else warn(msg); return end
  local r = mapper.rooms[p.from]
  for name, e in pairs(r.exits) do
    if e.to == p.to and name ~= keep then
      if DIRSET[name] then
        e.flags = "2"
        say(string.format("[map] exit \"%s\" from room %d flagged avoid.", name, p.from))
      else
        r.exits[name] = nil
        say(string.format("[map] exit \"%s\" from room %d removed.", name, p.from))
      end
    end
  end
  mapper.exits_changed()
  mapper.dirty = true
  remove_entry(p)
end

-- Entries whose room already reaches the same place another way, one
-- picker each, in turn. Escape closes a picker without on_select (Rune's
-- picker has no cancel callback): that entry and the ones after it stay
-- in the plan
local function ask(queue, i)
  local p = queue[i]
  if not p then
    if #S.plan > 0 then show_plan() end
    return
  end
  local r = mapper.rooms[p.from]
  local items = { { text = p.name, value = p.name,
                    desc = (r.exits[p.name] and "update" or "new") .. ", sends " .. p.cmds } }
  for _, name in ipairs(others(p)) do
    local e = r.exits[name]
    items[#items + 1] = { text = name, value = name,
      desc = "keep this one, sending " .. p.cmds .. (e.cmds ~= "" and (" (now " .. e.cmds .. ")") or "") }
  end
  rune.ui.picker.show({
    title = string.format("%s -> %s: which exit?", room_label(p.from), room_label(p.to)),
    items = items,
    match_description = true,
    on_select = function(name)
      write(p, name)
      ask(queue, i + 1)
    end,
  })
end

function cmd.apply()
  if #S.plan == 0 then warn("[map] nothing to apply."); return end
  local entries, queue = {}, {}
  for i, p in ipairs(S.plan) do entries[i] = p end   -- write() takes them off the plan
  for _, p in ipairs(entries) do
    if not mapper.rooms[p.from] or not mapper.rooms[p.to] or #others(p) == 0 then
      write(p, p.name)
    else
      queue[#queue + 1] = p
    end
  end
  ask(queue, 1)
end

-- map plan <sub> [rest]: bare, the plan
function R.command(args)
  local sub, rest = trim(args or ""):match("^(%S*)%s*(.-)$")
  if sub == "" then sub = "show" end
  if not cmd[sub] then warn("[map] map plan [record [stop|cancel] | import <file> | show | edit <n> <cmds> | drop <n|all> | apply]"); return end
  cmd[sub](trim(rest))
end

-- Help (client/help.lua): /help
local help = require("client.help")
help.add("map plan", "map plan [show]", "the exits map plan record would write")
help.add("map plan record", "map plan record [stop|cancel]", "record what you do to get past rooms; stop shows the exits it would write")
help.add("map plan import", "map plan import <file>", "put the exits in private/moduledata/map/<file>.csv (a line each: from,to,commands) in the plan")
help.add("map plan edit", "map plan edit <n> {cmds}", "change a planned exit's commands (map plan edit 2 {open n; n} - the last one names it)")
help.add("map plan drop", "map plan drop <n|all>", "take an entry (or all) out of the plan")
help.add("map plan apply", "map plan apply", "write the plan to the map")

mapper.sub("plan", R.command)

return R
