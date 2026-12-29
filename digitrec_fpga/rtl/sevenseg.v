// Static 7-segment driver: shows one hex-ish digit on the rightmost display.
// The Nexys A7 display is common-anode: segments and anodes are active low.
// Only AN0 is enabled; the remaining digits are off.
`timescale 1ns / 1ps

module sevenseg (
    input  wire [3:0] digit,
    input  wire       blank,
    output reg  [7:0] seg,   // {DP,G,F,E,D,C,B,A}, active low
    output reg  [7:0] an     // one-hot active low
);

    always @* begin
        an = blank ? 8'hFF : 8'hFE;   // AN0 low = rightmost digit on
        if (blank) begin
            seg = 8'hFF;
        end else begin
            case (digit)
                4'd0: seg = 8'hC0;
                4'd1: seg = 8'hF9;
                4'd2: seg = 8'hA4;
                4'd3: seg = 8'hB0;
                4'd4: seg = 8'h99;
                4'd5: seg = 8'h92;
                4'd6: seg = 8'h82;
                4'd7: seg = 8'hF8;
                4'd8: seg = 8'h80;
                4'd9: seg = 8'h90;
                default: seg = 8'hFF;
            endcase
        end
    end

endmodule
