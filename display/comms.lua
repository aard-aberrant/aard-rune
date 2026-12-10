-- The comms pane: modules/comms/init.lua's chat lines (comms.line), each
-- appended as it comes (modules/comms/format.lua: its time first, then the line).
require("display.screen")
require("client.ui.screen").containers.comms:append { source = "comms.line", format = require("modules.comms.format").line }

-- Scrolling the comms pane. PgUp/PgDn and Ctrl+Home/Ctrl+End scroll the
-- main output (Rune's defaults); the same keys with Alt scroll comms, and
-- Alt+End goes back to live tailing. Shift too - but most terminals keep
-- Shift+PgUp for their own scrollback (Shift didn't scroll comms live -
-- the terminal, presumably). The mouse wheel scrolls the pane under the
-- pointer
local function up() rune.pane.scroll_up("comms", 10) end
local function down() rune.pane.scroll_down("comms", 10) end
local function live() rune.pane.scroll_to_bottom("comms") end
for _, mod in ipairs({ "alt", "shift" }) do
  rune.bind(mod .. "+pgup", up)
  rune.bind(mod .. "+pgdown", down)
  rune.bind(mod .. "+end", live)
end
