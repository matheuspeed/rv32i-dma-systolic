class soc_coverage extends uvm_subscriber #(soc_seq_item);
    `uvm_component_utils(soc_coverage)

    soc_seq_item tr;
    byte signed  sample_val;
    int signed   sample_c;     // elemento de C amostrado no cg_result
    int unsigned klen_ult;     // tamanho do último pedaço de K da operação

    // Limites dos bins de C (COV-16)
    localparam int LIM_16B    = 2**15;  // fora de [-2^15, 2^15) não caberia num acumulador de 16 bits
    localparam int LIM_GRANDE = 2**17;  // exige pelo menos 8 produtos máximos (128·128) com o mesmo sinal

    covergroup cg_soc;
        option.per_instance = 1;

        // COV-01: Configuração da malha (cada execução cobre um bin; a regressão,
        // com ARRAY_SIZE = 2, 4 e 8, fecha os três na cobertura acumulada)
        cp_array_size: coverpoint tr.array_size_cfg {
            bins s2 = {2};
            bins s4 = {4};
            bins s8 = {8};
        }
        // COV-02: Blocos de K: número de passagens por bloco de C (K / BUF_DEPTH, arredondado para cima)
        cp_k_blocks: coverpoint ((tr.K + tr.buf_depth_cfg - 1) / tr.buf_depth_cfg) iff (tr.buf_depth_cfg != 0) {
            bins one_blk  = {1};
            bins two_blks = {2};
            bins gt_two   = {[3:$]};
        }
        // COV-03: Fronteiras do tiling em K (plano de verificação, seção 6.2):
        // pedaço mínimo, buffer exatamente cheio e um elemento além do buffer,
        // onde o último pedaço tem klen = 1.
        cp_k_boundary: coverpoint tr.K {
            bins k1  = {1};    // menor pedaço possível
            bins k16 = {16};   // um pedaço com o buffer exatamente cheio
            bins k17 = {17};   // segundo pedaço com klen = 1
            bins k32 = {32};   // dois pedaços cheios
            bins k33 = {33};   // terceiro pedaço com klen = 1
        }
        // COV-04: Dimensões M e N medidas em blocos de ARRAY_SIZE (laços ti e tj do DMA).
        // Em blocos, todos os bins são alcançáveis em qualquer configuração; em valores
        // absolutos, M = 2 ou 4 seriam impossíveis com ARRAY_SIZE = 8.
        cp_m_blocks: coverpoint (tr.M / tr.array_size_cfg) iff (tr.array_size_cfg != 0) {
            bins one   = {1};
            bins multi = {[2:$]};
        }
        cp_n_blocks: coverpoint (tr.N / tr.array_size_cfg) iff (tr.array_size_cfg != 0) {
            bins one   = {1};
            bins multi = {[2:$]};
        }
        // COV-05: Modo de término
        cp_irq_mode: coverpoint tr.irq_en {
            bins polling = {1'b0};
            bins irq     = {1'b1};
        }
        // COV-06: cross blocos em M × passagens em K × término (Seção 7.2 do enunciado)
        cx_blocks_k_irq: cross cp_m_blocks, cp_k_blocks, cp_irq_mode;

        // COV-08: START repetido durante BUSY (REG-02)
        cp_restart: coverpoint tr.restart {
            bins sem_restart = {1'b0};
            bins com_restart = {1'b1};
        }

        // COV-09: restart exercitado nos dois modos de término
        cx_restart_irq: cross cp_restart, cp_irq_mode;

        // COV-12: dimensões em valor absoluto, por malha.
        // M e N precisam ser múltiplos de ARRAY_SIZE: as combinações impossíveis são ignoradas.
        cp_m: coverpoint tr.M { bins m2 = {2}; bins m4 = {4}; bins m8 = {8}; bins m16 = {16}; }
        cp_n: coverpoint tr.N { bins n2 = {2}; bins n4 = {4}; bins n8 = {8}; bins n16 = {16}; }

        cx_m_s: cross cp_array_size, cp_m {
            ignore_bins s4_m2  = binsof(cp_array_size.s4) && binsof(cp_m.m2);
            ignore_bins s8_m24 = binsof(cp_array_size.s8) && (binsof(cp_m.m2) || binsof(cp_m.m4));
        }
        cx_n_s: cross cp_array_size, cp_n {
            ignore_bins s4_n2  = binsof(cp_array_size.s4) && binsof(cp_n.n2);
            ignore_bins s8_n24 = binsof(cp_array_size.s8) && (binsof(cp_n.n2) || binsof(cp_n.n4));
        }

        // COV-13: forma da matriz C
        cp_forma: coverpoint ((tr.M == tr.N) ? 0 : ((tr.M > tr.N) ? 1 : 2)) {
            bins quadrada     = {0};
            bins mais_linhas  = {1};   // M > N
            bins mais_colunas = {2};   // M < N
        }

        // COV-14: tamanho do último pedaço de K (1, parcial ou buffer cheio), por número de pedaços
        cp_klen_ult: coverpoint ((klen_ult == 1) ? 0 : ((klen_ult == tr.buf_depth_cfg) ? 2 : 1))
                     iff (tr.buf_depth_cfg > 1) {
            bins um      = {0};
            bins parcial = {1};
            bins cheio   = {2};
        }
        cx_kblk_klen: cross cp_k_blocks, cp_klen_ult;

        // COV-15: cada caso exercitado em cada malha
        cx_mn_blk_s:  cross cp_m_blocks, cp_n_blocks, cp_array_size;
        cx_kblk_s:    cross cp_k_blocks, cp_array_size;
        cx_forma_s:   cross cp_forma, cp_array_size;
        cx_irq_s:     cross cp_irq_mode, cp_array_size;
        cx_restart_s: cross cp_restart, cp_array_size;
    endgroup

    // COV-07: Valores extremos
    covergroup cg_data;
        option.per_instance = 1;
        cp_val: coverpoint sample_val {
            bins min_neg = {-128};
            bins zero    = {0};
            bins max_pos = {127};
            bins others  = default;
        }
    endgroup

    // COV-16: faixa dos valores de C (um sample por elemento)
    covergroup cg_result;
        option.per_instance = 1;
        cp_c: coverpoint sample_c {
            bins neg_grande  = {[$ : -LIM_GRANDE]};
            bins neg_medio   = {[-LIM_GRANDE+1 : -LIM_16B-1]};
            bins neg_pequeno = {[-LIM_16B : -1]};
            bins zero        = {0};
            bins pos_pequeno = {[1 : LIM_16B-1]};
            bins pos_medio   = {[LIM_16B : LIM_GRANDE-1]};
            bins pos_grande  = {[LIM_GRANDE : $]};
        }
    endgroup

    function new(string name, uvm_component parent);
        super.new(name, parent);
        cg_soc  = new();
        cg_data = new();
        cg_soc.set_inst_name("cg_soc");
        cg_data.set_inst_name("cg_data");
        cg_result = new();
        cg_result.set_inst_name("cg_result");
    endfunction

    virtual function void write(soc_seq_item t);
        tr = t;
        klen_ult = (tr.buf_depth_cfg != 0) ? ((tr.K - 1) % tr.buf_depth_cfg) + 1 : 0;
        cg_soc.sample();
        foreach (tr.A[i]) begin sample_val = tr.A[i]; cg_data.sample(); end
        foreach (tr.B[i]) begin sample_val = tr.B[i]; cg_data.sample(); end
        foreach (tr.C[i]) begin sample_c   = tr.C[i]; cg_result.sample(); end
    endfunction

    virtual function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        `uvm_info("COV", $sformatf("Cobertura funcional: cg_soc=%.2f%% | cg_data=%.2f%% | cg_result=%.2f%%",
                                   cg_soc.get_inst_coverage(),
                                   cg_data.get_inst_coverage(),
                                   cg_result.get_inst_coverage()), UVM_NONE)
        `uvm_info("COV", $sformatf("  cg_soc: array_size=%.2f%% k_blocks=%.2f%% k_boundary=%.2f%% m_blocks=%.2f%% n_blocks=%.2f%% irq_mode=%.2f%% cross=%.2f%% restart=%.2f%% cross_restart=%.2f%%",
                                   cg_soc.cp_array_size.get_inst_coverage(),
                                   cg_soc.cp_k_blocks.get_inst_coverage(),
                                   cg_soc.cp_k_boundary.get_inst_coverage(),
                                   cg_soc.cp_m_blocks.get_inst_coverage(),
                                   cg_soc.cp_n_blocks.get_inst_coverage(),
                                   cg_soc.cp_irq_mode.get_inst_coverage(),
                                   cg_soc.cx_blocks_k_irq.get_inst_coverage(),
                                   cg_soc.cp_restart.get_inst_coverage(),
                                   cg_soc.cx_restart_irq.get_inst_coverage()), UVM_NONE)
        `uvm_info("COV", $sformatf("  cg_soc (novos): m_s=%.2f%% n_s=%.2f%% forma=%.2f%% kblk_klen=%.2f%% mn_blk_s=%.2f%% kblk_s=%.2f%% forma_s=%.2f%% irq_s=%.2f%% restart_s=%.2f%%",
                                   cg_soc.cx_m_s.get_inst_coverage(),
                                   cg_soc.cx_n_s.get_inst_coverage(),
                                   cg_soc.cp_forma.get_inst_coverage(),
                                   cg_soc.cx_kblk_klen.get_inst_coverage(),
                                   cg_soc.cx_mn_blk_s.get_inst_coverage(),
                                   cg_soc.cx_kblk_s.get_inst_coverage(),
                                   cg_soc.cx_forma_s.get_inst_coverage(),
                                   cg_soc.cx_irq_s.get_inst_coverage(),
                                   cg_soc.cx_restart_s.get_inst_coverage()), UVM_NONE)
    endfunction
endclass