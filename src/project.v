/*
 * Copyright (c) 2024 Titus Lux
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

module tt_um_TitusLux_UART (
    input  wire [7:0] ui_in,
    output wire [7:0] uo_out,
    input  wire [7:0] uio_in,
    output wire [7:0] uio_out,
    output wire [7:0] uio_oe,
    input  wire       ena,
    input  wire       clk,
    input  wire       rst_n
);

  wire        send = uio_in[0];  // rising edge triggers TX
  wire [7:0]  data = ui_in[7:0]; // byte to transmit
  wire        rx   = uio_in[1];  // UART RX input line (idle = high)

  parameter  integer CLK_HZ   = 10_000_000;
  parameter  integer BAUD     = 115_200;
  localparam integer BAUD_DIV = CLK_HZ / BAUD;        // clocks per baud period (86)
  localparam integer HALF_DIV = BAUD_DIV / 2;         // half baud period (43)
  // BDW must hold the largest counter value used: BAUD_DIV+HALF_DIV-1 = 128 → 8 bits
  localparam integer BDW      = $clog2(BAUD_DIV + HALF_DIV + 1);

  // ---------------------------------------------------------------
  // TX baud counter
  // Counts 0..BAUD_DIV-1 while transmitting, reset to 0 when idle.
  // tx_tick pulses high on the last clock of each baud period.
  // ---------------------------------------------------------------
  reg tx_reg;        // the TX output bit
  reg tx_busy_reg;   // high for the duration of a transmission

  reg [BDW-1:0] tx_cnt;
  wire tx_tick = (tx_cnt == BAUD_DIV - 1);

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) tx_cnt <= {BDW{1'b0}};
    else begin
      if (tx_busy_reg) begin
        if (tx_tick) tx_cnt <= {BDW{1'b0}};  // wrap at end of baud period
        else         tx_cnt <= tx_cnt + 1'b1;
      end else       tx_cnt <= {BDW{1'b0}};  // keep reset while idle
    end
  end

  // Rising-edge detector on SEND — triggers one frame per pulse
  reg send_d;
  wire send_pulse = send & ~send_d;
  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) send_d <= 1'b0;
    else        send_d <= send;
  end

  // TX state machine states
  localparam [1:0] TX_IDLE  = 2'b00;
  localparam [1:0] TX_START = 2'b01;
  localparam [1:0] TX_DATA  = 2'b10;
  localparam [1:0] TX_STOP  = 2'b11;

  reg [1:0] tx_state;
  reg [7:0] tx_shreg;    // shift register holding bits yet to send
  reg [2:0] tx_bit_idx;  // counts 0..7 through the 8 data bits

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      tx_state    <= TX_IDLE;
      tx_reg      <= 1'b1;   // TX line idles high
      tx_busy_reg <= 1'b0;
      tx_shreg    <= 8'b0;
      tx_bit_idx  <= 3'b0;
    end else begin
      case (tx_state)
        TX_IDLE: begin
          tx_reg      <= 1'b1;
          tx_busy_reg <= 1'b0;
          tx_bit_idx  <= 3'b0;
          if (send_pulse) begin
            tx_shreg    <= data;   // latch the byte on the rising edge of SEND
            tx_busy_reg <= 1'b1;
            tx_state    <= TX_START;
          end
        end
        TX_START: begin
          tx_reg <= 1'b0;          // drive start bit (low) for one baud period
          if (tx_tick) begin
            tx_state   <= TX_DATA;
            tx_bit_idx <= 3'b0;
          end
        end
        TX_DATA: begin
          tx_reg <= tx_shreg[0];   // LSB first
          if (tx_tick) begin
            tx_shreg <= {1'b0, tx_shreg[7:1]};  // shift right to expose next bit
            if (tx_bit_idx == 3'd7) tx_state <= TX_STOP;
            else                    tx_bit_idx <= tx_bit_idx + 1'b1;
          end
        end
        TX_STOP: begin
          tx_reg <= 1'b1;          // stop bit (high) for one baud period
          if (tx_tick) begin
            tx_state    <= TX_IDLE;
            tx_busy_reg <= 1'b0;
          end
        end
        default: tx_state <= TX_IDLE;
      endcase
    end
  end

  // ---------------------------------------------------------------
  // RX state machine
  //
  // When a falling edge is detected on the RX line (start bit), the
  // machine waits 1.5 baud periods (RX_START_CNT clocks) to land in
  // the middle of the first data bit, then samples one bit per baud
  // period for bits D0..D7, then waits through the stop bit.
  //
  // Bits are shifted in MSB-first into rx_shreg using right-shifts:
  //   rx_shreg = {incoming_bit, rx_shreg[7:1]}
  // After 8 shifts, rx_shreg[0]=D0 (LSB) and rx_shreg[7]=D7 (MSB),
  // giving the correct received byte.
  //
  // rx_valid_reg pulses for exactly one clock when a byte is ready.
  // rx_data_reg holds the received byte until the next frame arrives.
  // ---------------------------------------------------------------
  localparam [1:0] RX_IDLE  = 2'b00;
  localparam [1:0] RX_START = 2'b01;  // waiting 1.5 baud periods to centre on D0
  localparam [1:0] RX_DATA  = 2'b10;  // sampling 8 data bits
  localparam [1:0] RX_STOP  = 2'b11;  // waiting through stop bit

  // After falling-edge detection, count this many clocks before sampling D0
  //   BAUD_DIV + HALF_DIV - 1 = 86 + 43 - 1 = 128  (≈ 1.5 baud periods)
  localparam integer RX_START_CNT = BAUD_DIV + HALF_DIV - 1;
  // Each subsequent bit is sampled after this many clocks
  localparam integer RX_BIT_CNT   = BAUD_DIV - 1;              // 85

  reg [1:0]      rx_state;
  reg [BDW-1:0]  rx_cnt;       // baud counter for RX
  reg [7:0]      rx_shreg;     // shift register for incoming bits
  reg [2:0]      rx_bit_idx;   // tracks which of D1..D7 we are sampling
  reg [7:0]      rx_data_reg;  // latched received byte (stable between frames)
  reg            rx_valid_reg; // one-cycle strobe when a byte has been received
  reg            rx_busy_reg;  // high while receiving a frame

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rx_state     <= RX_IDLE;
      rx_cnt       <= {BDW{1'b0}};
      rx_shreg     <= 8'b0;
      rx_bit_idx   <= 3'b0;
      rx_data_reg  <= 8'b0;
      rx_valid_reg <= 1'b0;
      rx_busy_reg  <= 1'b0;
    end else begin
      rx_valid_reg <= 1'b0;  // default: strobe is low; set to 1 only in RX_STOP

      case (rx_state)
        RX_IDLE: begin
          rx_busy_reg <= 1'b0;
          rx_cnt      <= {BDW{1'b0}};
          rx_bit_idx  <= 3'b0;
          if (!rx) begin           // falling edge = start bit
            rx_state    <= RX_START;
            rx_busy_reg <= 1'b1;
          end
        end

        RX_START: begin
          // Count up to RX_START_CNT (128 clocks = 1.5 baud periods).
          // On the match clock we sample D0 and immediately enter RX_DATA
          // with rx_bit_idx=1 so the DATA state covers D1..D7.
          if (rx_cnt == RX_START_CNT) begin
            rx_cnt     <= {BDW{1'b0}};
            rx_shreg   <= {rx, rx_shreg[7:1]};  // sample D0 into MSB, shift right
            rx_bit_idx <= 3'd1;
            rx_state   <= RX_DATA;
          end else begin
            rx_cnt <= rx_cnt + 1'b1;
          end
        end

        RX_DATA: begin
          // Wait one baud period, then sample the next data bit.
          if (rx_cnt == RX_BIT_CNT) begin
            rx_cnt   <= {BDW{1'b0}};
            rx_shreg <= {rx, rx_shreg[7:1]};   // shift in next bit
            if (rx_bit_idx == 3'd7) rx_state <= RX_STOP;
            else                    rx_bit_idx <= rx_bit_idx + 1'b1;
          end else begin
            rx_cnt <= rx_cnt + 1'b1;
          end
        end

        RX_STOP: begin
          // Wait one baud period through the stop bit, then latch and signal.
          if (rx_cnt == RX_BIT_CNT) begin
            rx_data_reg  <= rx_shreg;   // latch completed byte
            rx_valid_reg <= 1'b1;       // one-cycle ready strobe
            rx_busy_reg  <= 1'b0;
            rx_cnt       <= {BDW{1'b0}};
            rx_state     <= RX_IDLE;
          end else begin
            rx_cnt <= rx_cnt + 1'b1;
          end
        end

        default: rx_state <= RX_IDLE;
      endcase
    end
  end

  // ---------------------------------------------------------------
  // Output pin assignments
  //
  // uo_out[0]   = TX           — UART transmit line
  // uo_out[1]   = TX_BUSY      — high while transmitting
  // uo_out[2]   = RX_DATA[0]   — received byte bit 0 (LSB)
  // uo_out[3]   = RX_DATA[1]   — received byte bit 1
  // uo_out[4]   = RX_VALID     — one-cycle strobe: new byte in RX_DATA
  // uo_out[5]   = RX_BUSY      — high while receiving a frame
  // uo_out[7:6] = 0
  //
  // uio[0]      = SEND (input, uio_oe=0)
  // uio[1]      = RX   (input, uio_oe=0)
  // uio[7:2]    = RX_DATA[7:2] (outputs, uio_oe=1)
  // ---------------------------------------------------------------
  assign uo_out  = {2'b0, rx_busy_reg, rx_valid_reg, rx_data_reg[1:0], tx_busy_reg, tx_reg};
  assign uio_out = {rx_data_reg[7:2], 2'b0};
  assign uio_oe  = 8'b11111100;  // uio[7:2] are outputs; uio[1:0] are inputs

  wire _unused = &{ena, uio_in[7:2], 1'b0};

endmodule
