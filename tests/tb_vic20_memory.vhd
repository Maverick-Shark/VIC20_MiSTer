library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;

entity tb_vic20_memory is
end entity;

architecture sim of tb_vic20_memory is
    signal clk : std_logic := '0';
    signal reset : std_logic := '1';
    signal conf_wr : std_logic := '0';
    signal conf_addr : std_logic_vector(15 downto 0) := (others => '0');
    signal conf_data : std_logic_vector(7 downto 0) := (others => '0');
    signal cassette_out : std_logic;
begin
    clk <= not clk after 5 ns;

    dut : entity work.vic20
        port map (
            i_sysclk => clk, i_sysclk_en => '1', i_reset => reset,
            atn_o => open, clk_o => open, clk_i => '1', data_o => open, data_i => '1',
            i_joy => "1111", i_fire => '1',
            i_ram_ext => "10111", i_ram_ext_ro => "10010",
            o_ce_pix => open, o_video_r => open, o_video_g => open, o_video_b => open,
            o_hsync => open, o_vsync => open, o_hblank => open, o_vblank => open,
            i_center => "00", i_pal => '1', i_wide => '0',
            ps2_key => (others => '0'), tape_play => open, o_audio => open,
            cass_write => cassette_out, cass_read => '1', cass_motor => open, cass_sw => '1',
            rom_std => '0', conf_clk => clk, conf_wr => conf_wr, conf_ai => conf_addr, conf_di => conf_data,
            o_extmem_sel => open, o_extmem_r_wn => open, o_extmem_addr => open,
            o_extmem_data => open, o_cpu_slot => open, o_cpu_step => open
        );

    process
        variable pc : natural := 16#c000#;

        procedure host_write(addr, data : natural) is
        begin
            wait until falling_edge(clk);
            conf_addr <= std_logic_vector(to_unsigned(addr, 16));
            conf_data <= std_logic_vector(to_unsigned(data, 8));
            conf_wr <= '1';
        end procedure;

        procedure emit(data : natural) is
        begin
            host_write(pc, data);
            pc := pc + 1;
        end procedure;

        procedure store_byte(addr, data : natural) is
        begin
            emit(16#a9#); emit(data);                       -- LDA #data
            emit(16#8d#); emit(addr mod 256); emit(addr / 256); -- STA addr
        end procedure;

        procedure check_byte(addr, data : natural; mask : natural := 255) is
        begin
            emit(16#ad#); emit(addr mod 256); emit(addr / 256); -- LDA addr
            emit(16#29#); emit(mask);                          -- AND #mask
            emit(16#c9#); emit(data);                          -- CMP #data
            emit(16#f0#); emit(3);                             -- BEQ next check
            emit(16#4c#); emit(16#f0#); emit(16#e0#);           -- JMP fail
        end procedure;
    begin
        host_write(16#0001#, 16#10#);
        host_write(16#0401#, 16#11#);
        host_write(16#0801#, 16#12#);
        host_write(16#0fff#, 16#13#);
        host_write(16#1001#, 16#14#);
        host_write(16#1801#, 16#15#);
        host_write(16#2001#, 16#16#);
        host_write(16#4001#, 16#17#);
        host_write(16#6001#, 16#18#);
        host_write(16#a001#, 16#19#);
        host_write(16#9401#, 16#2a#);

        -- CPU reset vector at $FFFC comes from the downloadable PAL kernal.
        host_write(16#dffc#, 0);
        host_write(16#dffd#, 16#e0#);
        host_write(16#dffe#, 16#f0#);
        host_write(16#dfff#, 16#e0#);
        host_write(16#c0f0#, 16#4c#);
        host_write(16#c0f1#, 16#f0#);
        host_write(16#c0f2#, 16#e0#);

        store_byte(16#9120#, 0);
        store_byte(16#9122#, 8);
        check_byte(16#0001#, 16#10#);
        check_byte(16#0401#, 16#11#);
        check_byte(16#0801#, 16#12#);
        check_byte(16#0fff#, 16#13#);
        check_byte(16#1001#, 16#14#);
        check_byte(16#1801#, 16#15#);
        check_byte(16#2001#, 16#16#);
        check_byte(16#4001#, 16#17#);
        check_byte(16#6001#, 16#ff#);
        check_byte(16#a001#, 16#19#);
        check_byte(16#9401#, 16#a#, 16#f#);
        store_byte(16#2001#, 16#de#);
        store_byte(16#a001#, 16#ad#);
        store_byte(16#4001#, 16#be#);
        check_byte(16#2001#, 16#16#);
        check_byte(16#a001#, 16#19#);
        check_byte(16#4001#, 16#be#);

        store_byte(16#9120#, 8);
        emit(16#4c#); emit(16#f0#); emit(16#e0#);

        wait until falling_edge(clk);
        conf_wr <= '0';
        reset <= '0';
        wait for 42 us;
        assert cassette_out = '0' report "CPU did not initialize the test VIA port" severity failure;
        wait until cassette_out = '1' for 120 us;
        assert cassette_out = '1' report "6502 memory map checks did not complete" severity failure;
        report "PASS VIC-20 CPU, base RAM, color RAM, ROM, expansion enables and write protection";
        stop;
        wait;
    end process;
end architecture;
