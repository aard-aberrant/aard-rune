# migrate/

For moving to this config from another client.

- `convert_ttmap.py`: converts a TinTin++ map (`map-all.tt`, as the
  aardwolf-tintin setup writes it) into this config's room map:

  ```
  python3 migrate/convert_ttmap.py <map-all.tt> private/moduledata/map/aard.map
  ```

  It only reads the TinTin++ map. Room flags (no portal, no recall), room
  notes, avoided exits and exits with their own commands carry over;
  TinTin++ `#send {...}` in exit commands is translated, and anything else
  starting with `#` is kept as is and listed at the end. Make
  `private/moduledata/map/` first, and quit rune before converting.
