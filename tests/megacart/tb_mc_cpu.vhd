library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;

entity tb_mc_cpu is
end entity;

architecture sim of tb_mc_cpu is
    signal clk : std_logic := '0';
    signal reset : std_logic := '1';
    signal conf_wr : std_logic := '0';
    signal conf_addr : std_logic_vector(15 downto 0) := (others => '0');
    signal conf_data : std_logic_vector(7 downto 0) := (others => '0');
    signal enable, selected, rd, slot, step : std_logic := '0';
    signal ext_wait : std_logic := '1';
    signal ext_addr : std_logic_vector(15 downto 0);
    signal dout, din : std_logic_vector(7 downto 0);
    signal completed, stalls : natural := 0;
    signal cassette_out : std_logic;
begin
    clk <= not clk after 5 ns;

    -- Same 1 in 4 enable as VIC20.sv. Delay each external response by
    -- two CPU slots, checking that the T65 holds address and write data.
    process
    begin
        wait until falling_edge(clk);
        enable <= '1';
        wait until falling_edge(clk);
        enable <= '0';
        for i in 1 to 2 loop wait until falling_edge(clk); end loop;
    end process;
    process(clk)
        type memory is array (0 to 65535) of std_logic_vector(7 downto 0);
        variable ram : memory := (others => x"FF");
        variable counter : natural range 0 to 2 := 0;
        variable held : boolean := false;
        variable addr : std_logic_vector(15 downto 0);
        variable data : std_logic_vector(7 downto 0);
        variable read_cycle : std_logic;
    begin
        if rising_edge(clk) then
            if held then
                assert selected='1' and ext_addr=addr and rd=read_cycle
                    report "T65 changed request while waiting" severity failure;
                assert rd='1' or dout=data report "write data changed during wait" severity failure;
            elsif selected='1' then
                held := true;
                addr := ext_addr;
                read_cycle := rd;
                data := dout;
            end if;
            if selected='1' and slot='1' then
                if counter<2 then
                    assert step='0' report "CPU stepped early" severity failure;
                    stalls <= stalls+1;
                    counter := counter+1;
                    if counter=2 then
                        din <= ram(to_integer(unsigned(addr)));
                        ext_wait <= '0';
                    end if;
                else
                    assert step='1' report "CPU did not resume" severity failure;
                    if rd='0' then ram(to_integer(unsigned(addr))) := data; end if;
                    completed <= completed+1;
                    ext_wait <= '1';
                    din <= (others => 'X');
                    held := false;
                    counter := 0;
                end if;
            end if;
        end if;
    end process;

    dut : entity work.vic20
        port map (
            i_sysclk => clk, i_sysclk_en => enable, i_reset => reset,
            atn_o => open, clk_o => open, clk_i => '1', data_o => open, data_i => '1',
            i_joy => "1111", i_fire => '1',
            i_ram_ext => "00000", i_ram_ext_ro => "00000",
            o_ce_pix => open, o_video_r => open, o_video_g => open, o_video_b => open,
            o_hsync => open, o_vsync => open, o_hblank => open, o_vblank => open,
            i_center => "00", i_pal => '1', i_wide => '0',
            ps2_key => (others => '0'), tape_play => open, o_audio => open,
            cass_write => cassette_out, cass_read => '1', cass_motor => open, cass_sw => '1',
            rom_std => '0', conf_clk => clk, conf_wr => conf_wr, conf_ai => conf_addr, conf_di => conf_data,
            i_extmem_en => '1', i_extmem_wait => ext_wait, i_extmem_data => din,
            o_extmem_sel => selected, o_extmem_r_wn => rd, o_extmem_addr => ext_addr,
            o_extmem_data => dout, o_cpu_slot => slot, o_cpu_step => step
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

        store_byte(16#0400#, 16#43#);
        store_byte(16#0fff#, 16#31#);
        store_byte(16#2001#, 16#23#);
        store_byte(16#4002#, 16#49#);
        store_byte(16#7fff#, 16#7e#);
        store_byte(16#9801#, 16#88#);
        store_byte(16#9fff#, 16#99#);
        store_byte(16#a000#, 16#a0#);
        store_byte(16#bfff#, 16#bf#);
        check_byte(16#0400#, 16#43#);
        check_byte(16#0fff#, 16#31#);
        check_byte(16#2001#, 16#23#);
        check_byte(16#4002#, 16#49#);
        check_byte(16#7fff#, 16#7e#);
        check_byte(16#9801#, 16#88#);
        check_byte(16#9fff#, 16#99#);
        check_byte(16#a000#, 16#a0#);
        check_byte(16#bfff#, 16#bf#);

        store_byte(16#9120#, 8);
        emit(16#4c#); emit(16#f0#); emit(16#e0#);

        wait until falling_edge(clk);
        conf_wr <= '0';
        reset <= '0';
        wait for 175 us;
        assert cassette_out = '0' report "CPU did not initialize the test VIA port" severity failure;
        wait until cassette_out = '1' for 400 us;
        assert cassette_out = '1' report "6502 memory map checks did not complete" severity failure;
        assert completed=18 and stalls=36 report "unexpected external CPU accesses" severity failure;
        report "PASS T65 external reads/writes across 36 stalled CPU slots";
        stop;
        wait;
    end process;
end architecture;
