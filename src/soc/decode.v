`include "headder.vh"

module Decode (
    // ===============================
    // 输入
    // ===============================
    input  wire [31:0] inst,

    // ===============================
    // 寄存器地址
    // ===============================
    output reg  [4:0]  rs,
    output reg  [4:0]  rt,
    output reg  [4:0]  rd,

    // ===============================
    // 写回控制
    // ===============================
    output reg         reg_wen,

    // ===============================
    // 立即数
    // ===============================
    output reg  [31:0] imm,

    // ===============================
    // ALU 控制
    // ===============================
    output reg  [3:0]  alu_type,
    output reg  [1:0]  A,
    output reg  [1:0]  B,

    // ===============================
    // 数据存储器控制
    // ===============================
    output reg         dmem_ren,
    output reg         dmem_wen,
    output reg         dmem_use_be,

    // ===============================
    // 分支控制
    // ===============================
    output reg  [3:0]  br_type,
    output reg         datatoreg,
    output reg         use_rs,
    output reg         use_rt,
    output reg         is_branch_type
);

    // ==========================================================
    // 指令字段拆分
    // ==========================================================
    wire [5:0] op    = inst[31:26];
    wire [4:0] rs_i  = inst[25:21];
    wire [4:0] rt_i  = inst[20:16];
    wire [4:0] rd_i  = inst[15:11];
    wire [4:0] sa    = inst[10:6];
    wire [5:0] func  = inst[5:0];
    wire [15:0] imm16 = inst[15:0];
    wire [25:0] target = inst[25:0];

    // ==========================================================
    // 组合逻辑译码
    // ==========================================================
    always @(*) begin

        // ===============================
        // 默认值（防止锁存器）
        // ===============================
        rs = rs_i;
        rt = rt_i;
        rd = rd_i;

        reg_wen = 0;
        imm = {{16{imm16[15]}}, imm16};   // 默认符号扩展
        alu_type = `ADD;
        A = `A_RS;
        B = `B_RT;

        dmem_ren = 0;
        dmem_wen = 0;
        dmem_use_be = 0;

        br_type = `NOP;
        datatoreg = 0;
        use_rs = 0;
        use_rt = 0;
        is_branch_type = 0;

        // ======================================================
        // op==000000
        // ======================================================
        if (op == 6'b000000) begin
            case (func)

                // ADDU
                6'b100001: begin
                    alu_type = `ADD;
                    reg_wen = 1;
                    use_rs = 1;
                    use_rt = 1;
                end

                // ADD
                6'b100000: begin
                    alu_type = `ADD;
                    reg_wen = 1;
                    use_rs = 1;
                    use_rt = 1;
                end

                // SUB
                6'b100010: begin
                    alu_type = `SUB;
                    reg_wen = 1;
                    use_rs = 1;
                    use_rt = 1;
                end
                // SUBU
                6'b100011: begin
                    alu_type = `SUB;
                    reg_wen = 1;
                    use_rs = 1;
                    use_rt = 1;
                end

                // SLT
                6'b101010: begin
                    alu_type = `SLT;
                    reg_wen = 1;
                    use_rs = 1;
                    use_rt = 1;
                end

                // AND
                6'b100100: begin
                    alu_type = `AND;
                    reg_wen = 1;
                    use_rs = 1;
                    use_rt = 1;
                end

                // OR
                6'b100101: begin
                    alu_type = `OR;
                    reg_wen = 1;
                    use_rs = 1;
                    use_rt = 1;
                end

                // XOR
                6'b100110: begin
                    alu_type = `XOR;
                    reg_wen = 1;
                    use_rs = 1;
                    use_rt = 1;
                end

                // SLL
                6'b000000: begin
                    alu_type = `SLL;
                    reg_wen = 1;
                    A = `A_SA;
                    B = `B_RT;
                    use_rt = 1;
                    imm = {27'b0, sa};
                end

                // SRL
                6'b000010: begin
                    alu_type = `SRL;
                    reg_wen = 1;
                    A = `A_SA;
                    B = `B_RT;
                    use_rt = 1;
                    imm = {27'b0, sa};
                end

                // SRA
                6'b000011: begin
                    alu_type = `SRA;
                    reg_wen = 1;
                    A = `A_SA;
                    B = `B_RT;
                    use_rt = 1;
                    imm = {27'b0, sa};
                end

                6'b000100: begin // SLLV
                    alu_type = `SLL;
                    reg_wen = 1;
                    A = `A_RS;
                    B = `B_RT;
                    use_rs = 1;
                    use_rt = 1;
                end
                6'b000110: begin // SRLV
                    alu_type = `SRL;
                    reg_wen = 1;
                    A = `A_RS;
                    B = `B_RT;
                    use_rs = 1;
                    use_rt = 1;
                end
                6'b000111: begin // SRAV
                    alu_type = `SRA;
                    reg_wen = 1;
                    A = `A_RS;
                    B = `B_RT;
                    use_rs = 1;
                    use_rt = 1;
                end

                // JR
                6'b001000: begin
                    br_type = `JR;
                    is_branch_type = 1;
                    use_rs = 1;
                end

                // JALR
                6'b001001: begin
                    br_type = `JALR;
                    is_branch_type = 1;
                    reg_wen = 1;
                    use_rs = 1;
                end

                default: ;
            endcase
        end

        // ======================================================
        // 其他指令（op != 000000）
        // ======================================================
        else begin
            case (op)
                
                // MUL
                6'b011100: begin
                    alu_type = `MUL;  
                    reg_wen = 1;      // 写回rd寄存器
                    use_rs = 1;       // 使用rs寄存器（乘数1）
                    use_rt = 1;       // 使用rt寄存器（乘数2）
                end

                // ORI
                6'b001101: begin
                    alu_type = `OR;
                    reg_wen = 1;
                    imm = {16'b0, imm16}; // 零扩展
                    B = `B_SI;
                    use_rs = 1;
                    rd = rt_i;
                end

                // ANDI
                6'b001100: begin
                    alu_type = `AND;
                    reg_wen = 1;
                    imm = {16'b0, imm16};
                    B = `B_SI;
                    use_rs = 1;
                    rd = rt_i;
                end

                // XORI
                6'b001110: begin
                    alu_type = `XOR;
                    reg_wen = 1;
                    imm = {16'b0, imm16};
                    B = `B_SI;
                    use_rs = 1;
                    rd = rt_i;
                end

                // ADDIU
                6'b001001: begin
                    alu_type = `ADD;
                    reg_wen = 1;
                    B = `B_SI;
                    use_rs = 1;
                    rd = rt_i;
                end

                // ADDI
                6'b001000: begin
                    alu_type = `ADD;
                    reg_wen = 1;
                    B = `B_SI;
                    use_rs = 1;
                    rd = rt_i;
                end

                // LUI
                6'b001111: begin
                    alu_type = `LUI;
                    reg_wen = 1;
                    imm = {imm16, 16'b0};
                    B = `B_SI;
                    rd = rt_i; // LUI使用rt作为目的寄存器
                end

                // LW
                6'b100011: begin
                    dmem_ren = 1;
                    datatoreg = 1;
                    reg_wen = 1;
                    B = `B_SI;
                    use_rs = 1;
                    rd = rt_i;
                end

                // LB
                6'b100000: begin
                    dmem_ren = 1;
                    datatoreg = 1;
                    reg_wen = 1;
                    dmem_use_be = 1;
                    B = `B_SI;
                    use_rs = 1;
                    rd = rt_i;
                end

                // SW
                6'b101011: begin
                    dmem_wen = 1;
                    B = `B_SI;
                    use_rs = 1;
                    use_rt = 1;
                end

                // SB
                6'b101000: begin
                    dmem_wen = 1;
                    dmem_use_be = 1;
                    B = `B_SI;
                    use_rs = 1;
                    use_rt = 1;
                end

                // BEQ
                6'b000100: begin
                    br_type = `BEQ;
                    is_branch_type = 1;
                    use_rs = 1;
                    use_rt = 1;
                end

                // BNE
                6'b000101: begin
                    br_type = `BNE;
                    is_branch_type = 1;
                    use_rs = 1;
                    use_rt = 1;
                end
                
                
                6'b000110: begin // BLEZ
                    br_type = `BLEZ;
                    is_branch_type = 1;
                    use_rs = 1;
                end
                
                6'b000001: begin // BLTZ/BGEZ 共用op，通过rt区分
                    case (rt_i) // rt_i = inst[20:16]
                        5'b00000: begin // BLTZ：rt=00000
                            br_type = `BLTZ;
                            is_branch_type = 1;
                            use_rs = 1;
                        end
                        5'b00001: begin // BGEZ：rt=00001
                            br_type = `BGEZ;
                            is_branch_type = 1;
                            use_rs = 1;
                        end
                        default: ; // 其他rt值为无效指令，按默认值处理
                    endcase
                end

                // BGTZ
                6'b000111: begin
                    br_type = `BGTZ;
                    is_branch_type = 1;
                    use_rs = 1;
                end

                // J
                6'b000010: begin
                    br_type = `J;
                    is_branch_type = 1;
                    imm = {4'b0, target, 2'b00};
                end

                // JAL
                6'b000011: begin
                    br_type = `JAL;
                    is_branch_type = 1;
                    reg_wen = 1;
                    rd = 5'd31;
                    imm = {4'b0, target, 2'b00};
                end

                default: ;
            endcase
        end
    end

endmodule
