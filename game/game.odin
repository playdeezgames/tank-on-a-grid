// Rules and state for Tank on a Grid: a tank on a map (GRID_W by GRID_H cells) of grass, trees and rivers,
// spending movement points (MP) each turn to drive, turn its hull, aim its turret (apart from the hull) and
// fire, which knocks trees down. No JS here; the browser layer in
// src/web draws it in wireframe 3D (Poips!' look) and routes input.
package game

GRID_W :: 32
GRID_H :: 32

// MP the tank has each turn. Every action costs 1 MP (the user, December 12, 2026): a quarter turn of the
// hull, a cell forward, a cell back, or pointing the turret any way at all.
MP_PER_TURN :: 3
MP_COST :: 1

// Directions: 0 north (up the screen; the camera looks north), 1 east, 2 south, 3 west.
DX := [4]int{0, 1, 0, -1}
DZ := [4]int{-1, 0, 1, 0}
DIR_NAMES := [4]string{"north", "east", "south", "west"}

// What a cell of the map holds. Trees and water stop the tank; a shell knocks a tree down and flies over
// water. Bridges cross the rivers.
Terrain :: enum u8 {
	Grass,
	Tree,
	Water,
	Bridge,
}

MAP_CELLS :: GRID_W * GRID_H
SHOT_RANGE :: 8 // cells a shell flies before it lands
SHELL_SPEED :: 24.0 // cells a second, in the picture

Phase :: enum u8 {
	Title,
	Play,
}

// Order matches the page's command constants (web/index.html).
Command :: enum u8 {
	Forward,
	Backward,
	Hull_Left, // anticlockwise, seen from above
	Hull_Right, // clockwise
	Turret_Left,
	Turret_Right,
	Aim_North,
	Aim_East,
	Aim_South,
	Aim_West,
	End_Turn,
	Start,
	New,
	Fire,
}

// Order matches SOUNDS in web/index.html.
Sound :: enum u8 {
	Step,
	Bump,
	Drive,
	Turret,
	Start,
	Hull,
	Turn_Over,
	Fire,
	Timber, // a tree comes down
}

Tank :: struct {
	x, z:   int,
	hull:   int, // the way the hull faces; forward is this way
	turret: int, // the way the gun points, in the world: neither driving nor turning the hull moves it
}

NOTE_SECS :: 3.0
DRIVE_SPEED :: 6.0 // cells a second, in the picture
TURN_SPEED :: 720.0 // degrees a second, in the picture

Game :: struct {
	phase:      Phase,
	cells:      [MAP_CELLS]Terrain,
	rng:        u64,
	tank:       Tank,
	turn:       int, // the turn now, from 1
	mp:         int, // MP left this turn
	new_armed:  bool,
	note:       string,
	note_t:     f32,
	// The picture catches up with the rules: where the tank is drawn and how its parts are turned.
	px, pz:     f32,
	hull_deg:   f32,
	turret_deg: f32,
	// The last shell: from the gun's cell to where it stopped, t its progress in cells. felled is the tree it
	// knocked down (drawn standing until the shell gets there), -1 none; burst_t the flash after.
	shot_from:  [2]f32,
	shot_dir:   int,
	shot_len:   f32,
	shot_t:     f32,
	shot_live:  bool,
	felled:     int,
	burst_t:    f32,
	sounds:     [16]Sound,
	n_sounds:   int,
}

new_game :: proc(seed: u64) -> Game {
	g: Game
	g.rng = seed ~ 0x9e3779b97f4a7c15
	reset(&g)
	g.phase = .Title
	return g
}

// A fresh map, the tank on the land nearest its middle, hull and turret facing north, on turn 1 with full MP.
reset :: proc(g: ^Game) {
	make_map(g)
	g.tank = {x = GRID_W / 2, z = GRID_H / 2}
	place_tank(g)
	g.turn, g.mp = 1, MP_PER_TURN
	g.shot_live, g.felled, g.burst_t = false, -1, 0
	g.new_armed = false
	g.note, g.note_t = "", 0
	snap(g)
}

// Puts the picture where the rules are.
snap :: proc(g: ^Game) {
	g.px, g.pz = f32(g.tank.x), f32(g.tank.z)
	g.hull_deg = f32(g.tank.hull) * 90
	g.turret_deg = f32(g.tank.turret) * 90
}

on_board :: proc(x, z: int) -> bool {return x >= 0 && x < GRID_W && z >= 0 && z < GRID_H}

at :: proc(g: ^Game, x, z: int) -> Terrain {return g.cells[z * GRID_W + x]}

set :: proc(g: ^Game, x, z: int, t: Terrain) {
	if on_board(x, z) {g.cells[z * GRID_W + x] = t}
}

// --- Random numbers (splitmix64; no core:math/rand, see the vault's Gotchas on wasm RNG) ---------

next :: proc(g: ^Game) -> u64 {
	g.rng += 0x9e3779b97f4a7c15
	z := g.rng
	z = (z ~ (z >> 30)) * 0xbf58476d1ce4e5b9
	z = (z ~ (z >> 27)) * 0x94d049bb133111eb
	return z ~ (z >> 31)
}

below :: proc(g: ^Game, n: int) -> int {
	if n <= 1 {return 0}
	return int(next(g) % u64(n)) // modulo in u64: int is 32 bits on wasm
}

// --- The map ---------------------------------------------------------------------------------

// Two rivers, one wandering north to south and one west to east, each with bridges every so often; then
// woods (clumps grown from a few seeds) and scattered trees on the grass.
make_map :: proc(g: ^Game) {
	for i in 0 ..< MAP_CELLS {g.cells[i] = .Grass}
	river(g, true)
	river(g, false)
	for _ in 0 ..< 7 + below(g, 4) {
		x, z := below(g, GRID_W), below(g, GRID_H)
		for _ in 0 ..< 14 + below(g, 20) {
			if on_board(x, z) && at(g, x, z) == .Grass {set(g, x, z, .Tree)}
			d := below(g, 4)
			x, z = x + DX[d], z + DZ[d]
			if !on_board(x, z) {x, z = clamp(x, 0, GRID_W - 1), clamp(z, 0, GRID_H - 1)}
		}
	}
	for i in 0 ..< MAP_CELLS {
		if g.cells[i] == .Grass && below(g, 100) < 4 {g.cells[i] = .Tree}
	}
	join_land(g)
}

// Labels the land (anything but water) into pieces joined edge to edge; returns how many, and the biggest.
land_pieces :: proc(g: ^Game, label: ^[MAP_CELLS]int) -> (n, biggest: int) {
	for i in 0 ..< MAP_CELLS {label[i] = -1}
	stack: [MAP_CELLS]int
	best_size := 0
	for start in 0 ..< MAP_CELLS {
		if label[start] >= 0 || g.cells[start] == .Water {continue}
		label[start] = n
		stack[0] = start
		top, size := 1, 1
		for top > 0 {
			top -= 1
			i := stack[top]
			for d in 0 ..< 4 {
				x, z := i % GRID_W + DX[d], i / GRID_W + DZ[d]
				j := z * GRID_W + x
				if !on_board(x, z) || label[j] >= 0 || g.cells[j] == .Water {continue}
				label[j] = n
				size += 1
				stack[top] = j
				top += 1
			}
		}
		if size > best_size {best_size, biggest = size, n}
		n += 1
	}
	return
}

// A river's bends can cut off a pocket of land. Each pocket gets a bridge (the fewest water cells) to the
// biggest piece of land, so the whole map can be reached.
join_land :: proc(g: ^Game) {
	label: [MAP_CELLS]int
	for _ in 0 ..< 64 {
		n, main := land_pieces(g, &label)
		if n <= 1 {return}
		piece := 1 if main == 0 else 0
		// Breadth first from the pocket through water until the main land.
		from: [MAP_CELLS]int
		queue: [MAP_CELLS]int
		head, tail := 0, 0
		for i in 0 ..< MAP_CELLS {
			from[i] = -2
			if label[i] == piece {
				from[i] = -1
				queue[tail] = i
				tail += 1
			}
		}
		found := -1
		search: for head < tail {
			i := queue[head]
			head += 1
			for d in 0 ..< 4 {
				x, z := i % GRID_W + DX[d], i / GRID_W + DZ[d]
				j := z * GRID_W + x
				if !on_board(x, z) || from[j] != -2 {continue}
				if label[j] == main {
					found = i
					break search
				}
				if g.cells[j] != .Water {continue}
				from[j] = i
				queue[tail] = j
				tail += 1
			}
		}
		for i := found; i >= 0 && g.cells[i] == .Water; i = from[i] {g.cells[i] = .Bridge}
	}
}

// A river across the whole map: down (north to south) or across (west to east). It drifts sideways now and
// then, filling the corner cell so it stays unbroken, and gets a bridge every 6 to 9 cells along it.
river :: proc(g: ^Game, down: bool) {
	long, wide := GRID_H if down else GRID_W, GRID_W if down else GRID_H
	side := wide / 4 + below(g, wide / 2)
	drift := 0
	next_bridge := 3 + below(g, 4)
	for step in 0 ..< long {
		bridge := step == next_bridge
		if bridge {next_bridge += 6 + below(g, 4)}
		lay :: proc(g: ^Game, down: bool, step, side: int, bridge: bool) {
			x, z := side, step
			if !down {x, z = step, side}
			if !on_board(x, z) {return}
			if bridge {set(g, x, z, .Bridge)} else if at(g, x, z) != .Bridge {set(g, x, z, .Water)}
		}
		lay(g, down, step, side, bridge)
		// Drift: keep going the way it was going most of the time, sometimes start or stop.
		if below(g, 4) == 0 {drift = below(g, 3) - 1}
		if drift != 0 && !bridge {
			ns := clamp(side + drift, 1, wide - 2)
			if ns != side {
				side = ns
				lay(g, down, step, side, false)
			}
		}
	}
}

// Moves the tank to the land nearest where it is (searching outward), and clears the trees around it.
place_tank :: proc(g: ^Game) {
	best, best_d := -1, max(int)
	for i in 0 ..< MAP_CELLS {
		if g.cells[i] == .Water {continue}
		dx, dz := i % GRID_W - g.tank.x, i / GRID_W - g.tank.z
		if d := dx * dx + dz * dz; d < best_d {best, best_d = i, d}
	}
	g.tank.x, g.tank.z = best % GRID_W, best / GRID_W
	for dz in -1 ..= 1 do for dx in -1 ..= 1 {
		x, z := g.tank.x + dx, g.tank.z + dz
		if on_board(x, z) && at(g, x, z) == .Tree {set(g, x, z, .Grass)}
	}
}

passable :: proc(t: Terrain) -> bool {return t == .Grass || t == .Bridge}

sound :: proc(g: ^Game, s: Sound) {
	if g.n_sounds < len(g.sounds) {
		g.sounds[g.n_sounds] = s
		g.n_sounds += 1
	}
}

take_sounds :: proc(g: ^Game) -> []Sound {
	n := g.n_sounds
	g.n_sounds = 0
	return g.sounds[:n]
}

say :: proc(g: ^Game, s: string) {
	g.note, g.note_t = s, NOTE_SECS
}

// Has this turn moved anything yet, or any turn before it?
moved :: proc(g: ^Game) -> bool {return g.turn > 1 || g.mp < MP_PER_TURN}

press :: proc(g: ^Game, cmd: Command) {
	if g.phase == .Title {
		g.phase = .Play
		sound(g, .Start)
		return
	}
	if cmd != .New {g.new_armed = false}
	switch cmd {
	case .Forward:
		drive(g, false)
	case .Backward:
		drive(g, true)
	case .Hull_Left:
		turn_hull(g, false)
	case .Hull_Right:
		turn_hull(g, true)
	case .Turret_Left:
		aim(g, (g.tank.turret + 3) % 4)
	case .Turret_Right:
		aim(g, (g.tank.turret + 1) % 4)
	case .Aim_North:
		aim(g, 0)
	case .Aim_East:
		aim(g, 1)
	case .Aim_South:
		aim(g, 2)
	case .Aim_West:
		aim(g, 3)
	case .End_Turn:
		end_turn(g)
	case .Fire:
		fire(g)
	case .Start:
	case .New:
		if g.new_armed || !moved(g) {
			reset(g)
			g.phase = .Title
			sound(g, .Step)
		} else {
			g.new_armed = true
			sound(g, .Bump)
			say(g, "Press N again to start over.")
		}
	}
}

// Takes the cost of an action; the turn ends by itself when the MP are gone.
spend :: proc(g: ^Game) {
	g.mp -= MP_COST
	if g.mp <= 0 {end_turn(g)}
}

// The next turn, with full MP. Ending early throws away what was left.
end_turn :: proc(g: ^Game) {
	g.turn += 1
	g.mp = MP_PER_TURN
	sound(g, .Turn_Over)
}

// One cell forward (the way the hull faces) or back, for 1 MP. The hull and turret keep their ways. The
// map's edge stops the tank, and a stop costs nothing.
drive :: proc(g: ^Game, backward: bool) {
	d := (g.tank.hull + 2) % 4 if backward else g.tank.hull
	x, z := g.tank.x + DX[d], g.tank.z + DZ[d]
	if !on_board(x, z) {
		sound(g, .Bump)
		say(g, "The edge of the map.")
		return
	}
	#partial switch at(g, x, z) {
	case .Tree:
		sound(g, .Bump)
		say(g, "A tree is in the way. F shoots it down.")
		return
	case .Water:
		sound(g, .Bump)
		say(g, "The river. Cross at a bridge.")
		return
	}
	g.tank.x, g.tank.z = x, z
	sound(g, .Drive)
	spend(g)
}

// A quarter turn of the hull in place, for 1 MP. The turret keeps pointing where it was.
turn_hull :: proc(g: ^Game, clockwise: bool) {
	g.tank.hull = (g.tank.hull + (1 if clockwise else 3)) % 4
	sound(g, .Hull)
	spend(g)
}

// Points the turret at d, any way at all, for 1 MP; already pointing there costs nothing.
aim :: proc(g: ^Game, d: int) {
	if d == g.tank.turret {
		sound(g, .Bump)
		say(g, "The turret already points that way.")
		return
	}
	g.tank.turret = d
	sound(g, .Turret)
	spend(g)
}

// One shell the way the turret points, for 1 MP. It flies up to SHOT_RANGE cells, over grass, water and
// bridges, and knocks down the first tree it meets; the map's edge stops it.
fire :: proc(g: ^Game) {
	d := g.tank.turret
	n := 0
	g.felled = -1
	x, z := g.tank.x, g.tank.z
	for n < SHOT_RANGE {
		x, z = x + DX[d], z + DZ[d]
		if !on_board(x, z) {break}
		n += 1
		if at(g, x, z) == .Tree {
			set(g, x, z, .Grass)
			g.felled = z * GRID_W + x
			break
		}
	}
	g.shot_from = {f32(g.tank.x), f32(g.tank.z)}
	g.shot_dir = d
	g.shot_len = f32(n) if n > 0 else 0.4
	g.shot_t = 0
	g.shot_live = true
	sound(g, .Fire)
	spend(g)
}

// The way from the tank to cell (x, z), along the longer axis; -1 for the tank's own cell.
toward :: proc(g: ^Game, x, z: int) -> int {
	dx, dz := x - g.tank.x, z - g.tank.z
	if dx == 0 && dz == 0 {return -1}
	if abs(dx) >= abs(dz) {return 1 if dx > 0 else 3}
	return 2 if dz > 0 else 0
}

// A click on cell (x, z). To drive: a cell ahead drives forward, one behind backs up, one to a side turns
// the hull toward it. To aim (the right button): the turret points at it.
click :: proc(g: ^Game, x, z: int, to_aim: bool) {
	if g.phase != .Play {
		press(g, .Start)
		return
	}
	d := toward(g, x, z)
	if d < 0 {return}
	g.new_armed = false
	if to_aim {
		aim(g, d)
		return
	}
	switch (d - g.tank.hull + 4) % 4 {
	case 0:
		drive(g, false)
	case 2:
		drive(g, true)
	case 1:
		turn_hull(g, true)
	case 3:
		turn_hull(g, false)
	}
}

// Moves value toward target by at most step; angles in degrees go the short way round.
approach :: proc(value, target, step: f32) -> f32 {
	if value < target {return min(target, value + step)}
	return max(target, value - step)
}

approach_angle :: proc(value, target, step: f32) -> f32 {
	diff := target - value
	for diff > 180 {diff -= 360}
	for diff <= -180 {diff += 360}
	if abs(diff) <= step {return target}
	v := value + (step if diff > 0 else -step)
	for v < 0 {v += 360}
	for v >= 360 {v -= 360}
	return v
}

update :: proc(g: ^Game, dt: f32) {
	g.note_t = max(0, g.note_t - dt)
	g.px = approach(g.px, f32(g.tank.x), DRIVE_SPEED * dt)
	g.pz = approach(g.pz, f32(g.tank.z), DRIVE_SPEED * dt)
	g.hull_deg = approach_angle(g.hull_deg, f32(g.tank.hull) * 90, TURN_SPEED * dt)
	g.turret_deg = approach_angle(g.turret_deg, f32(g.tank.turret) * 90, TURN_SPEED * dt)
	g.burst_t = max(0, g.burst_t - dt)
	if g.shot_live {
		g.shot_t += SHELL_SPEED * dt
		if g.shot_t >= g.shot_len {
			g.shot_live = false
			g.burst_t = 0.35
			if g.felled >= 0 {sound(g, .Timber)}
		}
	}
}

// The bottom line.
status :: proc(g: ^Game) -> string {
	if g.note_t > 0 {return g.note}
	if g.new_armed {return "Press N again to start over."}
	return "Every action costs 1 MP. F fires."
}
