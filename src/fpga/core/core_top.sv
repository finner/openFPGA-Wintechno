//
// openFPGA Magical Cat Adventure (Wintechno LINDA board) — Phase-0 core_top
//
// Scaffold only: PLL, APF bridge, colour-bar test pattern, silent audio, and a
// ROM-download byte counter to prove the data path. No 68000 / Z80 / YM2610 /
// 038-tilemap / sprite RTL yet — see docs/BRINGUP.md for the planned phases.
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

// CRAM0/CRAM1/SRAM unused this phase — idle/tri-state until the ROM memory
// map (68000 prog, sprite ROM, bg0/bg1 ROM) is decided in Phase 2.
assign cram0_a = 6'h0; assign cram0_dq = {16{1'bZ}}; assign cram0_clk = 1'b0;
assign cram0_adv_n = 1'b1; assign cram0_cre = 1'b0;
assign cram0_ce0_n = 1'b1; assign cram0_ce1_n = 1'b1;
assign cram0_oe_n = 1'b1; assign cram0_we_n = 1'b1;
assign cram0_ub_n = 1'b1; assign cram0_lb_n = 1'b1;
assign cram1_a = 6'h0; assign cram1_dq = {16{1'bZ}}; assign cram1_clk = 1'b0;
assign cram1_adv_n = 1'b1; assign cram1_cre = 1'b0;
assign cram1_ce0_n = 1'b1; assign cram1_ce1_n = 1'b1;
assign cram1_oe_n = 1'b1; assign cram1_we_n = 1'b1;
assign cram1_ub_n = 1'b1; assign cram1_lb_n = 1'b1;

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
wire reset_core = ~reset_n | manual_reset | rst_por;

///////////////////////////////////////////////
// Bridge readback (debug only): 0x53 = status, 0x55 = ROM bytes downloaded
///////////////////////////////////////////////

always @(*) begin
  casex (bridge_addr)
    32'h53xxxxxx: bridge_rd_data = {30'h0, reset_core, pll_core_locked};
    32'h55xxxxxx: bridge_rd_data = {7'h0, rom_bytes_seen_s};
    32'hF8xxxxxx: bridge_rd_data = cmd_bridge_rd_data;
    default:      bridge_rd_data = 32'h0;
  endcase
end

///////////////////////////////////////////////
// Video — colour-bar test pattern, 320x224 active (Magical Cat Adventure's
// real visible area per MAME: screen.set_visarea(0,319,0,223)). Timing is a
// placeholder; will be replaced by the real 038-tilemap/sprite raster in
// Phase 3, same as Wolf-unit's Phase-0 bars were replaced later.
///////////////////////////////////////////////

localparam int H_ACT = 320, H_FP = 10, H_SYNC = 30, H_BP = 40;
localparam int V_ACT = 224, V_FP = 5,  V_SYNC = 3,  V_BP = 20;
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
  video_rgb_reg <= video_active ? {bar_r, bar_g, bar_b} : 24'h0;

  video_hs_reg <= ~hs_prev & hsync;
  video_vs_reg <= ~vs_prev & vsync;
  hs_prev <= hsync;
  vs_prev <= vsync;
end

///////////////////////////////////////////////
// SDRAM / DRAM pins — idle this phase
///////////////////////////////////////////////

assign dram_a     = 13'h0;
assign dram_ba    = 2'h0;
assign dram_dq     = {16{1'bZ}};
assign dram_dqm   = 2'b11;
assign dram_cke   = 1'b0;
assign dram_ras_n = 1'b1;
assign dram_cas_n = 1'b1;
assign dram_we_n  = 1'b1;

pin_ddio_clk dram_clk_ddio (
  .datain_h(1'b0),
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
