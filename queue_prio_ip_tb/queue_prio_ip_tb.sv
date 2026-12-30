`timescale 1ns / 1ps

// ============================================================================
// Testbench   : queue_prio_ip_tb (AXI Verification IP - Master AXI4-Lite)
// Project     : e:/queue_prio/queue_prio_ip_tb/queue_prio_ip_tb.xpr
// Block Design: design_1 (axi_vip_0 [MASTER AXI4LITE] -> queue_prio_ip_0)
// ============================================================================
import axi_vip_pkg::*;
import design_1_axi_vip_0_0_pkg::*;

module queue_prio_ip_tb();

    localparam xil_axi_ulong BASE = 32'h44A0_0000;

    // Register Offsets (128-Byte AXI4-Lite Map)
    localparam bit [31:0] REG_CTRL          = 32'h00;
    localparam bit [31:0] REG_STATUS        = 32'h04;
    localparam bit [31:0] REG_CFG           = 32'h08;
    localparam bit [31:0] REG_DIN_KEY       = 32'h0C;
    localparam bit [31:0] REG_DIN_DATA      = 32'h10;
    localparam bit [31:0] REG_PUSH_AUTO_KEY = 32'h14;
    localparam bit [31:0] REG_PEEK_KEY      = 32'h18;
    localparam bit [31:0] REG_PEEK_DATA     = 32'h1C;
    localparam bit [31:0] REG_POP_KEY       = 32'h20;
    localparam bit [31:0] REG_POP_DATA      = 32'h24;
    localparam bit [31:0] REG_IP_ID         = 32'h28;
    localparam bit [31:0] REG_DBG_KEY_BASE  = 32'h40;
    localparam bit [31:0] REG_DBG_DATA_BASE = 32'h60;

    bit        aclk    = 0;
    bit        aresetn = 0;
    wire [3:0] led_count;
    wire [2:0] led_status_rgb;

    xil_axi_prot_t prot = 0;
    xil_axi_resp_t resp;
    bit [31:0]     rd, st, pk, pd;
    int            checks = 0;
    int            errors = 0;

    always #5ns aclk = ~aclk; // 100 MHz

    design_1_wrapper DUT (
        .aclk_0           (aclk),
        .aresetn_0        (aresetn),
        .led_count_0      (led_count),
        .led_status_rgb_0 (led_status_rgb)
    );

    design_1_axi_vip_0_0_mst_t master_agent;

    // ------------------------------------------------------------------------
    // Helper Tasks (AXI4-Lite VIP Burst & Self-Checking)
    // ------------------------------------------------------------------------
    task automatic check_eq(input bit [31:0] actual, input bit [31:0] expected, input string msg);
        checks++;
        if (actual !== expected) begin
            errors++;
            $display("[LOI] %s | actual=0x%08h (%0d), expected=0x%08h (%0d) @ %0t",
                     msg, actual, $signed(actual), expected, $signed(expected), $time);
        end
    endtask

    task automatic axi_wr(input bit [31:0] offset, input bit [31:0] data);
        master_agent.AXI4LITE_WRITE_BURST(BASE + offset, prot, data, resp);
        check_eq({30'd0, resp}, 32'd0, "AXI BRESP OKAY");
    endtask

    task automatic axi_rd(input bit [31:0] offset, output bit [31:0] data);
        master_agent.AXI4LITE_READ_BURST(BASE + offset, prot, data, resp);
        check_eq({30'd0, resp}, 32'd0, "AXI RRESP OKAY");
    endtask

    task automatic q_push(input bit [31:0] k, input bit [31:0] d);
        axi_wr(REG_DIN_KEY, k);
        axi_wr(REG_DIN_DATA, d);
        axi_wr(REG_CTRL, 32'h0000_0001);
    endtask

    task automatic q_pop(output bit [31:0] k, output bit [31:0] d, output bit [31:0] status_o);
        axi_wr(REG_CTRL, 32'h0000_0002);
        axi_rd(REG_STATUS, status_o);
        axi_rd(REG_POP_KEY, k);
        axi_rd(REG_POP_DATA, d);
    endtask

    // Test Vectors
    bit [31:0] t2_in_k  [0:7] = '{50, 10, 80, 5, 30, 99, 1, 25};
    bit [31:0] t2_in_d  [0:7] = '{32'hA0, 32'hA1, 32'hA2, 32'hA3, 32'hA4, 32'hA5, 32'hA6, 32'hA7};
    bit [31:0] t2_exp_k [0:7] = '{1, 5, 10, 25, 30, 50, 80, 99};
    bit [31:0] t2_exp_d [0:7] = '{32'hA6, 32'hA3, 32'hA1, 32'hA7, 32'hA4, 32'hA0, 32'hA2, 32'hA5};

    bit [31:0] t5_in_k  [0:5] = '{32'd10, -32'sd50, 32'd0, 32'h8000_0000, 32'h7FFF_FFFF, 32'hFFFF_FFFF};
    bit [31:0] t5_exp_k [0:5] = '{32'h8000_0000, -32'sd50, 32'hFFFF_FFFF, 32'd0, 32'd10, 32'h7FFF_FFFF};

    initial begin
        $display("====================================================================");
        $display("  AXI4-Lite VIP Simulation: queue_prio_ip (8-Entry Min-Priority Queue)");
        $display("====================================================================");

        master_agent = new("master vip agent", DUT.design_1_i.axi_vip_0.inst.IF);
        master_agent.start_master();

        // Hold reset >= 16 clock cycles (AXI VIP requirement)
        #200ns aresetn = 1;
        #50ns;

        // --------------------------------------------------------------------
        // TEST 1: IP_ID, Reset Status, LEDs & Empty Underflow
        // --------------------------------------------------------------------
        $display("[TEST 1] IP_ID, Reset state, LEDs & Empty Underflow...");
        axi_rd(REG_IP_ID, rd);
        check_eq(rd, 32'h5150_0108, "IP_ID == 0x51500108");
        axi_rd(REG_STATUS, st);
        check_eq(st, 32'h0008_0001, "STATUS after reset == 0x00080001");
        check_eq({28'd0, led_count}, 32'd0, "led_count == 0");
        check_eq({29'd0, led_status_rgb}, 32'b001, "RGB == Blue (EMPTY)");

        q_pop(pk, pd, st);
        check_eq(st[3], 1'b1, "ERR_UNDERFLOW == 1 on empty pop");
        check_eq(st[4], 1'b0, "POP_VALID == 0 on empty pop");
        check_eq({29'd0, led_status_rgb}, 32'b100, "RGB == Red on error");
        axi_wr(REG_CTRL, 32'h0000_0008); // CLR_ERR
        axi_rd(REG_STATUS, st);
        check_eq(st[3], 1'b0, "ERR_UNDERFLOW cleared");

        // --------------------------------------------------------------------
        // TEST 2: 8-Item Unsorted Push, Peek, Overflow Reject & Sorted Pop
        // --------------------------------------------------------------------
        $display("[TEST 2] 8-item unsorted Push, Peek, Overflow & Sorted Pop...");
        for (int i = 0; i < 8; i++) begin
            q_push(t2_in_k[i], t2_in_d[i]);
            check_eq({28'd0, led_count}, i + 1, "led_count tracks push");
        end
        axi_rd(REG_STATUS, st);
        check_eq(st, 32'hFF08_0802, "STATUS when FULL == 0xFF080802");
        check_eq({29'd0, led_status_rgb}, 32'b100, "RGB == Red (FULL)");

        // Non-destructive PEEK & DBG_KEY/DATA[0..7]
        axi_rd(REG_PEEK_KEY, pk);
        axi_rd(REG_PEEK_DATA, pd);
        check_eq(pk, 32'd1, "PEEK_KEY == 1");
        check_eq(pd, 32'hA6, "PEEK_DATA == 0xA6");
        for (int i = 0; i < 8; i++) begin
            axi_rd(REG_DBG_KEY_BASE + i*4, pk);
            axi_rd(REG_DBG_DATA_BASE + i*4, pd);
            check_eq(pk, t2_exp_k[i], "DBG_KEY sorted ascending");
            check_eq(pd, t2_exp_d[i], "DBG_DATA matches payload");
        end

        // 9th push rejected with ERR_OVERFLOW
        q_push(32'd0, 32'hBAD0_0000);
        axi_rd(REG_STATUS, st);
        check_eq(st[2], 1'b1, "ERR_OVERFLOW == 1 on 9th push");
        axi_wr(REG_CTRL, 32'h0000_0008); // CLR_ERR

        // Pop all 8 ascending
        for (int i = 0; i < 8; i++) begin
            q_pop(pk, pd, st);
            check_eq(st[4], 1'b1, "POP_VALID == 1");
            check_eq(pk, t2_exp_k[i], "POP_KEY ascending");
            check_eq(pd, t2_exp_d[i], "POP_DATA matches");
        end
        axi_rd(REG_STATUS, st);
        check_eq(st[0], 1'b1, "EMPTY == 1 after 8 pops");

        // --------------------------------------------------------------------
        // TEST 3: FIFO Tie-Breaking Stability (Duplicate Keys)
        // --------------------------------------------------------------------
        $display("[TEST 3] FIFO tie-breaking stability...");
        q_push(20, 32'h101); q_push(10, 32'h201);
        q_push(20, 32'h102); q_push(10, 32'h202);
        q_pop(pk, pd, st); check_eq(pk, 10, "Tie 0 key"); check_eq(pd, 32'h201, "Tie 0 FIFO");
        q_pop(pk, pd, st); check_eq(pk, 10, "Tie 1 key"); check_eq(pd, 32'h202, "Tie 1 FIFO");
        q_pop(pk, pd, st); check_eq(pk, 20, "Tie 2 key"); check_eq(pd, 32'h101, "Tie 2 FIFO");
        q_pop(pk, pd, st); check_eq(pk, 20, "Tie 3 key"); check_eq(pd, 32'h102, "Tie 3 FIFO");

        // --------------------------------------------------------------------
        // TEST 4: PUSH_AUTO_KEY Single-Write & CLEAR
        // --------------------------------------------------------------------
        $display("[TEST 4] PUSH_AUTO_KEY single-write & CLEAR...");
        axi_wr(REG_DIN_DATA, 32'h55AA);
        axi_wr(REG_PUSH_AUTO_KEY, 32'd40);
        axi_wr(REG_PUSH_AUTO_KEY, 32'd12);
        axi_wr(REG_PUSH_AUTO_KEY, 32'd3);
        axi_rd(REG_PEEK_KEY, pk);
        axi_rd(REG_PEEK_DATA, pd);
        check_eq(pk, 32'd3, "PUSH_AUTO_KEY min == 3");
        check_eq(pd, 32'h55AA, "PUSH_AUTO_KEY keeps DIN_DATA");
        axi_wr(REG_CTRL, 32'h0000_0004); // CLEAR
        axi_rd(REG_STATUS, st);
        check_eq(st[0], 1'b1, "EMPTY == 1 after CLEAR");

        // --------------------------------------------------------------------
        // TEST 5: Signed 32-bit Mode (CFG = 0x01)
        // --------------------------------------------------------------------
        $display("[TEST 5] Signed 32-bit comparison mode...");
        axi_wr(REG_CFG, 32'h0000_0001);
        for (int i = 0; i < 6; i++) q_push(t5_in_k[i], i + 1);
        for (int i = 0; i < 6; i++) begin
            q_pop(pk, pd, st);
            check_eq(pk, t5_exp_k[i], "Signed ascending order");
        end

        // --------------------------------------------------------------------
        // TEST 6: Bounded Top-8 (DROP_MAX) & Atomic Simultaneous PUSH+POP
        // --------------------------------------------------------------------
        $display("[TEST 6] Bounded Top-8 (DROP_MAX) & Atomic PUSH+POP...");
        axi_wr(REG_CFG, 32'h0000_0002); // Unsigned + DROP_MAX_ON_FULL
        for (int i = 1; i <= 8; i++) q_push(i * 10, i);
        q_push(25, 32'h99); // Drops 80 without overflow
        axi_rd(REG_STATUS, st);
        check_eq(st[2], 1'b0, "DROP_MAX no overflow");
        axi_rd(REG_DBG_KEY_BASE + 7*4, pk);
        check_eq(pk, 32'd70, "Old max 80 dropped -> slot[7] == 70");

        // Atomic PUSH(99) + POP on full queue -> pops 10, puts 99 at slot[7]
        axi_wr(REG_DIN_KEY, 32'd99);
        axi_wr(REG_DIN_DATA, 32'hF9);
        axi_wr(REG_CTRL, 32'h0000_0003);
        axi_rd(REG_POP_KEY, pk);
        check_eq(pk, 32'd10, "Atomic PUSH+POP pops 10");
        axi_rd(REG_DBG_KEY_BASE + 7*4, pk);
        check_eq(pk, 32'd99, "Atomic PUSH+POP inserts 99 at slot[7]");

        $display("====================================================================");
        if (errors == 0)
            $display("  KET QUA: TAT CA DUNG! (Total checks = %0d, Errors = 0)", checks);
        else
            $display("  KET QUA: CO %0d LOI / %0d checks", errors, checks);
        $display("====================================================================");
        $finish;
    end

endmodule
