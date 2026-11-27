<!---

This file is used to generate your project datasheet. Please fill in the information below and delete any unused
sections.

You can also include images in this folder and reference them in the markdown. Each image must be less than
512 kb in size, and the combined size of all images must be less than 1 MB.
-->

## How it works

### Global overview 

`wilarch` is a small **8-bits stack cpu**. It doesn't get general register nor internal programming memory: the data and the code are in a 64KB-max external memory which is accessible by a serial communication.
There is a second serial communication that is useful for **inputs/outputs** through an external component.
 
```
                 +------------------------------------------------+
                 |                   cpu_core                     |
                 |                                                |
                 |   PC 16 bits      Finite state machine (FSM)   |
                 |                                                |
                 |   +---------+    +---------------------------+ |
                 |   |  stack  |<-->|  ALU 8 bits + flags       | |
                 |   | 8 x 8 b |    |  C (carry), Z (zero)      | |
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

- 8-bits datas, 16-bits range for addresses (64KB) ;
- 8-bytes internal stack ;
- 8-bits ALU with a **C**arry and a **Z**ero flags ;
- **22 instructions** from 1 byte to 3 ;
- von Neumann architecture ;
- Start at the `0x0000` address after reset ;

### Source code organization
| File        | Module                   | Role                             |
|-------------|--------------------------|----------------------------------|
| `project.v` | `tt_um_wilrakov_wilarch` | Tiny Tapeout pinout connections  |
| `core.v`    | `cpu_core`               | CPU Core with the FSM            |
| `alu.v`     | `alu`                    | Arithmetic and logic unit        |
| `stack.v`   | `stack`                  | Data stack (8 bytes)             |
| `serial.v`  | `serial_master`          | Serial master 8-bits (MSB first) |

### Programmation

#### The stack

All the instructions work on the stack. We write `[.. a b]` a stack where the top is `b` (called TOS) and the second element is `a` (called NOS for **N**ext **O**f the **S**tack).

- a "push" push a value on the top, and a "pop" drop it.
- if the stack is full, the "push" is ignored.
- if the stack is empty, the "pop" is ignored.
- the stack is empty after a reset.

#### The flags

| Flags | Meaning                       | Value after reset |
|-------|-------------------------------|-------------------|
| **C** | Carry                         | 0                 |
| **Z** | 1 if the last result was null | 0                 |

Only the ALU instructions (`ADD`, `ADDC`, `SUB`, `AND`, `OR`, `XOR`, `NOT`, `SHL`, `SHR`) change the flags. The stack instructions (`PUSH_*`, `DROP`, `DUP`, `SWAP`), the memory access (`STORE`, `LOAD`), `IN`, `OUT` and the jumps don't change them.

#### The ISA

The jump addresses are stores in 2 bytes, **the highest byte firstly** (big-endian).

| Opcode | Name         | Size | Stack effect                                  | Flags            |
|--------|--------------|------|--------------------------------------------------|------------------|
| `0x00` | `NOP`        | 1    | -                                                | -                |
| `0x01` | `PUSH n`     | 2    | `[..]` → `[.. n]`                                | -                |
| `0x02` | `PUSH_CARRY` | 1    | `[..]` → `[.. C]`                                | -                |
| `0x03` | `PUSH_ZERO`  | 1    | `[..]` → `[.. Z]`                                | -                |
| `0x04` | `DROP`       | 1    | `[.. a]` → `[..]`                                | -                |
| `0x05` | `SWAP`       | 1    | `[.. a b]` → `[.. b a]`                          | -                |
| `0x06` | `DUP`        | 1    | `[.. a ]` → `[.. a a]`                           | -                |
| `0x07` | `ADD`        | 1    | `[.. a b]` → `[.. a+b]`                          | C, Z             |
| `0x08` | `ADDC`       | 1    | `[.. a b]` → `[.. a+b+C]`                        | C, Z             |
| `0x09` | `SUB`        | 1    | `[.. a b]` → `[.. a-b`                           | C (borrow), Z    |
| `0x0A` | `AND`        | 1    | `[.. a b]` → `[.. a & b]`                        | Z                |
| `0x0B` | `OR`         | 1    | `[.. a b]` → `[.. a \| b]`                       | Z                |
| `0x0C` | `XOR`        | 1    | `[.. a b]` → `[.. a ^ b]`                        | Z                |
| `0x0D` | `NOT`        | 1    | `[.. a]` → `[.. ~a]`                             | Z                |
| `0x0E` | `SHL`        | 1    | `[.. a]` → `[.. a<<1]`                           | C = old 7 bit, Z |
| `0x0F` | `SHR`        | 1    | `[.. a]` → `[.. a>>1]`                           | C = old 0 bit, Z |
| `0x10` | `STORE`      | 1    | `[.. hi lo v]` → `[..]`: write `v` at `{hi, lo}` | –                |
| `0x11` | `LOAD`       | 1    | `[.. hi lo]` → `[.. v]`: read `v` at `{hi, lo}`  | –                |
| `0x12` | `IN`         | 1    | `[..]` → `[.. v]`: `v` receive from I/O          | –                |
| `0x13` | `OUT`        | 1    | `[.. v]` → `[..]`: send `v` to I/O               | –                |
| `0x14` | `JMP hi lo`  | 3    | Nothing ; `PC` ← `{hi, lo}`                      | –                |
| `0x15` | `JZ hi lo`   | 3    | Nothing ; `PC` ← `{hi, lo}` if Z = 1             | –                |

Important details:

- For the binary operations **`a` is the second element while `b` is the top**. So `SUB` compute "NOS-TOS"
- After `SUB`, if there is a borrow then C = 1, so that happens when `a < b` (unsigned).
- `LOAD` and `STORE` work in big-endian mode
- `JZ` **doesn't pop anything**, it only tests the Z flag
- `OUT` sends TOS and pops it while `IN` push the received byte
- All opcode above `0x15` are considered as `NOP` instructions
- The PC is 16-bits wide and loop when it comes to `0xFFFF`. There isn't interruptions or stop instructions

Useful sequences:

| Purpose              | Sequences                                    | Details |
|----------------------|----------------------------------------------|---------|
| Test if a value is 0 | `DUP`, `PUSH_IMM 0`, `OR`, `DROP`, `JZ ...`  | The original value stay on the stack |
| Compare to `n`       | `DUP`, `PUSH_IMM n`, `SUB`, `DROP`, `JZ ...` | Jump if equals |
| Reset C to 0         | `PUSH_IMM 0`, `PUSH_IMM 0`, `ADD`, `DROP`    | |

### The flow of an instruction

A FSM drive the core. Each instruction work on the same way:

1. **Fetch the opcode**: fetch the opcode from the memory and increment `PC`.
2. **Decode**: if the instruction is an operand (`PUSH`, `JMP`, `JZ`), the core fetch it
3. **Execute**: execute the complete instruction (opcode + operand)

**Performance warning.** Each byte read take a 4-bytes serial communication. One instruction byte cost about **80 clock cycles**.

| Instruction type | Clock cycles (approx.) |
|------------------|------------------------|
| One byte         | 80                     |
| `PUSH n`         | 155                    |
| `JMP`, `JZ`      | 230                    |
| `IN`, `OUT`      | 100                    |
| `LOAD`, `STORE`  | 160                    |

For example, with a 10MHz clock, an instruction byte is read in 8µs.

### Serial communications

The both use the same module `serial_master` with the following functionnement:

- **SPI mode 0**: SCLK is sleeping at down state ;
- **MSB firstly**: 8-bits each byte ;
- **SCLK frequency = project clock frequence divided by 2** ;
- One complete byte take approximatively 19 clock cycles (16 for the 8-bits and some for the control) ;
- The CS pin is controled by the core and stay down during the transaction ;

#### External memory protocol

A memory access is a **4-bytes** transaction with CS at down state:

| Byte | Send (MOSI)                            | Receive (MISO)                       |
|------|----------------------------------------|--------------------------------------|
| 0    | Command: `0x00` = read, `0x01` = write | ignored                              |
| 1    | Adress, high bits `A[15:8]`            | ignored                              |
| 2    | Adress, light bits `A[7:0]`            | ignored                              |
| 3    | Read: `0x00` ; write : byte-to-write   | Read: **one byte** ; write : ignored |

So the read byte is received during the 4th bytes.

That's a protocol designed specifiquely for this project: it doesn't work out of the box with commercial memory, you have to make an adapter with a microcontroller or something like that.

#### I/O protocol

An I/O operation is a **one byte** transaction with CS at down state:

- `IN`: the CPU send `0x00` and push the received byte from MISO ;
- `OUT`: the CPU send the top of the stack (TOS).

An external periphiral can't know if it's a `IN` or a `OUT` that sended `0x00`: it's up to the programmer to manage this.

### Reset

The signal `rst_n` is active at down state and it is async. After a reset:

- `PC` = `0x0000`, the stack is empty, C = Z = 0 ;
- Both of the CS are at high state (not active) ;
- The CPU read its first instruction at `0x0000` address.

The external memory has to know the program before the end of the reset.


## How to test

// TODO: do that shit

Explain how to use your project

## External hardware

### Pinout

The inputs `ui_in[7:0]` are not used. All the outputs of the project are numeric signals in 3.3v.

#### Bidirectionnal pins `uio` (serial communications)

| Pin | Name | Direction | Purpose |
|---|---|---|---|
| `uio[0]` | `mem_cs_n` | Output | Memory: chip select, **active down** |
| `uio[1]` | `mem_sclk` | Output | Memory: serial clock |
| `uio[2]` | `mem_in` | **Input** | Memory: data to the CPU (MISO) |
| `uio[3]` | `mem_out` | Output | Memory: data from the cpu (MOSI) |
| `uio[4]` | `io_cs_n` | Output | I/O: chip select, **actif bas** |
| `uio[5]` | `io_sclk` | Output | I/O: serial clock |
| `uio[6]` | `io_in` | **Input** | I/O: data to the CPU (MISO) |
| `uio[7]` | `io_out` | Output | I/O: data from the CPU (MOSI) |

Only `uio[2]` and `uio[6]` are inputs.

#### Outputs `uo`

These pins output the internal signals; they can be wire up to LEDs or a logic analyser.

| Pin | Signal | Details |
|---|---|---|
| `uo[0]` | `io_out` | Copy of `uio[7]` (MOSI I/O) |
| `uo[1]` | `mem_out` | Copy of `uio[3]` (MOSI memory) |
| `uo[2]` | `io_sclk` | Copy of `uio[5]` |
| `uo[3]` | CS I/O **active high** | Reverse of `uio[4]`) |
| `uo[4]` | `mem_sclk` | Copy of `uio[1]` |
| `uo[5]` | CS memory **active high** | Reverse of `uio[0]`) |
| `uo[6]` | `ena` | Always to one when the project is on |
| `uo[7]` | `rst_n` | Copy of the reset input |

LEDs on `uo[5]` and `uo[3]` show the memory and I/O activity.

### External memory (needed)

The processor doesn't work without external memory. So we need a component which:

1. work like a **SPI 0 slave**, MSB first, with CS active low ;
2. know the 4-bytes protocol ;
3. contains the program.

Timing constraints to make this slave:

- **Prepare the byte to send.** Between the first high state of SCLK and the first high state of the data byte, there is only **5 CPU cycles**. The slave must have found the value at this time.
- **CS very brief between two transactions.** While the read of an operand on two bytes (`JMP`, `JZ`), CS is high during only one cycle.

Three realistics solutions: 

- **The RP2040 of the Tiny Tapeout demo board**: it drives the clock and the pins. With a slow clock it can emulate a memory in MicroPython or in pure C. For a better speed, you can use the PIO block.
- **FPGA or CPLD**: a small RAM or ROM with a small FSM in Verilog is the best performance option.
- **Any microcontrollers** that can be fast for that.

It's recommended to use a slow clock (in kHz).

### I/O Peripheral (optionnal)

The processor works well without it only if it doesn't execute any `IN` and `OUT`. Otherwise it needs a SPI 0 slave component such as:

- **8-LEDs screen** with a shifting register.
- **A bridge to a MCU**, for example a RP2040 or RP2350.

### Examples programs

The following programs are given in hexadecimal.

**Increment the read byte and send it in output, and loop infinitely**

| Address | Bytes | Instruction | Stack after |
|---|---|---|---|
| `0000` | `12` | `IN` | `[x]` |
| `0001` | `01 01` | `PUSH_IMM 1` | `[x 1]` |
| `0003` | `07` | `ADD` | `[x+1]` |
| `0004` | `13` | `OUT` | `[]` |
| `0005` | `14 00 00` | `JMP 0x0000` | `[]` |

Memory image: `12 01 01 07 13 14 00 00`

**Loop to count with `JZ`**

| Address | Bytes | Instruction | Stack after |
|---|---|---|---|
| `0000` | `01 05` | `PUSH_IMM 5` | `[5]` |
| `0002` | `01 01` | `PUSH_IMM 1` | `[n 1]` |
| `0004` | `09` | `SUB` | `[n-1]`, Z = 1 the result is nul |
| `0005` | `15 00 0B` | `JZ 0x000B` | - |
| `0008` | `14 00 02` | `JMP 0x0002` | - |
| `000B` | `04` | `DROP` | `[]` |
| `000C` | `14 00 00` | `JMP 0x0000` | `[]` |

Memory image: `01 05 01 01 09 15 00 0B 14 00 02 04 14 00 00`
