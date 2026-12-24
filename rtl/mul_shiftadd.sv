// Multiplier arch 0: sequential shift-add. Latency = N cycles. Smallest area.
module mul_shiftadd (
    input  wire         clk, rst, start,
    input  wire [2:0]   wsel,          // 0..4 -> 8,16,32,64,128 bits
    input  wire [127:0] a, b,
    output wire [255:0] p,
    output reg          done
);
    wire [8:0]   n    = 9'd8 << wsel;
    wire [127:0] mask = (128'd1 << n) - 128'd1;

    reg [127:0] ar, mb, acc;
    reg [8:0]   cnt;
    reg         busy = 1'b0;
    wire [128:0] sum = {1'b0, acc} + (mb[0] ? {1'b0, ar} : 129'd0);

    always @(posedge clk) begin
        done <= 1'b0;
        if (rst) busy <= 1'b0;
        else if (start && !busy) begin
            ar <= a & mask; mb <= b & mask; acc <= 128'd0; cnt <= 9'd0; busy <= 1'b1;
        end else if (busy) begin
            acc <= sum[128:1];
            mb  <= {sum[0], mb[127:1]};
            cnt <= cnt + 9'd1;
            if (cnt == n - 9'd1) begin busy <= 1'b0; done <= 1'b1; end
        end
    end

    // register holds product * 2^(128-n); undo the alignment
    wire [255:0] raw = {acc, mb};
    assign p = (wsel == 3'd0) ? (raw >> 120) :
               (wsel == 3'd1) ? (raw >> 112) :
               (wsel == 3'd2) ? (raw >> 96)  :
               (wsel == 3'd3) ? (raw >> 64)  : raw;
endmodule
