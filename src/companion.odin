package main

import "core:math"
import la "core:math/linalg"

// The little ray swims in world space. Only a deliberate call from the
// atlas asks it to come into the camera's field of view.
Companion :: struct {
	position, velocity: V3,
	yaw, pitch, bank: f32,
	orbit, beat: f32,
}

ray_goal :: proc(g: ^Game, time: f32) -> V3 {
	ray := &g.ray
	tide := math.sin(1.43 * time)
	bob := .14 * math.sin(2.55 * time)
	if g.phase == .Waking || g.phase == .Answer {
		return {1.02 + .11 * tide, 1.24 + bob, .52 + .08 * math.sin(time * 1.7)}
	}
	if g.rest.active {
		return chart.city.bed + V3{1.62, 1.47 + bob, -.84}
	}
	// Drift around Lumi at rest. On the first few strokes join the
	// nearer flank instead of cutting through her to regain the right.
	speed := la.length(g.velocity.xz)
	running := ease((speed - .3) / 3.2)
	angle := ray.orbit
	side := V3{math.cos(g.heading), 0, -math.sin(g.heading)}
	if la.dot(ray.position - g.player, side) < 0 {
		side = -side
	}
	if g.guide.tracked == .Ray && (g.pin == ANIMAL_PIN || g.guide.arrival > g.tick) {
		side = {math.cos(g.yaw), 0, -math.sin(g.yaw)}
		return g.player + side * 1.6 + V3{-.46 * side.z, .16 + bob, .46 * side.x}
	}
	loop := V3{math.cos(angle), 0, -math.sin(angle)} * (1.72 + .26 * tide)
	forward := V3{-math.sin(g.heading), 0, -math.cos(g.heading)}
	flank := side * (1.63 + .41 * tide) + forward * (.83 + 1.04 * math.sin(time * 1.87))
	goal := g.player + math.lerp(loop, flank, running)
	goal.y += .26 + .41 * math.sin(time * 1.22) + bob + g.mount * .56
	return ray_at_encounter(g, goal, side)
}

// Find a clear place on this side of the reef. When an arch is too narrow
// for two, let the ray take the gap behind Lumi.
ray_clearance :: proc(origin, goal: V3) -> V3 {
	point := goal
	point.y = clamp(point.y, floor_y(point) + .57, SURFACE_Y - .38)
	return line_of_sight(origin, point, .42)
}

advance_companion :: proc(g: ^Game) {
	ray := &g.ray
	t := f32(g.tick) * TICK
	speed := la.length(g.velocity)
	if speed > 1 {
		arm := ray.position - g.player
		ray.orbit = math.atan2(-arm.z, arm.x)
	} else if g.tick > g.swim_tick + 100 && g.phase != .Waking && g.phase != .Answer {
		ray.orbit += TICK * (.93 + .23 * math.sin(t))
	}
	goal := ray_goal(g, t)
	if g.phase != .Waking && g.phase != .Answer {
		goal = ray_clearance(g.player, goal)
	}
	if g.passage_tick == g.tick {
		ray.position = goal
		ray.velocity = {}
		ray.yaw = g.heading
	}
	arm := ray.position - g.player
	distance := la.length(arm)
	if distance > 4.5 {
		goal = math.lerp(goal, g.player, ease((distance - 4.5) / 3))
	}
	// Damped pursuit allows the ray to fall behind on a dash and coast
	// past at the end. The stroke quickens while it catches up.
	pace := ease((distance - 2) / 2.8)
	wanted := (goal - ray.position) * (3.45 + 3.6 * pace) + g.velocity * .67
	if distance < 1.22 && distance > .001 {
		wanted += arm * ((1.22 - distance) * 18 / distance)
	}
	wanted *= min(1, (14 + 24 * pace) / max(.01, la.length(wanted)))
	ray.velocity += (wanted - ray.velocity) * (.105 + .11 * pace)
	swim_companion(g)
	orient_companion(g, t, pace)
}

swim_companion :: proc(g: ^Game) {
	ray := &g.ray
	next := ray.position + ray.velocity * TICK
	clear := line_of_sight(ray.position, next, .13)
	if clear != next {
		// Slide along a wall instead of ramming the same voxel on every beat.
		ray.velocity = (g.player - ray.position) * 3
		clear = ray.position
		for i in 0 ..< 3 {
			test := clear
			test[i] += clamp(ray.velocity[i] * TICK, -.13, .13)
			clear = line_of_sight(clear, test, .13)
		}
		ray.velocity = (clear - ray.position) * TICK_HZ
	}
	ray.position = clear
}

orient_companion :: proc(g: ^Game, t, pace: f32) {
	ray := &g.ray
	swim := la.length(ray.velocity)
	ray.beat += TICK * (4.4 + 3.5 * ease(swim / 10) + 2.2 * pace)
	if ray.beat >= 2 * math.PI {
		ray.beat -= 2 * math.PI
	}
	aim := ray.velocity
	if g.phase == .Waking || g.phase == .Answer {
		aim = {-.48 + .09 * math.sin(t), .08 * math.sin(t * 3.2), 1}
	} else if g.guide.tracked == .Ray && g.guide.arrival > g.tick {
		aim = {math.sin(g.yaw), .06, math.cos(g.yaw)}
	} else if g.rest.active || swim < .3 {
		aim = g.player - ray.position
	}
	delta := math.atan2(-aim.x, -aim.z) - ray.yaw
	turn := clamp(math.atan2(math.sin(delta), math.cos(delta)) * .16, -.128, .128)
	ray.yaw += turn
	ray.bank += (turn * 4.2 - ray.bank) * .17
	slope := math.atan2(aim.y, max(.5, la.length(aim.xz)))
	ray.pitch += (clamp(slope, -.7, .7) - ray.pitch) * .115
}
