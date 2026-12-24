from jtag_driver import FPGAJtagClient

# ==============================================================================
# EDIT YOUR CUSTOM DEMO INPUTS HERE
# ==============================================================================
OPERATION = "mul"         # Options: "mul", "div", "matmul"

# --- For Multiplier / Divider ---
WIDTH     = 32            # Options: 8, 16, 32, 64, 128
A         = 125000        # First operand (decimal or 0x hex)
B         = 48000         # Second operand (decimal or 0x hex)

# --- For Matrix Multiplier ---
DIM       = 3             # Options: 3 (3x3), 5 (5x5), 7 (7x7)
MAT_A = [                 # Must have DIM x DIM integers (9, 25, or 49)
    1, 2, 3,
    4, 5, 6,
    7, 8, 9,
]
MAT_B = [
    9, 8, 7,
    6, 5, 4,
    3, 2, 1,
]
# ==============================================================================

def main():
    client = FPGAJtagClient()
    dev_id = client.check_id()
    print(f"\n[Connected] FPGA Core ID: 0x{dev_id:016X}")

    if OPERATION in ("mul", "div"):
        op_code = 0 if OPERATION == "mul" else 1
        res, cyc, status = client.run_mul_div(op_code, A, B, width=WIDTH)
        print(f"Operation : {WIDTH}-bit {OPERATION.upper()}")
        print(f"Inputs    : A = {A} | B = {B}")
        if OPERATION == "div":
            if status & 0x4:
                print("Result    : ERROR (Divide-by-zero flag asserted!)")
            else:
                q = res & ((1 << 128) - 1)
                r = (res >> 128) & ((1 << 128) - 1)
                print(f"Result    : Quotient = {q}, Remainder = {r}")
                print(f"Expected  : Quotient = {A // B}, Remainder = {A % B}")
        else:
            print(f"Result    : {res}")
            print(f"Expected  : {A * B}")
        print(f"Latency   : {cyc} clock cycles ({cyc * 20} ns @ 50 MHz)\n")

    elif OPERATION == "matmul":
        assert len(MAT_A) == DIM * DIM and len(MAT_B) == DIM * DIM, f"Matrices must have {DIM*DIM} elements!"
        mc, cyc, _ = client.run_matmul(MAT_A, MAT_B, dim=DIM)
        ref = [sum(MAT_A[r*DIM + k] * MAT_B[k*DIM + c] for k in range(DIM)) for r in range(DIM) for c in range(DIM)]
        print(f"Operation : {DIM}x{DIM} Matrix Multiplication")
        print(f"Latency   : {cyc} clock cycles ({cyc * 0.020:.3f} us @ 50 MHz) | Verified: {mc == ref}")
        print("Output Matrix C:")
        for r in range(DIM):
            print("  ", [mc[r*DIM + c] for c in range(DIM)])
        print()

if __name__ == "__main__":
    main()