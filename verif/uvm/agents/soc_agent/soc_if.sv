interface soc_if (input logic clk);
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    logic        rst;
    logic        irq;
    logic [31:0] dbus_addr;
    logic [31:0] dbus_wdata;
    logic        dbus_we;
    logic [31:0] dbus_rdata;
    logic        acc_start;
    logic        acc_busy;
    logic        acc_done;
    logic [31:0] acc_klen;
    logic        memb_we;
    logic [31:0] memb_addr;
    logic [31:0] array_size;
    logic [31:0] instr;     // instrução em execução (observação)

    // Backdoor na DMEM (mem[0:4095] de 8 bits little-endian, igual ao tb_dma.v)
    task automatic write_dmem_byte(input logic [11:0] addr, input logic [7:0] data);
        top_tb.dut.u_dmem.mem[addr] = data;
    endtask

    function automatic logic [7:0] read_dmem_byte(input logic [11:0] addr);
        return top_tb.dut.u_dmem.mem[addr];
    endfunction

    task automatic write_dmem_word(input logic [11:0] addr, input logic [31:0] data);
        top_tb.dut.u_dmem.mem[addr + 0] = data[7:0];
        top_tb.dut.u_dmem.mem[addr + 1] = data[15:8];
        top_tb.dut.u_dmem.mem[addr + 2] = data[23:16];
        top_tb.dut.u_dmem.mem[addr + 3] = data[31:24];
    endtask

    function automatic logic [31:0] read_dmem_word(input logic [11:0] addr);
        return {top_tb.dut.u_dmem.mem[addr + 3],
                top_tb.dut.u_dmem.mem[addr + 2],
                top_tb.dut.u_dmem.mem[addr + 1],
                top_tb.dut.u_dmem.mem[addr + 0]};
    endfunction

    // Região de C programada pelo firmware, capturada no barramento da CPU
    // (offsets do DMA: 0x10 ADDR_C, 0x14 DIM_M, 0x18 DIM_N)
    logic [31:0] c_base, c_dim_m, c_dim_n;
    initial begin
        c_base  = '0;
        c_dim_m = '0;
        c_dim_n = '0;
    end
    always @(posedge clk) begin
        if (dbus_we && dbus_addr[16]) begin
            case (dbus_addr[7:0])
                8'h10: c_base  <= dbus_wdata;
                8'h14: c_dim_m <= dbus_wdata;
                8'h18: c_dim_n <= dbus_wdata;
                default: ;
            endcase
        end
    end
    // C ocupa M x N elementos de 4 bytes (int32) a partir de ADDR_C
    wire [31:0] c_end        = c_base + c_dim_m * c_dim_n * 4;
    wire        cpu_writes_c = dbus_we && !dbus_addr[16] &&
                               (dbus_addr >= c_base) && (dbus_addr < c_end);

    // Assertions (SVA - Seção 7.3 do Plano + Bônus de Autonomia do DMA).
    // Falhas viram `uvm_error: entram na contagem de UVM_ERROR e no veredito.
    property p_acc_handshake;
        @(posedge clk) disable iff (rst)
        acc_start |=> acc_busy;
    endproperty
    AST_01_HANDSHAKE: assert property (p_acc_handshake)
        else `uvm_error("SVA", "AST-01 falhou: acc_busy nao subiu apos acc_start")

    property p_acc_done_pulse;
        @(posedge clk) disable iff (rst)
        acc_done |=> !acc_done;
    endproperty
    AST_02_DONE_PULSE: assert property (p_acc_done_pulse)
        else `uvm_error("SVA", "AST-02 falhou: acc_done permaneceu alto por mais de 1 ciclo")

    // Escrita da CPU na memória (não nos registradores do DMA) com o acelerador ocupado
    wire cpu_writes_mem_busy = dbus_we && !dbus_addr[16] && acc_busy;
    property p_cpu_no_write_c;
        @(posedge clk) disable iff (rst)
        cpu_writes_mem_busy |-> !cpu_writes_c;
    endproperty
    AST_03_DMA_AUTONOMY: assert property (p_cpu_no_write_c)
        else `uvm_error("SVA", $sformatf("AST-03 falhou: CPU escreveu em 0x%03h (regiao de C) com o acelerador ocupado", $sampled(dbus_addr)))

    // COV-11: a CPU escreve na memória (porta A) enquanto o acelerador trabalha
    // (o DMA usa a porta B ao mesmo tempo): exercita a AST-03 e o MEM-01
    COV_11_ACESSO_SIMULTANEO: cover property (@(posedge clk) disable iff (rst) cpu_writes_mem_busy);

    // Contador de latência da passagem (para AST-04)
    logic [31:0] lat_cnt, lat_esp;
    always @(posedge clk) begin
        if (acc_start) begin
            lat_cnt <= 0;
            lat_esp <= 1 + acc_klen + 2*(array_size - 1);   // CLEAR + passagem
        end else begin
            lat_cnt <= lat_cnt + 1;
        end
    end

    property p_acc_latency;
        @(posedge clk) disable iff (rst)
        $rose(acc_done) |-> (lat_cnt == lat_esp);
    endproperty
    AST_04_LATENCIA: assert property (p_acc_latency)
    else `uvm_error("SVA", $sformatf("AST-04 falhou: passagem levou %0d ciclos, esperado %0d",
                                     $sampled(lat_cnt), $sampled(lat_esp)))

    property p_dma_write_in_c;
        @(posedge clk) disable iff (rst)
        memb_we |-> ((memb_addr << 2) >= c_base) && ((memb_addr << 2) < c_end);
    endproperty
    AST_05_DMA_SO_EM_C: assert property (p_dma_write_in_c)
        else `uvm_error("SVA", $sformatf("AST-05 falhou: DMA escreveu em 0x%03h, fora de C [0x%03h, 0x%03h)",
                                        memb_addr << 2, c_base, c_end))

    property p_reset_state;
        @(posedge clk)
        rst |-> (!acc_busy && !irq && !memb_we);
    endproperty
    AST_06_RESET: assert property (p_reset_state)
        else `uvm_error("SVA", "AST-06 falhou: acelerador ocupado, irq ou escrita do DMA durante o reset")

    // COV-10: Cobertura das instruções executadas pela CPU (CPU-01).
     // Informativa: peso 0, não entra na meta de 100% (mede os tipos de instrução que o firmware executa).
    covergroup cg_instr @(posedge clk iff !rst);
        option.per_instance = 1;
        option.weight       = 0;
        cp_opcode: coverpoint instr[6:0] {
            bins lui    = {7'b0110111};
            bins auipc  = {7'b0010111};
            bins jal    = {7'b1101111};
            bins jalr   = {7'b1100111};
            bins branch = {7'b1100011};
            bins load   = {7'b0000011};
            bins store  = {7'b0100011};
            bins op_imm = {7'b0010011};   // addi, andi, ori, slli...
            bins op_reg = {7'b0110011};   // add, sub, and, or... (entre registradores)
        }
    endgroup
    cg_instr cov_instr = new();
endinterface