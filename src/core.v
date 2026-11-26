`timescale 1ns/1ps
`default_nettype none

module cpu_core #(
    parameter integer STACK_DEPTH = 8
) (
    input  wire        clk,
    input  wire        rst_n,
    output reg         mem_cs_n,
    output wire        mem_sclk,
    input  wire        mem_in,
    output wire        mem_out,
    output reg         io_cs_n,
    output wire        io_sclk,
    input  wire        io_in,
    output wire        io_out
);
    localparam [7:0]
        OP_NOP        = 8'h00,
        OP_PUSH_IMM   = 8'h01,
        OP_PUSH_CARRY = 8'h02,
        OP_PUSH_ZERO  = 8'h03,
        OP_DROP       = 8'h04,
        OP_SWAP       = 8'h05,
        OP_DUP        = 8'h06,
        OP_ADD        = 8'h07,
        OP_ADDC       = 8'h08,
        OP_SUB        = 8'h09,
        OP_AND        = 8'h0A,
        OP_OR         = 8'h0B,
        OP_XOR        = 8'h0C,
        OP_NOT        = 8'h0D,
        OP_SHL        = 8'h0E,
        OP_SHR        = 8'h0F,
        OP_STORE      = 8'h10,
        OP_LOAD       = 8'h11,
        OP_IN         = 8'h12,
        OP_OUT        = 8'h13,
        OP_JMP        = 8'h14,
        OP_JZ         = 8'h15;

    localparam [3:0]
        S_IDLE       = 4'd0,
        S_MEM_START  = 4'd1,
        S_MEM_WAIT   = 4'd2,
        S_DECODE     = 4'd3,
        S_EXEC       = 4'd4,
        S_POP_1      = 4'd5,
        S_POP_2      = 4'd6,
        S_PUSH_RES   = 4'd7,
        S_IO_START   = 4'd8,
        S_IO_WAIT    = 4'd9;

    localparam [1:0]
        ROLE_FETCH_OP  = 2'd0,
        ROLE_FETCH_ARG = 2'd1,
        ROLE_LOAD_VAL  = 2'd2,
        ROLE_STORE_VAL = 2'd3;

    localparam [3:0]
        ALU_ADD  = 4'd0,
        ALU_ADDC = 4'd1,
        ALU_SUB  = 4'd2,
        ALU_AND  = 4'd3,
        ALU_OR   = 4'd4,
        ALU_XOR  = 4'd5,
        ALU_NOT  = 4'd6,
        ALU_SHL  = 4'd7,
        ALU_SHR  = 4'd8;

    reg  [3:0]  state;
    reg  [1:0]  mem_role;
    reg  [1:0]  byte_cnt;
    reg         mem_we;
    reg  [15:0] mem_addr;
    reg  [7:0]  mem_wdata;
    reg         mem_start;
    reg  [7:0]  mem_tx;
    wire [7:0]  mem_rx;
    wire        mem_busy;
    reg         mem_busy_q;

    reg         io_start;
    reg  [7:0]  io_tx;
    wire [7:0]  io_rx;
    wire        io_busy;
    reg         io_busy_q;

    reg  [15:0] pc;
    reg  [7:0]  opcode;
    reg  [7:0]  arg0;
    reg  [7:0]  arg1;
    reg         arg_idx;
    reg         args_needed;
    reg         two_byte_arg;

    reg  [7:0]  val_a;
    reg  [7:0]  val_b;
    reg  [7:0]  addr_hi_q;
    reg  [7:0]  addr_lo_q;
    reg  [1:0]  pop_step;

    reg         stk_push;
    reg         stk_pop;
    reg  [7:0]  stk_din;
    wire [7:0]  stk_tos;
    wire [7:0]  stk_nos;

    reg         alu_c_we;
    reg         alu_z_we;
    reg         alu_c_clear;
    reg  [3:0]  alu_op;
    reg  [7:0]  alu_a;
    reg  [7:0]  alu_b;
    wire [7:0]  alu_res;
    wire        alu_carry;
    wire        alu_zero;

    stack #(
        .DEPTH(STACK_DEPTH)
    ) u_stack (
        .clk   (clk),
        .rst_n (rst_n),
        .push  (stk_push),
        .pop   (stk_pop),
        .din   (stk_din),
        .tos   (stk_tos),
        .nos   (stk_nos),
        .empty (),
        .full  ()
    );

    alu #(
        .WIDTH(8)
    ) u_alu (
        .clk     (clk),
        .rst_n   (rst_n),
        .c_we    (alu_c_we),
        .z_we    (alu_z_we),
        .c_clear (alu_c_clear),
        .op      (alu_op),
        .a       (alu_a),
        .b       (alu_b),
        .result  (alu_res),
        .carry_q (alu_carry),
        .zero_q  (alu_zero)
    );

    serial_master u_mem_ser (
        .clk     (clk),
        .rst_n   (rst_n),
        .start   (mem_start),
        .tx_data (mem_tx),
        .rx_data (mem_rx),
        .busy    (mem_busy),
        .cs_n    (),
        .sclk    (mem_sclk),
        .in      (mem_in),
        .out     (mem_out)
    );

    serial_master u_io_ser (
        .clk     (clk),
        .rst_n   (rst_n),
        .start   (io_start),
        .tx_data (io_tx),
        .rx_data (io_rx),
        .busy    (io_busy),
        .cs_n    (),
        .sclk    (io_sclk),
        .in      (io_in),
        .out     (io_out)
    );

    always @(*) begin
        mem_tx = 8'h00;
        case (byte_cnt)
            2'd0:    mem_tx = mem_we ? 8'h01 : 8'h00;
            2'd1:    mem_tx = mem_addr[15:8];
            2'd2:    mem_tx = mem_addr[7:0];
            2'd3:    mem_tx = mem_we ? mem_wdata : 8'h00;
            default: mem_tx = 8'h00;
        endcase
    end

    always @(*) begin
        args_needed  = 1'b0;
        two_byte_arg = 1'b0;
        case (opcode)
            OP_PUSH_IMM: begin
                args_needed  = 1'b1;
                two_byte_arg = 1'b0;
            end
            OP_JMP, OP_JZ: begin
                args_needed  = 1'b1;
                two_byte_arg = 1'b1;
            end
            default: begin
                args_needed  = 1'b0;
                two_byte_arg = 1'b0;
            end
        endcase
    end

    wire mem_done_byte = mem_busy_q && !mem_busy;
    wire io_done_byte  = io_busy_q  && !io_busy;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state       <= S_IDLE;
            mem_role    <= ROLE_FETCH_OP;
            byte_cnt    <= 2'd0;
            mem_we      <= 1'b0;
            mem_addr    <= 16'h0000;
            mem_wdata   <= 8'h00;
            mem_start   <= 1'b0;
            mem_cs_n    <= 1'b1;
            mem_busy_q  <= 1'b0;

            io_start    <= 1'b0;
            io_tx       <= 8'h00;
            io_cs_n     <= 1'b1;
            io_busy_q   <= 1'b0;

            pc          <= 16'h0000;
            opcode      <= 8'h00;
            arg0        <= 8'h00;
            arg1        <= 8'h00;
            arg_idx     <= 1'b0;

            val_a       <= 8'h00;
            val_b       <= 8'h00;
            addr_hi_q   <= 8'h00;
            addr_lo_q   <= 8'h00;
            pop_step    <= 2'd0;

            stk_push    <= 1'b0;
            stk_pop     <= 1'b0;
            stk_din     <= 8'h00;

            alu_c_we    <= 1'b0;
            alu_z_we    <= 1'b0;
            alu_c_clear <= 1'b0;
            alu_op      <= ALU_ADD;
            alu_a       <= 8'h00;
            alu_b       <= 8'h00;
        end else begin
            mem_start   <= 1'b0;
            io_start    <= 1'b0;
            stk_push    <= 1'b0;
            stk_pop     <= 1'b0;
            alu_c_we    <= 1'b0;
            alu_z_we    <= 1'b0;
            alu_c_clear <= 1'b0;
            mem_busy_q  <= mem_busy;
            io_busy_q   <= io_busy;

            case (state)
                S_IDLE: begin
                    mem_cs_n <= 1'b1;
                    io_cs_n  <= 1'b1;
                    mem_role <= ROLE_FETCH_OP;
                    mem_we   <= 1'b0;
                    mem_addr <= pc;
                    byte_cnt <= 2'd0;
                    arg_idx  <= 1'b0;
                    pop_step <= 2'd0;
                    state    <= S_MEM_START;
                end

                S_MEM_START: begin
                    mem_cs_n  <= 1'b0;
                    mem_start <= 1'b1;
                    state     <= S_MEM_WAIT;
                end

                S_MEM_WAIT: begin
                    if (mem_done_byte) begin
                        if (byte_cnt == 2'd3) begin
                            mem_cs_n <= 1'b1;
                            case (mem_role)
                                ROLE_FETCH_OP: begin
                                    opcode <= mem_rx;
                                    pc     <= pc + 16'd1;
                                    state  <= S_DECODE;
                                end
                                ROLE_FETCH_ARG: begin
                                    if (!arg_idx)
                                        arg0 <= mem_rx;
                                    else
                                        arg1 <= mem_rx;
                                    pc <= pc + 16'd1;

                                    if (two_byte_arg && !arg_idx) begin
                                        arg_idx  <= 1'b1;
                                        byte_cnt <= 2'd0;
                                        mem_addr <= pc + 16'd1;
                                        state    <= S_MEM_START;
                                    end else begin
                                        state <= S_EXEC;
                                    end
                                end
                                ROLE_LOAD_VAL: begin
                                    stk_din  <= mem_rx;
                                    stk_push <= 1'b1;
                                    state    <= S_IDLE;
                                end
                                ROLE_STORE_VAL: begin
                                    state <= S_IDLE;
                                end
                                default: begin
                                    state <= S_IDLE;
                                end
                            endcase
                        end else begin
                            byte_cnt  <= byte_cnt + 2'd1;
                            state     <= S_MEM_START;
                        end
                    end
                end

                S_DECODE: begin
                    if (args_needed) begin
                        mem_role <= ROLE_FETCH_ARG;
                        mem_we   <= 1'b0;
                        mem_addr <= pc;
                        byte_cnt <= 2'd0;
                        arg_idx  <= 1'b0;
                        state    <= S_MEM_START;
                    end else begin
                        state <= S_EXEC;
                    end
                end

                S_EXEC: begin
                    case (opcode)
                        OP_NOP: begin
                            state <= S_IDLE;
                        end
                        OP_PUSH_IMM: begin
                            stk_din  <= arg0;
                            stk_push <= 1'b1;
                            state    <= S_IDLE;
                        end

                        OP_PUSH_CARRY: begin
                            stk_din  <= {7'b0000000, alu_carry};
                            stk_push <= 1'b1;
                            state    <= S_IDLE;
                        end

                        OP_PUSH_ZERO: begin
                            stk_din  <= {7'b0000000, alu_zero};
                            stk_push <= 1'b1;
                            state    <= S_IDLE;
                        end

                        OP_DROP: begin
                            stk_pop <= 1'b1;
                            state   <= S_IDLE;
                        end

                        OP_DUP: begin
                            stk_din  <= stk_tos;
                            stk_push <= 1'b1;
                            state    <= S_IDLE;
                        end

                        OP_SWAP: begin
                            // [.. a b] -> [.. b a]   (b = tos, a = nos)
                            val_b    <= stk_tos;
                            val_a    <= stk_nos;
                            stk_pop  <= 1'b1;
                            pop_step <= 2'd0;
                            state    <= S_POP_1;
                        end

                        OP_ADD, OP_ADDC, OP_SUB,
                        OP_AND, OP_OR, OP_XOR: begin
                            // a = nos, b = tos : on capture les DEUX ici
                            alu_a    <= stk_nos;
                            alu_b    <= stk_tos;
                            stk_pop  <= 1'b1;
                            pop_step <= 2'd0;
                            state    <= S_POP_1;
                        end

                        OP_NOT, OP_SHL, OP_SHR: begin
                            alu_b <= stk_tos;
                            case (opcode)
                                OP_NOT: begin
                                    alu_op   <= ALU_NOT;
                                    alu_c_we <= 1'b0;
                                    alu_z_we <= 1'b1;
                                end
                                OP_SHL: begin
                                    alu_op   <= ALU_SHL;
                                    alu_c_we <= 1'b1;
                                    alu_z_we <= 1'b1;
                                end
                                default: begin
                                    alu_op   <= ALU_SHR;
                                    alu_c_we <= 1'b1;
                                    alu_z_we <= 1'b1;
                                end
                            endcase
                            stk_pop <= 1'b1;
                            state   <= S_PUSH_RES;
                        end

                        OP_LOAD: begin
                            // pile : [.. hi lo]  (lo au sommet)
                            addr_lo_q <= stk_tos;
                            addr_hi_q <= stk_nos;
                            stk_pop   <= 1'b1;
                            state     <= S_POP_1;
                        end

                        OP_STORE: begin
                            // pile : [.. hi lo val]  (val au sommet)
                            mem_wdata <= stk_tos;
                            addr_lo_q <= stk_nos;
                            stk_pop   <= 1'b1;
                            state     <= S_POP_1;
                        end

                        OP_IN: begin
                            io_tx <= 8'h00;
                            state <= S_IO_START;
                        end

                        OP_OUT: begin
                            io_tx <= stk_tos;
                            state <= S_IO_START;
                        end

                        OP_JMP: begin
                            pc    <= {arg0, arg1};
                            state <= S_IDLE;
                        end

                        OP_JZ: begin
                            if (alu_zero)
                                pc <= {arg0, arg1};
                            state <= S_IDLE;
                        end

                        default: begin
                            state <= S_IDLE;
                        end
                    endcase
                end

                S_POP_1: begin
                    if (opcode == OP_SWAP) begin
                        stk_pop <= 1'b1;
                        state   <= S_POP_2;
                    end else if (opcode == OP_LOAD) begin
                        stk_pop  <= 1'b1;
                        mem_role <= ROLE_LOAD_VAL;
                        mem_we   <= 1'b0;
                        mem_addr <= {addr_hi_q, addr_lo_q};
                        byte_cnt <= 2'd0;
                        state    <= S_MEM_START;
                    end else if (opcode == OP_STORE) begin
                        stk_pop <= 1'b1;
                        state   <= S_POP_2;
                    end else begin
                        case (opcode)
                            OP_ADD:  begin alu_op <= ALU_ADD;  alu_c_we <= 1'b1; alu_z_we <= 1'b1; end
                            OP_ADDC: begin alu_op <= ALU_ADDC; alu_c_we <= 1'b1; alu_z_we <= 1'b1; end
                            OP_SUB:  begin alu_op <= ALU_SUB;  alu_c_we <= 1'b1; alu_z_we <= 1'b1; end
                            OP_AND:  begin alu_op <= ALU_AND;  alu_c_we <= 1'b0; alu_z_we <= 1'b1; end
                            OP_OR:   begin alu_op <= ALU_OR;   alu_c_we <= 1'b0; alu_z_we <= 1'b1; end
                            OP_XOR:  begin alu_op <= ALU_XOR;  alu_c_we <= 1'b0; alu_z_we <= 1'b1; end
                            default: ;
                        endcase
                        stk_pop <= 1'b1;
                        state   <= S_PUSH_RES;
                    end
                end

                S_POP_2: begin
                    if (opcode == OP_SWAP) begin
                        stk_din  <= val_b;
                        stk_push <= 1'b1;
                        pop_step <= 2'd1;
                        state    <= S_PUSH_RES;
                    end else if (opcode == OP_STORE) begin
                        addr_hi_q <= stk_nos;
                        mem_addr  <= {stk_nos, addr_lo_q};
                        mem_role  <= ROLE_STORE_VAL;
                        mem_we    <= 1'b1;
                        stk_pop   <= 1'b1;
                        byte_cnt  <= 2'd0;
                        state     <= S_MEM_START;
                    end else begin
                        state <= S_IDLE;
                    end
                end

                S_PUSH_RES: begin
                    if (opcode == OP_SWAP) begin
                        if (pop_step == 2'd1) begin
                            stk_din  <= val_a;
                            stk_push <= 1'b1;
                        end
                        state <= S_IDLE;
                    end else begin
                        stk_din  <= alu_res;
                        stk_push <= 1'b1;
                        state    <= S_IDLE;
                    end
                end

                S_IO_START: begin
                    io_cs_n  <= 1'b0;
                    io_start <= 1'b1;
                    state    <= S_IO_WAIT;
                end

                S_IO_WAIT: begin
                    if (io_done_byte) begin
                        io_cs_n <= 1'b1;
                        if (opcode == OP_IN) begin
                            stk_din  <= io_rx;
                            stk_push <= 1'b1;
                        end else if (opcode == OP_OUT) begin
                            stk_pop <= 1'b1;
                        end
                        state <= S_IDLE;
                    end
                end

                default: begin
                    state <= S_IDLE;
                end
            endcase
        end
    end
endmodule
