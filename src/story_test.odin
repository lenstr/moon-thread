#+build !js

package main

import "core:os"
import "core:testing"
import "gpu"

@(test)
contact_names_and_stories_use_the_same_speaker :: proc(t: ^testing.T) {
	s := Session{game = wakeup()}
	g := &s.game
	g.encounter.actor = RAY
	screen := Screen{subject = {100, 100, 50, 50}}
	screen.hits[.Listen] = {60, 35, 130, 45}
	handled, _ := interface_at(&screen, &s, {114, 110})
	testing.expect(t, handled && g.story.actor == RAY && speaker(g) == 1 + int(Animal.Ray))
	testing.expect(t, g.met[int(Animal.Ray)] && tally(g.met[:]) == 1)
	book := g.book
	g.encounter.actor = WHALE
	testing.expect(t, g.story.actor == RAY)
	testing.expect(t, press_key(&s, .ESCAPE, false, false) == .None)
	testing.expect(t, speaker(g) == 0 && g.book == book)
	g.encounter.actor = RAY
	handled, _ = interface_at(&screen, &s, {103, 55})
	testing.expect(t, handled && g.story.actor == RAY && g.book == book)
	_ = press_key(&s, .L, false, false)
	_ = press_key(&s, .B, false, false)
	testing.expect(t, speaker(g) == 0 && g.lens.phase != .Closed)
	_ = press_key(&s, .L, false, false)
	_ = press_key(&s, .B, false, false)
	testing.expect(t, g.story.actor == RAY)
	_ = press_key(&s, .TAB, false, false)
	testing.expect(t, speaker(g) == 0 && g.map_open && g.book == book)
	reset_dive(g, g.book)
	testing.expect(t, g.phase == .Waking && g.book == book && g.encounter == {})
}

@(test)
animal_speech_ends_without_pausing_the_dive :: proc(t: ^testing.T) {
	g := wakeup()
	for g.tick < 80 {
		step(&g, {}, false)
	}
	g.encounter.actor = RAY
	toggle_story(&g)
	begin := g.tick
	g.voice_tick = begin + 2
	for _ in 1 ..< STORY_TICKS {
		g.events = {}
		step(&g, {}, false)
		testing.expect(t, .Voice not_in g.events && speaker(&g) != 0)
	}
	step(&g, {}, false)
	testing.expect(t, g.tick == begin + STORY_TICKS && speaker(&g) == 0)
}

@(test)
subtitles_wrap_on_words_even_if_the_space_overflows :: proc(t: ^testing.T) {
	r: gpu.Renderer
	p := &r.overlay
	p.em = 1
	p.glyphs['?'].advance = 1
	lines, n, longest := caption_lines(p, "Раз два три", 1, 3)
	testing.expect(t, n == 3 && longest == 3)
	testing.expect(t, lines[0] == "Раз" && lines[1] == "два" && lines[2] == "три")

	bytes, err := os.read_entire_file("assets/interface.atlas", context.allocator)
	if !testing.expect(t, err == nil) {
		return
	}
	defer delete(bytes)
	_, _, end := gpu.read_overlay_metrics(&r, bytes)
	if !testing.expect(t, end > 0) {
		return
	}
	for entry in ANIMALS {
		for size in ([?][2]f32{{21, 638}, {16, 266}, {14, 224}, {14, 158}}) {
			em, limit := size.x, size.y
			rows, count, actual := caption_lines(p, entry.story, em, limit)
			testing.expectf(t, actual <= limit + .01, "%v: %v at width %v", entry.name, actual, limit)
			cursor := 0
			for row in rows[:count] {
				testing.expect(t, len(row) > 0 && entry.story[cursor:cursor + len(row)] == row)
				cursor += len(row) + 1
			}
			testing.expect(t, cursor == len(entry.story) + 1)
		}
	}
}

@(test)
mac_narration_uses_every_clip_and_can_restart_between_frames :: proc(t: ^testing.T) {
	m: Mixer
	defer stop_sound(&m)
	if !testing.expect(t, load_clips(&m)) {
		return
	}
	for clip in m.stories {
		n := len(clip.samples)
		testing.expect(t, n > 22050 && n <= STORY_TICKS * 22050 / TICK_HZ)
	}
	g := wakeup()
	g.encounter.actor = RAY
	toggle_story(&g)
	play_events(&m, {.Voice})
	sync_story(&m, &g)
	testing.expect(t, !m.voices[2].playing)
	mix_samples(&m)
	first := m.out
	testing.expect(t, m.narration_cursor == len(m.out) && m.duck > 0)
	sync_story(&m, &g)
	mix_samples(&m)
	testing.expect(t, m.narration_cursor == 2 * len(m.out) && m.duck == 1)
	toggle_story(&g)
	toggle_story(&g)
	sync_story(&m, &g)
	testing.expect(t, m.narration_cursor == 0 && m.narrator == 1 + int(Animal.Ray))
	m.muted = true
	mix_samples(&m)
	testing.expect(t, m.out == {} && first != {})
	m.muted = false
	toggle_story(&g)
	sync_story(&m, &g)
	for _ in 0 ..< 14 {
		mix_samples(&m)
	}
	testing.expect(t, m.duck == 0 && m.narrator == 0)
	reset_mix(&m)
	testing.expect(t, m.narration_cursor == 0)
}
