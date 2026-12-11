# Restrições do syn_top (síntese lógica): clock de T ns e a RAM de dados modelada como macro SRAM externa.
# T_ACC e T_SU são hipóteses para uma SRAM de 45 nm; T_VOLTA é medido na síntese com S = 4.
# Hipóteses de timing da SRAM externa (ns)
if {[info exists PERIOD]} { set T $PERIOD } else { set T 10.0 } ;# período do clock
set T_ACC    1.0                                                ;# tempo de acesso da SRAM
set T_SU     0.2                                                ;# setup da SRAM
set T_VOLTA  1.0                                                ;# dmem_rdata -> registrador da CPU (medido: 0,95 ns na síntese de S = 4)

create_clock -name clk -period $T -waveform [list 0 [expr {$T / 2}]] [get_ports clk]
set_clock_transition -rise 0.1 [get_clocks "clk"]
set_clock_transition -fall 0.1 [get_clocks "clk"]
set_clock_uncertainty 0.2 [get_ports clk]

set_false_path -from [get_ports rst]

set_output_delay -clock clk -max $T_SU [get_ports {memb_addr memb_wdata memb_we}]
set_input_delay -clock clk -max $T_ACC [get_ports memb_rdata]

set_output_delay -clock clk -max $T_SU [get_ports {dmem_wdata dmem_we}]

set_output_delay -clock clk -max [expr {$T_ACC + $T_VOLTA}] [get_ports {dmem_addr dmem_mode}]
set_input_delay  -clock clk -max [expr {$T - $T_VOLTA}]   [get_ports dmem_rdata]

set_output_delay -clock clk -max 1 [get_ports irq]

set_input_transition -max 0.20 [get_ports {rst memb_rdata dmem_rdata}]
set_load 0.02 [get_ports {memb_addr memb_wdata memb_we dmem_addr dmem_wdata dmem_we dmem_mode irq}]

