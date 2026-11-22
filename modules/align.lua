-- aln (tt++ modules/align.tin): alignment lock - watches your alignment
-- (GMCP char.status) and sends your align command to keep it in range:
--   aln g | e | n    lock good, evil or neutral (good, evil, neutral too)
--   aln u            unlock (unlock too); aln alone: the usage
-- Evil is -875 and below, good 875 and up, neutral between. It acts early,
-- with a margin, so you never leave the range:
--   evil:    align_evil above -975
--   good:    align_good below 975
--   neutral: align_evil above 700, align_good below -700
-- One send, then 5 s before another (its shift varies with your alignment,
-- so it looks again rather than sending several); while still out of range
-- a timer looks again then, in case no char.status comes. Never while
-- fighting (state 8) - the next char.status after the fight sends it.
-- The commands are your character's, in data/player.lua (modules/player.lua):
-- align_good and align_evil, e.g. "gok good" - read at each send, so
-- /player set takes effect at once. A lock that needs one not set is refused.
-- Off at every load. The ALN label on status row 2 is green while locked.
-- Your own action turns it on, and gok gives no combat advantage (the
-- user, 2026-11-21) - so not botting.
-- Cost: one compare per char.status while unlocked; no triggers.

local util = require("lib.util")
local game = require("modules.game")   -- align, state (char.status)
local view = require("ui.view")
local player = require("modules.player")   -- align_good, align_evil

local need = player.needs("modules.align", {
  align_good = { "aln: the command that moves your alignment toward good (\"gok good\")", optional = true },
  align_evil = { "aln: the command that moves your alignment toward evil (\"gok evil\")", optional = true },
})

local say, warn, trim = util.say, util.warn, util.trim

local COOLDOWN = 5
local target            -- "g", "e", "n", or nil: unlocked
local last_gok = -math.huge
local again = util.slot()

local A = view.provides("aard.align", "the alignment lock (aln)", {
  ["aln.on"] = { "boolean", "aln has your alignment locked" },
})
A.set("aln.on", false)

-- The way your alignment needs to move ("good", "evil"), or nil
local function want(a)
  if target == "e" then return a > -975 and "evil" or nil
  elseif target == "g" then return a < 975 and "good" or nil
  elseif target == "n" then return a > 700 and "evil" or a < -700 and "good" or nil end
end

local function check()
  local a = game.align
  if not target or not a or game.state == 8 then return end
  local w = want(a)
  if not w then again.stop(); return end
  local now = os.time()
  if now - last_gok >= COOLDOWN then
    last_gok = now
    local c = need("align_" .. w, true)
    if not c then return end
    say("[aln] alignment " .. a .. ", sending " .. c .. ".")
    rune.send_raw(c)
    again.start(COOLDOWN, check)
  else
    again.start(1, check)
  end
end

rune.gmcp.on("char.status", function() if target then check() end end, { name = "align_status" })

local NAMES = { g = "g", good = "g", e = "e", evil = "e", n = "n", neutral = "n", u = "u", unlock = "u" }
local LOCKED = { e = "evil (-875 and below)", g = "good (875 and up)", n = "neutral (-874 to 874)" }

rune.alias.exact("aln", function(args)
  local k = NAMES[trim(args or ""):lower()]
  if not k then
    say("[aln] aln <good|evil|neutral> (or g, e, n) to lock, aln u (or unlock) to unlock.")
    return
  end
  if k == "u" then
    target = nil
    again.stop()
    say("[aln] alignment unlocked.")
  else
    local keys = k == "n" and { "align_good", "align_evil" } or { k == "g" and "align_good" or "align_evil" }
    for _, key in ipairs(keys) do
      if not need(key, true) then
        warn("[aln] not locked: set " .. key .. " in data/player.lua (or /player set " .. key .. " <command>).")
        return
      end
    end
    target = k
    say("[aln] locked " .. LOCKED[k] .. ".")
  end
  A.set("aln.on", target ~= nil)
  A.publish()
  check()
end)

-- Help (lib/help.lua): /help
local help = require("lib.help")
help.add("aln", "aln <good|evil|neutral|u>", "lock your alignment in a range, using align_good / align_evil (data/player.lua) to hold it (aln u unlocks); the ALN label is green while locked")

return {}
