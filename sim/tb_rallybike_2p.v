// tb_rallybike_2p -- Rally Bike 2P Controls Shared/Dual
// (Syl hardware, 2026-12-29: both docked pads controlled
// each alternating player). The program ORs both ports in
// Upright, so the gate must zero the inactive pad's
// directions/buttons while Coin/Start always pass.
`timescale 1ns/1ps
module tb_rallybike_2p;
    reg clk = 0, rst = 1, en = 1, dual = 0, service = 0;
    reg cpu_cen = 0, ram_word_wr = 0;
    reg [22:0] cpu_a = 0;
    reg [15:0] cpu_dout = 0;
    reg [15:0] joy0_in = 16'h0f35; // coin/start + buttons/dirs
    reg [15:0] joy1_in = 16'h00ca;
    wire [15:0] joy0_out, joy1_out;
    wire p2_turn;
    integer errors = 0;

    rallybike_2p dut(
        .clk(clk), .rst(rst), .en(en), .dual(dual),
        .service(service), .cpu_cen(cpu_cen),
        .ram_word_wr(ram_word_wr), .cpu_a(cpu_a),
        .cpu_dout(cpu_dout), .joy0_in(joy0_in),
        .joy1_in(joy1_in), .joy0_out(joy0_out),
        .joy1_out(joy1_out), .p2_turn(p2_turn));

    always #5 clk = ~clk;

    task check(input [15:0] e0, input [15:0] e1,
               input [255:0] name);
        begin
            #1;
            if (joy0_out !== e0 || joy1_out !== e1) begin
                errors = errors + 1;
                $display("FAIL %0s: joy0=%h (exp %h) joy1=%h (exp %h)",
                         name, joy0_out, e0, joy1_out, e1);
            end else
                $display("ok   %0s", name);
        end
    endtask

    task write_turn(input bit6);
        begin
            @(negedge clk);
            cpu_cen = 1; ram_word_wr = 1;
            cpu_a = 23'h0402f9; cpu_dout = bit6 ? 16'h0040 : 16'h0000;
            @(negedge clk);
            cpu_cen = 0; ram_word_wr = 0;
        end
    endtask

    initial begin
        @(negedge clk); rst = 0;
        // Shared, player 1 turn: pad 1 live, pad 2 gated.
        check(16'h0f35, 16'h0000, "shared p1 turn");
        // Shared, player 2 turn: pad 1 still drives both.
        write_turn(1);
        if (!p2_turn) begin errors = errors + 1;
            $display("FAIL turn bit not captured"); end
        check(16'h0f35, 16'h0000, "shared p2 turn");
        // Dual, player 2 turn: only pad 2 live.
        dual = 1;
        check(16'h0f00, 16'h00ca, "dual p2 turn");
        // Dual, player 1 turn: only pad 1 live.
        write_turn(0);
        check(16'h0f35, 16'h0000, "dual p1 turn");
        // A write elsewhere must not move the turn.
        @(negedge clk);
        cpu_cen = 1; ram_word_wr = 1;
        cpu_a = 23'h0402fa; cpu_dout = 16'h0040;
        @(negedge clk);
        cpu_cen = 0; ram_word_wr = 0;
        check(16'h0f35, 16'h0000, "other addr ignored");
        // Service Mode input test sees both ports.
        service = 1;
        check(16'h0f35, 16'h00ca, "service bypass");
        service = 0;
        // Other games untouched.
        en = 0;
        check(16'h0f35, 16'h00ca, "disabled passthrough");
        if (errors == 0) $display("PASS tb_rallybike_2p");
        else $display("FAIL tb_rallybike_2p: %0d errors", errors);
        $finish;
    end
endmodule
