import re, subprocess
from jtag_driver import FPGAJtagClient, program_sof

GROUPS = {
    "Multiplier": [
        ("impl/mul-shiftadd", "u_mul", "mul"),
        ("impl/mul-booth4",   "u_mul", "mul"),
        ("impl/mul-csa16",    "u_mul", "mul"),
    ],
    "Divider": [
        ("impl/div-restoring", "u_div", "div"),
        ("impl/div-nonrest",   "u_div", "div"),
        ("impl/div-radix4",    "u_div", "div"),
    ],
    "MatMul": [
        ("impl/mm-rowpar", "u_mm", "mm"),
        ("impl/mm-serial", "u_mm", "mm"),
        ("impl/mm-vector", "u_mm", "mm"),
    ],
}

def parse_reports(instance_name):
    total_chip_les, iso_les, iso_regs, jtag_les = 0, 0, 0, 0
    with open("quartus/output_files/jtag_alu.flow.rpt") as f:
        m = re.search(r"Total logic elements\s*;\s*([\d,]+)", f.read())
        if m:
            total_chip_les = int(m.group(1).replace(",", ""))

    with open("quartus/output_files/jtag_alu.map.rpt") as f:
        for line in f:
            if not line.lstrip().startswith(";"):
                continue
            parts = [p.strip() for p in line.split(";")]
            if not (len(parts) >= 6 and parts[2].split()[0].isdigit()):
                continue
            entity_col = parts[1].lstrip("| ").strip()
            le_val = int(parts[2].split()[0])
            reg_val = int(parts[4].split()[0]) if parts[4].split()[0].isdigit() else 0

            if "u_vjtag" in entity_col:
                jtag_les = le_val
            if f":{instance_name}" in entity_col:
                iso_les = le_val
                iso_regs = reg_val

    slack = 0.0
    with open("quartus/output_files/jtag_alu.sta.summary") as f:
        m = re.search(r"Slow 1200mV 85C Model Setup 'clk'\s+Slack : ([-\d.]+)", f.read())
        if m:
            slack = float(m.group(1))
    fmax = 1000.0 / (20.0 - slack) if not (slack >= 20.0) else 50.0
    return total_chip_les, iso_les, iso_regs, jtag_les, fmax

def main():
    client = FPGAJtagClient()
    winners = {}
    md_lines = [
        "# FPGA ALU & 7x7 Matrix Accelerator — Hardware Profiling Report\n",
        "- **Target Device:** Cyclone IV E (`EP4CE22F17C6` — DE0-Nano @ 50 MHz)\n",
        "- **Resource Isolation:** Isolated Unit LEs (`Iso LEs`) extracted from `jtag_alu.map.rpt` hierarchy, excluding Virtual JTAG shell (`u_vjtag`).\n",
    ]

    for group, items in GROUPS.items():
        print(f"\n==================== {group.upper()} HARDWARE PROFILING ====================")
        md_lines.append(f"\n## {group} Comparison\n")
        if group in ("Multiplier", "Divider"):
            md_lines.append("| Branch | Isolated LEs | Registers | JTAG Shell LEs | Total Chip LEs | Fmax (MHz) | Cycles (8/16/32/64/128-bit) | 128b Latency (us) | Area-Delay (LE*cyc) |")
            md_lines.append("| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |")
        else:
            md_lines.append("| Branch | Isolated LEs | Registers | JTAG Shell LEs | Total Chip LEs | Fmax (MHz) | Cycles (3x3/5x5/7x7) | 7x7 Latency (us) | Area-Delay (LE*cyc) |")
            md_lines.append("| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |")

        best_branch = None
        best_metric = (float("inf"), float("inf"))

        for branch, entity, mode in items:
            subprocess.run(["git", "checkout", branch], stdout=subprocess.DEVNULL, check=True)
            program_sof()
            assert client.check_id() == 0xC0DEA1B200000001, f"ID check failed on {branch}"
            chip_les, iso_les, iso_regs, jtag_les, fmax = parse_reports(entity)

            if mode in ("mul", "div"):
                lat_map = {}
                for w in (8, 16, 32, 64, 128):
                    a = (1 << w) - 13
                    b = (1 << (w // 2)) + 7
                    res, cyc, _ = client.run_mul_div(0 if mode == "mul" else 1, a, b, width=w)
                    if mode == "mul":
                        assert res == a * b, f"MUL mismatch on {branch} ({w}b)"
                    else:
                        q = res & ((1 << 128) - 1)
                        r = (res >> 128) & ((1 << 128) - 1)
                        assert (q, r) == divmod(a, b), f"DIV mismatch on {branch} ({w}b)"
                    lat_map[w] = cyc

                lat_us = lat_map[128] * 0.020
                adp = iso_les * lat_map[128]
                # Primary concern: Performance (latency), secondary: Logic cost
                metric = (lat_map[128], iso_les)
                cyc_str = f"{lat_map[8]}/{lat_map[16]}/{lat_map[32]}/{lat_map[64]}/{lat_map[128]}"

                print(f"{branch:<18} | IsoLE={iso_les:>5} (JTAG={jtag_les:>3}, Chip={chip_les:>5}) | Fmax={fmax:>5.1f}MHz | Cycles={cyc_str} | ADP={adp}")
                md_lines.append(f"| `{branch}` | {iso_les} | {iso_regs} | {jtag_les} | {chip_les} | {fmax:.2f} | {cyc_str} | {lat_us:.3f} | {adp} |")
            else:
                lat_map = {}
                for d in (3, 5, 7):
                    ma = [(i % 9) + 1 for i in range(d * d)]
                    mb = [((i * 3) % 7) + 1 for i in range(d * d)]
                    mc, cyc, _ = client.run_matmul(ma, mb, dim=d)
                    ref = [sum(ma[r*d + k] * mb[k*d + c] for k in range(d)) for r in range(d) for c in range(d)]
                    assert mc == ref, f"MatMul mismatch on {branch} ({d}x{d})"
                    lat_map[d] = cyc

                lat_us = lat_map[7] * 0.020
                adp = iso_les * lat_map[7]
                # Primary concern: Performance AND Logic resource cost (Area-Delay Product)
                metric = (adp, lat_map[7])
                cyc_str = f"{lat_map[3]}/{lat_map[5]}/{lat_map[7]}"

                print(f"{branch:<18} | IsoLE={iso_les:>5} (JTAG={jtag_les:>3}, Chip={chip_les:>5}) | Fmax={fmax:>5.1f}MHz | Cycles={cyc_str} | ADP={adp}")
                md_lines.append(f"| `{branch}` | {iso_les} | {iso_regs} | {jtag_les} | {chip_les} | {fmax:.2f} | {cyc_str} | {lat_us:.3f} | {adp} |")

            if metric != best_metric and sorted([metric, best_metric])[0] == metric:
                best_metric = metric
                best_branch = branch

        winners[group] = best_branch
        print(f"--> SELECTED WINNER FOR {group.upper()}: {best_branch}")
        md_lines.append(f"\n**Selected Winner for {group}:** `{best_branch}`\n")

    # Also measure total integrated `main` branch resources
    subprocess.run(["git", "checkout", "main"], stdout=subprocess.DEVNULL, check=True)
    chip_les, _, _, jtag_les, fmax = parse_reports("u_core")
    md_lines.append("\n## Unified `main` Branch Summary\n")
    md_lines.append(f"- **Selected Units:** Multiplier = `{winners['Multiplier']}`, Divider = `{winners['Divider']}`, MatMul = `{winners['MatMul']}`\n")
    md_lines.append(f"- **Total Chip Logic Elements:** {chip_les} / 22,320 ({chip_les*100/22320:.1f}%)\n")
    md_lines.append(f"- **JTAG Shell Overhead (`u_vjtag`):** {jtag_les} LEs\n")
    md_lines.append(f"- **Worst-Case Fmax (Slow 85C):** {fmax:.2f} MHz\n")

    with open("profiling_report.md", "w", encoding="utf-8") as f:
        f.write("\n".join(md_lines) + "\n")

    print("\nSaved full Markdown comparison tables to: E:\\fpga_alu\\profiling_report.md")
    print("Selected Architectures for `main`:", winners)

if __name__ == "__main__":
    main()


