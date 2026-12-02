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

No ambiente de verificação, o `irq` é observado pelo testbench: com IRQ_EN = 1, o monitor e o
driver usam a subida do pino para detectar o fim; com IRQ_EN = 0, usam a escrita do firmware
em `0x01C`. Os dois modos exercitam os dois caminhos de término do DMA.

## Firmware

O firmware ([`sw/firmware/firmware.s`](../sw/firmware/firmware.s)) é um programa genérico de 24
instruções: o mesmo binário serve para qualquer operação, porque lê os parâmetros de uma tabela
na memória de dados.

### Tabela de parâmetros

| Endereço | Conteúdo | Registrador de destino |
|---|---|---|
| `0x000` | ADDR_A | `0x08` |
| `0x004` | ADDR_B | `0x0C` |
| `0x008` | ADDR_C | `0x10` |
| `0x00C` | M | `0x14` (DIM_M) |
| `0x010` | N | `0x18` (DIM_N) |
| `0x014` | K | `0x1C` (DIM_K) |
| `0x018` | IRQ_EN (0 ou 1) | bit 1 do CTRL (`0x00`) |
| `0x01C` | escrito com 1 pelo firmware ao terminar | — |

Quem preenche a tabela (e as matrizes A e B) é o testbench, com o sistema em reset.

### Fluxo

```asm
_start:
    lui  x10, 0x10          # x10 = 0x0001_0000 (base dos registradores do DMA)
    addi x11, x0, 0         # x11 = 0x0000_0000 (tabela de parâmetros)

    lw   x5, 0(x11)         # ADDR_A → 0x08
    sw   x5, 8(x10)
    ...                     # ADDR_B, ADDR_C, DIM_M, DIM_N, DIM_K (mesmo padrão)

    lw   x5, 24(x11)        # IRQ_EN
    slli x5, x5, 1          # bit 1 = IRQ_EN
    ori  x5, x5, 1          # bit 0 = START
    sw   x5, 0(x10)         # escreve CTRL: dispara o DMA

poll:
    lw   x6, 4(x10)         # lê STATUS
    andi x6, x6, 2          # isola DONE (bit 1)
    beq  x6, x0, poll       # espera DONE = 1

    addi x5, x0, 1
    sw   x5, 28(x11)        # escreve 1 em 0x01C: firmware terminou

done:
    jal  x0, done           # laço infinito
```

1. **Configuração:** seis pares `lw`/`sw` copiam a tabela para os registradores do DMA. O RV32I é
   uma arquitetura load/store, então cada cópia passa por um registrador (`x5`).
2. **Disparo:** a escrita no CTRL com o bit 0 em 1 gera, no DMA, um pulso de `start` de um ciclo.
   A partir daí, carga, cálculo e gravação de C acontecem sem a CPU.
3. **Espera:** a CPU lê o STATUS em laço até DONE = 1.
4. **Fim:** a CPU escreve 1 em `0x01C` e fica presa no laço final.

O firmware não limpa o bit DONE (a escrita W1C no STATUS). No ambiente de verificação, cada
operação começa com um reset, que zera o DMA.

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

Primeira operação do teste dirigido (M = N = S = 4, K = 8, IRQ_EN = 0), observada no SimVision
com `make uvm-waves`:

| Tempo | Etapa | O que acontece |
|---|---|---|
| 0–40 ns | reset | testbench mantém `rst` = 1 e carrega a memória |
| 40–220 ns | configuração | firmware: pares `lw`/`sw`; pulsos de `dma_we`; pulso de `start` |
| 220–990 ns | carga de A | DMA em LD_A_REQ/LD_A_WR, 2 ciclos por elemento |
| 990–1500 ns | carga de B | DMA em LD_B_REQ/LD_B_WR |
| ~1500–1630 ns | cálculo | `acc_start` → `acc_busy`; `t` de 0 a `klen + 2(S−1) − 1` |
| 1630–1790 ns | gravação de C | DMA em ST_C; 16 escritas na memória |
| ~1790 ns | fim | DONE = 1, CYCLES = 162; a CPU vê DONE e escreve em `0x01C` |

O registrador CYCLES conta 162 ciclos (do START até o fim do DMA). O monitor do UVM mede 170
(`latency_cycles`), porque inclui o tempo de o firmware ler o STATUS e escrever em `0x01C`.

<!--
Capturas de forma de onda (a acrescentar em docs/figures/):
![Operação 1: configuração, carga, cálculo e gravação de C](figures/wave_op1.png)
![Operação 3: K = 17 em duas passagens, término com irq](figures/wave_op3.png)
-->

## Verificação

| Nível | Testbench | Comando |
|---|---|---|
| CPU isolada | `tb_riscv` (com `dmem` instanciada no testbench) | `make cpu` |
| DMA + memória + acelerador, sem CPU | `tb_dma` (testbench no papel da CPU) | `make dma` |
| Sistema completo (CPU + firmware + DMA + acelerador) | ambiente UVM | `make uvm`, `make uvm-regress` |

O ambiente UVM, os testes, a cobertura e os resultados da regressão estão em
[`verif/uvm/README.md`](../verif/uvm/README.md).
