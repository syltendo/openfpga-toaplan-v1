//============================================================================
// hellfire_hitbox -- Hellfire Hitbox (Syl, 2026-12-29).
//
// Normal / Small / Invincible replacing Invincibility (id 6 kept).
// Small status bit 26, Invincible status bit 20, shared with
// Truxton/Fire Shark. Stock ship window measured in Syl's ROMs
// (both sets): player init writes extents x 0600/0600, y 0300/0300
// at struct+0x18 (2P ROM 0x4354, 1P ROM 0x3af0; 7 fractional
// bits, AABB routine ROM 0x2b96), so 24x12 px. Small halves
// each dimension: x 0300/0300, y 0180/0180 = 12x6, applied at
// the next life (init-write substitution), attract stock
// (in_game excludes the demo).
//
// Capsules (pool 0x409b0 2P / 0x40a50 1P, 4 slots stride 0x20,
// spawn extents 0600 on every side, ROM 0x5476 / 0x4abc) are
// compensated by exactly the ship reduction at spawn while a
// Small life is active: x 0900, y 0780, so pickup keeps the
// stock window for either simultaneous player.
//
// Invincible cannot force the DIP towards the game: Hellfire
// reads the DSWB port once at boot and caches it in RAM
// (0x042412 2P / 0x04222c 1P, ROM 0x51e / 0x512), and the death
// check tests bit 6 of the cached byte (ROM 0x446c / 0x3c00).
// So the cached word is shadowed at its boot write and bit 6
// is rewritten through RAM port B while a real game runs with
// Invincible chosen, and cleared again outside it; the boot
// cache itself is never substituted, so the warning screen
// and attract stay stock. The DIP bit is forced 0 in the
// preset (Service Mode mask), like Fire Shark.
// Substitution is a LEVEL, never gated with cpu_cen (Auto Bomb
// hardware lesson).
//============================================================================
module hellfire_hitbox(
    input  wire        clk,
    input  wire        rst,
    input  wire        en,
    input  wire        is_1p,
    input  wire        setting,      // Small, status bit 26
    input  wire        inv_setting,  // Invincible, status bit 20
    input  wire        in_game,
    input  wire        cpu_cen,
    input  wire        ram_word_wr,
    input  wire [22:0] cpu_a,        // word address
    input  wire [15:0] cpu_dout,
    output wire        subst,
    output wire [15:0] subst_data,
    output wire        b_req,
    output wire [13:0] b_addr,
    output wire [15:0] b_data,
    input  wire        b_ack
);
    // Player extent word addresses (struct+0x18..+0x1e).
    wire [22:0] ext0 = is_1p ? 23'h20df4 : 23'h20ea4; // 41be8/41d48
    wire [22:0] ext1 = is_1p ? 23'h20e24 : 23'h20ed4; // 41c48/41da8
    wire is_p0 = cpu_a >= ext0 && cpu_a <= ext0 + 23'd3;
    wire is_p1 = cpu_a >= ext1 && cpu_a <= ext1 + 23'd3;
    wire [1:0] field = cpu_a[1:0]; // extent bases are 4-aligned
    wire stock = field < 2'd2 ? cpu_dout == 16'h0600
                              : cpu_dout == 16'h0300;
    wire player_subst = en & in_game & ram_word_wr & setting &
                        (is_p0 | is_p1) & stock;
    wire [15:0] player_data = field < 2'd2 ? 16'h0300 : 16'h0180;

    reg active0, active1;
    wire any_active = active0 | active1;

    // Capsule pool extent words: base+0xc..+0xf per 0x10-word slot.
    wire [22:0] cap_base = is_1p ? 23'h20528 : 23'h204d8;
    wire [22:0] cap_off = cpu_a - cap_base;
    wire is_cap = cpu_a >= cap_base && cap_off < 23'h40 &&
                  cap_off[3:2] == 2'b11;
    wire capsule_subst = en & in_game & ram_word_wr & any_active &
                         is_cap & cpu_dout == 16'h0600;
    wire [15:0] capsule_data = cap_off[1] ? 16'h0780 : 16'h0900;

    assign subst = player_subst | capsule_subst;
    assign subst_data = player_subst ? player_data : capsule_data;

    // Invincible: shadow the boot-cached DSWB word, rewrite
    // bit 6 through port B (RAM offset word) in a real game.
    wire [22:0] cache_a = is_1p ? 23'h21116 : 23'h21209;
    assign b_addr = is_1p ? 14'h1116 : 14'h1209;
    /* verilator lint_off UNUSEDSIGNAL */
    reg [15:0] shadow; // bit 6 replaced by want on rewrite
    /* verilator lint_on UNUSEDSIGNAL */
    reg shadow_valid, applied;
    wire want = en & inv_setting & in_game;
    assign b_req = shadow_valid & (want != applied);
    assign b_data = {shadow[15:7], want, shadow[5:0]};

    wire wr_pulse = cpu_cen & ram_word_wr;
    always @(posedge clk) begin
        if (rst || !en) begin
            active0 <= 0; active1 <= 0;
            shadow <= 0; shadow_valid <= 0; applied <= 0;
        end else begin
            if (!in_game) begin
                active0 <= 0; active1 <= 0;
            end else begin
                // Life start: latch this player's size on the
                // first extent write of the init sequence.
                if (wr_pulse && is_p0 && field == 2'd0 &&
                    cpu_dout == 16'h0600)
                    active0 <= setting;
                if (wr_pulse && is_p1 && field == 2'd0 &&
                    cpu_dout == 16'h0600)
                    active1 <= setting;
            end
            if (wr_pulse && cpu_a == cache_a) begin
                shadow <= cpu_dout;
                shadow_valid <= 1;
                applied <= cpu_dout[6];
            end else if (b_req && b_ack) begin
                applied <= want;
            end
        end
    end
endmodule
