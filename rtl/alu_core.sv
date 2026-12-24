module alu_core (
    input  wire        clk,
    input  wire        wr_en,
    input  wire [6:0]  wr_addr,
    input  wire [63:0] wr_data,
    input  wire [6:0]  rd_addr,
    output reg  [63:0] rd_data
);
    localparam [63:0] ID = 64'hC0DEA1B200000001;

    reg [31:0]  ctrl = 32'd0;
    reg [127:0] opa  = 128'd0, opb = 128'd0;
    reg [255:0] result = 256'd0;
    reg         busy = 1'b0, done_lvl = 1'b0, div0_r = 1'b0;
    reg [31:0]  cycles = 32'd0;
    reg         start_p = 1'b0, soft_rst = 1'b0;

    wire [1:0] op   = ctrl[1:0];
    wire [2:0] wsel = ctrl[4:2];
    wire [2:0] ssel = ctrl[7:5];
    wire [2:0] nsz  = (ssel == 3'd0) ? 3'd3 : (ssel == 3'd1) ? 3'd5 : 3'd7;

    wire wr_a = wr_en && (wr_addr[6:4] == 3'd2) && (wr_addr[3:0] < 4'd7);
    wire wr_b = wr_en && (wr_addr[6:4] == 3'd3) && (wr_addr[3:0] < 4'd7);

    always @(posedge clk) begin
        start_p  <= 1'b0;
        soft_rst <= 1'b0;
        if (wr_en) begin
            case (wr_addr)
                7'h01: begin
                    ctrl <= wr_data[31:0];
                    if (wr_data[31])                   soft_rst <= 1'b1;
                    else if (wr_data[16] && !busy)     start_p  <= 1'b1;
                end
                7'h10: opa[63:0]    <= wr_data;
                7'h11: opa[127:64]  <= wr_data;
                7'h12: opb[63:0]    <= wr_data;
                7'h13: opb[127:64]  <= wr_data;
                default: ;
            endcase
        end
    end

    wire st_mul = start_p && (op == 2'd0);
    wire st_div = start_p && (op == 2'd1);
    wire st_mm  = start_p && (op == 2'd2);

    wire [255:0] mul_p;
    wire         d_mul;
    mul_unit u_mul (
        .clk(clk), .rst(soft_rst), .start(st_mul), .wsel(wsel),
        .a(opa), .b(opb), .p(mul_p), .done(d_mul)
    );

    wire [127:0] div_q, div_r;
    wire         d_div, z_div;
    div_unit u_div (
        .clk(clk), .rst(soft_rst), .start(st_div), .wsel(wsel),
        .a(opa), .b(opb), .q(div_q), .r(div_r), .done(d_div), .div0(z_div)
    );

    wire        d_mm;
    wire [63:0] mm_rd;
    mm_unit u_mm (
        .clk(clk), .rst(soft_rst), .start(st_mm), .n(nsz),
        .wr_a(wr_a), .wr_b(wr_b), .wr_word(wr_addr[2:0]), .wr_data(wr_data),
        .rd_word(rd_addr[4:0]), .rd_data(mm_rd), .done(d_mm)
    );

    wire unit_done = d_mul | d_div | d_mm;

    always @(posedge clk) begin
        if (soft_rst) begin
            busy <= 1'b0; done_lvl <= 1'b0;
        end else if (start_p) begin
            busy <= 1'b1; done_lvl <= 1'b0; cycles <= 32'd1; div0_r <= 1'b0;
        end else if (busy) begin
            cycles <= cycles + 32'd1;
            if (unit_done) begin
                busy <= 1'b0; done_lvl <= 1'b1;
                if (op == 2'd0) result <= mul_p;
                if (op == 2'd1) begin result <= {div_r, div_q}; div0_r <= z_div; end
            end
        end
    end

    always @* begin
        rd_data = 64'd0;
        case (rd_addr)
            7'h00: rd_data = ID;
            7'h01: rd_data = {32'd0, ctrl};
            7'h02: rd_data = {61'd0, div0_r, done_lvl, busy};
            7'h03: rd_data = {32'd0, cycles};
            7'h10: rd_data = opa[63:0];
            7'h11: rd_data = opa[127:64];
            7'h12: rd_data = opb[63:0];
            7'h13: rd_data = opb[127:64];
            7'h14: rd_data = result[63:0];
            7'h15: rd_data = result[127:64];
            7'h16: rd_data = result[191:128];
            7'h17: rd_data = result[255:192];
            default: if (rd_addr[6:5] == 2'b10) rd_data = mm_rd;
        endcase
    end
endmodule
