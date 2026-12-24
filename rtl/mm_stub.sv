module mm_unit (
    input  wire        clk, rst, start,
    input  wire [2:0]  n,
    input  wire        wr_a, wr_b,
    input  wire [2:0]  wr_word,
    input  wire [63:0] wr_data,
    input  wire [4:0]  rd_word,
    output wire [63:0] rd_data,
    output wire        done
);
    assign rd_data = 64'd0;
    assign done = 1'b0;
endmodule
