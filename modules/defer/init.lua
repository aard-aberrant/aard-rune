-- defer (require("modules.defer")): your commands held for the end of a fight.
--   defer <commands>   not fighting: sent now. Fighting (state 8): held for
--                      the first GMCP char.status that isn't (game.defer).
--                      ; between commands as anywhere: the whole line is
--                      held - caught before Rune splits it at ;. Another
--                      defer while some are held adds to them, in order
--   defer              what's held
--   defer stop         drop what's held
-- Sent with rune.send, so your aliases work in it. Caught in an input hook,
-- as #N {a;b} is (client/alias/repeat.lua): echoed and kept in history as
-- typed. A /reload drops what's held; so does a disconnect, which says what.
-- Cost: one pattern test per typed line.
local util = require("client.util")
local game = require("modules.core.game")   -- fighting, game.defer

local say, trim = util.say, util.trim

local KEY = "defer"
local held = {}   -- the lines, in order

local function run()
  local list = held
  held = {}
  for _, line in ipairs(list) do rune.send(line) end
end

local function dropped()
  say("[defer] disconnected - dropped: " .. table.concat(held, " | "))
  held = {}
end

local function defer(rest)
  rest = trim(rest)
  if rest == "" then
    if not held[1] then say("[defer] nothing held."); return end
    say("[defer] held for the fight's end: " .. table.concat(held, " | "))
  elseif rest == "stop" then
    if not held[1] then say("[defer] nothing held."); return end
    held = {}
    game.defer_cancel(KEY)
    say("[defer] dropped.")
  else
    held[#held + 1] = rest
    if game.defer(KEY, run, false, dropped) then say("[defer] held for the fight's end: " .. rest) end
  end
end

rune.hooks.on("input", function(text, ctx)
  if ctx.mode ~= "command" or ctx.hidden then return end
  local rest = text:match("^%s*defer%f[%s%z](.*)$")
  if not rest then return end
  rune.input.echo(text)
  rune.history.add(text)
  defer(rest)
  return false
end, { name = "defer_line", priority = 60 })

-- Help (client/help.lua): /help
local help = require("client.help")
help.add("defer", "defer [commands | stop]", "hold commands (; between them) until the fight ends - sent now if you're not fighting; defer alone lists what's held, defer stop drops it")

return true
