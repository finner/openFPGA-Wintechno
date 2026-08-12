// mcatadv_sprite_render.sv — sprite renderer for Magical Cat Adventure, Phase 3.
//
// Real hardware behavior confirmed this session directly from MAME source
// (src/devices/video/tmap038.cpp doesn't cover sprites -- this is mcatadv.cpp's own
// mcatadv_state::draw_sprites(), a hand-rolled linear blitter, NOT tile-grid based
// like tmap038's tilemaps):
//
//   Spriteram: CPU-visible 0x700000-0x707FFF (16384 words), real hardware
//   double-buffers it (MAME: buffered_spriteram16_device, vblank_copy_rising) so the
//   CPU can write next frame's sprites while the just-latched snapshot is what
//   actually gets drawn. On TOP of that, the game itself further splits that 16384-
//   word snapshot into two 8192-word halves and picks which one is "active" via
//   vidregs[2] (the "spritebank" bit) -- two independent double-buffering layers.
//   mcatadv_top.sv's buffer-copy engine (see its comment) implements the first layer;
//   spr_half_sel below implements the second.
//
//   Sprite entry = 4 words, scanned back-to-front (highest address first) from the
//   active half, stopping at the first entry where source[3]==source[0] (blank/unused
//   -- real ROM fills unused entries this way, not a sentinel we invented):
//     word0: [15:14]=pri (0x8|these two bits), [13:8]=pen (6-bit palette group, NO
//            bank offset added for sprites -- unlike tilemaps), [7]=flipx, [6]=flipy
//     word1: tileno (16 bits)
//     word2: [15:12]=width/16, [9:0]=x (10-bit signed)
//     word3: [15:12]=height/16, [9:0]=y (10-bit signed)
//   Screen position = (x,y) + local (col,row) - (global_x,global_y), where
//   global_x/y = vidregs[0]/[1] - (0x184,0x1f1) (fixed calibration constants straight
//   from MAME). Source gfx is read in PLAIN linear raster order regardless of flip
//   (offset = tileno*256 + row*width + col, row/col NOT reversed) -- flip is achieved
//   purely by reversing which SCREEN position each linearly-read source pixel lands
//   on, which is what row_local/col_local below compute for a given real scanline.
//   4bpp packed 2-pixels/byte, but LOW nibble first (even offset), HIGH nibble second
//   (odd offset) -- opposite of tilemap gfx's packed-MSB-first convention, confirmed
//   from the real draw_sprites() nibble-select code.
//
//   Priority-vs-tilemap compositing simplification (v1): sprites always draw on top
//   of the tile0/tile1 composite. Real MAME compares against each tilemap's own
//   drawn priority value per pixel; getting that exactly right is deferred until
//   sprites are confirmed visible at all. Sprite-vs-sprite masking (MAME priline&0x10:
//   first opaque source pixel at a screen column blocks later sprites there) IS
//   implemented via last-writer-wins within each scanline (see S_PAL_WRITE).
//
//   Prescan-and-cache architecture: the full 2048-entry range is scanned exactly ONCE
//   per FRAME, during blanking (ample ~328900-cycle budget), not once per line. Real
//   MAME does NOT stop early on a blank entry -- it checks all 2048 every frame,
//   skipping (not breaking on) each blank one -- so there's no shortcut to avoid a
//   full scan if entries can be scattered anywhere in the range. An earlier version of
//   this file capped the scan to the first 512 (highest-address) entries per LINE as a
//   real-time budget simplification; that was a real, confirmed bug, not just a
//   simplification -- it structurally could never reach entries below index 1536,
//   which is exactly where a real game's actual active sprites typically live (low
//   indices, with unused padding filling the high end) -- so it always found exactly
//   zero real sprites, confirmed via debug counters on real hardware. The prescan
//   writes whichever entries pass the w3!=w0 check into a small SPRITE_CAP-sized
//   cache (in discovery order, which is already highest-address/highest-priority
//   first); the per-scanline work then iterates only that small real list, which is
//   cheap enough to safely redo every line.
`default_nettype none

module mcatadv_sprite_render #(
  parameter int H_ACT = 320,
  parameter int V_ACT = 224,
  // Max concurrent active (non-blank) sprites cached per frame by the prescan below.
  // 256 was confirmed too small on real hardware: dbg_spr_active_count sat at
  // exactly 256 (the cap) every single frame with dbg_spr_cap_drop_count climbing
  // continuously, meaning the game genuinely has more than 256 non-blank entries
  // active at once and real ones (including the player character sprite -- never
  // once found visible on-screen while this was capped) were being silently dropped
  // every frame. Since the scan is highest-address-first, a saturated cache
  // systematically loses whatever's at the LOW-address end of the 2048-entry range,
  // not a random sample -- exactly why a fixed-index entry (like a player character
  // conventionally occupying a low, dedicated slot) could be missing 100% of the
  // time rather than just some of the time.
  //
  // First attempted the full 2048 (matching real MAME's own uncapped draw_sprites())
  // -- did fix the missing sprites (character + logo text both confirmed visible on
  // real hardware for the first time), but the ~8x BRAM jump pushed an already-
  // razor-thin timing margin (worst-case hold slack was already 0.14-0.36ns) down to
  // 0.091ns, and real hardware then showed a genuine regression: the watchdog firing
  // continuously (fire_count cycling through its full 16-bit range) causing repeated
  // full-system resets (black-screen-then-recover cycling) plus corrupted background
  // rendering consistent with real hold-time violations, not just cosmetic risk.
  // 512 was tried as a more conservative middle ground -- confirmed on real hardware
  // to fix the watchdog instability (fire_count stable at 0), but NOT enough
  // headroom: the character/logo went missing again, meaning the real concurrent
  // non-blank entry count is higher than 512. 1536: retain low-address player parts
  // (head) that 1024 drops during heavy gameplay -- life icons (high addr) stay OK.
  parameter int SPRITE_CAP = 1536,
  // CRAM offset of packed spr.rom within CRAM1 (SPR is alone on that chip, local 0).
  parameter logic [22:0] GFX_LOCAL_BASE = 23'h000000,
  // Bandwidth safety net: sprites own CRAM1. Cap still bounds pathological lists;
  // raised from 160 — with dedicated PSRAM, more reads/line fit and mid-line drops
  // (esp. tall/high sprites) are less likely.
  parameter int SPR_LINE_BUDGET = 240
) (
  input  logic         clk_sys,
  input  logic         rst,

  input  logic         line_start_pulse,   // clk_sys-domain, see core_top.sv
  // True vblank start (vc==V_ACT): spriteram double-buffer copy + spritebank latch.
  // Must NOT be the active-video frame_start -- copy needs the blanking budget.
  input  logic         vblank_pulse,
  // True active-video start (vc==0): fetch_line resync (same reason as tile render).
  input  logic         frame_start_pulse,

  // Live spriteram read port (mcatadv_mem.sv's u_spriteram renderer-side port) -- this
  // module's own buffer-copy engine uses it to snapshot the CPU-writable spriteram
  // into a stable display copy once per vblank.
  output logic [13:0]  spriteram_rd_addr,
  input  logic [15:0]  spriteram_rd_data,

  // Live vidregs (mcatadv_mem.sv). vidregs0/1 (global offset) used live, matching
  // MAME's m_vidregs->live() usage there; vidregs2 (spritebank) is latched at
  // vblank_pulse internally below, matching MAME's m_vidregs->buffer() usage for
  // that specific field.
  input  logic [15:0]  vidregs0_in, vidregs1_in, vidregs2_in,

  // CRAM gfx read port (shared arbiter in mcatadv_top.sv, same as tile0/tile1)
  output logic         gfx_rd_req,
  output logic [22:0]  gfx_rd_addr,
  input  logic [15:0]  gfx_rd_data,
  input  logic         gfx_rd_ack,

  // Dedicated palette read port (mcatadv_mem.sv's u_pal3 -- sprites need their own,
  // same reasoning as tile1 needing pal1/u_pal2: an M10K block only has 2 ports,
  // already spoken for by the CPU write port and one renderer read port each).
  output logic [11:0]  pal_rd_addr,
  input  logic [15:0]  pal_rd_data,

  // Pixel-clock-domain scanout, composited on top of tile0/tile1 in mcatadv_top.sv.
  input  logic         clk_pix,
  input  logic [9:0]   disp_col,
  input  logic [9:0]   disp_row,
  output logic [23:0]  disp_rgb,
  output logic         disp_opaque,

  // Debug only: two real bugs already found and fixed here (gfx_rd_addr/gfx_rd_req
  // timing, the CRAM arbiter's extra latency), yet a real sprite (a "demon" character
  // on the night-sky story screen, confirmed missing by the user) still never shows
  // up. Rather than guess a third time, these pin down exactly which stage is or
  // isn't happening: is the buffer-copy engine ever completing a cycle, is the scan
  // ever finding a real (non-skipped) entry at all, and is any pixel ever actually
  // reaching the line buffer write.
  output logic [15:0]  dbg_copy_count,     // increments once per completed double-buffer copy
  output logic [15:0]  dbg_entries_found,  // increments once per non-skipped (w3!=w0) entry seen
  output logic [15:0]  dbg_heartbeat,      // increments once per pixel actually written to linebuf
  output logic [15:0]  dbg_last_entry_w0, dbg_last_entry_w1,
  output logic [15:0]  dbg_last_entry_w2, dbg_last_entry_w3,

  // Round 2: entries_found is real and climbing (prescan fix confirmed working) but
  // heartbeat is a hard zero -- these narrow down exactly which check is rejecting
  // every single found entry before any pixel ever lands.
  output logic [15:0]  dbg_row_match_count, // S_ROW_CALC passed (row in [0,height))
  output logic [15:0]  dbg_col_valid_count, // S_PAL_WRITE reached with drawx_valid=1
  output logic signed [16:0] dbg_global_x, dbg_global_y, // sanity-check the calibration math

  // Round 3: row_match_count/col_valid_count both stayed 0 even after the vsync fix
  // below -- splits S_ROW_CALC's single reject condition into "degenerate size
  // (w/h==0, likely uninitialized spriteram garbage)" vs "real size but y position
  // outside this scanline's rel_y range", and exposes the actual raw y field of the
  // last non-degenerate entry so it can be compared directly against fetch_line's
  // known 0..223 range.
  output logic [15:0]  dbg_size_nonzero_count, // S_ROW_CALC reached with w!=0 && h!=0
  output logic signed [16:0] dbg_last_sized_y,  // s_y of the last such entry

  // Round 3b: row_match_count/col_valid_count are STILL 0 even after the vsync fix
  // and confirming the range math against MAME's real draw_sprites() -- min/max of
  // world_y (s_y - global_y, the sprite's actual screen-space top row, independent of
  // which scanline is being drawn) across all real-sized entries THIS FRAME. Directly
  // answers: is any sprite ever positioned inside [0,V_ACT) at all, or are they all
  // genuinely parked off-screen right now (a legitimate game state, not a bug)?
  output logic signed [16:0] dbg_min_world_y, dbg_max_world_y,

  // Round 4: min_world_y==max_world_y==256 EVERY time sampled, in both attract mode
  // and now real gameplay with a moving, controllable character -- suspiciously
  // constant for genuinely different game states, pointing at the SPRITE_CAP=256
  // cache silently dropping real entries rather than at a decode bug. This counts
  // real (w3!=w0) entries found AFTER the cache was already full this frame (would
  // have been cached if there were room) -- if nonzero and large, the cache is
  // saturating every frame and systematically missing whatever's at the LOW-address
  // end of the 2048-entry range (scan order is highest-address-first), which is
  // exactly where a player character sprite conventionally lives.
  output logic [15:0] dbg_cap_drop_count,
  // Live (not cumulative) published count from the most recently finished prescan --
  // sitting at exactly SPRITE_CAP every frame is the direct confirmation of cache
  // saturation. Widened from 9 to 12 bits alongside SPRITE_CAP's own increase to
  // 2048 -- a 9-bit port would silently wrap and hide the real count above 511.
  output logic [11:0] dbg_active_count,
  // Cumulative count of columns skipped because SPR_LINE_BUDGET was already spent
  // for that scanline (see S_GFX_REQ) -- climbing confirms the throttle is actually
  // engaging (real demand exceeds the budget); a flat 0 would mean sprite content
  // this session never came close to needing it.
  output logic [23:0] dbg_budget_skip_count
);

  // ---- buffer-copy engine: live spriteram -> stable display copy, once per vblank --
  // 16384 words, 2 clk_sys cycles/word (issue address, capture registered read data
  // the next cycle) -- ~32768 cycles worst case, comfortably inside the ~328900-cycle
  // blanking budget (65 lines * ~5060 clk_sys cycles/line at 80MHz/8MHz pix clock).
  logic [13:0] copy_addr;
  logic        disp_we;
  logic [13:0] disp_waddr;
  logic [15:0] disp_wdata;
  logic [15:0] disp_cpu_rdata_unused;
  logic        copy_done_pulse; // one cycle, fires exactly when the copy fully finishes

  assign spriteram_rd_addr = copy_addr;

  typedef enum logic [1:0] {CP_IDLE, CP_ISSUE, CP_CAPTURE} copy_state_t;
  copy_state_t cpstate;
  always_ff @(posedge clk_sys) begin
    if (rst) begin
      cpstate <= CP_IDLE;
      disp_we <= 1'b0;
      dbg_copy_count  <= 16'd0;
      copy_done_pulse <= 1'b0;
    end else begin
      disp_we         <= 1'b0;
      copy_done_pulse <= 1'b0;
      case (cpstate)
        CP_IDLE: if (vblank_pulse) begin
          copy_addr <= 14'd0;
          cpstate   <= CP_ISSUE;
        end
        CP_ISSUE: cpstate <= CP_CAPTURE;
        CP_CAPTURE: begin
          disp_waddr <= copy_addr;
          disp_wdata <= spriteram_rd_data;
          disp_we    <= 1'b1;
          if (copy_addr == 14'd16383) begin
            cpstate         <= CP_IDLE;
            dbg_copy_count  <= dbg_copy_count + 16'd1;
            // Prescan below must wait for this: it reads u_spr_display, which this
            // exact write is still populating until this cycle.
            copy_done_pulse <= 1'b1;
          end else begin
            copy_addr <= copy_addr + 14'd1;
            cpstate   <= CP_ISSUE;
          end
        end
        default: cpstate <= CP_IDLE;
      endcase
    end
  end

  // Display (stable, vblank-latched) spriteram copy -- renderer-side read port below,
  // used by the scan engine. Full-element writes only (proven BRAM-inference
  // pattern), so both byte lanes always written together (we're copying whole words).
  logic [13:0] scan_rd_addr;
  logic [15:0] scan_rd_data;
  mcatadv_dpram #(.ADDR_BITS(14), .DEPTH(16384)) u_spr_display (
    .clk(clk_sys),
    .cpu_addr(disp_waddr), .cpu_wdata(disp_wdata),
    .cpu_we_hi(disp_we), .cpu_we_lo(disp_we),
    .cpu_rdata(disp_cpu_rdata_unused),
    .rd_addr(scan_rd_addr), .rd_data(scan_rd_data)
  );

  // ---- vidregs2 (spritebank) latched at vblank, matching MAME's buffer() semantics
  // for that one field; vidregs0/1 (global offset) used live per MAME's live() usage.
  logic [15:0] vidregs2_buffered;
  always_ff @(posedge clk_sys) begin
    if (rst) vidregs2_buffered <= 16'h0;
    else if (vblank_pulse) vidregs2_buffered <= vidregs2_in;
  end
  wire spr_half_sel = (vidregs2_buffered == 16'h0001);

  wire signed [16:0] global_x = {1'b0, vidregs0_in} - 17'sd388;  // 0x184
  wire signed [16:0] global_y = {1'b0, vidregs1_in} - 17'sd497;  // 0x1f1
  assign dbg_global_x = global_x;
  assign dbg_global_y = global_y;

  // ---- shadow display-line counter + 1-line sprite prefetch ----
  // Root cause of top-of-screen sprite clip: we used to START rendering row N at
  // the same instant row N began displaying. The linebuf only became ready later
  // (or never, if the scan overran and was preempted), so the top of the frame
  // showed a stale/empty sprite bank — heads/wasps vanishing near y=0.
  //
  // Fix: render row N during the previous line (and prefetch row 0 in late
  // blanking) so ready_bank is committed before that row's disp_col==0 latch.
  localparam int V_BLANK = (V_ACT == 224) ? 65 : 65; // V_FP+V_SYNC+V_BP for Pocket timing
  localparam int PREFETCH_AT = V_BLANK - 3;          // ~3 lines before vc==0

  logic [9:0] disp_line;       // last display row that started (0 after frame_start)
  logic [7:0] blank_line_cnt;  // line_starts since vblank_pulse

  // At line_start of display row D, kick render of D+1 (already finished D in the
  // previous period / blanking prefetch). Prefetch D=0 in late blanking.
  wire [9:0] display_row_now = frame_start_pulse ? 10'd0 : (disp_line + 10'd1);
  wire        prefetch_kick  = line_start_pulse && (blank_line_cnt == PREFETCH_AT[7:0]);
  wire [9:0]  fetch_row      = prefetch_kick ? 10'd0 : (display_row_now + 10'd1);
  wire        kick_now       =
      prefetch_kick ||
      (line_start_pulse && (fetch_row < V_ACT[9:0]));

  always_ff @(posedge clk_sys) begin
    if (rst) begin
      disp_line      <= 10'd0;
      blank_line_cnt <= 8'd0;
    end else if (vblank_pulse) begin
      blank_line_cnt <= 8'd0;
    end else if (line_start_pulse) begin
      if (frame_start_pulse)
        disp_line <= 10'd0;
      else if (disp_line < V_ACT[9:0])
        disp_line <= disp_line + 10'd1;

      if (blank_line_cnt != 8'hFF)
        blank_line_cnt <= blank_line_cnt + 8'd1;
    end
  end

  // ---- line buffer (double-buffered, same commit model as tile1 USE_LINE_BUFFER)
  // clk_sys renders into wr_bank; when a scanline fetch finishes, ready_bank is
  // set to that bank so clk_pix only ever reads a completed line. The previous
  // disp_row[0]/fetch_line_next[0] parity scheme still had both domains touching
  // the same bank on the same scanline -> columns read before the fetch reached
  // them showed stale pixels ("CRT softness" on sprites).
  (* ramstyle = "no_rw_check" *) logic [24:0] linebuf0 [0:319];
  (* ramstyle = "no_rw_check" *) logic [24:0] linebuf1 [0:319];
  logic        wr_bank, ready_bank;
  logic        lb_we;
  logic [9:0]  lb_waddr;
  logic [24:0] lb_wdata;
  logic [9:0]  fetch_row_latched;
  always_ff @(posedge clk_sys) begin
    if (lb_we) begin
      if (wr_bank) linebuf1[lb_waddr] <= lb_wdata;
      else         linebuf0[lb_waddr] <= lb_wdata;
    end
  end
  logic ready_bank_pix, rb_meta, ready_bank_line;
  always_ff @(posedge clk_pix) begin
    rb_meta        <= ready_bank;
    ready_bank_pix <= rb_meta;
    // Latch bank once per scanline so a mid-line ready_bank toggle cannot tear the row.
    if (disp_col == 10'd0)
      ready_bank_line <= ready_bank_pix;
  end
  logic [24:0] disp_entry;
  always_ff @(posedge clk_pix) begin
    disp_entry <= ready_bank_line ? linebuf1[disp_col] : linebuf0[disp_col];
  end
  assign disp_opaque = disp_entry[24];
  assign disp_rgb    = disp_entry[23:0];

  // xGRB_555 -> 8-bit/channel RGB, same expansion as mcatadv_tile_render.
  wire [7:0] pal_r8 = {pal_rd_data[9:5],   pal_rd_data[9:7]};
  wire [7:0] pal_g8 = {pal_rd_data[14:10], pal_rd_data[14:12]};
  wire [7:0] pal_b8 = {pal_rd_data[4:0],   pal_rd_data[4:2]};

  // ---- prescan: runs once per frame (after the buffer copy finishes, using the
  // ample blanking budget), scans the FULL 2048-entry active-half range exactly like
  // real MAME does every frame (no early-out on a blank entry -- see header comment),
  // and caches whichever entries pass the w3!=w0 check into active_entry[] in
  // discovery order (already highest-address/highest-priority first). The per-line
  // work below then only ever iterates this small real list, not the raw 2048.
  (* ramstyle = "no_rw_check" *) logic [63:0] active_entry [0:SPRITE_CAP-1];
  logic [11:0] active_count;       // stable published count, used by the per-line work
  logic [11:0] active_count_next;  // being built by the prescan currently in progress
  assign dbg_active_count = active_count;

  typedef enum logic [2:0] {
    P_IDLE, P_ENTRY_ADDR, P_ENTRY_W0, P_ENTRY_W1, P_ENTRY_W2, P_ENTRY_W3, P_CHECK
  } pstate_t;
  pstate_t pstate;

  logic [11:0] pentry_idx;   // 0..2047, the FULL range (see header comment)
  logic [13:0] pentry_base;
  logic [15:0] pw0, pw1, pw2;
  logic        prescan_we;
  logic [11:0] prescan_waddr;
  logic [63:0] prescan_wdata;

  // Combinational decode of the word3 currently on scan_rd_data (P_CHECK cycle).
  wire signed [10:0] chk_y = $signed({scan_rd_data[9], scan_rd_data[9:0]});
  wire [7:0]         chk_h = {scan_rd_data[15:12], 4'h0};
  wire signed [16:0] chk_world_y = 17'(chk_y) - global_y;

  always_ff @(posedge clk_sys) begin
    if (prescan_we) active_entry[prescan_waddr] <= prescan_wdata;
  end

  always_ff @(posedge clk_sys) begin
    if (rst) begin
      pstate            <= P_IDLE;
      active_count      <= 12'd0;
      active_count_next <= 12'd0;
      prescan_we        <= 1'b0;
      dbg_entries_found <= 16'd0;
      dbg_cap_drop_count <= 16'd0;
    end else begin
      prescan_we <= 1'b0;
      unique case (pstate)
        P_IDLE: if (copy_done_pulse) begin
          pentry_idx        <= 12'd0;
          active_count_next <= 12'd0;
          pstate             <= P_ENTRY_ADDR;
        end
        P_ENTRY_ADDR: begin
          if (pentry_idx == 12'd2047) begin
            active_count <= active_count_next; // publish this frame's finished result
            pstate       <= P_IDLE;
          end else begin
            pentry_base  <= (spr_half_sel ? 14'd8192 : 14'd0)
                           + ((14'd2047 - {2'h0, pentry_idx}) << 2);
            scan_rd_addr <= (spr_half_sel ? 14'd8192 : 14'd0)
                           + ((14'd2047 - {2'h0, pentry_idx}) << 2);
            pstate <= P_ENTRY_W0;
          end
        end
        P_ENTRY_W0: begin
          scan_rd_addr <= pentry_base + 14'd1;
          pstate       <= P_ENTRY_W1;
        end
        P_ENTRY_W1: begin
          pw0          <= scan_rd_data;
          scan_rd_addr <= pentry_base + 14'd2;
          pstate       <= P_ENTRY_W2;
        end
        P_ENTRY_W2: begin
          pw1          <= scan_rd_data;
          scan_rd_addr <= pentry_base + 14'd3;
          pstate       <= P_ENTRY_W3;
        end
        P_ENTRY_W3: begin
          pw2    <= scan_rd_data;
          pstate <= P_CHECK;
        end
        P_CHECK: begin
          // Real ROM leaves unused entries with word3==word0 (MAME's own "hack" check
          // -- not a convention we invented). Cap silently drops any further entries
          // once SPRITE_CAP real ones are already cached (lowest-priority/lowest-
          // address ones, since discovery order is highest-address first).
          //
          // Also skip vertically off-screen sprites (top >= V_ACT or bottom <= 0).
          // Caching those only burns per-line scan time and was a major cause of
          // missing the line deadline for high-Y (top-of-screen) sprites.
          if (scan_rd_data != pw0
              && active_count_next != SPRITE_CAP[11:0]
              && chk_h != 8'h0
              && chk_world_y < 17'(V_ACT)
              && (chk_world_y + 17'(chk_h)) > 17'sd0) begin
            prescan_we        <= 1'b1;
            prescan_waddr     <= active_count_next;
            prescan_wdata     <= {pw0, pw1, pw2, scan_rd_data};
            active_count_next <= active_count_next + 12'd1;
            dbg_entries_found <= dbg_entries_found + 16'd1;
            dbg_last_entry_w0 <= pw0;
            dbg_last_entry_w1 <= pw1;
            dbg_last_entry_w2 <= pw2;
            dbg_last_entry_w3 <= scan_rd_data;
          end else if (scan_rd_data != pw0 && active_count_next == SPRITE_CAP[11:0]) begin
            // Real (non-blank) entry found, but the cache was already full this
            // frame -- silently dropped by the line above. See dbg_cap_drop_count
            // port comment.
            dbg_cap_drop_count <= dbg_cap_drop_count + 16'd1;
          end
          pentry_idx <= pentry_idx + 12'd1;
          pstate     <= P_ENTRY_ADDR;
        end
        default: pstate <= P_IDLE;
      endcase
    end
  end

  // Registered read of the cache, same 1-cycle-latency pattern as linebuf/disp_entry
  // above -- entry_idx just needs to have been stable for one cycle before whatever
  // reads entry_rdata.
  logic [11:0] entry_idx;   // 0..active_count-1
  logic [63:0] entry_rdata;
  always_ff @(posedge clk_sys) begin
    entry_rdata <= active_entry[entry_idx];
  end
  // Plain continuous aliases -- keeps the field-extraction code below identical to
  // the original per-word-register version, no manual bit-slice reindexing needed.
  wire [15:0] w0 = entry_rdata[63:48];
  wire [15:0] w1 = entry_rdata[47:32];
  wire [15:0] w2 = entry_rdata[31:16];
  wire [15:0] w3 = entry_rdata[15:0];

  typedef enum logic [3:0] {
    S_IDLE, S_CLEAR_MASK,
    S_ENTRY_FETCH, S_DECODE, S_ROW_CALC, S_GFX_REQ, S_GFX_WAIT, S_PAL_ADDR, S_PAL_RD, S_PAL_WRITE,
    S_NEXT_COL, S_NEXT_ENTRY
  } sstate_t;
  sstate_t sstate;

  // Decoded per-entry fields
  logic [5:0]  s_pen;
  logic        s_flipx, s_flipy;
  logic [15:0] s_tileno;
  logic signed [10:0] s_x, s_y;
  logic [7:0]  s_width, s_height;   // up to 15*16=240

  // Per-line-match working registers
  logic [7:0]  s_row;            // which source row this scanline maps to
  logic [8:0]  col;              // 0..width-1
  logic [9:0]  drawxpos;          // properly registered, persists to S_PAL_WRITE
  logic        drawx_valid;       // ditto -- drawxpos_v's sign/range info doesn't
                                   // survive truncation into the unsigned drawxpos
  logic [24:0] px_offset;        // tileno*256 + row*width + col (pixel units)
  logic [15:0] gfx_word;
  logic [3:0]  px_nibble;
  logic [8:0]  mask_clear_idx;
  logic [7:0]  line_cram_reads;   // see SPR_LINE_BUDGET above

  // Purely combinational per-cycle recomputation (based on already-registered values
  // from previous cycles) -- avoids mixing blocking assignment into the clocked
  // process below for values that are only ever needed same-cycle.
  // rel_y: fetch_line - (s_y - global_y), wide enough for any realistic vidregs
  // offset without overflow risk.
  //
  wire signed [19:0] rel_y    = 20'(signed'({10'h0, fetch_row_latched})) - (20'(s_y) - 20'(global_y));
  wire signed [19:0] xcnt_v   = s_flipx ? (20'(s_width) - 20'sd1 - 20'(col)) : 20'(col);
  wire signed [19:0] drawxpos_v = (20'(s_x) + xcnt_v) - 20'(global_x);
  // world_y: sprite's top-row screen position, independent of the current scanline --
  // used only for the min/max debug counters below (round 3: pin down whether ANY
  // real-sized entry is ever positioned inside the visible range, or if they're all
  // parked off-screen at this point in the story sequence).
  wire signed [16:0] world_y = 17'(s_y) - global_y;

  // Selects the correct nibble from a WORD-aligned gfx_rd_data fetch. gfx_rd_addr
  // below requests the word covering px_offset's byte (px_offset>>1), rounded down to
  // an even/word-aligned address per mcatadv_cram_top.sv's rd_addr contract (bit0
  // ignored, always returns the full word) -- px_offset[1:0] then picks which of the
  // 4 nibbles within that word is the real one. An earlier version computed
  // gfx_rd_addr as px_offset>>1 directly (not rounded to even) and only ever read
  // nibble [3:0] or [15:12], silently returning the wrong word's wrong nibble for
  // every pixel whose byte offset was odd -- half of all pixels, real gfx corruption
  // (found via code review against MAME's actual draw_sprites(), not yet the cause of
  // the row_match_count==0 symptom, but needed for correct output once sprites show).
  wire [3:0] px_nibble_sel = px_offset[1]
    ? (px_offset[0] ? gfx_word[15:12] : gfx_word[11:8])
    : (px_offset[0] ? gfx_word[7:4]   : gfx_word[3:0]);

  always_ff @(posedge clk_sys) begin
    if (rst) begin
      sstate     <= S_IDLE;
      wr_bank    <= 1'b0;
      ready_bank <= 1'b0;
      lb_we      <= 1'b0;
      gfx_rd_req <= 1'b0;
      dbg_heartbeat       <= 16'd0;
      dbg_row_match_count <= 16'd0;
      dbg_col_valid_count <= 16'd0;
      dbg_size_nonzero_count <= 16'd0;
      dbg_last_sized_y       <= 17'sd0;
      dbg_budget_skip_count  <= 24'd0;
      line_cram_reads        <= 8'd0;
    end else begin
      lb_we      <= 1'b0;
      gfx_rd_req <= 1'b0;

      unique case (sstate)
        S_IDLE: begin
          // Kick off / preempt on every active line_start (same as tile_render).
          // Must use fetch_row (0 on frame_start), not the pre-edge fetch_line==224.
          if (kick_now) begin
            fetch_row_latched <= fetch_row;
            mask_clear_idx    <= 9'd0;
            line_cram_reads   <= 8'd0;
            sstate            <= S_CLEAR_MASK;
          end
        end

        S_CLEAR_MASK: begin
          // Stay locked to the display raster: if the previous line overrun, abandon
          // it and start the new row (incomplete sprite line beats permanent desync).
          if (kick_now) begin
            fetch_row_latched <= fetch_row;
            mask_clear_idx    <= 9'd0;
            line_cram_reads   <= 8'd0;
            // stay in S_CLEAR_MASK
          end else begin
            if (wr_bank)
              linebuf1[mask_clear_idx[8:0]] <= 25'h0;
            else
              linebuf0[mask_clear_idx[8:0]] <= 25'h0;
            if (mask_clear_idx == 9'd319) begin
              entry_idx <= 12'd0;
              sstate    <= S_ENTRY_FETCH;
            end else begin
              mask_clear_idx <= mask_clear_idx + 9'd1;
            end
          end
        end

        // active_count/active_entry[] are this frame's already-finished prescan
        // result (see above) -- entry_idx just indexes straight into the small real
        // list in discovery order (already highest-priority first), no address math
        // or CRAM-style multi-word read needed here anymore.
        S_ENTRY_FETCH: begin
          if (kick_now) begin
            fetch_row_latched <= fetch_row;
            mask_clear_idx    <= 9'd0;
            line_cram_reads   <= 8'd0;
            sstate            <= S_CLEAR_MASK;
          end else if (entry_idx == active_count) begin
            ready_bank <= wr_bank;
            wr_bank    <= ~wr_bank;
            sstate     <= S_IDLE;
          end else sstate <= S_DECODE; // entry_rdata settles from entry_idx this same edge
        end
        // No w3==w0 recheck needed here -- active_entry[] only ever contains entries
        // the prescan already confirmed real.
        S_DECODE: begin
          if (kick_now) begin
            fetch_row_latched <= fetch_row;
            mask_clear_idx    <= 9'd0;
            line_cram_reads   <= 8'd0;
            sstate            <= S_CLEAR_MASK;
          end else begin
            s_pen    <= w0[13:8];
            s_flipx  <= w0[7];
            s_flipy  <= w0[6];
            s_tileno <= w1;
            s_width  <= {w2[15:12], 4'h0};
            s_x      <= $signed({w2[9], w2[9:0]}); // sign-extend 10->11 bits
            s_height <= {w3[15:12], 4'h0};
            s_y      <= $signed({w3[9], w3[9:0]});
            sstate   <= S_ROW_CALC;
          end
        end

        // rel_y = fetch_line - (y-global_y); row = flipy ? height-1-rel_y : rel_y.
        S_ROW_CALC: begin
          if (kick_now) begin
            fetch_row_latched <= fetch_row;
            mask_clear_idx    <= 9'd0;
            line_cram_reads   <= 8'd0;
            sstate            <= S_CLEAR_MASK;
          end else if (s_height == 8'h0 || s_width == 8'h0) begin
            sstate <= S_NEXT_ENTRY;
          end else begin
            dbg_size_nonzero_count <= dbg_size_nonzero_count + 16'd1;
            dbg_last_sized_y       <= 17'(s_y);
            if (rel_y < 0 || rel_y >= 20'(s_height)) begin
              sstate <= S_NEXT_ENTRY;
            end else begin
              s_row  <= s_flipy ? (s_height - 1 - rel_y[7:0]) : rel_y[7:0];
              col    <= 9'd0;
              sstate <= S_GFX_REQ;
              dbg_row_match_count <= dbg_row_match_count + 16'd1;
            end
          end
        end

        S_GFX_REQ: begin
          if (kick_now) begin
            fetch_row_latched <= fetch_row;
            mask_clear_idx    <= 9'd0;
            line_cram_reads   <= 8'd0;
            sstate            <= S_CLEAR_MASK;
          end else if (line_cram_reads >= SPR_LINE_BUDGET[7:0]) begin
            // SPR_LINE_BUDGET gate: once this scanline has already issued the max
            // allowed CRAM reads, skip the fetch entirely for every remaining column
            // of every remaining entry this line (renders as transparent -- no worse
            // visually than genuinely reading pen==0, and bounds worst-case CRAM
            // contention with tile0/tile1 to a known constant instead of scaling with
            // however many/wide real sprites happen to be active this frame).
            dbg_budget_skip_count <= dbg_budget_skip_count + 24'd1;
            sstate <= S_NEXT_COL;
          end else begin
            line_cram_reads <= line_cram_reads + 8'd1;
            drawxpos    <= drawxpos_v[9:0];
            drawx_valid <= (drawxpos_v >= 20'sd0) && (drawxpos_v < 20'(H_ACT));
            px_offset   <= (25'(s_tileno) * 25'd256) + (25'(s_row) * 25'(s_width)) + 25'(col);
            // gfx_rd_req and gfx_rd_addr MUST be set together in this same state/cycle
            // -- the arbiter (mcatadv_top.sv) samples gfx_rd_addr combinationally at the
            // exact edge it sees gfx_rd_req pulse high, so setting the address a state
            // later (as an earlier version of this file did) meant the arbiter always
            // latched the previous fetch's stale address instead of this one's, silently
            // reading wrong/garbage CRAM data for every single sprite pixel. Matches
            // mcatadv_tile_render.sv's proven F_GFX_REQ0 pattern (same state, same edge).
            // Word-aligned byte address: px_offset is in NIBBLE units (4 nibbles/word),
            // so word_index = px_offset>>2, byte address = word_index*2. px_nibble_sel
            // above then picks the right one of the 4 nibbles from the fetched word.
            gfx_rd_addr <= GFX_LOCAL_BASE
                         + 23'(((25'(s_tileno) * 25'd256) + (25'(s_row) * 25'(s_width)) + 25'(col)) >> 2) * 23'd2;
            // Out-of-range X still needs the CRAM read issued (offset must keep
            // advancing in lockstep with col for every source pixel, flip or not) --
            // S_PAL_WRITE below is what actually discards it (via drawx_valid).
            gfx_rd_req  <= 1'b1;
            sstate      <= S_GFX_WAIT;
          end
        end
        S_GFX_WAIT: begin
          if (kick_now) begin
            fetch_row_latched <= fetch_row;
            mask_clear_idx    <= 9'd0;
            line_cram_reads   <= 8'd0;
            gfx_rd_req        <= 1'b0;
            sstate            <= S_CLEAR_MASK;
          end else if (gfx_rd_ack) begin
            gfx_word <= gfx_rd_data;
            sstate   <= S_PAL_ADDR;
          end
        end
        S_PAL_ADDR: begin
          if (kick_now) begin
            fetch_row_latched <= fetch_row;
            mask_clear_idx    <= 9'd0;
            line_cram_reads   <= 8'd0;
            sstate            <= S_CLEAR_MASK;
          end else begin
            px_nibble   <= px_nibble_sel;
            pal_rd_addr <= {s_pen, 4'h0} + {8'h0, px_nibble_sel};
            sstate      <= S_PAL_RD;
          end
        end
        S_PAL_RD: begin
          if (kick_now) begin
            fetch_row_latched <= fetch_row;
            mask_clear_idx    <= 9'd0;
            line_cram_reads   <= 8'd0;
            sstate            <= S_CLEAR_MASK;
          end else sstate <= S_PAL_WRITE; // one cycle for pal_rd_data to settle
        end
        S_PAL_WRITE: begin
          if (kick_now) begin
            fetch_row_latched <= fetch_row;
            mask_clear_idx    <= 9'd0;
            line_cram_reads   <= 8'd0;
            sstate            <= S_CLEAR_MASK;
          end else begin
            if (drawx_valid) dbg_col_valid_count <= dbg_col_valid_count + 16'd1;
            if (drawx_valid && px_nibble != 4'h0) begin
              lb_waddr <= drawxpos;
              lb_wdata <= {1'b1, pal_r8, pal_g8, pal_b8};
              lb_we    <= 1'b1;
              dbg_heartbeat <= dbg_heartbeat + 16'd1;
            end
            sstate <= S_NEXT_COL;
          end
        end

        S_NEXT_COL: begin
          if (kick_now) begin
            fetch_row_latched <= fetch_row;
            mask_clear_idx    <= 9'd0;
            line_cram_reads   <= 8'd0;
            sstate            <= S_CLEAR_MASK;
          end else if ({1'h0, col} == {1'h0, s_width} - 9'd1) sstate <= S_NEXT_ENTRY;
          else begin
            col    <= col + 9'd1;
            sstate <= S_GFX_REQ;
          end
        end

        S_NEXT_ENTRY: begin
          if (kick_now) begin
            fetch_row_latched <= fetch_row;
            mask_clear_idx    <= 9'd0;
            line_cram_reads   <= 8'd0;
            sstate            <= S_CLEAR_MASK;
          end else begin
            entry_idx <= entry_idx + 12'd1;
            sstate    <= S_ENTRY_FETCH;
          end
        end

        default: sstate <= S_IDLE;
      endcase
    end
  end

  // min/max world_y across all real-sized entries, republished fresh each frame (see
  // dbg_min_world_y/dbg_max_world_y port comment above).
  always_ff @(posedge clk_sys) begin
    if (rst) begin
      dbg_min_world_y <= 17'sd16383;
      dbg_max_world_y <= -17'sd16384;
    end else if (vblank_pulse) begin
      dbg_min_world_y <= 17'sd16383;
      dbg_max_world_y <= -17'sd16384;
    end else if (sstate == S_ROW_CALC && s_height != 8'h0 && s_width != 8'h0) begin
      if (world_y < dbg_min_world_y) dbg_min_world_y <= world_y;
      if (world_y > dbg_max_world_y) dbg_max_world_y <= world_y;
    end
  end

endmodule
`default_nettype wire
