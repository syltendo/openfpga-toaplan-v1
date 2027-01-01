// toaplan_speed_control -- live Ship/Plane Speed buttons
// (Syl, 2027-01-01). The persistent menu setting is the
// starting level; L steps down and R steps up during play,
// clamped to Original/+25%/+50%. Changing the menu setting
// itself also applies immediately and becomes the new level.
// Either pad may adjust the shared level. A short brightness
// pulse train confirms a change: one pulse for Original, two
// for +25%, three for +50%. Presses at either end, while the
// Pocket menu is open, or L+R together do nothing.
module toaplan_speed_control(
    input  wire       clk,
    input  wire       rst,
    input  wire       en,
    input  wire       osd_shown,
    input  wire       frame_tick,
    input  wire [1:0] menu_level,
    input  wire       down_btn,
    input  wire       up_btn,
    output reg  [1:0] level = 2'd0,
    output wire       feedback_dim
);
    wire [1:0] menu_clean = menu_level == 2'd3 ? 2'd0 : menu_level;
    reg [1:0] menu_z = 2'd0;
    reg down_z = 1'b0, up_z = 1'b0;
    reg [2:0] pulses_left = 3'd0;
    reg [2:0] pulse_phase = 3'd0;

    wire down_edge = en & down_btn & ~down_z & ~up_btn & ~osd_shown;
    wire up_edge   = en & up_btn & ~up_z & ~down_btn & ~osd_shown;

    assign feedback_dim = pulses_left != 0 && pulse_phase < 3'd3;

    always @(posedge clk) begin
        down_z <= down_btn;
        up_z <= up_btn;
        menu_z <= menu_clean;
        if (rst) begin
            level <= menu_clean;
            pulses_left <= 3'd0;
            pulse_phase <= 3'd0;
        end else begin
            if (frame_tick && pulses_left != 0) begin
                if (pulse_phase == 3'd5) begin
                    pulse_phase <= 3'd0;
                    pulses_left <= pulses_left - 3'd1;
                end else begin
                    pulse_phase <= pulse_phase + 3'd1;
                end
            end
            if (en && menu_clean != menu_z) begin
                level <= menu_clean;
                pulses_left <= {1'b0, menu_clean} + 3'd1;
                pulse_phase <= 3'd0;
            end else if (down_edge && level != 2'd0) begin
                level <= level - 2'd1;
                pulses_left <= {1'b0, level};
                pulse_phase <= 3'd0;
            end else if (up_edge && level != 2'd2) begin
                level <= level + 2'd1;
                pulses_left <= {1'b0, level} + 3'd2;
                pulse_phase <= 3'd0;
            end
        end
    end
endmodule
