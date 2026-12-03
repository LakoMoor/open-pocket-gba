module stream_tb;
    bit clk,reset=1,change;
    always #1 clk=!clk;
    wire [7:0] x,y;wire tx;
    wire [14:0] color = change && y==40 ? 15'h405 : y<80 ? 15'h20 : 15'h300;
    studio_stream dut(clk,reset,1'b1,1'b1,1'b0,color,8'h92,x,y,,tx);
    task octet(output byte unsigned b);
        @(negedge tx);
        repeat(27) @(negedge clk);
        for(int i=0;i<8;i++)begin b[i]=tx;repeat(18) @(negedge clk);end
        if(!tx)$fatal(1,"stop");
    endtask
    byte unsigned b,k,row;
    int rows=0,frames=0,samples=0;
    initial begin
        repeat(5) @(negedge clk);reset=0;
        while(frames<3) begin
            octet(b);if(b!="G")$fatal;octet(b);if(b!="B")$fatal;octet(k);octet(b);if(b!="1")$fatal;
            case(k)
                "A":begin
                    octet(row);octet(b);if(b!=240)$fatal(1,"run");
                    if((frames==0 && row!=rows) || (frames==2 && row!=40))$fatal(1,"row");
                    octet(b);if(b!=(row==40 && frames==2 ? 5 : row<80 ? 32 : 0))$fatal(1,"color");
                    octet(b);rows++;
                end
                "F":begin
                    if(rows!=(frames==0 ? 160 : frames==1 ? 0 : 1))$fatal(1,"delta rows %d",rows);
                    frames++;rows=0;if(frames==2)change=1;
                end
                "S":begin
                    octet(b);if(b!=32)$fatal;repeat(32)begin octet(b);if(b!='h92)$fatal;samples++;end
                end
                default:$fatal;
            endcase
        end
        if(samples<128)$fatal(1,"audio starvation");
        $display("PASS full/unchanged/changed frames and %d interleaved audio samples",samples);$finish;
    end
    initial begin #12000000;$fatal(1,"timeout");end
endmodule
