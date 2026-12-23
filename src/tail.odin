package main

import "core:math"
import la "core:math/linalg"

// The mesh runs down -Y in metres. Eight intervals from the skirt to the
// pearl cuff, then four for the two lobes. Keep the centreline inextensible.
TAIL_SPACING :: 0.1
TAIL_RINGS :: 13

Tail_Ring :: struct {
	center, across, depth: V4,
}

Stroke :: struct {
	strength, phase, pitch: f32,
	turn, bank, lead, sweep: f32,
	thrust, speed: f32,
	drift: V3,
}

// Steering acts on the swimmer's momentum. Coasting decays more slowly
// than braking, with stronger drag at sprint and dash speeds.
steer_swimmer :: proc(g: ^Game, target, control: V3) {
	move := control
	stroke := &g.stroke
	speed := la.length(g.velocity)
	response := f32(.116)
	if g.dash > 0 {
		response = .61
		move = g.direction
	} else if la.length(move) < .02 {
		response = .083 + .069 * ease((speed - 4.5) / 8)
	} else if la.dot(target, g.velocity) < 0 {
		response = .159
	} else if speed < 1 {
		response = .145
	}
	g.velocity += (target - g.velocity) * response
	if target == {} && la.length(g.velocity) < .025 {
		g.velocity = {}
	}

	// Build angular velocity before rotating. On a U-turn keep the
	// direction already chosen when the input straddles the angle seam.
	error := f32(0)
	if la.length(move.xz) > .05 {
		error = math.atan2(-move.x, -move.z) - g.heading
	} else if g.phase == .Swim && g.tick - g.swim_tick < 96 {
		error = -g.heading
	}
	error = math.atan2(math.sin(error), math.cos(error))
	if abs(error) > 3 && abs(stroke.turn) > .01 && error * stroke.turn < 0 {
		error += 2 * math.PI if stroke.turn > 0 else -2 * math.PI
	}
	rate := clamp(error * .175, -.158, .158)
	stroke.turn += (rate - stroke.turn) * .32
	g.heading += stroke.turn
	activity := ease(speed / 3)
	stroke.lead += (clamp(error, -.54, .54) * activity - stroke.lead) * .29
	stroke.bank += (stroke.turn * 4.25 * activity - stroke.bank) * .21
	stroke.sweep += (stroke.bank - stroke.sweep) * .14
}

// Keep the beat continuous when a dash or a current changes speed. Unfurl
// over several simulation ticks even if Lumi starts a dash from rest.
advance_stroke :: proc(g: ^Game) {
	stroke := &g.stroke
	speed := la.length(g.velocity)
	target := ease((speed - .35) / 4.85)
	stroke.strength += clamp((target - stroke.strength) * .18, -.053, .079)
	stroke.thrust += (clamp((speed - stroke.speed) * 2.4, -1, 1) - stroke.thrust) * .20
	stroke.speed = speed
	// A short follow-through of the camera boom without rotating the view.
	wake := g.velocity * min(.051, .56 / max(.1, speed))
	stroke.drift += (wake - stroke.drift) * .115
	tempo := 6.5 + 2.8 * ease((speed - 5.2) / 6.4)
	stroke.phase += tempo * TICK
	if stroke.phase >= 2 * math.PI {
		stroke.phase -= 2 * math.PI
	}
	tilt := clamp(g.velocity.y * .12 - la.length(g.velocity.xz) * .125, -1.02, .44)
	tilt += stroke.strength * .095 * math.sin(stroke.phase) - .22 * stroke.thrust
	stroke.pitch += (tilt - stroke.pitch) * .16
}

pose_tail :: proc(f: ^Frame, stroke: Stroke = {}) {
	time := f.eye_time.w
	ride := f.gifts.y
	swim := stroke.strength
	dash := math.sin(f.travel.z * math.PI)
	// When hovering the tail curls out to Lumi's right. Underway the
	// bending plane turns aft and the flukes spread horizontally.
	bearing := math.lerp(.36 + .10 * math.sin(time * 1.86), 1.48, swim)
	bearing = math.lerp(bearing, .65, ride)
	bearing = math.lerp(bearing, -1.32, f.bedtime.w)
	side, back := math.cos(bearing), math.sin(bearing)
	outward := V3{side, 0, back}
	up := V3{0, 1, 0}
	center := V3{0, -.46, .025}
	previous := -up
	for &ring, i in f.tail {
		distance := f32(i) * TAIL_SPACING
		trunk := min(1, distance / .80)
		fan := max(0, (distance - .80) / .40)
		wave := math.sin(time * 2.45 - distance * 3.9)
		curl := 2.04 * trunk - .07 * fan + .13 * wave * distance
		beat := math.sin(stroke.phase - distance * 4.8)
		kick := .73 * trunk + .20 * fan + (.54 + .23 * dash) * beat * distance
		bend := math.lerp(curl, kick, swim)
		bend = math.lerp(bend, 2.20 * trunk - .20 * fan + .07 * wave * distance, ride)
		bend = math.lerp(bend, .46 * trunk + .28 * fan + .045 * wave, f.bedtime.w)
		s, c := math.sin(bend), math.cos(bend)
		direction := outward * s - up * c
		normal := outward * c + up * s
		// The cuff follows the hips and the flukes follow the cuff.
		// Rotate the full local frame so scales keep their spacing.
		trail := math.lerp(stroke.bank, stroke.sweep, distance / 1.2)
		swing := -trail * 2.1 * distance * (1 - ride) * (1 - f.bedtime.w)
		sn, cs := math.sin(swing), math.cos(swing)
		direction.xz = {direction.x * cs + direction.z * sn, direction.z * cs - direction.x * sn}
		normal.xz = {normal.x * cs + normal.z * sn, normal.z * cs - normal.x * sn}
		cross := la.cross(normal, direction)
		if i > 0 {
			center += la.normalize(direction + previous) * TAIL_SPACING
		}
		previous = direction
		ring.center.xyz = center
		ring.across.xyz = normal * side + cross * back
		ring.depth.xyz = normal * back - cross * side
	}
}
