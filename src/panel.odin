package main

import "core:fmt"
import "core:math"
import "gpu"

PANEL_W :: 358
PANEL_H :: 564
PANEL_PAD :: 19
PANEL_RIGHT :: PANEL_W - PANEL_PAD
PANEL_LINE :: gpu.Ink{128, 191, 226, 58}
PANEL_INK :: gpu.Ink{237, 247, 255, 255}
PANEL_MUTED :: gpu.Ink{160, 191, 213, 255}
PANEL_MINT :: gpu.Ink{115, 245, 213, 255}
PANEL_GOLD :: gpu.Ink{255, 213, 134, 255}
PANEL_PINK :: gpu.Ink{255, 139, 173, 255}

draw_performance :: proc(r: ^gpu.Renderer, m: ^Performance, paused: bool) {
	p := &r.overlay
	scale := min(f32(r.width) / 1360, f32(r.height) / 820)
	if paused {
		draw_paused_stats(p, m, r.width, r.height, scale)
		return
	}
	x := f32(r.width) - (PANEL_W + 22) * scale
	y := (f32(r.height) - PANEL_H * scale) * .5
	gpu.begin_panel(p, r.width, r.height, {math.round(x), math.round(y)}, scale)
	gpu.panel_rect(p, 0, 4, PANEL_W, PANEL_H, {3, 10, 25, 68}, 18)
	gpu.panel_rect(p, 0, 0, PANEL_W, PANEL_H, {133, 211, 240, 161}, 18)
	gpu.panel_rect(p, 1, 1, PANEL_W - 2, PANEL_H - 2, {6, 21, 43, 251}, 17)
	for line in ([?]f32{194, 273, 458}) {
		gpu.panel_rect(p, PANEL_PAD, line, PANEL_RIGHT - PANEL_PAD, 1, PANEL_LINE)
	}
	gpu.panel_rect(p, PANEL_PAD, 20, 8, 8, PANEL_MINT, 4)
	gpu.panel_text(p, 35, 29, 15, PANEL_INK, "Производительность")
	gpu.panel_rect(p, PANEL_RIGHT - 35, 13, 35, 22, {39, 67, 94, 255}, 6)
	gpu.panel_text(p, PANEL_RIGHT - 17.5, 29, 14, PANEL_INK, "F4", .Center)
	draw_cadence(p, m, r.surface != nil)
	draw_cpu(p, m)
	draw_gpu(p, m, r)
	draw_scene_stats(p, r)
}

// The atlas uses both sides of the screen for clickable destinations.
// Keep only the last readings in its top margin while the clock is paused.
draw_paused_stats :: proc(p: ^gpu.Overlay, m: ^Performance, w, h: u32, scale: f32) {
	buf: [128]u8
	text := "Пауза · замеры продолжатся после выхода из атласа"
	mean := m.summary.mean
	if mean.interval > 0 && m.gpu_samples > 0 {
		text = fmt.bprintf(
			buf[:], "Пауза   ·   %.1f FPS   ·   CPU %.2f мс   ·   GPU %.2f мс",
			1000 / mean.interval, mean.step + mean.prepare + mean.draw, m.timings.total_ms,
		)
	}
	origin := [2]f32{(f32(w) - 480 * scale) * .5, 6 * scale}
	gpu.begin_panel(p, w, h, origin, scale)
	gpu.panel_rect(p, 0, 0, 480, 34, {6, 21, 43, 244}, 14)
	gpu.panel_rect(p, 9, 6, 35, 22, {39, 67, 94, 255}, 6)
	gpu.panel_text(p, 26.5, 22, 14, PANEL_INK, "F4", .Center)
	gpu.panel_text(p, 258, 22, 14, PANEL_GOLD, text, .Center)
}

draw_cadence :: proc(p: ^gpu.Overlay, m: ^Performance, window: bool) {
	buf: [64]u8
	s := m.summary
	period := f64(m.period) * 1e-6
	fps := "-" if s.mean.interval <= 0 else fmt.bprintf(buf[:], "%.1f", 1000 / s.mean.interval)
	end := gpu.panel_text(p, PANEL_PAD, 73, 37, PANEL_MINT, fps)
	gpu.panel_text(p, end + 7, 72, 15, PANEL_MINT, "FPS")
	if period > 0 {
		rate_format :: "rAF %.0f Гц" when ODIN_OS == .JS else "%.2f Гц"
		hz := fmt.bprintf(buf[:], rate_format, 1000 / period)
		gpu.panel_text(p, PANEL_RIGHT, 55, 16, PANEL_INK, hz, .Right)
		budget := fmt.bprintf(buf[:], "Бюджет %.2f мс", period)
		gpu.panel_text(p, PANEL_RIGHT, 74, 13, PANEL_GOLD, budget, .Right)
	} else {
		mode := "VSync" if window else "Без лимита"
		gpu.panel_text(p, PANEL_RIGHT, 68, 15, PANEL_MUTED, mode, .Right)
	}
	draw_frame_graph(p, m, period)
	labels := [?]string{"Кадр, мс", "P95", "P99", "Пик"}
	values := [?]f64{s.mean.interval, s.p95, s.p99, s.peak}
	draw_row(p, 162, labels, values, m.count > 0)
}

draw_frame_graph :: proc(p: ^gpu.Overlay, m: ^Performance, period: f64) {
	width :: PANEL_RIGHT - PANEL_PAD
	bottom :: 143
	height :: 56
	gpu.panel_rect(p, PANEL_PAD, bottom - height, width, height, {2, 12, 29, 205}, 6)
	if m.count == 0 {
		gpu.panel_text(p, PANEL_W / 2, 120, 14, PANEL_MUTED, "Сбор данных", .Center)
		return
	}
	range_ms := max(1., period * 1.65, m.summary.p95 * 1.25)
	spacing := f32(width - 8) / FRAME_HISTORY
	span := f32(height - 8)
	for i in 0 ..< m.count {
		index := (m.cursor + FRAME_HISTORY - m.count + i) % FRAME_HISTORY
		cost := m.history.interval[index]
		h := max(.7, span * f32(min(cost / range_ms, 1)))
		x := PANEL_PAD + 4 + spacing * f32(FRAME_HISTORY - m.count + i)
		late := cost > period * 1.1 if period > 0 else cost > m.summary.p95
		ink := PANEL_PINK if late else gpu.Ink{68, 202, 190, 219}
		gpu.panel_rect(p, x, bottom - h - 4, spacing - .23, h, ink)
	}
	if period > 0 {
		y := bottom - 4 - span * f32(period / range_ms)
		for i := 0; i < width - 8; i += 8 {
			gpu.panel_rect(p, PANEL_PAD + 4 + f32(i), y, 4, 1, PANEL_GOLD)
		}
	}
}

draw_row :: proc(
	p: ^gpu.Overlay, y: f32, labels: [4]string, values: [4]f64, available: bool,
) {
	buf: [32]u8
	for label, i in labels {
		x := PANEL_PAD + f32(i) * 84
		gpu.panel_text(p, x, y, 12.5, PANEL_MUTED, label)
		text := fmt.bprintf(buf[:], "%.2f", values[i]) if available else "-"
		gpu.panel_text(p, x, y + 20, 16, PANEL_INK, text)
	}
}

draw_cpu :: proc(p: ^gpu.Overlay, m: ^Performance) {
	mean := m.summary.mean
	buf: [48]u8
	title := "CPU · главный поток" if ODIN_OS == .Darwin else "Этапы · по часам"
	gpu.panel_text(p, PANEL_PAD, 220, 16, PANEL_GOLD, title)
	total := mean.step + mean.prepare + mean.draw
	text := fmt.bprintf(buf[:], "%.2f мс", total) if m.count > 0 else "-"
	gpu.panel_text(p, PANEL_RIGHT, 220, 16, PANEL_GOLD, text, .Right)
	labels := [?]string{"Логика", "Подготовка", "Отправка", "Очередь"}
	values := [?]f64{mean.step, mean.prepare, mean.draw, mean.wait}
	draw_row(p, 240, labels, values, m.count > 0)
}

draw_gpu :: proc(p: ^gpu.Overlay, m: ^Performance, r: ^gpu.Renderer) {
	buf: [96]u8
	name := string(r.adapter_name[:r.adapter_length])
	if len(name) > 24 {
		name = name[:24]
	}
	gpu.panel_text(p, PANEL_PAD, 299, 16, PANEL_MINT, fmt.bprintf(buf[:], "GPU · %s", name))
	t := m.timings
	ready := m.gpu_samples > 0
	total := "Замер" if r.profile.supported else "Нет меток"
	if ready {
		total = fmt.bprintf(buf[:], "%.2f мс", t.total_ms)
	}
	gpu.panel_text(p, PANEL_RIGHT, 299, 16, PANEL_MINT, total, .Right)
	labels := [?]string{"Стаи", "Тени", "Сцена", "Свечение", "Лучи в воде", "Постобработка"}
	values := [?]f64{
		t.swarm_ms, t.shadow_ms, t.scene_ms, t.bloom_ms, t.shafts_ms, t.post_ms,
	}
	for label, i in labels {
		y := 323 + 20 * f32(i)
		gpu.panel_text(p, PANEL_PAD, y, 14, PANEL_INK, label)
		gpu.panel_rect(p, 142, y - 8, 139, 5, {40, 65, 88, 255}, 2.5)
		if ready {
			length := 139 * clamp(f32(values[i] / t.total_ms), 0, 1)
			gpu.panel_rect(p, 142, y - 8, max(1, length), 5, PANEL_MINT, 2.5)
		}
		value := fmt.bprintf(buf[:], "%.2f", values[i]) if ready else "-"
		gpu.panel_text(p, PANEL_RIGHT, y, 14, PANEL_INK, value, .Right)
	}
	gpu.panel_text(p, PANEL_PAD, 446, 12.5, PANEL_MUTED, "Время в мс · проходы GPU пересекаются")
}

draw_scene_stats :: proc(p: ^gpu.Overlay, r: ^gpu.Renderer) {
	geometry := scene_stats(r)
	grid := gpu.ray_grid(r.width, r.height, r.mobile != nil)
	buf: [96]u8
	pixels := fmt.bprintf(buf[:], "%d × %d", r.width, r.height)
	gpu.panel_text(p, PANEL_PAD, 484, 16, PANEL_INK, pixels)
	settings := fmt.bprintf(buf[:], "MSAA ×%d · лучи %d × %d", r.samples, grid.x, grid.y)
	gpu.panel_text(p, PANEL_RIGHT, 484, 13, PANEL_MUTED, settings, .Right)
	gpu.panel_text(p, PANEL_PAD, 507, 14, PANEL_MUTED, "Треугольники")
	triangles := fmt.bprintf(
		buf[:], "%.2f млн · %d вызовов", f64(geometry.triangles) * 1e-6, geometry.draws,
	)
	gpu.panel_text(p, PANEL_RIGHT, 507, 14, PANEL_INK, triangles, .Right)
	gpu.panel_text(p, PANEL_PAD, 528, 14, PANEL_MUTED, "Растения")
	plants := fmt.bprintf(buf[:], "%d · участков %d", geometry.plants, geometry.tiles)
	gpu.panel_text(p, PANEL_RIGHT, 528, 14, PANEL_INK, plants, .Right)
	gpu.panel_text(p, PANEL_PAD, 549, 14, PANEL_MUTED, "Рыбы")
	fish := fmt.bprintf(buf[:], "%d CPU · %d GPU", r.fish_instances, gpu.SWARM_COUNT)
	gpu.panel_text(p, PANEL_RIGHT, 549, 14, PANEL_INK, fish, .Right)
}
