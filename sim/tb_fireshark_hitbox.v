// Unit test fireshark_hitbox: template/banking substitution,
// capsule compensation sequence, 1P layout, invincible force.
`timescale 1ns/1ps
module tb_fireshark_hitbox;
 reg clk=0,rst=1,en=1,fs_1p=0,setting=1,inv=0,in_game=1;
 reg cpu_cen=0,wr=0,b_ack=0; reg [22:0] a=0; reg [15:0] d=0;
 wire subst,force_inv,b_req; wire [15:0] sd,b_data; wire [13:0] b_addr;
 integer errors=0,seq_count=0;
 fireshark_hitbox dut(.clk(clk),.rst(rst),.en(en),.fs_1p(fs_1p),
  .setting(setting),.inv_setting(inv),.in_game(in_game),
  .cpu_cen(cpu_cen),.ram_word_wr(wr),.cpu_a(a),.cpu_dout(d),
  .subst(subst),.subst_data(sd),.force_inv(force_inv),
  .b_req(b_req),.b_addr(b_addr),.b_data(b_data),.b_ack(b_ack));
 always #5 clk=!clk;
 task write(input [22:0] aa,input [15:0] dd);
  begin @(negedge clk);a=aa;d=dd;wr=1;cpu_cen=1;
   @(posedge clk);#1;@(negedge clk);wr=0;cpu_cen=0;end
 endtask
 task expect_sub(input [15:0] exp,input [127:0] what);
  begin #1; if(!subst||sd!==exp)begin errors=errors+1;
   $display("FAIL %0s subst=%b sd=%h exp=%h",what,subst,sd,exp);end end
 endtask
 task template(input [22:0] base,input [15:0] h0,input [15:0] h1);
  begin
   write(base,16'h0030);write(base+1,16'hb1c2);
   write(base+2,16'hf600);write(base+3,16'h3200);
   @(negedge clk);a=base+4;d=h0;wr=1;cpu_cen=1;
   if(h0==16'h0500) expect_sub(16'h0280,"height0"); else expect_sub(16'h0200,"height0");
   @(posedge clk);@(negedge clk);wr=0;cpu_cen=0;
   write(base+5,h1);write(base+6,16'h0600);
   @(negedge clk);a=base+7;d=16'h0600;wr=1;cpu_cen=1;
   expect_sub(16'h0300,"width");
   @(posedge clk);#1;@(negedge clk);wr=0;cpu_cen=0;
  end
 endtask
 task drain_seq(input integer exp_count);
  begin seq_count=0;
   while(b_req && seq_count<100)begin
    @(negedge clk);b_ack=1;seq_count=seq_count+1;
    @(posedge clk);#1;@(negedge clk);b_ack=0;end
   if(seq_count!=exp_count)begin errors=errors+1;
    $display("FAIL seq count %0d exp %0d",seq_count,exp_count);end
  end
 endtask
 initial begin
  repeat(3)@(posedge clk);rst=0;
  // Fire Shark P1 template 24x16 -> 12x8, capsule seq 12 slots.
  template(23'h060b61,16'h0500,16'h0300);
  if(!b_req)begin errors=errors+1;$display("FAIL no capsule seq");end
  if(b_addr!==14'h0284||b_data!==16'h0780)begin errors=errors+1;
   $display("FAIL cap0 %h %h",b_addr,b_data);end
  drain_seq(48);
  // Banking halved while Small life active.
  @(negedge clk);a=23'h060b67;d=16'h0580;wr=1;expect_sub(16'h02c0,"bank");
  @(posedge clk);@(negedge clk);wr=0;
  // Capsule spawn stock extent compensated.
  @(negedge clk);a=23'h060284;d=16'h0500;wr=1;expect_sub(16'h0780,"cap spawn");
  @(negedge clk);wr=0;
  // Mid-life toggle off: banking still Small until next life.
  setting=0;
  @(negedge clk);a=23'h060b67;d=16'h0480;wr=1;expect_sub(16'h0240,"bank latch");
  @(negedge clk);wr=0;
  // Invincible force only in game.
  inv=1;#1;if(!force_inv)begin errors=errors+1;$display("FAIL force");end
  in_game=0;#1;if(force_inv)begin errors=errors+1;$display("FAIL force attract");end
  // Same! 1P layout 24x12 -> 12x6, pools 12+4.
  rst=1;fs_1p=1;setting=1;inv=0;in_game=1;
  repeat(3)@(posedge clk);rst=0;
  template(23'h060961,16'h0400,16'h0200);
  if(b_data!==16'h0700)begin errors=errors+1;
   $display("FAIL same cap %h",b_data);end
  drain_seq(64);
  if(errors==0)$display("PASS tb_fireshark_hitbox");
  else $display("FAIL tb_fireshark_hitbox %0d",errors);
  $finish;
 end
endmodule
