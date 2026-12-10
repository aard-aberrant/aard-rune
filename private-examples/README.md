# private-examples/

A starting point for `private/`, with the same layout. Copy what you need
into `private/` and put in your own values; nothing here is read by the
config itself.

- `playerdata/`: `characters/yourname/` (one character: `character.lua`
  with every key and what uses it, and its gear's `eqsets.lua`,
  `weapons.lua`, `portals.lua`), `classes.lua` (per subclass),
  `modules.lua` (which modules load, who logs in), `affects.lua`.
- `moduledata/<module>/`: what a module keeps, for example
  `login/credentials.txt` (one `name = password` line per character; keep
  it `chmod 600`), `pnotes/`, `map/`.
- `clientdata/<tool>/`: `act/acts.txt`, `alias/aliases.txt`.
- `areas/soh/keywords.lua`: School of Horror mob keywords.
- `display/theme.lua`: your own colors, in place of `display/theme.lua`.
