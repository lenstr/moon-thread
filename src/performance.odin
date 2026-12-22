package main

import "core:slice"
import "gpu"

when ODIN_OS != .Darwin {
	// On other hosts these stages are labelled as elapsed time.
	thread_ns :: proc() -> u64 {
		return now_ns()
	}
}

FRAME_HISTORY :: 180

Frame_Cost :: struct {
	interval, step, prepare, draw, wait: f64,
}

Frame_Summary :: struct {
	mean: Frame_Cost,
	p95, p99, peak: f64,
}

Performance :: struct {
	history: #soa[FRAME_HISTORY]Frame_Cost,
	cursor, count: int,
	last_frame, next_summary: u64,
	period: u64,
	resolution: [2]u32,
	step_ns: u64,
	summary: Frame_Summary,

	timings: gpu.Timings,
	gpu_samples: int,
	first_submission: int,
	next_query: int,
	bench_submission: int,
	bench_times: gpu.Timings,
}

reset_metrics :: proc(m: ^Performance, r: ^gpu.Renderer, period: u64) {
	m^ = {
		resolution = {r.width, r.height},
		period = period,
		first_submission = r.submitted + 1,
	}
}

summarize_frames :: proc(m: ^Performance) -> Frame_Summary {
	if m.count == 0 {
		return {}
	}
	ordered := m.history.interval
	slice.sort(ordered[:m.count])
	// A short moving mean keeps the live counters responsive. Percentiles
	// and spikes use the full history, including stalls older than the mean.
	mean: Frame_Cost
	recent := min(m.count, 30)
	for i in 0 ..< recent {
		frame := m.history[(m.cursor + FRAME_HISTORY - 1 - i) % FRAME_HISTORY]
		mean.interval += frame.interval
		mean.step += frame.step
		mean.prepare += frame.prepare
		mean.draw += frame.draw
		mean.wait += frame.wait
	}
	n := f64(recent)
	return {
		mean = {mean.interval / n, mean.step / n, mean.prepare / n, mean.draw / n, mean.wait / n},
		p95 = ordered[(95 * m.count - 1) / 100],
		p99 = ordered[(99 * m.count - 1) / 100],
		peak = ordered[m.count - 1],
	}
}

record_frame :: proc(m: ^Performance, now: u64, step, prepare, draw, wait: u64) {
	if m.last_frame != 0 && now > m.last_frame {
		m.history[m.cursor] = {
			interval = f64(now - m.last_frame) * 1e-6,
			step = f64(step) * 1e-6,
			prepare = f64(prepare) * 1e-6,
			draw = f64(draw) * 1e-6,
			wait = f64(wait) * 1e-6,
		}
		m.cursor = (m.cursor + 1) % FRAME_HISTORY
		m.count = min(m.count + 1, FRAME_HISTORY)
		if now >= m.next_summary || m.count <= 8 {
			m.summary = summarize_frames(m)
			m.next_summary = now + 200_000_000
		}
	}
	m.last_frame = now
}

sample_gpu :: proc(m: ^Performance, r: ^gpu.Renderer) {
	timings, available := gpu.poll_profile(r)
	if available && r.profile.recorded_at >= m.first_submission {
		if r.profile.recorded_at == m.bench_submission {
			m.bench_times = timings
		}
		m.timings = timings
		m.gpu_samples += 1
	}
	if r.profile.supported && r.submitted >= m.next_query && gpu.profile_next_frame(r) {
		m.next_query = r.submitted + 8
	}
}

Scene_Stats :: struct {
	draws, triangles, plants, tiles: int,
}

// Count the main color pass after CPU culling, including instanced fish
// and plants. Shadow casters and full-screen passes are counted separately
// by the GPU timers, not in this geometry total.
scene_stats :: proc(r: ^gpu.Renderer) -> Scene_Stats {
	if r.mobile != nil {
		return mobile_stats(r, r.mobile)
	}
	stats := desktop_stats(r)
	if r.opaque_count > r.world.terrain_count {
		stats.draws += 1
	}
	if r.indices > r.opaque_count {
		stats.draws += 1
	}
	stats.triangles += int((r.indices - r.world.terrain_count) / 3)
	return stats
}

desktop_stats :: proc(r: ^gpu.Renderer) -> Scene_Stats {
	stats: Scene_Stats
	for &cell in r.world.cells {
		if !cell.view {
			continue
		}
		if cell.terrain.count > 0 {
			stats.tiles += 1
			stats.draws += 1
			if cell.cutaway && 0 < cell.cutaway_count && cell.cutaway_count < cell.terrain.count {
				stats.draws += 1
			}
			stats.triangles += int(cell.terrain.count / 3)
		}
		if cell.near {
			for span, i in cell.plants {
				if span.count != 0 {
					stats.draws += 1
					stats.triangles += int(r.world.models[i].count / 3) * int(span.count)
					stats.plants += int(span.count)
				}
			}
		}
	}
	if r.fish_instances > 0 {
		stats.draws += 1
		stats.triangles += int(r.fish_index_count / 3) * int(r.fish_instances)
	}
	return stats
}

mobile_stats :: proc(r: ^gpu.Renderer, m: ^gpu.Mobile_View) -> Scene_Stats {
	stats: Scene_Stats
	stats.tiles = m.tiles
	for phase in ([2]gpu.Actor_Pass{.Opaque, .Glass}) {
		list := &m.draws[phase]
		stats.draws += list.count
		for span in list.ranges[:list.count] {
			stats.triangles += int(span.count / 3)
		}
	}
	for layer in ([2]gpu.Reef_Layer{.Opaque, .Cutaway}) {
		list := &m.reef[layer]
		stats.draws += list.count
		for span, i in m.plants.spans[layer] {
			if span.count > 0 {
				stats.draws += 1
				stats.plants += int(span.count)
				stats.triangles += int(span.count * (r.world.models[i].count / 3))
			}
		}
		for span in list.ranges[:list.count] {
			stats.triangles += int(span.count / 3)
		}
	}
	stats.draws += m.fish.count
	for span in m.fish.ranges[:m.fish.count] {
		stats.triangles += int(r.fish_index_count / 3) * int(span.count)
	}
	return stats
}
