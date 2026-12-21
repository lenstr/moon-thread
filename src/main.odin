package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strconv"
import "core:strings"
import sdl "deps:sdl3"
import "gpu"

Options :: struct {
	width, height: u32,
	frame, bench, debug: int,
	shot, snapshot: cstring,
	replay, headless, hud, silence: bool,
	inspect, deep, wander, show_map, trace, stats: bool,
	eye, target: V3,
	window_frames, record: int,
}

parse_options :: proc() -> (opt: Options, valid: bool) {
	opt = {width = 1360, height = 820, hud = true, snapshot = "build/snapshot.png"}
	for arg in os.args[1:] {
		key, value := arg, ""
		if split := strings.index(arg, "="); split >= 0 {
			key, value = arg[:split], arg[split+1:]
		}
		switch key {
		case "--camera":
			params := strings.split(value, ",", context.temp_allocator)
			if len(params) != 6 {
				return
			}
			for param, i in params {
				x, ok := strconv.parse_f32(param)
				if !ok || !(x > -1000 && x < 1000) {
					return
				}
				if i < 3 {
					opt.eye[i] = x
				} else {
					opt.target[i - 3] = x
				}
			}
			if opt.eye.xz == opt.target.xz {
				return
			}
			opt.inspect = true
		case "--deep":
			opt.replay, opt.deep = true, true
		case "--wander":
			opt.replay, opt.wander = true, true
		case "--map":
			opt.show_map = true
		case "--trace":
			opt.trace = true
		case "--stats":
			opt.stats = true
		case "--replay":
			opt.replay = true
		case "--headless":
			opt.headless = true
		case "--no-hud":
			opt.hud = false
		case "--silent":
			opt.silence = true
		case "--shot":
			if len(value) == 0 {
				return
			}
			opt.shot = strings.clone_to_cstring(value, context.temp_allocator)
		case "--width", "--height", "--frame", "--window-frames", "--record", "--bench", "--debug":
			n, ok := strconv.parse_int(value, 10)
			if !ok || n < 0 || n > 100000 {
				return
			}
			switch key {
			case "--record":
				opt.record = n
			case "--window-frames":
				opt.window_frames = n
			case "--frame":
				opt.frame = n
			case "--bench":
				opt.bench = n
			case "--debug":
				opt.debug = n
			case "--width":
				opt.width = u32(n)
			case "--height":
				opt.height = u32(n)
			}
		case:
			return
		}
	}
	if opt.wander && opt.deep {
		return
	}
	if opt.record > 0 && (!opt.headless || opt.bench != 0 || opt.shot != nil || opt.stats) {
		return
	}
	if opt.shot != nil && (string(opt.shot) == "-" || !opt.headless && opt.window_frames == 0) {
		return
	}
	valid = opt.width >= 256 && opt.height >= 144 && opt.width <= 7680 && opt.height <= 4320 && opt.debug <= 4
	return
}

Scratch :: struct {
	arena: mem.Arena,
	bytes: [64 * 1024]u8,
	metrics: Performance,
}

render :: proc(
	r: ^gpu.Renderer, g: ^Game, opt: Options, scratch: ^Scratch,
	capture: cstring = nil, offset: f32 = 0,
) -> bool {
	m := &scratch.metrics
	start: u64
	if opt.stats {
		start = sdl.GetTicksNS()
	}
	// Acquire first so the camera sees the new physical size on the very
	// first frame after moving between a Retina and an external screen.
	drawable, ok := gpu.acquire(r)
	if !ok {
		return false
	}
	if r.window != nil && drawable == nil && capture == nil {
		m.last_frame, m.step_ns = 0, 0
		return true
	}
	acquire_ns, prepare_start: u64
	if opt.stats {
		acquire_ns = sdl.GetTicksNS() - start
		prepare_start = thread_ns()
		if m.resolution.x != r.width || m.resolution.y != r.height {
			reset_metrics(m, r, m.period)
		}
	}
	context.temp_allocator = mem.arena_allocator(&scratch.arena)
	defer free_all(context.temp_allocator)
	context.allocator = mem.panic_allocator()
	frame := new(Frame, context.temp_allocator)
	populate_frame(frame, g, r.width, r.height, opt.debug, opt.hud, offset)
	if opt.inspect {
		make_camera(frame, opt.eye, opt.target, r.width, r.height, 0.90, frame.eye_time.w)
		frame.light_clip = shadow_camera(opt.target)
	}
	gpu.prepare_view(r, frame.world_clip, frame.light_clip, frame.eye_time.xyz)
	r.overlay.count = 0
	if !opt.stats {
		return gpu.draw(r, frame, size_of(Frame), capture, drawable)
	}
	if !g.map_open {
		sample_gpu(m, r)
	}
	if capture != nil {
		m.summary = summarize_frames(m)
	}
	draw_performance(r, m, g.map_open)
	draw_start := thread_ns()
	success := gpu.draw(r, frame, size_of(Frame), capture, drawable)
	draw_time := thread_ns() - draw_start
	if g.map_open || capture != nil {
		// Screenshot encoding and a paused atlas never enter the frame graph.
		m.last_frame = 0
	} else if success {
		record_frame(
			m, sdl.GetTicksNS(), m.step_ns, draw_start - prepare_start,
			draw_time, acquire_ns + r.overlay.wait_ns,
		)
	}
	m.step_ns = 0
	return success
}

step :: proc(g: ^Game, input: Input, replay: bool, metrics: ^Performance = nil) {
	context.allocator = mem.panic_allocator()
	context.temp_allocator = mem.panic_allocator()
	start: u64
	if metrics != nil {
		start = thread_ns()
	}
	tick(g, pilot(g) if replay else input)
	if metrics != nil {
		metrics.step_ns += thread_ns() - start
	}
}

// Export the same fixed-step simulation and mixer without a sound device.
// Stream RGBA to the encoder and retain only one tick of PCM on the CPU.
record :: proc(r: ^gpu.Renderer, opt: Options, scratch: ^Scratch) -> bool {
	m: Mixer
	defer stop_sound(&m)
	if !load_clips(&m) {
		return false
	}
	file, err := os.create("build/soundtrack.f32le")
	if err != nil {
		return false
	}
	defer os.close(file)
	g := wakeup()
	g.demo.deep = opt.deep
	g.demo.wander = opt.wander
	SAMPLES :: 44100 / 60
	for i in 0 ..< opt.frame + opt.record {
		step(&g, {}, opt.replay)
		play_events(&m, g.events)
		g.events = {}
		mix_samples(&m, SAMPLES)
		if i < opt.frame {
			continue
		}
		pcm := mem.slice_to_bytes(m.out[:SAMPLES])
		n, write_error := os.write(file, pcm)
		if write_error != nil || n != len(pcm) || !render(r, &g, opt, scratch, "-") {
			return false
		}
	}
	return true
}

offline :: proc(r: ^gpu.Renderer, opt: Options, scratch: ^Scratch) -> bool {
	g := wakeup()
	g.demo.deep = opt.deep
	g.demo.wander = opt.wander
	metrics := &scratch.metrics if opt.stats else nil
	// A diagnostic still uses a real run-up ending at the requested tick.
	// At the beginning of a dive, fill the missing history at tick zero.
	history := FRAME_HISTORY + 24 if opt.stats && opt.shot != nil else 0
	for _ in 0 ..< max(0, history - opt.frame) {
		if !render(r, &g, opt, scratch) {
			return false
		}
	}
	for i in 0 ..< opt.frame {
		leg, old := g.demo.leg, g.book
		measure := opt.frame - i <= history
		step(&g, {}, opt.replay, metrics if measure else nil)
		if measure && i + 1 < opt.frame && !render(r, &g, opt, scratch) {
			return false
		}
		if opt.trace && (g.tick % 600 == 0 || leg != g.demo.leg || g.book != old) {
			fmt.eprintf(
				"%d leg %d (%5.1f, %5.1f, %5.1f) %v lights %d pearls %d\n",
				g.tick, g.demo.leg, g.player.x, g.player.y, g.player.z, g.phase, lights(&g), tally(g.pearls[:]),
			)
		}
	}
	g.map_open = opt.show_map
	if opt.shot != nil || opt.bench == 0 {
		if !render(r, &g, opt, scratch, opt.shot) {
			return false
		}
	}
	elapsed_ms: f64
	times: gpu.Timings
	has_times := false
	if opt.bench > 0 {
		for _ in 0 ..< 24 {
			if !render(r, &g, opt, scratch) {
				return false
			}
		}
		gpu.wait_idle(r)
		if opt.stats {
			_, _ = gpu.read_profile(r)
			metrics.bench_submission = r.submitted + 1
		}
		has_times = gpu.profile_next_frame(r)
		start := sdl.GetTicksNS()
		for _ in 0 ..< opt.bench {
			step(&g, {}, opt.replay, metrics)
			if !render(r, &g, opt, scratch) {
				return false
			}
		}
		gpu.wait_idle(r)
		elapsed_ms = f64(sdl.GetTicksNS() - start) / 1e6
		if opt.stats && metrics.bench_times.total_ms > 0 {
			times = metrics.bench_times
		} else if has_times {
			times, has_times = gpu.read_profile(r)
		}
	}
	fmt.printf(
		`%s"tick":%d,"phase":"%v","stitches":%d,"lights":%d,"pearls":%d,"leg":%d,"position":[%.3f,%.3f,%.3f],"width":%d,"height":%d,`,
		"{", g.tick, g.phase, tally(g.linked[:]), lights(&g), tally(g.pearls[:]), g.demo.leg,
		g.player.x, g.player.y, g.player.z, r.width, r.height,
	)
	fmt.printf(
		`"manta":%t,"riding":%t,"crystal":%t,"strings":%d,"passages":%d,`,
		g.manta_bond, g.riding, g.crystal, tally(g.strings[:]), tally(g.shortcuts[:]),
	)
	fmt.printf(
		`"dyes":%d,"color":%d,`, tally(g.dyes[:]), g.color,
	)
	fmt.printf(
		`"frame_arena_peak":%d,"frames":%d,"ms_per_frame":%.3f,"profile":%t,`,
		scratch.arena.peak_used, opt.bench, elapsed_ms/f64(max(1, opt.bench)), has_times,
	)
	fmt.printf(
		`"cpu_fish":%d,"gpu_fish":%d,"gpu_ms":%s"swarm":%.3f,"shadow":%.3f,"scene":%.3f,`,
		FISH, gpu.SWARM_COUNT, "{", times.swarm_ms, times.shadow_ms, times.scene_ms,
	)
	fmt.printf(
		`"bloom":%.3f,"shafts":%.3f,"post":%.3f,"total":%.3f%s` + "\n",
		times.bloom_ms, times.shafts_ms, times.post_ms, times.total_ms, "}}",
	)
	return true
}

keyboard_movement :: proc(keys: [^]bool) -> V3 {
	forward := keys[sdl.Scancode.W] || keys[sdl.Scancode.UP]
	back := keys[sdl.Scancode.S] || keys[sdl.Scancode.DOWN]
	left := keys[sdl.Scancode.A] || keys[sdl.Scancode.LEFT]
	right := keys[sdl.Scancode.D] || keys[sdl.Scancode.RIGHT]
	return {
		f32(int(right) - int(left)),
		f32(int(keys[sdl.Scancode.SPACE]) - int(keys[sdl.Scancode.C])),
		f32(int(back) - int(forward)),
	}
}

interactive :: proc(r: ^gpu.Renderer, settings: Options, scratch: ^Scratch) -> bool {
	opt := settings
	g := wakeup()
	g.demo.deep = opt.deep
	g.demo.wander = opt.wander
	archive: Archive
	persistent := !opt.replay && opt.window_frames == 0
	if persistent {
		archive = open_archive()
		reset_dive(&g, archive.saved)
		if !archive.writable {
			notify(&g, 49, 420)
		}
	}
	defer if persistent {
		close_archive(&archive)
	}
	g.map_open = opt.show_map
	manual := g
	mixer: Mixer
	defer stop_sound(&mixer)
	sound := !opt.silence && start_sound(&mixer)
	if !sound && !opt.silence {
		fmt.eprintln("No audio device or missing WAV file:", sdl.GetError())
	}
	timer := open_frame_timer()
	defer close_frame_timer(timer)
	start := sdl.GetTicksNS()
	last := start
	clock: Frame_Clock
	ticks: int
	defer if opt.trace {
		elapsed := f64(sdl.GetTicksNS() - start) * 1e-9
		fmt.eprintf(
			"Window %dx%d submitted=%d presented=%d ticks=%d elapsed=%.3f s fps=%.2f\n",
			r.width, r.height, r.submitted, r.presented, ticks,
			elapsed, f64(r.presented) / max(elapsed, 1e-9),
		)
	}
	lag_ticks: f64
	motion: Motion
	input: Input
	grab := false
	fullscreen := false
	redraw: Window_Redraw
	for i := 1; ; i += 1 {
		was_on_map := g.map_open
		if redraw.idle {
			// Waiting with a nil event leaves the first input in the queue.
			// A running mixer needs to refill its three 23 ms blocks.
			timeout := i32(20) if sound || !was_on_map || opt.window_frames > 0 else i32(250)
			_ = sdl.WaitEventTimeout(nil, timeout)
		}
		wait_for_frame(timer, clock.next_frame)
		save: cstring
		event: sdl.Event
		for sdl.PollEvent(&event) {
			#partial switch event.type {
			case .QUIT, .WINDOW_CLOSE_REQUESTED:
				return true
			case .WINDOW_DISPLAY_CHANGED, .WINDOW_DISPLAY_SCALE_CHANGED,
			     .DISPLAY_CURRENT_MODE_CHANGED, .DISPLAY_DESKTOP_MODE_CHANGED,
			     .WINDOW_ENTER_FULLSCREEN, .WINDOW_LEAVE_FULLSCREEN, .WINDOW_RESTORED:
				clock.next_query = 0
				redraw = {}
			case .WINDOW_SHOWN, .WINDOW_EXPOSED, .WINDOW_RESIZED, .WINDOW_PIXEL_SIZE_CHANGED,
			     .WINDOW_METAL_VIEW_RESIZED, .WINDOW_MAXIMIZED:
				redraw = {}
			case .MOUSE_MOTION:
				if grab && !g.map_open {
					input.look += [2]f32{-event.motion.xrel, event.motion.yrel} * 0.004
				}
			case .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP:
				if g.map_open {
					if event.button.down {
						w, h: i32
						if sdl.GetWindowSize(r.window, &w, &h) {
							atlas_click(&g, {event.button.x, event.button.y}, {f32(w), f32(h)})
						}
					}
				} else {
					grab = event.button.down
				}
			case .MOUSE_WHEEL:
				if !g.map_open {
					input.zoom += event.wheel.y * 0.28
				}
			case .KEY_DOWN:
				if event.key.repeat {
					continue
				}
				if event.key.scancode == .F4 {
					opt.stats = !opt.stats
					reset_metrics(&scratch.metrics, r, clock.period)
					redraw = {}
					continue
				}
				if g.map_open && event.key.scancode != .F2 {
					atlas_key(&g, event.key.scancode)
					continue
				}
				#partial switch event.key.scancode {
				case .TAB:
					redraw = {}
					motion.valid = false
					if opt.replay && persistent {
						g = manual
						opt.replay = false
					}
					g.map_open = true
					opt.debug = 0
					grab = false
					input = {}
				case .X:
					set_course(&g, 0)
				case .ESCAPE:
					return true
				case .E, .RETURN:
					input.action = true
				case .Q:
					input.dash = true
				case .T:
					if !opt.replay {
						change_yarn(&g)
					}
				case .V:
					input.ride = true
				case .R:
					motion.valid = false
					if opt.replay && persistent {
						g = manual
					}
					opt.replay = false
					reset_dive(&g, g.book)
					notify(&g, 46)
					input = {}
					reset_mix(&mixer)
				case .F:
					if sdl.SetWindowFullscreen(r.window, !fullscreen) {
						fullscreen = !fullscreen
					}
				case .H:
					opt.hud = !opt.hud
				case .M:
					mixer.muted = !mixer.muted
				case .F1:
					opt.debug = (opt.debug + 1) % 5
				case .F2:
					save = opt.snapshot
				case .F3, .P:
					motion.valid = false
					opt.replay = !opt.replay
					if opt.replay {
						manual = g
						g = wakeup()
						keys := sdl.GetKeyboardState(nil)
						g.demo.deep = keys[sdl.Scancode.LSHIFT] || keys[sdl.Scancode.RSHIFT]
						g.demo.wander = keys[sdl.Scancode.LALT] || keys[sdl.Scancode.RALT]
					} else {
						g = manual
					}
					input = {}
					reset_mix(&mixer)
				}
			}
		}
		keys := sdl.GetKeyboardState(nil)
		input.move = keyboard_movement(keys) if !g.map_open else V3{}
		input.fast = keys[sdl.Scancode.LSHIFT] || keys[sdl.Scancode.RSHIFT]
		manual_input := input.move != {} || input.action || input.dash || input.ride ||
		                input.look != {} || input.zoom != 0
		if manual_input {
			if opt.replay && persistent {
				motion.valid = false
				g = manual
			}
			opt.replay = false
		}
		now := sdl.GetTicksNS()
		refresh_display(&clock, r.window, now, opt.trace)
		if opt.stats && scratch.metrics.period != clock.period {
			reset_metrics(&scratch.metrics, r, clock.period)
		}
		lag_ticks += min(0.1, f64(now - last) * 1e-9) * TICK_HZ
		last = now
		if g.map_open || was_on_map {
			lag_ticks = 0
		}
		smooth := clock.period > 0 && clock.period * TICK_HZ < sdl.NS_PER_SECOND
		if !smooth || g.map_open {
			motion.valid = false
		}
		for lag_ticks >= 1 {
			if smooth && lag_ticks < 2 {
				motion.previous = g
				motion.valid = true
			}
			step(&g, input, opt.replay, &scratch.metrics if opt.stats else nil)
			ticks += 1
			input.action = false
			input.dash = false
			input.ride = false
			input.look = {}
			input.zoom = 0
			lag_ticks -= 1
		}
		if !opt.replay && archive.writable && archive.saved != g.book {
			if !save_journal(&archive, g.book) {
				notify(&g, 49, 300)
			}
		}
		if sound {
			pump_sound(&mixer, g.events)
		}
		g.events = {}
		if i == opt.window_frames && opt.shot != nil {
			save = opt.shot
		}
		flags := sdl.GetWindowFlags(r.window)
		if needs_redraw(&redraw, &g, now, flags, save != nil) {
			schedule_frame(&clock, now)
			before := r.presented
			view, offset := sample_motion(&motion, &g, f32(lag_ticks))
			if !render(r, view, opt, scratch, save, offset) {
				return false
			}
			remember_frame(&redraw, &g, now, r.presented > before, r.reconfigure)
		} else {
			redraw.idle = true
			scratch.metrics.last_frame, scratch.metrics.step_ns = 0, 0
		}
		if i == opt.window_frames {
			return true
		}
	}
}

run :: proc(opt: Options) -> bool {
	window: ^sdl.Window
	if !opt.headless {
		if !sdl.Init({.VIDEO}) {
			fmt.eprintln(sdl.GetError())
			return false
		}
	}
	defer if !opt.headless {
		sdl.Quit()
	}
	if !opt.headless {
		flags: sdl.WindowFlags = {.RESIZABLE}
		when ODIN_OS == .Darwin {
			flags += {.METAL, .HIGH_PIXEL_DENSITY}
		}
		window = sdl.CreateWindow("Лунная нить", i32(opt.width), i32(opt.height), flags)
		if window == nil {
			fmt.eprintln(sdl.GetError())
			return false
		}
	}
	defer if window != nil {
		sdl.DestroyWindow(window)
	}
	renderer: gpu.Renderer
	shader :: #load("ocean.wgsl", string) + "\n" + #load("post.wgsl", string)
	paths := [3]cstring{"assets/textures/knit.png", "assets/textures/basalt.png", "assets/textures/sand.png"}
	if !gpu.init(&renderer, window, opt.width, opt.height, shader, paths) {
		return false
	}
	defer gpu.destroy(&renderer)
	if (window != nil || opt.stats) && !gpu.setup_overlay(&renderer) {
		fmt.eprintln("Could not load the performance panel. Run mise run assets.")
		return false
	}
	if !load_world(&renderer) {
		fmt.eprintln("Invalid or missing scene. Run mise run assets.")
		return false
	}
	scratch: Scratch
	mem.arena_init(&scratch.arena, scratch.bytes[:])
	if opt.record > 0 {
		return record(&renderer, opt, &scratch)
	}
	if opt.headless {
		return offline(&renderer, opt, &scratch)
	}
	return interactive(&renderer, opt, &scratch)
}

main :: proc() {
	opt, ok := parse_options()
	if !ok {
		fmt.eprintln("Usage: moon [--headless] [--replay] [--frame=N] [--shot=path.png] [--bench=N]")
		fmt.eprintln("  [--width=N --height=N] [--debug=0..4] [--no-hud] [--silent] [--camera=x,y,z,x,y,z]")
		fmt.eprintln("  [--deep|--wander] [--map] [--trace] [--stats] [--window-frames=N] [--record=N]")
		os.exit(2)
	}
	when ODIN_OS == .Darwin {
		if enter_bundle_resources() {
			home, err := os.user_home_dir(context.temp_allocator)
			if err == nil {
				path := strings.concatenate({home, "/Pictures/Moon Thread.png"}, context.temp_allocator)
				opt.snapshot = strings.clone_to_cstring(path, context.temp_allocator)
			}
		}
	}
	if !run(opt) {
		os.exit(1)
	}
}
