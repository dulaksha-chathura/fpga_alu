// Configurable matrix multiplier, 3x3 / 5x5 / 7x7, 8-bit unsigned elements, 32-bit results.
// Matrices are stored in a fixed 7x7 layout (index = row*7 + col). Smaller matrices are
// zero-padded in the top-left corner by the host.
//   arch 0 : row-parallel  - 49 multipliers, one full C row per cycle   -> about N+2 cycles
//   arch 1 : single MAC    - 1 multiplier, one product per cycle        -> about N^3 cycles
//   arch 2 : vector        - 7 multipliers, one C element per cycle     -> about N^2 cycles
module matmul7 (
    input  wire        clk, rst, start,
    input  wire [1:0]  arch,   // 0 = row-parallel, 1 = serial MAC, 2 = vector
    input  wire [2:0]  n,                    // 3, 5 or 7
    input  wire        wr_a, wr_b,
    input  wire [2:0]  wr_word,              // 0..6, 8 elements per 64-bit word
    input  wire [63:0] wr_data,
    input  wire [4:0]  rd_word,              // 0..24, 2 results per 64-bit word
    output reg  [63:0] rd_data,
    output reg         done
);
    (* ramstyle = "logic" *) reg [7:0]  am [0:48];
    (* ramstyle = "logic" *) reg [7:0]  bm [0:48];
    (* ramstyle = "logic" *) reg [31:0] cm [0:48];

    integer e, k, j;
    reg [6:0] widx;

    // ---------------- host write / read ----------------
    always @(posedge clk) begin
        for (e = 0; e < 8; e = e + 1) begin
            widx = {wr_word, 3'b000} + e;
            if (widx < 7'd49) begin
                if (wr_a) am[widx] <= wr_data[8*e +: 8];
                if (wr_b) bm[widx] <= wr_data[8*e +: 8];
            end
        end
    end

    reg [6:0] lo_i, hi_i;
    always @* begin
        lo_i = {rd_word, 1'b0};
        hi_i = {rd_word, 1'b1};
        rd_data = 64'd0;
        if (rd_word <= 5'd24)
            rd_data = {(hi_i < 7'd49) ? cm[hi_i] : 32'd0, cm[lo_i]};
    end

    // ---------------- row-parallel datapath: 49 multipliers ----------------
    reg [7:0] arow [0:6];
    wire [31:0] rowsum [0:6];
    genvar gj;
    generate
        for (gj = 0; gj < 7; gj = gj + 1) begin : g_col
            wire [15:0] p0; umul8 u0 (arow[0], bm[0 + gj], p0);
            wire [15:0] p1; umul8 u1 (arow[1], bm[7 + gj], p1);
            wire [15:0] p2; umul8 u2 (arow[2], bm[14 + gj], p2);
            wire [15:0] p3; umul8 u3 (arow[3], bm[21 + gj], p3);
            wire [15:0] p4; umul8 u4 (arow[4], bm[28 + gj], p4);
            wire [15:0] p5; umul8 u5 (arow[5], bm[35 + gj], p5);
            wire [15:0] p6; umul8 u6 (arow[6], bm[42 + gj], p6);
            assign rowsum[gj] = p0 + p1 + p2 + p3 + p4 + p5 + p6;
        end
    endgenerate

    // ---------------- serial MAC datapath ----------------
    reg  [2:0]  ii, jj, kk;
    reg  [31:0] macc;
    wire [5:0]  a_idx = {ii, 3'b000} - ii + kk;
    wire [5:0]  b_idx = {kk, 3'b000} - kk + jj;
    wire [15:0] mac_p;
    umul8 u_mac (am[a_idx], bm[b_idx], mac_p);
    wire [31:0] mac_sum = ((kk == 3'd0) ? 32'd0 : macc) + {16'd0, mac_p};

    // ---------------- vector datapath: 7 multipliers ----------------
    reg  [7:0]  va [0:6], vb [0:6];
    wire [15:0] vp [0:6];
    genvar gv;
    generate for (gv = 0; gv < 7; gv = gv + 1) begin : g_vec
        umul8 u (va[gv], vb[gv], vp[gv]);
    end endgenerate
    wire [31:0] vsum = vp[0] + vp[1] + vp[2] + vp[3] + vp[4] + vp[5] + vp[6];
    reg  [5:0]  vout;
    reg         vlast = 1'b0;

    // ---------------- control ----------------
    reg [1:0]  mode = 2'd0;
    reg        busy = 1'b0, issuing = 1'b0, v1 = 1'b0;
    reg [2:0]  row, row_d;
    wire [2:0] nm1 = n - 3'd1;
    wire [5:0] row_base = {row, 3'b000} - row;
    wire [5:0] out_base = {row_d, 3'b000} - row_d;
    wire [5:0] ser_out  = {ii, 3'b000} - ii + jj;

    always @(posedge clk) begin
        done <= 1'b0;
        v1   <= 1'b0;
        if (rst) begin
            busy <= 1'b0; issuing <= 1'b0;
        end else if (start && !busy) begin
            busy <= 1'b1; issuing <= 1'b1; mode <= arch;
            row <= 3'd0; ii <= 3'd0; jj <= 3'd0; kk <= 3'd0;
        end else if (busy) begin
            if (mode == 2'd0) begin
                // stage 0: fetch A row
                if (issuing) begin
                    for (k = 0; k < 7; k = k + 1) arow[k] <= am[row_base + k];
                    v1 <= 1'b1; row_d <= row;
                    if (row == nm1) issuing <= 1'b0; else row <= row + 3'd1;
                end
                // stage 1: 49 multipliers + adder trees -> C row
                if (v1) begin
                    for (j = 0; j < 7; j = j + 1) cm[out_base + j] <= rowsum[j];
                    if (row_d == nm1) begin busy <= 1'b0; done <= 1'b1; end
                end
            end else if (mode == 2'd2) begin
                // stage 0: fetch A row and B column
                if (issuing) begin
                    for (k = 0; k < 7; k = k + 1) begin
                        va[k] <= am[{ii, 3'b000} - ii + k];
                        vb[k] <= bm[7*k + jj];
                    end
                    v1 <= 1'b1; vout <= ser_out; vlast <= (ii == nm1) && (jj == nm1);
                    if (jj == nm1) begin
                        jj <= 3'd0;
                        if (ii == nm1) issuing <= 1'b0; else ii <= ii + 3'd1;
                    end else jj <= jj + 3'd1;
                end
                // stage 1: 7 products -> one C element
                if (v1) begin
                    cm[vout] <= vsum;
                    if (vlast) begin busy <= 1'b0; done <= 1'b1; end
                end
            end else begin
                macc <= mac_sum;
                if (kk == nm1) begin
                    cm[ser_out] <= mac_sum;
                    kk <= 3'd0;
                    if (jj == nm1) begin
                        jj <= 3'd0;
                        if (ii == nm1) begin busy <= 1'b0; done <= 1'b1; end
                        else ii <= ii + 3'd1;
                    end else jj <= jj + 3'd1;
                end else kk <= kk + 3'd1;
            end
        end
    end
endmodule
