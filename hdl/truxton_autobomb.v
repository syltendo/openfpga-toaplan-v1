//============================================================================
// truxton_autobomb -- Truxton Auto Bomb prototype (Syl, 2026-12-27).
//
// Modern autobomb: a hit that would kill the player instead
// fires a real bomb from stock and the player survives. Off by
// default, persistent, status bit 25, right after Invincibility
// in the menu (the Coin A + Coin B -> Coinage merge freed the
// slot). Truxton only in this prototype; the other games keep
// the freed slot free.
//
// Program facts (disassembly of Syl's truxton.rom, see
// SPEC-AUTOBOMB-TRUXTON.md in the candidate package):
//  - Truxton is alternating two-player with a single player
//    object at 0x081820, so there is no simultaneous coop and
//    no per-player stock to keep apart: the module covers
//    whichever player's turn it is, exactly like Weapon.
//  - Object header word 0x081838 (+0x18): bit 15 active /
//    collision-enabled, bit 14 hit, bit 13 dying (byte bits
//    7/6/5). The collision routine (ROM 0x1804) marks a fatal
//    enemy, bullet or boss contact with bset.b #6 on that
//    byte (ROM 0x1a66 / 0x1aa2 / 0x1aea); the player task
//    (ROM 0x5a9a) then calls the death handler (ROM 0x516c),
//    which starts the explosion unless the Test Mode switch
//    is on, in which case it simply clears the hit bit
//    (bclr.b #6, ROM 0x5188) -- the Invincibility path.
//  - There is no terrain collision death in Truxton: the
//    ship is clamped to the playfield (ROM 0x5bbe) and the
//    only writers of the player hit bit are the three
//    object-collision sites above, so every death this
//    module can intercept is an enemy/bullet/boss death.
//    Nothing terrain-like is saved because nothing
//    terrain-like kills.
//  - Bomb stock word 0x081846 (+0x26), 3 at each life
//    (template ROM 0x5e20), +1 per bomb capsule capped at
//    10 (ROM 0x6a54), -1 per bomb fired (ROM 0x65e0).
//  - The bomb button edge is bit 3 of the flags byte
//    0x08183b (+0x1b), set by the player task on a press
//    (ROM 0x5b84) and consumed by the bomb task (ROM
//    0x6574, run after the player task via the pea at ROM
//    0x5a9a): bclr the edge, check stock and a free bomb
//    slot (header 0x080af8), decrement stock, spawn the
//    bomb, play the sound, and clear the player header
//    active bit (ROM 0x65da) so collisions skip the ship
//    while the bomb is out; the bomb update restores it
//    (ROM 0x6714). One bomb at a time: while the slot
//    header is nonzero the bomb task refuses another.
//
// Mechanism, faithful to the program:
//  - Intercept the hit write itself, before the death
//    handler ever sees it: substitute the collision
//    routine's bset #6 byte write with the same byte minus
//    the hit bit -- the exact state the Test Mode path
//    leaves behind. Suppressing only the later dying-bit
//    write (ROM 0x519c) would be too late: the explosion
//    sprite, sound and rank reset already ran in that call.
//  - Then inject the real bomb button edge (flags bit 3)
//    through RAM port B, preserving the rest of the flags
//    word from a write shadow, a few cycles after the hit
//    so the CPU is out of the collision routine. The
//    program fires its own bomb: stock decrement, effect,
//    sound, bullet clear and its own invincibility window
//    are all stock behaviour. If a bomb is already out
//    (slot header nonzero) no second bomb is injected and
//    no stock is consumed; the hit is still suppressed,
//    which is the bomb's own invincibility extended to
//    that one contact.
//  - A grace window (75 frames, about 1.3 s, frozen while
//    paused) suppresses further hit writes for free, so
//    the neighbouring bullet that shared the fatal frame
//    cannot kill the ship before the bomb clears the
//    screen. It starts on the intercepted hit, not on the
//    bomb, so it also covers the injection delay. After
//    it expires the next hit consumes the next bomb.
//  - Guards: real game only (state 5, demo flag clear --
//    the same in_game_real as Invincibility, so attract,
//    demo, title and service are untouched), stock above
//    zero (or grace / bomb already out), and never while
//    Invincibility or the Test Mode DIP is on, since the
//    program then clears the hit itself and no bomb may
//    be consumed. A hit write with the dying bit already
//    set is never substituted. Pause freezes the grace
//    count; a queued injection still lands during pause,
//    so the bomb fires on resume like a pressed button.
//============================================================================
module truxton_autobomb #(
    parameter [7:0] GRACE_FRAMES = 8'd75
)(
    input  wire        clk,
    input  wire        rst,
    input  wire        en,          // pcb == Truxton
    input  wire        setting,     // status bit 25, persistent
    input  wire        invincible,  // Invincibility / Test DIP on
    input  wire        in_game,     // real game, demo excluded
    input  wire        paused,      // menu or R pause: freeze grace
    input  wire        vbl,         // frame tick source
    input  wire        cpu_cen,     // clk_10M pulse
    input  wire        ram_wr_uds,  // RAM write, upper byte strobe
    input  wire        ram_wr_lds,  // RAM write, lower byte strobe
    input  wire [22:0] cpu_a,       // word address, cpu_a[23:1]
    input  wire [15:0] cpu_dout,
    output wire        subst,       // replace this RAM write
    output wire [15:0] subst_data,
    output reg         bomb_req,    // port-B bomb-edge write
    output wire [15:0] bomb_data,
    input  wire        bomb_ack     // port B granted this cycle
);
    // Word addresses (byte address >> 1).
    localparam [22:0] HEADER   = 23'h040c1c;  // 0x081838
    localparam [22:0] FLAGS    = 23'h040c1d;  // 0x08183a
    localparam [22:0] STOCK    = 23'h040c23;  // 0x081846
    localparam [22:0] BOMB_HDR = 23'h04057c;  // 0x080af8

    // Write shadows: the program's own writes are the only
    // source, so stock, flags and slot state can never drift
    // from the game (template copy, capsule, bomb fire and
    // slot clear all pass through here).
    reg [7:0]  header_hi;
    reg [15:0] flags;
    reg [15:0] stock;
    reg [15:0] bomb_hdr;
    reg [7:0]  grace;
    reg [3:0]  delay;       // injection delay after the hit
    reg        vbl_z;

    wire bomb_active  = bomb_hdr != 16'd0;
    wire grace_active = grace != 8'd0;
    wire header_wr    = cpu_cen && ram_wr_uds && cpu_a == HEADER;
    // Substitution is a LEVEL, never gated with cpu_cen
    // (hardware bug 2026-12-27, Syl: the bomb fired but the
    // ship died at the same time). fx68k asserts the write
    // strobes while clk_10M is low and the work RAM is
    // clocked BY clk_10M (clock_a in toaplan_v1), so it
    // captures ram_data_in on the clk_10M rising edge: a
    // cpu_cen-gated subst only rises with that same edge and
    // the substituted byte reaches the RAM data input after
    // the original hit byte was captured, while this
    // module's clk_sys state still queues the bomb. Every
    // other subst in the core is a level for this reason
    // (see fireshark_stage). cpu_cen only pulses the state
    // updates below, once per write.
    wire header_lvl   = ram_wr_uds && cpu_a == HEADER;
    // A fresh fatal contact: hit bit rising, dying bit clear.
    wire hit_rise     = header_lvl && cpu_dout[14] &&
                        !header_hi[6] && !cpu_dout[13];
    wire save         = en && setting && in_game && !invincible &&
                        hit_rise &&
                        (stock != 16'd0 || grace_active ||
                         bomb_active);
    wire save_pulse   = save && cpu_cen;
    assign subst      = save;
    assign subst_data = {cpu_dout[15:8] & 8'hbf, cpu_dout[7:0]};
    // The real bomb button edge, rest of the flags preserved.
    assign bomb_data  = flags | 16'h0008;

    wire frame_tick = vbl && !vbl_z;

    always @(posedge clk) begin
        vbl_z <= rst ? 1'b0 : vbl;
        if (rst || !en) begin
            header_hi <= 8'd0;
            flags     <= 16'd0;
            stock     <= 16'd0;
            bomb_hdr  <= 16'd0;
            grace     <= 8'd0;
            delay     <= 4'd0;
            bomb_req  <= 1'b0;
        end else begin
            // Shadows follow the program's writes; the header
            // shadow records the substituted byte, so a second
            // contact in the same frame is a fresh rise and is
            // suppressed by the grace window, not double-saved.
            if (header_wr)
                header_hi <= save ? (cpu_dout[15:8] & 8'hbf)
                                  : cpu_dout[15:8];
            if (cpu_cen && cpu_a == FLAGS) begin
                if (ram_wr_uds) flags[15:8] <= cpu_dout[15:8];
                if (ram_wr_lds) flags[7:0]  <= cpu_dout[7:0];
            end
            if (cpu_cen && cpu_a == STOCK) begin
                if (ram_wr_uds) stock[15:8] <= cpu_dout[15:8];
                if (ram_wr_lds) stock[7:0]  <= cpu_dout[7:0];
            end
            if (cpu_cen && cpu_a == BOMB_HDR) begin
                if (ram_wr_uds) bomb_hdr[15:8] <= cpu_dout[15:8];
                if (ram_wr_lds) bomb_hdr[7:0]  <= cpu_dout[7:0];
            end

            if (!setting || !in_game) begin
                // Off, attract, demo, title, service, game
                // over: no grace, no queued bomb, ever.
                grace    <= 8'd0;
                delay    <= 4'd0;
                bomb_req <= 1'b0;
            end else begin
                if (save_pulse && !grace_active && !bomb_active &&
                    stock != 16'd0) begin
                    // Fatal hit with stock and no bomb out:
                    // start the grace window and queue the
                    // real bomb edge a few cycles later.
                    grace <= GRACE_FRAMES;
                    delay <= 4'd15;
                end else if (save_pulse && grace_active) begin
                    // Neighbouring bullet inside the window:
                    // suppressed for free, window unchanged.
                end else if (save_pulse && bomb_active) begin
                    // Hit while a bomb is already out (its
                    // active bit restored, slot still busy):
                    // suppress and cover the rest of the bomb
                    // with grace, consume nothing.
                    grace <= GRACE_FRAMES;
                end else if (frame_tick && !paused &&
                             grace_active) begin
                    grace <= grace - 8'd1;
                end

                if (bomb_ack) begin
                    bomb_req    <= 1'b0;
                    flags[3]    <= 1'b1;  // shadow the injection
                end else if (delay != 4'd0) begin
                    delay <= delay - 4'd1;
                    if (delay == 4'd1)
                        bomb_req <= 1'b1;
                end
            end
        end
    end
endmodule
