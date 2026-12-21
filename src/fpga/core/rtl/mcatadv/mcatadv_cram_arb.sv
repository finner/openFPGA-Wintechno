// CRAM1 has one outstanding read. Sprite requests are pulses; audio holds
// its address until its request toggle has made the round trip.
module mcatadv_cram_arb (
  input  logic clk_sys, clk_ym, rst,
  input  logic spr_busy, spr_req,
  input  logic [22:0] spr_addr,
  output logic spr_ack,
  input  logic aud_req,
  input  logic [22:0] aud_addr,
  output logic [15:0] aud_data,
  output logic aud_ack,
  output logic rd_req,
  output logic [22:0] rd_addr,
  input  logic [15:0] rd_data,
  input  logic rd_ack
);
  logic req_meta, req_sys, ack_sys, ack_meta;
  logic [15:0] data_hold;
  logic busy, audio_owner, spr_pending;
  logic [22:0] pending_addr;

  assign spr_ack = rd_ack && busy && !audio_owner;

  always_ff @(posedge clk_sys) begin
    rd_req <= 0;
    if (rst) begin
      req_meta <= 0;
      req_sys <= 0;
      ack_sys <= 0;
      busy <= 0;
      audio_owner <= 0;
      spr_pending <= 0;
    end else begin
      req_meta <= aud_req;
      req_sys <= req_meta;
      if (spr_req) begin
        spr_pending <= 1;
        pending_addr <= spr_addr;
      end
      if (busy) begin
        if (rd_ack) begin
          busy <= 0;
          if (audio_owner) begin
            data_hold <= rd_data;
            ack_sys <= req_sys;
          end
        end
      end else if (spr_req || spr_pending) begin
        rd_req <= 1;
        rd_addr <= spr_req ? spr_addr : pending_addr;
        spr_pending <= 0;
        busy <= 1;
        audio_owner <= 0;
      end else if (!spr_busy && req_sys != ack_sys) begin
        rd_req <= 1;
        rd_addr <= aud_addr;
        busy <= 1;
        audio_owner <= 1;
      end
    end
  end

  // data_hold remains stable until the next transaction. The cache uses
  // aud_data only after both synchronizer stages have seen the new toggle.
  always_ff @(posedge clk_ym) begin
    if (rst) begin
      ack_meta <= 0;
      aud_ack <= 0;
    end else begin
      ack_meta <= ack_sys;
      aud_ack <= ack_meta;
      aud_data <= data_hold;
    end
  end
endmodule
