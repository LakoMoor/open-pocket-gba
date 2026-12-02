// Browse by directory index. Scanning never modifies the running cartridge.
module sd_library #(parameter SIMULATE=0, TIMEOUT=134217727)(
    input clk, reset, scan, load_file, input [7:0] file_index,
    output sd_clk, inout sd_cmd, input sd_dat0, output sd_dat3,
    output reg [2:0] status, output [63:0] name, output reg launched,
    output reg write_req, output reg [22:0] write_addr, output reg [7:0] write_data,
    input write_ack
);
    localparam IDLE=0, BUSY=1, FOUND=2, END_OF_LIST=3, TIMEOUT_ERR=4, SIZE_ERR=5, IO_ERR=6;
    reg active, loading;
    wire done, found, byte_valid;
    wire [7:0] data;
    wire [31:0] size;
    reg [23:0] received;
    reg [$clog2(TIMEOUT+1)-1:0] watchdog;
    assign sd_dat3 = 1'b1; // keep the card in native SD mode
    sd_file_reader #(.CLK_DIV(2),.SIMULATE(SIMULATE)) reader(
        .rstn(active),.clk(clk),.sdclk(sd_clk),.sdcmd(sd_cmd),.sddat0(sd_dat0),
        .file_index(file_index),.load_file(loading),.finished(done),.short_name(name),
        .file_size(size),.file_found(found),.outen(byte_valid),.outbyte(data),
        .card_stat(),.card_type(),.filesystem_type());
    reg starting;
    always @(posedge clk) begin
        launched <= 0;
        if (reset) begin
            starting <= 0; active <= 0; status <= IDLE; write_req <= 0;
        end else if (scan || load_file) begin
            active <= 0; starting <= 1; loading <= load_file;
            watchdog <= 0; received <= 0; status <= BUSY; write_req <= 0;
        end else if (starting) begin
            starting <= 0; active <= 1;
        end else if (status == BUSY) begin
            watchdog <= watchdog + 1'b1;
            if (write_ack) write_req <= 0;
            if (byte_valid) begin
                watchdog <= 0;
                write_addr <= received[22:0]; write_data <= data; write_req <= 1;
                received <= received + 1'b1;
            end
            if (byte_valid && write_req && !write_ack) begin
                active <= 0; status <= IO_ERR; write_req <= 0;
            end else if (done && !byte_valid && !write_req) begin
                if (!found) status <= END_OF_LIST;
                else if (size == 0 || size > 8388608) status <= SIZE_ERR;
                else if (loading && received != size) status <= IO_ERR;
                else begin status <= FOUND; launched <= loading; end
            end else if (watchdog == TIMEOUT) begin
                active <= 0; write_req <= 0; status <= TIMEOUT_ERR;
            end
        end
    end
endmodule
