// 8x8 unsigned multiplier built from AND gates and an adder tree (no '*').
module umul8 (input wire [7:0] a, b, output wire [15:0] p);
    wire [15:0] pp [0:7];
    genvar i;
    generate for (i = 0; i < 8; i = i + 1) begin : g
        assign pp[i] = {8'd0, a & {8{b[i]}}} << i;
    end endgenerate
    assign p = ((pp[0] + pp[1]) + (pp[2] + pp[3])) + ((pp[4] + pp[5]) + (pp[6] + pp[7]));
endmodule
