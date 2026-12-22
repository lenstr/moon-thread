#+build !js

package main

import "core:math"
import la "core:math/linalg"
import "core:os"
import "core:testing"

@(test)
tail_follows_the_stroke_without_stretching :: proc(t: ^testing.T) {
	g := wakeup()
	f: Frame
	pose_tail(&f)
	tip := f.tail[TAIL_RINGS - 1].center.xyz
	testing.expect(t, tip.x > .75)
	for i in 0 ..< 270 {
		input := Input{move = {0, 0, -1}, dash = i == 0, fast = i < 80}
		if i >= 180 {
			input = {}
		}
		step(&g, input, false)
		populate_frame(&f, &g, 1280, 720, 0, true)
		for ring, j in f.tail {
			if j > 0 {
				gap := la.length(ring.center - f.tail[j - 1].center)
				testing.expect(t, abs(gap - TAIL_SPACING) < 1e-5)
			}
			testing.expect(t, abs(la.length(ring.across) - 1) < 1e-5)
			testing.expect(t, abs(la.length(ring.depth) - 1) < 1e-5)
			testing.expect(t, abs(la.dot(ring.across, ring.depth)) < 1e-5)
		}
		next := f.tail[TAIL_RINGS - 1].center.xyz
		testing.expectf(t, la.length(next - tip) < .20, "Discontinuous stroke at %d", i)
		tip = next
		if i == 70 {
			testing.expect(t, abs(tip.x) < .15 && tip.z > .2)
		}
	}
	testing.expect(t, tip.x > .75)
}

// Project the actual fin mesh using the same two rings as tail_skin. Tips
// alone miss the outer arc of a lobe as it folds back towards the cuff.
tail_bounds :: proc(f: ^Frame, mesh: Mesh) -> (lo, hi: [2]f32) {
	clip := f.world_clip * f.model[HERO]
	lo = {1, 1}
	for v in mesh.vertices {
		if v.data.y != -2 {
			continue
		}
		p := v.position
		along := -p.y / TAIL_SPACING
		i := min(int(along), TAIL_RINGS - 2)
		a, b := f.tail[i], f.tail[i + 1]
		start := a.center + p.x * a.across + p.z * a.depth
		end := b.center + p.x * b.across + p.z * b.depth
		point := math.lerp(start, end, along - f32(i))
		point.w = 1
		h := clip * point
		uv := h.xy * [2]f32{.5, -.5} / h.w + .5
		lo.x = min(lo.x, uv.x)
		lo.y = min(lo.y, uv.y)
		hi.x = max(hi.x, uv.x)
		hi.y = max(hi.y, uv.y)
	}
	return
}

@(test)
tail_fits_beside_title_controls_and_above_lens_answers :: proc(t: ^testing.T) {
	bytes, err := os.read_entire_file("assets/characters.mesh", context.allocator)
	if !testing.expect(t, err == nil) {
		return
	}
	defer delete(bytes)
	data := bytes
	mesh, ok := read_mesh(&data)
	if !testing.expect(t, ok) {
		return
	}
	for vertex in mesh.vertices {
		if vertex.data.y == -2 {
			testing.expect(t, -vertex.position.y >= 0 && -vertex.position.y <= (TAIL_RINGS - 1) * TAIL_SPACING)
		}
	}
	for size in ([?][2]u32{{320, 568}, {390, 844}, {568, 320}, {844, 390}, {768, 1024}, {1024, 768}, {1280, 720}}) {
		opt := Options{viewport = {touch = true, width = f32(size.x), height = f32(size.y)}}
		title_camera(&opt, size.x, size.y)
		g := title_pose()
		f: Frame
		populate_frame(&f, &g, size.x, size.y, 0, false)
		make_camera(&f, opt.eye, opt.target, size.x, size.y, .90, f.eye_time.w)
		lo, hi := tail_bounds(&f, mesh)
		testing.expect(t, hi.x > lo.x && hi.y > lo.y)
		if size.x < size.y {
			testing.expectf(t, lo.x > .01 && hi.y < .54, "Cover at %v: %v to %v", size, lo, hi)
		} else {
			left := f32(.54) if size.y < 380 else f32(.455)
			testing.expectf(t, lo.x > left, "Cover at %v: %v to %v", size, lo, hi)
		}
		open_lens(&g)
		g.lens.phase = .Asking
		for age := 40; age <= 630; age += 13 {
			g.lens.ticks = age
			populate_frame(&f, &g, size.x, size.y, 0, true)
			lo, hi = tail_bounds(&f, mesh)
			bottom := f32(.71) if size.x < 680 && size.x < size.y else f32(.78)
			testing.expectf(t, lo.x > 0 && hi.y < bottom, "Lens at %v, tick %d: %v to %v", size, age, lo, hi)
		}
	}
}
