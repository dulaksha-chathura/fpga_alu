// Divider arch 2: radix-4 (two restoring steps chained per cycle). Latency = N/2 cycles.
module div_radix4 (
    input  wire         clk, rst, start,
    input  wire [2:0]   wsel,
    input  wire [127:0] a, b,
    output wire [127:0] q, r,
    output reg          done,
    output reg          div0
);
    wire [8:0]   n    = 9'd8 << wsel;
    wire [127:0] mask = (128'd1 << n) - 128'd1;
    wire [127:0] am   = a & mask;
    wire [127:0] bm   = b & mask;
    wire [127:0] aal  = (wsel == 3'd0) ? (am << 120) : (wsel == 3'd1) ? (am << 112) :
                        (wsel == 3'd2) ? (am << 96)  : (wsel == 3'd3) ? (am << 64) : am;

    reg [127:0] rem, quo, dv;
    reg [8:0]   cnt;
    reg         busy = 1'b0;

    wire [128:0] sh1 = {rem, quo[127]};
    wire [129:0] d1  = {1'b0, sh1} - {2'b00, dv};
    wire         q1  = ~d1[129];
    wire [127:0] r1  = q1 ? d1[127:0] : sh1[127:0];
    wire [128:0] sh2 = {r1, quo[126]};
    wire [129:0] d2  = {1'b0, sh2} - {2'b00, dv};
    wire         q2  = ~d2[129];
    wire [127:0] r2  = q2 ? d2[127:0] : sh2[127:0];

    always @(posedge clk) begin
        done <= 1'b0;
        if (rst) busy <= 1'b0;
        else if (start && !busy) begin
            rem <= 128'd0; quo <= aal; dv <= bm; cnt <= 9'd0; busy <= 1'b1; div0 <= (bm == 128'd0);
        end else if (busy) begin
            rem <= r2;
            quo <= {quo[125:0], q1, q2};
            cnt <= cnt + 9'd1;
            if (cnt == (n >> 1) - 9'd1) begin busy <= 1'b0; done <= 1'b1; end
        end
    end
    assign q = quo;
    assign r = rem;
endmodule
