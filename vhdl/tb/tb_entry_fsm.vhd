--------------------------------------------------------------------------------
-- tb_entry_fsm.vhd
-- Giriş FSM'i için kendi kendini kontrol eden testbench.
-- 6 senaryo: normal giriş, ters yön, dolu reddi, geri çekilme,
--            acil durum, sensör takılması (timeout).
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;

entity tb_entry_fsm is
end entity tb_entry_fsm;

architecture sim of tb_entry_fsm is

  constant T : time := 10 ns;

  signal clk      : std_logic := '0';
  signal rst      : std_logic := '1';
  signal a        : std_logic := '0';
  signal b        : std_logic := '0';
  signal full_i   : std_logic := '0';
  signal emerg    : std_logic := '0';
  signal barrier  : std_logic;
  signal done     : std_logic;
  signal rej      : std_logic;
  signal err      : std_logic;
  signal done_cnt : integer := 0;
  signal sim_done : std_logic := '0';

begin

  -- sim_done='1' olunca saat durur ve simülasyon kendiliğinden biter
  clk <= not clk after T/2 when sim_done = '0' else '0';

  uut : entity work.entry_fsm
    generic map (ERROR_TIMEOUT => 300,          -- test için kısa timeout
                 GAP_TIMEOUT   => 50)
    port map (
      clk          => clk,
      rst          => rst,
      sen_a        => a,
      sen_b        => b,
      parking_full => full_i,
      emergency    => emerg,
      barrier_open => barrier,
      entry_done   => done,
      reject_req   => rej,
      error        => err
    );

  -- Tamamlanan girişleri say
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

    -- 1) NORMAL GIRIS: A -> B (A hala 1) -> A=0 -> B=0
    a <= '1'; wait for 5*T;
    assert barrier = '1' report "TEST1: bariyer acilmadi" severity error;
    b <= '1'; wait for 5*T;
    a <= '0'; wait for 5*T;
    b <= '0'; wait for 3*T;
    assert done_cnt = 1 report "TEST1: tamamlanan giris sayilmadi" severity error;
    assert barrier = '0' report "TEST1: bariyer kapanmadi" severity error;

    -- 2) TERS YON: B once gelirse alarm
    b <= '1'; wait for 3*T;
    assert err = '1' report "TEST2: ters yon alarm vermedi" severity error;
    b <= '0'; wait for 2*T;
    rst <= '1'; wait for 2*T;
    rst <= '0'; wait for 2*T;

    -- 3) OTOPARK DOLU: giris reddedilir
    full_i <= '1'; a <= '1'; wait for 3*T;
    assert rej = '1' report "TEST3: dolu reddi uretilmedi" severity error;
    assert barrier = '0' report "TEST3: dolu iken bariyer acildi" severity error;
    a <= '0'; wait for 3*T;
    assert rej = '0' report "TEST3: reddi kalkmadi" severity error;
    full_i <= '0'; wait for 2*T;

    -- 4) GERI CEKILME: A+B -> B=0 (A=1) -> A=0 ; sayilmamali
    a <= '1'; wait for 4*T;
    b <= '1'; wait for 4*T;
    b <= '0'; wait for 4*T;
    a <= '0'; wait for 4*T;
    assert done_cnt = 1 report "TEST4: geri cekilme yanlis sayildi" severity error;

    -- 5) ACIL DURUM: bariyer her durumda acik
    emerg <= '1'; wait for 3*T;
    assert barrier = '1' report "TEST5: acil durumda bariyer kapali" severity error;
    emerg <= '0'; wait for 3*T;

    -- 6) SENSOR TAKILMASI: ERROR_TIMEOUT (300 cevrim) asilirsa alarm
    a <= '1'; wait for 400*T;
    assert err = '1' report "TEST6: timeout alarmi uretilmedi" severity error;
    a <= '0'; wait for 3*T;

    -- Hatayi temizle
    rst <= '1'; wait for 2*T;
    rst <= '0'; wait for 2*T;

    -- 7) SENSOR BOSLUGU: A -> (A=0, bosluk) -> B ; normal giris sayilmali
    a <= '1'; wait for 3*T;
    a <= '0'; wait for 5*T;
    assert barrier = '1' report "TEST7: gap sirasinda bariyer kapandi" severity error;
    b <= '1'; wait for 4*T;
    b <= '0'; wait for 4*T;
    assert done_cnt = 2 report "TEST7: bosluklu giris sayilmadi" severity error;
    assert err = '0' report "TEST7: bosluk hatali sayildi" severity error;

    -- 8) BOSLUK ZAMAN ASIMI: A tetiklenip B hic gelmezse sayilmadan kapanmali
    a <= '1'; wait for 3*T;
    a <= '0'; wait for 80*T;
    assert done_cnt = 2 report "TEST8: gap timeout yanlis saydi" severity error;
    assert barrier = '0' report "TEST8: gap timeout sonrasi bariyer kapali degil" severity error;
    assert err = '0' report "TEST8: gap timeout alarm uretmemeli" severity error;

    report "TB_ENTRY_FSM TAMAMLANDI (hatalar yukarida varsa FAIL'dir)" severity note;
    sim_done <= '1';
    wait;
  end process;

end architecture sim;
