package main

import "core:encoding/json"
import "core:mem"

foreign import storage "storage"

foreign storage {
	load :: proc "c" (buffer: rawptr, capacity: int) -> int ---
	store :: proc "c" (buffer: rawptr, size: int) -> bool ---
}

Browser_Archive :: struct {
	saved: Journal,
	writable: bool,
}

restore_discoveries :: proc() {
	bytes: [4096]byte
	size := load(&bytes, len(bytes))
	ok := size >= 0 && size <= len(bytes)
	if ok && size > 0 {
		flags := json.Unmarshal_Flags{
			.Disallow_Unknown_Fields, .Disallow_Short_Arrays, .Disallow_Integer_Wrap,
		}
		book: Journal
		err := json.unmarshal(bytes[:size], &book, flags = flags)
		ok = err == nil && valid_journal(book)
		if ok {
			web.archive.saved = book
		}
	}
	web.archive.writable = ok
	reset_dive(&web.game, web.archive.saved)
	if !ok {
		notify(&web.game, 49, 420)
	}
}

// Write synchronously only when a discovery changes. The host can reject
// the write if the storage policy or another tab changed the journal.
persist_discoveries :: proc() {
	archive := &web.archive
	book := web.game.book
	if !archive.writable || web.options.replay || archive.saved == book {
		return
	}
	scratch: [32768]byte
	arena: mem.Arena
	mem.arena_init(&arena, scratch[:])
	context.allocator = mem.arena_allocator(&arena)
	context.temp_allocator = context.allocator
	data, err := json.marshal(book)
	if err != nil || !valid_journal(book) || !store(raw_data(data), len(data)) {
		archive.writable = false
		notify(&web.game, 49, 420)
		return
	}
	archive.saved = book
}
