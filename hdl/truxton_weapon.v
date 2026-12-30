//============================================================================
// truxton_weapon -- Truxton Weapon setting (Syl, 2026-12-26).
//
// A non-persistent menu list (free status bits 22:21):
// Original (default, the core touches nothing), Red - Power
// Shot, Green - Truxton Beam, Blue - Thunder Laser. Truxton
// is alternating two-player with a single player object at
// 0x081820, so one setting covers whichever player's turn it
// is; there is no per-player weapon state to keep apart.
//
// Program facts (disassembly of Syl's truxton.rom, see
// TRUXTON-WEAPON-SWITCH-FEASIBILITY-20261226.md):
//  - Pending weapon word 0x081840, active weapon 0x081842,
//    power level 0x081844. Encoding: 0 red, 8 green,
//    0x10 blue. A capsule pickup writes only the pending
//    word (ROM 0x6a70/0x6a9a/0x6ac8); the program then does
//    the switch itself -- delayed for blue until the shots
//    in flight are gone (ROM 0x611c), immediate with homing
//    cleanup when leaving blue (ROM 0x64b6) -- and never
//    touches the power level or the side options.
//  - Every life starts by copying a 64-byte template
//    (ROM 0x5e20) over the player object (ROM 0x5924, in
//    the launch task ROM 0x58ea), resetting pending, active
//    and power to 0. The demo runs the same copy, then
//    overwrites the weapon with a random value (ROM 0x594a)
//    -- the demo flag already snooped for Invincibility
//    tells the two apart.
//
// Two paths, both faithful to the program:
//  - Live switch: when the setting changes during a real
//    game, write the pending word once through RAM port B,
//    exactly what a pickup writes. The game is paused with
//    the menu open, so the program sees the new pending
//    weapon on resume and switches by its own paths, power
//    level preserved, ship colour updated by the program
//    (ROM 0x5c96), and the blue smart-Turbo detector follows
//    the active word as after a pickup. No pickup jingle.
//    Changing the setting outside a real game writes
//    nothing; selecting Original cancels a queued write.
//  - Each life: substitute the template copy's pending and
//    active zero writes with the chosen weapon, so every
//    respawn, continue and alternating turn starts with it
//    at power level 1 (the template still zeroes the power
//    word). The copy is recognised by its distinctive
//    +0x1c/+0x1e template words (0, then 0x03f0) as
//    consecutive writes to the player struct, followed by
//    the pending/active long as the next struct writes, so
//    a red capsule pickup clearing the pending word in
//    play is never substituted and capsules keep working
//    normally. Writes outside the struct are ignored, not
//    disarming: the copy loop can be split by a VBlank
//    interrupt whose handler writes RAM elsewhere
//    (multi-phase copy), and the old any-write-disarms
//    recogniser then missed the respawn substitution.
//    A partial sequence expires after ~15 ms so a stale
//    arm can never complete much later in play.
//    Original never substitutes: stock behaviour.
//============================================================================
module truxton_weapon(
    input  wire        clk,
    input  wire        rst,
    input  wire        en,          // pcb == Truxton
    input  wire [1:0]  setting,     // status[22:21], 0 = Original
    input  wire        in_game,     // real game, demo excluded
    input  wire        cpu_cen,     // clk_10M pulse
    input  wire        ram_word_wr, // RAM write, both strobes
    input  wire [22:0] cpu_a,       // word address, cpu_a[23:1]
    input  wire [15:0] cpu_dout,
    output wire        subst,       // replace this RAM write
    output wire [15:0] subst_data,
    output reg         live_req,    // port-B pending-weapon write
    output reg  [15:0] live_data,
    input  wire        live_ack     // port B granted this cycle
);
    // Word addresses (byte address >> 1), player object
    // 0x081820: +0x1e template marker, +0x20 pending,
    // +0x22 active.
    localparam [22:0] TPL_PRE  = 23'h040c1e;  // 0x08183c
    localparam [22:0] TPL_MARK = 23'h040c1f;  // 0x08183e
    localparam [22:0] PENDING  = 23'h040c20;  // 0x081840
    localparam [22:0] ACTIVE   = 23'h040c21;  // 0x081842

    wire [15:0] weapon_val = (setting == 2'd2) ? 16'd8 :
                             (setting == 2'd3) ? 16'h0010 :
                                                 16'd0;

    // Player struct word range 0x081820..0x08185f.
    wire in_struct = cpu_a >= 23'h040c10 &&
                     cpu_a <= 23'h040c2f;
    reg [1:0] tpl_seq;   // 1 saw +1c, 2 armed pending, 3 armed active
    reg [19:0] tpl_age;  // ~15 ms at clk_sys 70 MHz
    wire subst_raw = en && setting != 2'd0 && in_game &&
                   ram_word_wr && cpu_dout == 16'd0 &&
                   ((tpl_seq == 2'd2 && cpu_a == PENDING) ||
                    (tpl_seq == 2'd3 && cpu_a == ACTIVE));
    // Hold the substitution for the whole CPU write cycle
    // (Syl hardware 2026-12-30: respawn always base weapon).
    // The recogniser advances tpl_seq on the first cpu_cen
    // sample of the substituted write, which dropped subst
    // before the work RAM capture edges later in the bus
    // cycle, so RAM captured the program's zero. The hold
    // sets on that same edge, is address-matched, and dies
    // with the write strobe (Auto Bomb level lesson).
    reg hold;
    reg [22:0] hold_a;
    assign subst = subst_raw ||
                   (hold && en && setting != 2'd0 && in_game &&
                    ram_word_wr && cpu_a == hold_a &&
                    cpu_dout == 16'd0);
    assign subst_data = weapon_val;

    // Sample each bus write once: the strobe stays up
    // across several cpu_cen pulses, and re-sampling the
    // marker write would disarm the recogniser before the
    // pending write arrives (2026-12-30).
    reg wr_seen;
    wire wr_new = cpu_cen && ram_word_wr && !wr_seen;
    reg [1:0] prev_setting;
    wire setting_changed = setting != prev_setting;

    always @(posedge clk) begin
        if (rst || !en) begin
            tpl_seq      <= 2'd0;
            tpl_age      <= 20'd0;
            hold         <= 1'b0;
            hold_a       <= 23'd0;
            wr_seen      <= 1'b0;
            live_req     <= 1'b0;
            live_data    <= 16'd0;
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

            // Template-copy recognition, struct-consecutive:
            // +0x1c zero, +0x1e marker (0x03f0), pending,
            // active, each the next write to the struct.
            // Writes elsewhere (interrupt handler between
            // copy phases) are ignored; an unexpected struct
            // write or a ~15 ms stall disarms.
            if (tpl_seq != 2'd0) begin
                if (tpl_age == 20'hfffff) begin
                    tpl_seq <= 2'd0;
                    tpl_age <= 20'd0;
                end else
                    tpl_age <= tpl_age + 20'd1;
            end
            if (wr_new && in_struct) begin
                tpl_age <= 20'd0;
                case (tpl_seq)
                2'd0: tpl_seq <= (cpu_a == TPL_PRE &&
                                  cpu_dout == 16'd0) ?
                                 2'd1 : 2'd0;
                2'd1: tpl_seq <= (cpu_a == TPL_MARK &&
                                  cpu_dout == 16'h03f0) ?
                                 2'd2 : 2'd0;
                2'd2: tpl_seq <= (cpu_a == PENDING &&
                                  cpu_dout == 16'd0) ?
                                 2'd3 : 2'd0;
                default: tpl_seq <= 2'd0;
                endcase
            end

            // Live switch request, arbitrated with the Start
            // Stage port-B sequencer in toaplan_v1.
            if (live_ack)
                live_req <= 1'b0;
            if (setting_changed) begin
                if (in_game && setting != 2'd0) begin
                    live_req  <= 1'b1;
                    live_data <= weapon_val;
                end else if (setting == 2'd0) begin
                    live_req <= 1'b0;   // back to Original cancels
                end
            end
        end
    end
endmodule
