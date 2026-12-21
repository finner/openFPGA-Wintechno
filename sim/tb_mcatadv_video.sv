// ROM-free LINDA compositor and double-buffer tests at 10 system clocks/pixel.
module tb_mcatadv_video;
  bit sys, pix, rst = 1;
  always #1 sys = !sys;
  always #10 pix = !pix;

  bit [1:0] p0, p1, ps;
  bit o0, o1, os;
  wire [23:0] result;
  localparam logic [23:0] BG0=24'h110000, BG1=24'h002200, SPR=24'h000033;
  mcatadv_compositor comp (
    .tile0_rgb(BG0), .tile1_rgb(BG1), .spr_rgb(SPR),
    .tile0_pri(p0), .tile1_pri(p1), .spr_pri(ps),
    .tile0_opaque(o0), .tile1_opaque(o1), .spr_opaque(os), .rgb(result)
  );
  initial begin
    // Reference painter's order: BG0 then BG1 per level; a sprite
    // must strictly beat the priority already painted at that pixel.
    for (int i=0; i<512; i++) begin
      int level;
      logic [23:0] expected;
      {o0,o1,os,p0,p1,ps} = i;
      level = -1;
      expected = 0;
      for (int j=0; j<4; j++) begin
        if (o0 && p0==j) begin expected=BG0; level=j; end
        if (o1 && p1==j) begin expected=BG1; level=j; end
      end
      if (os && int'(ps)>level) expected=SPR;
      #1;
      if (result !== expected) $fatal(1,"priority case %h: %h != %h",i,result,expected);
    end
  end

  bit [9:0] x,y;
  bit [15:0] scroll_x, scroll_y;
  bit [3:0] bank;
  bit line_start, frame_start, prefetch;
  wire [1:0] req, opaque;
  wire [22:0] addr[2];
  wire [23:0] rgb[2];
  wire [1:0] pri[2];
  wire [15:0] misses[2];
  bit [1:0] pending;
  bit owner;
  int delay_count;
  bit stall, stalled;
  wire ack = delay_count == 1 && (!stalled || line_start);
  // One shared CRAM port. Hold one BG0 response until the exact cycle
  // of a missed line kick to catch both lost ACKs and partial scanout.
  always @(posedge sys) begin
    pending <= pending | req;
    if (delay_count==0 && |pending) begin
      owner <= !pending[0];
      pending[!pending[0]] <= 0;
      delay_count <= 16;
      stalled <= stall && pending[0] && !misses[0];
    end else if (delay_count>1 || ack) delay_count <= delay_count-1;
  end
  for (genvar n=0; n<2; n++) begin : layer
    wire [11:0] va,pa;
    logic [15:0] vd,pd;
    // Priority encodes horizontal tile, red encodes graphics row,
    // green encodes the sampled palette bank.
    always @(posedge sys) begin
      vd <= va[0] ? 0 : {va[2:1],14'b0};
      pd <= {1'b0,pa[11:10],3'b0,pa[2:0],2'b0,5'b0};
    end
    wire [3:0] pen = {1'b0,addr[n][4:2]}+4'd1;
    mcatadv_tile_render #(.USE_LINE_BUFFER(1), .HALF_RATE_FETCH(n==1)) tile (
      .clk_sys(sys), .clk_pix(pix), .rst, .line_start_pulse(line_start),
      .frame_start_pulse(frame_start), .prefetch_pulse(prefetch),
      .scroll_x_raw(scroll_x), .scroll_y_raw(scroll_y), .pal_bank(bank),
      .vram_rd_addr(va), .vram_rd_data(vd), .pal_rd_addr(pa), .pal_rd_data(pd),
      .gfx_rd_req(req[n]), .gfx_rd_addr(addr[n]), .gfx_rd_data({4{pen}}),
      .gfx_rd_ack(ack && owner==n), .disp_col(x), .disp_row(y),
      .disp_rgb(rgb[n]), .disp_opaque(opaque[n]), .disp_pri(pri[n]),
      .dbg_deadline_miss_count(misses[n])
    );
  end

  function automatic logic [7:0] expand(input logic [2:0] value);
    return {value,value,value[2:1]};
  endfunction

  initial begin
    repeat(30) @(negedge pix);
    rst=0;
    for (int scene=1; scene<=3; scene++) begin
      scroll_x=404+16*scene;
      scroll_y=479+scene;
      bank=scene;
      for (int l=224; l<289+224; l++) begin
        y=l%289;
        // Change all live registers after the snapshot, before row 0
        // completes. They must not leak into the current frame.
        if (y==288) begin scroll_x=404; scroll_y=479; bank=0; end
        stall=scene==3 && y==0;
        for (int c=0; c<506; c++) begin
          x=c;
          if (!c) begin
            repeat(3) @(negedge sys);
            line_start=1; frame_start=y==0; prefetch=y==287;
            @(negedge sys);
            line_start=0; frame_start=0; prefetch=0;
          end
          @(negedge pix);
          if (y<224 && c<320) begin
            for (int n=0; n<2; n++) begin
              int row;
              logic [23:0] expected;
              row=n ? y & ~1 : y;
              if (!n && scene==3 && (y==1 || y==2)) row=y-1;
              expected={expand(row+scene+1),expand(scene*2),8'h00};
              if (!opaque[n] || rgb[n]!==expected || pri[n]!==2'(scene+c/16))
                $fatal(1,"scene %0d BG%0d (%0d,%0d): %h vs %h, pri=%d misses=%d",
                       scene,n,c,y,rgb[n],expected,pri[n],misses[n]);
            end
          end
        end
      end
    end
    if (misses[0]!=1 || misses[1]!=0) $fatal(1,"unexpected deadline miss counts");
    $display("PASS: 512 priority cases, 3 scene changes, both backgrounds and late ACK recovery");
    $finish;
  end
endmodule
