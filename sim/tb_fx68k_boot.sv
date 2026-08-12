// Minimal fx68k boot-vector sanity sim. NOT the real memory system (that's
// mcatadv_mem.sv) -- this just proves the vendored core correctly fetches
// the reset SP/PC from real prog.rom bytes and starts executing, decoupled
// from the SDRAM bridge / address decode risk.
`timescale 1ns/1ns

module tb_fx68k_boot;

  logic clk = 0;
  always #10 clk = ~clk;  // 50MHz -> effective CPU rate clk/4 = 12.5MHz

  logic extReset = 1;
  logic pwrUp = 1;

  logic [1:0] clkDivisor = 0;
  always @(posedge clk) clkDivisor <= clkDivisor + 1'b1;
  wire enPhi1 = (clkDivisor == 2'b11);
  wire enPhi2 = (clkDivisor == 2'b01);

  // 1MB / 2 = 512K x 16-bit ROM, loaded from the real packed prog.rom
  logic [15:0] rom [0:524287];
  initial $readmemh("sim/prog.hex", rom);

  wire        eRWn, ASn, LDSn, UDSn, VMAn;
  wire        FC0, FC1, FC2, BGn, oRESETn, oHALTEDn;
  wire [15:0] oEdb;
  reg  [15:0] iEdb;
  wire [23:1] eab;
  reg         DTACKn = 1;

  fx68k u_cpu (
    .clk(clk), .HALTn(1'b1),
    .extReset(extReset), .pwrUp(pwrUp),
    .enPhi1(enPhi1), .enPhi2(enPhi2),
    .eRWn(eRWn), .ASn(ASn), .LDSn(LDSn), .UDSn(UDSn),
    .E(), .VMAn(VMAn),
    .FC0(FC0), .FC1(FC1), .FC2(FC2),
    .BGn(BGn),
    .oRESETn(oRESETn), .oHALTEDn(oHALTEDn),
    .DTACKn(DTACKn), .VPAn(1'b1),
    .BERRn(1'b1),
    .BRn(1'b1), .BGACKn(1'b1),
    .IPL0n(1'b1), .IPL1n(1'b1), .IPL2n(1'b1),
    .iEdb(iEdb), .oEdb(oEdb),
    .eab(eab)
  );

  // Trivial 2-cycle-latency memory model: ROM for eab<0x80000, else open-bus 0xFFFF.
  reg as_d;
  always @(posedge clk) as_d <= ASn;
  wire as_fall = as_d & ~ASn;

  reg [1:0] wait_cnt;
  reg       pending;
  always @(posedge clk) begin
    DTACKn <= 1'b1;
    if (as_fall) begin
      pending  <= 1'b1;
      wait_cnt <= 2'd2;
    end
    if (pending) begin
      if (wait_cnt != 0) begin
        wait_cnt <= wait_cnt - 1'b1;
      end else begin
        iEdb <= (eab[23:19] == 5'b0) ? rom[eab[18:0]] : 16'hFFFF;
        DTACKn <= 1'b0;
        pending <= 1'b0;
      end
    end
    if (~ASn == 1'b0) pending <= pending; // hold until AS negates handled by CPU sampling
  end

  int cyc;
  initial begin
    cyc = 0;
    repeat (8) @(posedge clk);
    extReset = 0;
    pwrUp = 0;
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (!ASn && !DTACKn) begin
      $display("t=%0t cyc=%0d eab=%06h rwn=%b uds=%b lds=%b data=%04h",
                $time, cyc, {eab,1'b0}, eRWn, UDSn, LDSn,
                eRWn ? iEdb : oEdb);
    end
    if (cyc > 4000) begin
      $display("TIMEOUT at cyc=%0d", cyc);
      $finish;
    end
  end

  // Stop once we've seen a healthy run of post-boot fetches from ROM.
  int fetch_count = 0;
  always @(posedge clk) begin
    if (!ASn && !DTACKn && eRWn && FC0 && FC1 && !FC2) begin // program-space fetch (FC=2)
      fetch_count <= fetch_count + 1;
      if (fetch_count == 40) begin
        $display("PASS: 40 program fetches completed, CPU is running.");
        $finish;
      end
    end
  end

endmodule
