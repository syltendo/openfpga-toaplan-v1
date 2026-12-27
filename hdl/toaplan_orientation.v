// toaplan_orientation -- Flip/Rotate routing for Toaplan V1.
//
// Degree choices on the five vertical games (Out Zone,
// Truxton, Fire Shark, Vimana, Rally Bike), status bit 2
// rotate + bit 23 flip: 0 = rotate 1 flip 0 (scaler 270,
// upright), 180 = 1/1 (opposite scaler sense, upside
// down), 90 CW = 0/0 (no scaler rotation, native raster,
// game top points right), 90 CCW = 0/1 (game top points
// left). With Rotate OFF the scaler does nothing, so the
// CCW direction needs the rendered image rotated 180
// degrees in the core: flip_force tells toaplan_v1 to
// mirror its line buffers exactly (source line 239-y,
// buffer read 319-hc). The program's own flip registers
// and scroll/positions are untouched, so the result is an
// exact rotation on every vertical game, Rally Bike's
// per-sprite flips included.
//
// History (Syl hardware, 2026-12-27): the first CCW
// implementation XORed the flip into the program's
// tile/sprite flip registers (and mirrored Rally sprite
// geometry by hand). That reused the cocktail-flip
// formulas without the compensation the program applies
// in flip mode: image shifted, glitches at the game-top
// edge on Fire Shark, graphics issues on Rally Bike. At
// 180 the same forced flip also cancelled the scaler
// sense back to upright, so flip_force is gated to
// Rotate OFF only; 0 and 180 are scaler-only, 90 CW is
// the untouched native raster.
//
// The DIP Flip bit towards the five games is held at 0
// (the merged list lives on status bits and never reboots
// the program, which would not re-read it live anyway).
// Horizontal games (Zero Wing, Hellfire, Demon's World)
// have no TATE direction to pick; Flip Screen there is a
// plain DIP that reboots on change, untouched.
module toaplan_orientation(
    input  wire [3:0] pcb,
    input  wire       status_flip, // Orientation bit 23
    input  wire       status_rotate, // Orientation bit 2
    input  wire       dip_flip,    // DSWA bit 1 from the preset
    output wire       flip_eff,    // scaler rotation sense source
    output wire       flip_force,  // exact line-buffer mirror (90 CCW)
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
