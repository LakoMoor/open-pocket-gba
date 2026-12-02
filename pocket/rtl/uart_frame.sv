// One requested native-resolution frame. Run-length packets keep flat menu
// backgrounds cheap enough for the original BL616's 115200 baud UART.
module uart_frame(input clk, reset, request, input [14:0] color,
                  output reg [7:0] x,y, output borrow, output tx);
    localparam HEADER=0, SAMPLE=1, LENGTH=2, LOW=3, HIGH=4;
    reg active, pending, last_run;
    reg [2:0] phase, header_index, settle;
    reg [3:0] bits_left;
    reg [7:0] baud, length;
    reg [9:0] shift;
    reg [14:0] pixel;
    reg [7:0] octet;
    assign borrow = active && phase == SAMPLE;
    assign tx = shift[0];
    always_comb case (phase)
        HEADER: case (header_index)
            0: octet="G"; 1: octet="B"; 2: octet="A"; 3: octet="1"; default: octet=y;
        endcase
        LENGTH: octet=length;
        LOW: octet=pixel[7:0];
        default: octet={1'b0,pixel[14:8]};
    endcase
    always @(posedge clk) begin
        if(request) pending<=1;
        if(reset) begin
            active<=0;pending<=0;bits_left<=0;baud<=0;shift<='1;phase<=HEADER;
            header_index<=0;x<=0;y<=0;length<=0;settle<=0;last_run<=0;
        end else if(bits_left!=0) begin
            if(baud==0) begin shift<={1'b1,shift[9:1]};bits_left<=bits_left-1'b1;baud<=233;end
            else baud<=baud-1'b1;
        end else if(!active) begin
            if(pending) begin active<=1;pending<=0;end
        end else if(phase==SAMPLE) begin
            if(settle!=5) settle<=settle+1'b1;
            else begin
                settle<=0;
                if(length==0 || color==pixel) begin
                    pixel<=color;length<=length+1'b1;
                    if(x==239) begin last_run<=1;phase<=LENGTH;end
                    else x<=x+1'b1;
                end else phase<=LENGTH;
            end
        end else begin
            shift<={1'b1,octet,1'b0};bits_left<=10;baud<=233;
            case(phase)
                HEADER: if(header_index==4) begin header_index<=0;phase<=SAMPLE;end
                        else header_index<=header_index+1'b1;
                LENGTH: phase<=LOW;
                LOW: phase<=HIGH;
                HIGH: begin
                    length<=0;
                    if(last_run) begin
                        last_run<=0;x<=0;phase<=HEADER;
                        if(y==159) begin active<=0;y<=0;end
                        else y<=y+1'b1;
                    end else phase<=SAMPLE;
                end
            endcase
        end
    end
endmodule
