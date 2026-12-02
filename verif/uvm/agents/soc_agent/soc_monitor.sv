class soc_monitor extends uvm_monitor;
    `uvm_component_utils(soc_monitor)

    soc_config cfg;
    uvm_analysis_port #(soc_seq_item) ap;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        ap = new("ap", this);
    endfunction

    virtual function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(soc_config)::get(this, "", "cfg", cfg))
            `uvm_fatal("NOVIF", "soc_config nao encontrado no uvm_config_db")
    endfunction

    virtual task run_phase(uvm_phase phase);
        logic [11:0]    obs_addr_a, obs_addr_b, obs_addr_c;
        int unsigned    obs_m, obs_n, obs_k;
        bit             obs_irq_en;
        int unsigned    cyc;
        bit             done_seen;
        soc_seq_item    tr;
        logic [31:0]    word;

        forever begin
            @(posedge cfg.vif.clk);
            if (!cfg.vif.rst && cfg.vif.dbus_we && cfg.vif.dbus_addr[16]) begin
                case (cfg.vif.dbus_addr[7:0])
                    8'h08: obs_addr_a = cfg.vif.dbus_wdata[11:0];
                    8'h0C: obs_addr_b = cfg.vif.dbus_wdata[11:0];
                    8'h10: obs_addr_c = cfg.vif.dbus_wdata[11:0];
                    8'h14: obs_m      = cfg.vif.dbus_wdata;
                    8'h18: obs_n      = cfg.vif.dbus_wdata;
                    8'h1C: obs_k      = cfg.vif.dbus_wdata;
                    8'h00: begin
                        obs_irq_en = cfg.vif.dbus_wdata[1];
                        if (cfg.vif.dbus_wdata[0]) begin
                            // CPU disparou CTRL.START = 1.
                            // A e B são lidos AGORA, antes de o DMA trabalhar: se o DMA
                            // escrevesse fora da região de C e corrompesse A ou B, o valor
                            // esperado ainda seria calculado a partir das entradas originais.
                            tr = soc_seq_item::type_id::create("tr");
                            tr.A = new[obs_m * obs_k];
                            tr.B = new[obs_k * obs_n];
                            foreach (tr.A[i]) tr.A[i] = signed'(cfg.vif.read_dmem_byte(obs_addr_a + i[11:0]));
                            foreach (tr.B[i]) tr.B[i] = signed'(cfg.vif.read_dmem_byte(obs_addr_b + i[11:0]));

                            // mede latência até o término
                            cyc = 0;
                            done_seen = 0;
                            while (cyc < cfg.timeout_cycles) begin
                                @(posedge cfg.vif.clk);
                                cyc++;

                                if (!done_seen && !cfg.vif.dbus_we && cfg.vif.dbus_addr == 32'h0001_0004 &&
                                    cfg.vif.dbus_rdata[1]) begin
                                    done_seen         = 1;
                                    tr.latency_cycles = cyc;
                                    tr.irq_done       = cfg.vif.irq;
                                end

                                if (cfg.vif.dbus_we && !cfg.vif.dbus_addr[16] && (cfg.vif.dbus_addr[11:0] == 12'h01C)) begin
                                    tr.irq_w1c = cfg.vif.irq;
                                    break;
                                end

                            end

                            tr.M              = obs_m;
                            tr.N              = obs_n;
                            tr.K              = obs_k;
                            tr.irq_en         = obs_irq_en;
                            tr.addr_a         = obs_addr_a;
                            tr.addr_b         = obs_addr_b;
                            tr.addr_c         = obs_addr_c;
                            tr.array_size_cfg = cfg.array_size;
                            tr.buf_depth_cfg  = cfg.buf_depth;
                            tr.poll_count = cfg.vif.read_dmem_word(12'h050);

                            tr.C = new[obs_m * obs_n];
                            foreach (tr.C[i]) tr.C[i] = signed'(cfg.vif.read_dmem_word(obs_addr_c + (i[11:0] * 4)));
                            // Relatório gravado pelo firmware (0x020-0x04C)
                            word              = cfg.vif.read_dmem_word(12'h020);
                            tr.restart        = word[0];
                            tr.status_rst     = cfg.vif.read_dmem_word(12'h024);
                            tr.cycles_rst     = cfg.vif.read_dmem_word(12'h028);
                            foreach (tr.rb_cfg[i]) tr.rb_cfg[i] = cfg.vif.read_dmem_word(12'h02C + i*4);
                            tr.cycles_hw      = cfg.vif.read_dmem_word(12'h044);
                            tr.info           = cfg.vif.read_dmem_word(12'h048);
                            tr.status_w1c     = cfg.vif.read_dmem_word(12'h04C);
                            `uvm_info("MON", $sformatf("Operacao concluida: %s", tr.convert2string()), UVM_MEDIUM)
                            ap.write(tr);
                        end
                    end
                    default: ;
                endcase
            end
        end
    endtask
endclass