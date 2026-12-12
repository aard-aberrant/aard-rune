# areas/

Content for one zone each, in a folder named after the zone's keyword
(the area keyword GMCP `room.info` reports).

- `<zone>/<zone>.lua` runs only while you're in that zone.
  `modules/core/areas` loads it when you walk in and unloads it when you
  leave, so its triggers and aliases cost nothing elsewhere.
- `<zone>/init.lua`, when there is one, is an ordinary module for what
  works from anywhere (for example `bcc find`, `gnom`). List it in
  `private/playerdata/modules.lua` as `"areas.<zone>"`.
- `widgets/` holds what the zone shows on screen, placed by the layout
  (`blackclaw`'s breath grid, an info pane item), with `process.lua` /
  `format.lua` beside them.

A zone's feature lives entirely in its folder. Private zones go in
`private/areas/<zone>/` with the same layout; a file there takes the
place of a shared one with the same name.
