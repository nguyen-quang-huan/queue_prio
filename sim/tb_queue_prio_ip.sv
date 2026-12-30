`timescale 1 ns / 1 ps

// ============================================================================
// Testbench   : tb_queue_prio_ip
// Description : Comprehensive self-checking AXI4-Lite testbench for queue_prio_ip
//               Verifies:
//                 1. Reset state, IP_ID, LEDs, Underflow handling
//                 2. Unsorted 8-item Push, Peek, Overflow rejection, Pop ascending
//                 3. FIFO Tie-breaking stability for duplicate keys
//                 4. PUSH_AUTO_KEY 1-write push & synchronous CLEAR
//                 5. Signed 32-bit comparison mode (including INT32_MIN/INT32_MAX)
//                 6. Bounded Top-8 Min-Queue (DROP_MAX_ON_FULL)
//                 7. Atomic simultaneous PUSH + POP (empty, partial, full)
//                 8. AXI4-Lite skewed AW/W, stalled RREADY, and 200-op Golden Model
// ============================================================================
module tb_queue_prio_ip;

    localparam integer ADDR_W = 7;
    localparam integer DATA_W = 32;
    localparam integer CAP    = 8;

    // Register Offsets
    localparam [6:0] REG_CTRL          = 7'h00;
    localparam [6:0] REG_STATUS        = 7'h04;
    localparam [6:0] REG_CFG           = 7'h08;
    localparam [6:0] REG_DIN_KEY       = 7'h0C;
    localparam [6:0] REG_DIN_DATA      = 7'h10;
    localparam [6:0] REG_PUSH_AUTO_KEY = 7'h14;
    localparam [6:0] REG_PEEK_KEY      = 7'h18;
    localparam [6:0] REG_PEEK_DATA     = 7'h1C;
    localparam [6:0] REG_POP_KEY       = 7'h20;
    localparam [6:0] REG_POP_DATA      = 7'h24;
    localparam [6:0] REG_IP_ID         = 7'h28;
    localparam [6:0] REG_DBG_KEY_BASE  = 7'h40;
    localparam [6:0] REG_DBG_DATA_BASE = 7'h60;

    // Clock & Reset (100 MHz)
    reg aclk    = 1'b0;
    reg aresetn = 1'b0;
    always #5 aclk = ~aclk;

    // AXI4-Lite Signals
    reg  [ADDR_W-1:0] s_axi_awaddr  = 7'd0;
    reg  [2:0]        s_axi_awprot  = 3'd0;
    reg               s_axi_awvalid = 1'b0;
    wire              s_axi_awready;

    reg  [DATA_W-1:0] s_axi_wdata   = 32'd0;
    reg  [3:0]        s_axi_wstrb   = 4'hF;
    reg               s_axi_wvalid  = 1'b0;
    wire              s_axi_wready;

    wire [1:0]        s_axi_bresp;
    wire              s_axi_bvalid;
    reg               s_axi_bready  = 1'b0;

    reg  [ADDR_W-1:0] s_axi_araddr  = 7'd0;
    reg  [2:0]        s_axi_arprot  = 3'd0;
    reg               s_axi_arvalid = 1'b0;
    wire              s_axi_arready;

    wire [DATA_W-1:0] s_axi_rdata;
    wire [1:0]        s_axi_rresp;
    wire              s_axi_rvalid;
    reg               s_axi_rready  = 1'b0;

    wire [3:0]        led_count;
    wire [2:0]        led_status_rgb;

    // DUT Instantiation
    queue_prio_ip #(
        .C_S00_AXI_DATA_WIDTH (DATA_W),
        .C_S00_AXI_ADDR_WIDTH (ADDR_W),
        .C_QUEUE_CAPACITY     (CAP)
    ) dut (
        .led_count       (led_count),
        .led_status_rgb  (led_status_rgb),
        .s00_axi_aclk    (aclk),
        .s00_axi_aresetn (aresetn),
        .s00_axi_awaddr  (s_axi_awaddr),
        .s00_axi_awprot  (s_axi_awprot),
        .s00_axi_awvalid (s_axi_awvalid),
        .s00_axi_awready (s_axi_awready),
        .s00_axi_wdata   (s_axi_wdata),
        .s00_axi_wstrb   (s_axi_wstrb),
        .s00_axi_wvalid  (s_axi_wvalid),
        .s00_axi_wready  (s_axi_wready),
        .s00_axi_bresp   (s_axi_bresp),
        .s00_axi_bvalid  (s_axi_bvalid),
        .s00_axi_bready  (s_axi_bready),
        .s00_axi_araddr  (s_axi_araddr),
        .s00_axi_arprot  (s_axi_arprot),
        .s00_axi_arvalid (s_axi_arvalid),
        .s00_axi_arready (s_axi_arready),
        .s00_axi_rdata   (s_axi_rdata),
        .s00_axi_rresp   (s_axi_rresp),
        .s00_axi_rvalid  (s_axi_rvalid),
        .s00_axi_rready  (s_axi_rready)
    );

    // Statistics
    integer err_cnt   = 0;
    integer check_cnt = 0;

    task automatic check_eq(input [31:0] actual, input [31:0] expected, input string msg);
        begin
            check_cnt = check_cnt + 1;
            if (actual !== expected) begin
                $display("[FAIL] %s | actual=0x%08X (%0d), expected=0x%08X (%0d) @ %0t ns",
                         msg, actual, $signed(actual), expected, $signed(expected), $time);
                err_cnt = err_cnt + 1;
            end
        end
    endtask

    // ------------------------------------------------------------------------
    // AXI4-Lite Master BFM Tasks (with optional AW/W skew & RREADY stall)
    // ------------------------------------------------------------------------
    task automatic axi_write(
        input [ADDR_W-1:0] addr,
        input [DATA_W-1:0] data,
        input [3:0]        strb       = 4'hF,
        input integer      w_delay    = 0,
        input integer      b_delay    = 0
    );
        begin
            @(posedge aclk);
            s_axi_awaddr  <= addr;
            s_axi_awvalid <= 1'b1;
            if (w_delay == 0) begin
                s_axi_wdata  <= data;
                s_axi_wstrb  <= strb;
                s_axi_wvalid <= 1'b1;
            end else begin
                repeat (w_delay) @(posedge aclk);
                s_axi_wdata  <= data;
                s_axi_wstrb  <= strb;
                s_axi_wvalid <= 1'b1;
            end

            // Wait for handshake on AW & W
            fork
                begin
                    do @(posedge aclk); while (!s_axi_awready);
                    s_axi_awvalid <= 1'b0;
                end
                begin
                    do @(posedge aclk); while (!s_axi_wready);
                    s_axi_wvalid <= 1'b0;
                end
            join

            // Wait for BVALID with optional BREADY stall
            if (b_delay > 0) begin
                s_axi_bready <= 1'b0;
                while (!s_axi_bvalid) @(posedge aclk);
                repeat (b_delay) @(posedge aclk);
            end
            s_axi_bready <= 1'b1;
            while (!s_axi_bvalid) @(posedge aclk);
            check_eq({30'd0, s_axi_bresp}, 32'd0, "AXI BRESP OKAY");
            @(posedge aclk);
            s_axi_bready <= 1'b0;
        end
    endtask

    task automatic axi_read(
        input  [ADDR_W-1:0] addr,
        output [DATA_W-1:0] data,
        input  integer      r_delay = 0
    );
        begin
            @(posedge aclk);
            s_axi_araddr  <= addr;
            s_axi_arvalid <= 1'b1;
            do @(posedge aclk); while (!s_axi_arready);
            s_axi_arvalid <= 1'b0;

            if (r_delay > 0) begin
                s_axi_rready <= 1'b0;
                while (!s_axi_rvalid) @(posedge aclk);
                repeat (r_delay) @(posedge aclk);
            end
            s_axi_rready <= 1'b1;
            while (!s_axi_rvalid) @(posedge aclk);
            data = s_axi_rdata;
            check_eq({30'd0, s_axi_rresp}, 32'd0, "AXI RRESP OKAY");
            @(posedge aclk);
            s_axi_rready <= 1'b0;
        end
    endtask

    // High-level Queue Helper Tasks
    task automatic q_push(input [31:0] k, input [31:0] d);
        begin
            axi_write(REG_DIN_KEY, k);
            axi_write(REG_DIN_DATA, d);
            axi_write(REG_CTRL, 32'h0000_0001);
        end
    endtask

    task automatic q_pop(output [31:0] k, output [31:0] d, output [31:0] st);
        begin
            axi_write(REG_CTRL, 32'h0000_0002);
            axi_read(REG_STATUS, st);
            axi_read(REG_POP_KEY, k);
            axi_read(REG_POP_DATA, d);
        end
    endtask

    task automatic q_clear();
        begin
            axi_write(REG_CTRL, 32'h0000_0004);
        end
    endtask

    // ------------------------------------------------------------------------
    // Golden Reference Model (for Test 8: 200 Randomized Operations)
    // ------------------------------------------------------------------------
    reg        gm_valid [0:CAP-1];
    reg [31:0] gm_key   [0:CAP-1];
    reg [31:0] gm_data  [0:CAP-1];
    integer    gm_count;

    task automatic gm_clear();
        integer j;
        begin
            for (j = 0; j < CAP; j = j + 1) begin
                gm_valid[j] = 1'b0;
                gm_key[j]   = 32'd0;
                gm_data[j]  = 32'd0;
            end
            gm_count = 0;
        end
    endtask

    task automatic gm_push(input [31:0] k, input [31:0] d, input bit signed_mode);
        integer j, pos;
        bit cmp_le;
        begin
            if (gm_count < CAP) begin
                pos = gm_count;
                for (j = 0; j < gm_count; j = j + 1) begin
                    if (signed_mode)
                        cmp_le = ($signed(gm_key[j]) <= $signed(k));
                    else
                        cmp_le = (gm_key[j] <= k);
                    if (!cmp_le) begin
                        pos = j;
                        break;
                    end
                end
                for (j = gm_count; j > pos; j = j - 1) begin
                    gm_valid[j] = gm_valid[j-1];
                    gm_key[j]   = gm_key[j-1];
                    gm_data[j]  = gm_data[j-1];
                end
                gm_valid[pos] = 1'b1;
                gm_key[pos]   = k;
                gm_data[pos]  = d;
                gm_count = gm_count + 1;
            end
        end
    endtask

    task automatic gm_pop(output [31:0] k, output [31:0] d, output bit ok);
        integer j;
        begin
            if (gm_count > 0) begin
                k  = gm_key[0];
                d  = gm_data[0];
                ok = 1'b1;
                for (j = 0; j < CAP - 1; j = j + 1) begin
                    gm_valid[j] = gm_valid[j+1];
                    gm_key[j]   = gm_key[j+1];
                    gm_data[j]  = gm_data[j+1];
                end
                gm_valid[CAP-1] = 1'b0;
                gm_key[CAP-1]   = 32'd0;
                gm_data[CAP-1]  = 32'd0;
                gm_count = gm_count - 1;
            end else begin
                k  = 32'd0;
                d  = 32'd0;
                ok = 1'b0;
            end
        end
    endtask

    // ------------------------------------------------------------------------
    // Main Test Sequence
    // ------------------------------------------------------------------------
    reg [31:0] rdata, st, pk, pd, gk, gd;
    bit        gok;
    integer    idx, op, seed;
    reg [31:0] rand_key, rand_data;

    // Test vectors
    reg [31:0] t2_in_k  [0:7] = '{50, 10, 80, 5, 30, 99, 1, 25};
    reg [31:0] t2_in_d  [0:7] = '{32'hA0, 32'hA1, 32'hA2, 32'hA3, 32'hA4, 32'hA5, 32'hA6, 32'hA7};
    reg [31:0] t2_exp_k [0:7] = '{1, 5, 10, 25, 30, 50, 80, 99};
    reg [31:0] t2_exp_d [0:7] = '{32'hA6, 32'hA3, 32'hA1, 32'hA7, 32'hA4, 32'hA0, 32'hA2, 32'hA5};

    reg [31:0] t5_in_k  [0:7] = '{32'd0, 32'd100, 32'hFFFF_FFFF, 32'h8000_0000, 32'h7FFF_FFFF, -32'sd50, 32'd42, -32'sd50};
    reg [31:0] t5_in_d  [0:7] = '{1, 2, 3, 4, 5, 6, 7, 8};
    reg [31:0] t5_exp_k [0:7] = '{32'h8000_0000, -32'sd50, -32'sd50, 32'hFFFF_FFFF, 32'd0, 32'd42, 32'd100, 32'h7FFF_FFFF};
    reg [31:0] t5_exp_d [0:7] = '{4, 6, 8, 3, 1, 7, 2, 5};

    initial begin
        $display("====================================================================");
        $display("  Starting Comprehensive Verification of queue_prio_ip (8-Entry Min-PQ)");
        $display("====================================================================");

        // Hold reset for 5 cycles
        aresetn = 1'b0;
        repeat (5) @(posedge aclk);
        aresetn = 1'b1;
        repeat (2) @(posedge aclk);

        // ====================================================================
        // TEST 1: Reset State, IP_ID, LEDs, Underflow Handling
        // ====================================================================
        $display("[TEST 1] Reset state, IP_ID, LEDs & Empty Underflow...");
        axi_read(REG_IP_ID, rdata);
        check_eq(rdata, 32'h5150_0108, "IP_ID matches 0x51500108");

        axi_read(REG_STATUS, st);
        check_eq(st[0], 1'b1, "EMPTY == 1 after reset");
        check_eq(st[1], 1'b0, "FULL == 0 after reset");
        check_eq(st[11:8], 4'd0, "COUNT == 0 after reset");
        check_eq(st[19:16], 4'd8, "CAPACITY == 8");
        check_eq(st[31:24], 8'h00, "VALID_MASK == 0x00");
        check_eq({28'd0, led_count}, 32'd0, "led_count == 0");
        check_eq({29'd0, led_status_rgb}, 32'b001, "RGB == Blue when empty");

        // Pop on empty -> underflow
        q_pop(pk, pd, st);
        check_eq(st[3], 1'b1, "ERR_UNDERFLOW == 1 on empty pop");
        check_eq(st[4], 1'b0, "POP_VALID == 0 on empty pop");
        check_eq({29'd0, led_status_rgb}, 32'b100, "RGB == Red on underflow error");

        // Clear error flag
        axi_write(REG_CTRL, 32'h0000_0008);
        axi_read(REG_STATUS, st);
        check_eq(st[3], 1'b0, "ERR_UNDERFLOW cleared by CMD_CLR_ERR");
        check_eq({29'd0, led_status_rgb}, 32'b001, "RGB returns to Blue");

        // ====================================================================
        // TEST 2: Unsorted 8-Item Push, Non-destructive Peek, Overflow, Pop All
        // ====================================================================
        $display("[TEST 2] 8-item unsorted Push, Peek, Overflow reject & sorted Pop...");
        for (idx = 0; idx < 8; idx = idx + 1) begin
            q_push(t2_in_k[idx], t2_in_d[idx]);
            axi_read(REG_STATUS, st);
            check_eq(st[11:8], idx + 1, "COUNT increments on push");
            check_eq({28'd0, led_count}, idx + 1, "led_count matches COUNT");
            if (idx < 7)
                check_eq({29'd0, led_status_rgb}, 32'b010, "RGB == Green while active (1..7)");
            else
                check_eq({29'd0, led_status_rgb}, 32'b100, "RGB == Red when FULL (8/8)");
        end

        // Check FULL & VALID_MASK
        axi_read(REG_STATUS, st);
        check_eq(st[1], 1'b1, "FULL == 1 at 8 items");
        check_eq(st[31:24], 8'hFF, "VALID_MASK == 0xFF");

        // Non-destructive PEEK twice
        axi_read(REG_PEEK_KEY, pk);
        axi_read(REG_PEEK_DATA, pd);
        check_eq(pk, 32'd1, "PEEK_KEY == 1");
        check_eq(pd, 32'hA6, "PEEK_DATA == 0xA6");
        axi_read(REG_PEEK_KEY, pk);
        axi_read(REG_STATUS, st);
        check_eq(st[11:8], 4'd8, "PEEK does not modify COUNT");

        // Inspect all 8 internal hardware slots
        for (idx = 0; idx < 8; idx = idx + 1) begin
            axi_read(REG_DBG_KEY_BASE + idx*4, pk);
            axi_read(REG_DBG_DATA_BASE + idx*4, pd);
            check_eq(pk, t2_exp_k[idx], "DBG_KEY sorted ascending");
            check_eq(pd, t2_exp_d[idx], "DBG_DATA matches key");
        end

        // Push 9th item when FULL -> must reject and set ERR_OVERFLOW
        q_push(32'd0, 32'hBAD0_0000);
        axi_read(REG_STATUS, st);
        check_eq(st[2], 1'b1, "ERR_OVERFLOW == 1 on 9th push");
        check_eq(st[11:8], 4'd8, "COUNT stays 8 after overflow");
        axi_read(REG_PEEK_KEY, pk);
        check_eq(pk, 32'd1, "Minimum unchanged after overflow rejection");
        axi_write(REG_CTRL, 32'h0000_0008); // clear overflow

        // Pop all 8 items -> must come out in exact ascending order
        for (idx = 0; idx < 8; idx = idx + 1) begin
            q_pop(pk, pd, st);
            check_eq(st[4], 1'b1, "POP_VALID == 1");
            check_eq(pk, t2_exp_k[idx], "POP_KEY ascending order");
            check_eq(pd, t2_exp_d[idx], "POP_DATA matches payload");
            check_eq(st[11:8], 7 - idx, "COUNT decrements on pop");
        end
        axi_read(REG_STATUS, st);
        check_eq(st[0], 1'b1, "EMPTY == 1 after popping all 8");

        // ====================================================================
        // TEST 3: FIFO Tie-Breaking Stability (Duplicate Keys)
        // ====================================================================
        $display("[TEST 3] FIFO tie-breaking stability on duplicate keys...");
        q_push(20, 32'h101);
        q_push(10, 32'h201);
        q_push(20, 32'h102);
        q_push(10, 32'h202);
        q_push(20, 32'h103);
        q_push(10, 32'h203);

        q_pop(pk, pd, st); check_eq(pk, 10, "Tie pop 0 key"); check_eq(pd, 32'h201, "Tie pop 0 FIFO");
        q_pop(pk, pd, st); check_eq(pk, 10, "Tie pop 1 key"); check_eq(pd, 32'h202, "Tie pop 1 FIFO");
        q_pop(pk, pd, st); check_eq(pk, 10, "Tie pop 2 key"); check_eq(pd, 32'h203, "Tie pop 2 FIFO");
        q_pop(pk, pd, st); check_eq(pk, 20, "Tie pop 3 key"); check_eq(pd, 32'h101, "Tie pop 3 FIFO");
        q_pop(pk, pd, st); check_eq(pk, 20, "Tie pop 4 key"); check_eq(pd, 32'h102, "Tie pop 4 FIFO");
        q_pop(pk, pd, st); check_eq(pk, 20, "Tie pop 5 key"); check_eq(pd, 32'h103, "Tie pop 5 FIFO");

        // ====================================================================
        // TEST 4: PUSH_AUTO_KEY Single-Write Path & CLEAR
        // ====================================================================
        $display("[TEST 4] PUSH_AUTO_KEY single-write path & CLEAR...");
        axi_write(REG_DIN_DATA, 32'h5555_AAAA);
        axi_write(REG_PUSH_AUTO_KEY, 32'd40);
        axi_write(REG_PUSH_AUTO_KEY, 32'd12);
        axi_write(REG_PUSH_AUTO_KEY, 32'd77);
        axi_write(REG_PUSH_AUTO_KEY, 32'd3);

        axi_read(REG_STATUS, st);
        check_eq(st[11:8], 4'd4, "COUNT == 4 after 4 PUSH_AUTO_KEY writes");
        axi_read(REG_DIN_KEY, rdata);
        check_eq(rdata, 32'd3, "DIN_KEY mirrors last PUSH_AUTO_KEY");
        axi_read(REG_PEEK_KEY, pk);
        axi_read(REG_PEEK_DATA, pd);
        check_eq(pk, 32'd3, "PEEK_KEY == 3");
        check_eq(pd, 32'h5555_AAAA, "PEEK_DATA uses DIN_DATA");

        q_clear();
        axi_read(REG_STATUS, st);
        check_eq(st[0], 1'b1, "EMPTY == 1 after CLEAR");
        check_eq(st[4], 1'b0, "POP_VALID == 0 after CLEAR");
        check_eq(st[11:8], 4'd0, "COUNT == 0 after CLEAR");

        // ====================================================================
        // TEST 5: Signed 32-bit Mode (CFG.SIGNED_MODE = 1)
        // ====================================================================
        $display("[TEST 5] Signed 32-bit comparison mode...");
        axi_write(REG_CFG, 32'h0000_0001);
        for (idx = 0; idx < 8; idx = idx + 1) begin
            q_push(t5_in_k[idx], t5_in_d[idx]);
        end
        for (idx = 0; idx < 8; idx = idx + 1) begin
            q_pop(pk, pd, st);
            check_eq(pk, t5_exp_k[idx], "Signed POP_KEY ascending");
            check_eq(pd, t5_exp_d[idx], "Signed POP_DATA FIFO order");
        end
        axi_write(REG_CFG, 32'h0000_0000); // back to unsigned

        // ====================================================================
        // TEST 6: Bounded Top-8 Mode (CFG.DROP_MAX_ON_FULL = 1)
        // ====================================================================
        $display("[TEST 6] Bounded Top-8 Min-Queue (DROP_MAX_ON_FULL=1)...");
        axi_write(REG_CFG, 32'h0000_0002);
        for (idx = 1; idx <= 8; idx = idx + 1) begin
            q_push(idx * 10, idx);
        end
        // Queue is [10,20,30,40,50,60,70,80]. Push 25 -> drops 80, no overflow!
        q_push(25, 32'h99);
        axi_read(REG_STATUS, st);
        check_eq(st[2], 1'b0, "No overflow when replacing max in DROP_MAX mode");
        check_eq(st[11:8], 4'd8, "COUNT stays 8");
        axi_read(REG_DBG_KEY_BASE + 7*4, pk);
        check_eq(pk, 32'd70, "Old max 80 dropped; new slot[7] == 70");
        axi_read(REG_DBG_KEY_BASE + 2*4, pk);
        check_eq(pk, 32'd25, "25 inserted at slot[2]");

        // Push 70 (>= slot[7]) -> rejected with ERR_OVERFLOW
        q_push(70, 32'h88);
        axi_read(REG_STATUS, st);
        check_eq(st[2], 1'b1, "Overflow set when key >= slot[7] in DROP_MAX mode");
        q_clear();
        axi_write(REG_CFG, 32'h0000_0000);

        // ====================================================================
        // TEST 7: Atomic Simultaneous PUSH + POP (CTRL = 2'b11)
        // ====================================================================
        $display("[TEST 7] Simultaneous atomic PUSH + POP...");
        // 7a: On EMPTY queue -> pop underflows, push succeeds into slot[0]
        axi_write(REG_DIN_KEY, 32'd100);
        axi_write(REG_DIN_DATA, 32'hF1);
        axi_write(REG_CTRL, 32'h0000_0003);
        axi_read(REG_STATUS, st);
        check_eq(st[3], 1'b1, "Empty PUSH+POP sets underflow");
        check_eq(st[4], 1'b0, "Empty PUSH+POP POP_VALID == 0");
        check_eq(st[11:8], 4'd1, "Empty PUSH+POP inserts 1 item");
        axi_read(REG_PEEK_KEY, pk);
        check_eq(pk, 32'd100, "Slot[0] == 100");
        axi_write(REG_CTRL, 32'h0000_0008); // clear underflow

        // 7b: On 1-item queue [100] -> PUSH(50)+POP -> pops 100, queue=[50]
        axi_write(REG_DIN_KEY, 32'd50);
        axi_write(REG_DIN_DATA, 32'hF2);
        axi_write(REG_CTRL, 32'h0000_0003);
        axi_read(REG_POP_KEY, pk);
        check_eq(pk, 32'd100, "1-item PUSH+POP pops 100");
        axi_read(REG_PEEK_KEY, pk);
        check_eq(pk, 32'd50, "1-item PUSH+POP leaves 50");

        // 7c: Fill to FULL [10,20,30,40,50,60,70,80], atomic PUSH(99)+POP -> pops 10, slot[7]=99
        q_clear();
        for (idx = 1; idx <= 8; idx = idx + 1) q_push(idx * 10, idx);
        axi_write(REG_DIN_KEY, 32'd99);
        axi_write(REG_DIN_DATA, 32'hF9);
        axi_write(REG_CTRL, 32'h0000_0003);
        axi_read(REG_POP_KEY, pk);
        check_eq(pk, 32'd10, "Full PUSH+POP pops 10");
        axi_read(REG_PEEK_KEY, pk);
        check_eq(pk, 32'd20, "Full PUSH+POP new min == 20");
        axi_read(REG_DBG_KEY_BASE + 7*4, pk);
        check_eq(pk, 32'd99, "Full PUSH+POP new max slot[7] == 99");
        axi_read(REG_STATUS, st);
        check_eq(st[11:8], 4'd8, "Full PUSH+POP keeps count == 8");
        q_clear();

        // ====================================================================
        // TEST 8: AXI4-Lite Skew/Back-pressure + 200-Op Randomized Golden Model
        // ====================================================================
        $display("[TEST 8] AXI4-Lite protocol stress & 200 randomized ops vs Golden Model...");
        // Skewed WVALID (delayed 3 cycles after AWVALID) & stalled BREADY/RREADY (3 cycles)
        axi_write(REG_DIN_KEY, 32'h1234_5678, 4'hF, 3, 3);
        axi_read(REG_DIN_KEY, rdata, 3);
        check_eq(rdata, 32'h1234_5678, "Skewed AW/W and stalled B/R readback");
        // Partial WSTRB write (update only byte 1: bits [15:8])
        axi_write(REG_DIN_KEY, 32'h0000_AB00, 4'b0010, 1, 1);
        axi_read(REG_DIN_KEY, rdata, 2);
        check_eq(rdata, 32'h1234_AB78, "Partial WSTRB byte-enable check");
        q_clear();

        // 200 Randomized ops (100 unsigned + 100 signed)
        seed = 32'h2026_1214;
        for (int mode = 0; mode < 2; mode = mode + 1) begin
            q_clear();
            gm_clear();
            axi_write(REG_CFG, mode[0] ? 32'h1 : 32'h0);

            for (op = 0; op < 100; op = op + 1) begin
                rand_key  = $urandom(seed);
                // Keep small range half the time to force duplicate keys (tie-breaking stress!)
                if ((op % 2) == 0)
                    rand_key = mode[0] ? ($signed(rand_key % 16) - 8) : (rand_key % 16);
                rand_data = (mode << 16) | op;

                case ($urandom(seed) % 10)
                    0, 1, 2, 3, 4: begin // 50% PUSH
                        q_push(rand_key, rand_data);
                        gm_push(rand_key, rand_data, mode[0]);
                    end
                    5, 6, 7, 8: begin    // 40% POP
                        q_pop(pk, pd, st);
                        gm_pop(gk, gd, gok);
                        check_eq(st[4], gok, "Random POP_VALID matches golden");
                        if (gok) begin
                            check_eq(pk, gk, "Random POP_KEY matches golden");
                            check_eq(pd, gd, "Random POP_DATA matches golden");
                        end
                    end
                    default: begin       // 10% CLEAR
                        q_clear();
                        gm_clear();
                    end
                endcase

                // Verify COUNT and all 8 slots match Golden Model!
                axi_read(REG_STATUS, st);
                check_eq(st[11:8], gm_count[3:0], "Random COUNT matches golden");
                for (idx = 0; idx < CAP; idx = idx + 1) begin
                    axi_read(REG_DBG_KEY_BASE + idx*4, pk);
                    axi_read(REG_DBG_DATA_BASE + idx*4, pd);
                    check_eq(pk, gm_valid[idx] ? gm_key[idx]  : 32'd0, "Random slot key matches golden");
                    check_eq(pd, gm_valid[idx] ? gm_data[idx] : 32'd0, "Random slot data matches golden");
                end
            end
        end

        // ====================================================================
        // Final Summary
        // ====================================================================
        $display("====================================================================");
        if (err_cnt == 0) begin
            $display("  ALL TESTS PASSED! Total checks = %0d, Errors = 0", check_cnt);
        end else begin
            $display("  SIMULATION FAILED! Total checks = %0d, Errors = %0d", check_cnt, err_cnt);
        end
        $display("====================================================================");
        $finish;
    end

endmodule
