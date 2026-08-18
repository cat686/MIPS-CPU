`timescale 1ns / 1ps
`default_nettype none

module ContestMemCtrl #(
    parameter integer ACCESS_CYCLES = 4
)(
    input  wire        clk,
    input  wire        rst,

    input  wire        inst_req_i,
    input  wire [31:0] inst_addr_i,
    output wire [31:0] inst_rdata_o,
    output reg         inst_stall_o,

    input  wire        data_r_req_i,
    input  wire        data_w_req_i,
    input  wire [31:0] data_addr_i,
    input  wire [31:0] data_wdata_i,
    input  wire [3:0]  data_be_i,
    output wire [31:0] data_rdata_o,
    output reg         data_stall_o,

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
    output wire        ext_ram_we_n
);

    localparam [1:0] MEM_IDLE  = 2'd0;
    localparam [1:0] MEM_READ  = 2'd1;
    localparam [1:0] MEM_WRITE = 2'd2;
    localparam [1:0] MEM_GAP   = 2'd3;

    function [31:0] fixed_map;
        input [31:0] addr;
        begin
            if ((addr[31:29] == 3'b100) || (addr[31:29] == 3'b101))
                fixed_map = {3'b000, addr[28:0]};
            else
                fixed_map = addr;
        end
    endfunction

    wire [31:0] inst_paddr = fixed_map(inst_addr_i);
    wire [31:0] data_paddr = fixed_map(data_addr_i);
    wire inst_hit_base = (inst_paddr < 32'h0040_0000);
    wire data_hit_base = (data_paddr < 32'h0040_0000);
    wire data_hit_ext  = (data_paddr >= 32'h0040_0000) &&
                         (data_paddr <  32'h0080_0000);
    wire data_req = data_r_req_i | data_w_req_i;

    reg [1:0]  base_state;
    reg        base_owner_data;
    reg [3:0]  base_count;
    reg [19:0] base_addr_latched;
    reg [31:0] base_wdata_latched;
    reg [3:0]  base_be_latched;
    reg [31:0] base_read_latched;

    reg [1:0]  ext_state;
    reg [3:0]  ext_count;
    reg [19:0] ext_addr_latched;
    reg [31:0] ext_wdata_latched;
    reg [3:0]  ext_be_latched;
    reg [31:0] ext_read_latched;

    wire [3:0] access_last =
        (ACCESS_CYCLES <= 1) ? 4'd0 : ACCESS_CYCLES - 1;
    wire base_done = (base_count >= access_last);
    wire ext_done  = (ext_count >= access_last);

    wire start_base_data = (base_state == MEM_IDLE) &&
                           data_req && data_hit_base;
    wire start_base_inst = (base_state == MEM_IDLE) &&
                           ~start_base_data && inst_req_i && inst_hit_base;
    wire start_ext_data  = (ext_state == MEM_IDLE) &&
                           data_req && data_hit_ext;

    wire base_read_active =
        (base_state == MEM_READ) ||
        (start_base_data && data_r_req_i) ||
        start_base_inst;
    wire base_write_active =
        (base_state == MEM_WRITE) ||
        (start_base_data && data_w_req_i);
    wire ext_read_active =
        (ext_state == MEM_READ) ||
        (start_ext_data && data_r_req_i);
    wire ext_write_active =
        (ext_state == MEM_WRITE) ||
        (start_ext_data && data_w_req_i);

    wire [19:0] base_addr_now =
        (base_state == MEM_IDLE)
            ? (start_base_data ? data_paddr[21:2] : inst_paddr[21:2])
            : base_addr_latched;
    wire [31:0] base_wdata_now =
        (base_state == MEM_IDLE) ? data_wdata_i : base_wdata_latched;
    wire [3:0] base_be_now =
        (base_state == MEM_IDLE) ? data_be_i : base_be_latched;

    wire [19:0] ext_addr_now =
        (ext_state == MEM_IDLE) ? data_paddr[21:2] : ext_addr_latched;
    wire [31:0] ext_wdata_now =
        (ext_state == MEM_IDLE) ? data_wdata_i : ext_wdata_latched;
    wire [3:0] ext_be_now =
        (ext_state == MEM_IDLE) ? data_be_i : ext_be_latched;

    assign base_ram_addr = base_addr_now;
    assign base_ram_be_n = base_write_active ? base_be_now : 4'b0000;
    assign base_ram_ce_n = ~(base_read_active | base_write_active);
    assign base_ram_oe_n = ~base_read_active;
    assign base_ram_we_n = ~base_write_active;
    assign base_ram_data = base_write_active ? base_wdata_now : 32'hzzzz_zzzz;

    assign ext_ram_addr = ext_addr_now;
    assign ext_ram_be_n = ext_write_active ? ext_be_now : 4'b0000;
    assign ext_ram_ce_n = ~(ext_read_active | ext_write_active);
    assign ext_ram_oe_n = ~ext_read_active;
    assign ext_ram_we_n = ~ext_write_active;
    assign ext_ram_data = ext_write_active ? ext_wdata_now : 32'hzzzz_zzzz;

    assign inst_rdata_o =
        ((base_state == MEM_READ) && ~base_owner_data && base_done)
            ? base_ram_data : base_read_latched;
    assign data_rdata_o =
        ((base_state == MEM_READ) && base_owner_data && base_done)
            ? base_ram_data :
        ((ext_state == MEM_READ) && ext_done)
            ? ext_ram_data :
        data_hit_base ? base_read_latched :
        data_hit_ext  ? ext_read_latched : 32'h0000_0000;

    always @(*) begin
        inst_stall_o = 1'b0;
        data_stall_o = 1'b0;

        if (inst_req_i && inst_hit_base) begin
            if ((base_state == MEM_IDLE) && ~start_base_data)
                inst_stall_o = 1'b1;
            else if ((base_state == MEM_READ) && ~base_owner_data)
                inst_stall_o = ~base_done;
            else
                inst_stall_o = 1'b1;
        end

        if (data_req && data_hit_base) begin
            if (base_state == MEM_IDLE)
                data_stall_o = 1'b1;
            else if (base_owner_data)
                data_stall_o = ~base_done;
            else
                data_stall_o = 1'b1;
        end
        else if (data_req && data_hit_ext) begin
            if (ext_state == MEM_IDLE)
                data_stall_o = 1'b1;
            else
                data_stall_o = ~ext_done;
        end
    end

    always @(posedge clk) begin
        if (rst) begin
            base_state         <= MEM_IDLE;
            base_owner_data    <= 1'b0;
            base_count         <= 4'd0;
            base_addr_latched  <= 20'd0;
            base_wdata_latched <= 32'd0;
            base_be_latched    <= 4'b0000;
            base_read_latched  <= 32'd0;
        end
        else begin
            case (base_state)
                MEM_IDLE: begin
                    base_count <= 4'd0;
                    if (start_base_data) begin
                        base_owner_data    <= 1'b1;
                        base_addr_latched  <= data_paddr[21:2];
                        base_wdata_latched <= data_wdata_i;
                        base_be_latched    <= data_be_i;
                        base_state <= data_w_req_i ? MEM_WRITE : MEM_READ;
                    end
                    else if (start_base_inst) begin
                        base_owner_data   <= 1'b0;
                        base_addr_latched <= inst_paddr[21:2];
                        base_be_latched   <= 4'b0000;
                        base_state        <= MEM_READ;
                    end
                end

                MEM_READ: begin
                    if (base_done) begin
                        base_read_latched <= base_ram_data;
                        base_state <= MEM_IDLE;
                        base_count <= 4'd0;
                    end
                    else begin
                        base_count <= base_count + 4'd1;
                    end
                end

                MEM_WRITE: begin
                    if (base_done) begin
                        // Leave CE/WE inactive for one full clock before a
                        // following fetch or data request.  This satisfies
                        // asynchronous SRAM write recovery and gives the
                        // official board model an unambiguous write end.
                        base_state <= MEM_GAP;
                        base_count <= 4'd0;
                    end
                    else begin
                        base_count <= base_count + 4'd1;
                    end
                end

                MEM_GAP: begin
                    base_state <= MEM_IDLE;
                    base_count <= 4'd0;
                end

                default: base_state <= MEM_IDLE;
            endcase
        end
    end

    always @(posedge clk) begin
        if (rst) begin
            ext_state         <= MEM_IDLE;
            ext_count         <= 4'd0;
            ext_addr_latched  <= 20'd0;
            ext_wdata_latched <= 32'd0;
            ext_be_latched    <= 4'b0000;
            ext_read_latched  <= 32'd0;
        end
        else begin
            case (ext_state)
                MEM_IDLE: begin
                    ext_count <= 4'd0;
                    if (start_ext_data) begin
                        ext_addr_latched  <= data_paddr[21:2];
                        ext_wdata_latched <= data_wdata_i;
                        ext_be_latched    <= data_be_i;
                        ext_state <= data_w_req_i ? MEM_WRITE : MEM_READ;
                    end
                end

                MEM_READ: begin
                    if (ext_done) begin
                        ext_read_latched <= ext_ram_data;
                        ext_state <= MEM_IDLE;
                        ext_count <= 4'd0;
                    end
                    else begin
                        ext_count <= ext_count + 4'd1;
                    end
                end

                MEM_WRITE: begin
                    if (ext_done) begin
                        ext_state <= MEM_GAP;
                        ext_count <= 4'd0;
                    end
                    else begin
                        ext_count <= ext_count + 4'd1;
                    end
                end

                MEM_GAP: begin
                    ext_state <= MEM_IDLE;
                    ext_count <= 4'd0;
                end

                default: ext_state <= MEM_IDLE;
            endcase
        end
    end

endmodule

`default_nettype wire
