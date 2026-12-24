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

    integer e, k;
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

    reg  [7:0]  va [0:6], vb [0:6];
    wire [15:0] vp [0:6];
    genvar gv;
    generate
        for (gv = 0; gv < 7; gv = gv + 1) begin : g_vec
            umul8 u (va[gv], vb[gv], vp[gv]);
        end
    endgenerate
    wire [31:0] vsum = vp[0] + vp[1] + vp[2] + vp[3] + vp[4] + vp[5] + vp[6];

    reg  [2:0] ii, jj;
    reg  [5:0] vout;
    reg        busy = 1'b0, issuing = 1'b0, v1 = 1'b0, vlast = 1'b0;
    wire [2:0] nm1     = n - 3'd1;
    wire [5:0] ser_out = {ii, 3'b000} - ii + jj;

    always @(posedge clk) begin
        done <= 1'b0;
        v1   <= 1'b0;
        if (rst) begin
            busy <= 1'b0; issuing <= 1'b0;
        end else if (start && !busy) begin
            busy <= 1'b1; issuing <= 1'b1; ii <= 3'd0; jj <= 3'd0;
        end else if (busy) begin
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
            if (v1) begin
                cm[vout] <= vsum;
                if (vlast) begin busy <= 1'b0; done <= 1'b1; end
            end
        end
    end
endmodule
