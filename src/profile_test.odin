#+build darwin

package main

import "core:fmt"
import "core:mem"
import "core:slice"
import "core:testing"
import sdl "deps:sdl3"
import "gpu"

Profile_Route :: struct {
	name: string,
	demo: Demo,
	start: int,
}

measure_route :: proc(r: ^gpu.Renderer, route: Profile_Route, fps: int) -> bool {
	g := wakeup()
	g.demo = route.demo
	for _ in 0 ..< route.start {
		step(&g, {}, true)
	}
	scratch: Scratch
	mem.arena_init(&scratch.arena, scratch.bytes[:])
	for _ in 0 ..< 24 {
		if !render(r, &g, {hud = true}, &scratch) {
			return false
		}
	}
	gpu.wait_idle(r)
	if !gpu.profile_next_frame(r) {
		return false
	}

	// All rates traverse the same five seconds of simulation. An uncapped
	// run advances one tick per draw, just like the normal --bench mode.
	TICKS :: 300
	rate := fps if fps > 0 else TICK_HZ
	frames := TICKS * rate / TICK_HZ
	intervals: [TICKS * 2]u64
	assert(frames >= 2 && frames <= len(intervals))
	timer := open_frame_timer()
	defer close_frame_timer(timer)
	previous: u64
	simulation, prepare, submit, draw_wall: u64
	motion: Motion
	fmt.eprintln("Starting", route.name, r.width, r.height, "cap", fps)
	process_start := cpu_ns(.PROCESS_CPUTIME_ID)
	start := sdl.GetTicksNS()
	for i in 0 ..< frames {
		if fps > 0 {
			deadline := start + u64(i) * sdl.NS_PER_SECOND / u64(fps)
			wait_for_frame(timer, deadline)
		}
		before_step := cpu_ns(.THREAD_CPUTIME_ID)
		target := route.start + (i + 1) * TICK_HZ / rate
		for g.tick < target {
			if rate > TICK_HZ {
				motion.previous = g
				motion.valid = true
			}
			step(&g, {}, true)
		}
		before_frame := cpu_ns(.THREAD_CPUTIME_ID)
		frame: Frame
		fraction := f32((i + 1) * TICK_HZ % rate) / f32(rate)
		view, offset := sample_motion(&motion, &g, fraction)
		populate_frame(&frame, view, r.width, r.height, 0, true, offset, false, &r.wild)
		gpu.prepare_view(
			r, frame.world_clip, frame.light_clip, frame.eye_time.xyz,
			frame.school_position[:], frame.model[:],
		)
		draw_interface(&scratch.screen, r, view, &frame, {hud = true})
		before_draw := cpu_ns(.THREAD_CPUTIME_ID)
		wall := sdl.GetTicksNS()
		if !gpu.draw(r, &frame, size_of(Frame)) {
			return false
		}
		now := sdl.GetTicksNS()
		if i > 0 {
			intervals[i - 1] = now - previous
		}
		previous = now
		draw_wall += now - wall
		simulation += before_frame - before_step
		prepare += before_draw - before_frame
		submit += cpu_ns(.THREAD_CPUTIME_ID) - before_draw
	}
	gpu.wait_idle(r)
	elapsed := sdl.GetTicksNS() - start
	process := cpu_ns(.PROCESS_CPUTIME_ID) - process_start
	times, ok := gpu.read_profile(r)
	if !ok || g.tick != route.start + TICKS {
		return false
	}
	unit := 1e-6 / f64(frames)
	samples := intervals[:frames - 1]
	slice.sort(samples)
	p95 := f64(samples[(len(samples) * 95 - 1) / 100]) * 1e-6
	p99 := f64(samples[(len(samples) * 99 - 1) / 100]) * 1e-6
	fmt.printf(
		"%s,%d,%d,%d,%d,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,",
		route.name, r.width, r.height, fps, frames, f64(elapsed) * unit,
		f64(process) * unit, f64(simulation) * unit, f64(prepare) * unit,
		f64(submit) * unit, f64(draw_wall) * unit,
	)
	fmt.printf(
		"%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f\n",
		times.swarm_ms, times.shadow_ms, times.scene_ms,
		times.bloom_ms, times.shafts_ms, times.post_ms, times.total_ms, p95, p99,
	)
	return true
}

run_profiles :: proc(t: ^testing.T) {
	paths := [3]cstring{
		"assets/textures/knit.png",
		"assets/textures/basalt.png",
		"assets/textures/sand.png",
	}
	r: gpu.Renderer
	if !testing.expect(t, gpu.init(&r, nil, 3840, 2160, OCEAN_SHADER, paths)) {
		return
	}
	defer gpu.destroy(&r)
	if !testing.expect(t, gpu.setup_overlay(&r) && load_world(&r)) {
		return
	}
	routes := [?]Profile_Route{
		{"lagoon", {}, 490},
		{"trench", {deep = true}, 3000},
		{"wander", {wander = true}, 4000},
	}
	fmt.println(
		"route,width,height,cap,frames,wall_ms,process_cpu_ms,step_cpu_ms,prepare_cpu_ms," +
		"draw_cpu_ms,draw_wall_ms,swarm_ms,shadow_ms,scene_ms,bloom_ms,shafts_ms,post_ms," +
		"gpu_span_ms,p95_ms,p99_ms",
	)
	for route in routes {
		if !testing.expect(t, measure_route(&r, route, 0)) {
			return
		}
	}
	caps := [?]int{30, 60, 120}
	for fps in caps {
		if !testing.expect(t, measure_route(&r, routes[0], fps)) {
			return
		}
	}
	if testing.expect(t, gpu.set_size(&r, 2560, 1440)) {
		testing.expect(t, measure_route(&r, routes[0], 60))
	}
}

// Keep clock reads and the instrumented draw loop out of the shipping game.
when #config(MOON_PROFILE, false) {
	@(test)
	profile_replays :: proc(t: ^testing.T) {
		run_profiles(t)
	}
}
