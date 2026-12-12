#+build !js
package game

import "core:testing"

// An enemy on open grass, alive, facing d.
add_enemy :: proc(g: ^Game, x, z, d: int) -> int {
	i := g.n_enemies
	g.enemies[i] = {tank = {x = x, z = z, hull = d, turret = d}, alive = true, fuel = FUEL_MAX, ammo = AMMO_MAX}
	snap_enemy(&g.enemies[i])
	g.n_enemies += 1
	return i
}

@(test)
maps_start_with_supplies_enemies_and_pickups :: proc(t: ^testing.T) {
	for seed in u64(1) ..= 30 {
		g := new_game(seed)
		testing.expect_value(t, g.fuel, FUEL_MAX)
		testing.expect_value(t, g.ammo, AMMO_MAX)
		testing.expect_value(t, g.armor, ARMOR_MAX)
		testing.expectf(t, g.n_enemies == ENEMY_COUNT, "seed %d: %d enemies", seed, g.n_enemies)
		for i in 0 ..< g.n_enemies {
			e := g.enemies[i].tank
			testing.expect(t, passable(at(&g, e.x, e.z)), "an enemy on open ground")
			testing.expect(t, abs(e.x - g.tank.x) + abs(e.z - g.tank.z) >= ENEMY_MIN_DIST, "enemies start far off")
		}
		count: [Item]int
		for i in 0 ..< MAP_CELLS {
			count[g.items[i]] += 1
			if g.items[i] != .None {testing.expect(t, passable(g.cells[i]), "pick-ups on open ground")}
		}
		testing.expect_value(t, count[.Fuel], FUEL_PICKUPS)
		testing.expect_value(t, count[.Ammo], AMMO_PICKUPS)
	}
}

@(test)
driving_and_hull_turns_burn_fuel :: proc(t: ^testing.T) {
	g := playing()
	press(&g, .Forward)
	press(&g, .Hull_Right)
	testing.expect_value(t, g.fuel, FUEL_MAX - 2)
	press(&g, .Aim_South) // the turret takes none
	testing.expect_value(t, g.fuel, FUEL_MAX - 2)
	g.fuel = 0
	x, z, hull := g.tank.x, g.tank.z, g.tank.hull
	press(&g, .Forward)
	press(&g, .Hull_Left)
	testing.expect_value(t, g.tank, Tank{x = x, z = z, hull = hull, turret = 2})
	press(&g, .Turret_Left) // the turret and gun still work
	press(&g, .Fire)
	testing.expect_value(t, g.ammo, AMMO_MAX - 1)
}

@(test)
shells_run_out :: proc(t: ^testing.T) {
	g := playing()
	g.ammo = 1
	press(&g, .Fire)
	testing.expect_value(t, g.ammo, 0)
	mp := g.mp
	press(&g, .Fire) // nothing, and no MP spent
	testing.expect_value(t, g.ammo, 0)
	testing.expect_value(t, g.mp, mp)
}

@(test)
pickups_refill_up_to_the_top :: proc(t: ^testing.T) {
	g := playing()
	g.items[(MID_Z - 1) * GRID_W + MID_X] = .Fuel
	g.items[(MID_Z - 2) * GRID_W + MID_X] = .Ammo
	g.items[(MID_Z - 3) * GRID_W + MID_X] = .Ammo
	press(&g, .Forward) // fuel nearly full: topped up, the can used
	testing.expect_value(t, g.fuel, FUEL_MAX)
	testing.expect_value(t, g.items[(MID_Z - 1) * GRID_W + MID_X], Item.None)
	g.ammo = 3
	press(&g, .Forward)
	testing.expect_value(t, g.ammo, 3 + AMMO_PICKUP)
	g.ammo = AMMO_MAX
	press(&g, .End_Turn)
	press(&g, .Forward) // full: the crate stays
	testing.expect_value(t, g.items[(MID_Z - 3) * GRID_W + MID_X], Item.Ammo)
}

@(test)
a_shell_destroys_an_enemy_and_the_last_one_wins :: proc(t: ^testing.T) {
	g := playing()
	a := add_enemy(&g, MID_X, MID_Z - 4, 2)
	b := add_enemy(&g, MID_X + 5, MID_Z, 3)
	press(&g, .Forward) // into an enemy's cell? not yet: one cell north is open
	testing.expect_value(t, g.tank.z, MID_Z - 1)
	press(&g, .Fire)
	testing.expect(t, !g.enemies[a].alive, "the enemy ahead is destroyed")
	testing.expect(t, dying_enemy(&g, a), "drawn until the shell arrives")
	testing.expect_value(t, g.phase, Phase.Play)
	g.tank.z = MID_Z
	press(&g, .Aim_East) // the turn ends: b's turn comes, and it fires down the row, once
	testing.expect_value(t, g.armor, ARMOR_MAX - 1)
	press(&g, .Fire)
	testing.expect(t, !g.enemies[b].alive, "the second enemy is destroyed")
	testing.expect_value(t, g.phase, Phase.Won)
	testing.expect_value(t, g.kills, 2)
	press(&g, .End_Turn) // a new map
	testing.expect_value(t, g.phase, Phase.Title)
	testing.expect_value(t, g.n_enemies, ENEMY_COUNT)
}

@(test)
enemies_block_the_way :: proc(t: ^testing.T) {
	g := playing()
	add_enemy(&g, MID_X, MID_Z - 1, 2)
	press(&g, .Forward)
	testing.expect_value(t, g.tank.z, MID_Z)
	testing.expect_value(t, g.mp, MP_PER_TURN * HALVES)
}

@(test)
enemies_line_up_turn_their_guns_and_fire :: proc(t: ^testing.T) {
	g := playing()
	// Two rows north and three columns east, facing north: it lines up on the tank's row, then (if MP
	// are left) points its gun west.
	i := add_enemy(&g, MID_X + 3, MID_Z - 2, 0)
	press(&g, .End_Turn)
	e := g.enemies[i].tank
	testing.expect_value(t, e.z, MID_Z) // backed down the column onto the tank's row
	testing.expect_value(t, e.x, MID_X + 3)
	testing.expect_value(t, e.turret, 3) // and points at the tank
	press(&g, .End_Turn)
	testing.expect(t, g.armor < ARMOR_MAX, "it fires")
}

@(test)
far_enemies_sleep :: proc(t: ^testing.T) {
	g := playing()
	i := add_enemy(&g, MID_X + WAKE_RANGE + 1, MID_Z, 3) // in line, but too far to wake
	press(&g, .End_Turn)
	testing.expect_value(t, g.enemies[i].tank.x, MID_X + WAKE_RANGE + 1)
	testing.expect_value(t, g.armor, ARMOR_MAX)
}

@(test)
enough_hits_lose_the_game :: proc(t: ^testing.T) {
	g := playing()
	add_enemy(&g, MID_X, MID_Z - 3, 2)
	add_enemy(&g, MID_X, MID_Z + 3, 0)
	add_enemy(&g, MID_X - 3, MID_Z, 1)
	for _ in 0 ..< 4 {
		if g.phase != .Play {break}
		press(&g, .End_Turn)
	}
	testing.expect_value(t, g.phase, Phase.Lost)
	testing.expect_value(t, g.armor, 0)
}

@(test)
an_enemy_shoots_through_trees_to_reach_the_tank :: proc(t: ^testing.T) {
	g := playing()
	set(&g, MID_X, MID_Z - 2, .Tree)
	add_enemy(&g, MID_X, MID_Z - 4, 2)
	press(&g, .End_Turn) // the first shell fells the tree
	testing.expect_value(t, at(&g, MID_X, MID_Z - 2), Terrain.Grass)
	testing.expect_value(t, g.armor, ARMOR_MAX)
	press(&g, .End_Turn) // the next hits
	testing.expect_value(t, g.armor, ARMOR_MAX - 1)
}

@(test)
enemies_run_out_too :: proc(t: ^testing.T) {
	g := playing()
	// In line and in range, but out of shells: it does not fire.
	a := add_enemy(&g, MID_X, MID_Z - 4, 2)
	g.enemies[a].ammo = 0
	press(&g, .End_Turn)
	testing.expect_value(t, g.armor, ARMOR_MAX)
	// With shells, it fires and uses one.
	g.enemies[a].ammo = 2
	press(&g, .End_Turn)
	testing.expect_value(t, g.armor, ARMOR_MAX - 1)
	testing.expect_value(t, g.enemies[a].ammo, 1)
}

@(test)
enemies_burn_fuel_and_stop_without_it :: proc(t: ^testing.T) {
	g := playing()
	b := add_enemy(&g, MID_X + 3, MID_Z - 2, 0) // as before: backs down two cells to line up
	press(&g, .End_Turn)
	testing.expect_value(t, g.enemies[b].fuel, FUEL_MAX - 2)
	c := add_enemy(&g, MID_X - 3, MID_Z + 2, 0)
	g.enemies[c].fuel = 0
	press(&g, .End_Turn)
	testing.expect_value(t, g.enemies[c].tank, Tank{x = MID_X - 3, z = MID_Z + 2, hull = 0, turret = 0})
}

@(test)
enemies_short_of_supplies_go_for_pickups :: proc(t: ^testing.T) {
	g := playing()
	// Far from the tank (asleep), out of shells, a crate three cells east: it drives there and takes it.
	x, z := 2, 2
	i := add_enemy(&g, x, z, 1)
	g.enemies[i].ammo = 0
	g.items[z * GRID_W + x + 3] = .Ammo
	press(&g, .End_Turn)
	testing.expect_value(t, g.enemies[i].tank.x, x + 3)
	testing.expect_value(t, g.enemies[i].ammo, AMMO_PICKUP)
	testing.expect_value(t, g.items[z * GRID_W + x + 3], Item.None)
	// Low on fuel, a can round a corner: it turns and goes.
	j := add_enemy(&g, GRID_W - 3, 2, 0)
	g.enemies[j].fuel = ENEMY_LOW_FUEL
	g.items[3 * GRID_W + GRID_W - 3] = .Fuel // one south: behind it, so it backs onto it
	press(&g, .End_Turn)
	testing.expect_value(t, g.enemies[j].fuel, min(FUEL_MAX, ENEMY_LOW_FUEL - 1 + FUEL_PICKUP))
}

@(test)
well_supplied_enemies_leave_pickups_unless_they_pass_over :: proc(t: ^testing.T) {
	g := playing()
	i := add_enemy(&g, 2, 2, 1)
	g.items[2 * GRID_W + 3] = .Fuel // right ahead, but it is full and asleep: it stays put
	press(&g, .End_Turn)
	testing.expect_value(t, g.enemies[i].tank.x, 2)
	testing.expect_value(t, g.items[2 * GRID_W + 3], Item.Fuel)
	// Awake and closing in over a crate with shells to spare: it picks it up on the way.
	k := add_enemy(&g, MID_X + 3, MID_Z - 2, 0)
	g.enemies[k].ammo = 5
	g.items[(MID_Z - 1) * GRID_W + MID_X + 3] = .Ammo
	press(&g, .End_Turn)
	testing.expect_value(t, g.items[(MID_Z - 1) * GRID_W + MID_X + 3], Item.None)
	testing.expect(t, g.enemies[k].ammo >= 5 + AMMO_PICKUP - 1, "picked up on the way")
}
