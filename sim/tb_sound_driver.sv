// Execute the downloaded program, including the NMI latch and memory-mapped YM.
module tb_sound_driver;
  bit sys, ym, rst=1, dl, wr, ack;
  logic [16:0] offset;
  logic [7:0] prog [0:131071], samples [0:1048575];
  logic [7:0] cmd;
  wire req;
  wire [19:0] addr;
  logic [15:0] data;
  wire signed [15:0] audio, right;
  mcatadv_sound dut (
    .clk_sys(sys), .clk_ym(ym), .rst(rst),
    .soundlatch_wr(wr), .soundlatch_data(cmd), .soundlatch2_rd(1'b0),
    .z80_dl_wr(dl), .z80_dl_addr(offset), .z80_dl_data(prog[offset]),
    .adpcm_rom_req(req), .adpcm_rom_addr(addr),
    .adpcm_rom_data(data), .adpcm_rom_ack(ack), .audio_l(audio), .audio_r(right)
  );
  always #1 sys = !sys;
  always #10 ym = !ym;
  bit prev, rd, bank4, fm_on, sample_on;
  logic [19:0] first_addr;
  logic [8:0] regno;
  int reads, cycles, peak, volume, maxout, nmi;
  wire signed [15:0] pcm = dut.u_ym.u_jt12.adpcmA_l;
  always @(posedge ym) if (rst) ack <= 0;
  else begin
    cycles++;
    if (right !== audio) $fatal(1,"mono output mismatch");
    if (req != ack) begin
      if (!reads) first_addr = addr;
      data <= {samples[addr|1], samples[addr&20'hffffe]};
      ack <= req;
      reads++;
    end
    if (dut.io_rd_80 && !rd) begin
      if (dut.z80_di !== cmd) $fatal(1,"NMI read %x, expected %x",dut.z80_di,cmd);
      nmi++;
    end
    rd <= dut.io_rd_80;
    if (dut.rom_ready) begin
      if (dut.rom_off[16:14] == 4) bank4 = 1;
      if (dut.z80_di !== prog[dut.rom_off])
        $fatal(1,"bad ROM: %x got %x expected %x",dut.rom_off,dut.z80_di,prog[dut.rom_off]);
    end
    if (dut.mem_wr && dut.ym_sel && !prev) begin
      if (!dut.z80_a[0]) regno = {dut.z80_a[1],dut.z80_do};
      else begin
        if (regno==9'h028 && |dut.z80_do[7:4]) fm_on = 1;
        if (regno==9'h100 && !dut.z80_do[7] && |dut.z80_do[5:0]) sample_on = 1;
        if ($test$plusargs("verbose")) $display("%d YM %x = %x",cycles,regno,dut.z80_do);
      end
    end
    prev <= dut.mem_wr && dut.ym_sel;
    volume = pcm;
    if (volume < 0) volume = -volume;
    if (volume>peak) peak=volume;
    volume = audio;
    if (volume < 0) volume = -volume;
    if (volume>maxout) maxout=volume;
  end
  // Replay commands observed on the main CPU bus. Reset between effects
  // so music or a previous sample cannot pass the output check.
  task automatic send(input logic [7:0] value, input int duration);
    cmd=value;
    nmi=0; reads=0; peak=0; maxout=0;
    fm_on=0; sample_on=0; bank4=0;
    @(negedge sys); wr=1;
    @(negedge sys); wr=0;
    repeat(duration) @(negedge ym);
    if (nmi!=1) $fatal(1,"cmd %x read %0d times",value,nmi);
  endtask

  task automatic effect(input logic [7:0] value, input logic [19:0] expected_addr);
    rst=1;
    repeat(512) @(negedge ym);
    rst=0;
    repeat(1000000) @(negedge ym);
    send(8'hef,500000);
    send(value,850000);
    if (!bank4 || maxout<100) $fatal(1,"cmd %x: bank4=%b peak=%0d",value,bank4,maxout);
    if (expected_addr != 0) begin
      if (!sample_on || reads<100 || first_addr!==expected_addr || peak<10)
        $fatal(1,"cmd %x: key=%b first=%x reads=%0d PCM=%0d",value,sample_on,first_addr,reads,peak);
    end else if (!fm_on || reads) $fatal(1,"expected FM-only effect %x",value);
    $display("PASS cmd %x: bank 4, FM=%b ADPCM=%b reads=%0d mono peak=%0d",
             value,fm_on,sample_on,reads,maxout);
  endtask

  string rom;
  int fd;
  initial begin
    if (!$value$plusargs("rom=%s",rom)) rom="dist/Assets/mcatadv/finn2k1.MCatAdv/game.rom";
    fd=$fopen(rom,"rb");
    if (!fd || $fseek(fd,'h100000,0) || $fread(prog,fd)!=131072) $fatal(1,"missing program");
    if ($fseek(fd,'h9a0000,0) || $fread(samples,fd)!=1048576) $fatal(1,"missing samples");
    $fclose(fd);
    for (int i=0;i<131072;i++) begin
      if (i%4==0) begin
        @(negedge sys); dl=0;
        repeat(3) @(negedge sys);
      end
      @(negedge sys); dl=1; offset=i;
    end
    @(negedge sys); dl=0;
    for (int i=0;i<65536;i++)
      if (dut.z80_rom[i/5][(i%5)*8 +: 8] !== prog[i<'hc000 ? i : i+'h4000])
        $fatal(1,"incorrect download at compact offset %x",i);
    effect(8'h1f,20'h2f700);
    effect(8'h1c,20'h2cb00);
    effect(8'h5f,0);
    $finish;
  end
endmodule
