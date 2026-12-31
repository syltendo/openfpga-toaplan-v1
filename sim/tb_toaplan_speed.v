// Unit test toaplan_speed: Truxton/Fire Shark write
// substitution + port-B live/restore; Zero Wing/Hellfire
// movement-read substitution armed by the opcode fetch
// (enemy/capsule/attract reads stock, 1P pool unmatched);
// setting 3 leak decodes Original; excluded games inert.
// Run: verilator --binary --timing -o /tmp/tb_speed \
//        sim/tb_toaplan_speed.v hdl/toaplan_speed.v && /tmp/tb_speed
`timescale 1ns/1ps
module tb_toaplan_speed;
 reg clk=0,rst=1,fs_1p=0,zw_1p=0,hf_1p=0,in_game=0;
 reg [3:0] pcb=4; reg [1:0] setting=0;
 reg cpu_cen=0,ram_word_wr=0,prog_rom_cs=0,ram_cs=0;
 reg cpu_rw=1,cpu_as_n=1,b_ack=0;
 reg [22:0] cpu_a=0; reg [15:0] cpu_dout=0,ram_dout=0;
 wire subst,rd_subst,b_req;
 wire [15:0] subst_data,rd_data,b_data;
 wire [13:0] b_addr; integer errors=0;
 toaplan_speed dut(.clk(clk),.rst(rst),.pcb(pcb),.fs_1p(fs_1p),
  .zw_1p(zw_1p),.hf_1p(hf_1p),.setting(setting),
  .in_game(in_game),.cpu_cen(cpu_cen),
  .ram_word_wr(ram_word_wr),.prog_rom_cs(prog_rom_cs),
  .ram_cs(ram_cs),.cpu_rw(cpu_rw),.cpu_as_n(cpu_as_n),
  .cpu_a(cpu_a),.cpu_dout(cpu_dout),.ram_dout(ram_dout),
  .subst(subst),.subst_data(subst_data),
  .rd_subst(rd_subst),.rd_data(rd_data),
  .b_req(b_req),.b_addr(b_addr),.b_data(b_data),.b_ack(b_ack));
 always #5 clk=!clk;
 task chk; input cond; input [255:0] name; begin
  if(!cond) begin errors=errors+1; $display("FAIL %0s",name); end
 end endtask
 // One CPU word write, subst sampled as a level before the edge.
 task wr; input [22:0] a; input [15:0] d;
          input exp_subst; input [15:0] exp_data; begin
  @(negedge clk); cpu_a=a; cpu_dout=d; ram_word_wr=1;
  cpu_rw=0; cpu_as_n=0; ram_cs=1; cpu_cen=1; #1;
  chk(subst===exp_subst,"write subst level");
  if(exp_subst) chk(subst_data===exp_data,"write subst data");
  @(posedge clk); #1; @(negedge clk);
  ram_word_wr=0; cpu_cen=0; cpu_rw=1; cpu_as_n=1; ram_cs=0;
 end endtask
 // One bus cycle sampled on cpu_cen.
 task cycle; begin
  @(negedge clk); cpu_cen=1;
  @(posedge clk); #1; @(negedge clk); cpu_cen=0;
 end endtask
 task fetch; input [22:0] a; begin
  prog_rom_cs=1; ram_cs=0; cpu_rw=1; cpu_as_n=0; cpu_a=a;
  cycle;
  @(negedge clk); prog_rom_cs=0; cpu_as_n=1;
 end endtask
 // RAM read cycle; rd_subst checked as a level during it,
 // held over two cpu_cen samples like a real bus cycle.
 task rd; input [22:0] a; input [15:0] d;
          input exp_subst; input [15:0] exp_data; begin
  @(negedge clk); cpu_a=a; ram_dout=d; ram_cs=1;
  prog_rom_cs=0; cpu_rw=1; cpu_as_n=0; cpu_cen=1; #1;
  chk(rd_subst===exp_subst,"read subst level");
  if(exp_subst) chk(rd_data===exp_data,"read subst data");
  @(posedge clk); #1;
  chk(rd_subst===exp_subst,"read subst held");
  @(negedge clk); cpu_cen=0;
  @(negedge clk); cpu_cen=1;
  @(posedge clk); #1; @(negedge clk);
  cpu_cen=0; ram_cs=0; cpu_as_n=1;
  cycle; // idle cycle clears a seen operand
 end endtask
 // Full movement instruction: opcode, extension, operand.
 task move_rd; input [22:0] pc; input [22:0] a;
               input [15:0] d; input exp_subst;
               input [15:0] exp_data; begin
  fetch(pc); fetch(pc+1); rd(a,d,exp_subst,exp_data);
 end endtask
 task drain; input [13:0] exp_addr; input [15:0] exp_data; begin
  @(negedge clk); chk(b_req===1'b1,"port B req");
  chk(b_addr===exp_addr,"port B addr");
  chk(b_data===exp_data,"port B data");
  b_ack=1; @(posedge clk); #1; @(negedge clk); b_ack=0;
 end endtask
 initial begin
  repeat(3) @(posedge clk); @(negedge clk); rst=0;
  // Truxton attract stock even at +50%.
  pcb=4; setting=2; in_game=0;
  wr(23'h040c18,16'd13,0,16'd0);
  // Real game: direction range 13..16 scales live.
  in_game=1;
  wr(23'h040c18,16'd13,1,16'd20);
  wr(23'h040c18,16'd16,1,16'd24);
  setting=1; @(posedge clk); #1;
  drain(14'h0c18,16'd20); // shadow 16 at +25%
  chk(b_req===1'b0,"single-player sequence done");
  wr(23'h040c18,16'd13,1,16'd16);
  // Original and leaked setting 3 never substitute.
  setting=0; @(posedge clk); #1;
  drain(14'h0c18,16'd13);
  wr(23'h040c18,16'd13,0,16'd0);
  setting=3; wr(23'h040c18,16'd13,0,16'd0);
  // Implausible values and neighbouring fields untouched.
  setting=2;
  wr(23'h040c18,16'd0,0,16'd0);
  wr(23'h040c18,16'h6100,0,16'd0);
  wr(23'h040c19,16'd13,0,16'd0);
  // Fire Shark both players, 18 -> 22 / 27; Same! 1P struct.
  pcb=5; fs_1p=0; setting=1;
  wr(23'h060b69,16'd18,1,16'd22);
  wr(23'h060b99,16'd18,1,16'd22);
  setting=2; @(posedge clk); #1;
  drain(14'h0b69,16'd27);
  drain(14'h0b99,16'd27);
  chk(b_req===1'b0,"fire shark sequence done");
  fs_1p=1;
  wr(23'h060969,16'd16,1,16'd24);
  wr(23'h060b99,16'd16,0,16'd0); // no P2 struct in 1P set
  // Zero Wing 2P: writes never substituted (RAM stock),
  // movement reads scaled, ladder exact.
  pcb=0; zw_1p=0; setting=2; in_game=1;
  wr(23'h040003,16'd20,0,16'd0);       // spawn stock
  wr(23'h040003,16'd28,0,16'd0);       // capsule addq stock
  move_rd(23'h002ca3,23'h040003,16'd20,1,16'd30);
  move_rd(23'h002ca3,23'h04001b,16'd44,1,16'd66);
  setting=1;
  move_rd(23'h002ca3,23'h040003,16'd28,1,16'd35);
  // Enemy movement through the same routine: stock.
  move_rd(23'h002ca3,23'h040123,16'd20,0,16'd0);
  // Capsule cap read (no movement fetch before it): stock.
  fetch(23'h002915); // capsule cmpi opcode area
  rd(23'h040003,16'd44,0,16'd0);
  // Attract: movement read stock (demo speed 24).
  in_game=0; setting=2;
  move_rd(23'h002ca3,23'h040003,16'd24,0,16'd0);
  // Zero Wing 1P: base 16 ladder, pool address unmatched.
  zw_1p=1; in_game=1;
  move_rd(23'h002905,23'h040003,16'd16,1,16'd24);
  move_rd(23'h002905,23'h04001b,16'd48,0,16'd0); // pool[1]
  // Hellfire 2P and 1P.
  pcb=3; hf_1p=0; setting=1;
  move_rd(23'h003753,23'h20e9b,16'd16,1,16'd20);
  move_rd(23'h003753,23'h20ecb,16'd22,1,16'd27);
  hf_1p=1; setting=2;
  move_rd(23'h00321d,23'h20deb,16'd40,1,16'd60);
  move_rd(23'h00321d,23'h20e1b,16'd16,0,16'd0); // pool
  wr(23'h20deb,16'd16,0,16'd0);       // spawn write stock
  // Setting toggle live between movement reads.
  setting=0;
  move_rd(23'h00321d,23'h20deb,16'd16,0,16'd0);
  setting=1;
  move_rd(23'h00321d,23'h20deb,16'd16,1,16'd20);
  // Excluded games never substitute (leaked setting too).
  pcb=6; setting=3; wr(23'h040003,16'd20,0,16'd0);
  pcb=8; wr(23'h040003,16'd20,0,16'd0);
  pcb=7; wr(23'h040003,16'd20,0,16'd0);
  pcb=2; wr(23'h040003,16'd20,0,16'd0); // Out Zone isolated
  if(errors==0) $display("PASS tb_toaplan_speed");
  else $display("FAIL tb_toaplan_speed %0d",errors);
  $finish;
 end
endmodule
