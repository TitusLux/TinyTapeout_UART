<!---

This file is used to generate your project datasheet. Please fill in the information below and delete any unused
sections.

You can also include images in this folder and reference them in the markdown. Each image must be less than
512 kb in size, and the combined size of all images must be less than 1 MB.
-->

## How it works

A standard 8-N-1 UART transmitter running at 115200 baud with a 10 MHz input clock. When a rising edge is detected on the SEND pin, the byte present on DATA[7:0] is latched and transmitted LSB-first as a UART frame: one start bit (low), eight data bits, then one stop bit (high). The BUSY output stays high for the entire duration of the transmission and returns low once the stop bit has been sent.

## How to test

1. Apply a 10 MHz clock to `clk` and hold `rst_n` low briefly to reset, then release it high.
2. Place the byte to transmit on `ui_in[7:0]` (DATA).
3. Pulse `uio_in[0]` (SEND) high for one clock cycle.
4. The `uo_out[1]` (BUSY) pin will go high and `uo_out[0]` (TX) will start transmitting the UART frame at 115200 baud.
5. Wait until BUSY returns low before sending the next byte.

You can capture the TX output with a logic analyser or a USB-serial adapter and verify the received bytes in a terminal at 115200 8-N-1.

## External hardware

A USB-to-serial adapter (e.g. FTDI FT232 or CP2102) connected to the TX pin is sufficient to receive data on a PC. No other external hardware is required.
