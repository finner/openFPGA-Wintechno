// mcatadv_diag_overlay.sv — on-screen CPU-alive readout, no external bridge tool needed.
//
// Same problem Wolf-unit's smashtv_diag2_overlay.sv solved: there's no way to read the
// bridge debug registers back off real hardware, so the only feedback channel is the
// screen itself. Reuses that module's proven glyph/hex-digit renderer; everything else
// is simplified for mcatadv's actual signals (no "real game video" to composite with
// yet -- this whole frame IS the diagnostic).
//
//   colour-bar strip : video/clock sanity (unchanged from the Phase-2 placeholder)
//   LED strip        : PLL_LOCKED / OUT-OF-RESET / CPU_ALIVE (green=good, red=bad/stuck).
//                       CPU_ALIVE is a toggle-detector on dbg_cpu_alive: green only if it
//                       flipped both ways within a frame, matching Wolf's alive-lane idiom.
//   hex row 0        : ROM bytes downloaded (0x55) -- should read the packed game.rom
//                       size once loaded and stay there.
//   hex rows 1-4      : the DATA read at the reset vector's 4 fixed addresses (SSP-hi,
//                       SSP-lo, PC-hi, PC-lo) -- real prog.rom has SSP=0x00110000 and
//                       PC=0x00000332 there. Wrong values here mean the SDRAM path
//                       corrupted the ROM data; right values mean the derail happens
//                       in the CPU's own control flow instead.
//   hex rows 5-6      : the first 2 bus cycles AFTER the vector load, packed as
//                       {eRWn,FC2,FC1,FC0, address, 1'b0} -- leading hex digit shows
//                       R/W+function-code, remaining digits the byte address.
//   hex row 7        : raw completed-fetch count, updated every frame -- if the low
//                       digits are visibly spinning, the CPU is actively executing.
`default_nettype none
module mcatadv_diag_overlay #(
  parameter int H_ACT=320, H_FP=10, H_SYNC=43, H_BP=133,
  parameter int V_ACT=224, V_FP=28, V_SYNC=3,  V_BP=34
)(
  input  logic        clk_pix,
  input  logic [9:0]  hc, vc,          // this frame's raw counters (0..H_TOTAL-1/V_TOTAL-1)
  input  logic         video_active,
  input  logic [7:0]   bar_r, bar_g, bar_b,  // the underlying colour-bar pixel

  input  logic         pll_locked,
  input  logic         reset_core,
  input  logic [24:0]  rom_bytes,
  input  logic         cpu_alive,       // toggles on each completed fetch
  input  logic [31:0]  fetch_count,
  // Already-formatted 32-bit display values -- see header for what each slot holds
  input  logic [31:0]  fetch1_info, fetch2_info, fetch3_info,
  input  logic [31:0]  fetch4_info, fetch5_info, fetch6_info, fetch7_info,

  output logic [7:0]   vid_r, vid_g, vid_b
);
  localparam int H_TOTAL = H_ACT + H_FP + H_SYNC + H_BP;
  localparam int V_TOTAL = V_ACT + V_FP + V_SYNC + V_BP;

  // ---- 5x3 hex glyph font + pixel sampler (verbatim from Wolf-unit's proven overlay) ----
  function automatic [14:0] glyph(input [3:0] v);
    case (v)
      4'h0: glyph=15'b111_101_101_101_111;  4'h1: glyph=15'b010_110_010_010_111;
      4'h2: glyph=15'b111_001_111_100_111;  4'h3: glyph=15'b111_001_111_001_111;
      4'h4: glyph=15'b101_101_111_001_001;  4'h5: glyph=15'b111_100_111_001_111;
      4'h6: glyph=15'b111_100_111_101_111;  4'h7: glyph=15'b111_001_001_010_010;
      4'h8: glyph=15'b111_101_111_101_111;  4'h9: glyph=15'b111_101_111_001_111;
      4'hA: glyph=15'b111_101_111_101_101;  4'hB: glyph=15'b110_101_110_101_110;
      4'hC: glyph=15'b111_100_100_100_111;  4'hD: glyph=15'b110_101_101_101_110;
      4'hE: glyph=15'b111_100_111_100_111;  default: glyph=15'b111_100_111_100_100; // F
    endcase
  endfunction
  function automatic fpix(input [3:0] d, input [2:0] col, input [2:0] row);
    logic [14:0] g; logic [2:0] rb; g=glyph(d);
    case (row) 3'd0:rb=g[14:12]; 3'd1:rb=g[11:9]; 3'd2:rb=g[8:6]; 3'd3:rb=g[5:3]; default:rb=g[2:0]; endcase
    fpix = (col==3'd0)?rb[2] : (col==3'd1)?rb[1] : (col==3'd2)?rb[0] : 1'b0;
  endfunction

  // ---- SHRUNK OVERLAY (temporary, for black-screen investigation) ----
  // Previously the LED strip + 8 hex rows consumed ~200 of V_ACT=224 lines, leaving
  // only the top BAR_H=20-line sliver (~9% of the screen) showing real rendered
  // video (bar_r/g/b) -- which fully explains why the black-screen/washed-out bug
  // was NEVER observed on any diag-overlay build: we were only ever looking at a
  // tiny strip that may simply never intersect wherever/whenever the corruption
  // actually happens. Shrunk to a small top-left corner box (2 rows only: tile0
  // blackout_frame_count, and the scrollx/scrolly captured at the last blackout)
  // so the REST of the screen shows real video directly -- letting the black
  // screen actually be observed while still reading these two values live.
  localparam int ROW0_Y0 = 202; // bottom-left corner -- keep clear of score/HUD at top
  localparam int ROW_H   = 20;
  localparam int ROW_GAP = 2;
  localparam int ROW_PITCH = ROW_H + ROW_GAP;
  localparam int NROWS   = 1;
  wire [9:0] row_off = vc - ROW0_Y0[9:0];
  wire in_row_band = (vc >= ROW0_Y0) && (vc < ROW0_Y0 + NROWS*ROW_PITCH - ROW_GAP);
  wire [3:0] row_idx = in_row_band ? (row_off / ROW_PITCH) : 4'hF;
  wire in_rows = in_row_band && ((row_off % ROW_PITCH) < ROW_H);
  wire [9:0] ry0 = ROW0_Y0[9:0] + row_idx*ROW_PITCH;

  logic [31:0] rowval;
  // Row0: deadline_miss (hi16) / tile heartbeat (lo16)
  // Row1: rowscroll/rowselect raw+eff enables, FORCE_GLOBAL, eff_row, fetch_row
  // Row2: watch col A addr_changed / word_changed
  // Row3: watch col B addr_changed / word_changed
  always_comb begin
    case (row_idx)
      4'd0: rowval = fetch4_info; // deadline_miss / heartbeat
      4'd1: rowval = fetch5_info; // lineram enables + eff_row + fetch_row
      4'd2: rowval = fetch6_info; // watch A
      4'd3: rowval = fetch7_info; // watch B
      default: rowval = 32'h0;
    endcase
  end

  localparam int PX0 = 8;
  wire       hxin  = (hc>=PX0) && (hc<PX0+256);
  wire [7:0] hrx   = hc - PX0[9:0];
  wire [2:0] hdig  = hrx[7:5];
  wire [1:0] hfcol = hrx[4:3];
  wire [9:0] hry   = vc - ry0;
  wire [2:0] hfrow = hry[4:2];
  wire [4:0] hsh   = {2'b0,(3'd7-hdig)} << 2;
  wire [3:0] hnyb  = rowval >> hsh;
  wire       hex_on = in_rows && hxin && (hfcol<2'd3) && (hfrow<3'd5) && fpix(hnyb, {1'b0,hfcol}, hfrow);

  always_comb begin
    if (!video_active)   {vid_r,vid_g,vid_b} = 24'h0;
    else if (in_rows)    {vid_r,vid_g,vid_b} = hex_on ? {8'hFF,8'hFF,8'h00} : {8'h10,8'h10,8'h30};
    else                 {vid_r,vid_g,vid_b} = {bar_r,bar_g,bar_b}; // real video everywhere else
  end
endmodule
`default_nettype wire
