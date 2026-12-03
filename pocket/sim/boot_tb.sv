module boot_tb;
    bit clk, step, reset=1;
    always @(posedge clk) step <= !step;
    always #1 clk = ~clk;
    wire passed;
    wire [14:0] color;
    bit [7:0] x=0, y=0, vcount=0;
    gba_boot dut(.no_cart(1'b0),.cpu_clk(clk),.cpu_step(step),.pixel_clk(clk),.reset(reset),.x(x),.y(y),.buttons(10'd0),.cart_bank(2'd0),.vcount(vcount),.color(color),.passed(passed));
    initial begin
        repeat (8) @(negedge clk);
        reset=0;
        for (int i=0; i<90000000; i++) begin
            @(negedge clk);
            if ((i % 1984)==0) vcount=vcount==227 ? 0 : vcount+1;
            if (passed) begin
                repeat (5) @(negedge clk);
                if (color !== 15'h03ff) $fatal(1,"tile 0 = %x",color);
                x=8;
                repeat (5) @(negedge clk);
                if (color !== 15'h7c00) $fatal(1,"tile 1 = %x",color);
                $display("PASS BIOS -> cartridge, both tile colors, %0d pixel clocks",i);
                $finish;
                break;
            end
        end
        if (!passed) $fatal(1,"timeout pc=%x data=%x",dut.pc,dut.addr);
    end
endmodule
