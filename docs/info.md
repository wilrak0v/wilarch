<!---

This file is used to generate your project datasheet. Please fill in the information below and delete any unused
sections.

You can also include images in this folder and reference them in the markdown. Each image must be less than
512 kb in size, and the combined size of all images must be less than 1 MB.
-->

## How it works

### Global overview

`wilarch` is a small **8-bit stack CPU**. It has no general-purpose registers and no internal program memory: data and code live in an external memory of up to 64 KB, accessed through a serial link.
A second serial link is used for **inputs/outputs** through an external component.

```
                 +------------------------------------------------+
                 |                   cpu_core                     |
                 |                                                |
                 |   PC 16 bits      Finite state machine (FSM)   |
                 |                                                |
                 |   +---------+    +---------------------------+ |
                 |   |  stack  |<-->|  ALU 8 bits + flags       | |
                 |   | 32 x 8b |    |  C (carry), Z (zero)      | |
                 |   +---------+    +---------------------------+ |
                 |                                                |
                 |   +-------------------+  +------------------+  |
                 |   |  serial_master    |  |  serial_master   |  |
                 |   |  (memory)         |  |  (I/O)           |  |
                 +---+---------+---------+--+--------+---------+--+
                               |                     |
                      Serial communication   Serial communication
```

Main characteristics:

- 8-bit data, 16-bit address range (64 KB) ;
- 32-byte internal stack ;
- 8-bit ALU with a **C**arry flag and a **Z**ero flag ;
- **22 instructions**, from 1 to 3 bytes ;
- Von Neumann architecture ;
- Starts at address `0x0000` after reset ;

### Source code organization

| File        | Module                   | Role                             |
|-------------|--------------------------|----------------------------------|
| `project.v` | `tt_um_wilrakov_wilarch` | Tiny Tapeout pinout connections  |
| `core.v`    | `cpu_core`               | CPU core with the FSM            |
| `alu.v`     | `alu`                    | Arithmetic and logic unit        |
| `stack.v`   | `stack`                  | Data stack (32 bytes)          |
| `serial.v`  | `serial_master`          | 8-bit serial master (MSB first)  |

### Programming

#### The stack

All instructions work on the stack. We write `[.. a b]` for a stack where the top is `b` (called TOS, for **T**op **O**f the **S**tack) and the second element is `a` (called NOS, for **N**ext **O**f the **S**tack).

- A "push" adds a value on the top, and a "pop" drops it.
- If the stack is full, the "push" is ignored.
- If the stack is empty, the "pop" is ignored.
- The stack is empty after a reset.

#### The flags

| Flag  | Meaning                       | Value after reset |
|-------|-------------------------------|-------------------|
| **C** | Carry                         | 0                 |
| **Z** | 1 if the last result was zero | 0                 |

Only the ALU instructions (`ADD`, `ADDC`, `SUB`, `AND`, `OR`, `XOR`, `NOT`, `SHL`, `SHR`) change the flags. The stack instructions (`PUSH_*`, `DROP`, `DUP`, `SWAP`), the memory accesses (`STORE`, `LOAD`), `IN`, `OUT` and the jumps don't change them.

#### The ISA

Jump addresses are stored on 2 bytes, **the highest byte first** (big-endian).

| Opcode | Name         | Size | Stack effect                                     | Flags            |
|--------|--------------|------|--------------------------------------------------|------------------|
| `0x00` | `NOP`        | 1    | -                                                | -                |
| `0x01` | `PUSH n`     | 2    | `[..]` → `[.. n]`                                | -                |
| `0x02` | `PUSH_CARRY` | 1    | `[..]` → `[.. C]`                                | -                |
| `0x03` | `PUSH_ZERO`  | 1    | `[..]` → `[.. Z]`                                | -                |
| `0x04` | `DROP`       | 1    | `[.. a]` → `[..]`                                | -                |
| `0x05` | `SWAP`       | 1    | `[.. a b]` → `[.. b a]`                          | -                |
| `0x06` | `DUP`        | 1    | `[.. a]` → `[.. a a]`                            | -                |
| `0x07` | `ADD`        | 1    | `[.. a b]` → `[.. a+b]`                          | C, Z             |
| `0x08` | `ADDC`       | 1    | `[.. a b]` → `[.. a+b+C]`                        | C, Z             |
| `0x09` | `SUB`        | 1    | `[.. a b]` → `[.. a-b]`                          | C (borrow), Z    |
| `0x0A` | `AND`        | 1    | `[.. a b]` → `[.. a & b]`                        | Z                |
| `0x0B` | `OR`         | 1    | `[.. a b]` → `[.. a \| b]`                       | Z                |
| `0x0C` | `XOR`        | 1    | `[.. a b]` → `[.. a ^ b]`                        | Z                |
| `0x0D` | `NOT`        | 1    | `[.. a]` → `[.. ~a]`                             | Z                |
| `0x0E` | `SHL`        | 1    | `[.. a]` → `[.. a<<1]`                           | C = old bit 7, Z |
| `0x0F` | `SHR`        | 1    | `[.. a]` → `[.. a>>1]`                           | C = old bit 0, Z |
| `0x10` | `STORE`      | 1    | `[.. hi lo v]` → `[..]`: write `v` at `{hi, lo}` | -                |
| `0x11` | `LOAD`       | 1    | `[.. hi lo]` → `[.. v]`: read `v` at `{hi, lo}`  | -                |
| `0x12` | `IN`         | 1    | `[..]` → `[.. v]`: `v` is received from I/O      | -                |
| `0x13` | `OUT`        | 1    | `[.. v]` → `[..]`: send `v` to I/O               | -                |
| `0x14` | `JMP hi lo`  | 3    | Nothing ; `PC` ← `{hi, lo}`                      | -                |
| `0x15` | `JZ hi lo`   | 3    | Nothing ; `PC` ← `{hi, lo}` if Z = 1            | -                |

Important details:

- For binary operations, **`a` is the second element while `b` is the top**. So `SUB` computes "NOS - TOS".
- After `SUB`, if there is a borrow then C = 1. This happens when `a < b` (unsigned).
- `LOAD` and `STORE` work in big-endian mode.
- `JZ` **doesn't pop anything**, it only tests the Z flag.
- `OUT` sends the TOS and pops it, while `IN` pushes the received byte.
- All opcodes above `0x15` are treated as `NOP`.
- The PC is 16 bits wide and wraps around after `0xFFFF`. There are no interrupts and no halt instruction.

Useful sequences:

| Purpose              | Sequence                                     | Details |
|----------------------|----------------------------------------------|---------|
| Test if a value is 0 | `DUP`, `PUSH_IMM 0`, `OR`, `DROP`, `JZ ...`  | The original value stays on the stack |
| Compare to `n`       | `DUP`, `PUSH_IMM n`, `SUB`, `DROP`, `JZ ...` | Jump if equal |
| Reset C to 0         | `PUSH_IMM 0`, `PUSH_IMM 0`, `ADD`, `DROP`    | |

### The flow of an instruction

An FSM drives the core. Each instruction works the same way:

1. **Fetch the opcode**: read the opcode from memory and increment `PC`.
2. **Decode**: if the instruction has an operand (`PUSH`, `JMP`, `JZ`), the core fetches it.
3. **Execute**: execute the complete instruction (opcode + operand).

**Performance warning.** Each byte read takes a 4-byte serial transaction. Reading one instruction byte costs about **80 clock cycles**.

| Instruction type | Clock cycles (approx.) |
|------------------|------------------------|
| One byte         | 80                     |
| `PUSH n`         | 155                    |
| `JMP`, `JZ`      | 230                    |
| `IN`, `OUT`      | 100                    |
| `LOAD`, `STORE`  | 160                    |

For example, with a 10 MHz clock, an instruction byte is read in 8 µs.

### Serial communications

Both links use the same module, `serial_master`, which works as follows:

- **SPI mode 0**: SCLK idles low ;
- **MSB first**: 8 bits per byte ;
- **SCLK frequency = project clock frequency divided by 2** ;
- One complete byte takes approximately 19 clock cycles (16 for the 8 bits and a few for the control) ;
- The CS pin is controlled by the core and stays low during the transaction ;

#### External memory protocol

A memory access is a **4-byte** transaction with CS low:

| Byte | Send (MOSI)                            | Receive (MISO)                       |
|------|----------------------------------------|--------------------------------------|
| 0    | Command: `0x00` = read, `0x01` = write | ignored                              |
| 1    | Address, high bits `A[15:8]`           | ignored                              |
| 2    | Address, low bits `A[7:0]`             | ignored                              |
| 3    | Read: `0x00` ; write: byte to write   | Read: **one byte** ; write: ignored  |

So the byte being read is received during the 4th byte.

This protocol was designed specifically for this project: it doesn't work out of the box with commercial memories, so you have to build an adapter with a microcontroller or something similar.

#### I/O protocol

An I/O operation is a **one-byte** transaction with CS low:

- `IN`: the CPU sends `0x00` and pushes the byte received from MISO ;
- `OUT`: the CPU sends the top of the stack (TOS).

An external peripheral can't tell whether the `0x00` was sent by an `IN` or an `OUT`: it's up to the programmer to handle this.

### Reset

The `rst_n` signal is active low and asynchronous. After a reset:

- `PC` = `0x0000`, the stack is empty, C = Z = 0 ;
- Both CS pins are high (inactive) ;
- The CPU reads its first instruction at address `0x0000`.

The external memory must contain the program before the end of the reset.

## External hardware

### Pinout

The inputs `ui_in[7:0]` are not used. All the outputs of the project are digital signals at 3.3 V.

#### Bidirectional pins `uio` (serial communications)

| Pin | Name | Direction | Purpose |
|---|---|---|---|
| `uio[0]` | `mem_cs_n` | Output | Memory: chip select, **active low** |
| `uio[1]` | `mem_sclk` | Output | Memory: serial clock |
| `uio[2]` | `mem_in` | **Input** | Memory: data to the CPU (MISO) |
| `uio[3]` | `mem_out` | Output | Memory: data from the CPU (MOSI) |
| `uio[4]` | `io_cs_n` | Output | I/O: chip select, **active low** |
| `uio[5]` | `io_sclk` | Output | I/O: serial clock |
| `uio[6]` | `io_in` | **Input** | I/O: data to the CPU (MISO) |
| `uio[7]` | `io_out` | Output | I/O: data from the CPU (MOSI) |

Only `uio[2]` and `uio[6]` are inputs.

#### Outputs `uo`

These pins output internal signals; they can be wired to LEDs or a logic analyzer.

| Pin | Signal | Details |
|---|---|---|
| `uo[0]` | `io_out` | Copy of `uio[7]` (I/O MOSI) |
| `uo[1]` | `mem_out` | Copy of `uio[3]` (memory MOSI) |
| `uo[2]` | `io_sclk` | Copy of `uio[5]` |
| `uo[3]` | I/O CS, **active high** | Inverse of `uio[4]` |
| `uo[4]` | `mem_sclk` | Copy of `uio[1]` |
| `uo[5]` | Memory CS, **active high** | Inverse of `uio[0]` |
| `uo[6]` | `ena` | Always 1 when the project is enabled |
| `uo[7]` | `rst_n` | Copy of the reset input |

The LEDs on `uo[5]` and `uo[3]` show the memory and I/O activity.

### External memory (required)

The processor doesn't work without an external memory. You need a component that:

1. works as an **SPI mode 0 slave**, MSB first, with CS active low ;
2. understands the 4-byte protocol ;
3. contains the program.

Timing constraints for building this slave:

- **Prepare the byte to send.** Between the first rising edge of SCLK and the start of the data byte, there are only **5 CPU cycles**. The slave must have found the value by then.
- **Very short CS pulse between two transactions.** When reading a two-byte operand (`JMP`, `JZ`), CS stays high for only one cycle.

Three realistic solutions:

- **The RP2040 of the Tiny Tapeout demo board**: it drives the clock and the pins. With a slow clock, it can emulate a memory in MicroPython or in pure C. For better speed, you can use the PIO block.
- **FPGA or CPLD**: a small RAM or ROM with a small FSM in Verilog is the best option for performance.
- **Any microcontroller** fast enough for the job.

A slow clock (in the kHz range) is recommended.

### I/O peripheral (optional)

The processor works fine without it, as long as the program doesn't execute any `IN` or `OUT`. Otherwise it needs an SPI mode 0 slave component such as:

- **An 8-LED display** driven by a shift register ;
- **A bridge to an MCU**, for example an RP2040 or an RP2350.

### Example programs

The following programs are given in hexadecimal.

**Increment the byte read and send it to the output, in an infinite loop**

| Address | Bytes | Instruction | Stack after |
|---|---|---|---|
| `0000` | `12` | `IN` | `[x]` |
| `0001` | `01 01` | `PUSH_IMM 1` | `[x 1]` |
| `0003` | `07` | `ADD` | `[x+1]` |
| `0004` | `13` | `OUT` | `[]` |
| `0005` | `14 00 00` | `JMP 0x0000` | `[]` |

Memory image: `12 01 01 07 13 14 00 00`

**Counting loop with `JZ`**

| Address | Bytes | Instruction | Stack after |
|---|---|---|---|
| `0000` | `01 05` | `PUSH_IMM 5` | `[5]` |
| `0002` | `01 01` | `PUSH_IMM 1` | `[n 1]` |
| `0004` | `09` | `SUB` | `[n-1]`, Z = 1 if the result is zero |
| `0005` | `15 00 0B` | `JZ 0x000B` | - |
| `0008` | `14 00 02` | `JMP 0x0002` | - |
| `000B` | `04` | `DROP` | `[]` |
| `000C` | `14 00 00` | `JMP 0x0000` | `[]` |

Memory image: `01 05 01 01 09 15 00 0B 14 00 02 04 14 00 00`
