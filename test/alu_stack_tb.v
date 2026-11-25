`timescale 1ns/1ps

module tb_alu_stack;
    localparam WIDTH = 8;
    localparam DEPTH = 8;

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

    // Signaux stack
    reg              push;
    reg              pop;
    reg  [WIDTH-1:0] din;
    wire [WIDTH-1:0] tos;
    wire [WIDTH-1:0] nos;
    wire             empty;
    wire             full;

    // Signaux ALU
    reg              c_we;
    reg              z_we;
    reg              c_clear;
    reg  [3:0]       op;
    reg  [WIDTH-1:0] alu_a;
    reg  [WIDTH-1:0] alu_b;
    wire [WIDTH-1:0] alu_result;
    wire             carry_q;
    wire             zero_q;

    integer errors = 0;

    stack #(
        .DEPTH(DEPTH)
    ) u_stack (
        .clk(clk),
        .rst_n(rst_n),
        .push(push),
        .pop(pop),
        .din(din),
        .tos(tos),
        .nos(nos),
        .empty(empty),
        .full(full)
    );

    alu #(
        .WIDTH(WIDTH)
    ) u_alu (
        .clk(clk),
        .rst_n(rst_n),
        .c_we(c_we),
        .z_we(z_we),
        .c_clear(c_clear),
        .op(op),
        .a(alu_a),
        .b(alu_b),
        .result(alu_result),
        .carry_q(carry_q),
        .zero_q(zero_q)
    );

    // Horloge 100 MHz (periode 10 ns)
    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    task reset_all;
    begin
        @(negedge clk);
        rst_n   = 1'b0;
        push    = 1'b0;
        pop     = 1'b0;
        din     = 8'h00;
        c_we    = 1'b0;
        z_we    = 1'b0;
        c_clear = 1'b0;
        op      = OP_ADD;
        alu_a   = 8'h00;
        alu_b   = 8'h00;

        repeat (2) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;
        @(posedge clk);
    end
    endtask

    task push_val;
        input [WIDTH-1:0] val;
    begin
        @(negedge clk);
        din  = val;
        push = 1'b1;
        pop  = 1'b0;
        @(posedge clk);
        @(negedge clk);
        push = 1'b0;
        din  = 8'h00;
    end
    endtask

    task pop_check;
        input [WIDTH-1:0] exp_val;
        input [255:0]     label;
    begin
        @(negedge clk);
        #1;
        if (tos !== exp_val) begin
            $display("ERREUR [%0s] TOS attendu=0x%02h, obtenu=0x%02h", label, exp_val, tos);
            errors = errors + 1;
        end
        pop  = 1'b1;
        push = 1'b0;
        @(posedge clk);
        @(negedge clk);
        pop  = 1'b0;
    end
    endtask

    // Operation binaire : utilise NOS comme 'a' et TOS comme 'b',
    // depile les deux operandes et empile alu_result.
    task exec_binary;
        input [3:0]   t_op;
        input         t_c_we;
        input         t_z_we;
        input         exp_c;
        input         exp_z;
        input [255:0] label;
    begin
        @(negedge clk);
        op    = t_op;
        alu_a = nos;
        alu_b = tos;
        c_we  = 1'b0;
        z_we  = 1'b0;

        // 1er pop (retire TOS)
        pop  = 1'b1;
        push = 1'b0;
        @(posedge clk);

        // 2eme pop (retire NOS)
        @(negedge clk);
        pop  = 1'b1;
        push = 1'b0;
        @(posedge clk);

        // Push du resultat + mise a jour des flags C / Z
        @(negedge clk);
        pop  = 1'b0;
        din  = alu_result;
        push = 1'b1;
        c_we = t_c_we;
        z_we = t_z_we;
        @(posedge clk);

        @(negedge clk);
        push = 1'b0;
        c_we = 1'b0;
        z_we = 1'b0;

        #1;
        if (carry_q !== exp_c) begin
            $display("ERREUR [%0s] carry_q attendu=%0b, obtenu=%0b", label, exp_c, carry_q);
            errors = errors + 1;
        end
        if (zero_q !== exp_z) begin
            $display("ERREUR [%0s] zero_q attendu=%0b, obtenu=%0b", label, exp_z, zero_q);
            errors = errors + 1;
        end
    end
    endtask

    // Operation unaire sur TOS : depile TOS et empile alu_result.
    task exec_unary;
        input [3:0]   t_op;
        input         t_c_we;
        input         t_z_we;
        input         exp_c;
        input         exp_z;
        input [255:0] label;
    begin
        @(negedge clk);
        op    = t_op;
        alu_a = 8'h00;
        alu_b = tos;
        c_we  = 1'b0;
        z_we  = 1'b0;

        // Pop TOS
        pop  = 1'b1;
        push = 1'b0;
        @(posedge clk);

        // Push resultat + flags
        @(negedge clk);
        pop  = 1'b0;
        din  = alu_result;
        push = 1'b1;
        c_we = t_c_we;
        z_we = t_z_we;
        @(posedge clk);

        @(negedge clk);
        push = 1'b0;
        c_we = 1'b0;
        z_we = 1'b0;

        #1;
        if (carry_q !== exp_c) begin
            $display("ERREUR [%0s] carry_q attendu=%0b, obtenu=%0b", label, exp_c, carry_q);
            errors = errors + 1;
        end
        if (zero_q !== exp_z) begin
            $display("ERREUR [%0s] zero_q attendu=%0b, obtenu=%0b", label, exp_z, zero_q);
            errors = errors + 1;
        end
    end
    endtask

    // PUSHC : empile 8'h01 si carry_q==1, sinon 8'h00
    task exec_pushc;
    begin
        push_val({7'd0, carry_q});
    end
    endtask

    // PUSHZ : empile 8'h01 si zero_q==1, sinon 8'h00
    task exec_pushz;
    begin
        push_val({7'd0, zero_q});
    end
    endtask

    initial begin
        $dumpfile("tb_alu_stack.vcd");
        $dumpvars(0, tb_alu_stack);

        reset_all();

        // --- Test 1 : ADD simple (20 + 22 = 42 = 0x2A), C=0, Z=0 ---
        push_val(8'd20); // NOS
        push_val(8'd22); // TOS
        exec_binary(OP_ADD, 1'b1, 1'b1, 1'b0, 1'b0, "ADD 20+22");
        pop_check(8'd42, "Resultat ADD 20+22");

        // --- Test 2 : Comparaison a < b via SUB (5 - 10 -> 0xFB, C=1, Z=0) + PUSHC ---
        push_val(8'd5);  // NOS (a)
        push_val(8'd10); // TOS (b)
        exec_binary(OP_SUB, 1'b1, 1'b1, 1'b1, 1'b0, "SUB 5-10 (a<b)");
        pop_check(8'hFB, "Resultat SUB 5-10");
        exec_pushc();
        pop_check(8'h01, "PUSHC apres a<b");

        // --- Test 3 : Comparaison a == b via SUB (42 - 42 -> 0x00, C=0, Z=1) + PUSHZ ---
        push_val(8'd42); // NOS (a)
        push_val(8'd42); // TOS (b)
        exec_binary(OP_SUB, 1'b1, 1'b1, 1'b0, 1'b1, "SUB 42-42 (a==b)");
        pop_check(8'h00, "Resultat SUB 42-42");
        exec_pushz();
        pop_check(8'h01, "PUSHZ apres a==b");

        // --- Test 4 : Addition 16 bits en deux octets (0x01FF + 0x0002 = 0x0201) ---
        // Octet bas : 0xFF + 0x02 = 0x01, C=1
        push_val(8'hFF);
        push_val(8'h02);
        exec_binary(OP_ADD, 1'b1, 1'b1, 1'b1, 1'b0, "16b low 0xFF+0x02");
        pop_check(8'h01, "16b low result");

        // Octet haut : 0x01 + 0x00 + C(1) = 0x02, C=0
        push_val(8'h01);
        push_val(8'h00);
        exec_binary(OP_ADDC, 1'b1, 1'b1, 1'b0, 1'b0, "16b high 0x01+0x00+C");
        pop_check(8'h02, "16b high result");

        // --- Test 5 : Operation unaire SHL sur TOS (0x80 << 1 -> 0x00, C=1, Z=1) ---
        push_val(8'h80);
        exec_unary(OP_SHL, 1'b1, 1'b1, 1'b1, 1'b1, "SHL 0x80");
        pop_check(8'h00, "Resultat SHL 0x80");
        exec_pushz();
        pop_check(8'h01, "PUSHZ apres SHL 0x80");

        if (errors == 0) begin
            $display("SUCCES : tous les tests ALU + STACK sont passes.");
        end else begin
            $display("ECHEC : %0d erreur(s) detectee(s).", errors);
        end

        $finish;
    end
endmodule
