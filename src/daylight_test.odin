#+build !js

package main

import "core:testing"
import la "core:math/linalg"

@(test)
four_minutes_return_the_same_sky :: proc(t: ^testing.T) {
	g := wakeup()
	testing.expect(t, DAY_TICKS == 14400)
	previous := daylight(0)
	for i in 0 ..= DAY_TICKS {
		g.tick = i
		phase := solar_phase(&g)
		light := daylight(phase)
		testing.expect(t, phase >= 0 && phase < 1)
		testing.expect(t, abs(la.length(light.source.xyz) - 1) < .00001)
		testing.expect(t, light.source.y > .38)
		testing.expect(t, la.length(light.source - previous.source) < .003)
		testing.expect(t, la.length(light.beam - previous.beam) < .004)
		previous = light
	}
	testing.expect(t, previous == daylight(0) && solar_phase(&g) == 0)
	testing.expect(t, daylight(.25).surface == SUNSET.surface)
	testing.expect(t, daylight(.50).source.w == 1)
	testing.expect(t, daylight(.75).surface == DAWN.surface)
	testing.expect(t, daylight(solar_phase(&g, -.5)) == daylight(0))
}

@(test)
switching_light_only_advances_the_sky :: proc(t: ^testing.T) {
	if !load_test_reef(t) {
		return
	}
	s := Session{game = wakeup()}
	g := &s.game
	step(g, {ride = true}, false)
	normal := g^
	for night in ([?]bool{true, false, true}) {
		_ = press_key(&s, .N, false, false)
		start := g.tick
		for i in 0 ..< SKIP_TICKS {
			if i == 16 {
				_ = press_key(&s, .N, false, false)
				testing.expect(t, g.sky.until == start + SKIP_TICKS)
			}
			step(g, {}, false)
			step(&normal, {}, false)
		}
		testing.expect(t, is_night(g) == night && g.riding)
		testing.expect(t, solar_phase(g) == (.5 if night else 0))
		normal.sky = g.sky
		testing.expect(t, normal == g^)
		step(g, {}, false)
		step(&normal, {}, false)
		testing.expect(t, solar_phase(g) > (.5 if night else 0))
	}
	phase := solar_phase(g)
	toggle_lens(&s)
	for _ in 0 ..< 20 {
		step(g, {}, false)
	}
	f: Frame
	populate_frame(&f, g, 1280, 720, 0, true)
	testing.expect(t, f.sky == daylight(phase) && solar_phase(g) == phase)
	toggle_lens(&s)
	_ = press_key(&s, .TAB, false, false)
	keys: [512]bool
	testing.expect(t, advance_session(&s, &keys[0], .1, true, true) == 0)
	testing.expect(t, solar_phase(g) == phase)
	_ = press_key(&s, .ESCAPE, false, false)
	_ = press_key(&s, .R, false, false)
	testing.expect(t, g.sky == {} && solar_phase(g) == 0)
}
