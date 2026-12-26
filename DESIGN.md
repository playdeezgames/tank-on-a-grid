# Tank on a Grid: design record

The name began as the agent's working name; the user kept it on December 26, 2026.

## The user's decisions

- December 12, 2026: "in doing the poips update, the dead end piece looked to me like a tank. so we should
  start with 'move a tank on a grid' in the style of poips/pair the tiles, and see where that takes us."
  The tank's turret is Poips!' dead end: a block with one arm.
- December 12, 2026: it is turn based.
- December 12, 2026: "the direction of movement for the tank should be independent of how the turret is
  pointed." The turret points in the world; driving does not turn it (turning the hull does, see below).
- December 12, 2026: "we want to turn the tank as well as the turret. and i want to have the concept of
  'movement points' per turn. a turn is 1 MP, move forward is 1MP, move backwards is 1 MP. turning the
  turret to any direction is 1 MP." A quarter turn of the hull in place, a cell forward or a cell back
  each cost 1 MP; pointing the turret any way (even a half turn) costs 1 MP.
- December 12, 2026: 3 MP a turn ("Keep 3").
- December 12, 2026: "unspent MPs do not carry over. there needs to be a way to discard unused MP." Ending
  the turn early discards them: Space or Enter, the strip's "Space" key, or A on a gamepad.
- December 12, 2026: "lets take this off of a board, and onto a larger map." A 32 by 32 map; the camera
  follows the tank.
- December 12, 2026: "there should be better on-screen indicators of what keys do what." Keycaps on
  screen for every control (see below).
- December 12, 2026: "needs trees. needs rivers. needs to shoot. shooting trees should destroy them" and
  "i should be able to toggle the key control overlay".
- December 12, 2026: "when i turn the hull, the turret should also eqivalently turn, but it doesn't cost
  additional mp". A hull quarter turn turns the turret the same quarter, all for the one MP. (Driving still
  leaves the turret be.)
- December 12, 2026: "it doesn't make sense to have a tree adjacent to a bridge." No tree in the 8 cells
  around any bridge cell.
- December 12, 2026: "i think it would be good to add roads." Roads join the bridges (see below).
- December 12, 2026: road driving costs less MP than grass ("Yes, cheaper"). A cell driven from road or
  bridge onto road or bridge costs half an MP (the half is the agent's choice). MP are counted in halves;
  with half an MP left only a road move fits (or Space). The HUD shows half pips and "MP 2.5".
- December 12, 2026: "next, we need enemy tanks. also, we need limited fuel and limited ammunition, and
  there needs to be pick ups for more fuel and more ammo." Built the same day; the numbers and the enemy
  rules are the agent's (see below).
- December 12, 2026: enemies have limited fuel and shells too ("Yes, limit them").
- December 12, 2026: enemies collect pick-ups too ("Yes, let them").
- December 26, 2026: the name is Tank on a Grid.
- December 26, 2026: shells reach 5 cells, not 8, for everyone, so anything that can shoot the tank is on
  screen. The old view showed only 3 cells down and not quite 4 up, so the camera also stands further back
  (the agent's change); 5 cells up, down and to each side now show, key panels open or not.
- December 26, 2026, after playing with the above: "Good as is". The camera and the numbers below stand.

## The agent's choices (December 12, 2026; accepted by the user's "Good as is", December 26, 2026)

- A 32 by 32 map, new each game (and with N): two rivers, one wandering north to south and one west to
  east, each with a bridge every 6 to 9 cells, and any pocket of land a bend cuts off joined by a bridge;
  then 7 to 10 woods (random-walk clumps) and scattered trees (4 in 100). The tank starts on the land
  nearest the middle, in a clearing (no trees in the 3 by 3 around it). The camera stands back far
  enough to show 5 cells every way (December 26, 2026) and glides after the tank; only the cells around the tank are drawn.
- Bridges: each knows its span (east to west over a river running north to south). Where the second
  river runs by a bridge of the first, the bridge goes on over up to 3 cells of water to land, or is taken
  away; a pocket of land cut off by a bend gets a straight bridge (at most 6 cells) to the main land, or
  is lost to the river.
- Roads: every bridge end on land is road, and the ends are joined into one network by the cheapest paths
  (a step 2, a bend 3 more, through a tree 1 more), so roads run straight, bend seldom and skirt woods; a
  road gets on and off a bridge only the way it spans. An end the network leaves hanging runs straight on
  to the map's edge. Roads clear the trees they cross.
- Trees and water stop the tank (free, with a note); bridges and roads carry it.
- Firing (F, 1 MP like every action): a shell flies the way the turret points, up to 5 cells, over grass,
  water and bridges, and knocks down the first tree it meets (the cell becomes grass). The map's edge stops
  it. The tree stands until the shell arrives, then a burst.
- The turn ends when the MP run out, or early (see above). A turn of
  the hull is a quarter. Already pointing the turret where asked, and the map's edge, cost nothing.
- Supplies: 30 fuel (a cell driven or a hull quarter turn burns 1; the turret and gun need none; out of
  fuel, the tank can still aim and fire), 10 shells (1 a shot), 5 armour (1 lost a hit). Pick-ups: 8 fuel
  cans (cyan, +12) and 8 ammo crates (magenta, +4 shells) on open grass or road, picked up by driving
  onto them; one the tank is full of stays where it is. Supplies turn red in the HUD when low.
- Enemies: 6 tanks (red hulls, orange guns) on grass or road, at least 12 cells from the start and 5
  apart. They act after the player's turn, with the same 3 MP and costs (road halves too). One within 12
  cells wakes: in line with the tank and within 5, it points its gun and fires (once a turn at most); else
  it moves to line up, then to come within range, turning its hull when it must. Its shells fell trees in
  the way. Each enemy starts with the player's 30 fuel and 10 shells and burns them as the player does.
  It picks up a can or crate it drives onto (unless full of it); with 8 fuel or less, or 2 shells or less,
  it drives the shortest way to the nearest pick-up it needs within 16 cells, awake or not (fuel first).
  Out of fuel it sits, and can still aim and fire; out of shells with no crate in reach it still closes in.
  Tanks block each other.
- Shells stop at the first tree (felled) or tank: an enemy hit is destroyed; the player hit loses 1
  armour. All enemies destroyed: VICTORY; armour gone: DESTROYED; Space or N for a new map.
- Four directions for the turret, as the grid.
- Look: Poips!' camera angle (from the south, pitched 74 degrees), floor grid, dark green palette,
  m5x7 text, 320 by 200. Flat grass tiles; water sunk below them in blue with drifting ripples;
  bridges a brown deck with rails; roads dark flat
  strips with edge lines and a dashed middle, joined cell to cell like Poips!' pipes; trees a trunk and three tiers of green leaves; the hull cyan with an amber lamp on its front, treads green, the
  turret and gun magenta. Moves and turns animate.
- Controls: Up and Down (or W and S) drive forward and back, Left and Right (A and D) turn the hull, Q and E
  turn the turret a quarter, I J K L point it north, west, south, east, Space or Enter ends the turn, N
  starts over (twice once moved). Left click (or tap): a tile ahead drives forward, behind backs up, to a
  side turns the hull toward it; right click points the turret at it. Gamepad: d-pad or left stick drive
  and turn the hull, LB / RB turn the turret, the right stick points it, RT or X fires, A ends the turn, Y
  shows or hides the keys, Back or Start new. Middle click fires.
- On-screen keys: a HULL panel (top left, W over A S D, cyan) and a TURRET panel (top right, Q I E over
  J K L, magenta, and an amber "F fire"), each with lines on what the keys do; a bottom strip with Space
  "end turn", N "new map" and H "hide keys" / "show keys". H (or the strip's H) shows or hides the two
  panels, kept in `localStorage`. Every keycap can be clicked or tapped, lights up when its command is used (by any
  input), brightens under the pointer, and dims when it would do nothing (W or S at the map's edge). The
  I J K L key for the way the gun points is filled in. The HUD shows the turn, the MP left as pips, and the
  hull's and turret's ways.
- Effect sounds only. Only the key panels' shown or hidden is saved.
