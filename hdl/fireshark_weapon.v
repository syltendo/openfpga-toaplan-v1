//============================================================================
// fireshark_weapon -- Fire Shark family Weapon Select
// (Syl, 2026-12-30), mirroring Truxton's Weapon Select.
//
// A non-persistent menu list on the same free status bits
// 22:21 as Truxton (pcb-gated, so the two never interact):
// Original (default, the core touches nothing), Blue -
// Spread Shot, Green - Beam, Red - Fire. Fire Shark is
// simultaneous two-player, so one setting covers both
// players, like Hitbox; Same! Same! Same! 1P is alternating
// with its shifted single struct.
//
// Program facts (Syl's ROMs, all five sets; smart-Turbo
// report FIRESHARK-SMART-TURBO-20261225.md and the player
// templates at ROM 0x384a/0x38aa main set):
//  - Player structs 0x60 bytes at 0x0c16c2 (P1) and
//    0x0c1722 (P2) in the 2P sets, 0x0c12c2 in the 1P set.
//  - Struct offset 0x20 is the pending weapon (a capsule
//    pickup writes 0 blue, 8 green, 0x10 red), 0x22 the
//    active dispatch state (weapon, or weapon+4 while no
//    salvo is being spawned), 0x24 the power level. The
//    program switches by its own paths from the pending
//    word, delayed while leaving red, and never touches
//    the power level: writing pending is exactly a pickup.
//  - Every life copies a 0x60-byte template over the
//    struct, resetting pending, active and power to 0
//    (words 16, 17, 18 of the template). The copy opens
//    with the distinctive words the Hitbox module already
//    recognises (0030/0220, b1c2/6182, f600, 3200/3c00)
//    and then writes the struct in ascending word order.
//
// Two paths, both faithful to the program:
//  - Live switch: when the setting changes during a real
//    game, write each player's pending word once through
//    RAM port B, exactly what a pickup writes. The game
//    is paused with the menu open, so the program sees
//    the new pending weapon on resume and switches by
//    its own paths, power level preserved, and the smart
//    Turbo red detector follows the active word as after
//    a pickup. Both structs get the same value, so the
//    in-place struct swap while player 2 is processed
//    cannot mix owners. No pickup jingle. Changing the
//    setting outside a real game writes nothing;
//    selecting Original cancels a queued write.
//  - Each life: substitute the template copy's pending
//    and active zero writes with the chosen weapon, so
//    every respawn, continue, join and alternating turn
//    starts with it at power level 1 (the template still
//    zeroes the power word). Recognition needs the
//    template opening plus strictly ascending struct
//    writes up to the weapon words, so a capsule pickup
//    clearing the pending word in play is never
//    substituted and capsules keep working normally.
//    Original never substitutes: stock behaviour, and
//    the attract demo (in_game low) is untouched.
//============================================================================
module fireshark_weapon(
    input  wire        clk,
    input  wire        rst,
    input  wire        en,          // pcb == Fire Shark
    input  wire        fs_1p,       // Same! 1P shifted struct
    input  wire [1:0]  setting,     // status[22:21], 0 = Original
    input  wire        in_game,     // real game, demo excluded
    input  wire        cpu_cen,     // clk_10M pulse
    input  wire        ram_word_wr, // RAM write, both strobes
    input  wire [22:0] cpu_a,       // word address, cpu_a[23:1]
    input  wire [15:0] cpu_dout,
    output wire        subst,       // replace this RAM write
    output wire [15:0] subst_data,
    output reg         b_req,       // port-B pending writes
    output wire [13:0] b_addr,
    output wire [15:0] b_data,
    input  wire        b_ack        // port B granted this cycle
);
    // Struct bases (word addresses) and pending-word
    // port-B offsets (RAM base 0x0c0000, word offset).
    wire [22:0] base0 = fs_1p ? 23'h060961 : 23'h060b61;
    wire [22:0] base1 = 23'h060b91;
    wire is_p0 = cpu_a >= base0 && cpu_a <= base0 + 23'd17;
    wire is_p1 = !fs_1p && cpu_a >= base1 &&
                 cpu_a <= base1 + 23'd17;
    wire [4:0] field = is_p0 ? (cpu_a - base0) :
                              (cpu_a - base1);

    wire [15:0] weapon_val = (setting == 2'd2) ? 16'd8 :
                             (setting == 2'd3) ? 16'h0010 :
                                                 16'd0;

    // Template-copy recognition per player: opening words
    // (same sequence as fireshark_hitbox), then strictly
    // ascending fields through the weapon words 16/17.
    reg [4:0] seq0, seq1;   // next expected field, 31 = idle
    reg [19:0] age0, age1;  // ~15 ms stale-sequence expiry
    function [4:0] next_seq;
        input [4:0] seq;
        input [4:0] f;
        input [15:0] d;
        begin
            case (seq)
            5'd31: next_seq = (f == 5'd0 &&
                        (d == 16'h0030 || d == 16'h0220)) ?
                        5'd1 : 5'd31;
            5'd1: next_seq = (f == 5'd1 &&
                        (d == 16'hb1c2 || d == 16'h6182)) ?
                        5'd2 : 5'd31;
            5'd2: next_seq = (f == 5'd2 &&
                        d == 16'hf600) ? 5'd3 : 5'd31;
            5'd3: next_seq = (f == 5'd3 &&
                        (d == 16'h3200 || d == 16'h3c00)) ?
                        5'd4 : 5'd31;
            default: next_seq = (f == seq && seq < 5'd17) ?
                        seq + 5'd1 : 5'd31;
            endcase
        end
    endfunction

    wire armed0 = seq0 == 5'd16 || seq0 == 5'd17;
    wire armed1 = seq1 == 5'd16 || seq1 == 5'd17;
    wire subst_raw = en && setting != 2'd0 && in_game &&
                   ram_word_wr && cpu_dout == 16'd0 &&
                   ((armed0 && is_p0 && field == seq0) ||
                    (armed1 && is_p1 && field == seq1));
    // Hold the substitution for the whole CPU write cycle
    // (Syl hardware 2026-12-30: respawn always base weapon,
    // same flaw as truxton_weapon): the recogniser advances
    // seq on the first cpu_cen sample of the substituted
    // write, dropping subst before the work RAM capture
    // edges later in the bus cycle. Address-matched hold,
    // dies with the write strobe.
    reg hold;
    reg [22:0] hold_a;
    assign subst = subst_raw ||
                   (hold && en && setting != 2'd0 && in_game &&
                    ram_word_wr && cpu_a == hold_a &&
                    cpu_dout == 16'd0);
    assign subst_data = weapon_val;

    // Live switch sequencer: pending word of player 1,
    // then player 2 (2P sets only).
    reg        live_p2;
    reg [15:0] live_data;
    assign b_addr = live_p2 ? 14'h0ba1 :
                    (fs_1p ? 14'h0971 : 14'h0b71);
    assign b_data = live_data;

    // Sample each bus write once (see truxton_weapon):
    // re-sampling a template write across cpu_cen pulses
    // would advance/disarm the recogniser mid-copy.
    reg wr_seen;
    wire wr_new = cpu_cen && ram_word_wr && !wr_seen;
    reg [1:0] prev_setting;
    wire setting_changed = setting != prev_setting;
    wire wr_pulse = wr_new;

    always @(posedge clk) begin
        if (rst || !en) begin
            seq0 <= 5'd31;
            seq1 <= 5'd31;
            age0 <= 20'd0;
            age1 <= 20'd0;
            hold <= 1'b0;
            hold_a <= 23'd0;
            wr_seen <= 1'b0;
            b_req <= 1'b0;
            live_p2 <= 1'b0;
            live_data <= 16'd0;
            prev_setting <= setting;
        end else begin
            prev_setting <= setting;
            if (!ram_word_wr) begin
                hold <= 1'b0;
                wr_seen <= 1'b0;
            end else if (cpu_cen)
                wr_seen <= 1'b1;
            if (subst_raw && wr_new) begin
                hold   <= 1'b1;
                hold_a <= cpu_a;
            end
            // Struct-consecutive recognition: writes
            // elsewhere (interrupt splitting the copy into
            // phases) are ignored; a partial sequence
            // expires after ~15 ms.
            if (wr_pulse && is_p0) begin
                seq0 <= next_seq(seq0, field, cpu_dout);
                age0 <= 20'd0;
            end else if (seq0 != 5'd31) begin
                if (age0 == 20'hfffff) begin
                    seq0 <= 5'd31; age0 <= 20'd0;
                end else age0 <= age0 + 20'd1;
            end
            if (wr_pulse && is_p1) begin
                seq1 <= next_seq(seq1, field, cpu_dout);
                age1 <= 20'd0;
            end else if (seq1 != 5'd31) begin
                if (age1 == 20'hfffff) begin
                    seq1 <= 5'd31; age1 <= 20'd0;
                end else age1 <= age1 + 20'd1;
            end

            if (b_req && b_ack) begin
                if (!live_p2 && !fs_1p)
                    live_p2 <= 1'b1;   // second pending write
                else begin
                    b_req <= 1'b0;
                    live_p2 <= 1'b0;
                end
            end
            if (setting_changed) begin
                if (in_game && setting != 2'd0) begin
                    b_req <= 1'b1;
                    live_p2 <= 1'b0;
                    live_data <= weapon_val;
                end else if (setting == 2'd0) begin
                    b_req <= 1'b0;   // back to Original cancels
                    live_p2 <= 1'b0;
                end
            end
        end
    end
endmodule
