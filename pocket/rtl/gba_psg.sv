// Adapt the GBA's sparse PSG register map and 32-bit bus to the GBC APU.
module gba_psg(input clk,reset,write, input [7:0] addr,input [3:0] lanes,
    input [31:0] wdata, output busy,output [7:0] pcm);
    reg [3:0] pending;
    reg [7:0] base;
    reg [31:0] data;
    reg gap;
    assign busy=|pending;
    wire [1:0] lane=pending[0] ? 0 : pending[1] ? 1 : pending[2] ? 2 : 3;
    wire [7:0] offset=base+lane;
    reg [6:0] nr;
    always @* case(offset)
        'h60:nr='h10; 'h62:nr='h11; 'h63:nr='h12; 'h64:nr='h13; 'h65:nr='h14;
        'h68:nr='h16; 'h69:nr='h17; 'h6c:nr='h18; 'h6d:nr='h19;
        'h70:nr='h1a; 'h72:nr='h1b; 'h73:nr='h1c; 'h74:nr='h1d; 'h75:nr='h1e;
        'h78:nr='h20; 'h79:nr='h21; 'h7c:nr='h22; 'h7d:nr='h23;
        'h80:nr='h24; 'h81:nr='h25; 'h84:nr='h26;
        default:nr=offset[7:4]==9 ? {3'b011,offset[3:0]} : 0;
    endcase
    reg [23:0] phase;
    wire [24:0] next_phase={1'b0,phase}+25'd2606250; // 4.1943 MHz at 27 MHz
    wire ce=next_phase[24];
    reg [12:0] frame_div;
    wire [15:0] left,right;
    always @(posedge clk) begin
        phase<=next_phase[23:0];
        if(reset) begin pending<=0;gap<=0;frame_div<=0;phase<=0;end
        else begin
            if(ce) frame_div<=frame_div+1'b1;
            if(write && addr>=8'h60 && addr<8'ha0) begin
                data<=wdata;pending<=lanes;base<={addr[7:2],2'b0};gap<=0;
            end else if(ce && (busy || gap)) begin
                if(!gap) pending<=pending & ~(4'b1<<lane);
                gap<=!gap;
            end
        end
    end
    gbc_snd apu(.clk,.ce,.apu_framecount_en(&frame_div),.reset,.is_gbc(1'b1),.remove_pops(1'b1),
        .s1_read(1'b0),.s1_write(busy && !gap && nr!=0),.s1_addr(nr),.s1_readdata(),
        .s1_writedata(data[8*lane+:8]),.snd_left(left),.snd_right(right),
        .SaveStateBus_Din(64'd0),.SaveStateBus_Adr(10'd0),.SaveStateBus_wren(1'b0),.SaveStateBus_rst(reset),.SaveStateBus_Dout());
    wire signed [16:0] mix=$signed(left)+$signed(right);
    assign pcm=mix[16:9]^8'h80;
endmodule
