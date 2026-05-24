# SPDX-FileCopyrightText: © 2024 Tiny Tapeout
# SPDX-License-Identifier: Apache-2.0


import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer


CLK_HZ = 10_000_000      # must match CLK_HZ in your Verilog
BAUD   = 115_200         # must match BAUD in your Verilog
BIT_NS = int(1e9 / BAUD) # bit time in ns (approx)
HALF_BIT_NS = BIT_NS // 2


async def reset(dut):
    dut.rst_n.value = 0
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    await Timer(200, units="ns")
    dut.rst_n.value = 1
    await RisingEdge(dut.clk)


async def sample_tx_bit(dut):
    # sample in the middle of the current bit
    await Timer(HALF_BIT_NS, units="ns")
    return int(dut.uo_out.value[0])


@cocotb.test()
async def test_uart_tx_0x55(dut):
    # Start clock: 10 MHz => 100 ns period
    cocotb.start_soon(Clock(dut.clk, 100, units="ns").start())

    await reset(dut)

    # Prepare byte and send pulse
    dut.ui_in.value = 0x55          # 0b01010101
    dut.uio_in.value = 0x01         # send=1 on uio_in[0]
    await RisingEdge(dut.clk)
    dut.uio_in.value = 0x00         # send back to 0

    # Busy should go high soon
    await Timer(200, units="ns")
    assert int(dut.uo_out.value[1]) == 1, "busy didn't go high"

    # Wait until we enter start bit and sample it
    # Give a little time for state to transition
    await Timer(100, units="ns")

    # Sample bits: start + 8 data + stop
    bits = []

    # Align roughly to middle of start bit:
    # Wait half a bit time from the time we started
    await Timer(HALF_BIT_NS, units="ns")

    for _ in range(10):
        bits.append(int(dut.uo_out.value[0]))
        await Timer(BIT_NS, units="ns")

    # Expected frame for 0x55 (LSB-first):
    # start=0, data bits = 1,0,1,0,1,0,1,0, stop=1
    expected = [0, 1,0,1,0,1,0,1,0, 1]

    assert bits == expected, f"UART bits wrong. got={bits}, expected={expected}"

    # Busy should eventually go low after stop bit
    await Timer(BIT_NS, units="ns")
    assert int(dut.uo_out.value[1]) == 0, "busy didn't go low"