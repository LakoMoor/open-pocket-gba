create_clock -name sys_clk -period 37.037 [get_ports sys_clk]
create_clock -name pixel_clk -period 37.037 [get_nets gba.cpu.clk]
create_clock -name clk_p5 -period 7.407 [get_nets clk_p5]
