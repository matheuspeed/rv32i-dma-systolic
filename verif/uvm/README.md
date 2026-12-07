# Ambiente de verificação UVM

[← voltar ao README](../../README.md)

Ambiente UVM 1.2 (SystemVerilog) para o top-level do projeto, simulado no Cadence Xcelium.
Verifica, com checagem automática, assertions e cobertura funcional, que a multiplicação
`C = A × B` executada pelo sistema completo está correta para diferentes dimensões, dados e
tamanhos de malha, e que a CPU, o firmware, o DMA e o acelerador seguem o protocolo da
especificação. O plano de verificação correspondente está em
[`docs/plano_verificacao_v0.3.pdf`](../../docs/plano_verificacao_v0.3.pdf).

## DUT

O DUT é o `soc_top` ([`rtl/top/soc_top.v`](../../rtl/top/soc_top.v)): processador RISC-V RV32I,
memória de dados dual-port de 4 KB, controlador de DMA e acelerador com malha sistólica
`ARRAY_SIZE × ARRAY_SIZE`. Os únicos pinos funcionais são `clk`, `rst` e `irq`. A CPU executa o
firmware ([`sw/firmware/firmware.s`](../../sw/firmware/firmware.s)), que lê os parâmetros da
operação numa tabela em memória, programa os registradores do DMA, dispara a operação, espera o
fim por polling do bit DONE do STATUS (a CPU não tem suporte a interrupções; o pino `irq` é
observado pelo testbench) e grava um relatório com os valores lidos dos registradores. O DMA move
A e B para o acelerador, acumula os blocos de C e grava o resultado na memória de dados.

## Como o estímulo chega ao DUT

- **Estímulo = conteúdo da memória de dados.** O driver mantém o sistema em reset, escreve por
  backdoor a tabela de parâmetros, as matrizes A e B, e preenche a região de C com o marcador
  `0xDEADBEEF`. Depois libera o reset, e o firmware faz o resto. Os registradores do DMA são
  configurados **apenas pelo firmware**, sem `force` nem backdoor.
- **Firmware genérico.** Um único binário serve para qualquer operação. Ele lê a tabela de
  entrada e grava o relatório na mesma região da memória:

  | Endereço | Escrito por | Conteúdo |
  |---|---|---|
  | `0x000`–`0x014` | driver | ADDR_A, ADDR_B, ADDR_C, M, N, K |
  | `0x018` | driver | IRQ_EN (bit 1 do CTRL) |
  | `0x01C` | firmware | 1 ao terminar (última escrita; marca o fim da operação para o testbench) |
  | `0x020` | driver | RESTART: 1 = o firmware escreve START de novo com o DMA ocupado (deve ser ignorado) |
  | `0x024`, `0x028` | firmware | STATUS e CYCLES logo após o reset (devem valer 0) |
  | `0x02C`–`0x040` | firmware | leitura de volta de ADDR_A, ADDR_B, ADDR_C, DIM_M, DIM_N, DIM_K |
  | `0x044`, `0x048` | firmware | CYCLES após o DONE e INFO (= `ARRAY_SIZE`) |
  | `0x04C` | firmware | STATUS após a escrita W1C do DONE (deve valer 0) |
  | `0x050` | firmware | número de voltas do polling, escrito a cada volta com o DMA trabalhando |

- **Monitor passivo.** Observa o barramento interno da CPU (`dbus_*`): quando vê o START, lê A e B
  da memória (antes de o DMA trabalhar); na primeira leitura do STATUS com DONE = 1, registra a
  latência e o valor do `irq`; na escrita do firmware em `0x01C`, registra o `irq` de novo e lê C
  e o relatório. Nada vem do item do driver, de modo que erros do driver, do firmware ou do
  hardware aparecem no scoreboard.
- **Resposta esperada.** O reference model calcula `C = A × B` em 32 bits com sinal (mesma largura
  do acumulador do hardware) e os valores esperados do relatório: registradores iguais ao
  configurado, INFO, CYCLES pelo modelo de desempenho do DMA, STATUS zerado após o reset e após o
  W1C, e `irq = IRQ_EN` no DONE.
  O `soc_ref_model` implementa em SystemVerilog o mesmo cálculo do golden model em Python
  ([`model/matmul_tiled.py`](../../model/matmul_tiled.py)), usado para gerar os vetores dos testes
  de bloco: produto int8 × int8 acumulado em int32 com sinal. Ele foi reescrito em SystemVerilog
  para calcular o resultado esperado dentro da simulação, operação a operação, a partir dos dados
  observados pelo monitor, inclusive nas operações aleatórias, sem vetores gerados antes.

## Estrutura

![Arquitetura do ambiente UVM](../../docs/figures/uvm_arquitetura.png)

O teste cria o `soc_env` e inicia a sequence. O driver carrega a memória por backdoor e libera o
reset; o firmware configura o DMA. O monitor observa o barramento e publica cada operação para o
reference model, o scoreboard e a cobertura.

```
verif/uvm/
├── agents/soc_agent/   agente: interface, transação, configuração, sequencer, driver,
│                       monitor, agente, sequences e pacote
├── env/                reference model, scoreboard, cobertura, env e pacote
├── tests/              teste base, testes derivados e pacote
├── top/                top_tb: clock, DUT, interface, config_db e run_test()
└── regress/            logs da última regressão, do merge e da injeção de erro
```

| Arquivo | Função |
|---|---|
| `agents/soc_agent/soc_if.sv` | interface: `rst`, `irq`, sinais internos observados (`dbus_*`, `acc_*`, `memb_*`, `instr`), tasks de backdoor da memória, assertions AST-01 a AST-06, cobertura de instruções (COV-10) e de acesso simultâneo (COV-11) |
| `agents/soc_agent/soc_seq_item.sv` | transação: M, N, K, endereços, IRQ_EN, RESTART, modo de dados extremos, A e B (`rand`, com constraints); C, latência e relatório do firmware (preenchidos pelo monitor) |
| `agents/soc_agent/soc_config.sv` | configuração do agente: virtual interface, `is_active`, `ARRAY_SIZE`, `BUF_DEPTH`, timeout |
| `agents/soc_agent/soc_sequencer.sv` | sequencer parametrizado com a transação |
| `agents/soc_agent/soc_driver.sv` | reset, carga da memória por backdoor, liberação do reset e espera do fim (com timeout) |
| `agents/soc_agent/soc_monitor.sv` | observação passiva: configuração pelo barramento, A e B no START, latência e `irq` no DONE, C e relatório no fim; publica no analysis port |
| `agents/soc_agent/soc_agent.sv` | cria e conecta sequencer, driver e monitor |
| `agents/soc_agent/soc_sequences.sv` | sequences dirigida (`soc_directed_seq`) e aleatória (`soc_random_seq`) |
| `agents/soc_agent/soc_agent_pkg.sv` | pacote do agente |
| `env/soc_ref_model.sv` | calcula C e o relatório esperados a partir das entradas observadas e publica para o scoreboard |
| `env/soc_scoreboard.sv` | compara C elemento a elemento e cada campo do relatório, acusa operações pendentes e imprime o veredito |
| `env/soc_coverage.sv` | cobertura funcional (`uvm_subscriber` ligado ao monitor): `cg_soc`, `cg_data` e `cg_result` |
| `env/soc_env.sv`, `env/soc_env_pkg.sv` | criação e conexões TLM dos componentes; pacote |
| `tests/soc_base_test.sv` | teste base: configuração, `config_db`, criação do env, impressão da topologia |
| `tests/soc_directed_test.sv`, `tests/soc_random_test.sv` | testes derivados (ver tabela abaixo) |
| `tests/soc_tests_pkg.sv` | pacote dos testes |
| `top/top_tb.sv` | top do testbench |

Arquivos de suporte: [`sim/filelists/uvm.f`](../../sim/filelists/uvm.f) (lista de compilação),
[`sim/Makefile`](../../sim/Makefile) (alvos `uvm*`), [`sim/merge_cov.tcl`](../../sim/merge_cov.tcl)
(merge da cobertura) e [`sw/firmware/`](../../sw/firmware/) (fonte e `.hex` do firmware).

## Como rodar

Todos os comandos rodam de dentro de `sim/`, no servidor com o Xcelium.

```sh
cd sim
make clean                                   # remove artefatos (xcelium.d, cov_work, logs)
make uvm                                     # teste dirigido, ARRAY_SIZE = 4, seed 1
make uvm UVM_TEST=soc_random_test SEED=7     # teste aleatório com outra seed
make uvm ARRAY_SIZE=8                        # outra configuração da malha (2, 4 ou 8)
make uvm-waves                               # grava formas de onda e abre o SimVision
make waves                                   # reabre o waves.shm existente, sem simular de novo
make uvm-err                                 # injeta uma falha no RTL (deve terminar em TEST FAIL)
make uvm-regress                             # regressão completa (63 execuções)
make cov-merge                               # cobertura acumulada da regressão (IMC)
```

| Variável | Padrão | Significado |
|---|---|---|
| `UVM_TEST` | `soc_directed_test` | teste a executar (`+UVM_TESTNAME`) |
| `ARRAY_SIZE` | `4` | tamanho da malha (2, 4 ou 8) |
| `SEED` | `1` | semente da randomização (`-svseed`); a mesma seed reproduz os mesmos casos |
| `NTXNS` | (vazio = 15) | número de operações do `soc_random_test` (plusarg `+NTXNS=<n>`) |
| `REGRESS_NSEEDS` | `20` | número de seeds do teste aleatório na regressão |
| `REGRESS_SEEDS` | `1` a `REGRESS_NSEEDS` | seeds usadas na regressão (pode ser dada explicitamente) |
| `REGRESS_NTXNS` | `40` | operações por execução do teste aleatório na regressão |
| `COV` | `1` | coleta de cobertura (`1` liga, `0` desliga); ex.: `make uvm COV=0` |

Exemplos: `make uvm UVM_TEST=soc_random_test SEED=7 NTXNS=40` (uma execução maior);
`make uvm-regress REGRESS_NSEEDS=3 REGRESS_NTXNS=10` (regressão rápida).

Cada execução gera `uvm_<teste>_s<ARRAY_SIZE>_seed<SEED>.log`, que termina com o resumo da
cobertura, o resumo do scoreboard, a contagem de `UVM_ERROR`/`UVM_FATAL` e o veredito
`TEST PASS` ou `TEST FAIL`. A regressão apaga os logs e a cobertura das execuções anteriores e gera
`regress_summary.log`, com o veredito e a cobertura de cada execução, o número de execuções
aprovadas e o total de operações conferidas pelo scoreboard.

## Testes

| Teste | Operações | O que verifica | Resultado esperado |
|---|---|---|---|
| `soc_directed_test` | 7 | (1) um bloco S × S com K = 8 e START repetido durante o BUSY; (2) 8 × 8 × 24: tiling em M, N e K, com IRQ_EN = 1; (3) pior caso, todos os elementos −128 com K = 17 (dois pedaços de K); (4) matriz zero com K = 1; (5–7) fronteiras do tiling em K: K = 16 (buffer cheio), 32 (dois pedaços cheios, com START repetido) e 33 (terceiro pedaço com um elemento) | `TEST PASS`, 7 operações corretas |
| `soc_random_test` | 15 (`+NTXNS`) | M e N múltiplos de `ARRAY_SIZE` (2 a 16), K de 1 a 48, matrizes não quadradas, IRQ_EN e RESTART aleatórios; dados com ~10% de −128, 0 e 127 cada; em ~25% das operações, **modo de dados extremos** (A e B só em −128, −127 e 127), que leva C acima de 2^17 | `TEST PASS`, todas as operações corretas |
| `make uvm-err` | 7 | `soc_directed_test` com `+define+INJECT_BUG`, que faz o DMA gravar o primeiro elemento de cada bloco de C com +1 | `TEST FAIL`, com o scoreboard apontando os 10 elementos divergentes (um por bloco) |

A regressão (`make uvm-regress`) executa o teste dirigido com `ARRAY_SIZE` = 2, 4 e 8 e o teste
aleatório com 20 seeds × 40 operações em cada tamanho: 63 execuções e 2 421 operações conferidas.

## Checagem automática

- **Scoreboard:** compara cada elemento de C com o esperado (operação, dimensões, linha, coluna,
  valor esperado e obtido) e cada campo do relatório do firmware:

  | Campo | Esperado | Feature |
  |---|---|---|
  | STATUS e CYCLES logo após o reset | 0 | RST-01 |
  | leitura de volta de ADDR_A/B/C e DIM_M/N/K | igual ao configurado | REG-01 |
  | INFO | `ARRAY_SIZE` | REG-01 |
  | CYCLES após o DONE | modelo de desempenho (inalterado com o START repetido) | REG-04, REG-02 |
  | STATUS após o W1C | 0 | REG-03 |
  | `irq` no DONE e após o W1C | `IRQ_EN` e 0 | REG-03 |
  | contador do polling | diferente de 0 (a CPU escreveu na memória durante a operação) | MEM-01 |

  No `check_phase`, acusa operações sem par entre observado e esperado.
- **Assertions** (em `soc_if.sv`); uma falha gera `` `uvm_error("SVA", ...) `` e entra na
  contagem de `UVM_ERROR` e no veredito:

  | ID | Propriedade |
  |---|---|
  | AST-01 | `acc_start` ⇒ `acc_busy` no ciclo seguinte |
  | AST-02 | `acc_done` dura exatamente 1 ciclo |
  | AST-03 | toda escrita da CPU na memória com o acelerador ocupado cai fora da região de C (autonomia do DMA). A região é a da operação em curso, de `ADDR_C` até `ADDR_C + M·N·4`, capturada no barramento quando o firmware programa o DMA. O antecedente é exercitado pela escrita do contador do polling (COV-11) |
  | AST-04 | `acc_done` sobe exatamente `1 + klen + 2(S−1)` ciclos após o `acc_start` (latência de cada passagem) |
  | AST-05 | toda escrita do DMA na memória cai na região de C |
  | AST-06 | durante o reset, `acc_busy`, `irq` e `memb_we` valem 0 |

- **Marcador em C:** a região de C é preenchida com `0xDEADBEEF` antes de cada operação, para que
  um elemento não gravado pelo DMA apareça como divergência.

## Cobertura funcional

Amostrada a partir das transações publicadas pelo monitor (`soc_coverage`), com os IDs do plano
de verificação:

| ID | Coverpoint / cross | Bins | Justificativa |
|---|---|---|---|
| COV-01 | `cp_array_size` | 2, 4, 8 | as três configurações da malha |
| COV-02 | `cp_k_blocks` | 1, 2, ≥ 3 passagens | tiling em K (K / `BUF_DEPTH`, arredondado para cima) |
| COV-03 | `cp_k_boundary` | K = 1, 16, 17, 32, 33 | fronteiras do tiling em K |
| COV-04 | `cp_m_blocks`, `cp_n_blocks` | 1, ≥ 2 blocos | tiling em M e N, medido em blocos de S |
| COV-05 | `cp_irq_mode` | polling, irq | IRQ_EN = 0 e 1 |
| COV-06 | `cx_blocks_k_irq` | blocos em M × passagens em K × término | tiling combinado com os dois modos |
| COV-07 | `cg_data.cp_val` | −128, 0, 127 | extremos de A e B |
| COV-08 | `cp_restart` | sem e com START repetido | REG-02 |
| COV-09 | `cx_restart_irq` | restart × término | restart nos dois modos |
| COV-12 | `cx_m_s`, `cx_n_s` | M e N ∈ {2, 4, 8, 16} × S | dimensões absolutas em cada malha; combinações impossíveis (M < S) em `ignore_bins` |
| COV-13 | `cp_forma` | M = N, M > N, M < N | matrizes quadradas e não quadradas |
| COV-14 | `cx_kblk_klen` | passagens × último pedaço (1, parcial, cheio) | tamanho do último pedaço de K, calculado com `BUF_DEPTH` |
| COV-15 | `cx_mn_blk_s`, `cx_kblk_s`, `cx_forma_s`, `cx_irq_s`, `cx_restart_s` | cada caso × S | cada situação exercitada em cada malha |
| COV-16 | `cg_result.cp_c` | C negativo e positivo em três faixas (limites 2^15 e 2^17) e zero | resultados que não caberiam em 16 bits; um sample por elemento de C |

O modelo tem **128 bins**. Na interface (`soc_if.sv`) ficam o COV-10 (`cg_instr`, tipos de
instrução executados pela CPU, 9 bins, peso 0, informativo) e o COV-11 (`cover property` da
escrita da CPU na memória com o acelerador ocupado).

A coleta de cobertura é habilitada por padrão em `make uvm` (`-coverage all`) e pode ser
desligada com `COV=0`. O percentual de cada covergroup e de cada item novo aparece no fim do log;
os bancos de dados ficam em `sim/cov_work/`. Cada execução usa um único `ARRAY_SIZE`, então os bins
que dependem de S só fecham no merge: depois da regressão, `make cov-merge` combina as 63
execuções no IMC e imprime a cobertura acumulada. Para abrir o resultado na interface gráfica do
IMC: `imc -load cov_work/scope/merged &`.

## Resultados da regressão atual

![Cobertura acumulada da regressão no IMC](../../docs/figures/cobertura_v2.png)

| Métrica | Resultado |
|---|---|
| Execuções (`make uvm-regress`) | 63/63 `TEST PASS`, 0 `UVM_ERROR` |
| Operações conferidas pelo scoreboard | 2 421 |
| Cobertura funcional do ambiente (merge) | **100%** (128 de 128 bins) |
| Cobertura funcional total no IMC (covergroups + assertions) | **100%** (279 de 279), incluindo COV-10 (9/9) e COV-11 |
| Assertions | 14/14 itens exercitados, nenhuma falha |
| Cobertura de FSM (DMA e acelerador) | 100% |
| Cobertura de código do DUT | bloco 91,5%, expressão 96,5%, toggle 70,3% |
| Injeção de erro (`make uvm-err`) | `TEST FAIL` com 10 divergências (uma por bloco de C) |

O que falta na cobertura de código é estrutural: os bits altos dos endereços, dos registradores
de 32 bits do DMA e dos contadores não alternam com memória de 4 KB, e o firmware usa todos os
tipos de instrução, mas não todas as instruções do RV32I. As evidências estão em
[`regress/`](regress/): `regress_summary.txt` (veredito e cobertura de cada execução),
`cov_merge.txt` (merge no IMC) e `uvm_err.txt` (injeção de erro).

## Formas de onda (SimVision)

`make uvm-waves` abre o SimVision com a configuração [`sim/waves_demo.svcf`](../../sim/waves_demo.svcf):
cinco grupos na ordem de uma operação (E1 a CPU configura o DMA, E2 o DMA carrega A e B, E3 a
malha calcula, E4 o DMA grava C, E5 o término) e grupos de detalhe fechados. Os valores de C e
dos buffers aparecem em decimal com sinal pelas cópias `dbg_*` declaradas no `top_tb`.
