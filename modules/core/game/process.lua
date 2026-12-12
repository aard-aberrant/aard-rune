-- Game processors (require("modules.core.game.process")): what the game's
-- data becomes for its widgets (widgets/).
local rpad = require("client.ui.screen").rpad
local num = require("client.ui.format").num

local P = {}

-- The enemy while fighting: a letter, then its health and name - g under
-- 20% (nearly dead), d over; nil out of a fight (source: fighting,
-- enemy_hp, enemy)
function P.enemy(f, ehp, en)
  if f and ehp and en then return (ehp < 20 and "g" or "d") .. rpad(num(ehp), 3) .. " " .. en end
end

-- Your state, "?" until known
function P.state(s) return s or "?" end

return P
