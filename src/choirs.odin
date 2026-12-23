package main

import "core:math"
import la "core:math/linalg"

// The first nine pairs live at the shell and the eight entrances marked on
// the map. Further pairs flank the routes through the middle of the ocean.
INNER_CHOIRS := [?]V3{
	{-13, 5, -41},   // jellyfish
	{-60, 9, -53},   // rings
	{51, 6, -40},    // lily beds
	{81, -9, -124},  // wreck
	{14, -53, -153}, // springs
	{-104, -7, -139}, // nautilus
	{-75, 5, 14},    // lanterns
	{101, 6, -89},   // harp
	{26, -21, -189}, // crystal cave
	{9, 8, 57},      // southern passage
	{-9, 5, -89},    // above the trench
}

PALACE_CHOIR :: 1 + len(District) + len(INNER_CHOIRS)
CHOIRS :: PALACE_CHOIR + 1
Choir :: struct {
	center, along: V3,
	homes: [SINGERS]V3,
	reach, tempo, phase: f32,
	dye: [2]f32,
}
choirs: [CHOIRS]Choir

// Reuse the two detailed models. At a boundary between choirs both pairs
// are beyond their visible radius, so no change of costume is visible.
prepare_choirs :: proc() {
	for &pair, i in choirs {
		if i == 0 {
			pair.homes = chart.mermaids
			pair.center = (pair.homes[0] + pair.homes[1]) * .5
			pair.tempo = 1
			pair.dye = {1, 0}
			continue
		}
		if i == PALACE_CHOIR {
			pair.center = chart.city.singers
			pair.along = {0, 0, 1}
			pair.homes = {pair.center + 2.15 * pair.along, pair.center - 2.15 * pair.along}
			pair.tempo, pair.phase = .72, 1.65
			pair.dye = {math.cos(f32(.8)), math.sin(f32(.8))}
			continue
		}
		if i <= len(District) {
			center := chart.districts[i - 1]
			outward, _ := bank_axes(center)
			pair.center = center - 3 * outward + V3{0, 2.45, 0}
		} else {
			pair.center = INNER_CHOIRS[i - 1 - len(District)]
		}
		_, along := bank_axes(pair.center)
		pair.along = along
		span := 1.65 + .13 * f32(i % 4)
		pair.homes = {pair.center + span * along, pair.center - span * along}
		pair.tempo = .77 + .025 * f32((7 * i) % PALACE_CHOIR)
		pair.phase = f32(i) * 2.4
		// Turn the two original palettes in opposite directions.
		angle := f32((7 * i) % PALACE_CHOIR) * (2 * math.PI / PALACE_CHOIR)
		pair.dye = {math.cos(angle), math.sin(angle)}
	}
	for &pair, i in choirs {
		pair.reach = 48
		for other, j in choirs {
			if i != j {
				pair.reach = min(pair.reach, .5 * la.length(other.center - pair.center))
			}
		}
	}
}

nearest_choir :: proc(player: V3) -> int {
	chosen := 0
	closest := f32(1e9)
	for &pair, i in choirs {
		delta := player - pair.center
		distance_sq := la.dot(delta, delta)
		if distance_sq < closest {
			chosen, closest = i, distance_sq
		}
	}
	return chosen
}

singer_at :: proc(pair: ^Choir, i: int, time: f32) -> V3 {
	phase := time * 1.58 * pair.tempo + pair.phase + 2.4 * f32(i)
	p := pair.homes[i] + V3{.155 * math.sin(.51 * phase), .116 * math.cos(phase), .14 * math.sin(phase)}
	// An outward and inward sweep, with the two partners bobbing in canon.
	sway := .31 * math.sin(.55 * phase)
	p += pair.along * sway
	return p
}
