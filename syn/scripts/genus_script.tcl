# =============================================================================
#  Síntese lógica do syn_top (CPU + ROM do firmware + DMA + acelerador) no Genus,
#  com a gsclib045 (corner slow). A RAM de dados fica fora (macro SRAM externa).
#
#  Uso (de dentro de syn/work), uma vez por configuração da malha:
#    genus -execute "set ARRAY_SIZE 4" -f ../scripts/genus_script.tcl -log genus_s4.log
#  Relatórios, netlist e .sdc final em syn/reports/s<ARRAY_SIZE>/
# =============================================================================

if {![info exists ARRAY_SIZE]} { set ARRAY_SIZE 4 }
if {![info exists PERIOD]} { set PERIOD 10 }
set LIB_DIR ../lib
set RTL_DIR ../../rtl
set REP_DIR ../reports/s${ARRAY_SIZE}_T${PERIOD}
file mkdir $REP_DIR

read_libs $LIB_DIR/slow_vdd1v0_basicCells.lib
# CPU
read_hdl $RTL_DIR/cpu/adder.v
read_hdl $RTL_DIR/cpu/alu.v
read_hdl $RTL_DIR/cpu/control.v
read_hdl $RTL_DIR/cpu/extend_imm.v
read_hdl $RTL_DIR/cpu/mux2.v
read_hdl $RTL_DIR/cpu/mux4.v
read_hdl $RTL_DIR/cpu/pc.v
read_hdl $RTL_DIR/cpu/regfile.v
read_hdl $RTL_DIR/cpu/riscv_top.v
# Memoria de instrucoes
read_hdl ../rtl/imem_rom.v
# DMA
read_hdl $RTL_DIR/dma/dma.v
# Acelerador
read_hdl $RTL_DIR/accel/mac.v
read_hdl $RTL_DIR/accel/skew.v
read_hdl $RTL_DIR/accel/systolic_array.v
read_hdl $RTL_DIR/accel/accel_top.v
# Top
read_hdl ../rtl/syn_top.v


elaborate syn_top -parameters [list [list ARRAY_SIZE $ARRAY_SIZE]]
check_design -unresolved
# A ROM não pode especializar a CPU: as constantes do firmware não atravessam a imem
set_db [get_db modules *imem*] .boundary_opto strict_no
read_sdc ../constraints/syn_top.sdc

set_db / .syn_generic_effort medium
set_db / .syn_map_effort     medium
set_db / .syn_opt_effort     medium
set_db / .auto_ungroup       none

# Tempo de cada etapa, para registrar quanto a síntese demora
set t0 [clock seconds]
syn_generic
set t1 [clock seconds]
syn_map
set t2 [clock seconds]
syn_opt
set t3 [clock seconds]

report_area                                 > $REP_DIR/report_area.rpt
report_area -depth 3                        > $REP_DIR/report_area_depth_3.rpt
report_gates                                > $REP_DIR/report_gates.rpt
report_timing                               > $REP_DIR/report_timing.rpt
report_timing -max_paths 10                 > $REP_DIR/report_timing_max_paths_10.rpt
report_timing -to   [get_ports dmem_addr*]  > $REP_DIR/report_timing_to_dmem_addr.rpt
report_timing -from [get_ports dmem_rdata*] > $REP_DIR/report_timing_from_dmem_rdata.rpt
report_timing -from [all_registers] -to [all_registers] -max_paths 10 > $REP_DIR/report_timing_reg2reg.rpt
report_timing -to [get_cells -hierarchical acc_reg*] -max_paths 5 > $REP_DIR/report_timing_mac.rpt
report_timing -to [get_ports memb_wdata*]            -max_paths 5 > $REP_DIR/report_timing_leitura_c.rpt
report_timing_summary                       > $REP_DIR/summary.rpt
report_qor                                  > $REP_DIR/report_qor.rpt
report_power                                > $REP_DIR/report_power.rpt

write_db -to_file $REP_DIR/design.db
write_hdl > $REP_DIR/design_syn.v
write_sdc > $REP_DIR/design_syn.sdc

set f [open $REP_DIR/tempo_sintese.txt w]
puts $f "PERIOD:        ${PERIOD} ns"
puts $f "ARRAY_SIZE:    ${ARRAY_SIZE}"
puts $f "syn_generic:   [expr {$t1 - $t0}] s"
puts $f "syn_map:       [expr {$t2 - $t1}] s"
puts $f "syn_opt:       [expr {$t3 - $t2}] s"
puts $f "total:         [expr {$t3 - $t0}] s"
close $f

exit
