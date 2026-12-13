-- /pane: look at the priority containers and pin one of their items
-- (require("client.ui.pin")) - any priority container joins it:
--   local pins = require("client.ui.pin").new { note = "..." }   -- note: optional
--   local pick = container:priority { ..., pin = pins.get }
--   pins.attach(pick)   -- after its items
-- A pane goes by its container's name (display/screen.lua), so renaming a
-- container renames it here too:
--   /pane                       every pane and its items
--   /pane <pane>                its items (on the pane / showing / idle, pinned)
--   /pane <pane> <item>         pin one - it shows whenever it has something
--   /pane <pane> reset          the normal order again
-- A prefix will do for a pane or an item. A pin is kept in rune.session
-- (pane_pin_<pane>), so a /reload keeps it.
local util = require("client.util")
local screen = require("client.ui.screen")

local M = {}
local TAG = "[pane] "
local panes = {}   -- in the order attached: { name, pick, note, get_pin, set_pin }

-- The one of `list` (names) that `arg` names: the exact one, else the only
-- one it starts; nil and a message when none or several
local function find(list, arg, what)
  local hits = {}
  for _, n in ipairs(list) do
    if n == arg then return n end
    if n:sub(1, #arg) == arg then hits[#hits + 1] = n end
  end
  if #hits == 1 then return hits[1] end
  if #hits == 0 then util.warn(TAG .. "no " .. what .. " called \"" .. arg .. "\" - /pane lists them."); return end
  util.warn(TAG .. "\"" .. arg .. "\" could be " .. table.concat(hits, ", ") .. ".")
end

local function show(p)
  local pick, pin = p.pick, p.get_pin()
  util.say(TAG .. p.name .. " (the first item with something to show wins" .. (p.note and ("; " .. p.note) or "") .. "):")
  local now = screen.peek(pick)
  for _, it in ipairs(pick.list) do
    local state = it.name == pick.shown and "on the pane" or (now[it.name] and "showing" or "idle")
    rune.echo(string.format("  %-11s %3s  %s%s", it.name, it.prio or "--", state, it.name == pin and "  (pinned)" or ""))
  end
end

local function command(args)
  local words = {}
  for w in util.trim(args):lower():gmatch("%S+") do words[#words + 1] = w end
  if #panes == 0 then util.warn(TAG .. "no pane takes pins."); return end
  if not words[1] then
    for _, p in ipairs(panes) do show(p) end
    return
  end
  local names = {}
  for _, p in ipairs(panes) do names[#names + 1] = p.name end
  local name = find(names, words[1], "pane")
  if not name then return end
  local p
  for _, q in ipairs(panes) do if q.name == name then p = q end end
  local arg = words[2]
  if not arg then show(p); return end
  if arg == "reset" then
    p.set_pin(nil)
    util.say(TAG .. name .. ": back to the normal order.")
    return
  end
  local items = {}
  for _, it in ipairs(p.pick.list) do items[#items + 1] = it.name end
  local item = find(items, arg, "item in " .. name)
  if not item then return end
  p.set_pin(item)
  util.say(TAG .. name .. ": pinned to " .. item
    .. (screen.peek(p.pick)[item] and "" or ", which has nothing to show yet - it shows when it does")
    .. ". /pane " .. name .. " reset to undo.")
end

local registered = false
function M.new(t)
  t = t or {}
  local pin, key, pick
  local o = {}
  function o.get() return pin end
  function o.attach(pk)
    pick = pk
    local name = pk.panel.name
    key = "pane_pin_" .. name
    pin = rune.session.get(key)
    if pin == "" then pin = nil end
    panes[#panes + 1] = { name = name, pick = pk, note = t.note, get_pin = o.get, set_pin = function(v)
      pin = v
      rune.session.set(key, v or "")
      pick:refresh()
    end }
    if not registered then
      registered = true
      rune.command.add("pane", command, "/pane [<pane> [<item>|reset]]: the panes that show one thing at a time"
        .. " (info, list ...) and their items; <item>: pin one (it shows whenever it has something); reset: the normal order")
    end
  end
  return o
end

return M
