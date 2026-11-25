`timescale 1ns/1ps

module alu #(
    parameter WIDTH = 8
) (
    input wire clk,
    input wire rst_n,
    input wire c_we,
    input wire z_we,
    input wire c_clear,
    input wire [3:0] op,
    input wire [WIDTH-1:0] a,
    input wire [WIDTH-1:0] b,
    output reg [WIDTH-1:0] result,
    output wire carry_q,
    output wire zero_q
);
    localparam [3:0]
        OP_ADD = 4'd0,
        OP_ADDC = 4'd1,
        OP_SUB  = 4'd2,
        OP_AND  = 4'd3,
        OP_OR   = 4'd4,
        OP_XOR  = 4'd5,
        OP_NOT  = 4'd6,
        OP_SHL  = 4'd7,
        OP_SHR  = 4'd8;

    reg carry_ff;
    reg zero_ff;

    reg [WIDTH:0] arith_ext;
    reg [WIDTH-1:0] next_res;
    reg next_c;

    wire cin = (op == OP_ADDC) ? carry_ff : 1'b0;

    always @(*) begin
        arith_ext = {(WIDTH+1){1'b0}};
        next_res = {WIDTH{1'b0}};
        next_c = carry_ff;
        
        case (op)
            OP_ADD, OP_ADDC: begin
                arith_ext = {1'b0, a} + {1'b0, b} + {{WIDTH{1'b0}}, cin};
                next_res = arith_ext[WIDTH-1:0];
                next_c = arith_ext[WIDTH];
            end
            OP_SUB: begin
                arith_ext = {1'b0, a} - {1'b0, b};
                next_res = arith_ext[WIDTH-1:0];
                next_c = arith_ext[WIDTH];
            end
            OP_AND: begin
                next_res = a & b;
            end
            OP_OR: begin
                next_res = a | b;
            end
            OP_XOR: begin
                next_res = a ^ b;
            end
            OP_NOT: begin
                next_res = ~b;
            end
            OP_SHL: begin
                next_c = b[WIDTH-1];
                next_res = {b[WIDTH-2:0], 1'b0};
            end
            OP_SHR: begin
                next_c = b[0];
                next_res = {1'b0, b[WIDTH-1:1]};
            end
            default: begin
                next_res = {WIDTH{1'b0}};
            end
        endcase
        result = next_res;
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            carry_ff <= 1'b0;
            zero_ff <= 1'b0;
        end else begin
            if (c_clear) begin
                carry_ff <= 1'b0;
            end else if (c_we) begin
                carry_ff <= next_c;
            end

            if (z_we) begin
                zero_ff <= (next_res == {WIDTH{1'b0}});
            end
        end
    end

    assign carry_q = carry_ff;
    assign zero_q = zero_ff;
endmodule
