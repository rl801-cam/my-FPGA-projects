// 8N1 UART transmitter, parameterised to the same clock/baud as uart_rx.
`timescale 1ns / 1ps

module uart_tx #(
    parameter integer CLK_HZ = 100_000_000,
    parameter integer BAUD   = 115_200
) (
    input  wire       clk,
    input  wire       rst,
    input  wire       send,      // pulse for one clock to start a byte
    input  wire [7:0] data,
    output reg        tx,
    output reg        busy,
    output reg        done       // one-clock pulse when the byte is finished
);
    localparam integer CLKS_PER_BIT = CLK_HZ / BAUD;

    reg [15:0] cnt;
    reg [3:0]  bitidx;
    reg [7:0]  shreg;

    always @(posedge clk) begin
        if (rst) begin
            tx     <= 1'b1;
            busy   <= 1'b0;
            done   <= 1'b0;
            cnt    <= 16'd0;
            bitidx <= 4'd0;
            shreg  <= 8'd0;
        end else begin
            done <= 1'b0;

            if (!busy) begin
                if (send) begin
                    busy   <= 1'b1;
                    shreg  <= data;
                    tx     <= 1'b0;      // start bit
                    cnt    <= 16'd0;
                    bitidx <= 4'd0;
                end
            end else begin
                if (cnt == CLKS_PER_BIT - 1) begin
                    cnt <= 16'd0;
                    if (bitidx == 4'd0) begin
                        tx     <= shreg[0];
                        shreg  <= {1'b0, shreg[7:1]};
                        bitidx <= 4'd1;
                    end else if (bitidx <= 4'd7) begin
                        tx     <= shreg[0];
                        shreg  <= {1'b0, shreg[7:1]};
                        bitidx <= bitidx + 4'd1;
                    end else if (bitidx == 4'd8) begin
                        tx     <= 1'b1;  // stop bit
                        bitidx <= 4'd9;
                    end else begin
                        tx   <= 1'b1;
                        busy <= 1'b0;
                        done <= 1'b1;
                    end
                end else begin
                    cnt <= cnt + 16'd1;
                end
            end
        end
    end
endmodule
