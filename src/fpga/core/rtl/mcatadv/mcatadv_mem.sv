// mcatadv_mem.sv — 68000 main-bus memory map for Magical Cat Adventure (Wintechno LINDA).
//
// Phase-2 bring-up scope: decode MAME's main_map (src/mame/misc/mcatadv.cpp) closely
// enough that the CPU can fetch/execute real code without hanging. ROM is external
// (via SDRAM, one packed game.rom download — see docs/MEMORY_MAP.md); work RAM is
// internal BRAM; P1/P2 inputs are real; DSW is fixed defaults; everything not yet
// built (tilemap vram/vregs, palette, spriteram, vidregs) is an open-bus stub that
// acks immediately with 0xFFFF so boot code touching those addresses doesn't stall
// the bus forever. Soundlatch write is captured (for the Z80 side, not wired yet);
// soundlatch2 read and the watchdog read are stubbed to fixed values.
//
// No interrupts are driven into the CPU yet (IPL tied inactive by the caller) —
// vblank-IRQ-driven attract-mode advancement is the increment after this one.
`default_nettype none

module mcatadv_mem (
  input  logic        clk,
  input  logic         reset_n,

  // fx68k bus (see fx68k.sv for exact semantics)
  input  logic [23:1]  eab,
  input  logic [15:0]  oEdb,
  output logic [15:0]  iEdb,
  input  logic         asn,
  input  logic         udsn,
  input  logic         ldsn,
  input  logic         rwn,
  output logic         dtackn,

  // High during an interrupt-acknowledge bus cycle (FC=111, AS asserted) -- these are
  // handled entirely at the top level via VPAn (autovector), not through this memory
  // map. Asserting both VPA and DTACK on the same cycle is an invalid 68000 bus
  // condition, so this FSM must not react to AS falling while iack is set.
  input  logic         iack,

  // SDRAM (word-addressed within the 0x80000-word / 1 MiB PROG region)
  output logic [24:0]  sd_addr,
  output logic         sd_rd,
  input  logic [15:0]  sd_dout,
  input  logic         sd_ack,
  input  logic         sdram_ready,

  // Inputs (already Pocket -> MAME-bit-order mapped by the caller)
  input  logic [15:0]  p1_in,
  input  logic [15:0]  p2_in,
  input  logic [15:0]  dsw1_in,
  input  logic [15:0]  dsw2_in,

  // Soundlatch write tap (Z80 side not wired this phase; captured so writes don't stall)
  output logic [7:0]   soundlatch_data,
  output logic         soundlatch_wr,

  // Debug only: which path produced the last completed iEdb value -- 1 = real SDRAM
  // read (M_ROM), 0 = stub/RAM/IO fallthrough (M_FAST). Lets the diag overlay tell a
  // genuine (if wrong) SDRAM read apart from the open-bus stub still firing.
  output logic         dbg_took_rom,

  // Tilemap 0 VRAM + palette RAM: the mcatadv_dpram instances live here (alongside
  // the CPU-facing write logic below); these ports are the RENDERER's independent
  // read side, driven by mcatadv_tile_render in mcatadv_top.sv.
  input  logic [11:0]  vram0_rd_addr,
  output logic [15:0]  vram0_rd_data,
  input  logic [11:0]  vram1_rd_addr,
  output logic [15:0]  vram1_rd_data,
  // Palette RAM is duplicated (u_pal/u_pal2 below, both driven by the same CPU
  // writes) so tile0 and tile1 each get their own dedicated read port -- both
  // tilemaps share the same palette per MAME's map, but a single M10K block only has
  // 2 physical ports (already spoken for: CPU read/write + one renderer read), so a
  // second copy is simpler than arbitrating one shared read port between two clients.
  input  logic [11:0]  pal_rd_addr,
  output logic [15:0]  pal_rd_data,
  input  logic [11:0]  pal1_rd_addr,
  output logic [15:0]  pal1_rd_data,
  // Third copy for the sprite renderer -- same palette RAM tilemaps read (mcatadv's
  // real hardware doesn't have a separate sprite palette), just its own read port.
  // Real MAME's draw_sprites() indexes it directly with (pen<<4)+pix, NO palette-bank
  // offset (unlike tilemaps' get_banked_color) -- confirmed from the real source.
  // INCREMENTAL RE-ADD 2026-08-09 step 1/3: this port + u_pal3 alone, unconnected in
  // mcatadv_top.sv, to isolate whether this specific BRAM addition (independent of the
  // sprite renderer, the arbiter, or anything actually reading from it) destabilizes
  // the previously-confirmed-stable tile0/tile1 output. See project memory for why.
  input  logic [11:0]  pal2_rd_addr,
  output logic [15:0]  pal2_rd_data,

  // Pulses once per completed watchdog-register read -- mcatadv_wd_r() in MAME's
  // driver has real side effects (watchdog_reset()) this stub never had. See
  // mcatadv_top.sv for the actual timeout/reset logic this feeds.
  output logic         wdog_kick,

  // Palette bank (real MAME: tilemap038_device::external() = vregs[2] & 0xf, applied
  // in mcatadv_state::get_banked_color as color += bank*0x40 before the palette
  // lookup). Confirmed via the real mcatadv.cpp/tmap038.h source this session -- our
  // renderer was missing this entirely, always reading bank 0's palette group
  // regardless of what the game actually selected, which reads as garbled/wrong colors
  // on otherwise-correctly-decoded tile pixel data.
  output logic [3:0]   vregs0_bank,
  output logic [3:0]   vregs1_bank,

  // Raw scroll registers (real MAME: tilemap038_device::scrollx()/scrolly() = each
  // layer's own vregs[0]/vregs[1] low 9 bits; mcatadv_state::draw_tilemap_part()
  // subtracts a fixed calibration constant -0x194/-0x1df before actually scrolling,
  // done in mcatadv_tile_render.sv itself since it's the same constant for both
  // layers). Real hardware/MAME's intro sequence scrolls this background -- our
  // renderer showed it static because these were captured but never consumed.
  output logic [15:0]  vregs0_scrollx, vregs0_scrolly,
  output logic [15:0]  vregs1_scrollx, vregs1_scrolly,

  // INCREMENTAL RE-ADD 2026-08-09 step 1/3 (see u_pal3/pal2_rd_addr comment above):
  // spriteram buffer-copy read port + raw vidregs words, unconnected in
  // mcatadv_top.sv for this step.
  input  logic [13:0]  spriteram_rd_addr,
  output logic [15:0]  spriteram_rd_data,
  output logic [15:0]  vidregs0_out, vidregs1_out, vidregs2_out
);

  // ---- address decode (word address; `eab` word N == MAME byte address 2*N) ----
  // Pre-computed word addresses (MAME byte address >> 1 -- verified numerically,
  // not derived in-RTL): P1=0x800000>>1, P2=0x800002>>1, DSW1=0xA00000>>1,
  // DSW2=0xA00002>>1, WDOG=0xB0001E>>1, SNDLT=0xC00000>>1.
  localparam [22:0] WA_P1    = 23'h400000;
  localparam [22:0] WA_P2    = 23'h400001;
  localparam [22:0] WA_DSW1  = 23'h500000;
  localparam [22:0] WA_DSW2  = 23'h500001;
  localparam [22:0] WA_WDOG  = 23'h58000F;
  localparam [22:0] WA_SNDLT = 23'h600000;

  wire [22:0] word_addr = eab;               // normalize to a plain 0-indexed handle
  wire [23:0] baddr     = {word_addr, 1'b0}; // byte address, for the ranged regions

  wire rom_sel   = (baddr[23:20] == 4'h0);   // 0x000000-0x0FFFFF
  wire ram_sel   = (baddr[23:16] == 8'h10);  // 0x100000-0x10FFFF
  wire p1_sel    = (word_addr == WA_P1);
  wire p2_sel    = (word_addr == WA_P2);
  wire dsw1_sel  = (word_addr == WA_DSW1);
  wire dsw2_sel  = (word_addr == WA_DSW2);
  wire wdog_sel  = (word_addr == WA_WDOG);
  wire sndlt_sel = (word_addr == WA_SNDLT);

  // Z80->68000 soundlatch2 lives at byte 0xC00001 (upper byte of word 0x600000).
  // MAME: map(0xc00001).r("soundlatch2"). With no Z80/YM2610 yet, stub an ack so
  // the main CPU does not hang polling forever after coin/start sound commands.
  logic [7:0]  soundlatch2_data;
  logic [12:0] soundlatch2_timer;

  // Tilemap 0/1 vregs (0x200000-0x200005 / 0x300000-0x300005, 3 words each) / vram
  // (0x400000-0x401FFF / 0x500000-0x501FFF, 4096 words each) / palette RAM
  // (0x600000-0x601FFF, 4096 words, shared by both tilemaps).
  wire vregs0_sel = (word_addr >= 23'h100000) && (word_addr <= 23'h100002); // 0x100000-0x100002
  wire vregs1_sel = (word_addr >= 23'h180000) && (word_addr <= 23'h180002); // 0x300000-0x300005
  wire vram0_sel  = (baddr[23:13] == 11'h200);  // byte 0x400000-0x401FFF
  wire vram1_sel  = (baddr[23:13] == 11'h280);  // byte 0x500000-0x501FFF
  wire pal_sel    = (baddr[23:13] == 11'h300);  // byte 0x600000-0x601FFF
  // Spriteram: 0x700000-0x70FFFF (32K words), CPU r/w storage only for now -- no
  // sprite renderer built yet, this just needs to hold whatever the CPU writes so the
  // real boot ROM's own RAM self-test (write a pattern to $700008, read it back
  // immediately, mask interrupts and wait for reset forever if it doesn't match) can
  // actually pass. Confirmed via cycle-accurate simulation: without this, that
  // self-test fails immediately (open-bus stub read never matches what was written)
  // and the CPU permanently traps here, needing a watchdog reset every single boot
  // with no way to ever get further.
  wire spriteram_sel = (baddr[23:16] == 8'h70); // byte 0x700000-0x70FFFF
  // vidregs: plain RAM, byte 0xB00000-0xB0000F (map(0xb00000,0xb0000f).ram()) -- real
  // hardware init writes global sprite X/Y offset (word 0/1) and other fields here
  // right after the RAM-signature check passes. Separate from the watchdog register
  // at byte 0xB0001E (word_addr WA_WDOG, already handled), not part of this 16-byte
  // block despite living in the same 0xB0xxxx page.
  wire vidregs_sel = (word_addr >= 23'h580000) && (word_addr <= 23'h580007); // 0xB00000-0xB0000F

  // ---- work RAM: 64 KiB (0x100000-0x10FFFF), byte-writable -------------------------
  // Two attempts at a single 16-bit byte-enabled array both failed to infer block RAM
  // (Quartus mapped 32768x16 to 524,288 discrete registers both times -- confirmed via
  // the Fitter's per-entity report, "Total RAM Blocks: 0/308"). Wolf-unit's own proven
  // pattern (rtl/wolf/wolf_mem.sv: `if (ram_awe) ram[ram_aa] <= ram_awd;`) only ever
  // does FULL-ELEMENT writes -- no bit/byte sub-range writes to an array element at
  // all. Mirroring that exactly: split into two 8-bit arrays (one per byte lane), each
  // written as a whole element, sidestepping byte-enable inference entirely.
  logic        ram_we;
  logic        ram_we_hi, ram_we_lo;
  logic [14:0] ram_addr;
  logic [7:0]  ram_wdata_hi, ram_wdata_lo;
  logic [7:0]  ram_rdata_hi, ram_rdata_lo;
  logic [15:0] ram_rdata;

  (* ramstyle = "no_rw_check" *) logic [7:0] work_ram_hi [0:32767];
  (* ramstyle = "no_rw_check" *) logic [7:0] work_ram_lo [0:32767];

  always_ff @(posedge clk) begin
    if (ram_we_hi) work_ram_hi[ram_addr] <= ram_wdata_hi;
    ram_rdata_hi <= work_ram_hi[ram_addr];
  end
  always_ff @(posedge clk) begin
    if (ram_we_lo) work_ram_lo[ram_addr] <= ram_wdata_lo;
    ram_rdata_lo <= work_ram_lo[ram_addr];
  end
  assign ram_rdata = {ram_rdata_hi, ram_rdata_lo};

  assign ram_addr     = word_addr[14:0];
  assign ram_wdata_hi = oEdb[15:8];
  assign ram_wdata_lo = oEdb[7:0];
  assign ram_we_hi    = ram_we && !udsn;
  assign ram_we_lo    = ram_we && !ldsn;

  // ---- tilemap 0/1 VRAM + palette RAM: CPU port here, renderer port exposed above ----
  logic        vram0_we, vram1_we, pal_we;
  logic [15:0] vram0_cpu_rdata, vram1_cpu_rdata, pal_cpu_rdata;

  mcatadv_dpram #(.ADDR_BITS(12), .DEPTH(4096)) u_vram0 (
    .clk(clk),
    .cpu_addr(word_addr[11:0]), .cpu_wdata(oEdb),
    .cpu_we_hi(vram0_we && !udsn), .cpu_we_lo(vram0_we && !ldsn),
    .cpu_rdata(vram0_cpu_rdata),
    .rd_addr(vram0_rd_addr), .rd_data(vram0_rd_data)
  );
  mcatadv_dpram #(.ADDR_BITS(12), .DEPTH(4096)) u_vram1 (
    .clk(clk),
    .cpu_addr(word_addr[11:0]), .cpu_wdata(oEdb),
    .cpu_we_hi(vram1_we && !udsn), .cpu_we_lo(vram1_we && !ldsn),
    .cpu_rdata(vram1_cpu_rdata),
    .rd_addr(vram1_rd_addr), .rd_data(vram1_rd_data)
  );
  mcatadv_dpram #(.ADDR_BITS(12), .DEPTH(4096)) u_pal (
    .clk(clk),
    .cpu_addr(word_addr[11:0]), .cpu_wdata(oEdb),
    .cpu_we_hi(pal_we && !udsn), .cpu_we_lo(pal_we && !ldsn),
    .cpu_rdata(pal_cpu_rdata),
    .rd_addr(pal_rd_addr), .rd_data(pal_rd_data)
  );
  // Second copy, same CPU writes, independent read port for tile1 (see port comment).
  mcatadv_dpram #(.ADDR_BITS(12), .DEPTH(4096)) u_pal2 (
    .clk(clk),
    .cpu_addr(word_addr[11:0]), .cpu_wdata(oEdb),
    .cpu_we_hi(pal_we && !udsn), .cpu_we_lo(pal_we && !ldsn),
    .cpu_rdata(),
    .rd_addr(pal1_rd_addr), .rd_data(pal1_rd_data)
  );
  // Third copy, same CPU writes, independent read port for the sprite renderer.
  // INCREMENTAL RE-ADD 2026-08-09 step 1/3 -- see pal2_rd_addr port comment.
  mcatadv_dpram #(.ADDR_BITS(12), .DEPTH(4096)) u_pal3 (
    .clk(clk),
    .cpu_addr(word_addr[11:0]), .cpu_wdata(oEdb),
    .cpu_we_hi(pal_we && !udsn), .cpu_we_lo(pal_we && !ldsn),
    .cpu_rdata(),
    .rd_addr(pal2_rd_addr), .rd_data(pal2_rd_data)
  );
  // Spriteram: CPU r/w port here; renderer-side read port re-exposed for the sprite
  // buffer-copy engine. INCREMENTAL RE-ADD 2026-08-09 step 1/3 -- see pal2_rd_addr
  // port comment; left unconnected in mcatadv_top.sv for this step.
  logic        spriteram_we;
  logic [15:0] spriteram_cpu_rdata;
  mcatadv_dpram #(.ADDR_BITS(15), .DEPTH(32768)) u_spriteram (
    .clk(clk),
    .cpu_addr(word_addr[14:0]), .cpu_wdata(oEdb),
    .cpu_we_hi(spriteram_we && !udsn), .cpu_we_lo(spriteram_we && !ldsn),
    .cpu_rdata(spriteram_cpu_rdata),
    .rd_addr({1'b0, spriteram_rd_addr}), .rd_data(spriteram_rd_data)
  );
  // wr_commit (defined below, near mstate) is a clean one-cycle pulse fired the
  // instant a write cycle's real data strobe appears -- see its comment for why this
  // replaced the old as_fall-gated version (that one never actually fired for a
  // write, so no CPU write to any of these regions ever landed; confirmed via cycle
  // simulation against the real prog.rom).
  assign vram0_we     = wr_commit && vram0_sel;
  assign vram1_we     = wr_commit && vram1_sel;
  assign pal_we       = wr_commit && pal_sel;
  assign spriteram_we = wr_commit && spriteram_sel;

  // Tilemap 0/1 vregs: scroll X / scroll Y+mode / layer ctrl -- captured, not yet
  // consumed by the (still scroll-less) renderers except for the palette bank below.
  logic [15:0] vregs0 [0:2];
  logic [15:0] vregs1 [0:2];
  logic        vregs0_we, vregs1_we;
  assign vregs0_we = wr_commit && vregs0_sel;
  assign vregs1_we = wr_commit && vregs1_sel;
  assign vregs0_bank = vregs0[2][3:0];
  assign vregs1_bank = vregs1[2][3:0];
  assign vregs0_scrollx = vregs0[0];
  assign vregs0_scrolly = vregs0[1];
  assign vregs1_scrollx = vregs1[0];
  assign vregs1_scrolly = vregs1[1];
  always_ff @(posedge clk) begin
    if (vregs1_we) begin
      if (!udsn) vregs1[word_addr[1:0]][15:8] <= oEdb[15:8];
      if (!ldsn) vregs1[word_addr[1:0]][7:0]  <= oEdb[7:0];
    end
  end
  always_ff @(posedge clk) begin
    if (vregs0_we) begin
      if (!udsn) vregs0[word_addr[1:0]][15:8] <= oEdb[15:8];
      if (!ldsn) vregs0[word_addr[1:0]][7:0]  <= oEdb[7:0];
    end
  end

  // vidregs: plain 8-word RAM block (see vidregs_sel above). Global sprite X/Y offset
  // (word 0/1) and other hardware-init fields the real boot sequence writes right
  // after the RAM-signature check passes.
  logic [15:0] vidregs [0:7];
  logic        vidregs_we;
  assign vidregs_we = wr_commit && vidregs_sel;
  // INCREMENTAL RE-ADD 2026-08-09 step 1/3 -- see pal2_rd_addr port comment.
  assign vidregs0_out = vidregs[0];
  assign vidregs1_out = vidregs[1];
  assign vidregs2_out = vidregs[2];
  always_ff @(posedge clk) begin
    if (vidregs_we) begin
      if (!udsn) vidregs[word_addr[2:0]][15:8] <= oEdb[15:8];
      if (!ldsn) vidregs[word_addr[2:0]][7:0]  <= oEdb[7:0];
    end
  end

  // ---- bus sequencer ----
  // M_WAIT_SDRAM: real bug found on hardware -- the original M_IDLE code required
  // sdram_ready at the EXACT cycle of the request, and silently fell through to the
  // M_FAST stub path (iEdb<=16'hFFFF) if it wasn't. Confirmed via the on-screen diag
  // overlay: every reset-vector read (SSP/PC, addresses 0/2/4/6) came back 0xFFFF
  // instead of real ROM data, sending the CPU to a masked 0xFFFFFFFF -> PC=0xFFFFFE
  // runaway on its very first fetch. This state holds the bus (dtackn stays high,
  // no fallthrough) until sdram_ready is actually true, then issues the real read.
  typedef enum logic [2:0] {M_IDLE, M_WAIT_SDRAM, M_ROM, M_FAST, M_WR_WAIT, M_HOLD} mstate_t;
  mstate_t mstate;

  logic asn_d;
  always_ff @(posedge clk) asn_d <= asn;
  wire as_fall = asn_d & ~asn;
  wire as_rise = ~asn_d & asn;

  // Real 68000 write cycles assert UDS/LDS (and drive real data) a cycle AFTER AS
  // falls -- unlike reads, which assert the data strobes together with AS. The write
  // path used to require the strobes already active at the as_fall edge, which never
  // happens, so no CPU write to any of RAM/VRAM/palette/vregs/vidregs ever landed
  // (confirmed via cycle simulation against the real prog.rom). M_WR_WAIT holds
  // the bus cycle open until the real strobe shows up; wr_commit is a clean one-cycle
  // pulse the instant it does (mstate leaves M_WR_WAIT that same edge), matching the
  // same single-pulse commit style the rest of this FSM already relies on -- avoids
  // gating the actual array writes on the raw AS pin for the whole bus cycle, which
  // would work in RTL simulation but risks real glitches synthesis doesn't model.
  wire wr_commit = (mstate == M_WR_WAIT) && (!udsn || !ldsn);

  assign ram_we = wr_commit && ram_sel;

  always_ff @(posedge clk) begin
    if (!reset_n) begin
      soundlatch2_data  <= 8'h00;
      soundlatch2_timer <= 13'd0;
    end else begin
      if (wr_commit && sndlt_sel)
        soundlatch2_timer <= 13'd4096; // ~50us @ 80MHz stub Z80 turnaround
      else if (soundlatch2_timer != 13'd0) begin
        soundlatch2_timer <= soundlatch2_timer - 13'd1;
        if (soundlatch2_timer == 13'd1)
          soundlatch2_data <= 8'h01;
      end
      if ((mstate == M_FAST) && rwn && sndlt_sel && !udsn)
        soundlatch2_data <= 8'h00;
    end
  end

  always_ff @(posedge clk) begin
    if (!reset_n) begin
      mstate  <= M_IDLE;
      dtackn  <= 1'b1;
      sd_rd   <= 1'b0;
      soundlatch_wr <= 1'b0;
      wdog_kick <= 1'b0;
    end else begin
      sd_rd <= 1'b0;
      soundlatch_wr <= 1'b0;
      wdog_kick <= 1'b0;

      case (mstate)
        M_IDLE: begin
          dtackn <= 1'b1;
          if (as_fall && !iack) begin
            if (rom_sel && rwn) begin
              // eab/word_addr stay valid through the whole bus cycle (AS stays
              // asserted), so it's safe to re-check sdram_ready here rather than
              // latching anything -- if it's not ready yet, just wait, don't fall
              // through to the stub.
              if (sdram_ready) begin
                sd_addr <= {6'b0, word_addr[18:0]}; // PROG occupies word 0 of the packed image
                sd_rd   <= 1'b1;
                mstate  <= M_ROM;
              end else begin
                mstate <= M_WAIT_SDRAM;
              end
            end else if (!rwn) begin
              // Write cycle to a non-ROM region: the data strobes (and oEdb) aren't
              // valid yet at this edge -- see wr_commit comment above. Wait for them.
              mstate <= M_WR_WAIT;
            end else begin
              // RAM/VRAM/etc reads happen via the dedicated blocks above (ram_rdata
              // etc. track their address continuously, no strobe-timing dependency).
              // Stub regions (everything unbuilt) just need to not stall the bus.
              mstate <= M_FAST;
            end
          end
        end

        M_WR_WAIT: if (wr_commit) begin
          // ram_we/vram0_we/.../vidregs_we (all gated on wr_commit) fire this same
          // cycle and commit the write. Soundlatch is a plain stub register, not one
          // of those dedicated write blocks, so it's captured here explicitly.
          if (sndlt_sel) begin
            soundlatch_data <= oEdb[7:0];
            soundlatch_wr   <= 1'b1;
          end
          mstate <= M_FAST;
        end

        M_WAIT_SDRAM: if (sdram_ready) begin
          sd_addr <= {6'b0, word_addr[18:0]};
          sd_rd   <= 1'b1;
          mstate  <= M_ROM;
        end

        M_ROM: if (sd_ack) begin
          iEdb         <= sd_dout;
          dbg_took_rom <= 1'b1;
          dtackn       <= 1'b0;
          mstate       <= M_HOLD;
        end

        M_FAST: begin
          if (rwn) begin
            if (ram_sel)        iEdb <= ram_rdata;
            else if (spriteram_sel) iEdb <= spriteram_cpu_rdata;
            else if (vram0_sel) iEdb <= vram0_cpu_rdata;
            else if (vram1_sel) iEdb <= vram1_cpu_rdata;
            else if (pal_sel)   iEdb <= pal_cpu_rdata;
            else if (vregs0_sel) iEdb <= vregs0[word_addr[1:0]];
            else if (vregs1_sel) iEdb <= vregs1[word_addr[1:0]];
            else if (vidregs_sel) iEdb <= vidregs[word_addr[2:0]];
            else if (p1_sel)    iEdb <= p1_in;
            else if (p2_sel)    iEdb <= p2_in;
            else if (dsw1_sel)  iEdb <= dsw1_in;
            else if (dsw2_sel)  iEdb <= dsw2_in;
            else if (wdog_sel) begin
              iEdb      <= 16'h0C00;  // matches MAME mcatadv_wd_r()'s return value
              wdog_kick <= 1'b1;      // ...and its real side effect: watchdog_reset()
            end
            // soundlatch2: upper byte of 0xC00000 word (byte addr 0xC00001).
            else if (sndlt_sel && !udsn) iEdb <= {soundlatch2_data, 8'h00};
            else if (sndlt_sel)          iEdb <= 16'h0000;
            else                iEdb <= 16'hFFFF;   // open-bus stub (video/palette/sprite, etc.)
          end
          dbg_took_rom <= 1'b0;
          dtackn       <= 1'b0;
          mstate       <= M_HOLD;
        end

        M_HOLD: if (as_rise) begin
          dtackn <= 1'b1;
          mstate <= M_IDLE;
        end
      endcase
    end
  end

endmodule
`default_nettype wire
