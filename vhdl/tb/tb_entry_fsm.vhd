--------------------------------------------------------------------------------
-- tb_entry_fsm.vhd
-- Giriş FSM'i için kendi kendini kontrol eden birim testbench.
--  1) normal giriş + kapanma gecikmesi      7) boşluklu (gap) giriş
--  2) normal durumda ters yön               8) gap zaman aşımı (aşağıya bkz.)
--  3) dolu reddi                            9) arka arkaya iki araç -> 2 sayım
--  4) geri çekilme (sayılmaz)              10) acilde ters yön -> rev_done
--  5) acil durumda geçiş sayılır           11) acilde dolu otoparka giriş
--  6) sensör takılması -> sensor_err, bariyer araç üstüne kapanmaz
--  8)  gap zaman aşımı: sensor_err, FSM boşlukta kalır, bariyer açık,
--      alarm_clr ile IDLE; 8b) zaman aşımı sonrası B'ye ilerleyen araç sayılır
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;

entity tb_entry_fsm is
end entity tb_entry_fsm;

architecture sim of tb_entry_fsm is

  constant T     : time    := 10 ns;
  constant CLOSE : integer := 20;

  signal clk      : std_logic := '0';
  signal rst      : std_logic := '1';
  signal a, b     : std_logic := '0';
  signal full_i   : std_logic := '0';
  signal emerg    : std_logic := '0';
  signal clr      : std_logic := '0';
  signal barrier  : std_logic;
  signal done     : std_logic;
  signal rev      : std_logic;
  signal rej      : std_logic;
  signal serr     : std_logic;
  signal derr     : std_logic;

  signal done_cnt, rev_cnt, serr_cnt, derr_cnt : integer := 0;
  signal sim_done : std_logic := '0';

begin

  clk <= not clk after T/2 when sim_done = '0' else '0';

  uut : entity work.entry_fsm
    generic map (ERROR_TIMEOUT  => 300,
                 GAP_TIMEOUT    => 50,
                 CLOSE_DELAY    => CLOSE,
                 STARTUP_CYCLES => 4)
    port map (
      clk => clk, rst => rst, sen_a => a, sen_b => b,
      parking_full => full_i, emergency => emerg, alarm_clr => clr,
      barrier_open => barrier, entry_done => done, rev_done => rev,
      reject_req => rej, sensor_err => serr, dir_err => derr
    );

  -- Olay darbelerini say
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
    rst <= '0'; wait for 8*T;               -- STARTUP bekle
    assert barrier = '0' report "INIT: reset sonrasi bariyer kapali olmali" severity error;

    -- 1) NORMAL GIRIS + kapanma gecikmesi
    a <= '1'; wait for 5*T;
    assert barrier = '1' report "TEST1: bariyer acilmadi" severity error;
    b <= '1'; wait for 5*T;
    a <= '0'; wait for 5*T;
    b <= '0'; wait for 3*T;
    assert done_cnt = 1 report "TEST1: giris sayilmadi" severity error;
    assert barrier = '1' report "TEST1: kapanma gecikmesi uygulanmadi" severity error;
    wait for (CLOSE+2)*T;
    assert barrier = '0' report "TEST1: gecikme sonrasi bariyer kapanmadi" severity error;

    -- 2) NORMAL DURUMDA TERS YON: bariyer acilmaz, sayilmaz, dir_err
    b <= '1'; wait for 4*T;
    assert barrier = '0' report "TEST2: ters yonde bariyer acildi" severity error;
    assert derr_cnt = 1 report "TEST2: dir_err uretilmedi" severity error;
    b <= '0'; wait for 4*T;
    assert done_cnt = 1 and rev_cnt = 0 report "TEST2: ters yon sayildi" severity error;
    assert serr_cnt = 0 report "TEST2: ters yon sensor_err uretmemeli" severity error;

    -- 3) OTOPARK DOLU: red, bariyer kapali
    full_i <= '1'; a <= '1'; wait for 3*T;
    assert rej = '1' report "TEST3: dolu reddi uretilmedi" severity error;
    assert barrier = '0' report "TEST3: dolu iken bariyer acildi" severity error;
    a <= '0'; wait for 3*T;
    assert rej = '0' report "TEST3: red kalkmadi" severity error;
    full_i <= '0'; wait for 2*T;

    -- 4) GERI CEKILME: sayilmamali
    a <= '1'; wait for 4*T;
    b <= '1'; wait for 4*T;
    b <= '0'; wait for 4*T;
    assert barrier = '1' report "TEST4: arac A ustundeyken bariyer kapandi" severity error;
    a <= '0'; wait for 4*T;
    assert done_cnt = 1 report "TEST4: geri cekilme sayildi" severity error;
    wait for (CLOSE+2)*T;

    -- 5) ACIL DURUM: bariyer acik ve gecis SAYILIR
    emerg <= '1'; wait for 3*T;
    assert barrier = '1' report "TEST5: acilde bariyer kapali" severity error;
    a <= '1'; wait for 4*T; b <= '1'; wait for 4*T;
    a <= '0'; wait for 4*T; b <= '0'; wait for 4*T;
    assert done_cnt = 2 report "TEST5: acilde gecis sayilmadi" severity error;
    emerg <= '0'; wait for (CLOSE+3)*T;
    assert barrier = '0' report "TEST5: acil bitince bariyer kapanmadi" severity error;

    -- 6) SENSOR TAKILMASI: timeout -> sensor_err; arac A'dayken bariyer acik kalir
    a <= '1'; wait for 320*T;
    assert serr_cnt = 1 report "TEST6: timeout sensor_err uretmedi" severity error;
    assert barrier = '1' report "TEST6: hata sonrasi bariyer arac ustune kapandi" severity error;
    a <= '0'; wait for 4*T;
    assert done_cnt = 2 report "TEST6: yarim gecis sayildi" severity error;
    wait for (CLOSE+2)*T;
    assert barrier = '0' report "TEST6: sensorler bosalinca bariyer kapanmadi" severity error;

    -- 7) SENSOR BOSLUGU: A -> bosluk -> B ; sayilir
    a <= '1'; wait for 3*T;
    a <= '0'; wait for 5*T;
    assert barrier = '1' report "TEST7: gap sirasinda bariyer kapandi" severity error;
    b <= '1'; wait for 4*T;
    b <= '0'; wait for 4*T;
    assert done_cnt = 3 report "TEST7: bosluklu giris sayilmadi" severity error;
    wait for (CLOSE+2)*T;

    -- 8) GAP ZAMAN ASIMI (A1 karari b): sensor_err BIR KEZ, FSM boslukta kalir,
    --    bariyer acik kalir; yalnizca alarm_clr FSM'i IDLE'a dondurur
    a <= '1'; wait for 3*T;
    a <= '0'; wait for 30*T;
    assert barrier = '1' report "TEST8: gap'te bariyer kapandi" severity error;
    wait for (50 + CLOSE + 30)*T;           -- GAP + CLOSE'dan cok daha uzun
    assert serr_cnt = 2 report "TEST8: gap timeout sensor_err tam 1 kez uretmeli" severity error;
    assert barrier = '1' report "TEST8: gap timeout sonrasi bariyer arac ustune kapandi" severity error;
    assert done_cnt = 3 report "TEST8: gap timeout sayildi" severity error;
    clr <= '1'; wait for T; clr <= '0';     -- operator onayi
    wait for 3*T;
    assert barrier = '1' report "TEST8: alarm_clr sonrasi kapanma gecikmesi yok" severity error;
    wait for (CLOSE+2)*T;
    assert barrier = '0' report "TEST8: alarm_clr sonrasi bariyer kapanmadi" severity error;

    -- 8b) GAP ZAMAN ASIMI SONRASI ARAC B'YE ILERLER: normal giris sayilir
    a <= '1'; wait for 3*T;
    a <= '0'; wait for (50 + CLOSE + 30)*T;
    assert serr_cnt = 3 and barrier = '1' report "TEST8b: timeout/bariyer" severity error;
    b <= '1'; wait for 4*T;
    assert derr_cnt = 1 report "TEST8b: ilerleyen arac ters yon sanildi" severity error;
    b <= '0'; wait for 4*T;
    assert done_cnt = 4 report "TEST8b: timeout sonrasi B'ye ilerleyen arac sayilmadi" severity error;
    wait for (CLOSE+2)*T;
    assert barrier = '0' report "TEST8b: gecis sonrasi bariyer kapanmadi" severity error;

    -- 9) ARKA ARKAYA IKI ARAC: 2 sayilmali
    a <= '1'; wait for 4*T;                 -- 1. arac A
    b <= '1'; wait for 4*T;                 -- 1. arac A+B
    a <= '0'; wait for 4*T;                 -- 1. arac yalniz B
    a <= '1'; wait for 4*T;                 -- 2. arac A'ya geldi
    b <= '0'; wait for 4*T;                 -- 1. arac B'yi birakti
    assert done_cnt = 5 report "TEST9: 1. arac sayilmadi" severity error;
    assert barrier = '1' report "TEST9: 2. arac icin bariyer kapandi" severity error;
    b <= '1'; wait for 4*T;
    a <= '0'; wait for 4*T;
    b <= '0'; wait for 4*T;
    assert done_cnt = 6 report "TEST9: 2. arac sayilmadi (toplam 2 olmali)" severity error;
    wait for (CLOSE+2)*T;

    -- 10) ACILDE TERS YON: dir_err yok, rev_done (-1) var
    emerg <= '1'; wait for 3*T;
    b <= '1'; wait for 4*T; a <= '1'; wait for 4*T;
    b <= '0'; wait for 4*T; a <= '0'; wait for 4*T;
    assert rev_cnt = 1 report "TEST10: acilde ters yon sayilmadi" severity error;
    assert derr_cnt = 1 report "TEST10: acilde ters yon dir_err uretmemeli" severity error;

    -- 11) ACILDE DOLU OTOPARKA GIRIS: red yok, sayilir
    full_i <= '1';
    a <= '1'; wait for 4*T;
    assert rej = '0' report "TEST11: acilde dolu reddi olmamali" severity error;
    b <= '1'; wait for 4*T; a <= '0'; wait for 4*T; b <= '0'; wait for 4*T;
    assert done_cnt = 7 report "TEST11: acilde dolu otoparka giris sayilmadi" severity error;
    emerg <= '0'; full_i <= '0'; wait for (CLOSE+3)*T;

    assert serr_cnt = 3 report "SON: beklenmeyen sensor_err" severity error;
    report "TB_ENTRY_FSM TAMAMLANDI (hatalar yukarida varsa FAIL'dir)" severity note;
    sim_done <= '1';
    wait;
  end process;

end architecture sim;
