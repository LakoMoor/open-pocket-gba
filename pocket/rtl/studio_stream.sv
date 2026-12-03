// Scan at most 60 frames/s. The receiver retains unchanged rows between refreshes.
module studio_stream(input clk, reset, enable, fast, refresh, input [14:0] color,
    input [7:0] pcm, output reg [7:0] x,y, output borrow, output tx);
    localparam WAIT_FRAME=0, SCAN=1, CHECK=2, ROW_HEADER=3, PIXELS=4,
               RUN_LEN=5,RUN_LO=6,RUN_HI=7,FRAME_END=8,AUDIO_HEADER=9,AUDIO_DATA=10,BOUNDARY=11;
    reg [3:0] state;
    reg [7:0] count;
    reg [2:0] settle;
    reg [14:0] run_pixel;
    reg [15:0] hash;
    (* ram_style="distributed" *) reg [15:0] hashes[0:159];
    (* ram_style="distributed" *) reg [14:0] row[0:239];
    reg [3:0] audio_return;
    reg [5:0] age;
    reg force_next,whole,last_pixel;
    reg [18:0] frame_delay;
    reg [7:0] part;
    reg [9:0] shift;
    reg [3:0] bits;
    reg [7:0] baud;
    wire ready=bits==0;
    assign borrow=enable && state==SCAN;
    assign tx=shift[0];
    wire [14:0] p=row[x];
    reg [7:0] octet;
    reg emit_byte;
    reg [12:0] sampler;
    (* ram_style="distributed" *) reg [7:0] fifo[0:255];
    reg [7:0] wr,rd;
    wire [7:0] available=wr-rd;
    wire sample_tick=sampler==(fast ? 1686 : 6749);
    wire [15:0] next_hash={hash[10:0],hash[15:11]} + {1'b0,color} + 16'h9e37;
    always @* begin
        emit_byte=1;
        case(state)
            ROW_HEADER,FRAME_END,AUDIO_HEADER: case(part)
                0:octet="G"; 1:octet="B";
                2:octet=state==ROW_HEADER ? "A" : state==FRAME_END ? "F" : "S";
                3:octet="1"; default:octet=state==ROW_HEADER ? y : 8'd32;
            endcase
            AUDIO_DATA:octet=fifo[rd];
            RUN_LEN:octet=count;
            RUN_LO:octet=run_pixel[7:0];
            RUN_HI:octet={1'b0,run_pixel[14:8]};
            default:begin octet=0;emit_byte=0;end
        endcase
    end
    always @(posedge clk) begin
        if(reset || !enable) begin
            state<=WAIT_FRAME;frame_delay<=0;bits<=0;shift<='1;force_next<=1;age<=0;
            wr<=0;rd<=0;sampler<=0;x<=0;y<=0;part<=0;
        end else begin
            if(refresh) force_next<=1;
            if(frame_delay!=0) frame_delay<=frame_delay-1'b1;
            if(sample_tick) begin
                sampler<=0;
                if(available!=255) begin fifo[wr]<=pcm;wr<=wr+1'b1;end
            end else sampler<=sampler+1'b1;
            if(bits!=0) begin
                if(baud==0) begin shift<={1'b1,shift[9:1]};bits<=bits-1'b1;baud<=fast ? 17 : 233;end
                else baud<=baud-1'b1;
            end else if(emit_byte) begin shift<={1'b1,octet,1'b0};bits<=10;baud<=fast ? 17 : 233;end
            case(state)
                WAIT_FRAME: if(available>=32) begin part<=0;state<=AUDIO_HEADER;end
                    else if(frame_delay==0) begin
                        frame_delay<=449999;whole<=force_next || age==0;force_next<=0;age<=age+1'b1;
                        x<=0;y<=0;hash<=1;settle<=0;state<=SCAN;
                    end
                SCAN: if(settle!=5) settle<=settle+1'b1;
                    else begin
                        settle<=0;row[x]<=color;hash<=next_hash;
                        if(x==239) state<=CHECK;
                        else x<=x+1'b1;
                    end
                CHECK: begin
                    hashes[y]<=hash;x<=0;part<=0;count<=0;
                    state<=whole || hashes[y]!=hash ? ROW_HEADER : BOUNDARY;
                end
                ROW_HEADER: if(ready) begin
                    if(part==4) begin state<=PIXELS;part<=0;end else part<=part+1'b1;
                end
                PIXELS: if(count==0 || p==run_pixel) begin
                    run_pixel<=p;count<=count+1'b1;
                    if(x==239) begin last_pixel<=1;state<=RUN_LEN;end else x<=x+1'b1;
                end else begin last_pixel<=0;state<=RUN_LEN;end
                RUN_LEN:if(ready) state<=RUN_LO;
                RUN_LO:if(ready) state<=RUN_HI;
                RUN_HI:if(ready) begin count<=0;state<=last_pixel ? BOUNDARY : PIXELS;end
                BOUNDARY:begin
                    part<=0;
                    if(available>=32) state<=AUDIO_HEADER;
                    else if(y==159) state<=FRAME_END;
                    else begin y<=y+1'b1;x<=0;settle<=0;hash<=1;state<=SCAN;end
                end
                FRAME_END:if(ready) begin
                    if(part==3) begin state<=WAIT_FRAME;y<=0;end else part<=part+1'b1;
                end
                AUDIO_HEADER:if(ready) begin
                    if(part==4) begin part<=0;state<=AUDIO_DATA;end else part<=part+1'b1;
                end
                AUDIO_DATA:if(ready) begin
                    rd<=rd+1'b1;
                    if(part==31) begin part<=0;state<=audio_return;end else part<=part+1'b1;
                end
            endcase
        end
    end
    always @(posedge clk) if(state==BOUNDARY || state==WAIT_FRAME) audio_return<=state;
endmodule
