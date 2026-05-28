# SPDX-FileCopyrightText: © 2024 Tiny Tapeout
# SPDX-License-Identifier: Apache-2.0

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

CLK_HZ      = 10_000_000
BAUD        = 115_200
BIT_NS      = int(1e9 / BAUD)   # one baud period in nanoseconds (~8680 ns)
HALF_BIT_NS = BIT_NS // 2


async def reset(dut):
    """Assert reset for 200 ns then release. uio_in[0]=SEND stays low."""
    dut.rst_n.value  = 0
    dut.ui_in.value  = 0
    dut.uio_in.value = 0
    await Timer(200, unit="ns")
    dut.rst_n.value  = 1
    await RisingEdge(dut.clk)


async def drive_uart_byte(dut, byte_val):
    """
    Simulate an external UART transmitter by bit-banging a frame onto
    uio_in[1] (the RX pin).  Format: start=0, 8 data bits LSB-first, stop=1.
    Preserves the current state of uio_in[0] (SEND) throughout.
    """
    bits = [0] + [(byte_val >> i) & 1 for i in range(8)] + [1]
    for bit in bits:
        cur = int(dut.uio_in.value)
        dut.uio_in.value = (cur & 0xFD) | (bit << 1)  # set/clear bit 1 only
        await Timer(BIT_NS, unit="ns")
    # Leave RX line high (idle)
    dut.uio_in.value = int(dut.uio_in.value) | 0x02


# ---------------------------------------------------------------------------
# TX test
# ---------------------------------------------------------------------------

@cocotb.test()
async def test_uart_tx_0x55(dut):
    """Transmit 0x55 and verify each bit of the 8-N-1 frame on uo_out[0]."""
    cocotb.start_soon(Clock(dut.clk, 100, unit="ns").start())

    await reset(dut)

    # Present byte and pulse SEND for one clock
    dut.ui_in.value  = 0x55   # 0b01010101
    dut.uio_in.value = 0x01   # SEND=1
    await RisingEdge(dut.clk)
    dut.uio_in.value = 0x00   # SEND=0

    # TX_BUSY (uo_out[1]) must go high
    await Timer(200, unit="ns")
    assert int(dut.uo_out.value) & 0x02, "TX_BUSY did not go high"

    # Align to the middle of the start bit and sample all 10 frame bits
    await Timer(100, unit="ns")
    await Timer(HALF_BIT_NS, unit="ns")

    bits = []
    for _ in range(10):
        bits.append(int(dut.uo_out.value) & 0x01)  # uo_out[0] = TX
        await Timer(BIT_NS, unit="ns")

    # Expected 8-N-1 frame for 0x55 (LSB first):
    # start=0, D0..D7=1,0,1,0,1,0,1,0, stop=1
    expected = [0, 1, 0, 1, 0, 1, 0, 1, 0, 1]
    assert bits == expected, f"TX bits wrong: got={bits}, expected={expected}"

    # TX_BUSY must return low after the stop bit
    await Timer(BIT_NS, unit="ns")
    assert not (int(dut.uo_out.value) & 0x02), "TX_BUSY did not go low"


# ---------------------------------------------------------------------------
# RX test
# ---------------------------------------------------------------------------

@cocotb.test()
async def test_uart_rx_0xa5(dut):
    """
    Drive 0xA5 onto the RX pin (uio_in[1]) and verify the received byte
    and control signals.

    Pin mapping for received data:
      uo_out[4]   = RX_VALID  (one-cycle strobe)
      uo_out[5]   = RX_BUSY
      uo_out[3:2] = RX_DATA[1:0]
      uio_out[7:2]= RX_DATA[7:2]

    Full byte reconstruction:
      rx_data = (uio_out & 0xFC) | ((uo_out >> 2) & 0x03)
    """
    cocotb.start_soon(Clock(dut.clk, 100, unit="ns").start())

    # Manual reset with RX line held high (idle) from the start so the
    # RX state machine does not misinterpret the low uio_in during reset.
    dut.rst_n.value  = 0
    dut.ui_in.value  = 0
    dut.uio_in.value = 0x02   # uio_in[1]=1 (RX idle), uio_in[0]=0 (SEND low)
    await Timer(200, unit="ns")
    dut.rst_n.value  = 1
    await RisingEdge(dut.clk)

    TEST_BYTE = 0xA5

    # Start driving the UART frame in the background while we poll below
    cocotb.start_soon(drive_uart_byte(dut, TEST_BYTE))

    # Poll clock-by-clock for RX_VALID (uo_out[4] = bit mask 0x10).
    # A full frame takes ~900 clock cycles; 2000 gives comfortable headroom.
    valid_seen = False
    for _ in range(2000):
        await RisingEdge(dut.clk)
        if int(dut.uo_out.value) & 0x10:
            valid_seen = True
            break

    assert valid_seen, "RX_VALID (uo_out[4]) never asserted within 2000 clocks"

    # Reconstruct received byte from split output pins
    uo_val  = int(dut.uo_out.value)
    uio_val = int(dut.uio_out.value)
    # uio_out[7:2] holds RX_DATA[7:2]; uo_out[3:2] holds RX_DATA[1:0]
    rx_data = (uio_val & 0xFC) | ((uo_val >> 2) & 0x03)

    assert rx_data == TEST_BYTE, \
        f"RX data mismatch: got {hex(rx_data)}, expected {hex(TEST_BYTE)}"

    # RX_BUSY (uo_out[5] = bit mask 0x20) must be low after reception
    assert not (uo_val & 0x20), "RX_BUSY did not go low after reception"
