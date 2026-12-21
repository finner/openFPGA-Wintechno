// mcatadv_tile_render.sv — tilemap 0 renderer, Phase 3 slice 1: static (no scroll, no
// priority compositing with tilemap 1, no sprites yet) — proves VRAM decode, CRAM gfx
// fetch, and palette lookup end to end. See docs/BRINGUP.md Phase 3.
//
// Tile format (from tmap038.cpp, the real hardware this shares silicon with):
//   word0[31:30]=priority (unused this slice) word0[29:24]=color/palette
//   word0[15:0],word1[15:0] combined as {word0,word1} = 32-bit tile; for 16x16 mode
//   gfx code = (tile & 0xFFFF) * 4 -- a "16x16 tile" is 4 consecutive 8x8 gfx tiles
//   (2x2 block); this slice assumes row-major sub-tile order (TL=+0,TR=+1,BL=+2,BR=+3)
//   -- unconfirmed from source, first thing to check against real visual output.
// gfx_8x8x4_packed_msb: each byte = 2 horizontally-adjacent 4bpp pixels, high nibble
// = left pixel; 32 bytes per 8x8 tile (4 bytes/row x 8 rows), linear.
// Palette: xGRB_555 (bit15 unused, [14:10]=G [9:5]=R [4:0]=B), 16 colors per palette
// group, group index = tile's 6-bit color field (palette bank not wired this slice).
//
// No scroll this slice: VRAM tile (tx,ty) maps directly to screen tile (tx,ty) for
// tx<20,ty<14 (the visible 320x224 window is the top-left corner of the full 32x32,
// 512x512 tile plane). VRAM storage itself uses the real 32-wide stride regardless.
`default_nettype none

module mcatadv_tile_render #(
  parameter int H_ACT = 320,
  parameter int V_ACT = 224,
  // Local CRAM offset (within the BG CRAM0 block) of this instance's gfx tile data.
  // After SPR/BG split: BG0 local=0, BG1 local=0x100000 (1 MiB BG0 slot).
  parameter logic [22:0] GFX_LOCAL_BASE = 23'h000000,
  // CRAM bandwidth mitigation: with both tile0 and tile1 now actively sharing the
  // single CRAM port (tile1 was starved/inert until three arbiter fixes this
  // session), their COMBINED per-scanline CRAM fetch demand (~40 columns x 2 words
  // x 2 renderers, each word costing ~25-30 clk_sys cycles) can exceed the real
  // scanline time budget -- confirmed on real hardware via dbg_deadline_miss_count
  // climbing during gameplay, visible as flicker/judder while scrolling. Setting
  // this to 1 makes this instance fetch a fresh line only every OTHER real scanline
  // (halving its CRAM demand, so each fetch pass gets two line-periods instead of
  // one), reusing the same rendered content for the alternating line -- a small,
  // controlled loss of vertical detail during scroll, intentionally traded for
  // avoiding the much more visually jarring stale-line-repeat stutter. Left at the
  // default (0, real-time-fetch every line) for tile0, which already works well.
  parameter bit HALF_RATE_FETCH = 1'b0,
  // When 0, this instance never starts a line fetch and never asserts gfx_rd_req.
  // Used to park tile1 so tile0 alone owns CRAM0 (~4100 of ~5060 clk_sys/line budget).
  // Dual full-rate fetch cannot meet the line deadline; missed deadlines + a 1-line
  // display buffer = vertical bars. Re-enable once fetch is cheaper or tile1 has
  // its own CRAM.
  parameter bit ENABLE_FETCH = 1'b1,
  // "Stuck column" diagnostic, added 2026-08-11: the vertical-bar corruption's real
  // hardware signature is a SOLID color spanning a column's full 224-pixel height,
  // never varying -- but gfx_addr_base legitimately changes every scanline for a
  // working column (row_in_8/vram_tile_y both advance), so a genuinely solid column
  // means either (a) the REQUESTED address isn't actually varying (a bug in this
  // module's own row/address computation), or (b) the address DOES vary correctly
  // but the CRAM/PSRAM read keeps returning the SAME stale word regardless (a bug
  // downstream, in the arbiter or psram.sv). These two fixed watch columns each
  // track whether their own requested gfx_rd_addr changes scanline-to-scanline
  // (dbg_watch_addr_changed_*) separately from whether the WORD actually returned
  // for that address changes (dbg_watch_word_changed_*) -- addr climbing while word
  // stays flat directly proves (b); both staying flat points at (a) instead.
  parameter int WATCH_COL_A = 5,
  parameter int WATCH_COL_B = 25,
  // When 1, render into a single-scanline buffer (read by disp_col on clk_pix) instead
  // of a full 320x224 framebuffer. Used for tile1 (BG1): a second full FB costs ~72
  // more M10K blocks and does not fit on the 5CEBA4 after tile0's FB (~281/308 used).
  parameter bit USE_LINE_BUFFER = 1'b0,
  // A/B test: when 1, ignore vregs bit14 rowscroll/rowselect enables and always use
  // calibrated global scroll only. Set to 0 once lineram path is confirmed correct.
  parameter bit FORCE_GLOBAL_SCROLL = 1'b1,
  // tmap038.cpp header comment: lineram +$1000 layout is
  //   0.w = tilemap line (rowselect), 2.w = X scroll (rowscroll).
  // tmap038.h getters (what MAME draw_tilemap_part uses) are the OPPOSITE:
  //   +0 = rowscroll, +1 = rowselect.
  // Alpha.18 enabled lineram with getter order and Forest papyrus stayed half-width,
  // so default to the header-comment order for hardware A/B. Set 0 to match getters.
  parameter bit LINERAM_COMMENT_ORDER = 1'b1
) (
  input  logic         clk_sys,
  input  logic         rst,

  // Line-start pulse (clk_sys domain, one clk_sys cycle wide) -- see core_top.sv's
  // CDC from the clk_pix hc==0 event. Advances this module's own shadow line counter
  // by exactly one per pulse, avoiding any need to CDC the multi-bit vc value itself.
  input  logic         line_start_pulse,
  input  logic         frame_start_pulse, // first active line
  input  logic         prefetch_pulse,    // late vblank, two lines before frame start

  // Raw scroll registers straight from mcatadv_mem.sv (vregs word0/word1).
  // Low 9 bits = scroll; bit 14 of word0 = rowscroll_en, bit 14 of word1 =
  // rowselect_en (tmap038.h). Calibration -0x194/-0x1df applied inside.
  input  logic [15:0]  scroll_x_raw,
  input  logic [15:0]  scroll_y_raw,

  // VRAM read port (renderer side of mcatadv_dpram; word-addressed, 32x32 tiles x
  // 2 words/tile, 12-bit address matching the CPU-facing window)
  output logic [11:0]  vram_rd_addr,
  input  logic [15:0]  vram_rd_data,

  // Palette bank (real MAME: tilemap038_device::external() = vregs[2][3:0], applied as
  // color += bank*0x40 in mcatadv_state::get_banked_color before the palette lookup --
  // see mcatadv_mem.sv's vregs0_bank/vregs1_bank comment). Without this the renderer
  // always reads palette bank 0's colors regardless of what the game actually
  // selected -- correct tile/pixel shapes, wrong colors.
  input  logic [3:0]   pal_bank,

  // Palette read port (renderer side of mcatadv_dpram; 4096 entries)
  output logic [11:0]  pal_rd_addr,
  input  logic [15:0]  pal_rd_data,

  // CRAM gfx read port (mcatadv_cram_top)
  output logic         gfx_rd_req,
  output logic [22:0]  gfx_rd_addr,
  input  logic [15:0]  gfx_rd_data,
  input  logic         gfx_rd_ack,

  // Pixel-clock-domain read port. disp_pri/disp_opaque come from the tile word.
  // Dual-bank line buffer (not a full FB): a 320x224x27 framebuffer was inferred
  // then entirely synthesized away on the 5CEBA4 (486 M10K blocks deleted -- see
  // Warning 14320 in ap_core.map.rpt), so the "FB rebuild" never changed silicon.
  // With row bits optimized out, leftover addressing collapses to column-only =
  // vertical bars. A 2x512 linebuf fits and is the correct architecture IF each
  // line fetch finishes within one scanline (ENABLE_FETCH / CRAM budget).
  input  logic         clk_pix,
  input  logic [9:0]   disp_col,   // hc, 0..H_ACT-1 valid
  input  logic [9:0]   disp_row,   // vc (unused for linebuf; kept for interface)
  output logic [23:0]  disp_rgb,
  output logic [1:0]   disp_pri,
  output logic         disp_opaque,

  // Debug only: first real-hardware bring-up of this module, screen came back solid
  // black -- these pin down which stage (VRAM decode / CRAM fetch / palette lookup /
  // line buffer write) is or isn't completing, same disambiguation discipline as the
  // rest of this port (see fpga-debug-methodology notes).
  output logic [3:0]   dbg_fstate,
  output logic [15:0]  dbg_heartbeat,      // increments once per completed pixel write
  // Round 2 (black-screen-mostly investigation): heartbeat counts EVERY pixel write
  // regardless of opacity -- this counts only the OPAQUE ones (cur_nibble!=0). User
  // reports the picture is "mostly black, briefly flickering to real graphics" --
  // if this stays near 0 while heartbeat climbs normally, that's confirmation the
  // fetched gfx data is reading as transparent (pen 0) almost all the time, even
  // though the fetch pipeline itself completes on schedule every line
  // (dbg_deadline_miss_count already confirmed flat at 0).
  output logic [15:0]  dbg_opaque_count,
  // Sticky blackout capture -- see the frame_opaque_count/dbg_blackout_* always_ff
  // block below for the full explanation. dbg_blackout_frame_count is cumulative
  // (how many FULL frames, ever, had zero opaque pixels written at all); the scrollx/
  // scrolly pair holds the scroll position from the MOST RECENT such frame, readable
  // via the diag overlay even after the blackout itself has already ended.
  output logic [15:0]  dbg_blackout_frame_count,
  output logic [15:0]  dbg_blackout_scrollx, dbg_blackout_scrolly,
  output logic [15:0]  dbg_gfx_ack_count,  // increments once per completed CRAM read
  output logic [31:0]  dbg_last_tile_word, // {vram_hi,vram_lo} for the last tile fetched
  output logic [22:0]  dbg_last_gfx_addr,
  output logic [31:0]  dbg_last_gfx_bytes, // {px_byte3,px_byte2,px_byte1,px_byte0}
  output logic [15:0]  dbg_last_pal_data,
  // Genuinely LIVE fstate, unlike dbg_fstate above (which only ever captures once,
  // inside F_PAL_WRITE -- useless for an instance that never reaches that state, since
  // it just sits at its reset value of 0 forever regardless of what's actually
  // happening). Continuous assignment, so this WILL glitch/tear if displayed live
  // through a naive synch_3 the way dbg_fstate's designed-around-that comment warns
  // about -- acceptable for a one-off debug read where the reader just needs to see
  // it settle on ANY single stuck value across several samples, not a UI concern.
  output logic [3:0]   dbg_fstate_live,

  // Round 2 (tile1 stall investigation): dbg_gfx_ack_count only counts GRANTED
  // requests -- if tile1 never even attempts one (stuck before F_GFX_REQ0 for some
  // other reason entirely), that counter would also read 0, indistinguishable from
  // "attempts but never granted." This counts every ATTEMPT (gfx_rd_req asserted),
  // regardless of whether it's ever actually granted -- disambiguates the two.
  output logic [15:0]  dbg_gfx_req_count,

  // Round 3 (whole-screen flicker investigation, real gameplay): tile1 no longer
  // starved (three arbiter fixes upstream), but now under REAL sustained CRAM
  // contention with tile0 for the first time ever -- previously tile0 alone had the
  // entire shared CRAM port to itself. If tile1's own per-line fetch pass sometimes
  // takes longer than one real scanline period under that new contention, the
  // double-buffered line buffer's documented fallback kicks in: display just shows
  // the PREVIOUS (stale) line again rather than tearing -- benign on its own, but
  // repeated every few lines during a SCROLLING scene would look exactly like
  // flicker/judder. This counts exactly that: a new line_start_pulse arriving while
  // the fetch engine is still mid-pass from the previous line (hasn't reached F_IDLE
  // yet), i.e. a missed one-line deadline.
  output logic [15:0]  dbg_deadline_miss_count,

  // See WATCH_COL_A/B comment above.
  output logic [15:0]  dbg_watch_addr_changed_a, dbg_watch_word_changed_a,
  output logic [15:0]  dbg_watch_addr_changed_b, dbg_watch_word_changed_b,
  // Plain unconditional "was F_GFX_REQ0 ever reached with gfx_col==WATCH_COL_*"
  // counters -- disambiguates "this column is never visited" (a real state-machine
  // stall/skip bug) from "visited constantly but the address never differs" (a
  // frozen upstream computation) when addr_changed_* reads a surprising flat 0.
  output logic [15:0]  dbg_watch_visit_count_a, dbg_watch_visit_count_b,
  // Live fetch-row / bank state for the on-screen overlay -- if fetch_row_latched
  // is stuck while deadline_miss stays 0, every completed line is the SAME world
  // row (vertical bars). If it advances but bars remain, the display RAM path is
  // at fault instead.
  output logic [9:0]   dbg_fetch_row_latched,
  // Latched world pixel row (fetch_row + scrolly_eff) when tile fetch starts.
  output logic [8:0]   dbg_eff_row_latched,
  // vregs[0/1] bit14 before/after FORCE_GLOBAL_SCROLL (for on-screen overlay).
  output logic         dbg_rowscroll_en_raw,
  output logic         dbg_rowselect_en_raw,
  output logic         dbg_rowscroll_en,
  output logic         dbg_rowselect_en,
  output logic         dbg_wr_bank,
  output logic         dbg_ready_bank
);
  localparam int GFX_COLS   = H_ACT / 8;      // 40 visible 8-pixel columns
  localparam int FETCH_COLS = GFX_COLS + 1;   // +1 so fine X can spill past column 39

  // Render ahead of scanout. Row zero starts one clock after the frame
  // registers are sampled. Hold it through the remaining blank lines.
  // BG1 starts row 2 during row 0 and displays each result for two lines.
  logic [9:0] next_line;
  logic prefetch_d;
  always_ff @(posedge clk_sys) begin
    prefetch_d <= !rst && prefetch_pulse;
    if (rst || prefetch_pulse) next_line <= V_ACT[9:0];
    else if (frame_start_pulse) next_line <= 10'd1;
    else if (line_start_pulse && next_line < V_ACT[9:0]) next_line <= next_line + 10'd1;
  end
  wire [9:0] scan_line = frame_start_pulse ? 10'd0 : next_line;
  wire [9:0] fetch_row = prefetch_d ? 10'd0 : scan_line + (HALF_RATE_FETCH ? 10'd2 : 10'd1);
  wire start_fetch = ENABLE_FETCH && (prefetch_d ||
                     (line_start_pulse && fetch_row < V_ACT[9:0] &&
                      (!HALF_RATE_FETCH || !scan_line[0])));

  // ---- scroll: calibration-adjusted per real MAME's draw_tilemap_part() (scrollx()/
  // scrolly() minus a fixed constant -0x194/-0x1df, same for both tile layers).
  // Plain 9-bit subtraction/addition wraps naturally mod 512 (the full 32-tile x
  // 16px tile-plane span) -- exactly the modular scroll behavior wanted, no explicit
  // modulo needed. eff_row is pixel-precise; X uses coarse column (scrollx[8:3]) plus
  // fine_x (scrollx[2:0]) applied as a line-buffer write shift in F_PAL_WRITE.
  //
  // Scroll and palette bank are latched together before row zero: the
  // hardware/the CPU can update these registers at any point during active scanout,
  // not just during blanking, and MAME's own software renderer implicitly gets one
  // consistent value for the whole frame (it renders each frame in one atomic step).
  // Our renderer fetches different scanlines at genuinely different real times, so a
  // live read would show a visible split -- some scanlines already using a new scroll
  // value mid-frame, others still on the old one -- which is exactly the "image goes
  // up and down instead of scrolling smoothly" tearing confirmed on real hardware.
  logic [15:0] scroll_x_latched, scroll_y_latched;
  logic [3:0] pal_bank_latched;
  always_ff @(posedge clk_sys) begin
    if (rst) begin
      scroll_x_latched <= 16'h0;
      scroll_y_latched <= 16'h0;
      pal_bank_latched <= 0;
    end else if (prefetch_pulse) begin
      scroll_x_latched <= scroll_x_raw;
      scroll_y_latched <= scroll_y_raw;
      pal_bank_latched <= pal_bank;
    end
  end

  // Sticky blackout capture: user reports the picture going almost entirely black,
  // recovering only in brief bursts, correlated with (but not deterministically
  // triggered by) d-pad input. Tracks opaque writes PER FRAME (reset at vblank,
  // unlike the cumulative dbg_opaque_count) -- if an entire frame completes with
  // ZERO opaque pixels written at all, that's a genuine full blackout (not just
  // normal transparent areas, which would still have SOME opaque pixels most
  // frames), and this latches the scroll position THAT frame was using so it can be
  // read later via the diag overlay even after the blackout has already ended.
  logic [15:0] frame_opaque_count;
  always_ff @(posedge clk_sys) begin
    if (rst) begin
      frame_opaque_count       <= 16'd0;
      dbg_blackout_frame_count <= 16'd0;
      dbg_blackout_scrollx     <= 16'd0;
      dbg_blackout_scrolly     <= 16'd0;
    end else if (prefetch_pulse) begin
      if (frame_opaque_count == 16'd0) begin
        dbg_blackout_frame_count <= dbg_blackout_frame_count + 16'd1;
        dbg_blackout_scrollx     <= scroll_x_latched; // the JUST-FINISHED frame's values
        dbg_blackout_scrolly     <= scroll_y_latched;
      end
      frame_opaque_count <= 16'd0;
      // lb_we/lb_wdata read here, NOT cur_nibble directly -- by the cycle lb_we
      // becomes visible, fstate has already moved to F_NEXT_PIXEL and px_idx may
      // have already advanced, so cur_nibble could reflect the NEXT pixel by then.
      // lb_wdata[26] is the ALREADY-PACKED opaque bit for the pixel actually being
      // written this cycle (set together with lb_we in the same F_PAL_WRITE edge).
    end else if (lb_we && (lb_wdata != 8'h0)) begin
      frame_opaque_count <= frame_opaque_count + 16'd1;
    end
  end
  // Mask scroll to 9 bits before calibration, matching MAME scrollx()/scrolly() & 0x1ff.
  wire [8:0] scrolly_base = (scroll_y_latched[8:0] & 9'h1ff) - 9'd479; // 0x1df
  wire [8:0] scrollx_base = (scroll_x_latched[8:0] & 9'h1ff) - 9'd404; // 0x194
  // tmap038.h: rowscroll_en = vregs[0] bit14, rowselect_en = vregs[1] bit14
  wire rowscroll_en_raw = scroll_x_latched[14];
  wire rowselect_en_raw = scroll_y_latched[14];
  wire rowscroll_en = FORCE_GLOBAL_SCROLL ? 1'b0 : rowscroll_en_raw;
  wire rowselect_en = FORCE_GLOBAL_SCROLL ? 1'b0 : rowselect_en_raw;
  assign dbg_rowscroll_en_raw = rowscroll_en_raw;
  assign dbg_rowselect_en_raw = rowselect_en_raw;
  assign dbg_rowscroll_en     = rowscroll_en;
  assign dbg_rowselect_en     = rowselect_en;

  // Per-line effective scroll (after optional lineram rowselect/rowscroll).
  // Latched in F_LINE_* before tile fetch; used for the rest of this scanline.
  logic [8:0] scrollx_eff, scrolly_eff;
  logic [9:0] fetch_row_latched;
  assign dbg_fetch_row_latched = fetch_row_latched;

  // World pixel row for this screen line (wraps mod 512).
  wire [8:0] start_eff_row = fetch_row_latched[8:0] + scrolly_eff;
  wire [8:0] eff_row       = start_eff_row; // alias kept for comments below
  // World gfx-column for this fetch column (0..63 on the 32x2 subtile plane).
  // gfx_col is declared later (module-scope). Must be 7 bits: gfx_col max 40 plus
  // scrollx_eff[8:3] max 31 sums to 71 -- a 6-bit eff_col wrapped on d-pad scroll
  // and fetched pen-0 tiles everywhere (black screen), confirmed on hardware.
  wire [6:0] eff_col  = (7'(gfx_col) + 7'(scrollx_eff[8:3])) & 7'h3F;
  wire [2:0] fine_x   = scrollx_eff[2:0];

  // Lineram lives at VRAM word 0x800.. within the same 4096-word BRAM as tiles
  // (CPU byte window +$1000). tmap038.h getters (authoritative vs .cpp comment):
  //   rowscroll(line) = lineram[(line&0x1ff)*2 + 0]
  //   rowselect(line) = lineram[(line&0x1ff)*2 + 1]
  localparam logic [11:0] LINERAM_BASE = 12'h800;
  logic [8:0]  line_lut_idx, line_lut_idx2;
  logic [15:0] line_word_scroll, line_word_select;
  logic        need_second_line_read;
  // Combinational Y for F_LINE_APPLY (signed, matching MAME draw_tilemap_part).
  wire signed [10:0] line_eff_y_s = rowselect_en
    ? ($signed({1'b0, line_word_select[8:0]}) - $signed({1'b0, fetch_row_latched[8:0]}))
    : $signed({1'b0, scrolly_base});
  wire [8:0] line_eff_y = line_eff_y_s[8:0]; // per-line scrolly_eff candidate (MAME: rowselect-drawline or global)
  // World pixel Y for this scanline = drawline + scrolly_eff (mod 512). Must NOT use
  // line_eff_y alone for tile/gfx row -- that was the intro-black / post-level-black bug.
  wire [8:0] apply_world_y = fetch_row_latched[8:0] + line_eff_y;

  // ---- dual-clock framebuffer (8bpp) : clk_sys write by fetch row, clk_pix read by vc ----
  // A 27-bit 320x224 FB was inferred then synthesized away (486 M10K). An 8-bit FB is
  // 320*224*8 = 573440 bits (~56 M10K) and fits ONCE in the remaining block-RAM budget
  // -- so ENABLE_FETCH=0 instances (tile1) must NOT infer a second copy.
  // Packing: {r[7:5], g[7:5], b[7:6]}; 0 = transparent. Opaque near-black forced to
  // 8'h01. Removes the "one linebuf line for every display row" failure class.
  logic        lb_we;
  logic [16:0] lb_waddr;
  logic [9:0]  lb_wdata;  // FB: [7:0] packed px; linebuf: {pri[1:0], packed px[7:0]}
  logic        wr_bank, ready_bank, ready_valid;
  wire         bank_available;

  logic [9:0] disp_entry_lb;
  logic [7:0] disp_entry_fb;
  generate
    if (!ENABLE_FETCH) begin : g_no_out
      assign bank_available = 1'b1;
      always_ff @(posedge clk_pix) begin
        disp_entry_lb <= 10'h0;
        disp_entry_fb <= 8'h0;
      end
    end else if (USE_LINE_BUFFER) begin : g_linebuf
      // Double-buffered: render into one bank while display reads the other.
      // Bank select toggles at each line completion (F_NEXT_COL final).
      (* ramstyle = "no_rw_check" *) logic [9:0] linebuf0 [0:H_ACT-1];
      (* ramstyle = "no_rw_check" *) logic [9:0] linebuf1 [0:H_ACT-1];
      always_ff @(posedge clk_sys) begin
        if (lb_we) begin
          if (wr_bank) linebuf1[lb_waddr[8:0]] <= lb_wdata;
          else         linebuf0[lb_waddr[8:0]] <= lb_wdata;
        end
      end
      // Change banks only in horizontal blank, before column zero. The
      // half-rate layer holds its bank across both rows, even if the next
      // fetch finishes early. Never publish a bank while clearing it.
      logic ready_bank_pix, rb_meta, ready_bank_line;
      logic valid_meta, valid_pix, valid_line;
      always_ff @(posedge clk_pix) begin
        rb_meta      <= ready_bank;
        ready_bank_pix <= rb_meta;
        valid_meta <= ready_valid;
        valid_pix <= valid_meta;
        if (rst) begin
          ready_bank_line <= 0;
          valid_line <= 0;
        end else if (disp_col >= H_ACT[9:0] &&
                     (!HALF_RATE_FETCH || disp_row[0] || disp_row >= V_ACT[9:0])) begin
          ready_bank_line <= ready_bank_pix;
          valid_line <= valid_pix;
        end
      end
      // If completion just missed the swap, the old bank is still on
      // screen. Do not reuse it until scanout accepts the new bank.
      logic display_meta, display_sys;
      always_ff @(posedge clk_sys) begin
        display_meta <= ready_bank_line;
        display_sys <= display_meta;
      end
      assign bank_available = display_sys != wr_bank;
      always_ff @(posedge clk_pix) begin
        if (valid_line && disp_col < H_ACT[9:0])
          disp_entry_lb <= ready_bank_line ? linebuf1[disp_col] : linebuf0[disp_col];
        else
          disp_entry_lb <= 10'h0;
      end
      always_ff @(posedge clk_pix) disp_entry_fb <= 8'h0;
    end else begin : g_fb
      assign bank_available = 1'b1;
      localparam int FB_DEPTH = H_ACT * V_ACT;
      (* ramstyle = "no_rw_check" *) logic [7:0] fb [0:FB_DEPTH-1];
      always_ff @(posedge clk_sys) begin
        if (lb_we) fb[lb_waddr] <= lb_wdata[7:0];
      end
      wire [16:0] disp_addr = (disp_row < V_ACT[9:0] && disp_col < H_ACT[9:0])
                            ? (17'(disp_row) * 17'(H_ACT) + 17'(disp_col)) : 17'd0;
      always_ff @(posedge clk_pix) begin
        disp_entry_fb <= fb[disp_addr];
        disp_entry_lb <= 10'h0;
      end
    end
  endgenerate

  wire [7:0] packed_px = USE_LINE_BUFFER ? disp_entry_lb[7:0] : disp_entry_fb;
  wire [1:0] packed_pri = USE_LINE_BUFFER ? disp_entry_lb[9:8] : 2'b00;
  wire pix_opaque = (packed_px != 8'h0);
  wire [2:0] pix_r3 = packed_px[7:5];
  wire [2:0] pix_g3 = packed_px[4:2];
  wire [1:0] pix_b2 = packed_px[1:0];
  assign disp_opaque = pix_opaque;
  assign disp_pri    = packed_pri;
  assign disp_rgb    = pix_opaque
                     ? {{pix_r3, pix_r3, pix_r3[2:1]},
                        {pix_g3, pix_g3, pix_g3[2:1]},
                        {pix_b2, pix_b2, pix_b2, pix_b2}}
                     : 24'h0;
  assign dbg_wr_bank    = wr_bank;
  assign dbg_ready_bank = ready_bank;

  typedef enum logic [4:0] {
    F_IDLE,
    F_CLEAR_LINE, // linebuf only: wipe wr bank before fetch (kills stale abort garbage)
    // Per-line lineram (rowselect / rowscroll) before tile fetch
    // Per-line lineram (rowselect / rowscroll) before tile fetch.
    // DPRAM is registered: set addr in *ADDR*, capture two states later (same
    // pattern as F_VRAM_ADDR_HI -> ADDR_LO -> CAP_HI).
    F_LINE_ADDR0, F_LINE_ADDR1, F_LINE_CAP0, F_LINE_CAP1,
    F_LINE_ADDR2, F_LINE_WAIT2, F_LINE_CAP2, F_LINE_APPLY,
    F_VRAM_ADDR_HI, F_VRAM_ADDR_LO, F_VRAM_CAP_HI, F_VRAM_CAP_LO,
    F_GFX_SETUP, F_GFX_ADDR,
    F_GFX_REQ0, F_GFX_WAIT0, F_GFX_REQ1, F_GFX_WAIT1,
    F_PAL_ADDR, F_PAL_RD, F_PAL_WRITE,
    F_NEXT_PIXEL, F_NEXT_COL
  } fstate_t;
  fstate_t fstate;
  assign dbg_fstate_live = fstate[3:0];

  logic [8:0]  clear_idx;

  logic [5:0]  gfx_col;        // 0..40
  logic [4:0]  vram_tile_x;    // 0..31
  logic [4:0]  vram_tile_y;    // 0..31 (was 4 bits -- truncated tile rows 16-31)
  logic        subtile_col, subtile_row;
  logic [2:0]  row_in_8;
  logic [11:0] vram_word_addr;
  logic [15:0] vram_hi, vram_lo;
  logic [5:0]  tile_color;
  logic [1:0]  tile_pri;
  logic [17:0] gfx_code;
  logic [22:0] gfx_addr_base;
  logic [7:0]  px_byte0, px_byte1, px_byte2, px_byte3;
  logic [2:0]  px_idx;         // which of the 8 pixels within this gfx column

  // screen_x = gfx_col*8 + px_idx - fine_x; only write when in [0, H_ACT).
  wire signed [10:0] screen_x =
      $signed({1'b0, gfx_col, px_idx}) - $signed({8'b0, fine_x});
  wire screen_x_valid = (screen_x >= 0) && (screen_x < 11'(H_ACT));

  // Selects the right byte/nibble for the current pixel index (0..7): px_idx[2:1]
  // picks the byte (0..3), px_idx[0] picks high (left) or low (right) nibble.
  logic [7:0] cur_byte;
  always_comb begin
    unique case (px_idx[2:1])
      2'd0: cur_byte = px_byte0;
      2'd1: cur_byte = px_byte1;
      2'd2: cur_byte = px_byte2;
      default: cur_byte = px_byte3;
    endcase
  end
  wire [3:0] cur_nibble = px_idx[0] ? cur_byte[3:0] : cur_byte[7:4];

  // Debug snapshot values (tile word / gfx addr / gfx bytes / palette data / fstate)
  // freeze after the very first pixel (gfx_col==0, px_idx==0) instead of continuously
  // updating -- real hardware showed these garbled/glitching on-screen when live,
  // because they're a fast-changing multi-bit clk_sys value crossed into clk_pix via
  // a naive synch_3 (no Gray coding or handshake), which tears mid-transition. heartbeat
  // and gfx_ack_count are left live (glitching there just confirms continuous activity,
  // which is itself useful signal); everything else needs to be readable.
  logic dbg_captured;

  // "Stuck column" watch state (see WATCH_COL_A/B param comment above).
  logic [22:0] watch_prev_addr_a, watch_prev_addr_b;
  logic [15:0] watch_prev_word_a, watch_prev_word_b;
  logic        watch_addr_valid_a, watch_addr_valid_b;
  logic        watch_word_valid_a, watch_word_valid_b;

  // xGRB_555 -> 8-bit/channel RGB (5->8 bit expansion by replicating the top 3 bits
  // into the bottom, standard smooth expansion).
  wire [7:0] pal_r8 = {pal_rd_data[9:5],  pal_rd_data[9:7]};
  wire [7:0] pal_g8 = {pal_rd_data[14:10], pal_rd_data[14:12]};
  wire [7:0] pal_b8 = {pal_rd_data[4:0],  pal_rd_data[4:2]};
  wire [7:0] packed_raw = {pal_r8[7:5], pal_g8[7:5], pal_b8[7:6]};
  wire [7:0] packed_pix = (cur_nibble == 4'h0) ? 8'h0
                        : ((packed_raw == 8'h0) ? 8'h01 : packed_raw);

  always_ff @(posedge clk_sys) begin
    lb_we      <= 1'b0;
    gfx_rd_req <= 1'b0;

    if (rst) begin
      fstate <= F_IDLE;
      fetch_row_latched <= 10'd0;
      scrollx_eff       <= 9'd0;
      scrolly_eff       <= 9'd0;
      wr_bank           <= 1'b1;
      ready_bank        <= 1'b0;
      ready_valid       <= 1'b0;
      dbg_heartbeat     <= 16'd0;
      dbg_opaque_count  <= 16'd0;
      dbg_gfx_ack_count <= 16'd0;
      dbg_deadline_miss_count <= 16'd0;
      dbg_captured      <= 1'b0;
      dbg_fstate        <= 4'd0;
      dbg_eff_row_latched <= 9'd0;
      dbg_watch_addr_changed_a <= 16'd0; dbg_watch_word_changed_a <= 16'd0;
      dbg_watch_addr_changed_b <= 16'd0; dbg_watch_word_changed_b <= 16'd0;
      dbg_watch_visit_count_a  <= 16'd0; dbg_watch_visit_count_b  <= 16'd0;
      watch_addr_valid_a <= 1'b0; watch_addr_valid_b <= 1'b0;
      watch_word_valid_a <= 1'b0; watch_word_valid_b <= 1'b0;
    end else begin
      if (prefetch_pulse) ready_valid <= 1'b0;
      if (start_fetch && (fstate != F_IDLE || !bank_available))
        dbg_deadline_miss_count <= dbg_deadline_miss_count + 16'd1;

      // A missed kick must not swallow a one-cycle CRAM acknowledgement.
      if (start_fetch && fstate == F_IDLE && bank_available) begin
        gfx_col           <= 6'd0;
        clear_idx         <= 9'd0;
        fetch_row_latched <= fetch_row;
        scrollx_eff       <= scrollx_base;
        scrolly_eff       <= scrolly_base;
        line_lut_idx      <= fetch_row[8:0] + scrolly_base;
        if (USE_LINE_BUFFER)
          fstate <= F_CLEAR_LINE;
        else if (rowselect_en || rowscroll_en) begin
          fstate <= F_LINE_ADDR0;
        end else begin
          vram_tile_y <= (fetch_row[8:0] + scrolly_base) >> 4;
          subtile_row <= (fetch_row[8:0] + scrolly_base) >> 3;
          row_in_8    <= (fetch_row[8:0] + scrolly_base);
          fstate      <= F_VRAM_ADDR_HI;
        end
      end else unique case (fstate)
        F_IDLE: ;

        F_CLEAR_LINE: begin
          // Wipe wr_bank so a deadline-aborted prior pass cannot leave mixed columns.
          lb_waddr <= {7'h0, clear_idx};
          lb_wdata <= 10'h0;
          lb_we    <= 1'b1;
          if (clear_idx == 9'(H_ACT - 1)) begin
            if (rowselect_en || rowscroll_en) begin
              fstate <= F_LINE_ADDR0;
            end else begin
              vram_tile_y <= (fetch_row_latched[8:0] + scrolly_eff) >> 4;
              subtile_row <= (fetch_row_latched[8:0] + scrolly_eff) >> 3;
              row_in_8    <= (fetch_row_latched[8:0] + scrolly_eff);
              fstate      <= F_VRAM_ADDR_HI;
            end
          end else begin
            clear_idx <= clear_idx + 9'd1;
          end
        end

        // ---- lineram: 4 bytes/line at VRAM+$1000 (word base 0x800) ----
        // COMMENT_ORDER=1 (default): +0=rowselect(Y), +1=rowscroll(X) per tmap038.cpp
        // COMMENT_ORDER=0: +0=rowscroll(X), +1=rowselect(Y) per tmap038.h getters.
        F_LINE_ADDR0: begin
          // First word of the pair at index*2 (+0).
          vram_rd_addr <= LINERAM_BASE + {2'b0, line_lut_idx, 1'b0};
          fstate       <= F_LINE_ADDR1;
        end
        F_LINE_ADDR1: begin
          // Second word of the pair.
          vram_rd_addr <= LINERAM_BASE + {2'b0, line_lut_idx, 1'b0} + 12'd1;
          fstate       <= F_LINE_CAP0;
        end
        F_LINE_CAP0: begin
          if (LINERAM_COMMENT_ORDER)
            line_word_select <= vram_rd_data; // +0 = Y
          else
            line_word_scroll <= vram_rd_data; // +0 = X
          fstate <= F_LINE_CAP1;
        end
        F_LINE_CAP1: begin
          if (LINERAM_COMMENT_ORDER)
            line_word_scroll <= vram_rd_data; // +1 = X
          else
            line_word_select <= vram_rd_data; // +1 = Y
          fstate <= F_LINE_APPLY;
        end
        F_LINE_APPLY: begin
          // MAME draw_tilemap_part(): rowselect first (scrolly = rowselect - drawline),
          // then rowscroll indexed by drawline + (new) scrolly (= rowselect value).
          scrolly_eff   <= line_eff_y;
          line_lut_idx2 <= rowselect_en
                         ? line_word_select[8:0]
                         : (fetch_row_latched[8:0] + scrolly_base);
          if (rowscroll_en && rowselect_en &&
              (line_word_select[8:0] != line_lut_idx)) begin
            need_second_line_read <= 1'b1;
            fstate <= F_LINE_ADDR2;
          end else begin
            need_second_line_read <= 1'b0;
            scrollx_eff <= rowscroll_en
                         ? ((scrollx_base + line_word_scroll[8:0]) & 9'h1ff)
                         : scrollx_base;
            vram_tile_y <= apply_world_y[8:4];
            subtile_row <= apply_world_y[3];
            row_in_8    <= apply_world_y[2:0];
            fstate      <= F_VRAM_ADDR_HI;
          end
        end
        F_LINE_ADDR2: begin
          // Re-fetch X scroll at the post-rowselect index. Word offset follows order.
          vram_rd_addr <= LINERAM_BASE + {2'b0, line_lut_idx2, 1'b0}
                          + (LINERAM_COMMENT_ORDER ? 12'd1 : 12'd0);
          fstate       <= F_LINE_WAIT2;
        end
        F_LINE_WAIT2: begin
          fstate <= F_LINE_CAP2; // one-cycle settle for registered DPRAM
        end
        F_LINE_CAP2: begin
          scrollx_eff <= (scrollx_base + vram_rd_data[8:0]) & 9'h1ff;
          // scrolly_eff latched in F_LINE_APPLY; world Y = fetch_row + scrolly_eff.
          vram_tile_y <= start_eff_row[8:4];
          subtile_row <= start_eff_row[3];
          row_in_8    <= start_eff_row[2:0];
          fstate      <= F_VRAM_ADDR_HI;
        end

        F_VRAM_ADDR_HI: begin
          // Snapshot world Y for HUD (start_eff_row = fetch_row_latched + scrolly_eff).
          dbg_eff_row_latched <= fetch_row_latched[8:0] + scrolly_eff;
          // X-scroll: eff_col is the world gfx-column (coarse scroll + fetch column);
          // fine_x is applied later when writing the framebuffer (F_PAL_WRITE).
          vram_tile_x    <= eff_col[5:1];
          subtile_col    <= eff_col[0];
          vram_word_addr <= ({7'h0, vram_tile_y} * 12'd32 + {7'h0, eff_col[5:1]}) << 1;
          vram_rd_addr   <= ({7'h0, vram_tile_y} * 12'd32 + {7'h0, eff_col[5:1]}) << 1;
          fstate         <= F_VRAM_ADDR_LO;
        end
        F_VRAM_ADDR_LO: begin
          vram_rd_addr <= vram_word_addr + 12'd1;
          fstate       <= F_VRAM_CAP_HI;
        end
        F_VRAM_CAP_HI: begin
          vram_hi <= vram_rd_data;
          fstate  <= F_VRAM_CAP_LO;
        end
        F_VRAM_CAP_LO: begin
          vram_lo    <= vram_rd_data;
          tile_color <= vram_hi[13:8]; // bits[29:24] of the 32-bit {hi,lo} tile word
          tile_pri   <= vram_hi[15:14]; // bits[31:30] of the 32-bit {hi,lo} tile word
          fstate     <= F_GFX_SETUP;
        end

        // 16x16 mode: gfx code = tile_code16*4 + sub-tile index (row-major 2x2:
        // TL=0,TR=1,BL=2,BR=3 -- first thing to check against real visual output).
        F_GFX_SETUP: begin
          gfx_code <= {2'h0, vram_lo} * 18'd4 + {16'h0, subtile_row, subtile_col};
          if (!dbg_captured) dbg_last_tile_word <= {vram_hi, vram_lo};
          fstate   <= F_GFX_ADDR;
        end
        F_GFX_ADDR: begin
          // gfx_code (18 bits, max 0x3FFFF) << 5 fits in 23 bits (max 0x7FFFE0). Not
          // masked to BG0's actual 512 KiB (0x4000 tiles) -- out-of-range tile codes
          // would currently read past BG0 into whatever follows in the CRAM block.
          // Harmless for this first pass (VRAM starts at all-zero -> tile code 0,
          // in-bounds) but worth real masking once real tile data is being written.
          gfx_addr_base <= GFX_LOCAL_BASE + ({5'h0, gfx_code} << 5) + {20'h0, row_in_8, 2'b00};
          fstate        <= F_GFX_REQ0;
        end

        F_GFX_REQ0: begin
          gfx_rd_req  <= 1'b1;
          gfx_rd_addr <= gfx_addr_base;
          dbg_gfx_req_count <= dbg_gfx_req_count + 16'd1;
          if (!dbg_captured) dbg_last_gfx_addr <= gfx_addr_base;
          if (gfx_col == 6'(WATCH_COL_A)) begin
            dbg_watch_visit_count_a <= dbg_watch_visit_count_a + 16'd1;
            if (watch_addr_valid_a && (gfx_addr_base != watch_prev_addr_a))
              dbg_watch_addr_changed_a <= dbg_watch_addr_changed_a + 16'd1;
            watch_prev_addr_a  <= gfx_addr_base;
            watch_addr_valid_a <= 1'b1;
          end
          if (gfx_col == 6'(WATCH_COL_B)) begin
            dbg_watch_visit_count_b <= dbg_watch_visit_count_b + 16'd1;
            if (watch_addr_valid_b && (gfx_addr_base != watch_prev_addr_b))
              dbg_watch_addr_changed_b <= dbg_watch_addr_changed_b + 16'd1;
            watch_prev_addr_b  <= gfx_addr_base;
            watch_addr_valid_b <= 1'b1;
          end
          fstate      <= F_GFX_WAIT0;
        end
        F_GFX_WAIT0: begin
          if (gfx_rd_ack) begin
            px_byte0 <= gfx_rd_data[7:0];
            px_byte1 <= gfx_rd_data[15:8];
            dbg_gfx_ack_count <= dbg_gfx_ack_count + 16'd1;
            if (gfx_col == 6'(WATCH_COL_A)) begin
              if (watch_word_valid_a && (gfx_rd_data != watch_prev_word_a))
                dbg_watch_word_changed_a <= dbg_watch_word_changed_a + 16'd1;
              watch_prev_word_a  <= gfx_rd_data;
              watch_word_valid_a <= 1'b1;
            end
            if (gfx_col == 6'(WATCH_COL_B)) begin
              if (watch_word_valid_b && (gfx_rd_data != watch_prev_word_b))
                dbg_watch_word_changed_b <= dbg_watch_word_changed_b + 16'd1;
              watch_prev_word_b  <= gfx_rd_data;
              watch_word_valid_b <= 1'b1;
            end
            fstate   <= F_GFX_REQ1;
          end
        end
        F_GFX_REQ1: begin
          gfx_rd_req  <= 1'b1;
          gfx_rd_addr <= gfx_addr_base + 23'd2;
          dbg_gfx_req_count <= dbg_gfx_req_count + 16'd1;
          fstate      <= F_GFX_WAIT1;
        end
        F_GFX_WAIT1: begin
          if (gfx_rd_ack) begin
            px_byte2 <= gfx_rd_data[7:0];
            px_byte3 <= gfx_rd_data[15:8];
            dbg_gfx_ack_count <= dbg_gfx_ack_count + 16'd1;
            if (!dbg_captured)
              dbg_last_gfx_bytes <= {gfx_rd_data[7:0], gfx_rd_data[15:8], px_byte1, px_byte0};
            px_idx   <= 3'd0;
            fstate   <= F_PAL_ADDR;
          end
        end

        F_PAL_ADDR: begin
          // (tile_color + pal_bank*64) * 16 + pixel, matching MAME's get_banked_color
          // (color += bank*0x40) followed by the standard color*granularity+pen lookup
          // -- expressed directly in the 12-bit palette address domain as
          // tile_color*16 + pal_bank*1024 + pixel.
          pal_rd_addr <= {pal_bank_latched[1:0], tile_color, cur_nibble};
          fstate      <= F_PAL_RD;
        end
        F_PAL_RD: fstate <= F_PAL_WRITE; // one cycle for pal_rd_data to settle
        F_PAL_WRITE: begin
          // Fine X: write at screen_x into framebuffer row fetch_row_latched (FB mode)
          // or into the current scanline buffer (linebuf mode).
          if (screen_x_valid) begin
            if (USE_LINE_BUFFER)
              lb_waddr <= {7'h0, screen_x[8:0]};
            else
              lb_waddr <= 17'(fetch_row_latched) * 17'(H_ACT) + 17'(screen_x[8:0]);
            lb_wdata <= USE_LINE_BUFFER ? {tile_pri, packed_pix} : {2'b00, packed_pix};
            lb_we    <= 1'b1;
            dbg_heartbeat <= dbg_heartbeat + 16'd1;
            if (cur_nibble != 4'h0) dbg_opaque_count <= dbg_opaque_count + 16'd1;
          end
          if (!dbg_captured) begin
            dbg_last_pal_data <= pal_rd_data;
            dbg_fstate        <= fstate;
            dbg_captured      <= 1'b1;
          end
          fstate   <= F_NEXT_PIXEL;
        end

        F_NEXT_PIXEL: begin
          if (px_idx == 3'd7) fstate <= F_NEXT_COL;
          else begin
            px_idx <= px_idx + 3'd1;
            fstate <= F_PAL_ADDR;
          end
        end
        F_NEXT_COL: begin
          if (gfx_col == FETCH_COLS[5:0] - 6'd1) begin
            // Double-buffer commit: display now reads the just-completed bank.
            ready_bank <= wr_bank;
            ready_valid <= 1'b1;
            wr_bank    <= ~wr_bank;
            fstate     <= F_IDLE;
          end else begin
            gfx_col <= gfx_col + 6'd1;
            fstate  <= F_VRAM_ADDR_HI;
          end
        end

        default: fstate <= F_IDLE;
      endcase
    end
  end
endmodule
`default_nettype wire
