// ST7735S serial shifter and initialization adapted from Open Pocket GBC.
// Fetch the composed pixel during HDMI blanking; UART readout has priority.
module pocket_lcd #(parameter CLK_HZ=27000000, SPI_HALF=1,
    parameter [7:0] MADCTL=8'hc8, X_OFS=2, Y_OFS=3, parameter INVERT=0)(
    input clk, reset, grant, input [14:0] color,
    output borrow, output [7:0] source_x, source_y,
    output reg lcd_scl,lcd_cs,lcd_dc,lcd_rst,output lcd_sda,lcd_bl);
assign lcd_bl=1'b1;
// ================================================================ SPI shifter (mode 0, MSB first)
reg        tx_busy;
reg [15:0] sh;
reg  [4:0] bits;
reg  [7:0] hdiv;
reg        tx_go;
reg        tx_16, tx_dc;
reg [15:0] tx_data;
assign lcd_sda = sh[15];
always @(posedge clk) begin
    if (reset) begin
        tx_busy <= 0;
        lcd_scl <= 0;
        sh      <= 0;
    end else if (tx_go && !tx_busy) begin
        tx_busy <= 1;
        sh      <= tx_16 ? tx_data : {tx_data[7:0], 8'h00};
        bits    <= tx_16 ? 5'd16 : 5'd8;
        lcd_dc  <= tx_dc;
        hdiv    <= SPI_HALF - 1;
    end else if (tx_busy) begin
        if (hdiv != 0) hdiv <= hdiv - 1'd1;
        else begin
            hdiv <= SPI_HALF - 1;
            if (!lcd_scl) lcd_scl <= 1;           // panel samples on the rising edge
            else begin
                lcd_scl <= 0;
                if (bits == 5'd1) tx_busy <= 0;
                else begin sh <= {sh[14:0], 1'b0}; bits <= bits - 1'd1; end
            end
        end
    end
end

// ================================================================ panel control
localparam integer MS = CLK_HZ / 1000;
reg [15:0] ms_div = 0;
reg        ms_tick;
always @(posedge clk) begin
    ms_tick <= 0;
    if (ms_div == MS - 1) begin ms_div <= 0; ms_tick <= 1; end
    else ms_div <= ms_div + 1'd1;
end

// init sequence: {kind, value}; kind 0 command, 1 data, 2 delay (ms), 3 end
function automatic [9:0] init_rom(input [4:0] i);
    case (i)
        5'd0:  init_rom = {2'd0, 8'h01};             // SWRESET
        5'd1:  init_rom = {2'd2, 8'd150};
        5'd2:  init_rom = {2'd0, 8'h11};             // SLPOUT
        5'd3:  init_rom = {2'd2, 8'd200};
        5'd4:  init_rom = {2'd0, 8'h3A};             // COLMOD
        5'd5:  init_rom = {2'd1, 8'h05};             //   16 bit/pixel
        5'd6:  init_rom = {2'd0, 8'h36};             // MADCTL
        5'd7:  init_rom = {2'd1, MADCTL};
        5'd8:  init_rom = {2'd0, 8'h2A};             // CASET
        5'd9:  init_rom = {2'd1, 8'h00};
        5'd10: init_rom = {2'd1, X_OFS};
        5'd11: init_rom = {2'd1, 8'h00};
        5'd12: init_rom = {2'd1, X_OFS + 8'd127};
        5'd13: init_rom = {2'd0, 8'h2B};             // RASET
        5'd14: init_rom = {2'd1, 8'h00};
        5'd15: init_rom = {2'd1, Y_OFS};
        5'd16: init_rom = {2'd1, 8'h00};
        5'd17: init_rom = {2'd1, Y_OFS + 8'd127};
        5'd18: init_rom = {2'd0, INVERT ? 8'h21 : 8'h20};   // INVON / INVOFF
        5'd19: init_rom = {2'd0, 8'h13};             // NORON
        5'd20: init_rom = {2'd2, 8'd10};
        5'd21: init_rom = {2'd0, 8'h29};             // DISPON
        5'd22: init_rom = {2'd2, 8'd20};
        default: init_rom = {2'd3, 8'h00};
    endcase
endfunction

localparam M_RST_LO = 3'd0, M_RST_HI = 3'd1, M_INIT = 3'd2, M_DELAY = 3'd3,
           M_RAMWR = 3'd4, M_FETCH = 3'd5, M_SEND = 3'd6, M_GAP = 3'd7;
reg  [2:0] m;
reg  [7:0] wait_ms;
reg  [4:0] ii;
reg [13:0] p;                    // pixel index, row-major
reg  [2:0] fcnt;
wire [9:0] ie = init_rom(ii);


wire [6:0] col=p[6:0], row=p[13:7];
wire visible = row>=21 && row<106;
assign source_x = (col*15+7)>>3;
assign source_y = ((row-21)*15+7)>>3;
assign borrow = m==M_FETCH && visible && grant;
reg [15:0] pix565;
always @(posedge clk) begin
    tx_go <= 0;
    case (m)
        M_RST_LO: begin
            lcd_rst <= 0; lcd_cs <= 1;
            if (ms_tick) begin
                if (wait_ms == 8'd10) begin m <= M_RST_HI; wait_ms <= 0; end
                else wait_ms <= wait_ms + 1'd1;
            end
        end
        M_RST_HI: begin
            lcd_rst <= 1;
            if (ms_tick) begin
                if (wait_ms == 8'd120) begin m <= M_INIT; ii <= 0; lcd_cs <= 0; end
                else wait_ms <= wait_ms + 1'd1;
            end
        end
        M_INIT: if (!tx_busy && !tx_go) begin
            case (ie[9:8])
                2'd0, 2'd1: begin
                    tx_go <= 1; tx_16 <= 0; tx_dc <= ie[8]; tx_data <= {8'h00, ie[7:0]};
                    ii <= ii + 1'd1;
                end
                2'd2: begin wait_ms <= ie[7:0]; m <= M_DELAY; end
                default: m <= M_RAMWR;
            endcase
        end
        M_DELAY: if (ms_tick) begin
            if (wait_ms == 0) begin ii <= ii + 1'd1; m <= M_INIT; end
            else wait_ms <= wait_ms - 1'd1;
        end
        M_RAMWR: if (!tx_busy && !tx_go) begin
            tx_go <= 1; tx_16 <= 0; tx_dc <= 0; tx_data <= 16'h002C;   // RAMWR
            p <= 0; fcnt <= 0;

            m <= M_FETCH;
        end

        M_FETCH: begin
            if (!visible) begin pix565<=0; m<=M_SEND; end
            else if (!grant) fcnt<=0;
            else if (fcnt==5) begin
                pix565<={color[4:0],color[9:5],color[9],color[14:10]};
                m<=M_SEND;
            end else fcnt<=fcnt+1'b1;
        end
        M_SEND: if (!tx_busy && !tx_go) begin
            tx_go<=1; tx_16<=1; tx_dc<=1; tx_data<=pix565;
            p<=p+1'b1; fcnt<=0;
            m<=p==14'h3fff ? M_RAMWR : M_FETCH;
        end
        default: m<=M_RST_LO;
    endcase
    if(reset) begin m<=M_RST_LO;wait_ms<=0;lcd_rst<=0;lcd_cs<=1;tx_go<=0;end
end
endmodule
