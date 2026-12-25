import os, re, subprocess, sys

VSIM_DIR = os.environ.get("MODELSIM_BIN", r"E:\Lab_5\modelsim_ase\win32aloem")
VLIB = os.path.join(VSIM_DIR, "vlib.exe") if os.path.exists(VSIM_DIR) else "vlib"
VLOG = os.path.join(VSIM_DIR, "vlog.exe") if os.path.exists(VSIM_DIR) else "vlog"
VSIM = os.path.join(VSIM_DIR, "vsim.exe") if os.path.exists(VSIM_DIR) else "vsim"

WAVE_DO = """onerror {resume}
quietly WaveActivateNextPane {} 0

add wave -noupdate -divider {Clock & Register Bus}
add wave -noupdate -color Cyan /tb_alu_full/dut/clk
add wave -noupdate -color Yellow /tb_alu_full/dut/wr_en
add wave -noupdate -radix hexadecimal /tb_alu_full/dut/wr_addr
add wave -noupdate -radix hexadecimal /tb_alu_full/dut/wr_data
add wave -noupdate -radix hexadecimal /tb_alu_full/dut/rd_addr
add wave -noupdate -radix hexadecimal /tb_alu_full/dut/rd_data

add wave -noupdate -divider {Control, Config & Status Registers}
add wave -noupdate -radix hexadecimal /tb_alu_full/dut/ctrl
add wave -noupdate -radix unsigned /tb_alu_full/dut/op
add wave -noupdate -radix unsigned /tb_alu_full/dut/wsel
add wave -noupdate -radix unsigned /tb_alu_full/dut/nsz
add wave -noupdate -color Orange /tb_alu_full/dut/start_p
add wave -noupdate -color Magenta /tb_alu_full/dut/busy
add wave -noupdate -color Green /tb_alu_full/dut/done_lvl
add wave -noupdate -color Red /tb_alu_full/dut/div0_r
add wave -noupdate -radix unsigned /tb_alu_full/dut/cycles

add wave -noupdate -divider {128-bit Operands & 256-bit Result}
add wave -noupdate -radix hexadecimal /tb_alu_full/dut/opa
add wave -noupdate -radix hexadecimal /tb_alu_full/dut/opb
add wave -noupdate -radix hexadecimal /tb_alu_full/dut/result

add wave -noupdate -divider {Unit Handshakes (MUL / DIV / MATMUL)}
add wave -noupdate /tb_alu_full/dut/st_mul
add wave -noupdate /tb_alu_full/dut/d_mul
add wave -noupdate /tb_alu_full/dut/st_div
add wave -noupdate /tb_alu_full/dut/d_div
add wave -noupdate /tb_alu_full/dut/st_mm
add wave -noupdate /tb_alu_full/dut/d_mm

TreeUpdate [SetDefaultTree]
configure wave -namecolwidth 230
configure wave -valuecolwidth 180
configure wave -signalnamewidth 1
configure wave -timelineunits ns
run -all
wave zoom full
"""

def get_active_rtl_and_defines():
    files, defines = [], []
    with open("quartus/jtag_alu.qsf") as f:
        for line in f:
            m = re.search(r"SYSTEMVERILOG_FILE\s+(\.\./rtl/\S+\.sv)", line)
            if m and "jtag_alu_top.sv" not in m.group(1):
                rel = os.path.normpath(os.path.join("quartus", m.group(1)))
                files.append(rel)
                base = os.path.basename(rel)
                if base.startswith("mul_") and base != "mul_stub.sv":
                    defines.append("+define+TEST_MUL")
                elif base.startswith("div_") and base != "div_stub.sv":
                    defines.append("+define+TEST_DIV")
                elif base.startswith("mm_") and base != "mm_stub.sv":
                    defines.append("+define+TEST_MM")
    return files, defines

def main():
    gui_mode = "--gui" in sys.argv
    os.makedirs("sim/work", exist_ok=True)
    rtl_files, defines = get_active_rtl_and_defines()
    print("Compiling RTL:", rtl_files)
    print("Active Tests :", defines)

    subprocess.run([VLIB, "sim/work"], check=True)
    subprocess.run([VLOG, "-sv", "-work", "sim/work"] + defines + rtl_files + ["sim/tb_alu_full.sv"], check=True)

    if gui_mode:
        do_path = os.path.join("sim", "wave.do")
        with open(do_path, "w") as f:
            f.write(WAVE_DO)
        subprocess.run([VSIM, "-lib", "sim/work", "tb_alu_full", "-do", do_path], check=True)
    else:
        subprocess.run([VSIM, "-c", "-lib", "sim/work", "tb_alu_full", "-do", "run -all; quit -f"], check=True)

if __name__ == "__main__":
    main()
