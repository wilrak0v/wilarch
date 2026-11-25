`timescale 1ns/1ps

module tb_alu;
    localparam WIDTH = 8;

    localparam [3:0]
        OP_ADD  = 4'd0,
        OP_ADDC = 4'd1,
        OP_SUB  = 4'd2,
        OP_AND  = 4'd3,
        OP_OR   = 4'd4,
        OP_XOR  = 4'd5,
        OP_NOT  = 4'd6,
        OP_SHL  = 4'd7,
        OP_SHR  = 4'd8;

    reg              clk;
    reg              rst_n;
    reg              c_we;
    reg              z_we;
    reg              c_clear;
    reg  [3:0]       op;
    reg  [WIDTH-1:0] a;
    reg  [WIDTH-1:0] b;

    wire [WIDTH-1:0] result;
    wire             carry_q;
    wire             zero_q;

    integer errors = 0;

    alu #(.WIDTH(WIDTH)) dut (
        .clk(clk),
        .rst_n(rst_n),
        .c_we(c_we),
        .z_we(z_we),
        .c_clear(c_clear),
        .op(op),
        .a(a),
        .b(b),
        .result(result),
        .carry_q(carry_q),
        .zero_q(zero_q)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    task step_check;
        input [3:0]       t_op;
        input [WIDTH-1:0] t_a;
        input [WIDTH-1:0] t_b;
        input             t_c_we;
        input             t_z_we;
        input             t_c_clear;
        input [WIDTH-1:0] exp_res;
        input             exp_c;
        input             exp_z;
        input [255:0]     label;
    begin
        @(negedge clk);
        op      = t_op;
        a       = t_a;
        b       = t_b;
        c_we    = t_c_we;
        z_we    = t_z_we;
        c_clear = t_c_clear;

        #1;
        if (result !== exp_res) begin
            $display("ERROR [%0s] result: expected=0x%02h, got=0x%02h", label, exp_res, result);
            errors = errors + 1;
        end

        @(posedge clk);
        #1;
        if (carry_q !== exp_c) begin
            $display("ERROR [%0s] carry_q: expected=%0b, got=%0b", label, exp_c, carry_q);
            errors = errors + 1;
        end
        if (zero_q !== exp_z) begin
            $display("ERROR [%0s] zero_q: expected=%0b, got=%0b", label, exp_z, zero_q);
            errors = errors + 1;
        end
    end
    endtask

    initial begin
        $dumpfile("tb_alu.vcd");
        $dumpvars(0, tb_alu);

        rst_n   = 1'b0;
        c_we    = 1'b0;
        z_we    = 1'b0;
        c_clear = 1'b0;
        op      = OP_ADD;
        a       = 8'h00;
        b       = 8'h00;

        repeat (2) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;

        step_check(OP_ADD, 8'd12, 8'd30, 1'b1, 1'b1, 1'b0, 8'd42, 1'b0, 1'b0, "ADD 12+30");

        step_check(OP_ADD, 8'hFF, 8'h02, 1'b1, 1'b1, 1'b0, 8'h01, 1'b1, 1'b0, "ADD overflow 0xFF+0x02");

        step_check(OP_ADDC, 8'h10, 8'h20, 1'b1, 1'b1, 1'b0, 8'h31, 1'b0, 1'b0, "ADDC 0x10+0x20+C");

        step_check(OP_SUB, 8'd25, 8'd25, 1'b1, 1'b1, 1'b0, 8'h00, 1'b0, 1'b1, "SUB equal 25-25");

        step_check(OP_SUB, 8'd5, 8'd10, 1'b1, 1'b1, 1'b0, 8'hFB, 1'b1, 1'b0, "SUB borrow 5-10");

        step_check(OP_AND, 8'hF0, 8'h3C, 1'b0, 1'b1, 1'b0, 8'h30, 1'b1, 1'b0, "AND 0xF0&0x3C");

        step_check(OP_OR, 8'hA0, 8'h05, 1'b0, 1'b1, 1'b0, 8'hA5, 1'b1, 1'b0, "OR 0xA0|0x05");

        step_check(OP_XOR, 8'hAA, 8'hAA, 1'b0, 1'b1, 1'b0, 8'h00, 1'b1, 1'b1, "XOR 0xAA^0xAA");

        step_check(OP_NOT, 8'h00, 8'h0F, 1'b0, 1'b1, 1'b0, 8'hF0, 1'b1, 1'b0, "NOT ~0x0F");

        step_check(OP_SHL, 8'h00, 8'h81, 1'b1, 1'b1, 1'b0, 8'h02, 1'b1, 1'b0, "SHL 0x81<<1");

        step_check(OP_SHR, 8'h00, 8'h01, 1'b1, 1'b1, 1'b0, 8'h00, 1'b1, 1'b1, "SHR 0x01>>1");

        step_check(OP_ADD, 8'h00, 8'h00, 1'b0, 1'b0, 1'b1, 8'h00, 1'b0, 1'b1, "c_clear");

        @(negedge clk);
        c_clear = 1'b0;

        if (errors == 0) begin
            $display("SUCCES : all ALU tests are successful.");
        end else begin
            $display("ECHEC : %0d error(s).", errors);
        end

        $finish;
    end
endmodule
