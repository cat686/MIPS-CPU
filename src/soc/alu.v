`timescale 1ns / 1ps
`include "headder.vh"

module ALU (
    // ===============================
    // 时序控制信号
    // ===============================
    input  wire        clk,
    input  wire        rst,

    // ===============================
    // 运算输入
    // ===============================
    input  wire [31:0] a,           // rs_val 或 shamt(sa) 或 pc
    input  wire [31:0] b,           // rt_val 或 imm
    input  wire [3:0]  alu_type,    // 运算类型
    input  wire        valid,       // 流水线有效信号(idex_v)
    input  wire        mem_stall,    // 外部暂停信号

    // ===============================
    // 分支相关
    // ===============================
    input  wire [3:0]  br_type,     // 分支类型 (注意：header中是4位，input定义需修正为[3:0])
    input  wire [31:0] pc,          // 当前指令 PC
    input  wire [31:0] rs_v,        // 原始 RS 值（用于比较）
    input  wire [31:0] imm,         // 立即数（用于计算目标地址）

    // ===============================
    // 运算输出
    // ===============================
    output reg  [31:0] out,         // ALU 运算结果
    output reg         jump,        // 是否跳转/分支成立
    output reg  [31:0] branch,      // 跳转目标地址
    output reg         alu_stall    // ALU 请求暂停流水线
);

    // ==========================================================
    // 1. 基础算术逻辑运算 (组合逻辑)
    // ==========================================================
    reg [31:0] logic_res;
    wire [63:0] mul_full_res;
    // 移位操作数处理: 
    // 根据 Decode，移位时 A=SA(shamt) 或 RS，B=RT。
    // Verilog 移位操作符右侧应为移位量，所以是 b << a[4:0]
    wire [4:0] shamt = a[4:0]; 

    always @(*) begin
        case (alu_type)
            `ADD:  logic_res = a + b;
            `SUB:  logic_res = a - b;
            `AND:  logic_res = a & b;
            `OR:   logic_res = a | b;
            `XOR:  logic_res = a ^ b;
            `LUI:  logic_res = b; // Decode中LUI将立即数置于高位放入B通道
            
            // 比较指令
            `SLT:  logic_res = ($signed(a) < $signed(b)) ? 32'd1 : 32'd0;
            
            // 移位指令 (B是被移位值, A是移位量)
            `SLL:  logic_res = b << shamt;
            `SRL:  logic_res = b >> shamt;
            `SRA:  logic_res = $signed(b) >>> shamt;
            
            // 乘法指令结果在组合逻辑阶段先不输出，由时序逻辑控制
            `MUL:  logic_res = mul_full_res[31:0]; // 乘法结果的低32位

            default: logic_res = 32'b0;
        endcase
    end

    // ==========================================================
    // 2. 乘法指令的时序控制(ip核)
    localparam MUL_LATENCY = 3;//乘法四个周期
    MulPipe mul_inst (
        .clk(clk),
        .rst(rst),
        .a(a),
        .b(b),
        .result(mul_full_res)
    );

    // 乘法指令需要等待结果，其他指令不需要
    reg [3:0]  mul_cnt;

    // 关键点：内部状态不依赖 alu_stall
    // 只在 valid 时启动
    // ======================================================

    always @(posedge clk) begin
        if (rst) begin
            mul_cnt <= 0;
        end
        // 只有在没有外部 stall 的情况下才进行乘法计数
        else if(!mem_stall)begin
            // 如果遇到乘法指令，并且计数器不是已经完成 (cnt == MUL_LATENCY)
            if (valid && (alu_type == `MUL) && (mul_cnt < MUL_LATENCY)) begin
                mul_cnt <= mul_cnt + 1;
            end
            // 如果乘法已经完成，或者不是乘法指令，重置计数器
            else if (mul_cnt >= MUL_LATENCY || (valid && (alu_type != `MUL))) begin
                mul_cnt <= 0;
            end
        end
    end

    
    always @(*) begin
        alu_stall = valid && (alu_type == `MUL) && (mul_cnt < MUL_LATENCY); 
    end



    // ==========================================================
    // 3. 分支跳转判定与目标计算
    // ==========================================================
    wire [31:0] pc_plus_4 = pc + 32'd4;
    wire [31:0] pc_plus_8 = pc + 32'd8;
    wire [31:0] branch_target = pc_plus_4 + (imm << 2); // 相对跳转: PC+4 + offset*4
    wire [31:0] jump_target   = {pc[31:28], imm[27:0]}; // 绝对跳转 J/JAL (imm在Decode已处理部分)
    
    always @(*) begin
        // 默认不跳转
        jump = 1'b0;
        branch = 32'b0;

        if (valid) begin
            case (br_type)
                `BEQ: begin
                    if (rs_v == b) begin // 此时 b 输入的是 rt_val
                        jump = 1'b1;
                        branch = branch_target;
                    end
                end
                `BNE: begin
                    if (rs_v != b) begin
                        jump = 1'b1;
                        branch = branch_target;
                    end
                end
                `BGEZ: begin
                    if ($signed(rs_v) >= 0) begin
                        jump = 1'b1;
                        branch = branch_target;
                    end
                end
                `BGTZ: begin
                    if ($signed(rs_v) > 0) begin
                        jump = 1'b1;
                        branch = branch_target;
                    end
                end
                `BLEZ: begin
                    if ($signed(rs_v) <= 0) begin
                        jump = 1'b1;
                        branch = branch_target;
                    end
                end
                `BLTZ: begin
                    if ($signed(rs_v) < 0) begin
                        jump = 1'b1;
                        branch = branch_target;
                    end
                end
                
                // 绝对跳转
                `J: begin
                    jump = 1'b1;
                    branch = jump_target;
                end
                `JAL: begin
                    jump = 1'b1;
                    branch = jump_target;
                end
                
                // 寄存器跳转
                `JR: begin
                    jump = 1'b1;
                    branch = rs_v;
                end
                `JALR: begin
                    jump = 1'b1;
                    branch = rs_v;
                end
                
                default: begin
                    jump = 1'b0;
                end
            endcase
        end
    end

    // ==========================================================
    // 4. 最终结果输出选择
    // ==========================================================
    always @(*) begin
        // 对于 JAL 和 JALR，需要将返回地址 (PC+8) 写入寄存器
        if (br_type == `JAL || br_type == `JALR) begin
            out = pc_plus_8;
        end
        else begin
            out = logic_res;
        end
    end

endmodule
