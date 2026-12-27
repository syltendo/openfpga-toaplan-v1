// toaplan_orientation -- Flip/Rotate routing for Toaplan V1.
//
// Hardware bug (Syl, 2026-12-27): Truxton Orientation TATE and
// TATE flipped were rotated in the same direction. With Rotate
// screen OFF the jtframe scaler does no rotation at all
// (jtframe_pocket_base video_sel = 0 when status[2] is 0), so
// the flipped TATE direction can only come from the game
// rendering flipped 180 degrees. That used to rely on feeding
// the flip choice back into the game's Flip Screen DIP
// (DSWA bit 1) and on the program honouring it -- but the
// merged Orientation list lives on free status bits, so
// changing it never reboots the game the way a DIP change
// does, and the program does not re-read the DIP live (it
// writes the tile/sprite flip registers from its own state).
// Both TATE choices therefore rendered identically.
//
// Fix: for the vertical games with a global tile/sprite flip
// (Out Zone, Truxton, Fire Shark, Vimana) the flip choice is
// forced in hardware instead -- toaplan_v1 XORs flip_force
// into the program's tile_flip/sprite_flip registers, so the
// 180-degree flip is deterministic and live, and the DIP bit
// towards the game is held at 0 so a program that does honour
// it cannot flip twice. A cocktail turn flip written by the
// program still composes (XOR), it just gains the chosen
// base orientation. The scaler rotation sense keeps following
// flip_eff exactly as before, so Upright / Upright flipped
// are unchanged in effect: sense flip + rendering flip cancel
// back to upright, in the opposite physical direction.
//
// Same-class audit (2026-12-27): Out Zone, Fire Shark and
// Vimana keep separate Flip Screen DIP + Rotate screen
// entries; changing the DIP reboots, but whether each program
// honours the flip DIP in an upright cabinet was never
// hardware-proven, so they get the same deterministic force.
// Rally Bike is excluded: it has no global sprite flip
// (per-sprite flip bits, y taken as-is), so forcing tile_flip
// alone would flip the tiles but not the sprites; it keeps
// the DIP feed (and the DIP-change reboot) and needs its own
// hardware check. The horizontal games (Zero Wing, Hellfire,
// Demon's World) have no Rotate screen / TATE direction to
// pick; Flip Screen there is a plain 180-degree DIP that
// reboots on change, untouched.
module toaplan_orientation(
    input  wire [3:0] pcb,
    input  wire       status_flip, // Truxton Orientation bit 23
    input  wire       dip_flip,    // DSWA bit 1 from the preset
    output wire       flip_eff,    // scaler rotation sense source
    output wire       flip_force,  // XOR into tile/sprite flip
    output wire       sw_flip      // DSWA bit 1 towards the game
);
    // pcb ids: 2 Out Zone, 4 Truxton, 5 Fire Shark, 6 Vimana
    // (vertical, global flip); 7 Rally Bike excluded, see above.
    wire force_game = (pcb == 4'd2) || (pcb == 4'd4) ||
                      (pcb == 4'd5) || (pcb == 4'd6);

    assign flip_eff   = (pcb == 4'd4) ? status_flip : dip_flip;
    assign flip_force = force_game ? flip_eff : 1'b0;
    assign sw_flip    = force_game ? 1'b0 : flip_eff;
endmodule
