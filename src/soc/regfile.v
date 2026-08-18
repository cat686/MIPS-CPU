`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2026/01/13 12:08:24
// Design Name: 
// Module Name: regfile
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////


module regfile(
    input wire clk,
    input wire rst,
    input wire [4:0]rs0,
    input wire [4:0]rt0,
    input wire [4:0]rs1,
    input wire [4:0]rt1,
    input wire [4:0]rd0,
    input wire [4:0]rd1,
    input wire [31:0]data0,
    input wire [31:0]data1,
    input wire reg_wen0,
    input wire reg_wen1,
    output wire [31:0]rs0_val,
    output wire [31:0]rt0_val,
    output wire [31:0]rs1_val,
    output wire [31:0]rt1_val
    );
    reg [31:0]regs[31:0];
    
    wire [31:0]regs_next[31:0];
    assign regs_next[0] = 32'b0;
    
    genvar i;
    generate
        for(i = 1 ; i <= 31 ; i = i +1)begin
            // LAB5修改：寄存器堆扩展为双写端口。
            // 同一周期 lane0 和 lane1 写同一个非零寄存器时，lane1 是程序顺序中较年轻的指令，最终值应覆盖 lane0。
            assign regs_next[i]=((~|(rd1^i[4:0]))&reg_wen1)?data1:
                                ((~|(rd0^i[4:0]))&reg_wen0)?data0:regs[i];
        end
    endgenerate
    // LAB5修改：四个读端口都从 regs_next 读取，实现同周期写优先。
    // 优先级为 lane1 写值 > lane0 写值 > 原寄存器值，与 WB 提交顺序保持一致。
    assign rs0_val = regs_next[rs0];
    assign rt0_val = regs_next[rt0];
    assign rs1_val = regs_next[rs1];
    assign rt1_val = regs_next[rt1];
    
    integer j;
    always @(posedge clk)begin
        if(rst)begin
            for (j = 0; j < 32; j = j + 1) begin
                regs[j[4:0]] <= 32'b0;
            end
        end else begin
            for (j = 0; j < 32; j = j + 1) begin
                regs[j[4:0]] <= regs_next[j[4:0]];
            end
        end
    end
endmodule
