module flash_cart_tb;
 bit clk,reset=1;
 always #1 clk=!clk;
 reg miso=1;
 wire sck,mosi,cs,loading,launch,req;
 wire [22:0] addr;wire [7:0] data;
 reg [7:0] image[0:31];
 flash_cart dut(clk,reset,miso,sck,mosi,cs,loading,launch,req,addr,data,req);
 integer seen=0;bit good=0;
 always @(posedge clk)begin
  if(launch)good=1;
  if(req)begin if(addr!=seen || data!=8'h61+seen)$fatal(1,"memory write");seen<=seen+1;end
 end
 initial begin
  // Payload "abc", CRC32 352441c2
  image[0]="G";image[1]="B";image[2]="A";image[3]="R";
  image[4]=3;image[5]=0;image[6]=0;image[7]=0;
  image[8]='hc2;image[9]='h41;image[10]='h24;image[11]='h35;
  image[12]=1;image[13]=0;image[14]=0;image[15]=0;
  image[16]="a";image[17]="b";image[18]="c";
  repeat(10)@(negedge clk);reset=0;
  wait(!loading);if(!good || seen!=3)$fatal(1,"valid image");
  @(negedge clk);reset=1;good=0;seen=0;image[8]=0;
  repeat(5)@(negedge clk);reset=0;
  wait(!loading);if(good)$fatal(1,"corrupt image accepted");
  @(negedge clk);reset=1;good=0;seen=0;image[0]=0;
  repeat(5)@(negedge clk);reset=0;
  wait(!loading);if(good || seen!=0)$fatal(1,"invalid header accepted");
  $display("PASS flash boot, SDRAM bytes, CRC rejection and empty slot");$finish;
 end
 initial forever begin
  byte command;reg [23:0] address;
  @(negedge cs);
  for(int n=0;n<4;n++)begin
   for(int i=7;i>=0;i--)begin @(posedge sck);command[i]=mosi;end
   if(n==0 && command!=3)$fatal(1,"read command");
   if(n>0)address={address[15:0],command};
  end
  if(address!=24'h200000)$fatal(1,"ROM offset");
  for(int n=0;n<19;n++)begin
   for(int i=7;i>=0;i--)begin
    @(negedge sck or posedge cs);
    if(cs)break;
    miso=image[n][i];
    @(posedge sck or posedge cs);
    if(cs)break;
   end
   if(cs)break;
  end
  if(!cs)@(posedge cs);
 end
 initial begin #200000;$fatal(1,"timeout");end
endmodule
