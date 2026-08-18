`timescale 1ns / 1ps
`default_nettype none

// Blocking 1 KiB instruction cache: 4 ways, 16 sets, 16-byte lines.
// A request is accepted only in IDLE.  A miss owns the SRAM backend until
// all four words have returned, so a changing frontend PC cannot corrupt a
// partially refilled line.
module ContestICache(
    input  wire        clk,
    input  wire        rst,
    input  wire        invalidate_i,
    input  wire        req_valid_i,
    input  wire [31:0] req_addr_i,
    output wire [31:0] rdata0_o,
    output wire [31:0] rdata1_o,
    output wire        rdata1_valid_o,
    output reg         stall_o,
    output reg         ready_o,
    output reg         mem_req_o,
    output reg  [31:0] mem_addr_o,
    input  wire [31:0] mem_rdata_i,
    input  wire        mem_stall_i
);
    localparam [2:0] IDLE = 3'd0;
    localparam [2:0] FILL = 3'd1;
    localparam [2:0] RESP = 3'd2;
    localparam [2:0] PENDING_LOOKUP = 3'd3;

    reg [2:0] state;
    reg [23:0] tag_mem [0:63];
    reg        valid_mem [0:63];
    reg [31:0] data_mem [0:255];
    reg [1:0]  replace_way [0:15];

    reg         pending_valid;
    reg [31:0]  pending_addr;
    wire [31:0] lookup_addr =
        (state == PENDING_LOOKUP) ? pending_addr : req_addr_i;
    wire [23:0] lookup_tag = lookup_addr[31:8];
    wire [3:0]  lookup_set = lookup_addr[7:4];
    wire [1:0]  lookup_word = lookup_addr[3:2];
    reg         lookup_hit;
    reg [1:0]   lookup_way;
    reg [1:0]   alloc_way;
    reg         found_invalid;
    integer way;

    always @(*) begin
        lookup_hit = 1'b0;
        lookup_way = 2'd0;
        alloc_way = replace_way[lookup_set];
        found_invalid = 1'b0;
        for (way = 0; way < 4; way = way + 1) begin
            if (!lookup_hit &&
                valid_mem[{way[1:0], lookup_set}] &&
                (tag_mem[{way[1:0], lookup_set}] == lookup_tag)) begin
                lookup_hit = 1'b1;
                lookup_way = way[1:0];
            end
            if (!found_invalid && !valid_mem[{way[1:0], lookup_set}]) begin
                found_invalid = 1'b1;
                alloc_way = way[1:0];
            end
        end
    end

    reg [31:0] response0;
    reg [31:0] response1;
    reg        response1_valid;
    assign rdata0_o = response0;
    assign rdata1_o = response1;
    assign rdata1_valid_o = response1_valid;

    reg [31:0] miss_line_base;
    reg [23:0] miss_tag;
    reg [3:0]  miss_set;
    reg [1:0]  miss_word;
    reg [1:0]  miss_way;
    reg [1:0]  fill_word;
    reg [31:0] fill0;
    reg [31:0] fill1;
    reg [31:0] fill2;

    wire [31:0] commit0 = fill0;
    wire [31:0] commit1 = fill1;
    wire [31:0] commit2 = fill2;
    wire [31:0] commit3 = mem_rdata_i;

    always @(*) begin
        stall_o = 1'b0;
        ready_o = 1'b0;
        mem_req_o = 1'b0;
        mem_addr_o = miss_line_base + {28'd0, fill_word, 2'b00};
        case (state)
            IDLE: begin
                stall_o = req_valid_i;
            end
            FILL: begin
                stall_o = 1'b1;
                mem_req_o = 1'b1;
            end
            RESP: begin
                ready_o = 1'b1;
            end
            PENDING_LOOKUP: begin
                stall_o = 1'b1;
            end
            default: stall_o = 1'b1;
        endcase
    end

    integer idx;
    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            response0 <= 32'd0;
            response1 <= 32'd0;
            response1_valid <= 1'b0;
            pending_valid <= 1'b0;
            pending_addr <= 32'd0;
            miss_line_base <= 32'd0;
            miss_tag <= 24'd0;
            miss_set <= 4'd0;
            miss_word <= 2'd0;
            miss_way <= 2'd0;
            fill_word <= 2'd0;
            fill0 <= 32'd0;
            fill1 <= 32'd0;
            fill2 <= 32'd0;
            for (idx = 0; idx < 64; idx = idx + 1) begin
                tag_mem[idx] <= 24'd0;
                valid_mem[idx] <= 1'b0;
            end
            for (idx = 0; idx < 16; idx = idx + 1)
                replace_way[idx] <= 2'd0;
            for (idx = 0; idx < 256; idx = idx + 1) begin
                // The CI Verilator rejects delayed assignments to large
                // unpacked arrays inside reset loops.
                data_mem[idx] = 32'd0;
            end
        end
        else if (invalidate_i) begin
            // A completed BaseRAM store may have modified executable code.
            // Invalidate tags and restart the current PC fetch instead of
            // resetting the frontend and accidentally returning a zero word.
            for (idx = 0; idx < 64; idx = idx + 1)
                valid_mem[idx] <= 1'b0;
            miss_line_base <= {req_addr_i[31:4], 4'b0000};
            miss_tag <= req_addr_i[31:8];
            miss_set <= req_addr_i[7:4];
            miss_word <= req_addr_i[3:2];
            miss_way <= 2'd0;
            fill_word <= 2'd0;
            fill0 <= 32'd0;
            fill1 <= 32'd0;
            fill2 <= 32'd0;
            pending_valid <= 1'b0;
            state <= FILL;
        end
        else begin
            case (state)
                IDLE: begin
                    if (req_valid_i) begin
                        if (lookup_hit) begin
                            response0 <= data_mem[{lookup_way, lookup_set,
                                                   lookup_word}];
                            response1_valid <= (lookup_word != 2'd3);
                            case (lookup_word)
                                2'd0: response1 <=
                                    data_mem[{lookup_way, lookup_set, 2'd1}];
                                2'd1: response1 <=
                                    data_mem[{lookup_way, lookup_set, 2'd2}];
                                2'd2: response1 <=
                                    data_mem[{lookup_way, lookup_set, 2'd3}];
                                default: response1 <= 32'd0;
                            endcase
                            state <= RESP;
                        end
                        else begin
                            miss_line_base <= {req_addr_i[31:4], 4'b0000};
                            miss_tag <= lookup_tag;
                            miss_set <= lookup_set;
                            miss_word <= lookup_word;
                            miss_way <= alloc_way;
                            fill_word <= 2'd0;
                            fill0 <= 32'd0;
                            fill1 <= 32'd0;
                            fill2 <= 32'd0;
                            state <= FILL;
                        end
                    end
                end

                FILL: begin
                    if (req_valid_i) begin
                        pending_valid <= 1'b1;
                        pending_addr <= req_addr_i;
                    end
                    if (!mem_stall_i) begin
                        case (fill_word)
                            2'd0: fill0 <= mem_rdata_i;
                            2'd1: fill1 <= mem_rdata_i;
                            2'd2: fill2 <= mem_rdata_i;
                            default: begin
                                data_mem[{miss_way, miss_set, 2'd0}] <= commit0;
                                data_mem[{miss_way, miss_set, 2'd1}] <= commit1;
                                data_mem[{miss_way, miss_set, 2'd2}] <= commit2;
                                data_mem[{miss_way, miss_set, 2'd3}] <= commit3;
                                tag_mem[{miss_way, miss_set}] <= miss_tag;
                                valid_mem[{miss_way, miss_set}] <= 1'b1;
                                replace_way[miss_set] <= miss_way + 2'd1;
                                if (pending_valid || req_valid_i) begin
                                    pending_valid <= 1'b1;
                                    if (req_valid_i)
                                        pending_addr <= req_addr_i;
                                    state <= PENDING_LOOKUP;
                                end
                                else begin
                                    case (miss_word)
                                        2'd0: response0 <= commit0;
                                        2'd1: response0 <= commit1;
                                        2'd2: response0 <= commit2;
                                        default: response0 <= commit3;
                                    endcase
                                    response1_valid <= (miss_word != 2'd3);
                                    case (miss_word)
                                        2'd0: response1 <= commit1;
                                        2'd1: response1 <= commit2;
                                        2'd2: response1 <= commit3;
                                        default: response1 <= 32'd0;
                                    endcase
                                    state <= RESP;
                                end
                            end
                        endcase
                        if (fill_word != 2'd3)
                            fill_word <= fill_word + 2'd1;
                    end
                end

                PENDING_LOOKUP: begin
                    if (lookup_hit) begin
                        response0 <= data_mem[{lookup_way, lookup_set,
                                               lookup_word}];
                        response1_valid <= (lookup_word != 2'd3);
                        case (lookup_word)
                            2'd0: response1 <=
                                data_mem[{lookup_way, lookup_set, 2'd1}];
                            2'd1: response1 <=
                                data_mem[{lookup_way, lookup_set, 2'd2}];
                            2'd2: response1 <=
                                data_mem[{lookup_way, lookup_set, 2'd3}];
                            default: response1 <= 32'd0;
                        endcase
                        pending_valid <= 1'b0;
                        state <= RESP;
                    end
                    else begin
                        miss_line_base <= {pending_addr[31:4], 4'b0000};
                        miss_tag <= lookup_tag;
                        miss_set <= lookup_set;
                        miss_word <= lookup_word;
                        miss_way <= alloc_way;
                        fill_word <= 2'd0;
                        fill0 <= 32'd0;
                        fill1 <= 32'd0;
                        fill2 <= 32'd0;
                        pending_valid <= 1'b0;
                        state <= FILL;
                    end
                end

                RESP: state <= IDLE;
                default: state <= IDLE;
            endcase
        end
    end
endmodule

`default_nettype wire
