--------------------------------------------------------------------------------
-- tb_occupancy.vhd
-- Sayıcı / doluluk / kat atama modülleri için kendi kendini kontrol eden TB.
--
-- Kontrol edilenler:
--   - Toplam sayı, 4 kaynak ve aynı çevrimde toplama (+1-1 = 0)
--   - Kapasite aşımı (acil durum): sayaç 30'u geçer, seviye 11, % = 100
--   - Underflow: 0'da kalır + count_err
--   - % tablosu ve seviye sınırları (49/50, 79/80, 99/100), LED çubuğu
--   - SERİ rampa düzeninde kat sayaçları ve aynı clock'ta iki rampa
--   - En boş kat önerisi + eşitlikte küçük kat kuralı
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
  signal e_in, x_in, e_out, x_out : std_logic := '0';
  signal r_up     : std_logic_vector(NF-1 downto 0) := (others => '0');
  signal r_dn     : std_logic_vector(NF-1 downto 0) := (others => '0');
  signal total    : unsigned(CNT_W-1 downto 0);
  signal fcounts  : floor_cnt_array;
  signal pct      : std_logic_vector(6 downto 0);
  signal lvl      : std_logic_vector(1 downto 0);
  signal leds     : std_logic_vector(3 downto 0);
  signal full     : std_logic;
  signal cerr     : std_logic;
  signal best     : std_logic_vector(FLOOR_IDX_W-1 downto 0);
  signal found    : std_logic;
  signal cerr_cnt : integer := 0;
  signal sim_done : std_logic := '0';

  function fc(arr : floor_cnt_array; i : integer) return integer is
  begin
    return to_integer(arr(i));
  end function;

begin

  clk <= not clk after T/2 when sim_done = '0' else '0';

  uut : entity work.occupancy
    generic map (NUM_FLOORS => NF, CAPACITY_PER_FLOOR => 10)
    port map (clk => clk, rst => rst,
              entry_in => e_in, exit_in => x_in, entry_out => e_out, exit_out => x_out,
              ramp_up => r_up, ramp_down => r_dn,
              total_count => total, floor_counts => fcounts,
              occupancy_pct => pct, occupancy_level => lvl, level_leds => leds,
              full => full, count_err => cerr);

  alloc : entity work.floor_alloc
    generic map (NUM_FLOORS => NF, CAPACITY_PER_FLOOR => 10)
    port map (floor_counts => fcounts, best_floor => best, found => found);

  process (clk)
  begin
    if rising_edge(clk) then
      if cerr = '1' then cerr_cnt <= cerr_cnt + 1; end if;
    end if;
  end process;

  stim : process
    -- Girişler düşen kenarda kurulur; tam 1 yükselen kenar görülür, sonra
    -- temizlenir ve sonuç bir sonraki düşen kenarda okunur.
    procedure pulse is
    begin
      wait until falling_edge(clk);
      e_in <= '0'; x_in <= '0'; e_out <= '0'; x_out <= '0';
      r_up <= (others => '0'); r_dn <= (others => '0');
      wait until falling_edge(clk);
    end procedure;
  begin
    rst <= '1'; wait for 3*T;
    rst <= '0';
    wait until falling_edge(clk);

    -- 1) Boşta: seviye 00, LED 1000, en boş kat eşitlikte Kat1 (0)
    assert lvl = OCC_0_49 and leds = "1000" report "T1: bos seviye/LED" severity error;
    assert to_integer(unsigned(best)) = 0 and found = '1' report "T1: esitlikte kat 0" severity error;

    -- 2) Underflow: boşken çıkış -> 0'da kalır + count_err
    x_out <= '1'; pulse;
    assert to_integer(total) = 0 report "T2: underflow 0'da kalmadi" severity error;
    assert cerr_cnt = 1 report "T2: underflow count_err uretmedi" severity error;

    -- 3) Aynı çevrimde 4 kaynak: +1 +1 -1 -1 = 0 (toplam 0 iken bile hata yok)
    e_in <= '1'; x_in <= '1'; e_out <= '1'; x_out <= '1'; pulse;
    assert to_integer(total) = 0 and cerr_cnt = 1 report "T3: 4 kaynak toplami" severity error;

    -- 4) Aynı çevrimde giriş + acil ters giriş: +2
    e_in <= '1'; x_in <= '1'; pulse;
    assert to_integer(total) = 2 report "T4: iki +1 ayni cevrimde" severity error;

    -- 5) SERİ rampa: Rampa1 yukarı -> Kat1 +1 ; Rampa2 yukarı -> Kat1 -1, Kat2 +1
    r_up(0) <= '1'; pulse;
    r_up(0) <= '1'; pulse;
    assert fc(fcounts,0) = 2 report "T5: Rampa1 yukari Kat1 +1" severity error;
    r_up(1) <= '1'; pulse;
    assert fc(fcounts,0) = 1 and fc(fcounts,1) = 1 report "T5: Rampa2 yukari" severity error;

    -- 6) AYNI CLOCK: Rampa1 yukarı (Kat1 +1) + Rampa2 yukarı (Kat1 -1, Kat2 +1)
    r_up(0) <= '1'; r_up(1) <= '1'; pulse;
    assert fc(fcounts,0) = 1 and fc(fcounts,1) = 2
      report "T6: ayni clock iki rampa Kat1 net 0 olmali" severity error;

    -- 7) AYNI CLOCK: Rampa2 aşağı (Kat2 -1, Kat1 +1) + Rampa1 aşağı (Kat1 -1)
    r_dn(1) <= '1'; r_dn(0) <= '1'; pulse;
    assert fc(fcounts,0) = 1 and fc(fcounts,1) = 1 report "T7: ayni clock asagi" severity error;

    -- 8) En boş kat: [1,1,0] -> Kat3 (2)
    assert to_integer(unsigned(best)) = 2 report "T8: en bos kat 2 olmali" severity error;
    r_up(2) <= '1'; pulse;                    -- [1,0,1]
    assert to_integer(unsigned(best)) = 1 report "T8: en bos kat 1 olmali" severity error;
    r_dn(2) <= '1'; pulse;                    -- [1,1,0]
    r_up(2) <= '1'; pulse;                    -- [1,0,1]
    r_up(1) <= '1'; pulse;                    -- [0,1,1] (Rampa2 yukari: Kat1 -1, Kat2 +1)
    assert to_integer(unsigned(best)) = 0 report "T8: en bos kat 0 olmali" severity error;

    -- 9) Seviye sınırları ve % tablosu (kapasite 30). Toplam şu an 2.
    for n in 3 to 30 loop
      e_in <= '1'; pulse;
      if n = 14 then
        assert lvl = OCC_0_49 and to_integer(unsigned(pct)) = 46 report "T9: 14 (%46)" severity error;
      elsif n = 15 then
        assert lvl = OCC_50_79 and to_integer(unsigned(pct)) = 50 and leds = "1100"
          report "T9: 15 (%50)" severity error;
      elsif n = 23 then
        assert lvl = OCC_50_79 report "T9: 23 (%76)" severity error;
      elsif n = 24 then
        assert lvl = OCC_80_99 and to_integer(unsigned(pct)) = 80 and leds = "1110"
          report "T9: 24 (%80)" severity error;
      elsif n = 29 then
        assert lvl = OCC_80_99 and full = '0' and to_integer(unsigned(pct)) = 96
          report "T9: 29 (%96)" severity error;
      elsif n = 30 then
        assert lvl = OCC_FULL and full = '1' and to_integer(unsigned(pct)) = 100 and leds = "1111"
          report "T9: 30 (%100)" severity error;
      end if;
    end loop;

    -- 10) Kapasite aşımı (acil): 31, 32 -> seviye 11, % 100, hata yok
    e_in <= '1'; pulse;
    e_in <= '1'; pulse;
    assert to_integer(total) = 32 and lvl = OCC_FULL and to_integer(unsigned(pct)) = 100
      report "T10: kapasite asimi" severity error;
    assert cerr_cnt = 1 report "T10: kapasite asimi count_err uretmemeli" severity error;

    -- 11) Kat underflow: Kat1 = 0 iken Rampa1 aşağı -> 0'da kalır + count_err
    assert fc(fcounts,0) = 0 report "T11: on kosul Kat1 = 0" severity error;
    r_dn(0) <= '1'; pulse;
    assert fc(fcounts,0) = 0 and cerr_cnt = 2 report "T11: kat underflow" severity error;

    report "TB_OCCUPANCY TAMAMLANDI (hatalar yukarida varsa FAIL'dir)" severity note;
    sim_done <= '1';
    wait;
  end process;

end architecture sim;
