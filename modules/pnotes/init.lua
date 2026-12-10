-- Player notes (require("modules.pnotes")): your notes on players, each
-- stamped with the date and time it was written, shown after finger's
-- reply (modules/comms/init.lua hands over the name from its header). Kept in
-- private/moduledata/pnotes/pnotes.lua, rewritten whole on each change.
--   pnote                      the players you have notes on
--   pnote <name>               that player's notes, numbered
--   pnote <name> <text>        add one
--   pnote <name> r <n> <text>  replace note n (stamped now)
--   pnote <name> d <n>         delete note n
--   pnote <name> e             all of them in $EDITOR (Rune's open_editor):
--                              one a line, "date time  text"; a line with
--                              no stamp gets now; an empty file drops them
-- "r" and "d" count only with a number after them, "e" only alone, so
-- "pnote kers ranger, good group" is a note.
-- Cost: one exact alias; per finger, one table lookup. While the editor
-- is open Rune waits on it - the game's lines come after.
local util = require("client.util")
local theme = require("client.ui.theme")
local help = require("client.help")
local comms = require("modules.comms")   -- after_finger
local say, warn = util.say, util.warn

local T = theme.define("pnotes", "Player notes (pnote, after finger)", {
  { "heading", theme.heading, "\"Notes on <name>:\"" },
  { "stamp",   theme.muted,   "a note's number and date" },
})

local FILE = util.moduledata("pnotes") .. "/pnotes.lua"
local STAMP = "%Y-%m-%d %H:%M"
local STAMP_PAT = "^(%d%d%d%d%-%d%d%-%d%d %d%d:%d%d)%s+(.-)%s*$"

-- name (lower case) -> { { stamp, text }, ... } in the order written
local notes = {}
do
  local fh = io.open(FILE, "r")
  if fh then
    fh:close()
    notes = util.load_data(FILE) or {}
  end
end

local function cap(name) return name:sub(1, 1):upper() .. name:sub(2) end

local function save()
  local names = {}
  for n in pairs(notes) do names[#names + 1] = n end
  table.sort(names)
  local out = { "-- Player notes for pnote and finger: name -> { { stamp, text }, ... }.",
    "-- Rewritten by pnote; hand-editable (then /reload).", "return {" }
  for _, n in ipairs(names) do
    out[#out + 1] = string.format("  [%q] = {", n)
    for _, e in ipairs(notes[n]) do
      out[#out + 1] = string.format("    { %q, %q },", e[1], e[2])
    end
    out[#out + 1] = "  },"
  end
  out[#out + 1] = "}"
  return util.write_file(FILE, function(fh) fh:write(table.concat(out, "\n"), "\n") end, "[pnote]")
end

-- The notes on name, under a heading; nothing when there are none
local function show(name)
  local list = notes[name]
  if not list then return false end
  rune.echo(T.heading("Notes on " .. cap(name) .. ":"))
  for i, e in ipairs(list) do
    rune.echo(T.stamp(string.format("%2d. %s", i, e[1])) .. "  " .. e[2])
  end
  return true
end

local function set(name, list)
  notes[name] = list[1] and list or nil
  return save()
end

-- The editor: every note on one line; back as a list, or nil if cancelled
local function edit(name)
  local lines = {
    "# Notes on " .. cap(name) .. ": one a line, \"date time  text\". A line with no",
    "# date gets now; delete a line to drop it; leave none to drop them all.",
    "# Lines starting with # are left out.",
  }
  for _, e in ipairs(notes[name] or {}) do lines[#lines + 1] = e[1] .. "  " .. e[2] end
  local before = table.concat(lines, "\n") .. "\n"
  local text, ok = rune.input.open_editor(before)
  if not ok then warn("[pnote] editor closed without saving - notes unchanged."); return end
  if text == before then say("[pnote] no change."); return end
  local list, now = {}, os.date(STAMP)
  for raw in (text .. "\n"):gmatch("([^\n]*)\n") do
    local line = util.trim(raw)
    if line ~= "" and line:sub(1, 1) ~= "#" then
      local stamp, body = line:match(STAMP_PAT)
      if stamp and body ~= "" then list[#list + 1] = { stamp, body }
      elseif not stamp then list[#list + 1] = { now, line } end
    end
  end
  return list
end

local function list_all()
  local names = {}
  for n, l in pairs(notes) do names[#names + 1] = string.format("%s (%d)", cap(n), #l) end
  if not names[1] then say("[pnote] no notes yet - pnote <name> <text> adds one."); return end
  table.sort(names)
  say("[pnote] notes on: " .. table.concat(names, ", "))
end

rune.alias.exact("pnote", function(args)
  args = util.trim(args)
  if args == "" then list_all(); return end
  local name, rest = args:match("^(%S+)%s*(.-)$")
  if not name:match("^%a+$") then warn("[pnote] a player's name is letters only."); return end
  name = name:lower()
  local list = notes[name]

  if rest == "" then
    if not show(name) then say("[pnote] no notes on " .. cap(name) .. ".") end
    return
  end
  if rest:lower() == "e" then
    local new = edit(name)
    if new and set(name, new) then
      say("[pnote] " .. cap(name) .. ": " .. #new .. (#new == 1 and " note." or " notes."))
    end
    return
  end
  local op, n, text = rest:match("^([rRdD])%s+(%d+)%s*(.-)$")
  if op then
    op, n = op:lower(), tonumber(n)
    if not (list and list[n]) then warn("[pnote] " .. cap(name) .. " has no note " .. n .. "."); return end
    if op == "d" then
      if text ~= "" then warn("[pnote] pnote <name> d <n> - nothing after the number."); return end
      local gone = table.remove(list, n)
      if set(name, list) then say("[pnote] deleted: " .. gone[2]) end
    else
      if text == "" then warn("[pnote] pnote <name> r <n> <text>."); return end
      list[n] = { os.date(STAMP), text }
      if set(name, list) then say("[pnote] replaced note " .. n .. " on " .. cap(name) .. ".") end
    end
    return
  end
  list = list or {}
  list[#list + 1] = { os.date(STAMP), rest }
  if set(name, list) then say("[pnote] added note " .. #list .. " on " .. cap(name) .. ".") end
end)

help.add("pnote", "pnote [name [text | r <n> <text> | d <n> | e]]",
  "notes on players, shown after finger: list, add, replace, delete, or e to edit them all in $EDITOR")

comms.after_finger(show)

return {}
