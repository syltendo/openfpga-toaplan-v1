//============================================================================
// truxton_hitbox -- Truxton Hitbox setting (Syl, 2026-12-27).
//
// Normal / Small / Invincible, replacing the plain Invincibility
// check in the same menu slot (id 20 kept, so a saved Invincibility
// migrates to Invincible at install). Invincible is status bit 20
// (truxton_invincible, unchanged); Small is status bit 26.
//
// Program facts (disassembly of Syl's truxton.rom):
//  - The collision helper (ROM 0x1af0) overlaps two objects from
//    their position words (+4/+6) and four extent words
//    (+8/+a on one axis, +c/+e on the other), all in 8.8 fixed
//    point logical units of 2 screen pixels. The player template
//    (ROM 0x5e20, copied over the player object 0x081820 at every
//    life, ROM 0x5924) carries extents 0500/0680/0580/0580, a
//    22x23-pixel window against a point bullet.
//  - Small substitutes the template copy's extent writes with
//    0264/031c/0280/0280: 10x11 pixels, same centre, the slight
//    vertical asymmetry scaled proportionally. The copy is
//    recognised by its opening writes (+0=0, +2=6100, +4=4400,
//    +6=3c00) as consecutive writes to the player struct --
//    writes elsewhere are ignored, so a VBlank interrupt
//    splitting the copy (multi-phase) cannot disarm it, and
//    a partial sequence expires after ~15 ms -- so a
//    mid-life toggle never shrinks the current
//    life: Small applies at the next respawn or game, exactly
//    like Gradius. Attract (demo flag set, in_game low) keeps
//    the stock window.
//  - Capsule pickup uses the same helper against the eight
//    capsule slots at 0x080500 (stride 0x20, extents
//    0c00/0a00/0c00/0c00 seeded at ROM 0x2f8a), so a smaller
//    ship would also shrink the pickup window. Compensation:
//    while Small is the active life, each capsule extent grows
//    by exactly the player's reduction on the paired side
//    (0f64/0c9c/0f00/0f00), so the pickup window is bit-exact
//    stock. Seeded two ways: substitution of the program's own
//    extent writes while in a real game, and a port-B sequence
//    at every life start (template marker) writing all eight
//    slots compensated or stock, which also covers a capsule
//    init that ran before the real-game state was up and
//    restores stock when the life is Normal/Invincible. When
//    the real game ends, stock is restored so attract pickups
//    stay stock too.
//  - Alternating players share the one player object, so one
//    setting covers both turns. Auto Bomb is untouched: with
//    Small it simply sees fewer fatal contacts; Invincible
//    still suppresses it through truxton_invincible.
//============================================================================
module truxton_hitbox(
    input  wire        clk,
    input  wire        rst,
    input  wire        en,          // pcb == Truxton
    input  wire        setting,     // status bit 26: Small
    input  wire        in_game,     // real game, demo excluded
    input  wire        cpu_cen,     // clk_10M pulse
    input  wire        ram_word_wr, // RAM write, both strobes (level)
    input  wire [22:0] cpu_a,       // word address, cpu_a[23:1]
    input  wire [15:0] cpu_dout,
    output wire        subst,       // replace this RAM write
    output wire [15:0] subst_data,
    output reg         b_req,       // port-B capsule extent sequence
    output wire [13:0] b_addr,
    output wire [15:0] b_data,
    input  wire        b_ack        // port B granted this cycle
);
    // Player object 0x081820 extent words (+8/+a/+c/+e).
    localparam [22:0] P_EXT0 = 23'h040c14;  // 0x081828
    localparam [22:0] P_EXT1 = 23'h040c15;  // 0x08182a
    localparam [22:0] P_EXT2 = 23'h040c16;  // 0x08182c
    localparam [22:0] P_EXT3 = 23'h040c17;  // 0x08182e
    // Template copy opening (+0/+2/+4/+6) and marker (+1c/+1e).
    localparam [22:0] TPL0   = 23'h040c10;  // 0x081820
    localparam [22:0] TPL_PRE  = 23'h040c1e;  // 0x08183c
    localparam [22:0] TPL_MARK = 23'h040c1f;  // 0x08183e
    // Capsule slots 0x080500, stride 0x20 bytes (0x10 words),
    // extents at +8/+a/+c/+e (words +4..+7). RAM offset word
    // base for port B: (0x080500 - 0x080000) >> 1 = 0x0280.
    wire capsule_ext = cpu_a >= 23'h040284 &&
                       cpu_a <= 23'h0402f7 &&
                       cpu_a[3:2] == 2'b01;       // words +4..+7
    // cpu_a for capsule extents: 23'h040284 + slot*0x10 + field
    wire [1:0] cap_field = cpu_a[1:0];

    reg [2:0] copy_seq;   // template opening recognition
    reg       tpl_pre;
    reg [19:0] tpl_age;   // ~15 ms at clk_sys 70 MHz
    wire in_struct = cpu_a >= 23'h040c10 &&
                     cpu_a <= 23'h040c2f;
    reg       active_small;
    reg       in_game_z;
    reg [5:0] seq_idx;    // 0..31 capsule writes, 32 = idle
    reg       seq_small;  // target of the running sequence

    wire wr_pulse = cpu_cen && ram_word_wr;

    // Player extent substitution, only inside the recognised
    // template copy of a real game with Small selected.
    wire player_subst = en && setting && in_game &&
                        copy_seq == 3'd4 && ram_word_wr &&
                        ((cpu_a == P_EXT0 && cpu_dout == 16'h0500) ||
                         (cpu_a == P_EXT1 && cpu_dout == 16'h0680) ||
                         (cpu_a == P_EXT2 && cpu_dout == 16'h0580) ||
                         (cpu_a == P_EXT3 && cpu_dout == 16'h0580));
    wire [15:0] player_data = (cpu_a == P_EXT0) ? 16'h0264 :
                              (cpu_a == P_EXT1) ? 16'h031c :
                                                  16'h0280;
    // Capsule extent substitution while Small is the active
    // life (or is about to be, during the template copy).
    wire cap_stock = (cap_field == 2'd0 && cpu_dout == 16'h0c00) ||
                     (cap_field == 2'd1 && cpu_dout == 16'h0a00) ||
                     (cap_field == 2'd2 && cpu_dout == 16'h0c00) ||
                     (cap_field == 2'd3 && cpu_dout == 16'h0c00);
    wire capsule_subst = en && in_game && ram_word_wr &&
                         capsule_ext && cap_stock &&
                         (active_small || (setting && copy_seq != 3'd0));
    wire [15:0] capsule_data = (cap_field == 2'd0) ? 16'h0f64 :
                               (cap_field == 2'd1) ? 16'h0c9c :
                                                     16'h0f00;
    // Substitution is a LEVEL, never gated with cpu_cen (the
    // Auto Bomb hardware lesson): the RAM captures on the
    // clk_10M edge the strobes precede.
    assign subst = player_subst || capsule_subst;
    assign subst_data = player_subst ? player_data : capsule_data;

    // Port-B sequence: eight slots x four extents.
    // Slot stride is 0x10 words: addr = base + slot*16 + field.
    assign b_addr = 14'h0284 + {4'd0, seq_idx[5:2], 4'd0} +
                    {12'd0, seq_idx[1:0]};
    assign b_data = !seq_small ? ((seq_idx[1:0] == 2'd1) ? 16'h0a00
                                                         : 16'h0c00) :
                    (seq_idx[1:0] == 2'd0) ? 16'h0f64 :
                    (seq_idx[1:0] == 2'd1) ? 16'h0c9c : 16'h0f00;

    always @(posedge clk) begin
        in_game_z <= rst ? 1'b0 : in_game;
        if (rst || !en) begin
            copy_seq     <= 3'd0;
            tpl_pre      <= 1'b0;
            tpl_age      <= 20'd0;
            active_small <= 1'b0;
            seq_idx      <= 6'd32;
            seq_small    <= 1'b0;
            b_req        <= 1'b0;
        end else begin
            // Template copy recognition: the four opening
            // writes in order, consecutive on the struct,
            // arm the extent substitution; writes elsewhere
            // (interrupt between copy phases) are ignored,
            // an unexpected struct write disarms, and a
            // partial sequence expires after ~15 ms.
            if ((copy_seq != 3'd0 || tpl_pre) &&
                !(wr_pulse && in_struct)) begin
                if (tpl_age == 20'hfffff) begin
                    copy_seq <= 3'd0;
                    tpl_pre  <= 1'b0;
                    tpl_age  <= 20'd0;
                end else
                    tpl_age <= tpl_age + 20'd1;
            end
            if (wr_pulse && in_struct) begin
                tpl_age <= 20'd0;
                case (copy_seq)
                3'd0: copy_seq <= (cpu_a == TPL0 &&
                                   cpu_dout == 16'h0000) ? 3'd1 : 3'd0;
                3'd1: copy_seq <= (cpu_a == TPL0 + 23'd1 &&
                                   cpu_dout == 16'h6100) ? 3'd2 : 3'd0;
                3'd2: copy_seq <= (cpu_a == TPL0 + 23'd2 &&
                                   cpu_dout == 16'h4400) ? 3'd3 : 3'd0;
                3'd3: copy_seq <= (cpu_a == TPL0 + 23'd3 &&
                                   cpu_dout == 16'h3c00) ? 3'd4 : 3'd0;
                default: copy_seq <= (cpu_a >= P_EXT0 &&
                                      cpu_a <= P_EXT3) ? 3'd4 : 3'd0;
                endcase
                // Life-start marker: latch the active size and
                // seed every capsule slot for this life.
                tpl_pre <= (cpu_a == TPL_PRE && cpu_dout == 16'h0000);
                if (in_game && tpl_pre && cpu_a == TPL_MARK &&
                    cpu_dout == 16'h03f0) begin
                    active_small <= setting;
                    seq_small    <= setting;
                    seq_idx      <= 6'd0;
                    b_req        <= 1'b1;
                end
            end
            // Real game ended: restore stock capsule extents
            // so attract pickups stay stock.
            if (in_game_z && !in_game && active_small) begin
                active_small <= 1'b0;
                seq_small    <= 1'b0;
                seq_idx      <= 6'd0;
                b_req        <= 1'b1;
            end
            if (b_req && b_ack) begin
                if (seq_idx == 6'd31) begin
                    seq_idx <= 6'd32;
                    b_req   <= 1'b0;
                end else
                    seq_idx <= seq_idx + 6'd1;
            end
        end
    end
endmodule
