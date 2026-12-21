package main

// One sample bank for the SDL mixer and Web Audio. Pitch is quantized to
// the desktop mixer's fixed-point cursor so both hosts play the same scale.
SAMPLE_UNIT :: 4096
MAX_VOICES :: 14

Sound_Settings :: struct {
	file: string,
	gain: f32,
	rate: f32,
	loop: bool,
}

SOUNDS := [Sound]Sound_Settings{
	.Sea    = {"water.wav", .16, 1, true},
	.Music  = {"moon.wav", .19, 1, true},
	.Call   = {"bell.wav", 1.08, 1, false},
	.Star   = {"star.wav", .50, 1, false},
	.Voice  = {"echo.wav", .78, 1, false},
	.Whale  = {"whale.wav", .39, 1, false},
	.Deep   = {"deep.wav", .60, 1, false},
	.Root   = {"bell.wav", .89, .80, false},
	.Second = {"bell.wav", .88, .90, false},
	.Third  = {"bell.wav", .86, 1, false},
	.Fifth  = {"bell.wav", .83, 1.20, false},
	.Sixth  = {"bell.wav", .80, 1.35, false},
}

sample_step :: proc(id: Sound) -> int {
	return int(SOUNDS[id].rate * SAMPLE_UNIT + .5)
}
