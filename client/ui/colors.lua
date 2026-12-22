-- Every color in this config (require("client.ui.colors")). The only file that
-- writes a color code: no other Lua file may hold one, nor call
-- rune.style. Colors here are named by how they
-- look; what each is FOR is display/theme.lua, which modules use - so a
-- module asks for theme.value, not cyan, and the theme says value = cyan.
--
-- A color is called on text: colors.red("x") is x in red, then a reset
-- (as rune.style's). colors.red.on is the code alone, for text that runs on
-- into other colors; colors.RESET ends it.
--
-- Below: the colors, the codes the game sends that we look for (the
-- game's, not ours), and the helpers that read, strip, convert and cut
-- colored text - modules call the helpers directly.

local colors = {}

local ESC = "\27["
local RESET = ESC .. "0m"
colors.RESET = RESET

-- A color: c.on is its text code, c.bg its background code, c.expr how
-- it's written ("colors.red"). Calling it on text paints the text
-- (c.on .. text .. reset).
local MT = { __call = function(self, s) return self.on .. tostring(s) .. RESET end }
local function style(on, bg) return setmetatable({ on = on, bg = bg }, MT) end
local function code(c) return ESC .. c .. "m" end
local function basic(n) return style(code(n), code(n + 10)) end   -- 31 -> 41, 90 -> 100
local function rgb(r, g, b)
  local v = string.format("%d;%d;%d", r, g, b)
  return style(code("38;2;" .. v), code("48;2;" .. v))
end

-- For the theme (client/ui/theme.lua, display/theme.lua) - modules never use these.
-- bg(x) is x's background; mix(a, b, ...) puts several together (bold and
-- a color, text on a background). Both are recorded, not worked out: x may
-- be a color or a name in the theme's palette (theme.yellow - a ref,
-- { ref = "yellow" }), which is only known once the palette is built. The
-- theme works them out at load with colors.resolve. Each keeps how it was
-- written (.expr), for /theme
function colors.bg(x) return { kind = "bg", arg = x, expr = "bg(" .. x.expr .. ")" } end
function colors.mix(...)
  local args, ex = { ... }, {}
  for i, a in ipairs(args) do ex[i] = a.expr end
  return { kind = "mix", args = args, expr = "mix(" .. table.concat(ex, ", ") .. ")" }
end

-- The same codes under another name (the theme's palette: theme.yellow is
-- colors.yellow, shown as "theme.yellow")
function colors.named(c, expr)
  return setmetatable({ on = c.on, bg = c.bg, off = c.off, expr = expr }, MT)
end

-- x worked out to a color: a color as is, a ref by lookup(name), bg / mix
-- of those. nil if it can't be (not a color, an unknown name, the
-- background of a style that has none)
function colors.resolve(x, lookup)
  if type(x) ~= "table" then return nil end
  if x.ref then return lookup(x.ref) end
  if x.kind == "bg" then
    local c = colors.resolve(x.arg, lookup)
    return c and c.bg and style(c.bg) or nil
  end
  if x.kind == "mix" then
    local on = {}
    for i, a in ipairs(x.args) do
      local c = colors.resolve(a, lookup)
      if not c then return nil end
      on[i] = c.on
    end
    return style(table.concat(on))
  end
  if x.on then return x end
end

-- The colors --------------------------------------------------------------

-- The basic colors - the terminal theme's own, as rune.style's (in
-- ~/.config/ghostty/config's palette: red #FF0000, green #57BF37, yellow
-- #FFFF00, blue #9999FF, magenta #B148B8, cyan #58C2C5, white #C7C7C7,
-- gray - bright black - #676767, dark - the palette's black - #555555)
colors.dark    = basic(30)
colors.red     = basic(31)
colors.green   = basic(32)
colors.yellow  = basic(33)
colors.blue    = basic(34)
colors.magenta = basic(35)
colors.cyan    = basic(36)
colors.white   = basic(37)
colors.gray    = basic(90)

-- The terminal's own text and background (39 / 49: #CCCCCC on #222222) -
-- for text that isn't themed. Unlike a reset, it keeps bold and the rest
colors.default = style(code(39), code(49))

-- Truecolor (_tc): fixed, the same on any terminal theme
colors.black_tc  = rgb(0, 0, 0)        -- the palette's black (dark) is a gray
colors.amber_tc  = rgb(215, 175, 95)   -- #D7AF5F (xterm-256 179)
colors.green_tc  = rgb(0, 255, 0)      -- #00FF00, brighter than the palette's green
colors.orange_tc = rgb(255, 128, 0)
colors.steel_tc  = rgb(75, 100, 160)
colors.sky_tc    = rgb(120, 140, 190)   -- a light steel blue
colors.slate_tc  = rgb(60, 60, 95)      -- a dark blue-gray, for backgrounds

-- Styles, not colors (no background). Faint is the terminal's own.
-- Underline is ended by .off, not a reset, so it can
-- sit inside a color
colors.bold  = style(code(1))
colors.faint = style(code(2))
colors.underline = style(code(4))
colors.underline.off = code(24)

-- Each color and style knows how it's written, for /theme
for name, c in pairs(colors) do
  if type(c) == "table" and c.on then c.expr = "colors." .. name end
end

-- The game's codes --------------------------------------------------------
-- What the game sends, matched as it comes - not ours to change

colors.game = {
  -- your # on the map: bold magenta (the game's help map key, raw map
  -- blocks /logged)
  me = ESC .. "1;35m",
  -- another player's * on the map: bold red
  player = ESC .. "1;31m",
  -- a remote social's leading *: "Remote socials are prefixed with a cyan
  -- asterisk" (the game's help); live the raw line was
  -- "\e[0;36m*\e[0;37mFrodo smiles at you."
  social = ESC .. "0;36m",
}

-- Aardwolf's own color codes, for text we send to the game (gossip)
colors.aard = {
  red = "@r", bright_green = "@G", bright_yellow = "@Y",
  chan = "$C",   -- back to the channel's own color, whatever the reader has set it to
}

-- Helpers -----------------------------------------------------------------

-- A code as a Lua pattern (its [ escaped), to find it with a pattern
function colors.pattern(code) return (code:gsub("[%[%]%(%)%.%%%+%-%*%?%^%$]", "%%%0")) end

-- Text has a color code in it
function colors.has(s) return s:find("\27", 1, true) ~= nil end

-- Text without its color codes
function colors.strip(s) return (s:gsub("\27%[[%d;]*m", "")) end

-- Codes shown as \e, for a debug line
function colors.show(s) return (s:gsub("\27", "\\e")) end

-- Text without Aardwolf's color codes (@x123, @R) - GMCP's names carry them;
-- @@ is a plain @
function colors.uncolor(s)
  return (s:gsub("@x%d%d?%d?", ""):gsub("@(.)", function(c) return c == "@" and "@" or "" end))
end

-- Aardwolf's 15 color codes and the terminal codes the game sends for
-- them (help color, and a raw log of each in a gtell). @x123 is 38;5;123.
-- One table each way: ANSI_AARD is built from AARD, so they always agree
local AARD = {
  r = "0;31", g = "0;32", y = "0;33", b = "0;34", m = "0;35", c = "0;36", w = "0;37",
  R = "1;31", G = "1;32", Y = "1;33", B = "1;34", M = "1;35", C = "1;36", W = "1;37",
  D = "1;30",
}
local ANSI_AARD = {}
for k, v in pairs(AARD) do ANSI_AARD[v] = k end

-- Aardwolf's color codes made terminal colors, to show text as the game
-- will: @@ a plain @, @x123 the 256-color one, $C (the channel's own
-- color, each reader's choice, so not known here) the terminal's default.
-- Anything else is left as it is
function colors.aard_ansi(s)
  s = s:gsub("%$C", RESET)
  s = s:gsub("@([@%a])(%d?%d?%d?)", function(c, n)
    if c == "@" then return "@" .. n end
    if c == "x" then return n ~= "" and (ESC .. "38;5;" .. n .. "m") or nil end
    return AARD[c] and (ESC .. AARD[c] .. "m" .. n) or nil
  end)
  return s .. RESET
end

-- Terminal colors made Aardwolf's color codes, to send colored text back to
-- the game (the reverse of aard_ansi): a plain @ becomes @@, 38;5;N @xN,
-- the game's 15 their letter; a reset or any other code is dropped
function colors.ansi_aard(s)
  return (s:gsub("@", "@@"):gsub("\27%[([%d;]*)m", function(p)
    local n = p:match("^38;5;(%d+)$")
    if n then return "@x" .. n end
    local c = ANSI_AARD[p]
    return c and ("@" .. c) or ""
  end))
end

-- The last color code in a raw line, or nil if it has none
function colors.last(raw)
  local found = nil
  for esc in raw:gmatch("\27%[[%d;]*m") do found = esc end
  return found
end

-- Split a raw line into color codes and characters (one UTF-8 character
-- each). Calls f(kind, text) with kind "esc" or "char"
local function each_token(raw, f)
  local i = 1
  while i <= #raw do
    local esc = raw:match("^\27%[[%d;]*m", i)
    if esc then
      f("esc", esc)
      i = i + #esc
    else
      local ch = raw:match("^[\1-\127\194-\244][\128-\191]*", i) or raw:sub(i, i)
      f("char", ch)
      i = i + #ch
    end
  end
end

-- The columns a raw line shows: codes out, then UTF-8 continuation bytes;
-- a 4-byte character (emoji: the ALN lock, the totem icons) counts as two,
-- as the terminal draws it. Some 4-byte symbols are drawn one wide - none
-- shown now. The extra count only for a line that has one (one find)
local function cols_of(ch) return ch:byte(1) >= 240 and 2 or 1 end
function colors.width(raw)
  local s = raw:gsub("\27%[[%d;]*m", "")
  local n = #(s:gsub("[\128-\191]", ""))
  if s:find("[\240-\244]") then n = n + select(2, s:gsub("[\240-\244]", "")) end
  return n
end

-- Cut a raw line to w visible columns, keeping its color codes, and end it
-- with a reset (the minimap's rows, the group's title). A line that
-- fits - every map row (the game's map is 29 wide, the pane 31) - is only
-- counted, by two native gsubs, not walked a character at a time in Lua.
-- Measured on lunar (real blocks): ~37 us a map block, was
-- ~220 us; a line too long (a long room name) still costs its walk, ~20 us
function colors.crop(raw, w)
  if colors.width(raw) <= w then return raw .. RESET end
  local out, cols = {}, 0
  each_token(raw, function(kind, t)
    if kind == "esc" then
      out[#out + 1] = t
    elseif cols < w then
      local c = cols_of(t)
      if cols + c <= w then out[#out + 1] = t end   -- a wide one that would end past w: left out
      cols = cols + c
    end
  end)
  return table.concat(out) .. RESET
end

return colors
