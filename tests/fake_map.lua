-- A made-up map in aard.map's format, shaped like a real one (rooms, exits a
-- room, area sizes, rooms with no exits, portal and recall flags), the same
-- on every machine: dofile("fake_map.lua")(path, rooms)
return function(path, total)
  local seed = 12345
  local function rnd(n) seed = (seed * 16807) % 2147483647; return seed % n + 1 end
  local DX = { n = { 0, 1 }, s = { 0, -1 }, e = { 1, 0 }, w = { -1, 0 } }
  local BACK, DIRS = { n = "s", s = "n", e = "w", w = "e" }, { "n", "e", "s", "w" }
  local rooms, area_rooms = {}, {}
  local function exit(a, name, b, cmds, flags) rooms[a].exits[name] = { b, flags or "", cmds or "" } end
  local v, area = 1000, 0
  while #area_rooms == 0 or v < 1000 + total do
    area = area + 1
    local size = area <= 3 and math.floor(total / (8 + area * 3)) or 20 + rnd(60) + (rnd(6) == 1 and rnd(500) or 0)
    size = math.min(size, 1000 + total - v)
    local grid, list = {}, {}
    for i = 1, size do
      v = v + 1
      local x, y, from, dir = 0, 0, nil, nil
      if i > 1 then
        repeat   -- next to a room there already, mostly a late one
          from = list[rnd(3) == 1 and rnd(#list) or math.max(1, #list - rnd(12) + 1)]
          dir = DIRS[rnd(4)]
          x, y = rooms[from].x + DX[dir][1], rooms[from].y + DX[dir][2]
        until not grid[x .. "," .. y]
      end
      local lonely = i > 5 and rnd(9) == 1   -- on the map, no exits either way
      local k = rnd(100)
      rooms[v] = { area = "area" .. area, x = x, y = y, exits = {}, name = "Hall " .. v .. " of area " .. area,
                   data = k <= 4 and "3" or k <= 6 and "1" or k <= 8 and "2" or "" }
      if not lonely then
        grid[x .. "," .. y] = v; list[#list + 1] = v
        for _, d in ipairs(DIRS) do
          local o = grid[(x + DX[d][1]) .. "," .. (y + DX[d][2])]
          if o and (o == from or rnd(10) <= 6) then
            exit(v, d, o); if rnd(40) > 1 then exit(o, BACK[d], v) end
          end
        end
      end
    end
    area_rooms[area] = list
    if area > 1 then   -- in and out of this area, from an earlier one
      for i = 1, 1 + rnd(3) do
        local other = area_rooms[rnd(2) == 1 and math.min(area - 1, rnd(3)) or rnd(area - 1)]
        local a, b = other[rnd(#other)], list[rnd(#list)]
        exit(a, "enter gate" .. area .. "_" .. i, b, rnd(4) == 1 and "open gate;enter gate" or "")
        exit(b, "leave" .. i, a, "", rnd(200) == 1 and "2" or "")
      end
    end
  end
  local fh = assert(io.open(path, "w"))
  for r = 1001, v do
    local m = rooms[r]
    fh:write("R\t", r, "\t", m.area, "\tstone\t", m.data, "\t\t", m.name, "\n")
    local names = {}
    for name in pairs(m.exits) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do
      local e = m.exits[name]
      fh:write("X\t", r, "\t", e[1], "\t", name, "\t", e[2], "\t", e[3], "\n")
    end
  end
  fh:close()
end
