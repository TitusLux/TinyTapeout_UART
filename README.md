![](../../workflows/gds/badge.svg) ![](../../workflows/docs/badge.svg) ![](../../workflows/test/badge.svg) ![](../../workflows/fpga/badge.svg)

# UART Transmitter — Tiny Tapeout

An 8-N-1 UART transmitter implemented in Verilog for the Tiny Tapeout shuttle, running at **115200 baud** with a **10 MHz** input clock.

- [Project datasheet](docs/info.md)

## How it works

When a rising edge is detected on the **SEND** pin, the byte present on **DATA[7:0]** is latched and transmitted LSB-first as a standard UART frame:

```
IDLE  START  D0  D1  D2  D3  D4  D5  D6  D7  STOP  IDLE
 1      0    ...  8 data bits (LSB first)  ...   1     1
```

The **BUSY** output goes high at the start of transmission and returns low once the stop bit has been sent. New bytes should only be sent once BUSY is low.

## Pinout

| Pin | Direction | Name | Description |
|-----|-----------|------|-------------|
| `ui[7:0]` | Input | DATA[7:0] | Byte to transmit |
| `uo[0]` | Output | TX | UART transmit line |
| `uo[1]` | Output | BUSY | High while transmitting |
| `uio[0]` | Input | SEND | Rising edge triggers transmission |

## How to test

1. Apply a **10 MHz** clock to `clk`.
2. Hold `rst_n` low briefly to reset, then release high.
3. Place the byte to send on `ui_in[7:0]` (DATA).
4. Pulse `uio_in[0]` (SEND) high for at least one clock cycle.
5. `uo_out[1]` (BUSY) goes high and `uo_out[0]` (TX) begins transmitting at 115200 baud.
6. Wait for BUSY to return low before sending the next byte.

Connect TX to a USB-to-serial adapter (e.g. FTDI FT232 or CP2102) and open a terminal at **115200 8-N-1** to receive the transmitted bytes on a PC.

## What is Tiny Tapeout?

Tiny Tapeout is an educational project that makes it easier and cheaper than ever to get digital designs manufactured on a real chip. Learn more at [tinytapeout.com](https://tinytapeout.com).
