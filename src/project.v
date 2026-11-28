/*
 * Copyright (c) 2025 Wilrak0v 
 * SPDX-License-Identifier: Apache-2.0
 */

`timescale 1ns/1ps
`default_nettype none

module tt_um_wilrakov_wilarch (
    input  wire [7:0] ui_in,    // Dedicated inputs
    output wire [7:0] uo_out,   // Dedicated outputs
    input  wire [7:0] uio_in,   // IOs: Input path
    output wire [7:0] uio_out,  // IOs: Output path
    output wire [7:0] uio_oe,   // IOs: Enable path (active high: 0=input, 1=output)
    input  wire       ena,      // always 1 when the design is powered, so you can ignore it
    input  wire       clk,      // clock
    input  wire       rst_n     // reset_n - low to reset
);

  wire mem_cs_n;
  wire mem_sclk;
  wire mem_in;
  wire mem_out;

  wire io_cs_n;
  wire io_sclk;
  wire io_in;
  wire io_out;

  assign mem_in = uio_in[2];
  assign io_in = uio_in[6];

  assign uio_out[0] = mem_cs_n;
  assign uio_out[1] = mem_sclk;
  assign uio_out[2] = 1'b0;
  assign uio_out[3] = mem_out;
  assign uio_out[4] = io_cs_n;
  assign uio_out[5] = io_sclk;
  assign uio_out[6] = 1'b0;
  assign uio_out[7] = io_out;

  assign uio_oe = 8'b1011_1011;

  assign uo_out = {
    rst_n,
    ena,
    ~mem_cs_n,
    mem_sclk,
    ~io_cs_n,
    io_sclk,
    mem_out,
    io_out
  };

  cpu_core #(
      .STACK_DEPTH(32)
  ) u_cpu_core (
      .clk (clk),
      .rst_n (rst_n),
      .mem_cs_n (mem_cs_n),
      .mem_sclk (mem_sclk),
      .mem_in (mem_in),
      .mem_out (mem_out),
      .io_cs_n (io_cs_n),
      .io_sclk (io_sclk),
      .io_in (io_in),
      .io_out (io_out)
  );

  // List all unused inputs to prevent warnings
  wire _unused = &{ui_in, 1'b0};

endmodule
