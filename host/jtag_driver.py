import os
import subprocess
import tempfile

QUARTUS_PGM = os.environ.get("QUARTUS_PGM", r"E:\Quartus_23\quartus\bin64\quartus_pgm.exe")
QUARTUS_STP = os.environ.get("QUARTUS_STP", r"E:\Quartus_23\quartus\bin64\quartus_stp.exe")

WIDTH_MAP = {8: 0, 16: 1, 32: 2, 64: 3, 128: 4}
DIM_MAP   = {3: 0, 5: 1, 7: 2}


def program_sof(sof_path="quartus/output_files/jtag_alu.sof"):
    subprocess.run([QUARTUS_PGM, "-m", "jtag", "-o", f"p;{sof_path}"], check=True)


class FPGAJtagClient:
    def _exec_tcl(self, ops):
        tcl = [
            'set usb [lindex [get_hardware_names] 0]',
            'set dev [lindex [get_device_names -hardware_name $usb] 0]',
            'open_device -hardware_name $usb -device_name $dev',
            'device_lock -timeout 5000',
        ]
        for kind, addr, val in ops:
            if kind == "W":
                ir = 0x80 | (addr & 0x7F)
                tcl.append(f'device_virtual_ir_shift -instance_index 0 -ir_value {ir} -no_captured_ir_value')
                tcl.append(f'device_virtual_dr_shift -instance_index 0 -length 64 -dr_value {val:016X} -value_in_hex -no_captured_dr_value')
            else:
                ir = addr & 0x7F
                tcl.append(f'device_virtual_ir_shift -instance_index 0 -ir_value {ir} -no_captured_ir_value')
                tcl.append('set r [device_virtual_dr_shift -instance_index 0 -length 64 -dr_value 0000000000000000 -value_in_hex]')
                tcl.append('puts "RD:$r"')
        tcl.extend(['device_unlock', 'close_device'])

        with tempfile.NamedTemporaryFile("w", suffix=".tcl", delete=False) as tf:
            tf.write("\n".join(tcl))
            tcl_path = tf.name

        try:
            out = subprocess.check_output([QUARTUS_STP, "-t", tcl_path], text=True)
            return [int(line.split("RD:")[1].strip(), 16) for line in out.splitlines() if line.startswith("RD:")]
        finally:
            os.remove(tcl_path)

    def check_id(self):
        return self._exec_tcl([("R", 0x00, 0)])[0]

    def run_mul_div(self, op, a, b, width=128):
        # op: 0=MUL, 1=DIV
        wsel = WIDTH_MAP[width]
        mask = (1 << width) - 1
        a &= mask
        b &= mask
        ctrl = (1 << 16) | (wsel << 2) | (op & 0x3)

        ops = [
            ("W", 0x01, 1 << 31),                 # soft reset
            ("W", 0x10, a & 0xFFFFFFFFFFFFFFFF),
            ("W", 0x11, (a >> 64) & 0xFFFFFFFFFFFFFFFF),
            ("W", 0x12, b & 0xFFFFFFFFFFFFFFFF),
            ("W", 0x13, (b >> 64) & 0xFFFFFFFFFFFFFFFF),
            ("W", 0x01, ctrl),                    # start
            ("R", 0x02, 0),                       # status
            ("R", 0x03, 0),                       # cycles
            ("R", 0x14, 0), ("R", 0x15, 0), ("R", 0x16, 0), ("R", 0x17, 0),
        ]
        rds = self._exec_tcl(ops)
        status, cycles = rds[0], rds[1]
        res = rds[2] | (rds[3] << 64) | (rds[4] << 128) | (rds[5] << 192)
        return res, cycles, status

    def run_matmul(self, mat_a, mat_b, dim=7):
        ssel = DIM_MAP[dim]
        # Pad into fixed 7x7 layout (index = row*7 + col) as required by matmul7
        grid_a = [0] * 49
        grid_b = [0] * 49
        for r in range(dim):
            for c in range(dim):
                grid_a[r * 7 + c] = mat_a[r * dim + c] & 0xFF
                grid_b[r * 7 + c] = mat_b[r * dim + c] & 0xFF

        ops = [("W", 0x01, 1 << 31)]
        for w in range(7):
            wa = sum((grid_a[w * 8 + e] << (8 * e)) for e in range(8) if (w * 8 + e) < 49)
            wb = sum((grid_b[w * 8 + e] << (8 * e)) for e in range(8) if (w * 8 + e) < 49)
            ops.append(("W", 0x20 + w, wa))
            ops.append(("W", 0x30 + w, wb))

        ctrl = (1 << 16) | (ssel << 5) | 2
        ops.append(("W", 0x01, ctrl))
        ops.append(("R", 0x02, 0))
        ops.append(("R", 0x03, 0))
        for rw in range(25):
            ops.append(("R", 0x40 + rw, 0))

        rds = self._exec_tcl(ops)
        status, cycles = rds[0], rds[1]
        flat_c = []
        for word in rds[2:]:
            flat_c.append(word & 0xFFFFFFFF)
            flat_c.append((word >> 32) & 0xFFFFFFFF)
        out_c = [flat_c[r * 7 + c] for r in range(dim) for c in range(dim)]
        return out_c, cycles, status
