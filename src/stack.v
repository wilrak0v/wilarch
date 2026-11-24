`timescale 1ns/1ps

module stack #(
    parameter DEPTH = 8,
    parameter ADDR_W = $clog2(DEPTH)
) (
    input wire clk,
    input wire rst_n,
    input wire push,
    input wire pop,
    input wire [7:0] din,
    output wire [7:0] tos,
    output wire [7:0] nos,
    output wire empty,
    output wire full
);
    reg [7:0] mem [0:DEPTH-1];
    reg [ADDR_W:0] sp;

    wire [ADDR_W-1:0] idx_tos = sp[ADDR_W-1:0] - {{(ADDR_W-1){1'b0}}, 1'b1};
    wire [ADDR_W-1:0] idx_nos = sp[ADDR_W-1:0] - {{(ADDR_W-1){1'b0}}, 2'd2};

    assign empty = (sp == 0); 
    assign full = (sp == DEPTH);
    assign tos = (sp >= 1) ? mem[idx_tos] : 8'h00;
    assign nos = (sp >= 2) ? mem[idx_nos] : 8'h00;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sp <= {(ADDR_W+1){1'b0}};
        end else begin
            if (push && !pop && !full) begin
                mem[sp[ADDR_W-1:0]] <= din;
                sp <= sp + 1'b1;
            end else if (pop && !push && !empty) begin
                sp <= sp - 1'b1;
            end
        end
    end
endmodule
