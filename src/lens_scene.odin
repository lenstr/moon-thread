package main

import "core:math"
import la "core:math/linalg"
import "gpu"

// Use a close-up over the lagoon so that even a dive inside a grotto has
// an unobstructed view. The actor matrices belong only to this frame.
lens_frame :: proc(
	f: ^Frame, g: ^Game, width, height: u32, offset: f32, mobile: bool, wild: ^gpu.Wild_Poses,
) {
	f^ = {}
	if wild != nil {
		wild^ = {}
	}
	q := &g.lens
	age := max(0, f32(q.ticks) + offset)
	t := age * TICK
	aspect := f32(width) / f32(height)
	tall := ease((1.13 - aspect) / .55)
	span := max(1.70, 1.81 / aspect)
	eye := V3{0, 10.2, -4}
	plane := eye - V3{0, 0, 5}
	make_camera(f, eye, plane, width, height, 2 * math.atan(span / 5), t + 2.4)
	f.sky = daylight(solar_phase(g))
	f.light_clip = shadow_camera(plane, f.sky.source.xyz)
	f.model[0] = transform({}, 0)
	f.atlas.w = f32(g.color)
	f.accents.w = f32(gpu.ray_spacing(width, height, mobile))

	arrive := ease(age / ARRIVAL_TICKS)
	bye := max(0, age - f32(q.departure)) if q.phase == .Leaving else f32(0)
	turn := ease((bye - 24) / 42)
	leave := ease((bye - 44) / 96)
	lower := ease((bye - 94) / (FAREWELL_TICKS - 94))
	// The ring rises from the wand hand and remains perpendicular to
	// the view. Lift the tail above the answers while keeping the glass
	// below the clue. On tall screens the cards occupy three rows.
	lift := .135 + .40 * ease((.84 - aspect) / .28)
	p := plane + V3{-.78 + tall * .135, .155 - tall * .57 + lift + .034 * math.sin(t * 1.9), 0}
	f.model[HERO] = transform(p, -2.22 + .066 * math.sin(t), .068 + .045 * tall)
	f.hero = {p.x, p.y, p.z, 2}
	pose_tail(f)
	hand := (f.model[HERO] * V4{.363, -.285, -.184, 1}).xyz
	angle := .15 + .43 * tall + .029 * math.sin(1.82 * t) - .81 * (1 - arrive) - .57 * lower
	raised := (1 + .075 * tall) * (.36 + .64 * arrive)
	scale := raised * (1 - .80 * lower)
	f.model[LENS] = la.matrix4_translate_f32(hand) *
	                la.matrix4_rotate_f32(angle, {0, 0, 1}) *
	                la.matrix4_scale_f32({scale, scale, scale})
	center := f.model[LENS] * V4{1.36, 0, 0, 1}
	clip := f.world_clip * center
	f.lens = {
		.5 + .5 * clip.x / clip.w, .5 - .5 * clip.y / clip.w,
		.698 * scale / (2 * clip.w * f.forward.w), ease(bye / 12) * (1 - leave),
	}
	f.star = {center.x, center.y + .51, center.z + .08, 0}
	// A short shower of sparks uses the same quads as the wand spell.
	f.motion = {center.x, center.y, center.z + .17, min(1, bye / 74)}
	// Keep the swimmer centred behind the glass while it bobs. It turns
	// towards open water and actually swims beyond the edge on a win.
	depth := f32(6.15)
	behind := depth / clip.w
	animal := eye + (center.xyz - eye) * behind
	animal.x += (1 - arrive) * (span * aspect * 1.28 + 1.45)
	// Aim just past the right edge at the final depth. A fixed world-space
	// speed would rush off a phone screen and stall on wide monitors.
	exit_x := (depth + 2.8) * span * aspect / 5 + .90
	animal.x = math.lerp(animal.x, exit_x, leave)
	animal.y = math.lerp(animal.y, eye.y + 1.57 + tall, leave)
	animal.y += .043 * math.sin(2.4 * t) + .23 * math.sin(turn * math.PI)
	animal.z -= 2.8 * leave
	place_animal(f, wild, q.animal, animal, behind * raised, t, turn)
}

place_animal :: proc(f: ^Frame, wild: ^gpu.Wild_Poses, animal: Animal, p: V3, scale, time, turn: f32) {
	yaw := f32(2.04)
	pitch := f32(-.20)
	size := scale
	at := p
	id := 0
	#partial switch animal {
	case .Turtle:
		id = HATCHLING
		yaw = 2.36
		size *= .32
		pitch = -.47
	case .Ray:
		id = RAY
		size *= .94
		yaw = 2.82
		pitch = -.35
	case .Whale:
		id = WHALE
		size *= .106
		yaw = 1.95
		pitch = .04
	case .Jellyfish:
		id = JELLY_START + STITCHES
		size *= .51
		yaw = 2.4 + .45 * math.sin(time * .92)
		at.y += scale * .264
		pitch = -.07
	case .Manta:
		id = MANTA
		size *= .137
		yaw = 2.77
		pitch = -.49
	case:
		id = OBJECTS + wild_index(animal)
		pose := ANIMALS[animal].pose
		yaw, pitch = pose.x, pose.y
		size *= pose.z
	}
	yaw = math.lerp(yaw, 4.98, turn) + .114 * math.sin(time * 1.46)
	pitch += .073 * math.sin(time * 2.36) + turn * .21
	if id >= OBJECTS {
		if wild != nil {
			pose := transform({}, yaw, pitch, size)
			if animal == .Otter {
				pose = la.matrix4_rotate_f32(-.91 * (1 - turn), {0, 0, 1}) * pose
			}
			wild[id - OBJECTS] = la.matrix4_translate_f32(at) * pose
		}
	} else {
		f.model[id] = transform(at, yaw, pitch, size)
	}
}
