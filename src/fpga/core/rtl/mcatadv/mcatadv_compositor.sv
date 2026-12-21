// LINDA draws BG0 then BG1 at each priority. The first opaque sprite
// claims its pixel even when hidden by a tile (handled by spr_mask).
module mcatadv_compositor (
  input  logic [23:0] tile0_rgb, tile1_rgb, spr_rgb,
  input  logic [1:0]  tile0_pri, tile1_pri, spr_pri,
  input  logic        tile0_opaque, tile1_opaque, spr_opaque,
  output logic [23:0] rgb
);
  // MAME compares (8 | sprite priority) > (8 | tile priority).
  // A transparent tile contributes no priority, even against sprite 0.
  always_comb begin
    if (spr_opaque && (!tile0_opaque || spr_pri > tile0_pri)
                   && (!tile1_opaque || spr_pri > tile1_pri))
      rgb = spr_rgb;
    else if (tile1_opaque && (!tile0_opaque || tile1_pri >= tile0_pri))
      rgb = tile1_rgb;
    else
      rgb = tile0_opaque ? tile0_rgb : 24'h0;
  end
endmodule
