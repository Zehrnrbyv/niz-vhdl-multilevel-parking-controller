--------------------------------------------------------------------------------
-- tb_occupancy.vhd
-- Sayıcı / doluluk / kat atama modülleri için kendi kendini kontrol eden TB.
--
-- Kontrol edilenler:
--   - Toplam sayı ve tam kapasite davranışı
--   - % oranı ve 4 seviye sınırları (49/50, 79/80, 99/100)
--   - Kat bazlı sayım
--   - En boş kat ataması + eşitlikte küçük kat kuralı
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

use work.parking_pkg.all;

entity tb_occupancy is
end entity tb_occupancy;

architecture sim of tb_occupancy is

  constant T  : time    := 10 ns;
  constant NF : integer := 3;

  signal clk      : std_logic := '0';
  signal rst      : std_logic := '1';
  signal ent      : std_logic := '0';
  signal ex       : std_logic := '0';
  signal finc     : std_logic_vector(NF-1 downto 0) := (others => '0');
  signal fdec     : std_logic_vector(NF-1 downto 0) := (others => '0');
  signal total    : unsigned(CNT_W-1 downto 0);
  signal fcounts  : floor_cnt_array;
  signal pct      : std_logic_vector(6 downto 0);
  signal lvl      : std_logic_vector(1 downto 0);
  signal full     : std_logic;
  signal best     : std_logic_vector(FLOOR_IDX_W-1 downto 0);
  signal found    : std_logic;
  signal sim_done : std_logic := '0';

  procedure do_entry (signal e : out std_logic) is
  begin
    e <= '1'; wait for T;
    e <= '0'; wait for T;
  end procedure;

  procedure floor_inc_pulse (signal f : out std_logic_vector(NF-1 downto 0);
                             idx : integer) is
  begin
    f <= (others => '0');
    f(idx) <= '1';
    wait for T;
    f <= (others => '0');
    wait for T;
  end procedure;

begin

  -- sim_done='1' olunca saat durur ve simülasyon kendiliğinden biter
  clk <= not clk after T/2 when sim_done = '0' else '0';

  u_occ : entity work.occupancy
    generic map (NUM_FLOORS => NF, CAPACITY_PER_FLOOR => 10)
    port map (
      clk             => clk,
      rst             => rst,
      entry_done      => ent,
      exit_done       => ex,
      floor_inc       => finc,
      floor_dec       => fdec,
      total_count     => total,
      floor_counts    => fcounts,
      occupancy_pct   => pct,
      occupancy_level => lvl,
      full            => full
    );

  u_alloc : entity work.floor_alloc
    generic map (NUM_FLOORS => NF, CAPACITY_PER_FLOOR => 10)
    port map (
      floor_counts => fcounts,
      best_floor   => best,
      found        => found
    );

  stim : process
  begin
    rst <= '1'; wait for 3*T;
    rst <= '0'; wait for 2*T;

    -- 14 arac: %46, seviye 0
    for i in 1 to 14 loop do_entry(ent); end loop;
    assert to_integer(total) = 14 report "14 arac sayilmadi" severity error;
    assert to_integer(unsigned(pct)) = 46 report "pct 46 degil" severity error;
    assert lvl = OCC_0_49 report "14 arac seviyesi 00 olmali" severity error;

    -- 15. arac: %50, seviye 1
    do_entry(ent);
    assert to_integer(total) = 15 report "15 arac sayilmadi" severity error;
    assert to_integer(unsigned(pct)) = 50 report "pct 50 degil" severity error;
    assert lvl = OCC_50_79 report "15 arac seviyesi 01 olmali" severity error;

    -- 24. arac: %80, seviye 2
    for i in 1 to 9 loop do_entry(ent); end loop;
    assert to_integer(total) = 24 report "24 arac sayilmadi" severity error;
    assert to_integer(unsigned(pct)) = 80 report "pct 80 degil" severity error;
    assert lvl = OCC_80_99 report "24 arac seviyesi 10 olmali" severity error;

    -- 30. arac: %100, seviye 3, full=1
    for i in 1 to 6 loop do_entry(ent); end loop;
    assert to_integer(total) = 30 report "30 arac sayilmadi" severity error;
    assert to_integer(unsigned(pct)) = 100 report "pct 100 degil" severity error;
    assert lvl = OCC_FULL report "30 arac seviyesi 11 olmali" severity error;
    assert full = '1' report "full=1 olmali" severity error;

    -- Bir arac ciksin: 29 -> %96, seviye 2, full=0
    ex <= '1'; wait for T; ex <= '0'; wait for T;
    assert to_integer(total) = 29 report "cikis sayilmadi" severity error;
    assert to_integer(unsigned(pct)) = 96 report "pct 96 degil" severity error;
    assert lvl = OCC_80_99 report "29 arac seviyesi 10 olmali" severity error;
    assert full = '0' report "full=0 olmali" severity error;

    -- KAT SAYIMI ve ATAMA
    -- Baslangicta tum katlar bos -> en kucuk kat (0) secilmeli
    assert best = std_logic_vector(to_unsigned(0, FLOOR_IDX_W))
      report "bos otoparkta kat 0 secilmeli" severity error;

    -- 1. kata 10 arac girsin -> kat 1 dolar, 0 ve 2 bos (esitlik) -> kat 0
    for i in 1 to 10 loop floor_inc_pulse(finc, 1); end loop;
    assert to_integer(fcounts(1)) = 10 report "kat 1 sayisi 10 degil" severity error;
    assert best = std_logic_vector(to_unsigned(0, FLOOR_IDX_W))
      report "esitlikte kucuk kat (0) secilmeli" severity error;

    -- 0. kat da dolsun -> yalnizca kat 2 bos -> kat 2 secilmeli
    for i in 1 to 10 loop floor_inc_pulse(finc, 0); end loop;
    assert to_integer(fcounts(0)) = 10 report "kat 0 sayisi 10 degil" severity error;
    assert best = std_logic_vector(to_unsigned(2, FLOOR_IDX_W))
      report "yalniz kat 2 bos, kat 2 secilmeli" severity error;
    assert found = '1' report "uygun kat bulunmali" severity error;

    report "TB_OCCUPANCY TAMAMLANDI (hatalar yukarida varsa FAIL'dir)" severity note;
    sim_done <= '1';
    wait;
  end process;

end architecture sim;
