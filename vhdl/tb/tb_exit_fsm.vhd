--------------------------------------------------------------------------------
-- tb_exit_fsm.vhd
-- Çıkış FSM'i için kendi kendini kontrol eden testbench.
-- Senaryolar: normal çıkış, ters yön, geri çekilme, acil durum,
--             sensör takılması (timeout), sensör boşluğu (gap), gap timeout.
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;

entity tb_exit_fsm is
end entity tb_exit_fsm;

architecture sim of tb_exit_fsm is

  constant T : time := 10 ns;

  signal clk      : std_logic := '0';
  signal rst      : std_logic := '1';
  signal a        : std_logic := '0';
  signal b        : std_logic := '0';
  signal emerg    : std_logic := '0';
  signal barrier  : std_logic;
  signal done     : std_logic;
  signal err      : std_logic;
  signal done_cnt : integer := 0;
  signal sim_done : std_logic := '0';

begin

  clk <= not clk after T/2 when sim_done = '0' else '0';

  uut : entity work.exit_fsm
    generic map (ERROR_TIMEOUT => 300, GAP_TIMEOUT => 50)
    port map (
      clk          => clk,
      rst          => rst,
      sen_a        => a,
      sen_b        => b,
      emergency    => emerg,
      barrier_open => barrier,
      exit_done    => done,
      error        => err
    );

  process (clk)
  begin
    if rising_edge(clk) then
      if done = '1' then
        done_cnt <= done_cnt + 1;
      end if;
    end if;
  end process;

  stim : process
  begin
    rst <= '1'; wait for 3*T;
    rst <= '0'; wait for 2*T;

    -- 1) NORMAL CIKIS: A -> B (A hala 1) -> A=0 -> B=0
    a <= '1'; wait for 5*T;
    assert barrier = '1' report "TEST1: bariyer acilmadi" severity error;
    b <= '1'; wait for 5*T;
    a <= '0'; wait for 5*T;
    b <= '0'; wait for 3*T;
    assert done_cnt = 1 report "TEST1: tamamlanan cikis sayilmadi" severity error;
    assert barrier = '0' report "TEST1: bariyer kapanmadi" severity error;

    -- 2) TERS YON: B once gelirse alarm
    b <= '1'; wait for 3*T;
    assert err = '1' report "TEST2: ters yon alarm vermedi" severity error;
    b <= '0'; wait for 2*T;
    rst <= '1'; wait for 2*T;
    rst <= '0'; wait for 2*T;

    -- 3) GERI CEKILME: A+B -> B=0 (A=1) -> A=0 ; sayilmamali
    a <= '1'; wait for 4*T;
    b <= '1'; wait for 4*T;
    b <= '0'; wait for 4*T;
    a <= '0'; wait for 4*T;
    assert done_cnt = 1 report "TEST3: geri cekilme yanlis sayildi" severity error;

    -- 4) ACIL DURUM: bariyer acik
    emerg <= '1'; wait for 3*T;
    assert barrier = '1' report "TEST4: acil durumda bariyer kapali" severity error;
    emerg <= '0'; wait for 3*T;

    -- 5) SENSOR TAKILMASI: timeout -> alarm
    a <= '1'; wait for 400*T;
    assert err = '1' report "TEST5: timeout alarmi uretilmedi" severity error;
    a <= '0'; wait for 2*T;
    rst <= '1'; wait for 2*T;
    rst <= '0'; wait for 2*T;

    -- 6) SENSOR BOSLUGU: A -> (bosluk) -> B ; normal cikis sayilmali
    a <= '1'; wait for 3*T;
    a <= '0'; wait for 5*T;
    b <= '1'; wait for 4*T;
    b <= '0'; wait for 4*T;
    assert done_cnt = 2 report "TEST6: bosluklu cikis sayilmadi" severity error;
    assert err = '0' report "TEST6: bosluk hatali sayildi" severity error;

    -- 7) BOSLUK ZAMAN ASIMI: B hic gelmezse sayilmadan kapanmali
    a <= '1'; wait for 3*T;
    a <= '0'; wait for 80*T;
    assert done_cnt = 2 report "TEST7: gap timeout yanlis saydi" severity error;
    assert barrier = '0' report "TEST7: gap timeout sonrasi bariyer kapali degil" severity error;
    assert err = '0' report "TEST7: gap timeout alarm uretmemeli" severity error;

    report "TB_EXIT_FSM TAMAMLANDI (hatalar yukarida varsa FAIL'dir)" severity note;
    sim_done <= '1';
    wait;
  end process;

end architecture sim;
