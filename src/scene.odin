package main

import "core:math"
import la "core:math/linalg"
import "gpu"

HERO :: 1
STAFF :: 2
RAY :: 3
JELLY_START :: 4
WHALE :: JELLY_START + JELLIES
LEVIATHAN :: WHALE + 1
TURTLE :: LEVIATHAN + 1
HATCHLING :: TURTLE + 1
MANTA :: HATCHLING + 1
SADDLE_HEIGHT :: 1.39
SINGER_START :: MANTA + 1
LENS :: SINGER_START + SINGERS
OBJECTS :: LENS + 1
MARKS :: PEARLS + GATE_COUNT + 2 * NOTES + 3
FISH_ID :: OBJECTS + gpu.WILD_COUNT

// Frame layout shared with ocean.wgsl. All members start on a vec4 boundary.
Frame :: struct {
	world_clip: Mat4,
	eye_time:   V4,
	right:      V4,
	up:         V4,
	forward:    V4,
	hero:       V4,
	star:       V4,
	goal:       V4,
	pulse:      V4,
	state:      V4,
	linked:     V4,
	model:      [OBJECTS]Mat4,
	light_clip: Mat4,
	school_position: [FISH]V4,
	school_motion: [FISH]V4,
	marks: [MARKS]V4,
	travel, compass, atlas, discoveries, motion: V4,
	secrets, echo, gifts, harp, accents: V4,
	map_icons: V4,
	duet: V4,
	lens: V4,
	tail: [TAIL_RINGS]Tail_Ring,
	singer_style: V4,
	sky: Daylight,
	lamps: [LANTERNS]V4,
	bedtime: V4,
	wings: V4,
	swimmer: V4,
}
#assert(size_of(Frame) <= gpu.UNIFORM_BYTES)

transform :: proc(p: V3, yaw: f32, pitch: f32 = 0, scale: f32 = 1) -> Mat4 {
	return la.matrix4_translate_f32(p) *
	       la.matrix4_rotate_f32(yaw, {0, 1, 0}) *
	       la.matrix4_rotate_f32(pitch, {1, 0, 0}) *
	       la.matrix4_scale_f32({scale, scale, scale})
}

make_camera :: proc(f: ^Frame, eye, target: V3, width, height: u32, fov: f32, time: f32) {
	forward := la.normalize(target - eye)
	right := la.normalize(la.cross(forward, V3{0, 1, 0}))
	up := la.cross(right, forward)
	f.eye_time = {eye.x, eye.y, eye.z, time}
	f.right = {right.x, right.y, right.z, f32(width)}
	f.up = {up.x, up.y, up.z, f32(height)}
	f.forward = {forward.x, forward.y, forward.z, math.tan(fov * 0.5)}
	near, far := f32(0.055), f32(320)
	projection: Mat4
	projection[0, 0] = f32(height) / f32(width) / f.forward.w
	projection[1, 1] = 1 / f.forward.w
	projection[2, 2] = far / (near - far)
	projection[2, 3] = near * projection[2, 2]
	projection[3, 2] = -1
	f.world_clip = projection * la.matrix4_look_at_f32(eye, target, {0, 1, 0})
}

populate_frame :: proc(
	f: ^Frame, g: ^Game, width, height: u32, mode: int, hud: bool, offset: f32 = 0, mobile := false,
	wild: ^gpu.Wild_Poses = nil,
) {
	if g.lens.phase != .Closed {
		lens_frame(f, g, width, height, offset, mobile, wild)
		return
	}
	f.lens = {}
	f.model[LENS] = {}
	t := (f32(g.tick) + offset) * TICK
	if wild != nil {
		place_wildlife(wild, t)
	}
	waking := g.phase == .Waking || g.phase == .Answer
	sway := 0.048 * math.sin(t * 1.65)
	stroke := &g.stroke
	power := stroke.strength * (1 - ease(g.mount))
	sway += .066 * power * math.sin(stroke.phase - 1.15)
	p := g.player
	// Float above the pearl rim while the tail uncurls for the first stroke.
	cradle := ease((3.8 - la.length(g.player.xz)) / 2)
	clearance := math.lerp(1.14 + .50 * g.stroke.strength, 2.12, g.mount)
	clearance = max(clearance, cradle * (1.69 + .10 * ease((t - .21) * 1.15)))
	p.y = max(g.player.y, floor_y(g.player) + clearance) + sway
	a := g.yaw
	side := V3{math.cos(a), 0, -math.sin(a)}
	back := V3{math.sin(a), 0, math.cos(a)}
	swim := ease((f32(g.tick - g.swim_tick) + offset) / 80) if !waking else f32(0)
	finale := ease((f32(g.tick - g.home_tick) + offset) / 152) if g.phase == .Home else f32(0)
	follow_camera(f, g, side, back, swim, finale, width, height, t)
	f.sky = daylight(solar_phase(g, offset))
	f.light_clip = shadow_camera(p, f.sky.source.xyz)
	f.model[0] = la.matrix4_translate_f32({})
	// A wide loop over the valley, well above the smaller fish.
	whale_angle := (t - 9.65) * 0.147
	whale_center := whale_position(t)
	whale_yaw := math.atan2(-10.8 * math.cos(whale_angle), 6.05 * math.sin(whale_angle))
	f.model[WHALE] = transform(whale_center, whale_yaw, 0.06 * math.cos(t*0.69))
	deep, drift, pitch := leviathan_pose(t)
	f.model[LEVIATHAN] = transform(deep, drift, pitch)
	riding_pitch := clamp(.027 * g.velocity.y, -.29, .29)
	tilt := math.lerp(g.stroke.pitch, riding_pitch - .31, ease(g.mount))
	roll := stroke.bank * (1 - .66 * g.mount) + .089 * power * math.sin(stroke.phase + .62)
	f.model[HERO] = transform(p, g.heading, tilt + 0.045 * math.sin(t * 1.7)) *
	                la.matrix4_rotate_f32(roll, {0, 0, 1})
	place_manta(f, g, p, t, riding_pitch)
	place_mermaids(f, g, t, offset)
	place_lanterns(f, g, offset)
	f.accents.w = f32(gpu.ray_spacing(width, height, mobile))
	pickup := ease((f32(g.tick - g.pickup_tick) + offset) / 38) if g.pickup_tick > 0 else f32(0)
	// The right hand and wand share the same pivot as lumi_pose.
	lift := pickup * (.16 * power * math.sin(stroke.phase + .92) - .32 * roll)
	f.swimmer = {
		stroke.lead, -.44 * tilt * power,
		power * (.40 + .45 * math.sin(stroke.phase - .9)) + .54 * stroke.bank, lift,
	}
	shoulder := V3{.13, -.222, .001}
	f.model[STAFF] = f.model[HERO] * la.matrix4_translate_f32(shoulder) *
	                 la.matrix4_rotate_f32(lift, {0, 0, 1}) * la.matrix4_translate_f32(-shoulder)
	if pickup < 1 {
		hand := (f.model[STAFF] * V4{STAR.x, STAR.y, STAR.z, 1}).xyz
		pos := WAND + (hand - WAND) * pickup
		pos.y += 0.70 * math.sin(pickup * math.PI)
		yaw := 1.25 + pickup * (g.heading + 2 * math.PI - 1.25)
		f.model[STAFF] = transform(pos, yaw, -0.18 * (1 - pickup) + tilt * pickup) *
		                 la.matrix4_rotate_f32((roll + lift) * pickup, {0, 0, 1})
		f.model[STAFF] *= la.matrix4_translate_f32(-STAR)
	}
	ray := &g.ray
	f.model[RAY] = transform(ray.position, ray.yaw, ray.pitch, 1.04) *
	               la.matrix4_rotate_f32(ray.bank, {0, 0, 1})
	f.wings = {ray.beat, ray.bank, ease(la.length(ray.velocity) / 10), 1}
	mother := chart.mother + V3{1.8 * math.sin(.32*t), .56 * math.sin(.81*t), .94 * math.sin(.51*t)}
	f.model[TURTLE] = transform(mother, 2.26 + .43 * math.sin(.32*t), .09 * math.cos(t), 2.35)
	f.model[HATCHLING] = transform(g.child_pos, g.child_yaw, -.12 + .085 * math.sin(2*t), .85)
	f.hero = {p.x, p.y, p.z, f32(g.phase)}
	f.star = f.model[STAFF] * V4{STAR.x, STAR.y, STAR.z, 1}
	f.star.w = g.pulse
	next := destination(g)
	f.goal = {next.x, next.y, next.z, finale}
	if g.map_open {
		f.map_icons.xy = atlas_point(g.player)
		f.map_icons.zw = course_icon(g, next)
	}
	f.pulse = {g.pulse_start.x, g.pulse_start.y, g.pulse_start.z, g.pulse}
	caption := prompt(g) if (hud || g.map_open) && mode == 0 else 0
	f.state = {f32(mode), f32(lights(g)), f32(caption), la.length(g.velocity)}
	f.linked = {
		f32(int(g.linked[0])), f32(int(g.linked[1])), f32(int(g.linked[2])), swim,
	}

	for i in 0 ..< JELLIES {
		k := f32(i)
		size := f32(0.55) + 0.4 * (1 + math.sin(k * 14.2))
		if i < STITCHES {
			size = 2.48
		} else if i >= JELLIES - WEAVERS {
			size = 10.74
		}
		f.model[JELLY_START + i] = transform(jelly_pos(i, t), k + t * 0.14, 0.13 * math.cos(k + t), size)
	}
	prepare_exploration(f, g)
	f.bedtime = {}
	if g.rest.active {
		pose_rest(f, g, width, height, offset)
	}
	pose_tail(f, g.stroke)
	for fish, i in g.school.fish {
		f.school_position[i].xyz = fish.position
		f.school_position[i].w = fish.scale
		f.school_motion[i].xyz = fish.velocity
		f.school_motion[i].w = fish.phase
	}
	greet_lumi(f, wild, g, offset)
}

place_manta :: proc(f: ^Frame, g: ^Game, hero: V3, time, pitch: f32) {
	wake := ease(g.mount)
	f.accents = {}
	f.gifts = {f32(int(g.manta_bond)), wake, f32(int(g.crystal)), f32(tally(g.strings[:]))}
	if wake == 0 {
		perch := chart.manta + V3{0, .21 * math.cos(1.46 * time), 0}
		f.model[MANTA] = transform(perch, -.79 + .18 * math.sin(time * .71))
	} else {
		pos := hero - V3{0, SADDLE_HEIGHT, 0}
		f.model[MANTA] = transform(pos, g.heading, pitch, wake)
		side := V3{math.cos(g.heading), 0, -math.sin(g.heading)} * 3.94
		for i in 0 ..< 2 {
			edge := pos - side if i == 0 else pos + side
			wing := line_of_sight(pos, edge, .15)
			f.accents[1 + i] = 1 - ease(la.length(wing - pos) / 3.94)
		}
	}
}

pack_mark :: proc(position: V3, done: bool) -> V4 {
	return {position.x, position.y, position.z, f32(int(done))}
}

pack_marks :: proc(output: []V4, positions: ^[$N]V3, flags: ^[N]bool) {
	marks := soa_zip(position = positions[:], done = flags[:])
	for mark, i in marks {
		output[i] = pack_mark(mark.position, mark.done)
	}
}

prepare_exploration :: proc(f: ^Frame, g: ^Game) {
	SEAL_START :: PEARLS + GATE_COUNT
	CHIME_START :: SEAL_START + NOTES
	pack_marks(f.marks[:PEARLS], &chart.pearls, &g.pearls)
	pack_marks(f.marks[PEARLS:SEAL_START], &chart.gates, &g.gates)
	pack_marks(f.marks[SEAL_START:CHIME_START], &chart.seals, &g.seals)
	for p, i in chart.chimes {
		played := g.lit[.Chimes]
		for j in 0 ..< g.tune {
			played = played || i == SONG[j]
		}
		f.marks[CHIME_START + i] = pack_mark(p, played)
	}
	f.marks[MARKS - 3] = pack_mark(chart.conch, g.lit[.Spiral])
	f.marks[MARKS - 2] = pack_mark(g.child_pos, g.lit[.Turtles] || g.escorting)
	f.marks[MARKS - 1] = pack_mark(chart.mother, g.lit[.Turtles])
	total := tally(g.pearls[:])
	charges := int(g.recharge[0] == 0) + int(total >= 3 && g.recharge[1] == 0)
	// Leave room for the heart while the singers reply. An explicit
	// course and a turtle escort always keep their guide thread.
	hint := ease(f32(g.sonar) / 58) * (1 - f.duet.w)
	if g.pin != 0 || g.escorting {
		hint = 1
	}
	f.travel = {f32(total), f32(charges), f32(g.dash) / DASH_TICKS, hint}
	f.compass = {g.yaw, g.lift, f32(g.quiet) / 165, f32(g.pin)}
	f.atlas = {f32(int(g.map_open)), f32(g.selection), 0, f32(g.color)}
	for owned, i in g.dyes {
		if owned {
			f.atlas.z += f32(int(1) << uint(i))
		}
	}
	f.discoveries = {}
	for site in Site {
		weight := f32(int(1) << uint(site))
		if g.lit[site] {
			f.discoveries.x += weight
		}
		if g.found[site] {
			f.discoveries.y += weight
		}
	}
	f.discoveries.z = f32(int(g.escorting))
	f.discoveries.w = f32(g.tune)
	f.secrets = {
		f32(int(g.shortcuts[0])), f32(int(g.shortcuts[1])),
		f32(int(g.whale_song)), f32(int(g.deep_song)),
	}
	gain := ease(1 - f32(g.tick - g.song_tick) / 270) if g.song_tick > 0 else f32(0)
	f.echo = {g.echo.x, g.echo.y, g.echo.z, gain}
	f.motion = {g.velocity.x, g.velocity.y, g.velocity.z, f32(g.sonar) / f32(sonar_duration(g))}
	f.harp = {chart.harp.x, chart.harp.y, chart.harp.z, 0}
	for wire, i in harp_strings(g) {
		bit := f32(int(1) << uint(i))
		if wire.struck {
			f.harp.w += bit
		}
		if wire.last_touch > 0 && wire.last_touch + 45 > g.tick {
			f.accents.x += bit
		}
	}
}

shadow_camera :: proc(p, direction: V3) -> Mat4 {
	center := p + V3{0, 0, -4}
	sun := center + direction * 42
	ortho: Mat4
	ortho[0, 0] = 1.0 / 14
	ortho[1, 1] = 1.0 / 14
	ortho[2, 2] = -1.0 / 85
	ortho[3, 3] = 1
	return ortho * la.matrix4_look_at_f32(sun, center, {0, 1, 0})
}
