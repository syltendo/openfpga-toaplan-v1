// Unit test hellfire_hitbox: init substitution both sets,
// capsule compensation, attract stock, invincible cache rewrite.
`timescale 1ns/1ps
module tb_hellfire_hitbox;
 reg clk=0,rst=1,en=1,is_1p=0,setting=1,inv=0,in_game=0;
 reg cpu_cen=0,wr=0,b_ack=0; reg [22:0] a=0; reg [15:0] d=0;
 wire subst,b_req; wire [15:0] sd,b_data; wire [13:0] b_addr;
 integer errors=0;
 hellfire_hitbox dut(.clk(clk),.rst(rst),.en(en),.is_1p(is_1p),
  .setting(setting),.inv_setting(inv),.in_game(in_game),
  .cpu_cen(cpu_cen),.ram_word_wr(wr),.cpu_a(a),.cpu_dout(d),
  .subst(subst),.subst_data(sd),.b_req(b_req),.b_addr(b_addr),
  .b_data(b_data),.b_ack(b_ack));
 always #5 clk=!clk;
 task write(input [22:0] aa,input [15:0] dd);
  begin @(negedge clk);a=aa;d=dd;wr=1;cpu_cen=1;
   @(posedge clk);#1;@(negedge clk);wr=0;cpu_cen=0;end
 endtask
 task expect_sub(input [22:0] aa,input [15:0] dd,input [15:0] exp,
                 input [127:0] what);
  begin @(negedge clk);a=aa;d=dd;wr=1;cpu_cen=1;#1;
   if(!subst||sd!==exp)begin errors=errors+1;
    $display("FAIL %0s subst=%b sd=%h exp=%h",what,subst,sd,exp);end
   @(posedge clk);@(negedge clk);wr=0;cpu_cen=0;end
 endtask
 task expect_none(input [22:0] aa,input [15:0] dd,
                  input [127:0] what);
  begin @(negedge clk);a=aa;d=dd;wr=1;cpu_cen=1;#1;
   if(subst)begin errors=errors+1;
    $display("FAIL %0s unexpected subst sd=%h",what,sd);end
   @(posedge clk);@(negedge clk);wr=0;cpu_cen=0;end
 endtask
 task ack_b;
  begin @(negedge clk);b_ack=1;@(posedge clk);#1;
   @(negedge clk);b_ack=0;end
 endtask
 initial begin
  repeat(3)@(posedge clk);rst=0;
  // Boot DSWB cache write (2P 0x042412), invincible DIP off.
  write(23'h21209,16'h0010);
  if(b_req)begin errors=errors+1;$display("FAIL b_req at boot");end
  // Attract/demo init stays stock even with Small chosen.
  expect_none(23'h20ea4,16'h0600,"attract x");
  // Real game: P1 init 24x12 -> 12x6.
  in_game=1;
  expect_sub(23'h20ea4,16'h0600,16'h0300,"p1 x0");
  expect_sub(23'h20ea5,16'h0600,16'h0300,"p1 x1");
  expect_sub(23'h20ea6,16'h0300,16'h0180,"p1 y0");
  expect_sub(23'h20ea7,16'h0300,16'h0180,"p1 y1");
  // P2 init likewise.
  expect_sub(23'h20ed4,16'h0600,16'h0300,"p2 x0");
  expect_sub(23'h20ed6,16'h0300,16'h0180,"p2 y0");
  // Capsule spawn compensated: x 0900, y 0780, any slot.
  expect_sub(23'h204e4,16'h0600,16'h0900,"cap x");
  expect_sub(23'h204e6,16'h0600,16'h0780,"cap y");
  expect_sub(23'h20514,16'h0600,16'h0900,"cap slot3 x");
  // Non-extent capsule field and wrong value untouched.
  expect_none(23'h204e0,16'h0600,"cap hdr");
  expect_none(23'h204e4,16'h0500,"cap val");
  // Mid-life toggle to Normal: capsule compensation follows
  // the active Small life until it ends.
  setting=0;
  expect_sub(23'h204e4,16'h0600,16'h0900,"cap midlife");
  // Next life Normal: init stock, capsule stock again.
  expect_none(23'h20ea4,16'h0600,"normal init");
  // P2's Small life is still active, so capsule
  // compensation stays until its next init or game end.
  expect_sub(23'h204e4,16'h0600,16'h0900,"cap p2 small");
  setting=1;
  // Invincible: port B sets cache bit 6 in game only.
  inv=1; #1;
  if(!b_req||b_addr!==14'h1209||b_data!==16'h0050)begin
   errors=errors+1;$display("FAIL inv req %b %h %h",b_req,b_addr,b_data);end
  ack_b;
  if(b_req)begin errors=errors+1;$display("FAIL inv req held");end
  // Leaving the game clears it again.
  in_game=0; #1;
  if(!b_req||b_data!==16'h0010)begin
   errors=errors+1;$display("FAIL inv clear %b %h",b_req,b_data);end
  ack_b;
  // 1P set layout.
  rst=1;repeat(2)@(posedge clk);rst=0;is_1p=1;inv=0;
  write(23'h21116,16'h0000);
  in_game=1;
  expect_sub(23'h20df4,16'h0600,16'h0300,"1p p1 x");
  expect_sub(23'h20e26,16'h0300,16'h0180,"1p p2 y");
  expect_sub(23'h20534,16'h0600,16'h0900,"1p cap x");
  expect_sub(23'h20537,16'h0600,16'h0780,"1p cap y");
  inv=1; #1;
  if(!b_req||b_addr!==14'h1116||b_data!==16'h0040)begin
   errors=errors+1;$display("FAIL 1p inv %b %h %h",b_req,b_addr,b_data);end
  ack_b;
  if(errors==0)$display("PASS tb_hellfire_hitbox");
  else $display("FAIL tb_hellfire_hitbox %0d errors",errors);
  $finish;
 end
endmodule
