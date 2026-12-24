import argparse
import random
from jtag_driver import FPGAJtagClient, program_sof


def main():
    p = argparse.ArgumentParser(description="Interactive FPGA ALU (8-128b) & MatMul (3x3/5x5/7x7) Demo")
    p.add_argument("--program", action="store_true", help="Program current branch .sof before running")
    p.add_argument("--op", choices=["mul", "div", "matmul"], required=True)
    p.add_argument("--width", type=int, choices=[8, 16, 32, 64, 128], default=64)
    p.add_argument("--a", type=lambda x: int(x, 0), default=0)
    p.add_argument("--b", type=lambda x: int(x, 0), default=0)
    p.add_argument("--dim", type=int, choices=[3, 5, 7], default=7)
    p.add_argument("--mat-a", type=str, default="random", help="Comma-separated ints, 'random', or 'identity'")
    p.add_argument("--mat-b", type=str, default="random", help="Comma-separated ints, 'random', or 'identity'")
    args = p.parse_args()

    if args.program:
        program_sof()

    client = FPGAJtagClient()
    dev_id = client.check_id()
    print(f"Connected to FPGA Core ID: 0x{dev_id:016X}")

    if args.op in ("mul", "div"):
        res, cyc, status = client.run_mul_div(0 if args.op == "mul" else 1, args.a, args.b, width=args.width)
        print(f"\n[FPGA {args.width}-bit {args.op.upper()}]")
        print(f"  A = {args.a} (0x{args.a:X})")
        print(f"  B = {args.b} (0x{args.b:X})")
        if args.op == "div":
            if status & 0x4:
                print("  ERROR: Divide-by-zero flag asserted by hardware!")
            else:
                q = res & ((1 << 128) - 1)
                r = (res >> 128) & ((1 << 128) - 1)
                print(f"  Quotient  = {q} (Expected: {args.a // args.b})")
                print(f"  Remainder = {r} (Expected: {args.a % args.b})")
        else:
            print(f"  Product   = {res} (Expected: {args.a * args.b})")
        print(f"  Latency   = {cyc} clock cycles ({cyc * 20} ns @ 50 MHz)")
    else:
        d = args.dim

        def parse_mat(spec):
            if spec == "identity":
                return [1 if r == c else 0 for r in range(d) for c in range(d)]
            if spec == "random":
                return [random.randint(1, 255) for _ in range(d * d)]
            vals = [int(x.strip()) for x in spec.split(",")]
            assert len(vals) == d * d, f"Expected {d*d} integers for {d}x{d} matrix"
            return vals

        ma, mb = parse_mat(args.mat_a), parse_mat(args.mat_b)
        mc, cyc, _ = client.run_matmul(ma, mb, dim=d)
        ref = [sum(ma[r * d + k] * mb[k * d + c] for k in range(d)) for r in range(d) for c in range(d)]
        print(f"\n[FPGA {d}x{d} MATMUL] Cycles: {cyc} ({cyc * 0.020:.3f} us @ 50 MHz) | Golden Match: {mc == ref}")
        for r in range(d):
            print("  ", [mc[r * d + c] for c in range(d)])


if __name__ == "__main__":
    main()
