# SPDX-FileCopyrightText: © 2024 Tiny Tapeout
# SPDX-License-Identifier: Apache-2.0
#

import os

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, RisingEdge

CLK_PERIOD_NS = 20
TIMEOUT_CYC = int(os.environ.get("TIMEOUT_CYC", "2000000"))
VERBOSE = int(os.environ.get("VERBOSE", "0"))

OP_NOP = 0x00
OP_PUSH_IMM = 0x01
OP_PUSH_CARRY = 0x02
OP_PUSH_ZERO = 0x03
OP_DROP = 0x04
OP_SWAP = 0x05
OP_DUP = 0x06
OP_ADD = 0x07
OP_ADDC = 0x08
OP_SUB = 0x09
OP_AND = 0x0A
OP_OR = 0x0B
OP_XOR = 0x0C
OP_NOT = 0x0D
OP_SHL = 0x0E
OP_SHR = 0x0F
OP_STORE = 0x10
OP_LOAD = 0x11
OP_IN = 0x12
OP_OUT = 0x13
OP_JMP = 0x14
OP_JZ = 0x15


class Prog:
    def __init__(self):
        self.mem = bytearray(65536)
        self.pw = 0
        self.exp_io = []
        self.chk_mem = []
        self.io_in_data = 0x3C

    def emit(self, x):
        self.mem[self.pw & 0xFFFF] = x & 0xFF
        self.pw += 1

    def org(self, addr):
        self.pw = addr

    def op(self, o):
        self.emit(o)

    def push(self, v):
        self.emit(OP_PUSH_IMM)
        self.emit(v)

    def jmp(self, o, addr):
        self.emit(o)
        self.emit(addr >> 8)
        self.emit(addr)

    def halt(self):
        self.jmp(OP_JMP, self.pw & 0xFFFF)

    def expect_io(self, *vals):
        self.exp_io.extend(vals)

    def expect_mem(self, addr, val):
        self.chk_mem.append((addr, val))


def rd(sig):
    try:
        return int(sig.value)
    except (ValueError, TypeError):
        return None


class Env:
    def __init__(self, dut, prog):
        self.dut = dut
        self.mem = prog.mem
        self.io_in_data = prog.io_in_data
        self.errors = []
        self.mon_en = False
        self.pin_err_done = False
        self.mem_miso = 0
        self.io_miso = 0
        self.m_bit = 0
        self.m_byte = 0
        self.m_nbits = 0
        self.m_sh = 0
        self.m_we = 0
        self.m_addr_hi = 0
        self.m_addr = 0
        self.m_rd = 0
        self.io_log = []
        self.io_bit = 0
        self.io_nbits = 0
        self.io_sh = 0

    def fail(self, msg):
        self.dut._log.error("[ERROR] %s", msg)
        self.errors.append(msg)

    def drive(self):
        self.dut.uio_in.value = (self.io_miso << 6) | (self.mem_miso << 2)

    def bit(self, sig, name):
        v = rd(sig)
        if v is None:
            if self.mon_en:
                self.fail("X/Z on %s" % name)
            return 0
        return v


async def mem_cs_fall(env):
    while True:
        await FallingEdge(env.dut.mem_cs_n)
        env.m_bit = 0
        env.m_byte = 0
        env.m_nbits = 0
        env.m_sh = 0
        env.m_we = 0
        env.mem_miso = 0
        env.drive()


async def mem_sclk_rise(env):
    dut = env.dut
    while True:
        await RisingEdge(dut.mem_sclk)
        if rd(dut.mem_cs_n) != 0:
            continue
        env.m_sh = ((env.m_sh << 1) | env.bit(dut.mem_mosi, "mem_mosi")) & 0xFF
        env.m_nbits += 1
        if env.m_bit == 7:
            if env.m_byte == 0:
                env.m_we = env.m_sh & 1
                if (env.m_sh >> 1) != 0 and env.mon_en:
                    env.fail("invalid WE byte (neither 0x00 nor 0x01)")
            elif env.m_byte == 1:
                env.m_addr_hi = env.m_sh
            elif env.m_byte == 2:
                env.m_addr = (env.m_addr_hi << 8) | env.m_sh
                env.m_rd = env.mem[env.m_addr]
            else:
                if env.m_we:
                    env.mem[env.m_addr] = env.m_sh
                if VERBOSE:
                    if env.m_we:
                        dut._log.info("[MEM] WR [%04x] <= %02x", env.m_addr, env.m_sh)
                    else:
                        dut._log.info("[MEM] RD [%04x] => %02x", env.m_addr, env.m_rd)
            env.m_byte = (env.m_byte + 1) & 3
        env.m_bit = (env.m_bit + 1) & 7


async def mem_sclk_fall(env):
    dut = env.dut
    while True:
        await FallingEdge(dut.mem_sclk)
        if rd(dut.mem_cs_n) != 0:
            continue
        if env.m_byte == 3 and not env.m_we:
            env.mem_miso = (env.m_rd >> (7 - env.m_bit)) & 1
        else:
            env.mem_miso = 0
        env.drive()


async def mem_cs_rise(env):
    while True:
        await RisingEdge(env.dut.mem_cs_n)
        if env.mon_en and env.m_nbits != 32:
            env.fail("memory transaction: sclk pulse count is not 32 (saw %d)" % env.m_nbits)


async def io_cs_fall(env):
    while True:
        await FallingEdge(env.dut.io_cs_n)
        env.io_bit = 0
        env.io_nbits = 0
        env.io_sh = 0
        env.io_miso = (env.io_in_data >> 7) & 1
        env.drive()


async def io_sclk_rise(env):
    dut = env.dut
    while True:
        await RisingEdge(dut.io_sclk)
        if rd(dut.io_cs_n) != 0:
            continue
        env.io_sh = ((env.io_sh << 1) | env.bit(dut.io_mosi, "io_mosi")) & 0xFF
        env.io_nbits += 1
        env.io_bit = (env.io_bit + 1) & 7


async def io_sclk_fall(env):
    dut = env.dut
    while True:
        await FallingEdge(dut.io_sclk)
        if rd(dut.io_cs_n) != 0:
            continue
        env.io_miso = (env.io_in_data >> (7 - env.io_bit)) & 1
        env.drive()


async def io_cs_rise(env):
    while True:
        await RisingEdge(env.dut.io_cs_n)
        if not env.mon_en:
            continue
        if env.io_nbits != 8:
            env.fail("IO transaction: sclk pulse count is not 8 (saw %d)" % env.io_nbits)
        else:
            env.io_log.append(env.io_sh)
            if VERBOSE:
                env.dut._log.info("[IO ] received byte = %02x", env.io_sh)

async def pin_monitor(env):
    dut = env.dut
    while True:
        await RisingEdge(dut.clk)
        if not env.mon_en or env.pin_err_done:
            continue
        uo, uio, oe = rd(dut.uo_out), rd(dut.uio_out), rd(dut.uio_oe)
        if uo is None or uio is None or oe is None:
            env.fail("X/Z on uo_out / uio_out / uio_oe")
            env.pin_err_done = True
        elif oe != 0b10111011:
            env.fail("uio_oe is not 8'b1011_1011 (got %s)" % format(oe, "08b"))
            env.pin_err_done = True
        else:
            u = lambda n: (uio >> n) & 1
            expected = (
                ((rd(dut.rst_n) or 0) << 7)
                | ((rd(dut.ena) or 0) << 6)
                | ((1 - u(0)) << 5)
                | (u(1) << 4)
                | ((1 - u(4)) << 3)
                | (u(5) << 2)
                | (u(3) << 1)
                | u(7)
            )
            if uo != expected:
                env.fail("uo_out mapping does not match uio_out")
                env.pin_err_done = True


def make_clock(sig):
    try:
        return Clock(sig, CLK_PERIOD_NS, unit="ns")
    except TypeError:
        return Clock(sig, CLK_PERIOD_NS, units="ns")


async def start_env(dut, prog):
    env = Env(dut, prog)
    dut.ena.value = 1
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    dut.rst_n.value = 0
    cocotb.start_soon(make_clock(dut.clk).start())
    for coro in (
        mem_cs_fall, mem_sclk_rise, mem_sclk_fall, mem_cs_rise,
        io_cs_fall, io_sclk_rise, io_sclk_fall, io_cs_rise,
        pin_monitor,
    ):
        cocotb.start_soon(coro(env))
    return env


async def do_reset(env):
    dut = env.dut
    env.mon_en = False
    env.pin_err_done = False
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 8)
    if rd(dut.mem_cs_n) != 1:
        env.fail("mem_cs_n should be high during reset")
    if rd(dut.io_cs_n) != 1:
        env.fail("io_cs_n should be high during reset")
    env.io_log.clear()
    await FallingEdge(dut.clk)
    dut.rst_n.value = 1
    await ClockCycles(dut.clk, 2)
    env.mon_en = True


async def wait_io(env, n):
    c = 0
    while len(env.io_log) < n and c < TIMEOUT_CYC:
        await ClockCycles(env.dut.clk, 50)
        c += 50
    if len(env.io_log) < n:
        env.fail("TIMEOUT: expected IO bytes not received (got %d / %d)" % (len(env.io_log), n))


async def run(dut, prog):
    env = await start_env(dut, prog)
    await do_reset(env)
    n = len(prog.exp_io)
    await wait_io(env, n)
    await ClockCycles(dut.clk, 3000)

    if len(env.io_log) != n:
        env.fail("unexpected number of IO bytes: got %d, expected %d" % (len(env.io_log), n))
    for i in range(min(n, len(env.io_log))):
        if env.io_log[i] != prog.exp_io[i]:
            env.fail("wrong IO byte: io[%d] = %02x, expected %02x"
                     % (i, env.io_log[i], prog.exp_io[i]))
    for addr, val in prog.chk_mem:
        if env.mem[addr] != val:
            env.fail("wrong memory content: mem[%04x] = %02x, expected %02x"
                     % (addr, env.mem[addr], val))

    assert not env.errors, "\n".join(env.errors)


def bin_prog(op, a, b, res):
    p = Prog()
    p.push(0xC3)
    p.push(a)
    p.push(b)
    p.op(op)
    p.op(OP_OUT)
    p.op(OP_OUT)
    p.halt()
    p.expect_io(res, 0xC3)
    return p


def un_prog(op, a, res):
    p = Prog()
    p.push(0xC3)
    p.push(a)
    p.op(op)
    p.op(OP_OUT)
    p.op(OP_OUT)
    p.halt()
    p.expect_io(res, 0xC3)
    return p


@cocotb.test()
async def test_push_out(dut):
    p = Prog()
    p.push(0x42); p.op(OP_OUT); p.halt()
    p.expect_io(0x42)
    await run(dut, p)


@cocotb.test()
async def test_nop(dut):
    p = Prog()
    p.push(0x55); p.op(OP_NOP); p.op(OP_NOP); p.op(OP_OUT); p.halt()
    p.expect_io(0x55)
    await run(dut, p)


@cocotb.test()
async def test_illegal_opcode_acts_as_nop(dut):
    p = Prog()
    p.push(0x56); p.op(0x7F); p.op(OP_OUT); p.halt()
    p.expect_io(0x56)
    await run(dut, p)


@cocotb.test()
async def test_dup(dut):
    p = Prog()
    p.push(0x07); p.op(OP_DUP); p.op(OP_OUT); p.op(OP_OUT); p.halt()
    p.expect_io(0x07, 0x07)
    await run(dut, p)


@cocotb.test()
async def test_drop(dut):
    p = Prog()
    p.push(0x09); p.push(0x05); p.op(OP_DROP); p.op(OP_OUT); p.halt()
    p.expect_io(0x09)
    await run(dut, p)


@cocotb.test()
async def test_swap(dut):
    p = Prog()
    p.push(0xC3); p.push(0x01); p.push(0x02); p.op(OP_SWAP)
    p.op(OP_OUT); p.op(OP_OUT); p.op(OP_OUT); p.halt()
    p.expect_io(0x01, 0x02, 0xC3)
    await run(dut, p)


@cocotb.test()
async def test_add(dut):
    await run(dut, bin_prog(OP_ADD, 0x10, 0x22, 0x32))


@cocotb.test()
async def test_sub(dut):
    await run(dut, bin_prog(OP_SUB, 0x50, 0x08, 0x48))


@cocotb.test()
async def test_and(dut):
    await run(dut, bin_prog(OP_AND, 0xF0, 0x3C, 0x30))


@cocotb.test()
async def test_or(dut):
    await run(dut, bin_prog(OP_OR, 0xF0, 0x0F, 0xFF))


@cocotb.test()
async def test_xor(dut):
    await run(dut, bin_prog(OP_XOR, 0xFF, 0x0F, 0xF0))


@cocotb.test()
async def test_not(dut):
    await run(dut, un_prog(OP_NOT, 0x0F, 0xF0))


@cocotb.test()
async def test_shl_carry(dut):
    p = Prog()
    p.push(0x81); p.op(OP_SHL); p.op(OP_PUSH_CARRY)
    p.op(OP_OUT); p.op(OP_OUT); p.halt()
    p.expect_io(0x01, 0x02)
    await run(dut, p)


@cocotb.test()
async def test_shr_carry(dut):
    p = Prog()
    p.push(0x03); p.op(OP_SHR); p.op(OP_PUSH_CARRY)
    p.op(OP_OUT); p.op(OP_OUT); p.halt()
    p.expect_io(0x01, 0x01)
    await run(dut, p)


@cocotb.test()
async def test_add_carry_and_zero_flags(dut):
    p = Prog()
    p.push(0xFF); p.push(0x01); p.op(OP_ADD)
    p.op(OP_PUSH_ZERO); p.op(OP_PUSH_CARRY)
    p.op(OP_OUT); p.op(OP_OUT); p.op(OP_OUT); p.halt()
    p.expect_io(0x01, 0x01, 0x00)
    await run(dut, p)


@cocotb.test()
async def test_addc(dut):
    p = Prog()
    p.push(0xFF); p.push(0x01); p.op(OP_ADD)
    p.op(OP_DROP)
    p.push(0x05); p.push(0x03); p.op(OP_ADDC)
    p.op(OP_OUT); p.halt()
    p.expect_io(0x09)
    await run(dut, p)


@cocotb.test()
async def test_jmp(dut):
    p = Prog()
    p.push(0x11)
    p.jmp(OP_JMP, 0x0010)
    p.push(0xEE); p.op(OP_OUT)
    p.org(0x0010)
    p.op(OP_OUT); p.halt()
    p.expect_io(0x11)
    await run(dut, p)


@cocotb.test()
async def test_jz_taken(dut):
    p = Prog()
    p.push(0x05); p.push(0x05); p.op(OP_SUB)
    p.jmp(OP_JZ, 0x0020)
    p.push(0xEE); p.op(OP_OUT); p.halt()
    p.org(0x0020)
    p.push(0xA0); p.op(OP_OUT); p.halt()
    p.expect_io(0xA0)
    await run(dut, p)


@cocotb.test()
async def test_jz_not_taken(dut):
    p = Prog()
    p.push(0x05); p.push(0x04); p.op(OP_SUB)
    p.jmp(OP_JZ, 0x0020)
    p.push(0xB0); p.op(OP_OUT); p.halt()
    p.org(0x0020)
    p.push(0xEE); p.op(OP_OUT); p.halt()
    p.expect_io(0xB0)
    await run(dut, p)


@cocotb.test()
async def test_countdown_loop(dut):
    p = Prog()
    p.push(0x03)
    p.op(OP_DUP)
    p.op(OP_OUT)
    p.push(0x01)
    p.op(OP_SUB)
    p.jmp(OP_JZ, 0x000D)
    p.jmp(OP_JMP, 0x0002)
    p.push(0xFF)
    p.op(OP_OUT)
    p.halt()
    p.expect_io(0x03, 0x02, 0x01, 0xFF)
    await run(dut, p)


@cocotb.test()
async def test_store(dut):
    p = Prog()
    p.push(0x77)
    p.push(0x12); p.push(0x34); p.push(0x5A)
    p.op(OP_STORE)
    p.op(OP_OUT); p.halt()
    p.expect_io(0x77)
    p.expect_mem(0x1234, 0x5A)
    await run(dut, p)


@cocotb.test()
async def test_store_hi_lo_not_swapped(dut):
    p = Prog()
    p.push(0xC0); p.push(0x07); p.push(0xA5)
    p.op(OP_STORE)
    p.push(0x01); p.op(OP_OUT); p.halt()
    p.expect_io(0x01)
    p.expect_mem(0xC007, 0xA5)
    p.expect_mem(0x07C0, 0x00)
    await run(dut, p)


@cocotb.test()
async def test_load(dut):
    p = Prog()
    p.mem[0x0210] = 0x99
    p.mem[0x1002] = 0x77
    p.push(0xC3)
    p.push(0x02); p.push(0x10)
    p.op(OP_LOAD)
    p.op(OP_OUT); p.op(OP_OUT); p.halt()
    p.expect_io(0x99, 0xC3)
    await run(dut, p)


@cocotb.test()
async def test_store_then_load(dut):
    p = Prog()
    p.push(0x80); p.push(0x01); p.push(0xD4); p.op(OP_STORE)
    p.push(0x80); p.push(0x01); p.op(OP_LOAD)
    p.op(OP_OUT); p.halt()
    p.expect_io(0xD4)
    await run(dut, p)


@cocotb.test()
async def test_in(dut):
    p = Prog()
    p.io_in_data = 0x3C
    p.push(0xC3); p.op(OP_IN); p.op(OP_OUT); p.op(OP_OUT); p.halt()
    p.expect_io(0x00, 0x3C, 0xC3)
    await run(dut, p)


@cocotb.test()
async def test_full_stack_16_entries(dut):
    p = Prog()
    for k in range(1, 17):
        p.push(k)
    for _ in range(16):
        p.op(OP_OUT)
    p.halt()
    p.expect_io(*range(16, 0, -1))
    await run(dut, p)
