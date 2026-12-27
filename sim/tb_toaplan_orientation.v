// Unit test for toaplan_orientation: the Truxton TATE /
// TATE flipped same-direction hardware bug (Syl,
// 2026-12-27) and the same-class audit of the other games.
//
// Truxton Orientation choices (status bit 2 rotate, bit 23
// flip): Upright = rotate 1 flip 0, Upright flipped = 1/1,
// TATE = 0/0, TATE flipped = 0/1. With rotate OFF the scaler
// does no rotation (jtframe_pocket_base video_sel = 0), so
// TATE flipped must differ from TATE in the rendering flip
// (flip_force) -- that is the regression this pins. With
// rotate ON, Upright flipped must flip both the scaler sense
// (flip_eff) and the rendering, cancelling back to upright
// in the opposite physical direction, exactly as the old
// Flip/Rotate combination intended.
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
    reg        status_flip = 0, dip_flip = 0;
    wire       flip_eff, flip_force, sw_flip;
    integer    errors = 0;
    integer    i;

    toaplan_orientation dut(.pcb(pcb), .status_flip(status_flip),
                            .dip_flip(dip_flip),
                            .flip_eff(flip_eff),
                            .flip_force(flip_force),
                            .sw_flip(sw_flip));

    task expect(input [255:0] what, input exp_eff,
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
        // Truxton (pcb 4): flip from Orientation status bit 23,
        // DIP bit towards the game held at 0, rendering forced.
        // Upright / TATE (flip 0) and Upright flipped / TATE
        // flipped (flip 1) differ only in flip here; rotate
        // (status bit 2) gates the scaler in jtframe base.
        pcb = 4; dip_flip = 0; status_flip = 0;
        expect("truxton upright/tate",        0, 0, 0);
        status_flip = 1;
        expect("truxton upright-flipped/tate-flipped", 1, 1, 0);
        // A leaked/preset DIP flip must not double-flip Truxton.
        dip_flip = 1;
        expect("truxton dip flip ignored",    1, 1, 0);
        status_flip = 0;
        expect("truxton dip flip ignored 0",  0, 0, 0);
        dip_flip = 0;

        // Other vertical games incl Rally: status flip forces.
        for (i = 0; i < 4; i = i + 1) begin
            pcb = (i == 0) ? 2 : (i == 1) ? 5 : (i == 2) ? 6 : 7;
            status_flip = 0; dip_flip = 1;
            expect("vertical flip off, dip ignored", 0, 0, 0);
            status_flip = 1;
            expect("vertical flip on forced",         1, 1, 0);
        end

        // Horizontal games: DIP feed untouched.
        for (i = 0; i < 3; i = i + 1) begin
            pcb = (i == 0) ? 0 : (i == 1) ? 3 : 8;
            status_flip = 1; dip_flip = 0;
            expect("dip-feed flip off, leak ignored", 0, 0, 0);
            dip_flip = 1;
            expect("dip-feed flip on to game",        1, 0, 1);
        end

        if (errors == 0) $display("PASS tb_toaplan_orientation");
        else $display("FAIL tb_toaplan_orientation: %0d errors", errors);
        $finish;
    end
endmodule
