// Vimana World/JP Auto Bomb (Syl 2026-12-27). Two simultaneous
// channels, same RAM layout both sets. Level substitution;
// injection after observed input-copy write via port B.
module vimana_autobomb #(parameter [7:0] GRACE_FRAMES=8'd75)(
 input wire clk,rst,en,setting,invincible,in_game,paused,vbl,cpu_cen,
 input wire ram_wr_uds,ram_wr_lds,input wire [22:0] cpu_a,input wire [15:0] cpu_dout,
 output wire subst,output wire [15:0] subst_data,
 output reg bomb_req,output wire [13:0] bomb_addr,output wire [15:0] bomb_data,
 input wire bomb_ack);
 localparam [22:0] H0=23'h2401fa,H1=23'h240222;
 reg [7:0] hdr[0:1]; reg [15:0] stock[0:1],flags[0:1];
 reg [7:0] grace[0:1], injdata[0:1]; reg pend[0:1],ready[0:1]; reg vbl_z;
 wire tick=vbl&&!vbl_z;
 wire hit0=ram_wr_uds&&cpu_a==H0&&cpu_dout[15]&&cpu_dout[14]&&!hdr[0][6];
 wire hit1=ram_wr_uds&&cpu_a==H1&&cpu_dout[15]&&cpu_dout[14]&&!hdr[1][6];
 wire base=en&&setting&&in_game&&!invincible;
 wire ok0=flags[0][5]&&!flags[0][2];
 wire ok1=flags[1][5]&&!flags[1][2];
 wire save0=base&&hit0&&ok0&&(stock[0]!=0||grace[0]!=0||flags[0][3]);
 wire save1=base&&hit1&&ok1&&(stock[1]!=0||grace[1]!=0||flags[1][3]);
 assign subst=save0||save1;
 assign subst_data={cpu_dout[15:8]&8'hbf,cpu_dout[7:0]};
 wire req_ch=(ready[0])?1'b0:1'b1;
 assign bomb_addr=req_ch?14'h01f1:14'h01e7;
 assign bomb_data={8'h00,injdata[req_ch]|8'h20};
 integer i;
 always @(posedge clk) begin
  vbl_z<=rst?0:vbl;
  if(rst||!en)begin
   for(i=0;i<2;i=i+1)begin hdr[i]<=0;stock[i]<=0;flags[i]<=0;grace[i]<=0;injdata[i]<=0;pend[i]<=0;ready[i]<=0;end
   bomb_req<=0;
  end else begin
   if(cpu_cen&&ram_wr_uds&&cpu_a==H0)hdr[0]<=save0?(cpu_dout[15:8]&8'hbf):cpu_dout[15:8];
   if(cpu_cen&&ram_wr_uds&&cpu_a==H1)hdr[1]<=save1?(cpu_dout[15:8]&8'hbf):cpu_dout[15:8];
   if(cpu_cen&&cpu_a==23'h2401e6)begin if(ram_wr_uds)stock[0][15:8]<=cpu_dout[15:8];if(ram_wr_lds)stock[0][7:0]<=cpu_dout[7:0];end
   if(cpu_cen&&cpu_a==23'h2401f0)begin if(ram_wr_uds)stock[1][15:8]<=cpu_dout[15:8];if(ram_wr_lds)stock[1][7:0]<=cpu_dout[7:0];end
   if(cpu_cen&&cpu_a==23'h24000e)begin if(ram_wr_uds)flags[0][15:8]<=cpu_dout[15:8];if(ram_wr_lds)flags[0][7:0]<=cpu_dout[7:0];end
   if(cpu_cen&&cpu_a==23'h240012)begin if(ram_wr_uds)flags[1][15:8]<=cpu_dout[15:8];if(ram_wr_lds)flags[1][7:0]<=cpu_dout[7:0];end
   if(!setting||!in_game)begin
    for(i=0;i<2;i=i+1)begin grace[i]<=0;pend[i]<=0;ready[i]<=0;end bomb_req<=0;
   end else begin
    if(save0&&cpu_cen)begin
      if(grace[0]==0)grace[0]<=GRACE_FRAMES;
      if(stock[0]!=0&&!flags[0][3]&&!pend[0]&&grace[0]==0)pend[0]<=1;
    end else if(tick&&!paused&&grace[0]!=0&&!pend[0])grace[0]<=grace[0]-1;
    if(save1&&cpu_cen)begin
      if(grace[1]==0)grace[1]<=GRACE_FRAMES;
      if(stock[1]!=0&&!flags[1][3]&&!pend[1]&&grace[1]==0)pend[1]<=1;
    end else if(tick&&!paused&&grace[1]!=0&&!pend[1])grace[1]<=grace[1]-1;
    // input copy observed -> ready next cycle
    if(cpu_cen&&ram_wr_lds&&cpu_a==23'h2401e7&&pend[0]&&!ready[0])begin injdata[0]<=cpu_dout[7:0];ready[0]<=1;end
    if(cpu_cen&&ram_wr_lds&&cpu_a==23'h2401f1&&pend[1]&&!ready[1])begin injdata[1]<=cpu_dout[7:0];ready[1]<=1;end
    if(bomb_ack)begin bomb_req<=0;pend[req_ch]<=0;ready[req_ch]<=0;end
    else if(ready[0]||ready[1])bomb_req<=1;
   end
  end
 end
endmodule
