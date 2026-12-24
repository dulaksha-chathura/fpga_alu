"""Shared demo / compare logic for the three architectures of one unit."""
import csv, random, sys
import fpga_alu as f

UNITS = {"mul": (f.MUL_ARCHS, f.job_mul), "div": (f.DIV_ARCHS, f.job_div), "matmul": (f.MAT_ARCHS, f.job_matmul)}
rnd = random.Random(1)

def _operands(unit, size):
    if unit == "matmul":
        m = lambda: [[rnd.randint(0, 255) for _ in range(size)] for _ in range(size)]
        return (m(), m())
    a = rnd.getrandbits(size) | 1
    b = rnd.getrandbits(size if unit == "mul" else max(2, size // 2)) | 1
    return (a, b, size)

def _sizes(unit):
    return list(f.SIZES if unit == "matmul" else f.WIDTHS)

def demo(unit, arch):
    """python demo_x.py [width_or_size]   or   demo_x.py A B WIDTH (mul/div)"""
    job, args = UNITS[unit][1], sys.argv[1:]
    if unit != "matmul" and len(args) == 3:
        ops = tuple(int(x, 0) for x in args)
    else:
        ops = _operands(unit, int(args[0]) if args else (7 if unit == "matmul" else 32))
    f.show(f.run_jobs([job(0, *ops, arch)])[0])

def compare(unit):
    archs, job = UNITS[unit]
    jobs, keys = [], []
    for s in _sizes(unit):
        ops = _operands(unit, s)          # same data for all three
        for a in archs:
            jobs.append(job(len(jobs), *ops, a)); keys.append((s, a))
    table = {k: r for k, r in zip(keys, f.run_jobs(jobs))}
    rows = [["size" if unit == "matmul" else "bits"] + [f"{a} cycles" for a in archs]]
    for s in _sizes(unit):
        rows.append([s] + [table[s, a]["cycles"] if table[s, a]["ok"] else "FAIL" for a in archs])
    for r in rows:
        print("".join(f"{str(c):>22}" for c in r))
    with open(f"compare_{unit}.csv", "w", newline="") as out:
        csv.writer(out).writerows(rows)
    print(f"\n50 MHz clock: time = cycles x 20 ns. Saved compare_{unit}.csv")
