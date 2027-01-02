`timescale 1ns/1ps
module tb_toaplan_speed_control;
 reg clk=0,rst=1,en=1,osd=0,tick=0,down=0,up=0;
 wire [1:0] level; wire bright; integer errors=0;
 toaplan_speed_control dut(.clk(clk),.rst(rst),.en(en),
  .osd_shown(osd),.frame_tick(tick),
  .down_btn(down),.up_btn(up),.level(level),.feedback_bright(bright));
 always #5 clk=!clk;
 task chk; input cond; input [255:0] name; begin
  if(!cond) begin errors=errors+1; $display("FAIL %0s",name); end
 end endtask
 task press_down; begin @(negedge clk); down=1; @(posedge clk); #1;
  @(negedge clk); down=0; @(posedge clk); #1; end endtask
 task press_up; begin @(negedge clk); up=1; @(posedge clk); #1;
  @(negedge clk); up=0; @(posedge clk); #1; end endtask
 task frames; input integer n; integer i; begin
  for(i=0;i<n;i=i+1) begin @(negedge clk); tick=1;
   @(posedge clk); #1; @(negedge clk); tick=0; end
 end endtask
 initial begin
  repeat(2) @(posedge clk); @(negedge clk); rst=0;
  @(posedge clk); #1; chk(level==0,"starts Original");
  press_down; chk(level==0,"clamp bottom at start");
  press_up; chk(level==1,"R up");
  chk(!bright,"no partial-frame feedback at press");
  frames(1); chk(bright,"feedback bright next frame");
  frames(3); chk(!bright,"feedback gap after 3 frames");
  press_up; chk(level==2,"R up to +50");
  press_up; chk(level==2,"clamp top");
  press_down; chk(level==1,"L down");
  press_down; chk(level==0,"L down to original");
  press_down; chk(level==0,"clamp bottom");
  osd=1; press_up; chk(level==0,"menu open ignored"); osd=0;
  @(negedge clk); down=1; up=1; @(posedge clk); #1;
  chk(level==0,"L+R cancel");
  @(negedge clk); down=0; up=0; @(posedge clk); #1;
  press_up; press_up; chk(level==2,"back to +50");
  press_up; chk(level==2,"still clamped top");
  en=0; press_down; chk(level==2,"excluded game inert"); en=1;
  @(negedge clk); rst=1; repeat(2) @(posedge clk);
  @(negedge clk); rst=0; @(posedge clk); #1;
  chk(level==0,"reset returns to Original");
  frames(30); chk(!bright,"feedback ends");
  if(errors==0) $display("PASS tb_toaplan_speed_control");
  else $display("FAIL tb_toaplan_speed_control %0d",errors);
  $finish;
 end
endmodule
