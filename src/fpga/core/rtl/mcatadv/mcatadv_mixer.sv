// Wintechno's mono YM2610 mix. Use the JT10 operator schedule, folding
// L/R before summation. ADPCM-A is already folded at the voice gains.
module mcatadv_mixer (
  input  logic clk, rst, clk_en, zero,
  input  logic s1_enters, s2_enters, s4_enters,
  input  logic [2:0] alg, cur_ch,
  input  logic [1:0] cur_op, rl,
  input  logic signed [13:0] op_result,
  input  logic signed [15:0] adpcm,
  input  logic [9:0] psg,
  output logic signed [15:0] mono
);
  // JT49 is unipolar. Track its DC level at 55.56 kHz, fc ~17 Hz.
  logic [18:0] dc;
  wire signed [10:0] ac = $signed({1'b0, psg}) - $signed({1'b0, dc[18:9]});
  wire signed [18:0] pcm_wide = {{3{adpcm[15]}}, adpcm};
  wire signed [18:0] fm_wide = {{5{op_result[13]}}, op_result};
  logic signed [18:0] term, sum;
  logic carrier;
  always_comb begin
    case (alg)
      4:    carrier = s2_enters || s4_enters;
      5, 6: carrier = !s1_enters;
      7:    carrier = 1;
      default: carrier = s4_enters;
    endcase
    // Half the original JT10 gain for headroom; keep its FM:ADPCM
    // ratio. Use the otherwise idle ADPCM-B slot for the PSG.
    if (cur_op == 0 && cur_ch == 0)
      term = (pcm_wide <<< 1) + pcm_wide;
    else if (cur_op == 0 && cur_ch == 4)
      term = {{5{ac[10]}}, ac, 3'b0};
    else if (carrier && |rl)
      term = (&rl) ? (fm_wide >>> 2) : (fm_wide >>> 3);
    else
      term = 0;
  end

  // Sum at full precision; saturate only the completed sample.
  always_ff @(posedge clk) begin
    if (rst) begin
      dc <= 0;
      sum <= 0;
      mono <= 0;
    end else if (clk_en) begin
      if (zero) begin
        dc <= dc + {{8{ac[10]}}, ac};
        sum <= term;
        if (sum > 19'sd32767) mono <= 16'sh7fff;
        else if (sum < -19'sd32768) mono <= 16'sh8000;
        else mono <= sum[15:0];
      end else sum <= sum + term;
    end
  end
endmodule
