module sound_tb;
    bit clk,reset=1,write;
    always #1 clk=!clk;
    reg [7:0] addr;
    reg [31:0] data;
    reg [3:0] be;
    wire busy;wire [7:0] pcm;
    gba_psg dut(clk,reset,write,addr,be,data,busy,pcm);
    task store(input byte a,input [3:0] mask,input [31:0] v);
        @(negedge clk);addr=a;be=mask;data=v;write=1;
        @(negedge clk);write=0;
        wait(!busy); repeat(10) @(negedge clk);
    endtask
    initial begin
        repeat(30) @(negedge clk);reset=0;
        store('h84,1,'h80);store('h80,3,'h2277);
        store('h68,3,'hf080);store('h6c,3,'h8700);
        begin int lo=255,hi=0;
            repeat(150000) begin @(negedge clk);if(pcm<lo)lo=pcm;if(pcm>hi)hi=pcm;end
            if(hi-lo<3)$fatal(1,"no PSG amplitude: %d..%d",lo,hi);
            $display("PASS GBA pulse channel: %d..%d unsigned PCM",lo,hi);
        end
        $finish;
    end
endmodule
