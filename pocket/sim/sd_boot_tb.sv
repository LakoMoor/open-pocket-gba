module sd_boot_tb;
    bit clk, step, reset=1;
    always #1 clk=!clk;
    always @(posedge clk) step<=!step;
    wire busy,fetch,read_req,req,we,passed;
    wire [20:0] pc,addr,word_addr;
    wire [31:0] insn,data;
    reg ack,valid;
    reg [31:0] rdata;
    reg [31:0] memory [0:255];
    reg [7:0] uploaded [0:1023];
    initial begin
        int fd, length;
        fd=$fopen("build/sd-loaded.bin","rb");
        length=$fread(uploaded,fd);
        $fclose(fd);
        if (length!=777) $fatal(1,"incomplete SD transfer");
        for (int i=0;i<length;i++) memory[i/4][(i%4)*8+:8]=uploaded[i];
    end
    reg [2:0] delay_count;
    reg [20:0] latched_addr;
    always @(posedge clk) begin
        ack<=0; valid<=0;
        if(req && delay_count==0 && !ack) begin
            ack<=1; latched_addr<=word_addr; delay_count<=4;
        end else if(delay_count!=0) begin
            delay_count<=delay_count-1'b1;
            if(delay_count==1) begin rdata<=memory[latched_addr[7:0]]; valid<=1; end
        end
    end
    cart_bus bus(clk,reset,fetch,read_req,pc,addr,insn,data,busy,1'b0,23'd0,8'd0,,
                 req,we,word_addr,,,ack,valid,rdata);
    reg [7:0] line;
    gba_boot gba(.no_cart(1'b0),.cpu_clk(clk),.cpu_step(step && !busy),.reset,.pixel_clk(clk),.x(8'd0),.y(8'd0),
        .cart_bank(2'd3),.buttons(10'd0),.vcount(line),.color(),.passed,
        .sd_insn(insn),.sd_data(data),.sd_fetch(fetch),.sd_read(read_req),.sd_pc(pc),.sd_addr(addr));
    initial begin
        repeat(8) @(negedge clk); reset=0;
        for(int i=0;i<90000000;i++) begin
            @(negedge clk);
            if(i%1984==0) line=line==227 ? 0 : line+1;
            if(passed) begin $display("PASS BIOS -> SDRAM cartridge with wait states"); $finish; break; end
        end
        if(!passed) $fatal(1,"external boot failed");
    end
endmodule
