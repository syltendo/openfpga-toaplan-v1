`timescale 1ns/1ps
module tb_autobomb_games;
 reg clk=0,rst=1,setting=1,invincible=0,in_game=1,paused=0,vbl=0,cpu_cen=0,uds=0,lds=0,fs_1p=0;
 reg [22:0] cpu_a=0; reg [15:0] cpu_dout=0; integer errors=0,i;
 wire fs_sub,oz_sub,vm_sub; wire [15:0] fs_sd,oz_sd,vm_sd;
 wire fs_req,vm_req; wire [13:0] fs_addr,vm_addr; wire [15:0] fs_data,vm_data;
 reg fs_ack=0,vm_ack=0;
 fireshark_autobomb #(.GRACE_FRAMES(8'd3)) fs(.clk(clk),.rst(rst),.en(1'b1),.fs_1p(fs_1p),.setting(setting),.invincible(invincible),.in_game(in_game),.paused(paused),.vbl(vbl),.cpu_cen(cpu_cen),.ram_wr_uds(uds),.ram_wr_lds(lds),.cpu_a(cpu_a),.cpu_dout(cpu_dout),.subst(fs_sub),.subst_data(fs_sd),.bomb_req(fs_req),.bomb_addr(fs_addr),.bomb_data(fs_data),.bomb_ack(fs_ack));
 outzone_autobomb #(.GRACE_FRAMES(8'd3)) oz(.clk(clk),.rst(rst),.en(1'b1),.setting(setting),.invincible(invincible),.in_game(in_game),.paused(paused),.vbl(vbl),.cpu_cen(cpu_cen),.ram_wr_uds(uds),.ram_wr_lds(lds),.cpu_a(cpu_a),.cpu_dout(cpu_dout),.subst(oz_sub),.subst_data(oz_sd));
 vimana_autobomb #(.GRACE_FRAMES(8'd3)) vm(.clk(clk),.rst(rst),.en(1'b1),.setting(setting),.invincible(invincible),.in_game(in_game),.paused(paused),.vbl(vbl),.cpu_cen(cpu_cen),.ram_wr_uds(uds),.ram_wr_lds(lds),.cpu_a(cpu_a),.cpu_dout(cpu_dout),.subst(vm_sub),.subst_data(vm_sd),.bomb_req(vm_req),.bomb_addr(vm_addr),.bomb_data(vm_data),.bomb_ack(vm_ack));
 always #5 clk=~clk;
 task wr(input [22:0] a,input [15:0] d,input u,input l); begin
  @(negedge clk);cpu_a=a;cpu_dout=d;uds=u;lds=l;cpu_cen=0;#1;cpu_cen=1;@(posedge clk);@(negedge clk);uds=0;lds=0;cpu_cen=0;end endtask
 task chk(input cond,input [255:0] what);begin if(!cond)begin errors=errors+1;$display("FAIL %0s",what);end end endtask
 task frame;begin @(negedge clk);vbl=1;@(posedge clk);@(negedge clk);vbl=0;@(posedge clk);end endtask
 initial begin
  repeat(3)@(posedge clk);rst=0;
  // Fire Shark P1 stock3 header, area/scroll safe
  wr(23'h060b74,3,1,1); wr(23'h060b6d,16'h8000,1,1); wr(23'h060f56,1,1,1); wr(23'h060f09,16'h100,1,1);
  @(negedge clk);cpu_a=23'h060b6d;cpu_dout=16'hc000;uds=1;cpu_cen=0;#1;chk(fs_sub&&fs_sd[15:8]==8'h80,"fs level subst");cpu_cen=1;@(posedge clk);@(negedge clk);uds=0;cpu_cen=0;
  for(i=0;i<25&&!fs_req;i=i+1)@(posedge clk);
  chk(fs_req&&fs_addr==14'h0b6e&&fs_data[3],"fs inject p1");
  @(negedge clk);fs_ack=1;@(posedge clk);@(negedge clk);fs_ack=0;
  // grace second hit free, no req
  wr(23'h060b6d,16'hc000,1,0); chk(!fs_req,"fs grace no second");
  // invincible no subst (after grace expiry)
  frame;frame;frame;frame; invincible=1;
  @(negedge clk);cpu_a=23'h060b6d;cpu_dout=16'hc000;uds=1;#1;chk(!fs_sub,"fs invincible");@(negedge clk);uds=0;invincible=0;
  // Out Zone P1 stock/header/timer0, hit bit5 => a000? active+hit=1010= a0
  wr(23'h120f2b,3,1,1);wr(23'h120f1d,16'h8000,1,1);wr(23'h120f30,0,1,1);wr(23'h120f1e,0,1,1);
  // The player handler reads the fall long at +$60 every frame
  // (ROM 0x352a). Those are read cycles: neither RAM write strobe
  // is active, so cpu_dout must not poison the fall shadow and
  // block every later contact save.
  wr(23'h120f4d,16'hffff,0,0);wr(23'h120f4e,16'hffff,0,0);
  @(negedge clk);cpu_a=23'h120f1d;cpu_dout=16'ha000;uds=1;cpu_cen=0;#1;chk(oz_sub&&oz_sd[15:8]==8'h80,"oz level subst");cpu_cen=1;@(posedge clk);@(negedge clk);uds=0;cpu_cen=0;
  // input injection substitution
  @(negedge clk);cpu_a=23'h120613;cpu_dout=16'h0010;uds=1;lds=1;#1;chk(oz_sub&&oz_sd==16'h0030,"oz input inject");@(negedge clk);uds=0;lds=0;
  // bomb flag rises clears pending
  wr(23'h1205fc,16'h1000,1,1);
  @(negedge clk);cpu_a=23'h120613;cpu_dout=0;uds=1;lds=1;#1;chk(!oz_sub,"oz pending cleared");@(negedge clk);uds=0;lds=0;
  // shield/timer guards: expire grace, timer nonzero
  frame;frame;frame;frame;wr(23'h1205fc,0,1,1);wr(23'h120f30,16'h40,1,1);
  @(negedge clk);cpu_a=23'h120f1d;cpu_dout=16'ha000;uds=1;#1;chk(!oz_sub,"oz timer guard");@(negedge clk);uds=0;
  // A real nonzero fall-long write still excludes the save;
  // clearing it (and then reading it) restores contact saves.
  wr(23'h120f30,0,1,1);wr(23'h120f4d,16'h0001,1,1);
  @(negedge clk);cpu_a=23'h120f1d;cpu_dout=16'ha000;uds=1;#1;chk(!oz_sub,"oz fall guard");@(negedge clk);uds=0;
  wr(23'h120f4d,0,1,1);wr(23'h120f4d,16'hffff,0,0);wr(23'h120f4e,16'hffff,0,0);
  @(negedge clk);cpu_a=23'h120f1d;cpu_dout=16'ha000;uds=1;cpu_cen=0;#1;chk(oz_sub&&oz_sd[15:8]==8'h80,"oz save after fall clear");cpu_cen=1;@(posedge clk);@(negedge clk);uds=0;cpu_cen=0;
  @(negedge clk);cpu_a=23'h120613;cpu_dout=0;uds=1;lds=1;#1;chk(oz_sub&&oz_sd==16'h0020,"oz inject after fall clear");@(negedge clk);uds=0;lds=0;
  wr(23'h1205fc,16'h1000,1,1);wr(23'h1205fc,0,1,1);
  // Vimana flags spawn done, stock, header
  wr(23'h24000e,16'h0020,1,1);wr(23'h2401e6,3,1,1);wr(23'h2401fa,16'h8000,1,1);
  @(negedge clk);cpu_a=23'h2401fa;cpu_dout=16'hc000;uds=1;cpu_cen=0;#1;chk(vm_sub&&vm_sd[15:8]==8'h80,"vm level subst");cpu_cen=1;@(posedge clk);@(negedge clk);uds=0;cpu_cen=0;
  chk(!vm_req,"vm waits input copy");
  wr(23'h2401e7,16'h0010,0,1);
  for(i=0;i<5&&!vm_req;i=i+1)@(posedge clk);
  chk(vm_req&&vm_addr==14'h01e7&&vm_data==16'h0030,"vm inject after copy");
  @(negedge clk);vm_ack=1;@(posedge clk);@(negedge clk);vm_ack=0;
  // attract no subst all
  in_game=0;frame;
  @(negedge clk);cpu_a=23'h2401fa;cpu_dout=16'hc000;uds=1;#1;chk(!vm_sub,"vm attract");@(negedge clk);uds=0;
  if(errors==0)$display("PASS tb_autobomb_games");else $display("FAIL tb_autobomb_games %0d",errors);
  $finish;
 end
endmodule
