#+build !js
package game

import "core:testing"

playing :: proc() -> Game {
	g := new_game()
	press(&g, .Start)
	_ = take_sounds(&g)
	return g
}

@(test)
starts_in_the_middle_facing_north :: proc(t: ^testing.T) {
	g := new_game()
	testing.expect_value(t, g.phase, Phase.Title)
	testing.expect_value(t, g.tank, Tank{x = GRID_W / 2, z = GRID_H / 2})
	press(&g, .Up) // any key on the title starts, without driving
	testing.expect_value(t, g.phase, Phase.Play)
	testing.expect_value(t, g.tank.z, GRID_H / 2)
	testing.expect_value(t, g.turns, 0)
}

@(test)
driving_turns_the_hull_not_the_turret :: proc(t: ^testing.T) {
	g := playing()
	x, z := g.tank.x, g.tank.z
	press(&g, .Right)
	testing.expect_value(t, g.tank, Tank{x = x + 1, z = z, hull = 1, turret = 0})
	press(&g, .Down)
	testing.expect_value(t, g.tank, Tank{x = x + 1, z = z + 1, hull = 2, turret = 0})
	press(&g, .Left)
	press(&g, .Up)
	testing.expect_value(t, g.tank, Tank{x = x, z = z, hull = 0, turret = 0})
	testing.expect_value(t, g.turns, 4)
}

@(test)
turret_turns_on_its_own :: proc(t: ^testing.T) {
	g := playing()
	press(&g, .Turret_Right)
	testing.expect_value(t, g.tank.turret, 1)
	testing.expect_value(t, g.tank.hull, 0)
	press(&g, .Turret_Left)
	press(&g, .Turret_Left)
	testing.expect_value(t, g.tank.turret, 3)
	press(&g, .Down) // driving south leaves the gun pointing west
	testing.expect_value(t, g.tank.turret, 3)
	testing.expect_value(t, g.tank.hull, 2)
	testing.expect_value(t, g.turns, 4)
}

@(test)
edge_stops_the_tank_for_free :: proc(t: ^testing.T) {
	g := playing()
	for _ in 0 ..< GRID_W {press(&g, .Left)}
	testing.expect_value(t, g.tank.x, 0)
	testing.expect_value(t, g.turns, GRID_W / 2)
	for _ in 0 ..< GRID_H {press(&g, .Up)}
	testing.expect_value(t, g.tank.z, 0)
	testing.expect_value(t, g.turns, GRID_W / 2 + GRID_H / 2)
}

@(test)
clicks_drive_and_aim_toward_a_cell :: proc(t: ^testing.T) {
	g := playing()
	x, z := g.tank.x, g.tank.z
	click(&g, x + 3, z + 1, false) // mostly east: one cell east
	testing.expect_value(t, g.tank, Tank{x = x + 1, z = z, hull = 1, turret = 0})
	click(&g, x + 1, z + 4, true) // south: the turret turns clockwise once (a half turn takes two)
	testing.expect_value(t, g.tank.turret, 1)
	click(&g, x + 1, z + 4, true)
	testing.expect_value(t, g.tank.turret, 2)
	click(&g, x + 1, z + 4, true) // already there: no turn spent
	testing.expect_value(t, g.turns, 3)
	click(&g, x - 5, z, true) // west, a quarter clockwise from south
	testing.expect_value(t, g.tank.turret, 3)
	click(&g, x + 1, z, false) // its own cell: nothing
	testing.expect_value(t, g.turns, 4)
}

@(test)
new_needs_two_presses_once_driven :: proc(t: ^testing.T) {
	g := playing()
	press(&g, .Up)
	press(&g, .New)
	testing.expect_value(t, g.phase, Phase.Play)
	press(&g, .New)
	testing.expect_value(t, g.phase, Phase.Title)
	testing.expect_value(t, g.turns, 0)
	testing.expect_value(t, g.tank, Tank{x = GRID_W / 2, z = GRID_H / 2})
}

@(test)
picture_catches_up_the_short_way :: proc(t: ^testing.T) {
	g := playing()
	press(&g, .Turret_Left) // north to west: the picture turns back through 315, not forward through 90
	update(&g, 0.05)
	testing.expect(t, g.turret_deg > 300 && g.turret_deg < 360, "turret turns anticlockwise")
	press(&g, .Right)
	for _ in 0 ..< 60 {update(&g, 1.0 / 60)}
	testing.expect_value(t, g.px, f32(g.tank.x))
	testing.expect_value(t, g.hull_deg, f32(90))
	testing.expect_value(t, g.turret_deg, f32(270))
}
