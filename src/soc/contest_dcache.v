`timescale 1ns / 1ps
`default_nettype none

// 1 KiB, 8-way, 16-byte-line data cache for cached ExtRAM accesses.
//
// Loads and store misses use write-allocate line fills.  Stores are
// write-through: the cached word is updated after lookup/refill, while every
// store is placed in the single-entry write buffer and committed to SRAM.
// This keeps the cache coherent with the contest platform's out-of-band
// ExtRAM reader without putting the SRAM write latency on isolated stores.
module ContestDCache(
    input  wire        clk,
    input  wire        rst,

    input  wire        invalidate_i,
    input  wire [31:0] invalidate_addr_i,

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

    localparam integer DC_WAY_NUM  = 8;
    localparam integer DC_SET_BITS = 3;
    localparam integer DC_SET_NUM  = (1 << DC_SET_BITS);
    localparam integer DC_LINE_NUM = DC_WAY_NUM * DC_SET_NUM;
    localparam integer DC_WORD_NUM = DC_LINE_NUM * 4;
    localparam integer DC_TAG_BITS = 28 - DC_SET_BITS;

    localparam [2:0] DC_IDLE      = 3'd0;
    localparam [2:0] DC_LOOKUP    = 3'd1;
    localparam [2:0] DC_FILL_REQ  = 3'd2;
    localparam [2:0] DC_FILL_WAIT = 3'd3;

    reg [2:0]  dc_state;
    reg        req_is_read_latched;
    reg        req_is_write_latched;
    reg [31:0] req_addr_latched;
    reg [31:0] req_wdata_latched;
    reg [3:0]  req_be_latched;

    reg [2:0]  victim_way_latched;
    reg [1:0]  fill_word;
    reg [31:0] fill_buf0;
    reg [31:0] fill_buf1;
    reg [31:0] fill_buf2;

    reg        write_buffer_valid;
    reg [31:0] write_buffer_addr;
    reg [31:0] write_buffer_data;
    reg [3:0]  write_buffer_be;

    reg [DC_TAG_BITS-1:0] tag_mem [0:DC_LINE_NUM-1];
    reg                   valid_mem [0:DC_LINE_NUM-1];
    reg [31:0]            data_mem [0:DC_WORD_NUM-1];
    reg [2:0]             replace_way [0:DC_SET_NUM-1];

    integer line_idx;
    integer word_idx;
    integer way_idx;
    integer invalidate_way_idx;

    wire req_active_now = data_r_req_i | data_w_req_i;
    wire [DC_TAG_BITS-1:0] req_tag_latched =
        req_addr_latched[31:DC_SET_BITS+4];
    wire [DC_SET_BITS-1:0] req_set_latched =
        req_addr_latched[DC_SET_BITS+3:4];
    wire [1:0] req_word_latched = req_addr_latched[3:2];
    wire [DC_SET_BITS+1:0] req_line_idx_latched =
        {req_set_latched, req_word_latched};

    wire [DC_TAG_BITS-1:0] invalidate_tag =
        invalidate_addr_i[31:DC_SET_BITS+4];
    wire [DC_SET_BITS-1:0] invalidate_set =
        invalidate_addr_i[DC_SET_BITS+3:4];

    reg        req_hit;
    reg [2:0]  req_hit_way;
    reg [31:0] req_hit_data;
    reg [2:0]  req_replace_way;
    reg        found_invalid_way;

    wire [31:0] fill_line_base =
        {req_tag_latched, req_set_latched, 4'b0000};
    wire [31:0] fill_word_addr =
        fill_line_base + {28'd0, fill_word, 2'b00};

    wire fill_word_done_now =
        ((dc_state == DC_FILL_REQ) || (dc_state == DC_FILL_WAIT)) &&
        (~mem_stall_i);
    wire fill_last_word_done_now =
        fill_word_done_now && (fill_word == 2'd3);
    wire write_buffer_done_now =
        write_buffer_valid &&
        (dc_state != DC_FILL_REQ) &&
        (dc_state != DC_FILL_WAIT) &&
        (~mem_stall_i);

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

    wire [31:0] fill_line_word0 =
        (req_is_write_latched && (req_word_latched == 2'd0)) ?
            merge_store_word(fill_buf0, req_wdata_latched,
                             req_be_latched) :
            fill_buf0;
    wire [31:0] fill_line_word1 =
        (req_is_write_latched && (req_word_latched == 2'd1)) ?
            merge_store_word(fill_buf1, req_wdata_latched,
                             req_be_latched) :
            fill_buf1;
    wire [31:0] fill_line_word2 =
        (req_is_write_latched && (req_word_latched == 2'd2)) ?
            merge_store_word(fill_buf2, req_wdata_latched,
                             req_be_latched) :
            fill_buf2;
    wire [31:0] fill_line_word3 =
        (req_is_write_latched && (req_word_latched == 2'd3)) ?
            merge_store_word(mem_rdata_i, req_wdata_latched,
                             req_be_latched) :
            mem_rdata_i;

    always @(*) begin
        req_hit = 1'b0;
        req_hit_way = 3'd0;
        req_hit_data = 32'd0;
        req_replace_way = replace_way[req_set_latched];
        found_invalid_way = 1'b0;

        for (way_idx = 0; way_idx < DC_WAY_NUM; way_idx = way_idx + 1) begin
            if ((~req_hit) &&
                valid_mem[{way_idx[2:0], req_set_latched}] &&
                (tag_mem[{way_idx[2:0], req_set_latched}] ==
                 req_tag_latched)) begin
                req_hit = 1'b1;
                req_hit_way = way_idx[2:0];
                req_hit_data =
                    data_mem[{way_idx[2:0], req_line_idx_latched}];
            end

            if ((~found_invalid_way) &&
                (~valid_mem[{way_idx[2:0], req_set_latched}])) begin
                found_invalid_way = 1'b1;
                req_replace_way = way_idx[2:0];
            end
        end
    end

    wire [31:0] fill_resp_data =
        pick_line_word(fill_line_word0, fill_line_word1,
                       fill_line_word2, fill_line_word3,
                       req_word_latched);

    assign data_rdata_o =
        ((dc_state == DC_LOOKUP) && req_hit &&
         req_is_read_latched) ? req_hit_data :
        (((dc_state == DC_FILL_REQ) || (dc_state == DC_FILL_WAIT)) &&
         fill_last_word_done_now && req_is_read_latched) ?
            fill_resp_data : 32'd0;

    always @(*) begin
        mem_r_req_o = 1'b0;
        mem_w_req_o = 1'b0;
        mem_addr_o = 32'd0;
        mem_wdata_o = 32'd0;
        mem_be_o = 4'b0000;
        data_stall_o = 1'b0;

        case (dc_state)
            DC_IDLE: begin
                data_stall_o = req_active_now;
            end

            DC_LOOKUP: begin
                if (req_is_read_latched)
                    data_stall_o = ~req_hit;
                else if (req_is_write_latched)
                    data_stall_o = write_buffer_valid | ~req_hit;
            end

            DC_FILL_REQ,
            DC_FILL_WAIT: begin
                mem_r_req_o = 1'b1;
                mem_addr_o = fill_word_addr;
                data_stall_o = ~fill_last_word_done_now;
            end

            default: begin
                data_stall_o = 1'b0;
            end
        endcase

        // A line fill owns the backend.  At all other times the buffered
        // store drains in the background, including during load hits.
        if (write_buffer_valid &&
            (dc_state != DC_FILL_REQ) &&
            (dc_state != DC_FILL_WAIT)) begin
            mem_w_req_o = 1'b1;
            mem_addr_o = write_buffer_addr;
            mem_wdata_o = write_buffer_data;
            mem_be_o = write_buffer_be;
        end
    end

    always @(posedge clk) begin
        if (rst) begin
            dc_state <= DC_IDLE;
            req_is_read_latched <= 1'b0;
            req_is_write_latched <= 1'b0;
            req_addr_latched <= 32'd0;
            req_wdata_latched <= 32'd0;
            req_be_latched <= 4'b1111;
            victim_way_latched <= 3'd0;
            fill_word <= 2'd0;
            fill_buf0 <= 32'd0;
            fill_buf1 <= 32'd0;
            fill_buf2 <= 32'd0;
            write_buffer_valid <= 1'b0;
            write_buffer_addr <= 32'd0;
            write_buffer_data <= 32'd0;
            write_buffer_be <= 4'b1111;

            for (line_idx = 0; line_idx < DC_LINE_NUM;
                 line_idx = line_idx + 1) begin
                valid_mem[line_idx] <= 1'b0;
                tag_mem[line_idx] <= {DC_TAG_BITS{1'b0}};
            end
            for (line_idx = 0; line_idx < DC_SET_NUM;
                 line_idx = line_idx + 1) begin
                replace_way[line_idx] <= 3'd0;
            end
            for (word_idx = 0; word_idx < DC_WORD_NUM;
                 word_idx = word_idx + 1) begin
                // The CI Verilator rejects delayed assignments to large
                // unpacked arrays inside reset loops.
                data_mem[word_idx] = 32'd0;
            end
        end
        else begin
            if (write_buffer_done_now)
                write_buffer_valid <= 1'b0;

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
                    if (req_is_read_latched) begin
                        if (req_hit) begin
                            dc_state <= DC_IDLE;
                        end
                        else if (~write_buffer_valid) begin
                            victim_way_latched <= req_replace_way;
                            fill_word <= 2'd0;
                            fill_buf0 <= 32'd0;
                            fill_buf1 <= 32'd0;
                            fill_buf2 <= 32'd0;
                            dc_state <= DC_FILL_REQ;
                        end
                    end
                    else if (req_is_write_latched) begin
                        if (req_hit) begin
                            if (~write_buffer_valid) begin
                                data_mem[
                                    {req_hit_way, req_line_idx_latched}
                                ] <= merge_store_word(
                                    req_hit_data,
                                    req_wdata_latched,
                                    req_be_latched
                                );
                                write_buffer_addr <= req_addr_latched;
                                write_buffer_data <= req_wdata_latched;
                                write_buffer_be <= req_be_latched;
                                write_buffer_valid <= 1'b1;
                                dc_state <= DC_IDLE;
                            end
                        end
                        else if (~write_buffer_valid) begin
                            victim_way_latched <= req_replace_way;
                            fill_word <= 2'd0;
                            fill_buf0 <= 32'd0;
                            fill_buf1 <= 32'd0;
                            fill_buf2 <= 32'd0;
                            dc_state <= DC_FILL_REQ;
                        end
                    end
                    else begin
                        dc_state <= DC_IDLE;
                    end
                end

                DC_FILL_REQ: begin
                    if (fill_word_done_now) begin
                        case (fill_word)
                            2'd0: fill_buf0 <= mem_rdata_i;
                            2'd1: fill_buf1 <= mem_rdata_i;
                            2'd2: fill_buf2 <= mem_rdata_i;
                            default: begin end
                        endcase

                        if (fill_word == 2'd3) begin
                            data_mem[
                                {victim_way_latched,
                                 req_set_latched, 2'd0}
                            ] <= fill_line_word0;
                            data_mem[
                                {victim_way_latched,
                                 req_set_latched, 2'd1}
                            ] <= fill_line_word1;
                            data_mem[
                                {victim_way_latched,
                                 req_set_latched, 2'd2}
                            ] <= fill_line_word2;
                            data_mem[
                                {victim_way_latched,
                                 req_set_latched, 2'd3}
                            ] <= fill_line_word3;
                            tag_mem[
                                {victim_way_latched, req_set_latched}
                            ] <= req_tag_latched;
                            valid_mem[
                                {victim_way_latched, req_set_latched}
                            ] <= 1'b1;
                            replace_way[req_set_latched] <=
                                (victim_way_latched ==
                                 (DC_WAY_NUM - 1)) ?
                                    3'd0 :
                                    (victim_way_latched + 3'd1);
                            if (req_is_write_latched) begin
                                write_buffer_addr <= req_addr_latched;
                                write_buffer_data <= req_wdata_latched;
                                write_buffer_be <= req_be_latched;
                                write_buffer_valid <= 1'b1;
                            end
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
                            default: begin end
                        endcase

                        if (fill_word == 2'd3) begin
                            data_mem[
                                {victim_way_latched,
                                 req_set_latched, 2'd0}
                            ] <= fill_line_word0;
                            data_mem[
                                {victim_way_latched,
                                 req_set_latched, 2'd1}
                            ] <= fill_line_word1;
                            data_mem[
                                {victim_way_latched,
                                 req_set_latched, 2'd2}
                            ] <= fill_line_word2;
                            data_mem[
                                {victim_way_latched,
                                 req_set_latched, 2'd3}
                            ] <= fill_line_word3;
                            tag_mem[
                                {victim_way_latched, req_set_latched}
                            ] <= req_tag_latched;
                            valid_mem[
                                {victim_way_latched, req_set_latched}
                            ] <= 1'b1;
                            replace_way[req_set_latched] <=
                                (victim_way_latched ==
                                 (DC_WAY_NUM - 1)) ?
                                    3'd0 :
                                    (victim_way_latched + 3'd1);
                            if (req_is_write_latched) begin
                                write_buffer_addr <= req_addr_latched;
                                write_buffer_data <= req_wdata_latched;
                                write_buffer_be <= req_be_latched;
                                write_buffer_valid <= 1'b1;
                            end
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

            // Uncached writes use a physical address, as does this cache.
            // Invalidate the matching line after the SRAM write completes.
            if (invalidate_i) begin
                for (invalidate_way_idx = 0;
                     invalidate_way_idx < DC_WAY_NUM;
                     invalidate_way_idx = invalidate_way_idx + 1) begin
                    if (valid_mem[
                            {invalidate_way_idx[2:0], invalidate_set}
                        ] &&
                        (tag_mem[
                            {invalidate_way_idx[2:0], invalidate_set}
                         ] == invalidate_tag)) begin
                        valid_mem[
                            {invalidate_way_idx[2:0], invalidate_set}
                        ] <= 1'b0;
                    end
                end
            end
        end
    end

endmodule

`default_nettype wire
