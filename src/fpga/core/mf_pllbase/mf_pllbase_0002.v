`timescale 1ns/10ps
// MANUALLY EDITED 2026-08-10 (normally MegaWizard-generated, DO NOT regenerate via
// the IP wizard without preserving this change): outclk_0 (clk_sys) and outclk_3
// (clk_sdram) raised from 64MHz to 80MHz. This entire PLL was a Wolf-unit bring-up
// placeholder, explicitly documented in core_top.sv as "will be regenerated...once
// video timing is pinned down" -- that regeneration never happened, so mcatadv had
// been running its main system clock 20% slower than every timing calculation in
// this codebase assumed (comments throughout reference "~80MHz", "WDOG_TIMEOUT ...
// ~1s @ 80MHz", etc.) -- real measured value was 64MHz per Quartus's own build log
// ("Parameter output_clock_frequency0 = 64.000000 MHz"). This under-budget CRAM
// bandwidth was a likely contributor to tile0/tile1/sprite CRAM contention issues
// this session. outclk_3 (clk_sdram, the physical SDRAM clock pin via DDIO forward)
// MUST stay frequency-matched to outclk_0 -- only phase-shifted, per the SDRAM
// interfacing convention this project inherited from Wolf-unit -- so it was raised
// in lockstep; phase_shift3 recomputed proportionally (was 11719ps = 0.75 x the old
// 15625ps/64MHz period, now 9375ps = 0.75 x the new 12500ps/80MHz period) to
// preserve the same 270-degree phase relationship. outclk_1/outclk_2 (clk_pix /
// clk_pix_90, both 8MHz) deliberately left untouched -- video timing was already
// tuned and confirmed working this session, no reason to touch it here.
//
// NOT addressed by this change: sdram_stock.sv's own refresh-timing constants
// (cycles_per_refresh=780, sdram_startup_cycles=12100) were themselves designed
// for a ~96-100MHz clk_sys (see that file's own port comment) -- they've been
// running under-budget the ENTIRE project (currently ~12.2us real refresh interval
// at 64MHz vs. the ~7.8us JEDEC-standard interval that count was sized for), and
// remain under-budget even after this 80MHz bump (~9.75us, still short of 100MHz's
// target). Real SDRAM chips typically have some margin beyond strict spec, which is
// likely why this hasn't visibly manifested as corruption -- but it's a real,
// pre-existing latent risk, deliberately left unaddressed here (explicit user
// decision, given the stakes of touching the module behind all CPU memory) in favor
// of a dedicated, careful pass in a future session.
module  mf_pllbase_0002(

	// interface 'refclk'
	input wire refclk,

	// interface 'reset'
	input wire rst,

	// interface 'outclk0'
	output wire outclk_0,

	// interface 'outclk1'
	output wire outclk_1,

	// interface 'outclk2'
	output wire outclk_2,

	// interface 'outclk3'
	output wire outclk_3,

	// interface 'locked'
	output wire locked
);

	altera_pll #(
		.fractional_vco_multiplier("true"),
		.reference_clock_frequency("74.25 MHz"),
		.operation_mode("direct"),
		.number_of_clocks(4),
		.output_clock_frequency0("80.000000 MHz"),
		.phase_shift0("0 ps"),
		.duty_cycle0(50),
		.output_clock_frequency1("8.000000 MHz"),
		.phase_shift1("0 ps"),
		.duty_cycle1(50),
		.output_clock_frequency2("8.000000 MHz"),
		.phase_shift2("31250 ps"),
		.duty_cycle2(50),
		.output_clock_frequency3("80.000000 MHz"),
		.phase_shift3("9375 ps"),
		.duty_cycle3(50),
		.output_clock_frequency4("0 MHz"),
		.phase_shift4("0 ps"),
		.duty_cycle4(50),
		.output_clock_frequency5("0 MHz"),
		.phase_shift5("0 ps"),
		.duty_cycle5(50),
		.output_clock_frequency6("0 MHz"),
		.phase_shift6("0 ps"),
		.duty_cycle6(50),
		.output_clock_frequency7("0 MHz"),
		.phase_shift7("0 ps"),
		.duty_cycle7(50),
		.output_clock_frequency8("0 MHz"),
		.phase_shift8("0 ps"),
		.duty_cycle8(50),
		.output_clock_frequency9("0 MHz"),
		.phase_shift9("0 ps"),
		.duty_cycle9(50),
		.output_clock_frequency10("0 MHz"),
		.phase_shift10("0 ps"),
		.duty_cycle10(50),
		.output_clock_frequency11("0 MHz"),
		.phase_shift11("0 ps"),
		.duty_cycle11(50),
		.output_clock_frequency12("0 MHz"),
		.phase_shift12("0 ps"),
		.duty_cycle12(50),
		.output_clock_frequency13("0 MHz"),
		.phase_shift13("0 ps"),
		.duty_cycle13(50),
		.output_clock_frequency14("0 MHz"),
		.phase_shift14("0 ps"),
		.duty_cycle14(50),
		.output_clock_frequency15("0 MHz"),
		.phase_shift15("0 ps"),
		.duty_cycle15(50),
		.output_clock_frequency16("0 MHz"),
		.phase_shift16("0 ps"),
		.duty_cycle16(50),
		.output_clock_frequency17("0 MHz"),
		.phase_shift17("0 ps"),
		.duty_cycle17(50),
		.pll_type("General"),
		.pll_subtype("General")
	) altera_pll_i (
		.rst	(rst),
		.outclk	({outclk_3, outclk_2, outclk_1, outclk_0}),
		.locked	(locked),
		.fboutclk	( ),
		.fbclk	(1'b0),
		.refclk	(refclk)
	);
endmodule

