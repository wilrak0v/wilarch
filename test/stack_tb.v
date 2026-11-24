`timescale 1ns/1ps

module tb_stack_only;

    localparam DEPTH = 8;

    reg        clk;
    reg        rst_n;
    reg        push;
    reg        pop;
    reg  [7:0] din;
    wire [7:0] tos;
    wire [7:0] nos;
    wire       empty;
    wire       full;

    integer    i;

    stack #(.DEPTH(DEPTH)) u_stack (
        .clk   (clk),
        .rst_n (rst_n),
        .push  (push),
        .pop   (pop),
        .din   (din),
        .tos   (tos),
        .nos   (nos),
        .empty (empty),
        .full  (full)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    task step_push(input [7:0] val);
        begin
            @(negedge clk);
            din  = val;
            push = 1'b1;
            pop  = 1'b0;
            @(posedge clk);
            #1;
            @(negedge clk);
            push = 1'b0;
            din  = 8'h00;
            #1;
        end
    endtask

    task step_pop;
        begin
            @(negedge clk);
            push = 1'b0;
            pop  = 1'b1;
            @(posedge clk);
            #1;
            @(negedge clk);
            pop = 1'b0;
            #1;
        end
    endtask

    initial begin
        $dumpfile("tb_stack_only.vcd");
        $dumpvars(0, tb_stack_only);

        rst_n = 1'b0;
        push  = 1'b0;
        pop   = 1'b0;
        din   = 8'h00;

        #12;
        rst_n = 1'b1;
        #2;

        $display("[RESET] empty=%b full=%b tos=0x%02h nos=0x%02h", empty, full, tos, nos);

        step_pop();
        $display("[POP ON EMPTY] empty=%b full=%b tos=0x%02h nos=0x%02h", empty, full, tos, nos);

        step_push(8'h11);
        $display("[PUSH 0x11] empty=%b full=%b tos=0x%02h nos=0x%02h", empty, full, tos, nos);

        step_push(8'h22);
        $display("[PUSH 0x22] empty=%b full=%b tos=0x%02h nos=0x%02h", empty, full, tos, nos);

        step_push(8'h33);
        $display("[PUSH 0x33] empty=%b full=%b tos=0x%02h nos=0x%02h", empty, full, tos, nos);

        step_pop();
        $display("[POP -> 0x33] empty=%b full=%b tos=0x%02h nos=0x%02h", empty, full, tos, nos);

        step_pop();
        $display("[POP -> 0x22] empty=%b full=%b tos=0x%02h nos=0x%02h", empty, full, tos, nos);

        for (i = 1; i <= DEPTH; i = i + 1) begin
            step_push(8'hA0 + i[7:0]);
        end
        $display("[FULL] empty=%b full=%b tos=0x%02h nos=0x%02h", empty, full, tos, nos);

        step_push(8'hFF);
        $display("[PUSH ON FULL] empty=%b full=%b tos=0x%02h nos=0x%02h", empty, full, tos, nos);

        for (i = 0; i < DEPTH; i = i + 1) begin
            step_pop();
            $display("[POP %0d] empty=%b full=%b tos=0x%02h nos=0x%02h", i+1, empty, full, tos, nos);
        end

        $display("Stack test finished.");
        $finish;
    end

endmodule
