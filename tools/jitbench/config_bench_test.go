package lua

// Your config under Rune's own engine, Lunar vs LuaJIT, no game and no
// login: tools/jitbench/run.sh drops this file into Rune's lua package
// with go test -overlay (the Rune tree isn't touched), boots a copy of the
// config in the engine Rune's tests use (MockHost: sends, panes, timers
// are captured, never reach a game), and replays tools/jitbench/corpus.txt
// - real GMCP and game lines from your logs, a walk over real map rooms,
// typed aliases (make_corpus.py says what's real and what's made up).
//
//	RUNE_BENCH_CONFIG=<config copy> RUNE_BENCH_CORPUS=<corpus.txt> \
//	  go test -overlay=<overlay.json> ./lua -run '^$' -bench ZZConfig [-tags luajit]
//
// Every case is wall time per op (Go's benchmark clock - not os.clock), the
// same Go<->Lua path Rune's session takes: OnGMCP, OnOutput, OnPrompt,
// ProcessSubmittedLine + ExecuteInputLine, FlushSpans + RenderBars (the
// screen pass: your status bars and every pane drawn through them). The
// section cases also report ns/event. Errors your config reports while a
// case runs fail the case, so a number always means the code ran.

import (
	"bufio"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/mmcdole/rune/input"
	"github.com/mmcdole/rune/text"
)

type jbEvent struct {
	kind byte // G L P I R
	pkg  string
	data string
}

type jbCorpus struct {
	order    []string
	sections map[string][]jbEvent
}

var jbLoaded *jbCorpus

func jbCorpusLoad(b *testing.B) *jbCorpus {
	b.Helper()
	if jbLoaded != nil {
		return jbLoaded
	}
	path := os.Getenv("RUNE_BENCH_CORPUS")
	f, err := os.Open(path)
	if err != nil {
		b.Fatalf("RUNE_BENCH_CORPUS: %v", err)
	}
	defer f.Close()
	c := &jbCorpus{sections: map[string][]jbEvent{}}
	cur := ""
	sc := bufio.NewScanner(f)
	sc.Buffer(make([]byte, 1<<20), 1<<20)
	for sc.Scan() {
		line := sc.Text()
		kind, rest, _ := strings.Cut(line, "\t")
		switch kind {
		case "# section":
			cur = rest
			c.order = append(c.order, cur)
		case "G":
			pkg, data, _ := strings.Cut(rest, "\t")
			c.sections[cur] = append(c.sections[cur], jbEvent{'G', pkg, data})
		case "L", "P", "I":
			c.sections[cur] = append(c.sections[cur], jbEvent{kind[0], "", rest})
		case "R":
			c.sections[cur] = append(c.sections[cur], jbEvent{'R', "", ""})
		}
	}
	if err := sc.Err(); err != nil {
		b.Fatal(err)
	}
	jbLoaded = c
	return c
}

// The Lua side's helpers, called by name (rune engine's CallModule)
const jbHelpers = `
__jitbench = {}
local T = require("modules.travel")
local M = require("modules.mapper")
local util = require("lib.util")
local colors = require("ui.colors")
local home = T.cfg.home_vnum
function __jitbench.search(walk_only) T.search(home, nil, walk_only) end
function __jitbench.search_goal() T.search(home, function(x) return x == 15855 end) end
function __jitbench.map_save() M.dirty = true; M.save() end
function __jitbench.map_load() M.load() end
function __jitbench.here() return tostring(M.here) end
local text = "@RThe @Ygreat @Gdragon @Bbreathes @Mfire @Wover @Dthe @rbattlefield, and " ..
  "\27[1;31mthe heroes\27[0m scatter as the \27[1;33mflames\27[0m roll across the plain."
function __jitbench.util()
  for _ = 1, 100 do
    util.wrap(colors.uncolor(text), 40)
    colors.strip(text)
    colors.width(text)
    colors.crop(text, 30)
    util.commas(1234567890)
    util.mob_keywords("a hatchling of the great red wyrm")
  end
end
`

type jbRig struct {
	e    *Engine
	host *MockHost
	c    *jbCorpus
}

// A booted engine with the config loaded and the login section played -
// what Rune has after you connect and the game's first GMCP arrives
func jbBoot(b *testing.B) *jbRig {
	b.Helper()
	dir := os.Getenv("RUNE_BENCH_CONFIG")
	if dir == "" {
		b.Fatal("RUNE_BENCH_CONFIG is not set (tools/jitbench/run.sh sets it)")
	}
	c := jbCorpusLoad(b)
	host := NewMockHost()
	host.GMCPNegotiated = true
	e := NewEngine(host)
	r := &jbRig{e, host, c}
	r.boot(b, dir)
	b.Cleanup(e.Close)
	return r
}

func (r *jbRig) boot(b *testing.B, dir string) {
	b.Helper()
	if err := r.e.Init(); err != nil {
		b.Fatal(err)
	}
	r.e.SetConfigDir(dir)
	r.e.UpdateState(ClientState{Connected: true, Address: "aardmud.org:4000", Width: 200, Height: 60})
	if err := loadCoreScripts(r.e); err != nil {
		b.Fatal(err)
	}
	if err := r.e.DoFile(filepath.Join(dir, "init.lua")); err != nil {
		b.Fatal("init.lua: ", err)
	}
	r.e.NotifyReady()
	r.e.CommitConfig()
	if err := r.e.DoString("jitbench.lua", jbHelpers); err != nil {
		b.Fatal("helpers: ", err)
	}
	r.play(b, r.c.sections["login"])
	r.check(b, "boot")
}

// Errors the config reported (Rune prints them; the error hook too)
func (r *jbRig) check(b *testing.B, what string) {
	b.Helper()
	r.host.mu.Lock()
	defer r.host.mu.Unlock()
	for _, p := range r.host.PrintCalls {
		s := text.StripANSI(p)
		if strings.Contains(s, "[Error]") || strings.Contains(s, "[Script Error]") || strings.Contains(s, "stack traceback") {
			b.Fatalf("%s: the config reported: %s", what, s)
		}
	}
}

// What the host captured, dropped - so a long run doesn't grow memory.
// Checked for errors first
func (r *jbRig) reset(b *testing.B, what string) {
	r.check(b, what)
	r.host.mu.Lock()
	r.host.SendCalls = r.host.SendCalls[:0]
	r.host.PrintCalls = r.host.PrintCalls[:0]
	r.host.PaneCalls = r.host.PaneCalls[:0]
	r.host.GMCPSends = r.host.GMCPSends[:0]
	r.host.LogWrites = r.host.LogWrites[:0]
	r.host.ScheduledTimers = r.host.ScheduledTimers[:0]
	r.host.mu.Unlock()
}

func (r *jbRig) play(b *testing.B, evs []jbEvent) {
	for i := range evs {
		ev := &evs[i]
		switch ev.kind {
		case 'G':
			r.e.OnGMCP(ev.pkg, ev.data)
		case 'L':
			r.e.OnOutput(text.NewLine(ev.data))
		case 'P':
			r.e.FlushSpans()
			r.e.OnPrompt(text.NewLine(ev.data), true)
		case 'I':
			line, keep, err := r.e.ProcessSubmittedLine(input.Line{Text: ev.data, Mode: input.ModeCommand})
			if err == nil && keep {
				_ = r.e.ExecuteInputLine(line)
			}
		case 'R':
			r.e.FlushSpans()
			r.e.RenderBars(200)
		}
	}
}

func (r *jbRig) call(b *testing.B, fn string, args ...any) {
	if err := r.e.guard(func() error {
		_, found, err := r.e.vm.CallModule("__jitbench", fn, 0, args...)
		if err == nil && !found {
			return fmt.Errorf("__jitbench.%s missing", fn)
		}
		return err
	}); err != nil {
		b.Fatalf("%s: %v", fn, err)
	}
}

func BenchmarkZZConfig(b *testing.B) {
	c := jbCorpusLoad(b)

	// Whole sections of a session, and the session end to end
	all := []jbEvent{}
	for _, name := range c.order {
		all = append(all, c.sections[name]...)
	}
	sections := append([]string{}, c.order...)
	for _, name := range append(sections, "session") {
		evs := all
		if name != "session" {
			evs = c.sections[name]
		}
		if len(evs) == 0 {
			continue
		}
		b.Run("section/"+name, func(b *testing.B) {
			r := jbBoot(b)
			r.play(b, evs) // warm: the first pass fills caches, compiles traces
			r.reset(b, name)
			n := 0
			for b.Loop() {
				r.play(b, evs)
				n++
				if n%20 == 0 {
					r.reset(b, name)
				}
			}
			r.check(b, name)
			b.ReportMetric(float64(b.Elapsed().Nanoseconds())/float64(n*len(evs)), "ns/event")
		})
	}

	// One message or line at a time
	vit := func(hp int) string { return fmt.Sprintf(`{"hp":"%d","mana":"8000","moves":"5000"}`, hp) }
	single := []struct {
		name string
		evs  []jbEvent
	}{
		{"gmcp/vitals-same", []jbEvent{{'G', "char.vitals", vit(9000)}}},
		{"gmcp/vitals-change+bars", []jbEvent{{'G', "char.vitals", vit(9000)}, {'R', "", ""}, {'G', "char.vitals", vit(8000)}, {'R', "", ""}}},
		{"gmcp/status", []jbEvent{{'G', "char.status", `{"level":"201","tnl":"1000","hunger":"0","thirst":"0","align":"2500","state":"3","pos":"Standing","enemy":"","enemypct":"0"}`}}},
		{"gmcp/status-fight", []jbEvent{{'G', "char.status", `{"level":"201","tnl":"1000","hunger":"0","thirst":"0","align":"2500","state":"8","pos":"Fighting","enemy":"a kydin","enemypct":"55"}`}}},
		{"line/nomatch", []jbEvent{{'L', "", "\x1b[0;37mA small breeze stirs the leaves overhead, then dies away again.\x1b[0m"}}},
		{"line/combat", []jbEvent{{'L', "", "\x1b[1;32m[3] Your piercing sound does UNBELIEVABLE things to a kydin! [8168]\x1b[0;37m"}}},
		{"line/chat", []jbEvent{{'L', "", "16:58 (Group) Scars: 'neutral paladin is the weakest one from that perspective'"}}},
		{"line/tag-invmon", []jbEvent{{'L', "", "{invmon}2,3194918450,9,-1"}, {'L', "", "{invmon}1,3194918450,9,-1"}}},
		{"bars/idle", []jbEvent{{'R', "", ""}}},
	}
	// a group message, changed and repeated, and a room.info pair from the walk
	for _, ev := range c.sections["fight"] {
		if ev.kind == 'G' && ev.pkg == "group" {
			single = append(single, struct {
				name string
				evs  []jbEvent
			}{"gmcp/group-same", []jbEvent{ev}})
			break
		}
	}
	var groups, rooms []jbEvent
	for _, ev := range c.sections["fight"] {
		if ev.kind == 'G' && ev.pkg == "group" && len(groups) < 2 {
			groups = append(groups, ev)
		}
	}
	for _, ev := range c.sections["walk"] {
		if ev.kind == 'G' && ev.pkg == "room.info" && len(rooms) < 2 {
			rooms = append(rooms, ev)
		}
	}
	if len(groups) == 2 {
		single = append(single, struct {
			name string
			evs  []jbEvent
		}{"gmcp/group-change+bars", []jbEvent{groups[0], {'R', "", ""}, groups[1], {'R', "", ""}}})
	}
	if len(rooms) == 2 {
		single = append(single, struct {
			name string
			evs  []jbEvent
		}{"gmcp/room.info-pair", rooms})
	}
	for _, s := range single {
		evs := s.evs
		b.Run(s.name, func(b *testing.B) {
			r := jbBoot(b)
			r.play(b, evs)
			r.reset(b, s.name)
			n := 0
			for b.Loop() {
				r.play(b, evs)
				n++
				if n%5000 == 0 {
					r.reset(b, s.name)
				}
			}
			r.check(b, s.name)
		})
	}

	// Your Lua alone, called directly
	for _, lc := range []struct {
		name string
		fn   string
		args []any
	}{
		{"lua/search-walk-only", "search", []any{true}},
		{"lua/search-portals", "search", []any{false}},
		{"lua/search-goal", "search_goal", nil},
		{"lua/util-x100", "util", nil},
		{"lua/map-save", "map_save", nil},
		{"lua/map-load", "map_load", nil},
	} {
		b.Run(lc.name, func(b *testing.B) {
			r := jbBoot(b)
			r.call(b, lc.fn, lc.args...)
			r.reset(b, lc.name)
			for b.Loop() {
				r.call(b, lc.fn, lc.args...)
			}
			r.check(b, lc.name)
		})
	}

	// Not timed: what the config did with one pass of the session - a
	// benchmark showing zeros here isn't measuring your config
	b.Run("sanity", func(b *testing.B) {
		r := jbBoot(b)
		r.reset(b, "sanity")
		r.play(b, all)
		r.check(b, "sanity")
		r.host.mu.Lock()
		sends, prints, panes, timers := len(r.host.SendCalls), len(r.host.PrintCalls), len(r.host.PaneCalls), len(r.host.ScheduledTimers)
		for _, p := range r.host.PrintCalls {
			b.Logf("  printed: %s", text.StripANSI(p))
		}
		r.host.mu.Unlock()
		var here string
		_ = r.e.guard(func() error {
			res, _, err := r.e.vm.CallModule("__jitbench", "here", 1)
			if err == nil && len(res) > 0 {
				here = res[0].Str
			}
			return err
		})
		b.Logf("one session: %d events, %d sends, %d prints, %d pane updates, %d timers, mapper room %s",
			len(all), sends, prints, panes, timers, here)
		if sends == 0 || panes == 0 {
			b.Fatal("the config didn't react to the corpus")
		}
		for b.Loop() {
		}
	})

	// Startup: the VM, Rune's core, your init.lua (the map load included),
	// the login messages
	b.Run("boot", func(b *testing.B) {
		dir := os.Getenv("RUNE_BENCH_CONFIG")
		for b.Loop() {
			host := NewMockHost()
			host.GMCPNegotiated = true
			r := &jbRig{NewEngine(host), host, c}
			r.boot(b, dir)
			r.e.Close()
		}
	})
}

