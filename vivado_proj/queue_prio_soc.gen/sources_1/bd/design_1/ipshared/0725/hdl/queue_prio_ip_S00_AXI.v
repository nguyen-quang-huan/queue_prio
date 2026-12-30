`timescale 1 ns / 1 ps

// ============================================================================
// Module      : queue_prio_ip_S00_AXI
// Description : AXI4-Lite Slave Interface for queue_prio_ip (8-Entry Min-PQ)
// Register Map (128 Bytes, 32-bit word aligned):
//   0x00 : CTRL          (W)   [0]=PUSH, [1]=POP, [2]=CLEAR, [3]=CLR_ERR
//   0x04 : STATUS        (R)   [0]=EMPTY, [1]=FULL, [2]=ERR_OVF, [3]=ERR_UDF,
//                              [4]=POP_VALID, [11:8]=COUNT, [19:16]=CAPACITY(8),
//                              [31:24]=VALID_MASK[7:0]
//   0x08 : CFG           (R/W) [0]=SIGNED_MODE, [1]=DROP_MAX_ON_FULL
//   0x0C : DIN_KEY       (R/W) 32-bit priority key input
//   0x10 : DIN_DATA      (R/W) 32-bit payload data input
//   0x14 : PUSH_AUTO_KEY (W)   Write key -> loads DIN_KEY and triggers PUSH
//   0x18 : PEEK_KEY      (R)   Minimum key (slot[0]) without side effect
//   0x1C : PEEK_DATA     (R)   Minimum payload (slot[0]) without side effect
//   0x20 : POP_KEY       (R)   Key latched by last valid POP command
//   0x24 : POP_DATA      (R)   Payload latched by last valid POP command
//   0x28 : IP_ID         (R)   Constant 0x51500108 ("QP", v1.0, 8 entries)
//   0x40..0x5C : DBG_KEY[0..7]  (R) Internal hardware slot[0..7] keys
//   0x60..0x7C : DBG_DATA[0..7] (R) Internal hardware slot[0..7] payloads
// ============================================================================
module queue_prio_ip_S00_AXI #(
    parameter integer C_S_AXI_DATA_WIDTH = 32,
    parameter integer C_S_AXI_ADDR_WIDTH = 7,
    parameter integer C_QUEUE_CAPACITY   = 8
)(
    // Direct hardware LED status outputs
    output wire [3:0]                           led_count,
    output wire [2:0]                           led_status_rgb,

    // AXI4-Lite Slave Interface
    input  wire                                 S_AXI_ACLK,
    input  wire                                 S_AXI_ARESETN,
    input  wire [C_S_AXI_ADDR_WIDTH-1:0]        S_AXI_AWADDR,
    input  wire [2:0]                           S_AXI_AWPROT,
    input  wire                                 S_AXI_AWVALID,
    output wire                                 S_AXI_AWREADY,
    input  wire [C_S_AXI_DATA_WIDTH-1:0]        S_AXI_WDATA,
    input  wire [(C_S_AXI_DATA_WIDTH/8)-1:0]    S_AXI_WSTRB,
    input  wire                                 S_AXI_WVALID,
    output wire                                 S_AXI_WREADY,
    output wire [1:0]                           S_AXI_BRESP,
    output wire                                 S_AXI_BVALID,
    input  wire                                 S_AXI_BREADY,
    input  wire [C_S_AXI_ADDR_WIDTH-1:0]        S_AXI_ARADDR,
    input  wire [2:0]                           S_AXI_ARPROT,
    input  wire                                 S_AXI_ARVALID,
    output wire                                 S_AXI_ARREADY,
    output wire [C_S_AXI_DATA_WIDTH-1:0]        S_AXI_RDATA,
    output wire [1:0]                           S_AXI_RRESP,
    output wire                                 S_AXI_RVALID,
    input  wire                                 S_AXI_RREADY
);

    localparam [31:0] IP_ID_CONST = 32'h5150_0108; // "QP", v1.0, 8 entries

    // ------------------------------------------------------------------------
    // AXI4-Lite internal signals
    // ------------------------------------------------------------------------
    reg [C_S_AXI_ADDR_WIDTH-1:0] axi_awaddr;
    reg                          axi_awready;
    reg                          axi_wready;
    reg [1:0]                    axi_bresp;
    reg                          axi_bvalid;
    reg [C_S_AXI_ADDR_WIDTH-1:0] axi_araddr;
    reg                          axi_arready;
    reg [C_S_AXI_DATA_WIDTH-1:0] axi_rdata;
    reg [1:0]                    axi_rresp;
    reg                          axi_rvalid;
    reg                          aw_en;

    assign S_AXI_AWREADY = axi_awready;
    assign S_AXI_WREADY  = axi_wready;
    assign S_AXI_BRESP   = axi_bresp;
    assign S_AXI_BVALID  = axi_bvalid;
    assign S_AXI_ARREADY = axi_arready;
    assign S_AXI_RDATA   = axi_rdata;
    assign S_AXI_RRESP   = axi_rresp;
    assign S_AXI_RVALID  = axi_rvalid;

    // ------------------------------------------------------------------------
    // Write Address & Write Data Ready Generation (simultaneous AW+W capture)
    // ------------------------------------------------------------------------
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            axi_awready <= 1'b0;
            aw_en       <= 1'b1;
        end else begin
            if (~axi_awready && S_AXI_AWVALID && S_AXI_WVALID && aw_en) begin
                axi_awready <= 1'b1;
                aw_en       <= 1'b0;
            end else if (S_AXI_BREADY && axi_bvalid) begin
                aw_en       <= 1'b1;
                axi_awready <= 1'b0;
            end else begin
                axi_awready <= 1'b0;
            end
        end
    end

    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            axi_awaddr <= {C_S_AXI_ADDR_WIDTH{1'b0}};
        end else if (~axi_awready && S_AXI_AWVALID && S_AXI_WVALID && aw_en) begin
            axi_awaddr <= S_AXI_AWADDR;
        end
    end

    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            axi_wready <= 1'b0;
        end else if (~axi_wready && S_AXI_WVALID && S_AXI_AWVALID && aw_en) begin
            axi_wready <= 1'b1;
        end else begin
            axi_wready <= 1'b0;
        end
    end

    wire slv_reg_wren;
    assign slv_reg_wren = axi_wready && S_AXI_WVALID && axi_awready && S_AXI_AWVALID;

    // ------------------------------------------------------------------------
    // Write Response Channel
    // ------------------------------------------------------------------------
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            axi_bvalid <= 1'b0;
            axi_bresp  <= 2'b00;
        end else begin
            if (slv_reg_wren && ~axi_bvalid) begin
                axi_bvalid <= 1'b1;
                axi_bresp  <= 2'b00; // OKAY
            end else if (S_AXI_BREADY && axi_bvalid) begin
                axi_bvalid <= 1'b0;
            end
        end
    end

    // ------------------------------------------------------------------------
    // Read Address Channel (back-pressure safe: waits until ~axi_rvalid)
    // ------------------------------------------------------------------------
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            axi_arready <= 1'b0;
            axi_araddr  <= {C_S_AXI_ADDR_WIDTH{1'b0}};
        end else begin
            if (~axi_arready && S_AXI_ARVALID && ~axi_rvalid) begin
                axi_arready <= 1'b1;
                axi_araddr  <= S_AXI_ARADDR;
            end else begin
                axi_arready <= 1'b0;
            end
        end
    end

    wire slv_reg_rden;
    assign slv_reg_rden = axi_arready && S_AXI_ARVALID && ~axi_rvalid;

    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            axi_rvalid <= 1'b0;
            axi_rresp  <= 2'b00;
        end else begin
            if (slv_reg_rden) begin
                axi_rvalid <= 1'b1;
                axi_rresp  <= 2'b00; // OKAY
            end else if (axi_rvalid && S_AXI_RREADY) begin
                axi_rvalid <= 1'b0;
            end
        end
    end

    // ------------------------------------------------------------------------
    // User Registers & Priority Queue Core Wiring
    // ------------------------------------------------------------------------
    reg [31:0] reg_cfg;
    reg [31:0] reg_din_key;
    reg [31:0] reg_din_data;

    wire [4:0] wr_word_addr = axi_awaddr[6:2];
    wire [4:0] rd_word_addr = axi_araddr[6:2];

    // Byte-masked write helper for PUSH_AUTO_KEY immediate forwarding
    wire [31:0] merged_auto_key;
    assign merged_auto_key[7:0]   = S_AXI_WSTRB[0] ? S_AXI_WDATA[7:0]   : reg_din_key[7:0];
    assign merged_auto_key[15:8]  = S_AXI_WSTRB[1] ? S_AXI_WDATA[15:8]  : reg_din_key[15:8];
    assign merged_auto_key[23:16] = S_AXI_WSTRB[2] ? S_AXI_WDATA[23:16] : reg_din_key[23:16];
    assign merged_auto_key[31:24] = S_AXI_WSTRB[3] ? S_AXI_WDATA[31:24] : reg_din_key[31:24];

    wire is_ctrl_write      = slv_reg_wren && (wr_word_addr == 5'd0) && S_AXI_WSTRB[0];
    wire is_push_auto_write = slv_reg_wren && (wr_word_addr == 5'd5) && (|S_AXI_WSTRB);

    // Single-cycle command pulses directly into core (core updates on same clock edge as BVALID)
    wire core_cmd_push    = (is_ctrl_write && S_AXI_WDATA[0]) || is_push_auto_write;
    wire core_cmd_pop     = (is_ctrl_write && S_AXI_WDATA[1]);
    wire core_cmd_clear   = (is_ctrl_write && S_AXI_WDATA[2]);
    wire core_cmd_clr_err = (is_ctrl_write && S_AXI_WDATA[3]);

    wire [31:0] core_in_key  = is_push_auto_write ? merged_auto_key : reg_din_key;
    wire [31:0] core_in_data = reg_din_data;

    integer byte_index;
    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            reg_cfg      <= 32'd0;
            reg_din_key  <= 32'd0;
            reg_din_data <= 32'd0;
        end else if (slv_reg_wren) begin
            case (wr_word_addr)
                5'd2: begin // CFG (only bits [1:0] implemented)
                    if (S_AXI_WSTRB[0]) begin
                        reg_cfg[1:0] <= S_AXI_WDATA[1:0];
                    end
                end
                5'd3: begin // DIN_KEY
                    for (byte_index = 0; byte_index < 4; byte_index = byte_index + 1) begin
                        if (S_AXI_WSTRB[byte_index]) begin
                            reg_din_key[(byte_index*8) +: 8] <= S_AXI_WDATA[(byte_index*8) +: 8];
                        end
                    end
                end
                5'd4: begin // DIN_DATA
                    for (byte_index = 0; byte_index < 4; byte_index = byte_index + 1) begin
                        if (S_AXI_WSTRB[byte_index]) begin
                            reg_din_data[(byte_index*8) +: 8] <= S_AXI_WDATA[(byte_index*8) +: 8];
                        end
                    end
                end
                5'd5: begin // PUSH_AUTO_KEY also updates reg_din_key
                    reg_din_key <= merged_auto_key;
                end
                default: begin
                    // CTRL (0) is pulse-only; Read-only registers ignore writes
                end
            endcase
        end
    end

    // Core outputs
    wire [31:0]                       core_peek_key;
    wire [31:0]                       core_peek_data;
    wire [31:0]                       core_pop_key;
    wire [31:0]                       core_pop_data;
    wire                              core_pop_valid;
    wire                              core_empty;
    wire                              core_full;
    wire [3:0]                        core_count;
    wire [C_QUEUE_CAPACITY-1:0]       core_valid_mask;
    wire                              core_err_overflow;
    wire                              core_err_underflow;
    wire [C_QUEUE_CAPACITY*32-1:0]    core_dbg_key_flat;
    wire [C_QUEUE_CAPACITY*32-1:0]    core_dbg_data_flat;

    queue_prio_core #(
        .CAPACITY   (C_QUEUE_CAPACITY),
        .KEY_WIDTH  (32),
        .DATA_WIDTH (32)
    ) u_queue_prio_core (
        .clk                  (S_AXI_ACLK),
        .rst_n                (S_AXI_ARESETN),
        .cfg_signed_mode      (reg_cfg[0]),
        .cfg_drop_max_on_full (reg_cfg[1]),
        .cmd_push             (core_cmd_push),
        .cmd_pop              (core_cmd_pop),
        .cmd_clear            (core_cmd_clear),
        .cmd_clr_err          (core_cmd_clr_err),
        .in_key               (core_in_key),
        .in_data              (core_in_data),
        .peek_key             (core_peek_key),
        .peek_data            (core_peek_data),
        .pop_key              (core_pop_key),
        .pop_data             (core_pop_data),
        .pop_valid            (core_pop_valid),
        .empty                (core_empty),
        .full                 (core_full),
        .count                (core_count),
        .valid_mask           (core_valid_mask),
        .err_overflow         (core_err_overflow),
        .err_underflow        (core_err_underflow),
        .dbg_key_flat         (core_dbg_key_flat),
        .dbg_data_flat        (core_dbg_data_flat),
        .led_count            (led_count),
        .led_status_rgb       (led_status_rgb)
    );

    // ------------------------------------------------------------------------
    // Read Data Multiplexer
    // ------------------------------------------------------------------------
    wire [31:0] status_word;
    assign status_word = {
        core_valid_mask,         // [31:24] VALID_MASK[7:0]
        4'd0,                    // [23:20] Reserved
        C_QUEUE_CAPACITY[3:0],   // [19:16] CAPACITY = 8
        4'd0,                    // [15:12] Reserved
        core_count,              // [11:8]  COUNT (0..8)
        3'd0,                    // [7:5]   Reserved
        core_pop_valid,          // [4]     POP_VALID
        core_err_underflow,      // [3]     ERR_UNDERFLOW
        core_err_overflow,       // [2]     ERR_OVERFLOW
        core_full,               // [1]     FULL
        core_empty               // [0]     EMPTY
    };

    reg [31:0] reg_data_out;
    always @(*) begin
        case (rd_word_addr)
            5'd0:  reg_data_out = 32'd0;              // CTRL (write-only)
            5'd1:  reg_data_out = status_word;        // STATUS
            5'd2:  reg_data_out = reg_cfg;            // CFG
            5'd3:  reg_data_out = reg_din_key;        // DIN_KEY
            5'd4:  reg_data_out = reg_din_data;       // DIN_DATA
            5'd5:  reg_data_out = 32'd0;              // PUSH_AUTO_KEY (write-only)
            5'd6:  reg_data_out = core_peek_key;      // PEEK_KEY
            5'd7:  reg_data_out = core_peek_data;     // PEEK_DATA
            5'd8:  reg_data_out = core_pop_key;       // POP_KEY
            5'd9:  reg_data_out = core_pop_data;      // POP_DATA
            5'd10: reg_data_out = IP_ID_CONST;        // IP_ID

            // Debug window: DBG_KEY[0..7] at 0x40..0x5C
            5'd16: reg_data_out = core_dbg_key_flat[ 31:  0];
            5'd17: reg_data_out = core_dbg_key_flat[ 63: 32];
            5'd18: reg_data_out = core_dbg_key_flat[ 95: 64];
            5'd19: reg_data_out = core_dbg_key_flat[127: 96];
            5'd20: reg_data_out = core_dbg_key_flat[159:128];
            5'd21: reg_data_out = core_dbg_key_flat[191:160];
            5'd22: reg_data_out = core_dbg_key_flat[223:192];
            5'd23: reg_data_out = core_dbg_key_flat[255:224];

            // Debug window: DBG_DATA[0..7] at 0x60..0x7C
            5'd24: reg_data_out = core_dbg_data_flat[ 31:  0];
            5'd25: reg_data_out = core_dbg_data_flat[ 63: 32];
            5'd26: reg_data_out = core_dbg_data_flat[ 95: 64];
            5'd27: reg_data_out = core_dbg_data_flat[127: 96];
            5'd28: reg_data_out = core_dbg_data_flat[159:128];
            5'd29: reg_data_out = core_dbg_data_flat[191:160];
            5'd30: reg_data_out = core_dbg_data_flat[223:192];
            5'd31: reg_data_out = core_dbg_data_flat[255:224];

            default: reg_data_out = 32'd0;
        endcase
    end

    always @(posedge S_AXI_ACLK) begin
        if (!S_AXI_ARESETN) begin
            axi_rdata <= 32'd0;
        end else if (slv_reg_rden) begin
            axi_rdata <= reg_data_out;
        end
    end

endmodule
