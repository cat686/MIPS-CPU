module forward(
    // ===============================
    // ID 阶段输入
    // ===============================
    input  wire [4:0]  id_rs,
    input  wire [4:0]  id_rt,
    input  wire [31:0] id_rs_val,
    input  wire [31:0] id_rt_val,
    input  wire        id_use_rs,
    input  wire        id_use_rt,

    // ===============================
    // EX 阶段
    // ===============================
    input  wire        ex_v,
    input  wire [4:0]  ex_rd,
    input  wire        ex_reg_w,
    input  wire [31:0] ex_alu_out,
    input  wire        ex_datatoreg,  // EX 是否为 load

    // ===============================
    // MEM 阶段
    // ===============================
    input  wire        mem_v,
    input  wire [4:0]  mem_rd,
    input  wire        mem_reg_w,
    input  wire [31:0] mem_alu_out,
    input  wire        mem_datatoreg, // MEM 是否为 load
    input  wire [31:0] dmem_rdata,

    // ===============================
    // 输出
    // ===============================
    output reg  [31:0] id_rs_val_f,
    output reg  [31:0] id_rt_val_f,
    output reg         id_data_stall
);

always @(*) begin

    // ==========================================================
    // 默认值：不前递
    // ==========================================================
    id_rs_val_f = id_rs_val;
    id_rt_val_f = id_rt_val;
    id_data_stall = 1'b0;

    // ==========================================================
    // ------------------- 1️⃣ EX阶段前递 -----------------------
    // 优先级最高
    // ==========================================================

    // ---------- rs ----------
    if (id_use_rs && ex_v && ex_reg_w && (ex_rd != 0) && (ex_rd == id_rs)) begin
        
        // 如果 EX 是普通 ALU 指令
        if (~ex_datatoreg) begin
            id_rs_val_f = ex_alu_out;
        end
        else begin
            // 如果 EX 是 load 指令
            // load 数据还没回来 —— 必须 stall
            id_data_stall = 1'b1;
        end
    end

    // ---------- rt ----------
    if (id_use_rt && ex_v && ex_reg_w && (ex_rd != 0) && (ex_rd == id_rt)) begin
        
        if (~ex_datatoreg) begin
            id_rt_val_f = ex_alu_out;
        end
        else begin
            id_data_stall = 1'b1;
        end
    end


    // ==========================================================
    // ------------------- 2️⃣ MEM阶段前递 ----------------------
    // 优先级低于 EX
    // ==========================================================

    // 只有在 EX 没命中的情况下才允许 MEM 前递

    // ---------- rs ----------
    if (id_use_rs && mem_v && mem_reg_w && (mem_rd != 0) &&
        ~(ex_v && ex_reg_w && (ex_rd == id_rs)) &&  // EX优先
        (mem_rd == id_rs)) begin

        if (mem_datatoreg) begin
            id_rs_val_f = dmem_rdata;   // load 数据
        end
        else begin
            id_rs_val_f = mem_alu_out;  // ALU 数据
        end
    end

    // ---------- rt ----------
    if (id_use_rt && mem_v && mem_reg_w && (mem_rd != 0) &&
        ~(ex_v && ex_reg_w && (ex_rd == id_rt)) &&
        (mem_rd == id_rt)) begin

        if (mem_datatoreg) begin
            id_rt_val_f = dmem_rdata;
        end
        else begin
            id_rt_val_f = mem_alu_out;
        end
    end
    
    

end

endmodule

module forward_dual(
    // LAB5修改：双发射转发单元。
    // ID 阶段最多同时有 lane0.rs、lane0.rt、lane1.rs、lane1.rt 四个源操作数；
    // 每个源都按 EX lane1、EX lane0、MEM lane1、MEM lane0、regfile 原值的顺序选择最新可用数据。
    // EX 阶段 load 的数据尚未返回，命中这类依赖时不前递假数据，而是拉起 id_data_stall。
    input  wire        id0_v,
    input  wire [4:0]  id0_rs,
    input  wire [4:0]  id0_rt,
    input  wire [31:0] id0_rs_val,
    input  wire [31:0] id0_rt_val,
    input  wire        id0_use_rs,
    input  wire        id0_use_rt,

    input  wire        id1_v,
    input  wire [4:0]  id1_rs,
    input  wire [4:0]  id1_rt,
    input  wire [31:0] id1_rs_val,
    input  wire [31:0] id1_rt_val,
    input  wire        id1_use_rs,
    input  wire        id1_use_rt,

    input  wire        ex0_v,
    input  wire [4:0]  ex0_rd,
    input  wire        ex0_reg_w,
    input  wire [31:0] ex0_alu_out,
    input  wire        ex0_datatoreg,

    input  wire        ex1_v,
    input  wire [4:0]  ex1_rd,
    input  wire        ex1_reg_w,
    input  wire [31:0] ex1_alu_out,
    input  wire        ex1_datatoreg,

    input  wire        mem0_v,
    input  wire [4:0]  mem0_rd,
    input  wire        mem0_reg_w,
    input  wire [31:0] mem0_alu_out,
    input  wire        mem0_datatoreg,

    input  wire        mem1_v,
    input  wire [4:0]  mem1_rd,
    input  wire        mem1_reg_w,
    input  wire [31:0] mem1_alu_out,
    input  wire        mem1_datatoreg,

    input  wire [31:0] dmem_rdata,

    output reg  [31:0] id0_rs_val_f,
    output reg  [31:0] id0_rt_val_f,
    output reg  [31:0] id1_rs_val_f,
    output reg  [31:0] id1_rt_val_f,
    output reg         id_data_stall
);

always @(*) begin
    id0_rs_val_f = id0_rs_val;
    id0_rt_val_f = id0_rt_val;
    id1_rs_val_f = id1_rs_val;
    id1_rt_val_f = id1_rt_val;
    id_data_stall = 1'b0;

    if (id0_v && id0_use_rs) begin
        if (ex1_v && ex1_reg_w && (ex1_rd != 5'd0) && (ex1_rd == id0_rs)) begin
            if (ex1_datatoreg) id_data_stall = 1'b1;
            else id0_rs_val_f = ex1_alu_out;
        end
        else if (ex0_v && ex0_reg_w && (ex0_rd != 5'd0) && (ex0_rd == id0_rs)) begin
            if (ex0_datatoreg) id_data_stall = 1'b1;
            else id0_rs_val_f = ex0_alu_out;
        end
        else if (mem1_v && mem1_reg_w && (mem1_rd != 5'd0) && (mem1_rd == id0_rs)) begin
            id0_rs_val_f = mem1_datatoreg ? dmem_rdata : mem1_alu_out;
        end
        else if (mem0_v && mem0_reg_w && (mem0_rd != 5'd0) && (mem0_rd == id0_rs)) begin
            id0_rs_val_f = mem0_datatoreg ? dmem_rdata : mem0_alu_out;
        end
    end

    if (id0_v && id0_use_rt) begin
        if (ex1_v && ex1_reg_w && (ex1_rd != 5'd0) && (ex1_rd == id0_rt)) begin
            if (ex1_datatoreg) id_data_stall = 1'b1;
            else id0_rt_val_f = ex1_alu_out;
        end
        else if (ex0_v && ex0_reg_w && (ex0_rd != 5'd0) && (ex0_rd == id0_rt)) begin
            if (ex0_datatoreg) id_data_stall = 1'b1;
            else id0_rt_val_f = ex0_alu_out;
        end
        else if (mem1_v && mem1_reg_w && (mem1_rd != 5'd0) && (mem1_rd == id0_rt)) begin
            id0_rt_val_f = mem1_datatoreg ? dmem_rdata : mem1_alu_out;
        end
        else if (mem0_v && mem0_reg_w && (mem0_rd != 5'd0) && (mem0_rd == id0_rt)) begin
            id0_rt_val_f = mem0_datatoreg ? dmem_rdata : mem0_alu_out;
        end
    end

    if (id1_v && id1_use_rs) begin
        if (ex1_v && ex1_reg_w && (ex1_rd != 5'd0) && (ex1_rd == id1_rs)) begin
            if (ex1_datatoreg) id_data_stall = 1'b1;
            else id1_rs_val_f = ex1_alu_out;
        end
        else if (ex0_v && ex0_reg_w && (ex0_rd != 5'd0) && (ex0_rd == id1_rs)) begin
            if (ex0_datatoreg) id_data_stall = 1'b1;
            else id1_rs_val_f = ex0_alu_out;
        end
        else if (mem1_v && mem1_reg_w && (mem1_rd != 5'd0) && (mem1_rd == id1_rs)) begin
            id1_rs_val_f = mem1_datatoreg ? dmem_rdata : mem1_alu_out;
        end
        else if (mem0_v && mem0_reg_w && (mem0_rd != 5'd0) && (mem0_rd == id1_rs)) begin
            id1_rs_val_f = mem0_datatoreg ? dmem_rdata : mem0_alu_out;
        end
    end

    if (id1_v && id1_use_rt) begin
        if (ex1_v && ex1_reg_w && (ex1_rd != 5'd0) && (ex1_rd == id1_rt)) begin
            if (ex1_datatoreg) id_data_stall = 1'b1;
            else id1_rt_val_f = ex1_alu_out;
        end
        else if (ex0_v && ex0_reg_w && (ex0_rd != 5'd0) && (ex0_rd == id1_rt)) begin
            if (ex0_datatoreg) id_data_stall = 1'b1;
            else id1_rt_val_f = ex0_alu_out;
        end
        else if (mem1_v && mem1_reg_w && (mem1_rd != 5'd0) && (mem1_rd == id1_rt)) begin
            id1_rt_val_f = mem1_datatoreg ? dmem_rdata : mem1_alu_out;
        end
        else if (mem0_v && mem0_reg_w && (mem0_rd != 5'd0) && (mem0_rd == id1_rt)) begin
            id1_rt_val_f = mem0_datatoreg ? dmem_rdata : mem0_alu_out;
        end
    end
end

endmodule
