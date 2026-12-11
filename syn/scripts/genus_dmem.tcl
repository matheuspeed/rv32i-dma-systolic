# =============================================================================
#  Experimento: síntese isolada da memória de dados (rtl/mem/dmem_dp.v, 4 KB)
#  com a gsclib045, para comparar o custo de implementar a RAM com flip-flops.
#
#  Uso (de dentro de syn/work):
#    genus -execute "set DMEM_KB 1" -f ../scripts/genus_dmem.tcl -log genus_dmem_1k.log
#  DMEM_KB = 4 usa a memória do projeto (rtl/mem/dmem_dp.v); 1 e 2 usam as cópias
#  reduzidas em syn/exp/ (a de 4 KB excede a memória do WSL com 16 GB de RAM).
#  Relatórios em syn/reports/dmem_<DMEM_KB>k/
# =============================================================================
if {![info exists DMEM_KB]} { set DMEM_KB 4 }
set LIB_DIR ../lib
set RTL_DIR ../../rtl
set REP_DIR ../reports/dmem_${DMEM_KB}k
file mkdir $REP_DIR

read_libs $LIB_DIR/slow_vdd1v0_basicCells.lib
if {$DMEM_KB == 4} {
    read_hdl $RTL_DIR/mem/dmem_dp.v
} else {
    read_hdl ../exp/dmem_dp_${DMEM_KB}k.v
}
elaborate dmem_dp
check_design -unresolved
read_sdc ../constraints/dmem.sdc

set_db / .syn_generic_effort medium
set_db / .syn_map_effort     medium
set_db / .syn_opt_effort     medium

# Tempo de cada etapa, para registrar quanto a síntese da RAM demora
set t0 [clock seconds]
syn_generic
set t1 [clock seconds]
syn_map
set t2 [clock seconds]
syn_opt
set t3 [clock seconds]

report_area                > $REP_DIR/report_area.rpt
report_gates               > $REP_DIR/report_gates.rpt
report_timing              > $REP_DIR/report_timing.rpt
report_timing_summary      > $REP_DIR/summary.rpt
report_qor                 > $REP_DIR/report_qor.rpt
report_power               > $REP_DIR/report_power.rpt

set f [open $REP_DIR/tempo_sintese.txt w]
puts $f "memoria:     ${DMEM_KB} KB"
puts $f "syn_generic: [expr {$t1 - $t0}] s"
puts $f "syn_map:     [expr {$t2 - $t1}] s"
puts $f "syn_opt:     [expr {$t3 - $t2}] s"
puts $f "total:       [expr {$t3 - $t0}] s"
close $f

exit
