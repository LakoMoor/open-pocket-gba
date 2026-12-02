module bios_rom(input clk, input enable, input [11:0] addr, output reg [31:0] word);
    (* ram_style = "block" *) reg [31:0] mem [0:4095];
    initial $readmemh("vendor/gbatang/gba_bios_normmatt.hex", mem);
    always @(posedge clk) if (enable) word <= mem[addr];
endmodule
