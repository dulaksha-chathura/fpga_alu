import re
import subprocess
from jtag_driver import FPGAJtagClient, program_sof

GROUPS = {
    "Multiplier": [
        ("impl/mul-shiftadd", "mul_unit:u_mul", "mul"),
        ("impl/mul-booth4",   "mul_unit:u_mul", "mul"),
        ("impl/mul-csa16",    "mul_unit:u_mul", "mul"),
    ],
    "Divider": [
        ("impl/div-restoring", "div_unit:u_div", "div"),
        ("impl/div-nonrest",   "div_unit:u_div", "div"),
        ("impl/div-radix4",    "div_unit:u_div", "div"),
    ],
    "MatMul": [
        ("impl/mm-rowpar", "mm_unit:u_mm", "mm"),
        ("impl/mm-serial", "mm_unit:u_mm", "mm"),
        ("impl/mm-vector", "mm_unit:u_mm", "mm"),
    ],
}


def parse_reports(entity_tag):
    iso_les, iso_regs, jtag_les = 0, 0, 0
    with open("quartus/output_files/jtag_alu.map.rpt") as f:
        for line in f:
            if "|sld_virtual_jtag:" in line:
                parts = [p.strip() for p in line.split("|")]
                jtag_les = int(parts[2].split()[0])
            if entity_tag in line and "|" in line:
                parts = [p.strip() for p in line.split("|")]
                iso_les = int(parts[2].split()[0])
                iso_regs = int(parts[4].split()[0])

    slack = 0.0
    with open("quartus/output_files/jtag_alu.sta.summary") as f:
        m = re.search(r"Slow 1200mV 85C Model Setup 'clk'\s+Slack : ([-\d.]+)", f.read())
        if m:
            slack = float(m.group(1))
    fmax = 1000.0 / (20.0 - slack) if slack < 20.0 else 50.0
    return iso_les, iso_regs, jtag_les, fmax


def main():
    client = FPGAJtagClient()
    winners = {}

    for group, items in GROUPS.items():
        print(f"\n==================== {group.upper()} HARDWARE PROFILING ====================")
        best_branch, best_score = None, float("inf")

        for branch, entity, mode in items:
            subprocess.run(["git", "checkout", branch], stdout=subprocess.DEVNULL, check=True)
            program_sof()
            assert client.check_id() == 0xC0DEA1B200000001, f"ID check failed on {branch}"

            iso_les, iso_regs, jtag_les, fmax = parse_reports(entity)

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
                # Primary: Latency (128-bit cycles) & Logic Cost (Isolated LEs) -> Area-Delay Product
                score = iso_les * lat_map[128]
                print(
                    f"{branch:<18} | IsoLE={iso_les:>5} (JTAG={jtag_les:>3}) | Fmax={fmax:>5.1f}MHz | "
                    f"Cycles[8/16/32/64/128b]={lat_map[8]}/{lat_map[16]}/{lat_map[32]}/{lat_map[64]}/{lat_map[128]} | ADP={score}"
                )
            else:
                lat_map = {}
                for d in (3, 5, 7):
                    ma = [(i % 9) + 1 for i in range(d * d)]
                    mb = [((i * 3) % 7) + 1 for i in range(d * d)]
                    mc, cyc, _ = client.run_matmul(ma, mb, dim=d)
                    ref = [sum(ma[r * d + k] * mb[k * d + c] for k in range(d)) for r in range(d) for c in range(d)]
                    assert mc == ref, f"MatMul mismatch on {branch} ({d}x{d})"
                    lat_map[d] = cyc
                # Primary: Performance (7x7 cycles) balanced with Logic Cost (Isolated LEs)
                score = iso_les * lat_map[7]
                print(
                    f"{branch:<18} | IsoLE={iso_les:>5} (JTAG={jtag_les:>3}) | Fmax={fmax:>5.1f}MHz | "
                    f"Cycles[3x3/5x5/7x7]={lat_map[3]}/{lat_map[5]}/{lat_map[7]} | ADP={score}"
                )

            if score < best_score:
                best_score = score
                best_branch = branch

        winners[group] = best_branch
        print(f"--> WINNER FOR {group.upper()}: {best_branch}")

    subprocess.run(["git", "checkout", "main"], stdout=subprocess.DEVNULL, check=True)
    print("\nSelected Architectures Integrated into main:", winners)


if __name__ == "__main__":
    main()
