![](../../workflows/gds/badge.svg) ![](../../workflows/docs/badge.svg) ![](../../workflows/test/badge.svg) ![](../../workflows/fpga/badge.svg)

# UART Transmitter — Tiny Tapeout

An 8-N-1 UART transceiver (TX + RX) implemented in Verilog for the Tiny Tapeout shuttle, running at **115200 baud** with a **10 MHz** input clock.

- [Project datasheet](docs/info.md)

## How it works

Independent TX and RX state machines run at 115200 baud and can operate simultaneously.

**TX:** A rising edge on SEND latches DATA[7:0] and sends the byte LSB-first — start bit (low), 8 data bits, stop bit (high). TX_BUSY is high for the whole frame.

**RX:** A falling edge on RX triggers reception. The machine waits 1.5 baud periods to sample in the middle of the first data bit, then samples one bit per baud period. RX_VALID pulses for one clock when the byte is ready in RX_DATA[7:0].

```
IDLE  START  D0  D1  D2  D3  D4  D5  D6  D7  STOP  IDLE
 1      0    ...  8 data bits (LSB first)  ...   1     1
```

## Pinout

| Pin | Direction | Name | Description |
|-----|-----------|------|-------------|
| `ui[7:0]` | Input | DATA[7:0] | Byte to transmit |
| `uo[0]` | Output | TX | UART transmit line |
| `uo[1]` | Output | TX_BUSY | High while transmitting |
| `uo[2]` | Output | RX_DATA[0] | Received byte bit 0 (LSB) |
| `uo[3]` | Output | RX_DATA[1] | Received byte bit 1 |
| `uo[4]` | Output | RX_VALID | One-cycle strobe when byte received |
| `uo[5]` | Output | RX_BUSY | High while receiving a frame |
| `uio[0]` | Input | SEND | Rising edge triggers TX |
| `uio[1]` | Input | RX | UART receive line (idle = high) |
| `uio[7:2]` | Output | RX_DATA[7:2] | Received byte bits 7–2 |

**Reconstructing the received byte:** `byte = (uio_out & 0xFC) | ((uo_out >> 2) & 0x03)`

## How to test

**Transmit:**
1. Apply a **10 MHz** clock and hold `rst_n` low briefly, then release high.
2. Place the byte to send on `ui_in[7:0]` (DATA).
3. Pulse `uio_in[0]` (SEND) high for one clock cycle.
4. `uo_out[1]` (TX_BUSY) goes high and `uo_out[0]` (TX) begins the frame at 115200 baud.
5. Wait for TX_BUSY to return low before sending the next byte.

**Receive:**
1. Drive a standard 8-N-1 UART frame onto `uio_in[1]` (RX) at 115200 baud.
2. Wait for `uo_out[4]` (RX_VALID) to pulse high for one clock.
3. Read the received byte from `uo_out[3:2]` (bits 1:0) and `uio_out[7:2]` (bits 7:2).

## Hardware

The easiest way to demo the design on the **TinyTapeout demo board** is to use its on-board **RP2040** microcontroller, which is wired directly to the design's I/O pins. A MicroPython or C SDK sketch on the RP2040 can:
- Set DATA[7:0] via the `ui` bus and pulse SEND to transmit bytes.
- Read the RX line using the RP2040's UART peripheral or by bit-banging, and monitor RX_VALID to latch received bytes.

Alternatively, a USB-to-serial adapter (e.g. FTDI FT232 or CP2102) connected to the TX and RX pins works equally well.

## What is Tiny Tapeout?

Tiny Tapeout is an educational project that makes it easier and cheaper than ever to get digital designs manufactured on a real chip. Learn more at [tinytapeout.com](https://tinytapeout.com).
