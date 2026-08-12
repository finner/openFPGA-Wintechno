// mcatadv_dpram.sv — word-wide, byte-writable dual-port RAM: CPU read/write port +
// an independent renderer read-only port. Used for tilemap VRAM and palette RAM.
//
// Two separate byte-lane arrays (hi/lo), each written as a WHOLE element only — the
// proven pattern from mcatadv_mem.sv's work RAM (Phase 2: a single byte-enabled
// 16-bit array reliably failed to infer block RAM in this toolchain; splitting into
// full-element-write byte lanes is what actually worked). Each array here has one
// read/write port (cpu_addr) and one more read-only port (rd_addr) — ordinary
// dual-port block RAM, not the pattern that caused trouble before.
`default_nettype none

module mcatadv_dpram #(
  parameter int ADDR_BITS = 12,
  parameter int DEPTH     = 4096
) (
  input  logic                  clk,

  input  logic [ADDR_BITS-1:0]  cpu_addr,
  input  logic [15:0]           cpu_wdata,
  input  logic                  cpu_we_hi,
  input  logic                  cpu_we_lo,
  output logic [15:0]           cpu_rdata,

  input  logic [ADDR_BITS-1:0]  rd_addr,
  output logic [15:0]           rd_data
);
  (* ramstyle = "no_rw_check" *) logic [7:0] mem_hi [0:DEPTH-1];
  (* ramstyle = "no_rw_check" *) logic [7:0] mem_lo [0:DEPTH-1];

  logic [7:0] cpu_rdata_hi, cpu_rdata_lo;
  always_ff @(posedge clk) begin
    if (cpu_we_hi) mem_hi[cpu_addr] <= cpu_wdata[15:8];
    cpu_rdata_hi <= mem_hi[cpu_addr];
  end
  always_ff @(posedge clk) begin
    if (cpu_we_lo) mem_lo[cpu_addr] <= cpu_wdata[7:0];
    cpu_rdata_lo <= mem_lo[cpu_addr];
  end
  assign cpu_rdata = {cpu_rdata_hi, cpu_rdata_lo};

  logic [7:0] rd_data_hi, rd_data_lo;
  always_ff @(posedge clk) begin
    rd_data_hi <= mem_hi[rd_addr];
    rd_data_lo <= mem_lo[rd_addr];
  end
  assign rd_data = {rd_data_hi, rd_data_lo};
endmodule
`default_nettype wire
