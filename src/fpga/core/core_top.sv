//
// openFPGA Magical Cat Adventure (Wintechno LINDA board) — Phase-2 core_top
//
// PLL, APF bridge, colour-bar test pattern (video not built yet), silent audio,
// and now a real fx68k (68000) + mcatadv memory map + SDRAM-backed program ROM
// (mcatadv_top). No Z80 / YM2610 / 038-tilemap / sprite RTL yet, and no
// interrupts driven into the CPU — see docs/BRINGUP.md for the planned phases.
//
`default_nettype none

module core_top (

input   wire            clk_74a,
input   wire            clk_74b,

inout   wire    [7:0]   cart_tran_bank2,
output  wire            cart_tran_bank2_dir,
inout   wire    [7:0]   cart_tran_bank3,
output  wire            cart_tran_bank3_dir,
inout   wire    [7:0]   cart_tran_bank1,
output  wire            cart_tran_bank1_dir,
inout   wire    [7:4]   cart_tran_bank0,
output  wire            cart_tran_bank0_dir,
inout   wire            cart_tran_pin30,
output  wire            cart_tran_pin30_dir,
output  wire            cart_pin30_pwroff_reset,
inout   wire            cart_tran_pin31,
output  wire            cart_tran_pin31_dir,

input   wire            port_ir_rx,
output  wire            port_ir_tx,
output  wire            port_ir_rx_disable,

inout   wire            port_tran_si,
output  wire            port_tran_si_dir,
inout   wire            port_tran_so,
output  wire            port_tran_so_dir,
inout   wire            port_tran_sck,
output  wire            port_tran_sck_dir,
inout   wire            port_tran_sd,
output  wire            port_tran_sd_dir,

output  wire    [21:16] cram0_a,
inout   wire    [15:0]  cram0_dq,
input   wire            cram0_wait,
output  wire            cram0_clk,
output  wire            cram0_adv_n,
output  wire            cram0_cre,
output  wire            cram0_ce0_n,
output  wire            cram0_ce1_n,
output  wire            cram0_oe_n,
output  wire            cram0_we_n,
output  wire            cram0_ub_n,
output  wire            cram0_lb_n,

output  wire    [21:16] cram1_a,
inout   wire    [15:0]  cram1_dq,
input   wire            cram1_wait,
output  wire            cram1_clk,
output  wire            cram1_adv_n,
output  wire            cram1_cre,
output  wire            cram1_ce0_n,
output  wire            cram1_ce1_n,
output  wire            cram1_oe_n,
output  wire            cram1_we_n,
output  wire            cram1_ub_n,
output  wire            cram1_lb_n,

output  wire    [12:0]  dram_a,
output  wire    [1:0]   dram_ba,
inout   wire    [15:0]  dram_dq,
output  wire    [1:0]   dram_dqm,
output  wire            dram_clk,
output  wire            dram_cke,
output  wire            dram_ras_n,
output  wire            dram_cas_n,
output  wire            dram_we_n,

output  wire    [16:0]  sram_a,
inout   wire    [15:0]  sram_dq,
output  wire            sram_oe_n,
output  wire            sram_we_n,
output  wire            sram_ub_n,
output  wire            sram_lb_n,

input   wire            vblank,

output  wire            dbg_tx,
input   wire            dbg_rx,

output  wire            user1,
input   wire            user2,

inout   wire            aux_sda,
output  wire            aux_scl,

output  wire            vpll_feed,

output  wire    [23:0]  video_rgb,
output  wire            video_rgb_clock,
output  wire            video_rgb_clock_90,
output  wire            video_de,
output  wire            video_skip,
output  wire            video_vs,
output  wire            video_hs,

output  wire            audio_mclk,
input   wire            audio_adc,
output  wire            audio_dac,
output  wire            audio_lrck,

output  wire            bridge_endian_little,
input   wire    [31:0]  bridge_addr,
input   wire            bridge_rd,
output  reg     [31:0]  bridge_rd_data,
input   wire            bridge_wr,
input   wire    [31:0]  bridge_wr_data,

input   wire    [15:0]  cont1_key,
input   wire    [15:0]  cont2_key,
input   wire    [15:0]  cont3_key,
input   wire    [15:0]  cont4_key,
input   wire    [31:0]  cont1_joy,
input   wire    [31:0]  cont2_joy,
input   wire    [31:0]  cont3_joy,
input   wire    [31:0]  cont4_joy,
input   wire    [15:0]  cont1_trig,
input   wire    [15:0]  cont2_trig,
input   wire    [15:0]  cont3_trig,
input   wire    [15:0]  cont4_trig

);

assign port_ir_tx = 0;
assign port_ir_rx_disable = 1;
assign bridge_endian_little = 0;

assign cart_tran_bank3 = 8'hzz;
assign cart_tran_bank3_dir = 1'b0;
assign cart_tran_bank2 = 8'hzz;
assign cart_tran_bank2_dir = 1'b0;
assign cart_tran_bank1 = 8'hzz;
assign cart_tran_bank1_dir = 1'b0;
assign cart_tran_bank0 = 4'hf;
assign cart_tran_bank0_dir = 1'b1;
assign cart_tran_pin30 = 1'b0;
assign cart_tran_pin30_dir = 1'bz;
assign cart_pin30_pwroff_reset = 1'b0;
assign cart_tran_pin31 = 1'bz;
assign cart_tran_pin31_dir = 1'b0;

assign port_tran_so = 1'bz;
assign port_tran_so_dir = 1'b0;
assign port_tran_si = 1'bz;
assign port_tran_si_dir = 1'b0;
assign port_tran_sck = 1'bz;
assign port_tran_sck_dir = 1'b0;
assign port_tran_sd = 1'bz;
assign port_tran_sd_dir = 1'b0;

// CRAM0 holds BG0+BG1 at local 0 (3.5 MiB). ADPCM-A is on CRAM1 @ 0x500000.
// CRAM1 holds SPR. Z80 program ROM is BRAM inside mcatadv_sound.
// CRAM1 holds SPR ROM (dedicated sprite fetch port); idle defaults removed below.
// assign cram1_* driven by u_spr_cram.

assign sram_a = 'h0;
assign sram_dq = {16{1'bZ}};
assign sram_oe_n = 1;
assign sram_we_n = 1;
assign sram_ub_n = 1;
assign sram_lb_n = 1;

assign dbg_tx = 1'bZ;
assign user1 = 1'bZ;
assign aux_scl = 1'bZ;
assign vpll_feed = 1'bZ;

///////////////////////////////////////////////
// APF bridge command handler (data slots, save states — all generic)
///////////////////////////////////////////////

wire            reset_n;
wire    [31:0]  cmd_bridge_rd_data;

wire            status_boot_done = pll_core_locked;
wire            status_setup_done = pll_core_locked;
wire            status_running = reset_n;

wire            dataslot_requestread;
wire    [15:0]  dataslot_requestread_id;
wire            dataslot_requestread_ack = 1;
wire            dataslot_requestread_ok = 1;

wire            dataslot_requestwrite;
wire    [15:0]  dataslot_requestwrite_id;
wire            dataslot_requestwrite_ack = 1;
wire            dataslot_requestwrite_ok = 1;

wire            dataslot_allcomplete;

wire            savestate_supported = 0;
wire    [31:0]  savestate_addr = 0;
wire    [31:0]  savestate_size = 0;
wire    [31:0]  savestate_maxloadsize = 0;

wire            savestate_start;
wire            savestate_start_ack = 0;
wire            savestate_start_busy = 0;
wire            savestate_start_ok = 0;
wire            savestate_start_err = 0;

wire            savestate_load;
wire            savestate_load_ack = 0;
wire            savestate_load_busy = 0;
wire            savestate_load_ok = 0;
wire            savestate_load_err = 0;

wire            osnotify_inmenu;

wire    [9:0]   datatable_addr;
wire            datatable_wren;
wire    [31:0]  datatable_data;
wire    [31:0]  datatable_q;

core_bridge_cmd icb (
  .clk                ( clk_74a ),
  .reset_n            ( reset_n ),
  .bridge_endian_little   ( bridge_endian_little ),
  .bridge_addr            ( bridge_addr ),
  .bridge_rd              ( bridge_rd ),
  .bridge_rd_data         ( cmd_bridge_rd_data ),
  .bridge_wr              ( bridge_wr ),
  .bridge_wr_data         ( bridge_wr_data ),
  .status_boot_done       ( status_boot_done ),
  .status_setup_done      ( status_setup_done ),
  .status_running         ( status_running ),
  .dataslot_requestread       ( dataslot_requestread ),
  .dataslot_requestread_id    ( dataslot_requestread_id ),
  .dataslot_requestread_ack   ( dataslot_requestread_ack ),
  .dataslot_requestread_ok    ( dataslot_requestread_ok ),
  .dataslot_requestwrite      ( dataslot_requestwrite ),
  .dataslot_requestwrite_id   ( dataslot_requestwrite_id ),
  .dataslot_requestwrite_ack  ( dataslot_requestwrite_ack ),
  .dataslot_requestwrite_ok   ( dataslot_requestwrite_ok ),
  .dataslot_allcomplete   ( dataslot_allcomplete ),
  .savestate_supported    ( savestate_supported ),
  .savestate_addr         ( savestate_addr ),
  .savestate_size         ( savestate_size ),
  .savestate_maxloadsize  ( savestate_maxloadsize ),
  .savestate_start        ( savestate_start ),
  .savestate_start_ack    ( savestate_start_ack ),
  .savestate_start_busy   ( savestate_start_busy ),
  .savestate_start_ok     ( savestate_start_ok ),
  .savestate_start_err    ( savestate_start_err ),
  .savestate_load         ( savestate_load ),
  .savestate_load_ack     ( savestate_load_ack ),
  .savestate_load_busy    ( savestate_load_busy ),
  .savestate_load_ok      ( savestate_load_ok ),
  .savestate_load_err     ( savestate_load_err ),
  .osnotify_inmenu        ( osnotify_inmenu ),
  .datatable_addr         ( datatable_addr ),
  .datatable_wren         ( datatable_wren ),
  .datatable_data         ( datatable_data ),
  .datatable_q            ( datatable_q )
);

///////////////////////////////////////////////
// ROM download — byte counter only this phase (proves the data path; nothing
// consumes the bytes yet). Real map (68000 prog / sprite / bg0 / bg1 / Z80 /
// YM2610 samples) lands with the memory-map work in Phase 2.
///////////////////////////////////////////////

reg ioctl_download = 0;
always @(posedge clk_74a) begin
  if (dataslot_requestwrite)     ioctl_download <= 1;
  else if (dataslot_allcomplete) ioctl_download <= 0;
end

wire        rom_wr;
wire [24:0] rom_addr;
wire  [7:0] rom_dout;

data_loader #(
  .ADDRESS_MASK_UPPER_4(4'h0),
  .ADDRESS_SIZE(25),
  .WRITE_MEM_CLOCK_DELAY(8)
) rom_loader (
  .clk_74a(clk_74a),
  .clk_memory(clk_sys),
  .bridge_wr(bridge_wr),
  .bridge_endian_little(bridge_endian_little),
  .bridge_addr(bridge_addr),
  .bridge_wr_data(bridge_wr_data),
  .write_en(rom_wr),
  .write_addr(rom_addr),
  .write_data(rom_dout)
);

reg [24:0] rom_bytes_seen;
wire ioctl_download_sys;
synch_3 ioctl_dl_s (ioctl_download, ioctl_download_sys, clk_sys);

reg ioctl_download_sys_d;
always @(posedge clk_sys) ioctl_download_sys_d <= ioctl_download_sys;
wire download_start = ioctl_download_sys & ~ioctl_download_sys_d;

always @(posedge clk_sys) begin
  if (download_start)
    rom_bytes_seen <= 25'd0;
  else if (rom_wr)
    rom_bytes_seen <= rom_bytes_seen + 25'd1;
end

wire [24:0] rom_bytes_seen_s;
synch_3 #(.WIDTH(25)) rom_bytes_cdc (rom_bytes_seen, rom_bytes_seen_s, clk_74a);

// ---- PROG region (packed game.rom[0x000000,0x100000)) -> SDRAM word writes ----
// Unlike Wolf-unit's live u54/u63 interleave, build_mcatadv_roms.py already wrote
// PROG pre-interleaved (MSB then LSB, matching the 68000's own byte order) -- this
// is a plain 2-bytes-in-order-make-a-word assembler, nothing fancier needed.
localparam [24:0] PROG_END = 25'h100000;
wire        prog_byte_wr = rom_wr && (rom_addr < PROG_END);

reg  [7:0]  prog_msb;
reg         prog_have_msb;
reg         prog_dl_wr;
reg  [19:0] prog_dl_addr;
reg  [15:0] prog_dl_data;

always @(posedge clk_sys) begin
  prog_dl_wr <= 1'b0;
  if (download_start) begin
    prog_have_msb <= 1'b0;
  end else if (prog_byte_wr) begin
    if (!rom_addr[0]) begin
      prog_msb      <= rom_dout;
      prog_have_msb <= 1'b1;
    end else if (prog_have_msb) begin
      prog_dl_addr  <= {1'b0, rom_addr[19:1]}; // 19-bit word offset, 0x00000-0x7FFFF
      prog_dl_data  <= {prog_msb, rom_dout};
      prog_dl_wr    <= 1'b1;
      prog_have_msb <= 1'b0;
    end
  end
end

// Debug only: latch the assembled word DATA (not just byte-arrival) for the first
// two PROG words -- these are exactly the SSP-hi/SSP-lo the CPU reads at boot. Real
// prog.rom has SSP=0x00110000 there, so word0 should read 0x0011. Confirms whether
// the assembler ever produces the correct write in the first place, upstream of the
// SDRAM controller entirely -- dbg_took_rom already proved the CPU's read got a real
// (if wrong) SDRAM completion, so the remaining question is whether this was ever
// actually written, or written to the wrong place.
reg [15:0] dbg_dl_word0, dbg_dl_word1;
reg        dbg_dl_word0_seen, dbg_dl_word1_seen;
always @(posedge clk_sys) begin
  if (download_start) begin
    dbg_dl_word0_seen <= 1'b0;
    dbg_dl_word1_seen <= 1'b0;
  end else if (prog_dl_wr) begin
    if (prog_dl_addr == 20'd0) begin
      dbg_dl_word0      <= prog_dl_data;
      dbg_dl_word0_seen <= 1'b1;
    end else if (prog_dl_addr == 20'd1) begin
      dbg_dl_word1      <= prog_dl_data;
      dbg_dl_word1_seen <= 1'b1;
    end
  end
end

// ---- GFX + Z80 + ADPCM download (unified mcatadv/catt packed map) ----
// SPR -> CRAM1, BG0+BG1 -> CRAM0@0 (3.5 MiB), ADPCM -> CRAM1@0x500000 (1 MiB),
// Z80 -> sound BRAM. BG0 is always 1 MiB in the pack (mcatadv pads with 0xFF).
localparam [24:0] Z80_START   = 25'h100000;
localparam [24:0] Z80_END     = 25'h120000;
localparam [24:0] SPR_START   = 25'h120000;
localparam [24:0] SPR_END     = 25'h620000;
localparam [24:0] BG_START    = 25'h620000;
localparam [24:0] BG_END      = 25'h9A0000;
localparam [24:0] ADPCM_START = 25'h9A0000;
localparam [24:0] ADPCM_END   = 25'hAA0000;
localparam [22:0] ADPCM_CRAM1_BASE = 23'h500000;

wire        z80_byte_wr   = rom_wr && (rom_addr >= Z80_START)   && (rom_addr < Z80_END);
wire        spr_byte_wr   = rom_wr && (rom_addr >= SPR_START)   && (rom_addr < SPR_END);
wire        bg_byte_wr    = rom_wr && (rom_addr >= BG_START)    && (rom_addr < BG_END);
wire        adpcm_byte_wr = rom_wr && (rom_addr >= ADPCM_START) && (rom_addr < ADPCM_END);
wire [24:0] spr_local_addr_full   = rom_addr - SPR_START;
wire [24:0] bg_local_addr_full    = rom_addr - BG_START;
wire [24:0] z80_local_addr_full   = rom_addr - Z80_START;
wire [24:0] adpcm_local_addr_full = (rom_addr - ADPCM_START) + {2'b0, ADPCM_CRAM1_BASE};

reg         spr_dl_wr, bg_dl_wr, z80_dl_wr, adpcm_dl_wr;
reg  [22:0] spr_dl_addr, bg_dl_addr, adpcm_dl_addr;
reg  [16:0] z80_dl_addr;
reg  [7:0]  spr_dl_data, bg_dl_data, z80_dl_data, adpcm_dl_data;

always @(posedge clk_sys) begin
  spr_dl_wr   <= 1'b0;
  bg_dl_wr    <= 1'b0;
  z80_dl_wr   <= 1'b0;
  adpcm_dl_wr <= 1'b0;
  if (spr_byte_wr) begin
    spr_dl_addr <= spr_local_addr_full[22:0];
    spr_dl_data <= rom_dout;
    spr_dl_wr   <= 1'b1;
  end
  if (bg_byte_wr) begin
    bg_dl_addr <= bg_local_addr_full[22:0];
    bg_dl_data <= rom_dout;
    bg_dl_wr   <= 1'b1;
  end
  if (z80_byte_wr) begin
    z80_dl_addr <= z80_local_addr_full[16:0];
    z80_dl_data <= rom_dout;
    z80_dl_wr   <= 1'b1;
  end
  if (adpcm_byte_wr) begin
    adpcm_dl_addr <= adpcm_local_addr_full[22:0];
    adpcm_dl_data <= rom_dout;
    adpcm_dl_wr   <= 1'b1;
  end
end

wire        cram0_dl_wr   = bg_dl_wr;
wire [22:0] cram0_dl_addr = bg_dl_addr;
wire [7:0]  cram0_dl_data = bg_dl_data;

wire        cram1_dl_wr   = spr_dl_wr | adpcm_dl_wr;
wire [22:0] cram1_dl_addr = adpcm_dl_wr ? adpcm_dl_addr : spr_dl_addr;
wire [7:0]  cram1_dl_data = adpcm_dl_wr ? adpcm_dl_data : spr_dl_data;

// Debug: first SPR byte written (packed 0x120000 / CRAM1 local 0)
reg [7:0] dbg_gfx_wr_byte0;
reg       dbg_gfx_wr_byte0_seen;
always @(posedge clk_sys) begin
  if (download_start) begin
    dbg_gfx_wr_byte0_seen <= 1'b0;
  end else if (spr_dl_wr && spr_dl_addr == 23'd0) begin
    dbg_gfx_wr_byte0      <= spr_dl_data;
    dbg_gfx_wr_byte0_seen <= 1'b1;
  end
end

wire [23:0] dbg_gfx_wr_count;
wire [22:0] dbg_gfx_last_wr_addr;
wire        cram0_por = rst_por;
wire        cram1_por = rst_por;

// Tile CRAM0 — BG tiles only (Z80 is BRAM in mcatadv_sound)
wire        gfx_rd_req;
wire [22:0] gfx_rd_addr;
wire [15:0] gfx_rd_data;
wire        gfx_rd_ack;
wire [15:0] dbg_req_pending_overwrite_count;

wire        cram0_rd_req;
wire [22:0] cram0_rd_addr;
wire [15:0] cram0_rd_data;
wire        cram0_rd_ack;

wire        spr_gfx_rd_req;
wire [22:0] spr_gfx_rd_addr;
wire [15:0] spr_gfx_rd_data;
wire        spr_gfx_rd_ack;
wire        spr_fetch_busy;

// ADPCM ROM on CRAM1 (clk_ym req; CDC + arbiter vs sprite fetch on clk_sys)
logic        adpcm_rom_req_ym;
logic [22:0] adpcm_rom_addr_ym;
logic [15:0] adpcm_rom_data_ym;
logic        adpcm_rom_ack_ym;

logic        adpcm_req_meta, adpcm_req_sys;
logic [22:0] adpcm_addr_sys;
logic        cram1_busy;
logic        cram1_owner_adpcm;
logic [15:0] adpcm_data_hold;
logic [3:0]  adpcm_ack_stretch;
logic        spr_pend;
logic [22:0] spr_pend_addr;
logic        cram1_issue_pulse;
logic [22:0] cram1_issue_addr;

wire        cram1_rd_req;
wire [22:0] cram1_rd_addr;
wire [15:0] cram1_rd_data;
wire        cram1_rd_ack;

always @(posedge clk_sys) begin
  if (reset_core) begin
    adpcm_req_meta    <= 1'b0;
    adpcm_req_sys     <= 1'b0;
    adpcm_addr_sys    <= 23'h0;
    cram1_busy        <= 1'b0;
    cram1_owner_adpcm <= 1'b0;
    adpcm_data_hold   <= 16'h0;
    adpcm_ack_stretch <= 4'h0;
    spr_pend          <= 1'b0;
    spr_pend_addr     <= 23'h0;
    cram1_issue_pulse <= 1'b0;
    cram1_issue_addr  <= 23'h0;
  end else begin
    adpcm_req_meta  <= adpcm_rom_req_ym;
    adpcm_req_sys   <= adpcm_req_meta;
    adpcm_addr_sys  <= adpcm_rom_addr_ym;

    cram1_issue_pulse <= 1'b0;

    if (spr_gfx_rd_req) begin
      spr_pend      <= 1'b1;
      spr_pend_addr <= spr_gfx_rd_addr;
    end

    if (cram1_rd_ack) begin
      cram1_busy <= 1'b0;
      if (cram1_owner_adpcm) begin
        adpcm_data_hold   <= cram1_rd_data;
        adpcm_ack_stretch <= 4'hF;
        cram1_owner_adpcm <= 1'b0;
      end
    end else if (adpcm_ack_stretch != 4'h0)
      adpcm_ack_stretch <= adpcm_ack_stretch - 4'h1;

    // Sprites own CRAM1 for the whole line fetch. ADPCM only when the sprite
    // FSM is idle — otherwise title-logo lines miss the scanline (ADVENTURE tear).
    if (!cram1_busy) begin
      if (spr_pend || spr_gfx_rd_req) begin
        cram1_issue_pulse <= 1'b1;
        cram1_issue_addr  <= spr_gfx_rd_req ? spr_gfx_rd_addr : spr_pend_addr;
        spr_pend          <= 1'b0;
        cram1_owner_adpcm <= 1'b0;
        cram1_busy        <= 1'b1;
      end else if (adpcm_req_sys && !spr_fetch_busy) begin
        cram1_issue_pulse <= 1'b1;
        cram1_issue_addr  <= adpcm_addr_sys;
        cram1_owner_adpcm <= 1'b1;
        cram1_busy        <= 1'b1;
      end
    end
  end
end

assign cram1_rd_req  = cram1_issue_pulse;
assign cram1_rd_addr = cram1_issue_addr;
assign spr_gfx_rd_ack  = cram1_rd_ack & ~cram1_owner_adpcm;
assign spr_gfx_rd_data = cram1_rd_data;

wire adpcm_ack_sys = (adpcm_ack_stretch != 4'h0);

always @(posedge clk_pix) begin
  if (reset_core) begin
    adpcm_rom_ack_ym  <= 1'b0;
    adpcm_rom_data_ym <= 16'h0;
  end else begin
    adpcm_rom_ack_ym  <= adpcm_ack_sys;
    adpcm_rom_data_ym <= adpcm_data_hold;
  end
end

assign cram0_rd_req  = gfx_rd_req;
assign cram0_rd_addr = gfx_rd_addr;
assign gfx_rd_ack    = cram0_rd_ack;
assign gfx_rd_data   = cram0_rd_data;

mcatadv_cram_top #(.CLK_MHZ(80.0)) u_bg_cram (
  .clk(clk_sys), .rst(reset_core), .cram_por(cram0_por),
  .dl_wr(cram0_dl_wr), .dl_addr(cram0_dl_addr), .dl_data(cram0_dl_data), .dl_ack(),
  .rd_req(cram0_rd_req), .rd_addr(cram0_rd_addr),
  .rd_data(cram0_rd_data), .rd_ack(cram0_rd_ack),
  .dbg_wr_count(dbg_gfx_wr_count), .dbg_last_wr_addr(dbg_gfx_last_wr_addr),
  .dbg_req_pending_overwrite_count(dbg_req_pending_overwrite_count),
  .cram0_a(cram0_a), .cram0_dq(cram0_dq), .cram0_wait(cram0_wait),
  .cram0_clk(cram0_clk), .cram0_adv_n(cram0_adv_n), .cram0_cre(cram0_cre),
  .cram0_ce0_n(cram0_ce0_n), .cram0_ce1_n(cram0_ce1_n),
  .cram0_oe_n(cram0_oe_n), .cram0_we_n(cram0_we_n),
  .cram0_ub_n(cram0_ub_n), .cram0_lb_n(cram0_lb_n)
);

// Sprite + ADPCM CRAM1 — arbiter above muxes spr_gfx vs ADPCM reads
wire [23:0] dbg_spr_wr_count;
wire [22:0] dbg_spr_last_wr_addr;
wire [15:0] dbg_spr_req_overwrite_count;
mcatadv_cram_top #(.CLK_MHZ(80.0)) u_spr_cram (
  .clk(clk_sys), .rst(reset_core), .cram_por(cram1_por),
  .dl_wr(cram1_dl_wr), .dl_addr(cram1_dl_addr), .dl_data(cram1_dl_data), .dl_ack(),
  .rd_req(cram1_rd_req), .rd_addr(cram1_rd_addr),
  .rd_data(cram1_rd_data), .rd_ack(cram1_rd_ack),
  .dbg_wr_count(dbg_spr_wr_count), .dbg_last_wr_addr(dbg_spr_last_wr_addr),
  .dbg_req_pending_overwrite_count(dbg_spr_req_overwrite_count),
  .cram0_a(cram1_a), .cram0_dq(cram1_dq), .cram0_wait(cram1_wait),
  .cram0_clk(cram1_clk), .cram0_adv_n(cram1_adv_n), .cram0_cre(cram1_cre),
  .cram0_ce0_n(cram1_ce0_n), .cram0_ce1_n(cram1_ce1_n),
  .cram0_oe_n(cram1_oe_n), .cram0_we_n(cram1_we_n),
  .cram0_ub_n(cram1_ub_n), .cram0_lb_n(cram1_lb_n)
);

///////////////////////////////////////////////
// Soft reset (bridge 0x80000000, toggle-on-write — matches Wolf-unit's
// interact.json "Reset" action convention)
///////////////////////////////////////////////

reg cs_reset;
always @(posedge clk_74a) begin
  if (bridge_wr && bridge_addr[31:24] == 8'h80)
    cs_reset <= ~cs_reset;
end

reg last_do_reset;
reg manual_reset = 1'b0;
reg [24:0] reset_count = 25'b0;

always @(posedge clk_sys) begin
  last_do_reset <= cs_reset;
  if (~manual_reset && (cs_reset != last_do_reset)) begin
    reset_count <= 25'd1;
    manual_reset <= 1'b1;
  end else if (reset_count == 25'b0001111111111111111111111) begin
    reset_count <= 25'b0;
    manual_reset <= 1'b0;
  end else if (manual_reset) begin
    reset_count <= reset_count + 25'd1;
  end
end

wire rst_por = ~pll_core_locked;
// Hold the CPU (and mcatadv_mem's whole FSM) in reset for the entire ROM download --
// both because the game isn't runnable with a half-loaded PROG, and because
// mcatadv_top's SDRAM-sharing between the loader and the CPU read path depends on
// the CPU never issuing a request while the loader is writing (see mcatadv_top.sv).
wire reset_core = ~reset_n | manual_reset | rst_por | ioctl_download_sys;

///////////////////////////////////////////////
// Inputs -> MAME mcatadv P1/P2 bit layout (active low; see main_map / INPUT_PORTS_START
// in src/mame/misc/mcatadv.cpp). Pocket cont_key: [0..3]=dpad UDLR [4]=A [5]=B [6]=X
// [7]=Y [14]=Select [15]=Start (same convention as Wolf-unit's own mapping).
///////////////////////////////////////////////

function automatic [15:0] pocket_to_mcatadv_p1(input [15:0] k);
  begin
    pocket_to_mcatadv_p1 = 16'hFFFF;
    pocket_to_mcatadv_p1[0] = ~k[0]; // up
    pocket_to_mcatadv_p1[1] = ~k[1]; // down
    pocket_to_mcatadv_p1[2] = ~k[2]; // left
    pocket_to_mcatadv_p1[3] = ~k[3]; // right
    pocket_to_mcatadv_p1[4] = ~k[4]; // A    -> Button1 / Fire
    pocket_to_mcatadv_p1[5] = ~k[5]; // B    -> Button2 / Jump
    pocket_to_mcatadv_p1[6] = ~k[6]; // X    -> Button3
    pocket_to_mcatadv_p1[7] = ~k[15]; // Start
    pocket_to_mcatadv_p1[8] = ~k[14]; // Select -> Coin1
  end
endfunction

wire [15:0] p1_in = pocket_to_mcatadv_p1(cont1_key);
wire [15:0] p2_in = pocket_to_mcatadv_p1(cont2_key); // P2 service1 (bit9) unmapped -> inactive
wire [15:0] dsw1_in = 16'hFFFF; // all switches "off"; DIP UI is Phase-5 polish
wire [15:0] dsw2_in = 16'hFFFF;

///////////////////////////////////////////////
// mcatadv_top — 68000 + memory map + SDRAM-backed program ROM (Phase 2)
///////////////////////////////////////////////

wire [7:0]  soundlatch_data;
wire        soundlatch_wr;
wire [7:0]  soundlatch2_data;
wire        soundlatch2_rd;
wire [23:1] dbg_last_fetch_pc;
wire [22:0] dbg_fetch_pc_min, dbg_fetch_pc_max;
wire [15:0] dbg_wdog_kick_count, dbg_wdog_fire_count;
wire        dbg_cpu_halted;
wire [31:0] dbg_total_bus_cycles, dbg_last_bus_info;
wire [15:0] dbg_tile1_heartbeat;
wire [3:0]  dbg_tile1_fstate;
wire [15:0] dbg_tile1_gfx_ack_count;
wire [15:0] dbg_tile1_gfx_req_count;
wire [15:0] dbg_tile1_deadline_miss_count;
wire [15:0] dbg_tile0_deadline_miss_count;
wire [3:0]  dbg_tile1_fstate_live;
wire        dbg_cpu_alive;
wire [31:0] dbg_fetch_count;
wire [26:0] dbg_fetch1_info, dbg_fetch2_info, dbg_fetch3_info;
wire [26:0] dbg_fetch4_info, dbg_fetch5_info, dbg_fetch6_info;
wire [23:0] dbg_sdram_wr_count;
wire [15:0] dbg_spr_copy_count, dbg_spr_entries_found, dbg_spr_heartbeat;
wire [15:0] dbg_spr_last_w0, dbg_spr_last_w1, dbg_spr_last_w2, dbg_spr_last_w3;
wire [15:0] dbg_spr_row_match_count, dbg_spr_col_valid_count;
wire signed [16:0] dbg_spr_global_x, dbg_spr_global_y;
wire [15:0] dbg_spr_size_nonzero_count;
wire signed [16:0] dbg_spr_last_sized_y;
wire signed [16:0] dbg_spr_min_world_y, dbg_spr_max_world_y;
wire [15:0] dbg_spr_cap_drop_count;
wire [11:0] dbg_spr_active_count;
wire [23:0] dbg_spr_budget_skip_count;

mcatadv_top u_mcatadv (
  .clk(clk_sys), .rst(reset_core),
  .p1_in(p1_in), .p2_in(p2_in), .dsw1_in(dsw1_in), .dsw2_in(dsw2_in),
  .soundlatch_data(soundlatch_data), .soundlatch_wr(soundlatch_wr),
  .soundlatch2_data(soundlatch2_data), .soundlatch2_rd(soundlatch2_rd),
  .dbg_last_fetch_pc(dbg_last_fetch_pc), .dbg_cpu_alive(dbg_cpu_alive),
  .dbg_fetch_count(dbg_fetch_count),
  .dbg_fetch_pc_min(dbg_fetch_pc_min), .dbg_fetch_pc_max(dbg_fetch_pc_max),
  .dbg_wdog_kick_count_o(dbg_wdog_kick_count), .dbg_wdog_fire_count_o(dbg_wdog_fire_count),
  .dbg_cpu_halted(dbg_cpu_halted),
  .dbg_total_bus_cycles(dbg_total_bus_cycles), .dbg_last_bus_info(dbg_last_bus_info),
  .dbg_tile1_heartbeat(dbg_tile1_heartbeat),
  .dbg_tile1_fstate(dbg_tile1_fstate), .dbg_tile1_gfx_ack_count(dbg_tile1_gfx_ack_count),
  .dbg_tile1_gfx_req_count(dbg_tile1_gfx_req_count),
  .dbg_tile1_deadline_miss_count(dbg_tile1_deadline_miss_count),
  .dbg_tile1_fstate_live(dbg_tile1_fstate_live),
  .dbg_fetch1_info(dbg_fetch1_info), .dbg_fetch2_info(dbg_fetch2_info), .dbg_fetch3_info(dbg_fetch3_info),
  .dbg_fetch4_info(dbg_fetch4_info), .dbg_fetch5_info(dbg_fetch5_info), .dbg_fetch6_info(dbg_fetch6_info),
  .dbg_sdram_wr_count(dbg_sdram_wr_count),
  .dbg_spr_copy_count(dbg_spr_copy_count), .dbg_spr_entries_found(dbg_spr_entries_found),
  .dbg_spr_heartbeat(dbg_spr_heartbeat),
  .dbg_spr_last_w0(dbg_spr_last_w0), .dbg_spr_last_w1(dbg_spr_last_w1),
  .dbg_spr_last_w2(dbg_spr_last_w2), .dbg_spr_last_w3(dbg_spr_last_w3),
  .dbg_spr_row_match_count(dbg_spr_row_match_count), .dbg_spr_col_valid_count(dbg_spr_col_valid_count),
  .dbg_spr_global_x(dbg_spr_global_x), .dbg_spr_global_y(dbg_spr_global_y),
  .dbg_spr_size_nonzero_count(dbg_spr_size_nonzero_count), .dbg_spr_last_sized_y(dbg_spr_last_sized_y),
  .dbg_spr_min_world_y(dbg_spr_min_world_y), .dbg_spr_max_world_y(dbg_spr_max_world_y),
  .dbg_spr_cap_drop_count(dbg_spr_cap_drop_count), .dbg_spr_active_count(dbg_spr_active_count),
  .dbg_spr_budget_skip_count(dbg_spr_budget_skip_count),
  .SDRAM_DQ(dram_dq), .SDRAM_A(dram_a), .SDRAM_BA(dram_ba),
  .SDRAM_DQML(dram_dqm[0]), .SDRAM_DQMH(dram_dqm[1]),
  .SDRAM_nCS(), .SDRAM_nRAS(dram_ras_n), .SDRAM_nCAS(dram_cas_n),
  .SDRAM_nWE(dram_we_n), .SDRAM_CKE(dram_cke),
  .sdram_por(rst_por),
  .prog_dl_wr(prog_dl_wr), .prog_dl_addr(prog_dl_addr), .prog_dl_data(prog_dl_data),
  .vblank_pulse(vblank_pulse), .frame_start_pulse(frame_start_pulse),
  .gfx_rd_req(gfx_rd_req), .gfx_rd_addr(gfx_rd_addr),
  .gfx_rd_data(gfx_rd_data), .gfx_rd_ack(gfx_rd_ack),
  .spr_gfx_rd_req(spr_gfx_rd_req), .spr_gfx_rd_addr(spr_gfx_rd_addr),
  .spr_gfx_rd_data(spr_gfx_rd_data), .spr_gfx_rd_ack(spr_gfx_rd_ack),
  .spr_fetch_busy(spr_fetch_busy),
  .clk_pix(clk_pix), .line_start_pulse(line_start_pulse),
  .disp_col(hc), .disp_row(vc), .disp_rgb({tile0_r, tile0_g, tile0_b}),
  .dbg_tile_fstate(dbg_tile_fstate), .dbg_tile_heartbeat(dbg_tile_heartbeat),
  .dbg_tile0_opaque_count(dbg_tile0_opaque_count),
  .dbg_tile0_blackout_frame_count(dbg_tile0_blackout_frame_count),
  .dbg_tile0_blackout_scrollx(dbg_tile0_blackout_scrollx), .dbg_tile0_blackout_scrolly(dbg_tile0_blackout_scrolly),
  .dbg_tile0_watch_addr_changed_a(dbg_tile0_watch_addr_changed_a),
  .dbg_tile0_watch_word_changed_a(dbg_tile0_watch_word_changed_a),
  .dbg_tile0_watch_addr_changed_b(dbg_tile0_watch_addr_changed_b),
  .dbg_tile0_watch_word_changed_b(dbg_tile0_watch_word_changed_b),
  .dbg_tile0_watch_visit_count_a(dbg_tile0_watch_visit_count_a),
  .dbg_tile0_watch_visit_count_b(dbg_tile0_watch_visit_count_b),
  .dbg_tile0_fetch_row_latched(dbg_tile0_fetch_row_latched),
  .dbg_tile0_eff_row_latched(dbg_tile0_eff_row_latched),
  .dbg_tile0_rowscroll_en_raw(dbg_tile0_rowscroll_en_raw),
  .dbg_tile0_rowselect_en_raw(dbg_tile0_rowselect_en_raw),
  .dbg_tile0_rowscroll_en(dbg_tile0_rowscroll_en),
  .dbg_tile0_rowselect_en(dbg_tile0_rowselect_en),
  .dbg_tile0_wr_bank(dbg_tile0_wr_bank), .dbg_tile0_ready_bank(dbg_tile0_ready_bank),
  .dbg_tile_gfx_ack_count(dbg_tile_gfx_ack_count), .dbg_tile_last_word(dbg_tile_last_word),
  .dbg_tile_last_addr(dbg_tile_last_addr), .dbg_tile_last_bytes(dbg_tile_last_bytes),
  .dbg_tile_last_pal(dbg_tile_last_pal),
  .dbg_tile0_deadline_miss_count(dbg_tile0_deadline_miss_count)
);

wire [3:0]  dbg_tile_fstate;
wire [15:0] dbg_tile_heartbeat, dbg_tile_gfx_ack_count, dbg_tile_last_pal;
wire [15:0] dbg_tile0_opaque_count;
wire [15:0] dbg_tile0_blackout_frame_count;
wire [15:0] dbg_tile0_blackout_scrollx, dbg_tile0_blackout_scrolly;
wire [15:0] dbg_tile0_watch_addr_changed_a, dbg_tile0_watch_word_changed_a;
wire [15:0] dbg_tile0_watch_addr_changed_b, dbg_tile0_watch_word_changed_b;
wire [15:0] dbg_tile0_watch_visit_count_a, dbg_tile0_watch_visit_count_b;
wire [9:0]  dbg_tile0_fetch_row_latched;
wire [8:0]  dbg_tile0_eff_row_latched;
wire        dbg_tile0_rowscroll_en_raw, dbg_tile0_rowselect_en_raw;
wire        dbg_tile0_rowscroll_en, dbg_tile0_rowselect_en;
wire        dbg_tile0_wr_bank, dbg_tile0_ready_bank;
wire [31:0] dbg_tile_last_word, dbg_tile_last_bytes;
wire [22:0] dbg_tile_last_addr;

wire [23:1] dbg_last_fetch_pc_s;
wire        dbg_cpu_alive_s;
wire [31:0] dbg_fetch_count_s;
synch_3 #(.WIDTH(23)) dbg_pc_cdc    (dbg_last_fetch_pc, dbg_last_fetch_pc_s, clk_74a);
synch_3               dbg_alive_cdc (dbg_cpu_alive, dbg_cpu_alive_s, clk_74a);
synch_3 #(.WIDTH(32)) dbg_fcnt_cdc  (dbg_fetch_count, dbg_fetch_count_s, clk_74a);

///////////////////////////////////////////////
// Bridge readback (debug only): 0x53 = status, 0x55 = ROM bytes downloaded,
// 0x57 = last fetched program address (word, x2 for byte addr) + alive toggle,
// 0x58 = completed-fetch count (liveness/heartbeat)
///////////////////////////////////////////////

always @(*) begin
  casex (bridge_addr)
    32'h53xxxxxx: bridge_rd_data = {30'h0, reset_core, pll_core_locked};
    32'h55xxxxxx: bridge_rd_data = {7'h0, rom_bytes_seen_s};
    32'h57xxxxxx: bridge_rd_data = {7'h0, dbg_last_fetch_pc_s, 1'b0, dbg_cpu_alive_s};
    32'h58xxxxxx: bridge_rd_data = dbg_fetch_count_s;
    32'hF8xxxxxx: bridge_rd_data = cmd_bridge_rd_data;
    default:      bridge_rd_data = 32'h0;
  endcase
end

///////////////////////////////////////////////
// Video — colour-bar test pattern, mcatadv's real 320x224 visarea (MAME:
// screen.set_visarea(0,319,0,223)), within Wolf-unit's proven 506x289 total
// envelope (~54.7Hz at clk_pix=8MHz). History: a SEGASYSC-ratio-derived
// envelope (420x262, ~72.7Hz -- see git history/prior comment for the
// derivation) showed a NEW real-hardware symptom, bars correct at the top
// of the screen but a solid red field (not black) covering the rest --
// consistent with a partial vertical-sync breakdown, not the total noise
// the original 400x252/~79.4Hz placeholder produced. Three real-hardware
// data points now: 54.7Hz clean, 72.7Hz partial breakdown, 79.4Hz full
// noise -- a scaler refresh-rate ceiling somewhere in that range is the
// working theory. Reverted to the 506x289 envelope (already confirmed
// clean at full-screen, just previously tested at the wrong 400x254 active
// area) with the correct 320x224 active area substituted in. Real timing
// TBD alongside the actual raster in Phase 3 -- ideally by finding the
// actual scaler ceiling rather than continuing to infer it indirectly.
///////////////////////////////////////////////

localparam int H_ACT = 320, H_FP = 10, H_SYNC = 43, H_BP = 133;
localparam int V_ACT = 224, V_FP = 28, V_SYNC = 3,  V_BP = 34;
localparam int H_TOTAL = H_ACT + H_FP + H_SYNC + H_BP;
localparam int V_TOTAL = V_ACT + V_FP + V_SYNC + V_BP;

reg [9:0] hc;
reg [9:0] vc;

always @(posedge clk_pix) begin
  if (hc == H_TOTAL - 1) begin
    hc <= 10'd0;
    vc <= (vc == V_TOTAL - 1) ? 10'd0 : vc + 10'd1;
  end else begin
    hc <= hc + 10'd1;
  end
end

wire hblank = (hc >= H_ACT);
wire vblank_bar = (vc >= V_ACT);
wire hsync = (hc >= (H_ACT + H_FP)) && (hc < (H_ACT + H_FP + H_SYNC));
wire vsync = (vc >= (V_ACT + V_FP)) && (vc < (V_ACT + V_FP + V_SYNC));

// 8 vertical colour bars across the active area
wire [2:0] bar = hc[8:6];
reg [7:0] bar_r, bar_g, bar_b;
always @(*) begin
  case (bar)
    3'd0: {bar_r, bar_g, bar_b} = 24'hFFFFFF; // white
    3'd1: {bar_r, bar_g, bar_b} = 24'hFFFF00; // yellow
    3'd2: {bar_r, bar_g, bar_b} = 24'h00FFFF; // cyan
    3'd3: {bar_r, bar_g, bar_b} = 24'h00FF00; // green
    3'd4: {bar_r, bar_g, bar_b} = 24'hFF00FF; // magenta
    3'd5: {bar_r, bar_g, bar_b} = 24'hFF0000; // red
    3'd6: {bar_r, bar_g, bar_b} = 24'h0000FF; // blue
    default: {bar_r, bar_g, bar_b} = 24'h202020; // dark grey
  endcase
end

wire video_active = ~(hblank | vblank_bar);

// ---- vblank IRQ: MAME wires this driver's main CPU as
// m_maincpu->set_vblank_int("screen", FUNC(mcatadv_state::irq1_line_hold)) -- a level-1
// autovectored interrupt raised once per frame at the start of vblank, held until the
// CPU acknowledges it. hc/vc live in clk_pix; the CPU/IRQ latch in mcatadv_top lives in
// clk_sys, so this crosses via the same level-CDC + edge-detect idiom already used for
// download_start above (safe here too: clk_sys is much faster than clk_pix, so a single
// clk_pix-wide pulse is held for many clk_sys cycles -- plenty for synch_3 to catch).
wire vblank_start_pix = (hc == 10'd0) && (vc == V_ACT[9:0]);
wire vblank_start_sys;
synch_3 vblank_cdc (vblank_start_pix, vblank_start_sys, clk_sys);
reg vblank_start_sys_d;
always @(posedge clk_sys) vblank_start_sys_d <= vblank_start_sys;
wire vblank_pulse = vblank_start_sys & ~vblank_start_sys_d;

// ---- frame-start pulse (vc==0, the true first line of active video) -- separate
// from vblank_pulse above on purpose. mcatadv_tile_render's shadow fetch_line counter
// resets on whichever pulse mcatadv_top feeds it and then free-runs off every
// subsequent line_start_pulse, INCLUDING the ones during blanking (line_start_pulse
// fires every real scanline, blanking or not). Resetting it at vblank_pulse (vc==V_ACT,
// the START of blanking) meant it had already counted up through the entire
// V_FP+V_SYNC+V_BP blanking region (65 lines here) by the time active video actually
// resumed at vc==0 -- so it began each frame already offset by 65 rows, not 0. Real
// hardware symptom: a band of tile content appearing near the TOP of the screen
// (whatever was really at VRAM row ~65) instead of wherever it actually belongs,
// while the genuinely-blank rows elsewhere rendered correctly as black. The CPU's own
// vblank IRQ (immediately above) is intentionally left alone -- vc==V_ACT is the
// textbook-correct moment for that, this bug was specific to the renderer's own line
// resync needing the ACTIVE-region start instead.
wire frame_start_pix = (hc == 10'd0) && (vc == 10'd0);
wire frame_start_sys;
synch_3 frame_start_cdc (frame_start_pix, frame_start_sys, clk_sys);
reg frame_start_sys_d;
always @(posedge clk_sys) frame_start_sys_d <= frame_start_sys;
wire frame_start_pulse = frame_start_sys & ~frame_start_sys_d;

// ---- tilemap renderer: line-start pulse (same CDC idiom as vblank_pulse above) --
// advances mcatadv_tile_render's own shadow line counter by exactly one per real
// scanline, without ever CDC'ing the multi-bit vc value itself (avoids bit-tearing
// on a fast-changing multi-bit bus crossing into the much-faster clk_sys domain).
wire line_start_pix = (hc == 10'd0);
wire line_start_sys;
synch_3 line_start_cdc (line_start_pix, line_start_sys, clk_sys);
reg line_start_sys_d;
always @(posedge clk_sys) line_start_sys_d <= line_start_sys;
wire line_start_pulse = line_start_sys & ~line_start_sys_d;

wire [7:0] tile0_r, tile0_g, tile0_b;

// Pipeline composited game video one clk_pix beat (timing hygiene).
reg [7:0] game_r, game_g, game_b;
always @(posedge clk_pix) begin
  game_r <= tile0_r;
  game_g <= tile0_g;
  game_b <= tile0_b;
end

reg        video_de_reg;
reg        video_hs_reg;
reg        video_vs_reg;
reg [23:0] video_rgb_reg;
reg        hs_prev, vs_prev;

assign video_rgb_clock    = clk_pix;
assign video_rgb_clock_90 = clk_pix_90;
assign video_de   = video_de_reg;
assign video_hs    = video_hs_reg;
assign video_vs    = video_vs_reg;
assign video_rgb   = video_rgb_reg;
assign video_skip  = 1'b0;

always @(posedge clk_pix) begin
  video_de_reg  <= video_active;
  video_rgb_reg <= video_active ? {game_r, game_g, game_b} : 24'h0;

  video_hs_reg <= ~hs_prev & hsync;
  video_vs_reg <= ~vs_prev & vsync;
  hs_prev <= hsync;
  vs_prev <= vsync;
end

///////////////////////////////////////////////
// SDRAM / DRAM pins — driven by mcatadv_top (u_mcatadv above). dram_clk still
// needs the DDIO forward from the phase-shifted PLL tap, same as Wolf-unit.
///////////////////////////////////////////////

pin_ddio_clk dram_clk_ddio (
  .datain_h(1'b1),
  .datain_l(1'b0),
  .outclock(clk_sdram),
  .dataout(dram_clk)
);

///////////////////////////////////////////////
// Sound — Z80 + YM2610 FM+ADPCM-A (jt10_fm_adpcm). ADPCM-B unused (no ROM).
///////////////////////////////////////////////

wire signed [15:0] audio_l_ym, audio_r_ym;
logic signed [15:0] audio_l_sys, audio_r_sys;

mcatadv_sound u_sound (
  .clk_sys(clk_sys),
  .clk_ym(clk_pix),
  .rst(reset_core),
  .soundlatch_data(soundlatch_data),
  .soundlatch_wr(soundlatch_wr),
  .soundlatch2_rd(soundlatch2_rd),
  .soundlatch2_data(soundlatch2_data),
  .soundlatch2_pending(),
  .z80_dl_wr(z80_dl_wr),
  .z80_dl_addr(z80_dl_addr),
  .z80_dl_data(z80_dl_data),
  .adpcm_rom_req(adpcm_rom_req_ym),
  .adpcm_rom_addr(adpcm_rom_addr_ym),
  .adpcm_rom_data(adpcm_rom_data_ym),
  .adpcm_rom_ack(adpcm_rom_ack_ym),
  .audio_l(audio_l_ym),
  .audio_r(audio_r_ym)
);

// YM only → I2S (CDC from clk_pix). Diagnostic latch chirp removed (beta.17):
// it made coin/jump/shoot all sound identical and masked real FM.
logic signed [15:0] ym_l_meta, ym_r_meta;
always @(posedge clk_sys) begin
  if (reset_core) begin
    ym_l_meta   <= 16'sh0;
    ym_r_meta   <= 16'sh0;
    audio_l_sys <= 16'sh0;
    audio_r_sys <= 16'sh0;
  end else begin
    ym_l_meta   <= audio_l_ym;
    ym_r_meta   <= audio_r_ym;
    audio_l_sys <= ym_l_meta;
    audio_r_sys <= ym_r_meta;
  end
end

sound_i2s #(
  .CHANNEL_WIDTH(16),
  .SIGNED_INPUT(1)
) sound_i2s (
  .clk_74a(clk_74a),
  .clk_audio(clk_sys),
  .audio_l(audio_l_sys),
  .audio_r(audio_r_sys),
  .audio_mclk(audio_mclk),
  .audio_lrck(audio_lrck),
  .audio_dac(audio_dac)
);

///////////////////////////////////////////////
// Clocks — reusing Wolf-unit's generated PLL taps for bring-up. Will be
// regenerated for MCatAdv's real 68000/pixel clocks once video timing is
// pinned down (Phase 2/3); outputs are unused numerically by this skeleton.
///////////////////////////////////////////////

wire clk_sys;
wire clk_pix;
wire clk_pix_90;
wire clk_sdram;
wire pll_core_locked;

mf_pllbase mp1 (
  .refclk   ( clk_74a ),
  .rst      ( 1'b0 ),
  .outclk_0 ( clk_sys ),
  .outclk_1 ( clk_pix ),
  .outclk_2 ( clk_pix_90 ),
  .outclk_3 ( clk_sdram ),
  .locked   ( pll_core_locked )
);

endmodule

`default_nettype wire
