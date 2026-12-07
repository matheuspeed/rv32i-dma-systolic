# Top-level e firmware

[← voltar ao README](../README.md)

Este documento descreve a integração do sistema: o módulo `soc_top`, que liga a CPU, a memória
compartilhada, o DMA e o acelerador; o barramento de dados da CPU com a decodificação de
endereços; e o firmware que configura o DMA e dispara a multiplicação. A especificação do
sistema (mapa de memória, registradores, protocolo e tiling) está em
[`especificacao.md`](especificacao.md); o DMA e a memória, em [`dma.md`](dma.md); a malha
sistólica, em [`acelerador.md`](acelerador.md).

## Visão geral

![Diagrama de blocos](figures/diagrama_blocos.png)

O `soc_top` ([`rtl/top/soc_top.v`](../rtl/top/soc_top.v)) instancia quatro blocos:

| Instância | Módulo | Função |
|---|---|---|
| `u_cpu` | `riscv_top` | CPU RV32I single-cycle com a memória de instruções; executa o firmware |
| `u_dmem` | `dmem_dp` | memória de dados de 4 KB, dual-port: porta A para a CPU, porta B para o DMA |
| `u_dma` | `dma` | registradores mapeados em memória e FSM que move A e B e grava C |
| `u_accel` | `accel_top` | buffers de A e B, controle da passagem e malha `ARRAY_SIZE × ARRAY_SIZE` |

### Parâmetros

| Parâmetro | Padrão | Repassado a |
|---|---|---|
| `ARRAY_SIZE` | 4 | `dma`, `accel_top` |
| `DATA_W` | 8 | `dma`, `accel_top` |
| `ACC_W` | 32 | `dma`, `accel_top` |
| `BUF_DEPTH` | 16 | `dma`, `accel_top` |

### Portas

| Porta | Direção | Largura | Descrição |
|---|---|---|---|
| `clk` | entrada | 1 | clock do sistema |
| `rst` | entrada | 1 | reset assíncrono, ativo em nível alto |
| `irq` | saída | 1 | `DONE & IRQ_EN` do DMA (ver [O pino `irq`](#o-pino-irq)) |
| `pc_out`, `instr_out`, `alu_result_out`, `reg_write_data_out`, `mem_write_data_out` | saída | 32 | observação da CPU em simulação; sem função no sistema |

## Barramento de dados e decodificação

![Barramento de dados da CPU e decodificação de endereços](figures/top_barramento.png)

A CPU acessa a memória de dados e os registradores do DMA pelo mesmo barramento. O bit 16 do
endereço escolhe o destino:

```verilog
wire sel_dma = dbus_addr[16];
wire dmem_we = dbus_we & ~sel_dma;   // 0x0000_0000 – 0x0000_0FFF: memória
wire dma_we  = dbus_we &  sel_dma;   // 0x0001_0000 – 0x0001_00FF: registradores do DMA

assign dbus_rdata = sel_dma ? dma_rdata : dmem_rdata;
```

| Sinal | Origem | Destinos |
|---|---|---|
| `dbus_addr` | CPU (resultado da ALU: base + deslocamento) | porta A da memória (`a`); DMA (`reg_addr = dbus_addr[7:0]`) |
| `dbus_wdata` | CPU (registrador-fonte do store) | porta A da memória (`wd`); DMA (`reg_wdata`) |
| `dbus_we` | CPU (instrução de store) | gera `dmem_we` e `dma_we` |
| `dbus_mode` | CPU (tamanho do acesso: byte, meia palavra, palavra) | porta A da memória |
| `dbus_rdata` | mux: DMA se `sel_dma`, senão memória | CPU (dado do load) |

O dado de escrita chega aos dois destinos ao mesmo tempo; só um deles tem a escrita habilitada.
O DMA usa apenas os 8 bits baixos do endereço como offset do registrador.

## Alteração no `riscv_top`

No trabalho prático, a memória de dados ficava dentro da CPU. Para integrar o sistema, ela saiu
do `riscv_top` ([`rtl/cpu/riscv_top.v`](../rtl/cpu/riscv_top.v)), e o barramento de dados
passou a ser exposto como portas:

```verilog
assign dbus_addr  = alu_result;
assign dbus_wdata = rdout2;
assign dbus_we    = memWE;
assign dbus_mode  = memMode;
```

O dado lido (`dbus_rdata`) entra no mesmo ponto em que antes entrava a saída da memória interna.
A memória de instruções continua dentro da CPU e carrega `imem.hex` com `$readmemh`.

Com a mudança, o testbench unitário da CPU ([`verif/unit/cpu/tb_riscv.v`](../verif/unit/cpu/tb_riscv.v))
passou a instanciar a memória de dados (`dmem`) por conta própria e ligá-la às portas `dbus_*`;
o `make cpu` continua passando.

## O pino `irq`

O DMA gera `irq = DONE & IRQ_EN`, e o `soc_top` leva o sinal para uma porta de saída. A CPU **não
tem suporte a interrupções**: o pino não está ligado a ela. Por isso o firmware detecta o fim da
operação sempre pelo bit DONE do STATUS (polling), com IRQ_EN em 0 ou em 1.

No ambiente de verificação, o `irq` é observado pelo testbench: o monitor registra o valor do pino
quando a CPU vê o DONE (deve ser igual a IRQ_EN) e depois da escrita W1C (deve ser 0). O fim da
operação é sempre detectado pela escrita do firmware em `0x01C`, nos dois modos.

## Firmware

O firmware ([`sw/firmware/firmware.s`](../sw/firmware/firmware.s)) é um programa genérico de 51
instruções: o mesmo binário serve para qualquer operação, porque lê os parâmetros de uma tabela
na memória de dados. Além de configurar e disparar o DMA, ele lê os registradores em pontos
definidos da operação e grava os valores num relatório, que o ambiente de verificação confere.

### Tabela de parâmetros e relatório

| Endereço | Escrito por | Conteúdo |
|---|---|---|
| `0x000` | testbench | ADDR_A → registrador `0x08` |
| `0x004` | testbench | ADDR_B → `0x0C` |
| `0x008` | testbench | ADDR_C → `0x10` |
| `0x00C` | testbench | M → `0x14` (DIM_M) |
| `0x010` | testbench | N → `0x18` (DIM_N) |
| `0x014` | testbench | K → `0x1C` (DIM_K) |
| `0x018` | testbench | IRQ_EN (0 ou 1) → bit 1 do CTRL (`0x00`) |
| `0x01C` | firmware | 1 ao terminar (última escrita do programa) |
| `0x020` | testbench | RESTART: 1 = escreve START de novo com o DMA ocupado (deve ser ignorado) |
| `0x024`, `0x028` | firmware | STATUS e CYCLES lidos logo após o reset |
| `0x02C`–`0x040` | firmware | leitura de volta de ADDR_A, ADDR_B, ADDR_C, DIM_M, DIM_N, DIM_K |
| `0x044`, `0x048` | firmware | CYCLES após o DONE e INFO |
| `0x04C` | firmware | STATUS após a escrita W1C do DONE |
| `0x050` | firmware | número de voltas do polling, escrito a cada volta |

Quem preenche as entradas (e as matrizes A e B) é o testbench, com o sistema em reset.

### Fluxo

```asm
_start:
    lui  x10, 0x10          # x10 = 0x0001_0000 (registradores do DMA)
    addi x11, x0, 0         # x11 = 0x0000_0000 (tabela)
    addi x8, x0, 0          # x8  = 0 (contador do polling)

    lw   x5, 4(x10)         # 1. STATUS e CYCLES logo após o reset
    sw   x5, 36(x11)        #    -> 0x024
    ...                     #    CYCLES -> 0x028

    lw   x5, 0(x11)         # 2. ADDR_A -> 0x08
    sw   x5, 8(x10)
    ...                     #    ADDR_B, ADDR_C, DIM_M, DIM_N, DIM_K (mesmo padrão)

    lw   x7, 24(x11)        # 3. CTRL = (IRQ_EN << 1) | START
    slli x7, x7, 1
    ori  x7, x7, 1
    sw   x7, 0(x10)         #    dispara o DMA

    lw   x5, 32(x11)        # 4. RESTART opcional
    beq  x5, x0, poll
    sw   x7, 0(x10)         #    START de novo durante o BUSY (ignorado)

poll:                       # 5. espera DONE (bit 1 do STATUS)
    addi x8, x8, 1
    sw   x8, 80(x11)        #    contador -> 0x050 (CPU escreve na memória com o DMA ativo)
    lw   x6, 4(x10)
    andi x6, x6, 2
    beq  x6, x0, poll

    addi x12, x10, 8        # 6. relatório: copia 0x08..0x24 para 0x02C..0x048
    addi x13, x11, 44
    addi x14, x0, 8
chamada:
    auipc x1, %pcrel_hi(copia_palavras)
    jalr  x1, %pcrel_lo(chamada)(x1)

    addi x5, x0, 2          # 7. W1C do DONE e conferência
    sw   x5, 4(x10)
    lw   x5, 4(x10)
    sw   x5, 76(x11)        #    -> 0x04C

    addi x5, x0, 1          # 8. fim
    sw   x5, 28(x11)        #    -> 0x01C
done:
    jal  x0, done

copia_palavras:             # copia x14 palavras de [x12] para [x13]
    addi x15, x0, 4
copia_laco:
    lw   x5, 0(x12)
    sw   x5, 0(x13)
    add  x12, x12, x15
    add  x13, x13, x15
    addi x14, x14, -1
    bne  x14, x0, copia_laco
    jalr x0, 0(x1)          # retorno
```

1. **Estado após o reset:** lê STATUS e CYCLES, que devem valer 0, e grava no relatório.
2. **Configuração:** seis pares `lw`/`sw` copiam a tabela para os registradores do DMA. O RV32I é
   uma arquitetura load/store, então cada cópia passa por um registrador (`x5`).
3. **Disparo:** a escrita no CTRL com o bit 0 em 1 gera, no DMA, um pulso de `start` de um ciclo.
   A partir daí, carga, cálculo e gravação de C acontecem sem a CPU.
4. **START repetido (opcional):** com RESTART = 1, escreve no CTRL de novo com o DMA ocupado; o DMA
   deve ignorar a escrita.
5. **Espera:** a CPU lê o STATUS em laço até DONE = 1. A cada volta, grava o contador em `0x050`:
   a CPU escreve na memória (porta A) enquanto o DMA usa a porta B, sempre fora da região de C.
6. **Relatório:** a sub-rotina `copia_palavras` copia os oito registradores de ADDR_A a INFO para
   `0x02C`–`0x048`. A chamada usa `auipc` + `jalr` (endereço relativo ao PC), a forma do RISC-V
   para chamadas distantes, e o retorno usa `jalr x0, 0(x1)`.
7. **W1C:** escreve 1 no bit DONE do STATUS para limpá-lo e grava o STATUS lido em seguida.
8. **Fim:** escreve 1 em `0x01C` e fica preso no laço final.

O programa usa todos os tipos de instrução do RV32I, exceto `fence` e `system`: `lui`, `auipc`,
`jal`, `jalr`, desvios, loads, stores e operações com imediato e entre registradores. No ambiente
de verificação, cada operação começa com um reset, que zera o DMA.

### Como gerar o `.hex`

O `gen_tests.py` (usado no programa de teste da CPU) não serve para o firmware: ele simula o
programa enquanto monta e recusa stores fora da memória de dados, como as escritas em
`0x0001_0000`. O `firmware.hex` pode ser gerado com a toolchain LLVM (comandos conferidos: o
resultado é idêntico ao arquivo do repositório):

```sh
cd sw/firmware
clang --target=riscv32 -march=rv32i -mno-relax -nostdlib -fuse-ld=lld \
      -Wl,-Ttext=0 firmware.s -o firmware.elf
llvm-objcopy -O binary firmware.elf firmware.bin
python3 -c "import struct,sys; d=open('firmware.bin','rb').read(); \
print('\n'.join('%08x' % struct.unpack('<I', d[i:i+4])[0] for i in range(0, len(d), 4)))" > firmware.hex
```

No Makefile, os alvos UVM copiam o `firmware.hex` para `sim/imem.hex` antes de simular
(alvo `fw-imem`).

## Uma operação no tempo

Primeira operação do teste dirigido (M = N = S = 4, K = 8, IRQ_EN = 0, RESTART = 1), medida no
SimVision com `make uvm-waves`. A CPU executa uma instrução por ciclo (10 ns), a partir de 35 ns:

| Tempo | Etapa | O que acontece |
|---|---|---|
| 0–35 ns | reset | testbench mantém `rst` = 1 e carrega a memória |
| 35–95 ns | estado após o reset | `lui`/`addi` iniciais; STATUS e CYCLES gravados em `0x024` (75 ns) e `0x028` (95 ns) |
| 105–215 ns | configuração | seis pares `lw`/`sw`; pulsos de `dma_we` |
| 255 ns | disparo | `sw` no CTRL com START = 1; pulso de `start` no DMA de 265 a 275 ns |
| 275–915 ns | carga de A | DMA sai do IDLE; LD_A_REQ/LD_A_WR, 32 elementos × 2 ciclos |
| 285 ns | START repetido | o firmware escreve no CTRL de novo; o DMA, ocupado, ignora |
| 915–1555 ns | carga de B | LD_B_REQ/LD_B_WR, 32 elementos × 2 ciclos |
| 1555–1715 ns | cálculo | `acc_start` (com `acc_clear`) → `acc_done`: 1 ciclo do start + 15 de latência (1 + klen + 2(S−1)) |
| 1725–1885 ns | gravação de C | ST_C, 16 escritas na memória (S² elementos, uma por ciclo) |
| 1885–1895 ns | fim do DMA | FINISH → IDLE; DONE = 1, CYCLES = 162 (de 275 a 1895 ns) |
| 1915 ns | DONE visto | `lw` do STATUS no polling lê DONE = 1 (33ª volta do laço) |
| 1975–2485 ns | relatório | chamada da sub-rotina (`auipc` + `jalr`), cópia de 8 registradores e retorno |
| 2505–2525 ns | W1C | escrita no STATUS para limpar o DONE; STATUS lido gravado em `0x04C` |
| 2545 ns | fim do firmware | `sw` de 1 em `0x01C`; o driver inicia a operação seguinte com um novo reset |

Durante a carga e o cálculo, a CPU fica no laço de polling (5 instruções, 50 ns por volta) e
escreve o contador em `0x050` a cada volta. O START repetido não altera nada: o CYCLES continua 162.

![Operação 1: configuração, carga de A e B, cálculo, gravação de C e término](figures/wave_op1.png)

A operação 3 (M = N = 4, K = 17, todos os elementos −128, IRQ_EN = 1) mostra o tiling em K: a
primeira passagem processa 16 elementos (`t` vai até 16 + 2(S−1) = 22), e a segunda, depois de
uma carga curta, processa o elemento restante (`t` vai até 1 + 6 = 7). O valor gravado em C é
17 × (−128)² = 278 528, e o `irq` sobe junto com o DONE (CYCLES = 324) e desce no W1C.

![Operação 3: K = 17 em duas passagens, com IRQ_EN = 1](figures/wave_op3.png)

## Verificação

| Nível | Testbench | Comando |
|---|---|---|
| CPU isolada | `tb_riscv` (com `dmem` instanciada no testbench) | `make cpu` |
| DMA + memória + acelerador, sem CPU | `tb_dma` (testbench no papel da CPU) | `make dma` |
| Sistema completo (CPU + firmware + DMA + acelerador) | ambiente UVM | `make uvm`, `make uvm-regress` |

O ambiente UVM, os testes, a cobertura e os resultados da regressão estão em
[`verif/uvm/README.md`](../verif/uvm/README.md).
