package main

import "core:math"
import la "core:math/linalg"

// All schools share one bounded neighbour grid. Positions and velocities are
// read-only during steering, so the result does not depend on update order.
SCHOOLS :: 8
SCHOOL_SIZE :: 48
FISH :: SCHOOLS * SCHOOL_SIZE
CELL_SIZE :: f32(1.45)
GRID_X :: 16
GRID_Y :: 16
GRID_Z :: 32

Fish :: struct {
	position, velocity, steering: V3,
	phase, scale: f32,
}

School :: struct {
	// The grid reads individual columns. Steering and integration use fish records.
	using fish: #soa[FISH]Fish,
	tile:  [SCHOOLS]V3,
	start: [GRID_X * GRID_Y * GRID_Z]i16,
	next:  [FISH]i16,
}

Route :: struct {
	center, radius: V3,
	speed, angle: f32,
}

ROUTES := [SCHOOLS]Route{
	{{0, 2.50, -6.4}, {1.88, 0.53, 1.80}, .57, 1.54},
	{{0, 1.61, -12.9}, {4.3, 1.3, 2.45}, .28, -1.02},
	{{0, 4.26, -16.3}, {5.4, 1.4, 3.78}, .34, 3.12},
	{{0, 1.00, -20.6}, {4.8, 1.7, 3.46}, -.39, 2.13},
	{{-8, -3.2, -11}, {5.4, 1.53, 3.59}, .41, 5.80},
	{{10, 4.26, 11}, {5.2, 1.70, 2.58}, -.25, 4.07},
	{{11, 6, -9}, {4.7, 2.17, 1.92}, .37, 1.84},
	{{-11, 5, 10}, {6.2, 1.52, 4.17}, .29, -.62},
}

route_sample :: proc(route: Route, time: f32) -> (target, speed: V3) {
	a := route.angle + time * route.speed
	s, c := math.sin(a), math.cos(a)
	y := a * 1.74 + route.angle
	target = route.center + route.radius * V3{c, math.sin(y), s}
	speed = route.speed * route.radius * V3{-s, 1.74 * math.cos(y), c}
	return
}

seed_school :: proc(s: ^School) {
	for route, group in ROUTES {
		anchor, velocity := route_sample(route, 0)
		for j in 0 ..< SCHOOL_SIZE {
			i := group * SCHOOL_SIZE + j
			k := f32(i)
			spin := k * 2.399963
			radius := 0.25 + .92 * math.sqrt(f32(j) / SCHOOL_SIZE)
			offset := V3{radius * math.cos(spin), .58 * math.sin(k * 1.51), radius * math.sin(spin)}
			s.fish[i] = Fish{
				position = anchor + offset,
				velocity = velocity + offset * .22,
				phase = math.sin(35.43*k) * 3.14,
				scale = (.19 + .083 * math.sin(87.94*k)) * (0.74 if group == 0 else 1),
			}
		}
	}
}

// The last four schools are drawn from a repeating 3D lattice. Their entire
// pose is recycled only beyond the visible radius. Keep the steering grid
// bounded even when the swimmer is far from the origin.
LAGOON_SCHOOLS :: 4

position_schools :: proc(g: ^Game) {
	s := &g.school
	for group in LAGOON_SCHOOLS ..< SCHOOLS {
		route := ROUTES[group]
		period := V3{39, 26, 39}
		tile: V3
		for &v, axis in tile {
			v = period[axis] * math.round((g.player[axis] - route.center[axis]) / period[axis])
		}
		center := route.center + tile
		floor := floor_y(center)
		tile.y = clamp(center.y, floor + 3.4, 23.8) - route.center.y
		shift := tile - s.tile[group]
		if shift == {} {
			continue
		}
		s.tile[group] = tile
		first := group * SCHOOL_SIZE
		for &position in s.position[first:first + SCHOOL_SIZE] {
			position += shift
			position.y = max(position.y, floor_y(position) + .72)
		}
	}
}

// Coordinates wrap in the lookup table, but distances are always measured
// in world space. A bucket can contain unrelated fish without exerting force.
school_cell :: proc(p: V3) -> int {
	x := int(math.floor(p.x / CELL_SIZE)) & (GRID_X - 1)
	y := int(math.floor(p.y / CELL_SIZE)) & (GRID_Y - 1)
	z := int(math.floor(p.z / CELL_SIZE)) & (GRID_Z - 1)
	return x + GRID_X * (y + GRID_Y * z)
}

rebuild_grid :: proc(s: ^School) {
	s.start = {}
	for p, i in s.position {
		cell := school_cell(p)
		s.next[i] = s.start[cell]
		s.start[cell] = i16(i + 1)
	}
}

neighbour_force :: proc(s: ^School, i: int) -> V3 {
	p := s.position[i]
	cell := school_cell(p)
	cell_x := cell % GRID_X
	cell_y := cell / GRID_X % GRID_Y
	cell_z := cell / (GRID_X * GRID_Y)
	separate, cohesion, alignment: V3
	count: f32
	for z in -1 ..= 1 {
		for y in -1 ..= 1 {
			plane := (cell_z + z) & (GRID_Z - 1)
			row := ((cell_y + y) & (GRID_Y - 1)) + GRID_Y * plane
			for x in -1 ..= 1 {
				column := (cell_x + x) & (GRID_X - 1)
				entry := s.start[column + GRID_X * row]
				for entry != 0 {
					j := int(entry) - 1
					entry = s.next[j]
					if j == i {
						continue
					}
					q := s.position[j] - p
					d2 := la.dot(q, q)
					if d2 < .33 {
						separate -= q * ((.33 - d2) / max(.012, d2))
					}
					if d2 < CELL_SIZE * CELL_SIZE && i / SCHOOL_SIZE == j / SCHOOL_SIZE {
						cohesion += q
						alignment += s.velocity[j]
						count += 1
					}
				}
			}
		}
	}
	force := separate * .83
	if count > 0 {
		force += .76 * cohesion / count + 1.52 * (alignment / count - s.velocity[i])
	}
	return force
}

avoid :: proc(delta: V3, radius, force: f32) -> V3 {
	d2 := la.dot(delta, delta)
	if d2 >= radius * radius {
		return {}
	}
	d := math.sqrt(d2)
	return delta * (force * (1 - d / radius) / max(.05, d))
}

whale_position :: proc(t: f32) -> V3 {
	angle := (t - 9.65) * 0.147
	return {
		10.8 * math.sin(angle),
		9.02 + 0.65 * math.sin(t * 0.69),
		-27.8 + 6.05 * math.cos(angle),
	}
}

swim_school :: proc(g: ^Game) {
	s := &g.school
	position_schools(g)
	rebuild_grid(s)
	t := f32(g.tick) * TICK
	whale := whale_position(t)
	for route, group in ROUTES {
		anchor, route_velocity := route_sample(route, t)
		anchor += s.tile[group]
		first := group * SCHOOL_SIZE
		for &fish, j in s.fish[first:first + SCHOOL_SIZE] {
			position := fish.position
			flow := t * 1.75 + fish.phase
			eddy := V3{math.sin(flow), math.cos(flow * .54), math.cos(flow)}
			to_anchor := anchor - position
			velocity_delta := route_velocity - fish.velocity
			force := neighbour_force(s, first + j)
			force += to_anchor * 1.16 + velocity_delta * 1.49 + eddy * .51
			force += avoid(position - g.player, 1.85, 10.4)
			force += avoid(position - whale, 2.8, 5.6)
			if g.pulse > 0 {
				delta := position - g.pulse_start
				d := la.length(delta)
				front := 7 * (1 - g.pulse)
				wave := max(0, 1 - math.abs(front - d) / 1.34)
				force += delta * (wave * g.pulse * 15.0 / max(.1, d))
			}
			if blocked(position + fish.velocity * .48) {
				force += to_anchor * 2.5 - fish.velocity * 3 + V3{0, 3, 0}
			}
			force.y += 8 * max(0, floor_y(position) + .5 - position.y)
			fish.steering = force
		}
	}
	for &fish in s.fish {
		fish.velocity += TICK * fish.steering
		speed := la.length(fish.velocity)
		fish.velocity *= min(1., 5.20 / max(speed, .001))
		fish.position += TICK * fish.velocity
		fish.position.y = max(floor_y(fish.position) + .27, fish.position.y)
		fish.phase += TICK * (5.2 + 3.6 * speed)
		if fish.phase > 2 * math.PI {
			fish.phase -= 2 * math.PI
		}
	}
}
