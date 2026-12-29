# Tests

On Linux, with `apt install luajit python3`:

```
tests/run.sh          the module tests, about a second
tests/bench/run.sh    speed against master and the latest tag, a few minutes
```

GitHub runs both on every pull request and every push to master
(`.github/workflows/tests.yml`). They never read `private/`: the map, the
character and the portals are made up. Rune never loads this folder.

- **`mock.lua`, `game.lua`**: the stand-in for Rune. It behaves as Rune is
  believed to, so a wrong belief about Rune passes here. Its regex triggers are
  Lua matches listed by trigger name in `game.lua`: a test that needs another
  one adds it there.
- **`fake_map.lua`**: writes the made-up map, the same one every time.
- **`unit/`**: `small.lua`, `data.lua`, `reply.lua`, `braces.lua`, `routes.lua`. Each runs one
  scenario per process; the names are at the top of each file and in `run.sh`.
  Route search is checked against a slow, simple search written from the rules.
- **`bench/`**: `bench.lua` times one version, `compare.py` compares several in
  turns on the same machine. Over 25% slower than master, and by more than
  noise, fails; the label `slower-ok` on the pull request allows it. The latest
  tag is only reported.

The speed numbers are the config's own work. Rune's regex matching, printing
and drawing aren't in them.
