--------------------------------------------------------------------------------
-- occupancy.vhd
-- Sayma, doluluk oranı ve seviye hesabı
--
-- Toplam araç sayısı giriş/çıkış kapılarından (entry_done / exit_done) sayılır.
-- Kat bazlı sayılar kat geçiş FSM'lerinden gelen darbelerle güncellenir.
--
-- Doluluk oranı:  yuzde = total * 100 / TOTAL_CAPACITY
-- Seviyeler:      0-49   -> OCC_0_49  ("00")
--                 50-79  -> OCC_50_79 ("01")
--                 80-99  -> OCC_80_99 ("10")
--                 100    -> OCC_FULL  ("11")
--
-- NOT: Transitteki (giriş kapısı ile atandığı kat arasındaki) araç toplam
--      sayıya dahildir, henüz bir kat sayısına eklenmemiştir. Bu nedenle
--      sum(kat sayıları) <= toplam sayı olabilir.
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

use work.parking_pkg.all;

entity occupancy is
  generic (
    NUM_FLOORS         : integer := 3;
    CAPACITY_PER_FLOOR : integer := 10
  );
  port (
    clk               : in  std_logic;
    rst               : in  std_logic;            -- asenkron, aktif-HIGH
    entry_done        : in  std_logic;            -- 1 çevrimlik giriş darbesi
    exit_done         : in  std_logic;            -- 1 çevrimlik çıkış darbesi
    floor_inc         : in  std_logic_vector(NUM_FLOORS-1 downto 0);
    floor_dec         : in  std_logic_vector(NUM_FLOORS-1 downto 0);
    total_count       : out unsigned(CNT_W-1 downto 0);
    floor_counts      : out floor_cnt_array;      -- yalnızca 0..NUM_FLOORS-1 geçerli
    occupancy_pct     : out std_logic_vector(6 downto 0);   -- 0..100
    occupancy_level   : out std_logic_vector(1 downto 0);
    full              : out std_logic             -- toplam kapasite dolu
  );
end entity occupancy;

architecture rtl of occupancy is

  constant TOTAL_CAPACITY : integer := NUM_FLOORS * CAPACITY_PER_FLOOR;

  signal total_r : unsigned(CNT_W-1 downto 0) := (others => '0');
  signal fc      : floor_cnt_array := (others => (others => '0'));

begin

  ------------------------------------------------------------------------------
  -- Toplam ve kat bazlı sayaçlar
  ------------------------------------------------------------------------------
  process (clk, rst)
    variable tot_v : unsigned(CNT_W-1 downto 0);
    variable fc_v  : floor_cnt_array;
  begin
    if rst = '1' then
      total_r <= (others => '0');
      fc      <= (others => (others => '0'));

    elsif rising_edge(clk) then
      tot_v := total_r;
      fc_v  := fc;

      -- Kat bazlı güncellemeler (taşma / alt sınır korumalı)
      for i in 0 to NUM_FLOORS-1 loop
        if (floor_inc(i) = '1') and (fc_v(i) < CAPACITY_PER_FLOOR) then
          fc_v(i) := fc_v(i) + 1;
        end if;
        if (floor_dec(i) = '1') and (fc_v(i) > 0) then
          fc_v(i) := fc_v(i) - 1;
        end if;
      end loop;

      -- Toplam güncellemesi (aynı anda giriş+çıkış varsa net etki sıfır)
      if (entry_done = '1') and (exit_done = '0') then
        if tot_v < TOTAL_CAPACITY then
          tot_v := tot_v + 1;
        end if;
      elsif (exit_done = '1') and (entry_done = '0') then
        if tot_v > 0 then
          tot_v := tot_v - 1;
        end if;
      end if;

      total_r <= tot_v;
      fc      <= fc_v;
    end if;
  end process;

  ------------------------------------------------------------------------------
  -- Doluluk oranı ve seviyesi (kombinasyonel)
  ------------------------------------------------------------------------------
  process (total_r)
    variable p : integer range 0 to 100;
  begin
    p := (to_integer(total_r) * 100) / TOTAL_CAPACITY;

    occupancy_pct <= std_logic_vector(to_unsigned(p, 7));

    if p <= 49 then
      occupancy_level <= OCC_0_49;
    elsif p <= 79 then
      occupancy_level <= OCC_50_79;
    elsif p < 100 then
      occupancy_level <= OCC_80_99;
    else
      occupancy_level <= OCC_FULL;
    end if;
  end process;

  ------------------------------------------------------------------------------
  -- Çıkışlar
  ------------------------------------------------------------------------------
  total_count  <= total_r;
  floor_counts <= fc;

  full <= '1' when to_integer(total_r) >= TOTAL_CAPACITY else '0';

end architecture rtl;
