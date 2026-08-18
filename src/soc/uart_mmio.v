`timescale 1ns / 1ps
`default_nettype none

module UartMmio #(
    parameter integer CLK_FREQUENCY = 50_000_000,
    parameter integer BAUD_RATE = 9_600
)(
    input  wire        clk,
    input  wire        rst,
    input  wire        rxd,
    output wire        txd,
    input  wire        read_req_i,
    input  wire        write_req_i,
    input  wire        status_sel_i,
    input  wire [7:0]  wdata_i,
    output wire [31:0] rdata_o,
    output wire        stall_o
);

    reg        tx_start;
    reg [7:0]  tx_data;
    wire       tx_busy;

    wire       rx_ready_raw;
    reg        rx_clear;
    wire [7:0] rx_data_raw;
    reg [7:0]  rx_buffer;
    reg        rx_pending;

    async_transmitter #(
        .ClkFrequency(CLK_FREQUENCY),
        .Baud(BAUD_RATE)
    ) transmitter(
        .clk(clk),
        .TxD_start(tx_start),
        .TxD_data(tx_data),
        .TxD(txd),
        .TxD_busy(tx_busy)
    );

    async_receiver #(
        .ClkFrequency(CLK_FREQUENCY),
        .Baud(BAUD_RATE)
    ) receiver(
        .clk(clk),
        .RxD(rxd),
        .RxD_data_ready(rx_ready_raw),
        .RxD_clear(rx_clear),
        .RxD_data(rx_data_raw)
    );

    assign stall_o = write_req_i && ~status_sel_i && tx_busy;
    assign rdata_o = status_sel_i
        ? {30'd0, rx_pending, ~tx_busy}
        : {24'd0, rx_buffer};

    always @(posedge clk) begin
        if (rst) begin
            tx_start  <= 1'b0;
            tx_data   <= 8'd0;
            rx_clear  <= 1'b0;
            rx_buffer <= 8'd0;
            rx_pending <= 1'b0;
        end
        else begin
            tx_start <= 1'b0;
            rx_clear <= 1'b0;

            if (write_req_i && ~status_sel_i && ~tx_busy) begin
                tx_data  <= wdata_i;
                tx_start <= 1'b1;
            end

            if (read_req_i && ~status_sel_i)
                rx_pending <= 1'b0;

            if (rx_ready_raw && ~rx_clear) begin
                if (~rx_pending) begin
                    rx_buffer  <= rx_data_raw;
                    rx_pending <= 1'b1;
                end
                rx_clear <= 1'b1;
            end
        end
    end

endmodule

`default_nettype wire
