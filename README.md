# Aardwolf for Rune

A setup for playing [Aardwolf](https://www.aardwolf.com) in the
[Rune](https://github.com/mmcdole/rune) MUD client.

It adds a set of panes around the game's output (group, info, minimap, affects,
comms, two status rows), a room map with routing and travel, quest and campaign
helpers, fight tools (autocast, DPS and powerup meters, healing), and quieter
output where the game repeats itself. It reads the game through GMCP and the
game's own tags wherever it can, and through its text only where those can't tell.

## Setup

1. **Rune** v0.15.0 or newer.
   `init.lua` checks the version at load and reports a build that's too old.
2. **This folder** is Rune's config directory: put it at `~/.config/rune`.
   Rune runs `init.lua` from there at start and on `/reload`.
3. **Your own files** go in `private/` (make it, with `private/playerdata/`
   and `private/moduledata/map/` inside): it's
   git-ignored, so nothing in it is ever committed. `private-examples/` has a
   starting point for each:
   - `moduledata/login/credentials.txt`: your logins, one `name = password` line per character. Copy the
     example there and `chmod 600` it.
     `modules/login/init.lua` answers the name and password prompts from it. Leave
     a password empty to type it yourself; with several characters,
     `character = "<name>"` in `playerdata/modules.lua` picks who logs in. At each login it also sends your
     `login` settings from your character's file (game settings such as noweather,
     and commands such as heighten).
   - `playerdata/`: your characters' own data, read by `modules/core/player/init.lua`.
     Edit the files directly, then `/reload`.
     - `characters/<name>/`: a folder per character.
       - `character.lua`: home, bags, potions, rings, and a section per
         module for what only that module reads (`align`, `batch`, `spup`,
         `login`, its `modules`). The example
         (`characters/yourname/character.lua`) lists every key and what uses it.
       - `portals.lua`: your portals and the default one you wear.
       - `eqsets.lua`, `weapons.lua`: gear sets (or let `eqsave` write them)
         and `dt`'s weapons.
     - `classes.lua`: a section per subclass: attacks, su, heal, minimums,
       and modules loaded only as that subclass.
     - `affects.lua`: what the affects pane tracks.
     - `modules.lua`: the modules to load, for every character and per
       character and subclass. The example lists every shared module;
       take out what you don't want.
   - `moduledata/<module>/`: what a module keeps (`pnotes/pnotes.lua`, written
     by `pnote`), and `clientdata/<tool>/` the client's tools' (`act/acts.txt`,
     `alias/aliases.txt`, written by `/act` and `/alias`); fine to start
     without the files, but make each folder: `pnotes`, `inviter`, `spup` and `seek`
     don't load without theirs (nor `areas.soh` without `areas/soh/`, nor the
     map without `moduledata/map/`). A file one of them can't read stops it
     loading too, until you fix it and `/reload`.
   - `moduledata/map/`: the room map (`aard.map`) and its labels
     (`labels.lua`, written by `map edit label`). Without a map file the map
     starts empty; without labels, none.
4. **Logs and history** go in `~/.local/state/rune` (or `$XDG_STATE_HOME/rune`).
   Nothing creates folders, so make them once:
   `mkdir -p ~/.local/state/rune/userlogs`.
5. **Connect**, then `/reload` after any change to the files.

## The screen

```
┌──────────────────────────────┬──────────────────────────────────────┐
│ list                         │ comms                     (12 rows)  │
│ (the rest of the height)     ├──────────────────────────────────────┤
│                              │                                      │
├──────────────────────────────┤ main output                          │
│ info              (4 rows)   │                                      │
├────────────┬─────────────────┤                                      │
│ minimap    │ affects         │                                      │
│ 31 x 22    │                 ├──────────────────────────────────────┤
│            │                 │ status row 1: timers, DPS, PUP       │
│            │                 │ status row 2: HP MN MV ... | enemy   │
│            │                 │ input                                │
└────────────┴─────────────────┴──────────────────────────────────────┘
     left column: the rest        right column: 100 wide
```

- **list**: your campaign's mobs still to kill while you're on one (the
  current one first, then in the order `cn` takes them), else your group, two columns. `/pane list` lists and pins them.
- **info**: one thing at a time, by priority: an alert, the quest, the
  campaign, your gold, points and stats (charinfo). `/pane info` lists and pins them; `/infomsg` puts your
  own text there.
- **minimap**: the game's own map for your room; RUNNING during a run.
- **affects**: your tracked affects, recoveries, what runs out next.
- **comms**: channels and tells, out of the main output.
- **status row 1**: timers and running measures: TCK (`TCK 22|06`: the seconds to the tick, then the game's hour, from `time`), QST, POP
  (repop), 3MN (moons), DPS, PUP, 2XP/2QP, and REC while `/log` is on.
- **status row 2**: you: HP, MN, MV, alignment, level, TNL, autocast, then
  the enemy's health and name in a fight, else the target while one is
  set, else your state.

The layout is in `display/`: `screen.lua` places the containers, and
one file per container (`status.lua`, `info.lua` ...) says what it shows,
in order; the widgets are files in their modules (`widgets/`).

## Commands

`/help` lists everything, Rune's and ours; `/help <text>` searches. Each file's
header comment documents its own commands. The ones used most:

| | |
|---|---|
| `g` | home (an area script of your own can run chores there) |
| `g <area\|label\|vnum\|room>`, `ga <text>` | go anywhere (a picker if several match); in this area |
| `13s`, `3e2n` | speedwalk |
| `portal [name]` | wear a portal from the portal bag, by its area; bare: back to the default portal |
| `map`, `map info`, `map route <text>` | the game's map; where you are on ours; a route, shown and copied |
| `map edit label <word>`, `map labels` | name the room you're in; every label |
| `map exit`, `map link`, `map plan record`, `map plan import` | custom exits: by hand, by doing it, recorded, or from a CSV |
| `me <dir>` | make this exit open its door first (routes send `open <dir>;<dir>`) |
| `qx`, `qc` | go to the quest mob's area, then `qx` again to its room; home and quest complete |
| `cn`, `cp` | go to the next campaign mob's area, then `cn` again to its room; the campaign list |
| `target`, `gm <mob>`, `hunt` | the target; go to it; hunt it |
| `k`, `kk`, `aa`, `ac` | your attacks; autocast on/off |
| `h` | your heal spell; in a fight, held until it ends |
| `defer <command>`, `defer {a; b}` | in a fight, hold a command, or several, until it ends (out of one: just sent); sent again after the next one if the game refuses it (`defer -once`: not) |
| `defer queue` or `dq`, `defer pop`, `defer clear` | what's held; drop the last one; drop them all |
| `sleep`, `wake`, `stand` | with the regen ring swapped on and off |
| `su`, `spup`, `batch` | spellups (`su` in a fight: held until it ends); a spellup session; brew or scribe in batches |
| `dps`, `pup` | damage and powerup sessions |
| `eqwear`, `eqsave`, `eqcheck`, `eqsets`, `dt` | gear sets; damage-type weapons |
| `moons`, `double` | the moons; double XP/QP |

Client tools are slash commands:

| | |
|---|---|
| `/act <text> = <commands>`, `/unact` | your own triggers, kept in `private/clientdata/act/acts.txt` |
| `/alias <word> = <commands>`, `/unalias` | your own aliases, kept in `private/clientdata/alias/aliases.txt` (`{key}`: your character's value; `qa`, `qs`, `qd` and the one-liners live there) |
| `{a; b}` | several commands as one: a `;` inside braces doesn't split the line: `autoassist off; defer {c armor; autoassist on}` |
| `#N {a; b}`, `#N cmd #.mob` | the command, or all in the braces, N times; `#` is the round (1 to N) of the nearest `#N`: `look; #4 {kill #.orc; get all}; sac all` |
| `/alarm <time> <message>`, `/alarm clear` | an alarm: flashes on the info pane |
| `/infomsg [-t secs] <text>` | your own text on the info pane |
| `/copy <n> [comms]` | the last n lines of the main (or comms) pane to the clipboard |
| `/log start [comms] [raw] [file]`, `/log stop` | log to `~/.local/state/rune/userlogs/` |
| `/log minimap [on\|off]` | put each minimap in the log too (colors in a raw log) |
| `/debug [topic] [on\|off]` | debug output, by topic |
| `/profile on`, `off`, `report`, `save`, `load`, `list`, `compare`, `delete` | Rune's own: time every handler; keep runs and compare them (saved in Rune's state directory, kept across restarts) |
| `/profile startup run`, `/profile startup` | ours: time init.lua's requires on the next `/reload`, then show them |

**Keys:** Ctrl+E goes to the end of the input line (Rune's edit-in-editor moves
to Alt+E). F12 switches the mouse between wheel scrolling and selecting text.

## The files

```
init.lua           sets Rune up and loads every feature
client/            the framework's shared code: util (with the hidden
                   tagged-reply reader), help, debug, /profile, and the
                   client's tools
client/ui/         the display framework: colors, theme, the data (view), the
                   display engine (screen), the widget templates (templates/),
                   and the generic processors and formatters (process, format)
modules/           everything that does something in the game, a folder each:
                   GMCP state, tags, the map and travel, targets, quest,
                   campaign, fights, gear, hosting ... In each, init.lua is
                   the module; widgets/ (a file a widget), process.lua (its
                   data to what a widget compares) and format.lua (that
                   value to the text shown) when it shows something;
                   display.lua when it replaces a field the layout has
modules/core/      always loaded: game (GMCP state, holding things for the end
                   of a fight), player (your data), tags, where (asking where
                   a mob is), areas (the game's
                   areas, and loading their scripts), invmon (what you wear),
                   inventory (container counts); the rest load from
                   private/playerdata/modules.lua
areas/             one folder per area: its script (<zone>.lua, only while
                   you're in it), its init.lua (a module: what works
                   anywhere), its data
display/           the default screen: the containers, a file per pane, the
                   theme (colors); a file at the same path in private/display/
                   replaces it
private/           yours, git-ignored: playerdata/ (characters/<name>/: your
                   character, gear sets, weapons, portals; classes, modules,
                   affects), moduledata/ (the room map and labels, notes, your
                   logins), clientdata/ (acts, aliases), display/ (your
                   colors), School of Horror keywords, and your own modules: a
                   file at the same path as a shared one replaces it, one only
                   here is added (private/areas/ for areas of your own)
private-examples/  what each private file looks like
migrate/           moving from another client: a TinTin++ map converter
```

Files the setup writes all go in `private/`: the map, labels, gear sets, notes,
acts, aliases and School of Horror keywords (back it up yourself - it can be its
own private git repo). State kept over a `/reload` stays in memory
(Rune's session), not on disk. Logs and command history go to
`~/.local/state/rune`.

## More

- `ARCHITECTURE.md`: how the pieces fit, the layering rules, trigger costs,
  shared patterns.
- `DISPLAY.md`: how to show a new piece of data - a module that publishes it,
  a widget in the layout, a processor and formatter of your own; a worked example.
