// Tiny Tapeout top level
`default_nettype none
module tt_um_barrylee911_adc3542_ddr (
    input wire [7:0] ui_in,
    output wire [7:0] uo_out,
    input wire [7:0] uio_in,
    output wire [7:0] uio_out, uio_oe,
    input wire ena, clk, rst_n
);
    tt_um_sine_area_detector_adc3542_ddr core (
        .ui_in(ui_in),.uo_out(uo_out),.uio_in(uio_in),
        .uio_out(uio_out),.uio_oe(uio_oe),.ena(ena),.clk(clk),.rst_n(rst_n)
    );
endmodule
`default_nettype wire

// Readout core: input, selection, folded-phase count and output
// Timing-optimized version of the ADC3543 / 80 MHz / 7+7 DDR core.
// Derived from the preserved project_12bit.v lineage. LEVEL=1..23.
// Existing output pads, alternating TYPE, 80000-clock handoff, 3x9-bit frames.
//
// Three changes relative to the reference build (test/reference/project_adc3542_ddr_orig.v):
//   1. Reset path: rst_n and all other inputs are registered once before use, and
//      the measurement reset is registered before it fans out. No input pin
//      drives the large reset trees combinationally any more.
//   2. backend_process (22-bit compare + gating) is registered before it drives
//      the 2048-bit COUNT history enable; the selected sample is registered with it.
//   3. The 16-period amplitude sum uses meanabs_pipelined instead of the
//      single-cycle meanabs_candidate (identical integers, 3 cycles later).
// Output-side signals are delayed so that all of them see the same total
// latency. After reset release the pins equal the reference pins delayed by
// exactly OUT_LATENCY (=5) clock cycles. Asserting rst_n still clears the
// outputs on the next clock edge, as before.
`default_nettype none
module tt_um_sine_area_detector_adc3542_ddr #(
    parameter integer HANDOFF_WAIT_CYCLES = 80000,
    parameter integer INPUT_TWOS_COMPLEMENT = 1
) (
    input wire [7:0] ui_in,
    output wire [7:0] uo_out,
    input wire [7:0] uio_in,
    output wire [7:0] uio_out, uio_oe,
    input wire ena, clk, rst_n
);
    wire _unused = &{ena,uio_in_q[7:5],1'b0};

    // ---------------- (1) registered inputs ----------------
    reg [7:0] ui_in_q, uio_in_q;
    reg rst_q;
    always @(posedge clk) begin
        ui_in_q  <= ui_in;
        uio_in_q <= uio_in;
        rst_q    <= rst_n;
    end

    reg config_latched_valid;
    reg [4:0] config_level_latched;
    reg [21:0] decimation_terminal;
    always @(posedge clk) begin
        if (!rst_q) begin
            config_latched_valid <= 0;
            config_level_latched <= 0;
            decimation_terminal <= 0;
        end else if (!config_latched_valid &&
                     uio_in_q[4:0] >= 5'd1 && uio_in_q[4:0] <= 5'd23) begin
            config_latched_valid <= 1;
            config_level_latched <= uio_in_q[4:0];
            // One complete word every two clk edges. Select each 2^(LEVEL-1)th
            // complete word; never prescale the half-word receiver itself.
            decimation_terminal <= (22'd1 << (uio_in_q[4:0] - 5'd1)) - 22'd1;
        end
    end
    // LEVEL=0 cannot deliver a complete 14-bit word per clk on this interface.
    wire receiver_rst_n = rst_q && config_latched_valid;
    wire [13:0] sample14;
    wire sample_valid, rx_error, rx_locked;
    adc3542_rx7 #(.INPUT_TWOS_COMPLEMENT(INPUT_TWOS_COMPLEMENT)) receiver (
        .clk(clk), .rst_n(receiver_rst_n), .half_data(ui_in_q[6:0]),
        .dclk_level(ui_in_q[7]), .sample14(sample14), .sample_valid(sample_valid),
        .framing_error(rx_error), .locked(rx_locked)
    );
    // An error clears both measurement windows. Receiver stays active to
    // reacquire. No stale window survives a detected discontinuity.
    wire measurement_rst_n = receiver_rst_n && !rx_error;
    reg [21:0] decimation_count;
    wire complete_sample = sample_valid && measurement_rst_n && rx_locked;
    wire backend_select = complete_sample && (decimation_count == decimation_terminal);
    always @(posedge clk) begin
        if (!measurement_rst_n) decimation_count <= 0;
        else if (complete_sample) begin
            if (backend_select) decimation_count <= 0;
            else decimation_count <= decimation_count + 22'd1;
        end
    end

    // ---------------- (1)+(2) registered measurement reset and strobe ----------------
    // A complete word needs two half-words, so sample14 is stable for at least
    // two clocks; the registered copy below is taken in the same cycle as the
    // strobe and is therefore exactly the word the reference design processes.
    reg measurement_rst_q;      // drives the COUNT registers and amplitude stage A
    reg backend_process;        // registered strobe (same name as reference for tests)
    reg [13:0] sample_q;
    always @(posedge clk) begin
        measurement_rst_q <= measurement_rst_n;
        backend_process   <= backend_select;
        sample_q          <= sample14;
    end

    reg [2047:0] overlap_history;
    reg [10:0] history_pointer;
    reg [11:0] running_sum;
    reg window_full;
    wire sample_overlap = (sample_q[13] == history_pointer[10]);
    wire effective_oldest_overlap = window_full ? overlap_history[2047] : 1'b0;
    wire [11:0] slide_sum_next =
        (sample_overlap && !effective_oldest_overlap) ? running_sum + 12'd1 :
        (!sample_overlap && effective_oldest_overlap) ? running_sum - 12'd1 : running_sum;
    always @(posedge clk) begin
        if (!measurement_rst_q) begin
            history_pointer <= 0; running_sum <= 0; window_full <= 0;
        end else if (backend_process) begin
            history_pointer <= history_pointer + 11'd1;
            running_sum <= slide_sum_next;
            if (history_pointer == 11'd2047) window_full <= 1;
        end
    end
    // Match the prototype's unreset shift history. window_full masks old entries.
    always @(posedge clk) begin
        if (backend_process) overlap_history <= {overlap_history[2046:0], sample_overlap};
    end

    // ---------------- (3) pipelined amplitude accumulation ----------------
    wire [24:0] amplitude_sum;
    wire [28:0] amplitude_sum16;
    wire amplitude_valid, amplitude16_valid;
    meanabs_pipelined #(.INPUT_BITS(14)) amplitude_core (
        .clk(clk), .rst_n(measurement_rst_q), .sample_valid(backend_process), .sample(sample_q),
        .result_sum(amplitude_sum), .result_valid(amplitude_valid),
        .result_sum16(amplitude_sum16), .result16_valid(amplitude16_valid)
    );

    // ---------------- latency alignment for the output block ----------------
    // Relative to the reference design: inputs +1, COUNT state +2,
    // 16-period sum +5. Delay the remaining output-block inputs to +5.
    localparam integer OUT_LATENCY = 5;
    reg [10:0] area_d1, area_d2, area_d3;
    reg [3:0] rst_line, cfg_line, meas_line;
    wire [10:0] area_now = running_sum[11] ? 11'd2047 : running_sum[10:0];
    always @(posedge clk) begin
        area_d1 <= area_now; area_d2 <= area_d1; area_d3 <= area_d2;
        rst_line  <= {rst_line[2:0],  rst_q};
        cfg_line  <= {cfg_line[2:0],  config_latched_valid};
        meas_line <= {meas_line[2:0], measurement_rst_n};
    end
    wire [10:0] area_latest = area_d3;            // reference area_latest, 5 cycles late
    wire rst_out   = rst_line[3];                 // reference rst_n, 5 cycles late
    wire cfg_out   = cfg_line[3];
    wire meas_out  = meas_line[3];
    // Output registers also clear immediately when the reset pin is asserted.
    wire out_rst_n = rst_n && rst_out;

    localparam integer HANDOFF_CYCLES = (HANDOFF_WAIT_CYCLES < 1) ? 1 : HANDOFF_WAIT_CYCLES;
    localparam [16:0] HANDOFF_LAST = HANDOFF_CYCLES - 1;
    reg [16:0] handoff_count;
    reg output_ready;
    reg [10:0] output_data;
    reg output_kind;
    wire handoff_active = out_rst_n && cfg_out && !output_ready;
    wire send_peak = out_rst_n && output_ready && !output_kind;
    reg [26:0] amplitude_latest, amplitude_snapshot;
    reg amplitude_ready;
    reg [1:0] amplitude_fragment;
    always @(posedge clk) begin
        if (!out_rst_n) begin
            handoff_count <= 0; output_ready <= 0;
            output_data <= 0; output_kind <= 0;
        end else begin
            if (handoff_active) begin
                if (handoff_count == HANDOFF_LAST) output_ready <= 1;
                else handoff_count <= handoff_count + 17'd1;
            end
            output_kind <= send_peak;
            if (!send_peak) output_data <= meas_out ? area_latest : 11'd0;
            else if (!meas_out || !amplitude_ready)
                output_data <= {2'b11,9'd0};
            else case (amplitude_fragment)
                0: begin
                    amplitude_snapshot <= amplitude_latest;
                    output_data <= {2'b00,amplitude_latest[8:0]};
                end
                1: output_data <= {2'b01,amplitude_snapshot[17:9]};
                default: output_data <= {2'b10,amplitude_snapshot[26:18]};
            endcase
        end
        if (!meas_out) begin
            amplitude_latest <= 0; amplitude_snapshot <= 0;
            amplitude_ready <= 0; amplitude_fragment <= 0;
        end else begin
            if (amplitude16_valid) begin
                // Scale once, AFTER the full 29-bit 16-period integer accumulation.
                amplitude_latest <= amplitude_sum16[28:2];
                amplitude_ready <= 1;
            end
            if (send_peak) begin
                if (!amplitude_ready || amplitude_fragment == 2) amplitude_fragment <= 0;
                else amplitude_fragment <= amplitude_fragment + 1'b1;
            end
        end
    end
    assign uo_out = output_data[7:0];
    assign uio_out = {output_data[10:8],4'b0000,output_kind};
    assign uio_oe = output_ready ? 8'he1 : 8'he0;
endmodule
`default_nettype wire

// Seven-lane DDR receiver
`default_nettype none
// Single clk domain. clk MUST sample the stable centre of every DDR half-word.
// TI SBAS840C Fig 7-2, DEFAULT 14-bit mapper: DCLK=1 -> bits[6:0],
// then DCLK=0 -> bits[13:7]. Pins: D17..D11 -> half_data[0]..[6].
// This is a mesochronous, phase-constrained interface, NOT an async CDC.
module adc3542_rx7 #(
    parameter integer INPUT_TWOS_COMPLEMENT = 1
) (
    input wire clk, rst_n,
    input wire [6:0] half_data,
    input wire dclk_level,
    output reg [13:0] sample14,
    output reg sample_valid,
    output reg framing_error,
    output reg locked
);
    reg [6:0] lower;
    reg have_lower, seen, last_level;
    wire [13:0] assembled = {half_data, lower};
    always @(posedge clk) begin
        if (!rst_n) begin
            lower <= 0; have_lower <= 0; seen <= 0; last_level <= 0;
            sample14 <= 14'd8192; sample_valid <= 0;
            framing_error <= 0; locked <= 0;
        end else begin
            sample_valid <= 0;
            framing_error <= 0;
            seen <= 1;
            last_level <= dclk_level;
            if (seen && (dclk_level == last_level)) begin
                // Repeated marker: missing/repeated half, stopped clock, or bad phase.
                // Do not reuse either half. The next complete 1->0 pair reacquires.
                have_lower <= 0;
                framing_error <= 1;
                locked <= 0;
            end else if (dclk_level) begin
                lower <= half_data;
                have_lower <= 1;
            end else if (have_lower) begin
                sample14 <= assembled ^ (INPUT_TWOS_COMPLEMENT ? 14'h2000 : 14'h0000);
                sample_valid <= 1;
                have_lower <= 0;
                locked <= 1;
            end
        end
    end
endmodule
`default_nettype wire

// Pipelined amplitude accumulator
`default_nettype none
// Pipelined, numerically identical version of meanabs_candidate.
//
// meanabs_candidate performs, on the clock edge of the 2048th sample,
//   |x-mid| -> 25-bit block add -> 16:1 history read -> 29-bit add/subtract
// in a single cycle. That chain is the worst register-to-register setup path
// in the 80 MHz build. The 16-period sum only changes once per 2048 samples,
// so the same arithmetic is split over four stages here:
//   A: |x-mid| registered, block position advanced
//   B: block accumulation; block total registered at the period end
//   C: history write, expired block read from a register prepared in advance,
//      difference (new block - expired block) registered
//   D: 29-bit running sum updated with the registered difference
// Every result equals meanabs_candidate's result exactly, three clock cycles
// later. Each stage is reset by the module reset delayed by its stage index,
// so reset behaviour is the original behaviour shifted by the same amount.
module meanabs_pipelined #(parameter integer INPUT_BITS=14)(
 input wire clk, rst_n, sample_valid,
 input wire [INPUT_BITS-1:0] sample,
 output reg [INPUT_BITS+10:0] result_sum,
 output reg result_valid,
 output reg [INPUT_BITS+14:0] result_sum16,
 output reg result16_valid
);
 localparam integer SUMW = INPUT_BITS + 11;   // single-period sum width (25)
 localparam integer S16W = INPUT_BITS + 15;   // 16-period sum width (29)
 localparam [INPUT_BITS-1:0] MIDPOINT = {1'b1,{(INPUT_BITS-1){1'b0}}};

 // Reset delayed per stage (rst_s[0] = rst_n for stage A).
 reg rst_s1, rst_s2, rst_s3;
 always @(posedge clk) begin
   rst_s1 <= rst_n;
   rst_s2 <= rst_s1;
   rst_s3 <= rst_s2;
 end

 // ---------------- stage A ----------------
 reg [10:0] position;
 reg [INPUT_BITS-1:0] mag_a;
 reg valid_a, last_a;
 wire [INPUT_BITS-1:0] magnitude = sample[INPUT_BITS-1] ? sample-MIDPOINT : MIDPOINT-sample;
 always @(posedge clk) begin
   if (!rst_n) begin
     position <= 0; valid_a <= 0; last_a <= 0; mag_a <= 0;
   end else begin
     valid_a <= sample_valid;
     if (sample_valid) begin
       mag_a <= magnitude;
       last_a <= (position == 11'd2047);
       position <= position + 1'b1;
     end
   end
 end

 // ---------------- stage B ----------------
 reg [SUMW-1:0] accumulator;
 reg [SUMW-1:0] block_b;
 reg valid_b;
 wire [SUMW-1:0] updated = accumulator + {{(SUMW-INPUT_BITS){1'b0}}, mag_a};
 always @(posedge clk) begin
   if (!rst_s1) begin
     accumulator <= 0; valid_b <= 0; block_b <= 0;
   end else begin
     valid_b <= 0;
     if (valid_a) begin
       if (last_a) begin
         block_b <= updated; valid_b <= 1; accumulator <= 0;
       end else accumulator <= updated;
     end
   end
 end

 // ---------------- stage C ----------------
 reg [SUMW-1:0] history[0:15];
 reg [3:0] history_pointer;
 reg [4:0] history_count;
 reg [SUMW-1:0] expired_c;          // prepared one cycle ahead of use
 reg signed [SUMW:0] diff_c;        // new block - expired block
 reg valid_c, ready_c;
 always @(posedge clk) begin
   // History only changes at block ends (>= 2048 samples apart), so this
   // registered copy always holds the entry that the next block will expire.
   expired_c <= (history_count == 16) ? history[history_pointer] : {SUMW{1'b0}};
   if (!rst_s2) begin
     history_pointer <= 0; history_count <= 0;
     valid_c <= 0; ready_c <= 0; diff_c <= 0;
     result_sum <= 0; result_valid <= 0;
   end else begin
     valid_c <= 0; result_valid <= 0;
     if (valid_b) begin
       result_sum <= block_b; result_valid <= 1;
       history[history_pointer] <= block_b;
       history_pointer <= history_pointer + 1'b1;
       if (history_count < 16) history_count <= history_count + 1'b1;
       diff_c <= $signed({1'b0, block_b}) - $signed({1'b0, expired_c});
       valid_c <= 1;
       ready_c <= (history_count >= 15);
     end
   end
 end

 // ---------------- stage D ----------------
 reg [S16W-1:0] smooth_accumulator;
 wire [S16W-1:0] smooth_next = smooth_accumulator + {{(S16W-SUMW-1){diff_c[SUMW]}}, diff_c};
 always @(posedge clk) begin
   if (!rst_s3) begin
     smooth_accumulator <= 0; result_sum16 <= 0; result16_valid <= 0;
   end else begin
     result16_valid <= 0;
     if (valid_c) begin
       smooth_accumulator <= smooth_next;
       if (ready_c) begin result_sum16 <= smooth_next; result16_valid <= 1; end
     end
   end
 end
endmodule
`default_nettype wire
