// Enemy tanks, shells, and the enemies' turn. All the agent's choices (December 12, 2026), to confirm
// with the user: see DESIGN.md.
package game

MAX_ENEMIES :: 8
ENEMY_COUNT :: 6
ENEMY_MIN_DIST :: 12 // cells (by road distance, |dx| + |dz|) from the tank's start
WAKE_RANGE :: 12 // an enemy this near the tank (|dx| + |dz|) comes for it
MAX_SHOTS :: 16

Enemy :: struct {
	tank:       Tank,
	alive:      bool,
	fuel:       int, // as the player's (the user, December 12, 2026: enemies have limits too)
	ammo:       int,
	// The picture, as for the player's tank.
	px, pz:     f32,
	hull_deg:   f32,
	turret_deg: f32,
}

// A shell in the picture: from the gun's cell, the way it flew, how far, and t its progress in cells (it
// starts below 0 to wait its turn). What it did is already done in the rules; the tree it felled and the
// tank it destroyed are drawn until it gets there. burst_t is the flash after.
Shot :: struct {
	from:    [2]f32,
	dir:     int,
	len:     f32,
	t:       f32,
	live:    bool,
	felled:  int, // a cell, -1 none
	kill:    int, // an enemy, -1 none
	hit_you: bool,
	burst_t: f32,
}

// The live enemy on cell (x, z), or -1.
enemy_at :: proc(g: ^Game, x, z: int) -> int {
	for i in 0 ..< g.n_enemies {
		e := &g.enemies[i]
		if e.alive && e.tank.x == x && e.tank.z == z {return i}
	}
	return -1
}

enemies_left :: proc(g: ^Game) -> int {
	n := 0
	for i in 0 ..< g.n_enemies {if g.enemies[i].alive {n += 1}}
	return n
}

// Open for a tank: on the map, grass, road or bridge, and no tank there.
open_cell :: proc(g: ^Game, x, z: int) -> bool {
	if !on_board(x, z) || !passable(at(g, x, z)) {return false}
	if g.tank.x == x && g.tank.z == z {return false}
	return enemy_at(g, x, z) < 0
}

// ENEMY_COUNT enemy tanks on grass or road, far from the tank's start and apart from each other, each
// facing a random way.
place_enemies :: proc(g: ^Game) {
	g.n_enemies = 0
	for tries := 0; tries < 4000 && g.n_enemies < ENEMY_COUNT; tries += 1 {
		x, z := below(g, GRID_W), below(g, GRID_H)
		t := at(g, x, z)
		if (t != .Grass && t != .Road) || !open_cell(g, x, z) {continue}
		if abs(x - g.tank.x) + abs(z - g.tank.z) < ENEMY_MIN_DIST {continue}
		near := false
		for i in 0 ..< g.n_enemies {
			if abs(g.enemies[i].tank.x - x) + abs(g.enemies[i].tank.z - z) < 5 {near = true}
		}
		if near {continue}
		d := below(g, 4)
		e := &g.enemies[g.n_enemies]
		e^ = {tank = {x = x, z = z, hull = d, turret = d}, alive = true, fuel = FUEL_MAX, ammo = AMMO_MAX}
		snap_enemy(e)
		g.n_enemies += 1
	}
}

// Fuel cans and ammo crates on open grass or road, not right by the tank's start.
place_items :: proc(g: ^Game) {
	for i in 0 ..< MAP_CELLS {g.items[i] = .None}
	put :: proc(g: ^Game, item: Item, count: int) {
		placed := 0
		for tries := 0; tries < 4000 && placed < count; tries += 1 {
			x, z := below(g, GRID_W), below(g, GRID_H)
			t := at(g, x, z)
			if (t != .Grass && t != .Road) || !open_cell(g, x, z) || g.items[z * GRID_W + x] != .None {continue}
			if abs(x - g.tank.x) + abs(z - g.tank.z) < 3 {continue}
			g.items[z * GRID_W + x] = item
			placed += 1
		}
	}
	put(g, .Fuel, FUEL_PICKUPS)
	put(g, .Ammo, AMMO_PICKUPS)
}

snap_enemy :: proc(e: ^Enemy) {
	e.px, e.pz = f32(e.tank.x), f32(e.tank.z)
	e.hull_deg = f32(e.tank.hull) * 90
	e.turret_deg = f32(e.tank.turret) * 90
}

// A shell from (x, z) the way d, fired by shooter (-1 the player, else an enemy). It flies up to
// SHOT_RANGE cells over grass, water, bridges and roads, and stops at the first tree (which comes down) or
// tank (an enemy is destroyed; the player loses a point of armour), or the map's edge. delay holds the
// picture back, in seconds, so the enemies' shots come one after another.
shoot :: proc(g: ^Game, x0, z0, d, shooter: int, delay: f32) {
	shot := Shot{from = {f32(x0), f32(z0)}, dir = d, felled = -1, kill = -1, live = true, t = -delay * SHELL_SPEED}
	x, z := x0, z0
	n := 0
	for n < SHOT_RANGE {
		x, z = x + DX[d], z + DZ[d]
		if !on_board(x, z) {break}
		n += 1
		if at(g, x, z) == .Tree {
			set(g, x, z, .Grass)
			shot.felled = z * GRID_W + x
			break
		}
		if shooter >= 0 && g.tank.x == x && g.tank.z == z {
			shot.hit_you = true
			g.armor -= 1
			if g.armor <= 0 {
				g.armor = 0
				g.phase = .Lost
			}
			break
		}
		if j := enemy_at(g, x, z); j >= 0 && j != shooter {
			g.enemies[j].alive = false
			shot.kill = j
			if shooter < 0 {g.kills += 1}
			if enemies_left(g) == 0 {
				g.phase = .Won
				sound(g, .Won)
			}
			break
		}
	}
	shot.len = f32(n) if n > 0 else 0.4
	if delay <= 0 {sound(g, .Fire)} // a held-back shell sounds when it leaves the gun
	for &s in g.shots {
		if !s.live && s.burst_t <= 0 {
			s = shot
			return
		}
	}
	g.shots[0] = shot // all busy: the oldest picture gives way
}

// The way from a to b when they share a row or column, else -1.
line_way :: proc(ax, az, bx, bz: int) -> int {
	if ax == bx && az != bz {return 2 if bz > az else 0}
	if az == bz && ax != bx {return 1 if bx > ax else 3}
	return -1
}

// Is another enemy between enemy i and the player along the line? (Trees do not count: a shell would
// knock the first one down, so an enemy fires anyway and clears its way.)
friend_in_way :: proc(g: ^Game, i, d: int) -> bool {
	e := &g.enemies[i]
	x, z := e.tank.x + DX[d], e.tank.z + DZ[d]
	for on_board(x, z) && !(x == g.tank.x && z == g.tank.z) {
		if enemy_at(g, x, z) >= 0 {return true}
		x, z = x + DX[d], z + DZ[d]
	}
	return false
}

// How good a spot is for an enemy, lower better: first in line with the player (same row or column),
// then near enough to fire.
spot_score :: proc(g: ^Game, x, z: int) -> int {
	dx, dz := abs(g.tank.x - x), abs(g.tank.z - z)
	lined := min(dx, dz)
	along := max(dx, dz)
	reach := max(0, along - SHOT_RANGE + 2) // a little inside the range
	return lined * 100 + reach * 10 + along
}

SEEK_RANGE :: 16 // cells of driving: how far an enemy short of supplies will go for a pick-up
ENEMY_LOW_FUEL :: 8
ENEMY_LOW_AMMO :: 2

// What an enemy is short of, if anything: fuel first (without it, it cannot reach anything), then shells.
enemy_need :: proc(e: ^Enemy) -> Item {
	if e.fuel <= ENEMY_LOW_FUEL {return .Fuel}
	if e.ammo <= ENEMY_LOW_AMMO {return .Ammo}
	return .None
}

// The first step (a way, 0 to 3) on the shortest drive from enemy e to the nearest pick-up of kind want,
// at most SEEK_RANGE cells away; -1 when there is none.
step_to_item :: proc(g: ^Game, e: ^Enemy, want: Item) -> int {
	first: [MAP_CELLS]i8 // the first step taken to reach each cell, -1 not reached
	dist: [MAP_CELLS]i16
	queue: [MAP_CELLS]i32
	for k in 0 ..< MAP_CELLS {first[k] = -1}
	start := e.tank.z * GRID_W + e.tank.x
	dist[start] = 0
	first[start] = 4 // the start itself
	queue[0] = i32(start)
	head, tail := 0, 1
	for head < tail {
		i := int(queue[head])
		head += 1
		if i != start && g.items[i] == want {return int(first[i])}
		if int(dist[i]) >= SEEK_RANGE {continue}
		for d in 0 ..< 4 {
			x, z := i % GRID_W + DX[d], i / GRID_W + DZ[d]
			j := z * GRID_W + x
			if !open_cell(g, x, z) || first[j] >= 0 {continue}
			first[j] = i8(d) if i == start else first[i]
			dist[j] = dist[i] + 1
			queue[tail] = i32(j)
			tail += 1
		}
	}
	return -1
}

// The best open neighbour for closing on the player (lining up first), if it beats staying put; -1 none.
step_to_player :: proc(g: ^Game, e: ^Enemy) -> int {
	best, best_score := -1, spot_score(g, e.tank.x, e.tank.z) * 2
	for d in 0 ..< 4 {
		x, z := e.tank.x + DX[d], e.tank.z + DZ[d]
		if !open_cell(g, x, z) {continue}
		score := spot_score(g, x, z) * 2
		if d != e.tank.hull && d != (e.tank.hull + 2) % 4 {score += 1} // a turn first: a little worse
		if score < best_score {best, best_score = d, score}
	}
	return best
}

// Drives enemy e a cell the way d (forward or back) or, when d is to a side, turns its hull (and turret) a
// quarter toward it, paying MP and fuel; false when its MP do not stretch to it.
enemy_move :: proc(g: ^Game, e: ^Enemy, d: int, mp: ^int) -> bool {
	if d == e.tank.hull || d == (e.tank.hull + 2) % 4 {
		x, z := e.tank.x + DX[d], e.tank.z + DZ[d]
		cost := ROAD_COST if road_like(at(g, e.tank.x, e.tank.z)) && road_like(at(g, x, z)) else COST
		if mp^ < cost {return false}
		mp^ -= cost
		e.fuel -= 1
		e.tank.x, e.tank.z = x, z
		enemy_collect(g, e)
		return true
	}
	if mp^ < COST {return false}
	mp^ -= COST
	e.fuel -= 1
	turn := (d - e.tank.hull + 4) % 4
	e.tank.hull = (e.tank.hull + turn) % 4
	e.tank.turret = (e.tank.turret + turn) % 4
	return true
}

// An enemy picks up what lies where it stops, on the player's rule: unless already full of it.
enemy_collect :: proc(g: ^Game, e: ^Enemy) {
	i := e.tank.z * GRID_W + e.tank.x
	switch g.items[i] {
	case .None:
	case .Fuel:
		if e.fuel < FUEL_MAX {
			e.fuel = min(FUEL_MAX, e.fuel + FUEL_PICKUP)
			g.items[i] = .None
		}
	case .Ammo:
		if e.ammo < AMMO_MAX {
			e.ammo = min(AMMO_MAX, e.ammo + AMMO_PICKUP)
			g.items[i] = .None
		}
	}
}

// The enemies' turn: each enemy spends its MP as the player's are spent (1 a hull quarter turn, which
// turns its turret too; 1 a cell, half along a road; 1 to point the turret; 1 a shot), burning fuel and
// shells as the player does. Awake (within WAKE_RANGE) and in line with the player within range, it points
// its gun and fires, once a turn at most (the agent's rule, so a lined-up enemy is not three hits a turn).
// Otherwise, short of fuel or shells (the user, December 12, 2026: enemies collect pick-ups too), it drives
// for the nearest pick-up it needs, awake or not; else, awake, it moves to line up with the player and
// come within range. Out of fuel it sits, and can still aim and fire; out of shells and with no crate in
// reach, it still closes in.
enemies_act :: proc(g: ^Game) {
	shots := 0
	for i in 0 ..< g.n_enemies {
		e := &g.enemies[i]
		if !e.alive {continue}
		mp := MP_PER_TURN * HALVES
		fired := false
		for _ in 0 ..< 12 {
			if g.phase != .Play || mp <= 0 {break}
			dx, dz := g.tank.x - e.tank.x, g.tank.z - e.tank.z
			awake := abs(dx) + abs(dz) <= WAKE_RANGE
			if d := line_way(e.tank.x, e.tank.z, g.tank.x, g.tank.z); awake && d >= 0 && e.ammo > 0 && abs(dx) + abs(dz) <= SHOT_RANGE && !friend_in_way(g, i, d) {
				if mp < COST || fired {break}
				mp -= COST
				if e.tank.turret != d {
					e.tank.turret = d
				} else {
					e.ammo -= 1
					shoot(g, e.tank.x, e.tank.z, d, i, 0.25 + f32(shots) * 0.35)
					shots += 1
					fired = true
				}
				continue
			}
			if e.fuel <= 0 {break}
			way := -1
			if want := enemy_need(e); want != .None {way = step_to_item(g, e, want)}
			if way < 0 && awake {way = step_to_player(g, e)}
			if way < 0 || !enemy_move(g, e, way, &mp) {break}
		}
	}
	if g.phase == .Lost {sound(g, .Lost)}
}

update_enemies :: proc(g: ^Game, dt: f32) {
	for i in 0 ..< g.n_enemies {
		e := &g.enemies[i]
		e.px = approach(e.px, f32(e.tank.x), DRIVE_SPEED * dt)
		e.pz = approach(e.pz, f32(e.tank.z), DRIVE_SPEED * dt)
		e.hull_deg = approach_angle(e.hull_deg, f32(e.tank.hull) * 90, TURN_SPEED * dt)
		e.turret_deg = approach_angle(e.turret_deg, f32(e.tank.turret) * 90, TURN_SPEED * dt)
	}
}

update_shots :: proc(g: ^Game, dt: f32) {
	for &s in g.shots {
		s.burst_t = max(0, s.burst_t - dt)
		if !s.live {continue}
		was := s.t
		s.t += SHELL_SPEED * dt
		if was < 0 && s.t >= 0 {sound(g, .Fire)}
		if s.t >= s.len {
			s.live = false
			s.burst_t = 0.35
			if s.felled >= 0 {sound(g, .Timber)}
			if s.kill >= 0 {sound(g, .Boom)}
			if s.hit_you {sound(g, .Hit)}
		}
	}
}

// Is a shell in flight that will knock down this tree, or destroy this enemy? (Drawn until it arrives.)
falling_tree :: proc(g: ^Game, cell: int) -> bool {
	for s in g.shots {if s.live && s.felled == cell {return true}}
	return false
}

dying_enemy :: proc(g: ^Game, i: int) -> bool {
	for s in g.shots {if s.live && s.kill == i {return true}}
	return false
}
