// Latch both GBA reads issued on the same CPU step and hold the next step
// until both responses are available. SD writes own the bus while loading.
module cart_bus(input clk, reset, fetch, data_read, input [20:0] pc, addr,
    output reg [31:0] instruction, data, output busy,
    input write_req, input [22:0] write_addr, input [7:0] write_data, output write_ack,
    output req, we, output [20:0] word_addr, output [31:0] wdata, output [3:0] be,
    input ack, rvalid, input [31:0] rdata);
    reg fetch_pending, data_pending, waiting;
    reg [20:0] fetch_addr, data_addr;
    assign busy = fetch_pending || data_pending;
    assign we = !busy && write_req;
    assign req = we || (busy && !waiting);
    assign word_addr = we ? write_addr[22:2] : fetch_pending ? fetch_addr : data_addr;
    assign wdata = {4{write_data}};
    assign be = we ? 4'b0001 << write_addr[1:0] : 4'b1111;
    assign write_ack = we && ack;
    always @(posedge clk) begin
        if (reset) begin fetch_pending <= 0; data_pending <= 0; waiting <= 0; end
        else begin
            if (fetch) begin fetch_addr <= pc; fetch_pending <= 1; end
            if (data_read) begin data_addr <= addr; data_pending <= 1; end
            if (busy && ack) waiting <= 1;
            if (waiting && rvalid) begin
                waiting <= 0;
                if (fetch_pending) begin instruction <= rdata; fetch_pending <= 0; end
                else begin data <= rdata; data_pending <= 0; end
            end
        end
    end
endmodule
