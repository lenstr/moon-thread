package main

import la "core:math/linalg"

// Solar time belongs to a dive. Skipping ahead never advances swimmers,
// voice playback, the replay pilot or the cooldowns of Lumi's spells.
DAY_TICKS :: 4 * 60 * TICK_HZ
SKIP_TICKS :: 2 * TICK_HZ

Sky_Clock :: struct {
	offset, skip, until: int,
}

solar_phase :: proc(g: ^Game, offset: f32 = 0) -> f32 {
	if g.rest.active {
		return sleep_phase(g, offset)
	}
	clock := g.sky
	time := f32((g.tick + clock.offset) % DAY_TICKS) + offset
	if g.tick < clock.until {
		progress := 1 - (f32(clock.until - g.tick) - offset) / SKIP_TICKS
		time += f32(clock.skip) * ease(progress)
	}
	if time < 0 {
		time += DAY_TICKS
	}
	if time >= DAY_TICKS {
		time -= DAY_TICKS
	}
	return time / DAY_TICKS
}

is_night :: proc(g: ^Game) -> bool {
	phase := solar_phase(g)
	return phase >= .25 && phase < .75
}

switch_light :: proc(g: ^Game) {
	if g.tick < g.sky.until {
		return
	}
	now := (g.tick + g.sky.offset) % DAY_TICKS
	goal := DAY_TICKS if is_night(g) else DAY_TICKS / 2
	if now > goal {
		goal += DAY_TICKS
	}
	g.sky.skip = goal - now - SKIP_TICKS
	g.sky.until = g.tick + SKIP_TICKS
}

// Shared with WGSL. Store the palette once per frame in linear HDR.
Daylight :: struct {
	source: V4,   // Direction towards the light, moon strength
	surface: V4,  // Upper water, warm horizon glow
	horizon: V4,  // Distant water, strength of the blue veil
	beam: V4,     // Scattered light, intensity of the sun disc
	reef: V4,     // Light on opaque surfaces, intensity of the wand
}

NOON :: Daylight{
	source = {.353, .842, -.408, 0},
	surface = {.022, .36, .86, 0},
	horizon = {.002, .018, .112, 1},
	beam = {.19, .74, .94, 1},
	reef = {1, 1, 1, 1},
}

SUNSET :: Daylight{
	source = {-.54, .41, -.735, 0},
	surface = {.38, .126, .235, 1},
	horizon = {.031, .009, .09, .43},
	beam = {1.86, .48, .128, 1},
	reef = {1.92, .46, .32, 1.25},
}

MIDNIGHT :: Daylight{
	source = {-.22, .62, -.753, 1},
	surface = {.008, .028, .129, 0},
	horizon = {.0018, .004, .028, .10},
	beam = {.058, .143, .39, 0},
	reef = {.26, .135, .245, 2.45},
}

DAWN :: Daylight{
	source = {.59, .43, -.683, 0},
	surface = {.23, .142, .41, .67},
	horizon = {.018, .014, .11, .55},
	beam = {1.2, .54, .44, 1},
	reef = {1.36, .62, .68, 1.25},
}

blend_sky :: proc(a, b: Daylight, weight: f32) -> Daylight {
	return Daylight{
		source = a.source + weight * (b.source - a.source),
		surface = a.surface + weight * (b.surface - a.surface),
		horizon = a.horizon + weight * (b.horizon - a.horizon),
		beam = a.beam + weight * (b.beam - a.beam),
		reef = a.reef + weight * (b.reef - a.reef),
	}
}

daylight :: proc(phase: f32) -> Daylight {
	light := sky_palette(phase)
	light.source.xyz = la.normalize(light.source.xyz)
	return light
}

sky_palette :: proc(phase: f32) -> Daylight {
	// Keep a long bright lagoon and a long moonlit swim. Reserve the
	// shorter intervals between them for amber and rose-coloured skies.
	switch {
	case phase < .125:
		return NOON
	case phase < .25:
		return blend_sky(NOON, SUNSET, ease((phase - .125) * 8))
	case phase < .375:
		return blend_sky(SUNSET, MIDNIGHT, ease((phase - .25) * 8))
	case phase < .625:
		return MIDNIGHT
	case phase < .75:
		return blend_sky(MIDNIGHT, DAWN, ease((phase - .625) * 8))
	case phase < .875:
		return blend_sky(DAWN, NOON, ease((phase - .75) * 8))
	case:
		return NOON
	}
}
