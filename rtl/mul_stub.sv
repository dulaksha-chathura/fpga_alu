module mul_unit (
    input  wire         clk, rst, start,
    input  wire [2:0]   wsel,
    input  wire [127:0] a, b,
    output wire [255:0] p,
    output wire         done
);
    assign p = 256'd0;
    assign done = 1'b0;
endmodule
