package main

import "base:runtime"
import "core:encoding/json"
import "core:mem"
import "core:strings"
import "gpu"

foreign import browser "browser"

foreign browser {
	now_ms :: proc "c" () -> f64 ---
}

now_ns :: proc() -> u64 {
	return u64(now_ms() * 1.0e6)
}

Browser :: struct {
	renderer: gpu.Renderer,
	scratch: Scratch,
	using session: Session,
	archive: Browser_Archive,
	keys: [len(Key)]bool,
	was_on_map: bool,
}

web: Browser

main :: proc() {
	mem.arena_init(&web.scratch.arena, web.scratch.bytes[:])
	restore_discoveries()
	web.options.hud = true
	web.restore_demo = true
}

@(export)
moon_replay :: proc "c" (route, ticks: int, atlas, hud: bool) -> bool {
	context = runtime.default_context()
	if route < 0 || route > 2 || ticks < 0 || ticks > 10000 {
		return false
	}
	g := &web.game
	if !web.options.replay {
		web.manual = g^
	}
	moon_blur()
	web.was_on_map = false
	m := &web.scratch.metrics
	reset_metrics(m, &web.renderer, m.period)
	g^ = wakeup()
	g.demo.deep = route == 1
	g.demo.wander = route == 2
	for _ in 0 ..< ticks {
		step(g, {}, true)
		g.events = {}
	}
	g.map_open = atlas
	web.options.hud = hud
	web.options.replay = true
	return true
}

// A still from the real scene behind the menu. It never advances the
// player's dive or queues the two calls at the start of the game.
@(export)
moon_title :: proc "c" (width, height: u32) -> bool {
	context = runtime.default_context()
	r := &web.renderer
	if (r.width != width || r.height != height) && !gpu.set_size(r, width, height) {
		return false
	}
	opt := Options{menu = {from_title = true}, viewport = web.options.viewport}
	return render(r, &web.game, opt, &web.scratch)
}

@(export)
moon_render :: proc "c" (width, height: u32) -> bool {
	context = runtime.default_context()
	r := &web.renderer
	if (r.width != width || r.height != height) && !gpu.set_size(r, width, height) {
		return false
	}
	view, offset := sample_motion(&web.motion, &web.game, f32(web.lag_ticks))
	return render(r, view, web.options, &web.scratch, nil, offset)
}

// Diagnostic state is serialized only on demand between frames. The browser
// checks use the same fields as the native replay report.
Browser_State :: struct {
	tick, leg: int,
	phase: Phase,
	lens: Lens,
	guide: Field_Guide,
	animal: string,
	met, speaker: int,
	choir, duet_start: int,
	lanterns: int,
	solar_phase: f32,
	resting: bool,
	goal: V3,
	position: V3,
	stitches, lights, pearls, strings, passages, dyes, color: int,
	manta, riding, crystal: bool,
	selection, pin: int,
	map_open, replay, hud, stats, deep, wander, writable: bool,
	debug, dash, sonar: int,
	zoom, yaw, pitch: f32,
	width, height, samples: u32,
	mobile: bool,
	submitted, frame_arena_peak, gpu_samples, intervals: int,
	period_ms: f64,
	gpu_ms: gpu.Timings,
	frames: Frame_Summary,
}

state_storage: [65536]byte

@(export)
moon_state :: proc "c" () -> cstring {
	context = runtime.default_context()
	g := &web.game
	r := &web.renderer
	m := &web.scratch.metrics
	snapshot := Browser_State{
		tick = g.tick, leg = g.demo.leg, phase = g.phase, position = g.player,
		lens = g.lens, guide = g.guide, goal = destination(g),
		met = tally(g.met[:]), speaker = speaker(g),
		choir = g.duet.choir + 1, duet_start = g.duet.start,
		lanterns = tally(g.lanterns[:]),
		solar_phase = solar_phase(g),
		resting = g.rest.active,
		stitches = tally(g.linked[:]), lights = lights(g), pearls = tally(g.pearls[:]),
		strings = tally(g.strings[:]), passages = tally(g.shortcuts[:]),
		dyes = tally(g.dyes[:]), color = g.color,
		manta = g.manta_bond, riding = g.riding, crystal = g.crystal,
		selection = g.selection, pin = g.pin, map_open = g.map_open,
		replay = web.options.replay, hud = web.options.hud, stats = web.options.stats,
		deep = g.demo.deep, wander = g.demo.wander, debug = web.options.debug,
		writable = web.archive.writable,
		dash = g.dash, sonar = g.sonar,
		zoom = g.radius, yaw = g.yaw, pitch = g.pitch,
		width = r.width, height = r.height, samples = r.samples,
		mobile = r.mobile != nil, submitted = r.submitted,
		frame_arena_peak = web.scratch.arena.peak_used,
		gpu_samples = m.gpu_samples, gpu_ms = m.timings, frames = m.summary,
		intervals = m.count, period_ms = f64(m.period) * 1.0e-6,
	}
	if g.encounter.actor != 0 && g.lens.phase == .Closed && !g.map_open {
		snapshot.animal = ANIMALS[species(g.encounter.actor)].name
	}
	return browser_json(snapshot)
}

browser_json :: proc(value: any) -> cstring {
	arena: mem.Arena
	mem.arena_init(&arena, state_storage[:])
	context.allocator = mem.arena_allocator(&arena)
	context.temp_allocator = context.allocator
	data, err := json.marshal(value, {use_enum_names = true})
	if err != nil {
		return nil
	}
	return strings.clone_to_cstring(string(data))
}
