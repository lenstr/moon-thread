#+build !js

package main

import "core:testing"
import sdl "deps:sdl3"
import "gpu"

@(test)
frame_statistics_keep_a_rolling_history_in_frame_order :: proc(t: ^testing.T) {
	m: Performance
	testing.expect(t, summarize_frames(&m) == {})
	now := u64(sdl.NS_PER_SECOND)
	record_frame(&m, now, 0, 0, 0, 0)
	testing.expect(t, m.count == 0)
	for ms in 1 ..= 191 {
		now += u64(ms) * sdl.NS_PER_MS
		record_frame(&m, now, 100_000, 200_000, 300_000, 400_000)
	}
	// The ring now holds 12..191 ms. The newest thirty span 162..191.
	s := summarize_frames(&m)
	testing.expect(t, m.count == FRAME_HISTORY && m.cursor == 11)
	testing.expect(t, m.history.interval[0] == 181 && m.history.interval[11] == 12)
	testing.expect(t, s.mean.interval == 176.5)
	testing.expect(t, abs(s.mean.step - .1) < 1e-6 && abs(s.mean.prepare - .2) < 1e-6)
	testing.expect(t, abs(s.mean.draw - .3) < 1e-6 && abs(s.mean.wait - .4) < 1e-6)
	testing.expect(t, s.p95 == 182 && s.p99 == 190 && s.peak == 191)
}

@(test)
stats_exclude_pauses_and_reset_after_a_display_change :: proc(t: ^testing.T) {
	m: Performance
	r := gpu.Renderer{width = 3840, height = 2160, submitted = 55}
	reset_metrics(&m, &r, 16_666_667)
	record_frame(&m, 1_000_000, 0, 0, 0, 0)
	record_frame(&m, 17_000_000, 0, 0, 0, 0)
	m.last_frame = 0
	record_frame(&m, 3_000_000_000, 0, 0, 0, 0)
	record_frame(&m, 3_018_000_000, 0, 0, 0, 0)
	testing.expect(t, m.count == 2 && m.summary.mean.interval == 17 && m.summary.peak == 18)
	m.gpu_samples = 2
	m.timings.total_ms = 9
	r.submitted = 58
	r.width, r.height = 3024, 1964
	reset_metrics(&m, &r, 8_333_333)
	testing.expect(t, m.period == 8_333_333 && m.resolution == {3024, 1964})
	testing.expect(t, m.count == 0 && m.summary == {} && m.last_frame == 0)
	testing.expect(t, m.gpu_samples == 0 && m.first_submission == 59 && m.timings == {})
	sample_gpu(&m, &r)
	testing.expect(t, !r.profile.pending && m.gpu_samples == 0)
}

@(test)
scene_stats_include_only_submitted_geometry_and_instances :: proc(t: ^testing.T) {
	r: gpu.Renderer
	m := new(gpu.Visible_Scene)
	defer free(m)
	r.visible = m
	testing.expect(t, scene_stats(&r) == {})
	r.world.models[0].count = 12
	m.tiles = 2
	m.reef[.Opaque].count = 2
	m.reef[.Opaque].ranges[0] = {0, 6}
	m.reef[.Opaque].ranges[1] = {66, 9}
	m.reef[.Shadow].count = 1
	m.reef[.Shadow].ranges[0] = {6, 60}
	m.plants.spans[.Cutaway][0].count = 3
	m.plants.spans[.Shadow][0].count = 100
	m.fish.count = 1
	m.fish.ranges[0] = {0, 8}
	r.opaque_count, r.indices = 84, 90
	r.actors.draws[.Opaque].count = 1
	r.actors.draws[.Opaque].ranges[0] = {75, 9}
	r.actors.draws[.Glass].count = 1
	r.actors.draws[.Glass].ranges[0] = {84, 6}
	r.fish_instances, r.fish_index_count = 8, 12
	stats := scene_stats(&r)
	testing.expect(t, stats.draws == 6 && stats.triangles == 54)
	testing.expect(t, stats.plants == 3 && stats.tiles == 2)
	m.reef[.Opaque].ranges[0].count = 3
	m.reef[.Cutaway].count = 1
	m.reef[.Cutaway].ranges[0] = {3, 3}
	stats = scene_stats(&r)
	testing.expect(t, stats.draws == 7 && stats.triangles == 54 && stats.tiles == 2)
	m.reef[.Opaque].ranges[0] = {66, 9}
	m.reef[.Opaque].count = 1
	m.reef[.Cutaway].ranges[0] = {0, 6}
	testing.expect(t, scene_stats(&r).draws == 6)
}
