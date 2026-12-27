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
// flip_eff exactly as before.
//
// 180-degree bug (Syl hardware, 2026-12-27): with Rotate ON
// (0 / 180 degrees) flip_force was ALSO on at 180, so the
// rendering flip and the opposite scaler sense cancelled back
// to upright -- image straight like 0 degrees, with visual
// glitches at the top of the screen from the forced tile/
// sprite flip. At 180 the opposite scaler sense alone gives
// the clean upside-down image, so flip_force is now gated to
// Rotate OFF only (90 CCW, where the scaler does nothing and
// the rendering flip is the only way to pick the direction).
// Same class on every vertical game: Out Zone, Fire Shark,
// Vimana and Rally Bike all shared the cancelling pair.
//
// Orientation merge everywhere vertical (Syl, 2026-12-27):
// Out Zone, Fire Shark, Vimana and Rally Bike now carry the
// same merged Orientation list as Truxton (status bit 23
// flip), so flip_eff is the status bit on all five and the
// DIP bit towards the game is held at 0. Rally Bike has no
// global sprite flip (per-sprite flip bits), so toaplan_v1
// mirrors its sprite geometry in hardware when flip_force
// is on; that path is new and needs Syl's hardware check
// (sprite position/flip reserve). Horizontal games (Zero Wing, Hellfire,
// Demon's World) have no Rotate screen / TATE direction to
// pick; Flip Screen there is a plain 180-degree DIP that
// reboots on change, untouched.
module toaplan_orientation(
    input  wire [3:0] pcb,
    input  wire       status_flip, // Orientation bit 23
    input  wire       status_rotate, // Orientation bit 2
    input  wire       dip_flip,    // DSWA bit 1 from the preset
    output wire       flip_eff,    // scaler rotation sense source
    output wire       flip_force,  // XOR into tile/sprite flip
    output wire       sw_flip      // DSWA bit 1 towards the game
);
    // pcb ids: 2 Out Zone, 4 Truxton, 5 Fire Shark, 6 Vimana,
    // 7 Rally Bike -- all vertical, all merged Orientation.
    wire force_game = (pcb == 4'd2) || (pcb == 4'd4) ||
                      (pcb == 4'd5) || (pcb == 4'd6) ||
                      (pcb == 4'd7);

    assign flip_eff   = force_game ? status_flip : dip_flip;
    assign flip_force = (force_game && !status_rotate) ? flip_eff : 1'b0;
    assign sw_flip    = force_game ? 1'b0 : flip_eff;
endmodule
