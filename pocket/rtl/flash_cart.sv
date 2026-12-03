// Read-only boot cartridge at flash offset 0x200000. Header: GBAR, length,
// CRC32 (IEEE, payload only), format version 1. Invalid images leave BIOS alone.
module flash_cart(input clk,reset,input miso,output sck,mosi,output reg cs_n,
 output reg loading,launched, output reg req,output reg [22:0] addr,
 output reg [7:0] data,input ack);
 localparam SEND=0,START=1,WAIT_BUSY=2,WAIT_BYTE=3,STORE=4,DONE=5;
 reg [2:0] state;
 reg start;
 reg [7:0] tx;
 wire [7:0] rx;wire busy;
 spi_byte spi(clk,reset,8'd1,start,tx,rx,busy,sck,mosi,miso);
 reg [4:0] index;
 reg [31:0] magic,size,expected,version,crc;
 reg [23:0] count;
 function automatic [31:0] crc_byte(input [31:0] current,input [7:0] value);
 reg [31:0] c;
 begin c=current^value;for(integer i=0;i<8;i=i+1)c=c[0] ? (c>>1)^32'hedb88320 : c>>1;crc_byte=c;end
 endfunction
 always @(posedge clk)begin
  start<=0;launched<=0;
  if(reset)begin
   cs_n<=1;loading<=1;req<=0;state<=SEND;index<=0;count<=0;
   magic<=0;size<=0;expected<=0;version<=0;crc<=32'hffffffff;
  end else case(state)
   SEND:begin
    cs_n<=0;
    case(index)0:tx<=8'h03;1:tx<=8'h20;default:tx<=0;endcase
    state<=START;
   end
   START:begin start<=1;state<=WAIT_BUSY;end
   WAIT_BUSY:if(busy)state<=WAIT_BYTE;
   WAIT_BYTE:if(!busy)begin
    if(index<4)begin index<=index+1'b1;state<=SEND;end
    else if(index<20)begin
     case(index[4:2])
      1:magic[8*index[1:0]+:8]<=rx;
      2:size[8*index[1:0]+:8]<=rx;
      3:expected[8*index[1:0]+:8]<=rx;
      4:version[8*index[1:0]+:8]<=rx;
     endcase
     if(index==19)state<=STORE;
     else begin index<=index+1'b1;tx<=255;state<=START;end
    end else begin
     req<=1;addr<=count[22:0];data<=rx;crc<=crc_byte(crc,rx);state<=STORE;
    end
   end
   STORE:if(index==19)begin
    if(magic!=32'h52414247 || version!=1 || size==0 || size>24'h5ffff0) state<=DONE;
    else begin index<=20;tx<=255;state<=START;end
   end else if(ack)begin
    req<=0;count<=count+1'b1;
    if(count+1==size)begin launched<=(~crc)==expected;state<=DONE;end
    else begin tx<=255;state<=START;end
   end
   DONE:begin cs_n<=1;loading<=0;req<=0;end
   default:state<=DONE;
  endcase
 end
endmodule
