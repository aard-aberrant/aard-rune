# Architecture

The Aardwolf setup for the [Rune](https://github.com/mmcdole/rune) MUD client.
Rune reads this directory as `~/.config/rune`.

This file is the map: how the pieces fit and the rules they follow. `README.md`
has the setup, the screen and the main commands. Each file's
header comment documents its own commands and the game messages it reads.

## Startup

`init.lua` does four things:

1. Subscribes to the GMCP packages: Char, Room, Comm, Core, Group.
2. Sets up Rune itself: key bindings (Ctrl+E, Alt+E, F12 for the mouse) and the
   jump to live output when you send a command while scrolled back.
3. Loads every feature, grouped by folder, each with `include` (`require`
   with its error caught: one that fails is reported a few seconds later,
   and the rest still load). It also checks Rune's version (v0.14.0-5 or newer).
4. Asks the game for `char`, `group`, `room` and `quest`, because `/reload`
   starts every Lua table empty and the game only sends those when they change.

`/reload` throws away the whole Lua state and runs `init.lua` again. Anything
that has to survive a reload (a running timer, the moons' phases, the map's
state) is kept in memory in `rune.session`, Rune's Go
side, through `util.keep(key, v)` / `util.kept(key)`: it survives a `/reload`,
not quitting Rune. Nothing small goes to disk (no `rune.store`).

Rune connects at the login prompts, before any GMCP. `modules/login/init.lua` answers
the name and password prompts from `private/moduledata/login/credentials.txt` (one
`name = password` line per character; `character` in modules.lua picks who), which is
never committed and is kept chmod 600 (see `private-examples/moduledata/login/credentials.txt`). Anything that needs a character in the
game, not just a connection, uses `game.on_login(fn)`. It runs at the first
`char.base` after a load or reconnect; added when you're already in, it runs
at once. Each module asks for its own GMCP
there (game: char at load, room at login; group, quest theirs); login sends
your `login` settings from your character's file, and a module that needs a game
setting asks login for it (`login.config`, moons: noweather off). init.lua
sends nothing to the game.

A command that mustn't go out mid-fight waits with `game.defer(key, fn)`
(modules/core/game): run now when not fighting, else held for the first
`char.status` that isn't (autohunt and `defer <command>` use it; `h` and `su` are made of `defer`).

A command that takes several others takes them in braces, `{a; b}`, and reads
them with `client/alias/braces.lua`: `braces.arg` to send them, `braces.inner`
to store them. A script's own `rune.send` doesn't understand braces.

## Folders and layering

```
client/            util  debug  help  profile, and the client's tools,
                   a folder each, always loaded: alerts  log  act  alias
                   copy  alarm  infomsg  history (slash commands)
client/ui/             colors  theme  view  screen  widget  pin  process  format (the generic ones)
client/ui/templates/   value  tenths  timer  countdown  text  indicator  banner  block  barchart
modules/core/   always loaded: game  player  tags  areas (the areas' data and
                lookups, and the zone loader)  invmon (what you wear)  inventory
                (counting a container's items); game/widgets/: TCK (ss|hh)  HP  MN  MV
                ALN  LVL  TNL, your state, the enemy
modules/<name>/ loaded from your list (private/playerdata/modules.lua): init.lua, +
                widgets/ (one file a widget), process.lua and format.lua for
                one that shows something, display.lua for one that replaces
                a field the layout has (align):
                group  login  spellup
                comms  charinfo  align  pnotes
                map  travel  minimap  arrows  moons  repop
                target  cpquest  doubles
                combat  autocast  queueheal  hunt  dps  pup  instinct  quiet
                eq  spup  batch  defer
areas/  one folder per area, <zone>/<zone>.lua while you're in it (blackclaw,
                geniewish, knossos, seaking); its init.lua, a module like any
                other, for what works anywhere (blackclaw, soh);
                private ones in private/areas/
display/        the default screen: screen (the containers) + status  list  comms
                info  affects  minimap, and theme (colors); private/display/ overrides
private/        yours, git-ignored (util.private): playerdata/ (characters/<name>/:
                character, eqsets, weapons, portals; classes, affects, modules -
                what loads), moduledata/<module>/
                (map/: aard.map, labels; pnotes/; login/credentials.txt),
                clientdata/<tool>/ (act/acts.txt, alias/aliases.txt), display/,
                and private areas (areas/)
private-examples/  a starting point for each private file
migrate/        moving from another client: convert_ttmap.py (a TinTin++ map
                to private/moduledata/map/aard.map)
```

Organized by module, in these kinds:

- **Libraries** (`client/`, `client/ui/`, `client/ui/process.lua`, `client/ui/format.lua`):
  game-agnostic code the rest builds on - the framework. They require nothing
  in `modules/` or `display/`. The widget templates in `client/ui/templates/` are all
  generic: nothing in them knows Aardwolf.
- **Modules** (`modules/`): anything that does something in the game or knows
  Aardwolf, even when many others require it (`game`, `tags`, `map`). A
  module requires the libraries and the modules it uses; requires never go in
  a circle. Modules publish raw facts (`client/ui/view.lua`) and know no container,
  except through their `display.lua`, which replaces a named widget ("How
  the screen is redrawn").
- **Widgets** (`modules/<module>/widgets/<name>.lua`): one widget a file,
  returned as a value (`widget.value { ... }`): its data, processor,
  formatter and fixed width, never where it goes. A module's `widgets/` is
  what it offers the display: anything may build its own widget on the
  data, but these are ready to place. A layout picks them up with `add`;
  one no layout requires is never loaded, so core has them too
  (`modules/core/game/widgets/`: HP, TCK, the enemy ...) and still runs
  no display code.
- **Processors and formatters** (`modules/<module>/process.lua`, `modules/<module>/format.lua`):
  what one module's data becomes on the screen - the value a widget compares
  (rounded to what's shown, several facts packed into one number where a row
  shows several) and the text it shows. One file per module, not per
  container, so a widget moved to another container takes its processor along.
- **The layout** (`display/`): placement only - which widget shows
  which data, with which processor and formatter, and the display's own
  settings (widths, labels, colors, a chart's buckets). `screen.lua` places the
  containers; one file per container fills it. For another MUD, the same
  widgets are configured on that MUD's modules. The layout requires no
  module: a widget whose data no loaded module provides waits, drawing
  nothing and taking no room (its `before`/`after` gap too), so a module left
  out of your list leaves no trace on screen. `/data` lists the data names
  there are (`client/ui/view.lua`), and first any a layout uses that no loaded
  module provides (`client/ui/screen.lua`'s `check`): a module not listed, or a typo.
- **Zone scripts** (`areas/`) may require anything, because they're
  loaded last and only while you're in their zone.

A module is a folder, `modules/<name>/`, with `init.lua` as the module
itself: everything a module is (its code, its display pieces, shareable data
it owns) is in its folder. `init.lua` adds `?/init.lua` to the search path,
so `require("modules.eq")` is `modules/eq/init.lua`. Every module that others
use returns its table (`local game = require("modules.core.game")`).

What loads: the core modules (`modules/core/`), always, then the
modules in `private/playerdata/modules.lua` - a list for every character,
and per character a list for any subclass and one per subclass. A module
loads what it requires itself, listed or not, and Lua's `require` runs each
file once, so the order matters only where a list says so. The client's
tools load before the lists; your `/alias` aliases after them, so a clash
keeps the config's. modules.lua's `history` sets how many lines history
keeps (0: off). No modules.lua: core only, with a LOAD alert.

## Where information comes from

In order of preference:

1. **GMCP.** Character, vitals, room, quest, group, channels and the tick. It's
   structured, needs no parsing and costs nothing per line. `modules/core/game/init.lua`'s
   handlers run first (priority 1) and keep the current values in `game`
   (`game.state`, `game.room.num`, `game.tick` …), so every later handler of the
   same message reads fresh values. Aardwolf sometimes sends numbers as
   strings, so everything goes through `tonumber`.
2. **The game's inline tags.** `{rname}`, `{affon}`, `{invmon}`, `{where}` and
   the like. Each module turns on the tag options it reads at login
   (`tags.enable(name, ...)`; invmon, a toggle, in `modules/core/invmon`), so a
   new account needs no setup. `modules/core/tags/init.lua` has the one
   trigger that looks at tag lines. Features register with
   `tags.on(name, fn)` instead of adding triggers, and `fn(rest, ctx)`
   returning `false` hides the line.
3. **Game text.** Only when neither of the above can tell: DPS, autocast hits,
   hunt replies, campaign lists, the totem, moons, login prompts. Each such
   file's header quotes the lines it matches and where they came from (a log,
   or seen live). Game messages aren't assumed: a pattern nobody has seen
   live is marked as a guess.

## Triggers and their cost

From Rune's source (`lua/matcher.go`, `lua/core/50_triggers.lua`) and
benchmarks of this config (the note is also in `client/util.lua`):

- **Every enabled trigger is matched in Go against every line; disabled ones
  cost nothing.** A trigger in a disabled group counts as disabled. A line
  with any match goes through Rune's Lua dispatch; a line with none (and no
  open span) skips Lua. Enabling or disabling a trigger only marks the list
  changed: the next line brings the matcher's on/off flags up to date in one
  Go call (and a Lua loop over that pass's triggers), once per batch of
  changes.
- **Anchored and literal patterns are cheap** (10–90 ns a line). Regexes with a
  leading `.+` or `\w+`, or alternations, cost 600–1300 ns. So: `exact`,
  `starts` or `contains` plus a check in Lua wherever a regex can't be
  anchored with a literal start.
- **No catch-all stays on.** A catch-all is `rune.trigger.starts("", ...)`
  (a string compare, not the regex `.*`), and while it's enabled every line
  goes through Lua. Disabled it costs nothing, so a reader is on only while
  it's needed:
  - **a block is a Rune span** (`opts.span = { to = ..., max = ... }`, with
    `gag = true` to hide it): one literal header trigger, and its action runs
    once with `ctx.lines`. The minimap block, the room description, finger's
    reply and slist's two blocks are spans. A gagged span whose reply was typed,
    or whose closing line never came, shows its lines again in its action;
  - `util.group()` holds a declared set of triggers and enables or disables
    them together with `set(on)` (hunt, campaign, the totem, the home-routine
    hiders, the walk's room hider, the blank-line eater);
  - `util.await(kind, pattern, fn, name, secs)` waits for one reply to
    something just sent (Rune's `once`), then goes (heal's refusal, the login
    config replies);
  - `util.block(tag)` reads a tagged data reply (`{eqdata}` ... `{/eqdata}`,
    `{invdata <id>}` ... `{/invdata}`) a row at a time, hidden, its catch-all
    on only while the reply is out, with a 10 s timeout (eq's eqdata,
    `modules/core/inventory/init.lua`'s container counts);
  - readers built inline do the same where a reply has no tags or another
    shape (spup, a maze's exits, core's `where`, the home chores).
- **Measure, don't guess:** time a change before keeping it - `/profile`
  live, or a benchmark of the trigger patterns against real /log files.
  Measured: 50 permanent triggers, ~0.9 µs a line
  (literals ~8 ns each, regexes 15-115 ns). Rune's own `/triggers` lists them.
  That is the Go matcher only; `/profile` times the Lua side, live (below).
- **Adding or removing a trigger rebuilds the matcher,** so a trigger toggled
  often (autocast's, every combat round) stays registered and is enabled and
  disabled - which costs nothing per line while off.
- **Timers are cancelled, not outlived.** `rune.timer.after` returns a handle with
  `:cancel()`. `util.slot()` is a timer that replaces its waiting one
  (`start(secs, fn)`, `stop()`), so no stale timer needs a generation check.

## Shared patterns

**Hidden queries.** Many features send a command and read its reply without
showing it: `slist`, `totem`, `where`, `exits`, `cp check`, `weather`,
`eqdata`, `invdata`. The tagged ones (`eqdata`, `invdata`) go through
`util.block`, one reply at a time per kind (a second ask while one is out is
refused with a warning). `slist`, `totem`, `where`, `cp check` and `weather`
each keep a queue of what was sent, from `util.replies(on_drop)`: each reply
takes the first, marked hidden (ours) or shown (typed by you), so a typed
command and a hidden one waiting in the game's queue can't be confused. A
disconnect clears every queue and calls each `on_drop`: a reply left due would
hide the next one you ask for. A reply's triggers are switched on only while
one is expected. `game.defer` drops what it holds at a disconnect too.
`util.eat_blanks` hides the blank lines the game sends after a hidden reply.

**No stray blank lines.** Anything that hides lines must not leave a blank or
double blank behind. `modules/core/tags/init.lua` squeezes room-block blanks, and
`util.eat_blanks` follows hidden replies. Nor may it make the main pane
jump: Rune shows half a line (a packet that ends mid-line) as a temporary
row before output triggers see it, so while anything hides lines,
`util_hide_partial` (a prompt trigger) holds that half back. A hider tells it
it's on with `util.group(true)` or `util.hider(fn)`.

**Hiding a walk's rooms.** `tags.hide_rooms(n, owner)` hides the next `n - 1`
room blocks and shows only the last, the room you arrive in. `g` and
speedwalks use it, and so does a maze area's run back. `owner` (nil for
travel, `"maze"` for a maze area) tells modules/travel/init.lua's wrong-exit handling to
leave a walk to whoever started it. A 5 s watchdog shows the held room if a
walk stalls.

**The screen.**
- **`display/screen.lua`** places every container and sets their sizes.
- **The status rows** (`display/status.lua`) are two native Rune bars, `status1`
  and `status2`, which Rune polls every 250 ms. Row 1 is timers and running measures
  (clocks, countdowns, DPS, PUP), row 2 is you (your stats, then the enemy). A row-1 segment
  with nothing running shows a gray `--`, padded to its usual width: its processor
  returns `nil`, and the widget's `missing` draws the `--`. Each segment is a widget
  file in its module (`modules/<module>/widgets/`); `status.lua` only places them, in order,
  with the gaps between them. Every field has a fixed width, so nothing moves during play
  (LVL alone goes, at level 201). DPS and PUP are nested containers: their state (live, last, none) picks the colors of the
  widgets inside. Row 2 ends in the focus spot, a priority on the row: the enemy in a fight,
  else the target while one is set, else your state.
- **The info pane** (`display/info.lua`) is a priority container: the first item with
  something to show wins - Black Claw Crag's grid, alerts, infomsg, quest, campaign, charinfo.
  Each item is a builder in its module's `widgets/`, listed by `info.lua` in order.
  `/pane info` (`client/ui/pin.lua`: `/pane` covers every priority container, by its name) lists the items and pins one.
  `alerts.alert(level, secs, title, text)` (`client/alerts/init.lua`) flashes it; an alert counts down only while it's shown
  (`info.shown`, published by the container).
- **The list pane** (`display/list.lua`) is a priority container too: the campaign's mobs
  while you're on one (`modules/cpquest/widgets/targets.lua`, a row each still to kill:
  the current one first, then in `cn`'s order), else the group; `/pane list` lists and pins them. A list can sit in a priority's item.

**The target.** `modules/target/init.lua` holds the one mob you're after: area,
keyword, name and room. Quest (`qx`) and campaign (`cn`) set it, and `k` and
`gm` use it. `target.on_change(fn)` notifies listeners such as the campaign
row.

**Messages.** `util.say` (cyan, news), `util.warn` (yellow, a problem),
`util.err` (red, an error). Every message starts with its module's tag:
`[maze]`, `[eq]`, `[areas]`.

**Help.** Every command has an entry: the module that makes it registers
it next to its code with `require("client.help").add(name, usage,
description)` (a zone script: `A.help(...)`, gone when it unloads).
`client/help.lua` wraps Rune's own `/help`, which lists Rune's commands and
then ours; `/help <text>` searches both. A slash command made with
`rune.command.add` carries its description there instead.
A slash command (`/act`, `/copy`, `/debug`, `/profile` - the client's tools, nothing
to do with the game) needs no entry: Rune's list shows its description.
A new command without a help entry is unfinished.

**Debug output.** `client/debug.lua` holds named topics: a module registers
one with `local dbg = require("client.debug").topic(name, description, status_fn)`
and writes `if dbg.on then dbg.log(msg) end` - the check first, so a debug
line costs nothing to build while its topic is off. `/debug` lists them and
switches them (`/debug <topic> [on|off]`, `/debug all off`). A topic that's
on stays on across `/reload`. Debug code goes in a topic, not a command of
its own. Topics: `gmcp` (client/debug.lua), `group`, `comms` (modules/comms/init.lua),
`recov` (modules/affects/init.lua), `rooms` (modules/map/store.lua), `roomscript`
(modules/core/areas/init.lua, travel, a private zone's chores), `minimap`, `quiet`, `pup`, `dps`,
`campaign`, `batch`, `view` (client/ui/view.lua).

**Profiling.** `/profile` is Rune's own profiler: it times
every callback Rune runs - trigger, span, GMCP, timer, hook, bar, alias,
command, bind - and costs nothing while off, with no code in any module. To check a change: `/profile on`,
a set activity, `/profile save before`; make the change, `/reload`;
`/profile on`, the same activity, `/profile save after`; `/profile compare
before after`. Compare shows each handler's mean before and after, in µs
and %, the largest change first (the top 30; `compare <a> [b] all` for
every one), plus Lua ms a second and any change in registered triggers.
It flags nothing: read the µs - a handler going from 1 to 3 µs is noise
(live, small handlers vary up to ~10 µs run to run), and even +5 µs on every
line is ~0.25 ms a second at 50 lines/s. Saved runs live in `rune.session`:
they survive a `/reload`, not quitting Rune. `client/profile.lua` adds the one thing Rune's profiler can't
see: `/profile startup run` reloads and times each require in init.lua
(wall clock, `rune.time`), and `/profile startup` shows the result.

**Aliases.** Rune keys aliases by name, so adding one replaces any other of
that name. An alias's return value is run as a command, so a handler never
does `return rune.send_raw(...)` (see Conventions). One-line aliases are
yours: `/alias` lines in `private/clientdata/alias/aliases.txt` (`{key}` filled from your
character's data, `{heal.item}` for a table's field), loaded after the
modules so a clash keeps the config's. Everything else sits with its
feature (su in `modules/spellup`, portal in travel, sleep in eq).

## How the screen is redrawn

The display engine is `client/ui/screen.lua`; its header documents every call.
`DISPLAY.md` walks through adding a data source and showing it. In short:

**Containers and widgets.** `screen:container { name, x, y, w, h, border,
title }` is a rectangle that becomes a Rune pane (a one-row one, a bar).
Widgets go in it: `c:widget { source, process, format, every, w, x, y }`,
and the widget templates in `client/ui/templates/` built on it (`c:value`, `c:tenths`,
`c:barchart` ...). A widget can also be a value, `widget.value { ... }`
(`client/ui/widget.lua`), kept in a module's `widgets/` file and placed by a
layout: `c:add(def, { before, after, name })` (its gaps, shown with the
widget), `c:right(def)`, `c:fill(n, char)` (a gap that always shows),
`c:newline()`. A widget draws its own label. Beside them: `c:list` (a row per record, each compared on
its own), `c:append` (a stream, each event added), `c:priority` (items, the
first with something wins; on a status row, its widgets) and `c:container` (nested: one entry in its
parent's line, whose state picks its children's colors).

**Names and replacements.** A widget, priority item or container can have
a `name`; its full name is the names of the containers it's in, then its
own, joined by dots (`status2.aln`, `info.quest`). A module's `display.lua`
finds a container by name (`screen.containers.status2`, an error if the
layout has none) and puts its own widget in place of a named one
(`status2:replace("aln", fn)`: `fn` builds one widget; the layout's is
deleted and the new one takes its place and label, its width its own or
the old one's). One replacement a name; one on a name the container
doesn't have does nothing and `/data` lists it. It runs once, at load:
nothing per pass, per data change or per redraw.

**A widget.** `source` (data names) -> `process(v..., now)`, which returns
one value -> compared with `~=` to the last; only a change marks the widget
dirty. `format(value)` makes the text, and runs only for a dirty widget.
A processor rounds to what's shown, so a change you couldn't see does
nothing: gold 2,500,000 -> 2,500,001 is "2.5M" either way (`P.round`), HP
69,960 -> 69,990 of 88,000 is 79.5% either way (`c:tenths`). Where a row
shows several things, the processor packs them into one number (the
affects rows, a group member), so the comparison is still one `~=`. The
stored data is always exact - `view.get` and subscribers see 2,500,001.

**Passes.** A module's `set` runs the processors of the widgets on that
name; a changed one is dirty and asks for a pass. Rune runs the pass once
at the end of the event (a packet, a key, a timer), however many values
changed: dirty widgets are formatted, their lines rebuilt, each changed
container written once. A widget dirty already isn't processed again on
more changes in the same event - it's processed once more at the pass.
Nothing dirty: the pass does nothing.

**Timed widgets.** `every = n` processes a widget at most every n seconds,
on the bar poll - never a Rune timer of its own. A timed processor may
return a second value, the seconds until its value can change (`math.huge`:
only its data changes it); the widget isn't looked at again until then.

**Adding to it.** A widget template is a file in `client/ui/templates/` that
registers itself (`screen.add_widget(name, fn)` -> `c:name {...}`); a file
that uses one requires it. A processor or formatter is a plain function:
generic ones in `client/ui/process.lua` / `client/ui/format.lua`, one module's in
`modules/<module>/process.lua` / `modules/<module>/format.lua`. Nothing game-specific goes in
a widget; settings for how it shows (a chart's buckets, a list's order and
length) go in its constructor, in the layout file.

## Per-character modules

A module that only one character, or one subclass, uses goes in that
character's section of `private/playerdata/modules.lua` (Shaman: `shaman =
{ "moons" }`). The loader is the last section of `init.lua`: the character
and subclass come in GMCP `char.base` and are kept in `rune.session`, so a
`/reload` loads the modules at once. At the first login Rune has already
dropped the config folder from `package.path`, so `init.lua` keeps the path
it built (`PATH`) and puts it back for those requires. Another character or
subclass later (a remort, a relog) reloads, because Lua can't take a
module's triggers and slots back out. Parts of a shared module that depend on the subclass (the
totem, `only` affects) check `game.subclass` themselves.

## Zone scripts

`modules/core/areas/init.lua` watches GMCP `room.info`. On entering a zone with a file
`areas/<zone>/<zone>.lua`, it loads that file. On leaving, it removes everything the
script added. A script costs nothing anywhere else, and its triggers can't
take a line from anything else there.

A script is a chunk called with one argument, `A`, which mirrors `rune.*` but
records every handle:

- `A.trigger.regex/exact/starts/contains`
- `A.alias.exact/regex`: refuses a name that exists outside the area, because
  removing it later would delete the outside one
- `A.timer.after/every`, `A.gmcp.on`, `A.hooks.on`
- `A.on_unload(fn)`, `A.keep()` (stay until the next zone change), `A.zone`

A script can require any module, loaded or not: the loader puts the config's
folders back on `package.path` while a script loads (Rune takes them off once
`init.lua` has run). A module it's the first to require stays loaded after you
leave, and its `game.on_login` functions run at once.

The loader loads a script from inside the zone's first `room.info`, so the
script's own `room.info` handlers miss that one. A script that needs the
current room reads `game.room` when it loads.

A command that has to work from outside its area (`bcc find`) can't be in
the zone script: it goes in the area's `init.lua`, a module like any other,
listed in modules.lua (`areas.blackclaw`) - beside the fight in
`blackclaw/blackclaw.lua`.
Something that must run just after you leave (the bcc run count) can stay
in the script: a `util.await` set in its `on_unload` outlives it.

An area module can tell others about its mobs without them naming it: its
init.lua registers a lookup, `areas.add_mob_room(fn)` (a mob's room, the info
pane's `(MAZE n)`) or `areas.add_mob_keyword(fn)` (the keyword to
target it by; soh), and quest, campaign and target ask `areas.mob_room` /
`areas.mob_keyword`. None registered, no answer. The loader runs only
`<zone>/<zone>.lua`, from `private/areas/` first, then
`areas/`. A private area's name appears only in your own
modules.lua.

**Private overrides.** `private/` mirrors the tree: `init.lua` puts
`private/?.lua` first in `package.path`, so a file at the same path under
`private/` replaces the shared one, and a file only there is added (a
private module: `private/modules/<name>/init.lua`), for every require while
`init.lua` runs (Rune extends the path only then). Zone
scripts load later and are found by the loader, which looks there too. Your
own zones live only in `private/areas/`.

## Data and the map

- **Shared or private.** Shared files hold what anyone could use: the
  default display (`display/`: layout and theme) and game data, which sits
  with its module (the areas list in `modules/core/areas/data.lua`, a zone's
  own data in `areas/<zone>/`). Anything about you - your characters, items, home,
  portals, notes, labels, the map with its notes, your login - goes in
  `private/` (`util.private`), which git ignores; `private-examples/` shows
  each file's shape. Nothing makes `private/`: a missing file reads as empty,
  a first use.
- Data files (shared and in `private/`) are plain Lua tables. A file a module
  owns and rewrites (pnotes, inviter's lists, spup's blacklist, soh's keywords, seek) is loaded
  with `util.own_data`, before the module registers anything. If the file
  is broken (or its folder is missing) that raises an error, so the module
  doesn't load and can't write over what the file holds; `init.lua` reports it
  (a red line, a LOAD alert, `load-errors.log`), and the module's commands
  repeat the error instead of going to the game. The map does the same, and so
  everything that requires it. Broken room labels turn off only the labels. In
  `playerdata/`, `player.broken(file)` says a file is broken: affects then
  don't load, and the `eqsets` commands refuse. `/alias` and `/act` keep a line
  they can't read in the file. `util.load_data` is for a shared file nothing
  rewrites. Some are hand-edited settings (playerdata's affects,
  portals, weapons), some are rewritten by commands (`eqsave` writes `eqsets.lua`,
  `map edit label` writes `labels.lua`). Every file this config writes
  (those, the map, history) goes through `util.write_file`: a
  .tmp file renamed into place. The function you pass it checks its own
  `fh:write`s and returns true, or nil and the error. If any fails (a full disk)
  the old file is kept and the error says why; the map stays marked changed and tries again
  at its next 60 s check.
- Logs aren't config: they go in `util.state_dir`, which is `$XDG_STATE_HOME/rune`
  or `~/.local/state/rune`. `util.append_log` adds a line to `dps.log` or `pup.log`,
  one per finished session, and `util.log_tail` reads the last few back.
  Rune's `/log` files go in `userlogs/` there, with `userlogs/` as the root of
  any path given (`client/log/init.lua` wraps `rune.log.start`). No folder is
  made; a missing one is an error. Rune's `/log` leaves out `rune.echo`; ours
  puts it in (`client/copy/init.lua` wraps `rune.echo`), so our messages and debug
  topics' lines are in a log, except a comms-only one.
- `private/playerdata/` holds your player data, and only that: things
  private but not tied to a player (labels, pnotes, soh keywords, the map)
  stay elsewhere in `private/`. `characters/<name>/` is one character:
  `character.lua` (home, bags, consumables, worn items, and a section per
  module for what only that module reads: `align = { ... }`) and its
  gear's files (`eqsets`, `weapons`, `portals`: item ids are one
  character's). `classes.lua` has a section per subclass (the attacks for
  `k`, `kk`, `aa`, `su`, `heal` ...), optionally in level brackets
  (`[101] = { ... }`, merged per level by `player.class()`); it, `modules.lua` and `affects.lua`
  are player-wide. Chosen by GMCP `char.base` name and subclass. A value
  several modules read is a plain key; one only a module reads goes in
  that module's section. `modules/core/player/init.lua` is the one place
  that reads them: `player.get(key)`, `player.class()`,
  `player.data(file)`, `player.mine(file)`. Each module reads what it needs there, at the time it
  uses it, and warns when a key it needs is missing; no module gets player
  data through another. `private-examples/playerdata/` (`characters/yourname/character.lua`,
  `classes.lua`) lists every key and what uses it. Aliases name a key in braces (`{light}`).
  Not the password: that's `private/moduledata/login/credentials.txt`.
- `private/moduledata/map/aard.map` is the room map: TAB-separated `R` (room) and `X` (exit)
  lines, about 34,800 rooms. The map module (`modules/map/`) is in parts:
  `store.lua` keeps the map current from GMCP as you walk and publishes the
  room's note (`map.note`); `labels.lua` keeps the room labels
  (`private/moduledata/map/labels.lua`); `edit.lua` (`map info`, `map edit`,
  `map exit`, `map link`, `me`) and `plan.lua` (`map plan record`) change
  it, adding the custom exits GMCP can't show. `init.lua` loads them and
  owns the `map` command: each part registers its word (`M.sub`), travel
  adds `route`, and minimap sets what a bare `map` does (`M.otherwise`).
  The areas are core's (`modules/core/areas/data.lua`). The map requires
  nothing of the modules that use it. Its exits also exist as flat lists out of
  and into each room (`M.links()`), for the route search: made when the
  map loads, added to as GMCP adds exits, made again at the first
  search after `M.exits_changed()`, which anything that changes or removes an exit calls. `T.nearest` searches
  from both ends, for a destination that can be named; `T.search` goes outward, for an
  area or many destinations at once. `modules/travel/init.lua` does route
  search, walks and the travel commands on top of it; `modules/minimap/`
  shows the game's own map in its pane.

## Conventions

- **A header comment in every file:** what it does, its commands, and the
  game lines or GMCP messages it reads (with their source: a log, or seen
  live; a guess is marked as one).
- **Comments describe the code as it is,** not its history: no dates, no
  "who asked", no "used to" or "before". Git has the history.
- **Efficiency first,** then simplicity. When dropping a minor feature would
  make the code noticeably simpler, that's raised as an option, not done
  silently.
- **GMCP over text,** as above.
- **Rune's native features first.** Where Rune has a feature for a job, use it
  rather than building one in Lua. For example: bars (`rune.ui.bar`) for the
  status rows, spans and groups for hiding output, `rune.session` for state, `rune.history` for command history. Rune's version is usually
  cheaper (Go, not Lua), steadier (its bars redraw on a fixed 250 ms clock,
  where `rune.timer.every` slips), and less code. Build your own only where
  Rune has nothing, or its version can't do the job; then say why in the
  file's header.
- **A call that returns nothing is never used as a return value:**
  `if bad then warn(x); return end`, not `return warn(x)`. `return f(...)`
  only where f gives a value the caller uses - a string, `false` to hide a
  line (`return util.hide(ctx)`), or a wrapper passing on what it wraps.
  (An alias's return value is run as a command, so a returned value there
  is never an accident.)
- **Syntax-check with `luac -p`** on the Mac. It's Lua 5.5, stricter than Rune's
  engine (LuaJIT, Lua 5.1): you can't assign to a loop variable, for example.
  Then scan for undeclared globals (`luac -l` and look for `_ENV` gets and
  sets): a global is a bug, and a module that fails to load is left out
  (`init.lua`'s `include` reports it a few seconds later: a red line, a LOAD
  alert, `load-errors.log`).
  Offline tests use a mock `rune` table, outside this directory.
- **Secrets and personal data stay out:** everything personal is in `private/`,
  which is git-ignored; `private/moduledata/login/credentials.txt` is never read by tools.
