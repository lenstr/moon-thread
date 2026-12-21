package main

import "core:encoding/json"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import sdl "deps:sdl3"

// The archive contains only discoveries, never an in-flight dash, camera,
// scripted playback or incomplete escort. The next dive begins at the shell.
Archive :: struct {
	path, pending: string,
	saved: Journal,
	writable: bool,
}

valid_journal :: proc(snapshot: Journal) -> bool {
	book := snapshot
	if book.color < 0 || book.color > WEAVERS || book.color > 0 && !book.dyes[book.color-1] {
		return false
	}
	if (tally(book.linked[:]) == STITCHES) != book.lit[.Garden] ||
	   (tally(book.gates[:]) == GATE_COUNT) != book.lit[.Rings] ||
	   (tally(book.seals[:]) == NOTES) != book.lit[.Wreck] {
		return false
	}
	total := 0
	for lit in book.lit {
		total += int(lit)
	}
	return !book.beacon_lit || total >= LIGHTS_NEEDED
}

read_journal :: proc(path: string) -> (book: Journal, ok: bool) {
	if !os.exists(path) {
		return {}, true
	}
	bytes, err := os.read_entire_file(path, context.allocator)
	if err != nil {
		return {}, false
	}
	defer delete(bytes)
	if json.unmarshal(bytes, &book) != nil || !valid_journal(book) {
		return {}, false
	}
	return book, true
}

open_archive :: proc() -> Archive {
	dir := sdl.GetPrefPath(nil, "Moon Thread")
	if dir == nil {
		return {}
	}
	defer sdl.free(dir)
	path := strings.concatenate({string(cstring(dir)), "atlas-v1.json"})
	pending := strings.concatenate({path, ".pending"})
	book, ok := read_journal(path)
	return Archive{path, pending, book, ok}
}

close_archive :: proc(a: ^Archive) {
	delete(a.path)
	delete(a.pending)
}

save_journal :: proc(a: ^Archive, book: Journal) -> bool {
	if !a.writable || !valid_journal(book) {
		return false
	}
	if a.saved == book {
		return true
	}
	// Encoding happens in a bounded arena between frames, only on discovery.
	scratch: [32768]byte
	arena: mem.Arena
	mem.arena_init(&arena, scratch[:])
	context.allocator = mem.arena_allocator(&arena)
	context.temp_allocator = context.allocator
	data, err := json.marshal(book)
	if err != nil || os.write_entire_file(a.pending, data) != nil || os.rename(a.pending, a.path) != nil {
		fmt.eprintln("Could not save the Moon Thread atlas.")
		a.writable = false
		return false
	}
	a.saved = book
	return true
}

reset_dive :: proc(g: ^Game, book: Journal) {
	// R passes g.book itself. Copy it before replacing the entire game.
	saved := book
	g^ = wakeup()
	g.book = saved
	if saved != {} {
		if saved.lit[.Turtles] {
			g.child_pos = chart.mother + V3{4.6, 0, 0}
		}
		g.phase = .Answer
		g.pickup_tick = 1
		cast_spell(g)
		notify(g, 47)
	}
}
