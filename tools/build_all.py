"""Compile every branch once, commit its .sof + reports, and tag it. Needs a clean work tree."""
import os, subprocess
SH = os.environ.get("QUARTUS_SH", r"E:\Quartus_23\quartus\bin64\quartus_sh.exe")
TAGS = {"main": "v1.0-integrated", "feat/multiplier": "v1.0-multiplier",
        "feat/divider": "v1.0-divider", "feat/matmul": "v1.0-matmul"}
def run(*a, **k): subprocess.run(a, check=True, **k)
for branch, tag in TAGS.items():
    run("git", "checkout", branch)
    run(SH, "--flow", "compile", "jtag_alu", cwd="quartus")
    run("git", "checkout", "--", "quartus/jtag_alu.qsf")  # Quartus rewrites it
    out = "quartus/output_files/jtag_alu"
    run("git", "add", "-f", out + ".sof", out + ".fit.summary", out + ".fit.rpt", out + ".sta.rpt")
    run("git", "commit", "--allow-empty", "-m", f"build: bitstream and reports for {branch}")
    run("git", "tag", "-f", "-a", tag, "-m", tag)
run("git", "checkout", "main")
