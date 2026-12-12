#+build !js
package game

import "core:testing"

playing :: proc() -> Game {
	g := new_game()
	press(&g, .Start)
	_ = take_sounds(&g)
	return g
}

MID_X :: GRID_W / 2
MID_Z :: GRID_H / 2

@(test)
starts_in_the_middle_facing_north :: proc(t: ^testing.T) {
	g := new_game()
	testing.expect_value(t, g.phase, Phase.Title)
	testing.expect_value(t, g.tank, Tank{x = MID_X, z = MID_Z})
	press(&g, .Forward) // any key on the title starts, without moving
	testing.expect_value(t, g.phase, Phase.Play)
	testing.expect_value(t, g.tank.z, MID_Z)
	testing.expect_value(t, g.turn, 1)
	testing.expect_value(t, g.mp, MP_PER_TURN)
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
hull_turns_in_place_without_the_turret :: proc(t: ^testing.T) {
	g := playing()
	press(&g, .Hull_Right)
	testing.expect_value(t, g.tank, Tank{x = MID_X, z = MID_Z, hull = 1, turret = 0})
	press(&g, .Forward) // forward is now east
	testing.expect_value(t, g.tank, Tank{x = MID_X + 1, z = MID_Z, hull = 1, turret = 0})
	press(&g, .Hull_Left)
	press(&g, .Hull_Left)
	testing.expect_value(t, g.tank.hull, 3)
	testing.expect_value(t, g.tank.turret, 0)
}

@(test)
every_action_costs_one_mp :: proc(t: ^testing.T) {
	cmds := [?]Command{.Forward, .Backward, .Hull_Left, .Hull_Right, .Turret_Left, .Turret_Right, .Aim_South}
	for cmd in cmds {
		g := playing()
		press(&g, cmd)
		testing.expect_value(t, g.mp, MP_PER_TURN - 1)
	}
}

@(test)
turret_points_any_way_for_one_mp :: proc(t: ^testing.T) {
	g := playing()
	press(&g, .Aim_South) // a half turn, one MP
	testing.expect_value(t, g.tank.turret, 2)
	testing.expect_value(t, g.mp, MP_PER_TURN - 1)
	press(&g, .Aim_South) // already there: free
	testing.expect_value(t, g.mp, MP_PER_TURN - 1)
	press(&g, .Turret_Left)
	testing.expect_value(t, g.tank.turret, 1)
	testing.expect_value(t, g.tank.hull, 0)
}

@(test)
turn_ends_when_mp_run_out_or_on_request :: proc(t: ^testing.T) {
	g := playing()
	for _ in 0 ..< MP_PER_TURN {press(&g, .Hull_Right)}
	testing.expect_value(t, g.turn, 2)
	testing.expect_value(t, g.mp, MP_PER_TURN)
	press(&g, .Forward)
	press(&g, .End_Turn) // the MP left are lost
	testing.expect_value(t, g.turn, 3)
	testing.expect_value(t, g.mp, MP_PER_TURN)
}

@(test)
edge_stops_the_tank_for_free :: proc(t: ^testing.T) {
	g := playing()
	for _ in 0 ..< GRID_H {press(&g, .Forward)}
	testing.expect_value(t, g.tank.z, 0)
	spent := MID_Z // cells driven
	testing.expect_value(t, (g.turn - 1) * MP_PER_TURN + (MP_PER_TURN - g.mp), spent)
}

@(test)
clicks_drive_turn_and_aim :: proc(t: ^testing.T) {
	g := playing()
	click(&g, MID_X, 0, false) // ahead: forward
	testing.expect_value(t, g.tank, Tank{x = MID_X, z = MID_Z - 1})
	click(&g, MID_X, GRID_H - 1, false) // behind: back up
	testing.expect_value(t, g.tank, Tank{x = MID_X, z = MID_Z})
	click(&g, 0, MID_Z, false) // to the left: the hull turns west, no move
	testing.expect_value(t, g.tank, Tank{x = MID_X, z = MID_Z, hull = 3})
	click(&g, MID_X, GRID_H - 1, true) // aim south: one MP however far round
	testing.expect_value(t, g.tank.turret, 2)
	testing.expect_value(t, g.turn, 2)
	testing.expect_value(t, g.mp, MP_PER_TURN - 1)
	click(&g, MID_X, MID_Z, false) // its own cell: nothing
	testing.expect_value(t, g.mp, MP_PER_TURN - 1)
}

@(test)
new_needs_two_presses_once_moved :: proc(t: ^testing.T) {
	g := playing()
	press(&g, .Forward)
	press(&g, .New)
	testing.expect_value(t, g.phase, Phase.Play)
	press(&g, .New)
	testing.expect_value(t, g.phase, Phase.Title)
	testing.expect_value(t, g.turn, 1)
	testing.expect_value(t, g.mp, MP_PER_TURN)
	testing.expect_value(t, g.tank, Tank{x = MID_X, z = MID_Z})
}

@(test)
picture_catches_up_the_short_way :: proc(t: ^testing.T) {
	g := playing()
	press(&g, .Turret_Left) // north to west: the picture turns back through 315, not forward through 90
	update(&g, 0.05)
	testing.expect(t, g.turret_deg > 300 && g.turret_deg < 360, "turret turns anticlockwise")
	press(&g, .Hull_Right)
	press(&g, .Forward)
	for _ in 0 ..< 60 {update(&g, 1.0 / 60)}
	testing.expect_value(t, g.px, f32(g.tank.x))
	testing.expect_value(t, g.hull_deg, f32(90))
	testing.expect_value(t, g.turret_deg, f32(270))
}
