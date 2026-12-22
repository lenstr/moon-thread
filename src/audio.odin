#+build !js

package main

import "core:fmt"
import "core:mem"
import sdl "deps:sdl3"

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
	stories: [len(Animal)]Clip,
	narrator, narration_cursor: int,
	story_number: u8,
	duck: f32,
	voices: [MAX_VOICES]Voice,
	out: [1024]f32,
	muted: bool,
}

load_clip :: proc(clip: ^Clip, path: cstring, rate: i32) -> bool {
	spec: sdl.AudioSpec
	buffer: [^]u8
	size: u32
	if !sdl.LoadWAV(path, &spec, &buffer, &size) {
		fmt.eprintln("Audio unavailable:", path)
		return false
	}
	if spec.channels != 1 || spec.freq != rate || spec.format != .S16LE || size < 2 {
		sdl.free(buffer)
		return false
	}
	clip.samples = ([^]i16)(buffer)[:size / 2]
	return true
}

load_clips :: proc(m: ^Mixer) -> bool {
	for id in Sound {
		if id >= .Root {
			continue
		}
		path := fmt.ctprintf("assets/audio/%s", SOUNDS[id].file)
		if !load_clip(&m.sounds[id], path, 44100) {
			return false
		}
	}
	for animal in Animal {
		path := fmt.ctprintf("assets/audio/voices/%v.wav", animal)
		if !load_clip(&m.stories[int(animal)], path, 22050) {
			return false
		}
	}
	reset_mix(m)
	return true
}

reset_mix :: proc(m: ^Mixer) {
	m.voices = {}
	m.narrator, m.narration_cursor, m.duck = 0, 0, 0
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
	for story in m.stories {
		sdl.free(raw_data(story.samples))
	}
}

sync_story :: proc(m: ^Mixer, g: ^Game) {
	id := speaker(g)
	if m.narrator == id && m.story_number == g.story_number {
		return
	}
	m.story_number = g.story_number
	m.narrator, m.narration_cursor = id, 0
	if id > 0 {
		for &voice in m.voices {
			if voice.clip == .Voice {
				voice.playing = false
			}
		}
	}
}

// Narrators are mono at half the mix rate. Interpolate the odd samples
// and ease the music down and up without allocating a second mix buffer.
mix_story :: proc(m: ^Mixer, samples: []f32) {
	clip: []i16
	if m.narrator > 0 {
		clip = m.stories[m.narrator - 1].samples
	}
	if m.narration_cursor >= 2 * len(clip) && m.duck == 0 {
		return
	}
	for &sample in samples {
		i := m.narration_cursor / 2
		if i >= len(clip) {
			m.duck = max(0, m.duck - 1.0 / 13230)
			sample *= 1 - .63 * m.duck
			continue
		}
		m.duck = min(1, m.duck + 1.0 / 1323)
		voice := f32(clip[i])
		if m.narration_cursor % 2 == 1 && i + 1 < len(clip) {
			voice = .5 * (voice + f32(clip[i + 1]))
		}
		sample = clamp(sample * (1 - .63 * m.duck) + voice * (.82 / 32768), -1, 1)
		m.narration_cursor += 1
	}
}

mix_samples :: proc(m: ^Mixer, count := len(m.out)) {
	context.allocator = mem.panic_allocator()
	m.out = {}
	for &voice in m.voices {
		if !voice.playing {
			continue
		}
		// One preloaded ElevenLabs bell covers the five notes. A fixed-point
		// cursor gives sample-identical pitch changes across mixer buffers.
		source := Sound.Call if voice.clip >= .Root else voice.clip
		clip := m.sounds[source].samples
		speed := sample_step(voice.clip)
		scale := SOUNDS[voice.clip].gain / 32768.0
		for &sample in m.out[:count] {
			if voice.cursor >= len(clip) * SAMPLE_UNIT {
				if !SOUNDS[voice.clip].loop {
					voice.playing = false
					break
				}
				voice.cursor = 0
			}
			i := voice.cursor / SAMPLE_UNIT
			a := f32(clip[i])
			b := f32(clip[min(i + 1, len(clip) - 1)])
			frac := f32(voice.cursor % SAMPLE_UNIT) / SAMPLE_UNIT
			sample += (a + frac * (b - a)) * scale
			voice.cursor += speed
		}
	}
	mix_story(m, m.out[:count])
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
