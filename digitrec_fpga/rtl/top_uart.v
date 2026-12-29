// Nexys A7 top level: UART in -> MNIST MLP -> UART out.
//
// Protocol
//   host -> fpga : 0xA5, then 784 bytes (pixel/255 scaled to ap_ufixed<8,1>)
//   fpga -> host : 1 byte predicted class, then 10 x int16 LE logits
//
// The HLS core is the io_parallel build (myproject): x is presented as one
// 6272-bit word (784 x 8 bits) with x_ap_vld, started by ap_start, and drops
// ten separate 16-bit logits with ap_done.
`timescale 1ns / 1ps

module top_uart #(
    parameter integer CLK_HZ = 100_000_000,
    parameter integer BAUD   = 115_200,
    parameter integer N_PIX  = 784,
    parameter integer N_LOG  = 10,
    parameter integer LOG_W  = 16
) (
    input  wire clk,
    input  wire rst_n,        // CPU_RESETN, active low on the board
    input  wire uart_rx_pin,
    output wire uart_tx_pin,
    output wire [7:0] seg,
    output wire [7:0] an,
    output wire [1:0] led
);

    wire rst = ~rst_n;

    localparam integer PIX_BITS = N_PIX * 8;

    // ---------------------------------------------------------------- UART PHY
    wire [7:0] rx_data;
    wire       rx_valid;
    uart_rx #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) u_rx (
        .clk(clk), .rst(rst), .rx(uart_rx_pin),
        .data(rx_data), .valid(rx_valid)
    );

    reg        tx_send;
    reg  [7:0] tx_data;
    wire       tx_busy;
    wire       tx_done;
    uart_tx #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) u_tx (
        .clk(clk), .rst(rst), .send(tx_send), .data(tx_data),
        .tx(uart_tx_pin), .busy(tx_busy), .done(tx_done)
    );

    // ----------------------------------------------------------- pixel buffer
    reg [7:0] pix [0:N_PIX-1];
    reg [9:0] wr;                       // 0..783
    wire [PIX_BITS-1:0] x_bus;

    genvar gi;
    generate
        for (gi = 0; gi < N_PIX; gi = gi + 1) begin : g_pack
            assign x_bus[gi*8 +: 8] = pix[gi];
        end
    endgenerate

    // ------------------------------------------------------------- HLS core IO
    reg  ap_start;
    reg  x_vld;
    wire ap_done;
    wire ap_ready;
    wire ap_idle;

    wire [LOG_W-1:0] lo0, lo1, lo2, lo3, lo4, lo5, lo6, lo7, lo8, lo9;

    reg signed [LOG_W-1:0] logit [0:N_LOG-1];
    reg have_pred;

    // registered argmax: one comparison per cycle, so the path to the UART
    // transmit register stays short
    reg signed [LOG_W-1:0] best;
    reg [7:0] pred;
    reg [3:0] pk;

    // -------------------------------------------------------------------- FSM
    localparam [2:0] ST_IDLE  = 3'd0,
                     ST_RECV  = 3'd1,
                     ST_START = 3'd2,
                     ST_WAIT  = 3'd3,
                     ST_PRED  = 3'd4,
                     ST_TX    = 3'd5;

    reg [2:0]  state;
    reg [5:0]  txidx;                   // 0 = class, 1..20 = logit bytes
    reg [23:0] timeout;

    wire [3:0] log_idx  = (txidx - 6'd1) >> 1;             // 0..9
    wire [7:0] log_byte = ((txidx - 6'd1) & 6'd1)
                          ? logit[log_idx][15:8]
                          : logit[log_idx][7:0];
    wire [7:0] tx_byte  = (txidx == 6'd0) ? pred : log_byte;

    integer j;
    always @(posedge clk) begin
        if (rst) begin
            state   <= ST_IDLE;
            wr      <= 10'd0;
            txidx   <= 6'd0;
            tx_send <= 1'b0;
            tx_data <= 8'd0;
            ap_start <= 1'b0;
            x_vld    <= 1'b0;
            timeout  <= 24'd0;
            best     <= {LOG_W{1'b0}};
            pred     <= 8'd0;
            pk       <= 4'd0;
            have_pred <= 1'b0;
            for (j = 0; j < N_PIX; j = j + 1) pix[j] <= 8'd0;
            for (j = 0; j < N_LOG; j = j + 1) logit[j] <= {LOG_W{1'b0}};
        end else begin
            tx_send  <= 1'b0;
            ap_start <= 1'b0;

            case (state)
            ST_IDLE: begin
                wr <= 10'd0;
                if (rx_valid && rx_data == 8'hA5) state <= ST_RECV;
            end

            ST_RECV: begin
                if (rx_valid) begin
                    pix[wr] <= rx_data;
                    if (wr == N_PIX - 1) state <= ST_START;
                    else                 wr    <= wr + 10'd1;
                end
            end

            ST_START: begin
                ap_start <= 1'b1;       // one-cycle start pulse
                x_vld    <= 1'b1;       // holds until ap_done
                timeout  <= 24'd1;
                state    <= ST_WAIT;
            end

            ST_WAIT: begin
                // keep start valid until the core finishes; the HLS FSM goes
                // through a reset/init pass and re-checks ap_start on return
                ap_start <= 1'b1;
                x_vld    <= 1'b1;
                timeout <= timeout + 24'd1;
                if (ap_done) begin
                    logit[0] <= $signed(lo0);
                    logit[1] <= $signed(lo1);
                    logit[2] <= $signed(lo2);
                    logit[3] <= $signed(lo3);
                    logit[4] <= $signed(lo4);
                    logit[5] <= $signed(lo5);
                    logit[6] <= $signed(lo6);
                    logit[7] <= $signed(lo7);
                    logit[8] <= $signed(lo8);
                    logit[9] <= $signed(lo9);
                    x_vld    <= 1'b0;
                    ap_start <= 1'b0;
                    txidx    <= 6'd0;
                    timeout  <= 24'd0;
                    pk       <= 4'd0;
                    state    <= ST_PRED;
                end else if (timeout == 24'hFFFFFF) begin
                    x_vld    <= 1'b0;
                    ap_start <= 1'b0;
                    timeout  <= 24'd0;
                    state    <= ST_IDLE;
                end
            end

            ST_PRED: begin
                // sequential argmax: one signed comparison per cycle
                if (pk == 4'd0) begin
                    best <= logit[0];
                    pred <= 8'd0;
                    pk   <= 4'd1;
                end else begin
                    if (logit[pk] > best) begin
                        best <= logit[pk];
                        pred <= pk;
                    end
                    if (pk == N_LOG - 1) begin
                        have_pred <= 1'b1;
                        state     <= ST_TX;
                    end else begin
                        pk <= pk + 4'd1;
                    end
                end
            end

            ST_TX: begin
                if (!tx_busy && !tx_send) begin
                    tx_data <= tx_byte;
                    tx_send <= 1'b1;
                    if (txidx == 6'd20) begin
                        txidx <= 6'd0;
                        state <= ST_IDLE;
                    end else begin
                        txidx <= txidx + 6'd1;
                    end
                end
            end

            default: state <= ST_IDLE;
            endcase
        end
    end

    assign led = {state == ST_WAIT, state == ST_TX};

    // --------------------------------------------------------------- HLS core
    myproject u_mlp (
        .ap_clk(clk),
        .ap_rst(rst),
        .ap_start(ap_start),
        .ap_done(ap_done),
        .ap_ready(ap_ready),
        .ap_idle(ap_idle),
        .x(x_bus),
        .x_ap_vld(x_vld),
        .layer4_out_0(lo0), .layer4_out_0_ap_vld(),
        .layer4_out_1(lo1), .layer4_out_1_ap_vld(),
        .layer4_out_2(lo2), .layer4_out_2_ap_vld(),
        .layer4_out_3(lo3), .layer4_out_3_ap_vld(),
        .layer4_out_4(lo4), .layer4_out_4_ap_vld(),
        .layer4_out_5(lo5), .layer4_out_5_ap_vld(),
        .layer4_out_6(lo6), .layer4_out_6_ap_vld(),
        .layer4_out_7(lo7), .layer4_out_7_ap_vld(),
        .layer4_out_8(lo8), .layer4_out_8_ap_vld(),
        .layer4_out_9(lo9), .layer4_out_9_ap_vld()
    );

    // ------------------------------------------------------------ 7-seg digit
    sevenseg u_7seg (
        .digit(pred[3:0]),
        .blank(~have_pred),
        .seg(seg),
        .an(an)
    );

endmodule
