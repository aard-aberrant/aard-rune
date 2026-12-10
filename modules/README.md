# modules/

Everything that does something in the game or knows Aardwolf, one folder
per module.

- `<name>/init.lua` is the module: `require("modules.<name>")`.
- `<name>/process.lua` and `<name>/format.lua`, when it shows something:
  what its data becomes on screen.
- `core/` (`game`, `player`, `tags`, `areas`, `invmon`, `inventory`) is
  always loaded: GMCP state, your player data, the game's tag lines, the
  zone loader, worn gear, container counts. Other modules build on it.
- Every other folder is a feature you choose: list it in
  `private/playerdata/modules.lua` (the example there lists them all with
  a line each). A module loads what it requires itself, listed or not.

A module reads your settings through `modules/core/player`: plain keys in
`private/playerdata/characters/<name>/character.lua`, its own section there for
what only it reads, and `classes.lua` for what varies by subclass. What a
module keeps (the map, pnotes) goes in `private/moduledata/<module>/`.
