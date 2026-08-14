// mcatadv_cram_top.sv — PSRAM-backed gfx ROM store for Magical Cat Adventure.
//
// Instantiated twice in core_top.sv:
//   u_bg_cram  (CRAM0): packed BG0+BG1 [0x620000,0x9A0000) → local 0..0x37FFFF (3.5 MiB)
//                       + ADPCM @ local 0x380000 (1 MiB)
//   u_spr_cram (CRAM1): packed SPR      [0x120000,0x620000) → local 0..0x4FFFFF (5 MiB)
// Split onto two chips so tile and sprite fetch never share a physical PSRAM port
// (hardware-confirmed shared-port contention corrupted tile0).
//
// One write client (ROM download) and one read client share the single psram
// controller; they're never concurrent once download completes.
`default_nettype none

module mcatadv_cram_top #(
  // Must match clk_sys's REAL configured frequency exactly -- psram.sv converts its
  // real-world nanosecond-based PSRAM chip timing spec (setup/hold/pulse widths etc.)
  // into the correct clk-cycle counts using this parameter, so a mismatch here would
  // silently miscalculate every one of those wait-cycle counts. Raised from 64.0 to
  // 80.0 alongside the actual clk_sys PLL frequency bump -- see mf_pllbase_0002.v's
  // 2026-08-10 comment for why clk_sys was misconfigured at 64MHz this whole project.
  parameter real CLK_MHZ = 80.0
) (
  input  logic         clk,
  input  logic         rst,
  input  logic         cram_por,

  // Download write (byte-granular, local offset 0-based within the 8 MiB block)
  input  logic         dl_wr,
  input  logic [22:0]  dl_addr,
  input  logic [7:0]   dl_data,
  output logic         dl_ack,

  // GFX read port -- rd_addr is a BYTE address (must be even/word-aligned: bit0 is
  // ignored) but returns the FULL 16-bit word at that address, not one byte. Each
  // psram transaction costs ~25-30 clk_sys cycles regardless of whether 1 or 2 bytes
  // are extracted from it, so the tilemap/sprite renderer -- which needs scanline-rate
  // throughput -- gets both bytes per read instead of wasting half of each transaction.
  //
  // rd_req is a ONE-CYCLE PULSE from mcatadv_top.sv's arbiter (arb_new_grant), not a
  // level held for the whole transaction -- a real, confirmed bug: the arbiter's old
  // level-held gfx_rd_req (=arb_busy) stayed asserted for (at least) one extra cycle
  // after rd_ack fired (its own clear is a registered effect one cycle behind), and
  // this module's ST_IDLE re-evaluated on exactly that stale-but-still-high cycle,
  // spuriously re-triggering a duplicate read of the address it had JUST serviced.
  // By the time that spurious read finished, the arbiter had often already granted a
  // different client's genuinely new request, whose eventual rd_ack got the wrong
  // (stale, duplicate) data instead -- silently corrupting roughly every other gfx
  // word fetched. See req_pending below for why the pulse is latched rather than
  // required to line up with !ps_busy on the exact same cycle.
  input  logic         rd_req,
  input  logic [22:0]  rd_addr,
  output logic [15:0]  rd_data,
  output logic         rd_ack,

  output logic [23:0]  dbg_wr_count,
  // Debug only: local byte address of the most recently COMPLETED write. If writes
  // stop dead around 0x3FFFFF/0x400000 (the bit-22 bank/die-select boundary) rather
  // than reaching close to the true end of the range, that points at a bank-1-specific
  // failure rather than a generic every-other-write timing drop.
  output logic [22:0]  dbg_last_wr_addr,
  // Race detector, added 2026-08-11: the whole req_pending design (below) assumes
  // the arbiter never has more than ONE read request outstanding at a time (it only
  // issues a fresh rd_req pulse after the previous one's rd_ack came back) -- so
  // req_pending should NEVER already be 1 at the exact moment a new rd_req pulses.
  // If it ever does, req_pending_addr gets silently OVERWRITTEN with the new
  // request's address before the old one is serviced -- exactly the kind of silent
  // data misattribution that's caused three earlier real bugs in this arbiter/CRAM
  // handshake this session. Isolating the sprite renderer's real CRAM contention
  // (tying its arbiter request to 0) made the tile0 background corruption/blackout
  // disappear completely, so this counter specifically checks whether restoring
  // real 3-way arbitration exposes this exact invariant violation.
  output logic [15:0]  dbg_req_pending_overwrite_count,

  // CRAM0
  output logic [21:16] cram0_a,
  inout  wire  [15:0]  cram0_dq,
  input  logic         cram0_wait,
  output logic         cram0_clk,
  output logic         cram0_adv_n,
  output logic         cram0_cre,
  output logic         cram0_ce0_n,
  output logic         cram0_ce1_n,
  output logic         cram0_oe_n,
  output logic         cram0_we_n,
  output logic         cram0_ub_n,
  output logic         cram0_lb_n
);
  // ---- elastic write-request FIFO -------------------------------------------------
  // Real hardware evidence (Phase 3 bring-up): with dl_wr driven directly into the
  // single-pending-write-slot ST_IDLE accept below, gfx CRAM writes on real hardware
  // landed at exactly half the expected count (0x400000 of 0x800000), with the last
  // completed write reaching all the way to ~0x7FFFFE -- so this isn't a localized
  // failure, it's a genuine throughput mismatch: the APF bridge's data_loader delivers
  // 4 bytes in a quick burst (~1 every 8 clk_sys cycles) once per bridge word, but each
  // CRAM write's own real completion time doesn't comfortably keep pace cycle-for-cycle
  // with that burst. The AVERAGE rate is fine (bridge words arrive only every ~65
  // clk_sys cycles, plenty of idle time to drain 4 bytes at this controller's own
  // pace) -- it's specifically the BURST that outruns a single-pending-slot design.
  // A modest FIFO absorbs the burst and drains it during the idle gap; full-element
  // writes only (matches the proven work-RAM pattern from Phase 2 -- byte-enabled
  // sub-range writes to a wide array reliably failed to infer block RAM in this
  // toolchain, though this FIFO is small enough to just be flip-flops regardless).
  localparam int WRFIFO_DEPTH = 32;
  logic [30:0] wrfifo [0:WRFIFO_DEPTH-1];   // {addr[22:0], data[7:0]}
  logic [4:0]  wr_head, wr_tail;
  logic [5:0]  wr_fifo_count;
  wire         wrfifo_full  = (wr_fifo_count == 6'd32);
  wire         wrfifo_empty = (wr_fifo_count == 6'd0);
  wire         wrfifo_push  = dl_wr && !wrfifo_full;
  logic        wrfifo_pop;

  always_ff @(posedge clk) begin
    if (cram_por) begin
      wr_head <= 5'd0; wr_tail <= 5'd0; wr_fifo_count <= 6'd0;
    end else begin
      if (wrfifo_push) begin
        wrfifo[wr_tail] <= {dl_addr, dl_data};
        wr_tail <= wr_tail + 5'd1;
      end
      if (wrfifo_pop) wr_head <= wr_head + 5'd1;
      case ({wrfifo_push, wrfifo_pop})
        2'b10:   wr_fifo_count <= wr_fifo_count + 6'd1;
        2'b01:   wr_fifo_count <= wr_fifo_count - 6'd1;
        default: ; // 00: no change, 11: push and pop cancel out
      endcase
    end
  end

  logic        ps_busy, ps_ravail;
  logic [15:0] ps_dout;
  logic        ps_we, ps_re;
  logic        ps_bank;
  logic [21:0] ps_addr;
  logic [15:0] ps_din;
  logic        ps_wh, ps_wl;

  psram #(.CLOCK_SPEED(CLK_MHZ)) u_ps (
    .clk(clk), .bank_sel(ps_bank), .addr(ps_addr),
    .write_en(ps_we), .data_in(ps_din),
    .write_high_byte(ps_wh), .write_low_byte(ps_wl),
    .read_en(ps_re), .read_avail(ps_ravail), .data_out(ps_dout), .busy(ps_busy),
    .cram_a(cram0_a), .cram_dq(cram0_dq), .cram_wait(cram0_wait),
    .cram_clk(cram0_clk), .cram_adv_n(cram0_adv_n), .cram_cre(cram0_cre),
    .cram_ce0_n(cram0_ce0_n), .cram_ce1_n(cram0_ce1_n),
    .cram_oe_n(cram0_oe_n), .cram_we_n(cram0_we_n),
    .cram_ub_n(cram0_ub_n), .cram_lb_n(cram0_lb_n)
  );

  typedef enum logic [2:0] {ST_IDLE, ST_WR_ISSUE, ST_WR_WAIT, ST_RD_ISSUE, ST_RD_WAIT} state_t;
  state_t state;
  logic [22:0] cur_addr;
  logic [7:0]  cur_wdata;
  logic        wr_inflight, wr_saw_busy, rd_inflight, ravail_sticky;
  logic [7:0]  wait_cy;

  // Latches rd_req's one-cycle pulse (see port comment above) so acceptance doesn't
  // require rd_req and !ps_busy to land on the exact same cycle -- ps_busy can be
  // transiently high for reasons unrelated to this module's own state (the underlying
  // psram controller's own timing), and a bare unlatched pulse arriving during that
  // window would otherwise be silently lost forever instead of just waiting. Both the
  // "set" (on a new pulse) and "clear" (on actual consumption in ST_IDLE below) live
  // in the SAME always_ff block as the main state machine, to avoid a multi-driver
  // conflict across two separate blocks.
  logic        req_pending;
  logic [22:0] req_pending_addr;

  always_ff @(posedge clk) begin
    ps_we  <= 1'b0; ps_re  <= 1'b0;
    dl_ack <= 1'b0; rd_ack <= 1'b0;
    wrfifo_pop <= 1'b0;

    if (cram_por) begin
      state <= ST_IDLE;
      wr_inflight <= 1'b0; wr_saw_busy <= 1'b0;
      rd_inflight <= 1'b0; ravail_sticky <= 1'b0; wait_cy <= 8'd0;
      dbg_wr_count <= 24'd0;
      req_pending <= 1'b0;
      dbg_req_pending_overwrite_count <= 16'd0;
    end else begin
      if (ps_ravail) ravail_sticky <= 1'b1;
      if (rd_req) begin
        if (req_pending)
          dbg_req_pending_overwrite_count <= dbg_req_pending_overwrite_count + 16'd1;
        req_pending      <= 1'b1;
        req_pending_addr <= rd_addr;
      end

      unique case (state)
        ST_IDLE: begin
          wr_saw_busy <= 1'b0; ravail_sticky <= 1'b0; wait_cy <= 8'd0;
          if (!wrfifo_empty && !ps_busy) begin
            {cur_addr, cur_wdata} <= wrfifo[wr_head];
            wrfifo_pop <= 1'b1;
            state      <= ST_WR_ISSUE;
          end else if (!rst && req_pending && !ps_busy) begin
            cur_addr    <= req_pending_addr;
            req_pending <= 1'b0;
            state       <= ST_RD_ISSUE;
          end
        end

        ST_WR_ISSUE: begin
          ps_bank <= cur_addr[22];
          ps_addr <= cur_addr[21:1];
          ps_din  <= cur_addr[0] ? {cur_wdata, 8'h00} : {8'h00, cur_wdata};
          ps_wh   <= cur_addr[0];
          ps_wl   <= ~cur_addr[0];
          ps_we   <= 1'b1;
          wr_inflight <= 1'b1; wr_saw_busy <= 1'b0; wait_cy <= 8'd0;
          state <= ST_WR_WAIT;
        end

        ST_WR_WAIT: begin
          if (wait_cy != 8'hff) wait_cy <= wait_cy + 8'd1;
          if (ps_busy) wr_saw_busy <= 1'b1;
          if (wr_inflight && wr_saw_busy && !ps_busy && (wait_cy >= 8'd2)) begin
            wr_inflight <= 1'b0; wr_saw_busy <= 1'b0;
            dl_ack <= 1'b1;
            dbg_wr_count <= dbg_wr_count + 24'd1;
            dbg_last_wr_addr <= cur_addr;
            state <= ST_IDLE;
          end
        end

        ST_RD_ISSUE: begin
          ps_bank <= cur_addr[22];
          ps_addr <= cur_addr[21:1];
          ps_re   <= 1'b1;
          rd_inflight <= 1'b1; ravail_sticky <= 1'b0;
          state <= ST_RD_WAIT;
        end

        ST_RD_WAIT: begin
          if (rd_inflight && (ps_ravail || ravail_sticky)) begin
            rd_inflight <= 1'b0; ravail_sticky <= 1'b0;
            rd_data <= ps_dout;
            rd_ack  <= 1'b1;
            state <= ST_IDLE;
          end
        end

        default: state <= ST_IDLE;
      endcase
    end
  end
endmodule
`default_nettype wire
