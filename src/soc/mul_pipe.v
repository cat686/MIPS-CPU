`timescale 1ns / 1ps
`default_nettype none

module MulPipe(
    input  wire        clk,
    input  wire        rst,
    input  wire [31:0] a,
    input  wire [31:0] b,
    output wire [63:0] result
);
    (* use_dsp = "yes" *) reg signed [63:0] product_pipe0;
    reg signed [63:0] product_pipe1;
    reg signed [63:0] product_pipe2;

    always @(posedge clk) begin
        if (rst) begin
            product_pipe0 <= 64'sd0;
            product_pipe1 <= 64'sd0;
            product_pipe2 <= 64'sd0;
        end
        else begin
            product_pipe0 <= $signed(a) * $signed(b);
            product_pipe1 <= product_pipe0;
            product_pipe2 <= product_pipe1;
        end
    end

    assign result = product_pipe2;
endmodule

`default_nettype wire
