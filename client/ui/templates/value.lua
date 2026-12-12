-- panel:value { source, process, every, label, label_color, whole, show, w,
--               color, styles, missing, zero, before, after, x, y }
-- A label and a value: "TNL 1234".
--   process(v..., now): the value from the data (default: the first
--     source's), rounded to what's shown; nil: not known. It may return a
--     second value, the seconds until it can change (with every)
--   show(v): the value as text (default client/ui/format.lua's num: 12, 12.5)
--   w: the value padded to w columns
--   color: a theme color, or color(v) -> one, or nil for none (default
--     theme.value)
--   styles: in a nested container, the color by its state: { live = "on",
--     ["*"] = "muted" } - theme names, read when drawn; a list of names
--     puts them together ({ "on", "emphasis" }: bright and underlined);
--     "*" any other state. A state it doesn't name: color as above
--   label_color: the label's own color; whole = true: color covers the
--     label too; whole(v) -> true: the same, for that value only
--   missing: drawn in place of the value while it's nil, after the label
--     and padded to w (paint it: missing = paint(theme.unavailable, "--"));
--     default, or "": nothing at all, label and gaps too.
--     zero: the same while it's 0 (default: shown as any value)
--   before, after: gaps (the layout's), drawn only while it shows something
local screen = require("client.ui.screen")
local theme = require("client.ui.theme")
local F = require("client.ui.format")
local paint, pad, num, color_of = screen.paint, screen.pad, F.num, F.color_of
local concat = table.concat

-- a style: a theme name, or a list of them put together; a function that
-- reads it when drawn
local function style_of(spec)
  if type(spec) ~= "table" then return color_of(spec) end
  local parts = {}
  for k, n in ipairs(spec) do parts[k] = color_of(n) end
  return function()
    local on = {}
    for k = 1, #parts do local c = parts[k](); on[k] = c and c.on or "" end
    return { on = concat(on) }
  end
end

return screen.add_widget("value", function(panel, t)
  local label, show, w, color, missing, zero, whole = t.label or "", t.show or num, t.w, t.color, t.missing, t.zero, t.whole
  -- the gaps (before, after) joined here, not by a wrapper: no extra call per change
  local b, a = t.before or "", t.after or ""
  if t.label_color then label = paint(t.label_color, label) end
  -- a placeholder: after the label, padded, in the gaps - built once
  local function placeholder(s)
    if s == nil or s == "" then return s end
    if w then s = pad(s, w) end
    return b .. label .. s .. a
  end
  missing, zero = placeholder(missing), placeholder(zero)
  local pick = type(color) == "function" and color or function() return color or theme.value end
  if t.styles then
    local by, base = {}, pick
    for st, spec in pairs(t.styles) do by[st] = style_of(spec) end
    local other = by["*"]
    pick = function(v)
      local f = by[panel.state] or other
      if f then return f() end
      return base(v)
    end
  end
  local wd = panel:widget { source = t.source, process = t.process, every = t.every, x = t.x, y = t.y,
    format = function(v)
      if v == nil then return missing end
      if v == 0 and zero then return zero end
      local s = show(v)
      if w then s = pad(s, w) end
      local c = pick(v)
      if whole and (whole == true or whole(v)) then s = label .. s; return b .. (c and paint(c, s) or s) .. a end
      return b .. label .. (c and paint(c, s) or s) .. a
    end }
  if t.before or t.after then wd.wrapped, wd.gap = true, { b, a } end   -- (done: screen.lua's around skips it)
  return wd
end)
