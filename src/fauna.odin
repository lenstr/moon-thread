package main

import "base:runtime"
import "core:encoding/json"
import "core:math"
import la "core:math/linalg"
import "gpu"

// Keep the index stable across the field guide, the mesh archive and captures.
Animal :: enum {
	Turtle, Ray, Whale, Jellyfish, Fish,
	Manta, Clownfish, Crab, Dolphin, Octopus,
	Starfish, Seahorse, Puffer, Shrimp, Boxfish,
	Tang, Angelfish, Lionfish, Wrasse, Moray,
	Beluga, Narwhal, Walrus, Seal, Orca,
	Otter, SeaLion, Lobster, Urchin, SeaDragon,
	Angler, Squid, Hatchetfish, CombJelly, Nautilus,
	SeaSnail, Hermit, SeaBunny, Clam, Cuttlefish,
	Hammerhead, Swordfish, Sailfish, Sunfish, Shark,
	Dugong, Sawfish, Flounder, FlyingFish, SeaSnake,
}
PER_BANK :: 5
INNER_ANIMALS :: 10
FIRST_WILD :: int(Animal.Clownfish)
#assert(len(Animal) == INNER_ANIMALS + len(District) * PER_BANK)
#assert(len(Animal) - FIRST_WILD + 1 == gpu.WILD_COUNT)

// The butterflyfish has a detailed reef model. Keep the much smaller
// instanced school separate so every distant fish doesn't pay for a close-up.
wild_index :: proc(id: Animal) -> int {
	return gpu.WILD_COUNT - 1 if id == .Fish else int(id) - FIRST_WILD
}

wild_id :: proc(index: int) -> Animal {
	return .Fish if index == gpu.WILD_COUNT - 1 else Animal(index + FIRST_WILD)
}

Habit :: enum {Swim, Cruise, Hover, Drift, Sway, Bottom}
Animal_Card :: struct {
	id: Animal,
	name, clue, story: string,
	// Absolute positions for the inner reef and local coordinates in the
	// outer banks. For bottom dwellers Y is clearance above the local sand.
	// Radius is in metres. pose holds lens yaw, pitch and size.
	at: V3,
	size: f32,
	habit: Habit,
	pose: V3,
}

ANIMALS: [Animal]Animal_Card

@(init)
load_fauna :: proc "contextless" () {
	context = runtime.default_context()
	data := #load("../assets/fauna.json")
	entries: [len(Animal)]Animal_Card
	err := json.unmarshal(data, &entries)
	assert(err == nil)
	for entry, i in entries {
		assert(int(entry.id) == i && entry.name != "" && entry.clue != "" && entry.story != "")
		ANIMALS[entry.id] = entry
	}
}

bank_axes :: proc(center: V3) -> (outward, along: V3) {
	dir := la.normalize(center.xz - SEA_CENTER)
	return {dir.x, 0, dir.y}, {dir.y, 0, -dir.x}
}

wild_home :: proc(id: Animal) -> V3 {
	entry := &ANIMALS[id]
	position := entry.at
	if int(id) >= INNER_ANIMALS {
		center := chart.districts[(int(id) - INNER_ANIMALS) / PER_BANK]
		outward, along := bank_axes(center)
		position = center + along * entry.at.x + outward * entry.at.z
		position.y += entry.at.y
	}
	if entry.habit == .Bottom {
		position.y = floor_y(position) + entry.at.y
	}
	return position
}

// Follow a small oval oriented along the bank. Compute heading from its
// derivative so fast swimmers turn smoothly at both ends of a patrol.
wild_pose :: proc(id: Animal, time: f32) -> (p: V3, yaw, pitch, roll: f32) {
	entry := &ANIMALS[id]
	center := wild_home(id)
	outward, along := bank_axes(center)
	phase := f32(int(id)) * 2.399963
	a := time * (.35 + .078 * math.sin(phase)) + phase
	s, c := math.sin(a), math.cos(a)
	p = center
	yaw = math.atan2(outward.x, outward.z)
	// Residents of the inner reef face the opening shell. At the outer
	// banks they look back into the water rather than towards the current.
	if int(id) < INNER_ANIMALS {
		yaw = math.atan2(center.x, center.z)
	}
	switch entry.habit {
	case .Swim, .Cruise:
		reach := f32(3.83) if entry.habit == .Cruise else f32(2.42)
		wide := reach * .52
		p += along * (reach * s) + outward * (wide * c)
		p.y += .50 * math.sin(1.7 * a)
		dir := along * (reach * c) - outward * (wide * s)
		yaw = math.atan2(-dir.x, -dir.z)
		pitch = .17 * math.cos(1.7 * a)
		roll = .14 * math.sin(2 * a)
	case .Hover:
		p += along * (1.14 * c)
		p.y += .39 * math.sin(2.12 * a)
		yaw += 1.18 * s
		pitch = .12 * math.sin(3.6 * a)
	case .Drift:
		p += along * (1.55 * s) + outward * (.71 * c)
		p.y += .53 * math.sin(1.64 * a)
		yaw += .82 * c
		roll = .18 * math.sin(1.9 * a)
	case .Sway:
		p.y += .27 * math.sin(2.7 * a)
		yaw += .66 * s
		pitch = .15 * math.cos(2.1 * a)
	case .Bottom:
		p += along * (.45 * s)
		yaw += .48 * c
		// Follow the local sand plane with both the flippers and the shell.
		d := entry.size * .64
		forward := V3{-math.sin(yaw), 0, -math.cos(yaw)} * d
		right := V3{-forward.z, 0, forward.x}
		up := (floor_y(p + forward) - floor_y(p - forward)) / (2 * d)
		cross := (floor_y(p + right) - floor_y(p - right)) / (2 * d)
		roll = math.atan(cross)
		pitch = math.atan(up)
		p.y = floor_y(p) + entry.at.y * math.sqrt(1 + up * up + cross * cross) + .028 * math.sin(3 * a)
	}
	return
}

place_wildlife :: proc(poses: ^gpu.Wild_Poses, time: f32) {
	for &pose, i in poses {
		id := wild_id(i)
		p, yaw, pitch, roll := wild_pose(id, time)
		pose = transform(p, yaw, pitch, ANIMALS[id].size)
		if roll != 0 {
			pose *= la.matrix4_rotate_f32(roll, {0, 0, 1})
		}
	}
}
