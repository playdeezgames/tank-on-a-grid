// Rules and state for Tank on a Grid: a tank on a map (GRID_W by GRID_H cells) of grass, trees and rivers,
// spending movement points (MP) each turn to drive, turn its hull (the turret turns with it), aim its turret and
// fire, which knocks trees down. No JS here; the browser layer in
// src/web draws it in wireframe 3D (Poips!' look) and routes input.
package game

GRID_W :: 32
GRID_H :: 32

// MP the tank has each turn. Every action costs 1 MP (the user, December 12, 2026): a quarter turn of the
// hull, a cell forward, a cell back, or pointing the turret any way at all.
// MP are counted in halves: a cell driven along a road (from road or bridge onto road or bridge) costs half
// an MP (the user, December 12, 2026: road driving cheaper than grass).
MP_PER_TURN :: 3
HALVES :: 2 // halves in an MP
COST :: HALVES // an action: 1 MP
ROAD_COST :: 1 // a cell along a road: half an MP

// Directions: 0 north (up the screen; the camera looks north), 1 east, 2 south, 3 west.
DX := [4]int{0, 1, 0, -1}
DZ := [4]int{-1, 0, 1, 0}
DIR_NAMES := [4]string{"north", "east", "south", "west"}

// What a cell of the map holds. Trees and water stop the tank; a shell knocks a tree down and flies over
// water. Bridges cross the rivers, and roads join the bridges.
Terrain :: enum u8 {
	Grass,
	Tree,
	Water,
	Bridge,
	Road,
}

MAP_CELLS :: GRID_W * GRID_H
SHOT_RANGE :: 5 // cells a shell flies before it lands; the camera shows this far every way
SHELL_SPEED :: 24.0 // cells a second, in the picture

Phase :: enum u8 {
	Title,
	Play,
	Won, // every enemy tank destroyed
	Lost, // the tank's armour gone
}

// A pick-up lying on a cell, collected by driving onto it.
Item :: enum u8 {
	None,
	Fuel,
	Ammo,
}

// Supplies (the agent's numbers, December 12, 2026): fuel for driving and turning the hull, shells for
// the gun, armour against enemy shells.
FUEL_MAX :: 30
FUEL_PICKUP :: 12
AMMO_MAX :: 10
AMMO_PICKUP :: 4
ARMOR_MAX :: 5
FUEL_PICKUPS :: 8 // on each map
AMMO_PICKUPS :: 8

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
	Hit, // the tank takes a shell
	Boom, // an enemy tank destroyed
	Pickup,
	Empty, // no fuel or no shells
	Won,
	Lost,
}

Tank :: struct {
	x, z:   int,
	hull:   int, // the way the hull faces; forward is this way
	turret: int, // the way the gun points, in the world: driving does not move it; turning the hull turns it along
}

NOTE_SECS :: 3.0
DRIVE_SPEED :: 6.0 // cells a second, in the picture
TURN_SPEED :: 720.0 // degrees a second, in the picture

Game :: struct {
	phase:      Phase,
	cells:      [MAP_CELLS]Terrain,
	bridge_ew:  [MAP_CELLS]bool, // a bridge's span: true east to west, false north to south
	rng:        u64,
	tank:       Tank,
	turn:       int, // the turn now, from 1
	mp:         int, // MP left this turn, in halves (see HALVES)
	new_armed:  bool,
	note:       string,
	note_t:     f32,
	// The picture catches up with the rules: where the tank is drawn and how its parts are turned.
	px, pz:     f32,
	hull_deg:   f32,
	turret_deg: f32,
	items:      [MAP_CELLS]Item,
	fuel:       int,
	ammo:       int,
	armor:      int,
	enemies:    [MAX_ENEMIES]Enemy,
	n_enemies:  int,
	kills:      int,
	shots:      [MAX_SHOTS]Shot, // shells in flight in the picture, and their bursts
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

// A fresh map, the tank on the land nearest its middle, hull and turret facing north, on turn 1 with full
// MP, fuel, shells and armour; enemy tanks and pick-ups about the map.
reset :: proc(g: ^Game) {
	make_map(g)
	g.tank = {x = GRID_W / 2, z = GRID_H / 2}
	place_tank(g)
	g.turn, g.mp = 1, MP_PER_TURN * HALVES
	g.fuel, g.ammo, g.armor, g.kills = FUEL_MAX, AMMO_MAX, ARMOR_MAX, 0
	for &s in g.shots {s = {}}
	place_enemies(g)
	place_items(g)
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
	for i in 0 ..< MAP_CELLS {
		g.cells[i] = .Grass
		g.bridge_ew[i] = false
	}
	river(g, true)
	river(g, false)
	lengthen_bridges(g)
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
	lay_roads(g)
	// No tree next to a bridge (the user, December 12, 2026), corners included.
	for i in 0 ..< MAP_CELLS {
		if g.cells[i] != .Bridge {continue}
		for dz in -1 ..= 1 do for dx in -1 ..= 1 {
			x, z := i % GRID_W + dx, i / GRID_W + dz
			if on_board(x, z) && at(g, x, z) == .Tree {set(g, x, z, .Grass)}
		}
	}
}

// --- Roads -----------------------------------------------------------------------------------

land :: proc(t: Terrain) -> bool {return t != .Water && t != .Bridge}

// The way a bridge spans: true east to west, false north to south.
spans_east_west :: proc(g: ^Game, i: int) -> bool {return g.bridge_ew[i]}

// Can a road go from cell i the way d? Not into water or off the map, and on or off a bridge only the way
// it spans.
road_step :: proc(g: ^Game, i, d: int) -> int {
	x, z := i % GRID_W + DX[d], i / GRID_W + DZ[d]
	if !on_board(x, z) {return -1}
	j := z * GRID_W + x
	if g.cells[j] == .Water {return -1}
	along_ew := d == 1 || d == 3
	if g.cells[i] == .Bridge && spans_east_west(g, i) != along_ew {return -1}
	if g.cells[j] == .Bridge && spans_east_west(g, j) != along_ew {return -1}
	return j
}

// Scratch for the road search (too big for the wasm stack).
@(private)
road_cost: [MAP_CELLS * 4]int
@(private)
road_prev: [MAP_CELLS * 4]int
@(private)
road_heap: [MAP_CELLS * 16][2]int // (cost, state)
@(private)
in_net: [MAP_CELLS]bool

// Roads: every bridge's ends get road, the ends are joined into one network by the cheapest paths (a
// step costs 2, a bend 3 more, cutting through a tree 1 more, so roads run straight and skirt woods), and
// an end the network leaves hanging runs on straight away from its bridge to the map's edge.
lay_roads :: proc(g: ^Game) {
	is_target: [MAP_CELLS]bool
	targets := 0
	for i in 0 ..< MAP_CELLS {
		in_net[i] = false
		if g.cells[i] != .Bridge {continue}
		for d in 0 ..< 4 {
			j := road_step(g, i, d)
			if j >= 0 && land(g.cells[j]) && !is_target[j] {
				is_target[j] = true
				targets += 1
			}
		}
	}
	if targets == 0 {return}
	// Start the network at the first end, with its bridge.
	for i in 0 ..< MAP_CELLS {
		if is_target[i] {
			add_to_net(g, i)
			break
		}
	}
	for {
		left := false
		for i in 0 ..< MAP_CELLS {if is_target[i] && !in_net[i] {left = true}}
		if !left {break}
		if !road_to_net(g, &is_target) {break}
	}
	// Ends left hanging run straight on to the map's edge.
	for i in 0 ..< MAP_CELLS {
		if !is_target[i] {continue}
		for d in 0 ..< 4 {
			b := road_step(g, i, d)
			if b < 0 || g.cells[b] != .Bridge {continue}
			away := (d + 2) % 4
			linked := false
			for e in 0 ..< 4 {
				if e == d {continue}
				j := road_step(g, i, e)
				if j >= 0 && (g.cells[j] == .Road || g.cells[j] == .Bridge) {linked = true}
			}
			if linked {continue}
			for j := road_step(g, i, away); j >= 0 && land(g.cells[j]); j = road_step(g, j, away) {
				g.cells[j] = .Road
			}
		}
	}
}

// Puts a road end in the network, and the bridge it leads onto, and the bridge's other ends.
add_to_net :: proc(g: ^Game, start: int) {
	stack: [MAP_CELLS]int
	stack[0] = start
	top := 1
	in_net[start] = true
	if land(g.cells[start]) {g.cells[start] = .Road}
	for top > 0 {
		top -= 1
		i := stack[top]
		for d in 0 ..< 4 {
			j := road_step(g, i, d)
			if j < 0 || in_net[j] {continue}
			// From a road end onto its bridge, along a bridge, and off a bridge onto its far end.
			if g.cells[i] != .Bridge && g.cells[j] != .Bridge {continue}
			in_net[j] = true
			if land(g.cells[j]) {g.cells[j] = .Road}
			stack[top] = j
			top += 1
		}
	}
}

// The cheapest road from the network to a bridge end not yet in it (Dijkstra over cell and heading).
road_to_net :: proc(g: ^Game, is_target: ^[MAP_CELLS]bool) -> bool {
	n := 0
	push :: proc(n: ^int, cost, st: int) {
		k := n^
		if k >= len(road_heap) {return}
		road_heap[k] = {cost, st}
		n^ += 1
		for k > 0 {
			p := (k - 1) / 2
			if road_heap[p][0] <= road_heap[k][0] {break}
			road_heap[p], road_heap[k] = road_heap[k], road_heap[p]
			k = p
		}
	}
	pop :: proc(n: ^int) -> [2]int {
		top := road_heap[0]
		n^ -= 1
		road_heap[0] = road_heap[n^]
		k := 0
		for {
			l, r, m := 2 * k + 1, 2 * k + 2, k
			if l < n^ && road_heap[l][0] < road_heap[m][0] {m = l}
			if r < n^ && road_heap[r][0] < road_heap[m][0] {m = r}
			if m == k {break}
			road_heap[m], road_heap[k] = road_heap[k], road_heap[m]
			k = m
		}
		return top
	}
	for st in 0 ..< MAP_CELLS * 4 {
		road_cost[st] = max(int)
		road_prev[st] = -1
	}
	for i in 0 ..< MAP_CELLS {
		if !in_net[i] {continue}
		for d in 0 ..< 4 {
			road_cost[i * 4 + d] = 0
			push(&n, 0, i * 4 + d)
		}
	}
	for n > 0 {
		top := pop(&n)
		cost, st := top[0], top[1]
		if cost > road_cost[st] {continue}
		i, heading := st / 4, st % 4
		if is_target[i] && !in_net[i] {
			// Lay the road back to the network, then take in this end's bridge.
			for s := st; s >= 0 && !in_net[s / 4]; s = road_prev[s] {
				if land(g.cells[s / 4]) {g.cells[s / 4] = .Road}
				in_net[s / 4] = true
			}
			in_net[i] = false
			add_to_net(g, i)
			return true
		}
		for d in 0 ..< 4 {
			j := road_step(g, i, d)
			if j < 0 {continue}
			// Not across a bridge that is not in the network yet: a road reaches a bridge at its end.
			if g.cells[j] == .Bridge && !in_net[j] {continue}
			c := cost + 2 + (3 if d != heading else 0) + (1 if g.cells[j] == .Tree else 0)
			ns := j * 4 + d
			if c < road_cost[ns] {
				road_cost[ns] = c
				road_prev[ns] = st
				push(&n, c, ns)
			}
		}
	}
	return false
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

// Where the second river runs by a bridge of the first, the bridge would end in water. It goes on over
// the water, the way it spans, if land is at most 3 cells on; if not (another bridge, the edge, a long
// stretch along the river) it is taken away, and join_land bridges whatever that cuts off.
lengthen_bridges :: proc(g: ^Game) {
	// Only the rivers' own bridges: cells added here are not looked at again.
	original: [MAP_CELLS]bool
	for i in 0 ..< MAP_CELLS {original[i] = g.cells[i] == .Bridge}
	for i in 0 ..< MAP_CELLS {
		if !original[i] {continue}
		ew := g.bridge_ew[i]
		dirs := [2]int{1, 3} if ew else [2]int{0, 2}
		reach: [2]int // water cells to cross each way, or -1 when land is not that near
		for d, n in dirs {
			x, z := i % GRID_W + DX[d], i / GRID_W + DZ[d]
			k := 0
			for on_board(x, z) && at(g, x, z) == .Water && k <= 3 {
				x, z = x + DX[d], z + DZ[d]
				k += 1
			}
			reach[n] = k if k <= 3 && on_board(x, z) && land(at(g, x, z)) else -1
		}
		if reach[0] < 0 || reach[1] < 0 {
			g.cells[i] = .Water
			continue
		}
		for d, n in dirs {
			x, z := i % GRID_W + DX[d], i / GRID_W + DZ[d]
			for _ in 0 ..< reach[n] {
				set(g, x, z, .Bridge)
				g.bridge_ew[z * GRID_W + x] = ew
				x, z = x + DX[d], z + DZ[d]
			}
		}
	}
}

// A river's bends can cut off a pocket of land. Each pocket gets a straight bridge (the shortest, at most
// 6 cells of water) to the biggest piece of land; a pocket with none is lost to the river.
join_land :: proc(g: ^Game) {
	label: [MAP_CELLS]int
	for _ in 0 ..< 64 {
		n, main := land_pieces(g, &label)
		if n <= 1 {return}
		piece := 1 if main == 0 else 0
		best, best_d, best_len := -1, 0, 7
		for i in 0 ..< MAP_CELLS {
			if label[i] != piece {continue}
			for d in 0 ..< 4 {
				x, z := i % GRID_W + DX[d], i / GRID_W + DZ[d]
				k := 0
				for on_board(x, z) && at(g, x, z) == .Water && k < best_len {
					x, z = x + DX[d], z + DZ[d]
					k += 1
				}
				if k > 0 && k < best_len && on_board(x, z) && label[z * GRID_W + x] == main && at(g, x, z) != .Bridge {
					best, best_d, best_len = i, d, k
				}
			}
		}
		if best < 0 {
			for i in 0 ..< MAP_CELLS {if label[i] == piece {g.cells[i] = .Water}}
			continue
		}
		x, z := best % GRID_W + DX[best_d], best / GRID_W + DZ[best_d]
		for _ in 0 ..< best_len {
			set(g, x, z, .Bridge)
			g.bridge_ew[z * GRID_W + x] = best_d == 1 || best_d == 3
			x, z = x + DX[best_d], z + DZ[best_d]
		}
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
			if bridge {
				set(g, x, z, .Bridge)
				g.bridge_ew[z * GRID_W + x] = down // over a river running north to south, a bridge spans east to west
			} else if at(g, x, z) != .Bridge {set(g, x, z, .Water)}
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

passable :: proc(t: Terrain) -> bool {return t == .Grass || t == .Bridge || t == .Road}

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
moved :: proc(g: ^Game) -> bool {return g.turn > 1 || g.mp < MP_PER_TURN * HALVES}

// The MP left this turn, as a number of MP (2.5 is two and a half).
mp_left :: proc(g: ^Game) -> f32 {return f32(g.mp) / HALVES}

road_like :: proc(t: Terrain) -> bool {return t == .Road || t == .Bridge}

press :: proc(g: ^Game, cmd: Command) {
	if g.phase == .Title {
		g.phase = .Play
		sound(g, .Start)
		return
	}
	if g.phase == .Won || g.phase == .Lost {
		// Space, Enter or N: a new map.
		if cmd == .End_Turn || cmd == .Start || cmd == .New {
			reset(g)
			g.phase = .Title
			sound(g, .Step)
		}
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

// Is there MP enough for cost (in halves)? With half an MP left, only a road move fits.
afford :: proc(g: ^Game, cost: int) -> bool {
	if g.mp >= cost {return true}
	sound(g, .Bump)
	say(g, "Half an MP left: a road move, or Space.")
	return false
}

// Takes the cost of an action (in halves); the turn ends by itself when the MP are gone.
spend :: proc(g: ^Game, cost := COST) {
	g.mp -= cost
	if g.mp <= 0 {end_turn(g)}
}

// The enemies' turn, then the next turn, with full MP. Ending early throws away what was left.
end_turn :: proc(g: ^Game) {
	enemies_act(g)
	if g.phase != .Play {return}
	g.turn += 1
	g.mp = MP_PER_TURN * HALVES
	sound(g, .Turn_Over)
}

// One cell forward (the way the hull faces) or back, for 1 MP, or half an MP along a road (from road or
// bridge to road or bridge). The hull and turret keep their ways. The map's edge stops the tank, and a
// stop costs nothing.
drive :: proc(g: ^Game, backward: bool) {
	if !has_fuel(g) {return}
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
	if enemy_at(g, x, z) >= 0 {
		sound(g, .Bump)
		say(g, "An enemy tank is in the way.")
		return
	}
	cost := ROAD_COST if road_like(at(g, g.tank.x, g.tank.z)) && road_like(at(g, x, z)) else COST
	if !afford(g, cost) {return}
	g.tank.x, g.tank.z = x, z
	g.fuel -= 1
	sound(g, .Drive)
	collect(g)
	spend(g, cost)
}

// A quarter turn of the hull in place, for 1 MP. The turret turns with it, the same quarter, at no extra
// cost (the user, December 12, 2026), so it keeps its aim relative to the hull.
turn_hull :: proc(g: ^Game, clockwise: bool) {
	if !has_fuel(g) || !afford(g, COST) {return}
	g.fuel -= 1
	turn := 1 if clockwise else 3
	g.tank.hull = (g.tank.hull + turn) % 4
	g.tank.turret = (g.tank.turret + turn) % 4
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
	if !afford(g, COST) {return}
	g.tank.turret = d
	sound(g, .Turret)
	spend(g)
}

// One shell the way the turret points, for 1 MP and a shell from the magazine (see shoot).
fire :: proc(g: ^Game) {
	if g.ammo <= 0 {
		sound(g, .Empty)
		say(g, "Out of shells. Find an ammo crate.")
		return
	}
	if !afford(g, COST) {return}
	g.ammo -= 1
	shoot(g, g.tank.x, g.tank.z, g.tank.turret, -1, 0)
	if g.phase == .Play {spend(g)}
}

// Is there fuel to drive or turn the hull? The turret and gun need none.
has_fuel :: proc(g: ^Game) -> bool {
	if g.fuel > 0 {return true}
	sound(g, .Empty)
	say(g, "Out of fuel. The gun still works.")
	return false
}

// Picks up what lies on the tank's cell, unless the tank is already full of it.
collect :: proc(g: ^Game) {
	i := g.tank.z * GRID_W + g.tank.x
	switch g.items[i] {
	case .None:
	case .Fuel:
		if g.fuel >= FUEL_MAX {
			say(g, "Fuel full: the can stays.")
			return
		}
		g.fuel = min(FUEL_MAX, g.fuel + FUEL_PICKUP)
		g.items[i] = .None
		sound(g, .Pickup)
		say(g, "Fuel!")
	case .Ammo:
		if g.ammo >= AMMO_MAX {
			say(g, "Shells full: the crate stays.")
			return
		}
		g.ammo = min(AMMO_MAX, g.ammo + AMMO_PICKUP)
		g.items[i] = .None
		sound(g, .Pickup)
		say(g, "Shells!")
	}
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
	update_enemies(g, dt)
	update_shots(g, dt)
}

// The bottom line.
status :: proc(g: ^Game) -> string {
	if g.note_t > 0 {return g.note}
	if g.new_armed {return "Press N again to start over."}
	if g.fuel == 0 {return "Out of fuel. The gun still works."}
	if g.ammo == 0 {return "Out of shells. Find an ammo crate."}
	if g.fuel <= 5 {return "Fuel low. Look for a cyan can."}
	return "Every action costs 1 MP; road driving 1/2."
}
