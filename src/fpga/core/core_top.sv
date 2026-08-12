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

// CRAM0 now holds SPR+BG0+BG1 (see mcatadv_cram_top instantiation below).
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

// ---- GFX download: SPR -> CRAM1, BG0+BG1 -> CRAM0 ----
// Packed layout: SPR [0x120000,0x620000), BG [0x620000,0x920000). Splitting onto
// two PSRAM chips removes the hardware-confirmed sprite/tile contention that
// blacked out / corrupted tile0 when all three clients shared CRAM0.
localparam [24:0] SPR_START = 25'h120000;
localparam [24:0] SPR_END   = 25'h620000;  // exclusive (= BG_START)
localparam [24:0] BG_START  = 25'h620000;
localparam [24:0] BG_END    = 25'h920000;  // exclusive

wire        spr_byte_wr = rom_wr && (rom_addr >= SPR_START) && (rom_addr < SPR_END);
wire        bg_byte_wr  = rom_wr && (rom_addr >= BG_START)  && (rom_addr < BG_END);
wire [24:0] spr_local_addr_full = rom_addr - SPR_START;
wire [24:0] bg_local_addr_full  = rom_addr - BG_START;

reg         spr_dl_wr, bg_dl_wr;
reg  [22:0] spr_dl_addr, bg_dl_addr;
reg  [7:0]  spr_dl_data, bg_dl_data;
always @(posedge clk_sys) begin
  spr_dl_wr <= 1'b0;
  bg_dl_wr  <= 1'b0;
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
end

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

// Tile BG CRAM0
wire        gfx_rd_req;
wire [22:0] gfx_rd_addr;
wire [15:0] gfx_rd_data;
wire        gfx_rd_ack;
wire [15:0] dbg_req_pending_overwrite_count;
mcatadv_cram_top #(.CLK_MHZ(80.0)) u_bg_cram (
  .clk(clk_sys), .rst(reset_core), .cram_por(cram0_por),
  .dl_wr(bg_dl_wr), .dl_addr(bg_dl_addr), .dl_data(bg_dl_data), .dl_ack(),
  .rd_req(gfx_rd_req), .rd_addr(gfx_rd_addr),
  .rd_data(gfx_rd_data), .rd_ack(gfx_rd_ack),
  .dbg_wr_count(dbg_gfx_wr_count), .dbg_last_wr_addr(dbg_gfx_last_wr_addr),
  .dbg_req_pending_overwrite_count(dbg_req_pending_overwrite_count),
  .cram0_a(cram0_a), .cram0_dq(cram0_dq), .cram0_wait(cram0_wait),
  .cram0_clk(cram0_clk), .cram0_adv_n(cram0_adv_n), .cram0_cre(cram0_cre),
  .cram0_ce0_n(cram0_ce0_n), .cram0_ce1_n(cram0_ce1_n),
  .cram0_oe_n(cram0_oe_n), .cram0_we_n(cram0_we_n),
  .cram0_ub_n(cram0_ub_n), .cram0_lb_n(cram0_lb_n)
);

// Sprite SPR CRAM1 (dedicated; ports named cram0_* inside the module, remapped here)
wire        spr_gfx_rd_req;
wire [22:0] spr_gfx_rd_addr;
wire [15:0] spr_gfx_rd_data;
wire        spr_gfx_rd_ack;
wire [23:0] dbg_spr_wr_count;
wire [22:0] dbg_spr_last_wr_addr;
wire [15:0] dbg_spr_req_overwrite_count;
mcatadv_cram_top #(.CLK_MHZ(80.0)) u_spr_cram (
  .clk(clk_sys), .rst(reset_core), .cram_por(cram1_por),
  .dl_wr(spr_dl_wr), .dl_addr(spr_dl_addr), .dl_data(spr_dl_data), .dl_ack(),
  .rd_req(spr_gfx_rd_req), .rd_addr(spr_gfx_rd_addr),
  .rd_data(spr_gfx_rd_data), .rd_ack(spr_gfx_rd_ack),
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

wire [7:0]  soundlatch_data_unused;
wire        soundlatch_wr_unused;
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
  .soundlatch_data(soundlatch_data_unused), .soundlatch_wr(soundlatch_wr_unused),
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

// Pipeline composited game video (replaces the accidental delay the diag overlay
// used to add on the output path -- stabilizes pixels without needing overlay on).
reg [7:0] game_r, game_g, game_b;
always @(posedge clk_pix) begin
  game_r <= tile0_r;
  game_g <= tile0_g;
  game_b <= tile0_b;
end

// ---- debug signals, crossed into clk_pix so the on-screen overlay can show them ----
// (See mcatadv_diag_overlay.sv -- Wolf-unit's own answer to "no bridge-read tool
// available, the screen IS the debugger".)
wire        pll_locked_pix, reset_core_pix, cpu_alive_pix;
wire [24:0] rom_bytes_pix;
wire [31:0] fetch_count_pix;
wire [31:0] fetch1_info_pix, fetch2_info_pix, fetch3_info_pix;
wire [31:0] fetch4_info_pix, fetch5_info_pix, fetch6_info_pix, fetch7_info_pix;
synch_3               pll_locked_pix_cdc  (pll_core_locked,  pll_locked_pix,  clk_pix);
synch_3               reset_core_pix_cdc  (reset_core,       reset_core_pix,  clk_pix);
synch_3               cpu_alive_pix_cdc   (dbg_cpu_alive,    cpu_alive_pix,   clk_pix);
synch_3 #(.WIDTH(32)) fetch_count_pix_cdc (dbg_fetch_count,  fetch_count_pix, clk_pix);
// Tile renderer's write/CRAM/palette pipeline is now proven correct (real gfx bytes
// fetched, real address computed, palette lookup confirmed reading genuine
// uninitialized 0x0000, downstream video path confirmed with a gradient test) --
// rows 0-2 now investigate why the CPU hasn't progressed far enough into its own
// boot sequence to write real VRAM/palette data yet: min/max fetched PC since reset
// tells apart "stuck in a tight polling loop at a fixed address" from "still making
// genuine forward progress through a wider program region".
// Row0: last fetched program address (live -- moves if forward progress, holds if
// looping over a small range). eab (and therefore dbg_last_fetch_pc/pc_min/pc_max)
// is a WORD address -- the 68000 has no A0 pin, byte lane selection is via UDS/LDS
// instead -- so these need <<1 to show the BYTE address that matches ROM-offset
// disassembly. Previously displayed raw/unshifted, which read as exactly half the
// real byte address (0x1B7 shown -> actually byte 0x36E) and caused real confusion
// about where the CPU had actually gotten to.
synch_3 #(.WIDTH(25)) rom_bytes_pix_cdc (
  {1'h0, dbg_last_fetch_pc, 1'b0}, rom_bytes_pix, clk_pix
);
// Rows 1-6 repurposed for sprite-renderer debug: CPU health (row0/row7, min/max PC,
// bus activity) already thoroughly confirmed healthy in prior tests, not urgently
// needed right now. Two real bugs already fixed in the sprite pipeline (gfx_rd_addr/
// gfx_rd_req timing, the CRAM arbiter's extra latency) yet a real sprite (confirmed
// missing by the user -- a "demon" character on the night-sky story screen) still
// never shows up. These pin down exactly which stage is or isn't happening instead
// of guessing a third time.
// Row1: tile1 (BG1) LIVE fstate (upper nibble) / pixel-write heartbeat (lower 16
// bits). The first (frozen/one-shot-captured) dbg_tile1_fstate came back stuck at 0
// -- turned out to be a measurement artifact, not real: that capture only ever
// fires inside F_PAL_WRITE, which tile1 (heartbeat==0) never reaches, so it just
// sits at its reset value forever. This live version updates continuously instead
// -- expect some visual flicker from the naive CDC (see its port comment), but it
// should still be readable which single state it's stuck in across a few samples.
// State encoding: 0=IDLE 1=VRAM_ADDR_HI 2=VRAM_ADDR_LO 3=VRAM_CAP_HI 4=VRAM_CAP_LO
// 5=GFX_SETUP 6=GFX_ADDR 7=GFX_REQ0 8=GFX_WAIT0 9=GFX_REQ1 10=GFX_WAIT1 11=PAL_ADDR
// 12=PAL_RD 13=PAL_WRITE 14=NEXT_PIXEL 15=NEXT_COL.
synch_3 #(.WIDTH(32)) fetch1_pix_cdc ({12'h0, dbg_tile1_fstate_live, dbg_tile1_heartbeat}, fetch1_info_pix, clk_pix);
// Row2: sprite cache-drop count (upper 16 bits) / live active_count this frame
// (lower 9 bits of the 16). min_world_y==max_world_y==256 has now been observed in
// EVERY reading, attract mode and real gameplay alike -- suspiciously constant for
// genuinely different game states, pointing at the SPRITE_CAP=256 concurrent-entry
// cache silently dropping real entries (scan is highest-address-first, so a
// systematically full cache would always miss whatever's at the LOW-address end,
// exactly where a player character sprite conventionally lives) rather than a
// decode bug. If cap_drop_count is climbing and active_count sits at exactly 256
// every frame, that's confirmed -- the fix is raising SPRITE_CAP.
synch_3 #(.WIDTH(32)) fetch2_pix_cdc ({dbg_spr_cap_drop_count, 4'h0, dbg_spr_active_count}, fetch2_info_pix, clk_pix);
// Row3: tile0 heartbeat (upper 16 bits, every pixel write regardless of opacity) /
// tile0 opaque_count (lower 16 bits, only cur_nibble!=0 writes). User reports the
// picture is "mostly black, briefly flickering to real graphics" and specifically
// correlates with pressing RIGHT on the d-pad (points at X-scroll's coarse 8-pixel
// wraparound). If opaque_count stays near 0 while heartbeat climbs normally, real
// gfx data is reading as transparent (pen 0) almost all the time despite the fetch
// pipeline completing on schedule every line (deadline_miss already confirmed 0).
synch_3 #(.WIDTH(32)) fetch3_pix_cdc ({dbg_tile_heartbeat, dbg_tile0_opaque_count}, fetch3_info_pix, clk_pix);
// Row0 (overlay's 1st row, fed via fetch4): watch-column plain VISIT counters --
// visit_count_a (upper 16 bits, gfx_col==5) / visit_count_b (lower 16 bits,
// gfx_col==25). blackout_frame_count already answered (flat ~300-ish, just normal
// boot-time delay, not a real runtime blackout) -- deprioritized. Column A's
// addr_changed/word_changed (Row2) reading a surprising flat 0/0 needs this to tell
// apart "F_GFX_REQ0 never reached with gfx_col==5" (visit_count_a stays 0 too, a
// real state-machine stall/skip) from "reached constantly but address never
// differs" (visit_count_a climbs normally while addr_changed_a stays 0).
// Row0: tile0 deadline_miss (hi16) / fetch heartbeat low16 — if miss climbs and
// picture is vertical bars, fetch isn't finishing lines in time.
synch_3 #(.WIDTH(32)) fetch4_pix_cdc (
  {dbg_tile0_deadline_miss_count, dbg_tile_heartbeat}, fetch4_info_pix, clk_pix
);
// Row1: lineram enables + world Y diagnostic.
//   [27] rowscroll_en raw (vregs0 bit14)
//   [26] rowselect_en raw (vregs1 bit14)
//   [25] rowscroll_en effective (after FORCE_GLOBAL_SCROLL bypass)
//   [24] rowselect_en effective
//   [23] FORCE_GLOBAL_SCROLL (1=this build bypasses lineram)
//   [22:14] eff_row latched at line fetch (world pixel Y)
//   [13:4] fetch_row_latched (screen row being rendered)
synch_3 #(.WIDTH(32)) fetch5_pix_cdc (
  {dbg_tile0_rowscroll_en_raw, dbg_tile0_rowselect_en_raw,
   dbg_tile0_rowscroll_en, dbg_tile0_rowselect_en,
   1'b1,  // FORCE_GLOBAL_SCROLL=1 (lineram bypassed for stable fetch)
   1'b0, dbg_tile0_eff_row_latched, dbg_tile0_fetch_row_latched},
  fetch5_info_pix, clk_pix
);
// Row2 (overlay's 3rd row, fed via fetch6): "stuck column" watch A (fixed
// gfx_col=5) -- addr_changed_count (upper 16 bits) / word_changed_count (lower 16
// bits). req_pending_overwrite_count already confirmed a hard 0 on real hardware
// (request-overwrite race ruled out) -- deprioritized in favor of this more direct
// test. If addr_changed keeps climbing (the requested CRAM address DOES vary every
// scanline, as it should) while word_changed stays flat/low, that's conclusive
// proof the CRAM/PSRAM read path is returning STALE data for genuinely different
// addresses -- a bug downstream of this module. If addr_changed ALSO stays flat,
// the bug is upstream, in this module's own row/address computation instead.
synch_3 #(.WIDTH(32)) fetch6_pix_cdc (
  {dbg_tile0_watch_addr_changed_a, dbg_tile0_watch_word_changed_a}, fetch6_info_pix, clk_pix
);
// Row3 (overlay's 4th row, fed via fetch7): "stuck column" watch B (fixed
// gfx_col=25), same packing as Row2. dbg_spr_budget_skip_count already confirmed
// climbing (throttle engages) -- deprioritized. A second watch column, further
// into the tile row than A, checks whether the same addr-changes/word-doesn't
// pattern holds broadly or is specific to one column's particular address range.
synch_3 #(.WIDTH(32)) fetch7_pix_cdc (
  {dbg_tile0_watch_addr_changed_b, dbg_tile0_watch_word_changed_b}, fetch7_info_pix, clk_pix
);

wire [7:0] diag_r, diag_g, diag_b;
mcatadv_diag_overlay #(
  .H_ACT(H_ACT), .H_FP(H_FP), .H_SYNC(H_SYNC), .H_BP(H_BP),
  .V_ACT(V_ACT), .V_FP(V_FP), .V_SYNC(V_SYNC), .V_BP(V_BP)
) u_diag (
  .clk_pix(clk_pix), .hc(hc), .vc(vc), .video_active(video_active),
  .bar_r(game_r), .bar_g(game_g), .bar_b(game_b), // pipelined composited output
  .pll_locked(pll_locked_pix), .reset_core(reset_core_pix),
  .rom_bytes(rom_bytes_pix),
  .cpu_alive(cpu_alive_pix), .fetch_count(fetch_count_pix),
  .fetch1_info(fetch1_info_pix), .fetch2_info(fetch2_info_pix), .fetch3_info(fetch3_info_pix),
  .fetch4_info(fetch4_info_pix), .fetch5_info(fetch5_info_pix), .fetch6_info(fetch6_info_pix),
  .fetch7_info(fetch7_info_pix),
  .vid_r(diag_r), .vid_g(diag_g), .vid_b(diag_b)
);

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
  // Pipelined composited game video (stable output; diag overlay not mixed in).
  video_rgb_reg <= {game_r, game_g, game_b};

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
// Audio — silent this phase (no YM2610 yet)
///////////////////////////////////////////////

wire signed [15:0] audio_l = 16'sd0;
wire signed [15:0] audio_r = 16'sd0;

sound_i2s #(
  .CHANNEL_WIDTH(16),
  .SIGNED_INPUT(1)
) sound_i2s (
  .clk_74a(clk_74a),
  .clk_audio(clk_sys),
  .audio_l(audio_l),
  .audio_r(audio_r),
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
