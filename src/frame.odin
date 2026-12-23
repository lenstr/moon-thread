package main

import "core:mem"
import "gpu"

OCEAN_BODY :: #load("ocean.wgsl", string) + "\n" + #load("post.wgsl", string)
OCEAN_SHADER :: "const MOBILE = false;\n" +
                "@group(0) @binding(6) var depth_tex: texture_depth_multisampled_2d;\n" + OCEAN_BODY

Options :: struct {
	width, height: u32,
	viewport: Viewport,
	menu: Menu,
	frame, bench, debug, lens, observe, duet: int,
	shot, snapshot: cstring,
	replay, headless, hud, silence, story: bool,
	inspect, deep, wander, show_map, trace, stats: bool,
	eye, target: V3,
	window_frames, record: int,
	day_cycle, city, bedroom, swim: bool,
}

Scratch :: struct {
	arena: mem.Arena,
	bytes: [64 * 1024]u8,
	metrics: Performance,
	screen: Screen,
	title: Game,
}

render :: proc(
	r: ^gpu.Renderer, g: ^Game, opt: Options, scratch: ^Scratch,
	capture: cstring = nil, offset: f32 = 0,
) -> bool {
	m := &scratch.metrics
	start: u64
	if opt.stats {
		start = now_ns()
	}
	// Acquire first so the camera sees the new physical size on the very
	// first frame after moving between a Retina and an external screen.
	drawable, ok := gpu.acquire(r)
	if !ok {
		return false
	}
	if r.surface != nil && drawable == nil && capture == nil {
		m.last_frame, m.step_ns = 0, 0
		return true
	}
	acquire_ns, prepare_start: u64
	if opt.stats {
		acquire_ns = now_ns() - start
		prepare_start = thread_ns()
		if m.resolution.x != r.width || m.resolution.y != r.height {
			reset_metrics(m, r, m.period)
		}
	}
	context.temp_allocator = mem.arena_allocator(&scratch.arena)
	defer free_all(context.temp_allocator)
	context.allocator = mem.panic_allocator()
	frame := new(Frame, context.temp_allocator)
	view, camera := g, opt
	if opt.menu.from_title {
		if scratch.title.tick == 0 {
			scratch.title = title_pose()
		}
		view = &scratch.title
		title_camera(&camera, r.width, r.height)
	}
	populate_frame(frame, view, r.width, r.height, camera.debug, camera.hud, offset, r.mobile != nil, &r.wild)
	if opt.menu.from_title {
		// The close-up on the title card frames only Lumi. The singers
		// enter the scene with the wide view at the start of the dive.
		for i in 0 ..< SINGERS {
			frame.model[SINGER_START + i] = {}
		}
	}
	if camera.inspect {
		make_camera(frame, camera.eye, camera.target, r.width, r.height, .90, frame.eye_time.w)
		frame.light_clip = shadow_camera(camera.target, frame.sky.source.xyz)
	}
	gpu.prepare_view(
		r, frame.world_clip, frame.light_clip, frame.eye_time.xyz,
		frame.school_position[:], frame.model[:],
	)
	draw_interface(&scratch.screen, r, g, frame, opt)
	if !opt.stats || opt.menu.page != .Dive {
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
			m, now_ns(), m.step_ns, draw_start - prepare_start,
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
	tick(g, pilot(g) if replay && g.lens.phase == .Closed else input)
	if metrics != nil {
		metrics.step_ns += thread_ns() - start
	}
}
