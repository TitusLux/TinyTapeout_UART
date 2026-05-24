/*
 * Copyright (c) 2024 Titus Lux
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

module tt_um_TitusLux_UART (
    input  wire [7:0] ui_in,    // Dedicated inputs
    output wire [7:0] uo_out,   // Dedicated outputs
    input  wire [7:0] uio_in,   // IOs: Input path
    output wire [7:0] uio_out,  // IOs: Output path
    output wire [7:0] uio_oe,   // IOs: Enable path (active high: 0=input, 1=output)
    input  wire       ena,      // always 1 when the design is powered, so you can ignore it
    input  wire       clk,      // clock
    input  wire       rst_n     // reset_n - low to reset
);

  // All output pins must be assigned. If not used, assign to 0.
  wire        send = uio_in[0];
  wire [7:0]  data = ui_in[7:0];

  reg tx_reg;
  reg busy_reg;

  parameter integer CLK_HZ = 10_000_000;
  parameter integer BAUD = 115_200;

  assign uo_out[0]  = tx_reg;  // Example: ou_out is the sum of ui_in and uio_in
  assign uo_out[1] = busy_reg;
  assign uo_out[7:2]  = 6'b0;

  assign uio_out = 8'b0;
  assign uio_oe  = 8'b0;

  localparam integer BAUD_DIV = (CLK_HZ / BAUD);
  localparam integer BDW = (BAUD_DIV <= 1) ? 1 : $clog2(BAUD_DIV);

  reg [BDW-1:0] baud_cnt;
  wire baud_tick = (baud_cnt == BAUD_DIV-1);

  always@(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      baud_cnt <= {BDW{1'b0}};
    end else begin
      if (busy_reg) begin
        if (baud_tick)  baud_cnt <= {BDW{1'b0}};
        else            baud_cnt <= baud_cnt + 1'b1;
      end else begin
        baud_cnt <= {BDW{1'b0}};
      end
    end
  end

  // send detect (delay)
  reg send_d;
  wire send_pulse = send & ~send_d;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) send_d <= 1'b0;
    else        send_d <= send;
  end

  localparam [1:0] ST_IDLE = 2'b00;
  localparam [1:0] ST_START = 2'b01;
  localparam [1:0] ST_DATA = 2'b10;
  localparam [1:0] ST_STOP = 2'b11;

  reg [1:0] state;
  reg [7:0] shreg;
  reg [2:0] bit_idx;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state    <= ST_IDLE;
      tx_reg   <= 1'b1;
      busy_reg <= 1'b0;
      shreg    <= 8'b0;
      bit_idx  <= 3'b0;
    end else begin

      case(state)
      ST_IDLE: begin
      tx_reg   <= 1'b1;
      busy_reg <= 1'b0;
      bit_idx  <= 3'b0;
      shreg    <= shreg;

      if (send_pulse) begin
        shreg <= data;
        busy_reg <= 1'b1;
        state    <= ST_START;
      end
    end

    ST_START: begin
      tx_reg   <= 1'b0;
      busy_reg <= 1'b1;

      if (baud_tick) begin
        state    <= ST_DATA;
        bit_idx  <= 3'b0;
      end
    end

    ST_DATA: begin
      tx_reg <= shreg[0];
      busy_reg <= 1'b1;

      if (baud_tick) begin
        shreg <= {1'b0, shreg[7:1]};
        if (bit_idx == 3'd7) begin
          state <= ST_STOP;
        end else begin
        bit_idx <= bit_idx + 1;
        end
      end
    end
    
    ST_STOP: begin
      tx_reg <= 1'b1;
      busy_reg <= 1'b1;
      if (baud_tick) begin
        state <= ST_IDLE;
        busy_reg <= 1'b0;
      end
    end

    default: begin
      state <= ST_IDLE;
    end
  endcase
end
end


  // List all unused inputs to prevent warnings
  wire _unused = &{ena, uio_in[7:1], 1'b0};

endmodule
