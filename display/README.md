# display/

The default screen: where each pane sits and what it shows.

- `screen.lua`: the panes' rectangles.
- `status.lua`, `info.lua`, `group.lua`, `comms.lua`, `affects.lua`,
  `minimap.lua`: what goes in each container, in order, with the gaps
  between (a blank line is a gap too: `before = "\n"`). The widgets
  themselves are files in their modules (`modules/<module>/widgets/`).
- `theme.lua`: colors by role (what a color is for), drawn from
  `client/ui/colors.lua`.

A layout file loads no module, only widget files. A widget whose data no
loaded module provides draws nothing and takes no room, its gaps with it,
so leaving a module out of your list leaves no gap. A module that changes a
field replaces it itself (its `display.lua`: `align` replaces ALN,
`status2.aln`). A layout of your own should keep the names modules replace
(DISPLAY.md, section 5).

To change any of it for yourself, put a file with the same name in
`private/display/`: it is used in place of this one.
