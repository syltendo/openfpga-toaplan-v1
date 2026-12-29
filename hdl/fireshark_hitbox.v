//============================================================================
// fireshark_hitbox -- Fire Shark family Hitbox (Syl, 2026-12-27).
//
// Normal / Small / Invincible replacing Invincibility (id 12 kept).
// Small status bit 26, Invincible status bit 20 forcing DSWB bit 6
// in a real game only. Stock windows vs a point bullet, measured
// in Syl's ROMs: Fire Shark/Korea harder 24x16 px (extents
// 0500/0300/0600/0600), Same! 2P/1P and Korea easier 24x12
// (0400/0200/0600/0600). Small halves each dimension: 12x8 and
// 12x6, centre/asymmetry and the easier/harder gap preserved.
// Width narrows while banking (Fire 0600/0580/0480 per side,
// Same 0600/0500/0400); banking writes are halved too, but only
// for a life that started Small (template copy recognised), so a
// mid-life toggle applies at the next respawn. Attract is stock.
//
// Capsule/item pools (2P: 0x0c0500 x8 + 0x0c1642 x4; 1P:
// 0x0c0500 x12 + 0x0c1242 x4, stride 0x20, extents +8..+e,
// stock 0500) are compensated by exactly the ship reduction, so
// pickup keeps the stock window. A port-B sequence seeds every
// slot at life start / game end, spawn writes of the stock
// extent are substituted, and banking changes re-seed the width
// fields (compensation follows the narrower active ship, so
// neither simultaneous player gets a harder pickup).
// Substitution is a LEVEL, never gated with cpu_cen (Auto Bomb
// hardware lesson).
//============================================================================
module fireshark_hitbox(
    input  wire        clk,
    input  wire        rst,
    input  wire        en,
    input  wire        fs_1p,
    input  wire        setting,      // Small, status bit 26
    input  wire        inv_setting,  // Invincible, status bit 20
    input  wire        in_game,
    input  wire        cpu_cen,
    input  wire        ram_word_wr,
    input  wire [22:0] cpu_a,
    input  wire [15:0] cpu_dout,
    output wire        subst,
    output wire [15:0] subst_data,
    output wire        force_inv,    // OR into DSWB bit 6
    output reg         b_req,
    output wire [13:0] b_addr,
    output wire [15:0] b_data,
    input  wire        b_ack
);
    assign force_inv = en & inv_setting & in_game;

    // Player struct bases (word addresses).
    wire [22:0] base0 = fs_1p ? 23'h060961 : 23'h060b61;
    wire [22:0] base1 = 23'h060b91;
    wire is_p0 = cpu_a >= base0 && cpu_a <= base0 + 23'd7;
    wire is_p1 = !fs_1p && cpu_a >= base1 && cpu_a <= base1 + 23'd7;
    wire [2:0] field = is_p0 ? (cpu_a - base0) : (cpu_a - base1);

    reg [2:0] seq0, seq1;
    reg [19:0] age0, age1;  // ~15 ms stale-sequence expiry
    reg active0, active1;
    reg big;                 // 0500/0300 variant (12x8)
    reg [15:0] width0, width1; // last stock banking width
    reg in_game_z;

    wire wr_pulse = cpu_cen & ram_word_wr;
    wire any_active = active0 | active1;
    wire [15:0] min_width = !active0 ? width1 :
                            !active1 ? width0 :
                            (width0 < width1 ? width0 : width1);

    // Template-copy extent substitution.
    wire tpl0 = seq0 == 3'd4 && is_p0 && field >= 3'd4;
    wire tpl1 = seq1 == 3'd4 && is_p1 && field >= 3'd4;
    wire height_stock = (field == 3'd4 &&
                         (cpu_dout == 16'h0500 || cpu_dout == 16'h0400)) ||
                        (field == 3'd5 &&
                         (cpu_dout == 16'h0300 || cpu_dout == 16'h0200));
    wire width_stock = field >= 3'd6 &&
        (cpu_dout == 16'h0600 || cpu_dout == 16'h0580 ||
         cpu_dout == 16'h0480 || cpu_dout == 16'h0500 ||
         cpu_dout == 16'h0400);
    wire player_subst = en & in_game & ram_word_wr &
        (((tpl0 | tpl1) & setting & (height_stock | width_stock)) |
         (is_p0 & field >= 3'd6 & active0 & width_stock) |
         (is_p1 & field >= 3'd6 & active1 & width_stock));
    wire [15:0] player_data =
        field == 3'd4 ? (cpu_dout == 16'h0500 ? 16'h0280 : 16'h0200) :
        field == 3'd5 ? (cpu_dout == 16'h0300 ? 16'h0180 : 16'h0100) :
                        {1'b0, cpu_dout[15:1]}; // banking width halved

    // Capsule pools: extents are words +4..+7 of each 0x10-word
    // slot. Pool A word base 0x060284, 8 slots (12 on 1P);
    // pool B 0x060b25 (2P) / 0x060925 (1P), 4 slots.
    wire [22:0] poolb = fs_1p ? 23'h060925 : 23'h060b25;
    wire cap_a = cpu_a >= 23'h060284 &&
                 cpu_a < 23'h060284 + (fs_1p ? 23'd192 : 23'd128) &&
                 cpu_a[3:2] == 2'b01;
    wire cap_b = cpu_a >= poolb && cpu_a < poolb + 23'd64 &&
                 cpu_a[3:2] == 2'b01;
    wire [1:0] cap_field = cpu_a[1:0];
    wire [15:0] cap_comp =
        cap_field == 2'd0 ? (big ? 16'h0780 : 16'h0700) :
        cap_field == 2'd1 ? (big ? 16'h0680 : 16'h0600) :
                            16'h0500 + {1'b0, min_width[15:1]};
    wire capsule_subst = en & in_game & ram_word_wr & any_active &
                         (cap_a | cap_b) & cpu_dout == 16'h0500;
    assign subst = player_subst | capsule_subst;
    assign subst_data = player_subst ? player_data : cap_comp;

    // Port-B seeding sequence: slot 0..15, field 0..3; width
    // mode writes fields 2..3 only.
    reg [4:0] s_slot;
    reg [1:0] s_field;
    reg s_small, s_big, s_width_only, s_pending_width;
    reg [15:0] s_width;
    wire [3:0] a_slots = fs_1p ? 4'd12 : 4'd8;
    wire [4:0] total_slots = a_slots + 4'd4;
    wire in_pool_b = s_slot >= a_slots;
    assign b_addr = (in_pool_b ? (fs_1p ? 14'h0925 : 14'h0b25)
                               : 14'h0284) +
                    {6'd0, (in_pool_b ? s_slot - a_slots : s_slot), 4'd0} +
                    {12'd0, s_field};
    assign b_data = !s_small ? 16'h0500 :
        s_field == 2'd0 ? (s_big ? 16'h0780 : 16'h0700) :
        s_field == 2'd1 ? (s_big ? 16'h0680 : 16'h0600) :
                          16'h0500 + {1'b0, s_width[15:1]};

    // Template opening recognition per player.
    function [2:0] next_seq;
        input [2:0] seq;
        input [2:0] f;
        input [15:0] d;
        begin
            case (seq)
            3'd0: next_seq = (f == 3'd0 &&
                        (d == 16'h0030 || d == 16'h0220)) ? 3'd1 : 3'd0;
            3'd1: next_seq = (f == 3'd1 &&
                        (d == 16'hb1c2 || d == 16'h6182)) ? 3'd2 : 3'd0;
            3'd2: next_seq = (f == 3'd2 && d == 16'hf600) ? 3'd3 : 3'd0;
            3'd3: next_seq = (f == 3'd3 &&
                        (d == 16'h3200 || d == 16'h3c00)) ? 3'd4 : 3'd0;
            default: next_seq = (f >= 3'd4) ? 3'd4 : 3'd0;
            endcase
        end
    endfunction

    wire life_start0 = wr_pulse & tpl0 & field == 3'd7 & in_game;
    wire life_start1 = wr_pulse & tpl1 & field == 3'd7 & in_game;
    wire width_wr0 = wr_pulse & is_p0 & field >= 3'd6 & width_stock;
    wire width_wr1 = wr_pulse & is_p1 & field >= 3'd6 & width_stock;

    always @(posedge clk) begin
        in_game_z <= rst ? 1'b0 : in_game;
        if (rst || !en) begin
            seq0 <= 0; seq1 <= 0; age0 <= 0; age1 <= 0;
            active0 <= 0; active1 <= 0;
            big <= 1; width0 <= 16'h0600; width1 <= 16'h0600;
            b_req <= 0; s_slot <= 0; s_field <= 0;
            s_small <= 0; s_big <= 1; s_width_only <= 0;
            s_pending_width <= 0; s_width <= 16'h0600;
        end else begin
            // Recognition is struct-consecutive (writes
            // elsewhere, e.g. an interrupt handler splitting
            // the template copy into phases, are ignored);
            // a partial sequence expires after ~15 ms so a
            // stale arm cannot complete later in play.
            if (wr_pulse && is_p0) begin
                seq0 <= next_seq(seq0, field, cpu_dout);
                age0 <= 20'd0;
            end else if (seq0 != 3'd0) begin
                if (age0 == 20'hfffff) begin
                    seq0 <= 3'd0; age0 <= 20'd0;
                end else age0 <= age0 + 20'd1;
            end
            if (wr_pulse && is_p1) begin
                seq1 <= next_seq(seq1, field, cpu_dout);
                age1 <= 20'd0;
            end else if (seq1 != 3'd0) begin
                if (age1 == 20'hfffff) begin
                    seq1 <= 3'd0; age1 <= 20'd0;
                end else age1 <= age1 + 20'd1;
            end
            if (wr_pulse && (tpl0 || tpl1) && field == 3'd4)
                big <= cpu_dout == 16'h0500;
            if (width_wr0) width0 <= cpu_dout;
            if (width_wr1) width1 <= cpu_dout;

            // Life start: latch this player's size, seed capsules.
            if (life_start0 || life_start1) begin
                if (life_start0) active0 <= setting;
                if (life_start1) active1 <= setting;
                s_small <= setting | (life_start0 ? active1 : active0);
                s_big <= big;
                s_width <= 16'h0600;
                s_width_only <= 0;
                s_slot <= 0; s_field <= 0; b_req <= 1;
            end else if (in_game_z && !in_game && any_active) begin
                active0 <= 0; active1 <= 0;
                s_small <= 0; s_width_only <= 0;
                s_slot <= 0; s_field <= 0; b_req <= 1;
            end else if ((width_wr0 || width_wr1) && any_active &&
                         in_game &&
                         ((width_wr0 && active0 &&
                           cpu_dout != width0) ||
                          (width_wr1 && active1 &&
                           cpu_dout != width1))) begin
                // Banking changed: re-compensate capsule widths.
                if (!b_req) begin
                    s_small <= 1; s_big <= big;
                    s_width <= (width_wr0 && active0 &&
                                (!active1 || cpu_dout < width1))
                               ? cpu_dout :
                               (width_wr1 && active1 &&
                                (!active0 || cpu_dout < width0))
                               ? cpu_dout : min_width;
                    s_width_only <= 1;
                    s_slot <= 0; s_field <= 2; b_req <= 1;
                end else
                    s_pending_width <= 1;
            end

            if (b_req && b_ack) begin
                if (s_field != 2'd3) begin
                    s_field <= s_field + 2'd1;
                end else if (s_slot + 5'd1 < total_slots) begin
                    s_slot <= s_slot + 5'd1;
                    s_field <= s_width_only ? 2'd2 : 2'd0;
                end else begin
                    b_req <= 0;
                    if (s_pending_width && any_active && in_game) begin
                        s_pending_width <= 0;
                        s_small <= 1; s_big <= big;
                        s_width <= min_width;
                        s_width_only <= 1;
                        s_slot <= 0; s_field <= 2; b_req <= 1;
                    end
                end
            end
        end
    end
endmodule
