module sd_tb;
    bit clk,reset=1,scan,load;
    always #1 clk=!clk;
    reg [7:0] index=1;
    wire sck; tri1 cmd; wire [3:0] dat;
    wire [2:0] status; wire [63:0] name;
    wire launch,req; wire [22:0] addr; wire [7:0] data;
    sd_library #(.SIMULATE(1)) dut(clk,reset,scan,load,index,sck,cmd,dat[0],,
        status,name,launch,req,addr,data,req);
    wire mem_req; wire [39:0] mem_addr; reg [15:0] mem_data;
    sd_fake card(!reset,sck,cmd,dat,mem_req,mem_addr,mem_data,,,,);
    bit fat32; initial fat32=$test$plusargs("fat32");
    reg [15:0] image [0:1791];
    initial $readmemh("build/sd-card.hex",image);
    wire [31:0] sector=mem_addr[39:8];
    always @(posedge sck) if(mem_req)
        case(sector)
            0: mem_data<=image[(fat32 ? 1536 : 0)+mem_addr[7:0]];
            2048: mem_data<=image[mem_addr[7:0]];
            1,2049: mem_data<=image[256+mem_addr[7:0]];
            33,2689: mem_data<=image[512+mem_addr[7:0]];
            35,2690: mem_data<=image[1024+mem_addr[7:0]];
            37,2692: mem_data<=image[1280+mem_addr[7:0]];
            default: mem_data<=0;
        endcase
    reg [7:0] expected [0:776];
    initial $readmemh("build/sd-demo.hex",expected);
    integer count=0;
    integer dump;
    initial dump=$fopen("build/sd-loaded.bin","wb");
    always @(posedge clk) if(req) begin
        if(addr!==count || data!==expected[count]) $fatal(1,"bad byte %d",count);
        $fwrite(dump,"%c",data); count<=count+1;
    end
    task start(input bit reading);
        @(negedge clk); load=reading; scan=!reading;
        @(negedge clk); load=0; scan=0;
        wait(status!=1); @(negedge clk);
    endtask
    initial begin
        repeat(10) @(negedge clk); reset=0;
        start(0);
        if(status!=2 || name!="CHECKER " || count!=0) $fatal(1,"browse %d %h",status,name);
        start(1);
        if(!launch || count!=dut.size || count==0) $fatal(1,"load %d %d",status,count);
        $fclose(dump); index=2; start(0);
        if(status!=3) $fatal(1,"end of list");
        $display("PASS card enumeration, SD commands, byte addresses, launch and EOF (%0d bytes)",count);
        $finish;
    end
    initial begin #20000000; $fatal(1,"timeout status %d state %d",status,dut.reader.filesystem_state); end
endmodule
