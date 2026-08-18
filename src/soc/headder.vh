`ifndef NSCSCC_HEADDER_VH
`define NSCSCC_HEADDER_VH

`define ADD    4'd0
`define SUB    4'd1
`define SLT    4'd2
`define SLTU   4'd3
`define AND    4'd4
`define OR     4'd5
`define XOR    4'd6
`define LUI    4'd7
`define SLL    4'd8
`define SRL    4'd9
`define SRA    4'd10
`define RS2    4'd11
`define MUL    4'd12

`define A_RS 2'd0
`define A_PC 2'd1
`define A_SA 2'd2

`define B_RT 2'd0
`define B_SI 2'd1
`define B_8 2'd2


`define BEQ  4'd0
`define BNE  4'd1
`define BGEZ  4'd2
`define BGTZ  4'd3
`define BLEZ 4'd4
`define BLTZ 4'd5
`define J    4'd6
`define JAL   4'd7
`define JR 4'd8
`define JALR  4'd9
`define NOP 4'd10


`define IC_NUM 16
`define IC_LEN 4

`define BP_NUM 16
`define BP_LEN 4

`define SRAM_TIME 2'b11

`endif
