--------------------------------------------------------------------------------
-- tb_senaryolar.vhd
-- Kararlara göre eklenen 16 uç durum senaryosu (parking_top, 3 kat x 10).
-- Her senaryo "SNN:" önekiyle raporlanır. Senaryolar sistemin durumunu
-- birbirine devrettiği için kodda şu SIRAYLA çalıştırılır:
--   S05, S15, S01, S13, S10, S02, S06, S07, S17, S08, S03, S09, S11,
--   S14+S16+S04 (doldurma), S14 (1x100 tam sınırlar), S12
--
--  S01 Bariyer altında araç varken kapanma denemesi -> bariyer kapanmaz
--  S02 FSM ara durumda takılı -> zaman aşımı sonrası sensor_alarm
--  S03 Acil durumda araç geçişi -> sayım devam eder
--  S04 Acil durumda dolu otoparka giriş -> sayaç 30'u geçer, seviye 11 kalır
--  S05 Boş otoparkta çıkış -> sayaç 0'da kalır, sensor_alarm
--  S06 alarm_clr -> alarm temizlenir, sayaçlar korunur
--  S07 Alarmdan sonra gelen araç normal sayılır
--  S08 Normal durumda ters yön -> bariyer açılmaz, yon_alarm=1, sayım yok
--  S09 Acil durumda ters yön -> yon_alarm=0, toplam +1
--  S10 Aynı clock'ta iki rampa aynı kat sayacını değiştiriyor
--  S11 Aynı clock'ta iki kapıdan geçiş (acilde, ters yön dahil)
--  S12 Araç geçişi sırasında reset
--  S13 Arka arkaya yakın giren iki araç -> 2 sayılır
--  S14 Doluluk seviyesi sınırları (%49->%50, %79->%80, %99->%100)
--  S15 Katlar eşit doluyken en küçük numaralı kat önerilir
--  S16 Normal durumda dolu otoparka giriş -> bariyer açılmaz
--  S17 Bariyer altinda GAP_TIMEOUT'tan uzun bekleme (A1 karari b)
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

use work.parking_pkg.all;

entity tb_senaryolar is
end entity tb_senaryolar;

architecture sim of tb_senaryolar is

  constant T     : time    := 10 ns;
  constant NF    : integer := 3;
  constant CAP   : integer := 10;
  constant DB    : integer := 4;
  constant ERRT  : integer := 250;
  constant GAPT  : integer := 50;
  constant CLOSE : integer := 20;
  constant H     : time    := 8 * T;      -- sensör adımı (> senkron + debounce)

  signal clk       : std_logic := '0';
  signal rst       : std_logic := '1';
  signal en_a, en_b, ex_a, ex_b : std_logic := '0';
  signal rp_a, rp_b : std_logic_vector(NF-1 downto 0) := (others => '0');
  signal emerg     : std_logic := '0';
  signal clr       : std_logic := '0';

  signal en_bar, ex_bar, rej, full_o : std_logic;
  signal sens_al, yon_al             : std_logic;
  signal asg       : std_logic_vector(FLOOR_IDX_W-1 downto 0);
  signal total     : unsigned(CNT_W-1 downto 0);
  signal fcs       : floor_cnt_array;
  signal pct       : std_logic_vector(6 downto 0);
  signal lvl       : std_logic_vector(1 downto 0);
  signal leds      : std_logic_vector(3 downto 0);

  -- S14 için ikinci DUT: 1 kat x 100 kapasite (tam yüzde sınırları)
  signal o_in      : std_logic := '0';
  signal o_zero    : std_logic_vector(0 downto 0) := "0";
  signal o_total   : unsigned(CNT_W-1 downto 0);
  signal o_fcs     : floor_cnt_array;
  signal o_pct     : std_logic_vector(6 downto 0);
  signal o_lvl     : std_logic_vector(1 downto 0);
  signal o_leds    : std_logic_vector(3 downto 0);
  signal o_full    : std_logic;
  signal o_err     : std_logic;

  signal sim_done  : std_logic := '0';

  function n(u : unsigned) return integer is
  begin
    return to_integer(u);
  end function;

begin

  clk <= not clk after T/2 when sim_done = '0' else '0';

  uut : entity work.parking_top
    generic map (NUM_FLOORS => NF, CAPACITY_PER_FLOOR => CAP, DEBOUNCE_CYCLES => DB,
                 ERROR_TIMEOUT => ERRT, GAP_TIMEOUT => GAPT, CLOSE_DELAY => CLOSE)
    port map (clk => clk, rst => rst,
              entry_a_raw => en_a, entry_b_raw => en_b,
              exit_a_raw => ex_a, exit_b_raw => ex_b,
              ramp_a_raw => rp_a, ramp_b_raw => rp_b,
              emergency => emerg, alarm_clr => clr,
              entry_barrier => en_bar, exit_barrier => ex_bar, entry_reject => rej,
              assigned_floor => asg, total_count => total, floor_counts => fcs,
              occupancy_pct => pct, occupancy_level => lvl, level_leds => leds,
              full => full_o, sensor_alarm => sens_al, yon_alarm => yon_al);

  occ100 : entity work.occupancy
    generic map (NUM_FLOORS => 1, CAPACITY_PER_FLOOR => 100)
    port map (clk => clk, rst => rst,
              entry_in => o_in, exit_in => '0', entry_out => '0', exit_out => '0',
              ramp_up => o_zero, ramp_down => o_zero,
              total_count => o_total, floor_counts => o_fcs,
              occupancy_pct => o_pct, occupancy_level => o_lvl, level_leds => o_leds,
              full => o_full, count_err => o_err);

  stim : process
    variable t0  : integer;
    variable f0, f1, f2 : integer;

    procedure pass_gate (signal sa, sb : out std_logic) is     -- A -> B
    begin
      sa <= '1'; wait for H; sb <= '1'; wait for H;
      sa <= '0'; wait for H; sb <= '0'; wait for H;
    end procedure;

    procedure rev_gate (signal sa, sb : out std_logic) is      -- B -> A (ters)
    begin
      sb <= '1'; wait for H; sa <= '1'; wait for H;
      sb <= '0'; wait for H; sa <= '0'; wait for H;
    end procedure;

    procedure ramp_up (r : integer) is
    begin
      rp_a(r) <= '1'; wait for H; rp_b(r) <= '1'; wait for H;
      rp_a(r) <= '0'; wait for H; rp_b(r) <= '0'; wait for H;
    end procedure;

    procedure park_at (f : integer) is                           -- seri düzen
    begin
      for r in 0 to f loop ramp_up(r); end loop;
    end procedure;

    procedure settle is                                          -- bariyer kapansın
    begin
      wait for (CLOSE + 6) * T;
    end procedure;

    procedure clear_alarms is
    begin
      clr <= '1'; wait for H; clr <= '0'; wait for H;
    end procedure;

  begin
    rst <= '1'; wait for 4*T;
    rst <= '0'; wait for 16*T;

    ------------------------------------------------------------------ S05
    -- Boş otoparkta çıkış: toplam 0'da kalır, sensor_alarm
    pass_gate(ex_a, ex_b);
    wait for 2*T;
    assert n(total) = 0 report "S05: bos otoparkta cikis sayaci 0'in altina indi" severity error;
    assert sens_al = '1' report "S05: underflow sensor_alarm uretmedi" severity error;
    assert yon_al = '0' report "S05: yon_alarm olmamali" severity error;
    clear_alarms;
    assert sens_al = '0' report "S05: alarm_clr alarmi temizlemedi" severity error;
    settle;

    ------------------------------------------------------------------ S15
    -- Katlar eşit [0,0,0] -> Kat 1 (0)
    assert n(unsigned(asg)) = 0 report "S15: [0,0,0] esitlikte Kat 1 onerilmeli" severity error;

    ------------------------------------------------------------------ S01
    -- Araç A'yı geçip bariyer altındaki boşlukta CLOSE_DELAY'den uzun bekler
    en_a <= '1'; wait for H;
    assert en_bar = '1' report "S01: bariyer acilmadi" severity error;
    en_a <= '0';
    wait for (CLOSE + 15) * T;               -- CLOSE < bekleme < GAP_TIMEOUT
    assert en_bar = '1' report "S01: arac bariyer altindayken (gap) bariyer kapandi" severity error;
    en_b <= '1'; wait for H;
    wait for (CLOSE + 10) * T;               -- araç B üzerinde uzun bekler
    assert en_bar = '1' report "S01: arac B'deyken bariyer kapandi" severity error;
    en_b <= '0'; wait for H;
    assert n(total) = 1 report "S01: arac sayilmadi" severity error;
    assert en_bar = '1' report "S01: kapanma gecikmesi uygulanmadi" severity error;
    settle;
    assert en_bar = '0' report "S01: arac gittikten sonra bariyer kapanmadi" severity error;
    assert sens_al = '0' report "S01: alarm olmamali" severity error;
    park_at(0);                               -- [1,0,0]

    ------------------------------------------------------------------ S13
    -- Arka arkaya iki araç (1. araç B'deyken 2. araç A'ya gelir)
    en_a <= '1'; wait for H; en_b <= '1'; wait for H;
    en_a <= '0'; wait for H;                  -- 1. araç yalnız B'de
    en_a <= '1'; wait for H;                  -- 2. araç A'da
    en_b <= '0'; wait for H;                  -- 1. araç geçti
    assert n(total) = 2 report "S13: 1. arac sayilmadi" severity error;
    en_b <= '1'; wait for H; en_a <= '0'; wait for H; en_b <= '0'; wait for H;
    assert n(total) = 3 report "S13: arka arkaya iki arac 2 sayilmadi" severity error;
    settle;
    park_at(1);                               -- [1,1,0]
    park_at(2);                               -- [1,1,1]

    -- S15 (devam): [1,1,1] -> Kat 1 (0)
    assert n(fcs(0)) = 1 and n(fcs(1)) = 1 and n(fcs(2)) = 1
      report "S15: on kosul [1,1,1]" severity error;
    assert n(unsigned(asg)) = 0 report "S15: [1,1,1] esitlikte Kat 1 onerilmeli" severity error;

    ------------------------------------------------------------------ S10
    -- Aynı clock: Rampa1 yukarı (girişten Kat1'e: Kat1 +1) ve
    --             Rampa2 yukarı (Kat1'den Kat2'ye: Kat1 -1, Kat2 +1)
    pass_gate(en_a, en_b);                    -- toplam 4
    rp_a(1 downto 0) <= "11"; wait for H;
    rp_b(1 downto 0) <= "11"; wait for H;
    rp_a(1 downto 0) <= "00"; wait for H;
    rp_b(1 downto 0) <= "00"; wait for H;
    assert n(fcs(0)) = 1 and n(fcs(1)) = 2 and n(fcs(2)) = 1
      report "S10: ayni clock iki rampa: [1,2,1] bekleniyordu" severity error;
    assert sens_al = '0' report "S10: alarm olmamali" severity error;
    settle;

    ------------------------------------------------------------------ S02
    -- Giriş FSM'i E_A_SEEN'de takılı (A sürekli dolu) -> sensor_alarm
    t0 := n(total);
    en_a <= '1';
    wait for (ERRT + 20) * T;
    assert sens_al = '1' report "S02: zaman asimi sensor_alarm uretmedi" severity error;
    assert en_bar = '1' report "S02: hata sonrasi bariyer arac ustune kapandi" severity error;
    en_a <= '0'; wait for H;
    assert n(total) = t0 report "S02: yarim gecis sayildi" severity error;
    settle;
    assert en_bar = '0' report "S02: sensorler bosalinca bariyer kapanmadi" severity error;

    ------------------------------------------------------------------ S06
    -- alarm_clr: alarm temizlenir, sayaçlar korunur
    f0 := n(fcs(0)); f1 := n(fcs(1)); f2 := n(fcs(2));
    clear_alarms;
    assert sens_al = '0' and yon_al = '0' report "S06: alarm temizlenmedi" severity error;
    assert n(total) = t0 and n(fcs(0)) = f0 and n(fcs(1)) = f1 and n(fcs(2)) = f2
      report "S06: alarm_clr sayaclari degistirdi" severity error;

    ------------------------------------------------------------------ S07
    -- Alarmdan sonra gelen araç normal sayılır
    pass_gate(en_a, en_b);
    assert n(total) = t0 + 1 report "S07: alarm sonrasi arac sayilmadi" severity error;
    assert sens_al = '0' report "S07: normal gecis alarm uretti" severity error;
    settle;
    park_at(0);                               -- [2,2,1], toplam 5

    ------------------------------------------------------------------ S17
    -- A1 karari (b): arac bariyer altindaki boslukta GAP_TIMEOUT + CLOSE_DELAY'den
    -- uzun bekler. sensor_alarm verilir, FSM boslukta kalir, bariyer acik kalir.
    -- (a) Arac sonra B'ye ilerlerse gecis NORMAL sayilir (ters yon sanilmaz).
    t0 := n(total);
    en_a <= '1'; wait for H; en_a <= '0';
    wait for (GAPT + CLOSE + 30) * T;
    assert sens_al = '1' report "S17: gap zaman asimi sensor_alarm uretmedi" severity error;
    assert en_bar = '1' report "S17: bekleyen arac ustune bariyer kapandi" severity error;
    assert n(total) = t0 report "S17: yarim gecis sayildi" severity error;
    en_b <= '1'; wait for H;
    assert yon_al = '0' report "S17: ilerleyen arac ters yon sanildi" severity error;
    en_b <= '0'; wait for H;
    assert n(total) = t0 + 1 report "S17: zaman asimi sonrasi ilerleyen arac sayilmadi" severity error;
    settle;
    assert en_bar = '0' report "S17: gecis sonrasi bariyer kapanmadi" severity error;
    clear_alarms;
    -- (b) Arac geri gitti / bosluk bos: bariyer alarm_clr gelene kadar acik kalir
    en_a <= '1'; wait for H; en_a <= '0';
    wait for (GAPT + CLOSE + 30) * T;
    assert sens_al = '1' and en_bar = '1' report "S17: ikinci zaman asimi" severity error;
    wait for (CLOSE + 30) * T;
    assert en_bar = '1' report "S17: alarm_clr gelmeden bariyer kapandi" severity error;
    clear_alarms;
    assert sens_al = '0' report "S17: alarm_clr alarmi temizlemedi" severity error;
    settle;
    assert en_bar = '0' report "S17: alarm_clr sonrasi FSM IDLE'a donmedi (bariyer acik)" severity error;
    assert n(total) = t0 + 1 report "S17: sayac degisti" severity error;

    ------------------------------------------------------------------ S08
    -- Normal durumda ters yön (çıkış kapısına dışarıdan araç): bariyer açılmaz
    t0 := n(total);
    ex_b <= '1'; wait for H;
    assert ex_bar = '0' report "S08: cikis kapisinda ters yone bariyer acildi" severity error;
    assert yon_al = '1' report "S08: yon_alarm uretilmedi" severity error;
    assert sens_al = '0' report "S08: ters yon sensor_alarm olmamali" severity error;
    ex_b <= '0'; wait for H;
    assert n(total) = t0 report "S08: ters yon sayildi" severity error;
    -- Giriş kapısında içeriden gelen araç (ters yön)
    clear_alarms;
    en_b <= '1'; wait for H;
    assert en_bar = '0' report "S08: giris kapisinda ters yone bariyer acildi" severity error;
    assert yon_al = '1' report "S08: giris ters yon yon_alarm yok" severity error;
    en_b <= '0'; wait for H;
    assert n(total) = t0 report "S08: giris ters yon sayildi" severity error;
    clear_alarms;
    assert yon_al = '0' report "S08: alarm_clr yon_alarm'i temizlemedi" severity error;

    ------------------------------------------------------------------ S03
    -- Acil durumda geçiş: sayım (kapı + rampa) devam eder
    emerg <= '1'; wait for 4*T;             -- 2-FF senkronizator + 1 cevrim durum gecisi
    assert en_bar = '1' and ex_bar = '1' report "S03: acilde bariyerler acik degil" severity error;
    pass_gate(en_a, en_b);
    assert n(total) = t0 + 1 report "S03: acilde giris sayilmadi" severity error;
    ramp_up(0);
    assert n(fcs(0)) = 3 report "S03: acilde rampa gecisi sayilmadi" severity error;

    ------------------------------------------------------------------ S09
    -- Acil durumda ters yön: çıkış kapısından içeri -> yon_alarm=0, toplam +1
    rev_gate(ex_a, ex_b);
    assert n(total) = t0 + 2 report "S09: acilde ters yon toplam +1 olmadi" severity error;
    assert yon_al = '0' report "S09: acilde ters yon alarm uretti" severity error;

    ------------------------------------------------------------------ S11
    -- Aynı clock'ta iki kapı (acilde):
    --  (a) giriş normal (+1) + çıkış kapısından içeri ters (+1) -> +2
    en_a <= '1'; ex_b <= '1'; wait for H;
    en_b <= '1'; ex_a <= '1'; wait for H;
    en_a <= '0'; ex_b <= '0'; wait for H;
    en_b <= '0'; ex_a <= '0'; wait for H;
    assert n(total) = t0 + 4 report "S11a: ayni clock +1 +1 = +2 olmadi" severity error;
    --  (b) giriş kapısından dışarı ters (-1) + çıkış normal (-1) -> -2
    en_b <= '1'; ex_a <= '1'; wait for H;
    en_a <= '1'; ex_b <= '1'; wait for H;
    en_b <= '0'; ex_a <= '0'; wait for H;
    en_a <= '0'; ex_b <= '0'; wait for H;
    assert n(total) = t0 + 2 report "S11b: ayni clock -1 -1 = -2 olmadi" severity error;
    --  (c) giriş normal (+1) + çıkış normal (-1) -> 0
    en_a <= '1'; ex_a <= '1'; wait for H;
    en_b <= '1'; ex_b <= '1'; wait for H;
    en_a <= '0'; ex_a <= '0'; wait for H;
    en_b <= '0'; ex_b <= '0'; wait for H;
    assert n(total) = t0 + 2 report "S11c: ayni clock +1 -1 = 0 olmadi" severity error;
    assert yon_al = '0' and sens_al = '0' report "S11: acilde alarm olmamali" severity error;
    emerg <= '0';
    settle;

    ------------------------------------------------------------------ S14 / S16 / S04
    -- Normal girişlerle 30'a kadar doldur; sınır geçişlerini kontrol et
    while n(total) < 30 loop
      pass_gate(en_a, en_b);
      case n(total) is
        when 14 => assert lvl = OCC_0_49 and n(unsigned(pct)) = 46
                     report "S14: 14 arac %46 / 00" severity error;
        when 15 => assert lvl = OCC_50_79 and n(unsigned(pct)) = 50 and leds = "1100"
                     report "S14: 14->15 gecisi (%46->%50) seviye 01 olmadi" severity error;
        when 23 => assert lvl = OCC_50_79 and n(unsigned(pct)) = 76
                     report "S14: 23 arac %76 / 01" severity error;
        when 24 => assert lvl = OCC_80_99 and n(unsigned(pct)) = 80 and leds = "1110"
                     report "S14: 23->24 gecisi (%76->%80) seviye 10 olmadi" severity error;
        when 29 => assert lvl = OCC_80_99 and n(unsigned(pct)) = 96 and full_o = '0'
                     report "S14: 29 arac %96 / 10" severity error;
        when 30 => assert lvl = OCC_FULL and n(unsigned(pct)) = 100 and leds = "1111"
                          and full_o = '1'
                     report "S14: 29->30 gecisi (%96->%100) seviye 11 olmadi" severity error;
        when others => null;
      end case;
    end loop;
    settle;

    -- S16: Normal durumda dolu otoparka giriş -> bariyer açılmaz
    en_a <= '1'; wait for H;
    assert rej = '1' report "S16: dolu otoparkta red yok" severity error;
    assert en_bar = '0' report "S16: dolu otoparkta bariyer acildi" severity error;
    wait for 10*T;
    assert en_bar = '0' report "S16: bekleyen araca bariyer acildi" severity error;

    -- S04: Kapıda bekleyen araç için acil durum -> girer ve sayılır, 30 aşılır
    emerg <= '1'; wait for 4*T;             -- 2-FF senkronizator + 1 cevrim durum gecisi
    assert en_bar = '1' and rej = '0' report "S04: acilde bariyer acilmadi" severity error;
    en_b <= '1'; wait for H; en_a <= '0'; wait for H; en_b <= '0'; wait for H;
    assert n(total) = 31 report "S04: acilde dolu otoparka giris sayilmadi (31)" severity error;
    pass_gate(en_a, en_b);
    assert n(total) = 32 report "S04: ikinci acil giris sayilmadi (32)" severity error;
    assert lvl = OCC_FULL and n(unsigned(pct)) = 100 and full_o = '1' and leds = "1111"
      report "S04: kapasite asiminda seviye 11 / %100 kalmali" severity error;
    assert sens_al = '0' report "S04: kapasite asimi alarm degildir" severity error;
    emerg <= '0';
    settle;

    ------------------------------------------------------------------ S14 (tam sınırlar)
    -- 1 kat x 100: %49->%50, %79->%80, %99->%100 birebir
    for k in 1 to 100 loop
      wait until falling_edge(clk);
      o_in <= '1';
      wait until falling_edge(clk);
      o_in <= '0';
      wait until falling_edge(clk);
      case k is
        when 49  => assert o_lvl = OCC_0_49  and n(unsigned(o_pct)) = 49  report "S14: %49 -> 00" severity error;
        when 50  => assert o_lvl = OCC_50_79 and n(unsigned(o_pct)) = 50  report "S14: %50 -> 01" severity error;
        when 79  => assert o_lvl = OCC_50_79 and n(unsigned(o_pct)) = 79  report "S14: %79 -> 01" severity error;
        when 80  => assert o_lvl = OCC_80_99 and n(unsigned(o_pct)) = 80  report "S14: %80 -> 10" severity error;
        when 99  => assert o_lvl = OCC_80_99 and n(unsigned(o_pct)) = 99  report "S14: %99 -> 10" severity error;
        when 100 => assert o_lvl = OCC_FULL  and n(unsigned(o_pct)) = 100 report "S14: %100 -> 11" severity error;
        when others => null;
      end case;
    end loop;

    ------------------------------------------------------------------ S12
    -- Önce 3 araç çıkar (32 -> 29) ki giriş normal (red olmadan) başlasın
    for k in 1 to 3 loop
      pass_gate(ex_a, ex_b);
    end loop;
    assert n(total) = 29 and full_o = '0' report "S12: on kosul 29 arac" severity error;
    settle;
    -- Araç giriş kapısında A+B üzerindeyken reset
    en_a <= '1'; wait for H; en_b <= '1'; wait for H;
    assert sens_al = '0' and yon_al = '0' and en_bar = '1'
      report "S12: reset oncesi normal gecis bekleniyordu" severity error;
    rst <= '1'; wait for 4*T; rst <= '0';
    wait for 16*T;                            -- STARTUP sonrası
    assert n(total) = 0 report "S12: reset sayaclari sifirlamadi" severity error;
    assert en_bar = '1' report "S12: reset sonrasi arac alttayken bariyer kapali" severity error;
    en_a <= '0'; wait for H; en_b <= '0'; wait for H;
    assert n(total) = 0 report "S12: reset sonrasi yarim gecis sayildi" severity error;
    assert sens_al = '0' and yon_al = '0' report "S12: reset sonrasi yanlis alarm" severity error;
    settle;
    assert en_bar = '0' report "S12: arac gidince bariyer kapanmadi" severity error;
    pass_gate(en_a, en_b);
    assert n(total) = 1 report "S12: reset sonrasi normal giris sayilmadi" severity error;

    report "TB_SENARYOLAR TAMAMLANDI (hatalar yukarida varsa FAIL'dir)" severity note;
    sim_done <= '1';
    wait;
  end process;

end architecture sim;
