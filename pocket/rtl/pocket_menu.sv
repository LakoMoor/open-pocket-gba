// Pocket list menu. Both HDMI and the USB capture sample this compositor.
module pocket_menu(input clk, reset, menu_key, reset_key, input [11:0] pad,
    input [7:0] x,y, input [14:0] game, output logic [14:0] color,
    output logic opened, restart, output logic [1:0] cart,
    input [2:0] sd_status, input [63:0] filename, input launched,
    output logic scan, load_file, output logic [7:0] file_index, input controller_connected, output logic cart_present);
    localparam HOME=0, LIBRARY=1, DISPLAY=2, CONTROLS=3, INFO=4, CARD=5;
    reg [2:0] page, selected;
    reg scanlines;
    wire [7:0] keys = {reset_key,menu_key || (&pad[3:2]),pad[3],pad[0],pad[8],pad[7],pad[5],pad[4]};
    reg [7:0] prev;
    wire [7:0] press = keys & ~prev;
    wire [2:0] last = page==HOME ? 5 : page==LIBRARY || page==CARD ? 3 : page==DISPLAY ? 1 : 0;
    always @(posedge clk) begin
        prev <= keys;
        restart <= 0; scan <= 0; load_file <= 0;
        if (reset) begin
            opened <= 0; cart_present <= 0; page <= HOME; selected <= 0; cart <= 0; scanlines <= 0;
            prev <= 0; file_index <= 0;
        end else if (launched) begin
            cart_present <= 1; cart <= 3; restart <= 1; opened <= 0;
        end else if (page == CARD && sd_status == 1) begin
            // Keep navigation and cartridge memory stable until the read finishes.
        end else if (press[7]) begin
            restart <= 1; opened <= 0;
        end else if (press[6]) begin
            opened <= !opened; page <= HOME; selected <= 0;
        end else if (opened) begin
            if (press[4] || press[5]) begin
                if (page == HOME || press[5]) opened <= 0;
                selected <= 0; page <= HOME;
            end else if (press[0]) selected <= selected==0 ? last : selected-1'b1;
            else if (press[1]) selected <= selected==last ? 0 : selected+1'b1;
            else if (press[3] || press[2]) begin
                case (page)
                    HOME: case (selected)
                        0: page <= LIBRARY;
                        1: opened <= 0;
                        2: begin restart <= 1; opened <= 0; end
                        3: page <= DISPLAY;
                        4: page <= CONTROLS;
                        5: page <= INFO;
                    endcase
                    LIBRARY: if (selected == 3) begin page <= CARD; file_index <= 0; scan <= 1; end
                    else begin cart_present <= 1; cart <= selected[1:0]; opened <= 0; restart <= 1; end
                    CARD: case (selected)
                        0: if (sd_status == 2) begin
                            if (cart == 3) begin cart_present <= 0; cart <= 0; restart <= 1; end
                            load_file <= 1;
                        end
                        1: begin file_index <= file_index + 1'b1; scan <= 1; end
                        2: begin file_index <= file_index == 0 ? 0 : file_index - 1'b1; scan <= 1; end
                        3: begin file_index <= 0; scan <= 1; end
                    endcase
                    DISPLAY: begin scanlines <= selected[0]; page <= HOME; end
                    default: page <= HOME;
                endcase
                selected <= 0;
            end
        end
    end
    // Each line is a 20-character right-aligned Verilog string.
    logic [159:0] textline;
    wire [4:0] line_id = y[7:3];
    always_comb begin
        textline = 0;
        if (line_id == 2) textline = "POCKET          GBA ";
        else if (line_id == 18) textline = "A SELECT   B BACK   ";
        else case (page)
            HOME: case(line_id)
                4: textline="HOME                ";
                6: textline="Game library        ";
                8: textline="Continue            ";
                10:textline="Restart             ";
                12:textline="Display             ";
                14:textline="Controls            ";
                16:textline="Info                ";
            endcase
            LIBRARY: case(line_id)
                4: textline="LIBRARY             ";
                6: textline="Checkerboard        ";
                8: textline="Shades              ";
                10:textline="Stripes             ";
                12:textline="Browse microSD      ";
            endcase
            CARD: case(line_id)
                4: textline="MICROSD / FAT       ";
                6: case(sd_status)
                    1: textline="Reading card...     ";
                    2: textline={"Play ",filename,".GBA   "};
                    3: textline="End of library      ";
                    4: textline="Check card / retry  ";
                    5: textline="ROM size unsupported";
                    default: textline="Card read error     ";
                endcase
                8: textline="Next file           ";
                10:textline="Previous file       ";
                12:textline="Rescan card         ";
            endcase
            DISPLAY: case(line_id)
                4: textline="DISPLAY             ";
                6: textline="Sharp               ";
                8: textline="Scanlines           ";
            endcase
            CONTROLS: case(line_id)
                4: textline="CONTROLS            ";
                6: textline="Back                ";
                8: textline="Arrows   D-pad      ";
                10:textline="X/Z      A/B        ";
                12:textline="Q/E      L/R        ";
                14:textline="Enter    Start      ";
                16:textline=controller_connected ? "Pad OK / Tri = Menu " : "M        Menu       ";
            endcase
            INFO: case(line_id)
                4: textline="SYSTEM INFO         ";
                6: textline="Back                ";
                8: textline="Tang Nano 20K       ";
                10:textline="ARM / Thumb         ";
                12:textline="Normmatt BIOS       ";
                14:textline="Flash ROM / 6 MiB   ";
                16:textline="240 x 160 / USB     ";
            endcase
        endcase
    end
    wire [4:0] column = x[7:3];
    wire [7:0] letter = column>=4 && column<24 ? textline[(23-column)*8+:8] : 0;
    reg [7:0] font [0:1023];
    initial $readmemh("rtl/font8x8.hex", font);
    reg [7:0] glyph;
    reg [2:0] bit_x;
    reg highlight, heading, stripe, inside_panel, masthead, footer, marker, rail;
    reg row_band, divider_line, emblem, status_dot;
    wire [7:0] focus_top=46+16*selected;
    always @(posedge clk) begin
        glyph <= font[{letter[6:0],y[2:0]}];
        bit_x <= x[2:0];
        highlight <= x>=24 && x<216 && y>=focus_top && y<focus_top+13 &&
            ((x>=26 && x<214) || (y>focus_top && y<focus_top+12));
        row_band <= x>=24 && x<216 && y>=46 && y<139 && !y[3];
        divider_line <= y==29 && x>=24 && x<216;
        emblem <= x>=12 && x<22 && y>=15 && y<25 && (x[2:0]==4 || y[2:0]==4);
        status_dot <= x>=219 && x<223 && y>=18 && y<22;
        heading <= line_id==4 || line_id==18;
        inside_panel <= x>=8 && x<232 && y>=8 && y<154;
        masthead <= y<30;
        footer <= y>=141;
        marker <= x>=24 && x<27;
        rail <= x>=12 && x<15;
        stripe <= y[0];
    end
    always_comb begin
        if (!opened) color = scanlines && stripe ? ((game >> 1) & 15'h3def) : game;
        else if (glyph[3'd7-bit_x]) color = highlight ? 15'h1442 : heading ? 15'h4e73 : 15'h7bde;
        else if (highlight) color = marker ? 15'h7fff : 15'h5f5a;
        else if (emblem) color = 15'h5f5a;
        else if (status_dot) color = controller_connected ? 15'h5f5a : 15'h318c;
        else if (divider_line) color = 15'h318c;
        else if (masthead && inside_panel) color = 15'h1863;
        else if (footer && inside_panel) color = 15'h1c84;
        else if (row_band) color = 15'h1c84;
        else if (inside_panel) color = 15'h1863;
        else color = 15'h1042;
    end
endmodule
