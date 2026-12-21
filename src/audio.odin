package main

import "core:fmt"
import "core:mem"
import sdl "deps:sdl3"

STRINGS :: 5

Clip :: struct {
	samples: []i16,
}
Voice :: struct {
	clip: Sound,
	cursor: int,
	playing: bool,
}
Mixer :: struct {
	stream: ^sdl.AudioStream,
	sounds: [Sound]Clip,
	voices: [14]Voice,
	out: [1024]f32,
	muted: bool,
}

load_clips :: proc(m: ^Mixer) -> bool {
	paths := [Sound]cstring{
		.Sea = "assets/audio/water.wav",
		.Music = "assets/audio/moon.wav",
		.Call = "assets/audio/bell.wav",
		.Star = "assets/audio/star.wav",
		.Voice = "assets/audio/echo.wav",
		.Whale = "assets/audio/whale.wav",
		.Deep = "assets/audio/deep.wav",
		.Root = nil, .Second = nil, .Third = nil, .Fifth = nil, .Sixth = nil,
	}
	for path, id in paths {
		if path == nil {
			continue
		}
		spec: sdl.AudioSpec
		buffer: [^]u8
		size: u32
		if !sdl.LoadWAV(path, &spec, &buffer, &size) {
			fmt.eprintln("Audio unavailable:", path)
			return false
		}
		m.sounds[id].samples = ([^]i16)(buffer)[:size / 2]
		if spec.channels != 1 || spec.freq != 44100 || spec.format != .S16LE || size < 2 {
			return false
		}
	}
	reset_mix(m)
	return true
}

reset_mix :: proc(m: ^Mixer) {
	m.voices = {}
	m.voices[0] = {clip = .Sea, playing = true}
	m.voices[1] = {clip = .Music, playing = true}
}

start_sound :: proc(m: ^Mixer) -> bool {
	if !sdl.InitSubSystem({.AUDIO}) || !load_clips(m) {
		return false
	}
	m.stream = sdl.OpenAudioDeviceStream(sdl.AUDIO_DEVICE_DEFAULT_PLAYBACK, &{.F32, 1, 44100}, nil, nil)
	if m.stream == nil {
		return false
	}
	return sdl.ResumeAudioStreamDevice(m.stream)
}

stop_sound :: proc(m: ^Mixer) {
	if m.stream != nil {
		sdl.DestroyAudioStream(m.stream)
	}
	for sound in m.sounds {
		sdl.free(raw_data(sound.samples))
	}
}

mix_samples :: proc(m: ^Mixer, count := len(m.out)) {
	context.allocator = mem.panic_allocator()
	gain := [Sound]f32{
		.Sea = 0.16, .Music = 0.19, .Call = 1.08, .Star = 0.50,
		.Voice = 0.78, .Whale = 0.39, .Deep = 0.60,
		.Root = 0.89, .Second = 0.88, .Third = 0.86, .Fifth = 0.83, .Sixth = 0.80,
	}
	m.out = {}
	for &voice in m.voices {
		if !voice.playing {
			continue
		}
		// One preloaded ElevenLabs bell covers the five notes. A fixed-point
		// cursor gives sample-identical pitch changes across mixer buffers.
		UNIT :: 4096
		PENTATONIC := [STRINGS]f32{.80, .90, 1, 1.20, 1.35}
		clip := m.sounds[voice.clip].samples
		speed := UNIT
		if voice.clip >= .Root {
			clip = m.sounds[.Call].samples
			speed = int(PENTATONIC[int(voice.clip) - int(Sound.Root)] * UNIT + .5)
		}
		scale := gain[voice.clip] / 32768.0
		for &sample in m.out[:count] {
			if voice.cursor >= len(clip) * UNIT {
				if voice.clip != .Sea && voice.clip != .Music {
					voice.playing = false
					break
				}
				voice.cursor = 0
			}
			i := voice.cursor / UNIT
			a := f32(clip[i])
			b := f32(clip[min(i + 1, len(clip) - 1)])
			frac := f32(voice.cursor % UNIT) / UNIT
			sample += (a + frac * (b - a)) * scale
			voice.cursor += speed
		}
	}
	if m.muted {
		m.out = {}
	}
}

play_events :: proc(m: ^Mixer, events: Events) {
	for sound in events {
		for &voice in m.voices[2:] {
			if !voice.playing {
				voice = {clip = sound, playing = true}
				break
			}
		}
	}
}

pump_sound :: proc(m: ^Mixer, events: Events) {
	play_events(m, events)
	queued := sdl.GetAudioStreamQueued(m.stream)
	for queued >= 0 && queued < 3 * size_of(m.out) {
		mix_samples(m)
		if !sdl.PutAudioStreamData(m.stream, &m.out, size_of(m.out)) {
			break
		}
		queued += size_of(m.out)
	}
}
