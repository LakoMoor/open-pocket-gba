// GBA boot subset. Instruction and data ports return a word one CPU clock later.
module gba_boot(input cpu_clk, cpu_step, reset, pixel_clk, input [7:0] x, y,
                input [1:0] cart_bank, input [9:0] buttons, input [7:0] vcount, output [14:0] color, output reg passed,
                input [31:0] sd_insn, sd_data, output sd_fetch, sd_read,
                output [20:0] sd_pc, sd_addr, output audio_write, output [7:0] audio_addr, output [31:0] audio_word, output [3:0] audio_be, input no_cart);
    wire [31:0] pc, addr, wd;
    wire cpu_fetch, cpu_access, wr;
    wire fetch = cpu_step && cpu_fetch;
    wire access_en = cpu_step && cpu_access;
    wire [3:0] be;
    reg [31:0] insn, rd;
    gba_cpu cpu(.clk(cpu_clk), .rst(reset), .cpu_restart(reset), .cpu_en(cpu_step),
        .fiq(1'b0), .irq(1'b0), .ram_abort(1'b0), .rom_abort(1'b0),
        .rom_addr(pc), .rom_en(cpu_fetch), .rom_data(insn), .ram_addr(addr),
        .ram_cen(cpu_access), .ram_wen(wr), .ram_flag(be), .ram_wdata(wd),
        .ram_rdata(rd), .thumb());

`ifdef TEST_CART
    localparam CART_BITS = `CART_BITS;
`else
    localparam CART_BITS = 9;
`endif
    reg [31:0] cart [0:(1<<CART_BITS)-1];
    wire [31:0] bios_fetch, bios_q;
    bios_rom instruction_rom(cpu_clk, fetch, pc[13:2], bios_fetch);
    bios_rom data_rom(cpu_clk, access_en, addr[13:2], bios_q);
    reg cart_selected;
    reg [31:0] cart_insn;
`ifdef TEST_CART
    initial $readmemh(`CART_HEX, cart);
`else
    initial $readmemh("cart/library.hex", cart);
`endif
`ifdef TEST_CART
    wire [CART_BITS-1:0] fetch_word = pc[CART_BITS+1:2], data_word = addr[CART_BITS+1:2];
`else
    wire [8:0] fetch_word = {cart_bank,pc[8:2]}, data_word = {cart_bank,addr[8:2]};
`endif
    always @(posedge cpu_clk) if (fetch) begin
        cart_selected <= pc[27:25] >= 4 && pc[27:25] <= 6;
        cart_insn <= cart[fetch_word];
    end
    wire external_cart = cart_bank == 3 && !no_cart;
    assign sd_pc = pc[22:2];
    assign sd_addr = addr[22:2];
    assign sd_fetch = external_cart && fetch && pc[27:25] >= 4 && pc[27:25] <= 6;
    assign sd_read = external_cart && access_en && !wr && addr[27:25] >= 4 && addr[27:25] <= 6;
    assign insn = cart_selected ? (no_cart ? {pc[16:1]+16'd1,pc[16:1]} : external_cart ? sd_insn : cart_insn) : bios_fetch;

    reg [31:0] iwram [0:8191];
    reg [31:0] iw_q, cart_q;
    reg [7:0] region;
    reg [31:0] io_q;
    reg [15:0] dispcnt, bg0cnt;
    wire write = access_en && wr && !reset;
    assign audio_write=write && addr[31:8]==24'h040000;
    assign audio_addr=addr[7:0];
    assign audio_word=wd;
    assign audio_be=be;
    wire iw_write = write && addr[27:24] == 3;
    always @(posedge cpu_clk) begin
        if (access_en) begin
            region <= addr[31:24];
            cart_q <= cart[data_word];
            iw_q <= iwram[addr[14:2]];
            case (addr[23:2])
                1: io_q <= {8'h0,vcount,16'h0};
                'h4c: io_q <= {22'b0,~buttons};
                default: io_q <= 0;
            endcase
        end
        for (int i=0; i<4; i++) if (iw_write && be[i])
            iwram[addr[14:2]][i*8+:8] <= wd[i*8+:8];
        if (reset) begin
            passed <= 0;
            dispcnt <= 0;
            bg0cnt <= 0;
        end else if (write) begin
            if (addr == 32'h04fff000 && wd == 32'h47424121 && be == 15) passed <= 1;
            if (addr == 32'h04000000) dispcnt <= wd[15:0];
            if (addr == 32'h04000008) bg0cnt <= wd[15:0];
        end
    end
    always_comb case (region)
        0: rd = bios_q;
        3: rd = iw_q;
        4: rd = io_q;
        8,9,10,11,12,13: rd = no_cart ? {addr[16:1]+16'd1,addr[16:1]} : external_cart ? sd_data : cart_q;
        default: rd = 0;
    endcase

    // A single character block and map fit in the compact BG0 video memory.
    wire [1:0] char_block = bg0cnt[3:2];
    wire [4:0] map_block = bg0cnt[12:8];
    reg [31:0] tiles [0:4095], maps [0:511], palette [0:127];
    for (genvar i=0; i<4; i++) begin
        always @(posedge cpu_clk) if (write && be[i]) begin
            if (addr[31:24] == 8'h06 && addr[23:14] == {8'b0,char_block} && addr[23:11] != {8'b0,map_block})
                tiles[addr[13:2]][8*i+:8] <= wd[8*i+:8];
            if (addr[31:24] == 8'h06 && addr[23:11] == {8'b0,map_block})
                maps[addr[10:2]][8*i+:8] <= wd[8*i+:8];
            if (addr[31:9] == (32'h05000000 >> 9))
                palette[addr[8:2]][8*i+:8] <= wd[8*i+:8];
        end
    end
    reg [31:0] map_q, tile_q, pal_q;
    reg map_half, pal_half;
    reg [2:0] tx, ty, nibble;
    reg [3:0] bank;
    wire [15:0] entry = map_half ? map_q[31:16] : map_q[15:0];
    wire [3:0] index = tile_q[nibble*4+:4];
    wire [7:0] pen = index == 0 ? 0 : {bank,index};
    always @(posedge pixel_clk) begin
        map_q <= maps[{y[7:3],x[7:4]}];
        map_half <= x[3];
        tx <= x[2:0];
        ty <= y[2:0];
        tile_q <= tiles[{entry[8:0],ty ^ {3{entry[11]}}}];
        nibble <= tx ^ {3{entry[10]}};
        bank <= entry[15:12];
        pal_q <= palette[pen[7:1]];
        pal_half <= pen[0];
    end
    assign color = dispcnt[8] && !dispcnt[7] && dispcnt[2:0] == 0 && bg0cnt[12:8] == map_block ?
                   (pal_half ? pal_q[30:16] : pal_q[14:0]) : 15'h0;
endmodule
