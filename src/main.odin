#+build !js

package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strconv"
import "core:strings"
import sdl "deps:sdl3"
import "gpu"

Key :: sdl.Scancode
now_ns :: sdl.GetTicksNS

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
		case "--title":
			change_menu(&opt.menu, .Title)
		case "--pause":
			change_menu(&opt.menu, .Pause)
		case "--guide":
			change_menu(&opt.menu, .Guide)
		case "--routes":
			change_menu(&opt.menu, .Routes)
		case "--trace":
			opt.trace = true
		case "--day-cycle":
			opt.day_cycle = true
		case "--city":
			opt.city = true
		case "--bedroom":
			opt.bedroom = true
		case "--swim":
			opt.swim = true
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
		case "--width", "--height", "--frame", "--window-frames", "--record", "--bench", "--debug",
		     "--lens", "--observe", "--story", "--duet":
			n, ok := strconv.parse_int(value, 10)
			if !ok || n < 0 || n > 100000 {
				return
			}
			switch key {
			case "--duet":
				if n < 1 || n > CHOIRS {
					return
				}
				opt.duet = n
			case "--lens", "--observe", "--story":
				if n < 1 || n > len(Animal) {
					return
				}
				if key == "--lens" {
					opt.lens = n
				} else {
					opt.observe = n
					opt.story = key == "--story"
				}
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
	if opt.lens > 0 && (!opt.headless || opt.show_map || opt.deep || opt.wander || opt.menu.page != .Dive) {
		return
	}
	if opt.observe > 0 && (!opt.headless || opt.lens != 0 || opt.replay || opt.menu.page != .Dive) {
		return
	}
	if opt.story && opt.show_map {
		return
	}
	if opt.duet != 0 && (!opt.headless || opt.show_map || opt.lens != 0 ||
	   opt.observe != 0 || opt.replay || opt.menu.page != .Dive) {
		return
	}
	if opt.record > 0 && (!opt.headless || opt.bench != 0 || opt.shot != nil || opt.stats) {
		return
	}
	if opt.day_cycle && (opt.record < 2 || opt.lens > 0) {
		return
	}
	if int(opt.city) + int(opt.bedroom) + int(opt.swim) > 1 {
		return
	}
	if (opt.city || opt.bedroom || opt.swim) && (!opt.headless || opt.replay || opt.lens > 0 || opt.duet > 0 ||
	   opt.observe > 0 || opt.day_cycle || opt.menu.page != .Dive) {
		return
	}
	if opt.shot != nil && (string(opt.shot) == "-" || !opt.headless && opt.window_frames == 0) {
		return
	}
	valid = opt.width >= 256 && opt.height >= 144 && opt.width <= 7680 && opt.height <= 4320 && opt.debug <= 4
	return
}

capture_dive :: proc(opt: Options) -> Game {
	g := wakeup()
	g.demo.deep = opt.deep
	g.demo.wander = opt.wander
	if opt.lens != 0 {
		begin_question(&g, Animal(opt.lens - 1))
	}
	return g
}

// In a recorded lens round, try one distractor, then the correct card.
// Interactive dives never receive a scripted answer.
capture_step :: proc(g: ^Game, opt: Options, metrics: ^Performance = nil) {
	if opt.swim {
		step(g, swim_manoeuvres(g.tick), false, metrics)
		return
	}
	if opt.bedroom {
		bedroom_step(g, metrics)
		return
	}
	if opt.city {
		city_step(g, metrics)
		return
	}
	if opt.replay && g.lens.phase == .Asking && (g.lens.ticks == 144 || g.lens.ticks == 240) {
		choose_correct := g.lens.ticks == 240
		for animal, i in g.lens.choices {
			if (animal == g.lens.animal) == choose_correct {
				guess_animal(g, i)
				break
			}
		}
	}
	step(g, {}, opt.replay, metrics)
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
	g := capture_dive(opt)
	if !prepare_encounter(&g, opt) {
		return false
	}
	SAMPLES :: 44100 / 60
	for i in 0 ..< opt.frame + opt.record {
		capture_step(&g, opt)
		sync_story(&m, &g)
		play_events(&m, g.events)
		g.events = {}
		mix_samples(&m, SAMPLES)
		if i < opt.frame {
			continue
		}
		if opt.day_cycle {
			// Time-lapse only the light. The camera, music and ocean
			// keep their ordinary 60 Hz rhythm throughout the recording.
			at := (i - opt.frame) * DAY_TICKS / (opt.record - 1)
			g.sky.offset = at - g.tick
		}
		pcm := mem.slice_to_bytes(m.out[:SAMPLES])
		n, write_error := os.write(file, pcm)
		if write_error != nil || n != len(pcm) || !render(r, &g, opt, scratch, "-") {
			return false
		}
	}
	return true
}

prepare_encounter :: proc(g: ^Game, opt: Options) -> bool {
	if opt.duet != 0 {
		return survey_duet(g, opt.duet - 1)
	}
	if opt.observe == 0 {
		return true
	}
	id := Animal(opt.observe - 1)
	if opt.show_map {
		g.guide = {open = true, cursor = int(id)}
		return true
	}
	if !survey_dive(g, id) {
		fmt.eprintln("No encounter at", id, g.player, animal_position(g, id))
		return false
	}
	if opt.story {
		toggle_story(g)
		return speaker(g) == opt.observe
	}
	return true
}

offline :: proc(r: ^gpu.Renderer, opt: Options, scratch: ^Scratch) -> bool {
	g := capture_dive(opt)
	if !prepare_encounter(&g, opt) {
		return false
	}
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
		capture_step(&g, opt, metrics if measure else nil)
		if opt.trace && opt.swim {
			ray := animal_position(&g, .Ray)
			fmt.eprintf(
				"swim %d %.5f %.5f %.5f %.5f %.5f %.5f %.5f %.5f %.5f %.5f\n",
				g.tick, g.player.x, g.player.y, g.player.z, g.velocity.x, g.velocity.y, g.velocity.z,
				g.heading, ray.x, ray.y, ray.z,
			)
		}
		if measure && i + 1 < opt.frame && !render(r, &g, opt, scratch) {
			return false
		}
		if opt.trace && g.lens.phase == .Closed && (g.tick % 600 == 0 || leg != g.demo.leg || g.book != old) {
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
			capture_step(&g, opt, metrics)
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
		`"dyes":%d,"color":%d,"met":%d,"speaker":%d,`, tally(g.dyes[:]), g.color, tally(g.met[:]), speaker(&g),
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

interactive :: proc(r: ^gpu.Renderer, settings: Options, scratch: ^Scratch) -> bool {
	session := Session{options = settings, game = wakeup()}
	g := &session.game
	opt := &session.options
	g.demo.deep = opt.deep
	g.demo.wander = opt.wander
	archive: Archive
	persistent := !opt.replay && opt.window_frames == 0
	if persistent {
		archive = open_archive()
		reset_dive(g, archive.saved)
		if !archive.writable {
			notify(g, 49, 420)
		}
	}
	defer if persistent {
		close_archive(&archive)
	}
	g.map_open = opt.show_map
	session.manual = g^
	session.restore_demo = persistent
	if persistent && !g.map_open && opt.menu.page == .Dive {
		open_menu(&session, .Title)
	}
	mixer: Mixer
	defer stop_sound(&mixer)
	sound := !opt.silence && start_sound(&mixer)
	if !sound && !opt.silence {
		fmt.eprintln("No audio device or missing WAV file:", sdl.GetError())
	}
	audio_running := sound
	opt.menu.muted = !sound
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
	grab := false
	redraw: Window_Redraw
	for i := 1; ; i += 1 {
		was_on_map := g.map_open
		was_in_menu := opt.menu.page != .Dive
		if redraw.idle {
			// Waiting with a nil event leaves the first input in the queue.
			// A running mixer needs to refill its three 23 ms blocks.
			short_wait := audio_running || !was_on_map && !was_in_menu || opt.window_frames > 0
			timeout := i32(20) if short_wait else i32(250)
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
				opt.menu.fullscreen = .FULLSCREEN in sdl.GetWindowFlags(r.window)
				redraw = {}
			case .WINDOW_SHOWN, .WINDOW_EXPOSED, .WINDOW_RESIZED, .WINDOW_PIXEL_SIZE_CHANGED,
			     .WINDOW_METAL_VIEW_RESIZED, .WINDOW_MAXIMIZED:
				redraw = {}
			}
			before, had_hud := opt.menu, opt.hud
			action := window_input(&session, r.window, &scratch.screen, &event, &grab)
			switch action {
			case .None:
			case .Pause:
				open_menu(&session, .Pause)
			case .Exit:
				return true
			case .Fullscreen:
				if sdl.SetWindowFullscreen(r.window, !opt.menu.fullscreen) {
					opt.menu.fullscreen = !opt.menu.fullscreen
				}
			case .Mute:
				if sound {
					mixer.muted = !mixer.muted
					opt.menu.muted = mixer.muted
					_ = sdl.ClearAudioStream(mixer.stream)
				}
			case .Capture:
				save = opt.snapshot
			case .Reset_Audio:
				reset_mix(&mixer)
				if sound {
					_ = sdl.ClearAudioStream(mixer.stream)
				}
			case .Statistics:
				reset_metrics(&scratch.metrics, r, clock.period)
				redraw = {}
			}
			if g.map_open || opt.menu.page != .Dive {
				grab = false
			}
			if before != opt.menu || had_hud != opt.hud {
				redraw = {}
			}
		}
		in_menu := opt.menu.page != .Dive
		now := sdl.GetTicksNS()
		refresh_display(&clock, r.window, now, opt.trace)
		if opt.stats && scratch.metrics.period != clock.period {
			reset_metrics(&scratch.metrics, r, clock.period)
		}
		smooth := clock.period > 0 && clock.period * TICK_HZ < sdl.NS_PER_SECOND
		if !in_menu && !was_in_menu {
			ticks += advance_session(
				&session, sdl.GetKeyboardState(nil), f64(now - last) * 1e-9, smooth, was_on_map,
				&scratch.metrics if opt.stats else nil, r.width, r.height,
			)
		}
		last = now
		if !opt.replay && archive.writable && archive.saved != g.book {
			if !save_journal(&archive, g.book) {
				notify(g, 49, 300)
			}
		}
		should_play := sound && !in_menu
		if audio_running != should_play {
			if in_menu {
				_ = sdl.PauseAudioStreamDevice(mixer.stream)
			} else {
				_ = sdl.ResumeAudioStreamDevice(mixer.stream)
			}
			audio_running = should_play
		}
		if audio_running {
			sync_story(&mixer, g)
			pump_sound(&mixer, g.events)
		}
		g.events = {}
		if i == opt.window_frames && opt.shot != nil {
			save = opt.shot
		}
		flags := sdl.GetWindowFlags(r.window)
		if needs_redraw(&redraw, g, now, flags, save != nil, in_menu) {
			schedule_frame(&clock, now)
			before := r.presented
			view, offset := sample_motion(&session.motion, g, f32(session.lag_ticks))
			if !render(r, view, opt^, scratch, save, offset) {
				return false
			}
			remember_frame(&redraw, g, now, r.presented > before, r.reconfigure, in_menu)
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
	if !gpu.init(&renderer, window, opt.width, opt.height, OCEAN_SHADER) {
		return false
	}
	defer gpu.destroy(&renderer)
	if !gpu.setup_overlay(&renderer) {
		fmt.eprintln("Could not load the game interface. Run mise run assets.")
		return false
	}
	if !load_world(&renderer) {
		fmt.eprintln("Invalid or missing scene. Run mise run build.")
		return false
	}
	defer unload_world()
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
	when #config(MOON_BAKE_WEB, false) {
		if !bake_web() {
			os.exit(1)
		}
		return
	}
	opt, ok := parse_options()
	if !ok {
		fmt.eprintln("Usage: moon [--headless] [--replay] [--frame=N] [--shot=path.png] [--bench=N]")
		fmt.eprintln("  [--width=N --height=N] [--debug=0..4] [--no-hud] [--silent] [--camera=x,y,z,x,y,z]")
		fmt.eprintln("  [--record=N [--day-cycle]]")
		fmt.eprintln("  [--title|--pause|--guide|--routes|--lens=1..50|--observe=1..50|--story=1..50]")
		fmt.eprintf("  [--duet=1..%d|--city|--bedroom|--swim]\n", CHOIRS)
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
