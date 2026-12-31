//============================================================================
// toaplan_speed -- Ship / Plane Speed (Syl, 2026-12-31).
//
// Persistent live multiplier, Original (default) / +25% /
// +50%, on free status bits 29:28, applied to the current
// movement speed with speed capsules included. Only games
// with a speed power-up carry the setting: Truxton, Zero
// Wing and Hellfire (Ship Speed) and the Fire Shark family
// (Plane Speed). Out Zone was evaluated and isolated: it
// has no scalar speed field, only a single boolean +50%
// boots item, and scaling its position deltas would need
// triple substitution (position, push-scroll word and
// velocity copy) with silent-corruption failure modes --
// its own prototype if Syl wants Player Speed later.
// Vimana, Demon's World and Rally Bike have no speed
// power-up and are excluded; their uncovered status bits
// leak 1s (setting 3), decoded as Original here and
// pcb-gated besides.
//
// Mechanism (disassembly of Syl's ROMs, 2026-12-30/31):
// every game here moves the player with a direction field
// plus a scalar speed field, so scaling the scalar scales
// every direction proportionally and keeps the diagonal
// normalisation exact. Two placements, by how the program
// owns the field:
//
// Truxton / Fire Shark rewrite the effective speed word
// (+0x10) from the base speed every frame, so substituting
// that write is live by construction and the base/capsule
// ladder in RAM is never touched. A port-B rewrite of the
// shadowed stock value on a setting change makes the new
// speed apply the same frame instead of the next; stock is
// restored when the real game ends.
//
// Zero Wing / Hellfire keep the speed in the player struct
// (+0x06: spawn writes it absolute, a speed capsule does a
// read-modify-write addq after a cap compare, and capsule
// type selection reads it too). Scaling the stored value
// would compound on every capsule and truncate the ladder
// at the cap, so RAM stays stock always and only the
// movement routine's read of the field is scaled: an arm
// register snoops the instruction fetch of the movement
// move.w $6(a6),d0 (Zero Wing ROM 0x5946 2P / 0x520a 1P,
// Hellfire ROM 0x6ea6 2P / 0x643a 1P), holds through the
// extension fetch, and substitutes the following RAM read
// when it addresses a player speed word. Enemy movement
// through the same routine reads a non-player address and
// stays stock; capsule cap/addq/type reads are never
// armed and stay stock, so the ladder, cap and type
// selection are exact. No shadow, no port B, no restore:
// a setting change is live at the next movement read, and
// attract is stock twice over (in_game gate, RAM never
// scaled; Zero Wing's demo speed 24 is untouched). In the
// 1P sets the second struct address is object pool, not a
// player, and is never matched.
//
// Rounding: +25% floors, +50% rounds to nearest, so the
// evaluated base speeds land exactly: Truxton 13-16 ->
// 16-20 / 20-24, Fire Shark 18 -> 22 / 27, Same! 16 ->
// 20 / 24, Zero Wing 20 -> 25 / 30, Hellfire 16 -> 20 /
// 24. Substitution is a LEVEL, never gated with cpu_cen
// (the Auto Bomb hardware lesson); shadows and the arm
// register sample each bus cycle once.
//============================================================================
module toaplan_speed(
    input  wire        clk,
    input  wire        rst,
    input  wire [3:0]  pcb,
    input  wire        fs_1p,       // Same! 1P shifted struct
    input  wire        zw_1p,       // Zero Wing 1P set
    input  wire        hf_1p,       // Hellfire 1P set
    input  wire [1:0]  setting,     // status[29:28], 3 = Original
    input  wire        in_game,     // real game, demo excluded
    input  wire        cpu_cen,     // clk_10M pulse
    input  wire        ram_word_wr, // RAM write, both strobes (level)
    input  wire        prog_rom_cs, // program ROM fetch cycle
    input  wire        ram_cs,
    input  wire        cpu_rw,      // 1 = read
    input  wire        cpu_as_n,    // address strobe, active low
    input  wire [22:0] cpu_a,       // word address, cpu_a[23:1]
    input  wire [15:0] cpu_dout,
    input  wire [15:0] ram_dout,
    output wire        subst,       // replace this RAM write
    output wire [15:0] subst_data,
    output wire        rd_subst,    // replace this RAM read data
    output wire [15:0] rd_data,
    output reg         b_req,       // port-B live/restore sequence
    output wire [13:0] b_addr,
    output wire [15:0] b_data,
    input  wire        b_ack        // port B granted this cycle
);
    // PCB ids (toaplan_v1 localparams).
    wire is_zw = pcb == 4'd0;
    wire is_hf = pcb == 4'd3;
    wire is_tx = pcb == 4'd4;
    wire is_fs = pcb == 4'd5;
    wire wr_en = is_tx | is_fs;     // write substitution games
    wire rd_en = is_zw | is_hf;     // read substitution games

    // Player speed-field word addresses.
    // Truxton: single alternating object 0x081820 + 0x10.
    // Fire Shark: structs 0x0c16c2 / 0x0c1722 (1P 0x0c12c2)
    //   + 0x10. Zero Wing: 0x080000 / 0x080030 + 0x06 (1P:
    //   first struct only, the second address is pool).
    // Hellfire: structs 0x041d30 / 0x041d90 (1P 0x041bd0
    //   only) + 0x06.
    wire [22:0] addr0 = is_tx ? 23'h040c18 :
                        is_fs ? (fs_1p ? 23'h060969 : 23'h060b69) :
                        is_zw ? 23'h040003 :
                        is_hf ? (hf_1p ? 23'h20deb : 23'h20e9b) :
                                23'h7fffff;  // unmatched
    wire [22:0] addr1 = is_fs ? 23'h060b99 :
                        is_zw ? 23'h04001b :
                        is_hf ? 23'h20ecb :
                                23'h7ffffe;
    wire has_p1 = is_fs ? !fs_1p :
                  is_zw ? !zw_1p :
                  is_hf ? !hf_1p : 1'b0;
    wire hit0 = cpu_a == addr0;
    wire hit1 = has_p1 && cpu_a == addr1;

    // Plausible scalar speeds only: every stock/capsule value
    // in these games sits well inside 1..96, so a template
    // clear (0) or an unrelated packed word is never scaled.
    wire plausible_wr = cpu_dout >= 16'd1 && cpu_dout <= 16'd96;
    wire plausible_rd = ram_dout >= 16'd1 && ram_dout <= 16'd96;
    wire speed_on = setting == 2'd1 || setting == 2'd2;

    function [15:0] scale;
        input [15:0] v;
        input [1:0]  s;
        begin
            case (s)
            // +25% floors (18 -> 22), +50% rounds to
            // nearest (13 -> 20): the evaluated values.
            2'd1: scale = v + {2'b00, v[15:2]};
            2'd2: scale = v + {1'b0, v[15:1]} +
                          {15'd0, v[0]};
            default: scale = v;
            endcase
        end
    endfunction

    // Truxton / Fire Shark write substitution.
    assign subst = wr_en && in_game && ram_word_wr &&
                   plausible_wr && speed_on && (hit0 || hit1);
    assign subst_data = scale(cpu_dout, setting);

    // Zero Wing / Hellfire movement-read substitution.
    // Movement opcode word addresses (ROM byte PC >> 1).
    wire [22:0] move_pc = is_zw ? (zw_1p ? 23'h002905
                                         : 23'h002ca3) :
                          is_hf ? (hf_1p ? 23'h00321d
                                         : 23'h003753) :
                                  23'h7fffff;
    wire fetch = prog_rom_cs && cpu_rw && !cpu_as_n;
    wire opcode_hit = rd_en && fetch && cpu_a == move_pc;
    wire ext_hit = rd_en && fetch && cpu_a == move_pc + 23'd1;
    wire operand_rd = ram_cs && cpu_rw && !cpu_as_n &&
                      (hit0 || hit1);
    reg        armed;
    reg        seen_operand;
    reg [7:0]  arm_age;
    assign rd_subst = rd_en && armed && operand_rd && in_game &&
                      speed_on && plausible_rd;
    assign rd_data = scale(ram_dout, setting);

    // Stock shadows (write games only): last stock value the
    // program itself wrote per player, sampled once per bus
    // write, for the port-B live/restore sequence.
    reg [15:0] stock0, stock1;
    reg        valid0, valid1;
    reg        wr_seen;
    wire wr_new = cpu_cen && ram_word_wr && !wr_seen;

    // Port-B sequence: player 0 then player 1 (where the
    // game has a second struct), writing the shadow scaled
    // by the latched setting (0 = restore stock at game
    // end). The field is rewritten every frame anyway; this
    // only makes a setting change apply the same frame.
    reg        seq_p1;
    reg        seq_second;  // a player-1 write follows
    reg [1:0]  seq_setting;
    wire [13:0] seq_addr = seq_p1 ? addr1[13:0] : addr0[13:0];
    // RAM offset word for port B: every game RAM base
    // (Truxton 0x080000, Fire Shark 0x0c0000) is
    // 0x8000-word aligned, so the offset is simply the low
    // 14 bits of the word address.
    assign b_addr = seq_addr;
    assign b_data = scale(seq_p1 ? stock1 : stock0, seq_setting);

    reg [1:0] prev_setting;
    reg       in_game_z;
    wire setting_changed = setting != prev_setting;

    always @(posedge clk) begin
        if (rst) begin
            stock0 <= 16'd0; stock1 <= 16'd0;
            valid0 <= 1'b0;  valid1 <= 1'b0;
            wr_seen <= 1'b0;
            armed <= 1'b0; seen_operand <= 1'b0; arm_age <= 8'd0;
            b_req <= 1'b0; seq_p1 <= 1'b0; seq_second <= 1'b0;
            seq_setting <= 2'd0;
            prev_setting <= setting;
            in_game_z <= 1'b0;
        end else begin
            prev_setting <= setting;
            in_game_z <= in_game;
            if (!ram_word_wr)
                wr_seen <= 1'b0;
            else if (cpu_cen)
                wr_seen <= 1'b1;
            if (!wr_en || !in_game) begin
                if (!in_game) begin
                    valid0 <= 1'b0;
                    valid1 <= 1'b0;
                end
            end else if (wr_new && plausible_wr) begin
                if (hit0) begin
                    stock0 <= cpu_dout;
                    valid0 <= 1'b1;
                end
                if (hit1) begin
                    stock1 <= cpu_dout;
                    valid1 <= 1'b1;
                end
            end
            // Movement-read arm: set on the opcode fetch,
            // hold through the extension fetch and the whole
            // operand read cycle (cpu_din re-samples every
            // clk_10M pulse, so the level must outlast the
            // cycle), clear on the next fetch, a write cycle
            // or timeout. Sampled on cpu_cen, aligned with
            // the cpu_din register.
            if (cpu_cen) begin
                if (opcode_hit) begin
                    armed <= 1'b1;
                    seen_operand <= 1'b0;
                    arm_age <= 8'd0;
                end else if (armed) begin
                    if (operand_rd)
                        seen_operand <= 1'b1;
                    else if (seen_operand || !cpu_rw ||
                             (fetch && !ext_hit) ||
                             arm_age == 8'hff) begin
                        armed <= 1'b0;
                        seen_operand <= 1'b0;
                    end else
                        arm_age <= arm_age + 8'd1;
                end
            end
            // Live change in a real game, or restore stock
            // when the real game ends (write games only). A
            // queued sequence is restarted with the newest
            // setting.
            if (wr_en && setting_changed && in_game &&
                (valid0 || valid1)) begin
                seq_setting <= setting;
                seq_p1 <= !valid0;
                seq_second <= valid0 && has_p1 && valid1;
                b_req <= 1'b1;
            end else if (wr_en && in_game_z && !in_game &&
                         speed_on && (valid0 || valid1)) begin
                seq_setting <= 2'd0;
                seq_p1 <= !valid0;
                seq_second <= valid0 && has_p1 && valid1;
                b_req <= 1'b1;
            end else if (b_req && b_ack) begin
                if (!seq_p1 && seq_second) begin
                    seq_p1 <= 1'b1;
                    seq_second <= 1'b0;
                end else begin
                    b_req <= 1'b0;
                    seq_p1 <= 1'b0;
                end
            end
        end
    end
endmodule
