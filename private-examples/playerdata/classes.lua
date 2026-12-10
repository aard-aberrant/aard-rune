-- A starting point for private/playerdata/classes.lua: a section per
-- subclass you play (as GMCP char.base spells it, lowercased); the one
-- playing now is used. modules/core/player/init.lua reads it; /reload after
-- an edit. The spells here are placeholders: put in your own.
-- What changes with level: level brackets in a section - attacks, heal,
-- the minimums:
--   [1] = { pattack = "c 'early spell'", heal = "cure light" },
--   [101] = { pattack = "c 'later spell'", heal = "regeneration" },
-- each used from that level (GMCP's) up; a key a bracket doesn't set comes
-- from the one below it, and keys outside the brackets apply at every
-- level. A section without brackets is used as written. modules in a
-- bracket load at the next login or /reload, not at the level-up.
return {
  priest = {
    -- k: the command, and its word after "Your " in its damage line (ac
    -- waits for it). Or the command alone
    pattack = { "c 'first spell'", hit = "first" },
    sattack = { "c 'second spell'", hit = "second" },   -- kk, the same shape
    -- aa, ac aoe: the command, and its cooldown as playerdata/affects.lua
    -- names it (ac aoe waits for it). Or the command alone
    paoe = { "c 'area spell'", cooldown = "area" },

    -- optional
    k_fight = "c 'first spell'",         -- what a bare k sends in a fight (default: pattack, no target)
    heal = "incomplete healing",          -- h (default: incomplete healing)
    su = "spellup luck %0;spellup %0",    -- su: this subclass's own, in place of your character's
    hr_min = 1600,                        -- the info pane shows HR red below this
    dr_min = 2000,                        -- the same for DR
    stat_min = 600,                       -- the same for each stat
    stat_ignore = { "int" },              -- the stats stat_min skips
    aoe_min_hp = 1500,                    -- ac aoe opens with paoe only with this much hp
    -- modules = { "moons" },             -- loaded only as this subclass (init.lua)
  },
}
