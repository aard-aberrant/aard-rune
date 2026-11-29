-- Counting items in a container (require("lib.invdata")). Generic - knows
-- only the reply's shape. A hidden "invdata <id>" (the container's id:
-- invdata wants the id, not a keyword - the user's log invdata-medkit.log,
-- 2026-11-20). The reply is {invdata <id>}, one row per item
-- (id,flags,name,level,type,unique,wearloc,timer - no stacks), {/invdata}
-- (modules/zones/manorville.lua's restock reads the same).
--   invdata.count(id, words, cb, who)
--     words: a list of lower-case words ("empty vial"); a row counts for
--     the first word its name (colors removed, lower case) holds.
--     cb(counts): word -> count, every word there (0 when none);
--     cb(nil) when no reply came in 10 s (warned about, naming who).
-- One count at a time: a second call while one is waiting replaces it.
-- Cost: the row reader exists only inside a reply.
local util = require("lib.util")
local colors = require("ui.colors")

local M = {}

local on_count, words, counts, row_line
local no_reply = util.slot()

local function row_off() if row_line then row_line:remove(); row_line = nil end end

local function row_on()
  row_off()
  row_line = rune.trigger.starts("", function(_, ctx)
    local clean = ctx.line:clean()
    if clean == "{/invdata}" then
      row_off()
      no_reply.stop()
      local cb = on_count
      on_count = nil
      if cb then cb(counts) end
      return util.hide(ctx)
    end
    local rest = clean:match("^%d+,[^,]*,(.*)$")
    if not rest then return end
    -- the name may hold commas: it runs up to the last five numbers
    local name = rest:match("^(.-),%-?%d+,%-?%d+,%-?%d+,%-?%d+,%-?%d+$")
    if name then
      name = util.trim(colors.uncolor(name)):lower()
      for _, w in ipairs(words) do
        if name:find(w, 1, true) then counts[w] = counts[w] + 1; break end
      end
    end
    return false
  end, { name = "invdata_row", priority = 5 })
end

function M.count(id, list, cb, who)
  id = tostring(id)
  words, counts = list, {}
  for _, w in ipairs(list) do counts[w] = 0 end
  on_count = cb
  util.await("exact", "{invdata " .. id .. "}", function(_, ctx)
    if on_count then row_on() end
    return util.hide(ctx)
  end, "invdata_head", 10)
  no_reply.start(10, function()
    if not on_count then return end
    local fn = on_count
    on_count = nil
    row_off()
    util.warn((who or "[invdata]") .. " no reply to invdata " .. id .. " - is the id right?")
    fn(nil)
  end)
  rune.send_raw("invdata " .. id)
end

return M
