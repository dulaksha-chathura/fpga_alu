"""
Host driver for the DE0-Nano JTAG ALU (multiplier / divider / matrix multiplier).

HOW TO USE: edit the "USER SETTINGS" block below, then run:   python fpga_alu.py
Every run launches quartus_stp ONCE and does all work inside that single session.
"""
import os
import random
import subprocess
import sys

# =============================================================================
#                               USER SETTINGS
# =============================================================================
QUARTUS_STP = os.environ.get("QUARTUS_STP", r"E:\Quartus_23\quartus\bin64\quartus_stp.exe")

MODE = "mul"            # "mul" | "div" | "matmul" | "sweep" (all archs x widths, random data) | "id"

# ---- multiplier / divider settings ----
WIDTH = 32              # 8, 16, 32, 64 or 128
MUL_ARCH = "booth4"     # "shiftadd" | "booth4" | "csa16"
DIV_ARCH = "radix4"     # "restoring" | "nonrestoring" | "radix4"
OPERAND_A = 123456789   # dividend for div
OPERAND_B = 987654321   # divisor for div

# ---- matrix settings (elements are 0..255; size 3, 5 or 7) ----
MAT_ARCH = "rowparallel"      # "serialmac" | "vector" | "rowparallel"
MATRIX_A = [[1, 2, 3],
            [4, 5, 6],
            [7, 8, 9]]
MATRIX_B = [[9, 8, 7],
            [6, 5, 4],
            [3, 2, 1]]

CLOCK_HZ = 50_000_000   # used only to convert cycles into nanoseconds
# =============================================================================

MUL_ARCHS = {"shiftadd": 0, "booth4": 1, "csa16": 2}
DIV_ARCHS = {"restoring": 0, "nonrestoring": 1, "radix4": 2}
MAT_ARCHS = {"rowparallel": 0, "serialmac": 1, "vector": 2}
WIDTHS = {8: 0, 16: 1, 32: 2, 64: 3, 128: 4}
SIZES = {3: 0, 5: 1, 7: 2}
OP_MUL, OP_DIV, OP_MM = 0, 1, 2

# register addresses (must match alu_core.sv)
R_ID, R_CTRL, R_STATUS, R_CYCLES = 0x00, 0x01, 0x02, 0x03
R_OPA_LO, R_OPA_HI, R_OPB_LO, R_OPB_HI = 0x10, 0x11, 0x12, 0x13
R_RES0 = 0x14
R_MATA, R_MATB, R_MATC = 0x20, 0x30, 0x40
MASK64 = (1 << 64) - 1

TCL_HEADER = r"""
set hw  [lindex [get_hardware_names] 0]
set dev [lindex [get_device_names -hardware_name $hw] 0]
puts "USING_HW:$hw"
puts "USING_DEV:$dev"
open_device -hardware_name $hw -device_name $dev
device_lock -timeout 10000

proc vir {v} {
    device_virtual_ir_shift -instance_index 0 -ir_value $v -no_captured_ir_value
}
# write a 64-bit hex word to register addr  (IR bit7 = 1 means write)
proc wr {addr hex} {
    vir [expr {128 + $addr}]
    device_virtual_dr_shift -instance_index 0 -length 64 -dr_value $hex -value_in_hex -no_captured_dr_value
}
# read a 64-bit register (IR bit7 = 0 means read; the zeros shifted in are ignored)
proc rd {addr} {
    vir $addr
    return [device_virtual_dr_shift -instance_index 0 -length 64 -dr_value 0000000000000000 -value_in_hex]
}
proc wait_done {} {
    for {set t 0} {$t < 5000} {incr t} {
        set st [rd 2]
        scan [string index $st end] %x d
        if {$d & 2} { return 1 }
    }
    return 0
}
"""
TCL_FOOTER = "\ncatch {device_unlock}\ncatch {close_device}\n"


# ------------------------------------------------------------------ helpers
def hex64(x):
    return f"{x & MASK64:016x}"


def to_int(s):
    s = s.strip()
    if len(s) == 64 and set(s) <= {"0", "1"}:
        return int(s, 2)
    return int(s, 16)


def ctrl_word(op, wsel=0, ssel=0, arch=0, start=True):
    return op | (wsel << 2) | (ssel << 5) | (arch << 8) | ((1 << 16) if start else 0)


# ------------------------------------------------------------------ job builders
class Job:
    """One operation: list of Tcl lines + a function that decodes the reply."""
    def __init__(self, name, tcl, decode):
        self.name, self.tcl, self.decode = name, tcl, decode


def _collect_tcl(idx, words):
    """Tcl that waits for done, then prints STATUS, CYCLES and `words` result words."""
    t = [f'set ok [wait_done]',
         f'puts "R:{idx}:ok:$ok"',
         f'puts "R:{idx}:status:[rd {R_STATUS}]"',
         f'puts "R:{idx}:cycles:[rd {R_CYCLES}]"']
    for w in range(words):
        t.append(f'puts "R:{idx}:res{w}:[rd {R_RES0 + w}]"')
    return t


def job_mul(idx, a, b, width, arch_name):
    wsel, arch = WIDTHS[width], MUL_ARCHS[arch_name]
    mask = (1 << width) - 1
    a &= mask
    b &= mask
    t = [f"wr {R_OPA_LO} {hex64(a)}", f"wr {R_OPA_HI} {hex64(a >> 64)}",
         f"wr {R_OPB_LO} {hex64(b)}", f"wr {R_OPB_HI} {hex64(b >> 64)}",
         f"wr {R_CTRL} {hex64(ctrl_word(OP_MUL, wsel, 0, arch))}"]
    t += _collect_tcl(idx, 4)

    def decode(r):
        prod = sum(r[f"res{w}"] << (64 * w) for w in range(4))
        return {"op": "mul", "arch": arch_name, "width": width, "a": a, "b": b,
                "result": prod, "expected": a * b, "ok": prod == a * b,
                "cycles": r["cycles"], "hw_done": r["ok"] == 1}
    return Job(f"mul-{arch_name}-{width}", t, decode)


def job_div(idx, a, b, width, arch_name):
    wsel, arch = WIDTHS[width], DIV_ARCHS[arch_name]
    mask = (1 << width) - 1
    a &= mask
    b &= mask
    t = [f"wr {R_OPA_LO} {hex64(a)}", f"wr {R_OPA_HI} {hex64(a >> 64)}",
         f"wr {R_OPB_LO} {hex64(b)}", f"wr {R_OPB_HI} {hex64(b >> 64)}",
         f"wr {R_CTRL} {hex64(ctrl_word(OP_DIV, wsel, 0, arch))}"]
    t += _collect_tcl(idx, 4)

    def decode(r):
        res = sum(r[f"res{w}"] << (64 * w) for w in range(4))
        q, rem = res & ((1 << 128) - 1), res >> 128
        if b == 0:
            eq, er = mask, a            # hardware convention for divide-by-zero
        else:
            eq, er = a // b, a % b
        return {"op": "div", "arch": arch_name, "width": width, "a": a, "b": b,
                "quotient": q, "remainder": rem, "expected": (eq, er),
                "ok": (q, rem) == (eq, er), "div0": bool(r["status"] & 4),
                "cycles": r["cycles"], "hw_done": r["ok"] == 1}
    return Job(f"div-{arch_name}-{width}", t, decode)


def _pad7(m):
    n = len(m)
    if n not in SIZES or any(len(row) != n for row in m):
        raise ValueError("matrix must be square, size 3, 5 or 7")
    flat = [0] * 49
    for i in range(n):
        for j in range(n):
            v = m[i][j]
            if not 0 <= v <= 255:
                raise ValueError("matrix elements must be 0..255")
            flat[i * 7 + j] = v
    return flat


def job_matmul(idx, A, B, arch_name):
    n = len(A)
    fa, fb = _pad7(A), _pad7(B)
    t = []
    for base, flat in ((R_MATA, fa), (R_MATB, fb)):
        for w in range(7):
            word = 0
            for e in range(8):
                if w * 8 + e < 49:
                    word |= flat[w * 8 + e] << (8 * e)
            t.append(f"wr {base + w} {hex64(word)}")
    t.append(f"wr {R_CTRL} {hex64(ctrl_word(OP_MM, 0, SIZES[n], MAT_ARCHS[arch_name]))}")
    t += [f'set ok [wait_done]', f'puts "R:{idx}:ok:$ok"',
          f'puts "R:{idx}:status:[rd {R_STATUS}]"', f'puts "R:{idx}:cycles:[rd {R_CYCLES}]"']
    for w in range(25):
        t.append(f'puts "R:{idx}:c{w}:[rd {R_MATC + w}]"')

    def decode(r):
        flat = []
        for w in range(25):
            flat += [r[f"c{w}"] & 0xFFFFFFFF, r[f"c{w}"] >> 32]
        C = [[flat[i * 7 + j] for j in range(n)] for i in range(n)]
        E = [[sum(A[i][k] * B[k][j] for k in range(n)) for j in range(n)] for i in range(n)]
        return {"op": "matmul", "arch": arch_name, "size": n, "result": C, "expected": E,
                "ok": C == E, "cycles": r["cycles"], "hw_done": r["ok"] == 1}
    return Job(f"matmul-{arch_name}-{n}x{n}", t, decode)


# ------------------------------------------------------------------ runner
def run_jobs(jobs, check_id=True):
    tcl = [TCL_HEADER]
    if check_id:
        tcl.append(f'puts "ID:[rd {R_ID}]"')
    for j in jobs:
        tcl += j.tcl
    tcl.append(TCL_FOOTER)
    fname = "temp_alu_batch.tcl"
    with open(fname, "w") as f:
        f.write("\n".join(tcl))
    try:
        # check=False: quartus_stp may crash on exit even when the Tcl succeeded
        proc = subprocess.run([QUARTUS_STP, "-t", fname], capture_output=True, text=True, check=False)
    finally:
        if os.path.exists(fname):
            os.remove(fname)

    rows, dev_id = {}, None
    for line in proc.stdout.splitlines():
        line = line.strip()
        if line.startswith("USING_"):
            print("   ", line)
        elif line.startswith("ID:"):
            dev_id = to_int(line[3:])
        elif line.startswith("R:"):
            _, idx, key, val = line.split(":", 3)
            rows.setdefault(int(idx), {})[key] = to_int(val) if key != "ok" else int(val)

    if check_id and dev_id != 0xC0DEA1B200000001:
        print("--- QUARTUS STP OUTPUT ---\n", proc.stdout, "\n", proc.stderr)
        raise RuntimeError(
            f"Wrong/missing design ID ({dev_id}). Is jtag_alu_top programmed on the board "
            "and is the USB-Blaster free (close Programmer / Signal Tap)?")
    out = []
    for i, j in enumerate(jobs):
        if i not in rows:
            print(proc.stdout, proc.stderr)
            raise RuntimeError(f"No reply for job {j.name}")
        out.append(j.decode(rows[i]))
    return out


# ------------------------------------------------------------------ pretty printing
def ns(cycles):
    return cycles * 1e9 / CLOCK_HZ


def show(res):
    status = "PASS" if res["ok"] and res["hw_done"] else "FAIL"
    if res["op"] == "mul":
        print(f"[{status}] {res['width']}-bit multiply, arch={res['arch']}")
        print(f"   A = {res['a']}\n   B = {res['b']}")
        print(f"   A*B (FPGA)     = {res['result']}\n   A*B (expected) = {res['expected']}")
    elif res["op"] == "div":
        print(f"[{status}] {res['width']}-bit divide, arch={res['arch']}")
        print(f"   A = {res['a']}\n   B = {res['b']}")
        if res["div0"]:
            print("   DIVIDE BY ZERO flagged by hardware")
        print(f"   quotient  = {res['quotient']}   remainder = {res['remainder']}")
        print(f"   expected  = {res['expected'][0]}   remainder = {res['expected'][1]}")
    else:
        n = res["size"]
        print(f"[{status}] {n}x{n} matrix multiply, arch={res['arch']}")
        print("   C (FPGA):")
        for row in res["result"]:
            print("     ", row)
        if not res["ok"]:
            print("   C (expected):")
            for row in res["expected"]:
                print("     ", row)
    print(f"   latency: {res['cycles']} clock cycles = {ns(res['cycles']):.0f} ns at {CLOCK_HZ/1e6:.0f} MHz")


def sweep():
    jobs, idx = [], 0
    rnd = random.Random(1)
    for width in WIDTHS:
        a, b = rnd.getrandbits(width) | 1, rnd.getrandbits(width) | 1
        for arch in MUL_ARCHS:
            jobs.append(job_mul(idx, a, b, width, arch)); idx += 1
        for arch in DIV_ARCHS:
            jobs.append(job_div(idx, a, b, width, arch)); idx += 1
    for n in SIZES:
        A = [[rnd.randint(0, 255) for _ in range(n)] for _ in range(n)]
        B = [[rnd.randint(0, 255) for _ in range(n)] for _ in range(n)]
        for arch in MAT_ARCHS:
            jobs.append(job_matmul(idx, A, B, arch)); idx += 1
    results = run_jobs(jobs)
    print(f"\n{'unit':<34}{'cycles':>8}{'ns @50MHz':>12}  result")
    for j, r in zip(jobs, results):
        print(f"{j.name:<34}{r['cycles']:>8}{ns(r['cycles']):>12.0f}  {'PASS' if r['ok'] else 'FAIL'}")
    bad = [j.name for j, r in zip(jobs, results) if not r["ok"]]
    print("\nAll passed." if not bad else f"\nFAILED: {bad}")


def main():
    if MODE == "id":
        run_jobs([])
        print("Design ID OK - FPGA is programmed and reachable.")
    elif MODE == "mul":
        show(run_jobs([job_mul(0, OPERAND_A, OPERAND_B, WIDTH, MUL_ARCH)])[0])
    elif MODE == "div":
        show(run_jobs([job_div(0, OPERAND_A, OPERAND_B, WIDTH, DIV_ARCH)])[0])
    elif MODE == "matmul":
        show(run_jobs([job_matmul(0, MATRIX_A, MATRIX_B, MAT_ARCH)])[0])
    elif MODE == "sweep":
        sweep()
    else:
        sys.exit(f"Unknown MODE {MODE!r}")


if __name__ == "__main__":
    main()