// Unit test for truxton_autobomb: the real write sequences
// of Syl's truxton.rom -- template copy at each life (header
// 0x081838 = 0x8000, flags 0x08183a = 0, stock 0x081846 = 3),
// collision hit (bset.b #6 on the header byte, ROM 0x1a66 /
// 0x1aa2 / 0x1aea: byte write 0xc0 to the even address),
// bomb fire (bclr.b #3 flags ROM 0x657c, bclr.b #7 header
// ROM 0x65da, subq.w stock ROM 0x65e0, slot header 0x080af8
// set then cleared at ROM 0x6632), bomb capsule (addq.w
// stock ROM 0x6a5e), death (bset.b #5 header ROM 0x519c),
// and the attract demo running the same template copy with
// in_game low. GRACE_FRAMES is shrunk to 3 for the bench;
// the shipped value is 75.
// Run: iverilog -o /tmp/tb_autobomb sim/tb_truxton_autobomb.v \
//        hdl/truxton_autobomb.v && vvp /tmp/tb_autobomb
`timescale 1ns/1ps
module tb_truxton_autobomb;
    reg        clk = 0;
    reg        rst = 1;
    reg        en = 1;
    reg        setting = 0;
    reg        invincible = 0;
    reg        in_game = 0;
    reg        paused = 0;
    reg        vbl = 0;
    reg        cpu_cen = 0;
    reg        ram_wr_uds = 0;
    reg        ram_wr_lds = 0;
    reg  [22:0] cpu_a = 0;
    reg  [15:0] cpu_dout = 0;
    wire       subst;
    wire [15:0] subst_data;
    wire       bomb_req;
    wire [15:0] bomb_data;
    reg        bomb_ack = 0;
    integer errors = 0;

    truxton_autobomb #(.GRACE_FRAMES(8'd3)) dut(
        .clk(clk), .rst(rst), .en(en), .setting(setting),
        .invincible(invincible), .in_game(in_game),
        .paused(paused), .vbl(vbl), .cpu_cen(cpu_cen),
        .ram_wr_uds(ram_wr_uds), .ram_wr_lds(ram_wr_lds),
        .cpu_a(cpu_a), .cpu_dout(cpu_dout),
        .subst(subst), .subst_data(subst_data),
        .bomb_req(bomb_req), .bomb_data(bomb_data),
        .bomb_ack(bomb_ack));

    always #5 clk = ~clk;

    localparam [22:0] HEADER   = 23'h040c1c;  // 0x081838
    localparam [22:0] FLAGS    = 23'h040c1d;  // 0x08183a
    localparam [22:0] STOCK    = 23'h040c23;  // 0x081846
    localparam [22:0] BOMB_HDR = 23'h04057c;  // 0x080af8

    // One CPU write cycle; uds/lds select the byte strobes
    // (byte write to an even address is uds with the byte in
    // cpu_dout[15:8], to an odd address lds / [7:0]).
    task wr(input [22:0] addr, input [15:0] data,
            input uds, input lds,
            input exp_subst, input [255:0] what);
        begin
            // Real timing (hardware bug 2026-12-27: bomb fired
            // but the ship died anyway): fx68k asserts the
            // write strobes while clk_10M is low, and the work
            // RAM is clocked BY clk_10M (clock_a), so it
            // captures ram_data_in on the clk_10M rising edge.
            // subst must therefore be a LEVEL, already up
            // before cpu_cen rises; gating it with cpu_cen
            // makes the substituted byte arrive after the RAM
            // has captured the original hit byte, while the
            // module state (clocked on clk_sys) still queues
            // the bomb -- bomb and death together.
            @(negedge clk);
            cpu_a = addr; cpu_dout = data;
            ram_wr_uds = uds; ram_wr_lds = lds; cpu_cen = 0;
            #1;
            if( subst !== exp_subst ||
                (exp_subst &&
                 subst_data[15:8] !== (data[15:8] & 8'hbf)) ) begin
                errors = errors + 1;
                $display("FAIL %0s: subst=%b data=%h expected %b before cen",
                         what, subst, subst_data, exp_subst);
            end
            cpu_cen = 1;
            #1;
            if( subst !== exp_subst ) begin
                errors = errors + 1;
                $display("FAIL %0s: subst=%b expected %b during cen",
                         what, subst, exp_subst);
            end
            @(posedge clk);
            @(negedge clk);
            ram_wr_uds = 0; ram_wr_lds = 0; cpu_cen = 0;
        end
    endtask

    task word_wr(input [22:0] addr, input [15:0] data,
                 input [255:0] what);
        wr(addr, data, 1, 1, 0, what);
    endtask

    // bset.b #6,(header) -- the fatal contact.
    task hit(input exp_subst, input [255:0] what);
        wr(HEADER, 16'hc000, 1, 0, exp_subst, what);
    endtask

    task frame;
        begin
            @(negedge clk); vbl = 1;
            @(posedge clk); @(negedge clk); vbl = 0;
            @(posedge clk); @(negedge clk);
        end
    endtask

    task check_req(input exp_req, input [255:0] what);
        begin
            #1;
            if( bomb_req !== exp_req ) begin
                errors = errors + 1;
                $display("FAIL %0s: bomb_req=%b expected %b",
                         what, bomb_req, exp_req);
            end
        end
    endtask

    // Wait out the injection delay, check the flags word the
    // port-B write carries, then ack it like toaplan_v1 does.
    task expect_bomb(input [15:0] exp_data, input [255:0] what);
        integer i;
        begin
            for( i = 0; i < 40 && !bomb_req; i = i + 1 )
                @(posedge clk);
            @(negedge clk);
            if( !bomb_req || bomb_data !== exp_data ) begin
                errors = errors + 1;
                $display("FAIL %0s: req=%b data=%h expected %h",
                         what, bomb_req, bomb_data, exp_data);
            end
            bomb_ack = 1;
            @(posedge clk); @(negedge clk); bomb_ack = 0;
            check_req(0, "bomb acked");
        end
    endtask

    // Template copy (each life, continue, alternating turn,
    // and the attract demo): header, flags, stock reset.
    task template_copy;
        begin
            word_wr(HEADER, 16'h8000, "tpl header");
            word_wr(FLAGS, 16'h0000, "tpl flags");
            word_wr(STOCK, 16'd3, "tpl stock 3");
            word_wr(BOMB_HDR, 16'h0000, "tpl slot free");
        end
    endtask

    // The program firing the injected bomb: edge consumed,
    // header active bit cleared, stock decremented, slot set.
    task program_bomb(input [15:0] stock_after);
        begin
            wr(FLAGS, 16'h0000, 0, 1, 0, "bomb edge bclr");
            wr(HEADER, 16'h0000, 1, 0, 0, "bomb header bclr7");
            word_wr(STOCK, stock_after, "bomb stock subq");
            word_wr(BOMB_HDR, 16'h8000, "bomb slot set");
        end
    endtask

    initial begin
        @(posedge clk); @(negedge clk); rst = 0;

        // --- Off (default): stock death, nothing touched ---
        in_game = 1; setting = 0;
        template_copy;
        hit(0, "off: hit passes");
        check_req(0, "off: no bomb");
        // Death handler sets the dying bit; never substituted.
        wr(HEADER, 16'he000, 1, 0, 0, "off: dying passes");

        // --- On, die with bombs: saved, real bomb injected ---
        setting = 1;
        template_copy;
        // Shot edge flag already up: injection must preserve it.
        wr(FLAGS, 16'h0004, 0, 1, 0, "shot edge set");
        hit(1, "on: hit suppressed");
        expect_bomb(16'h000c, "bomb edge + shot preserved");
        program_bomb(2);
        // Neighbouring bullet inside the grace window: free.
        wr(HEADER, 16'h8000, 1, 0, 0, "bomb restores active");
        hit(1, "grace: second hit free");
        check_req(0, "grace: no second bomb");
        // Slot clears (ROM 0x6632), grace runs out (3 frames).
        word_wr(BOMB_HDR, 16'h0000, "slot cleared");
        frame; frame; frame; frame;
        // Next hit after grace consumes the next bomb.
        hit(1, "after grace: hit suppressed");
        expect_bomb(16'h0008, "second bomb injected");
        program_bomb(1);
        wr(HEADER, 16'h8000, 1, 0, 0, "active restored 2");
        word_wr(BOMB_HDR, 16'h0000, "slot cleared 2");
        frame; frame; frame; frame;

        // --- Bomb capsule raises the shadow stock ---
        word_wr(STOCK, 16'd2, "capsule stock 2");
        hit(1, "capsule: hit suppressed");
        expect_bomb(16'h0008, "capsule bomb injected");
        program_bomb(1);
        wr(HEADER, 16'h8000, 1, 0, 0, "active restored 3");
        word_wr(BOMB_HDR, 16'h0000, "slot cleared 3");
        frame; frame; frame; frame;

        // --- Zero bombs: normal death ---
        word_wr(STOCK, 16'd0, "stock 0");
        hit(0, "zero stock: hit passes");
        check_req(0, "zero stock: no bomb");
        wr(HEADER, 16'he000, 1, 0, 0, "zero stock: dying");

        // --- Last bomb: grace still covers at stock 0 ---
        template_copy;
        word_wr(STOCK, 16'd1, "stock 1");
        hit(1, "last bomb: hit suppressed");
        expect_bomb(16'h0008, "last bomb injected");
        program_bomb(0);
        wr(HEADER, 16'h8000, 1, 0, 0, "active restored 4");
        hit(1, "last bomb grace at stock 0");
        check_req(0, "last bomb grace: no bomb");
        word_wr(BOMB_HDR, 16'h0000, "slot cleared 4");
        frame; frame; frame; frame;
        hit(0, "grace over, stock 0: death");

        // --- Manual bomb already out: save, consume nothing ---
        template_copy;
        word_wr(BOMB_HDR, 16'h8000, "manual bomb out");
        hit(1, "bomb out: hit suppressed");
        repeat(30) @(posedge clk);
        @(negedge clk);
        check_req(0, "bomb out: no second injection");
        word_wr(BOMB_HDR, 16'h0000, "manual slot cleared");
        frame; frame; frame; frame;

        // --- Invincibility on: program clears hit, no bomb ---
        template_copy;
        invincible = 1;
        hit(0, "invincible: hit passes to program");
        check_req(0, "invincible: no bomb consumed");
        wr(HEADER, 16'h8000, 1, 0, 0, "invincible bclr hit");
        invincible = 0;

        // --- Attract demo / service / title: untouched ---
        in_game = 0;
        template_copy;
        hit(0, "demo: hit passes");
        check_req(0, "demo: no bomb");
        in_game = 1;

        // --- Alternating P2 turn: same object, same cover ---
        // (Truxton has no simultaneous coop; the template copy
        // at the turn change resets stock and the module
        // covers the active player, like Weapon.)
        template_copy;
        hit(1, "p2 turn: hit suppressed");
        expect_bomb(16'h0008, "p2 turn bomb injected");
        program_bomb(2);
        wr(HEADER, 16'h8000, 1, 0, 0, "p2 active restored");
        word_wr(BOMB_HDR, 16'h0000, "p2 slot cleared");
        frame; frame; frame; frame;

        // --- Pause freezes the grace count ---
        template_copy;
        hit(1, "pause: hit suppressed");
        expect_bomb(16'h0008, "pause bomb injected");
        program_bomb(2);
        wr(HEADER, 16'h8000, 1, 0, 0, "pause active restored");
        word_wr(BOMB_HDR, 16'h0000, "pause slot cleared");
        paused = 1;
        frame; frame; frame; frame; frame;
        hit(1, "pause: grace held");
        check_req(0, "pause: no bomb");
        paused = 0;
        frame; frame; frame; frame;
        word_wr(STOCK, 16'd0, "pause stock 0");
        hit(0, "pause: grace expired after resume");

        // --- Other pcb: nothing happens ---
        en = 0;
        template_copy;
        hit(0, "other pcb: hit passes");
        check_req(0, "other pcb: no bomb");
        en = 1;

        // --- Turning Off mid-grace stops suppression ---
        template_copy;
        hit(1, "off-mid-grace: hit suppressed");
        expect_bomb(16'h0008, "off-mid-grace bomb");
        program_bomb(2);
        wr(HEADER, 16'h8000, 1, 0, 0, "off-mid-grace active");
        word_wr(BOMB_HDR, 16'h0000, "off-mid-grace slot");
        setting = 0;
        @(posedge clk); @(negedge clk);
        hit(0, "off-mid-grace: death again");
        setting = 1;

        if( errors == 0 ) $display("PASS tb_truxton_autobomb");
        else $display("FAIL tb_truxton_autobomb: %0d errors",
                      errors);
        $finish;
    end
endmodule
