package main

import "core:math"
import la "core:math/linalg"

// Three journeys through the same simulation with only the player's controls.
// Advancing a waypoint never changes a discovery or an ability.
Demo :: struct {
	deep, wander: bool,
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
			// Leave room for the glide between dashes through the wreck.
			return {site_goal(g, .Wreck), 4.55, false}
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
	if g.demo.wander {
		return wander(g)
	}
	w := trench_route(g) if g.demo.deep else lagoon_route(g)
	delta := w.position - g.player
	d := la.length(delta)
	if w.transit && d < 2.45 {
		g.demo.leg += 1
	}
	target_yaw := f32(0)
	view := f32(.115)
	zoom := f32(0)
	speed := w.speed
	if g.demo.deep || g.demo.leg > 0 {
		target_yaw = math.atan2(-delta.x, -delta.z)
		view = clamp(-math.atan2(delta.y, max(1, la.length(delta.xz))) + .06, -.70, .92)
	} else {
		now := f32(g.tick)
		glance := ease((now - 458) / 85) - ease((now - 619) / 90)
		stop := ease((now - 464) / 32) - ease((now - 619) / 32)
		// Watch both halves of the duet before catching up with the whale.
		duet := ease((now - 212) / 69) - ease((now - 355) / 75)
		zoom = g.radius - (3.8 - 1.26 * duet)
		view -= .09 * duet + .39 * glance
		if !g.linked[0] {
			speed = 10.1 * ease((now - 352) / 27)
		}
		speed *= 1 - stop
	}
	input := steer(g, delta, target_yaw, view, speed, 11.6)
	input.zoom = zoom
	input.dash = g.demo.deep && g.demo.leg == 10 && d < 8 && g.dash == 0
	input.action = !w.transit && d < 2.7 && g.pulse < .45 && (!g.demo.deep || g.demo.leg != 3)
	if !g.demo.deep && g.tick == g.swim_tick + 33 && can_call_mermaids(g) {
		input.action = true
	}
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

Visit :: struct {
	point: V3,
	speed: f32,
	wait: int,
	press: enum {None, Magic, Ride},
}

// This journey points away from the beacon. It uses only free exploration,
// including riding through a portal, diving into the cave and playing the harp.
TRIP := [?]Visit{
	{{-2.7, 2.4, 6.7}, 3.2, 0, .None},
	{{-1, 6, 17}, 5.3, 0, .None},
	{{-4, 5, 31}, 7.3, 0, .None},
	{{-36, 15, 28}, 9.2, 0, .None},
	{{-61, 16, 5}, 10.1, 0, .None},
	{{-73, 8, 7}, 6.7, 0, .None},
	{{-80, 4, 16}, 4.2, 95, .Ride},
	{{-61, 19, 8}, 8.3, 0, .None},
	{{-77, 13, 45}, 14.8, 24, .Magic},
	{{-42, 22, 52}, 16.4, 0, .None},
	{{-39, -4, 61}, 9.3, 0, .None},
	{{-19, 18, 59}, 10.8, 0, .None},
	{{3, 17, 58}, 10.9, 0, .None},
	{{4, 12, 69}, 6.9, 36, .Magic},
	{{6, 19, -230}, 8.3, 0, .None},
	{{26, 12, -230}, 12.5, 0, .None},
	{{26, -21, -220}, 10.9, 0, .Ride},
	{{26, -21, -201}, 6.1, 39, .Magic},
	{{26, -24, -182}, 5.2, 0, .None},
	{{26, 15, -165}, 10.6, 0, .Ride},
	{{86, 20, -151}, 16.9, 0, .None},
	{{113, 15, -122}, 13.2, 0, .None},
	{{122, 4, -94}, 9.2, 0, .Ride},
	{{104, 4, -94}, 4.6, 0, .None},
	{{93, 13, -71}, 6.4, 0, .Ride},
	{{73, 21, -58}, 13.8, 0, .None},
	{{72, 10, -58}, 7.8, 0, .None},
	{{72, 21, -58}, 8.5, 0, .None},
	{{39, 17, -48}, 13.5, 0, .None},
}

wander :: proc(g: ^Game) -> Input {
	if g.demo.leg >= len(TRIP) {
		return {}
	}
	w := TRIP[g.demo.leg]
	delta := w.point - g.player
	yaw := math.atan2(-delta.x, -delta.z)
	view := clamp(-math.atan2(delta.y, max(1, la.length(delta.xz))) + .12, -.58, .92)
	available := f32(18.6) if g.riding else f32(11.6)
	input := steer(g, delta, yaw, view, w.speed, available)
	if g.demo.linger > 0 || la.length(delta) < 1.18 {
		if g.demo.linger < w.wait {
			g.demo.linger += 1
			return {}
		}
		input.ride = w.press == .Ride
		input.action = w.press == .Magic
		g.demo.leg += 1
		g.demo.linger = 0
	}
	return input
}
