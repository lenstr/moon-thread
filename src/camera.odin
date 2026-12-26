package main

import "core:math"
import la "core:math/linalg"

// The terrain is sampled directly from the baked sand. Only rock surfaces
// occupy 25 cm voxels. A 4 m cube of open water costs just one page index.
SEA_CENTER :: [2]f32{0, -72}
SEA_RADIUS :: f32(196)
SURFACE_Y :: f32(27)
ROCK_PAGES :: 108
ROCK_HALF :: ROCK_PAGES * 2
GRID_ORIGIN :: V3{SEA_CENTER.x - ROCK_HALF, -92, SEA_CENTER.y - ROCK_HALF}
GRID_SCALE :: f32(4)
#assert(SEA_RADIUS + 17 <= ROCK_HALF)
#assert(SEA_RADIUS < 200)

Sand :: [401][401]f32
Page_Index :: [ROCK_PAGES][32][ROCK_PAGES]u16
Rock_Page :: [64]u64
Rock_Masks :: [65536]Rock_Page

// The baker can address 65,536 pages. The files end immediately after the
// last occupied page. Web packets omit sand but retain the alignment padding.
Terrain :: struct {
	sand:  Sand,
	pages: Page_Index,
	bits:  Rock_Masks,
}

Terrain_View :: struct {
	sand:  ^Sand,
	pages: ^Page_Index,
	bits:  []Rock_Page,
	used:  int,
}

when ODIN_OS == .JS {
	sand_heights: Sand
	terrain := Terrain_View{sand = &sand_heights}
} else {
	// Writable storage for the baker and the CPU tests.
	baked: Terrain
	terrain := Terrain_View{sand = &baked.sand, pages = &baked.pages, bits = baked.bits[:]}
}

bind_terrain :: proc(data: []byte) -> bool {
	start :: int(offset_of(Terrain, pages))
	masks :: int(offset_of(Terrain, bits)) - start
	size := len(data) - masks
	if size <= size_of(Rock_Page) || size > size_of(Rock_Masks) || size % size_of(Rock_Page) != 0 {
		return false
	}
	count := size / size_of(Rock_Page)
	terrain.pages = (^Page_Index)(raw_data(data))
	terrain.bits = ([^]Rock_Page)(&data[masks])[:count]
	terrain.used = count - 1
	return true
}

floor_y :: proc(p: V3) -> f32 {
	u := clamp(p.x + 200, 0, 399.999)
	v := clamp(p.z + 272, 0, 399.999)
	x, z := int(u), int(v)
	dx, dz := u - f32(x), v - f32(z)
	first := terrain.sand[z][x] * (1 - dx) + terrain.sand[z][x+1] * dx
	last := terrain.sand[z+1][x] * (1 - dx) + terrain.sand[z+1][x+1] * dx
	return first * (1 - dz) + last * dz
}

voxel :: proc(p: V3, create: bool) -> (word: ^u64, mask: u64) {
	c := (p - GRID_ORIGIN) * GRID_SCALE
	x, y, z := int(c.x), int(c.y), int(c.z)
	if x < 0 || x >= ROCK_PAGES * 16 || y < 0 || y >= 512 || z < 0 || z >= ROCK_PAGES * 16 {
		return
	}
	page := &terrain.pages[z >> 4][y >> 4][x >> 4]
	if page^ == 0 {
		if !create {
			return
		}
		terrain.used += 1
		assert(terrain.used < len(terrain.bits))
		page^ = u16(terrain.used)
	}
	cell := (x & 15) + ((y & 15) << 4) + ((z & 15) << 8)
	return &terrain.bits[page^][cell >> 6], u64(1) << uint(cell & 63)
}

mark_triangle :: proc(a, b, c: V3) {
	// Fill the triangle by sweeping short line segments between two edges.
	span := max(la.length(b - a), la.length(c - a))
	rows := max(1, int(math.ceil(span * GRID_SCALE * 1.65)))
	for i in 0 ..= rows {
		u := f32(i) / f32(rows)
		start := a + (b - a) * u
		across := (c - b) * u
		steps := max(1, int(math.ceil(la.length(across) * GRID_SCALE * 1.65)))
		for j in 0 ..= steps {
			p := start + across * (f32(j) / f32(steps))
			if word, mask := voxel(p, true); word != nil {
				word^ |= mask
			}
		}
	}
}

blocked :: proc(p: V3) -> bool {
	word, mask := voxel(p, false)
	return word != nil && word^ & mask != 0
}

line_of_sight :: proc(origin, desired: V3, clearance: f32) -> V3 {
	delta := desired - origin
	distance := la.length(delta)
	if distance < .001 {
		return origin
	}
	// A fixed stride keeps the same samples when the camera boom retracts.
	direction := delta / distance
	stride :: 1 / (GRID_SCALE * 2.5)
	count := int(math.ceil(distance / stride))
	for i in 1 ..= count {
		at := min(distance, f32(i) * stride)
		p := origin + direction * at
		if blocked(p) || p.y < floor_y(p) + 0.21 || p.y > SURFACE_Y + 1.6 {
			return origin + direction * max(0, at - clearance)
		}
	}
	return desired
}

follow_camera :: proc(
	f: ^Frame, g: ^Game, side, back: V3, swim, finale: f32, width, height: u32, time: f32,
) {
	scale := .88 + .92 * swim + .19 * finale + .76 * ease(g.mount)
	// In portrait the same shoulder offset can hide the swimmer outside
	// the view. Pull back a little and centre the boom on narrower screens.
	narrow := clamp((1 - f32(width) / f32(height)) * 1.8, 0, 1)
	// Frame the singers on either side of the shell in portrait. Release
	// the extra space as the normal swimming camera pulls back.
	intro := ease((.77 - f32(width) / f32(height)) / .34) * (1 - swim)
	distance := min(g.radius * scale * (1 + narrow * .27 + intro * .36), 13.5)
	lateral := (.26 + swim * .92) * (1 - .85 * narrow)
	offset := side * lateral + V3{0, .21 + .78 * swim, 0}
	// Follow the centre of the glide. Limit the lateral displacement on
	// narrow displays and keep the player's chosen horizon level.
	drift := g.stroke.drift * swim
	offset -= drift - side * (la.dot(side, drift) * narrow * .68)
	shoulder := min(1, distance / 4.8 + (1 - swim) * .32)
	aim := line_of_sight(g.player, g.player + shoulder * offset, .19)
	facing := math.cos(g.pitch) * back + V3{0, math.sin(g.pitch), 0}
	desired := aim + facing * distance
	eye := line_of_sight(aim, desired, .26)
	// The offset camera can clear a rock while the direct sightline to the
	// swimmer is obstructed. Retract along the actual sightline in that case.
	arm := la.length(eye - aim)
	shoulder_offset := (aim - g.player) * ease(arm / 2.45)
	eye = line_of_sight(g.player, g.player + shoulder_offset + facing * arm, .23)
	arm = la.length(eye - g.player)
	aim = g.player + shoulder_offset * ease(arm / 2.45)
	if arm < .52 {
		// When the wall is flush with the player, keep the same viewing
		// direction and put the eye in the clear water ahead of the wall.
		aim = eye - facing
	}
	make_camera(f, eye, aim, width, height, 0.89 + 0.22 * swim + narrow * .135 + intro * .30, time)
}
