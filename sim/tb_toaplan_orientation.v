// Unit test for toaplan_orientation: the Truxton TATE /
// TATE flipped same-direction hardware bug (Syl,
// 2026-12-27) and the same-class audit of the other games.
//
// Truxton Orientation choices (status bit 2 rotate, bit 23
// flip), degree labels: 0 = rotate 1 flip 0, 180 = 1/1,
// 90 CW = 0/0, 90 CCW = 0/1. With rotate OFF the scaler
// does no rotation (jtframe_pocket_base video_sel = 0), so
// 90 CCW must differ from 90 CW in the rendering flip
// (flip_force) -- that is the first regression this pins.
// With rotate ON, 180 must flip ONLY the scaler sense
// (flip_eff): forcing the rendering flip there too cancels
// back to upright with top-of-screen glitches (Syl
// hardware, 2026-12-27) -- the second regression.
//
// All vertical games (Out Zone 2, Fire Shark 5, Vimana 6,
// Rally Bike 7) now carry merged Orientation like Truxton:
// status bit 23 forces rendering flip, DIP held 0. Horizontal
// games (Zero Wing 0, Hellfire 3, Demon's World 8) keep DIP
// feed, force=0, leaked status bit ignored.
// Run: iverilog -o /tmp/tb_orient sim/tb_toaplan_orientation.v \
//        hdl/toaplan_orientation.v && vvp /tmp/tb_orient
`timescale 1ns/1ps
module tb_toaplan_orientation;
    reg  [3:0] pcb = 0;
    reg        status_flip = 0, status_rotate = 0, dip_flip = 0;
    wire       flip_eff, flip_force, sw_flip;
    integer    errors = 0;
    integer    i;

    toaplan_orientation dut(.pcb(pcb), .status_flip(status_flip),
                            .status_rotate(status_rotate),
                            .dip_flip(dip_flip),
                            .flip_eff(flip_eff),
                            .flip_force(flip_force),
                            .sw_flip(sw_flip));

    task expect_eq(input [255:0] what, input exp_eff,
                input exp_force, input exp_sw);
        begin
            #1;
            if (flip_eff !== exp_eff || flip_force !== exp_force ||
                sw_flip !== exp_sw) begin
                errors = errors + 1;
                $display("FAIL %0s: eff=%b force=%b sw=%b, expected %b/%b/%b",
                         what, flip_eff, flip_force, sw_flip,
                         exp_eff, exp_force, exp_sw);
            end else begin
                $display("ok %0s: eff=%b force=%b sw=%b",
                         what, flip_eff, flip_force, sw_flip);
            end
        end
    endtask

    initial begin
        // Truxton (pcb 4): the four degree choices. 0 and
        // 90 CW render native (force 0); 90 CCW forces the
        // rendering flip (scaler idle); 180 flips only the
        // scaler sense (force 0, no cancelling pair).
        pcb = 4; dip_flip = 0;
        status_rotate = 1; status_flip = 0;
        expect_eq("truxton 0 deg",               0, 0, 0);
        status_flip = 1;
        expect_eq("truxton 180 deg scaler only", 1, 0, 0);
        status_rotate = 0; status_flip = 0;
        expect_eq("truxton 90 CW",               0, 0, 0);
        status_flip = 1;
        expect_eq("truxton 90 CCW forced",       1, 1, 0);
        // A leaked/preset DIP flip must not double-flip Truxton.
        dip_flip = 1;
        expect_eq("truxton dip flip ignored",    1, 1, 0);
        status_flip = 0;
        expect_eq("truxton dip flip ignored 0",  0, 0, 0);
        dip_flip = 0;

        // Other vertical games incl Rally: same four choices,
        // same gating (180 scaler-only, 90 CCW forced).
        for (i = 0; i < 4; i = i + 1) begin
            pcb = (i == 0) ? 2 : (i == 1) ? 5 : (i == 2) ? 6 : 7;
            dip_flip = 1;
            status_rotate = 1; status_flip = 0;
            expect_eq("vertical 0 deg, dip ignored", 0, 0, 0);
            status_flip = 1;
            expect_eq("vertical 180 scaler only",    1, 0, 0);
            status_rotate = 0; status_flip = 0;
            expect_eq("vertical 90 CW",              0, 0, 0);
            status_flip = 1;
            expect_eq("vertical 90 CCW forced",      1, 1, 0);
        end
        dip_flip = 0; status_rotate = 0;

        // Horizontal games: DIP feed untouched.
        for (i = 0; i < 3; i = i + 1) begin
            pcb = (i == 0) ? 0 : (i == 1) ? 3 : 8;
            status_flip = 1; dip_flip = 0;
            expect_eq("dip-feed flip off, leak ignored", 0, 0, 0);
            dip_flip = 1;
            expect_eq("dip-feed flip on to game",        1, 0, 1);
        end

        if (errors == 0) $display("PASS tb_toaplan_orientation");
        else $display("FAIL tb_toaplan_orientation: %0d errors", errors);
        $finish;
    end
endmodule
