module mm_unit (
    input  wire        clk, rst, start,
    input  wire [2:0]  n,
    input  wire        wr_a, wr_b,
    input  wire [2:0]  wr_word,
    input  wire [63:0] wr_data,
    input  wire [4:0]  rd_word,
    output reg  [63:0] rd_data,
    output reg         done
);
    (* ramstyle = "logic" *) reg [7:0]  am [0:48];
    (* ramstyle = "logic" *) reg [7:0]  bm [0:48];
    (* ramstyle = "logic" *) reg [31:0] cm [0:48];

    integer e, k, j;
    reg [6:0] widx;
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

    reg [7:0] arow [0:6];
    wire [31:0] rowsum [0:6];
    genvar gj;
    generate
        for (gj = 0; gj < 7; gj = gj + 1) begin : g_col
            wire [15:0] p0, p1, p2, p3, p4, p5, p6;
            umul8 u0 (arow[0], bm[0  + gj], p0);
            umul8 u1 (arow[1], bm[7  + gj], p1);
            umul8 u2 (arow[2], bm[14 + gj], p2);
            umul8 u3 (arow[3], bm[21 + gj], p3);
            umul8 u4 (arow[4], bm[28 + gj], p4);
            umul8 u5 (arow[5], bm[35 + gj], p5);
            umul8 u6 (arow[6], bm[42 + gj], p6);
            assign rowsum[gj] = p0 + p1 + p2 + p3 + p4 + p5 + p6;
        end
    endgenerate

    reg        busy = 1'b0, issuing = 1'b0, v1 = 1'b0;
    reg [2:0]  row, row_d;
    wire [2:0] nm1 = n - 3'd1;
    wire [5:0] row_base = {row, 3'b000} - row;
    wire [5:0] out_base = {row_d, 3'b000} - row_d;

    always @(posedge clk) begin
        done <= 1'b0;
        v1   <= 1'b0;
        if (rst) begin
            busy <= 1'b0; issuing <= 1'b0;
        end else if (start && !busy) begin
            busy <= 1'b1; issuing <= 1'b1; row <= 3'd0;
        end else if (busy) begin
            if (issuing) begin
                for (k = 0; k < 7; k = k + 1) arow[k] <= am[row_base + k];
                v1 <= 1'b1; row_d <= row;
                if (row == nm1) issuing <= 1'b0; else row <= row + 3'd1;
            end
            if (v1) begin
                for (j = 0; j < 7; j = j + 1) cm[out_base + j] <= rowsum[j];
                if (row_d == nm1) begin busy <= 1'b0; done <= 1'b1; end
            end
        end
    end
endmodule
