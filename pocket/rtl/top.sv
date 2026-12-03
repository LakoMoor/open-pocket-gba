module top(input sys_clk, s1, s2, uart_rx, output [1:0] led, output uart_tx, output lcd_scl,lcd_sda,lcd_rst,lcd_dc,lcd_cs,lcd_bl,
           output flash_cs_n,flash_clk,flash_mosi,input flash_miso,
           output ds_clk, ds_cs, ds_mosi, input ds_miso,
           output sd_clk, inout sd_cmd, input sd_dat0, output sd_dat3,
           output O_sdram_clk,O_sdram_cke,O_sdram_cs_n,O_sdram_ras_n,O_sdram_cas_n,O_sdram_wen_n,
           output [3:0] O_sdram_dqm, output [10:0] O_sdram_addr, output [1:0] O_sdram_ba,
           inout [31:0] IO_sdram_dq,
           output tmds_clk_p, tmds_clk_n, output [2:0] tmds_d_p,tmds_d_n);
    wire clk_p5, pixel_clk, locked;
    pll_hdmi480 pll(.clock_in(sys_clk), .pwrdn(1'b0), .clock_out(clk_p5), .locked(locked));
    CLKDIV #(.DIV_MODE("5")) u_div5(.CLKOUT(pixel_clk), .HCLKIN(clk_p5), .RESETN(locked), .CALIB(1'b0));
    reg cpu_step = 0;
    always @(posedge pixel_clk) cpu_step <= ~cpu_step;
    reg [3:0] startup = 0;
    always @(posedge pixel_clk) startup <= {startup[2:0],locked && !s2};
    wire reset = !startup[3];
    reg [9:0] dot;
    reg [7:0] line;
    always @(posedge pixel_clk) begin
        if (reset) begin dot <= 0; line <= 0; end
        else if (!cpu_step) begin end
        else if (dot == 991) begin
            dot <= 0;
            line <= line == 227 ? 0 : line + 1'b1;
        end else dot <= dot + 1'b1;
    end
    wire [9:0] cx,cy;
    wire [14:0] color;
    wire passed;
    wire borrow, menu_key, reset_key, opened, restart;
    wire [1:0] bank;
    wire cart_present;
    wire [11:0] uart_keys, controller_keys;
    wire [11:0] pad = uart_keys | controller_keys;
    wire connected;
    psx_pad joystick(pixel_clk,reset,ds_miso,ds_clk,ds_cs,ds_mosi,connected,controller_keys);
    wire received;
    wire [7:0] command;
    wire [9:0] buttons = {pad[10],pad[11],pad[5],pad[4],pad[6],pad[7],pad[3],pad[2],pad[0],pad[8]};
    reg [2:0] s1_sync;
    always @(posedge pixel_clk) s1_sync <= {s1_sync[1:0],s1};
    reg fast,streaming;
    reg [25:0] link_age;
    always @(posedge pixel_clk) begin
        if(reset || link_age==54000000 || (received && command=="!")) begin
            fast<=0;streaming<=0;link_age<=0;
        end else begin
            if(fast || streaming) link_age<=link_age+1'b1;
            if(received) begin
                link_age<=0;
                if(command=="W") begin fast<=1;streaming<=0;end
                if(command=="J") streaming<=1;
                if(command=="V") streaming<=0;
            end
        end
    end
    uart_pad #(.CLK_HZ(27000000)) remote(.clk(pixel_clk),.reset(reset),.rx(uart_rx),
        .div(fast ? 12'd18 : 12'd234),.pad(uart_keys),.key_menu(menu_key),.key_reset(reset_key),.rx_seen(received),.rx_byte(command));
    wire [7:0] read_x, read_y;
    wire lcd_read;
    wire [7:0] lcd_x,lcd_y;
    wire lcd_slot = (cy>=480 || (cx>=730 && cx<844)) && !borrow;
    pocket_lcd lcd(pixel_clk,reset,lcd_slot,color,lcd_read,lcd_x,lcd_y,
        lcd_scl,lcd_cs,lcd_dc,lcd_rst,lcd_sda,lcd_bl);
    wire [7:0] x = borrow ? read_x : lcd_read ? lcd_x : cx / 3;
    wire [7:0] y = borrow ? read_y : lcd_read ? lcd_y : cy / 3;
    wire [14:0] game;
    reg [3:0] reset_count;
    always @(posedge pixel_clk) begin
        if (reset || restart) reset_count <= 15;
        else if (reset_count != 0) reset_count <= reset_count - 1'b1;
    end
    wire flash_loading,flash_launched,flash_req;
    wire scan, load_file, launched, write_req, write_ack, busy, sd_fetch, sd_read;
    wire [7:0] file_index, write_data;
    wire [63:0] filename;
    wire [2:0] status;
    wire [22:0] write_addr;
    wire [20:0] sd_pc, sd_addr, lp_addr;
    wire [31:0] sd_insn, sd_data, lp_wdata, lp_rdata;
    wire [3:0] lp_be;
    wire lp_req,lp_we,lp_ack,lp_rvalid;
    sd_library card_reader(pixel_clk,reset,scan,load_file,file_index,sd_clk,sd_cmd,sd_dat0,sd_dat3,
        status,filename,launched,write_req,write_addr,write_data,write_ack && !flash_loading);
    wire [22:0] flash_addr;wire [7:0] flash_data;
    flash_cart stored(pixel_clk,reset,flash_miso,flash_clk,flash_mosi,flash_cs_n,
        flash_loading,flash_launched,flash_req,flash_addr,flash_data,write_ack && flash_loading);
    cart_bus bus(pixel_clk,reset,sd_fetch,sd_read,sd_pc,sd_addr,sd_insn,sd_data,busy,
        flash_loading ? flash_req : write_req,flash_loading ? flash_addr : write_addr,flash_loading ? flash_data : write_data,write_ack,lp_req,lp_we,lp_addr,lp_wdata,lp_be,lp_ack,lp_rvalid,lp_rdata);
    sdram_ctrl #(.REFRESH_INTERVAL(200)) ram(.clk(pixel_clk),.resetn(!reset),.clk_sdram_p(~pixel_clk),
        .cart_rd_strobe(1'b0),.cart_wr_strobe(1'b0),.cart_addr(23'd0),.cart_din(8'd0),.cart_dout(),
        .lp_block(1'b0),.pd_en(1'b0),.sr_req(1'b0),.ready(),.*);
    wire audio_write,apu_busy;
    wire [7:0] audio_addr,pcm;
    wire [31:0] audio_word;
    wire [3:0] audio_be;
    gba_psg sound(pixel_clk,reset || reset_count!=0,audio_write,audio_addr,audio_be,audio_word,apu_busy,pcm);
    gba_boot gba(.cpu_clk(pixel_clk), .cpu_step(cpu_step && !flash_loading && !apu_busy && !busy && (!opened || reset_count!=0)), .reset(reset || reset_count!=0),
                 .pixel_clk(pixel_clk),.buttons(buttons),.cart_bank(bank),
                 .x(x),.y(y),.vcount(line),.color(game),.passed(passed),.sd_insn,.sd_data,.sd_fetch,.sd_read,.sd_pc,.sd_addr,.audio_write,.audio_addr,.audio_word,.audio_be,.no_cart(!cart_present));
    pocket_menu menu(pixel_clk,reset,menu_key || s1_sync[2] || controller_keys[9],reset_key,pad,x,y,game,color,opened,restart,bank,status,filename,launched || flash_launched,scan,load_file,file_index,connected,cart_present);
    wire [7:0] lx,ly,sx,sy;
    wire legacy_slot,studio_slot,legacy_tx,studio_tx;
    assign read_x=streaming ? sx : lx;
    assign read_y=streaming ? sy : ly;
    assign borrow=streaming ? studio_slot : legacy_slot;
    assign uart_tx=streaming ? studio_tx : legacy_tx;
    uart_frame capture(pixel_clk,reset || streaming,received && command=="V",color,lx,ly,legacy_slot,legacy_tx);
    reg [20:0] click_length;
    reg [11:0] previous_pad;
    always @(posedge pixel_clk) begin
        previous_pad<=pad;
        if(reset) click_length<=0;
        else if(opened && |(pad & ~previous_pad)) click_length<=540000;
        else if(click_length!=0) click_length<=click_length-1'b1;
    end
    wire [7:0] monitor_pcm=click_length!=0 ? (click_length[13] ? 8'd146 : 8'd110) : opened ? 8'd128 : pcm;
    studio_stream monitor(pixel_clk,reset,streaming,fast,received && command=="J",color,monitor_pcm,sx,sy,studio_slot,studio_tx);
    wire [23:0] rgb = {color[4:0],color[4:2],color[9:5],color[9:7],color[14:10],color[14:12]};
    wire [2:0] tmds;
    wire tclk;
    wire [15:0] silence [1:0];
    assign silence[0] = 0;
    assign silence[1] = 0;
    hdmi #(.VIDEO_ID_CODE(2),.DVI_OUTPUT(1)) video(.clk_pixel_x5(clk_p5),.clk_pixel(pixel_clk),
         .clk_audio(1'b0),.reset(!locked),.rgb(rgb),.audio_sample_word(silence),.cx(cx),.cy(cy),
         .tmds(tmds),.tmds_clock(tclk),.frame_width(),.frame_height(),.screen_width(),.screen_height());
    TLVDS_OBUF obuf[3:0](.I({tclk,tmds}),.O({tmds_clk_p,tmds_d_p}),.OB({tmds_clk_n,tmds_d_n}));
    assign led = {~passed,~opened};
endmodule
