// Exercise the actual YM registers, six decoders, cache, and CRAM arbiter.
// No game ROMs needed. 80 MHz system clock and 8 MHz YM clock.
`timescale 1ps/1ps
module tb_mcatadv_audio;
  bit sys, ym, rst = 1;
  always #6250 sys = !sys;
  always #62500 ym = !ym;
  bit [1:0] bus;
  bit [7:0] din;
  bit wr_n = 1;
  wire [19:0] addr, rom_addr;
  wire [5:0] voice;
  wire active, valid, req, ack, oe_n;
  wire [7:0] data;
  wire [15:0] rom_data;
  wire signed [15:0] left, right;
  wire [9:0] psg;
  jt10 chip (
    .clk(ym), .rst(rst), .cen(1'b1), .cs_n(1'b0), .wr_n(wr_n),
    .addr(bus), .din(din), .adpcmb_data(8'b0),
    .adpcma_voice(voice), .adpcma_active(active), .adpcma_addr(addr),
    .adpcma_roe_n(oe_n), .adpcma_valid(valid), .adpcma_data(data),
    .snd_left(left), .snd_right(right), .psg_snd(psg)
  );
  mcatadv_adpcm_cache cache (
    .clk(ym), .rst, .voice, .active, .addr, .valid, .data,
    .req, .rom_addr, .rom_data, .ack
  );
  wire rd_req, spr_ack;
  wire [22:0] rd_addr;
  bit [15:0] rd_data;
  bit rd_ack, blocked = 1;
  int line_time, delay_cycles, start_delay;
  initial begin
    if (!$value$plusargs("latency=%d",delay_cycles)) delay_cycles = 30;
    if (!$value$plusargs("delay=%d",start_delay)) start_delay = 0;
  end
  wire spr_busy = blocked || line_time >= 256;
  wire spr_req = line_time == 320;
  check_sprite_window sprites_test(.clk(sys), .ym, .rst, .line_time);
  mcatadv_cram_arb arb (
    .clk_sys(sys), .clk_ym(ym), .rst, .spr_busy, .spr_req,
    .spr_addr(23'h123456), .spr_ack, .aud_req(req),
    .aud_addr({3'b101,rom_addr}), .aud_data(rom_data), .aud_ack(ack),
    .rd_req, .rd_addr, .rd_data, .rd_ack
  );

  function automatic [7:0] sample_byte(input logic [19:0] a);
    return a[7:0] ^ a[15:8] ^ {a[19:16],4'h5};
  endfunction
  int latency, reads, sprites, requests;
  bit last_req;
  always @(posedge sys) if (!rst) begin
    line_time <= line_time == 5059 ? 0 : line_time + 1;
    rd_ack <= latency == 1;
    if (latency > 0) latency <= latency - 1;
    if (rd_req) begin
      if (latency || rd_ack) $fatal(1, "overlapping reads");
      latency <= delay_cycles;
      if (rd_addr == 23'h123456) begin
        if (line_time != 321) $fatal(1, "sprite read delayed");
        rd_data <= 16'h1234;
      end else begin
        if (blocked || line_time > 256 || rd_addr != {3'b101,rom_addr} || rd_addr[0])
          $fatal(1, "bad grant %h at %d", rd_addr, line_time);
        reads++;
        if ($test$plusargs("trace")) $display("%t grant %h line %d", $time,rd_addr,line_time);
        rd_data <= {sample_byte(rd_addr[19:0]+1'b1),sample_byte(rd_addr[19:0])};
      end
    end
    if (spr_ack) begin
      if (rd_data != 16'h1234) $fatal(1, "wrong sprite response");
      sprites++;
    end
  end

  task automatic write_reg(input bit part, input byte regno, input byte value);
    @(negedge ym);
    bus = {part,1'b0}; din = regno; wr_n = 0;
    repeat (4) @(negedge ym);
    wr_n = 1;
    repeat (16) @(negedge ym);
    bus = {part,1'b1}; din = value; wr_n = 0;
    repeat (4) @(negedge ym);
    wr_n = 1;
    repeat (100) @(negedge ym);
  endtask

  `define DRV chip.u_jt12.gen_adpcm.u_adpcm_a
  int count[6], misses, peak, psg_peak, fm_peak, fm_min, late_retries;
  bit playing, fm_on, replay;
  always @(posedge ym) if (!rst) begin
    if (req != last_req) requests++;
    last_req <= req;
    if (left !== right) $fatal(1, "not mono");
    if (playing && left > peak) peak = left;
    if (fm_on && !replay && left > fm_peak) fm_peak = left;
    if (fm_on && !replay && left < fm_min) fm_min = left;
    if (left == 32767 || left == -32768) $fatal(1, "test passage clipped");
    if (!playing && !fm_on && psg && left > psg_peak) psg_peak = left;
    if (`DRV.cen6 && !oe_n && !`DRV.clr_dec) begin
      for (int i=0; i<6; i++) if (voice[i]) begin
        if (!`DRV.decon) begin
          misses++;
          if (count[i] > 0) begin
            if (!replay) $fatal(1, "underflow ch%0d nibble %0d", i,count[i]);
            late_retries++;
          end
        end else begin
          int index;
          index = count[i] % 512;
          if (addr !== (i+1)*'h10100 + (index>>1) ||
              `DRV.nibble_sel !== index[0] ||
              `DRV.data !== (sample_byte(addr) >> (index[0] ? 0 : 4) & 8'hf))
            $fatal(1, "bad sample ch%0d nibble %0d addr=%h data=%h", i,count[i],addr,`DRV.data);
          count[i]++;
        end
      end
    end
  end

  // Directed gain and saturation tests independent of the synthetic ROM.
  bit start_frame;
  bit signed [15:0] pcm;
  bit signed [13:0] fm;
  bit [1:0] pan;
  wire signed [15:0] mixed;
  mcatadv_mixer mixer (
    .clk(ym), .rst, .clk_en(1'b1), .zero(start_frame),
    .s1_enters(1'b0), .s2_enters(1'b0), .s4_enters(1'b1),
    .alg(3'd7), .cur_ch(start_frame ? 3'd0 : 3'd1), .cur_op(2'd0),
    .rl(pan), .op_result(fm), .adpcm(pcm), .psg(10'b0), .mono(mixed)
  );
  task automatic frame(input integer a, f, p, expected);
    pcm = a; fm = f; pan = p;
    start_frame = 1;
    @(negedge ym);
    start_frame = 0;
    @(negedge ym);
    start_frame = 1;
    @(negedge ym);
    if (mixed !== expected) $fatal(1,"gain: %d != %d", mixed, expected);
  endtask
  initial begin
    wait (!rst);
    @(negedge ym);
    frame(1000, 4000, 3, 4000);
    frame(-1000, -4000, 1, -3500);
    frame(0, 4000, 2, 500);
    frame(0, 4000, 0, 0);
    frame(32767, 0, 3, 32767);
    frame(-32768, 0, 3, -32768);
  end

  initial begin
    repeat (512) @(negedge ym);
    rst = 0;
    write_reg(0,0,32);
    write_reg(0,7,'h3e);
    write_reg(0,8,15);
    repeat (6000) @(negedge ym);
    if (!psg_peak || reads) $fatal(1, "SSG absent or inactive voice fetching");
    write_reg(0,8,0);
    write_reg(1,1,63);
    for (int i=0; i<6; i++) begin
      write_reg(1,8+i,'hdf);
      write_reg(1,'h10+i,i+1);
      write_reg(1,'h18+i,i+1);
      write_reg(1,'h20+i,i+1);
      write_reg(1,'h28+i,i+1);
    end
    write_reg(1,0,'h3f);
    repeat (1200 + start_delay) @(negedge ym);
    if (!misses || reads) $fatal(1, "cold miss did not stall");
    playing = 1;
    blocked = 0;
    repeat (230000) @(negedge ym);
    for (int i=0; i<6; i++)
      if (count[i] != 512) $fatal(1, "ch%0d decoded %0d nibbles",i,count[i]);
    if (`DRV.flags !== 6'h3f || peak < 1000 || reads != requests || !sprites ||
        reads != 6*129 || req != ack)
      $fatal(1, "flags=%h peak=%d reads=%d requests=%d", `DRV.flags,peak,reads,requests);

    // Program an FM note on channel 1 with four carriers. Both polarities
    // must survive the mono fold after all ADPCM voices have ended.
    playing = 0;
    for (int i=0; i<4; i++) begin
      write_reg(0,'h31+4*i,1);
      write_reg(0,'h41+4*i,8);
      write_reg(0,'h51+4*i,31);
    end
    write_reg(0,'hb1,7);
    write_reg(0,'hb5,'hc0);
    write_reg(0,'ha5,'h22);
    write_reg(0,'ha1,'h69);
    write_reg(0,'h28,'hf1);
    fm_on = 1;
    repeat (50000) @(negedge ym);
    if (fm_peak < 100 || fm_min > -100) $fatal(1,"missing FM: %d..%d", fm_min, fm_peak);

    // Replay one sample over both synthesizers. Stall CRAM beyond the
    // lookahead depth; nibble ordering and the end flag must still be exact.
    replay = 1;
    write_reg(0,8,15);
    write_reg(0,'h1c,'h3f);
    write_reg(0,'h1c,0);
    write_reg(1,0,1);
    repeat (12000) @(negedge ym);
    if (count[0] <= 512 || `DRV.flags[0]) $fatal(1, "failed to retrigger");
    wait (line_time == 600);
    blocked = 1;
    repeat (6000) @(negedge ym);
    blocked = 0;
    repeat (215000) @(negedge ym);
    if (!late_retries || count[0] != 1024 || !`DRV.flags[0] || reads != requests)
      $fatal(1, "retry failure: late=%d count=%d flags=%h", late_retries, count[0], `DRV.flags);
    if (!sprites_test.checked) $fatal(1,"sprite scanout test incomplete");
    $display("PASS: six voices, %0d reads, %0d sprite grants, %0d cold retries, %0d forced retries",
             reads,sprites,misses-late_retries,late_retries);
    $display("SSG peak %0d, ADPCM peak %0d, FM %0d..%0d",psg_peak,peak,fm_min,fm_peak);
    $finish;
  end
endmodule

// Check the actual renderer separately from the worst-case bus load above.
// Two adjacent sprites (second flipped) and a third behind the first.
// A higher tile priority on the third must not override sprite masking.
module check_sprite_window(input bit clk, ym, rst, input int line_time);
  wire [13:0] src;
  logic [15:0] word_in;
  wire [22:0] addr;
  wire req, busy;
  wire [15:0] pixels;
  bit blank = 1;
  int lines, reads, latency;
  bit [9:0] col, row;
  wire opaque;
  wire [1:0] pri;
  wire [23:0] rgb;
  bit checked;
  mcatadv_sprite_render renderer (
    .clk_sys(clk), .clk_pix(ym), .rst, .line_start_pulse(line_time == 0 && lines<=15),
    .vblank_pulse(blank), .frame_start_pulse(!line_time && lines==15),
    .spriteram_rd_addr(src), .spriteram_rd_data(word_in),
    .vidregs0_in(16'd388), .vidregs1_in(16'd497), .vidregs2_in(16'b0),
    .gfx_rd_req(req), .gfx_rd_addr(addr), .spr_fetch_busy(busy),
    .gfx_rd_data(16'h1234), .gfx_rd_ack(latency == 1),
    .pal_rd_data(lines<=15 ? 16'h7c1f : 16'h03e0), .disp_col(col), .disp_row(row),
    .disp_rgb(rgb), .disp_pri(pri), .disp_opaque(opaque),
    .dbg_heartbeat(pixels)
  );
  initial begin
    for (int y=0; y<2; y++) begin
      wait(lines == 15 + 2*y);
      @(negedge ym);
      row = y;
      for (int x=0; x<=320; x++) begin
        col = x;
        @(negedge ym);
        if (pri !== (x<16 ? 1 : x<32 ? 2 : 0))
          $fatal(1,"sprite priority %0d,%0d: %0d",x,y,pri);
        if (opaque !== (x<32) || rgb !== (x>=32 ? 0 : y ? 24'hff0000 : 24'h00ffff))
          $fatal(1,"sprite pixel %0d,%0d: opaque=%b rgb=%h",x,y,opaque,rgb);
      end
      col = 0;
    end
    checked = 1;
  end
  always @(posedge clk) if (!rst) begin
    blank <= 0;
    case (src)
      8188: word_in <= 16'h4001;
      8189: word_in <= 1;
      8190,8191,8187,8182,8183: word_in <= 16'h1000;
      8184: word_in <= 16'h8080;
      8185: word_in <= 2;
      8186: word_in <= 16'h1010;
      8180: word_in <= 16'hc000;
      8181: word_in <= 3;
      default: word_in <= 0;
    endcase
    if (!line_time) lines++;
    if (lines == 14 && line_time > 0 && line_time <= 256 && busy)
      $fatal(1, "missing audio window");
    if (latency) latency <= latency - 1;
    if (req) begin
      if (!busy || latency || line_time < 320 ||
          addr != (1+(reads%12)/4)*'h80 + 2*(reads%4) + 8*(reads/12))
        $fatal(1, "unexpected sprite fetch: %h, read %d",addr,reads);
      latency <= 30;
      reads++;
    end
    if (lines == 15 && !line_time && (reads != 12 || pixels != 32))
      $fatal(1,"sprite deadline: reads %d, pixels %d",reads,pixels);
  end
endmodule
