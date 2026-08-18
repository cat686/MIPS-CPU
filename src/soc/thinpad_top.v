`timescale 1ns / 1ps
`default_nettype none
`include "headder.vh"

module thinpad_top_legacy(
    input wire clk_50M,           //50MHz 时钟输入
    input wire clk_11M0592,       //11.0592MHz 时钟输入

    input wire clock_btn,         //BTN5手动时钟按钮开关，带消抖电路，按下时为1
    input wire reset_btn,         //BTN6手动复位按钮开关，带消抖电路，按下时为1

    input  wire [3:0]  touch_btn, //BTN1~BTN4，按钮开关，按下时为1
    input  wire [31:0] dip_sw,    //32位拨码开关，拨到"ON"时为1
    output wire [15:0] leds,      //16位LED，输出时1点亮
    output wire [7:0]  dpy0,      //数码管低位信号，包括小数点，输出1点亮
    output wire [7:0]  dpy1,      //数码管高位信号，包括小数点，输出1点亮

    //BaseRAM信号
    inout  wire [31:0] base_ram_data,  //BaseRAM数据，低8位与CPLD串口控制器共享
    output wire [19:0] base_ram_addr,  //BaseRAM地址
    output wire [3:0]  base_ram_be_n,  //BaseRAM字节使能，低有效。如果不使用字节使能，请保持为0
    output wire        base_ram_ce_n,  //BaseRAM片选，低有效
    output wire        base_ram_oe_n,  //BaseRAM读使能，低有效
    output wire        base_ram_we_n,  //BaseRAM写使能，低有效

    //ExtRAM信号
    inout  wire [31:0] ext_ram_data,  //ExtRAM数据
    output wire [19:0] ext_ram_addr,  //ExtRAM地址
    output wire [3:0]  ext_ram_be_n,  //ExtRAM字节使能，低有效。如果不使用字节使能，请保持为0
    output wire        ext_ram_ce_n,  //ExtRAM片选，低有效
    output wire        ext_ram_oe_n,  //ExtRAM读使能，低有效
    output wire        ext_ram_we_n,  //ExtRAM写使能，低有效

    //直连串口信号
    output wire txd, //直连串口发送端
    input  wire rxd, //直连串口接收端

    //Flash存储器信号，参考 JS28F640 芯片手册
    output wire [22:0] flash_a,    //Flash地址，a0仅在8bit模式有效，16bit模式无意义
    inout  wire [15:0] flash_d,    //Flash数据
    output wire        flash_rp_n, //Flash复位信号，低有效
    output wire        flash_vpen, //Flash写保护信号，低电平时不能擦除、烧写
    output wire        flash_ce_n, //Flash片选信号，低有效
    output wire        flash_oe_n, //Flash读使能信号，低有效
    output wire        flash_we_n, //Flash写使能信号，低有效
    output wire        flash_byte_n, //Flash 8bit模式选择，低有效。在使用flash的16位模式时请设为1

    //图像输出信号
    output wire [2:0] video_red,   //红色像素，3位
    output wire [2:0] video_green, //绿色像素，3位
    output wire [1:0] video_blue,  //蓝色像素，2位
    output wire       video_hsync, //行同步（水平同步）信号
    output wire       video_vsync, //场同步（垂直同步）信号
    output wire       video_clk,   //像素时钟输出
    output wire       video_de     //行数据有效信号，用于区分消隐区
);

    wire clk;
    wire rst;
    assign clk = clk_50M;
    assign rst = reset_btn;

    // LAB2修改：本实验不关注这些外设，因此给出稳定的默认值，避免顶层端口悬空影响仿真。
    assign leds = 16'h0000;
    assign dpy0 = 8'h00;
    assign dpy1 = 8'h00;
    assign txd = 1'b1;
    assign flash_a = 23'h0;
    assign flash_d = 16'hzzzz;
    assign flash_rp_n = 1'b1;
    assign flash_vpen = 1'b1;
    assign flash_ce_n = 1'b1;
    assign flash_oe_n = 1'b1;
    assign flash_we_n = 1'b1;
    assign flash_byte_n = 1'b1;
    assign video_red = 3'b000;
    assign video_green = 3'b000;
    assign video_blue = 2'b00;
    assign video_hsync = 1'b0;
    assign video_vsync = 1'b0;
    assign video_clk = 1'b0;
    assign video_de = 1'b0;

    // LAB2修改：Core 的访存接口为双通道
    // 指令通道专门面向 BaseRAM，数据通道专门面向 ExtRAM，从而支持取指和数据访存独立建模。
    wire [31:0] inst_addr;
    wire [31:0] inst_rdata;
    wire [31:0] inst_rdata1;
    wire        inst_rdata1_valid;
    wire        inst_stall;
    wire        inst_req_valid;
    wire        inst_req_ready;
    wire        dmem_w;
    wire        dmem_r;
    wire [3:0]  be;
    wire [31:0] dmem_addr;
    wire [31:0] dmem_wdata;
    wire [31:0] dmem_rdata;
    wire        dmem_stall;
    // LAB3修改：在 Core 和 ExtRAM 控制器之间插入 D-cache。
    // Core 侧继续复用 LAB2 的 dmem_r/dmem_w + dmem_stall 语义；D-cache 后端再通过逐字读写访问现有的 ExtRAM/MemCtrl。
    wire        dcache_mem_r;
    wire        dcache_mem_w;
    wire [3:0]  dcache_mem_be;
    wire [31:0] dcache_mem_addr;
    wire [31:0] dcache_mem_wdata;
    wire [31:0] dcache_mem_rdata;
    wire        dcache_mem_stall;
    wire [31:0] pc;
    // LAB3修改：在 Core 和 BaseRAM 控制器之间插入 I-cache。
    // Core 侧继续沿用 LAB2 的 inst_req_valid/inst_stall 语义；cache 后端再去向 MemCtrl 逐字取数并完成整行填充。
    wire [31:0] inst_mem_addr;
    wire [31:0] inst_mem_rdata;
    wire        inst_mem_stall;
    wire        inst_mem_req_valid;

    Core core(
        .clk(clk),
        .rst(rst),
        .pc_o(pc),
        .inst_addr(inst_addr),
        .inst_rdata(inst_rdata),
        .inst_rdata1(inst_rdata1),
        .inst_rdata1_valid(inst_rdata1_valid),
        .inst_stall(inst_stall),
        .inst_req_valid(inst_req_valid),
        .inst_req_ready(inst_req_ready),
        .dmem_w(dmem_w),
        .dmem_r(dmem_r),
        .be(be),
        .dmem_addr(dmem_addr),
        .dmem_wdata(dmem_wdata),
        .dmem_rdata(dmem_rdata),
        .dmem_stall(dmem_stall)
    );

    // LAB3修改：I-cache 采用文档要求的 2-way set associative、16B line、1KB 总容量配置。
    // 命中时保持“本周期查表、下周期给指令”的节奏；miss 时由 cache 自己驱动 BaseRAM 后端逐字回填整行。
    ICache icache(
        .clk(clk),
        .rst(rst),
        .inst_req_valid_i(inst_req_valid),
        .inst_addr_i(inst_addr),
        .inst_rdata_o(inst_rdata),
        .inst_rdata1_o(inst_rdata1),
        .inst_rdata1_valid_o(inst_rdata1_valid),
        .inst_stall_o(inst_stall),
        .inst_req_ready_o(inst_req_ready),
        .mem_req_valid_o(inst_mem_req_valid),
        .mem_addr_o(inst_mem_addr),
        .mem_rdata_i(inst_mem_rdata),
        .mem_stall_i(inst_mem_stall)
    );

    // LAB3修改：D-cache 固定采用题目要求的 2-way set associative、16B line、1KB 容量。
    // 它负责处理 load/store 命中、脏块写回、缺失回填以及 sb/lb 对单字节的读写适配。
    DCache dcache(
        .clk(clk),
        .rst(rst),
        .data_r_req_i(dmem_r),
        .data_w_req_i(dmem_w),
        .data_addr_i(dmem_addr),
        .data_wdata_i(dmem_wdata),
        .data_be_i(be),
        .data_rdata_o(dmem_rdata),
        .data_stall_o(dmem_stall),
        .mem_r_req_o(dcache_mem_r),
        .mem_w_req_o(dcache_mem_w),
        .mem_addr_o(dcache_mem_addr),
        .mem_wdata_o(dcache_mem_wdata),
        .mem_be_o(dcache_mem_be),
        .mem_rdata_i(dcache_mem_rdata),
        .mem_stall_i(dcache_mem_stall)
    );

    // LAB2修改：Mmap 只做组合逻辑译码。
    // 它负责根据虚拟地址选择芯片，并把 Core 的逻辑请求拆分成 BaseRAM/ExtRAM 的物理请求。
    wire [19:0] base_inst_addr_m;
    wire        ext_data_r_req;
    wire        ext_data_w_req;
    wire [19:0] ext_data_addr_m;
    wire [31:0] ext_data_wdata_m;
    wire [3:0]  ext_data_be_m;

    Mmap mmap(
        .inst_req_i(inst_mem_req_valid),
        .inst_addr_i(inst_mem_addr),
        .data_r_req_i(dcache_mem_r),
        .data_w_req_i(dcache_mem_w),
        .data_addr_i(dcache_mem_addr),
        .data_wdata_i(dcache_mem_wdata),
        .data_be_i(dcache_mem_be),
        .base_inst_addr_o(base_inst_addr_m),
        .ext_data_r_req_o(ext_data_r_req),
        .ext_data_w_req_o(ext_data_w_req),
        .ext_data_addr_o(ext_data_addr_m),
        .ext_data_wdata_o(ext_data_wdata_m),
        .ext_data_be_o(ext_data_be_m)
    );

    // LAB2修改：MemCtrl 内部包含两个独立控制器。
    // Base 控制器只负责指令读；Ext 控制器负责数据读/写、多周期访问和单项写缓冲。
    wire [31:0] base_ram_wdata_o;
    wire        base_ram_wdata_oe;
    wire [31:0] ext_ram_wdata_o;
    wire        ext_ram_wdata_oe;

    MemCtrl mem_ctrl(
        .clk(clk),
        .rst(rst),
        .base_inst_addr_i(base_inst_addr_m),
        .base_inst_rdata_o(inst_mem_rdata),
        .base_inst_stall_o(inst_mem_stall),
        .base_inst_req_valid(inst_mem_req_valid),
        .base_inst_req_ready(),
        .ext_data_r_req_i(ext_data_r_req),
        .ext_data_w_req_i(ext_data_w_req),
        .ext_data_addr_i(ext_data_addr_m),
        .ext_data_wdata_i(ext_data_wdata_m),
        .ext_data_be_i(ext_data_be_m),
        .ext_data_rdata_o(dcache_mem_rdata),
        .ext_data_stall_o(dcache_mem_stall),
        .base_ram_rdata_i(base_ram_data),
        .base_ram_addr_o(base_ram_addr),
        .base_ram_be_n_o(base_ram_be_n),
        .base_ram_ce_n_o(base_ram_ce_n),
        .base_ram_oe_n_o(base_ram_oe_n),
        .base_ram_we_n_o(base_ram_we_n),
        .base_ram_wdata_o(base_ram_wdata_o),
        .base_ram_wdata_oe_o(base_ram_wdata_oe),
        .ext_ram_rdata_i(ext_ram_data),
        .ext_ram_addr_o(ext_ram_addr),
        .ext_ram_be_n_o(ext_ram_be_n),
        .ext_ram_ce_n_o(ext_ram_ce_n),
        .ext_ram_oe_n_o(ext_ram_oe_n),
        .ext_ram_we_n_o(ext_ram_we_n),
        .ext_ram_wdata_o(ext_ram_wdata_o),
        .ext_ram_wdata_oe_o(ext_ram_wdata_oe)
    );

    // LAB2修改：真正的三态总线只在顶层实现。
    // MemCtrl 只给出“要写什么”和“是否驱动数据总线”，这里再连接到板级 SRAM 引脚。
    assign base_ram_data = base_ram_wdata_oe ? base_ram_wdata_o : 32'bz;
    assign ext_ram_data = ext_ram_wdata_oe ? ext_ram_wdata_o : 32'bz;

endmodule

module ICache(
    input  wire        clk,
    input  wire        rst,
    input  wire        inst_req_valid_i,
    input  wire [31:0] inst_addr_i,
    output wire [31:0] inst_rdata_o,
    output wire [31:0] inst_rdata1_o,
    output wire        inst_rdata1_valid_o,
    output reg         inst_stall_o,
    output reg         inst_req_ready_o,
    output reg         mem_req_valid_o,
    output reg  [31:0] mem_addr_o,
    input  wire [31:0] mem_rdata_i,
    input  wire        mem_stall_i
);

    // LAB3修改：按照文档给定参数实现 I-cache。
    // 这里恢复为“寄存器阵列版”数据存储，不再使用 BRAM。
    // Cache 总容量固定 1KB，行大小固定 16B，总共有 64 条 cache line。
    // 可在这里选择 2/4/8 路组相联；选择不同路数时，组数会自动变为 32/16/8 组。
    localparam integer IC_WAY_NUM  = 4;  // LAB3修改：可选 2 / 4 / 8
    localparam integer IC_SET_BITS = (IC_WAY_NUM == 2) ? 5 :
                                     (IC_WAY_NUM == 4) ? 4 :
                                                          3;
    // LAB3修改：I-cache 的 tag 只保留“组号以上”的高位地址，不再重复存储 set 信息。
    localparam integer IC_TAG_BITS = 28 - IC_SET_BITS;
    localparam [1:0] IC_IDLE        = 2'd0;
    localparam [1:0] IC_HIT_RESP    = 2'd1;
    localparam [1:0] IC_REFILL_REQ  = 2'd2;
    localparam [1:0] IC_REFILL_WAIT = 2'd3;

    localparam integer IC_SET_NUM  = (1 << IC_SET_BITS);
    localparam integer IC_LINE_NUM = IC_WAY_NUM * IC_SET_NUM;
    localparam integer IC_WORD_NUM = IC_LINE_NUM * 4;

    reg  [1:0]  ic_state;
    // inst_req_ready_o表示是否hit，hit时为1，miss时为0
    reg  [31:0] hit_rdata_latch;
    reg  [31:0] hit_rdata1_latch;
    reg         hit_rdata1_valid_latch;
    reg  [31:0] miss_line_base;
    reg  [IC_TAG_BITS-1:0] miss_tag;
    reg  [IC_SET_BITS-1:0]  miss_set;
    reg  [1:0]  miss_word;
    reg  [2:0]  miss_way;
    reg  [1:0]  refill_word;
    reg  [31:0] refill_buf0;
    reg  [31:0] refill_buf1;
    reg  [31:0] refill_buf2;
    reg  [31:0] refill_buf3;

    // LAB3修改：用扁平化的寄存器阵列表示“最多 8 路”的 tag/data 存储。
    // tag/valid 深度按 8 * 32 预留；data 深度按 8 * 32 * 4 预留。
    // 当选择 4 路或 8 路时，只使用低 16 组或低 8 组，对应未用空间不会被访问。
    reg  [IC_TAG_BITS-1:0] tag_mem [0:IC_LINE_NUM-1];
    reg         valid_mem [0:IC_LINE_NUM-1];
    reg  [31:0] data_mem [0:IC_WORD_NUM-1];
    reg  [2:0]  replace_way [0:IC_SET_NUM-1];

    integer set_idx;
    integer line_idx;
    integer way_idx;

    wire [IC_TAG_BITS-1:0] req_tag;
    wire [IC_SET_BITS-1:0]  req_set;
    wire [1:0]  req_word;
    wire [IC_SET_BITS+1:0]  req_line_idx;
    reg         req_hit;
    reg  [2:0]  req_hit_way;
    reg  [31:0] req_hit_data;
    reg  [31:0] req_hit_data1;
    reg         req_hit_data1_valid;
    reg  [2:0]  req_replace_way;
    wire [31:0] req_line_base;
    reg         found_invalid_way;

    wire        refill_word_done_now;
    wire        refill_last_word_done_now;
    wire        refill_return_now;
    wire [31:0] refill_word_addr;
    wire [31:0] refill_commit_word0;
    wire [31:0] refill_commit_word1;
    wire [31:0] refill_commit_word2;
    wire [31:0] refill_commit_word3;
    wire [31:0] refill_resp_data;
    wire [31:0] refill_resp_data1;
    wire        refill_resp_data1_valid;

    assign req_tag      = inst_addr_i[31:IC_SET_BITS+4];
    assign req_set      = inst_addr_i[IC_SET_BITS+3:4];
    assign req_word     = inst_addr_i[3:2];
    assign req_line_idx = {req_set, req_word};

    // LAB3修改：按可配置路数扫描当前 set 的所有 active way。
    // 命中时返回第一个命中的数据；未命中时优先占用无效 way，否则使用轮转替换指针。
    always @(*) begin
        req_hit = 1'b0;
        req_hit_way = 3'd0;
        req_hit_data = 32'd0;
        req_hit_data1 = 32'd0;
        req_hit_data1_valid = 1'b0;
        req_replace_way = replace_way[req_set];
        found_invalid_way = 1'b0;

        for (way_idx = 0; way_idx < IC_WAY_NUM; way_idx = way_idx + 1) begin
            if ((~req_hit) &&
                valid_mem[{way_idx[2:0], req_set}] &&
                (tag_mem[{way_idx[2:0], req_set}] == req_tag)) begin
                req_hit = 1'b1;
                req_hit_way = way_idx[2:0];
                req_hit_data = data_mem[{way_idx[2:0], req_line_idx}];
                // LAB5修改：I-cache 命中时尽量同时返回 PC 和 PC+4 两条指令。
                // 因 cache line 为 16B，如果当前 word 不是 line 的最后一个 word，就可以直接取同一行的下一个 word 作为 lane1。
                req_hit_data1_valid = (req_word != 2'd3);
                req_hit_data1 = (req_word == 2'd0) ? data_mem[{way_idx[2:0], req_set, 2'd1}] :
                                (req_word == 2'd1) ? data_mem[{way_idx[2:0], req_set, 2'd2}] :
                                (req_word == 2'd2) ? data_mem[{way_idx[2:0], req_set, 2'd3}] :
                                                     32'd0;
            end

            if ((~found_invalid_way) && (~valid_mem[{way_idx[2:0], req_set}])) begin
                found_invalid_way = 1'b1;
                req_replace_way = way_idx[2:0];
            end
        end
    end

    assign req_line_base = {inst_addr_i[31:4], 4'b0000};

    assign refill_word_done_now      = (ic_state == IC_REFILL_WAIT) && (~mem_stall_i);
    assign refill_last_word_done_now = refill_word_done_now && (refill_word == 2'd3);
    assign refill_return_now         = refill_last_word_done_now && (~inst_req_valid_i);
    assign refill_word_addr          = miss_line_base + {28'd0, refill_word, 2'b00};
    assign refill_commit_word0       = refill_buf0;
    assign refill_commit_word1       = refill_buf1;
    assign refill_commit_word2       = refill_buf2;
    assign refill_commit_word3       = mem_rdata_i;
    assign refill_resp_data =
        (miss_word == 2'd0) ? refill_commit_word0 :
        (miss_word == 2'd1) ? refill_commit_word1 :
        (miss_word == 2'd2) ? refill_commit_word2 :
                              refill_commit_word3;
    // LAB5修改：miss 回填完成后也从刚收齐的 4-word cache line 中组装双指令束。
    // 如果 miss 的 word 已经是 line 的最后一个 word，则 lane1 无效，Core 会只发射 lane0。
    assign refill_resp_data1_valid = (miss_word != 2'd3);
    assign refill_resp_data1 =
        (miss_word == 2'd0) ? refill_commit_word1 :
        (miss_word == 2'd1) ? refill_commit_word2 :
        (miss_word == 2'd2) ? refill_commit_word3 :
                              32'd0;

    assign inst_rdata_o = refill_return_now ? refill_resp_data : hit_rdata_latch;
    assign inst_rdata1_o = refill_return_now ? refill_resp_data1 : hit_rdata1_latch;
    assign inst_rdata1_valid_o = refill_return_now ? refill_resp_data1_valid : hit_rdata1_valid_latch;

    always @(*) begin
        mem_req_valid_o = 1'b0;
        mem_addr_o = refill_word_addr;
        inst_stall_o = 1'b0;
        inst_req_ready_o = 1'b0;

        case (ic_state)
            IC_IDLE: begin
                if (inst_req_valid_i && (~req_hit)) begin
                    mem_req_valid_o = 1'b1;
                    mem_addr_o = req_line_base;
                    inst_stall_o = 1'b1;
                end
            end

            IC_HIT_RESP: begin
                inst_stall_o = 1'b0;
                inst_req_ready_o = 1'b1;
            end

            IC_REFILL_REQ: begin
                if (inst_req_valid_i && req_hit) begin
                    inst_stall_o = 1'b0;
                end
                else if (inst_req_valid_i && (~req_hit)) begin
                    mem_req_valid_o = 1'b1;
                    mem_addr_o = req_line_base;
                    inst_stall_o = 1'b1;
                end
                else begin
                    mem_req_valid_o = 1'b1;
                    mem_addr_o = refill_word_addr;
                    inst_stall_o = 1'b1;
                end
            end

            IC_REFILL_WAIT: begin
                if (inst_req_valid_i && req_hit) begin
                    inst_stall_o = 1'b0;
                end
                else if (inst_req_valid_i && (~req_hit)) begin
                    mem_req_valid_o = 1'b1;
                    mem_addr_o = req_line_base;
                    inst_stall_o = 1'b1;
                end
                else if (refill_last_word_done_now) begin
                    inst_stall_o = 1'b0;
                end
                else begin
                    inst_stall_o = 1'b1;
                end
            end

            default: begin
                inst_stall_o = 1'b0;
            end
        endcase
    end

    // LAB3修改：状态机严格贴合现有 LAB2 取指接口。
    // hit 只多保留一拍；miss 时逐字请求 BaseRAM，整行收齐后一次性写入 cache，并在最后一字返回时放行 Core。
    always @(posedge clk) begin
        if (rst) begin
            ic_state <= IC_IDLE;
            hit_rdata_latch <= 32'd0;
            hit_rdata1_latch <= 32'd0;
            hit_rdata1_valid_latch <= 1'b0;
            miss_line_base <= 32'd0;
            miss_tag <= {IC_TAG_BITS{1'b0}};
            miss_set <= {IC_SET_BITS{1'b0}};
            miss_word <= 2'd0;
            miss_way <= 3'd0;
            refill_word <= 2'd0;
            refill_buf0 <= 32'd0;
            refill_buf1 <= 32'd0;
            refill_buf2 <= 32'd0;
            refill_buf3 <= 32'd0;
            for (line_idx = 0; line_idx < IC_LINE_NUM; line_idx = line_idx + 1) begin
                valid_mem[line_idx] <= 1'b0;
                tag_mem[line_idx] <= {IC_TAG_BITS{1'b0}};
            end
            for (set_idx = 0; set_idx < IC_SET_NUM; set_idx = set_idx + 1) begin
                replace_way[set_idx] <= 1'b0;
            end
            for (line_idx = 0; line_idx < IC_WORD_NUM; line_idx = line_idx + 1) begin
                data_mem[line_idx] <= 32'd0;
            end
        end
        else begin
            case (ic_state)
                IC_IDLE: begin
                    if (inst_req_valid_i && req_hit) begin
                        hit_rdata_latch <= req_hit_data;
                        hit_rdata1_latch <= req_hit_data1;
                        hit_rdata1_valid_latch <= req_hit_data1_valid;
                        ic_state <= IC_HIT_RESP;
                    end
                    else if (inst_req_valid_i && (~req_hit)) begin
                        miss_line_base <= req_line_base;
                        miss_tag <= req_tag;
                        miss_set <= req_set;
                        miss_word <= req_word;
                        miss_way <= req_replace_way;
                        refill_word <= 2'd0;
                        refill_buf0 <= 32'd0;
                        refill_buf1 <= 32'd0;
                        refill_buf2 <= 32'd0;
                        refill_buf3 <= 32'd0;
                        ic_state <= IC_REFILL_WAIT;
                    end
                end

                IC_HIT_RESP: begin
                    ic_state <= IC_IDLE;
                end

                IC_REFILL_REQ: begin
                    if (inst_req_valid_i && req_hit) begin
                        hit_rdata_latch <= req_hit_data;
                        hit_rdata1_latch <= req_hit_data1;
                        hit_rdata1_valid_latch <= req_hit_data1_valid;
                        ic_state <= IC_HIT_RESP;
                    end
                    else if (inst_req_valid_i && (~req_hit)) begin
                        miss_line_base <= req_line_base;
                        miss_tag <= req_tag;
                        miss_set <= req_set;
                        miss_word <= req_word;
                        miss_way <= req_replace_way;
                        refill_word <= 2'd0;
                        refill_buf0 <= 32'd0;
                        refill_buf1 <= 32'd0;
                        refill_buf2 <= 32'd0;
                        refill_buf3 <= 32'd0;
                        ic_state <= IC_REFILL_WAIT;
                    end
                    else begin
                        ic_state <= IC_REFILL_WAIT;
                    end
                end

                IC_REFILL_WAIT: begin
                    if (inst_req_valid_i && req_hit) begin
                        hit_rdata_latch <= req_hit_data;
                        hit_rdata1_latch <= req_hit_data1;
                        hit_rdata1_valid_latch <= req_hit_data1_valid;
                        ic_state <= IC_HIT_RESP;
                    end
                    else if (inst_req_valid_i && (~req_hit)) begin
                        miss_line_base <= req_line_base;
                        miss_tag <= req_tag;
                        miss_set <= req_set;
                        miss_word <= req_word;
                        miss_way <= req_replace_way;
                        refill_word <= 2'd0;
                        refill_buf0 <= 32'd0;
                        refill_buf1 <= 32'd0;
                        refill_buf2 <= 32'd0;
                        refill_buf3 <= 32'd0;
                        ic_state <= IC_REFILL_WAIT;
                    end
                    else if (refill_word_done_now) begin
                        case (refill_word)
                            2'd0: refill_buf0 <= mem_rdata_i;
                            2'd1: refill_buf1 <= mem_rdata_i;
                            2'd2: refill_buf2 <= mem_rdata_i;
                            default: refill_buf3 <= mem_rdata_i;
                        endcase

                        if (refill_word == 2'd3) begin
                            // LAB3修改：回填时把 4 个字整行写入“被选中的 way”。
                            data_mem[{miss_way, miss_set, 2'd0}] <= refill_commit_word0;
                            data_mem[{miss_way, miss_set, 2'd1}] <= refill_commit_word1;
                            data_mem[{miss_way, miss_set, 2'd2}] <= refill_commit_word2;
                            data_mem[{miss_way, miss_set, 2'd3}] <= refill_commit_word3;
                            tag_mem[{miss_way, miss_set}] <= miss_tag;
                            valid_mem[{miss_way, miss_set}] <= 1'b1;

                            // LAB3修改：替换策略使用简单 round-robin。
                            replace_way[miss_set] <=
                                (miss_way == (IC_WAY_NUM - 1)) ? 3'd0 : (miss_way + 3'd1);
                            ic_state <= IC_IDLE;
                        end
                        else begin
                            refill_word <= refill_word + 2'd1;
                            ic_state <= IC_REFILL_REQ;
                        end
                    end
                end

                default: begin
                    ic_state <= IC_IDLE;
                end
            endcase
        end
    end

endmodule

module DCache(
    input  wire        clk,
    input  wire        rst,
    input  wire        data_r_req_i,
    input  wire        data_w_req_i,
    input  wire [31:0] data_addr_i,
    input  wire [31:0] data_wdata_i,
    input  wire [3:0]  data_be_i,
    output wire [31:0] data_rdata_o,
    output reg         data_stall_o,
    output reg         mem_r_req_o,
    output reg         mem_w_req_o,
    output reg  [31:0] mem_addr_o,
    output reg  [31:0] mem_wdata_o,
    output reg  [3:0]  mem_be_o,
    input  wire [31:0] mem_rdata_i,
    input  wire        mem_stall_i
);

    // LAB3修改：D-cache 采用题目指定的 2-way set associative、16B line、1KB 容量。
    // 因此共有 64 条 line = 32 组 * 2 路；每条 line 含 4 个 32-bit word。
    // LAB3修改：D-cache 路数可在这里手动选择 2 / 4 / 8；总容量固定为 1KB，因此组数与 tag 位宽自动跟随变化。
    localparam integer DC_WAY_NUM  = 8;
    localparam integer DC_SET_BITS = (DC_WAY_NUM == 2) ? 5 :
                                     (DC_WAY_NUM == 4) ? 4 :
                                                          3;
    localparam integer DC_SET_NUM  = (1 << DC_SET_BITS);
    localparam integer DC_LINE_NUM = DC_WAY_NUM * DC_SET_NUM;
    localparam integer DC_WORD_NUM = DC_LINE_NUM * 4;
    localparam integer DC_TAG_BITS = 28 - DC_SET_BITS;
    localparam [2:0] DC_IDLE      = 3'd0;
    localparam [2:0] DC_LOOKUP    = 3'd1;
    localparam [2:0] DC_WRITEBACK = 3'd2;
    localparam [2:0] DC_FILL_REQ  = 3'd3;
    localparam [2:0] DC_FILL_WAIT = 3'd4;

    reg [2:0]  dc_state;
    reg        req_is_read_latched;
    reg        req_is_write_latched;
    reg [31:0] req_addr_latched;
    reg [31:0] req_wdata_latched;
    reg [3:0]  req_be_latched;

    reg [2:0]  victim_way_latched;
    reg [31:0] victim_line_base_latched;
    reg [1:0]  wb_word;
    reg [31:0] wb_buf0;
    reg [31:0] wb_buf1;
    reg [31:0] wb_buf2;
    reg [31:0] wb_buf3;

    reg [1:0]  fill_word;
    reg [31:0] fill_buf0;
    reg [31:0] fill_buf1;
    reg [31:0] fill_buf2;
    reg [31:0] fill_buf3;

    // LAB3修改：D-cache 改成扁平寄存器阵列，实现方式与当前 I-cache 保持一致，
    // 这样可以在不改变现有 miss / write-back 状态机语义的前提下支持 2/4/8 路组相联。
    reg [DC_TAG_BITS-1:0] tag_mem [0:DC_LINE_NUM-1];
    reg                   valid_mem [0:DC_LINE_NUM-1];
    reg                   dirty_mem [0:DC_LINE_NUM-1];
    reg [31:0]            data_mem [0:DC_WORD_NUM-1];
    reg [2:0]             replace_way [0:DC_SET_NUM-1];

    integer set_idx;
    integer word_idx;
    integer way_idx;

    wire        req_active_now;
    wire [DC_TAG_BITS-1:0] req_tag_latched;
    wire [DC_SET_BITS-1:0]  req_set_latched;
    wire [1:0]  req_word_latched;
    wire [DC_SET_BITS+1:0]  req_line_idx_latched;
    reg         req_hit;
    reg  [2:0]  req_hit_way;
    reg  [31:0] req_hit_data;
    reg  [2:0]  req_replace_way;
    reg         found_invalid_way;
    reg         victim_valid_now;
    reg         victim_dirty_now;
    reg  [DC_TAG_BITS-1:0] victim_tag_now;
    reg  [31:0] victim_word0_now;
    reg  [31:0] victim_word1_now;
    reg  [31:0] victim_word2_now;
    reg  [31:0] victim_word3_now;
    wire [31:0] victim_line_base_now;

    wire [31:0] writeback_word_addr;
    wire [31:0] writeback_word_data;
    wire [31:0] fill_word_addr;
    wire        writeback_word_done_now;
    wire        fill_word_done_now;
    wire        fill_last_word_done_now;

    wire [31:0] fill_commit_word0;
    wire [31:0] fill_commit_word1;
    wire [31:0] fill_commit_word2;
    wire [31:0] fill_commit_word3;
    wire [31:0] fill_line_word0;
    wire [31:0] fill_line_word1;
    wire [31:0] fill_line_word2;
    wire [31:0] fill_line_word3;
    wire [31:0] fill_resp_data;

    // LAB3修改：sb 命中/缺失回填后都要按 byte-enable 把新字节合并进 cache line。
    function [31:0] merge_store_word;
        input [31:0] old_word;
        input [31:0] new_word;
        input [3:0]  be_n;
        begin
            merge_store_word = old_word;
            if (~be_n[0]) merge_store_word[7:0]   = new_word[7:0];
            if (~be_n[1]) merge_store_word[15:8]  = new_word[15:8];
            if (~be_n[2]) merge_store_word[23:16] = new_word[23:16];
            if (~be_n[3]) merge_store_word[31:24] = new_word[31:24];
        end
    endfunction

    // LAB3修改：把 4-word line 中被请求的那个 word 选出来，供 load hit / load miss 返回给 Core。
    function [31:0] pick_line_word;
        input [31:0] word0;
        input [31:0] word1;
        input [31:0] word2;
        input [31:0] word3;
        input [1:0]  idx;
        begin
            case (idx)
                2'd0: pick_line_word = word0;
                2'd1: pick_line_word = word1;
                2'd2: pick_line_word = word2;
                default: pick_line_word = word3;
            endcase
        end
    endfunction

    assign req_active_now      = data_r_req_i | data_w_req_i;
    assign req_tag_latched     = req_addr_latched[31:DC_SET_BITS+4];
    assign req_set_latched     = req_addr_latched[DC_SET_BITS+3:4];
    assign req_word_latched    = req_addr_latched[3:2];
    assign req_line_idx_latched = {req_set_latched, req_word_latched};

    // LAB3修改：按可配置路数循环搜索命中项；若 miss，则先找 invalid way，否则使用 round-robin victim。
    always @(*) begin
        req_hit = 1'b0;
        req_hit_way = 3'd0;
        req_hit_data = 32'd0;
        req_replace_way = replace_way[req_set_latched];
        found_invalid_way = 1'b0;
        victim_valid_now = 1'b0;
        victim_dirty_now = 1'b0;
        victim_tag_now = {DC_TAG_BITS{1'b0}};
        victim_word0_now = 32'd0;
        victim_word1_now = 32'd0;
        victim_word2_now = 32'd0;
        victim_word3_now = 32'd0;

        for (way_idx = 0; way_idx < DC_WAY_NUM; way_idx = way_idx + 1) begin
            if ((~req_hit) &&
                valid_mem[{way_idx[2:0], req_set_latched}] &&
                (tag_mem[{way_idx[2:0], req_set_latched}] == req_tag_latched)) begin
                req_hit = 1'b1;
                req_hit_way = way_idx[2:0];
                req_hit_data = data_mem[{way_idx[2:0], req_line_idx_latched}];
            end

            if ((~found_invalid_way) && (~valid_mem[{way_idx[2:0], req_set_latched}])) begin
                found_invalid_way = 1'b1;
                req_replace_way = way_idx[2:0];
            end
        end

        victim_valid_now = valid_mem[{req_replace_way, req_set_latched}];
        victim_dirty_now = dirty_mem[{req_replace_way, req_set_latched}];
        victim_tag_now = tag_mem[{req_replace_way, req_set_latched}];
        victim_word0_now = data_mem[{req_replace_way, req_set_latched, 2'd0}];
        victim_word1_now = data_mem[{req_replace_way, req_set_latched, 2'd1}];
        victim_word2_now = data_mem[{req_replace_way, req_set_latched, 2'd2}];
        victim_word3_now = data_mem[{req_replace_way, req_set_latched, 2'd3}];
    end

    // LAB3修改：替换策略采用简单 round-robin，并优先占用 invalid way。
    assign victim_line_base_now = {victim_tag_now, req_set_latched[DC_SET_BITS-1:0], 4'b0000};

    assign writeback_word_addr = victim_line_base_latched + {28'd0, wb_word, 2'b00};
    assign writeback_word_data = pick_line_word(wb_buf0, wb_buf1, wb_buf2, wb_buf3, wb_word);
    assign fill_word_addr      = {req_tag_latched, req_set_latched[DC_SET_BITS-1:0], 4'b0000} + {28'd0, fill_word, 2'b00};

    // LAB3修改：下层 ExtRAM 仍然沿用 LAB2 的 stall 语义。
    // 对写回而言，stall=0 表示当前 word 的写请求已经被下层接受；对回填而言，stall=0 表示本 word 的读数据已经就绪。
    assign writeback_word_done_now = (dc_state == DC_WRITEBACK) && (~mem_stall_i);
    assign fill_word_done_now      = ((dc_state == DC_FILL_REQ) || (dc_state == DC_FILL_WAIT)) && (~mem_stall_i);
    assign fill_last_word_done_now = fill_word_done_now && (fill_word == 2'd3);

    assign fill_commit_word0 = fill_buf0;
    assign fill_commit_word1 = fill_buf1;
    assign fill_commit_word2 = fill_buf2;
    assign fill_commit_word3 = mem_rdata_i;

    // LAB3修改：write-allocate。
    // store miss 在整行回填完以后，再把目标字/字节写入 cache，并把 dirty 位置 1。
    assign fill_line_word0 = (req_is_write_latched && (req_word_latched == 2'd0)) ?
                             merge_store_word(fill_commit_word0, req_wdata_latched, req_be_latched) :
                             fill_commit_word0;
    assign fill_line_word1 = (req_is_write_latched && (req_word_latched == 2'd1)) ?
                             merge_store_word(fill_commit_word1, req_wdata_latched, req_be_latched) :
                             fill_commit_word1;
    assign fill_line_word2 = (req_is_write_latched && (req_word_latched == 2'd2)) ?
                             merge_store_word(fill_commit_word2, req_wdata_latched, req_be_latched) :
                             fill_commit_word2;
    assign fill_line_word3 = (req_is_write_latched && (req_word_latched == 2'd3)) ?
                             merge_store_word(fill_commit_word3, req_wdata_latched, req_be_latched) :
                             fill_commit_word3;
    assign fill_resp_data  = pick_line_word(fill_line_word0, fill_line_word1, fill_line_word2, fill_line_word3, req_word_latched);

    // LAB3修改：Core 侧保持原接口，不额外增加 ready。
    // load hit 在 LOOKUP 结束那一拍返回；load miss 在最后一个回填 word 返回那一拍释放 stall。
    assign data_rdata_o =
        ((dc_state == DC_LOOKUP) && req_hit && req_is_read_latched) ? req_hit_data :
        (((dc_state == DC_FILL_REQ) || (dc_state == DC_FILL_WAIT)) && fill_last_word_done_now && req_is_read_latched) ? fill_resp_data :
        32'd0;

    always @(*) begin
        mem_r_req_o = 1'b0;
        mem_w_req_o = 1'b0;
        mem_addr_o = 32'd0;
        mem_wdata_o = 32'd0;
        mem_be_o = 4'b0000;
        data_stall_o = 1'b0;

        case (dc_state)
            DC_IDLE: begin
                // LAB3修改：为了满足“本周期命中、下周期读出”的节奏，任何前台数据访问都先停一拍进入 LOOKUP。
                data_stall_o = req_active_now;
            end

            DC_LOOKUP: begin
                // LAB3修改：hit 时下一拍直接放行；miss 则继续停住，转入写回/回填流程。
                data_stall_o = ~req_hit;
            end

            DC_WRITEBACK: begin
                // LAB3修改：脏块写回逐 word 发送到下层，直到当前 word 被接受。
                mem_w_req_o = 1'b1;
                mem_addr_o = writeback_word_addr;
                mem_wdata_o = writeback_word_data;
                mem_be_o = 4'b0000;
                data_stall_o = 1'b1;
            end

            DC_FILL_REQ: begin
                // LAB3修改：line fill 逐 word 发起读请求。
                mem_r_req_o = 1'b1;
                mem_addr_o = fill_word_addr;
                mem_be_o = 4'b0000;
                data_stall_o = ~fill_last_word_done_now;
            end

            DC_FILL_WAIT: begin
                // Keep the level request asserted until the backend
                // acknowledges this exact word.  Dropping mem_r_req_o here
                // makes a request-qualified controller report stall=0 and
                // falsely advances fill_word without receiving data.
                mem_r_req_o = 1'b1;
                mem_addr_o = fill_word_addr;
                mem_be_o = 4'b0000;
                data_stall_o = ~fill_last_word_done_now;
            end

            default: begin
                data_stall_o = 1'b0;
            end
        endcase
    end

    // LAB3修改：D-cache 与当前 LAB2 流水线的适配方式是“整笔数据访问独占 MEM 级”。
    // 因为 dmem_stall 会冻结 EX/MEM，所以 miss / writeback 期间不会有新的前台数据请求穿透进来，状态机可以只服务当前这一笔请求。
    always @(posedge clk) begin
        if (rst) begin
            dc_state <= DC_IDLE;
            req_is_read_latched <= 1'b0;
            req_is_write_latched <= 1'b0;
            req_addr_latched <= 32'd0;
            req_wdata_latched <= 32'd0;
            req_be_latched <= 4'b1111;
            victim_way_latched <= 3'd0;
            victim_line_base_latched <= 32'd0;
            wb_word <= 2'd0;
            wb_buf0 <= 32'd0;
            wb_buf1 <= 32'd0;
            wb_buf2 <= 32'd0;
            wb_buf3 <= 32'd0;
            fill_word <= 2'd0;
            fill_buf0 <= 32'd0;
            fill_buf1 <= 32'd0;
            fill_buf2 <= 32'd0;
            fill_buf3 <= 32'd0;
            // LAB3修改：底层阵列改成统一的 tag/valid/dirty/data 扁平存储后，复位时按整张表清空。
            for (set_idx = 0; set_idx < DC_LINE_NUM; set_idx = set_idx + 1) begin
                valid_mem[set_idx] <= 1'b0;
                dirty_mem[set_idx] <= 1'b0;
                tag_mem[set_idx] <= {DC_TAG_BITS{1'b0}};
            end
            for (set_idx = 0; set_idx < DC_SET_NUM; set_idx = set_idx + 1) begin
                replace_way[set_idx] <= 3'd0;
            end
            for (word_idx = 0; word_idx < DC_WORD_NUM; word_idx = word_idx + 1) begin
                data_mem[word_idx] <= 32'd0;
            end
        end
        else begin
            case (dc_state)
                DC_IDLE: begin
                    if (req_active_now) begin
                        req_is_read_latched <= data_r_req_i;
                        req_is_write_latched <= data_w_req_i;
                        req_addr_latched <= data_addr_i;
                        req_wdata_latched <= data_wdata_i;
                        req_be_latched <= data_be_i;
                        dc_state <= DC_LOOKUP;
                    end
                end

                DC_LOOKUP: begin
                    if (req_hit) begin
                        if (req_is_write_latched) begin
                            // LAB3修改：store hit 直接更新 cache line，并把 dirty 位置 1。
                            // LAB3修改：命中 way 由循环搜索结果 req_hit_way 给出，因此写命中更新也统一落到扁平阵列。
                            data_mem[{req_hit_way, req_line_idx_latched}] <=
                                merge_store_word(req_hit_data, req_wdata_latched, req_be_latched);
                            dirty_mem[{req_hit_way, req_set_latched}] <= 1'b1;
                        end
                        dc_state <= DC_IDLE;
                    end
                    else begin
                        victim_way_latched <= req_replace_way;
                        fill_word <= 2'd0;
                        fill_buf0 <= 32'd0;
                        fill_buf1 <= 32'd0;
                        fill_buf2 <= 32'd0;
                        fill_buf3 <= 32'd0;

                        if (victim_valid_now && victim_dirty_now) begin
                            // LAB3修改：write-back。
                            // 替换脏块前，先把整条 victim line 缓存到写回缓冲，再逐 word 写回下层。
                            victim_line_base_latched <= victim_line_base_now;
                            wb_word <= 2'd0;
                            wb_buf0 <= victim_word0_now;
                            wb_buf1 <= victim_word1_now;
                            wb_buf2 <= victim_word2_now;
                            wb_buf3 <= victim_word3_now;
                            dc_state <= DC_WRITEBACK;
                        end
                        else begin
                            dc_state <= DC_FILL_REQ;
                        end
                    end
                end

                DC_WRITEBACK: begin
                    if (writeback_word_done_now) begin
                        if (wb_word == 2'd3) begin
                            fill_word <= 2'd0;
                            fill_buf0 <= 32'd0;
                            fill_buf1 <= 32'd0;
                            fill_buf2 <= 32'd0;
                            fill_buf3 <= 32'd0;
                            dc_state <= DC_FILL_REQ;
                        end
                        else begin
                            wb_word <= wb_word + 2'd1;
                        end
                    end
                end

                DC_FILL_REQ: begin
                    if (fill_word_done_now) begin
                        case (fill_word)
                            2'd0: fill_buf0 <= mem_rdata_i;
                            2'd1: fill_buf1 <= mem_rdata_i;
                            2'd2: fill_buf2 <= mem_rdata_i;
                            default: fill_buf3 <= mem_rdata_i;
                        endcase

                        if (fill_word == 2'd3) begin
                            // LAB3修改：line fill 完成后一次性提交整条 line。
                            // load miss 提交 clean line；store miss 则在提交前合并写数据，并把 dirty 位置 1。
                            // LAB3修改：回填提交统一写入被选中的 victim way，并把下一次替换指针推进到后继 way。
                            data_mem[{victim_way_latched, req_set_latched, 2'd0}] <= fill_line_word0;
                            data_mem[{victim_way_latched, req_set_latched, 2'd1}] <= fill_line_word1;
                            data_mem[{victim_way_latched, req_set_latched, 2'd2}] <= fill_line_word2;
                            data_mem[{victim_way_latched, req_set_latched, 2'd3}] <= fill_line_word3;
                            tag_mem[{victim_way_latched, req_set_latched}] <= req_tag_latched;
                            valid_mem[{victim_way_latched, req_set_latched}] <= 1'b1;
                            dirty_mem[{victim_way_latched, req_set_latched}] <= req_is_write_latched;

                            replace_way[req_set_latched] <=
                                (victim_way_latched == (DC_WAY_NUM - 1)) ? 3'd0 : (victim_way_latched + 3'd1);
                            dc_state <= DC_IDLE;
                        end
                        else begin
                            fill_word <= fill_word + 2'd1;
                        end
                    end
                    else begin
                        dc_state <= DC_FILL_WAIT;
                    end
                end

                DC_FILL_WAIT: begin
                    if (fill_word_done_now) begin
                        case (fill_word)
                            2'd0: fill_buf0 <= mem_rdata_i;
                            2'd1: fill_buf1 <= mem_rdata_i;
                            2'd2: fill_buf2 <= mem_rdata_i;
                            default: fill_buf3 <= mem_rdata_i;
                        endcase

                        if (fill_word == 2'd3) begin
                            // LAB3修改：FILL_WAIT 结束时的提交逻辑与 FILL_REQ 完成拍保持一致。
                            data_mem[{victim_way_latched, req_set_latched, 2'd0}] <= fill_line_word0;
                            data_mem[{victim_way_latched, req_set_latched, 2'd1}] <= fill_line_word1;
                            data_mem[{victim_way_latched, req_set_latched, 2'd2}] <= fill_line_word2;
                            data_mem[{victim_way_latched, req_set_latched, 2'd3}] <= fill_line_word3;
                            tag_mem[{victim_way_latched, req_set_latched}] <= req_tag_latched;
                            valid_mem[{victim_way_latched, req_set_latched}] <= 1'b1;
                            dirty_mem[{victim_way_latched, req_set_latched}] <= req_is_write_latched;

                            replace_way[req_set_latched] <=
                                (victim_way_latched == (DC_WAY_NUM - 1)) ? 3'd0 : (victim_way_latched + 3'd1);
                            dc_state <= DC_IDLE;
                        end
                        else begin
                            fill_word <= fill_word + 2'd1;
                            dc_state <= DC_FILL_REQ;
                        end
                    end
                end

                default: begin
                    dc_state <= DC_IDLE;
                end
            endcase
        end
    end

endmodule

module Mmap(
    input  wire        inst_req_i,
    input  wire [31:0] inst_addr_i,
    input  wire        data_r_req_i,
    input  wire        data_w_req_i,
    input  wire [31:0] data_addr_i,
    input  wire [31:0] data_wdata_i,
    input  wire [3:0]  data_be_i,
    output wire        base_inst_req_o,
    output wire [19:0] base_inst_addr_o,
    output wire        ext_data_r_req_o,
    output wire        ext_data_w_req_o,
    output wire [19:0] ext_data_addr_o,
    output wire [31:0] ext_data_wdata_o,
    output wire [3:0]  ext_data_be_o
);

    localparam [31:0] BASE_BEGIN = 32'h8000_0000;
    localparam [31:0] BASE_END   = 32'h803F_FFFF;
    localparam [31:0] EXT_BEGIN  = 32'h8040_0000;
    localparam [31:0] EXT_END    = 32'h807F_FFFF;

    wire inst_hit_base;
    wire data_hit_ext;

    // LAB2修改：Mmap 的职责是“看地址决定片选”。
    // 命中 BaseRAM 时只发出指令读请求；命中 ExtRAM 时只发出数据读/写请求；未命中时不选中任何芯片。
    assign inst_hit_base = (inst_addr_i >= BASE_BEGIN) && (inst_addr_i <= BASE_END);
    assign data_hit_ext  = (data_addr_i >= EXT_BEGIN) && (data_addr_i <= EXT_END);

    assign base_inst_req_o  = inst_req_i & inst_hit_base;
    assign base_inst_addr_o = inst_addr_i[21:2];
    assign ext_data_r_req_o = data_r_req_i & data_hit_ext;
    assign ext_data_w_req_o = data_w_req_i & data_hit_ext;
    assign ext_data_addr_o  = data_addr_i[21:2];
    assign ext_data_wdata_o = data_wdata_i;
    assign ext_data_be_o    = data_be_i;

endmodule

module MemCtrl(
    input  wire        clk,
    input  wire        rst,
    input  wire [19:0] base_inst_addr_i,
    output wire [31:0] base_inst_rdata_o,
    output wire        base_inst_stall_o,//LAB2阻塞信号——inst_stall,表示在读取指令中（新指令到来或老指令还未读完）
    input wire         base_inst_req_valid,
    output wire        base_inst_req_ready,

    input  wire        ext_data_r_req_i,
    input  wire        ext_data_w_req_i,
    input  wire [19:0] ext_data_addr_i,
    input  wire [31:0] ext_data_wdata_i,
    input  wire [3:0]  ext_data_be_i,
    output wire [31:0] ext_data_rdata_o,
    output reg         ext_data_stall_o,//LAB2阻塞信号——dmem_stall/mem_stall,表示数据访存进行中

    input  wire [31:0] base_ram_rdata_i,
    output wire [19:0] base_ram_addr_o,
    output wire [3:0]  base_ram_be_n_o,
    output wire        base_ram_ce_n_o,
    output wire        base_ram_oe_n_o,
    output wire        base_ram_we_n_o,
    output wire [31:0] base_ram_wdata_o,
    output wire        base_ram_wdata_oe_o,//只读不写，占位

    input  wire [31:0] ext_ram_rdata_i,
    output wire [19:0] ext_ram_addr_o,
    output wire [3:0]  ext_ram_be_n_o,
    output wire        ext_ram_ce_n_o,
    output wire        ext_ram_oe_n_o,
    output wire        ext_ram_we_n_o,
    output wire [31:0] ext_ram_wdata_o,
    output wire        ext_ram_wdata_oe_o
);

    localparam [1:0] EXT_IDLE          = 2'd0;
    localparam [1:0] EXT_READ          = 2'd1;
    localparam [1:0] EXT_WRITE         = 2'd2;
    localparam [1:0] EXT_WRITE_RECOVER = 2'd3;

    wire [3:0] sram_cycles = {2'b00, `SRAM_TIME};//SRAM_TIME=3,共四个周期
    wire [3:0] sram_last   = sram_cycles - 4'd1;
    wire       sram_single_cycle = (sram_cycles <= 4'd1);

    // ----------------------------------------------------------------
    // BaseRAM 指令读控制器
    // ----------------------------------------------------------------
    reg [3:0]  base_cnt;
    reg        base_busy;
    reg [19:0] base_addr_latched;
    wire       base_accept_now;
    wire       base_active_now;
    wire       base_last_cycle;
    reg [31:0] base_inst_rdata_latch;
    always @(posedge clk) begin
        if (rst) begin
            base_inst_rdata_latch <= 32'd0;
        end
        // 当处于最后一拍且 CPU 即将读走数据时，存入寄存器
        else if (base_last_cycle) begin
            base_inst_rdata_latch <= base_ram_rdata_i;
        end
    end
    //未接收到信号时，ready信号为0，空闲;接收到信号时拉高一周期
    // reg base_inst_req_ready_r;
    //  always @(posedge clk) begin
    //     if (rst) begin
    //         base_inst_req_ready_r <= 1'b0;
    //     end
    //     else begin
    //         base_inst_req_ready_r <= base_accept_now;
    //     end
    // end
    // assign base_inst_req_ready = base_inst_req_ready_r;

    assign base_accept_now   = base_inst_req_valid;
    assign base_active_now   = base_busy | base_accept_now;
    assign base_last_cycle   = base_busy & (base_cnt == sram_last);
    assign base_inst_stall_o = 
    base_busy ? (~base_last_cycle) : (base_inst_req_valid);
    // 修改原来的 assign base_inst_rdata_o = base_ram_rdata_i;
    assign base_inst_rdata_o = base_last_cycle ? base_ram_rdata_i : base_inst_rdata_latch;

    // LAB2修改：Base 控制器只处理“指令读”这一类请求。
    // 它有独立的计数器，计数到最后一个访问周期时直接放行 IF 级，让 Core 在该拍取走指令。
    always @(posedge clk) begin
        if (rst) begin
            base_busy <= 1'b0;
            base_cnt <= 4'd0;
            base_addr_latched <= 20'd0;
        end
        //无读覆盖
        else if (base_inst_req_valid & (~base_busy)) begin
            base_busy <= ~sram_single_cycle;
            base_cnt <= sram_single_cycle ? 4'd0 : 4'd1;
            base_addr_latched <= base_inst_addr_i;
        end
        //有读覆盖
        else if (base_inst_req_valid & base_busy) begin
            base_cnt <= 4'd0;
            base_addr_latched <= base_inst_addr_i;
        end
        else if (base_busy) begin
            if (base_last_cycle) begin //其实不会触发，busy一直为1连续读入
                base_busy <= 1'b0;
                base_cnt <= 4'd0;
            end
            else begin
                base_cnt <= base_cnt + 4'd1;
            end
        end
    end

    assign base_ram_addr_o = base_busy ? base_addr_latched : base_inst_addr_i;
    assign base_ram_be_n_o = base_active_now ? 4'b0000 : 4'b1111;
    assign base_ram_ce_n_o = ~base_active_now;
    assign base_ram_oe_n_o = ~base_active_now;
    assign base_ram_we_n_o = 1'b1;
    assign base_ram_wdata_o = 32'b0;
    assign base_ram_wdata_oe_o = 1'b0;


    // ----------------------------------------------------------------
    // ExtRAM 数据读/写控制器
    // ----------------------------------------------------------------
    reg [1:0]  ext_state;
    reg [3:0]  ext_cnt;
    reg [19:0] ext_addr_latched;
    reg [31:0] ext_wdata_latched;
    reg [3:0]  ext_be_latched;

    reg        wrbuf_valid;//值为1时表示有1条未提交
    reg [19:0] wrbuf_addr;
    reg [31:0] wrbuf_wdata;
    reg [3:0]  wrbuf_be;

    wire ext_last_cycle;
    wire start_read_now;
    wire start_write_now;
    wire ext_read_active_now;
    wire ext_write_active_now;
    wire ext_write_pulse_now;
    wire accept_store_to_buffer;
    wire raw_forward;
    wire [19:0] ext_read_addr_now;
    wire ram_data_stable = (ext_state == EXT_READ && ext_last_cycle);
    reg [31:0] ext_rdata_latch;
    always @(posedge clk) begin
        if (rst) begin
            ext_rdata_latch <= 32'd0;
        end
        // 当处于最后一拍且 CPU 即将读走数据时，存入寄存器
        else if (ram_data_stable) begin
            ext_rdata_latch <= ext_ram_rdata_i;
        end
    end

    wire [31:0] ext_data_stable;
    assign ext_data_stable = ram_data_stable ? ext_ram_rdata_i : ext_rdata_latch;

    wire [31:0] ready_merged_data = {
        (wrbuf_be[3] ?  ext_data_stable[31:24] : wrbuf_wdata[31:24]),
        (wrbuf_be[2] ?  ext_data_stable[23:16] : wrbuf_wdata[23:16]),
        (wrbuf_be[1] ?  ext_data_stable[15:8]  : wrbuf_wdata[15:8]),
        (wrbuf_be[0] ?  ext_data_stable[7:0]   : wrbuf_wdata[7:0])
    };

    // 4. 优化输出选择逻辑
    // 只有“当前确实在做读访问”时，才允许 RAW 合并和把 SRAM 总线值回送给 Core。
    // 这样可以避免写周期/空闲周期里总线上的瞬态值污染 dmem_rdata。
    // 这里不额外增加读结果保持寄存器：当前问题已经确认不在 lw 本身，而在其后的相关指令取数时机。
    // 因此 ExtRAM 一侧保持最直接的数据通路，只负责“当前拍的真实读结果”和“命中 wrbuf 时的 RAW 合并”。
    assign ext_read_addr_now = (ext_state == EXT_READ) ? ext_addr_latched : ext_data_addr_i;
    assign ext_data_rdata_o = raw_forward ? ready_merged_data : ext_data_stable;
    
    assign raw_forward = ext_read_active_now && wrbuf_valid && (wrbuf_addr == ext_read_addr_now);
  
    assign ext_last_cycle = ((ext_state == EXT_READ) || (ext_state == EXT_WRITE)) &&
                            (ext_cnt == sram_last);

    // LAB2修改：读请求不能忽略尚未提交的 store。
    // 当前实现遵循“读优先于后台写回”的原则：只要前台空闲且 Core 提出了读请求，就先启动读；
    // 如果读地址正好命中 wrbuf，再通过 raw_forward 把尚未落盘的 store 结果合并回送给 Core。
    assign start_read_now = (ext_state == EXT_IDLE) && ext_data_r_req_i;

    // LAB2修改：后台写回只在“当前无读”时进行。
    // 这样可以满足题目要求的“读优先级高于写数据，在无读时后台将写落盘”。
    assign start_write_now = (ext_state == EXT_IDLE) && wrbuf_valid && (~ext_data_r_req_i);

    assign ext_read_active_now  = (ext_state == EXT_READ) || start_read_now;
    assign ext_write_active_now = (ext_state == EXT_WRITE) ||
                                  (ext_state == EXT_WRITE_RECOVER) ||
                                  start_write_now;
    // start_write_now 和 EXT_WRITE_SETUP 这两拍先把地址、数据和字节使能稳定到 SRAM 引脚；
    // 真正的 WE 脉冲只在 EXT_WRITE 拉低，满足模型对写建立时间的要求。
    assign ext_write_pulse_now = (ext_state == EXT_WRITE) || start_write_now;

    always @(*) begin
        // LAB2修改：暂停信号在“最后一个访存周期”就释放，而不是再多等一拍。
        // 这样异步 SRAM 的稳定数据可以在同一个时钟边沿被 Core 取走，不会凭空多出一个 bubble。
        if (ext_state == EXT_READ) begin
            ext_data_stall_o = ~ext_last_cycle;
        end
        else if ((ext_state == EXT_WRITE) ) begin
            // LAB2修改：只要 ExtRAM 正在执行一次真实写周期，就不允许新的 load 直接穿过。
            // 不允许打断！
            ext_data_stall_o =
            ext_data_r_req_i ||                  // 禁止读穿透
            (ext_data_w_req_i && wrbuf_valid); // buffer 满
        end
        else 
            ext_data_stall_o =
            (ext_data_r_req_i && ((~sram_single_cycle))) ||
            (ext_data_w_req_i && wrbuf_valid && (~start_write_now));
        end

    assign accept_store_to_buffer = ext_data_w_req_i  && (~wrbuf_valid || start_write_now);

    // LAB2修改：Ext 控制器内部有两层状态。
    // 1. 前台状态机负责真正与 SRAM 芯片交互的读/写时序；
    // 2. 单项写缓冲负责在“当前没有其它数据访问”时缓存 store，允许 CPU 继续前进。
    always @(posedge clk) begin
        if (rst) begin
            ext_state <= EXT_IDLE;
            ext_cnt <= 4'd0;
            ext_addr_latched <= 20'd0;
            ext_wdata_latched <= 32'd0;
            ext_be_latched <= 4'b1111;
            wrbuf_valid <= 1'b0;
            wrbuf_addr <= 20'd0;
            wrbuf_wdata <= 32'd0;
            wrbuf_be <= 4'b1111;
        end
        else begin
            case (ext_state)
                EXT_IDLE: begin
                    ext_cnt <= 4'd0;
                    if (start_read_now) begin
                        ext_state <= sram_single_cycle ? EXT_IDLE : EXT_READ;
                        ext_cnt <= sram_single_cycle ? 4'd0 : 4'd1;
                        ext_addr_latched <= ext_data_addr_i;
                        ext_wdata_latched <= 32'd0;
                        ext_be_latched <= 4'b0000;
                    end
                    else if (start_write_now) begin
                        ext_state <= sram_single_cycle ? EXT_WRITE_RECOVER : EXT_WRITE;
                        ext_cnt <= sram_single_cycle ? 4'd0 : 4'd1;
                        ext_addr_latched <= wrbuf_addr;
                        ext_wdata_latched <= wrbuf_wdata;
                        ext_be_latched <= wrbuf_be;
                        wrbuf_valid <= 1'b0;
                    end
                end

                EXT_READ: begin
                    if (ext_last_cycle) begin
                        ext_state <= EXT_IDLE;
                        ext_cnt <= 4'd0;
                    end
                    else begin
                        ext_cnt <= ext_cnt + 4'd1;
                    end
                end

                EXT_WRITE: begin
                    if (ext_last_cycle) begin
                        ext_state <= EXT_WRITE_RECOVER;
                        ext_cnt <= 4'd0;
                    end
                    else begin
                        ext_cnt <= ext_cnt + 4'd1;
                    end
                end

                EXT_WRITE_RECOVER: begin
                    ext_state <= EXT_IDLE;
                    ext_cnt <= 4'd0;
                end

                default: begin
                    ext_state <= EXT_IDLE;
                    ext_cnt <= 4'd0;
                end
            endcase

            if (accept_store_to_buffer) begin
                wrbuf_valid <= 1'b1;
                wrbuf_addr <= ext_data_addr_i;
                wrbuf_wdata <= ext_data_wdata_i;
                wrbuf_be <= ext_data_be_i;
            end
        end
    end

    assign ext_ram_addr_o =
        (ext_state == EXT_READ || ext_state == EXT_WRITE || ext_state == EXT_WRITE_RECOVER) ? ext_addr_latched :
        start_read_now ? ext_data_addr_i :
        wrbuf_addr;

    assign ext_ram_be_n_o =
        ext_read_active_now ? 4'b0000 :
        ext_write_active_now ? ((ext_state == EXT_IDLE) ? wrbuf_be : ext_be_latched) :
        4'b1111;

    assign ext_ram_ce_n_o = ~(ext_read_active_now | ext_write_active_now);
    assign ext_ram_oe_n_o = ~ext_read_active_now;
    assign ext_ram_we_n_o = ~(ext_write_pulse_now & clk);
    assign ext_ram_wdata_o = (ext_state == EXT_IDLE) ? wrbuf_wdata : ext_wdata_latched;
    assign ext_ram_wdata_oe_o = ext_write_active_now;

endmodule

`default_nettype wire
