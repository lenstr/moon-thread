#+build !js

package main

import la "core:math/linalg"
import "core:testing"

// Keep the scalar grid walk as an independent reference for accumulation order.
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

@(test)
school_forces_match_the_scalar_grid :: proc(t: ^testing.T) {
	if !load_test_reef(t) {
		return
	}
	for ticks, route in ([3]int{3900, 5450, 5400}) {
		g := wakeup()
		g.demo = {deep = route == 1, wander = route == 2}
		for _ in 0 ..< ticks {
			s := &g.school
			position_schools(&g)
			steer_school(s)
			for force, i in s.steering {
				if force != neighbour_force(s, i) {
					testing.expect(t, false, "Neighbour forces diverged")
					return
				}
			}
			step(&g, {}, true)
		}
	}
}
