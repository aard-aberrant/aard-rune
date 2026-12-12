# modules/

Everything that does something in the game or knows Aardwolf, one folder
per module.

- `<name>/init.lua` is the module: `require("modules.<name>")`.
- `<name>/widgets/<widget>.lua`: what the module offers the display, one
  widget a file. Its data is public, so anything can build its own widget
  on it; these are ready made - label, width, colors - for a layout
  (`display/`) to place. A widget file no layout requires is never
  loaded.
- `<name>/process.lua` and `<name>/format.lua`: what its data becomes on
  screen, used by its widgets.
- `<name>/display.lua`, when the module changes a field the layout has:
  its own widget in place of the named one (DISPLAY.md, section 5).
- `core/` (`game`, `player`, `tags`, `areas`, `invmon`, `inventory`) is
  always loaded: GMCP state, your player data, the game's tag lines, the
  zone loader, worn gear, container counts. Other modules build on it.
  `core/game/widgets/` shows its data (TCK, HP, MN, MV, ALN, LVL, TNL,
  your state, the enemy); core itself runs no display code.
- Every other folder is a feature you choose: list it in
  `private/playerdata/modules.lua` (the example there lists them all with
  a line each). A module loads what it requires itself, listed or not.

A module reads your settings through `modules/core/player`: plain keys in
`private/playerdata/characters/<name>/character.lua`, its own section there for
what only it reads, and `classes.lua` for what varies by subclass. What a
module keeps (the map, pnotes) goes in `private/moduledata/<module>/`.
