"""Program the DE0-Nano with the committed .sof of the current branch."""
import os, subprocess
PGM = os.environ.get("QUARTUS_PGM", r"E:\Quartus_23\quartus\bin64\quartus_pgm.exe")
sof = os.path.join(os.path.dirname(__file__), "..", "quartus", "output_files", "jtag_alu.sof")
subprocess.run([PGM, "-m", "jtag", "-o", "p;" + os.path.abspath(sof)], check=True)
