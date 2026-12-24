module div_unit (
    input  wire         clk, rst, start,
    input  wire [2:0]   wsel,
    input  wire [127:0] a, b,
    output wire [127:0] q, r,
    output wire         done, div0
);
    assign q = 128'd0;
    assign r = 128'd0;
    assign done = 1'b0;
    assign div0 = 1'b0;
endmodule
