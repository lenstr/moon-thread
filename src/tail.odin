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
}

// Keep the beat continuous when a dash or a current changes speed. Unfurl
// over several simulation ticks even if Lumi starts a dash from rest.
advance_stroke :: proc(g: ^Game) {
	stroke := &g.stroke
	speed := la.length(g.velocity)
	target := ease((speed - .35) / 4.85)
	stroke.strength += clamp(target - stroke.strength, -.068, .082)
	tempo := 6.5 + 2.8 * ease((speed - 5.2) / 6.4)
	stroke.phase += tempo * TICK
	if stroke.phase >= 2 * math.PI {
		stroke.phase -= 2 * math.PI
	}
	tilt := clamp(g.velocity.y * .09 - la.length(g.velocity.xz) * .115, -.75, .45)
	stroke.pitch += clamp(tilt - stroke.pitch, -.09, .09)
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
	lateral := V3{-back, 0, side}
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
		if i > 0 {
			center += la.normalize(direction + previous) * TAIL_SPACING
		}
		previous = direction
		normal := outward * c + up * s
		ring.center.xyz = center
		ring.across.xyz = normal * side - lateral * back
		ring.depth.xyz = normal * back + lateral * side
	}
}
