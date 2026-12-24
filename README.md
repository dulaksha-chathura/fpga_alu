# DE0-Nano JTAG ALU: Matrix multiplier
Branch `feat/matmul`. Target EP4CE22F17C6, 50 MHz. All arithmetic is written from gates and adders (no `*`, `/` or IP);
only the Virtual JTAG primitive is used, to talk to the PC.

## Branches
| Branch | Tag (made by build_all) | Contents |
|---|---|---|
| main | v1.0-integrated | all units |
| feat/multiplier | v1.0-multiplier | shiftadd (cost), booth4 (balance), csa16 (speed) |
| feat/divider | v1.0-divider | restoring (cost), nonrestoring, radix4 (speed) |
| feat/matmul | v1.0-matmul | serialmac (1 mult), vector (7), rowparallel (49) |

## Once
    python tools/build_all.py      # compiles each branch, commits .sof, tags

## Demonstrate (on this branch)
    python tools/program.py
    cd host && python demo_serialmac.py
    cd host && python demo_vector.py
    cd host && python demo_rowparallel.py
    cd host && python compare.py

## Simulate
    iverilog -g2012 -DHAS_MM -o t.vvp rtl/[!j]*.sv sim/tb_core.sv && vvp t.vvp

Logic cost per architecture: quartus/output_files/jtag_alu.fit.rpt, "Resource Utilization by Entity".
