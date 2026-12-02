class soc_seq_item extends uvm_sequence_item;
    rand int unsigned   M;
    rand int unsigned   N;
    rand int unsigned   K;
    rand bit            irq_en;
    rand bit            restart;      // 1 = firmware escreve START de novo com o DMA ocupado (REG-02)
    rand bit            modo_extremo; // 1 = A e B só com valores de módulo alto (COV-16)
    rand logic [11:0]   addr_a;
    rand logic [11:0]   addr_b;
    rand logic [11:0]   addr_c;

    rand byte signed    A[];
    rand byte signed    B[];

    // Campos de resposta / monitoramento
    int signed          C[];
    int unsigned        latency_cycles;
    int unsigned        array_size_cfg;
    int unsigned        buf_depth_cfg;

    // Relatório gravado pelo firmware, lido pelo monitor
    logic [31:0]        status_rst;    // 0x024: STATUS logo após o reset    (RST-01)
    logic [31:0]        cycles_rst;    // 0x028: CYCLES logo após o reset    (RST-01)
    logic [31:0]        rb_cfg[6];     // 0x02C-0x040: ADDR_A/B/C, M, N, K   (REG-01)
    logic [31:0]        cycles_hw;     // 0x044: CYCLES após o DONE          (REG-04)
    logic [31:0]        info;          // 0x048: INFO                        (REG-01)
    logic [31:0]        status_w1c;    // 0x04C: STATUS após o W1C           (REG-03)
    logic               irq_w1c;       // pino irq ao fim do firmware        (REG-03)
    logic               irq_done;      // pino irq quando a CPU vê o DONE    (REG-03)
    logic [31:0]        poll_count;    // 0x050: voltas do polling           (MEM-01, AST-03)

    constraint c_restart {
        restart dist {0 := 3, 1 := 1};    // ~25% das operações com restart
    }

    constraint c_modo {
        modo_extremo dist {0 := 3, 1 := 1};   // ~25% das operações com dados extremos
    }

    constraint c_dims {
        M inside {2, 4, 8, 16};
        N inside {2, 4, 8, 16};
        K inside {[1:48]};    // até 3 pedaços cheios com BUF_DEPTH = 16
        (M * K) <= 1024;
        (K * N) <= 1024;
        (M * N) <= 256;
    }

    constraint c_addrs {
        addr_a == 12'h400;
        addr_b == 12'h800;
        addr_c == 12'hC00;
    }

    constraint c_sizes {
        A.size() == M * K;
        B.size() == K * N;
    }

    // COV-07: ~10% de -128, 0 e 127 cada. ':/' divide o peso 70 entre os 254 valores do
    // meio; com ':=' cada um receberia peso 70 e os extremos quase nunca sairiam.
    // COV-16: no modo extremo, só valores de módulo alto, para C passar de 2^17.
    constraint c_data_dist {
        foreach (A[i]) {
            if (modo_extremo) A[i] inside {-128, -127, 127};
            else              A[i] dist { -128 := 10, 0 := 10, 127 := 10, [-127:126] :/ 70 };
        }
        foreach (B[i]) {
            if (modo_extremo) B[i] inside {-128, -127, 127};
            else              B[i] dist { -128 := 10, 0 := 10, 127 := 10, [-127:126] :/ 70 };
        }
    }

    `uvm_object_utils_begin(soc_seq_item)
        `uvm_field_int(M, UVM_ALL_ON | UVM_DEC)
        `uvm_field_int(N, UVM_ALL_ON | UVM_DEC)
        `uvm_field_int(K, UVM_ALL_ON | UVM_DEC)
        `uvm_field_int(irq_en, UVM_ALL_ON)
        `uvm_field_int(addr_a, UVM_ALL_ON | UVM_HEX)
        `uvm_field_int(addr_b, UVM_ALL_ON | UVM_HEX)
        `uvm_field_int(addr_c, UVM_ALL_ON | UVM_HEX)
        `uvm_field_int(latency_cycles, UVM_ALL_ON | UVM_DEC)
        `uvm_field_int(array_size_cfg, UVM_ALL_ON | UVM_DEC)
        `uvm_field_int(buf_depth_cfg, UVM_ALL_ON | UVM_DEC)
        `uvm_field_array_int(A, UVM_ALL_ON)
        `uvm_field_array_int(B, UVM_ALL_ON)
        `uvm_field_array_int(C, UVM_ALL_ON)
        `uvm_field_int(restart, UVM_ALL_ON)
        `uvm_field_int(status_rst, UVM_ALL_ON | UVM_HEX)
        `uvm_field_int(cycles_rst, UVM_ALL_ON | UVM_DEC)
        `uvm_field_sarray_int(rb_cfg, UVM_ALL_ON | UVM_HEX)
        `uvm_field_int(cycles_hw, UVM_ALL_ON | UVM_DEC)
        `uvm_field_int(info, UVM_ALL_ON | UVM_HEX)
        `uvm_field_int(status_w1c, UVM_ALL_ON | UVM_HEX)
        `uvm_field_int(irq_w1c, UVM_ALL_ON | UVM_BIN)
        `uvm_field_int(irq_done, UVM_ALL_ON | UVM_BIN)
        `uvm_field_int(poll_count, UVM_ALL_ON | UVM_DEC)
        `uvm_field_int(modo_extremo, UVM_ALL_ON)
    `uvm_object_utils_end

    function new(string name = "soc_seq_item");
        super.new(name);
    endfunction

    virtual function string convert2string();
        return $sformatf("MatMul(M=%0d, N=%0d, K=%0d, IRQ_EN=%0b, RESTART=%0b, EXTREMO=%0b, Cycles=%0d)",
                            M, N, K, irq_en, restart, modo_extremo, latency_cycles);
    endfunction
endclass
