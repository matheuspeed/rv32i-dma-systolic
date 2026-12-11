// Gerado por syn/scripts/gen_rom.py a partir de sw/firmware/firmware.hex. Não editar.
// ROM do firmware para a síntese: substitui rtl/mem/imem.v (que usa $readmemh).
module imem (
    input  wire [31:0] addr,
    output reg  [31:0] inst
);
    always @(*) begin
        case (addr[9:2])
            8'd0  : inst = 32'h00010537;
            8'd1  : inst = 32'h00000593;
            8'd2  : inst = 32'h00000413;
            8'd3  : inst = 32'h00452283;
            8'd4  : inst = 32'h0255a223;
            8'd5  : inst = 32'h02052283;
            8'd6  : inst = 32'h0255a423;
            8'd7  : inst = 32'h0005a283;
            8'd8  : inst = 32'h00552423;
            8'd9  : inst = 32'h0045a283;
            8'd10 : inst = 32'h00552623;
            8'd11 : inst = 32'h0085a283;
            8'd12 : inst = 32'h00552823;
            8'd13 : inst = 32'h00c5a283;
            8'd14 : inst = 32'h00552a23;
            8'd15 : inst = 32'h0105a283;
            8'd16 : inst = 32'h00552c23;
            8'd17 : inst = 32'h0145a283;
            8'd18 : inst = 32'h00552e23;
            8'd19 : inst = 32'h0185a383;
            8'd20 : inst = 32'h00139393;
            8'd21 : inst = 32'h0013e393;
            8'd22 : inst = 32'h00752023;
            8'd23 : inst = 32'h0205a283;
            8'd24 : inst = 32'h00028463;
            8'd25 : inst = 32'h00752023;
            8'd26 : inst = 32'h00140413;
            8'd27 : inst = 32'h0485a823;
            8'd28 : inst = 32'h00452303;
            8'd29 : inst = 32'h00237313;
            8'd30 : inst = 32'hfe0308e3;
            8'd31 : inst = 32'h00850613;
            8'd32 : inst = 32'h02c58693;
            8'd33 : inst = 32'h00800713;
            8'd34 : inst = 32'h00000097;
            8'd35 : inst = 32'h024080e7;
            8'd36 : inst = 32'h00200293;
            8'd37 : inst = 32'h00552223;
            8'd38 : inst = 32'h00452283;
            8'd39 : inst = 32'h0455a623;
            8'd40 : inst = 32'h00100293;
            8'd41 : inst = 32'h0055ae23;
            8'd42 : inst = 32'h0000006f;
            8'd43 : inst = 32'h00400793;
            8'd44 : inst = 32'h00062283;
            8'd45 : inst = 32'h0056a023;
            8'd46 : inst = 32'h00f60633;
            8'd47 : inst = 32'h00f686b3;
            8'd48 : inst = 32'hfff70713;
            8'd49 : inst = 32'hfe0716e3;
            8'd50 : inst = 32'h00008067;
            default: inst = 32'h00000013;   // nop (addi x0, x0, 0)
        endcase
    end
endmodule
