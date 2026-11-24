`timescale 1ns/1ps
`default_nettype none

module serial_master (
    input wire clk,
    input wire rst_n,
    // Communication with the core
    input wire start,
    input wire [7:0] tx_data,
    output reg [7:0] rx_data,
    output reg busy,
    // Communication with outside
    output reg cs_n,
    output reg sclk,
    input wire in,
    output wire out
);
    reg [7:0] shift_reg;
    reg [2:0] bit_cnt;

    assign out = shift_reg[7];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            busy      <= 1'b0;
            cs_n      <= 1'b1;
            sclk      <= 1'b0;
            shift_reg <= 8'h00;
            rx_data   <= 8'h00;
            bit_cnt   <= 3'd0;
        end else begin
            if (!busy) begin
                sclk <= 1'b0;
                if (start) begin
                    busy <= 1'b1;
                    cs_n <= 1'b0;
                    shift_reg <= tx_data;
                    bit_cnt <= 3'd0;
                end else begin
                    cs_n <= 1'b1;
                end
            end else begin
                if (sclk == 1'b0) begin
                    sclk <= 1'b1;
                end else begin
                    sclk <= 1'b0;
                    shift_reg <= {shift_reg[6:0], in};

                    if (bit_cnt == 3'd7) begin
                        busy <= 1'b0;
                        cs_n <= 1'b1;
                        rx_data <= {shift_reg[6:0], in};
                    end else begin
                        bit_cnt <= bit_cnt + 3'd1;
                    end
                end
            end
        end
    end
endmodule
