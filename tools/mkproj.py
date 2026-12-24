import glob, sys
defs = sys.argv[1:]
q = ['set_global_assignment -name FAMILY "Cyclone IV E"', 'set_global_assignment -name DEVICE EP4CE22F17C6',
     'set_global_assignment -name TOP_LEVEL_ENTITY jtag_alu_top', 'set_global_assignment -name PROJECT_OUTPUT_DIRECTORY output_files']
q += [f'set_global_assignment -name VERILOG_MACRO "{d}=1"' for d in defs]
q += [f'set_global_assignment -name SYSTEMVERILOG_FILE ../{p}' for p in sorted(glob.glob("rtl/*.sv"))]
q += ['set_global_assignment -name SDC_FILE ../rtl/jtag_alu.sdc', 'set_location_assignment PIN_R8 -to clk',
      'set_instance_assignment -name IO_STANDARD "3.3-V LVTTL" -to clk']
open("quartus/jtag_alu.qsf", "w").write("\n".join(q) + "\n")
open("quartus/jtag_alu.qpf", "w").write('PROJECT_REVISION = "jtag_alu"\n')
