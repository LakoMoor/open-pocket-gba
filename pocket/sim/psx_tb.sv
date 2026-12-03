module psx_tb;
    bit clk,reset=1;
    reg miso=1;
    always #1 clk=!clk;
    wire sck,select_n,mosi,connected;
    wire [11:0] pad;
    wire [1:0] cart;
    wire opened;wire present;
    psx_pad #(.HALF_PERIOD(6),.POLL_CLOCKS(4096)) dut(clk,reset,miso,sck,select_n,mosi,connected,pad);
    pocket_menu menu(.clk,.reset,.menu_key(pad[9]),.reset_key(1'b0),.pad,.x(8'd0),.y(8'd0),
        .game(15'd0),.opened,.cart,.sd_status(3'd0),.filename(64'd0),.launched(1'b0),
        .controller_connected(connected),.cart_present(present));
    task poll(input byte mode,marker,lo,hi,input [11:0] expected,input bit online);
        int length;
        byte response,command;
        length=mode=='h73 ? 9 : mode=='h79 ? 21 : 5;
        @(negedge select_n);
        for(int n=0;n<length;n++) begin
            case(n)
                1:response=mode;
                2:response=marker;
                3:response=lo;
                4:response=hi;
                default:response='hff;
            endcase
            for(int i=0;i<8;i++) begin
                @(negedge sck); miso=response[i];
                @(posedge sck); command[i]=mosi;
            end
            if(command!=(n==0 ? 1 : n==1 ? 'h42 : 0)) $fatal(1,"poll command");
        end
        @(posedge select_n);
        if(connected!==online || pad!==expected) $fatal(1,"mode=%h pad=%h expected=%h",mode,pad,expected);
    endtask
    initial begin
        repeat(5) @(negedge clk); reset=0;
        force menu.menu_key=1;repeat(2) @(negedge clk);release menu.menu_key;repeat(2) @(negedge clk);
        poll('hff,'hff,'hff,'hff,0,0);
        poll('h41,'h5a,'hff,'hdf,'h100,1); // Circle opens library
        poll('h41,'h5a,'hff,'hff,0,1);
        poll('h73,'h5a,'hbf,'hff,'h020,1); // Down selects Shades
        poll('h73,'h5a,'hff,'hdf,'h100,1);
        if(opened || cart!=1) $fatal(1,"controller launch");
        poll('h79,'h5a,'hff,'hef,'h200,1); // Triangle reopens the menu
        if(!opened) $fatal(1,"controller menu");
        poll('h41,'h5a,'hff,'hf3,'hc00,1); // L1 and R1
        poll('h41,'h5a,'hff,'hfc,'hc00,1); // L2 and R2
        poll('h41,'h5a,'h46,'hbf,'h0dd,1); // Up, Left, Right, Select, Start, Cross
        poll('h41,0,0,0,0,0);
        poll('hff,'hff,'hff,'hff,0,0);
        $display("PASS controller polling, all GBA controls, library launch and disconnect");
        $finish;
    end
    initial begin #200000; $fatal(1,"controller timeout"); end
endmodule
