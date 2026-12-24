// Register-mapped compute core. Everything runs in the 50 MHz clk domain.
//
// Address map (7-bit address, 64-bit data):
//   0x00 R   ID  (0xC0DEA1B200000001)
//   0x01 R/W CTRL: [1:0] op (0 mul, 1 div, 2 matmul)   [4:2] width sel (0..4 = 8,16,32,64,128)
//                  [7:5] size sel (0,1,2 = 3x3,5x5,7x7) [11:8] architecture
//                  [16] start   [31] soft reset
//   0x02 R   STATUS: bit0 busy, bit1 done, bit2 divide-by-zero
//   0x03 R   CYCLES: clk cycles from start to done
//   0x10..0x13 R/W  OPA lo/hi, OPB lo/hi
//   0x14..0x17 R    RESULT words 0..3  (mul: product[255:0]; div: {remainder, quotient})
//   0x20..0x26 W    matrix A words 0..6    0x30..0x36 W  matrix B words 0..6
//   0x40..0x58 R    matrix C words 0..24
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
    wire [3:0] arch = ctrl[11:8];
    wire [2:0] nsz  = (ssel == 3'd0) ? 3'd3 : (ssel == 3'd1) ? 3'd5 : 3'd7;

    // ---------------- register writes ----------------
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

    // ---------------- arithmetic units ----------------
    wire [2:0] st_mul = {3{start_p && op == 2'd0}} & (3'b001 << arch[1:0]);
    wire [2:0] st_div = {3{start_p && op == 2'd1}} & (3'b001  << ((arch[1:0] > 2'd2) ? 2'd2 : arch[1:0]));
    wire       st_mm  = start_p && op == 2'd2;

    wire [255:0] p_sa, p_bo, p_cs;
    wire [2:0]   d_mul;
`ifdef HAS_MUL
    mul_shiftadd u_m0 (.clk(clk), .rst(soft_rst), .start(st_mul[0]), .wsel(wsel), .a(opa), .b(opb), .p(p_sa), .done(d_mul[0]));
    mul_booth4   u_m1 (.clk(clk), .rst(soft_rst), .start(st_mul[1]), .wsel(wsel), .a(opa), .b(opb), .p(p_bo), .done(d_mul[1]));
    mul_csa16    u_m2 (.clk(clk), .rst(soft_rst), .start(st_mul[2]), .wsel(wsel), .a(opa), .b(opb), .p(p_cs), .done(d_mul[2]));
`else
    assign {p_sa, p_bo, p_cs, d_mul} = 0;
`endif

    wire [127:0] q_rs, r_rs, q_nr, r_nr, q_r4, r_r4;
    wire [2:0]   d_div, z_div;
`ifdef HAS_DIV
    div_restoring u_d0 (.clk(clk), .rst(soft_rst), .start(st_div[0]), .wsel(wsel), .a(opa), .b(opb), .q(q_rs), .r(r_rs), .done(d_div[0]), .div0(z_div[0]));
    div_nonrest   u_d1 (.clk(clk), .rst(soft_rst), .start(st_div[1]), .wsel(wsel), .a(opa), .b(opb), .q(q_nr), .r(r_nr), .done(d_div[1]), .div0(z_div[1]));
    div_radix4    u_d2 (.clk(clk), .rst(soft_rst), .start(st_div[2]), .wsel(wsel), .a(opa), .b(opb), .q(q_r4), .r(r_r4), .done(d_div[2]), .div0(z_div[2]));
`else
    assign {q_rs, r_rs, q_nr, r_nr, q_r4, r_r4, d_div, z_div} = 0;
`endif

    wire        d_mm;
    wire [63:0] mm_rd;
`ifdef HAS_MM
    matmul7 u_mm (
        .clk(clk), .rst(soft_rst), .start(st_mm), .arch(arch[1:0]), .n(nsz),
        .wr_a(wr_a), .wr_b(wr_b), .wr_word(wr_addr[2:0]), .wr_data(wr_data),
        .rd_word(rd_addr[4:0]), .rd_data(mm_rd), .done(d_mm)
    );
`else
    assign d_mm = 1'b0;
    assign mm_rd = 64'd0;
`endif

    // ---------------- sequencing / result capture ----------------
    wire unit_done = (|d_mul) | (|d_div) | d_mm;

    wire [255:0] mul_res = (arch[1:0] == 2'd0) ? p_sa : (arch[1:0] == 2'd1) ? p_bo : p_cs;
    wire [255:0] div_res = (arch[1:0] == 2'd0) ? {r_rs, q_rs} :
                           (arch[1:0] == 2'd1) ? {r_nr, q_nr} : {r_r4, q_r4};
    wire         div_z   = (arch[1:0] == 2'd0) ? z_div[0] : (arch[1:0] == 2'd1) ? z_div[1] : z_div[2];

    always @(posedge clk) begin
        if (soft_rst) begin
            busy <= 1'b0; done_lvl <= 1'b0;
        end else if (start_p) begin
            busy <= 1'b1; done_lvl <= 1'b0; cycles <= 32'd1; div0_r <= 1'b0;
        end else if (busy) begin
            cycles <= cycles + 32'd1;
            if (unit_done) begin
                busy <= 1'b0; done_lvl <= 1'b1;
                if (op == 2'd0) result <= mul_res;
                if (op == 2'd1) begin result <= div_res; div0_r <= div_z; end
            end
        end
    end

    // ---------------- register reads ----------------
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
