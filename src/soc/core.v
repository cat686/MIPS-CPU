`timescale 1ns / 1ps
`include "headder.vh"

module Core(
    input  wire        clk,
    input  wire        rst,
    output wire [31:0] pc_o,//LAB2为止暂时无用
    // LAB2修改：将取指访存从原来的“直接输入指令”改为独立的请求/返回接口。
    // 这样 Core 才能感知指令读是否处于多周期访存，并在 IF 级正确暂停。
    output wire [31:0] inst_addr,
    input  wire [31:0] inst_rdata,
    input  wire [31:0] inst_rdata1,
    input  wire        inst_rdata1_valid,
    input  wire        inst_stall,//LAB2产生，阻塞信号3：指令访存多周期
    input  wire        inst_req_ready,//是否hit
    output wire        inst_req_valid,//发出请求
    output wire        dmem_w,
    output wire        dmem_r,
    output wire [3:0]  be,
    output wire [31:0] dmem_addr,
    output wire [31:0] dmem_wdata,
    input  wire [31:0] dmem_rdata,
    input  wire        dmem_stall// LAB2产生，阻塞信号4：数据访存多周期。即mem_stall
    );

    reg  [31:0] pc;
    reg  [31:0] ifid_pc;
    reg  [31:0] ifid_inst;
    reg         ifid_v;
    // LAB5修改：IF/ID 增加 lane1，保存同一取指束中的较年轻指令。
    // lane0 仍沿用原 ifid_* 信号，保证原 LAB4 控制路径尽量不被扰动。
    reg  [31:0] ifid_pc1;
    reg  [31:0] ifid_inst1;
    reg         ifid_v1;
    // LAB4修改：IF/ID随指令携带BTB命中、预测方向和目标，供EX校验与更新。
    reg         ifid_btb_hit;
    reg         ifid_pred_taken;
    reg  [31:0] ifid_pred_target;
    reg         inst_req_valid_r;
    wire        fit;
    wire        fit_fire;
    // LAB4修改：IF阶段BTB查询结果；raw为原始查表值，使用前会按延迟槽状态屏蔽。
    wire        if_btb_hit;
    wire        if_btb_pred_taken;
    wire [31:0] if_btb_target;
    wire        if_btb_hit_raw;
    wire        if_btb_pred_taken_raw;
    wire [31:0] if_btb_target_raw;
    // LAB4修改：预测失败/旧BTB误命中时重定向；未预测taken需重取延迟槽，其余只修正延迟槽后PC。
    wire        btb_redirect_fire;
    wire [31:0] btb_redirect_target;
    wire        ex_delay_slot_paired;
    // 唯一冲刷信号：fit 分支判断发生在 EX，驱动 PC 更新和 IF/ID 以及 ID/EX 间冲刷
    // fit 表示 EX 级“逻辑上”分支命中；fit_fire 表示该分支本拍真正被流水线接收。
    // LAB2修改：加入 fit_fire，避免 EX/MEM 正在暂停时，冻结在 EX 的分支指令反复改写 PC。
    // LAB4修改：加入BTB后，taken不再直接冲刷，只在预测失败/旧BTB误命中时清错路。
    wire [31:0] fit_pc;
    wire [31:0] fit_target;
    wire        if_stall;

    wire [4:0]  id_rs;
    wire [4:0]  id_rt;
    wire [4:0]  id_rd;
    wire        id_reg_w;
    wire [3:0]  id_alu_type;
    wire [1:0]  id_A;
    wire [1:0]  id_B;
    wire        id_dmem_r;
    wire        id_dmem_w;
    wire        id_dmem_use_be;
    wire [3:0]  id_br_type;
    wire        id_datatoreg;
    wire        id_use_rs;
    wire        id_use_rt;
    wire        id_is_branch;
    wire [31:0] id_imm;
    // LAB5修改：增加第二条译码 lane，并额外在 IF 返回指令束时做一次轻量译码。
    // 这里的 IF 译码只用于判断两条指令能否同拍发射，不替代正式 ID 阶段译码。
    wire [4:0]  id1_rs;
    wire [4:0]  id1_rt;
    wire [4:0]  id1_rd;
    wire        id1_reg_w;
    wire [3:0]  id1_alu_type;
    wire [1:0]  id1_A;
    wire [1:0]  id1_B;
    wire        id1_dmem_r;
    wire        id1_dmem_w;
    wire        id1_dmem_use_be;
    wire [3:0]  id1_br_type;
    wire        id1_datatoreg;
    wire        id1_use_rs;
    wire        id1_use_rt;
    wire        id1_is_branch;
    wire [31:0] id1_imm;
    wire [4:0]  if0_rs;
    wire [4:0]  if0_rt;
    wire [4:0]  if0_rd;
    wire        if0_reg_w;
    wire        if0_dmem_r;
    wire        if0_dmem_w;
    wire        if0_use_rs;
    wire        if0_use_rt;
    wire        if0_is_branch;
    wire [3:0]  if0_alu_type;
    wire [4:0]  if1_rs;
    wire [4:0]  if1_rt;
    wire [4:0]  if1_rd;
    wire        if1_reg_w;
    wire        if1_dmem_r;
    wire        if1_dmem_w;
    wire        if1_use_rs;
    wire        if1_use_rt;
    wire        if1_is_branch;
    wire [3:0]  if1_alu_type;
    wire [31:0] id_rs_val;
    wire [31:0] id_rt_val;
    wire [31:0] id_rs_val_f;
    wire [31:0] id_rt_val_f;
    wire [31:0] id1_rs_val;
    wire [31:0] id1_rt_val;
    wire [31:0] id1_rs_val_f;
    wire [31:0] id1_rt_val_f;
    wire        id_stall;

    reg  [31:0] idex_pc;
    reg  [4:0]  idex_rs;
    reg  [4:0]  idex_rt;
    reg  [4:0]  idex_rd;
    reg  [1:0]  idex_A;
    reg  [1:0]  idex_B;
    reg         idex_reg_w;
    reg         idex_dmem_r;
    reg         idex_dmem_w;
    reg         idex_dmem_use_be;
    reg         idex_datatoreg; // ex 指令是不是 load
    reg  [3:0]  idex_alu_type;
    reg  [31:0] idex_imm;
    reg  [3:0]  idex_br_type;
    reg         idex_use_rs;
    reg         idex_use_rt;
    reg  [31:0] idex_rs_val;
    reg  [31:0] idex_rt_val;
    reg         idex_is_branch;
    // LAB4修改：ID/EX保存取指时预测信息，EX用于比较方向/目标并维护BTB。
    reg         idex_btb_hit;
    reg         idex_pred_taken;
    reg  [31:0] idex_pred_target;
    reg         idex_v;
    // LAB5修改：ID/EX 扩成双 lane，lane1 字段与 lane0 对称。
    // lane0 始终表示程序顺序中较老的指令，lane1 始终表示较年轻的指令。
    reg  [31:0] idex1_pc;
    reg  [4:0]  idex1_rs;
    reg  [4:0]  idex1_rt;
    reg  [4:0]  idex1_rd;
    reg  [1:0]  idex1_A;
    reg  [1:0]  idex1_B;
    reg         idex1_reg_w;
    reg         idex1_dmem_r;
    reg         idex1_dmem_w;
    reg         idex1_dmem_use_be;
    reg         idex1_datatoreg;
    reg  [3:0]  idex1_alu_type;
    reg  [31:0] idex1_imm;
    reg  [3:0]  idex1_br_type;
    reg         idex1_use_rs;
    reg         idex1_use_rt;
    reg  [31:0] idex1_rs_val;
    reg  [31:0] idex1_rt_val;
    reg         idex1_is_branch;
    reg         idex1_v;

    wire [31:0] ex_alu_out;
    wire        ex_is_branch;
    wire [31:0] ex_addr;
    wire [31:0] ex_wdata;
    wire        ex_stall; // EX 阶段综合阻塞（alu和mem合并），产生 stall
    wire [31:0] ex1_alu_out;
    wire [31:0] ex1_addr;
    wire [31:0] ex1_wdata;

    reg  [31:0] exmem_alu_out;
    reg  [31:0] exmem_addr;
    reg  [31:0] exmem_wdata;
    reg         exmem_dmem_r;
    reg         exmem_dmem_w;
    reg         exmem_reg_w;
    reg  [4:0]  exmem_rd;
    reg         exmem_datatoreg; // mem 指令是不是 load
    reg         exmem_v;
    reg  [3:0]  exmem_be;
    // LAB5修改：EX/MEM 增加 lane1，允许两条 ALU 指令同拍向后推进。
    // 访存端口仍保持单端口，前面的发射规则会禁止同拍双访存。
    reg  [31:0] exmem1_alu_out;
    reg  [31:0] exmem1_addr;
    reg  [31:0] exmem1_wdata;
    reg         exmem1_dmem_r;
    reg         exmem1_dmem_w;
    reg         exmem1_reg_w;
    reg  [4:0]  exmem1_rd;
    reg         exmem1_datatoreg;
    reg         exmem1_v;
    reg  [3:0]  exmem1_be;
    wire        mem_stall;

    wire [31:0] dmem_rdata_be;
    reg  [4:0]  wb_rd;
    reg  [31:0] wb_reg_wdata;
    reg         wb_reg_w;
    reg  [4:0]  wb1_rd;
    reg  [31:0] wb1_reg_wdata;
    reg         wb1_reg_w;

    // LAB4修改：BTB只在EX提交点更新；分支训练预测器，非分支旧命中则清表项。
    wire        btb_update_valid;
    wire        btb_update_is_branch;
    wire        btb_update_taken;
    wire [31:0] btb_update_pc;
    wire [31:0] btb_update_target;

    assign pc_o = pc;
    assign inst_addr = pc;
    assign fit_pc    = idex_pc + 32'h4;

    reg [31:0] delayed_target;
    reg        delayed_branch;

    // LAB4修改：64项直接映射BTB，保存高位tag、目标地址和2bit预测器。
    BranchTargetBuffer btb (
        .clk(clk),
        .rst(rst),
        .lookup_pc_i(pc),
        .hit_o(if_btb_hit_raw),
        .predict_taken_o(if_btb_pred_taken_raw),
        .target_o(if_btb_target_raw),
        .update_valid_i(btb_update_valid),
        .update_is_branch_i(btb_update_is_branch),
        .update_taken_i(btb_update_taken),
        .update_pc_i(btb_update_pc),
        .update_target_i(btb_update_target)
    );

    // LAB4修改：延迟槽取指优先于BTB预测；命中且2bit高位为1才预测跳转。
    assign if_btb_hit = if_btb_hit_raw & (~delayed_branch);
    assign if_btb_pred_taken = if_btb_hit & if_btb_pred_taken_raw;
    assign if_btb_target = if_btb_target_raw;

    Decode if_dec0(
        .inst(inst_rdata),
        .rs(if0_rs),
        .rt(if0_rt),
        .rd(if0_rd),
        .reg_wen(if0_reg_w),
        .imm(),
        .alu_type(if0_alu_type),
        .A(),
        .B(),
        .dmem_ren(if0_dmem_r),
        .dmem_wen(if0_dmem_w),
        .dmem_use_be(),
        .br_type(),
        .datatoreg(),
        .use_rs(if0_use_rs),
        .use_rt(if0_use_rt),
        .is_branch_type(if0_is_branch)
    );

    Decode if_dec1(
        .inst(inst_rdata1),
        .rs(if1_rs),
        .rt(if1_rt),
        .rd(if1_rd),
        .reg_wen(if1_reg_w),
        .imm(),
        .alu_type(if1_alu_type),
        .A(),
        .B(),
        .dmem_ren(if1_dmem_r),
        .dmem_wen(if1_dmem_w),
        .dmem_use_be(),
        .br_type(),
        .datatoreg(),
        .use_rs(if1_use_rs),
        .use_rt(if1_use_rt),
        .is_branch_type(if1_is_branch)
    );

    wire if_pair_raw;
    wire if_pair_double_mem;
    wire if_pair_same_cycle_raw;
    wire if_pair_complex;
    wire if_pair_nonbranch_raw;
    wire if_pair_branch0_raw;
    wire if_pair_ok;
    assign if_pair_double_mem = (if0_dmem_r | if0_dmem_w) & (if1_dmem_r | if1_dmem_w);
    assign if_pair_same_cycle_raw = if0_reg_w & (if0_rd != 5'd0) &
                                    ((if1_use_rs & (if1_rs == if0_rd)) |
                                     (if1_use_rt & (if1_rt == if0_rd)));
    assign if_pair_complex = (if0_alu_type == `MUL) | (if1_alu_type == `MUL);
    assign if_pair_nonbranch_raw = inst_rdata1_valid & (~delayed_branch) &
                                   (~if_btb_pred_taken) & (~if0_is_branch) & (~if1_is_branch);
    assign if_pair_branch0_raw = inst_rdata1_valid & (~delayed_branch) &
                                 if0_is_branch & (~if1_is_branch);
    // LAB5修改：保守双发射配对规则。
    // 普通无冲突 ALU 指令可以双发射；lane0 是分支时，lane1 可作为 MIPS 延迟槽同拍发射。
    // 如果出现同拍 RAW、双访存、MUL 等复杂组合，就只接收 lane0，下一拍重新取 lane1。
    assign if_pair_raw = if_pair_nonbranch_raw | if_pair_branch0_raw;
    assign if_pair_ok = if_pair_raw & (~if_pair_double_mem) &
                        (~if_pair_same_cycle_raw) & (~if_pair_complex);

    always @(posedge clk) begin // PC 更新逻辑
        if (rst) begin
            pc <= 32'h80000000;
            delayed_branch <= 1'b0;
            delayed_target <= 32'b0;
        end
        // LAB2修改：只有当 EX 级本拍能够前进时，分支命中才真正生效。
        // 否则若下游 MEM 正在 stall，冻结在 EX 的分支会在每一拍都重复触发 fit，导致 PC/延迟槽状态被反复覆盖。
        // LAB4修改：预测失败时重取PC+4延迟槽，再跳到真实目标。
        else if (btb_redirect_fire) begin
            if (ex_delay_slot_paired) begin
                // LAB5修改：lane0 分支与 lane1 延迟槽同拍执行时，延迟槽已经完成。
                // 因此预测修正直接跳到“延迟槽之后”的真实目标，不再回头重取 PC+4。
                pc <= btb_redirect_target;
                delayed_branch <= 1'b0;
                delayed_target <= 32'b0;
            end
            else begin
                pc <= fit_pc;
                delayed_branch <= 1'b1;
                delayed_target <= btb_redirect_target;
            end
        end
        else if (~if_stall) begin
            if (delayed_branch) begin
                pc <= delayed_target;
                delayed_branch <= 1'b0;
                delayed_target <= 32'b0;
            end
            // LAB4修改：预测跳转时仍先取PC+4延迟槽，BTB目标下一拍再取。
            else if (if_btb_pred_taken) begin
                if (if_pair_branch0_raw & (~if_pair_same_cycle_raw) & (~if_pair_complex)) begin
                    // LAB5修改：预测 taken 且 lane1 已经是延迟槽时，下一次取指可直接去 BTB 目标。
                    // 这对应“分支 + 延迟槽”同拍发射后的顺序语义。
                    pc <= if_btb_target;
                    delayed_branch <= 1'b0;
                    delayed_target <= 32'b0;
                end
                else begin
                    pc <= pc + 32'h4;
                    delayed_branch <= 1'b1;
                    delayed_target <= if_btb_target;
                end
            end
            else begin
                // LAB5修改：安全双发射时本拍接收 PC 和 PC+4 两条指令，所以下一个顺序 PC 前进 8 字节。
                pc <= pc + (if_pair_ok ? 32'h8 : 32'h4);
            end
        end
    end

    //LAB2修改：level握手协议
    // LAB3修改：I-cache 继续复用这套“inst_req_valid 发起请求、inst_stall 负责阻塞直到返回”的节奏，
    // 因此这里不额外引入 ready 参与 IF 级推进判断，避免大幅改动已经正确工作的 LAB2 流水控制。
    always @(posedge clk) begin
        if (rst) begin
            inst_req_valid_r <= 1'b1;
        end
        // 发出新请求（包括读覆盖）。在当前hit cache也要两周期时，inst_req_ready 表示hit，是冗余逻辑。若hit cache单周期则不冗余
        // LAB4修改：预测正确不再按fit_fire重发请求，只有预测失败才覆盖取指。
        else if (((~inst_req_valid_r & (~id_stall) & (~inst_stall)) | btb_redirect_fire) | inst_req_ready) begin
            inst_req_valid_r <= 1'b1;
        end
        // 被接受（简化了，默认一定收到）
        else if (inst_req_valid_r) begin
            inst_req_valid_r <= 1'b0;
        end
    end



    assign inst_req_valid = inst_req_valid_r;

    // LAB2修改：
    assign if_stall = id_stall | inst_stall | inst_req_valid; // IF 级暂停条件：ID 阶段 stall 或指令访存未完成
    
    always @(posedge clk) begin
        if (rst) begin
            ifid_v <= 1'b0;
            ifid_v1 <= 1'b0;
        end
        // LAB4修改：重取延迟槽时清空IF/ID；修正延迟槽后PC时只清错路。
        else if (btb_redirect_fire) begin
            ifid_v <= 1'b0;
            ifid_v1 <= 1'b0;
        end
        else if (~id_stall) begin  // 判断是否允许推进
            ifid_v <= (~inst_stall) & (~inst_req_valid); // 只有当指令访存不 stall 且没有未完成的请求时，IF/ID 才能有效
            ifid_v1 <= (~inst_stall) & (~inst_req_valid) & if_pair_ok; // LAB5修改：只有取指完成且配对安全时，lane1 才标记有效。
        end
    end
    

    always @(posedge clk) begin
        if (rst) begin
            ifid_pc <= 32'h0;
            ifid_inst <= 32'h0;
            ifid_pc1 <= 32'h0;
            ifid_inst1 <= 32'h0;
            // LAB4修改：复位清空IF/ID携带的BTB预测信息，避免空拍误判。
            ifid_btb_hit <= 1'b0;
            ifid_pred_taken <= 1'b0;
            ifid_pred_target <= 32'h0;
        end
        else if (~if_stall) begin
                ifid_pc <= pc;
                ifid_inst <= inst_rdata;
                ifid_pc1 <= pc + 32'h4;
                ifid_inst1 <= inst_rdata1;
                // LAB4修改：取指返回时锁存预测信息，随指令进入ID/EX供EX比较。
                ifid_btb_hit <= if_btb_hit;
                ifid_pred_taken <= if_btb_pred_taken;
                ifid_pred_target <= if_btb_target;
            end
        end

    Decode dec(
        .inst(ifid_inst),
        .rs(id_rs),
        .rt(id_rt),
        .rd(id_rd),
        .reg_wen(id_reg_w),
        .imm(id_imm),
        .alu_type(id_alu_type),
        .A(id_A),
        .B(id_B),
        .dmem_ren(id_dmem_r),
        .dmem_wen(id_dmem_w),
        .dmem_use_be(id_dmem_use_be),
        .br_type(id_br_type),
        .datatoreg(id_datatoreg),
        .use_rs(id_use_rs),
        .use_rt(id_use_rt),
        .is_branch_type(id_is_branch)
    );

    Decode dec1(
        .inst(ifid_inst1),
        .rs(id1_rs),
        .rt(id1_rt),
        .rd(id1_rd),
        .reg_wen(id1_reg_w),
        .imm(id1_imm),
        .alu_type(id1_alu_type),
        .A(id1_A),
        .B(id1_B),
        .dmem_ren(id1_dmem_r),
        .dmem_wen(id1_dmem_w),
        .dmem_use_be(id1_dmem_use_be),
        .br_type(id1_br_type),
        .datatoreg(id1_datatoreg),
        .use_rs(id1_use_rs),
        .use_rt(id1_use_rt),
        .is_branch_type(id1_is_branch)
    );

    regfile regfile_i(
        .clk(clk),
        .rst(rst),
        .rs0(id_rs),
        .rt0(id_rt),
        .rs1(id1_rs),
        .rt1(id1_rt),
        .rd0(wb_rd),
        .rd1(wb1_rd),
        .data0(wb_reg_wdata),
        .data1(wb1_reg_wdata),
        .reg_wen0(wb_reg_w),
        .reg_wen1(wb1_reg_w),
        .rs0_val(id_rs_val),
        .rt0_val(id_rt_val),
        .rs1_val(id1_rs_val),
        .rt1_val(id1_rt_val)
    );

    wire data_stall;
    wire id_data_stall;
    assign id_data_stall = data_stall & (ifid_v | ifid_v1); // load-use 冒险，stall 信号(data_stall)

    forward_dual fu(
        .id0_v(ifid_v),
        .id0_rs(id_rs),
        .id0_rt(id_rt),
        .id0_rs_val(id_rs_val),
        .id0_rt_val(id_rt_val),
        .id0_use_rs(id_use_rs),
        .id0_use_rt(id_use_rt),
        .id1_v(ifid_v1),
        .id1_rs(id1_rs),
        .id1_rt(id1_rt),
        .id1_rs_val(id1_rs_val),
        .id1_rt_val(id1_rt_val),
        .id1_use_rs(id1_use_rs),
        .id1_use_rt(id1_use_rt),
        .ex0_v(idex_v),
        .ex0_rd(idex_rd),
        .ex0_reg_w(idex_reg_w),
        .ex0_alu_out(ex_alu_out),
        .ex0_datatoreg(idex_datatoreg),
        .ex1_v(idex1_v),
        .ex1_rd(idex1_rd),
        .ex1_reg_w(idex1_reg_w),
        .ex1_alu_out(ex1_alu_out),
        .ex1_datatoreg(idex1_datatoreg),
        .mem0_v(exmem_v),
        .mem0_rd(exmem_rd),
        .mem0_reg_w(exmem_reg_w),
        .mem0_alu_out(exmem_alu_out),
        .mem0_datatoreg(exmem_datatoreg),
        .mem1_v(exmem1_v),
        .mem1_rd(exmem1_rd),
        .mem1_reg_w(exmem1_reg_w),
        .mem1_alu_out(exmem1_alu_out),
        .mem1_datatoreg(exmem1_datatoreg),
        .dmem_rdata(dmem_rdata_be),
        .id0_rs_val_f(id_rs_val_f),
        .id0_rt_val_f(id_rt_val_f),
        .id1_rs_val_f(id1_rs_val_f),
        .id1_rt_val_f(id1_rt_val_f),
        .id_data_stall(data_stall)//阻塞信号2：load-use冒险阻塞（EX阶段为load）
    ); // 仅当存在 load-use 冒险时，forward 无法解决，产生 stall 信号

    // LAB2修改：除了原有的“EX 阶段 load-use”检测外，再额外补一拍 MEM 阶段的保守暂停。
    // 这么做的原因是：多周期 SRAM 读在最后一个访问周期才刚好稳定，若紧邻其后的分支/算术指令
    // 恰好在同一个边沿依赖这笔 load，纯组合前递在时序上会比较紧。这里利用 regfile 的写优先特性，
    // 让依赖指令再多等一拍，等 load 通过 WB 写回后从寄存器堆稳定读出，从而避免“最终写回正确，
    //但比较/运算当拍用到的还是旧值”的问题。
    // LAB5修改：删除原来 MEM 级 load 再额外停一拍的 mem_data_stall。
    // 双发射版的 forward_dual 已覆盖 MEM lane0/lane1 -> ID lane0/lane1 的四个源操作数转发；
    // 当 D-cache 仍在 stall 时，mem_stall 会冻结流水线，等 mem_stall 释放后 dmem_rdata_be 已可直接前递。
    // 因此这里只保留 EX-load 无法前递时产生的 id_data_stall，以及 ALU/MEM 全局暂停 ex_stall。
    assign id_stall = ex_stall | id_data_stall;//LAB5修改：EX-load 冒险和全流水暂停联合阻塞 IF/ID
     
    always @(posedge clk) begin
        if (rst) begin
            idex_v <= 1'b0;
            idex1_v <= 1'b0;
        end
        else if (btb_redirect_fire) begin
            // LAB4修改：未预测taken时延迟槽不可靠，插入气泡等待PC+4重取。
            idex_v <= 1'b0;
            idex1_v <= 1'b0;
        end
        // LAB4修改：预测taken后的修正走普通ID->EX推进，不重复执行延迟槽。
        else if (~ex_stall) begin
            if (id_stall) begin
                idex_v <= 1'b0;
                idex1_v <= 1'b0;
            end
            else begin
                idex_v <= ifid_v;
                idex1_v <= ifid_v1;
            end
        end
    end

    always @(posedge clk) begin
        if (rst) begin
            idex_pc <= 32'b0;
            idex_rs_val <= 32'b0;
            idex_rt_val <= 32'b0;
            idex_A <= 2'b0;
            idex_B <= 2'b0;
            idex_rs <= 5'b0;
            idex_rt <= 5'b0;
            idex_rd <= 5'b0;
            idex_reg_w <= 1'b0;
            idex_dmem_r <= 1'b0;
            idex_dmem_w <= 1'b0;
            idex_dmem_use_be <= 1'b0;
            idex_datatoreg <= 1'b0;
            idex_imm <= 32'b0;
            idex_br_type <= 4'b0;
            idex_alu_type <= 4'b0;
            idex_is_branch <= 1'b0;
            idex_use_rs <= 1'b0;
            idex_use_rt <= 1'b0;
            // LAB4修改：复位清空EX阶段携带的BTB预测信息。
            idex_btb_hit <= 1'b0;
            idex_pred_taken <= 1'b0;
            idex_pred_target <= 32'h0;
        end
        else if (~ex_stall) begin
            idex_pc <= ifid_pc;
            idex_rs_val <= id_rs_val_f;
            idex_rt_val <= id_rt_val_f;
            idex_A <= id_A;
            idex_B <= id_B;
            idex_rs <= id_rs;
            idex_rt <= id_rt;
            idex_rd <= id_rd;
            idex_reg_w <= id_reg_w;
            idex_dmem_r <= id_dmem_r;
            idex_dmem_w <= id_dmem_w;
            idex_dmem_use_be <= id_dmem_use_be;
            idex_datatoreg <= id_datatoreg;
            idex_imm <= id_imm;
            idex_br_type <= id_br_type;
            idex_alu_type <= id_alu_type;
            idex_is_branch <= id_is_branch;
            idex_use_rs <= id_use_rs;
            idex_use_rt <= id_use_rt;
            // LAB4修改：预测信息随指令推进到EX，用于检测方向/目标错误和旧表项。
            idex_btb_hit <= ifid_btb_hit;
            idex_pred_taken <= ifid_pred_taken;
            idex_pred_target <= ifid_pred_target;
        end
    end

    always @(posedge clk) begin
        if (rst) begin
            idex1_pc <= 32'b0;
            idex1_rs_val <= 32'b0;
            idex1_rt_val <= 32'b0;
            idex1_A <= 2'b0;
            idex1_B <= 2'b0;
            idex1_rs <= 5'b0;
            idex1_rt <= 5'b0;
            idex1_rd <= 5'b0;
            idex1_reg_w <= 1'b0;
            idex1_dmem_r <= 1'b0;
            idex1_dmem_w <= 1'b0;
            idex1_dmem_use_be <= 1'b0;
            idex1_datatoreg <= 1'b0;
            idex1_imm <= 32'b0;
            idex1_br_type <= 4'b0;
            idex1_alu_type <= 4'b0;
            idex1_is_branch <= 1'b0;
            idex1_use_rs <= 1'b0;
            idex1_use_rt <= 1'b0;
        end
        else if (~ex_stall) begin
            // LAB5修改：lane1 与 lane0 同步推进；真正是否执行只由 idex1_v 决定。
            // 即使当前只单发 lane0，也更新这些字段，避免保留上一拍的旧控制信号造成误判。
            idex1_pc <= ifid_pc1;
            idex1_rs_val <= id1_rs_val_f;
            idex1_rt_val <= id1_rt_val_f;
            idex1_A <= id1_A;
            idex1_B <= id1_B;
            idex1_rs <= id1_rs;
            idex1_rt <= id1_rt;
            idex1_rd <= id1_rd;
            idex1_reg_w <= id1_reg_w;
            idex1_dmem_r <= id1_dmem_r;
            idex1_dmem_w <= id1_dmem_w;
            idex1_dmem_use_be <= id1_dmem_use_be;
            idex1_datatoreg <= id1_datatoreg;
            idex1_imm <= id1_imm;
            idex1_br_type <= id1_br_type;
            idex1_alu_type <= id1_alu_type;
            idex1_is_branch <= id1_is_branch;
            idex1_use_rs <= id1_use_rs;
            idex1_use_rt <= id1_use_rt;
        end
    end

    wire [31:0] alu_a_val;
    wire [31:0] alu_b_val;
    wire        ex_alu_stall;
    wire        jump;
    wire [3:0]  ex_be;
    wire [31:0] alu1_a_val;
    wire [31:0] alu1_b_val;
    wire        ex1_alu_stall;
    wire        jump1;
    wire [31:0] fit_target1;
    wire [3:0]  ex1_be;

    assign alu_a_val = ~|(idex_A ^ `A_RS) ? idex_rs_val :
                       ~|(idex_A ^ `A_PC) ? idex_pc :
                                            idex_imm;
    assign alu_b_val = ~|(idex_B ^ `B_SI) ? idex_imm :
                       ~|(idex_B ^ `B_RT) ? idex_rt_val :
                                            32'h8;
    assign alu1_a_val = ~|(idex1_A ^ `A_RS) ? idex1_rs_val :
                        ~|(idex1_A ^ `A_PC) ? idex1_pc :
                                              idex1_imm;
    assign alu1_b_val = ~|(idex1_B ^ `B_SI) ? idex1_imm :
                        ~|(idex1_B ^ `B_RT) ? idex1_rt_val :
                                              32'h8;
    assign fit = jump & idex_v;
    // LAB2修改：fit 只是“分支条件成立”，fit_fire 额外要求 EX 级本拍没有被 stall 卡住。
    // 这样分支只会在真正提交到 EX/MEM 边界时触发一次，避免暂停期间重复冲刷和重复更新 PC。
    assign fit_fire = fit & (~ex_stall);
    // reg fit_fire_r;
    // always @(posedge clk) begin
    //     if (rst) begin
    //         fit_fire_r <= 1'b0;
    //     end
    //     else begin
    //         fit_fire_r <= fit_fire;
    //     end
    // end

    ALU alu (
        .clk(clk),
        .rst(rst),
        .a(alu_a_val),
        .b(alu_b_val),
        .alu_type(idex_alu_type),
        .valid(idex_v),
        .mem_stall(mem_stall),
        .out(ex_alu_out),
        .alu_stall(ex_alu_stall),//阻塞信号1：ALU 多周期指令（乘法）产生的 stall
        .br_type(idex_br_type),
        .jump(jump),
        .pc(idex_pc),
        .rs_v(idex_rs_val),
        .imm(idex_imm),
        .branch(fit_target)
    );

    ALU alu1 (
        .clk(clk),
        .rst(rst),
        .a(alu1_a_val),
        .b(alu1_b_val),
        .alu_type(idex1_alu_type),
        .valid(idex1_v),
        .mem_stall(mem_stall),
        .out(ex1_alu_out),
        .alu_stall(ex1_alu_stall),// LAB5修改：lane1 的多周期 ALU 也通过 ex_stall 冻结两条 lane，保证顺序推进。
        .br_type(idex1_br_type),
        .jump(jump1),
        .pc(idex1_pc),
        .rs_v(idex1_rs_val),
        .imm(idex1_imm),
        .branch(fit_target1)
    );

    // LAB4修改：EX阶段生成延迟槽后PC和可学习目标；动态跳转用真实目标，其余用静态目标。
    wire [31:0] ex_pc_plus_8;
    wire [31:0] ex_cond_target;
    wire [31:0] ex_abs_target;
    wire [31:0] ex_learn_target;
    // LAB4修改：EX提交点比较预测/真实结果，并识别旧BTB把非分支预测成跳转的情况。
    wire        ex_branch_resolve;
    wire        ex_actual_taken;
    wire        ex_dir_miss;
    wire        ex_target_miss;
    wire        ex_stale_taken_hit;
    wire        ex_btb_update_seen;

    // LAB4修改：重定向目标按MIPS延迟槽语义表示“延迟槽之后”的PC。
    assign ex_pc_plus_8 = idex_pc + 32'h8;
    assign ex_cond_target = fit_pc + (idex_imm << 2);
    assign ex_abs_target = {idex_pc[31:28], idex_imm[27:0]};
    assign ex_learn_target =
        ((idex_br_type == `JR) || (idex_br_type == `JALR)) ? fit_target :
        ((idex_br_type == `J)  || (idex_br_type == `JAL))  ? ex_abs_target :
                                                             ex_cond_target;
    // LAB4修改：只在EX未暂停时提交分支结果，避免空拍或stall重复训练。
    assign ex_branch_resolve = idex_v & idex_is_branch & (~ex_stall);
    // LAB5修改：如果 lane0 是分支且 lane1 有效，则 lane1 就是该分支的 MIPS 延迟槽。
    // EX 阶段做预测修正时据此判断是否还需要回头重取 PC+4。
    assign ex_delay_slot_paired = ex_branch_resolve & idex1_v;
    assign ex_actual_taken = ex_branch_resolve & jump;
    assign ex_dir_miss = ex_branch_resolve & (idex_pred_taken ^ ex_actual_taken);
    assign ex_target_miss = ex_branch_resolve & idex_pred_taken & ex_actual_taken &
                            (idex_pred_target != fit_target);
    assign ex_stale_taken_hit = idex_v & (~idex_is_branch) & idex_btb_hit &
                                idex_pred_taken & (~ex_stall);
    // LAB4修改：统一重定向；预测不跳但实际跳需重取延迟槽，其余只修延迟槽后PC。
    assign btb_redirect_fire = ex_dir_miss | ex_target_miss | ex_stale_taken_hit;
    assign btb_redirect_target = ex_actual_taken ? fit_target : ex_pc_plus_8;
    // LAB4修改：真实分支或旧BTB命中过的非分支都在EX提交点维护BTB。
    assign ex_btb_update_seen = (idex_v & (~ex_stall)) & (idex_is_branch | idex_btb_hit);
    assign btb_update_valid = ex_btb_update_seen;
    assign btb_update_is_branch = idex_is_branch;
    assign btb_update_taken = ex_actual_taken;
    assign btb_update_pc = idex_pc;
    assign btb_update_target = ex_actual_taken ? fit_target : ex_learn_target;

    assign ex_stall = ex_alu_stall | ex1_alu_stall | mem_stall;
    assign ex_addr = idex_rs_val + idex_imm;
    assign ex_wdata = idex_dmem_use_be ? {4{idex_rt_val[7:0]}} : idex_rt_val;
    assign ex1_addr = idex1_rs_val + idex1_imm;
    assign ex1_wdata = idex1_dmem_use_be ? {4{idex1_rt_val[7:0]}} : idex1_rt_val;
    assign ex_is_branch = idex_is_branch & idex_v;
    assign ex_be = (~idex_dmem_use_be) ? 4'b0000 :
                   (~|(ex_addr[1:0] ^ 2'b00)) ? 4'b1110 :
                   (~|(ex_addr[1:0] ^ 2'b01)) ? 4'b1101 :
                   (~|(ex_addr[1:0] ^ 2'b10)) ? 4'b1011 :
                                                 4'b0111;
    assign ex1_be = (~idex1_dmem_use_be) ? 4'b0000 :
                    (~|(ex1_addr[1:0] ^ 2'b00)) ? 4'b1110 :
                    (~|(ex1_addr[1:0] ^ 2'b01)) ? 4'b1101 :
                    (~|(ex1_addr[1:0] ^ 2'b10)) ? 4'b1011 :
                                                   4'b0111;

    always @(posedge clk) begin
        if (rst) begin
            exmem_v <= 1'b0;
            exmem1_v <= 1'b0;
        end
        else if (~mem_stall) begin
            if (ex_stall) begin
                exmem_v <= 1'b0;
                exmem1_v <= 1'b0;
            end
            else begin
                exmem_v <= idex_v;
                exmem1_v <= idex1_v;
            end
        end
    end

    always @(posedge clk) begin
        if (rst) begin
            exmem_alu_out <= 32'b0;
            exmem_addr <= 32'b0;
            exmem_wdata <= 32'b0;
            exmem_dmem_r <= 1'b0;
            exmem_dmem_w <= 1'b0;
            exmem_reg_w <= 1'b0;
            exmem_rd <= 5'b0;
            exmem_datatoreg <= 1'b0;
            exmem_be <= 4'b0;
            exmem1_alu_out <= 32'b0;
            exmem1_addr <= 32'b0;
            exmem1_wdata <= 32'b0;
            exmem1_dmem_r <= 1'b0;
            exmem1_dmem_w <= 1'b0;
            exmem1_reg_w <= 1'b0;
            exmem1_rd <= 5'b0;
            exmem1_datatoreg <= 1'b0;
            exmem1_be <= 4'b0;
        end
        else if (~mem_stall) begin
            exmem_alu_out <= ex_alu_out;
            exmem_addr <= ex_alu_out;
            exmem_wdata <= ex_wdata;
            exmem_dmem_r <= idex_dmem_r;
            exmem_dmem_w <= idex_dmem_w;
            exmem_reg_w <= idex_reg_w;
            exmem_rd <= idex_rd;
            exmem_datatoreg <= idex_datatoreg;
            exmem_be <= ex_be;
            // LAB5修改：lane1 写入并行的 EX/MEM 槽。
            // 这里不直接驱动 D-cache，单端口访存仲裁在 MEM 输出处统一处理。
            exmem1_alu_out <= ex1_alu_out;
            exmem1_addr <= ex1_alu_out;
            exmem1_wdata <= ex1_wdata;
            exmem1_dmem_r <= idex1_dmem_r;
            exmem1_dmem_w <= idex1_dmem_w;
            exmem1_reg_w <= idex1_reg_w;
            exmem1_rd <= idex1_rd;
            exmem1_datatoreg <= idex1_datatoreg;
            exmem1_be <= ex1_be;
        end
    end

    wire exmem_mem_req;
    wire exmem1_mem_req;
    wire mem_use_lane1;
    assign exmem_mem_req = exmem_v & (exmem_dmem_r | exmem_dmem_w);
    assign exmem1_mem_req = exmem1_v & (exmem1_dmem_r | exmem1_dmem_w);
    assign mem_use_lane1 = exmem1_mem_req;
    // LAB5修改：D-cache 保持单端口。
    // 发射阶段已经禁止同拍双访存，因此这里最多只有一个 mem_req 有效；若有效访存在 lane1，则由 lane1 驱动原 D-cache 接口。
    assign be = mem_use_lane1 ? exmem1_be : exmem_be;
    assign dmem_wdata = mem_use_lane1 ? exmem1_wdata : exmem_wdata;
    assign dmem_addr = mem_use_lane1 ? exmem1_addr : exmem_addr;
    assign dmem_w = mem_use_lane1 ? (exmem1_dmem_w & exmem1_v) : (exmem_dmem_w & exmem_v);
    assign dmem_r = mem_use_lane1 ? (exmem1_dmem_r & exmem1_v) : (exmem_dmem_r & exmem_v);
    assign dmem_rdata_be = (~|(be)) ? dmem_rdata :
                           (~|(be ^ 4'b1110)) ? {{24{dmem_rdata[7]}}, dmem_rdata[7:0]} :
                           (~|(be ^ 4'b1101)) ? {{24{dmem_rdata[15]}}, dmem_rdata[15:8]} :
                           (~|(be ^ 4'b1011)) ? {{24{dmem_rdata[23]}}, dmem_rdata[23:16]} :
                                                {{24{dmem_rdata[31]}}, dmem_rdata[31:24]};
    // LAB2修改：MEM 级是否暂停完全由外部 MemCtrl 决定。
    // Core 只在当前 EX/MEM 确实存在 load/store 请求时响应该暂停，避免空拍误停顿。
    // LAB3修改：D-cache 也继续复用这条 dmem_stall 通路来冻结 MEM 级，
    // 因此 Core 侧仍然不需要引入新的 ready/ack 握手，保持原有 LAB2 流水控制不变。
    assign mem_stall = dmem_stall & (exmem_mem_req | exmem1_mem_req);
    wire [31:0] wb_data;
    wire [31:0] wb1_data;
    assign wb_data = exmem_datatoreg ? dmem_rdata_be : exmem_alu_out;
    assign wb1_data = exmem1_datatoreg ? dmem_rdata_be : exmem1_alu_out;

    

    // LAB2修改：WB 级仍然沿用原来的“EX/MEM 直接写回”结构，
    // 只是当 MemCtrl 要求 MEM 级暂停时，不允许错误地提前写回。
    // 简化四五级间流水
    always @(posedge clk) begin
        if (rst) begin
            wb_rd <= 5'h0;
            wb_reg_w <= 1'b0;
            wb_reg_wdata <= 32'h0;
            wb1_rd <= 5'h0;
            wb1_reg_w <= 1'b0;
            wb1_reg_wdata <= 32'h0;
        end
        else if (~mem_stall) begin
            wb_rd <= exmem_rd;
            wb_reg_w <= exmem_reg_w & exmem_v;
            wb_reg_wdata <= wb_data;
            // LAB5修改：WB 每拍最多写回两条指令。
            // lane1 是较年轻指令，regfile 内部按 lane1 覆盖 lane0 的优先级解决同寄存器双写。
            wb1_rd <= exmem1_rd;
            wb1_reg_w <= exmem1_reg_w & exmem1_v;
            wb1_reg_wdata <= wb1_data;
        end
    end

endmodule

module BranchTargetBuffer( //独立BTB模块，避免把64项寄存器阵列散落到流水线控制逻辑里。
    input  wire        clk,
    input  wire        rst,
    input  wire [31:0] lookup_pc_i,
    output wire        hit_o,
    output wire        predict_taken_o,
    output wire [31:0] target_o,
    input  wire        update_valid_i,
    input  wire        update_is_branch_i,
    input  wire        update_taken_i,
    input  wire [31:0] update_pc_i,
    input  wire [31:0] update_target_i
);

    localparam integer BTB_ENTRY_NUM = 64; //题目要求记录64条分支，这里直接映射64项。
    localparam integer BTB_INDEX_BITS = 6; //64项直接映射需要6位index，对应PC[7:2]。
    localparam integer BTB_TAG_BITS   = 24; //tag只保存PC[31:8]，去掉已经用于索引的PC[7:2]和恒为0的PC[1:0]。
    localparam [1:0]   BTB_WEAK_NT   = 2'b01; //新建未跳转分支从弱不跳开始，便于2bit预测器后续训练。
    localparam [1:0]   BTB_WEAK_T    = 2'b10; //新建跳转分支从弱跳转开始，下一次即可预测跳转。

    reg        valid_mem  [0:BTB_ENTRY_NUM-1]; //寄存器阵列模拟BTB valid位。
    reg [BTB_TAG_BITS-1:0] tag_mem [0:BTB_ENTRY_NUM-1]; //只保存高位tag，不重复保存index部分。
    reg [31:0] target_mem [0:BTB_ENTRY_NUM-1]; //保存预测目标，jr/jalr目标改变时由EX阶段覆盖。
    reg [1:0]  state_mem  [0:BTB_ENTRY_NUM-1]; //每项独立2bit饱和预测器，state[1]为预测方向。

    wire [5:0] lookup_index; //64项直接映射，用字地址低6位索引。
    wire [5:0] update_index; //更新索引来自EX阶段分支PC，和当前IF查表PC解耦。
    wire [BTB_TAG_BITS-1:0] lookup_tag; //查表tag为去掉index后的PC高位。
    wire [BTB_TAG_BITS-1:0] update_tag; //更新tag同样来自EX阶段真实分支PC的高位。
    wire       same_update_tag; //更新时比较高位tag，处理同index不同tag的覆盖。

    integer btb_i;

    assign lookup_index = lookup_pc_i[BTB_INDEX_BITS+1:2]; //MIPS指令按4字节对齐，PC[7:2]直接选择64项之一。
    assign update_index = update_pc_i[BTB_INDEX_BITS+1:2]; //同一索引冲突时由高位tag决定是否覆盖。
    assign lookup_tag = lookup_pc_i[31:BTB_INDEX_BITS+2]; //tag去掉index部分，避免冗余保存完整PC。
    assign update_tag = update_pc_i[31:BTB_INDEX_BITS+2]; //更新tag和更新index都取自EX阶段真实PC。
    assign hit_o = valid_mem[lookup_index] && (tag_mem[lookup_index] == lookup_tag); //index已选中表项，只需比较高位tag。
    assign predict_taken_o = hit_o && state_mem[lookup_index][1]; //2bit计数器高位为1预测跳转，00/01预测不跳。
    assign target_o = target_mem[lookup_index]; //目标可组合读出，是否使用由predict_taken_o决定。
    assign same_update_tag = valid_mem[update_index] && (tag_mem[update_index] == update_tag); //只对同tag表项训练，否则按新分支覆盖。

    always @(posedge clk) begin
        if (rst) begin
            for (btb_i = 0; btb_i < BTB_ENTRY_NUM; btb_i = btb_i + 1) begin
                valid_mem[btb_i] <= 1'b0;
                tag_mem[btb_i] <= {BTB_TAG_BITS{1'b0}}; //复位只清高位tag，index不再存入表项。
                target_mem[btb_i] <= 32'h0;
                state_mem[btb_i] <= BTB_WEAK_NT;
            end
        end
        else if (update_valid_i) begin
            if (update_is_branch_i) begin
                valid_mem[update_index] <= 1'b1; //真实分支提交后写入/保持BTB有效。
                tag_mem[update_index] <= update_tag; //索引冲突时直接用新高位tag覆盖旧tag。
                target_mem[update_index] <= update_target_i; //每次提交都刷新目标，覆盖jr/jalr等动态目标变化。

                if (same_update_tag) begin
                    if (update_taken_i && (state_mem[update_index] != 2'b11)) begin
                        state_mem[update_index] <= state_mem[update_index] + 2'b01; //实际跳转时2bit预测器饱和加一。
                    end
                    else if ((~update_taken_i) && (state_mem[update_index] != 2'b00)) begin
                        state_mem[update_index] <= state_mem[update_index] - 2'b01; //实际不跳时2bit预测器饱和减一。
                    end
                end
                else begin
                    state_mem[update_index] <= update_taken_i ? BTB_WEAK_T : BTB_WEAK_NT; //tag覆盖/首次写入时按本次真实方向初始化。
                end
            end
            else if (same_update_tag) begin
                valid_mem[update_index] <= 1'b0; //当前PC已不是分支，清除旧表项解决指令覆盖。
                state_mem[update_index] <= BTB_WEAK_NT; //失效时回到弱不跳，避免重新启用后继承旧历史。
                target_mem[update_index] <= 32'h0; //清空旧目标，便于仿真观察指令覆盖后的状态。
            end
        end
    end

endmodule
