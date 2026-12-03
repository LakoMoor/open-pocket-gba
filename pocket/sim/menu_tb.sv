module menu_tb;
    bit clk,reset=1,rx=1;
    always #1 clk=!clk;
    wire [11:0] pad;
    wire received; wire [7:0] command;
    wire menu_key,reset_key,opened,restart,borrow,tx;
    wire [1:0] bank;wire cart_present;
    wire [7:0] x,y;
    wire [14:0] color;
    uart_pad #(.CLK_HZ(27000000)) remote(clk,reset,rx,12'd234,pad,menu_key,reset_key,received,command);
    pocket_menu menu(clk,reset,menu_key,reset_key,pad,x,y,15'h1234,color,opened,restart,bank,3'd0,64'd0,1'b0,,,,1'b0,cart_present);
    uart_frame capture(clk,reset,received && command=="V",color,x,y,borrow,tx);
    task send(input byte data);
        @(negedge clk); rx=0; repeat(234) @(negedge clk);
        for(int i=0;i<8;i++) begin rx=data[i]; repeat(234) @(negedge clk); end
        rx=1; repeat(260) @(negedge clk);
    endtask
    task getbyte(output byte data);
        @(negedge tx);
        repeat(351) @(negedge clk);
        for(int i=0;i<8;i++) begin data[i]=tx; repeat(234) @(negedge clk); end
        if (!tx) $fatal(1,"UART stop bit");
    endtask
    byte unsigned value;
    int file;
    initial begin
        file=$fopen("build/menu.bgr555","wb");
        repeat(5) @(negedge clk); reset=0;
        if(opened || cart_present) $fatal(1,"BIOS starts with menu closed");
        send("M");send("m");
        fork
            send("V");
        join_none
        for(int row=0;row<160;row++) begin
            int width,run;
            byte lo,hi;
            for(int i=0;i<5;i++) begin
                getbyte(value);
                if (i<4 && value!=("GBA1" >> ((3-i)*8) & 255)) $fatal(1,"header");
                if (i==4 && value!=row) $fatal(1,"row");
            end
            width=0;
            while(width<240) begin
                getbyte(value);run=value;
                getbyte(lo);getbyte(hi);
                if(run==0 || width+run>240) $fatal(1,"bad pixel run");
                repeat(run) $fwrite(file,"%c%c",lo,hi);
                width+=run;
            end
        end
        $fclose(file);
        send("A");send("a");send("D");send("d");send("A");send("a");
        if(opened || !cart_present || bank!=1) $fatal(1,"library selection");
        send("M");send("m");
        if(!opened) $fatal(1,"remote menu");
        $display("PASS: UART pixels, menu navigation, library bank and reopen");
        $finish;
    end
endmodule
