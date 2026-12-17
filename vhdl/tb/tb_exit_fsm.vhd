--------------------------------------------------------------------------------
-- tb_exit_fsm.vhd
-- Çıkış FSM'i için kendi kendini kontrol eden birim testbench.
--  1) normal çıkış + kapanma gecikmesi   5) sensör takılması -> sensor_err
--  2) normal durumda ters yön (dışarıdan 6) arka arkaya iki araç -> 2 sayım
--     gelen araç): bariyer kapalı        7) acilde ters yön (içeri) -> rev_done
--  3) geri çekilme (sayılmaz)            8) iki sensör aynı anda -> sensor_err
--  4) acil durumda çıkış sayılır         9) boşluk (gap) zaman aşımı + alarm_clr
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;

entity tb_exit_fsm is
end entity tb_exit_fsm;

architecture sim of tb_exit_fsm is

  constant T     : time    := 10 ns;
  constant CLOSE : integer := 20;

  signal clk      : std_logic := '0';
  signal rst      : std_logic := '1';
  signal a, b     : std_logic := '0';
  signal emerg    : std_logic := '0';
  signal clr      : std_logic := '0';
  signal barrier  : std_logic;
  signal done     : std_logic;
  signal rev      : std_logic;
  signal serr     : std_logic;
  signal derr     : std_logic;

  signal done_cnt, rev_cnt, serr_cnt, derr_cnt : integer := 0;
  signal sim_done : std_logic := '0';

begin

  clk <= not clk after T/2 when sim_done = '0' else '0';

  uut : entity work.exit_fsm
    generic map (ERROR_TIMEOUT  => 300,
                 GAP_TIMEOUT    => 50,
                 CLOSE_DELAY    => CLOSE,
                 STARTUP_CYCLES => 4)
    port map (
      clk => clk, rst => rst, sen_a => a, sen_b => b, emergency => emerg, alarm_clr => clr,
      barrier_open => barrier, exit_done => done, rev_done => rev,
      sensor_err => serr, dir_err => derr
    );

  process (clk)
  begin
    if rising_edge(clk) then
      if done = '1' then done_cnt <= done_cnt + 1; end if;
      if rev  = '1' then rev_cnt  <= rev_cnt  + 1; end if;
      if serr = '1' then serr_cnt <= serr_cnt + 1; end if;
      if derr = '1' then derr_cnt <= derr_cnt + 1; end if;
    end if;
  end process;

  stim : process
  begin
    rst <= '1'; wait for 3*T;
    rst <= '0'; wait for 8*T;

    -- 1) NORMAL CIKIS
    a <= '1'; wait for 5*T;
    assert barrier = '1' report "TEST1: bariyer acilmadi" severity error;
    b <= '1'; wait for 5*T;
    a <= '0'; wait for 5*T;
    b <= '0'; wait for 3*T;
    assert done_cnt = 1 report "TEST1: cikis sayilmadi" severity error;
    assert barrier = '1' report "TEST1: kapanma gecikmesi uygulanmadi" severity error;
    wait for (CLOSE+2)*T;
    assert barrier = '0' report "TEST1: bariyer kapanmadi" severity error;

    -- 2) DISARIDAN GELEN ARAC (ters yon): bariyer ACILMAZ, dir_err
    b <= '1'; wait for 4*T;
    assert barrier = '0' report "TEST2: ters yonde bariyer acildi" severity error;
    assert derr_cnt = 1 report "TEST2: dir_err uretilmedi" severity error;
    b <= '0'; wait for 4*T;
    assert rev_cnt = 0 and done_cnt = 1 report "TEST2: ters yon sayildi" severity error;

    -- 3) GERI CEKILME
    a <= '1'; wait for 4*T;
    b <= '1'; wait for 4*T;
    b <= '0'; wait for 4*T;
    a <= '0'; wait for 4*T;
    assert done_cnt = 1 report "TEST3: geri cekilme sayildi" severity error;
    wait for (CLOSE+2)*T;

    -- 4) ACIL DURUM: bariyer acik, cikis sayilir
    emerg <= '1'; wait for 3*T;
    assert barrier = '1' report "TEST4: acilde bariyer kapali" severity error;
    a <= '1'; wait for 4*T; b <= '1'; wait for 4*T;
    a <= '0'; wait for 4*T; b <= '0'; wait for 4*T;
    assert done_cnt = 2 report "TEST4: acilde cikis sayilmadi" severity error;
    emerg <= '0'; wait for (CLOSE+3)*T;

    -- 5) SENSOR TAKILMASI
    a <= '1'; wait for 320*T;
    assert serr_cnt = 1 report "TEST5: timeout sensor_err uretmedi" severity error;
    assert barrier = '1' report "TEST5: hata sonrasi bariyer arac ustune kapandi" severity error;
    a <= '0'; wait for (CLOSE+4)*T;
    assert barrier = '0' report "TEST5: sensorler bosalinca kapanmadi" severity error;

    -- 6) ARKA ARKAYA IKI ARAC
    a <= '1'; wait for 4*T; b <= '1'; wait for 4*T;
    a <= '0'; wait for 4*T; a <= '1'; wait for 4*T;
    b <= '0'; wait for 4*T;
    b <= '1'; wait for 4*T; a <= '0'; wait for 4*T; b <= '0'; wait for 4*T;
    assert done_cnt = 4 report "TEST6: arka arkaya iki cikis 2 sayilmadi" severity error;
    wait for (CLOSE+2)*T;

    -- 7) ACILDE TERS YON (cikis kapisindan iceri): rev_done (+1), dir_err yok
    emerg <= '1'; wait for 3*T;
    b <= '1'; wait for 4*T; a <= '1'; wait for 4*T;
    b <= '0'; wait for 4*T; a <= '0'; wait for 4*T;
    assert rev_cnt = 1 report "TEST7: acilde ters yon sayilmadi" severity error;
    assert derr_cnt = 1 report "TEST7: acilde dir_err uretilmemeli" severity error;
    emerg <= '0'; wait for (CLOSE+3)*T;

    -- 8) IKI SENSOR AYNI ANDA: sensor_err
    a <= '1'; b <= '1'; wait for 4*T;
    assert serr_cnt = 2 report "TEST8: es zamanli sensor sensor_err uretmedi" severity error;
    a <= '0'; b <= '0'; wait for 4*T;
    assert done_cnt = 4 and rev_cnt = 1 report "TEST8: hatali gecis sayildi" severity error;

    -- 9) GAP ZAMAN ASIMI (A1 karari b): alarm, boslukta kal, bariyer acik;
    --    once arac B'ye ilerler (sayilir), sonra yeni timeout alarm_clr ile kapanir
    wait for (CLOSE+2)*T;
    a <= '1'; wait for 4*T; a <= '0';
    wait for (50 + CLOSE + 30)*T;
    assert serr_cnt = 3 and barrier = '1' report "TEST9: gap timeout alarm/bariyer" severity error;
    b <= '1'; wait for 4*T; b <= '0'; wait for 4*T;
    assert done_cnt = 5 and derr_cnt = 1 report "TEST9: ilerleyen arac normal sayilmadi" severity error;
    wait for (CLOSE+2)*T;
    a <= '1'; wait for 4*T; a <= '0';
    wait for (50 + CLOSE + 30)*T;
    assert serr_cnt = 4 and barrier = '1' report "TEST9: ikinci timeout" severity error;
    clr <= '1'; wait for T; clr <= '0';
    wait for (CLOSE+4)*T;
    assert barrier = '0' report "TEST9: alarm_clr sonrasi bariyer kapanmadi" severity error;
    assert done_cnt = 5 report "TEST9: yarim gecis sayildi" severity error;

    report "TB_EXIT_FSM TAMAMLANDI (hatalar yukarida varsa FAIL'dir)" severity note;
    sim_done <= '1';
    wait;
  end process;

end architecture sim;
