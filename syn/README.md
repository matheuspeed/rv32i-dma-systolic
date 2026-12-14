# Síntese lógica

[← voltar ao README](../README.md)

Síntese no Cadence Genus 25.13 com a biblioteca gsclib045 (GPDK de 45 nm da Cadence), corner
*slow* (0,9 V, 125 °C), para as três configurações da malha sistólica: `ARRAY_SIZE` = 2, 4 e 8.
Cada configuração é sintetizada com três períodos de clock: 2 ns, para medir o período mínimo;
5 ns (200 MHz), o ponto de operação adotado, de onde vêm área, potência e vazão; e 10 ns, como
referência de área mínima.

## O que é sintetizado

O topo da síntese é o `syn_top` ([`rtl/syn_top.v`](rtl/syn_top.v)): o `soc_top` sem a memória
de dados.

```
                 syn_top
 ┌───────────────────────────────────────────┐
 │  riscv_top ── imem (ROM do firmware)      │
 │      │ dbus                               │
 │  decodificação ──── dma ──── accel_top    │
 │      │ porta A          │ porta B         │
 └──────┼──────────────────┼─────────────────┘
        ▼                  ▼
   pinos para a RAM (macro SRAM externa, fora da síntese)
```

- **Memória de dados fora da síntese.** Num chip real, uma RAM de 4 KB vem de um compilador de
  memória (macro com `.lib` e `.lef`), e não de RTL sintetizado. A gsclib045 não tem compilador
  de memória: com flip-flops, a RAM dominaria a área e o caminho crítico e esconderia o efeito de
  `ARRAY_SIZE` (ver [Experimento da RAM](#experimento-da-ram)). As portas A (CPU) e B (DMA) da RAM
  viram pinos do `syn_top`, e o tempo de acesso entra nas restrições.
- **Memória de instruções como ROM.** A `imem` do projeto usa `$readmemh`, que a síntese ignora
  (a CPU seria removida como lógica morta). O script [`scripts/gen_rom.py`](scripts/gen_rom.py)
  gera [`rtl/imem_rom.v`](rtl/imem_rom.v) a partir do `sw/firmware/firmware.hex`: um módulo `imem`
  com as mesmas portas e as 51 instruções num `case`.
- Nenhum arquivo de `rtl/` (raiz do projeto) é alterado para a síntese.

## Estrutura

```
syn/
├── scripts/       genus_script.tcl (síntese do syn_top), genus_dmem.tcl (experimento da RAM),
│                  gen_rom.py (gera a ROM do firmware)
├── constraints/   syn_top.sdc, dmem.sdc
├── rtl/           syn_top.v, imem_rom.v (gerado)
├── exp/           cópias da dmem_dp com 1 KB e 2 KB (experimento da RAM)
├── reports/       relatórios brutos, uma pasta por configuração: s<ARRAY_SIZE>_T<período>/
├── lib/           biblioteca de células (não versionada; ver abaixo)
└── work/          pasta de execução do Genus (não versionada)
```

Cada pasta de `reports/` tem: área (total e por bloco), portas, timing (pior caminho, 10 piores,
MAC, leitura de C, entre registradores, as duas metades da leitura da RAM), resumo de timing,
QoR, potência, netlist (`design_syn.v`), `.sdc` final, log do Genus (`genus.log`) e o tempo de
cada etapa (`tempo_sintese.txt`).

## Como rodar

A biblioteca é licenciada e **não vai para o GitHub**: copie `slow_vdd1v0_basicCells.lib`
(gsclib045, a mesma dos labs) para `syn/lib/` antes da primeira execução.

Se o firmware mudar, gere a ROM de novo (de qualquer pasta):
```sh
python3 syn/scripts/gen_rom.py
```

Uma configuração, de dentro de `syn/work`:
```sh
cd syn/work
genus -execute "set ARRAY_SIZE 4; set PERIOD 10" -f ../scripts/genus_script.tcl -log genus_s4_T10.log
```

As seis configurações em sequência (~1 h no total):
```sh
for s in 2 4 8; do for t in 10 2; do
  genus -execute "set ARRAY_SIZE $s; set PERIOD $t" -f ../scripts/genus_script.tcl -log genus_s${s}_T${t}.log
done; done
```

| Variável | Padrão | Significado |
|---|---|---|
| `ARRAY_SIZE` | 4 | tamanho da malha (2, 4 ou 8) |
| `PERIOD` | 10 | período do clock em ns (lido também pelo `.sdc`) |

O Genus não sobrescreve logs: uma execução repetida gera `genus_s4_T10.log1`, `.log2`... O log
copiado para `reports/` deve ser o mais recente.

## Decisões do script e das restrições

- **`auto_ungroup none`:** preserva a hierarquia, para o relatório de área separar CPU, DMA,
  acelerador e malha.
- **`boundary_opto strict_no` no módulo `imem`:** sem isso, o Genus usa o conteúdo constante da
  ROM para especializar a CPU e remove os registradores que o firmware nunca escreve. O banco de
  registradores cai de 1 024 para 249 bits. Com a proteção, sobram 960 bits: o único registrador
  removido é o x3, porque nenhuma palavra da ROM tem o campo rs1 ou rs2 igual a 3 (estimativa
  para o banco completo: +360 µm², 0,8% da área com S = 4).
- **RAM externa no `.sdc`:** tempo de acesso de 1,0 ns e setup de 0,2 ns (estimativas para uma
  SRAM pequena em 45 nm).
  - Porta B (DMA), síncrona: atraso de saída de 0,2 ns no endereço e no dado, de entrada de
    1,0 ns no dado lido.
  - Porta A (CPU), leitura assíncrona no mesmo ciclo: atraso de saída de 2,0 ns no endereço
    (acesso + volta) e de entrada de T − 1,0 ns no dado lido. A ida, o acesso e a volta somam
    no máximo T para qualquer período. A volta (`dmem_rdata` → banco de registradores) foi
    medida em 0,95 ns.
- **Frequência máxima:** com T = 2 ns o timing falha de propósito; o período mínimo de cada
  caminho é T − WNS.
- **Ponto de operação:** com o período mínimo em ~4,8 ns, a análise usa T = 5 ns (200 MHz), em
  que as três configurações fecham o timing com slack 0.

## Resultados

Área a 200 MHz (T = 5 ns, slack 0 nas três):

| Bloco (µm²) | S = 2 | S = 4 | S = 8 |
|---|---|---|---|
| Malha (MACs e skews) | 3 790 | 15 635 | 63 685 |
| Buffers e controle do acelerador | 5 260 | 10 516 | 21 936 |
| DMA | 5 837 | 5 848 | 5 832 |
| CPU (com a ROM) | 16 155 | 16 058 | 16 095 |
| **Total** | **31 123** | **48 137** | **107 628** |
| Total a 100 MHz (T = 10 ns) | 28 331 | 44 029 | 98 061 |
| Total com T = 2 ns | 34 207 | 53 382 | 121 957 |

Período mínimo, das sínteses com T = 2 ns:

| Caminho | S = 2 | S = 4 | S = 8 |
|---|---|---|---|
| Sistema (CPU → leitura da RAM) | 4,80 ns · 208 MHz | 4,74 ns · 211 MHz | 4,77 ns · 210 MHz |
| Acelerador (MAC) | 3,40 ns · 294 MHz | 3,35 ns · 298 MHz | 3,56 ns · 281 MHz |
| Leitura de C (mux S²:1) | ~1,8 ns | ~2,0 ns | 2,08 ns |

Matriz de teste 8 × 8 × 24 (operação 2 do teste dirigido):

| | S = 2 | S = 4 | S = 8 |
|---|---|---|---|
| Ciclos (CYCLES) | 3 681 | 1 769 | 891 |
| Tempo a 200 MHz | 18,4 µs | 8,85 µs | 4,46 µs |
| Vazão | 83,5 MMAC/s | 173,7 MMAC/s | 344,8 MMAC/s |
| Vazão por área do sistema | 2 682 MMAC/s/mm² | **3 608 MMAC/s/mm²** | 3 203 MMAC/s/mm² |
| Potência a 200 MHz | 1,81 mW | 3,00 mW | 7,58 mW |
| Energia por multiplicação | 33,2 nJ | **26,5 nJ** | 33,8 nJ |

- A malha cresce ~4,1 vezes a cada vez que S dobra (S² MACs); CPU e DMA ficam constantes.
- Chegar a 200 MHz custa ~10% de área em relação a 100 MHz (+9,3% a +9,9%).
- O período mínimo fica em ~4,8 ns nas três configurações: o caminho crítico é o da CPU de ciclo
  único, não o da malha.
- Os ciclos caem pela metade, e não para um quarto, quando S dobra: o DMA carrega um elemento a
  cada 2 ciclos, e a carga ocupa 83% a 87% do tempo.
- S = 4 tem a melhor vazão por área e a menor energia por multiplicação.

## Experimento da RAM

[`scripts/genus_dmem.tcl`](scripts/genus_dmem.tcl) sintetiza a `dmem_dp` sozinha, com
`DMEM_KB` = 1, 2 ou 4 (as versões de 1 e 2 KB estão em [`exp/`](exp/)):
```sh
genus -execute "set DMEM_KB 1" -f ../scripts/genus_dmem.tcl -log genus_dmem_1k.log
```

| RAM com flip-flops | Área | Leitura (a → rd) | Síntese |
|---|---|---|---|
| 1 KB (medido) | 104 534 µm² (41 121 células) | 3,57 ns | 53 min, ~1,9 GB de memória |
| 4 KB | ~420 000 µm² (projetado) | — | não terminou: excedeu os 7,7 GB disponíveis no WSL (limite padrão de 50% dos 16 GB do computador) |
| SRAM dual-port de 4 KB (estimada) | ~25 000–50 000 µm² | ~0,5–1 ns | — |

A RAM de 1 KB com flip-flops já tem 2,2 vezes a área do sistema inteiro com S = 4 a 200 MHz. A estimativa
da SRAM parte de uma célula de 6 transistores de 0,346 µm² em 45 nm, com fator 1,3 para a
célula de duas portas e a periferia ocupando 40% a 60% da macro: 32 768 bits × 0,45 µm² ≈
14 700 µm² de array, ou 25 000 a 37 000 µm² com a periferia. O limite de 50 000 µm² inclui uma
margem de ~1,35× para uma célula de biblioteca menos otimizada que a da Intel.
