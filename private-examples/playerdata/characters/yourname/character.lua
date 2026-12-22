-- A starting point for one character: copy this folder to
-- private/playerdata/characters/<name>/, named as the game spells your
-- character, lowercased, and put in your own things. Per subclass:
-- classes.lua. modules/core/player/init.lua reads it; /reload after an
-- edit. Every key is listed here with what uses it. A key left out turns
-- off what needs it: that command warns when you use it.
-- The password stays in private/moduledata/login/credentials.txt.
-- {key} in an alias is its value; {heal.item} a field of a section.
-- A value several modules read is a plain key; one only a module reads
-- goes in that module's section (align = { ... }).
return {
  -- home (required: a loud warning at login without it): g, qc, and routes
  -- use it as a jump from anywhere that allows it. cmd: how you get there,
  -- "home" with a manor, else "recall"; vnum: the room it lands in (the
  -- minimap's header shows it there)
  home = { cmd = "recall", vnum = 12345 },

  -- containers
  eqbag     = "eqbag",          -- eqwear, dt, sleep: gear comes from it and goes back
  portalbag = "portalbag",      -- routes and portal take portals from it
  medkit    = "medkit",         -- qa qs qd, batch: consumables in it
  medkit_id = "1234567890",     -- ident medkit's Id (invdata needs the id)

  -- qa qs qd (/alias lines in aliases.txt, {heal.item} ...): get <item>
  -- <medkit>, then <act> <item>
  heal  = { act = "quaff", item = "heal" },      -- qa
  mana  = { act = "quaff", item = "lotus" },     -- qs
  moves = { act = "quaff", item = "refresh" },   -- qd

  -- su (modules/spellup): your spellups. %0 is what you type after su;
  -- a subclass's own su in classes.lua replaces it
  su = "spellup luck %0;spellup int %0;spellup %0",

  light      = "torch",         -- tend: uncurse, then wear it
  regen_ring = "regen",         -- sleep: worn for regeneration

  -- the modules' own sections
  -- login (modules/login): at each login, game settings by GMCP
  -- ("config <key> <value>", a module may ask for its own: moons turns
  -- noweather off), then commands - at a real login only, not after a
  -- /reload or in a fight
  login = {
    config = { noweather = "on" },
    send   = { "heighten" },
  },
  -- aln good / evil / neutral: the command that shifts your alignment
  align = { good = "gok good", evil = "gok evil" },
  -- batch brew / scribe <short>: short name -> spell
  batch = {
    brew   = { inco = "incomplete healing" },
    scribe = { inco = "incomplete healing" },
  },
  -- inviter: all optional. phrase: the tell that asks for an invite;
  -- prefix: starts each message sent for you; levels: all, trusted or
  -- leader per command (defaults: invite/cancel all, flag/leader/rename
  -- trusted, kick leader). The trusted list and blacklist are kept by
  -- inviter trusted|blacklist add|remove <name>, in
  -- private/moduledata/inviter/lists.lua
  inviter = {
    phrase = "invite",
    prefix = "[Inviter] ",
    levels = { kick = "trusted" },
  },
  -- spup: the room sessions are held in, and how the gossips name it (the
  -- game's color codes; $C goes back to the reader's own gossip color, and
  -- comes after it either way)
  spup = { room = 12345, where = "the @r-=Clan=-$C clan hall (n u from recall)" },

  -- modules loaded for this character only (init.lua), after modules.lua's
  -- modules = { },
}
