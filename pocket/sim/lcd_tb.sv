module lcd_tb;
    bit clk,reset=1;
    always #1 clk=!clk;
    int tick=0;
    always @(posedge clk) tick<=tick+1;
    wire grant=tick%53<42;
    wire borrow,scl,cs,dc,rst,sda,bl;
    wire [7:0] x,y;
    wire [14:0] color={y[4:0],x[4:0],x[4:0]};
    pocket_lcd #(.CLK_HZ(1000)) panel(clk,reset,grant,color,borrow,x,y,scl,cs,dc,rst,sda,bl);
    int bits=0,pixel=0;
    bit streaming=0;
    logic [15:0] shiftreg,expected;
    int sx,sy,col,row;
    always @(posedge scl) if (!cs) begin
        shiftreg={shiftreg[14:0],sda};
        bits++;
        if (!streaming && bits==8) begin
            bits=0;
            if(!dc && shiftreg[7:0]==8'h2c) streaming=1;
        end else if(streaming && bits==16) begin
            if(!dc) $fatal(1,"incomplete LCD frame");
            bits=0; col=pixel%128;row=pixel/128;
            sx=(col*15+7)/8;sy=((row-21)*15+7)/8;
            expected=row<21 || row>=106 ? 0 : {sx[4:0],sx[4:0],sx[4],sy[4:0]};
            if(shiftreg!==expected) $fatal(1,"pixel %0d got %x expected %x",pixel,shiftreg,expected);
            pixel++;
            if(pixel==16384)begin $display("PASS 128x128 ST7735 SPI pixels, RGB565, letterboxing and read stalls");$finish;end
        end
    end
    initial begin repeat(8) @(negedge clk);reset=0;repeat(1500000) @(negedge clk);$fatal(1,"LCD timeout");end
endmodule
