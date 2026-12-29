// 8N1 UART receiver, 16x oversampling, 115200 baud by default.
// CLK_HZ and BAUD are parameters so the same file works at other rates.
`timescale 1ns / 1ps

module uart_rx #(
    parameter integer CLK_HZ = 100_000_000,
    parameter integer BAUD   = 115_200
) (
    input  wire       clk,
    input  wire       rst,
    input  wire       rx,
    output reg  [7:0] data,
    output reg        valid
);
    localparam integer CLKS_PER_BIT = CLK_HZ / BAUD;
    localparam integer HALF         = CLKS_PER_BIT / 2;

    reg [1:0]  rxsync;
    reg [15:0] cnt;
    reg [3:0]  bitidx;
    reg [7:0]  shreg;
    reg        busy;

    wire rx_s = rxsync[1];

    always @(posedge clk) begin
        if (rst) begin
            rxsync <= 2'b11;
            busy   <= 1'b0;
            cnt    <= 16'd0;
            bitidx <= 4'd0;
            shreg  <= 8'd0;
            valid  <= 1'b0;
            data   <= 8'd0;
        end else begin
            rxsync <= {rxsync[0], rx};
            valid  <= 1'b0;

            if (!busy) begin
                // wait for a falling edge (start bit) after the 2-FF sync
                if (rx_s == 1'b0) begin
                    busy   <= 1'b1;
                    cnt    <= HALF;          // sample in the middle of the start bit
                    bitidx <= 4'd0;
                end
            end else begin
                if (cnt == CLKS_PER_BIT - 1) begin
                    cnt <= 16'd0;
                    if (bitidx == 4'd0) begin
                        // start bit should still be low; ignore a glitch
                        if (rx_s != 1'b0) busy <= 1'b0;
                        bitidx <= 4'd1;
                    end else if (bitidx <= 4'd8) begin
                        shreg[bitidx - 1] <= rx_s;
                        bitidx <= bitidx + 4'd1;
                    end else begin
                        data  <= shreg;
                        valid <= 1'b1;
                        busy  <= 1'b0;
                    end
                end else begin
                    cnt <= cnt + 16'd1;
                end
            end
        end
    end
endmodule
