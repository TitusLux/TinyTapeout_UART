<!---

This file is used to generate your project datasheet. Please fill in the information below and delete any unused
sections.

You can also include images in this folder and reference them in the markdown. Each image must be less than
512 kb in size, and the combined size of all images must be less than 1 MB.
-->

## How it works

An 8-N-1 UART transceiver running at 115200 baud with a 10 MHz input clock. It contains independent TX and RX state machines that can operate simultaneously.

**Transmit path:** When a rising edge is detected on the SEND pin, the byte on DATA[7:0] is latched and sent LSB-first as a UART frame: one start bit (low), eight data bits, one stop bit (high). TX_BUSY stays high for the entire frame and returns low once the stop bit has been sent.

**Receive path:** The RX state machine monitors the RX pin for a falling edge (start bit). It waits 1.5 baud periods to sample in the middle of the first data bit, then samples one bit per baud period for all eight data bits. After the stop bit the received byte is latched into RX_DATA[7:0] and RX_VALID pulses high for exactly one clock cycle. RX_BUSY is high for the duration of the incoming frame.

**Received byte pin split:** The 8-bit received byte is spread across two output buses to work within the tile's pin budget:
- RX_DATA[1:0] → uo_out[3:2]
- RX_DATA[7:2] → uio_out[7:2] (these uio pins are configured as outputs)

## How to test

**Transmit:**
1. Apply a 10 MHz clock and hold `rst_n` low briefly, then release high.
2. Place the byte to send on `ui_in[7:0]` (DATA[7:0]).
3. Pulse `uio_in[0]` (SEND) high for one clock cycle.
4. `uo_out[1]` (TX_BUSY) goes high and `uo_out[0]` (TX) begins the frame at 115200 baud.
5. Wait for TX_BUSY to return low before sending the next byte.

**Receive:**
1. Drive a standard 8-N-1 UART frame onto `uio_in[1]` (RX) at 115200 baud.
2. `uo_out[5]` (RX_BUSY) goes high while the frame is being received.
3. When `uo_out[4]` (RX_VALID) pulses high for one clock, the received byte is valid on:
   - `uo_out[3:2]` = RX_DATA[1:0]
   - `uio_out[7:2]` = RX_DATA[7:2]
4. Reconstruct the full byte: `byte = (uio_out & 0xFC) | ((uo_out >> 2) & 0x03)`

You can verify both paths with a USB-to-serial adapter (e.g. FTDI FT232 or CP2102) and a logic analyser.

## External hardware

The easiest demo setup is the **TinyTapeout demo board's RP2040** microcontroller, which is wired directly to the design's I/O pins. A MicroPython or C SDK sketch on the RP2040 can drive the `ui` bus and SEND pin to transmit, and monitor the RX pin and RX_VALID strobe to receive — no extra hardware needed.

Alternatively, a USB-to-serial adapter (e.g. FTDI FT232 or CP2102) connected to the TX and RX pins works equally well.
