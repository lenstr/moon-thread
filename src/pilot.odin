package main

import "core:math"
import la "core:math/linalg"

// Two journeys through the same simulation with only the player's controls.
// Advancing a waypoint never changes a discovery or an ability.
Demo :: struct {
	deep: bool,
	leg, linger: int,
}

Waypoint :: struct {
	position: V3,
	speed: f32,
	transit: bool,
}

lagoon_route :: proc(g: ^Game) -> Waypoint {
	switch g.demo.leg {
	case 0:
		if !g.lit[.Garden] {
			return {site_goal(g, .Garden), 3.14, false}
		}
		g.demo.leg += 1
		fallthrough
	case 1:
		if !g.lit[.Rings] {
			return {site_goal(g, .Rings), 6.32, false}
		}
		g.demo.leg += 1
		fallthrough
	case 2:
		return {{-59, 18, -79}, 10.6, true}
	case 3:
		return {{28, 15, -32}, 11.6, true}
	case 4:
		if !g.lit[.Turtles] {
			return {site_goal(g, .Turtles), 6.2, false}
		}
		g.demo.leg += 1
		fallthrough
	case 5:
		return {{55, 17, -48}, 9.4, true}
	case 6:
		return {{19, 13, -36}, 9.4, true}
	}
	return {BEACON, 5.4, false}
}

trench_route :: proc(g: ^Game) -> Waypoint {
	switch g.demo.leg {
	case 0:
		return {{-11, 19, -36}, 9.6, true}
	case 1:
		return {{-77, 20, -115}, 11.6, true}
	case 2:
		return {{-99, 5, -140}, 9.1, true}
	case 3:
		if !g.lit[.Spiral] {
			return {chart.conch, 4.9, false}
		}
		g.demo.leg += 1
		fallthrough
	case 4:
		return {{-78, 20, -118}, 10.6, true}
	case 5:
		return {{-4, 17, -145}, 11.6, true}
	case 6:
		if !g.lit[.Chimes] {
			return {site_goal(g, .Chimes), 8.7, false}
		}
		g.demo.leg += 1
		fallthrough
	case 7:
		return {{0, -49, -134}, 8.6, true}
	case 8:
		return {{0, 17, -134}, 10.7, true}
	case 9:
		return {{83, 13, -130}, 11.6, true}
	case 10:
		if !g.lit[.Wreck] {
			return {site_goal(g, .Wreck), 5.7, false}
		}
		g.demo.leg += 1
		fallthrough
	case 11:
		return {{74, 16, -106}, 10.4, true}
	case 12:
		return {{10, 13, -43}, 11.6, true}
	}
	return {BEACON, 6.6, false}
}

pilot :: proc(g: ^Game) -> Input {
	if g.phase == .Waking || g.phase == .Answer {
		return Input{action = g.tick == 206}
	}
	if g.phase == .Home {
		return {}
	}
	w := trench_route(g) if g.demo.deep else lagoon_route(g)
	delta := w.position - g.player
	d := la.length(delta)
	if w.transit && d < 2.45 {
		g.demo.leg += 1
	}
	target_yaw := f32(0)
	view := f32(.115)
	speed := w.speed
	if g.demo.deep || g.demo.leg > 0 {
		target_yaw = math.atan2(-delta.x, -delta.z)
		view = clamp(-math.atan2(delta.y, max(1, la.length(delta.xz))) + .06, -.70, .92)
	} else {
		now := f32(g.tick)
		glance := ease((now - 458) / 85) - ease((now - 619) / 90)
		stop := ease((now - 464) / 32) - ease((now - 619) / 32)
		view -= 0.39 * glance
		speed *= 1 - stop
	}
	input := steer(g, delta, target_yaw, view, speed, 11.6)
	input.dash = g.demo.deep && g.demo.leg == 10 && d < 8 && g.dash == 0
	input.action = !w.transit && d < 2.7 && g.pulse < .45 && (!g.demo.deep || g.demo.leg != 3)
	return input
}

steer :: proc(g: ^Game, delta: V3, target_yaw, view, speed, available: f32) -> Input {
	d := la.length(delta)
	turn := target_yaw - g.yaw
	dyaw := clamp(math.atan2(math.sin(turn), math.cos(turn)), -.037, .037)
	if d < 2.6 {
		dyaw = 0
	}
	look := [2]f32{dyaw, (view - g.pitch) * .046}
	s, c := math.sin(g.yaw + dyaw), math.cos(g.yaw + dyaw)
	local := V3{c * delta.x - s * delta.z, delta.y, s * delta.x + c * delta.z}
	return {
		move = local * (speed / (available * max(1.7, d))),
		look = look,
		fast = true,
	}
}
