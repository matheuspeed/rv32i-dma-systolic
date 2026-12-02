# =============================================================================
#  Firmware genérico: configura o DMA a partir de uma tabela na memória de dados,
#  dispara a multiplicação, espera o fim e grava um relatório para o testbench.
#
#  Entradas (escritas pelo testbench):
#    0x000 ADDR_A   0x004 ADDR_B   0x008 ADDR_C
#    0x00C M        0x010 N        0x014 K        0x018 IRQ_EN (0 ou 1)
#    0x020 RESTART  (1 = escreve START de novo com o DMA ocupado; deve ser ignorado)
#
#  Saídas (escritas pelo firmware):
#    0x024 STATUS antes da configuração     0x028 CYCLES antes da configuração
#    0x02C..0x040 leitura de volta de ADDR_A, ADDR_B, ADDR_C, DIM_M, DIM_N, DIM_K
#    0x044 CYCLES após o DONE               0x048 INFO
#    0x04C STATUS após o W1C do DONE
#    0x050 número de voltas do polling (escrito a cada volta, com o DMA trabalhando)
#    0x01C = 1 ao terminar (última escrita)
#
#  Registradores: x10 = base do DMA, x11 = base da tabela, x7 = valor do CTRL,
#                 x8 = contador de voltas do polling, x1 (ra) = endereço de retorno
#
#  Tipos de instrução usados (COV-10): lui, auipc, jal, jalr, branch, load,
#  store, op_imm e op_reg (todos os opcodes do RV32I sem fence/system)
# =============================================================================
.section .text
.globl _start
_start:
    lui  x10, 0x10          # x10 = 0x0001_0000 (registradores do DMA)
    addi x11, x0, 0         # x11 = 0x0000_0000 (tabela)
    addi x8, x0, 0          # x8  = 0 (contador do polling)

    # 1. Estado logo após o reset (RST-01): ambos devem valer 0
    lw   x5, 4(x10)         # STATUS
    sw   x5, 36(x11)        # -> 0x024
    lw   x5, 32(x10)        # CYCLES
    sw   x5, 40(x11)        # -> 0x028

    # 2. Configuração: tabela -> registradores do DMA
    lw   x5, 0(x11)         # ADDR_A -> 0x08
    sw   x5, 8(x10)
    lw   x5, 4(x11)         # ADDR_B -> 0x0C
    sw   x5, 12(x10)
    lw   x5, 8(x11)         # ADDR_C -> 0x10
    sw   x5, 16(x10)
    lw   x5, 12(x11)        # DIM_M  -> 0x14
    sw   x5, 20(x10)
    lw   x5, 16(x11)        # DIM_N  -> 0x18
    sw   x5, 24(x10)
    lw   x5, 20(x11)        # DIM_K  -> 0x1C
    sw   x5, 28(x10)

    # 3. START: CTRL = (IRQ_EN << 1) | 1
    lw   x7, 24(x11)        # IRQ_EN
    slli x7, x7, 1
    ori  x7, x7, 1
    sw   x7, 0(x10)         # dispara o DMA

    # 4. Restart opcional (REG-02): o DMA já está ocupado, a escrita deve ser ignorada
    lw   x5, 32(x11)        # flag em 0x020
    beq  x5, x0, poll
    sw   x7, 0(x10)         # START de novo durante BUSY

    # 5. Espera DONE (bit 1 do STATUS). A cada volta, grava o contador em 0x050:
    #    a CPU escreve na memória (porta A) enquanto o DMA e o acelerador trabalham,
    #    sempre fora da região de C (exercita a AST-03 e o acesso simultâneo à memória)
poll:
    addi x8, x8, 1
    sw   x8, 80(x11)        # -> 0x050
    lw   x6, 4(x10)
    andi x6, x6, 2
    beq  x6, x0, poll

    # 6. Relatório: copia os 8 registradores 0x08..0x24
    #    (ADDR_A, ADDR_B, ADDR_C, DIM_M, DIM_N, DIM_K, CYCLES, INFO) para 0x02C..0x048
    #    com a sub-rotina copia_palavras. A chamada é feita com auipc + jalr
    #    (endereço relativo ao PC), a forma que o RISC-V usa para chamadas distantes.
    addi x12, x10, 8        # origem: primeiro registrador (ADDR_A)
    addi x13, x11, 44       # destino: 0x02C
    addi x14, x0, 8         # número de palavras
chamada:
    auipc x1, %pcrel_hi(copia_palavras)        # x1 = PC + parte alta do deslocamento
    jalr  x1, %pcrel_lo(chamada)(x1)           # salta; x1 = endereço de retorno

    # 7. W1C do DONE (REG-03): escreve 1 no bit 1 do STATUS e confere
    addi x5, x0, 2
    sw   x5, 4(x10)
    lw   x5, 4(x10)         # deve ler 0
    sw   x5, 76(x11)        # -> 0x04C

    # 8. Fim: última escrita, sinaliza ao testbench que o relatório está completo
    addi x5, x0, 1
    sw   x5, 28(x11)        # -> 0x01C

done:
    jal  x0, done           # laço infinito

# -----------------------------------------------------------------------------
#  copia_palavras: copia x14 palavras de 32 bits de [x12] para [x13]
#  Usa x5 (dado) e x15 (passo); retorna com jalr x0, 0(x1) (ret)
# -----------------------------------------------------------------------------
copia_palavras:
    addi x15, x0, 4         # passo de uma palavra
copia_laco:
    lw   x5, 0(x12)
    sw   x5, 0(x13)
    add  x12, x12, x15      # op_reg: ponteiros avançam somando registradores
    add  x13, x13, x15
    addi x14, x14, -1
    bne  x14, x0, copia_laco
    jalr x0, 0(x1)          # retorno
