`timescale 1 ns / 1 ps

// ============================================================================
// Module      : queue_prio_core
// Description : 8-Entry Hardware Min-Priority Queue (Parallel Sorted Shift Array)
//               - O(1) single-cycle PUSH, POP_MIN, simultaneous PUSH+POP, CLEAR
//               - 0-cycle combinational PEEK_MIN (slot[0] is always minimum)
//               - Natural FIFO tie-breaking for duplicate priority keys (<=)
//               - Configurable Unsigned / Signed (2's complement) comparison
//               - Optional DROP_MAX_ON_FULL (Bounded Top-8 Min-Queue mode)
// Target      : Xilinx Artix-7 (Digilent Arty A7-35T, 100 MHz)
// ============================================================================
module queue_prio_core #(
    parameter integer CAPACITY   = 8,
    parameter integer KEY_WIDTH  = 32,
    parameter integer DATA_WIDTH = 32
)(
    input  wire                                 clk,
    input  wire                                 rst_n,

    // Configuration
    input  wire                                 cfg_signed_mode,      // 0: unsigned, 1: signed
    input  wire                                 cfg_drop_max_on_full, // 0: reject on full, 1: drop max if in_key < slot[7]

    // Single-cycle command pulses
    input  wire                                 cmd_push,
    input  wire                                 cmd_pop,
    input  wire                                 cmd_clear,
    input  wire                                 cmd_clr_err,

    // Input entry for PUSH
    input  wire [KEY_WIDTH-1:0]                 in_key,
    input  wire [DATA_WIDTH-1:0]                in_data,

    // Peek output (0-cycle combinational, always slot[0])
    output wire [KEY_WIDTH-1:0]                 peek_key,
    output wire [DATA_WIDTH-1:0]                peek_data,

    // Pop output (latched on valid POP)
    output reg  [KEY_WIDTH-1:0]                 pop_key,
    output reg  [DATA_WIDTH-1:0]                pop_data,
    output reg                                  pop_valid,

    // Status outputs
    output wire                                 empty,
    output wire                                 full,
    output reg  [3:0]                           count,
    output wire [CAPACITY-1:0]                  valid_mask,
    output reg                                  err_overflow,
    output reg                                  err_underflow,

    // Debug outputs: all 8 slots flattened (Verilog-2001 compatible)
    output wire [CAPACITY*KEY_WIDTH-1:0]        dbg_key_flat,
    output wire [CAPACITY*DATA_WIDTH-1:0]       dbg_data_flat,

    // Direct hardware LED status outputs for Arty A7-35T
    output wire [3:0]                           led_count,
    output wire [2:0]                           led_status_rgb // [2]=Red, [1]=Green, [0]=Blue
);

    // ------------------------------------------------------------------------
    // Internal storage: 8 sorted slots (index 0 = minimum priority key)
    // ------------------------------------------------------------------------
    reg                  slot_valid [0:CAPACITY-1];
    reg [KEY_WIDTH-1:0]  slot_key   [0:CAPACITY-1];
    reg [DATA_WIDTH-1:0] slot_data  [0:CAPACITY-1];

    // ------------------------------------------------------------------------
    // Signed / Unsigned order-preserving key mapping:
    // Flip MSB when cfg_signed_mode == 1 so unsigned <= equals signed <=
    // ------------------------------------------------------------------------
    wire [KEY_WIDTH-1:0] in_key_cmp;
    assign in_key_cmp = {in_key[KEY_WIDTH-1] ^ cfg_signed_mode, in_key[KEY_WIDTH-2:0]};

    wire [CAPACITY-1:0] keep_left;
    wire [CAPACITY-1:0] after_pop_keep_left;

    genvar g;
    generate
        for (g = 0; g < CAPACITY; g = g + 1) begin : gen_cmp_and_dbg
            wire [KEY_WIDTH-1:0] slot_key_cmp;
            assign slot_key_cmp = {slot_key[g][KEY_WIDTH-1] ^ cfg_signed_mode, slot_key[g][KEY_WIDTH-2:0]};

            // <= guarantees FIFO stability: new item with equal key is placed AFTER existing items
            assign keep_left[g] = slot_valid[g] && (slot_key_cmp <= in_key_cmp);

            // Pack debug buses and valid mask
            assign valid_mask[g] = slot_valid[g];
            assign dbg_key_flat[(g+1)*KEY_WIDTH-1 : g*KEY_WIDTH]     = slot_valid[g] ? slot_key[g]  : {KEY_WIDTH{1'b0}};
            assign dbg_data_flat[(g+1)*DATA_WIDTH-1 : g*DATA_WIDTH]  = slot_valid[g] ? slot_data[g] : {DATA_WIDTH{1'b0}};
        end
    endgenerate

    // For simultaneous POP + PUSH: remaining items after removing slot[0] are slot[1..7]
    assign after_pop_keep_left = {1'b0, keep_left[CAPACITY-1:1]};

    // ------------------------------------------------------------------------
    // Combinational Status & Peek & Direct LED Outputs
    // ------------------------------------------------------------------------
    assign empty     = (count == 4'd0);
    assign full      = (count == CAPACITY[3:0]);
    assign peek_key  = slot_valid[0] ? slot_key[0]  : {KEY_WIDTH{1'b0}};
    assign peek_data = slot_valid[0] ? slot_data[0] : {DATA_WIDTH{1'b0}};

    wire any_err;
    assign any_err = err_overflow || err_underflow;

    assign led_count = count;
    // Mutually exclusive RGB status:
    //   Red   (bit 2): FULL or Error
    //   Green (bit 1): Active (1..7 items, no error)
    //   Blue  (bit 0): Empty (0 items, no error)
    assign led_status_rgb[2] = full || any_err;
    assign led_status_rgb[1] = (!empty) && (!full) && (!any_err);
    assign led_status_rgb[0] = empty && (!any_err);

    // ------------------------------------------------------------------------
    // Sequential State Update (1 clock cycle per operation)
    // ------------------------------------------------------------------------
    integer i;

    always @(posedge clk) begin
        if (!rst_n) begin
            for (i = 0; i < CAPACITY; i = i + 1) begin
                slot_valid[i] <= 1'b0;
                slot_key[i]   <= {KEY_WIDTH{1'b0}};
                slot_data[i]  <= {DATA_WIDTH{1'b0}};
            end
            count         <= 4'd0;
            pop_key       <= {KEY_WIDTH{1'b0}};
            pop_data      <= {DATA_WIDTH{1'b0}};
            pop_valid     <= 1'b0;
            err_overflow  <= 1'b0;
            err_underflow <= 1'b0;
        end else begin
            // Clear sticky errors if requested
            if (cmd_clr_err) begin
                err_overflow  <= 1'b0;
                err_underflow <= 1'b0;
            end

            // Priority 1: CLEAR resets queue and flags synchronously
            if (cmd_clear) begin
                for (i = 0; i < CAPACITY; i = i + 1) begin
                    slot_valid[i] <= 1'b0;
                    slot_key[i]   <= {KEY_WIDTH{1'b0}};
                    slot_data[i]  <= {DATA_WIDTH{1'b0}};
                end
                count         <= 4'd0;
                pop_key       <= {KEY_WIDTH{1'b0}};
                pop_data      <= {DATA_WIDTH{1'b0}};
                pop_valid     <= 1'b0;
                err_overflow  <= 1'b0;
                err_underflow <= 1'b0;

            // Priority 2: Simultaneous PUSH + POP (atomic pop-min and insert-new)
            end else if (cmd_push && cmd_pop) begin
                if (empty) begin
                    // Pop underflows, push inserts into slot[0]
                    err_underflow <= 1'b1;
                    pop_valid     <= 1'b0;
                    slot_valid[0] <= 1'b1;
                    slot_key[0]   <= in_key;
                    slot_data[0]  <= in_data;
                    count         <= 4'd1;
                end else begin
                    // Pop slot[0] and insert {in_key, in_data} into remaining sorted slot[1..7]
                    pop_key   <= slot_key[0];
                    pop_data  <= slot_data[0];
                    pop_valid <= 1'b1;
                    // count remains unchanged

                    for (i = 0; i < CAPACITY; i = i + 1) begin
                        if (after_pop_keep_left[i]) begin
                            // Only possible for i < CAPACITY-1 because after_pop_keep_left[CAPACITY-1] == 0
                            slot_valid[i] <= slot_valid[i+1];
                            slot_key[i]   <= slot_key[i+1];
                            slot_data[i]  <= slot_data[i+1];
                        end else if ((i == 0) || after_pop_keep_left[i-1]) begin
                            // Insertion point
                            slot_valid[i] <= 1'b1;
                            slot_key[i]   <= in_key;
                            slot_data[i]  <= in_data;
                        end else begin
                            // Elements to the right of insertion point stay in place
                            // (pop shifts left by 1, push shifts right by 1 -> net 0 shift)
                            slot_valid[i] <= slot_valid[i];
                            slot_key[i]   <= slot_key[i];
                            slot_data[i]  <= slot_data[i];
                        end
                    end
                end

            // Priority 3: PUSH only
            end else if (cmd_push) begin
                if (!full) begin
                    // Normal insertion into sorted position; count increments by 1
                    for (i = 0; i < CAPACITY; i = i + 1) begin
                        if (keep_left[i]) begin
                            slot_valid[i] <= slot_valid[i];
                            slot_key[i]   <= slot_key[i];
                            slot_data[i]  <= slot_data[i];
                        end else if ((i == 0) || keep_left[i-1]) begin
                            slot_valid[i] <= 1'b1;
                            slot_key[i]   <= in_key;
                            slot_data[i]  <= in_data;
                        end else begin
                            slot_valid[i] <= slot_valid[i-1];
                            slot_key[i]   <= slot_key[i-1];
                            slot_data[i]  <= slot_data[i-1];
                        end
                    end
                    count <= count + 4'd1;
                end else if (cfg_drop_max_on_full && (!keep_left[CAPACITY-1])) begin
                    // Bounded Top-8 Min-Queue mode: in_key < slot[7].key -> insert and drop slot[7]
                    for (i = 0; i < CAPACITY; i = i + 1) begin
                        if (keep_left[i]) begin
                            slot_valid[i] <= slot_valid[i];
                            slot_key[i]   <= slot_key[i];
                            slot_data[i]  <= slot_data[i];
                        end else if ((i == 0) || keep_left[i-1]) begin
                            slot_valid[i] <= 1'b1;
                            slot_key[i]   <= in_key;
                            slot_data[i]  <= in_data;
                        end else begin
                            slot_valid[i] <= slot_valid[i-1];
                            slot_key[i]   <= slot_key[i-1];
                            slot_data[i]  <= slot_data[i-1];
                        end
                    end
                    // count stays CAPACITY
                end else begin
                    // Queue is full (or incoming key >= current max in drop-max mode)
                    err_overflow <= 1'b1;
                end

            // Priority 4: POP only
            end else if (cmd_pop) begin
                if (!empty) begin
                    pop_key   <= slot_key[0];
                    pop_data  <= slot_data[0];
                    pop_valid <= 1'b1;

                    for (i = 0; i < CAPACITY - 1; i = i + 1) begin
                        slot_valid[i] <= slot_valid[i+1];
                        slot_key[i]   <= slot_key[i+1];
                        slot_data[i]  <= slot_data[i+1];
                    end
                    slot_valid[CAPACITY-1] <= 1'b0;
                    slot_key[CAPACITY-1]   <= {KEY_WIDTH{1'b0}};
                    slot_data[CAPACITY-1]  <= {DATA_WIDTH{1'b0}};

                    count <= count - 4'd1;
                end else begin
                    pop_valid     <= 1'b0;
                    err_underflow <= 1'b1;
                end
            end
        end
    end

endmodule
