// Unit test for truxton_hitbox: template-copy extent
// substitution (22x23 -> 10x11 px), capsule compensation
// substitution + port-B seeding, attract/mid-life guards.
// Run: iverilog -o /tmp/tb_hitbox sim/tb_truxton_hitbox.v \
//        hdl/truxton_hitbox.v && vvp /tmp/tb_hitbox
`timescale 1ns/1ps
module tb_truxton_hitbox;
    reg clk = 0, rst = 1, en = 1, setting = 1, in_game = 1;
    reg cpu_cen = 0, ram_word_wr = 0, b_ack = 0;
    reg [22:0] cpu_a = 0;
    reg [15:0] cpu_dout = 0;
    wire subst, b_req;
    wire [15:0] subst_data, b_data;
    wire [13:0] b_addr;
    integer errors = 0;
    integer i;
    reg [15:0] seq_data [0:31];
    reg [13:0] seq_addr [0:31];

    truxton_hitbox dut(.clk(clk), .rst(rst), .en(en),
        .setting(setting), .in_game(in_game), .cpu_cen(cpu_cen),
        .ram_word_wr(ram_word_wr), .cpu_a(cpu_a),
        .cpu_dout(cpu_dout), .subst(subst),
        .subst_data(subst_data), .b_req(b_req),
        .b_addr(b_addr), .b_data(b_data), .b_ack(b_ack));
    always #5 clk = ~clk;

    task wr(input [22:0] a, input [15:0] d,
            input exp_subst, input [15:0] exp_data,
            input [255:0] label);
        begin
            @(negedge clk); cpu_a = a; cpu_dout = d;
            ram_word_wr = 1; cpu_cen = 0;
            #1;
            if (subst !== exp_subst ||
                (exp_subst && subst_data !== exp_data)) begin
                errors = errors + 1;
                $display("FAIL %0s subst=%b data=%h exp %b %h",
                         label, subst, subst_data, exp_subst, exp_data);
            end
            @(negedge clk); cpu_cen = 1;
            @(negedge clk); cpu_cen = 0; ram_word_wr = 0;
        end
    endtask

    task template_copy(input exp_small);
        begin
            wr(23'h040c10, 16'h0000, 0, 0, "tpl +0");
            wr(23'h040c11, 16'h6100, 0, 0, "tpl +2");
            wr(23'h040c12, 16'h4400, 0, 0, "tpl +4");
            wr(23'h040c13, 16'h3c00, 0, 0, "tpl +6");
            wr(23'h040c14, 16'h0500, exp_small, 16'h0264, "ext +8");
            wr(23'h040c15, 16'h0680, exp_small, 16'h031c, "ext +a");
            wr(23'h040c16, 16'h0580, exp_small, 16'h0280, "ext +c");
            wr(23'h040c17, 16'h0580, exp_small, 16'h0280, "ext +e");
            wr(23'h040c1e, 16'h0000, 0, 0, "tpl +1c");
            wr(23'h040c1f, 16'h03f0, 0, 0, "tpl marker");
        end
    endtask

    task drain_seq(input exp_small);
        begin
            i = 0;
            while (b_req && i < 40) begin
                @(negedge clk);
                seq_addr[i] = b_addr; seq_data[i] = b_data;
                b_ack = 1; i = i + 1;
                @(negedge clk); b_ack = 0;
            end
            if (i != 32) begin
                errors = errors + 1;
                $display("FAIL seq length %0d", i);
            end
            for (i = 0; i < 32; i = i + 1) begin
                if (seq_addr[i] !== (14'h0284 + (i/4)*16 + (i%4))) begin
                    errors = errors + 1;
                    $display("FAIL seq addr %0d %h", i, seq_addr[i]);
                end
                if (exp_small) begin
                    if (seq_data[i] !== ((i%4)==0 ? 16'h0f64 :
                                         (i%4)==1 ? 16'h0c9c : 16'h0f00)) begin
                        errors = errors + 1;
                        $display("FAIL seq data %0d %h", i, seq_data[i]);
                    end
                end else begin
                    if (seq_data[i] !== ((i%4)==1 ? 16'h0a00 : 16'h0c00)) begin
                        errors = errors + 1;
                        $display("FAIL seq stock %0d %h", i, seq_data[i]);
                    end
                end
            end
        end
    endtask

    initial begin
        repeat (4) @(negedge clk); rst = 0;
        // Small life: extents substituted, capsule seed comp.
        template_copy(1);
        drain_seq(1);
        // Capsule init writes compensated while Small active.
        wr(23'h040284, 16'h0c00, 1, 16'h0f64, "cap +8");
        wr(23'h040285, 16'h0a00, 1, 16'h0c9c, "cap +a");
        wr(23'h0402f6, 16'h0c00, 1, 16'h0f00, "cap slot7 +c");
        wr(23'h040288, 16'h0c00, 0, 0, "cap header untouched");
        // Mid-life extent rewrite outside template: untouched.
        wr(23'h040c14, 16'h0500, 0, 0, "mid-life ext");
        // Toggle Normal: next life stock + capsule restore.
        setting = 0;
        template_copy(0);
        drain_seq(0);
        wr(23'h040284, 16'h0c00, 0, 0, "cap stock normal");
        // Attract: template copy never substituted, no seed.
        setting = 1; in_game = 0;
        template_copy(0);
        if (b_req) begin errors = errors + 1;
            $display("FAIL attract seed"); end
        // Game end after a Small life restores stock capsules.
        in_game = 1;
        template_copy(1);
        drain_seq(1);
        @(negedge clk); in_game = 0;
        repeat (3) @(negedge clk);
        drain_seq(0);
        // Multi-phase copy: writes outside the struct
        // between template words do not disarm.
        in_game = 1; setting = 1;
        wr(23'h040c10, 16'h0000, 0, 0, "mp +0");
        wr(23'h040100, 16'h1234, 0, 0, "mp irq elsewhere");
        wr(23'h040c11, 16'h6100, 0, 0, "mp +2");
        wr(23'h040c12, 16'h4400, 0, 0, "mp +4");
        wr(23'h040200, 16'h5678, 0, 0, "mp irq elsewhere 2");
        wr(23'h040c13, 16'h3c00, 0, 0, "mp +6");
        wr(23'h040c14, 16'h0500, 1, 16'h0264, "mp ext +8");
        wr(23'h040c15, 16'h0680, 1, 16'h031c, "mp ext +a");
        wr(23'h040c16, 16'h0580, 1, 16'h0280, "mp ext +c");
        wr(23'h040c17, 16'h0580, 1, 16'h0280, "mp ext +e");
        wr(23'h040c1e, 16'h0000, 0, 0, "mp +1c");
        wr(23'h040100, 16'h1234, 0, 0, "mp irq elsewhere 3");
        wr(23'h040c1f, 16'h03f0, 0, 0, "mp marker");
        drain_seq(1);
        if (errors == 0) $display("PASS tb_truxton_hitbox");
        else $display("FAIL tb_truxton_hitbox: %0d errors", errors);
        $finish;
    end
endmodule
