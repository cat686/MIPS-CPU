`timescale 1ns / 1ps
`default_nettype none

module thinpad_top(
    input  wire        clk_50M,
    input  wire        clk_11M0592,
    input  wire        clock_btn,
    input  wire        reset_btn,
    input  wire [3:0]  touch_btn,
    input  wire [31:0] dip_sw,
    output wire [15:0] leds,
    output wire [7:0]  dpy0,
    output wire [7:0]  dpy1,

    inout  wire [31:0] base_ram_data,
    output wire [19:0] base_ram_addr,
    output wire [3:0]  base_ram_be_n,
    output wire        base_ram_ce_n,
    output wire        base_ram_oe_n,
    output wire        base_ram_we_n,

    inout  wire [31:0] ext_ram_data,
    output wire [19:0] ext_ram_addr,
    output wire [3:0]  ext_ram_be_n,
    output wire        ext_ram_ce_n,
    output wire        ext_ram_oe_n,
    output wire        ext_ram_we_n,

    output wire        txd,
    input  wire        rxd,

    output wire [22:0] flash_a,
    inout  wire [15:0] flash_d,
    output wire        flash_rp_n,
    output wire        flash_vpen,
    output wire        flash_ce_n,
    output wire        flash_oe_n,
    output wire        flash_we_n,
    output wire        flash_byte_n,

    output wire [2:0]  video_red,
    output wire [2:0]  video_green,
    output wire [1:0]  video_blue,
    output wire        video_hsync,
    output wire        video_vsync,
    output wire        video_clk,
    output wire        video_de
);

    wire clk = clk_50M;
    wire rst = reset_btn;

    // Unused board peripherals are driven to safe, inactive values.
    assign leds         = 16'h0000;
    assign dpy0         = 8'h00;
    assign dpy1         = 8'h00;
    assign flash_a      = 23'h000000;
    assign flash_d      = 16'hzzzz;
    assign flash_rp_n   = 1'b1;
    assign flash_vpen   = 1'b1;
    assign flash_ce_n   = 1'b1;
    assign flash_oe_n   = 1'b1;
    assign flash_we_n   = 1'b1;
    assign flash_byte_n = 1'b1;
    assign video_red    = 3'b000;
    assign video_green  = 3'b000;
    assign video_blue   = 2'b00;
    assign video_hsync  = 1'b0;
    assign video_vsync  = 1'b0;
    assign video_clk    = 1'b0;
    assign video_de     = 1'b0;

    // Keep otherwise unused inputs visible to synthesis without affecting logic.
    wire unused_inputs = clk_11M0592 ^ clock_btn ^ (^touch_btn) ^ (^dip_sw);

    wire [31:0] inst_addr;
    wire [31:0] inst_rdata;
    wire [31:0] inst_rdata1;
    wire        inst_rdata1_valid;
    wire        inst_stall;
    wire        inst_req_valid;
    wire        inst_req_ready;

    wire        dmem_w;
    wire        dmem_r;
    wire [3:0]  dmem_be;
    wire [31:0] dmem_addr;
    wire [31:0] dmem_wdata;
    wire [31:0] dmem_rdata;
    wire        dmem_stall;
    wire [31:0] pc;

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
        .be(dmem_be),
        .dmem_addr(dmem_addr),
        .dmem_wdata(dmem_wdata),
        .dmem_rdata(dmem_rdata),
        .dmem_stall(dmem_stall)
    );

    function [31:0] fixed_map;
        input [31:0] addr;
        begin
            if ((addr[31:29] == 3'b100) || (addr[31:29] == 3'b101))
                fixed_map = {3'b000, addr[28:0]};
            else
                fixed_map = addr;
        end
    endfunction

    wire [31:0] dmem_paddr = fixed_map(dmem_addr);
    wire dmem_hit_base = (dmem_paddr < 32'h0040_0000);
    wire dmem_hit_ext  = (dmem_paddr >= 32'h0040_0000) &&
                         (dmem_paddr <  32'h0080_0000);
    wire dmem_hit_uart_data = (dmem_paddr == 32'h1fd0_03f8);
    wire dmem_hit_uart_stat = (dmem_paddr == 32'h1fd0_03fc);
    wire dmem_hit_uart = dmem_hit_uart_data | dmem_hit_uart_stat;

    // Cache only the conventional kseg0 ExtRAM alias.  Kseg1, BaseRAM and
    // MMIO keep their uncached behavior.
    wire dmem_cacheable_ext =
        dmem_hit_ext && (dmem_addr[31:29] == 3'b100);
    wire dcache_front_r = dmem_r & dmem_cacheable_ext;
    wire dcache_front_w = dmem_w & dmem_cacheable_ext;

    wire        dcache_mem_r;
    wire        dcache_mem_w;
    wire [31:0] dcache_mem_addr;
    wire [31:0] dcache_mem_wdata;
    wire [3:0]  dcache_mem_be;
    wire [31:0] dcache_front_rdata;
    wire        dcache_front_stall;
    wire [31:0] memory_data_rdata;
    wire        memory_data_stall;

    wire dcache_invalidate;

    ContestDCache dcache(
        .clk(clk),
        .rst(rst),
        .invalidate_i(dcache_invalidate),
        .invalidate_addr_i(dmem_paddr),
        .data_r_req_i(dcache_front_r),
        .data_w_req_i(dcache_front_w),
        .data_addr_i(dmem_paddr),
        .data_wdata_i(dmem_wdata),
        .data_be_i(dmem_be),
        .data_rdata_o(dcache_front_rdata),
        .data_stall_o(dcache_front_stall),
        .mem_r_req_o(dcache_mem_r),
        .mem_w_req_o(dcache_mem_w),
        .mem_addr_o(dcache_mem_addr),
        .mem_wdata_o(dcache_mem_wdata),
        .mem_be_o(dcache_mem_be),
        .mem_rdata_i(memory_data_rdata),
        .mem_stall_i(memory_data_stall)
    );

    wire direct_mem_r = dmem_r & ~dmem_cacheable_ext & ~dmem_hit_uart;
    wire direct_mem_w = dmem_w & ~dmem_cacheable_ext & ~dmem_hit_uart;
    wire dcache_bus_req = dcache_mem_r | dcache_mem_w;

    // A buffered store keeps ownership until acknowledged.  Direct CPU
    // accesses wait, preventing a later request from being mistaken for the
    // completion of the buffered SRAM transaction.
    wire memory_r_req = dcache_bus_req ? dcache_mem_r : direct_mem_r;
    wire memory_w_req = dcache_bus_req ? dcache_mem_w : direct_mem_w;
    wire [31:0] memory_addr =
        dcache_bus_req ? dcache_mem_addr : dmem_addr;
    wire [31:0] memory_wdata =
        dcache_bus_req ? dcache_mem_wdata : dmem_wdata;
    wire [3:0] memory_be =
        dcache_bus_req ? dcache_mem_be : dmem_be;

    wire direct_memory_stall =
        dcache_bus_req ? 1'b1 : memory_data_stall;

    assign dcache_invalidate =
        direct_mem_w & dmem_hit_ext &
        ~dcache_bus_req & ~memory_data_stall;

    // Invalidate only after the BaseRAM write completes.  Resetting the cache
    // for the whole store would destroy an in-flight fetch response.
    wire icache_invalidate =
        direct_mem_w & dmem_hit_base &
        ~dcache_bus_req & ~memory_data_stall;

    wire        inst_mem_req;
    wire [31:0] inst_mem_addr;
    wire [31:0] inst_mem_rdata;
    wire        inst_mem_stall;

    ContestICache icache(
        .clk(clk),
        .rst(rst),
        .invalidate_i(icache_invalidate),
        .req_valid_i(inst_req_valid),
        .req_addr_i(inst_addr),
        .rdata0_o(inst_rdata),
        .rdata1_o(inst_rdata1),
        .rdata1_valid_o(inst_rdata1_valid),
        .stall_o(inst_stall),
        .ready_o(inst_req_ready),
        .mem_req_o(inst_mem_req),
        .mem_addr_o(inst_mem_addr),
        .mem_rdata_i(inst_mem_rdata),
        .mem_stall_i(inst_mem_stall)
    );

    ContestMemCtrl mem_ctrl(
        .clk(clk),
        .rst(rst),
        .inst_req_i(inst_mem_req),
        .inst_addr_i(inst_mem_addr),
        .inst_rdata_o(inst_mem_rdata),
        .inst_stall_o(inst_mem_stall),
        .data_r_req_i(memory_r_req),
        .data_w_req_i(memory_w_req),
        .data_addr_i(memory_addr),
        .data_wdata_i(memory_wdata),
        .data_be_i(memory_be),
        .data_rdata_o(memory_data_rdata),
        .data_stall_o(memory_data_stall),
        .base_ram_data(base_ram_data),
        .base_ram_addr(base_ram_addr),
        .base_ram_be_n(base_ram_be_n),
        .base_ram_ce_n(base_ram_ce_n),
        .base_ram_oe_n(base_ram_oe_n),
        .base_ram_we_n(base_ram_we_n),
        .ext_ram_data(ext_ram_data),
        .ext_ram_addr(ext_ram_addr),
        .ext_ram_be_n(ext_ram_be_n),
        .ext_ram_ce_n(ext_ram_ce_n),
        .ext_ram_oe_n(ext_ram_oe_n),
        .ext_ram_we_n(ext_ram_we_n)
    );

    wire [31:0] uart_rdata;
    wire uart_stall;

    UartMmio #(
        .CLK_FREQUENCY(50_000_000),
        .BAUD_RATE(9_600)
    ) uart(
        .clk(clk),
        .rst(rst),
        .rxd(rxd),
        .txd(txd),
        .read_req_i(dmem_r & dmem_hit_uart),
        .write_req_i(dmem_w & dmem_hit_uart),
        .status_sel_i(dmem_hit_uart_stat),
        .wdata_i(dmem_wdata[7:0]),
        .rdata_o(uart_rdata),
        .stall_o(uart_stall)
    );

    assign dmem_rdata = dmem_hit_uart ? uart_rdata :
                        dmem_cacheable_ext ? dcache_front_rdata :
                        memory_data_rdata;
    assign dmem_stall = dmem_hit_uart ? uart_stall :
                        dmem_cacheable_ext ? dcache_front_stall :
                        direct_memory_stall;

    // Prevent optimization warnings from turning the debug PC and unused
    // board inputs into implicit nets.
    wire unused_debug = unused_inputs ^ (^pc);

endmodule

`default_nettype wire
