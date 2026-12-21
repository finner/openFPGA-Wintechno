// Six time-multiplexed voices. Keep the current and following 16-bit
// words per voice: four nibbles/word give ~216 us to fetch the next word.
module mcatadv_adpcm_cache (
  input  logic clk, rst,
  input  logic [5:0] voice,  // JT10 one-hot pipeline slot
  input  logic active,
  input  logic [19:0] addr,  // byte offset, not a CRAM word index
  output logic [7:0] data,
  output logic valid,
  output logic req,
  output logic [19:0] rom_addr,
  input  logic [15:0] rom_data,
  input  logic ack
);
  wire [2:0] ch = {voice[5] | voice[4], voice[3] | voice[2],
                   voice[5] | voice[3] | voice[1]};
  // Two banks indexed by word parity. Read both while JT10 holds each
  // channel for 12 clocks. Only the valid bits need to be invalidated.
  (* ramstyle = "M10K, no_rw_check" *) logic [33:0] even [0:7], odd [0:7];
  logic [33:0] even_q, odd_q;
  logic [7:0] even_valid, odd_valid;
  logic [2:0] read_ch, fill_ch;
  logic pending, writing;
  wire fill = pending && req == ack;
  wire [33:0] current_word = addr[1] ? odd_q : even_q;
  wire [33:0] next_word = addr[1] ? even_q : odd_q;
  wire [18:0] next_key = addr[19:1] + 19'd1;
  wire current_hit = (addr[1] ? odd_valid[ch] : even_valid[ch]) &&
                     current_word[33:16] == addr[19:2];
  wire next_hit = (addr[1] ? even_valid[ch] : odd_valid[ch]) &&
                  next_word[33:16] == next_key[18:1];
  wire ready = read_ch == ch;
  assign valid = ready && current_hit &&
                 !(writing && fill_ch == ch && rom_addr[1] == addr[1]);
  assign data = addr[0] ? current_word[15:8] : current_word[7:0];

  // Remember one miss per slot while sprites reserve the bus. Drain these
  // back-to-back during mask clear, independent of which voice JT10 visits.
  (* ramstyle = "M10K, no_rw_check" *) logic [18:0] queue [0:7];
  logic [5:0] queued;
  wire enqueue = active && ready && !writing && !queued[ch] && (!current_hit || !next_hit);
  wire [2:0] grant = queued[0] ? 3'd0 : queued[1] ? 3'd1 : queued[2] ? 3'd2 :
                     queued[3] ? 3'd3 : queued[4] ? 3'd4 : 3'd5;

  always_ff @(posedge clk) begin
    if (enqueue) queue[ch] <= current_hit ? next_key : addr[19:1];
    if (!pending && |queued) rom_addr <= {queue[grant], 1'b0};
    read_ch <= ch;
    even_q <= even[ch];
    odd_q <= odd[ch];
    if (fill) begin
      if (rom_addr[1]) odd[fill_ch] <= {rom_addr[19:2], rom_data};
      else            even[fill_ch] <= {rom_addr[19:2], rom_data};
    end
  end

  always_ff @(posedge clk) begin
    if (rst) begin
      even_valid <= 0;
      odd_valid <= 0;
      pending <= 0;
      queued <= 0;
      req <= 0;
      writing <= 0;
    end else begin
      // Mask the single read-during-write cycle, not unrelated voices.
      writing <= fill;
      if (enqueue) queued[ch] <= 1;
      if (fill) begin
        if (rom_addr[1]) odd_valid[fill_ch] <= 1;
        else            even_valid[fill_ch] <= 1;
        pending <= 0;
        queued[fill_ch] <= 0;
      end else if (!pending && |queued) begin
        fill_ch <= grant;
        req <= ~req;
        pending <= 1;
      end
    end
  end
endmodule
