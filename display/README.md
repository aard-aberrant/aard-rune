# display/

The default screen: where each pane sits and what it shows.

- `screen.lua`: the panes' rectangles.
- `status.lua`, `group.lua`, `comms.lua`, `info.lua`, `affects.lua`,
  `minimap.lua`: what each pane shows, built from the generic widgets in
  `client/ui/widgets/` on the data the modules publish.
- `theme.lua`: colors by role (what a color is for), drawn from
  `client/ui/colors.lua`.

A layout file requires no module. A widget whose data no loaded module
provides draws nothing and takes no room, so leaving a module out of your
list leaves no gap.

To change any of it for yourself, put a file with the same name in
`private/display/`: it is used in place of this one.
