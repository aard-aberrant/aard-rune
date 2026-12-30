-- Attacks
--   k <mob>   your primary attack (pattack) on <mob>
--   k         in a fight: k_fight, or pattack with no target (the game aims
--             it at your current enemy). Out of one: pattack on the target
--             (modules/target/init.lua), by its keyword - none found yet: a guess
--             from its name, as the target's check tries first. No target: a message
--   kk [mob]  your secondary attack (sattack)
--   aa        your area attack (paoe)
-- The commands are in private/playerdata/classes.lua, the section for the
-- subclass playing now (modules/core/player/init.lua; the example
-- file says what each key is) - looked up again whenever the subclass changes. None for your subclass:
-- these say so and send nothing.

local util = require("client.util")
local theme = require("client.ui.theme")
local game = require("modules.core.game")       -- the subclass (its attacks), fighting or not
local target = require("modules.target")   -- a bare k attacks it
local player = require("modules.core.player")   -- your attacks, per subclass

local say, warn, trim = util.say, util.warn, util.trim

local combat = {}
-- Set by modules/autocast/init.lua: called with the mob ("" for a bare one) and
-- which attack ("pri" for k, "sec" for kk) before it's sent; true means
-- don't send
combat.k_hook = nil

local subclass    -- the subclass playing

-- A new subclass or character (modules/core/game/init.lua has stored char.base
-- already): its section of classes.lua
local for_who
rune.gmcp.on("char.base", function()
  if not game.subclass then return end
  local who = tostring(player.name()) .. "/" .. game.subclass
  if who == for_who then return end
  for_who, subclass = who, game.subclass
  if not player.class(subclass) then warn("[combat] no " .. subclass:lower() .. " section for " .. tostring(player.name()) .. " in private/playerdata/classes.lua - k, kk and aa need it.") end
end, { name = "combat_base" })

-- This subclass's command `key` (at your level: player.class keeps it
-- per level), or nil after a message
local function attack(key)
  local C = subclass and player.class(subclass)
  if not C then
    warn("[combat] your subclass's attacks aren't loaded" .. (subclass and (" (" .. subclass .. ")") or " yet") .. ".")
    return nil
  end
  local v = C[key]
  local cmd = type(v) == "table" and v[1] or v
  if type(cmd) ~= "string" then warn("[combat] no " .. key .. " for " .. subclass .. " in private/playerdata/classes.lua."); return nil end
  return cmd, type(v) == "table" and v or nil
end

-- (Aliases: send, then return nothing - a returned value is run as a command)
rune.alias.exact("k", function(args)
  local mob = trim(args)
  local pattack = attack("pattack")
  if not pattack then return end
  if combat.k_hook and combat.k_hook(mob, "pri") then return end
  if mob ~= "" then
    target.attacked(mob)
    rune.send_raw(pattack .. " " .. mob)
  elseif game.state == 8 then   -- fighting
    rune.send_raw(player.class(subclass).k_fight or pattack)
  else
    local t = target.get()
    -- No keyword yet (the target's check is still asking where): the
    -- check's own first guess from the name - "a shifty exhibit employee"
    -- -> "shifty exhibit employee" (seen: k typed on arrival,
    -- before where answered). A wrong guess is refused by the game
    local kw, guessed = t and t.kw, false
    if t and not kw and t.name then
      kw = util.mob_keywords(t.name)[1]
      if kw == "" then kw = nil end
      guessed = kw ~= nil
    end
    if kw then
      say("[combat] k: " .. (t.name or kw) .. (guessed and (" (keyword guessed: " .. kw .. ")") or ""))
      -- A numbered keyword (5.traveller, from hqq or target) counts the
      -- area's mobs for where, but an attack seemed to count only the room's
      -- ("They aren't here." with two in the room): attack by
      -- the keyword alone - the first one here
      target.attacked(kw)
      rune.send_raw(pattack .. " " .. (kw:gsub("^%d+%.", "")))
    elseif t then
      warn("[combat] k: no keyword for " .. t.name .. " - k <mob>.")
    else
      rune.echo(theme.quiet("k: no target"))   -- quiet gray; help k has the rest
    end
  end
end)

rune.alias.exact("kk", function(args)
  local cmd = attack("sattack")
  if not cmd then return end
  local mob = trim(args)
  if combat.k_hook and combat.k_hook(mob, "sec") then return end
  if mob ~= "" then target.attacked(mob) end
  rune.send_raw(mob ~= "" and (cmd .. " " .. mob) or cmd)
end)

rune.alias.exact("aa", function()
  local cmd = attack("paoe")
  if not cmd then return end
  rune.send_raw(cmd)
end)

-- The primary attack (pattack's command), or nil after a message, and its
-- hit word (pattack's hit, or nil) - for modules/autocast/init.lua
function combat.pattack()
  local c, pair = attack("pattack")
  return c, pair and pair.hit
end

-- The secondary attack (sattack's command), or nil after a message, and its
-- hit word - for ac2
function combat.sattack()
  local c, pair = attack("sattack")
  return c, pair and pair.hit
end

-- The area attack and its cooldown's name (paoe's command and cooldown), for ac aoe
-- (modules/autocast/init.lua); quiet - nil when there's none, no warning
function combat.paoe()
  local C = subclass and player.class(subclass)
  if not C then return nil end
  local v = C.paoe
  if type(v) == "table" then return v[1], v.cooldown end
  return v, nil
end

-- Help (client/help.lua): /help
local help = require("client.help")
help.add("k", "k [mob]", "your primary attack: on <mob>; bare in a fight: your enemy; bare out of one: the target, by its keyword (set one with target <kw>, gm <mob> or qx)")
help.add("kk", "kk [mob]", "your secondary attack")
help.add("aa", "aa", "your area attack")

return combat
