# WILARCH - A simple stack-based CPU architecture

WILARCH is a small **8-bit stack CPU** designed to be efficient and low cost. It is a chip for [Tiny Tapeout](https://tinytapeout.com), made as part of a Hack Club program.

It has no general-purpose registers and no internal program memory: code and data live in an external memory of up to 64 KB, accessed through a serial link. A second serial link is used for inputs/outputs.

## Main characteristics

- 8-bit data, 16-bit address range (64 KB) ;
- 32-byte internal stack ;
- 8-bit ALU with a **C**arry flag and a **Z**ero flag ;
- **22 instructions**, from 1 to 3 bytes ;
- Von Neumann architecture ;
- Starts at address `0x0000` after reset.

## Quick example

Increment the byte read and send it to the output, in an infinite loop:

| Address | Bytes      | Instruction  |
|---------|------------|--------------|
| `0000`  | `12`       | `IN`         |
| `0001`  | `01 01`    | `PUSH_IMM 1` |
| `0003`  | `07`       | `ADD`        |
| `0004`  | `13`       | `OUT`        |
| `0005`  | `14 00 00` | `JMP 0x0000` |

Memory image: `12 01 01 07 13 14 00 00`

## Source code

| File        | Module                   | Role                            |
|-------------|--------------------------|---------------------------------|
| `project.v` | `tt_um_wilrakov_wilarch` | Tiny Tapeout pinout connections |
| `core.v`    | `cpu_core`               | CPU core with the FSM           |
| `alu.v`     | `alu`                    | Arithmetic and logic unit       |
| `stack.v`   | `stack`                  | Data stack (32 bytes)           |
| `serial.v`  | `serial_master`          | 8-bit serial master (MSB first) |

## External hardware

The processor doesn't work without an **external memory**. It must be an SPI mode 0 slave that understands the 4-byte protocol described in the datasheet. An RP2040 (like the one on the Tiny Tapeout demo board) or an FPGA can do the job.

An **I/O peripheral** is optional, only needed if the program uses `IN` or `OUT`.

A slow clock (in the kHz range) is recommended.

## Documentation

The full datasheet is in [`docs/info.md`](docs/info.md): ISA, flags, serial protocols, pinout and timings.

## Status

- [x] CPU Verilog
- [x] Tests
- [x] Doc
- [x] info.yaml
- [x] Github Action
- [x] Write-up
- [ ] Submit
