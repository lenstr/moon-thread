#+build !js

package main

import "core:testing"

@(test)
swim_home_and_wake_at_sunrise :: proc(t: ^testing.T) {
	if !load_test_reef(t) {
		return
	}
	s := Session{game = wakeup()}
	g := &s.game
	g.map_open = true
	atlas_key(g, .LEFT)
	atlas_key(g, .RETURN)
	testing.expect(t, !g.map_open && g.pin == BED_PIN)
	for g.player.x > -15.05 && g.tick < 400 {
		step(g, {move = {-1, 0, 0}}, false)
	}
	for _ in 0 ..< 20 {
		step(g, {}, false)
	}
	for g.player.z > -7.46 && g.tick < 600 {
		step(g, {move = {0, 0, -1}}, false)
	}
	for _ in 0 ..< 20 {
		step(g, {}, false)
	}
	testing.expectf(t, prompt(g) == 176, "Cannot enter from %v", g.player)
	book := g.book
	step(g, {action = true}, false)
	testing.expect(t, g.rest.active && g.pin == 0 && prompt(g) == 177)
	spot := g.player
	first := g.tick
	for _ in 0 ..< 120 {
		step(g, {move = {1, 0, 0}, ride = true}, false)
	}
	testing.expect(t, g.player == spot && !g.riding && is_night(g) && prompt(g) == 178)
	for key in ([?]Key{.N, .V, .L}) {
		press_key(&s, key, false, false)
	}
	testing.expect(t, g.sky == {} && !s.input.ride && g.lens.phase == .Closed)
	testing.expect(t, press_key(&s, .ESCAPE, false, false) == .Pause)
	for size in ([?][2]u32{{1216, 684}, {390, 844}, {640, 280}}) {
		f: Frame
		populate_frame(&f, g, size.x, size.y, 0, true)
		testing.expect(t, f.bedtime.w == 1)
		for point in ([?]V3{f.hero.xyz, f.star.xyz}) {
			clip := f.world_clip * V4{point.x, point.y, point.z, 1}
			testing.expect(t, clip.w > 0 && abs(clip.x) < .9 * clip.w && abs(clip.y) < .9 * clip.w)
		}
	}
	for _ in 120 ..< REST_TICKS - 1 {
		step(g, {}, false)
	}
	testing.expect(t, g.rest.active)
	step(g, {}, false)
	testing.expect(t, g.tick == first + REST_TICKS && !g.rest.active && prompt(g) == 180)
	testing.expect(t, g.player == spot && g.book == book && solar_phase(g) == .8)
	for _ in 0 ..< 30 {
		step(g, {move = {0, 0, 1}}, false)
	}
	testing.expect(t, g.player.z > spot.z + 1 && solar_phase(g) > .8)
}

@(test)
early_sunrise_keeps_discoveries_and_releases_the_manta :: proc(t: ^testing.T) {
	if !load_test_reef(t) {
		return
	}
	for time in ([?]int{30, DAY_TICKS / 3, DAY_TICKS * 2 / 3, MORNING}) {
		g := wakeup()
		g.phase = .Swim
		g.tick = time
		g.lanterns[0] = true
		g.pearls[0] = true
		g.player = chart.city.bed + V3{0, -1, 2}
		testing.expect(t, !by_bed(&g))
		g.player = chart.city.bed + V3{0, 1.48, 2}
		g.riding = true
		g.mount = 1
		book := g.book
		step(&g, {action = true}, false)
		testing.expect(t, g.rest.active && !g.riding)
		for _ in 0 ..< SETTLE {
			step(&g, {}, false)
		}
		testing.expect(t, is_night(&g) && g.mount == 0)
		night := solar_phase(&g)
		step(&g, {action = true}, false)
		testing.expect(t, prompt(&g) == 179 && solar_phase(&g) == night)
		for _ in DAWN_START ..< REST_TICKS {
			step(&g, {}, false)
		}
		testing.expect(t, !g.rest.active && solar_phase(&g) == .8)
		testing.expect(t, g.book == book)
	}
}
