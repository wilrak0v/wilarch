`timescale 1ns/1ps
`default_nettype none

module serial_tb;
    reg        clk     = 1'b0;
    reg        rst_n   = 1'b0;
    reg        start   = 1'b0;
    reg  [7:0] tx_data = 8'h00;
    wire [7:0] rx_data;
    wire       busy;
    wire       cs_n;
    wire       sclk;
    reg        in      = 1'b0;
    wire       out;

    always #5 clk = ~clk;

    serial_master dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .tx_data(tx_data),
        .rx_data(rx_data),
        .busy(busy),
        .cs_n(cs_n),
        .sclk(sclk),
        .in(in),
        .out(out)
    );

    reg [7:0] slave_byte;
    integer i;

    initial begin
        $dumpfile("dump.vcd");
        $dumpvars(0, serial_tb);

        #12 rst_n = 1'b1;

        slave_byte = 8'h5A;
        in = slave_byte[7];
        @(posedge clk);
        tx_data <= 8'hA5;
        start   <= 1'b1;
        @(posedge clk);
        start   <= 1'b0;

        for (i = 7; i >= 0; i = i - 1) begin
            @(posedge sclk);
            in <= slave_byte[i];
        end

        wait (busy == 1'b0);
        @(posedge clk);
        $display("Test 1 -> tx=A5, expected_rx=5A, got_rx=%h", rx_data);

        #20;
        $finish;
    end
endmodule
