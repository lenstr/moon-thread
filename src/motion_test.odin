#+build !js

package main

import "core:math"
import la "core:math/linalg"
import "core:testing"

@(test)
motion_samples_are_visual_only :: proc(t: ^testing.T) {
	g := wakeup()
	for _ in 0 ..< 485 {
		step(&g, {}, true)
	}
	motion := Motion{previous = g, valid = true}
	step(&g, {}, true)
	original := g
	view, offset := sample_motion(&motion, &g, .5)
	testing.expect(t, view != &g && offset == -.5 && view.tick == g.tick)
	testing.expect(t, la.length(view.player - (g.player + motion.previous.player) * .5) < 1e-5)
	testing.expect(t, view.player != g.player)
	testing.expect(t, view.school.position[0] != g.school.position[0])
	testing.expect(t, view.book == g.book && view.events == g.events)

	middle, full: Frame
	populate_frame(&middle, view, 1920, 1080, 0, true, offset)
	populate_frame(&full, &g, 1920, 1080, 0, true)
	testing.expect(t, abs(full.eye_time.w - middle.eye_time.w - TICK * .5) < 1e-6)
	testing.expect(t, full.eye_time.xyz != middle.eye_time.xyz)
	testing.expect(t, full.model[HERO] != middle.model[HERO])
	testing.expect(t, full.model[WHALE] != middle.model[WHALE])
	testing.expect(t, g == original)
}

@(test)
motion_handles_phase_wrap_school_recycling_and_passages :: proc(t: ^testing.T) {
	g := wakeup()
	g.tick = 19
	g.school.phase[0] = 2 * math.PI - .1
	g.stroke.phase = 2 * math.PI - .07
	m := Motion{previous = g, valid = true}
	g.tick += 1
	g.school.phase[0] = .1
	g.stroke.phase = .07
	recycled :: LAGOON_SCHOOLS * SCHOOL_SIZE
	g.school.tile[LAGOON_SCHOOLS].x += 39
	g.school.position[recycled].x += 39
	view, offset := sample_motion(&m, &g, .5)
	testing.expect(t, abs(view.school.phase[0] - 2 * math.PI) < 1e-5)
	testing.expect(t, abs(view.stroke.phase - 2 * math.PI) < 1e-5)
	testing.expect(t, view.school.position[recycled] == g.school.position[recycled])
	g.map_open = true
	view, offset = sample_motion(&m, &g, .5)
	testing.expect(t, view == &g && offset == 0)
	g.map_open = false
	g.player = chart.passages[1]
	view, offset = sample_motion(&m, &g, .5)
	testing.expect(t, view == &g && offset == 0)
}
