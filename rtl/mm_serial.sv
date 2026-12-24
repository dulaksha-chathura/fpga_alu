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

    integer e;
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

    reg  [2:0]  ii, jj, kk;
    reg  [31:0] macc;
    reg         busy = 1'b0;
    wire [2:0]  nm1     = n - 3'd1;
    wire [5:0]  a_idx   = {ii, 3'b000} - ii + kk;
    wire [5:0]  b_idx   = {kk, 3'b000} - kk + jj;
    wire [5:0]  ser_out = {ii, 3'b000} - ii + jj;
    wire [15:0] mac_p;
    umul8 u_mac (am[a_idx], bm[b_idx], mac_p);
    wire [31:0] mac_sum = ((kk == 3'd0) ? 32'd0 : macc) + {16'd0, mac_p};

    always @(posedge clk) begin
        done <= 1'b0;
        if (rst) busy <= 1'b0;
        else if (start && !busy) begin
            busy <= 1'b1; ii <= 3'd0; jj <= 3'd0; kk <= 3'd0;
        end else if (busy) begin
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
endmodule
