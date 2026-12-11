# Experimento: memória de dados isolada (dmem_dp), clock de 10 ns (100 MHz)
create_clock -name clk -period 10 -waveform {0 5} [get_ports clk]
set_clock_transition 0.1 [get_clocks clk]
set_clock_uncertainty 0.2 [get_clocks clk]

# Entradas vindas de registradores/lógica do resto do sistema
set_input_delay  -clock clk -max 1.0 [get_ports {a wd we mode memb_addr memb_wdata memb_we}]
set_input_transition -max 0.2        [get_ports {a wd we mode memb_addr memb_wdata memb_we}]

# Saídas: rd é a leitura assíncrona da CPU (segue para a lógica da CPU);
# memb_rdata é registrada (porta B, DMA)
set_output_delay -clock clk -max 1.0 [get_ports {rd memb_rdata}]
set_load 0.02 [get_ports {rd memb_rdata}]
