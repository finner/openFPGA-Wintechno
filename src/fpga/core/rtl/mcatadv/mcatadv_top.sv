// mcatadv_top.sv — Magical Cat Adventure (Wintechno LINDA) core, Phase-2 CPU bring-up.
//
// fx68k (68000) + mcatadv_mem (address decode/work RAM/stubs) + SDRAM-backed program
// ROM. No interrupts driven (vblank IRQ is the next increment), no Z80/tilemap/sprite/
// sound yet — see docs/BRINGUP.md. Debug taps expose the last-fetched program address
// so hardware bring-up can confirm the CPU is alive via the same bridge-readback
// pattern openFPGA-PocketWofl (Wolf-unit) established (dbg_pc).
`default_nettype none

module mcatadv_top (
  input  logic        clk,        // ~80 MHz placeholder (Wolf-unit PLL taps, reused)
  input  logic        rst,        // async-ish system reset, active high

  input  logic [15:0] p1_in,
  input  logic [15:0] p2_in,
  input  logic [15:0] dsw1_in,
  input  logic [15:0] dsw2_in,

  output logic [7:0]  soundlatch_data,
  output logic        soundlatch_wr,

  // Debug/bridge readback
  output logic [23:1] dbg_last_fetch_pc,
  output logic        dbg_cpu_alive,     // toggles on every completed fetch
  output logic [31:0] dbg_fetch_count,
  output logic [22:0] dbg_fetch_pc_min, dbg_fetch_pc_max,
  output logic [15:0] dbg_wdog_kick_count_o, dbg_wdog_fire_count_o,
  output logic         dbg_cpu_halted,   // live: fx68k's oHALTEDn asserted (double bus fault)
  output logic [31:0] dbg_total_bus_cycles, // live: increments on ANY completed bus cycle
  output logic [31:0] dbg_last_bus_info,    // live: {eRWn,FC2,FC1,FC0,eab,1'b0} of the last one
  // Boot-sequence trail: the first 6 program-fetch addresses, each latched once and
  // held (unlike dbg_last_fetch_pc, which keeps updating) -- shows exactly where a
  // derail happens instead of just where the CPU ended up stuck.
  // Slots 1-4 = the DATA read at the reset vector's 4 fixed addresses (0,2,4,6 --
  // already known, not diagnostically interesting) -- i.e. SSP-hi, SSP-lo, PC-hi,
  // PC-lo, zero-extended to 32 bits. Real prog.rom has SSP=0x00110000, PC=0x00000332
  // there; if the CPU derails right after, seeing wrong values here means the
  // SDRAM write/read path corrupted the data, not a control-flow bug. Slots 5-6 =
  // {eRWn,FC2,FC1,FC0,eab,1'b0} (address+function-code) for the first two bus
  // cycles AFTER the vector load, to see where execution actually goes.
  output logic [31:0] dbg_fetch1_info, dbg_fetch2_info, dbg_fetch3_info,
  output logic [31:0] dbg_fetch4_info, dbg_fetch5_info, dbg_fetch6_info,
  output logic [23:0] dbg_sdram_wr_count,

  // Sprite renderer debug (see u_sprite instantiation comment): is the double-buffer
  // copy engine completing cycles, is the scan ever finding a real entry, is any
  // pixel ever actually reaching the line buffer -- a real sprite (confirmed missing
  // by the user) still isn't showing up despite two already-fixed real bugs here.
  output logic [15:0] dbg_spr_copy_count, dbg_spr_entries_found, dbg_spr_heartbeat,
  output logic [15:0] dbg_spr_last_w0, dbg_spr_last_w1, dbg_spr_last_w2, dbg_spr_last_w3,
  // Round 2: entries_found confirmed real/climbing but heartbeat stayed 0 -- these
  // narrow down whether it's the row-range check, the column-range check, or the
  // calibration constants (global_x/y) themselves that are rejecting every entry.
  output logic [15:0] dbg_spr_row_match_count, dbg_spr_col_valid_count,
  output logic signed [16:0] dbg_spr_global_x, dbg_spr_global_y,
  output logic [15:0] dbg_spr_size_nonzero_count,
  output logic signed [16:0] dbg_spr_last_sized_y,
  output logic signed [16:0] dbg_spr_min_world_y, dbg_spr_max_world_y,
  output logic [15:0] dbg_spr_cap_drop_count,
  output logic [11:0] dbg_spr_active_count,
  output logic [23:0] dbg_spr_budget_skip_count,

  // SDRAM (Pocket-native word port; see rtl/sdram/sdram_stock.sv)
  inout  wire  [15:0] SDRAM_DQ,
  output logic [12:0] SDRAM_A,
  output logic [1:0]  SDRAM_BA,
  output logic        SDRAM_DQML,
  output logic        SDRAM_DQMH,
  output logic        SDRAM_nCS,
  output logic        SDRAM_nRAS,
  output logic        SDRAM_nCAS,
  output logic        SDRAM_nWE,
  output logic        SDRAM_CKE,
  input  logic        sdram_por,   // true power-on reset for the SDRAM subsystem (P0022-style)

  // Program ROM download (packed game.rom's PROG region only, this phase)
  input  logic         prog_dl_wr,
  input  logic [19:0]  prog_dl_addr,  // WORD address, 0x00000-0x7FFFF
  input  logic [15:0]  prog_dl_data,

  // Single-clk_sys-cycle pulse at the start of vblank (see core_top.sv) -- drives the
  // level-1 autovectored IRQ MAME's driver wires as irq1_line_hold.
  input  logic          vblank_pulse,
  // Single-clk_sys-cycle pulse at the true start of active video (vc==0, NOT the same
  // moment as vblank_pulse above) -- feeds the tile renderers' own line-counter resync
  // instead. See core_top.sv's frame_start_pulse comment: resetting that counter on
  // vblank_pulse (start of BLANKING) left it already offset by the blanking region's
  // line count by the time active video actually resumed.
  input  logic          frame_start_pulse,

  // Tilemap CRAM0 read port (BG0+BG1). Sprites use a dedicated CRAM1 port below --
  // hardware-confirmed that sharing one PSRAM chip with sprites corrupted tile0.
  output logic          gfx_rd_req,
  output logic [22:0]   gfx_rd_addr,
  input  logic [15:0]   gfx_rd_data,
  input  logic          gfx_rd_ack,

  // Sprite CRAM1 read port (dedicated; no tile arbitration)
  output logic          spr_gfx_rd_req,
  output logic [22:0]   spr_gfx_rd_addr,
  input  logic [15:0]   spr_gfx_rd_data,
  input  logic          spr_gfx_rd_ack,

  input  logic          clk_pix,
  input  logic          line_start_pulse,  // clk_sys-domain, see core_top.sv
  input  logic [9:0]    disp_col,
  input  logic [9:0]    disp_row,
  output logic [23:0]   disp_rgb,

  // Debug only: tile renderer bring-up (see mcatadv_tile_render.sv). Tile0 only --
  // already proven end-to-end; tile1 gets a minimal heartbeat only (see below).
  output logic [3:0]    dbg_tile_fstate,
  output logic [15:0]   dbg_tile_heartbeat,
  output logic [15:0]   dbg_tile0_opaque_count,
  output logic [15:0]   dbg_tile0_blackout_frame_count,
  output logic [15:0]   dbg_tile0_blackout_scrollx, dbg_tile0_blackout_scrolly,
  output logic [15:0]   dbg_tile0_watch_addr_changed_a, dbg_tile0_watch_word_changed_a,
  output logic [15:0]   dbg_tile0_watch_addr_changed_b, dbg_tile0_watch_word_changed_b,
  output logic [15:0]   dbg_tile0_watch_visit_count_a, dbg_tile0_watch_visit_count_b,
  output logic [9:0]    dbg_tile0_fetch_row_latched,
  output logic [8:0]    dbg_tile0_eff_row_latched,
  output logic          dbg_tile0_rowscroll_en_raw,
  output logic          dbg_tile0_rowselect_en_raw,
  output logic          dbg_tile0_rowscroll_en,
  output logic          dbg_tile0_rowselect_en,
  output logic          dbg_tile0_wr_bank, dbg_tile0_ready_bank,
  output logic [15:0]   dbg_tile_gfx_ack_count,
  output logic [15:0]   dbg_tile0_deadline_miss_count,
  output logic [31:0]   dbg_tile_last_word,
  output logic [22:0]   dbg_tile_last_addr,
  output logic [31:0]   dbg_tile_last_bytes,
  output logic [15:0]   dbg_tile_last_pal,
  output logic [15:0]   dbg_tile1_heartbeat,
  // tile1 heartbeat is a persistent, unchanging 0 (confirmed on real hardware) --
  // unlike tile0, which is proven working end-to-end. Since it's the exact same
  // module, the most likely explanation is tile1's fetch state machine hanging
  // waiting for something that never arrives (its own CRAM gfx-read ack being the
  // prime suspect, given F_GFX_WAIT0/WAIT1 are the only states that can block
  // forever) -- these pin down exactly where, instead of guessing a second time.
  output logic [3:0]    dbg_tile1_fstate,
  output logic [15:0]   dbg_tile1_gfx_ack_count,
  output logic [15:0]   dbg_tile1_gfx_req_count,
  output logic [15:0]   dbg_tile1_deadline_miss_count,
  // dbg_tile1_fstate above turned out uninformative (frozen at reset value 0, since
  // tile1 never reaches the one-time F_PAL_WRITE capture point) -- this is the
  // genuinely live version instead. See mcatadv_tile_render.sv's dbg_fstate_live
  // comment.
  output logic [3:0]    dbg_tile1_fstate_live
);

  // ---- fx68k clock enables: clk/4, matching the core's own fx68kTop reference ----
  logic [1:0] clk_div;
  always_ff @(posedge clk) clk_div <= clk_div + 1'b1;
  wire en_phi1 = (clk_div == 2'b11);
  wire en_phi2 = (clk_div == 2'b01);

  // ---- watchdog: real timeout + reset, not just a read stub -------------------------
  // MAME's own driver comments (src/mame/misc/mcatadv.cpp trivia): "Magical Cat
  // Adventure tests for 'MASICAL CAT ADVENTURE' in RAM on start-up and will write it
  // there if not found, expecting a reset" -- i.e. on a cold boot the game writes its
  // signature then deliberately stops kicking the watchdog and waits for the hardware
  // to reset it; the SECOND boot (after that reset) finds the signature already
  // present and proceeds normally. Confirmed on real hardware: fetch PC stayed
  // confined to 0x000-0x1B7 indefinitely (well below the 0x332 entry point) regardless
  // of vblank IRQ or soundlatch2 idle-value fixes -- exactly this "waiting for a reset
  // that never comes" signature, since mcatadv_wd_r() previously only returned MAME's
  // stub value with no actual timeout/reset side effect.
  // Was 22'h3FFFFF (~52ms at the real 80MHz clk_sys, not the 64MHz the old comment
  // assumed) -- too short. Real root cause, found once the boot stall itself (see
  // mcatadv_mem.sv's wr_commit fix) was resolved and the CPU could finally reach this
  // far: right after the RAM-signature check passes, real boot code runs a genuine
  // ROM checksum self-test (sums 3*65536 bytes in a tight loop at $56c-$58e) that
  // plausibly takes over 100ms of real bus cycles -- comfortably longer than the old
  // 52ms timeout. Confirmed on real hardware: pc_max stayed permanently pinned at
  // $580 (inside that exact checksum loop) no matter how long it ran, consistent with
  // the watchdog firing and resetting the CPU mid-checksum every single time, forever,
  // before it could ever complete. Real arcade watchdogs are typically hundreds of ms
  // specifically to tolerate this kind of lengthy legitimate self-test; 1s at 80MHz
  // (80,000,000 cycles, 27 bits) gives generous margin without making an actual crash
  // hang for long.
  localparam int WDOG_TIMEOUT = 27'd80_000_000;
  logic [26:0] wdog_counter;
  logic        wdog_fired;
  wire         wdog_kick;
  // Debug only: real hardware showed zero change in behavior even with a real
  // watchdog timeout/reset implemented -- these directly answer whether wdog_kick
  // ever pulses (is the game reading the watchdog register at all before getting
  // stuck?) and whether wdog_fired ever actually triggers (does the timeout logic
  // itself work?), rather than continuing to guess blind.
  logic [15:0] dbg_wdog_kick_count, dbg_wdog_fire_count;
  always_ff @(posedge clk) begin
    if (rst) begin
      wdog_counter <= 27'd0;
      wdog_fired   <= 1'b0;
      dbg_wdog_kick_count <= 16'd0;
      dbg_wdog_fire_count <= 16'd0;
    end else begin
      wdog_fired <= 1'b0;
      if (wdog_kick) begin
        wdog_counter <= 27'd0;
        dbg_wdog_kick_count <= dbg_wdog_kick_count + 16'd1;
      end else if (wdog_counter == WDOG_TIMEOUT) begin
        wdog_counter <= 27'd0;
        wdog_fired   <= 1'b1;
        dbg_wdog_fire_count <= dbg_wdog_fire_count + 16'd1;
      end else begin
        wdog_counter <= wdog_counter + 27'd1;
      end
    end
  end
  // Stretch the 1-cycle fire pulse into a real reset window (fx68k/mcatadv_mem both
  // expect reset held for more than a single cycle, same as the external rst path).
  logic [3:0] wdog_reset_stretch;
  always_ff @(posedge clk) begin
    if (rst) wdog_reset_stretch <= 4'd0;
    else if (wdog_fired) wdog_reset_stretch <= 4'hF;
    else if (wdog_reset_stretch != 4'd0) wdog_reset_stretch <= wdog_reset_stretch - 4'd1;
  end
  wire wdog_reset = (wdog_reset_stretch != 4'd0);
  assign dbg_wdog_kick_count_o = dbg_wdog_kick_count;
  assign dbg_wdog_fire_count_o = dbg_wdog_fire_count;

  // Combined reset every internal consumer uses instead of the raw external rst --
  // a watchdog-triggered reset is a real hardware reset, not just a CPU exception, so
  // the memory system and renderer need to restart cleanly too, same as external rst.
  wire sys_rst = rst | wdog_reset;

  logic pwr_up_d, ext_reset;
  always_ff @(posedge clk) pwr_up_d <= sys_rst;
  assign ext_reset = sys_rst | pwr_up_d;  // hold a cycle past release, fx68k wants pwrUp qualified

  // mcatadv_mem shares this directly rather than fx68k's oRESETn output -- both must
  // come out of reset together off the same external signal, not have the memory
  // system's release ordered behind the CPU's own internal reset-exception timing.
  wire mem_reset_n = ~sys_rst;

  wire [23:1] eab;
  wire [15:0] oEdb, iEdb;
  wire        eRWn, ASn, LDSn, UDSn, VMAn, E;
  wire        FC0, FC1, FC2, BGn, oRESETn, oHALTEDn;
  wire        DTACKn;

  // ---- vblank IRQ: level 1, autovectored (irq1_line_hold in MAME, no custom IRQ ack
  // callback -> standard autovector). No IRQ acknowledge cycle exists to detect from
  // FC/ASn until fx68k itself starts one, so this is the textbook 68000 pattern: hold
  // IPL0n low while an interrupt is pending, and combinationally assert VPAn whenever
  // the CPU signals an interrupt-acknowledge bus cycle (FC=111 with AS asserted) --
  // fx68k completes the whole autovector fetch internally from there (see fx68k.sv's
  // own Iac/Avia/Vpai handling), no DTACK or vector data needed from us.
  reg  irq1_pending;
  wire iack_cycle = FC2 & FC1 & FC0 & ~ASn;
  reg  iack_cycle_d;
  always_ff @(posedge clk) iack_cycle_d <= iack_cycle;
  wire iack_done = iack_cycle_d & ~iack_cycle;

  // Diagnostic ruled out: disabling vblank IRQ entirely made zero difference (fetch
  // PC range stayed identically 0x000-0x1B7), so the interrupt handler isn't the
  // trap -- re-enabled, something else in the main boot path is the real blocker.
  always_ff @(posedge clk) begin
    if (sys_rst) irq1_pending <= 1'b0;
    else if (iack_done) irq1_pending <= 1'b0;
    else if (vblank_pulse) irq1_pending <= 1'b1;
  end

  wire IPL0n = ~irq1_pending;
  wire VPAn  = ~iack_cycle;

  // Watchdog fires repeatedly (dbg_wdog_fire_count) yet the CPU always lands right
  // back at the same 0x1B7-ish spot, and it never reads the watchdog register at all
  // (dbg_wdog_kick_count stays 0) -- consistent with a genuine 68000 double bus fault
  // (a second exception while already handling one) HALTing the CPU immediately after
  // every reset, before it ever gets far enough to touch the watchdog. oHALTEDn is
  // fx68k's own signal for exactly this condition.
  assign dbg_cpu_halted = ~oHALTEDn;

  fx68k u_cpu (
    .clk(clk), .HALTn(1'b1),
    .extReset(ext_reset), .pwrUp(sys_rst),
    .enPhi1(en_phi1), .enPhi2(en_phi2),
    .eRWn(eRWn), .ASn(ASn), .LDSn(LDSn), .UDSn(UDSn),
    .E(E), .VMAn(VMAn),
    .FC0(FC0), .FC1(FC1), .FC2(FC2),
    .BGn(BGn),
    .oRESETn(oRESETn), .oHALTEDn(oHALTEDn),
    .DTACKn(DTACKn), .VPAn(VPAn),
    .BERRn(1'b1),
    .BRn(1'b1), .BGACKn(1'b1),
    .IPL0n(IPL0n), .IPL1n(1'b1), .IPL2n(1'b1),  // level 1 only
    .iEdb(iEdb), .oEdb(oEdb),
    .eab(eab)
  );

  // ---- SDRAM bridge: mcatadv_mem's held rd/addr -> stock controller's edge/ready ----
  wire [24:0] sd_addr_w;
  wire        sd_rd_w;
  wire [15:0] sd_dout_w;
  wire        sd_ack_w;
  wire        sdram_ready_w;

  wire [24:0] ctl_addr; wire [15:0] ctl_din, ctl_dout; wire [1:0] ctl_wtbt;
  wire        ctl_rd, ctl_we, ctl_ready;

  yunit_sdram_adapter u_sdadapt (
    .clk(clk), .rst(sdram_por),
    .sd_addr(sd_addr_w), .sd_din(16'h0), .sd_be(2'b11),
    .sd_rd(sd_rd_w), .sd_wr(1'b0),
    .sd_dout(sd_dout_w), .sd_ack(sd_ack_w), .sdram_ready(sdram_ready_w),
    .ctl_addr(ctl_addr), .ctl_din(ctl_din), .ctl_wtbt(ctl_wtbt),
    .ctl_rd(ctl_rd), .ctl_we(ctl_we), .ctl_dout(ctl_dout), .ctl_ready(ctl_ready)
  );

  // Program-ROM download shares the same SDRAM as the CPU's read path. This phase
  // only downloads PROG (see core_top.sv); the adapter's sd_wr is unused by the CPU
  // side, so route the loader's writes directly into the stock controller instead of
  // fighting the read-only adapter above -- simplest correct thing while there's a
  // single writer (the loader) and a single reader (the CPU), never concurrent because
  // the caller holds the CPU (and therefore mem_reset_n / mcatadv_mem's whole FSM) in
  // reset for the entire download, same invariant Wolf-unit relies on for its own
  // shared-SDRAM download path.
  // sdram_stock's addr is a BYTE address (addr[0]=0 for 16-bit access) -- prog_dl_addr
  // is a WORD index, so it needs the same word->byte left-shift the read side already
  // does (yunit_sdram_adapter.sv: ctl_addr <= {sd_addr[23:0],1'b0}). A prior version
  // passed prog_dl_addr straight through unshifted: since sdram_stock's row (addr[13:1])
  // and column (addr[22:14]) never look at addr[0], every consecutive pair of PROG
  // words collided on the same physical row (word N's write clobbered by word N+1's),
  // and unshifted addresses only spanned half the range the correctly-shifted read side
  // could reach -- root cause of the CPU reading 0xFFFF back at the reset vector.
  sdram_stock u_sdram (
    .init(sdram_por), .clk(clk),
    .addr(prog_dl_wr ? {5'b0, prog_dl_addr[18:0], 1'b0} : ctl_addr),
    .din(prog_dl_wr ? prog_dl_data : ctl_din),
    .wtbt(2'b11),
    .we(prog_dl_wr | ctl_we),
    .rd(ctl_rd & ~prog_dl_wr),
    .dout(ctl_dout), .ready(ctl_ready),
    .dbg_wr_count(dbg_sdram_wr_count),
    .SDRAM_DQ(SDRAM_DQ), .SDRAM_A(SDRAM_A), .SDRAM_BA(SDRAM_BA),
    .SDRAM_DQML(SDRAM_DQML), .SDRAM_DQMH(SDRAM_DQMH),
    .SDRAM_nCS(SDRAM_nCS), .SDRAM_nRAS(SDRAM_nRAS), .SDRAM_nCAS(SDRAM_nCAS),
    .SDRAM_nWE(SDRAM_nWE), .SDRAM_CKE(SDRAM_CKE)
  );

  // ---- memory map ----
  wire dbg_took_rom;
  wire [11:0] vram0_rd_addr_w, vram1_rd_addr_w, pal_rd_addr_w, pal1_rd_addr_w;
  wire [15:0] vram0_rd_data_w, vram1_rd_data_w, pal_rd_data_w, pal1_rd_data_w;
  wire [3:0]  vregs0_bank_w, vregs1_bank_w;
  wire [15:0] vregs0_scrollx_w, vregs0_scrolly_w, vregs1_scrollx_w, vregs1_scrolly_w;
  // mcatadv_mem.sv's sprite-related ports -- driven by u_sprite below (step 3/3 of
  // the incremental re-add; steps 1 and 2b confirmed the plumbing and arbiter alone
  // were both stable on real hardware first).
  wire [11:0] pal2_rd_addr_w;
  wire [15:0] pal2_rd_data_w;
  wire [13:0] spriteram_rd_addr_w;
  wire [15:0] spriteram_rd_data_w;
  wire [15:0] vidregs0_w, vidregs1_w, vidregs2_w;
  mcatadv_mem u_mem (
    .clk(clk), .reset_n(mem_reset_n),
    .eab(eab), .oEdb(oEdb), .iEdb(iEdb),
    .asn(ASn), .udsn(UDSn), .ldsn(LDSn), .rwn(eRWn), .dtackn(DTACKn),
    .iack(iack_cycle),
    .sd_addr(sd_addr_w), .sd_rd(sd_rd_w), .sd_dout(sd_dout_w),
    .sd_ack(sd_ack_w), .sdram_ready(sdram_ready_w),
    .p1_in(p1_in), .p2_in(p2_in), .dsw1_in(dsw1_in), .dsw2_in(dsw2_in),
    .soundlatch_data(soundlatch_data), .soundlatch_wr(soundlatch_wr),
    .dbg_took_rom(dbg_took_rom),
    .vram0_rd_addr(vram0_rd_addr_w), .vram0_rd_data(vram0_rd_data_w),
    .vram1_rd_addr(vram1_rd_addr_w), .vram1_rd_data(vram1_rd_data_w),
    .pal_rd_addr(pal_rd_addr_w), .pal_rd_data(pal_rd_data_w),
    .pal1_rd_addr(pal1_rd_addr_w), .pal1_rd_data(pal1_rd_data_w),
    .pal2_rd_addr(pal2_rd_addr_w), .pal2_rd_data(pal2_rd_data_w),
    .wdog_kick(wdog_kick),
    .vregs0_bank(vregs0_bank_w), .vregs1_bank(vregs1_bank_w),
    .vregs0_scrollx(vregs0_scrollx_w), .vregs0_scrolly(vregs0_scrolly_w),
    .vregs1_scrollx(vregs1_scrollx_w), .vregs1_scrolly(vregs1_scrolly_w),
    .spriteram_rd_addr(spriteram_rd_addr_w), .spriteram_rd_data(spriteram_rd_data_w),
    .vidregs0_out(vidregs0_w), .vidregs1_out(vidregs1_w), .vidregs2_out(vidregs2_w)
  );

  // ---- shared CRAM0 read-port arbiter between tile0 and tile1 only ----
  // Sprites moved to a dedicated CRAM1 controller (see spr_gfx_rd_* ports): a
  // hardware isolation test proved sprite traffic on the shared port caused tile0
  // blackout/corruption. Fast-path same-edge grant for the uncontended case; pending
  // latch only for mid-transaction collisions / same-cycle tile0-vs-tile1 races.
  wire        tile0_gfx_req, tile1_gfx_req;
  wire [22:0] tile0_gfx_addr, tile1_gfx_addr;
  logic       tile0_gfx_ack, tile1_gfx_ack;
  logic [15:0] tile0_gfx_data, tile1_gfx_data;

  logic        tile0_pend, tile1_pend;
  logic [22:0] tile0_addr_l, tile1_addr_l;
  logic        arb_busy;
  logic        arb_new_grant; // one-cycle pulse into mcatadv_cram_top.rd_req
  logic        arb_owner;     // 0=tile0, 1=tile1
  logic [22:0] arb_addr;

  wire win0 = tile0_pend || tile0_gfx_req;
  wire win1 = !win0 && (tile1_pend || tile1_gfx_req);

  always_ff @(posedge clk) begin
    if (sys_rst) begin
      tile0_pend <= 1'b0; tile1_pend <= 1'b0;
      arb_busy      <= 1'b0;
      arb_new_grant <= 1'b0;
    end else begin
      arb_new_grant <= 1'b0;

      if (arb_busy) begin
        if (tile0_gfx_req) begin tile0_pend <= 1'b1; tile0_addr_l <= tile0_gfx_addr; end
        if (tile1_gfx_req) begin tile1_pend <= 1'b1; tile1_addr_l <= tile1_gfx_addr; end
        if (gfx_rd_ack) arb_busy <= 1'b0;
      end else begin
        if (win0) begin
          arb_busy <= 1'b1; arb_owner <= 1'b0;
          arb_addr <= tile0_pend ? tile0_addr_l : tile0_gfx_addr;
          arb_new_grant <= 1'b1;
          tile0_pend <= 1'b0;
        end else if (win1) begin
          arb_busy <= 1'b1; arb_owner <= 1'b1;
          arb_addr <= tile1_pend ? tile1_addr_l : tile1_gfx_addr;
          arb_new_grant <= 1'b1;
          tile1_pend <= 1'b0;
        end

        if (!win0 && tile0_gfx_req) begin tile0_pend <= 1'b1; tile0_addr_l <= tile0_gfx_addr; end
        if (!win1 && tile1_gfx_req) begin tile1_pend <= 1'b1; tile1_addr_l <= tile1_gfx_addr; end
      end
    end
  end
  // Pulse (not level) -- level-held gfx_rd_req caused every-other-word corruption via
  // cram_top re-triggering on the stale busy cycle after ack. See prior comments /
  // mcatadv_cram_top.sv req_pending.
  assign gfx_rd_req      = arb_new_grant;
  assign gfx_rd_addr     = arb_addr;
  assign tile0_gfx_ack   = arb_busy && (arb_owner == 1'b0) && gfx_rd_ack;
  assign tile1_gfx_ack   = arb_busy && (arb_owner == 1'b1) && gfx_rd_ack;
  assign tile0_gfx_data  = gfx_rd_data;
  assign tile1_gfx_data  = gfx_rd_data;

  // ---- tilemap 0/1 renderers ----
  // BG local bases: packed BG starts at 0x620000; CRAM0 stores only BG0+BG1 rebased
  // to 0 (SPR lives on CRAM1). BG0 local=0, BG1 local=0x080000.
  wire [23:0] tile0_rgb, tile1_rgb;
  wire [1:0]  tile0_pri, tile1_pri;
  wire        tile0_opaque, tile1_opaque;
  mcatadv_tile_render #(.H_ACT(320), .V_ACT(224), .GFX_LOCAL_BASE(23'h000000),
                        .FORCE_GLOBAL_SCROLL(1'b1)) u_tile0 (
    .clk_sys(clk), .rst(sys_rst),
    .line_start_pulse(line_start_pulse), .vblank_pulse(frame_start_pulse),
    .vram_rd_addr(vram0_rd_addr_w), .vram_rd_data(vram0_rd_data_w),
    .pal_bank(vregs0_bank_w),
    .scroll_x_raw(vregs0_scrollx_w), .scroll_y_raw(vregs0_scrolly_w),
    .pal_rd_addr(pal_rd_addr_w), .pal_rd_data(pal_rd_data_w),
    .gfx_rd_req(tile0_gfx_req), .gfx_rd_addr(tile0_gfx_addr),
    .gfx_rd_data(tile0_gfx_data), .gfx_rd_ack(tile0_gfx_ack),
    .clk_pix(clk_pix), .disp_col(disp_col), .disp_row(disp_row),
    .disp_rgb(tile0_rgb), .disp_pri(tile0_pri), .disp_opaque(tile0_opaque),
    .dbg_fstate(dbg_tile_fstate), .dbg_heartbeat(dbg_tile_heartbeat),
    .dbg_opaque_count(dbg_tile0_opaque_count),
    .dbg_blackout_frame_count(dbg_tile0_blackout_frame_count),
    .dbg_blackout_scrollx(dbg_tile0_blackout_scrollx), .dbg_blackout_scrolly(dbg_tile0_blackout_scrolly),
    .dbg_gfx_ack_count(dbg_tile_gfx_ack_count), .dbg_last_tile_word(dbg_tile_last_word),
    .dbg_last_gfx_addr(dbg_tile_last_addr), .dbg_last_gfx_bytes(dbg_tile_last_bytes),
    .dbg_last_pal_data(dbg_tile_last_pal), .dbg_gfx_req_count(),
    .dbg_deadline_miss_count(dbg_tile0_deadline_miss_count),
    .dbg_watch_addr_changed_a(dbg_tile0_watch_addr_changed_a),
    .dbg_watch_word_changed_a(dbg_tile0_watch_word_changed_a),
    .dbg_watch_addr_changed_b(dbg_tile0_watch_addr_changed_b),
    .dbg_watch_word_changed_b(dbg_tile0_watch_word_changed_b),
    .dbg_watch_visit_count_a(dbg_tile0_watch_visit_count_a),
    .dbg_watch_visit_count_b(dbg_tile0_watch_visit_count_b),
    .dbg_fetch_row_latched(dbg_tile0_fetch_row_latched),
    .dbg_eff_row_latched(dbg_tile0_eff_row_latched),
    .dbg_rowscroll_en_raw(dbg_tile0_rowscroll_en_raw),
    .dbg_rowselect_en_raw(dbg_tile0_rowselect_en_raw),
    .dbg_rowscroll_en(dbg_tile0_rowscroll_en),
    .dbg_rowselect_en(dbg_tile0_rowselect_en),
    .dbg_wr_bank(dbg_tile0_wr_bank), .dbg_ready_bank(dbg_tile0_ready_bank)
  );

  // tile1 (BG1): line-buffer output. FORCE_GLOBAL_SCROLL=1 for now -- enabling lineram
  // (rowselect/rowscroll) on tile1 was confirmed to cause post-"Forest of Charms" black
  // screens via line-fetch deadline misses (extra lineram cycles on the shared CRAM0
  // path with tile0). Papyrus title panel needs lineram later; keep tile0 global-only.
  mcatadv_tile_render #(.H_ACT(320), .V_ACT(224), .GFX_LOCAL_BASE(23'h080000),
                        .USE_LINE_BUFFER(1'b1), .ENABLE_FETCH(1'b1),
                        .HALF_RATE_FETCH(1'b1), .FORCE_GLOBAL_SCROLL(1'b1)) u_tile1 (
    .clk_sys(clk), .rst(sys_rst),
    .line_start_pulse(line_start_pulse), .vblank_pulse(frame_start_pulse),
    .vram_rd_addr(vram1_rd_addr_w), .vram_rd_data(vram1_rd_data_w),
    .pal_bank(vregs1_bank_w),
    .scroll_x_raw(vregs1_scrollx_w), .scroll_y_raw(vregs1_scrolly_w),
    .pal_rd_addr(pal1_rd_addr_w), .pal_rd_data(pal1_rd_data_w),
    .gfx_rd_req(tile1_gfx_req), .gfx_rd_addr(tile1_gfx_addr),
    .gfx_rd_data(tile1_gfx_data), .gfx_rd_ack(tile1_gfx_ack),
    .clk_pix(clk_pix), .disp_col(disp_col), .disp_row(disp_row),
    .disp_rgb(tile1_rgb), .disp_pri(tile1_pri), .disp_opaque(tile1_opaque),
    .dbg_fstate(dbg_tile1_fstate), .dbg_heartbeat(dbg_tile1_heartbeat),
    .dbg_gfx_ack_count(dbg_tile1_gfx_ack_count),
    .dbg_gfx_req_count(dbg_tile1_gfx_req_count),
    .dbg_deadline_miss_count(dbg_tile1_deadline_miss_count), .dbg_last_tile_word(),
    .dbg_last_gfx_addr(), .dbg_last_gfx_bytes(),
    .dbg_last_pal_data(), .dbg_fstate_live(dbg_tile1_fstate_live),
    .dbg_watch_addr_changed_a(), .dbg_watch_word_changed_a(),
    .dbg_watch_addr_changed_b(), .dbg_watch_word_changed_b(),
    .dbg_watch_visit_count_a(), .dbg_watch_visit_count_b(),
    .dbg_fetch_row_latched(), .dbg_eff_row_latched(),
    .dbg_rowscroll_en_raw(), .dbg_rowselect_en_raw(),
    .dbg_rowscroll_en(), .dbg_rowselect_en(),
    .dbg_wr_bank(), .dbg_ready_bank(),
    .dbg_opaque_count(), .dbg_blackout_frame_count(),
    .dbg_blackout_scrollx(), .dbg_blackout_scrolly()
  );

  // ---- sprite renderer (dedicated CRAM1) ----
  wire [23:0] spr_rgb;
  wire        spr_opaque;
  mcatadv_sprite_render #(.H_ACT(320), .V_ACT(224), .GFX_LOCAL_BASE(23'h000000)) u_sprite (
    .clk_sys(clk), .rst(sys_rst),
    .line_start_pulse(line_start_pulse),
    .vblank_pulse(vblank_pulse),
    .frame_start_pulse(frame_start_pulse),
    .spriteram_rd_addr(spriteram_rd_addr_w), .spriteram_rd_data(spriteram_rd_data_w),
    .vidregs0_in(vidregs0_w), .vidregs1_in(vidregs1_w), .vidregs2_in(vidregs2_w),
    .gfx_rd_req(spr_gfx_rd_req), .gfx_rd_addr(spr_gfx_rd_addr),
    .gfx_rd_data(spr_gfx_rd_data), .gfx_rd_ack(spr_gfx_rd_ack),
    .pal_rd_addr(pal2_rd_addr_w), .pal_rd_data(pal2_rd_data_w),
    .clk_pix(clk_pix), .disp_col(disp_col), .disp_row(disp_row),
    .disp_rgb(spr_rgb), .disp_opaque(spr_opaque),
    .dbg_copy_count(dbg_spr_copy_count), .dbg_entries_found(dbg_spr_entries_found),
    .dbg_heartbeat(dbg_spr_heartbeat),
    .dbg_last_entry_w0(dbg_spr_last_w0), .dbg_last_entry_w1(dbg_spr_last_w1),
    .dbg_last_entry_w2(dbg_spr_last_w2), .dbg_last_entry_w3(dbg_spr_last_w3),
    .dbg_row_match_count(dbg_spr_row_match_count), .dbg_col_valid_count(dbg_spr_col_valid_count),
    .dbg_global_x(dbg_spr_global_x), .dbg_global_y(dbg_spr_global_y),
    .dbg_size_nonzero_count(dbg_spr_size_nonzero_count), .dbg_last_sized_y(dbg_spr_last_sized_y),
    .dbg_min_world_y(dbg_spr_min_world_y), .dbg_max_world_y(dbg_spr_max_world_y),
    .dbg_cap_drop_count(dbg_spr_cap_drop_count), .dbg_active_count(dbg_spr_active_count),
    .dbg_budget_skip_count(dbg_spr_budget_skip_count)
  );

  // Real priority compositing, matching MAME's screen_update() loop order: for each
  // priority level 0-3, tilemap0 is drawn then tilemap1 on top (painter's algorithm) --
  // so on an exact priority tie tile1 wins, and otherwise whichever tile has the
  // higher priority value wins, with pen-0 (transparent) pixels never drawn over
  // whatever's underneath. Sprites unconditionally win over the tile composite (v1
  // simplification -- see mcatadv_sprite_render.sv's header comment on why the exact
  // per-pixel tilemap-priority-vs-sprite comparison is deferred). Backdrop (all three
  // transparent) is black.
  wire [23:0] tile_composite_rgb =
    tile1_opaque && (tile0_pri <= tile1_pri || !tile0_opaque) ? tile1_rgb :
    tile0_opaque                                              ? tile0_rgb :
                                                                  24'h000000;
  assign disp_rgb = spr_opaque ? spr_rgb : tile_composite_rgb;

  // ---- debug: latch address on every completed program-space read fetch ----
  // 68000 function codes: FC2,FC1,FC0 = 010 (user program) or 110 (supervisor
  // program) -- i.e. FC1=1 & FC0=0, regardless of FC2. (NOT "FC0&FC1&~FC2", which
  // would match 011/111 -- undefined/CPU-space -- never actual program fetches.)
  wire fetch_done = ~ASn & ~DTACKn & eRWn & FC1 & ~FC0;
  reg  fetch_done_d;
  always_ff @(posedge clk) fetch_done_d <= fetch_done;
  wire fetch_pulse = fetch_done & ~fetch_done_d;

  // Broader trace: ANY completed bus cycle (not gated by FC/R-W), so the fetch1-6
  // history shows the CPU's real ground-truth bus sequence -- including the reset
  // SP/PC vector reads that should be function-code 101 (supervisor data), not the
  // 110 (supervisor program) `fetch_done` filters for. If those show up captured
  // as "fetches" it means the FC filter itself needs fixing, not the CPU.
  wire bus_done = ~ASn & ~DTACKn;
  reg  bus_done_d;
  always_ff @(posedge clk) bus_done_d <= bus_done;
  wire bus_pulse = bus_done & ~bus_done_d;
  reg [2:0] bus_evt_count;
  // Upper nibble disambiguates the read path for this captured value: bit17=sdram_ready
  // at capture time, bit16=dbg_took_rom (1=real SDRAM read via M_ROM, 0=M_FAST stub/RAM/IO
  // fallthrough). Wrong-but-real SDRAM data (nibble=2 or 3) means the write/download path
  // corrupted or lost the data; nibble=0/1 means mcatadv_mem never even took the ROM branch.
  wire [31:0] bus_data_info = {14'h0, sdram_ready_w, dbg_took_rom, iEdb};
  wire [31:0] bus_addr_info = {4'h0, eRWn, FC2, FC1, FC0, eab, 1'b0};

  // Live (not one-shot) "is the bus doing ANYTHING at all" trace -- pc_max stopping
  // dead at 0x36E could mean a true bus freeze (nothing completes, ever, after that
  // point) or just that whatever's happening next isn't a "program fetch" by
  // fetch_done's FC filter (e.g. a write, or a read the CPU itself doesn't classify
  // as FC1&~FC0). If dbg_total_bus_cycles keeps climbing past the point pc_max stops,
  // the bus is alive and dbg_last_bus_info shows what it's actually doing instead.
  always_ff @(posedge clk) begin
    if (sys_rst) begin
      dbg_total_bus_cycles <= 32'd0;
    end else if (bus_pulse) begin
      dbg_total_bus_cycles <= dbg_total_bus_cycles + 32'd1;
      dbg_last_bus_info    <= bus_addr_info;
    end
  end

  // Range of program-fetch addresses visited since reset -- if min/max stay close
  // together while fetch_count keeps climbing, that's a tight polling/spin loop at a
  // fixed PC range rather than genuine forward progress through the boot sequence.
  always_ff @(posedge clk) begin
    if (sys_rst) begin
      dbg_fetch_count <= 32'd0;
      dbg_cpu_alive   <= 1'b0;
      bus_evt_count   <= 3'd0;
      dbg_fetch_pc_min <= 23'h7FFFFF;
      dbg_fetch_pc_max <= 23'h0;
    end else if (fetch_pulse) begin
      dbg_last_fetch_pc <= eab;
      dbg_fetch_count   <= dbg_fetch_count + 32'd1;
      dbg_cpu_alive     <= ~dbg_cpu_alive;
      if (eab < dbg_fetch_pc_min) dbg_fetch_pc_min <= eab;
      if (eab > dbg_fetch_pc_max) dbg_fetch_pc_max <= eab;
    end
    if (!sys_rst && bus_pulse) begin
      case (bus_evt_count)
        3'd0: dbg_fetch1_info <= bus_data_info;  // SSP hi
        3'd1: dbg_fetch2_info <= bus_data_info;  // SSP lo
        3'd2: dbg_fetch3_info <= bus_data_info;  // PC hi
        3'd3: dbg_fetch4_info <= bus_data_info;  // PC lo
        3'd4: dbg_fetch5_info <= bus_addr_info;  // 1st post-vector bus cycle
        3'd5: dbg_fetch6_info <= bus_addr_info;  // 2nd post-vector bus cycle
        default: ; // held from here on
      endcase
      if (bus_evt_count != 3'd6) bus_evt_count <= bus_evt_count + 3'd1;
    end
  end

endmodule
`default_nettype wire
