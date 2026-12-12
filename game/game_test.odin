#+build !js
package game

import "core:testing"

// A game on open grass, the tank in the middle: the tests of driving and aiming.
playing :: proc() -> Game {
	g := new_game(1)
	for i in 0 ..< MAP_CELLS {
		g.cells[i] = .Grass
		g.items[i] = .None
	}
	g.n_enemies = 0
	g.tank = {x = MID_X, z = MID_Z}
	snap(&g)
	press(&g, .Start)
	_ = take_sounds(&g)
	return g
}

MID_X :: GRID_W / 2
MID_Z :: GRID_H / 2

@(test)
starts_in_the_middle_facing_north :: proc(t: ^testing.T) {
	g := new_game(7)
	testing.expect_value(t, g.phase, Phase.Title)
	testing.expect(t, passable(at(&g, g.tank.x, g.tank.z)), "the tank starts on land")
	testing.expect_value(t, g.tank.hull, 0)
	z := g.tank.z
	press(&g, .Forward) // any key on the title starts, without moving
	testing.expect_value(t, g.phase, Phase.Play)
	testing.expect_value(t, g.tank.z, z)
	testing.expect_value(t, g.turn, 1)
	testing.expect_value(t, mp_left(&g), f32(MP_PER_TURN))
}

@(test)
forward_and_back_keep_the_hull :: proc(t: ^testing.T) {
	g := playing()
	press(&g, .Forward)
	testing.expect_value(t, g.tank, Tank{x = MID_X, z = MID_Z - 1})
	press(&g, .Backward)
	press(&g, .Backward)
	testing.expect_value(t, g.tank, Tank{x = MID_X, z = MID_Z + 1}) // still facing north
}

@(test)
hull_turns_in_place_and_takes_the_turret :: proc(t: ^testing.T) {
	g := playing()
	press(&g, .Hull_Right) // the turret turns with the hull, for the one MP
	testing.expect_value(t, g.tank, Tank{x = MID_X, z = MID_Z, hull = 1, turret = 1})
	testing.expect_value(t, mp_left(&g), f32(MP_PER_TURN - 1))
	press(&g, .Forward) // forward is now east; driving leaves the turret be
	testing.expect_value(t, g.tank, Tank{x = MID_X + 1, z = MID_Z, hull = 1, turret = 1})
	press(&g, .Aim_South) // the turret off to the hull's right
	press(&g, .Hull_Left)
	press(&g, .Hull_Left)
	testing.expect_value(t, g.tank.hull, 3)
	testing.expect_value(t, g.tank.turret, 0) // still off to the hull's right
}

@(test)
every_action_costs_one_mp :: proc(t: ^testing.T) {
	cmds := [?]Command{.Forward, .Backward, .Hull_Left, .Hull_Right, .Turret_Left, .Turret_Right, .Aim_South, .Fire}
	for cmd in cmds {
		g := playing()
		press(&g, cmd)
		testing.expect_value(t, mp_left(&g), f32(MP_PER_TURN - 1))
	}
}

@(test)
turret_points_any_way_for_one_mp :: proc(t: ^testing.T) {
	g := playing()
	press(&g, .Aim_South) // a half turn, one MP
	testing.expect_value(t, g.tank.turret, 2)
	testing.expect_value(t, mp_left(&g), f32(MP_PER_TURN - 1))
	press(&g, .Aim_South) // already there: free
	testing.expect_value(t, mp_left(&g), f32(MP_PER_TURN - 1))
	press(&g, .Turret_Left)
	testing.expect_value(t, g.tank.turret, 1)
	testing.expect_value(t, g.tank.hull, 0)
}

@(test)
turn_ends_when_mp_run_out_or_on_request :: proc(t: ^testing.T) {
	g := playing()
	for _ in 0 ..< MP_PER_TURN {press(&g, .Hull_Right)}
	testing.expect_value(t, g.turn, 2)
	testing.expect_value(t, mp_left(&g), f32(MP_PER_TURN))
	press(&g, .Forward)
	press(&g, .End_Turn) // the MP left are lost
	testing.expect_value(t, g.turn, 3)
	testing.expect_value(t, mp_left(&g), f32(MP_PER_TURN))
}

@(test)
edge_stops_the_tank_for_free :: proc(t: ^testing.T) {
	g := playing()
	for _ in 0 ..< GRID_H {press(&g, .Forward)}
	testing.expect_value(t, g.tank.z, 0)
	spent := MID_Z // cells driven
	testing.expect_value(t, f32((g.turn - 1) * MP_PER_TURN + MP_PER_TURN) - mp_left(&g), f32(spent))
}

@(test)
clicks_drive_turn_and_aim :: proc(t: ^testing.T) {
	g := playing()
	click(&g, MID_X, 0, false) // ahead: forward
	testing.expect_value(t, g.tank, Tank{x = MID_X, z = MID_Z - 1})
	click(&g, MID_X, GRID_H - 1, false) // behind: back up
	testing.expect_value(t, g.tank, Tank{x = MID_X, z = MID_Z})
	click(&g, 0, MID_Z, false) // to the left: the hull turns west, the turret with it, no move
	testing.expect_value(t, g.tank, Tank{x = MID_X, z = MID_Z, hull = 3, turret = 3})
	click(&g, MID_X, GRID_H - 1, true) // aim south: one MP however far round
	testing.expect_value(t, g.tank.turret, 2)
	testing.expect_value(t, g.turn, 2)
	testing.expect_value(t, mp_left(&g), f32(MP_PER_TURN - 1))
	click(&g, MID_X, MID_Z, false) // its own cell: nothing
	testing.expect_value(t, mp_left(&g), f32(MP_PER_TURN - 1))
}

@(test)
new_needs_two_presses_once_moved :: proc(t: ^testing.T) {
	g := playing()
	press(&g, .Forward)
	press(&g, .New)
	testing.expect_value(t, g.phase, Phase.Play)
	press(&g, .New) // a new map
	testing.expect_value(t, g.phase, Phase.Title)
	testing.expect_value(t, g.turn, 1)
	testing.expect_value(t, mp_left(&g), f32(MP_PER_TURN))
	testing.expect(t, passable(at(&g, g.tank.x, g.tank.z)), "the tank starts on land")
}

@(test)
picture_catches_up_the_short_way :: proc(t: ^testing.T) {
	g := playing()
	press(&g, .Turret_Left) // north to west: the picture turns back through 315, not forward through 90
	update(&g, 0.05)
	testing.expect(t, g.turret_deg > 300 && g.turret_deg < 360, "turret turns anticlockwise")
	press(&g, .Hull_Right) // the turret, west, turns with it to north
	press(&g, .Forward)
	for _ in 0 ..< 60 {update(&g, 1.0 / 60)}
	testing.expect_value(t, g.px, f32(g.tank.x))
	testing.expect_value(t, g.hull_deg, f32(90))
	testing.expect_value(t, g.turret_deg, f32(0))
}

@(test)
maps_have_rivers_bridges_and_trees :: proc(t: ^testing.T) {
	for seed in u64(1) ..= 100 {
		g := new_game(seed)
		count: [Terrain]int
		for c in g.cells {count[c] += 1}
		testing.expect(t, count[.Water] >= GRID_W + GRID_H - 4, "two rivers")
		testing.expect(t, count[.Bridge] >= 4, "bridges")
		testing.expect(t, count[.Tree] > MAP_CELLS / 20, "trees")
		// Around the tank's start there are no trees.
		for dz in -1 ..= 1 do for dx in -1 ..= 1 {
			x, z := g.tank.x + dx, g.tank.z + dz
			if on_board(x, z) {testing.expect(t, at(&g, x, z) != .Tree, "a clearing at the start")}
		}
		// With every tree shot down, the tank can reach all the land: the bridges join the banks.
		seen: [MAP_CELLS]bool
		stack: [MAP_CELLS]int
		top := 1
		stack[0] = g.tank.z * GRID_W + g.tank.x
		seen[stack[0]] = true
		reached := 1
		for top > 0 {
			top -= 1
			i := stack[top]
			for d in 0 ..< 4 {
				x, z := i % GRID_W + DX[d], i / GRID_W + DZ[d]
				j := z * GRID_W + x
				if !on_board(x, z) || seen[j] || g.cells[j] == .Water {continue}
				seen[j] = true
				reached += 1
				stack[top] = j
				top += 1
			}
		}
		testing.expectf(t, reached == MAP_CELLS - count[.Water], "seed %d: all land reachable (%d of %d)", seed, reached, MAP_CELLS - count[.Water])
	}
}

@(test)
trees_and_water_stop_the_tank_for_free :: proc(t: ^testing.T) {
	g := playing()
	set(&g, MID_X, MID_Z - 1, .Tree)
	press(&g, .Forward)
	testing.expect_value(t, g.tank.z, MID_Z)
	set(&g, MID_X, MID_Z - 1, .Water)
	press(&g, .Forward)
	testing.expect_value(t, g.tank.z, MID_Z)
	testing.expect_value(t, mp_left(&g), f32(MP_PER_TURN))
	set(&g, MID_X, MID_Z - 1, .Bridge)
	press(&g, .Forward)
	testing.expect_value(t, g.tank.z, MID_Z - 1)
}

@(test)
a_shell_fells_the_first_tree_over_water :: proc(t: ^testing.T) {
	g := playing()
	set(&g, MID_X + 1, MID_Z, .Water)
	set(&g, MID_X + 3, MID_Z, .Tree)
	set(&g, MID_X + 4, MID_Z, .Tree)
	press(&g, .Fire) // north: open grass, nothing to hit
	testing.expect_value(t, g.shots[0].felled, -1)
	testing.expect_value(t, mp_left(&g), f32(MP_PER_TURN - 1))
	press(&g, .Aim_East)
	press(&g, .Fire)
	testing.expect_value(t, at(&g, MID_X + 3, MID_Z), Terrain.Grass)
	testing.expect_value(t, at(&g, MID_X + 4, MID_Z), Terrain.Tree) // only the first
	testing.expect_value(t, at(&g, MID_X + 1, MID_Z), Terrain.Water)
	testing.expect_value(t, g.turn, 2)
	press(&g, .Fire)
	testing.expect_value(t, at(&g, MID_X + 4, MID_Z), Terrain.Grass)
	// The picture: the shell flies, then the tree comes down.
	testing.expect(t, falling_tree(&g, MID_Z * GRID_W + MID_X + 4), "a shell in flight")
	for _ in 0 ..< 30 {update(&g, 1.0 / 60)}
	testing.expect(t, !falling_tree(&g, MID_Z * GRID_W + MID_X + 4), "the shell has landed")
}

@(test)
shells_have_a_range :: proc(t: ^testing.T) {
	g := playing()
	g.tank = {x = 0, z = MID_Z, turret = 1}
	set(&g, SHOT_RANGE + 1, MID_Z, .Tree)
	press(&g, .Fire)
	testing.expect_value(t, at(&g, SHOT_RANGE + 1, MID_Z), Terrain.Tree)
	set(&g, SHOT_RANGE, MID_Z, .Tree)
	press(&g, .Fire)
	testing.expect_value(t, at(&g, SHOT_RANGE, MID_Z), Terrain.Grass)
}

@(test)
roads_reach_every_bridge_and_no_tree_stands_by_one :: proc(t: ^testing.T) {
	for seed in u64(1) ..= 100 {
		g := new_game(seed)
		roads := 0
		for i in 0 ..< MAP_CELLS {
			if g.cells[i] == .Road {roads += 1}
			if g.cells[i] != .Bridge {continue}
			for dz in -1 ..= 1 do for dx in -1 ..= 1 {
				x, z := i % GRID_W + dx, i / GRID_W + dz
				if on_board(x, z) {testing.expectf(t, at(&g, x, z) != .Tree, "seed %d: a tree by a bridge", seed)}
			}
			// Each end of a bridge on land is road.
			for d in 0 ..< 4 {
				j := road_step(&g, i, d)
				if j >= 0 && land(g.cells[j]) {testing.expectf(t, g.cells[j] == .Road, "seed %d: a bridge end without road", seed)}
			}
		}
		testing.expectf(t, roads > GRID_W, "seed %d: roads (%d)", seed, roads)
		// The roads and bridges form one network.
		seen: [MAP_CELLS]bool
		stack: [MAP_CELLS]int
		pieces := 0
		for start in 0 ..< MAP_CELLS {
			if seen[start] || (g.cells[start] != .Road && g.cells[start] != .Bridge) {continue}
			pieces += 1
			seen[start] = true
			stack[0] = start
			top := 1
			for top > 0 {
				top -= 1
				i := stack[top]
				for d in 0 ..< 4 {
					j := road_step(&g, i, d)
					if j < 0 || seen[j] || (g.cells[j] != .Road && g.cells[j] != .Bridge) {continue}
					seen[j] = true
					stack[top] = j
					top += 1
				}
			}
		}
		testing.expectf(t, pieces == 1, "seed %d: the roads in %d pieces", seed, pieces)
	}
}

@(test)
road_driving_costs_half_an_mp :: proc(t: ^testing.T) {
	g := playing()
	for z in 0 ..< GRID_H {set(&g, MID_X, z, .Road)}
	set(&g, MID_X, MID_Z - 2, .Bridge)
	press(&g, .Forward) // road to road
	testing.expect_value(t, mp_left(&g), f32(MP_PER_TURN) - 0.5)
	press(&g, .Forward) // road onto a bridge
	press(&g, .Forward) // off it onto road
	testing.expect_value(t, mp_left(&g), f32(MP_PER_TURN) - 1.5)
	press(&g, .Hull_Right) // anything else, 1 MP: half left
	testing.expect_value(t, mp_left(&g), f32(0.5))
	press(&g, .Fire) // not enough
	testing.expect_value(t, mp_left(&g), f32(0.5))
	press(&g, .Hull_Left) // not enough either
	testing.expect_value(t, g.tank.hull, 1)
	g.tank.hull = 0
	press(&g, .Backward) // a road move fits, and ends the turn
	testing.expect_value(t, g.turn, 2)
	testing.expect_value(t, mp_left(&g), f32(MP_PER_TURN))
	// Off the road onto grass: a full MP.
	g.tank.hull = 1
	press(&g, .Forward)
	testing.expect_value(t, mp_left(&g), f32(MP_PER_TURN - 1))
	// Grass onto road: a full MP too.
	g.tank.hull = 3
	press(&g, .Forward)
	testing.expect_value(t, mp_left(&g), f32(MP_PER_TURN - 2))
}
