-- /infomsg [-t secs] text (require("client.infomsg")): your own text on the info pane (display/info.lua
-- shows it, over quest, campaign and charinfo, under the alerts) - this
-- module holds it as data. | starts a new line (4 at most). -t: gone after
-- that many seconds. Bare: cleared.
local util = require("client.util")
local view = require("client.ui.view")

local M = view.provides("client.infomsg", "your own text (/infomsg)", {
  ["infomsg.line1"] = { "text", "the first line; nil: no message" },
  ["infomsg.line2"] = { "text", "the second line (\"\" when empty); nil: none" },
  ["infomsg.line3"] = { "text", "the third" },
  ["infomsg.line4"] = { "text", "the fourth" },
})

local clear = util.slot()   -- an infomsg's time up

local function msg(text, secs)
  clear.stop()
  local rows = {}
  if text then
    for l in (text .. "|"):gmatch("(.-)|") do
      if #rows < 4 then rows[#rows + 1] = l end
    end
  end
  for k = 1, 4 do M.set("infomsg.line" .. k, rows[k]) end
  M.publish()
  if text and secs then clear.start(secs, function() msg(nil) end) end
end

rune.command.add("infomsg", function(args)
  local text = util.trim(args)
  if text == "" then msg(nil); return end
  local secs, rest = text:match("^%-t%s+(%d+)%s+(.+)$")
  if text:match("^%-t") and not secs then
    util.warn("[infomsg] /infomsg [-t seconds] [text] - | starts a new line.")
    return
  end
  msg(rest or text, tonumber(secs))
end, "your own text on the info pane: /infomsg [-t secs] <text> (| starts a new line, 4 at most; -t: gone after secs); bare clears it")

return {}
