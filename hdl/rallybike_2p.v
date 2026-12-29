// rallybike_2p -- 2P Controls Shared/Dual for Rally Bike
// (Syl hardware, 2026-12-29: docked, both pads controlled
// each alternating player at the same time).
//
// Program facts (disassembly of Syl's rallybik.rom,
// 2026-12-29): the Z80 copies the two player ports
// separately into shared RAM, and the 68000 input routine
// at ROM 0x1c34 swaps them when word 0x0805f2 bit 6 is set
// (player 2's turn; the turn change at ROM 0x0b64 toggles
// exactly that bit). It then reads the Table Type DIP
// (DSWA bit 0, copied to 0x0804f3): Cocktail (0) keeps the
// active and inactive ports apart, Upright (1) ORs both
// ports into the active player's input -- one shared
// control set on the upright cabinet, so on Pocket both
// docked pads drive whichever player is up. This core
// forces Upright (Cabinet removed 2026-12-27), and
// Cocktail would also flip the picture on player 2's turn,
// so Dual is done here instead: snoop the turn bit and
// gate the inactive pad's directions/buttons before the
// program ORs the ports. Shared (the default, status
// bit 27 clear) gates pad 2 always, so the handheld /
// pad 1 controls both turns and pad 2 cannot interfere;
// Dual (bit 27 set) lets each pad drive only its own
// player. Coin and Start bits [15:8] always pass, so
// either pad can coin and start its player in both modes,
// and Service Mode (DSWA bit 2) bypasses the gate so the
// input test still shows both ports. Changing the setting
// applies live; no reboot, the cabinet stays Upright and
// the picture never flips.
module rallybike_2p(
    input  wire        clk,
    input  wire        rst,
    input  wire        en,          // pcb == Rally Bike
    input  wire        dual,        // status bit 27
    input  wire        service,     // DSWA bit 2
    input  wire        cpu_cen,     // clk_10M
    input  wire        ram_word_wr,
    input  wire [22:0] cpu_a,       // word address cpu_a[23:1]
    input  wire [15:0] cpu_dout,
    input  wire [15:0] joy0_in,
    input  wire [15:0] joy1_in,
    output wire [15:0] joy0_out,
    output wire [15:0] joy1_out,
    output wire        p2_turn
);
    reg turn;
    always @(posedge clk) begin
        if (rst || !en)
            turn <= 1'b0;
        else if (cpu_cen && ram_word_wr &&
                 cpu_a == 23'h0402f9) // word 0x0805f2
            turn <= cpu_dout[6];
    end
    assign p2_turn = turn;

    wire gate = en && !service;
    wire p1_live = !gate || !dual || !turn;
    wire p2_live = !gate || (dual && turn);
    assign joy0_out = {joy0_in[15:8],
                       p1_live ? joy0_in[7:0] : 8'd0};
    assign joy1_out = {joy1_in[15:8],
                       p2_live ? joy1_in[7:0] : 8'd0};
endmodule
