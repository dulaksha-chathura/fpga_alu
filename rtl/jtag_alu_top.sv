// Top level for DE0-Nano. One Virtual JTAG instance, 8-bit IR, 64-bit DR.
//   IR[7] = 0 : READ  register IR[6:0]  (value captured into DR at Capture-DR)
//   IR[7] = 1 : WRITE register IR[6:0]  (DR contents applied at Update-DR)
module jtag_alu_top (
    input wire clk                       // 50 MHz, PIN_R8
);
    wire        tdi, tdo, tck;
    wire [7:0]  ir_in, ir_out;
    wire        cdr, sdr, udr;
    assign ir_out = ir_in;

    sld_virtual_jtag #(
        .sld_auto_instance_index ("NO"),
        .sld_instance_index      (0),
        .sld_ir_width            (8)
    ) u_vjtag (
        .tdi               (tdi),
        .tdo               (tdo),
        .ir_in             (ir_in),
        .ir_out            (ir_out),
        .virtual_state_cdr (cdr),
        .virtual_state_sdr (sdr),
        .virtual_state_udr (udr),
        .tck               (tck)
    );

    // ---------------- TCK domain ----------------
    wire [63:0] rd_data;
    reg  [63:0] shift_reg = 64'd0;
    reg  [63:0] wr_data_t = 64'd0;
    reg  [6:0]  wr_addr_t = 7'd0;
    reg         wr_tog    = 1'b0;

    always @(posedge tck) begin
        if (cdr)      shift_reg <= rd_data;
        else if (sdr) shift_reg <= {tdi, shift_reg[63:1]};

        if (udr && ir_in[7]) begin
            wr_data_t <= shift_reg;
            wr_addr_t <= ir_in[6:0];
            wr_tog    <= ~wr_tog;
        end
    end
    assign tdo = shift_reg[0];

    // ---------------- TCK -> CLK crossing (toggle handshake) ----------------
    reg s1 = 1'b0, s2 = 1'b0, s3 = 1'b0;
    always @(posedge clk) begin
        s1 <= wr_tog;
        s2 <= s1;
        s3 <= s2;
    end
    wire wr_pulse = s2 ^ s3;

    alu_core u_core (
        .clk     (clk),
        .wr_en   (wr_pulse),
        .wr_addr (wr_addr_t),
        .wr_data (wr_data_t),
        .rd_addr (ir_in[6:0]),
        .rd_data (rd_data)
    );
endmodule
