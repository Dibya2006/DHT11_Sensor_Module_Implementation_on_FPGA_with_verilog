module t2a_dht(
    input clk_50M,
    input reset,
    inout sensor,
    output reg [7:0] T_integral,
    output reg [7:0] RH_integral,
    output reg [7:0] T_decimal,
    output reg [7:0] RH_decimal,
    output reg [7:0] Checksum,
    output reg data_valid
);

//////////////////DO NOT MAKE ANY CHANGES ABOVE THIS LINE //////////////////

    // Bidirectional sensor control
    reg sensor_out;
    reg sensor_oe; // 1 = drive, 0 = high-Z
    assign sensor = sensor_oe ? sensor_out : 1'bz;

    // FSM states
    localparam S_IDLE               = 4'd0;
    localparam S_START_LOW          = 4'd1;
    localparam S_START_HIGH         = 4'd2;
    localparam S_RESPONSE_LOW       = 4'd3;
    localparam S_RESPONSE_HIGH      = 4'd4;
    localparam S_BIT_LOW            = 4'd5;
    localparam S_BIT_HIGH           = 4'd6;
    localparam S_FINISH             = 4'd7;

    reg [3:0] state;

    // Counters
    reg [19:0] cnt;       // 20-bit counter (enough for 18ms)
    reg [5:0] bit_cnt;    // 0-39 bits
    reg [39:0] shift_reg;

    // Edge detection
    reg sensor_sync0, sensor_sync1;
    wire sensor_in;
    assign sensor_in = sensor_sync1;
    always @(posedge clk_50M) begin
        sensor_sync0 <= sensor;
        sensor_sync1 <= sensor_sync0;
    end

    // Main FSM
    always @(posedge clk_50M) begin
        if (!reset) begin
            state <= S_IDLE;
            sensor_oe <= 0;
            sensor_out <= 1;
            cnt <= 0;
            bit_cnt <= 0;
            shift_reg <= 40'd0;
            RH_integral <= 8'd0;
            RH_decimal <= 8'd0;
            T_integral <= 8'd0;
            T_decimal <= 8'd0;
            Checksum <= 8'd0;
            data_valid <= 1'b0;
        end else begin
            data_valid <= 1'b0; // pulse only when frame ready

            case(state)
                // ---------------------- Start Signal ----------------------
                S_IDLE: begin
                    sensor_oe <= 1;
                    sensor_out <= 0;
                    cnt <= 0;
                    state <= S_START_LOW;
                end

                S_START_LOW: begin
                    cnt <= cnt + 1;
                    if(cnt >= 900_000) begin // 18ms @50MHz
                        sensor_out <= 1;
                        cnt <= 0;
                        state <= S_START_HIGH;
                    end
                end

                S_START_HIGH: begin
                    cnt <= cnt + 1;
                    if(cnt >= 2_000) begin // 40us
                        sensor_oe <= 0; // release line
                        cnt <= 0;
                        state <= S_RESPONSE_LOW;
                    end
                end

                // ---------------------- Sensor Response ----------------------
                S_RESPONSE_LOW: begin
                    cnt <= cnt + 1;
                    if(cnt >= 4_000) begin   // 80 µs LOW
                        cnt <= 0;
                        state <= S_RESPONSE_HIGH;
                    end
                end

                S_RESPONSE_HIGH: begin
                    cnt <= cnt + 1;
                    if(cnt >= 4_000) begin   // 80 µs HIGH
                        cnt <= 0;
                        bit_cnt <= 0;
                        shift_reg <= 40'd0;
                        state <= S_BIT_LOW;
                    end
                end

                // ---------------------- Data Bits ----------------------
                S_BIT_LOW: begin
                    // Wait for LOW pulse (~50 µs)
                    if(sensor_in == 0) begin
                        cnt <= cnt + 1;
                    end else begin
                        // LOW pulse ended
                        if (cnt >= 2400 && cnt <= 2600) begin // 50 µs LOW
                            cnt <= 0;
                            state <= S_BIT_HIGH;
                        end else begin
                            cnt <= 0; // invalid, ignore
                        end
                    end
                end

                S_BIT_HIGH: begin
                    if(sensor_in == 1) begin
                        cnt <= cnt + 1; // count HIGH duration
                    end else begin
                        // HIGH pulse ended → decide bit
                        if (cnt < 1500) begin          // <30 µs ⇒ '0'
                            shift_reg <= {shift_reg[38:0], 1'b0};
                        end else if (cnt > 3000) begin // >60 µs ⇒ '1'
                            shift_reg <= {shift_reg[38:0], 1'b1};
                        end
                        bit_cnt <= bit_cnt + 1;
                        cnt <= 0;

                        if (bit_cnt == 39)
                            state <= S_FINISH;
                        else
                            state <= S_BIT_LOW;
                    end
                end

                // ---------------------- Frame Finished ----------------------
                S_FINISH: begin
                    RH_integral <= shift_reg[39:32];
                    RH_decimal  <= shift_reg[31:24];
                    T_integral  <= shift_reg[23:16];
                    T_decimal   <= shift_reg[15:8];
                    Checksum    <= shift_reg[7:0];
                    data_valid  <= 1'b1;
                    state <= S_IDLE;
                end

                default: state <= S_IDLE;
            endcase
        end
    end

//////////////////DO NOT MAKE ANY CHANGES BELOW THIS LINE //////////////////
endmodule
