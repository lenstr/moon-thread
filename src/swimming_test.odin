#+build !js

package main

import la "core:math/linalg"
import "core:testing"

@(test)
swimmer_banks_then_glides_to_a_stop :: proc(t: ^testing.T) {
	g := wakeup()
	f: Frame
	start: V3
	for i in 1 ..= 486 {
		old := g.heading
		step(&g, swim_manoeuvres(g.tick), false)
		testing.expect(t, abs(g.heading - old) < .16)
		switch i {
		case 250:
			testing.expect(t, abs(g.heading - old) < .06 && g.stroke.lead < -.1)
			testing.expect(t, g.velocity.x > 0 && g.velocity.z < -4)
		case 257:
			testing.expect(t, g.stroke.bank < -.27 && g.stroke.sweep > g.stroke.bank)
			populate_frame(&f, &g, 1280, 720, 0, true)
			testing.expect(t, f.swimmer.x < -.22 && f.tail[12].center.x > .17)
		case 326:
			testing.expect(t, g.velocity.x < 0 && g.heading < 0)
		case 399:
			start = g.player
		case 414:
			testing.expect(t, g.velocity.x < -1 && g.stroke.strength > .1)
		case 486:
			coast := start.x - g.player.x
			testing.expect(t, coast > .8 && coast < 1.1 && g.velocity == {})
			testing.expect(t, abs(g.stroke.bank) < .01 && g.stroke.strength < .01)
		}
	}
}

@(test)
companion_swims_independently_of_the_camera :: proc(t: ^testing.T) {
	g := wakeup()
	for g.tick < 603 {
		step(&g, swim_manoeuvres(g.tick), false)
	}
	still := g
	f: Frame
	near, far := f32(100), f32(0)
	first := g.ray.position
	for _ in 0 ..< 365 {
		step(&g, {look = {.06, 0}}, false)
		step(&still, {}, false)
		testing.expect(t, g.ray == still.ray)
		if g.tick == 700 {
			first = g.ray.position
		}
		if g.tick >= 700 {
			d := la.length(g.ray.position - g.player)
			near, far = min(near, d), max(far, d)
		}
	}
	testing.expect(t, near > 1 && far < 3 && la.length(first - g.ray.position) > 2)
	populate_frame(&f, &g, 1216, 684, 0, true)
	testing.expect(t, actor_position(&f, nil, RAY) == animal_position(&g, .Ray))
	m := Motion{previous = g, valid = true}
	step(&g, {}, false)
	view, _ := sample_motion(&m, &g, .5)
	testing.expect(t, la.length(view.ray.position - (g.ray.position + m.previous.ray.position) * .5) < .00001)
}

@(test)
companion_follows_through_reefs_and_passages :: proc(t: ^testing.T) {
	if !load_test_reef(t) {
		return
	}
	for count, route in ([?]int{3900, 5450, 5400, 816, 840}) {
		g := wakeup()
		g.demo.deep = route == 1
		g.demo.wander = route == 2
		farthest, fastest := f32(0), f32(0)
		worst, inside := 0, 0
		for _ in 0 ..< count {
			prev := g.ray.position
			switch route {
			case 3:
				step(&g, swim_manoeuvres(g.tick), false)
			case 4:
				bedroom_step(&g)
			case:
				step(&g, {}, true)
			}
			gap := la.length(g.ray.position - g.player)
			if gap > farthest {
				farthest, worst = gap, g.tick
			}
			if g.tick == g.passage_tick {
				testing.expect(t, gap < 3)
			} else {
				fastest = max(fastest, la.length(prev - g.ray.position))
			}
			inside += int(blocked(g.ray.position) || g.ray.position.y < floor_y(g.ray.position))
		}
		testing.expectf(t, farthest < 7, "Route %d, gap %.2f at %d", route, farthest, worst)
		testing.expectf(t, fastest < .68, "Route %d, jump %.2f", route, fastest)
		testing.expectf(t, inside == 0, "Route %d, %d ticks inside rock", route, inside)
	}
}
