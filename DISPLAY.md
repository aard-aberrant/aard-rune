# Showing new data on the screen

How to get a new piece of information from the game onto the screen. There
are three parts, each in its own place:

- a **module** (`modules/`) finds the fact and *publishes* it under a name;
- a **widget**, a file in the module's `widgets/` folder, says how that
  name looks: its data, its label, its width, its colors. It never says
  where it goes. A module's `widgets/` is what it offers the display:
  anything may build its own widget on the data, but these are ready to
  place;
- the **layout** (`display/`) places widgets in containers, in order, with
  the gaps between them.

The module never says how the fact looks, and the widget templates
(`client/ui/templates/`) know nothing about the game. Between the data and
the text sit an optional **processor** (the data → the value the widget
compares) and **formatter** (that value → the text shown).

The worked example below counts the rooms you've entered this session and
shows the count on status row 2 as `STP 12`. It uses `room.num`, which
`modules/core/game/init.lua` already publishes from GMCP `room.info`. The code was run
in a bench harness with Rune stubbed, but it isn't part of the config.

## 1. Publish the data (a module)

Create `modules/steps/init.lua` (a folder per module):

```lua
-- Steps (require("modules.steps")): how many rooms you've entered since
-- login or /reload - a new room number from GMCP room.info.
local view = require("client.ui.view")
require("modules.core.game")   -- publishes room.num

local S = view.provides("steps", "rooms entered this session", {
  ["steps.n"] = { "number", "rooms entered since login or /reload" },
})

local n = 0
S.set("steps.n", n)
view.subscribe("room.num", function(_, num)
  if num == nil or num == -1 then return end   -- -1: a maze room, no number
  n = n + 1
  S.set("steps.n", n)
  S.publish()
end)

return {}
```

- `view.provides(module, description, { name = { shape, description } })`
  declares what the module publishes. Shapes: `"number"`, `"percent"`,
  `"seconds"`, `"timestamp"` (an `os.time`), `"text"`, `"block"` (colored
  text, several lines), `"boolean"`, `"ratio"` (`{ cur, max }`, like `hp`),
  `"list"`, `"record"` and `"stream"` (events, such as chat lines) - in
  `client/ui/view.lua`.
- `S.set(name, value)` is the only way to change it. Setting the same value
  again is no change and costs almost nothing.
- `S.publish()` once at the end of each update. That's when the widgets on
  the data look at it, so several `set`s in one update cost one look.
- Publish the **raw fact**: the count, not "STP 12", not a color. How it
  looks belongs to the layout.
- To get data from the game, a module listens to GMCP (`rune.gmcp.on`), to
  lines (`rune.trigger.*`) or to another module's data (`view.subscribe`,
  as here). ARCHITECTURE.md's "Where information comes from" and "Triggers
  and their cost" cover which to use.

## 2. Show it (a widget and the layout)

Add `"steps"` to the list in `private/playerdata/modules.lua`. The widget,
`modules/steps/widgets/stp.lua`:

```lua
-- STP (require("modules.steps.widgets.stp")): "STP 12", rooms entered
-- this session in 5 columns
local widget = require("client.ui.widget")
require("client.ui.templates.value")
local F = require("client.ui.format")

return widget.value { source = "steps.n", label = "STP ", w = 5, show = F.commas }
```

Then in `display/status.lua`, in the row 2 part, where it should go:

```lua
row2:add(require("modules.steps.widgets.stp"), { before = " " })
```

`/reload`, walk a few rooms: `STP 3`; after 1203 rooms, `STP 1,203`.

- `widget.value { ... }` is a widget as a value (`client/ui/widget.lua`):
  any template below, by name, with the options it takes. The file
  requires the template it uses.
- The widget draws its own label, so it can style it (HP's turns yellow
  when low).
- `c:add(widget, { before, after, name })` places it after what the
  container has. `before` and `after` are its gaps, drawn only while the
  widget shows something, so a widget that shows nothing leaves no gap.
  In a pane, `before = "\n"` is a blank line above a section that shows
  only with it (the affects pane's sections).
- `c:fill(n, char)` is a gap that always shows, n characters (default 1,
  a space);
  `c:right(widget)` places one on a bar's right side; `c:newline()` starts
  a new line in a pane.
- `source` is the data name. A list of names gives the processor all of
  them: `source = { "quest.on", "quest.ends" }`. `/data` lists every name
  the modules publish, with its shape and description; `/data <word>`
  narrows it (`/data quest`), and an exact name shows its value now.
- A widget whose data no loaded module provides draws nothing and takes no
  room, its gaps with it: a module not in your modules.lua leaves no
  trace. `/data` lists, at the top, the names a layout uses that no loaded
  module provides: a module not listed, or a typo.
- **Widths on the status rows are fixed**, so nothing moves during play:
  give the widget a `w` that fits its widest value. A field that may show
  nothing for a while shows blanks as wide instead. The one exception is
  LVL, which goes at level 201: that happens once in a character's life,
  and every moment after gets the space back.
- `F` is `client/ui/format.lua` (`num`, `commas`, `short`, `clock` ...), and
  `P` is `client/ui/process.lua`.

### The widget templates

Each is a file in `client/ui/templates/` with its options in its header. A
widget file requires the one it uses (`require("client.ui.templates.value")`).

| Widget | Shows | Example |
|---|---|---|
| `value` | a label and a value: `show` (text), `color` (or `color(v)`), `w` (width), `missing` (while nil: after the label, padded to `w`), `zero` | `TNL 1234` |
| `tenths` | any number to one place (a `value`) | `HP 87.5` with `process = P.pct` |
| `countdown` | seconds or minutes left until a moment (a `value`) | `TCK 12` |
| `timer` | a length of time as m:ss (a `value`) | DPS's `1:05` |
| `text` | text or rows of text, cut to the width | the room name |
| `indicator` | a fixed text, colored by state | `AC`, `REC` |
| `banner` | text centered on a band | the group's name |
| `block` | a heading and a wrapped body, filling the container; may flash | an alert |
| `barchart` | a bar per row; can count numbers into buckets itself | the affects histogram |
| `widget` | anything: your own `process` and `format` | the breath grid's squares |

Beside them, the containers' own kinds (`client/ui/screen.lua`'s header):
`c:list` (a row per record: the group's members), `c:append` (a stream:
chat lines), `c:priority` (one item at a time: the info pane; on a status
row, the first widget with something: the focus spot) and a nested
container, `widget.container { ..., children = { ... } }`, whose state
colors what's inside (DPS, PUP). Any of them, and any widget, can have a
`name`, which a module uses to find it (section 5).

## 3. A processor and a formatter of your own

When no generic one fits. Say STP should only show whole hundreds,
`STP <100` and then `STP 1200+`:

`modules/steps/process.lua`:

```lua
-- Steps processors (require("modules.steps.process")): modules/steps/init.lua's data.
local floor = math.floor
local P = {}

-- The count in whole hundreds: 0 under 100, 1 for 100-199 ... - the
-- widget then changes only when a new hundred is reached
function P.hundreds(n) return n and floor(n / 100) end

return P
```

`modules/steps/format.lua`:

```lua
-- Steps formatters (require("modules.steps.format")): process.lua's values.
local M = {}

-- 0 -> "<100", 12 -> "1200+"
function M.hundreds(h) return h == 0 and "<100" or (h .. "00+") end

return M
```

And in the widget:

```lua
local PS, FS = require("modules.steps.process"), require("modules.steps.format")
return widget.value { source = "steps.n", w = 5, process = PS.hundreds, show = FS.hundreds }
```

- **A processor** gets the sources' values (and `now`, the time) and
  returns **one** value: a number, a string or a boolean, compared with `~=`
  to the last one. Only a change redraws the widget, so round to what will
  be shown. Here the 99 steps between hundreds cost a compare each and no
  redraw. `nil` means not known, or nothing to show. Return `nil`, never a
  stand-in like `-1` or `"--"`: what the widget draws then is its own
  business: a value's `missing`, nothing by default, or
  `missing = paint(theme.unavailable, "--")` for a gray `--` after its
  label, padded to its width.
- **A formatter** turns that value into the text (colors included, through
  `theme.*`). It runs only when the value changed.
- **Where they go:** `modules/<module>/process.lua` and `modules/<module>/format.lua`, in
  the folder of the module whose data they read, so a widget moved to another
  container keeps them. One that would suit any MUD goes in
  `client/ui/process.lua` or `client/ui/format.lua` instead.
- **Something that changes with the clock** (a countdown): give the widget
  `every = 1`, and have the processor return a second value, the seconds
  until its value can change (`math.huge`: only the data changes it).
  `client/ui/process.lua`'s `secs_left` and `mins_left` do this.

## 4. A container of its own

To show it somewhere new instead, add a rectangle to
`display/screen.lua`:

```lua
screen:container { name = "steps", x = 0, y = 0, w = 20, h = 3, border = "bottom" }
```

(the other containers' rectangles must change to make room; a gap or an
overlap is an error at load, naming the containers), then a
`display/steps.lua` that fills it (`local p = screen.containers.steps`,
then `p:add(...)`) and a `require("display.steps")` line in `init.lua`.

### Several widgets at once (an info pane item)

An info pane item is several lines of widgets. Its file returns a
*builder*, a function that adds them to the container it's given, and the
layout adds it like a widget. `modules/cpquest/widgets/quest.lua`:

```lua
return function(c)
  c:value { source = { "quest.on", "quest.killed", "quest.ends" }, every = 1,
    process = PQ.quest_left, show = FQ.quest_left, color = FQ.quest_left_color }
  target(c, "quest", { "area", "room", "mob" })   -- a line each
  ...
end
```

and `display/info.lua` adds each item with its `prio`:

```lua
pick:item { name = "quest", prio = 50 }:add(require("modules.cpquest.widgets.quest"))
```

Items are kept in `prio` order, lowest first, whoever adds them and when,
so one added elsewhere (a layout of your own) slots in by its number; one
with none goes last. `/infopane` lists them with their numbers. Two items
with the same name are an error.

`optional = true` on an item whose data comes only sometimes (the Black
Claw Crag grid, only in that zone) keeps `/data` from listing its names.

## 5. A module that changes a field

Some fields show anyway and a module only changes them. ALN, your
alignment, always shows; the `align` module, while loaded, adds a lock.
The layout gives the field a name (`display/status.lua`):

```lua
row2:add(require("modules.core.game.widgets.aln"), { before = " ", name = "aln" })
```

and the module replaces it with its own, in its `display.lua` (required by
its `init.lua`):

```lua
screen.containers.status2:replace("aln", function(at)
  return at:widget { source = { "align", "aln.on" }, w = 12,
    process = function(a, on) if a then return a * 2 + (on and 1 or 0) end end,
    format = FA.aln }
end, "align")
```

Loading the module is the only change: no layout edit, and a module left
out of your list leaves the layout's widget. It happens once, at load;
nothing runs per pass, per data change or per redraw.

- **`screen.containers.status2`** is the container by name; a name the
  layout doesn't have is an error that lists the ones there are, so the
  module fails to load (a LOAD alert) rather than showing nothing.
- **`c:replace(name, fn, who)`**: `fn(at)` builds one widget, with the usual
  calls (`at:value {...}`, `at:widget {...}` - any widget), and returns it.
  The layout's widget is deleted, and the new one takes its place on the
  line, its name and its gaps. `who` names the module in messages.
- **The name** is the widget's own within the container (`"aln"`). Inside the
  engine, a full name is the names of the containers it's in, then its own,
  joined by dots (`status2.aln`); `/data` and the warnings use those.
- **Width:** the new widget's own `w` (plus the gaps) if it sets one, else
  the layout's. Fixed either way, so nothing after it moves while it
  runs; it may be wider than the one it replaces (align's ALN is 2 wider,
  for the lock): that changes the row only between loads.
- **What can be replaced:** any widget, not a list, an append or a container.
- **One replacement a name.** A second is refused, with a warning. So is a
  `fn` that fails or doesn't build exactly one widget; the layout's widget
  stays.
- **A container without the name** (a layout of your own in
  `private/display/`): the replacement does nothing; `/data` lists it at the
  top.

## 6. Check it

- `/reload`. A mistake in a layout file is an error at load that names the
  file and line: an unknown template is `add: no widget template <name>`
  (the widget file doesn't require it), an unknown container lists
  the ones there are.
- `/profile` while it's showing, to see what it costs (ARCHITECTURE.md's
  Conventions).
- For a change to an existing widget: compare the screen and time it on
  the old and new trees, with `/profile` live.

## Rules, in short

- Modules publish raw facts, never text or colors.
- A widget lives in the `widgets/` folder of the module (or client tool)
  whose data it shows, one per file, and knows its data, label and width, never where
  it goes. Core's too (`modules/core/game/widgets/`): a widget file runs
  only when a layout requires it, so core still runs no display code.
- The layout files (`display/`) decide what goes where, in what order,
  with what gaps. The only widget defined there is the
  layout's own SCR.
- Nothing game-specific goes in `client/ui/templates/`.
- A processor returns one small value, rounded to what's shown, and `nil`
  when it doesn't know.
- Processors and formatters live in the folder of the module whose data
  they read.
- A module that changes a field the layout has replaces it, in its
  `display.lua`.
