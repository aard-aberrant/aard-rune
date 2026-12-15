-- The modules to load (init.lua). Copy to private/playerdata/modules.lua and
-- take out what you don't want. Core (game, player, tags, areas, invmon,
-- inventory)
-- and the client's tools (/log, /act, /alias, /copy, /alarm, /infomsg,
-- alerts, history) always load; these are the rest. A name is a folder under modules/ (a private
-- one under private/modules/). Loaded in this order; a module loads what it
-- requires itself, listed or not. /reload after an edit.
return {
  character = "yourname",   -- who logs in: its line in moduledata/login/credentials.txt
  history = 10000,   -- command history lines kept across restarts (0: off)
  -- every character
  modules = {
    "login",      -- answers the login prompts from private/moduledata/login/credentials.txt
    "spellup",    -- su: your spellups, autoassist left as it was
    "group",      -- your group (the list pane)
    "charinfo",   -- gold, points and stats (the info pane)
    "comms",      -- channels and tells (the comms pane)
    "affects",    -- your affects (the affects pane)
    "minimap",    -- the game's map (the minimap pane), map commands
    "eq",         -- eqwear, eqsave, eqcheck, dt, the regen ring, sleep / wake
    "map",        -- the room map, kept current as you walk; labels, map edit, map plan
    "travel",     -- routes, g, ga, portal
    "arrows",     -- walk mode: the arrow keys move (WLK)
    "repop",      -- the POP light
    "target",     -- target / t
    "cpquest",    -- quests (qx, qc, QST) and campaigns (cn)
    "combat",     -- k, kk, aa
    "autocast",   -- ac
    "queueheal",  -- h
    "hunt",       -- autohunt, hqq
    "dps",        -- the DPS meter
    "pup",        -- powerup pace
    "doubles",    -- 2XP / 2QP lights
    "instinct",   -- inst
    "align",      -- aln
    "quiet",      -- a fight's xp and gold on one line
    "spup",       -- hosting spellups
    "pnotes",     -- notes on players
    "batch",      -- batch brew / scribe
    "defer",      -- defer: commands held for the fight's end
    "grep",       -- grep: only the output lines that match
    "inviter",    -- inviter: group invites by tell, group commands by gtell (while you lead)
    "areas.blackclaw",   -- bcc find (the fight helper loads in the crag)
    "areas.soh",         -- soh mob keywords
  },
  -- one character's own: modules = { ... } in playerdata/characters/<name>/character.lua;
  -- one subclass's: in its section of playerdata/classes.lua
  -- (shaman = { modules = { "moons" } })
}
