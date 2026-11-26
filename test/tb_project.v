`timescale 1ns/1ps
`default_nettype none

module tb_wilarch;

  parameter integer CLK_PERIOD_NS = 20;
  parameter integer TIMEOUT_CYC   = 2000000;
  parameter integer VERBOSE       = 0;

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

  reg        clk   = 1'b0;
  reg        rst_n = 1'b0;
  reg        ena   = 1'b1;
  reg  [7:0] ui_in = 8'h00;
  wire [7:0] uo_out, uio_out, uio_oe, uio_in;

  reg mem_miso = 1'b0;
  reg io_miso  = 1'b0;

  assign uio_in = {1'b0, io_miso, 3'b000, mem_miso, 2'b00};

  always #(CLK_PERIOD_NS/2) clk = ~clk;

  tt_um_wilrakov_wilarch dut (
    .ui_in  (ui_in),
    .uo_out (uo_out),
    .uio_in (uio_in),
    .uio_out(uio_out),
    .uio_oe (uio_oe),
    .ena    (ena),
    .clk    (clk),
    .rst_n  (rst_n)
  );

  wire mem_cs_n = uio_out[0];
  wire mem_sclk = uio_out[1];
  wire mem_mosi = uio_out[3];
  wire io_cs_n  = uio_out[4];
  wire io_sclk  = uio_out[5];
  wire io_mosi  = uio_out[7];

  integer errors       = 0;
  integer err_at_start = 0;
  integer tests_run    = 0;
  integer tests_failed = 0;
  reg     mon_en       = 1'b0;
  reg [8*32-1:0] cur_name;

  task fail(input [8*80-1:0] msg);
    begin
      $display("    [ERROR] t=%0t : %0s", $time, msg);
      errors = errors + 1;
    end
  endtask

  reg pin_err_done = 1'b0;
  always @(posedge clk) begin
    if (mon_en && !pin_err_done) begin
      if ((^{uo_out, uio_out, uio_oe}) === 1'bx) begin
        fail("X/Z on uo_out / uio_out / uio_oe");
        pin_err_done = 1'b1;
      end else if (uio_oe !== 8'b1011_1011) begin
        fail("uio_oe is not 8'b1011_1011");
        pin_err_done = 1'b1;
      end else if (uo_out !== {rst_n, ena, ~uio_out[0], uio_out[1],
                               ~uio_out[4], uio_out[5], uio_out[3], uio_out[7]}) begin
        fail("uo_out mapping does not match uio_out");
        pin_err_done = 1'b1;
      end
    end
  end

  reg [7:0]  mem [0:65535];
  reg [7:0]  m_sh;
  reg [2:0]  m_bit;
  reg [1:0]  m_byte;
  integer    m_nbits;
  reg        m_we;
  reg [15:0] m_addr;
  reg [7:0]  m_rd;

  always @(negedge mem_cs_n) begin
    m_bit   = 3'd0;
    m_byte  = 2'd0;
    m_nbits = 0;
    m_sh    = 8'h00;
    m_we    = 1'b0;
    mem_miso <= 1'b0;
  end

  always @(posedge mem_sclk) begin
    if (mem_cs_n === 1'b0) begin
      m_sh    = {m_sh[6:0], mem_mosi};
      m_nbits = m_nbits + 1;
      if (m_bit == 3'd7) begin
        case (m_byte)
          2'd0: begin
            m_we = m_sh[0];
            if (m_sh[7:1] != 7'd0 && mon_en) fail("invalid WE byte (neither 0x00 nor 0x01)");
          end
          2'd1: m_addr[15:8] = m_sh;
          2'd2: begin
            m_addr[7:0] = m_sh;
            m_rd = mem[{m_addr[15:8], m_sh}];
          end
          2'd3: begin
            if (m_we) mem[m_addr] = m_sh;
            if (VERBOSE) begin
              if (m_we) $display("    [MEM] t=%0t WR [%04h] <= %02h", $time, m_addr, m_sh);
              else      $display("    [MEM] t=%0t RD [%04h] => %02h", $time, m_addr, m_rd);
            end
          end
        endcase
        m_byte = m_byte + 2'd1;
      end
      m_bit = m_bit + 3'd1;
    end
  end

  always @(negedge mem_sclk) begin
    if (mem_cs_n === 1'b0) begin
      if (m_byte == 2'd3 && !m_we) mem_miso <= m_rd[7 - m_bit];
      else                         mem_miso <= 1'b0;
    end
  end

  always @(posedge mem_cs_n) begin
    if (mon_en && m_nbits != 32) begin
      fail("memory transaction: sclk pulse count is not 32");
      $display("      saw %0d sclk pulses", m_nbits);
    end
  end

  reg [7:0] io_in_data = 8'h3C;
  reg [7:0] io_log [0:255];
  integer   io_cnt = 0;
  reg [7:0] io_sh;
  reg [2:0] io_bit;
  integer   io_nbits;

  always @(negedge io_cs_n) begin
    io_bit   = 3'd0;
    io_nbits = 0;
    io_sh    = 8'h00;
    io_miso <= io_in_data[7];
  end

  always @(posedge io_sclk) begin
    if (io_cs_n === 1'b0) begin
      io_sh    = {io_sh[6:0], io_mosi};
      io_nbits = io_nbits + 1;
      io_bit   = io_bit + 3'd1;
    end
  end

  always @(negedge io_sclk) begin
    if (io_cs_n === 1'b0) io_miso <= io_in_data[7 - io_bit];
  end

  always @(posedge io_cs_n) begin
    if (mon_en) begin
      if (io_nbits != 8) begin
        fail("IO transaction: sclk pulse count is not 8");
        $display("      saw %0d sclk pulses", io_nbits);
      end else begin
        if (io_cnt < 256) io_log[io_cnt] = io_sh;
        io_cnt = io_cnt + 1;
        if (VERBOSE) $display("    [IO ] t=%0t received byte = %02h", $time, io_sh);
      end
    end
  end

  task do_reset;
    begin
      mon_en       = 1'b0;
      pin_err_done = 1'b0;
      rst_n        = 1'b0;
      repeat (8) @(posedge clk);
      if (uio_out[0] !== 1'b1) fail("mem_cs_n should be high during reset");
      if (uio_out[4] !== 1'b1) fail("io_cs_n should be high during reset");
      io_cnt = 0;
      @(negedge clk);
      rst_n = 1'b1;
      repeat (2) @(posedge clk);
      mon_en = 1'b1;
    end
  endtask

  integer pw;
  reg [7:0]  exp_v [0:255];
  integer    exp_n;
  reg [15:0] chk_a [0:7];
  reg [7:0]  chk_v [0:7];
  integer    chk_n;

  task emit(input [7:0] x);
    begin
      mem[pw] = x;
      pw = pw + 1;
    end
  endtask

  task i_op(input [7:0] o);
    begin emit(o); end
  endtask

  task i_push(input [7:0] v);
    begin emit(OP_PUSH_IMM); emit(v); end
  endtask

  task i_jmp(input [7:0] o, input [15:0] a);
    begin emit(o); emit(a[15:8]); emit(a[7:0]); end
  endtask

  task i_halt;
    begin i_jmp(OP_JMP, pw[15:0]); end
  endtask

  task expect_io(input [7:0] v);
    begin
      exp_v[exp_n] = v;
      exp_n = exp_n + 1;
    end
  endtask

  task expect_mem(input [15:0] a, input [7:0] v);
    begin
      chk_a[chk_n] = a;
      chk_v[chk_n] = v;
      chk_n = chk_n + 1;
    end
  endtask

  task begin_test(input [8*32-1:0] name);
    integer i;
    begin
      cur_name     = name;
      err_at_start = errors;
      for (i = 0; i < 65536; i = i + 1) mem[i] = 8'h00;
      pw    = 0;
      exp_n = 0;
      chk_n = 0;
    end
  endtask

  task wait_io(input integer n);
    integer c;
    begin
      c = 0;
      while (io_cnt < n && c < TIMEOUT_CYC) begin
        @(posedge clk);
        c = c + 1;
      end
      if (io_cnt < n) begin
        fail("TIMEOUT: expected IO bytes not received");
        $display("      got %0d / %0d IO bytes", io_cnt, n);
      end
    end
  endtask

  task end_test;
    integer i;
    begin
      do_reset;
      wait_io(exp_n);
      repeat (3000) @(posedge clk);
      if (io_cnt != exp_n) begin
        fail("unexpected number of IO bytes");
        $display("      got %0d, expected %0d", io_cnt, exp_n);
      end
      for (i = 0; i < exp_n && i < io_cnt; i = i + 1) begin
        if (io_log[i] !== exp_v[i]) begin
          fail("wrong IO byte");
          $display("      io[%0d] = %02h, expected %02h", i, io_log[i], exp_v[i]);
        end
      end
      for (i = 0; i < chk_n; i = i + 1) begin
        if (mem[chk_a[i]] !== chk_v[i]) begin
          fail("wrong memory content");
          $display("      mem[%04h] = %02h, expected %02h", chk_a[i], mem[chk_a[i]], chk_v[i]);
        end
      end
      tests_run = tests_run + 1;
      if (errors == err_at_start) $display("PASS  %0s", cur_name);
      else begin
        tests_failed = tests_failed + 1;
        $display("FAIL  %0s", cur_name);
      end
    end
  endtask

  task t_bin(input [8*32-1:0] name, input [7:0] op,
             input [7:0] a, input [7:0] b, input [7:0] res);
    begin
      begin_test(name);
      i_push(8'hC3);
      i_push(a);
      i_push(b);
      i_op(op);
      i_op(OP_OUT);
      i_op(OP_OUT);
      i_halt;
      expect_io(res);
      expect_io(8'hC3);
      end_test;
    end
  endtask

  task t_un(input [8*32-1:0] name, input [7:0] op,
            input [7:0] a, input [7:0] res);
    begin
      begin_test(name);
      i_push(8'hC3);
      i_push(a);
      i_op(op);
      i_op(OP_OUT);
      i_op(OP_OUT);
      i_halt;
      expect_io(res);
      expect_io(8'hC3);
      end_test;
    end
  endtask

  integer k;

  initial begin
    $dumpfile("tb_wilarch.vcd");
    $dumpvars(1, tb_wilarch);
    $dumpvars(0, dut);

    $display("=== Starting tt_um_wilrakov_wilarch tests ===");

    begin_test("PUSH + OUT");
    i_push(8'h42); i_op(OP_OUT); i_halt;
    expect_io(8'h42);
    end_test;

    begin_test("NOP");
    i_push(8'h55); i_op(OP_NOP); i_op(OP_NOP); i_op(OP_OUT); i_halt;
    expect_io(8'h55);
    end_test;

    begin_test("illegal opcode acts as NOP");
    i_push(8'h56); i_op(8'h7F); i_op(OP_OUT); i_halt;
    expect_io(8'h56);
    end_test;

    begin_test("DUP");
    i_push(8'h07); i_op(OP_DUP); i_op(OP_OUT); i_op(OP_OUT); i_halt;
    expect_io(8'h07); expect_io(8'h07);
    end_test;

    begin_test("DROP");
    i_push(8'h09); i_push(8'h05); i_op(OP_DROP); i_op(OP_OUT); i_halt;
    expect_io(8'h09);
    end_test;

    begin_test("SWAP");
    i_push(8'hC3); i_push(8'h01); i_push(8'h02); i_op(OP_SWAP);
    i_op(OP_OUT); i_op(OP_OUT); i_op(OP_OUT); i_halt;
    expect_io(8'h01); expect_io(8'h02); expect_io(8'hC3);
    end_test;

    t_bin("ADD",  OP_ADD, 8'h10, 8'h22, 8'h32);
    t_bin("SUB",  OP_SUB, 8'h50, 8'h08, 8'h48);
    t_bin("AND",  OP_AND, 8'hF0, 8'h3C, 8'h30);
    t_bin("OR",   OP_OR,  8'hF0, 8'h0F, 8'hFF);
    t_bin("XOR",  OP_XOR, 8'hFF, 8'h0F, 8'hF0);
    t_un ("NOT",  OP_NOT, 8'h0F, 8'hF0);

    begin_test("SHL + carry");
    i_push(8'h81); i_op(OP_SHL); i_op(OP_PUSH_CARRY);
    i_op(OP_OUT); i_op(OP_OUT); i_halt;
    expect_io(8'h01);
    expect_io(8'h02);
    end_test;

    begin_test("SHR + carry");
    i_push(8'h03); i_op(OP_SHR); i_op(OP_PUSH_CARRY);
    i_op(OP_OUT); i_op(OP_OUT); i_halt;
    expect_io(8'h01);
    expect_io(8'h01);
    end_test;

    begin_test("ADD carry and zero flags");
    i_push(8'hFF); i_push(8'h01); i_op(OP_ADD);
    i_op(OP_PUSH_ZERO); i_op(OP_PUSH_CARRY);
    i_op(OP_OUT); i_op(OP_OUT); i_op(OP_OUT); i_halt;
    expect_io(8'h01);
    expect_io(8'h01);
    expect_io(8'h00);
    end_test;

    begin_test("ADDC");
    i_push(8'hFF); i_push(8'h01); i_op(OP_ADD);
    i_op(OP_DROP);
    i_push(8'h05); i_push(8'h03); i_op(OP_ADDC);
    i_op(OP_OUT); i_halt;
    expect_io(8'h09);
    end_test;

    begin_test("JMP");
    i_push(8'h11);
    i_jmp(OP_JMP, 16'h0010);
    i_push(8'hEE); i_op(OP_OUT);
    pw = 16'h0010;
    i_op(OP_OUT); i_halt;
    expect_io(8'h11);
    end_test;

    begin_test("JZ taken");
    i_push(8'h05); i_push(8'h05); i_op(OP_SUB);
    i_jmp(OP_JZ, 16'h0020);
    i_push(8'hEE); i_op(OP_OUT); i_halt;
    pw = 16'h0020;
    i_push(8'hA0); i_op(OP_OUT); i_halt;
    expect_io(8'hA0);
    end_test;

    begin_test("JZ not taken");
    i_push(8'h05); i_push(8'h04); i_op(OP_SUB);
    i_jmp(OP_JZ, 16'h0020);
    i_push(8'hB0); i_op(OP_OUT); i_halt;
    pw = 16'h0020;
    i_push(8'hEE); i_op(OP_OUT); i_halt;
    expect_io(8'hB0);
    end_test;

    begin_test("countdown loop 3..1");
    i_push(8'h03);
    i_op(OP_DUP);
    i_op(OP_OUT);
    i_push(8'h01);
    i_op(OP_SUB);
    i_jmp(OP_JZ,  16'h000D);
    i_jmp(OP_JMP, 16'h0002);
    i_push(8'hFF);
    i_op(OP_OUT);
    i_halt;
    expect_io(8'h03); expect_io(8'h02); expect_io(8'h01); expect_io(8'hFF);
    end_test;

    begin_test("STORE");
    i_push(8'h77);
    i_push(8'h12); i_push(8'h34); i_push(8'h5A);
    i_op(OP_STORE);
    i_op(OP_OUT); i_halt;
    expect_io(8'h77);
    expect_mem(16'h1234, 8'h5A);
    end_test;

    begin_test("STORE hi/lo not swapped");
    i_push(8'hC0); i_push(8'h07); i_push(8'hA5);
    i_op(OP_STORE);
    i_push(8'h01); i_op(OP_OUT); i_halt;
    expect_io(8'h01);
    expect_mem(16'hC007, 8'hA5);
    expect_mem(16'h07C0, 8'h00);
    end_test;

    begin_test("LOAD");
    mem[16'h0210] = 8'h99;
    mem[16'h1002] = 8'h77;
    i_push(8'hC3);
    i_push(8'h02); i_push(8'h10);
    i_op(OP_LOAD);
    i_op(OP_OUT); i_op(OP_OUT); i_halt;
    expect_io(8'h99); expect_io(8'hC3);
    end_test;

    begin_test("STORE then LOAD");
    i_push(8'h80); i_push(8'h01); i_push(8'hD4); i_op(OP_STORE);
    i_push(8'h80); i_push(8'h01); i_op(OP_LOAD);
    i_op(OP_OUT); i_halt;
    expect_io(8'hD4);
    end_test;

    begin_test("IN");
    io_in_data = 8'h3C;
    i_push(8'hC3); i_op(OP_IN); i_op(OP_OUT); i_op(OP_OUT); i_halt;
    expect_io(8'h00);
    expect_io(8'h3C);
    expect_io(8'hC3);
    end_test;

    begin_test("full stack (8 entries)");
    for (k = 1; k <= 8; k = k + 1) i_push(k[7:0]);
    for (k = 1; k <= 8; k = k + 1) i_op(OP_OUT);
    i_halt;
    for (k = 8; k >= 1; k = k - 1) expect_io(k[7:0]);
    end_test;

    $display("=== %0d tests, %0d failed, %0d error(s) ===",
             tests_run, tests_failed, errors);
    if (errors == 0) $display("ALL TESTS PASSED");
    else             $display("TESTS FAILED");
    $finish;
  end

endmodule

`default_nettype wire
