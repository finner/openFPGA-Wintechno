# Bring-up plan — Magical Cat Adventure (Wintechno LINDA) on Pocket

## Phase 0 (current)

- [x] Scaffold openFPGA tree (APF, Quartus, dist JSON) — copied verbatim from
      Wolf-unit where generic (apf/, data_loader/unloader, sync_fifo, sound_i2s,
      pin_ddio_clk, core_bridge_cmd — none of that is Wolf-specific)
- [x] `core_top` bring-up: PLL (reusing Wolf's generated taps for now), APF
      bridge, 320x224 colour-bar test pattern, ROM-download byte counter
- [x] First Quartus compile + RBF_R (0 errors, 173 warnings — all benign)
- [ ] Hardware check: colour bars visible on real Pocket, no crash/black screen

## Phase 1 — Memory map + ROM packing

- [ ] Decide packed `game.rom` layout (68000 prog @ 0x000000-0x0FFFFF, sprite
      data 0x800000 across 6 ROMs, bg0/bg1 tile ROMs, Z80 prog, YM2610 ADPCM
      samples) — mirror MAME's `ROM_START(mcatadv)` regions
      (see `src/mame/misc/mcatadv.cpp` upstream)
- [ ] Prog ROM → SDRAM; sprite/bg ROM → CRAM0/CRAM1 (need to confirm total
      footprint fits both PSRAM chips — sprite data alone is up to 8 MiB)
- [ ] Write a `build_mcatadv_roms.py` packer (same idea as
      `../scripts/build_wolf_roms.py` / `build_umk3_roms.py` at repo root)

## Phase 2 — CPU path

- [ ] Instantiate an open 68000 core (fx68k / TG68 / ao68000 — pick one; none
      vendored yet) against the memory map above
- [ ] Z80 sound CPU + generic_latch-equivalent handshake (soundlatch/soundlatch2)
- [ ] Program ROM execute; confirm 68000 reaches attract-mode-equivalent state
      (watchdog / RAM signature check per the driver's "MASICAL CAT ADVENTURE"
      RAM-signature trivia note)

## Phase 3 — Video

- [ ] Two 038-tilemap-generator instances (vram_16x16 + vram_8x8 + lineram +
      vregs per MAME's `tmap038.cpp`) — start from Arcade-Cave_MiSTer's Chisel
      implementation as a behavioural reference, port/rewrite in SystemVerilog
      (its output is Verilog, but Quartus-friendliness needs checking)
- [ ] FX1037 sprite renderer — no donor RTL; implement directly from MAME's
      `draw_sprites()`: linear 4bpp ROM fetch per row, x/y flip, no scaling,
      priority via 2-bit `pri` field + per-pixel mask
- [ ] Priority/compositing to match `screen_update()`: 2 tilemaps (4 priority
      passes each, i|0x8) then sprites on top
- [ ] Replace Phase-0 colour bars with real framebuffer scanout; regenerate PLL
      for the correct pixel clock once raster timing is confirmed against a
      real PCB/MAME trace

## Phase 4 — Sound

- [ ] YM2610 (reuse an existing open implementation if one is already vendored
      elsewhere in this workspace; otherwise this is the next "no donor RTL"
      item after the sprite chip)
- [ ] Z80 soundlatch/soundlatch2 NMI + IRQ wiring per `mcatadv_sound_io_map`
- [ ] I2S audio path (reuse `sound_i2s.sv`, already scaffolded)

## Phase 5 — Polish

- [ ] Per-game DIP switches (Difficulty/Lives/Energy/Cabinet — see driver's
      `INPUT_PORTS_START(mcatadv)`)
- [ ] Variant support for `catt` (Japan) and `nost`/`nostj`/`nostk`
      (Nostradamus — same board family, ROT270, different sound-CPU map)
- [ ] NVRAM — none apparent in the driver (no `.nv` region); confirm

## Notes

- No MiSTer/openFPGA donor core exists for this exact PCB. The 038 tilemap
  generator is shared silicon with Cave's boards — Arcade-Cave_MiSTer is the
  best behavioural reference for that one component, but it's Chisel-derived
  Verilog, not a drop-in SystemVerilog module like Wolf-unit's blahm1d donor.
- No blitter/DMA on this hardware (unlike Wolf-unit's TMS34010) — CPU writes
  VRAM directly, video free-runs off it every frame. Structurally simpler video
  pipeline than Wolf-unit, but with zero prior FPGA implementation to check
  correctness against for the sprite chip specifically.
- Screen: 320x224 visible, 60 Hz, `ROT0` (mcatadv) — Nostradamus variant is
  `ROT270` (cabinet-rotated), lower priority than mcatadv/catt.
