// toaplan_speed_control -- live speed buttons (Syl,
// 2027-01-02). There is no menu setting: every reset/launch
// starts at Original, L steps down and R steps up during
// play, clamped to Original/+25%/+50%. Status bits 29:28
// (the removed Ship/Plane Speed setting, saved id 28 now an
// orphan) are never read here, so their leaked 1s are inert.
// Either pad may adjust the shared level. A short brightening
// pulse train confirms a change: one pulse for Original, two
// for +25%, three for +50%. It brightens, never dims: the
// first version reused the 75% button-pause dim and read as a
// stray dark frame (Syl, 2027-01-02), and it starts on the
// next frame tick so pulses cover whole frames only, never a
// partial frame from the asynchronous button press. Presses
// at either end, while the Pocket menu is open, or L+R
// together do nothing.
module toaplan_speed_control(
    input  wire       clk,
    input  wire       rst,
    input  wire       en,
    input  wire       osd_shown,
    input  wire       frame_tick,
    input  wire       down_btn,
    input  wire       up_btn,
    output reg  [1:0] level = 2'd0,
    output wire       feedback_bright
);
    reg down_z = 1'b0, up_z = 1'b0;
    reg [2:0] pulses_left = 3'd0;
    reg [2:0] pulse_phase = 3'd0;

    wire down_edge = en & down_btn & ~down_z & ~up_btn & ~osd_shown;
    wire up_edge   = en & up_btn & ~up_z & ~down_btn & ~osd_shown;

    // Phase 0 is the wait for the next frame tick after the
    // press; phases 1-3 are the bright whole frames, 4-5 and
    // the next 0 are the dark-free gap between pulses.
    assign feedback_bright = pulses_left != 0 &&
                             pulse_phase >= 3'd1 &&
                             pulse_phase <= 3'd3;

    always @(posedge clk) begin
        down_z <= down_btn;
        up_z <= up_btn;
        if (rst) begin
            level <= 2'd0;  // Original at every launch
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
            if (down_edge && level != 2'd0) begin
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
