// mcatadv_sound.sv — Z80 + YM2610 (jt10) for Magical Cat Adventure.
//
// MAME (mcatadv_sound_map / mcatadv_sound_io_map):
//   mem 0000-3FFF  ROM fixed
//   mem 4000-BFFF  ROM banked (32 KiB window @ F000 bank latch)
//   mem C000-DFFF  RAM 8 KiB
//   mem E000-E003  YM2610
//   IO  80         r: soundlatch   w: soundlatch2
//
// clk_ym = 8 MHz (clk_pix). Z80 CEN ÷2 → 4 MHz.
// Z80 program ROM: 64 KiB BRAM (16 KiB banks 0, 1, 2 and 4).
// CRAM0 sharing starved the Z80 and left FM silent; BRAM gives 1-cycle fetches.
`default_nettype none

module mcatadv_sound (
  input  logic         clk_sys,
  input  logic         clk_ym,
  input  logic         rst,

  input  logic [7:0]   soundlatch_data,
  input  logic         soundlatch_wr,       // one-cycle pulse, clk_sys
  input  logic         soundlatch2_rd,      // 68000 read of latch2, clk_sys

  output logic [7:0]   soundlatch2_data,
  output logic         soundlatch2_pending,

  // Download fill (clk_sys): byte offset within soundcpu image
  input  logic         z80_dl_wr,
  input  logic [16:0]  z80_dl_addr,
  input  logic [7:0]   z80_dl_data,

  // ADPCM-A ROM: local byte offset, one outstanding toggle transaction.
  output logic         adpcm_rom_req,
  output logic [19:0]  adpcm_rom_addr,
  input  logic [15:0]  adpcm_rom_data,
  input  logic         adpcm_rom_ack,

  output logic signed [15:0] audio_l,
  output logic signed [15:0] audio_r
);
  // ---- enables ----
  logic cen_div;
  always_ff @(posedge clk_ym) begin
    if (rst) cen_div <= 1'b0;
    else     cen_div <= ~cen_div;
  end
  wire z80_cen = cen_div;

  // ---- T80 + bus ----
  logic        z80_mreq_n, z80_iorq_n, z80_rd_n, z80_wr_n;
  logic        z80_m1_n, z80_rfsh_n, z80_halt_n, z80_busak_n;
  logic [15:0] z80_a;
  logic [7:0]  z80_di, z80_do;
  logic        ym_irq_n;
  logic        z80_wait_n;
  logic        nmi_req;

  T80s u_z80 ( // T2Write defaults to 1
    .RESET_n(~rst),
    .CLK(clk_ym),
    .CEN(z80_cen),
    .WAIT_n(z80_wait_n),
    .INT_n(ym_irq_n),
    .NMI_n(~nmi_req),
    .BUSRQ_n(1'b1),
    .M1_n(z80_m1_n),
    .MREQ_n(z80_mreq_n),
    .IORQ_n(z80_iorq_n),
    .RD_n(z80_rd_n),
    .WR_n(z80_wr_n),
    .RFSH_n(z80_rfsh_n),
    .HALT_n(z80_halt_n),
    .BUSAK_n(z80_busak_n),
    .OUT0(1'b0),
    .A(z80_a),
    .DI(z80_di),
    .DO(z80_do)
  );

  wire mem_rd = ~z80_mreq_n & ~z80_rd_n;
  wire mem_wr = ~z80_mreq_n & ~z80_wr_n;
  wire io_rd  = ~z80_iorq_n & ~z80_rd_n;
  wire io_wr  = ~z80_iorq_n & ~z80_wr_n;

  wire rom_fixed_sel = (z80_a < 16'h4000);
  wire rom_bank_sel  = (z80_a >= 16'h4000) && (z80_a < 16'hC000);
  wire ram_sel       = (z80_a >= 16'hC000) && (z80_a < 16'hE000);
  wire ym_sel        = (z80_a[15:2] == 14'h3800); // E000-E003
  wire bank_wr_sel   = (z80_a == 16'hF000);
  wire io_80         = (z80_a[7:0] == 8'h80);
  wire io_rd_80      = io_rd & io_80;
  wire io_wr_80      = io_wr & io_80;
  wire need_rom      = mem_rd && (rom_fixed_sel || rom_bank_sel);

  // ---- 68000 → Z80 soundlatch + NMI ----
  logic [7:0] latch_sys, latch_meta, latch_ym;
  logic       latch_wr_d, latch_pend_sys;
  logic       nmi_clear_ym, nmi_clear_meta, nmi_clear_sys, nmi_clear_sys_d;
  logic       pend_meta, pend_ym, pend_ym_d;

  always_ff @(posedge clk_ym) begin
    if (rst) nmi_clear_ym <= 1'b0;
    else     nmi_clear_ym <= io_rd_80;
  end

  always_ff @(posedge clk_sys) begin
    if (rst) begin
      latch_sys       <= 8'h00;
      latch_pend_sys  <= 1'b0;
      latch_wr_d      <= 1'b0;
      nmi_clear_meta  <= 1'b0;
      nmi_clear_sys   <= 1'b0;
      nmi_clear_sys_d <= 1'b0;
    end else begin
      latch_wr_d      <= soundlatch_wr;
      nmi_clear_meta  <= nmi_clear_ym;
      nmi_clear_sys   <= nmi_clear_meta;
      nmi_clear_sys_d <= nmi_clear_sys;
      if (soundlatch_wr && !latch_wr_d) begin
        latch_sys      <= soundlatch_data;
        latch_pend_sys <= 1'b1;
      end else if (nmi_clear_sys && !nmi_clear_sys_d)
        latch_pend_sys <= 1'b0;
    end
  end

  always_ff @(posedge clk_ym) begin
    if (rst) begin
      pend_meta <= 1'b0;
      pend_ym   <= 1'b0;
      pend_ym_d <= 1'b0;
      latch_ym  <= 8'h00;
      nmi_req   <= 1'b0;
    end else begin
      pend_meta <= latch_pend_sys;
      pend_ym   <= pend_meta;
      pend_ym_d <= pend_ym;
      latch_meta <= latch_sys;
      latch_ym   <= latch_meta;
      if (pend_ym && !pend_ym_d) nmi_req <= 1'b1;
      else if (io_rd_80)         nmi_req <= 1'b0;
    end
  end

  // ---- Z80 → 68000 soundlatch2 ----
  // Real Z80 writes win. Timeout auto-ack keeps 68000 from hanging if Z80 is wedged.
  logic [7:0] latch2_ym, latch2_meta;
  logic       latch2_pend_ym, latch2_pend_meta;
  logic       latch2_rd_meta, latch2_rd_ym, latch2_rd_ym_d;
  logic       z80_acked_ym, z80_acked_meta, z80_acked_sys;

  always_ff @(posedge clk_ym) begin
    if (rst) begin
      latch2_ym      <= 8'h00;
      latch2_pend_ym <= 1'b0;
      latch2_rd_meta <= 1'b0;
      latch2_rd_ym   <= 1'b0;
      latch2_rd_ym_d <= 1'b0;
      z80_acked_ym   <= 1'b0;
    end else begin
      latch2_rd_meta <= soundlatch2_rd;
      latch2_rd_ym   <= latch2_rd_meta;
      latch2_rd_ym_d <= latch2_rd_ym;
      if (io_wr_80) begin
        latch2_ym      <= z80_do;
        latch2_pend_ym <= 1'b1;
        z80_acked_ym   <= 1'b1;
      end else if (latch2_rd_ym && !latch2_rd_ym_d) begin
        latch2_pend_ym <= 1'b0;
        z80_acked_ym   <= 1'b0;
      end
    end
  end

  always_ff @(posedge clk_ym) begin
    latch2_meta      <= latch2_ym;
    latch2_pend_meta <= latch2_pend_ym;
    z80_acked_meta   <= z80_acked_ym;
  end

  logic [7:0]  latch2_sys;
  logic        latch2_pend_sys;
  logic [12:0] auto_ack_timer;
  logic        auto_ack_armed;

  always_ff @(posedge clk_sys) begin
    if (rst) begin
      latch2_sys      <= 8'h00;
      latch2_pend_sys <= 1'b0;
      auto_ack_timer  <= 13'd0;
      auto_ack_armed  <= 1'b0;
      z80_acked_sys   <= 1'b0;
    end else begin
      z80_acked_sys <= z80_acked_meta;

      if (soundlatch_wr && !latch_wr_d) begin
        auto_ack_timer <= 13'd4096;
        auto_ack_armed <= 1'b1;
      end else if (auto_ack_timer != 13'd0) begin
        auto_ack_timer <= auto_ack_timer - 13'd1;
      end

      if (z80_acked_meta && !z80_acked_sys) begin
        latch2_sys      <= latch2_meta;
        latch2_pend_sys <= 1'b1;
        auto_ack_armed  <= 1'b0;
        auto_ack_timer  <= 13'd0;
      end else if (auto_ack_armed && auto_ack_timer == 13'd1) begin
        latch2_sys      <= 8'h01;
        latch2_pend_sys <= 1'b1;
        auto_ack_armed  <= 1'b0;
      end else if (soundlatch2_rd) begin
        latch2_sys      <= 8'h00;
        latch2_pend_sys <= 1'b0;
      end else begin
        latch2_pend_sys <= latch2_pend_meta;
        if (z80_acked_sys)
          latch2_sys <= latch2_meta;
      end
    end
  end
  assign soundlatch2_data    = latch2_sys;
  assign soundlatch2_pending = latch2_pend_sys;

  // ---- Z80 RAM ----
  (* ramstyle = "no_rw_check" *) logic [7:0] z80_ram [0:8191];
  logic [7:0]  z80_ram_q;
  logic        ram_pend;
  wire         ram_we   = mem_wr & ram_sel;
  wire [12:0]  ram_addr = z80_a[12:0];
  wire         need_ram = mem_rd && ram_sel;
  always_ff @(posedge clk_ym) begin
    if (ram_we) z80_ram[ram_addr] <= z80_do;
    z80_ram_q <= z80_ram[ram_addr];
  end
  always_ff @(posedge clk_ym) begin
    if (rst || !need_ram) ram_pend <= 1'b0;
    else                  ram_pend <= 1'b1;
  end
  wire ram_ready = need_ram && ram_pend;

  // ---- bank (MAME machine_start sets entry 1) ----
  logic [2:0] rom_bank;
  always_ff @(posedge clk_ym) begin
    if (rst) rom_bank <= 3'd1;
    else if (mem_wr && bank_wr_sel) rom_bank <= z80_do[2:0];
  end

  wire [16:0] rom_off_fixed = {1'b0, z80_a};
  wire [16:0] rom_off_bank  = {rom_bank, 14'h0} + {1'b0, (z80_a - 16'h4000)};
  wire [16:0] rom_off       = rom_fixed_sel ? rom_off_fixed : rom_off_bank;

  // Bank 4 contains the effect lookup table and sequences. Skip empty bank
  // 3 and pack five bytes per M10K word: 52 blocks instead of 64.
  localparam int ROM_WORDS = (65536 + 4) / 5;
  (* ramstyle = "M10K, no_rw_check", max_depth = 1024 *)
  logic [39:0] z80_rom [0:ROM_WORDS-1];
  logic [31:0] dl_shift;
  logic [13:0] dl_word;
  logic [2:0] dl_lane;

  // The APF loader streams ascending byte addresses while rst is asserted.
  // Start each download at address zero, carry the partial word over the
  // hole, and take four padding bytes from bank 5 to flush the last word.
  always_ff @(posedge clk_sys) begin
    if (z80_dl_wr && (z80_dl_addr < 17'h0c000 ||
                     (z80_dl_addr >= 17'h10000 && z80_dl_addr < 17'h14004))) begin
      dl_shift <= {z80_dl_data, dl_shift[31:8]};
      if (z80_dl_addr == 0) begin
        dl_word <= 0;
        dl_lane <= 1;
      end else if (dl_lane == 4) begin
        z80_rom[dl_word] <= {z80_dl_data, dl_shift};
        dl_word <= dl_word + 1'b1;
        dl_lane <= 0;
      end else dl_lane <= dl_lane + 1'b1;
    end
  end

  // For 16-bit n, floor(n * ceil(2^18 / 5) / 2^18) == floor(n / 5).
  // Only the low three bits of n - 5*word are needed for the byte lane.
  wire [15:0] compact_addr = rom_off[16] ? {2'b11, rom_off[13:0]} : rom_off[15:0];
  (* multstyle = "dsp" *) wire [31:0] scaled = compact_addr * 16'd52429;
  wire [13:0] rom_word = scaled[31:18];
  wire [2:0] rom_lane = compact_addr[2:0] - rom_word[2:0] - {rom_word[0], 2'b00};
  logic [39:0] rom_data_q;
  logic [2:0] rom_lane_q;
  logic [7:0]  z80_rom_q;
  logic        rom_pend;
  logic        rom_hit_q;
  always_ff @(posedge clk_ym) begin
    rom_data_q <= z80_rom[rom_word];
    rom_lane_q <= rom_lane;
    rom_hit_q <= rom_off < 17'h0c000 || rom_off[16:14] == 3'd4;
  end
  assign z80_rom_q = rom_data_q[rom_lane_q * 8 +: 8];
  always_ff @(posedge clk_ym) begin
    if (rst || !need_rom) rom_pend <= 1'b0;
    else                  rom_pend <= 1'b1;
  end
  wire rom_ready = need_rom && rom_pend;
  assign z80_wait_n = need_rom ? rom_ready : (need_ram ? ram_ready : 1'b1);

  // ---- YM2610 ----
  logic [7:0] ym_dout;
  logic signed [15:0] ym_l, ym_r;
  wire ym_cs_n = ~((mem_rd | mem_wr) & ym_sel);

  logic [19:0] adpcma_addr;
  logic [3:0]  adpcma_bank;
  logic        adpcma_roe_n;
  logic [7:0]  adpcma_data;
  logic [23:0] adpcmb_addr;
  logic        adpcmb_roe_n;

  logic [5:0] adpcma_voice;
  logic adpcma_active, adpcma_valid;
  mcatadv_adpcm_cache u_samples (
    .clk(clk_ym), .rst(rst),
    .voice(adpcma_voice), .active(adpcma_active), .addr(adpcma_addr),
    .data(adpcma_data), .valid(adpcma_valid),
    .req(adpcm_rom_req), .rom_addr(adpcm_rom_addr),
    .rom_data(adpcm_rom_data), .ack(adpcm_rom_ack)
  );

  jt10 u_ym (
    .rst(rst),
    .clk(clk_ym),
    .cen(1'b1),
    .din(z80_do),
    .addr(z80_a[1:0]),
    .cs_n(ym_cs_n),
    .wr_n(z80_wr_n),
    .dout(ym_dout),
    .irq_n(ym_irq_n),
    .adpcma_addr(adpcma_addr),
    .adpcma_bank(adpcma_bank),
    .adpcma_roe_n(adpcma_roe_n),
    .adpcma_voice(adpcma_voice),
    .adpcma_active(adpcma_active),
    .adpcma_valid(adpcma_valid),
    .adpcma_data(adpcma_data),
    .adpcmb_addr(adpcmb_addr),
    .adpcmb_roe_n(adpcmb_roe_n),
    .adpcmb_data(8'h00),
    .psg_A(), .psg_B(), .psg_C(),
    .fm_snd(),
    .psg_snd(),
    .snd_right(ym_r),
    .snd_left(ym_l),
    .snd_sample()
  );

  always_comb begin
    z80_di = 8'hFF;
    if (io_rd_80)                    z80_di = latch_ym;
    else if (mem_rd && ym_sel)       z80_di = ym_dout;
    else if (mem_rd && ram_sel)      z80_di = z80_ram_q;
    else if (need_rom && rom_ready)  z80_di = rom_hit_q ? z80_rom_q : 8'h00;
  end

  assign audio_l = ym_l;
  assign audio_r = ym_r;

endmodule
`default_nettype wire
