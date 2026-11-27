`default_nettype none
`timescale 1ns / 1ps

module tb ();

  initial begin
    $dumpfile("tb.fst");
    $dumpvars(0, tb);
    #1;
  end

  reg clk;
  reg rst_n;
  reg ena;
  reg [7:0] ui_in;
  reg [7:0] uio_in;
  wire [7:0] uo_out;
  wire [7:0] uio_out;
  wire [7:0] uio_oe;

`ifdef GL_TEST
  wire VDD = 1'b1;
  wire VSS = 1'b0;
`endif

  wire mem_cs_n = uio_out[0];
  wire mem_sclk = uio_out[1];
  wire mem_mosi = uio_out[3];
  wire io_cs_n  = uio_out[4];
  wire io_sclk  = uio_out[5];
  wire io_mosi  = uio_out[7];

  tt_um_wilrakov_wilarch user_project (

`ifdef GL_TEST
      .VPWR(VDD),
      .VGND(VSS),
`endif

      .ui_in  (ui_in),
      .uo_out (uo_out),
      .uio_in (uio_in),
      .uio_out(uio_out),
      .uio_oe (uio_oe),
      .ena    (ena),
      .clk    (clk),
      .rst_n  (rst_n)
  );

endmodule

`default_nettype wire
