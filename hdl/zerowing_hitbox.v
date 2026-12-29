//============================================================================
// zerowing_hitbox -- Zero Wing Hitbox (Syl, 2026-12-30).
//
// Normal / Small / Invincible replacing Invincibility (id 6 kept).
// Small status bit 26, Invincible status bit 20 forcing DSWB bit 6
// in a real game only. Stock ship window vs a point bullet,
// measured in Syl's zerowing.rom / zerowing1.rom: extents
// 0x0400/0x0400 x 0x0280/0x0280 (128 units/px), i.e. 16x10 px,
// identical in both sets, written once per life at spawn (2P
// immediates ROM 0x34f0-0x350e, players 0x080000/0x080030; 1P
// template copy from ROM 0x3656 to 0x080000). Small halves each
// dimension: 0x0200 x 0x0140, 8x5 px, centre unchanged. A
// mid-life toggle applies at the next respawn; attract (demo
// excluded by in_game) is stock. Terrain collision is a single
// point at the ship centre, shield orbs and the tractor-beam
// capture box do not read the player extents: all untouched.
//
// Capsule pickup is compensated by exactly the ship reduction:
// capsule extents 0x0200 -> x 0x0400 / y 0x0340 (1P type-5
// shield capsule 0x0400 -> x 0x0600 / y 0x0540), so the pickup
// window stays the stock 24x18 px. Spawn writes are substituted
// while a Small life is active (either player in 2P, so neither
// gets a harder pickup), and both fixed capsule slots are
// re-seeded through port B at life start / game end for a
// capsule already on screen. The special shield enemy's 0x0300
// extents stay stock: it is normally shot or captured, and
// enlarging it would also enlarge its thrown-damage box.
// Substitution is a LEVEL, never gated with cpu_cen (Auto Bomb
// hardware lesson).
//============================================================================
module zerowing_hitbox(
    input  wire        clk,
    input  wire        rst,
    input  wire        en,
    input  wire        zw_1p,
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

    // Player extent fields (word addresses): P1 0x080018..1e,
    // P2 0x080048..4e (2P set only).
    wire is_p0 = cpu_a >= 23'h04000c && cpu_a <= 23'h04000f;
    wire is_p1 = !zw_1p && cpu_a >= 23'h040024 &&
                 cpu_a <= 23'h040027;
    // cpu_a low bits are the field index in both players
    // (P1 fields end c,d,e,f; P2 end 4,5,6,7).
    wire [1:0] pfield = cpu_a[1:0];
    wire stock_ext = (pfield[1] == 1'b0 && cpu_dout == 16'h0400) ||
                     (pfield[1] == 1'b1 && cpu_dout == 16'h0280);
    wire player_subst = en & in_game & ram_word_wr & setting &
                        (is_p0 | is_p1) & stock_ext;
    wire [15:0] player_data = pfield[1] ? 16'h0140 : 16'h0200;

    reg active0, active1;
    wire any_active = active0 | active1;

    // Capsule slots (word addresses of extent fields +0x18..1e):
    // 2P 0x080930/0x080960, 1P 0x080750/0x080780.
    wire [22:0] cap0 = zw_1p ? 23'h0403b4 : 23'h0404a4;
    wire [22:0] cap1 = zw_1p ? 23'h0403cc : 23'h0404bc;
    wire is_cap0 = cpu_a >= cap0 && cpu_a <= cap0 + 23'd3;
    wire is_cap1 = cpu_a >= cap1 && cpu_a <= cap1 + 23'd3;
    wire [1:0] cfield = cpu_a[1:0];
    // Spawn writes 0x0200 (types 1-4), 0x0400 (1P type 5),
    // init seeding 0x0300: all compensated to the same window.
    wire cap_stock = cpu_dout == 16'h0200 ||
                     cpu_dout == 16'h0300 ||
                     (zw_1p && cpu_dout == 16'h0400);
    wire capsule_subst = en & in_game & ram_word_wr & any_active &
                         (is_cap0 | is_cap1) & cap_stock;
    wire [15:0] capsule_data =
        (zw_1p && cpu_dout == 16'h0400) ?
            (cfield[1] ? 16'h0540 : 16'h0600) :
            (cfield[1] ? 16'h0340 : 16'h0400);

    assign subst = player_subst | capsule_subst;
    assign subst_data = player_subst ? player_data : capsule_data;

    // Capsule type shadows (+4 word) for the port-B seed: the
    // 1P type-5 shield capsule keeps its larger compensated
    // extents instead of the generic ones.
    reg [15:0] type0, type1;
    wire [22:0] type0_a = zw_1p ? 23'h0403aa : 23'h04049a;
    wire [22:0] type1_a = zw_1p ? 23'h0403c2 : 23'h0404b2;

    // Port-B seeding: slot 0..1, field 0..3 (RAM offset words).
    reg s_slot;
    reg [1:0] s_field;
    reg s_small;
    wire [13:0] seed0 = zw_1p ? 14'h03b4 : 14'h04a4;
    wire [13:0] seed1 = zw_1p ? 14'h03cc : 14'h04bc;
    assign b_addr = (s_slot ? seed1 : seed0) + {12'd0, s_field};
    wire seed_type5 = zw_1p &&
        ((s_slot ? type1 : type0) == 16'd5);
    assign b_data = !s_small ? (seed_type5 ? 16'h0400 : 16'h0200) :
        seed_type5 ? (s_field[1] ? 16'h0540 : 16'h0600) :
                     (s_field[1] ? 16'h0340 : 16'h0400);

    wire wr_pulse = cpu_cen & ram_word_wr;
    // Spawn completion: last extent field (y-) written stock.
    wire life_start0 = wr_pulse & in_game & is_p0 &
                       pfield == 2'd3 & cpu_dout == 16'h0280;
    wire life_start1 = wr_pulse & in_game & is_p1 &
                       pfield == 2'd3 & cpu_dout == 16'h0280;
    reg in_game_z;

    always @(posedge clk) begin
        in_game_z <= rst ? 1'b0 : in_game;
        if (rst || !en) begin
            active0 <= 0; active1 <= 0;
            type0 <= 0; type1 <= 0;
            b_req <= 0; s_slot <= 0; s_field <= 0; s_small <= 0;
        end else begin
            if (wr_pulse && cpu_a == type0_a) type0 <= cpu_dout;
            if (wr_pulse && cpu_a == type1_a) type1 <= cpu_dout;

            if (life_start0 || life_start1) begin
                if (life_start0) active0 <= setting;
                if (life_start1) active1 <= setting;
                s_small <= setting |
                           (life_start0 ? active1 : active0);
                s_slot <= 0; s_field <= 0; b_req <= 1;
            end else if (in_game_z && !in_game && any_active) begin
                active0 <= 0; active1 <= 0;
                s_small <= 0;
                s_slot <= 0; s_field <= 0; b_req <= 1;
            end

            if (b_req && b_ack) begin
                if (s_field != 2'd3) begin
                    s_field <= s_field + 2'd1;
                end else if (!s_slot) begin
                    s_slot <= 1; s_field <= 0;
                end else begin
                    b_req <= 0; s_slot <= 0; s_field <= 0;
                end
            end
        end
    end
endmodule
