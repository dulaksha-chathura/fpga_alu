`timescale 1ns/1ps
module tb_core;
    reg clk = 0; always #10 clk = ~clk;
    reg wr_en = 0; reg [6:0] wr_addr = 0; reg [63:0] wr_data = 0; reg [6:0] rd_addr = 0;
    wire [63:0] rd_data;
    alu_core dut(.clk(clk), .wr_en(wr_en), .wr_addr(wr_addr), .wr_data(wr_data), .rd_addr(rd_addr), .rd_data(rd_data));

    integer errors = 0, tests = 0;

    task wr(input [6:0] a, input [63:0] d);
        begin @(posedge clk); wr_en <= 1; wr_addr <= a; wr_data <= d; @(posedge clk); wr_en <= 0; end
    endtask
    task rd(input [6:0] a, output [63:0] d);
        begin rd_addr = a; #1; d = rd_data; end
    endtask

    reg [63:0] t64; reg [255:0] res; reg [31:0] cyc;
    task go(input [1:0] op, input [2:0] ws, input [2:0] ss, input [3:0] arch);
        integer to;
        begin
            wr(7'h01, {15'd0, 1'b1, 4'd0, arch, ss, ws, op} );
            // fix: field positions -> build explicitly
        end
    endtask

    task run(input [1:0] op, input [2:0] ws, input [2:0] ss, input [3:0] arch);
        reg [31:0] c; integer to;
        begin
            c = 0; c[1:0] = op; c[4:2] = ws; c[7:5] = ss; c[11:8] = arch; c[16] = 1;
            wr(7'h01, {32'd0, c});
            repeat (4) @(posedge clk);
            to = 0; t64 = 0;
            while (!t64[1] && to < 5000) begin rd(7'h02, t64); @(posedge clk); to = to + 1; end
            if (to >= 5000) begin $display("TIMEOUT op=%0d arch=%0d", op, arch); errors = errors + 1; end
            rd(7'h03, t64); cyc = t64[31:0];
            rd(7'h14, t64); res[63:0] = t64;
            rd(7'h15, t64); res[127:64] = t64;
            rd(7'h16, t64); res[191:128] = t64;
            rd(7'h17, t64); res[255:192] = t64;
        end
    endtask

    function [127:0] rnd128(input integer dummy);
        rnd128 = {$random, $random, $random, $random};
    endfunction

    reg [127:0] a, b, m, am, bm; reg [255:0] exp; reg [127:0] eq, er;
    integer w, ar, it, n;

    // matrix
    reg [7:0] A [0:48]; reg [7:0] B [0:48]; reg [31:0] C [0:48]; reg [31:0] E [0:48];
    reg [63:0] wd; integer i, j, k, e, nn, sz;
    reg [63:0] rw;

    initial begin
        // ID
        rd_addr = 7'h7f; #1; rd(7'h00, t64); $display("ID = %h", t64);
        @(posedge clk);

`ifdef HAS_MUL
        // ---------- multipliers ----------
        for (ar = 0; ar < 3; ar = ar + 1)
          for (w = 0; w < 5; w = w + 1)
            for (it = 0; it < 6; it = it + 1) begin
                n = 8 << w; m = (128'd1 << n) - 1;
                a = rnd128(0); b = rnd128(0);
                if (it == 0) begin a = {128{1'b1}}; b = {128{1'b1}}; end
                if (it == 1) begin a = 0; b = rnd128(0); end
                if (it == 2) begin a = 1; b = {128{1'b1}}; end
                am = a & m; bm = b & m;
                wr(7'h10, a[63:0]); wr(7'h11, a[127:64]); wr(7'h12, b[63:0]); wr(7'h13, b[127:64]);
                run(0, w, 0, ar);
                exp = am * bm; tests = tests + 1;
                if (res !== exp) begin errors = errors + 1; $display("MUL FAIL arch=%0d w=%0d a=%h b=%h got=%h exp=%h", ar, n, am, bm, res, exp); end
                if (it == 3) $display("mul arch=%0d width=%0d cycles=%0d", ar, n, cyc);
            end
`endif

`ifdef HAS_DIV
        // ---------- dividers ----------
        for (ar = 0; ar < 3; ar = ar + 1)
          for (w = 0; w < 5; w = w + 1)
            for (it = 0; it < 8; it = it + 1) begin
                n = 8 << w; m = (128'd1 << n) - 1;
                a = rnd128(0); b = rnd128(0);
                if (it == 0) b = 1;
                if (it == 1) b = {128{1'b1}};
                if (it == 2) b = 0;
                if (it == 3) begin a = b; end
                if (it == 4) b = b >> (rnd128(0) % 100);
                if (it == 5) a = {128{1'b1}};
                am = a & m; bm = b & m;
                wr(7'h10, a[63:0]); wr(7'h11, a[127:64]); wr(7'h12, b[63:0]); wr(7'h13, b[127:64]);
                run(1, w, 0, ar);
                tests = tests + 1;
                if (bm != 0) begin eq = am / bm; er = am % bm; end
                else begin eq = m; er = am; end
                if (res[127:0] !== eq || res[255:128] !== er) begin errors = errors + 1;
                    $display("DIV FAIL arch=%0d w=%0d a=%h b=%h q=%h r=%h expq=%h expr=%h", ar, n, am, bm, res[127:0], res[255:128], eq, er); end
                if (it == 3) $display("div arch=%0d width=%0d cycles=%0d", ar, n, cyc);
            end
`endif

`ifdef HAS_MM
        // ---------- matrices ----------
        for (ar = 0; ar < 3; ar = ar + 1)
          for (sz = 0; sz < 3; sz = sz + 1)
            for (it = 0; it < 3; it = it + 1) begin
                nn = (sz == 0) ? 3 : (sz == 1) ? 5 : 7;
                for (i = 0; i < 49; i = i + 1) begin A[i] = 0; B[i] = 0; end
                for (i = 0; i < nn; i = i + 1) for (j = 0; j < nn; j = j + 1) begin
                    A[i*7+j] = (it == 0) ? 8'hFF : $random;
                    B[i*7+j] = (it == 0) ? 8'hFF : $random;
                end
                for (k = 0; k < 7; k = k + 1) begin
                    wd = 0; for (e = 0; e < 8; e = e + 1) if (k*8+e < 49) wd[8*e +: 8] = A[k*8+e];
                    wr(7'h20 + k, wd);
                    wd = 0; for (e = 0; e < 8; e = e + 1) if (k*8+e < 49) wd[8*e +: 8] = B[k*8+e];
                    wr(7'h30 + k, wd);
                end
                run(2, 0, sz, ar);
                for (i = 0; i < 49; i = i + 1) E[i] = 0;
                for (i = 0; i < nn; i = i + 1) for (j = 0; j < nn; j = j + 1) begin
                    E[i*7+j] = 0;
                    for (k = 0; k < nn; k = k + 1) E[i*7+j] = E[i*7+j] + A[i*7+k] * B[k*7+j];
                end
                for (k = 0; k < 25; k = k + 1) begin
                    rd(7'h40 + k, rw);
                    if (2*k < 49) C[2*k] = rw[31:0];
                    if (2*k+1 < 49) C[2*k+1] = rw[63:32];
                end
                tests = tests + 1;
                for (i = 0; i < nn; i = i + 1) for (j = 0; j < nn; j = j + 1)
                    if (C[i*7+j] !== E[i*7+j]) begin errors = errors + 1; $display("MM FAIL arch=%0d n=%0d (%0d,%0d) got=%0d exp=%0d", ar, nn, i, j, C[i*7+j], E[i*7+j]); end
                if (it == 1) $display("matmul arch=%0d size=%0d cycles=%0d", ar, nn, cyc);
            end
`endif

        $display("DONE tests=%0d errors=%0d", tests, errors);
        $finish;
    end
endmodule
