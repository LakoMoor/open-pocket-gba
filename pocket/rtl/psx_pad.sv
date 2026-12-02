// Port 1 on the Open Pocket GBC / Sipeed adapter. Poll at 125 kHz, LSB first.
module psx_pad #(parameter HALF_PERIOD=108, POLL_CLOCKS=442368)(
    input clk, reset, miso, output reg sck, select_n, mosi,
    output reg connected, output reg [11:0] pad
);
    localparam IDLE=0, GAP=1, FALL=2, RISE=3, FINISH=4;
    reg [2:0] state, bit_no;
    reg [4:0] byte_no;
    reg [$clog2(POLL_CLOCKS)-1:0] poll;
    reg [$clog2(HALF_PERIOD*8+1)-1:0] delay_count;
    reg [7:0] rx, mode, first_buttons;
    reg header_ok;
    reg [1:0] input_sync;
    wire [7:0] command = byte_no==0 ? 8'h01 : byte_no==1 ? 8'h42 : 8'h00;
    wire [7:0] reply = {input_sync[1],rx[7:1]};
    always @(posedge clk) begin
        input_sync <= {input_sync[0],miso};
        if (reset) begin
            state<=IDLE; poll<=0; sck<=1; select_n<=1; mosi<=1;
            connected<=0; pad<=0; delay_count<=0; mode<=0;
        end else begin
            poll <= poll==POLL_CLOCKS-1 ? 0 : poll+1'b1;
            if (delay_count!=0) delay_count<=delay_count-1'b1;
            else case(state)
                IDLE: if(poll==0) begin
                    select_n<=0; byte_no<=0; bit_no<=0; header_ok<=0;
                    delay_count<=HALF_PERIOD*8-1; state<=GAP;
                end
                GAP,FALL: begin
                    sck<=0; mosi<=command[bit_no]; delay_count<=HALF_PERIOD-1; state<=RISE;
                end
                RISE: begin
                    sck<=1; rx<=reply; delay_count<=HALF_PERIOD-1;
                    if(bit_no!=7) begin bit_no<=bit_no+1'b1; state<=FALL; end
                    else begin
                        case(byte_no)
                            1: mode<=reply;
                            2: header_ok<=reply==8'h5a && (mode==8'h41 || mode==8'h73 || mode==8'h79);
                            3: first_buttons<=reply;
                            4: begin
                                connected<=header_ok;
                                pad<=header_ok ? {~(reply[3]&reply[1]),~(reply[2]&reply[0]),
                                    ~reply[4],~reply[5],~first_buttons[5],~first_buttons[7],
                                    ~first_buttons[6],~first_buttons[4],~first_buttons[3],
                                    ~first_buttons[0],~reply[7],~reply[6]} : 12'd0;
                            end
                        endcase
                        bit_no<=0; byte_no<=byte_no+1'b1; delay_count<=HALF_PERIOD*8-1;
                        state<=byte_no==(mode==8'h73 ? 8 : mode==8'h79 ? 20 : 4) ? FINISH : GAP;
                    end
                end
                FINISH: begin select_n<=1; mosi<=1; state<=IDLE; end
            endcase
        end
    end
endmodule
