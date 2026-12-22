-- Counting items in a container (require("modules.core.inventory")). Knows
-- only the reply's shape. A hidden "invdata <id>" (the container's id:
-- invdata wants the id, not a keyword - seen in a log). The reply is
-- {invdata <id>}, one row per item (id,flags,name,level,type,unique,wearloc,timer - no stacks), {/invdata}
-- (util.block reads it). Used by batch and manorwoods restock.
--   inventory.count(id, list, cb, who)
--     list: what to count - each a word ("empty vial") or
--     { key = <word>, name = <exact name> }. A row counts for the first
--     entry whose name it is exactly (colors removed, any case), else the
--     first whose word its name holds.
--     cb(counts): key -> count, every key there (0 when none);
--     cb(nil) when no reply came (warned about, naming who).
-- One count at a time: a second call while one is out is refused (warned).
-- Cost: util.block's - nothing per line outside a reply.
local util = require("client.util")
local colors = require("client.ui.colors")
local ask = util.block("invdata")

local M = {}

function M.count(id, list, cb, who)
  local names, words, counts = {}, {}, {}
  for _, e in ipairs(list) do
    local key = type(e) == "table" and e.key or e
    if type(e) == "table" and e.name then names[e.name:lower()] = key else words[#words + 1] = key end
    counts[key] = 0
  end
  return ask("invdata " .. tostring(id), function(clean)
    -- the name may hold commas: it runs up to the last five numbers
    local name = clean:match("^%d+,[^,]*,(.-),%-?%d+,%-?%d+,%-?%d+,%-?%d+,%-?%d+$")
    if not name then return end
    name = util.trim(colors.uncolor(name)):lower()
    local key = names[name]
    if not key then
      for _, w in ipairs(words) do
        if name:find(w, 1, true) then key = w; break end
      end
    end
    if key then counts[key] = counts[key] + 1 end
  end, function(ok) cb(ok and counts or nil) end, who or "[invdata]")
end

return M
