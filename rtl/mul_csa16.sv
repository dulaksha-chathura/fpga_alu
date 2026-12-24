// Multiplier arch 2: 16 multiplier bits per cycle. AND-gate partial products,
// carry-save adder tree, one carry-propagate adder. No '*' operator.
// Latency = 1,1,2,4,8 iterations for 8..128 bits.
module csa144 (input wire [143:0] x, y, z, output wire [143:0] s, c);
    assign s = x ^ y ^ z;
    assign c = ((x & y) | (x & z) | (y & z)) << 1;
endmodule

module mul_csa16 (
    input  wire         clk, rst, start,
    input  wire [2:0]   wsel,
    input  wire [127:0] a, b,
    output wire [255:0] p,
    output reg          done
);
    wire [8:0]   n    = 9'd8 << wsel;
    wire [127:0] mask = (128'd1 << n) - 128'd1;
    wire [3:0]   m    = (wsel <= 3'd1) ? 4'd1 : (wsel == 3'd2) ? 4'd2 : (wsel == 3'd3) ? 4'd4 : 4'd8;

    reg [127:0] ar, mb, acc;
    reg [3:0]   cnt;
    reg         busy = 1'b0;

    wire [143:0] t0 [0:16];
    genvar i;
    generate for (i = 0; i < 16; i = i + 1) begin : g_pp
        assign t0[i] = {16'd0, ar & {128{mb[i]}}} << i;
    end endgenerate
    assign t0[16] = {16'd0, acc};

    wire [143:0] t1 [0:11], t2 [0:7], t3 [0:5], t4 [0:3], t5 [0:2], t6 [0:1];
    generate
        for (i = 0; i < 5; i = i + 1) begin : g1 csa144 u(t0[3*i], t0[3*i+1], t0[3*i+2], t1[2*i], t1[2*i+1]); end
        for (i = 0; i < 4; i = i + 1) begin : g2 csa144 u(t1[3*i], t1[3*i+1], t1[3*i+2], t2[2*i], t2[2*i+1]); end
        for (i = 0; i < 2; i = i + 1) begin : g3 csa144 u(t2[3*i], t2[3*i+1], t2[3*i+2], t3[2*i], t3[2*i+1]); end
        for (i = 0; i < 2; i = i + 1) begin : g4 csa144 u(t3[3*i], t3[3*i+1], t3[3*i+2], t4[2*i], t4[2*i+1]); end
    endgenerate
    assign t1[10] = t0[15];
    assign t1[11] = t0[16];
    assign t3[4]  = t2[6];
    assign t3[5]  = t2[7];
    csa144 u5 (t4[0], t4[1], t4[2], t5[0], t5[1]);
    assign t5[2] = t4[3];
    csa144 u6 (t5[0], t5[1], t5[2], t6[0], t6[1]);
    wire [143:0] sum = t6[0] + t6[1];

    always @(posedge clk) begin
        done <= 1'b0;
        if (rst) busy <= 1'b0;
        else if (start && !busy) begin
            ar <= a & mask; mb <= b & mask; acc <= 128'd0; cnt <= 4'd0; busy <= 1'b1;
        end else if (busy) begin
            acc <= sum[143:16];
            mb  <= {sum[15:0], mb[127:16]};
            cnt <= cnt + 4'd1;
            if (cnt == m - 4'd1) begin busy <= 1'b0; done <= 1'b1; end
        end
    end

    wire [255:0] raw = {acc, mb};
    assign p = (m == 4'd1) ? (raw >> 112) : (m == 4'd2) ? (raw >> 96) :
               (m == 4'd4) ? (raw >> 64) : raw;
endmodule
