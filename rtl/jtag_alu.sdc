create_clock -name clk -period 20.000 [get_ports clk]
derive_pll_clocks
derive_clock_uncertainty
# JTAG TCK is asynchronous to the 50 MHz clock; crossings use the toggle handshake
create_clock -name altera_reserved_tck -period 100.000 [get_ports altera_reserved_tck]
set_clock_groups -asynchronous -group {clk} -group {altera_reserved_tck}
