-- Functional model of the Cyclone V block RAM for GHDL tests.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity gen_dpram is
	generic (
		 addr_width_g : integer := 8;
		 data_width_g : integer := 8
	);
	PORT
	(
		address_a	: IN STD_LOGIC_VECTOR (addr_width_g-1 DOWNTO 0);
		address_b	: IN STD_LOGIC_VECTOR (addr_width_g-1 DOWNTO 0);
		clock_a		: IN STD_LOGIC  := '1';
		clock_b		: IN STD_LOGIC ;
		data_a		: IN STD_LOGIC_VECTOR (data_width_g-1 DOWNTO 0);
		data_b		: IN STD_LOGIC_VECTOR (data_width_g-1 DOWNTO 0) := (others => '0');
		enable_a		: IN STD_LOGIC  := '1';
		enable_b		: IN STD_LOGIC  := '1';
		wren_a		: IN STD_LOGIC  := '0';
		wren_b		: IN STD_LOGIC  := '0';
		q_a			: OUT STD_LOGIC_VECTOR (data_width_g-1 DOWNTO 0);
		q_b			: OUT STD_LOGIC_VECTOR (data_width_g-1 DOWNTO 0);
		cs_a        : in  std_logic := '1';
		cs_b        : in  std_logic := '1'
	);
END gen_dpram;

architecture sim of gen_dpram is
    type memory_t is array (0 to 2**addr_width_g-1) of std_logic_vector(data_width_g-1 downto 0);
    signal read_a, read_b : std_logic_vector(data_width_g-1 downto 0);
begin
    q_a <= read_a when cs_a = '1' else (others => '1');
    q_b <= read_b when cs_b = '1' else (others => '1');

    process (clock_a, clock_b)
        variable ram : memory_t := (others => (others => '0'));
        variable index_a, index_b : natural;
    begin
        if rising_edge(clock_a) and enable_a = '1' then
            index_a := to_integer(unsigned(address_a));
            if wren_a = '1' then
                ram(index_a) := data_a;
            end if;
            read_a <= ram(index_a);
        end if;
        if rising_edge(clock_b) and enable_b = '1' then
            index_b := to_integer(unsigned(address_b));
            if wren_b = '1' then
                ram(index_b) := data_b;
            end if;
            read_b <= ram(index_b);
        end if;
    end process;
end architecture;
