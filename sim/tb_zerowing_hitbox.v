// Unit test zerowing_hitbox: spawn substitution both sets,
// capsule compensation, port-B seeding, invincible force,
// attract stock, mid-life toggle applies at next life.
// Run: iverilog -o /tmp/tb_zw_hitbox sim/tb_zerowing_hitbox.v \
//        hdl/zerowing_hitbox.v && vvp /tmp/tb_zw_hitbox
`timescale 1ns/1ps
module tb_zerowing_hitbox;
 reg clk=0,rst=1,en=1,zw_1p=0,setting=0,inv=0,in_game=0;
 reg cpu_cen=0,ram_word_wr=0,b_ack=0;
 reg [22:0] cpu_a=0; reg [15:0] cpu_dout=0;
 wire subst,force_inv,b_req; wire [15:0] subst_data,b_data;
 wire [13:0] b_addr; integer errors=0;
 zerowing_hitbox dut(.clk(clk),.rst(rst),.en(en),.zw_1p(zw_1p),
  .setting(setting),.inv_setting(inv),.in_game(in_game),
  .cpu_cen(cpu_cen),.ram_word_wr(ram_word_wr),.cpu_a(cpu_a),
  .cpu_dout(cpu_dout),.subst(subst),.subst_data(subst_data),
  .force_inv(force_inv),.b_req(b_req),.b_addr(b_addr),
  .b_data(b_data),.b_ack(b_ack));
 always #5 clk=!clk;
 task chk; input cond; input [255:0] name; begin
  if(!cond) begin errors=errors+1; $display("FAIL %0s",name); end
 end endtask
 // One CPU word write, subst sampled as a level before the edge.
 task wr; input [22:0] a; input [15:0] d;
          input exp_subst; input [15:0] exp_data; begin
  @(negedge clk); cpu_a=a; cpu_dout=d; ram_word_wr=1; cpu_cen=1; #1;
  chk(subst===exp_subst,"subst level");
  if(exp_subst) chk(subst_data===exp_data,"subst data");
  @(posedge clk); #1; @(negedge clk);
  ram_word_wr=0; cpu_cen=0;
 end endtask
 task spawn; input [22:0] base; input is_small; begin
  wr(base,16'h0400,is_small,16'h0200);
  wr(base+1,16'h0400,is_small,16'h0200);
  wr(base+2,16'h0280,is_small,16'h0140);
  wr(base+3,16'h0280,is_small,16'h0140);
 end endtask
 task drain_seed; input is_small; input is_type5; integer i; begin
  for(i=0;i<8;i=i+1) begin
   @(negedge clk); chk(b_req===1'b1,"seed req");
   chk(b_data===( !is_small ? (is_type5&&i>=4?16'h0400:16'h0200) :
        (is_type5&&i>=4) ? ((i%4)>=2?16'h0540:16'h0600) :
                        ((i%4)>=2?16'h0340:16'h0400)),"seed data");
   b_ack=1; @(posedge clk); #1; @(negedge clk); b_ack=0;
  end
  chk(b_req===1'b0,"seed done");
 end endtask
 initial begin
  repeat(3) @(posedge clk); @(negedge clk); rst=0;
  // Attract: Small chosen but demo stock, no force.
  setting=1; inv=1; in_game=0;
  spawn(23'h04000c,0);
  chk(force_inv===1'b0,"attract no force");
  chk(b_req===1'b0,"attract no seed");
  // Real game, Small P1: extents halved, capsule comp seeded.
  in_game=1; #1; chk(force_inv===1'b1,"invincible in game");
  spawn(23'h04000c,1);
  drain_seed(1,0);
  // Capsule spawn writes compensated while Small life active.
  wr(23'h0404a4,16'h0200,1,16'h0400);
  wr(23'h0404a6,16'h0200,1,16'h0340);
  wr(23'h0404bc,16'h0300,1,16'h0400);
  // Mid-life toggle to Normal: ship stays Small (no extent
  // writes in play), capsule comp stays until next life.
  setting=0;
  wr(23'h0404a4,16'h0200,1,16'h0400);
  // Next life Normal: stock extents, seed back to stock.
  spawn(23'h04000c,0);
  drain_seed(0,0);
  wr(23'h0404a4,16'h0200,0,16'h0000);
  // 2P: P2 Small alone compensates capsules for both.
  setting=1;
  spawn(23'h040024,1);
  drain_seed(1,0);
  wr(23'h0404bd,16'h0200,1,16'h0400);
  // Game end: active cleared, seed stock, attract stock.
  @(negedge clk); in_game=0;
  repeat(2) @(posedge clk);
  drain_seed(0,0);
  spawn(23'h040024,0);
  // 1P set: template copy extents, type-5 shield capsule.
  zw_1p=1; in_game=1; setting=1;
  wr(23'h0403c2,16'd5,0,16'h0000); // capsule slot1 type 5
  spawn(23'h04000c,1);
  drain_seed(1,1);
  wr(23'h0403cc,16'h0400,1,16'h0600);
  wr(23'h0403ce,16'h0400,1,16'h0540);
  wr(23'h0403b4,16'h0200,1,16'h0400);
  // Invincible off / disabled core: no force, no subst.
  inv=0; #1; chk(force_inv===1'b0,"invincible off");
  en=0; wr(23'h04000c,16'h0400,0,16'h0000);
  if(errors==0) $display("PASS tb_zerowing_hitbox");
  else $display("FAIL tb_zerowing_hitbox %0d",errors);
  $finish;
 end
endmodule
