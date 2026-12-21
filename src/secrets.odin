package main

import "core:math"
import la "core:math/linalg"

// High over the lagoon at the beginning of the orbit, then down into the
// trench behind the aqueduct. The visual pose and the encounter share a path.
leviathan_pose :: proc(t: f32) -> (p: V3, yaw, pitch: f32) {
	angle := (t - 17.65) * .064
	s, c := math.sin(angle), math.cos(angle)
	depth := .5 - .5 * c
	p = {-33 * s, 10.8 + .6 * math.sin(t * .62) - 48 * depth * depth * depth, -96 + 52 * c}
	dy := .372 * math.cos(.62 * t) - 4.608 * depth * depth * s
	speed := V3{-2.112 * c, dy, -3.328 * s}
	yaw = math.atan2(-speed.x, -speed.z)
	pitch = math.atan2(dy, la.length(speed.xz))
	return
}

WEAVERS :: 4
