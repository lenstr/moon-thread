#+build !js

package main

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import "gpu"

// File offsets live only in the manifest. Adding vertices to one model
// does not change the bytes of any subsequent model.
Vertex_Part :: struct {
	name: string,
	offset, bytes: int,
	copies, step: int,
	procedural: bool,
}

model_range :: proc(model: int) -> (name: string, copies, step: int) {
	switch model {
	case WHALE:
		return "whale", 1, 0
	case LEVIATHAN:
		return "leviathan", 1, 0
	case TURTLE, HATCHLING:
		return "turtles", 2, 1
	case MANTA:
		return "manta", 1, 0
	case SINGER_START ..< SINGER_START + SINGERS:
		return "mermaids", 1, 0
	case LENS:
		return "lens", 1, 0
	case OBJECTS ..< FISH_ID:
		names := [?]string{"animals-reef", "animals-shallows", "animals-north", "animals-deep", "animals-open"}
		return names[min(len(names) - 1, (model - OBJECTS + FIRST_WILD) / 10)], 1, 0
	case JELLY_START ..< JELLY_START + JELLIES:
		return "jelly", JELLIES, -1
	case RAY:
		return "ray", 1, 0
	case HERO, STAFF:
		return "lumi", 1, 0
	case 0:
		return "particles", 1, 0
	case FISH_ID ..= FISH_ID + gpu.SPECIES:
		return "grove", 1, 0
	}
	return "", 0, 0
}

// A group may share a file only if adjusting the shader's pose index
// reproduces every attribute of every other instance.
same_copies :: proc(vertices: []gpu.Vertex, copies, step: int) -> bool {
	if copies <= 0 || len(vertices) % copies != 0 {
		return false
	}
	count := len(vertices) / copies
	for instance in 1 ..< copies {
		for base, i in vertices[:count] {
			expected := base
			expected.data.w += f32(instance * step)
			if expected != vertices[instance * count + i] {
				return false
			}
		}
	}
	return true
}

write_vertices :: proc(vertices: []gpu.Vertex) -> bool {
	parts := make([dynamic]Vertex_Part)
	defer delete(parts)
	stride :: size_of(gpu.Vertex)
	sections, err := os.read_entire_file("build/reef/sections", context.allocator)
	if err != nil {
		fmt.eprintln("Missing reef program. Run mise run assets.")
		return false
	}
	defer delete(sections)
	first, ok := write_reef_parts(&parts, vertices, string(sections))
	if !ok || first == len(vertices) || vertices[first].data.w != WHALE {
		fmt.eprintln("Invalid reef program")
		return false
	}
	for first < len(vertices) {
		name, copies, step := model_range(int(vertices[first].data.w))
		if name == "" {
			return false
		}
		end := first + 1
		for end < len(vertices) {
			next, _, _ := model_range(int(vertices[end].data.w))
			if next != name {
				break
			}
			end += 1
		}
		group := vertices[first:end]
		if !same_copies(group, copies, step) {
			fmt.eprintln("Non-identical model instances", name)
			return false
		}
		if !write_mesh(name, group[:len(group) / copies]) {
			return false
		}
		append(&parts, Vertex_Part{name, first * stride, len(group) * stride, copies, step, false})
		first = end
	}
	encoded, encode_err := json.marshal(parts[:])
	defer delete(encoded)
	return encode_err == nil && write_asset("parts.json", encoded)
}

// Fill unmodelled patches from the desktop mesh, then run the very same
// decoder used in Wasm before accepting a section for publication.
write_reef_parts :: proc(
	parts: ^[dynamic]Vertex_Part, vertices: []gpu.Vertex, sections: string,
) -> (int, bool) {
	stride :: size_of(gpu.Vertex)
	scratch := make([]gpu.Vertex, MESH_BLOCK_BYTES / stride)
	defer delete(scratch)
	first := 0
	list := sections
	for name in strings.split_iterator(&list, "\n") {
		if !strings.has_prefix(name, "reef-") || strings.contains(name, "/") {
			return 0, false
		}
		path := fmt.tprintf("build/reef/%s", name)
		program, err := os.read_entire_file(path, context.allocator)
		if err != nil {
			return 0, false
		}
		defer delete(program)
		count, deltas := pack_reef_section(program, vertices[first:], scratch)
		at := first + count
		if at == first || !write_asset(name, program) {
			return 0, false
		}
		fmt.printf("%s: %d vertices. Maximum error (position, normal, attributes) %v\n", name, at - first, deltas)
		append(parts, Vertex_Part{name, first * stride, (at - first) * stride, 1, 0, true})
		first = at
	}
	return first, first > 0
}

pack_reef_section :: proc(
	program: []byte, source, scratch: []gpu.Vertex,
) -> (written: int, maximum: [3]f32) {
	data := program
	for len(data) > 0 {
		if len(data) < 4 {
			return 0, {}
		}
		size := (^u32)(raw_data(data))^
		if size == 0 || size > MESH_BLOCK_BYTES || size > u32(len(data) - 4) {
			return 0, {}
		}
		packet := data[4:4 + size]
		data = data[4 + size:]
		if !fill_plain_patches(packet, source[written:]) {
			return 0, {}
		}
		count := unpack_reef(scratch, packet)
		if count == 0 || count > len(source) - written {
			fmt.eprintln("Invalid reef packet at vertex", written)
			return 0, {}
		}
		for v, i in scratch[:count] {
			expected := source[written + i]
			error := [3]f32{
				max_component(v.position - expected.position),
				max_component(v.normal - expected.normal),
				max(max_component(v.tint - expected.tint), max_component(v.data - expected.data)),
			}
			for e, j in error {
				maximum[j] = max(maximum[j], e)
			}
			if v.uv != expected.uv || v.data.x != expected.data.x || v.data.w != expected.data.w ||
			   (expected.data.x == 9 && v.position != expected.position) ||
			   !(error.x <= .00005 && error.y <= .0002 && error.z <= .00001) {
				fmt.eprintln("Reef vertex", written + i, "differs:", error, v, expected)
				return 0, {}
			}
		}
		written += count
	}
	return
}

max_component :: proc(v: [$N]f32) -> (largest: f32) {
	for x in v {
		largest = max(largest, abs(x))
	}
	return
}

fill_plain_patches :: proc(packet: []byte, source: []gpu.Vertex) -> bool {
	remaining := packet
	cursor := 0
	components :: size_of(gpu.Vertex) / 4
	for len(remaining) != 0 {
		record, bytes, valid := read_reef_record(&remaining)
		if !valid || int(record.count) > len(source) - cursor {
			return false
		}
		if record.shape == .Plain {
			if len(bytes) != int(record.count) * size_of(gpu.Vertex) {
				return false
			}
			words := ([^]u32)(&source[cursor])[:len(bytes) / 4]
			pack_mesh_block(bytes, words, components)
		}
		cursor += int(record.count)
	}
	return true
}
