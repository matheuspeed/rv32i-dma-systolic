#!/usr/bin/env python3
"""Gera a ROM sintetizável do firmware para a síntese lógica.

Lê sw/firmware/firmware.hex (uma palavra de 32 bits em hexadecimal por linha) e
escreve syn/rtl/imem_rom.v: um módulo `imem` com as mesmas portas de
rtl/mem/imem.v, mas com o conteúdo num `case` em vez de $readmemh, que a síntese
ignora. O script de síntese lê este arquivo no lugar de rtl/mem/imem.v.

Uso (de qualquer pasta):  python3 syn/scripts/gen_rom.py
"""
import os
import sys

AQUI = os.path.dirname(os.path.abspath(__file__))
RAIZ = os.path.normpath(os.path.join(AQUI, "..", ".."))
HEX = os.path.join(RAIZ, "sw", "firmware", "firmware.hex")
SAIDA = os.path.join(RAIZ, "syn", "rtl", "imem_rom.v")

PALAVRAS = 256   # mesmo tamanho da imem original (mem [0:255])
IDX_W = 8        # bits de índice: log2(256); o endereço é por palavra, addr[9:2]
NOP = 0x00000013  # addi x0, x0, 0


def main():
    with open(HEX) as f:
        prog = [int(linha, 16) for linha in f if linha.strip()]

    if len(prog) > PALAVRAS:
        sys.exit(f"erro: {len(prog)} instruções não cabem em {PALAVRAS} palavras")

    hi = IDX_W + 1   # bit mais alto do índice em addr
    linhas = [
        "// Gerado por syn/scripts/gen_rom.py a partir de sw/firmware/firmware.hex. Não editar.",
        "// ROM do firmware para a síntese: substitui rtl/mem/imem.v (que usa $readmemh).",
        "module imem (",
        "    input  wire [31:0] addr,",
        "    output reg  [31:0] inst",
        ");",
        "    always @(*) begin",
        f"        case (addr[{hi}:2])",
    ]
    for i, palavra in enumerate(prog):
        linhas.append(f"            {IDX_W}'d{i:<3}: inst = 32'h{palavra:08x};")
    linhas += [
        f"            default: inst = 32'h{NOP:08x};   // nop (addi x0, x0, 0)",
        "        endcase",
        "    end",
        "endmodule",
        "",
    ]

    os.makedirs(os.path.dirname(SAIDA), exist_ok=True)
    with open(SAIDA, "w") as f:
        f.write("\n".join(linhas))
    print(f"{len(prog)} instruções gravadas em {os.path.relpath(SAIDA, RAIZ)}")


if __name__ == "__main__":
    main()
