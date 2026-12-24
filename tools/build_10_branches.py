import os
import subprocess

QUARTUS_SH = os.environ.get("QUARTUS_SH", r"E:\Quartus_23\quartus\bin64\quartus_sh.exe")
if not os.path.exists(QUARTUS_SH):
    QUARTUS_SH = "quartus_sh"

BRANCH_FILES = {
    "impl/mul-shiftadd":  ["../rtl/mul_shiftadd.sv",  "../rtl/div_stub.sv",      "../rtl/mm_stub.sv"],
    "impl/mul-booth4":    ["../rtl/mul_booth4.sv",    "../rtl/div_stub.sv",      "../rtl/mm_stub.sv"],
    "impl/mul-csa16":     ["../rtl/mul_csa16.sv",     "../rtl/div_stub.sv",      "../rtl/mm_stub.sv"],
    "impl/div-restoring": ["../rtl/mul_stub.sv",      "../rtl/div_restoring.sv", "../rtl/mm_stub.sv"],
    "impl/div-nonrest":   ["../rtl/mul_stub.sv",      "../rtl/div_nonrest.sv",   "../rtl/mm_stub.sv"],
    "impl/div-radix4":    ["../rtl/mul_stub.sv",      "../rtl/div_radix4.sv",    "../rtl/mm_stub.sv"],
    "impl/mm-rowpar":     ["../rtl/mul_stub.sv",      "../rtl/div_stub.sv",      "../rtl/mm_rowpar.sv", "../rtl/umul8.sv"],
    "impl/mm-serial":     ["../rtl/mul_stub.sv",      "../rtl/div_stub.sv",      "../rtl/mm_serial.sv", "../rtl/umul8.sv"],
    "impl/mm-vector":     ["../rtl/mul_stub.sv",      "../rtl/div_stub.sv",      "../rtl/mm_vector.sv", "../rtl/umul8.sv"],
    "main":               ["../rtl/mul_csa16.sv",     "../rtl/div_radix4.sv",    "../rtl/mm_vector.sv", "../rtl/umul8.sv"],
}


def run(cmd, cwd=None):
    print(f"> {' '.join(cmd)}")
    subprocess.run(cmd, cwd=cwd, check=True)


def write_qsf(unit_files):
    qsf_path = os.path.join("quartus", "jtag_alu.qsf")
    lines = [
        'set_global_assignment -name FAMILY "Cyclone IV E"\n',
        'set_global_assignment -name DEVICE EP4CE22F17C6\n',
        'set_global_assignment -name TOP_LEVEL_ENTITY jtag_alu_top\n',
        'set_global_assignment -name PROJECT_OUTPUT_DIRECTORY output_files\n',
        'set_global_assignment -name NUM_PARALLEL_PROCESSORS ALL\n',
        'set_location_assignment PIN_R8 -to clk\n',
        'set_instance_assignment -name IO_STANDARD "3.3-V LVTTL" -to clk\n',
        'set_global_assignment -name SYSTEMVERILOG_FILE ../rtl/jtag_alu_top.sv\n',
        'set_global_assignment -name SYSTEMVERILOG_FILE ../rtl/alu_core.sv\n',
        'set_global_assignment -name SDC_FILE ../rtl/jtag_alu.sdc\n',
    ]
    for uf in unit_files:
        lines.append(f'set_global_assignment -name SYSTEMVERILOG_FILE {uf}\n')
    with open(qsf_path, "w", encoding="ascii") as f:
        f.writelines(lines)


def main():
    run(["git", "add", "."])
    subprocess.run(["git", "commit", "-m", "Base modular 9-variant RTL from source files"], check=False)

    for branch, unit_files in BRANCH_FILES.items():
        print(f"\n================ BUILDING BRANCH: {branch} ================")
        if branch != "main":
            subprocess.run(["git", "checkout", "-B", branch, "main"], check=True)
        else:
            run(["git", "checkout", "main"])

        write_qsf(unit_files)
        run([QUARTUS_SH, "--flow", "compile", "jtag_alu"], cwd="quartus")
        run([
            "git", "add", "-f",
            "quartus/jtag_alu.qsf",
            "quartus/output_files/jtag_alu.sof",
            "quartus/output_files/jtag_alu.map.rpt",
            "quartus/output_files/jtag_alu.flow.rpt",
            "quartus/output_files/jtag_alu.sta.summary",
        ])
        run(["git", "commit", "-m", f"Compile {branch} with {unit_files}"])
        run(["git", "tag", "-f", f"v-{branch.replace('/', '-')}"])
        run(["git", "checkout", "main"])

    print("\nAll 10 branches compiled cleanly!")


if __name__ == "__main__":
    main()
