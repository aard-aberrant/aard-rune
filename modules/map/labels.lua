-- Room labels (require("modules.map.labels")): label -> { vnum, ... } in
-- private/moduledata/map/labels.lua, as M.labels on the map (modules/travel/init.lua
-- goes to them). Rewritten whole at each change.
--   map edit label <word>     label the room you're in (modules/map/edit.lua)
--   map edit unlabel <word>   take a label off it
--   map labels                every label, its rooms and their areas
--   M.save_labels()           write the file (map edit's editor)

local util = require("client.util")
local M = require("modules.map.store")

local FILE = util.moduledata("map") .. "/labels.lua"
-- none yet: no labels (map edit label writes the file)
local f = io.open(FILE, "r")
if f then f:close() end
M.labels = f and util.load_data(FILE) or {}

function M.save_labels()
  local names = {}
  for name in pairs(M.labels) do names[#names + 1] = name end
  table.sort(names)
  return util.write_file(FILE, function(fh)
    fh:write("-- Room labels for g / ga: label -> vnums. Rewritten by map edit label / unlabel.\nreturn {\n")
    for _, name in ipairs(names) do
      local v = M.labels[name]
      table.sort(v)
      fh:write(string.format("  [%q] = { %s },\n", name, table.concat(v, ", ")))
    end
    fh:write("}\n")
  end, "[map]")
end

function M.label(args)
  local name = util.trim(args):lower()
  if name == "" or name:find("%s") then util.warn("[map] map edit label <one word>"); return end
  local v = M.here_or_ask()
  if not v then return end
  local list = M.labels[name] or {}
  for _, x in ipairs(list) do
    if x == v then util.say("[map] this room is already labelled " .. name .. "."); return end
  end
  list[#list + 1] = v
  M.labels[name] = list
  if M.save_labels() then util.say("[map] room " .. v .. " labelled " .. name .. ".") end
end

function M.unlabel(args)
  local name = util.trim(args):lower()
  if name == "" then util.warn("[map] map edit unlabel <label>"); return end
  local v = M.here_or_ask()
  if not v then return end
  local list = M.labels[name] or {}
  for i, x in ipairs(list) do
    if x == v then
      table.remove(list, i)
      if #list == 0 then M.labels[name] = nil end
      if M.save_labels() then util.say("[map] removed label " .. name .. " from room " .. v .. ".") end
      return
    end
  end
  util.warn("[map] this room isn't labelled " .. name .. ".")
end

function M.list_labels()
  local names = {}
  for name in pairs(M.labels) do names[#names + 1] = name end
  table.sort(names)
  for _, name in ipairs(names) do
    local where = {}
    for _, v in ipairs(M.labels[name]) do
      local r = M.rooms[v]
      where[#where + 1] = v .. (r and (" " .. r.name .. ", " .. require("modules.core.areas").area_label(r.area)) or "")
    end
    rune.echo(string.format("  %-14s %s", name, table.concat(where, "; ")))
  end
end

M.sub("labels", function(rest)
  if rest ~= "" then util.warn("[map] map labels"); return end
  M.list_labels()
end)

local help = require("client.help")
help.add("map labels", "map labels", "every room label")

return true
