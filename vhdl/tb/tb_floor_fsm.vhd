--------------------------------------------------------------------------------
-- tb_floor_fsm.vhd
-- Rampa (kat geçiş) FSM'i için kendi kendini kontrol eden birim testbench.
--  1) yukarı geçiş (overlap)     5) geri çekilme (sayılmaz)
--  2) aşağı geçiş (overlap)      6) iki sensör aynı anda -> sensor_err
--  3) yukarı geçiş (gap)         7) sensör takılması -> sensor_err, sonra normal
--  4) aşağı geçiş (gap)          8) arka arkaya iki araç yukarı -> 2 darbe
--  9-10) yukarı ve aşağı yönde boşluk (gap) zaman aşımı + alarm_clr
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;

entity tb_floor_fsm is
end entity tb_floor_fsm;

architecture sim of tb_floor_fsm is

  constant T : time := 10 ns;

  signal clk      : std_logic := '0';
  signal rst      : std_logic := '1';
  signal a, b     : std_logic := '0';
  signal clr      : std_logic := '0';
  signal up, dn   : std_logic;
  signal serr     : std_logic;
  signal up_cnt, dn_cnt, serr_cnt : integer := 0;
  signal sim_done : std_logic := '0';

begin

  clk <= not clk after T/2 when sim_done = '0' else '0';

  uut : entity work.floor_fsm
    generic map (ERROR_TIMEOUT => 300, GAP_TIMEOUT => 50, STARTUP_CYCLES => 4)
    port map (clk => clk, rst => rst, sen_a => a, sen_b => b, alarm_clr => clr,
              up_pulse => up, down_pulse => dn, sensor_err => serr);

  process (clk)
  begin
    if rising_edge(clk) then
      if up   = '1' then up_cnt   <= up_cnt   + 1; end if;
      if dn   = '1' then dn_cnt   <= dn_cnt   + 1; end if;
      if serr = '1' then serr_cnt <= serr_cnt + 1; end if;
    end if;
  end process;

  stim : process
  begin
    rst <= '1'; wait for 3*T;
    rst <= '0'; wait for 8*T;

    -- 1) YUKARI (overlap)
    a <= '1'; wait for 4*T; b <= '1'; wait for 4*T;
    a <= '0'; wait for 4*T; b <= '0'; wait for 4*T;
    assert up_cnt = 1 and dn_cnt = 0 report "TEST1: yukari gecis" severity error;

    -- 2) ASAGI (overlap)
    b <= '1'; wait for 4*T; a <= '1'; wait for 4*T;
    b <= '0'; wait for 4*T; a <= '0'; wait for 4*T;
    assert up_cnt = 1 and dn_cnt = 1 report "TEST2: asagi gecis" severity error;

    -- 3) YUKARI (gap)
    a <= '1'; wait for 4*T; a <= '0'; wait for 6*T;
    b <= '1'; wait for 4*T; b <= '0'; wait for 4*T;
    assert up_cnt = 2 report "TEST3: bosluklu yukari gecis" severity error;

    -- 4) ASAGI (gap)
    b <= '1'; wait for 4*T; b <= '0'; wait for 6*T;
    a <= '1'; wait for 4*T; a <= '0'; wait for 4*T;
    assert dn_cnt = 2 report "TEST4: bosluklu asagi gecis" severity error;

    -- 5) GERI CEKILME: A -> A+B -> A -> bos
    a <= '1'; wait for 4*T; b <= '1'; wait for 4*T;
    b <= '0'; wait for 4*T; a <= '0'; wait for 4*T;
    assert up_cnt = 2 and dn_cnt = 2 report "TEST5: geri cekilme sayildi" severity error;
    assert serr_cnt = 0 report "TEST1-5: beklenmeyen sensor_err" severity error;

    -- 6) IKI SENSOR AYNI ANDA
    a <= '1'; b <= '1'; wait for 4*T;
    assert serr_cnt = 1 report "TEST6: sensor_err uretilmedi" severity error;
    a <= '0'; b <= '0'; wait for 4*T;

    -- 7) SENSOR TAKILMASI, sonra FSM normal calismaya doner (reset gerekmez)
    a <= '1'; wait for 320*T;
    assert serr_cnt = 2 report "TEST7: timeout sensor_err uretmedi" severity error;
    a <= '0'; wait for 4*T;
    a <= '1'; wait for 4*T; b <= '1'; wait for 4*T;
    a <= '0'; wait for 4*T; b <= '0'; wait for 4*T;
    assert up_cnt = 3 report "TEST7: hata sonrasi FSM normale donmedi" severity error;

    -- 8) ARKA ARKAYA IKI ARAC YUKARI
    a <= '1'; wait for 4*T; b <= '1'; wait for 4*T;
    a <= '0'; wait for 4*T; a <= '1'; wait for 4*T;   -- 2. arac A'da
    b <= '0'; wait for 4*T;                            -- 1. arac gecti
    b <= '1'; wait for 4*T; a <= '0'; wait for 4*T; b <= '0'; wait for 4*T;
    assert up_cnt = 5 report "TEST8: arka arkaya iki arac 2 sayilmadi" severity error;

    -- 9) GAP ZAMAN ASIMI (A1 karari b): alarm, boslukta kal; arac devam ederse sayilir
    a <= '1'; wait for 4*T; a <= '0';
    wait for 80*T;                                     -- GAP=50'den uzun
    assert serr_cnt = 3 report "TEST9: gap timeout sensor_err" severity error;
    b <= '1'; wait for 4*T; b <= '0'; wait for 4*T;
    assert up_cnt = 6 and dn_cnt = 2 report "TEST9: timeout sonrasi yukari gecis sayilmadi" severity error;
    -- 10) Asagi yonde gap timeout, sonra alarm_clr ile IDLE; yeni gecis normal
    b <= '1'; wait for 4*T; b <= '0';
    wait for 80*T;
    assert serr_cnt = 4 report "TEST10: asagi gap timeout sensor_err" severity error;
    clr <= '1'; wait for T; clr <= '0'; wait for 3*T;
    a <= '1'; wait for 4*T; b <= '1'; wait for 4*T;
    a <= '0'; wait for 4*T; b <= '0'; wait for 4*T;
    assert up_cnt = 7 and dn_cnt = 2 report "TEST10: alarm_clr sonrasi FSM IDLE'a donmedi" severity error;

    report "TB_FLOOR_FSM TAMAMLANDI (hatalar yukarida varsa FAIL'dir)" severity note;
    sim_done <= '1';
    wait;
  end process;

end architecture sim;
