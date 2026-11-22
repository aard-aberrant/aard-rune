#!/usr/bin/env python3
"""Builds tools/jitbench/corpus.txt: a fixed, replayable session for the
Lunar vs LuaJIT benchmark (config_bench_test.go). Run once, from anywhere:

    python3 -I make_corpus.py CONFIG_DIR USERLOGS_DIR > corpus.txt

CONFIG_DIR: the config tree (its map/aard.map gives a real walk);
USERLOGS_DIR: ~/.local/state/rune/userlogs (GMCP from /debug gmcp logs,
text lines from the fight and chat logs). Re-run only to refresh the
corpus; the benchmark reads the file, so two runs always see the same input.

One event per line, TAB after the kind:
    G <pkg> <json>     a GMCP message           (OnGMCP)
    L <raw line>       a line from the game     (OnOutput), ANSI kept
    P <raw prompt>     a GA/EOR prompt          (OnPrompt)
    I <typed line>     a command typed          (ProcessSubmittedLine)
    R                  a screen redraw          (RenderBars)
    # section <name>   a section start: the benchmark times sections apart

What's real and what's made up:
  - GMCP char.*, comm.*: real messages from the logs (JSON checked).
  - group: made up, the logs cut it at 300 characters - same fields as
    the real ones (groupname with the game's ANSI, leader, members with
    info.hp/mhp/mn/mmn/mv/mmv/lvl/here/align/tnl).
  - the walk: real rooms from the map, in exit order from home; room.info
    built from the map (name, zone, terrain, exits), then the room block as
    the game sends it with tags on: {rname}, {rdesc}..{/rdesc}, the map
    block (<MAPSTART>..<MAPEND>, made up, the minimap's own bench format),
    {exits}, {roomchars}..{/roomchars}.
  - text: real lines from the fight / chat logs, minus Rune's own lines
    (module messages, debug, typed commands, log markers).
"""
import json, os, random, re, sys

CONFIG, LOGS = sys.argv[1], sys.argv[2]
ESC = re.compile(r"\x1b\[[0-9;]*m")
E = "\x1b["
random.seed(20261120)   # fixed: the same corpus every time it's rebuilt
out = []
def emit(*parts): out.append("\t".join(parts))

def strip(s): return ESC.sub("", s)

# --- GMCP samples from the logs -------------------------------------------
gmcp = {}
for f in sorted(os.listdir(LOGS)):
    if not f.endswith(".log"): continue
    for l in open(os.path.join(LOGS, f), encoding="utf-8", errors="replace"):
        m = re.search(r"\[debug gmcp\] ([A-Za-z.]+) (.*)$", strip(l.rstrip("\n")))
        if not m: continue
        raw = l.rstrip("\n")
        # the JSON as the game sent it: keep its ANSI (groupname), drop the
        # debug line's own colors around it
        body = raw.split("[debug gmcp] " + m.group(1) + " ", 1)[-1]
        body = re.sub(r"\x1b\[0m$", "", body)
        try:
            json.loads(body)
        except Exception:
            try:
                json.loads(m.group(2)); body = m.group(2)
            except Exception:
                continue
        gmcp.setdefault(m.group(1), []).append(body)

def sample(pkg):
    return random.choice(gmcp[pkg]) if gmcp.get(pkg) else None

def vitals(hp, mhp=10000, mn=8000, mv=5000):
    return json.dumps({"hp": str(hp), "mana": str(mn), "moves": str(mv)})

def status(state, enemy="", pct="100"):
    base = json.loads(sample("char.status") or "{}")
    base.update({"state": str(state), "enemy": enemy, "enemypct": pct})
    return json.dumps(base)

GROUPNAME = E + "1;35m(" + E + "1;33mSeeking" + E + "1;35m) " + E + "0;37mThis Group"
MEMBERS = ["Aberrant", "Xochitl", "Danichi", "Scars", "Nalani", "Rhuli"]
def group(hps, name=GROUPNAME):
    members = []
    for i, n in enumerate(MEMBERS):
        mhp = 3500 + 1000 * i
        members.append({"name": n, "info": {
            "hp": hps[i] if hps else mhp, "mhp": mhp, "mn": 2500, "mmn": 2500, "mv": 2400, "mmv": 2400,
            "align": 2500 - 500 * i, "tnl": 1000 + 10 * i, "qt": 0, "qs": 0, "lvl": 201 - i, "here": 1}})
    return json.dumps({"groupname": name, "leader": "Xochitl", "created": "20 Nov 09:11", "status": "Public",
                       "count": len(members), "kills": 22, "exp": 4072, "members": members})

# --- the map: rooms and exits ---------------------------------------------
rooms, exits = {}, {}
for l in open(os.path.join(CONFIG, "map", "aard.map"), encoding="utf-8", errors="replace"):
    f = l.rstrip("\n").split("\t")
    if f[0] == "R" and len(f) >= 7:
        rooms[int(f[1])] = {"area": f[2], "terrain": f[3], "name": f[6]}
    elif f[0] == "X" and len(f) >= 4 and f[3] in ("n", "e", "s", "w", "u", "d"):
        exits.setdefault(int(f[1]), {})[f[3]] = int(f[2])

def room_info(v):
    r = rooms[v]
    return json.dumps({"num": v, "name": r["name"], "zone": r["area"], "racebonus": 0, "terrain": r["terrain"],
                       "mapterrain": "", "outside": 1, "details": "",
                       "exits": {d: t for d, t in sorted(exits.get(v, {}).items())},
                       "coord": {"id": 0, "x": 5, "y": 3, "cont": 0}})

WORD = {"n": "north", "e": "east", "s": "south", "w": "west", "u": "up", "d": "down"}
def room_block(v):
    r = rooms[v]
    emit("L", "{rname}" + E + "0;32m" + r["name"] + E + "0;37m")
    emit("L", "{rdesc}")
    emit("L", "  " + E + "0;37mThe walls here are rough stone, and the floor is worn smooth by the feet of")
    emit("L", "countless travellers. Torches gutter in iron brackets along the passage.")
    emit("L", "")
    emit("L", "{/rdesc}")
    emit("L", "<MAPSTART>")
    emit("L", "")
    emit("L", E + "1;36m" + r["name"])
    emit("L", "")
    for row in range(9):
        s = E + "0;32m..." + E + "0;37m-" + E + "1;33m[" + E + "0;37m" + (E + "1;35m#" if row == 4 else " ") + E + "1;33m]" + E + "0;37m-"
        if row == 2: s += E + "1;31m*" + E + "0;37m"
        emit("L", s)
    emit("L", "")
    ex = " ".join(WORD[d] for d in sorted(exits.get(v, {})))
    emit("L", E + "0;37m[ Exits: " + ex + " ]")
    emit("L", "")
    emit("L", "<MAPEND>")
    emit("L", "{exits}" + E + "0;32m[ Exits: " + ex + " ]" + E + "0;37m")
    emit("L", "{roomchars}")
    emit("L", "     " + E + "1;34m(Magic) " + E + "0;37mThe shunned, strange-looking corpse of an imp is here.")
    emit("L", "A grizzled guard leans on his halberd, watching you.")
    emit("L", "{/roomchars}")
    emit("L", "")

# a walk through real exits from Aylor's center (32418 - home, 55213, is a
# dead end), not straight back the way it came if it can help it
HOME, START = 55213, 32418
walk, v, prev = [], START, None
while len(walk) < 80:
    walk.append(v)
    nxt = [t for d, t in sorted(exits.get(v, {}).items()) if t in rooms and t != prev]
    if not nxt: nxt = [t for d, t in sorted(exits.get(v, {}).items()) if t in rooms]
    if not nxt: break
    prev, v = v, random.choice(nxt)

# --- text lines from the logs ---------------------------------------------
def log_lines(name, limit):
    p = os.path.join(LOGS, name)
    if not os.path.exists(p): return []
    keep = []
    for l in open(p, encoding="utf-8", errors="replace"):
        l = l.rstrip("\n")
        s = strip(l)
        if s.startswith("--- Log") or s.startswith("> ") or "\x1b[90m" in l: continue
        if re.match(r"^\[[A-Za-z][A-Za-z ]*\]", s): continue   # Rune's own: [log] [map] [rh] ...
        keep.append(l)
        if len(keep) >= limit: break
    return keep

typed = []
for name in ("scarsppal.log", "test.log"):
    p = os.path.join(LOGS, name)
    if os.path.exists(p):
        for l in open(p, encoding="utf-8", errors="replace"):
            s = strip(l.rstrip("\n"))
            if s.startswith("> "): typed.append(s[2:])

# --- the session ----------------------------------------------------------
emit("# section", "login")
for pkg in ("char.base", "char.status", "char.maxstats", "char.stats", "char.worth"):
    s = sample(pkg)
    if s: emit("G", pkg, s)
emit("G", "char.vitals", vitals(10000))
emit("G", "group", group(None))
emit("G", "room.info", room_info(HOME))
room_block(HOME)
emit("R")

emit("# section", "walk")
for v in walk:
    emit("G", "room.info", room_info(v))
    room_block(v)
    emit("G", "char.vitals", vitals(10000, mv=5000 - random.randint(0, 200)))
    emit("R")

emit("# section", "fight")
hp, lines = 10000, log_lines("seaking.log", 900) + log_lines("fighting.log", 120) + log_lines("smit.log", 90) + log_lines("acaoe.log", 80)
emit("G", "char.status", status(8, "a kydin", "100"))
for i, l in enumerate(lines):
    emit("L", l)
    if i % 4 == 0:
        hp = max(2000, hp - random.randint(0, 400)) if i % 40 < 30 else min(10000, hp + 1500)
        emit("G", "char.vitals", vitals(hp))
        emit("G", "char.status", status(8, "a kydin", str(max(1, 100 - (i % 100)))))
    if i % 10 == 0:
        emit("G", "group", group([max(1, 3500 + 1000 * k - random.randint(0, 800)) for k in range(len(MEMBERS))]))
    if i % 8 == 0: emit("R")
emit("G", "char.status", status(3))
emit("R")

emit("# section", "chat")
for l in log_lines("scarsppal.log", 400):
    emit("L", l)
for pkg in ("comm.channel", "comm.tick", "comm.quest"):
    for s in gmcp.get(pkg, []):
        emit("G", pkg, s)
emit("R")

emit("# section", "idle")
for i in range(60):
    if gmcp.get("char.worth"): emit("G", "char.worth", gmcp["char.worth"][i % len(gmcp["char.worth"])])
    emit("G", "char.status", status(3))
    emit("G", "group", group(None))   # the same group: nothing to redraw
    emit("R")

emit("# section", "typing")
# your aliases (modules/aliases.lua, combat, heal, travel's speedwalk ...)
# then lines typed in the logs. Everything goes to Rune's test host, never a game
for t in ("qa", "qs", "qd", "su", "h", "h stop", "ll n", "3n2e", "f madrox", "tend", "cv", "dd",
          "hh", "cc", "k kydin", "kk", "aa", "t kydin", "map info", "zonescripts"):
    emit("I", t)
for t in typed[:40]:
    emit("I", t)

print("\n".join(out))
print(f"corpus: {len(out)} events, {len(walk)} rooms walked, {len(lines)} fight lines, "
      f"{len(typed)} typed, gmcp kinds {sorted(gmcp)}", file=sys.stderr)
