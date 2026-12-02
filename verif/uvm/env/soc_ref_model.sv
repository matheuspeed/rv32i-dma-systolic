class soc_ref_model extends uvm_subscriber #(soc_seq_item);
    `uvm_component_utils(soc_ref_model)

    uvm_analysis_port #(soc_seq_item) exp_ap;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        exp_ap = new("exp_ap", this);
    endfunction

    virtual function void write(soc_seq_item t);
        soc_seq_item exp;
        int signed acc;

        exp = soc_seq_item::type_id::create("exp");
        exp.copy(t);
        exp.C = new[t.M * t.N];

        for (int unsigned i = 0; i < t.M; i++) begin
            for (int unsigned j = 0; j < t.N; j++) begin
                acc = 0;
                for (int unsigned k = 0; k < t.K; k++) begin
                    acc += int'(t.A[i * t.K + k]) * int'(t.B[k * t.N + j]);
                end
                exp.C[i * t.N + j] = acc;
            end
        end

        // Relatório esperado do firmware
        exp.status_rst = 0;                          // RST-01: após o reset, nem BUSY nem DONE
        exp.cycles_rst = 0;                          // RST-01
        exp.rb_cfg[0]  = t.addr_a;                   // REG-01: leitura de volta = valor escrito
        exp.rb_cfg[1]  = t.addr_b;
        exp.rb_cfg[2]  = t.addr_c;
        exp.rb_cfg[3]  = t.M;
        exp.rb_cfg[4]  = t.N;
        exp.rb_cfg[5]  = t.K;                      
        exp.info       = t.array_size_cfg;           // REG-01
        exp.cycles_hw  = expected_cycles(t.M, t.N, t.K, t.array_size_cfg, t.buf_depth_cfg);  // REG-04 e REG-02
        exp.status_w1c = 0;                          // REG-03: o W1C limpou o DONE
        exp.irq_done   = t.irq_en;                   // REG-03: irq = DONE & IRQ_EN
        exp.irq_w1c    = 0;                          // REG-03: o irq cai com o W1C
        
        exp_ap.write(exp);
    endfunction

    function int unsigned expected_cycles(int unsigned M, int unsigned N, int unsigned K,
                                        int unsigned S, int unsigned D);
        int unsigned por_bloco = 0;
        int unsigned restante  = K;
        int unsigned klen;

        if (D == 0 || S == 0)
            `uvm_fatal("REFM", "expected_cycles: BUF_DEPTH ou ARRAY_SIZE igual a zero")

        // pedaços de K: D, D, ..., e o resto no último
        while (restante > 0) begin
            klen       = (restante > D) ? D : restante;
            por_bloco += 4*S*klen + klen + 2*(S-1) + 3;
            restante  -= klen;
        end
        por_bloco += S*S;                       // gravação dos S² elementos de C
        
        return (M/S) * (N/S) * por_bloco + 1;   // todos os blocos + FINISH
    endfunction
endclass