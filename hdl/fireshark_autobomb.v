// Fire Shark/Same/Korea Auto Bomb (Syl 2026-12-27). 2P simultaneous
// address-indexed channels (struct swap copies pass shadows), 1P
// alternating single channel. Level substitution, port-B flag edge.
module fireshark_autobomb #(parameter [7:0] GRACE_FRAMES=8'd75)(
 input wire clk,rst,en,fs_1p,setting,invincible,in_game,paused,vbl,cpu_cen,
 input wire ram_wr_uds,ram_wr_lds,input wire [22:0] cpu_a,input wire [15:0] cpu_dout,
 output wire subst,output wire [15:0] subst_data,
 output reg bomb_req,output wire [13:0] bomb_addr,output wire [15:0] bomb_data,
 input wire bomb_ack);
 wire [22:0] H0=fs_1p?23'h06096d:23'h060b6d;
 wire [22:0] H1=23'h060b9d;
 wire [22:0] SLOT=fs_1p?23'h06091d:23'h060b1d;
 wire [22:0] AREA=fs_1p?23'h060d8e:23'h060f56;
 wire [22:0] SCROLL=fs_1p?23'h060d50:23'h060f09;
 reg [7:0] hdr[0:1]; reg [15:0] flags[0:1],stock[0:1],slot,area,scroll;
 reg [7:0] grace[0:1]; reg [3:0] delay[0:1]; reg pend[0:1]; reg vbl_z;
 wire tick=vbl&&!vbl_z; wire bomb_active=slot!=0;
 wire forbidden=(area==0&&scroll<16'h28)||area>16'h76||(area==16'h76&&scroll>=16'h28);
 wire hit0=ram_wr_uds&&cpu_a==H0&&cpu_dout[15:8]==8'hc0&&!hdr[0][6];
 wire hit1=!fs_1p&&ram_wr_uds&&cpu_a==H1&&cpu_dout[15:8]==8'hc0&&!hdr[1][6];
 wire base=en&&setting&&in_game&&!invincible;
 wire save0=base&&hit0&&((!forbidden&&stock[0]!=0)||grace[0]!=0||bomb_active||pend[1]);
 wire save1=base&&hit1&&((!forbidden&&stock[1]!=0)||grace[1]!=0||bomb_active||pend[0]);
 assign subst=save0||save1;
 assign subst_data={cpu_dout[15:8]&8'hbf,cpu_dout[7:0]};
 // request channel 0 priority
 wire req_ch = pend[0]&&delay[0]==0 ? 1'b0 : 1'b1;
 assign bomb_addr = fs_1p?14'h096e:(req_ch?14'h0b9e:14'h0b6e);
 assign bomb_data = flags[req_ch]|16'h0008;
 integer i;
 always @(posedge clk) begin
  vbl_z<=rst?0:vbl;
  if(rst||!en) begin
   for(i=0;i<2;i=i+1)begin hdr[i]<=0;flags[i]<=0;stock[i]<=0;grace[i]<=0;delay[i]<=0;pend[i]<=0;end
   slot<=0;area<=0;scroll<=0;bomb_req<=0;
  end else begin
   if(cpu_cen&&ram_wr_uds&&cpu_a==H0)hdr[0]<=save0?(cpu_dout[15:8]&8'hbf):cpu_dout[15:8];
   if(cpu_cen&&ram_wr_uds&&cpu_a==H1)hdr[1]<=save1?(cpu_dout[15:8]&8'hbf):cpu_dout[15:8];
   if(cpu_cen&&cpu_a==H0+1)begin if(ram_wr_uds)flags[0][15:8]<=cpu_dout[15:8];if(ram_wr_lds)flags[0][7:0]<=cpu_dout[7:0];end
   if(cpu_cen&&cpu_a==H1+1)begin if(ram_wr_uds)flags[1][15:8]<=cpu_dout[15:8];if(ram_wr_lds)flags[1][7:0]<=cpu_dout[7:0];end
   if(cpu_cen&&cpu_a==H0+7)begin if(ram_wr_uds)stock[0][15:8]<=cpu_dout[15:8];if(ram_wr_lds)stock[0][7:0]<=cpu_dout[7:0];end
   if(cpu_cen&&cpu_a==H1+7)begin if(ram_wr_uds)stock[1][15:8]<=cpu_dout[15:8];if(ram_wr_lds)stock[1][7:0]<=cpu_dout[7:0];end
   if(cpu_cen&&cpu_a==SLOT)begin if(ram_wr_uds)slot[15:8]<=cpu_dout[15:8];if(ram_wr_lds)slot[7:0]<=cpu_dout[7:0];end
   if(cpu_cen&&cpu_a==AREA)begin if(ram_wr_uds)area[15:8]<=cpu_dout[15:8];if(ram_wr_lds)area[7:0]<=cpu_dout[7:0];end
   if(cpu_cen&&cpu_a==SCROLL)begin if(ram_wr_uds)scroll[15:8]<=cpu_dout[15:8];if(ram_wr_lds)scroll[7:0]<=cpu_dout[7:0];end
   if(!setting||!in_game)begin
    for(i=0;i<2;i=i+1)begin grace[i]<=0;delay[i]<=0;pend[i]<=0;end bomb_req<=0;
   end else begin
    if(save0&&cpu_cen)begin
      if(grace[0]==0)grace[0]<=GRACE_FRAMES;
      if(!forbidden&&stock[0]!=0&&!bomb_active&&!pend[0]&&!pend[1]&&grace[0]==0)begin pend[0]<=1;delay[0]<=15;end
    end else if(tick&&!paused&&grace[0]!=0)grace[0]<=grace[0]-1;
    if(save1&&cpu_cen)begin
      if(grace[1]==0)grace[1]<=GRACE_FRAMES;
      if(!forbidden&&stock[1]!=0&&!bomb_active&&!pend[0]&&!pend[1]&&grace[1]==0)begin pend[1]<=1;delay[1]<=15;end
    end else if(tick&&!paused&&grace[1]!=0)grace[1]<=grace[1]-1;
    if(bomb_ack)begin bomb_req<=0;pend[req_ch]<=0;flags[req_ch][3]<=1;end
    else begin
      if(pend[0]&&delay[0]!=0)delay[0]<=delay[0]-1;
      if(pend[1]&&delay[1]!=0)delay[1]<=delay[1]-1;
      if((pend[0]&&delay[0]<=1)||(pend[1]&&delay[1]<=1))bomb_req<=1;
    end
   end
  end
 end
endmodule
