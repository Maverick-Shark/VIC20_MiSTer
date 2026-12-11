// Chameleon96 board connections. The HPS configures the TDA19988 via I2C2.
module ch96_top (
    output [4:0] LCD_R,
    output [5:0] LCD_G,
    output [4:0] LCD_B,
    output LCD_DE, LCD_HSYNC, LCD_VSYNC, LCD_PIXEL_CLK,
    output I2S_MCLK, I2S_TXC, I2S_TXD, I2S_TXFS,
    inout I2C2_SCL, I2C2_SDA,
    output LED_YELLOW, LED_BLUE
);

wire clk_50m;
wire [23:0] video;
wire [7:0] led;

assign LCD_R = video[23:19];
assign LCD_G = video[15:10];
assign LCD_B = video[7:3];
assign LED_YELLOW = led[1];
assign LED_BLUE = led[3];

// Only fan control drives the HPS loan bus. Match the reference
// handoff (GPIO49, 50% duty cycle). All other loan outputs are disabled.
reg [19:0] fan_counter = 0;
always @(posedge clk_50m) fan_counter <= fan_counter + 1'b1;

cyclonev_hps_interface_loan_io loan_io (
    .loanio_in(),
    .loanio_out({17'd0, fan_counter[19], 49'd0}),
    .loanio_oe(67'd1 << 49)
);

sys_top sys_top (
    .clk_50m(clk_50m),
    .FPGA_CLK1_50(clk_50m),
    .FPGA_CLK2_50(clk_50m),
    .FPGA_CLK3_50(clk_50m),
    .HDMI_I2C_SCL(I2C2_SCL),
    .HDMI_I2C_SDA(I2C2_SDA),
    .HDMI_TX_CLK(LCD_PIXEL_CLK),
    .HDMI_TX_DE(LCD_DE),
    .HDMI_TX_HS(LCD_HSYNC),
    .HDMI_TX_VS(LCD_VSYNC),
    .HDMI_TX_D(video),
    .HDMI_TX_INT(1'b1),
    .HDMI_MCLK(I2S_MCLK),
    .HDMI_SCLK(I2S_TXC),
    .HDMI_I2S(I2S_TXD),
    .HDMI_LRCLK(I2S_TXFS),
    .VGA_EN(1'b1),
    .BTN_RESET(1'b1),
    .BTN_OSD(1'b1),
    .BTN_USER(1'b1),
    .KEY(2'b11),
    .SW(4'b0),
    .LED(led),
    .SD_SPI_MISO(1'b1),
    .ADC_SDO(1'b0)
);

endmodule
