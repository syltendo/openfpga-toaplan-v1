// Unit test fireshark_weapon: template-copy substitution
// (pending/active zero writes at struct words 16/17 after
// the opening sequence and ascending fields), capsule
// pickup in play untouched, attract untouched, live switch
// port-B writes to both players (one on the 1P layout),
// Original cancels.
// Run: iverilog -o /tmp/tb_fs_weapon sim/tb_fireshark_weapon.v \
//        hdl/fireshark_weapon.v && vvp /tmp/tb_fs_weapon
`timescale 1ns/1ps
module tb_fireshark_weapon;
    reg clk=0, rst=1, en=1, fs_1p=0, in_game=0;
    reg [1:0] setting=0;
    reg cpu_cen=0, ram_word_wr=0, b_ack=0;
    reg [22:0] cpu_a=0;
    reg [15:0] cpu_dout=0;
    wire subst, b_req;
    wire [15:0] subst_data, b_data;
    wire [13:0] b_addr;
    integer errors=0, i;

    fireshark_weapon dut(.clk(clk),.rst(rst),.en(en),
        .fs_1p(fs_1p),.setting(setting),.in_game(in_game),
        .cpu_cen(cpu_cen),.ram_word_wr(ram_word_wr),
        .cpu_a(cpu_a),.cpu_dout(cpu_dout),.subst(subst),
        .subst_data(subst_data),.b_req(b_req),.b_addr(b_addr),
        .b_data(b_data),.b_ack(b_ack));
    always #5 clk=~clk;

    task wr(input [22:0] a, input [15:0] d,
            input exp_s, input [15:0] exp_d,
            input [255:0] what);
        begin
            @(negedge clk); cpu_a=a; cpu_dout=d;
            ram_word_wr=1; cpu_cen=1; #1;
            if (subst!==exp_s ||
                (exp_s && subst_data!==exp_d)) begin
                errors=errors+1;
                $display("FAIL %0s subst=%b data=%h exp %b/%h",
                         what,subst,subst_data,exp_s,exp_d);
            end
            // Strobe held across further cpu_cen pulses, as
            // on hardware: subst must persist until deassert
            // (2026-12-30 respawn bug).
            @(posedge clk); @(negedge clk); cpu_cen=0;
            @(posedge clk); @(negedge clk); cpu_cen=1; #1;
            if (subst!==exp_s ||
                (exp_s && subst_data!==exp_d)) begin
                errors=errors+1;
                $display("FAIL %0s held subst=%b data=%h exp %b/%h",
                         what,subst,subst_data,exp_s,exp_d);
            end
            @(posedge clk); @(negedge clk);
            ram_word_wr=0; cpu_cen=0; #1;
            if (subst!==1'b0) begin
                errors=errors+1;
                $display("FAIL %0s subst after deassert",what);
            end
        end
    endtask

    // One template copy over a struct base; weapon words
    // expect substitution exp_s with exp_d.
    task template(input [22:0] base, input p2,
                  input exp_s, input [15:0] exp_d);
        begin
            wr(base+0, p2?16'h0220:16'h0030,0,0,"tpl0");
            wr(base+1, p2?16'h6182:16'hb1c2,0,0,"tpl1");
            wr(base+2, 16'hf600,0,0,"tpl2");
            wr(base+3, 16'h3200,0,0,"tpl3");
            for (i=4;i<16;i=i+1)
                wr(base+i, 16'h1234,0,0,"tpl mid");
            wr(base+16,16'h0000,exp_s,exp_d,"tpl pending");
            wr(base+17,16'h0000,exp_s,exp_d,"tpl active");
        end
    endtask

    task set_setting(input [1:0] v);
        begin @(negedge clk); setting=v;
              @(posedge clk); @(negedge clk); end
    endtask

    task check_b(input exp_req, input [13:0] exp_addr,
                 input [15:0] exp_data, input [255:0] what);
        begin #1;
            if (b_req!==exp_req ||
                (exp_req && (b_addr!==exp_addr ||
                             b_data!==exp_data))) begin
                errors=errors+1;
                $display("FAIL %0s req=%b addr=%h data=%h exp %b/%h/%h",
                         what,b_req,b_addr,b_data,
                         exp_req,exp_addr,exp_data);
            end
        end
    endtask

    task ack_b;
        begin @(negedge clk); b_ack=1;
              @(posedge clk); @(negedge clk); b_ack=0; end
    endtask

    initial begin
        repeat(3) @(posedge clk);
        @(negedge clk); rst=0;

        // Original: template untouched even in game.
        in_game=1; setting=0;
        template(23'h060b61,0,0,0);

        // Red chosen out of game: no live write; template
        // in game substitutes pending+active with 0x10.
        in_game=0; set_setting(3);
        check_b(0,0,0,"no live out of game");
        in_game=1;
        template(23'h060b61,0,1,16'h0010);
        template(23'h060b91,1,1,16'h0010);

        // Capsule pickup in play: pending write not
        // substituted (no template opening before it).
        wr(23'h060b71,16'h0000,0,0,"capsule blue");
        wr(23'h060b71,16'h0008,0,0,"capsule green");

        // Broken sequence (field skipped): no substitution.
        wr(23'h060b61,16'h0030,0,0,"brk0");
        wr(23'h060b62,16'hb1c2,0,0,"brk1");
        wr(23'h060b64,16'h3200,0,0,"brk skip");
        wr(23'h060b71,16'h0000,0,0,"brk pending");

        // Attract: template untouched.
        in_game=0;
        template(23'h060b61,0,0,0);
        in_game=1;

        // Live switch to Green in game: pending writes
        // P1 then P2, data 8.
        set_setting(2);
        check_b(1,14'h0b71,16'h0008,"live p1 green");
        ack_b;
        check_b(1,14'h0ba1,16'h0008,"live p2 green");
        ack_b;
        check_b(0,0,0,"live done");

        // Live switch queued then Original cancels.
        set_setting(3);
        check_b(1,14'h0b71,16'h0010,"live red queued");
        set_setting(0);
        check_b(0,0,0,"original cancels");

        // Blue chosen: template substitutes 0 (pending/
        // active zero writes replaced by blue value 0,
        // i.e. stock blue forced over a capsule weapon
        // only via the template, value itself is 0).
        set_setting(1);
        ack_b; ack_b;   // drain live blue writes
        template(23'h060b61,0,1,16'h0000);

        // 1P layout: single struct, one live write.
        @(negedge clk); rst=1; fs_1p=1; setting=0;
        repeat(2) @(posedge clk);
        @(negedge clk); rst=0; in_game=1;
        set_setting(3);
        check_b(1,14'h0971,16'h0010,"1p live red");
        ack_b;
        check_b(0,0,0,"1p live done");
        template(23'h060961,0,1,16'h0010);

        if (errors==0) $display("PASS tb_fireshark_weapon");
        else $display("FAIL tb_fireshark_weapon %0d",errors);
        $finish;
    end
endmodule
