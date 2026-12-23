package main

import "base:runtime"
import "core:encoding/json"
import "core:math"
import la "core:math/linalg"

GATE_COUNT :: 5
PEARLS :: 36
VENTS :: 9
NOTES :: 3
LIGHTS_NEEDED :: 3
District :: enum {Amber, Fans, Ice, Kelp, Lanterns, Pearls, Sails, Meadow}
SONG := [NOTES]int{2, 0, 1}
Chart :: struct {
	moons: [STITCHES]V3,
	mermaids: [SINGERS]V3,
	city: City,
	districts: [len(District)]V3,
	gates: [GATE_COUNT]V3,
	child, mother: V3,
	seals, chimes: [NOTES]V3,
	conch: V3,
	manta, harp, cavern: V3,
	weavers: [WEAVERS]V3,
	vents: [VENTS]V3,
	passages: [4]V3,
	pearl_labels: [10]struct {
		index: int,
		offset: [2]f32,
	},
	pearls: [PEARLS]V3,
}
chart: Chart

@(init)
load_chart :: proc "contextless" () {
	context = runtime.default_context()
	data := #load("../assets/chart.json")
	err := json.unmarshal(data, &chart)
	assert(err == nil)
	prepare_choirs()
}

Site :: enum {
	Garden,
	Rings,
	Turtles,
	Wreck,
	Chimes,
	Spiral,
}
SITES :: len(Site)
BEACON_PIN :: SITES + 1
FREE_PIN :: BEACON_PIN + 1
ANIMAL_PIN :: FREE_PIN + 1
CITY_PIN :: ANIMAL_PIN + 1
BED_PIN :: CITY_PIN + 1
SONAR_TICKS :: 246
DASH_TICKS :: 28

// Only these discoveries survive a return to the shell.
Journal :: struct {
	linked: [STITCHES]bool,
	gates: [GATE_COUNT]bool,
	seals: [NOTES]bool,
	pearls: [PEARLS]bool,
	found: [Site]bool,
	lit: [Site]bool,
	beacon_lit: bool,
	shortcuts: [2]bool,
	whale_song, deep_song: bool,
	manta_bond, crystal: bool,
	strings: [STRINGS]bool,
	dyes: [WEAVERS]bool,
	color: int,
	met: [len(Animal)]bool,
	lanterns: [LANTERNS]bool,
}

Expedition :: struct {
	using book: Journal,
	child_pos: V3,
	child_yaw: f32,
	escorting: bool,
	tune: int,
	quiet: int,
	passage_tick, song_tick: int,
	echo: V3,
	riding: bool,
	mount: f32,
	plucked: [STRINGS]int,
	sonar: int,
	dash: int,
	direction: V3,
	recharge: [2]int,
	lift: f32,
	pin: int,
	marker: V3,
	marked_depth: bool,
	map_open: bool,
	selection: int,
	guide: Field_Guide,
	banner: int,
	until_tick: int,
	ignited: [LANTERNS]int,
}

tally :: proc(places: []bool) -> int {
	score := 0
	for done in places {
		score += int(done)
	}
	return score
}

lights :: proc(g: ^Game) -> int {
	count := 0
	for lit in g.lit {
		count += int(lit)
	}
	return count
}

nearest :: proc(pos: V3, spots: []V3, skip: []bool = nil) -> (index: int, distance: f32) {
	index, distance = -1, 10000
	for p, i in spots {
		if skip != nil && skip[i] {
			continue
		}
		d := la.length(p - pos)
		if d < distance {
			index, distance = i, d
		}
	}
	return
}

site_center :: proc(site: Site) -> V3 {
	switch site {
	case .Garden:
		return chart.moons[0]
	case .Rings:
		return chart.gates[0]
	case .Turtles:
		return chart.child
	case .Wreck:
		return chart.seals[0]
	case .Chimes:
		return chart.chimes[1]
	case .Spiral:
		return chart.conch
	}
	unreachable()
}

site_goal :: proc(g: ^Game, site: Site) -> V3 {
	if g.lit[site] {
		return site_center(site)
	}
	switch site {
	case .Garden:
		index, _ := nearest(g.player, chart.moons[:], g.linked[:])
		return jelly_pos(index, f32(g.tick) * TICK)
	case .Rings:
		index, _ := nearest(g.player, chart.gates[:], g.gates[:])
		return chart.gates[index]
	case .Turtles:
		return chart.mother if g.escorting else g.child_pos
	case .Wreck:
		index, _ := nearest(g.player, chart.seals[:], g.seals[:])
		return chart.seals[index]
	case .Chimes:
		return chart.chimes[SONG[g.tune]]
	case .Spiral:
		return chart.conch
	}
	unreachable()
}

destination :: proc(g: ^Game) -> V3 {
	if g.pin == BED_PIN {
		return bedroom_goal(g)
	}
	if g.pin == CITY_PIN {
		return city_goal(g)
	}
	if g.pin == ANIMAL_PIN {
		return animal_position(g, g.guide.tracked)
	}
	if g.phase == .Waking || g.phase == .Answer {
		return WAND
	}
	if g.pin == FREE_PIN {
		return g.marker
	}
	if g.pin == BEACON_PIN {
		return BEACON
	}
	if g.pin > 0 {
		return site_goal(g, Site(g.pin - 1))
	}
	if g.escorting {
		return chart.mother
	}
	best := BEACON
	distance := f32(10000) if g.phase != .Beacon else la.length(best - g.player)
	for lit, site in g.lit {
		if !lit {
			candidate := site_goal(g, site)
			d := la.length(g.player - candidate)
			if d < distance {
				best, distance = candidate, d
			}
		}
	}
	// The wand can pick up an uncharted pearl even between named sites.
	if i, d := nearest(g.player, chart.pearls[:], g.pearls[:]); i >= 0 && d < distance {
		best = chart.pearls[i]
	}
	return best
}

notify :: proc(g: ^Game, id: int, duration := 147) {
	g.banner = id
	g.until_tick = g.tick + duration
}

earn :: proc(g: ^Game, site: Site) {
	if g.lit[site] {
		return
	}
	g.lit[site] = true
	g.found[site] = true
	if g.pin == int(site) + 1 {
		g.pin = 0
	}
	if g.phase == .Swim && lights(g) >= LIGHTS_NEEDED {
		g.phase = .Beacon
	}
	g.events += {.Call}
	pulse(g)
	notify(g, 40 + int(site), 180)
}

Pearl :: struct {
	position: V3,
	collected: bool,
}

pearls :: proc(g: ^Game) -> #soa[]Pearl {
	return soa_zip(position = chart.pearls[:], collected = g.pearls[:])
}

collect_pearls :: proc(g: ^Game) {
	for &pearl in pearls(g) {
		if pearl.collected || la.length(pearl.position - g.player) > 2.25 {
			continue
		}
		pearl.collected = true
		pulse(g)
		switch tally(g.pearls[:]) {
		case 3:
			notify(g, 28, 198)
		case 6:
			notify(g, 29, 198)
		case 12:
			notify(g, 30, 198)
		case 24:
			notify(g, 31, 198)
		case PEARLS:
			notify(g, 32, 243)
		case:
			notify(g, 27, 105)
		}
	}
}

listen :: proc(g: ^Game) {
	if g.lit[.Spiral] {
		return
	}
	if la.length(g.player - chart.conch) < 6.4 && la.length(g.velocity) < .85 {
		g.quiet += 1
		if g.quiet >= 165 {
			earn(g, .Spiral)
		}
	} else {
		g.quiet = 0
	}
}

visit_gates :: proc(g: ^Game) {
	if g.lit[.Rings] {
		return
	}
	gates := soa_zip(position = chart.gates[:], crossed = g.gates[:])
	for &gate, i in gates {
		if gate.crossed {
			continue
		}
		previous := gates[max(0, i - 1)].position
		next := gates[min(i + 1, len(gates) - 1)].position
		axis := next - previous
		axis.y = 0
		across := g.player - gate.position
		if math.abs(la.dot(across, la.normalize(axis))) < .96 && la.length(across) < 4.1 {
			gate.crossed = true
			g.recharge = {}
			pulse(g)
			count := tally(gates.crossed)
			if count == GATE_COUNT {
				earn(g, .Rings)
			} else {
				notify(g, 10 + count, 93)
			}
		}
	}
}

swim_turtle :: proc(g: ^Game) {
	t := f32(g.tick) * TICK
	if !g.escorting && !g.lit[.Turtles] {
		g.child_pos = chart.child + V3{.37 * math.sin(t), .23 * math.cos(2*t), .25 * math.sin(1.4*t)}
		g.child_yaw = 3.32 + .4 * math.sin(.9*t)
		return
	}
	target := g.player + V3{0, .54, 0}
	if g.lit[.Turtles] {
		target = chart.mother + V3{4.6 * math.cos(t*.38), .71 * math.sin(t), 4.6 * math.sin(t*.38)}
	}
	delta := target - g.child_pos
	d := la.length(delta)
	if d > .1 {
		speed := min(10.3, max(0, d - 1.65) * 2.1)
		g.child_pos += delta * (speed * TICK / d)
		if speed > .1 {
			turn := math.atan2(-delta.x, -delta.z) - g.child_yaw
			g.child_yaw += math.atan2(math.sin(turn), math.cos(turn)) * .09
		}
	}
	g.child_pos.y = max(floor_y(g.child_pos) + 0.8, g.child_pos.y)
	if g.escorting && la.length(g.child_pos - chart.mother) < 7.8 {
		g.escorting = false
		earn(g, .Turtles)
	}
}

break_seals :: proc(g: ^Game) {
	seals := soa_zip(position = chart.seals[:], broken = g.seals[:])
	for &seal in seals {
		if seal.broken || la.length(seal.position - g.player) >= 3.25 {
			continue
		}
		seal.broken = true
		g.recharge = {}
		pulse(g)
		count := tally(seals.broken)
		if count == NOTES {
			earn(g, .Wreck)
		} else {
			notify(g, 18 + count, 117)
		}
	}
}

explore :: proc(g: ^Game) {
	swim_turtle(g)
	if g.phase == .Waking || g.phase == .Answer {
		return
	}
	if g.pin == FREE_PIN {
		delta := g.player - g.marker
		if !g.marked_depth {
			delta.y = 0
		}
		if la.length(delta) < 3.2 {
			g.pin = 0
		}
	}
	if g.pin == ANIMAL_PIN {
		check_animal_arrival(g)
	}
	if g.pin == CITY_PIN && tally(g.lanterns[:]) == LANTERNS &&
	   la.length(g.player - chart.city.lamps[2]) < 4 {
		g.pin = 0
	}
	for &found, site in g.found {
		if !found && la.length(site_goal(g, site) - g.player) < 20 {
			found = true
			if g.tick >= g.until_tick {
				notify(g, 50 + int(site), 105)
			}
		}
	}
	collect_pearls(g)
	play_harp(g)
	visit_gates(g)
	listen(g)
	if g.dash > 0 {
		break_seals(g)
	}
}

spell_near_site :: proc(g: ^Game) {
	g.sonar = sonar_duration(g)
	if lamp := nearby_lantern(g); lamp >= 0 {
		light_lantern(g, lamp)
		return
	}
	if g.phase == .Beacon && la.length(g.player - BEACON) < 6.1 {
		g.phase = .Home
		g.home_tick = g.tick
		g.repeat_tick = g.tick + 55
		g.beacon_lit = true
		if g.pin == BEACON_PIN {
			g.pin = 0
		}
		notify(g, 9, 258)
		return
	}
	if !g.lit[.Turtles] && !g.escorting && la.length(g.player - g.child_pos) < 5 {
		g.escorting = true
		notify(g, 16, 158)
		return
	}
	if !g.lit[.Chimes] {
		if i, d := nearest(g.player, chart.chimes[:]); d < 5.2 {
			pitch := [NOTES]Sound{.Third, .Fifth, .Root}
			g.events += {pitch[i]}
			if i == SONG[g.tune] {
				g.tune += 1
				if g.tune == NOTES {
					earn(g, .Chimes)
				} else {
					notify(g, 21 + g.tune, 115)
				}
			} else {
				g.tune = int(i == SONG[0])
				notify(g, 24)
			}
			return
		}
	}
	for &linked, i in g.linked {
		pos := jelly_pos(i, f32(g.tick) * TICK)
		if !linked && la.length(pos - g.player) < 3.8 {
			linked = true
			if tally(g.linked[:]) == STITCHES {
				earn(g, .Garden)
			} else {
				notify(g, 3 + tally(g.linked[:]), 106)
			}
			return
		}
	}
	if can_call_mermaids(g) {
		start_duet(g)
		return
	}
	hidden_response(g)
}

water_current :: proc(g: ^Game, movement: V3) -> V3 {
	flow: V3
	for p in chart.vents {
		delta := g.player - p
		strength := ease((4.8 - la.length(delta.xz)) / 2.45)
		strength *= ease((delta.y + 3.5) / 3.5) * ease((17.0 - g.player.y) / 8.0)
		flow.y += strength * 9.5 * (1 + min(0, movement.y))
	}
	// The ring current assists either direction. A swimmer can leave it at will.
	for i in 1 ..< GATE_COUNT {
		start := chart.gates[i-1]
		span := chart.gates[i] - start
		u := clamp(la.dot(g.player - start, span) / la.dot(span, span), 0, 1)
		d := la.length(g.player - (start + span * u))
		if d < 5 {
			dir := la.normalize(span)
			flow += dir * la.dot(dir, movement) * (5.0 * ease((5 - d) / 3))
			break
		}
	}
	return flow
}

swim_velocity :: proc(g: ^Game, input: Input, move: V3) -> V3 {
	for &clock in g.recharge {
		clock = max(0, clock - 1)
	}
	g.dash = max(0, g.dash - 1)
	g.sonar = max(0, g.sonar - 1)
	total := tally(g.pearls[:])
	if input.dash && g.dash == 0 {
		charges := 2 if total >= 3 else 1
		for &clock in g.recharge[:charges] {
			if clock == 0 {
				g.dash = DASH_TICKS
				clock = 61 if g.lit[.Rings] else 119
				g.direction = move
				if la.length(move) < 0.1 {
					c := math.cos(g.pitch)
					g.direction = {-math.sin(g.yaw)*c, -math.sin(g.pitch), -math.cos(g.yaw)*c}
				}
				g.events += {.Star}
				break
			}
		}
	}

	speed: f32 = 11.6 if input.fast else 5.2
	if g.riding {
		speed = 18.6 if input.fast else 8.3
	}
	if total >= 6 {
		speed *= 1.28
	}
	if total >= 24 {
		speed *= 1.17
	}
	flow := water_current(g, move)
	g.lift = flow.y
	if g.dash > 0 {
		strength := f32(1.38) if g.deep_song else f32(1)
		return g.direction * (strength * (16 + 9 * ease(f32(g.dash) / DASH_TICKS)))
	}
	// Lift swimmers following the thread over the raised promenade.
	// Explicit depth controls always win.
	if (g.pin == CITY_PIN || g.pin == BED_PIN) && move.x < 0 && move.y == 0 && abs(g.player.z) < 4 &&
	   g.player.x > -14 && g.player.x < 0 && g.player.y > -1 {
		flow.y += clamp((chart.city.lamps[0].y - g.player.y) * 3, 0, 10) * (-move.x)
	}
	return move * speed + flow
}

// Bend outward motion along the visible tide. An inward turn always has
// full authority. The hard radial limit remains as a numerical backstop.
edge_current :: proc(p, velocity: V3) -> V3 {
	delta := p.xz - SEA_CENTER
	d := la.length(delta)
	if d < SEA_RADIUS - 9 {
		return velocity
	}
	outward := delta / d
	amount := ease((d - (SEA_RADIUS - 9)) / 9)
	speed := max(0, la.dot(velocity.xz, outward))
	damping := (speed + 2.2) * amount
	return velocity - V3{outward.x, 0, outward.y} * damping
}

prompt :: proc(g: ^Game) -> int {
	if g.rest.active {
		return sleep_caption(g)
	}
	switch g.phase {
	case .Waking:
		return 1
	case .Answer:
		return 2
	case .Swim, .Beacon, .Home:
	}
	if g.banner == 180 && g.tick < g.until_tick {
		return g.banner
	}
	if by_bed(g) {
		return 176
	}
	if lamp := nearby_lantern(g); lamp >= 0 {
		return 167 + lamp
	}
	d := la.length(g.player - BEACON)
	if d < 6.1 && g.phase == .Beacon {
		return 8
	}
	if !g.escorting && !g.lit[.Turtles] && la.length(g.child_pos - g.player) < 5 {
		return 15
	}
	for linked, i in g.linked {
		if !linked && la.length(jelly_pos(i, f32(g.tick) * TICK) - g.player) < 3.8 {
			return 6
		}
	}
	// A new or restored dive can leave the shell before its welcome
	// notice expires. Offer the action as soon as the wand is ready.
	welcome := g.banner == 47 || g.banner == 50
	if (welcome || g.tick >= g.until_tick) && g.tick >= g.spell_ready && can_call_mermaids(g) {
		return 163
	}
	if g.tick < g.until_tick && (g.banner >= 40 || g.banner == 9) {
		return g.banner
	}
	if weaver_nearby(g) >= 0 {
		return 156
	}
	if !g.manta_bond && la.length(g.player - chart.manta) < 8.5 {
		return 143
	}
	if !g.crystal && la.length(g.player - chart.cavern) < 5.8 {
		return 147
	}
	if _, distance := nearest(g.player, chart.passages[:]); distance < 5.5 {
		return 56
	}
	if id := nearby_giant(g); id != 0 && (g.song_tick == 0 || g.tick - g.song_tick > 310) {
		return id
	}
	if g.tick < g.until_tick {
		return g.banner
	}
	if d < 8 && g.phase == .Swim {
		return 33
	}
	if la.length(g.player.xz - SEA_CENTER) > SEA_RADIUS - 5 {
		return 34
	}
	if !g.lit[.Spiral] && la.length(g.player - chart.conch) < 15 {
		return 26 if g.quiet > 0 else 25
	}
	if !g.lit[.Wreck] {
		if _, near := nearest(g.player, chart.seals[:], g.seals[:]); near < 20 {
			return 18
		}
	}
	if !g.lit[.Chimes] {
		if _, near := nearest(g.player, chart.chimes[:]); near < 23 {
			return 21 + g.tune
		}
	}
	if !g.lit[.Rings] {
		if _, near := nearest(g.player, chart.gates[:], g.gates[:]); near < 12 {
			return 10 + tally(g.gates[:])
		}
	}
	if tally(g.strings[:]) < STRINGS && la.length(g.player - chart.harp) < 18 {
		return 149 + tally(g.strings[:])
	}
	if g.escorting {
		return 16
	}
	if !g.lit[.Turtles] && la.length(g.player - chart.mother) < 13 {
		return 17
	}
	if g.lift > 2 {
		return 35
	}
	if g.phase == .Beacon {
		return 7
	}
	if g.riding {
		return 146
	}
	if g.phase == .Home {
		return 36
	}
	if g.tick - g.swim_tick < 380 {
		return 37
	}
	if !g.lit[.Garden] && la.length(g.player - site_goal(g, .Garden)) < 14 {
		return 3 + tally(g.linked[:])
	}
	return 38
}
