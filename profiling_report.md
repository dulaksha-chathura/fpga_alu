# FPGA ALU & 7x7 Matrix Accelerator — Hardware Profiling Report

- **Target Device:** Cyclone IV E (`EP4CE22F17C6` — DE0-Nano @ 50 MHz)

- **Resource Isolation:** Isolated Unit LEs (`Iso LEs`) extracted from `jtag_alu.map.rpt` hierarchy, excluding Virtual JTAG shell (`u_vjtag`).


## Multiplier Comparison

| Branch | Isolated LEs | Registers | JTAG Shell LEs | Total Chip LEs | Fmax (MHz) | Cycles (8/16/32/64/128-bit) | 128b Latency (us) | Area-Delay (LE*cyc) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `impl/mul-shiftadd` | 629 | 0 | 1 | 1890 | 83.02 | 10/18/34/66/130 | 2.600 | 81770 |
| `impl/mul-booth4` | 1153 | 0 | 1 | 2452 | 67.29 | 7/11/19/35/67 | 1.340 | 77251 |
| `impl/mul-csa16` | 5657 | 0 | 1 | 6819 | 59.89 | 3/3/4/6/10 | 0.200 | 56570 |

**Selected Winner for Multiplier:** `impl/mul-csa16`


## Divider Comparison

| Branch | Isolated LEs | Registers | JTAG Shell LEs | Total Chip LEs | Fmax (MHz) | Cycles (8/16/32/64/128-bit) | 128b Latency (us) | Area-Delay (LE*cyc) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `impl/div-restoring` | 783 | 0 | 1 | 1791 | 80.52 | 10/18/34/66/130 | 2.600 | 101790 |
| `impl/div-nonrest` | 1048 | 0 | 1 | 2022 | 86.77 | 11/19/35/67/131 | 2.620 | 137288 |
| `impl/div-radix4` | 916 | 0 | 1 | 1957 | 48.13 | 6/10/18/34/66 | 1.320 | 60456 |

**Selected Winner for Divider:** `impl/div-radix4`


## MatMul Comparison

| Branch | Isolated LEs | Registers | JTAG Shell LEs | Total Chip LEs | Fmax (MHz) | Cycles (3x3/5x5/7x7) | 7x7 Latency (us) | Area-Delay (LE*cyc) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `impl/mm-rowpar` | 8945 | 0 | 1 | 10395 | 63.78 | 6/8/10 | 0.200 | 89450 |
| `impl/mm-serial` | 1833 | 0 | 1 | 3745 | 55.28 | 29/127/345 | 6.900 | 632385 |
| `impl/mm-vector` | 2980 | 0 | 1 | 4287 | 64.41 | 12/28/52 | 1.040 | 154960 |

**Selected Winner for MatMul:** `impl/mm-rowpar`


## Unified `main` Branch Summary

- **Selected Units:** Multiplier = `impl/mul-csa16`, Divider = `impl/div-radix4`, MatMul = `impl/mm-rowpar`

- **Total Chip Logic Elements:** 17588 / 22,320 (78.8%)

- **JTAG Shell Overhead (`u_vjtag`):** 1 LEs

- **Worst-Case Fmax (Slow 85C):** 48.64 MHz

