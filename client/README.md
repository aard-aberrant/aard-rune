# client/

The game-agnostic client. Nothing here knows Aardwolf, and nothing here
requires a module. Always loaded by `init.lua`.

- `util.lua`: shared helpers (messages, files, logs, triggers that hide
  replies, the private data paths).
- `help.lua`, `debug.lua`: `/help` and `debug <topic>`. Modules register
  their own commands and debug topics here.
- `profile.lua`: `/profile`, timing a run or the startup.
- `ui/`: the display framework. `view.lua` holds the data modules publish,
  `screen.lua` draws it, `templates/` are the widget templates (value,
  countdown ...), `widget.lua` makes a widget from one, `process.lua`
  and `format.lua` the generic processors and formatters, `colors.lua` the
  palette.
- The tools, one folder each, all slash commands: `alerts`, `log` (`/log`),
  `act` (`/act`), `alias` (`/alias`, `{a; b}` and `#N`), `copy` (`/copy`),
  `alarm` (`/alarm`), `infomsg` (`/infomsg`), `history` (command history
  kept across restarts).

What a tool keeps goes in `private/clientdata/<tool>/`.
