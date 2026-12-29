//============================================================================
// outzone_autobomb -- Out Zone / Harder Auto Bomb (Syl, 2026-12-27).
// Two simultaneous players, separate stocks, one shared bomb.
// Only contact death (header bit 5) is intercepted; fall (bit 6)
// and energy (bit 4) deaths are excluded. Bomb gives no native
// invincibility, so 75-frame grace is the protection. Injection
// substitutes the player's input-edge word (bit 5) and clears
// previous-button state, letting program fire/decrement itself.
// Substitution is LEVEL, never cpu_cen gated (Truxton lesson).
// Program facts in report; headers 241e3a/241eba, stock +1c,
// timer +26, shield +02 bit15, fall +60, bomb flag 240bf8.
//============================================================================
module outzone_autobomb #(parameter [7:0] GRACE_FRAMES = 8'd75)(
 input wire clk, rst, en, setting, invincible, in_game, paused, vbl, cpu_cen,
 input wire ram_wr_uds, ram_wr_lds,
 input wire [22:0] cpu_a, input wire [15:0] cpu_dout,
 output wire subst, output wire [15:0] subst_data);
 localparam [22:0] H1=23'h120f1d,H2=23'h120f5d,I1=23'h120613,I2=23'h120614;
 reg [7:0] hdr[0:1]; reg [15:0] w02[0:1], stock[0:1], timer[0:1];
 reg [15:0] fallhi[0:1], falllo[0:1]; wire fallnz0=(fallhi[0]|falllo[0])!=0; wire fallnz1=(fallhi[1]|falllo[1])!=0; reg [1:0] bombflag;
 reg [7:0] grace[0:1]; reg pending[0:1]; reg [3:0] timeout[0:1];
 reg vbl_z;
 wire tick=vbl&&!vbl_z;
 wire bomb_active=bombflag!=0;
 // player decode helpers via arrays indexed by expressions not synth-friendly; explicit
 wire hit1=ram_wr_uds&&cpu_a==H1&&cpu_dout[15]&&cpu_dout[13]&&!hdr[0][5]&&!cpu_dout[14]&&!cpu_dout[12]&&!cpu_dout[10]&&!hdr[0][6]&&!hdr[0][4]&&!hdr[0][2]&&!w02[0][3]&&!w02[0][4];
 wire hit2=ram_wr_uds&&cpu_a==H2&&cpu_dout[15]&&cpu_dout[13]&&!hdr[1][5]&&!cpu_dout[14]&&!cpu_dout[12]&&!cpu_dout[10]&&!hdr[1][6]&&!hdr[1][4]&&!hdr[1][2]&&!w02[1][3]&&!w02[1][4];
 wire base=en&&setting&&in_game&&!invincible;
 wire save1=base&&hit1&&timer[0]==0&&!w02[0][15]&&!fallnz0&&(stock[0]!=0||grace[0]!=0||bomb_active||pending[1]);
 wire save2=base&&hit2&&timer[1]==0&&!w02[1][15]&&!fallnz1&&(stock[1]!=0||grace[1]!=0||bomb_active||pending[0]);
 wire inj1=base&&pending[0]&&cpu_a==I1&&(ram_wr_uds||ram_wr_lds);
 wire inj2=base&&pending[1]&&cpu_a==I2&&(ram_wr_uds||ram_wr_lds);
 wire clr1=base&&pending[0]&&ram_wr_lds&&cpu_a==H1+23'd1;
 wire clr2=base&&pending[1]&&ram_wr_lds&&cpu_a==H2+23'd1;
 assign subst=save1||save2||inj1||inj2||clr1||clr2;
 assign subst_data=(save1||save2)?(cpu_dout&~16'h2000):
                   (inj1||inj2)?(cpu_dout|16'h0020):(cpu_dout&~16'h0002);
 integer i;
 always @(posedge clk) begin
  vbl_z<=rst?0:vbl;
  if(rst||!en) begin
   for(i=0;i<2;i=i+1) begin hdr[i]<=0;w02[i]<=0;stock[i]<=0;timer[i]<=0;fallhi[i]<=0;falllo[i]<=0;grace[i]<=0;pending[i]<=0;timeout[i]<=0;end
   bombflag<=0;
  end else begin
   // shadows
   if(cpu_cen&&ram_wr_uds&&cpu_a==H1) hdr[0]<=save1?(cpu_dout[15:8]&8'hdf):cpu_dout[15:8];
   if(cpu_cen&&ram_wr_uds&&cpu_a==H2) hdr[1]<=save2?(cpu_dout[15:8]&8'hdf):cpu_dout[15:8];
   if(cpu_cen&&cpu_a==H1+1) begin if(ram_wr_uds)w02[0][15:8]<=cpu_dout[15:8]; if(ram_wr_lds)w02[0][7:0]<=clr1?(cpu_dout[7:0]&8'hfd):cpu_dout[7:0];end
   if(cpu_cen&&cpu_a==H2+1) begin if(ram_wr_uds)w02[1][15:8]<=cpu_dout[15:8]; if(ram_wr_lds)w02[1][7:0]<=clr2?(cpu_dout[7:0]&8'hfd):cpu_dout[7:0];end
   if(cpu_cen&&cpu_a==23'h120f2b) begin if(ram_wr_uds)stock[0][15:8]<=cpu_dout[15:8]; if(ram_wr_lds)stock[0][7:0]<=cpu_dout[7:0];end
   if(cpu_cen&&cpu_a==23'h120f6b) begin if(ram_wr_uds)stock[1][15:8]<=cpu_dout[15:8]; if(ram_wr_lds)stock[1][7:0]<=cpu_dout[7:0];end
   if(cpu_cen&&cpu_a==23'h120f30) begin if(ram_wr_uds)timer[0][15:8]<=cpu_dout[15:8]; if(ram_wr_lds)timer[0][7:0]<=cpu_dout[7:0];end
   if(cpu_cen&&cpu_a==23'h120f70) begin if(ram_wr_uds)timer[1][15:8]<=cpu_dout[15:8]; if(ram_wr_lds)timer[1][7:0]<=cpu_dout[7:0];end
   // Fall shadows follow writes only, byte lane by byte lane.
   // The player handler reads this long every frame; sampling
   // cpu_dout on those read cycles poisoned the shadow with a
   // nonzero bus value and blocked every contact save.
   if(cpu_cen&&cpu_a==23'h120f4d) begin if(ram_wr_uds)fallhi[0][15:8]<=cpu_dout[15:8]; if(ram_wr_lds)fallhi[0][7:0]<=cpu_dout[7:0];end
   if(cpu_cen&&cpu_a==23'h120f4e) begin if(ram_wr_uds)falllo[0][15:8]<=cpu_dout[15:8]; if(ram_wr_lds)falllo[0][7:0]<=cpu_dout[7:0];end
   if(cpu_cen&&cpu_a==23'h120f8d) begin if(ram_wr_uds)fallhi[1][15:8]<=cpu_dout[15:8]; if(ram_wr_lds)fallhi[1][7:0]<=cpu_dout[7:0];end
   if(cpu_cen&&cpu_a==23'h120f8e) begin if(ram_wr_uds)falllo[1][15:8]<=cpu_dout[15:8]; if(ram_wr_lds)falllo[1][7:0]<=cpu_dout[7:0];end
   if(cpu_cen&&ram_wr_uds&&cpu_a==23'h1205fc) bombflag<=cpu_dout[13:12];
   if(!setting||!in_game) begin
    for(i=0;i<2;i=i+1) begin grace[i]<=0;pending[i]<=0;timeout[i]<=0;end
   end else begin
    // saves
    if(save1&&cpu_cen) begin
      if(grace[0]==0) grace[0]<=GRACE_FRAMES;
      if(stock[0]!=0&&!bomb_active&&!pending[1]&&!pending[0]&&grace[0]==0) begin pending[0]<=1;timeout[0]<=8;end
    end else if(tick&&!paused&&grace[0]!=0) grace[0]<=grace[0]-1;
    if(save2&&cpu_cen) begin
      if(grace[1]==0) grace[1]<=GRACE_FRAMES;
      if(stock[1]!=0&&!bomb_active&&!pending[0]&&!pending[1]&&grace[1]==0) begin pending[1]<=1;timeout[1]<=8;end
    end else if(tick&&!paused&&grace[1]!=0) grace[1]<=grace[1]-1;
    // pending completion: bomb flag bit for player rises in shadow write
    if(cpu_cen&&ram_wr_uds&&cpu_a==23'h1205fc) begin
      if(pending[0]&&cpu_dout[12]) pending[0]<=0;
      if(pending[1]&&cpu_dout[13]) pending[1]<=0;
    end
    if(tick&&!paused) begin
      if(pending[0]) begin if(timeout[0]==0)pending[0]<=0;else timeout[0]<=timeout[0]-1;end
      if(pending[1]) begin if(timeout[1]==0)pending[1]<=0;else timeout[1]<=timeout[1]-1;end
    end
   end
  end
 end
endmodule
