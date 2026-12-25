`timescale 1ns / 1ps

module tb_alu_full;
    logic        clk = 0;
    logic        wr_en = 0;
    logic [6:0]  wr_addr = 0;
    logic [63:0] wr_data = 0;
    logic [6:0]  rd_addr = 0;
    wire  [63:0] rd_data;

    always #10 clk = ~clk;

    alu_core dut (
        .clk     (clk),
        .wr_en   (wr_en),
        .wr_addr (wr_addr),
        .wr_data (wr_data),
        .rd_addr (rd_addr),
        .rd_data (rd_data)
    );

    task automatic reg_write(input [6:0] addr, input [63:0] data);
        begin
            @(posedge clk);
            wr_en   <= 1'b1;
            wr_addr <= addr;
            wr_data <= data;
            @(posedge clk);
            wr_en   <= 1'b0;
        end
    endtask

    task automatic reg_read(input [6:0] addr, output [63:0] data);
        begin
            rd_addr = addr;
            #1;
            data = rd_data;
        end
    endtask

    task automatic wait_done(output [31:0] cyc, output [2:0] status);
        logic [63:0] st, c;
        begin
            @(posedge clk);
            reg_read(7'h02, st);
            while (st[0] == 1'b1) begin
                @(posedge clk);
                reg_read(7'h02, st);
            end
            reg_read(7'h03, c);
            cyc    = c[31:0];
            status = st[2:0];
        end
    endtask

    byte unsigned mat_a [0:48];
    byte unsigned mat_b [0:48];
    int unsigned  mat_ref [0:48];

    initial begin
        logic [63:0]  r0, r1, r2, r3, id_val, wa, wb, rd_w;
        logic [127:0] op_a, op_b, exp_q, exp_r, got_q, got_r, mask;
        logic [255:0] exp_p, got_p;
        logic [31:0]  cyc, ctrl_word;
        logic [2:0]   st;
        int           w, width_bits, d, idx, r, c, k, ssel, sum, word, e, flat_i;
        int unsigned  got_c;

        $display("==========================================================");
        $display("   STARTING CYCLE-ACCURATE MODELSIM RTL VERIFICATION      ");
        $display("==========================================================");

        #20;
        reg_read(7'h00, id_val);
        if (id_val !== 64'hC0DEA1B200000001) begin
            $display("FAIL: ID mismatch! Got %h", id_val);
            $finish;
        end
        $display("[PASS] Core ID Verified: 0x%h", id_val);

`ifdef TEST_MUL
        for (w = 0; w < 5; w++) begin
            width_bits = 8 << w;
            mask = (w == 4) ? {128{1'b1}} : ((128'd1 << width_bits) - 128'd1);
            op_a = (128'hFEDCBA98_76543210_11223344_55667789) & mask;
            op_b = (128'h01234567_89ABCDEF_99887766_55443321) & mask;
            exp_p = op_a * op_b;

            reg_write(7'h01, 64'h8000_0000);
            reg_write(7'h10, op_a[63:0]);   reg_write(7'h11, op_a[127:64]);
            reg_write(7'h12, op_b[63:0]);   reg_write(7'h13, op_b[127:64]);

            ctrl_word = (32'd1 << 16) | (w << 2) | 32'd0;
            reg_write(7'h01, {32'd0, ctrl_word});
            wait_done(cyc, st);

            reg_read(7'h14, r0); reg_read(7'h15, r1);
            reg_read(7'h16, r2); reg_read(7'h17, r3);
            got_p = {r3, r2, r1, r0};

            if (got_p !== exp_p) begin
                $display("FAIL [MUL %0d-bit]: Got %h != Exp %h", width_bits, got_p, exp_p);
                $finish;
            end
            $display("[PASS] MUL %3d-bit | Cycles = %3d (%0d ns) | Product = 0x%h",
                     width_bits, cyc, cyc * 20, got_p);
        end
`endif

`ifdef TEST_DIV
        for (w = 0; w < 5; w++) begin
            width_bits = 8 << w;
            mask = (w == 4) ? {128{1'b1}} : ((128'd1 << width_bits) - 128'd1);
            op_a = (128'hABCDEF01_23456789_F0E1D2C3_B4A59687) & mask;
            op_b = ((128'h00000000_00001357_00000000_0000009B) & mask) | 128'd3;
            exp_q = op_a / op_b;
            exp_r = op_a % op_b;

            reg_write(7'h01, 64'h8000_0000);
            reg_write(7'h10, op_a[63:0]);   reg_write(7'h11, op_a[127:64]);
            reg_write(7'h12, op_b[63:0]);   reg_write(7'h13, op_b[127:64]);

            ctrl_word = (32'd1 << 16) | (w << 2) | 32'd1;
            reg_write(7'h01, {32'd0, ctrl_word});
            wait_done(cyc, st);

            reg_read(7'h14, r0); reg_read(7'h15, r1);
            reg_read(7'h16, r2); reg_read(7'h17, r3);
            got_q = {r1, r0};
            got_r = {r3, r2};

            if (got_q !== exp_q || got_r !== exp_r || st[2] !== 1'b0) begin
                $display("FAIL [DIV %0d-bit]: Got Q=%h R=%h | Exp Q=%h R=%h",
                         width_bits, got_q, got_r, exp_q, exp_r);
                $finish;
            end
            $display("[PASS] DIV %3d-bit | Cycles = %3d (%0d ns) | Q = 0x%h, R = 0x%h",
                     width_bits, cyc, cyc * 20, got_q, got_r);
        end

        reg_write(7'h01, 64'h8000_0000);
        reg_write(7'h10, 64'd500); reg_write(7'h11, 64'd0);
        reg_write(7'h12, 64'd0);   reg_write(7'h13, 64'd0);
        reg_write(7'h01, {32'd0, (32'd1 << 16) | (32'd1 << 2) | 32'd1});
        wait_done(cyc, st);
        if (st[2] !== 1'b1) begin
            $display("FAIL: Divide-by-zero flag (status[2]) was not asserted!");
            $finish;
        end
        $display("[PASS] DIV-BY-ZERO Flag Verified (status[2] = 1)");
`endif

`ifdef TEST_MM
        for (ssel = 0; ssel < 3; ssel++) begin
            d = (ssel == 0) ? 3 : (ssel == 1) ? 5 : 7;
            for (idx = 0; idx < 49; idx++) begin
                mat_a[idx] = 0; mat_b[idx] = 0; mat_ref[idx] = 0;
            end
            for (r = 0; r < d; r++) begin
                for (c = 0; c < d; c++) begin
                    mat_a[r*7 + c] = 8'((r*3 + c + 1) & 8'hFF);
                    mat_b[r*7 + c] = 8'((c*2 + r + 2) & 8'hFF);
                end
            end
            for (r = 0; r < d; r++) begin
                for (c = 0; c < d; c++) begin
                    sum = 0;
                    for (k = 0; k < d; k++)
                        sum += int'(mat_a[r*7 + k]) * int'(mat_b[k*7 + c]);
                    mat_ref[r*7 + c] = sum;
                end
            end

            reg_write(7'h01, 64'h8000_0000);
            for (word = 0; word < 7; word++) begin
                wa = 0; wb = 0;
                for (e = 0; e < 8; e++) begin
                    if ((word*8 + e) < 49) begin
                        wa[8*e +: 8] = mat_a[word*8 + e];
                        wb[8*e +: 8] = mat_b[word*8 + e];
                    end
                end
                reg_write(7'h20 + word[6:0], wa);
                reg_write(7'h30 + word[6:0], wb);
            end

            ctrl_word = (32'd1 << 16) | (ssel << 5) | 32'd2;
            reg_write(7'h01, {32'd0, ctrl_word});
            wait_done(cyc, st);

            for (r = 0; r < d; r++) begin
                for (c = 0; c < d; c++) begin
                    flat_i = r*7 + c;
                    reg_read(7'h40 + (flat_i >> 1), rd_w);
                    got_c = flat_i[0] ? rd_w[63:32] : rd_w[31:0];
                    if (got_c !== mat_ref[flat_i]) begin
                        $display("FAIL [MatMul %0dx%0d at (%0d,%0d)]: Got %0d != Exp %0d",
                                 d, d, r, c, got_c, mat_ref[flat_i]);
                        $finish;
                    end
                end
            end
            $display("[PASS] MATMUL %0dx%0d | Cycles = %3d (%0d ns) | All %0d elements matched!",
                     d, d, cyc, cyc * 20, d * d);
        end
`endif

        $display("==========================================================");
        $display("   ALL ACTIVE BRANCH TESTS PASSED IN MODELSIM!            ");
        $display("==========================================================");
        $finish;
    end
endmodule


