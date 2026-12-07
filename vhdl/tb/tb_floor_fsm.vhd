--------------------------------------------------------------------------------
-- tb_floor_fsm.vhd
-- Kat geçiş FSM'i için kendi kendini kontrol eden testbench.
-- Senaryolar: giriş (overlap), çıkış (overlap), giriş (gap), çıkış (gap),
--             geri çekilme, aynı anda iki sensör (alarm), sensör takılması.
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;

entity tb_floor_fsm is
end entity tb_floor_fsm;

architecture sim of tb_floor_fsm is

  constant T : time := 10 ns;

  signal clk      : std_logic := '0';
  signal rst      : std_logic := '1';
  signal a        : std_logic := '0';
  signal b        : std_logic := '0';
  signal emerg    : std_logic := '0';
  signal inc      : std_logic;
  signal dec      : std_logic;
  signal err      : std_logic;
  signal inc_cnt  : integer := 0;
  signal dec_cnt  : integer := 0;
  signal sim_done : std_logic := '0';

begin

  clk <= not clk after T/2 when sim_done = '0' else '0';

  uut : entity work.floor_fsm
    generic map (ERROR_TIMEOUT => 300, GAP_TIMEOUT => 50)
    port map (
      clk       => clk,
      rst       => rst,
      emergency => emerg,
      sen_a     => a,
      sen_b     => b,
      inc_pulse => inc,
      dec_pulse => dec,
      error     => err
    );

  process (clk)
  begin
    if rising_edge(clk) then
      if inc = '1' then inc_cnt <= inc_cnt + 1; end if;
      if dec = '1' then dec_cnt <= dec_cnt + 1; end if;
    end if;
  end process;

  stim : process
  begin
    rst <= '1'; wait for 3*T;
    rst <= '0'; wait for 2*T;

    -- 1) KATA GIRIS (overlap): A -> B -> A=0 -> B=0 : inc
    a <= '1'; wait for 4*T;
    b <= '1'; wait for 4*T;
    a <= '0'; wait for 4*T;
    b <= '0'; wait for 4*T;
    assert inc_cnt = 1 report "TEST1: kata giris sayilmadi" severity error;
    assert dec_cnt = 0 report "TEST1: yanlis cikis sayildi" severity error;

    -- 2) KATTAN CIKIS (overlap): B -> A -> B=0 -> A=0 : dec
    b <= '1'; wait for 4*T;
    a <= '1'; wait for 4*T;
    b <= '0'; wait for 4*T;
    a <= '0'; wait for 4*T;
    assert dec_cnt = 1 report "TEST2: kattan cikis sayilmadi" severity error;
    assert inc_cnt = 1 report "TEST2: yanlis giris sayildi" severity error;

    -- 3) KATA GIRIS (gap): A -> A=0 -> bosluk -> B -> B=0 : inc
    a <= '1'; wait for 3*T;
    a <= '0'; wait for 5*T;
    b <= '1'; wait for 3*T;
    b <= '0'; wait for 4*T;
    assert inc_cnt = 2 report "TEST3: bosluklu giris sayilmadi" severity error;
    assert err = '0' report "TEST3: bosluk alarm uretti" severity error;

    -- 4) KATTAN CIKIS (gap): B -> B=0 -> bosluk -> A -> A=0 : dec
    b <= '1'; wait for 3*T;
    b <= '0'; wait for 5*T;
    a <= '1'; wait for 3*T;
    a <= '0'; wait for 4*T;
    assert dec_cnt = 2 report "TEST4: bosluklu cikis sayilmadi" severity error;

    -- 5) GERI CEKILME: A+B -> B=0 (A=1) -> A=0 : sayilmamali
    a <= '1'; wait for 4*T;
    b <= '1'; wait for 4*T;
    b <= '0'; wait for 4*T;
    a <= '0'; wait for 4*T;
    assert inc_cnt = 2 report "TEST5: geri cekilme yanlis sayildi" severity error;
    assert dec_cnt = 2 report "TEST5: geri cekilme yanlis sayildi" severity error;

    -- 6) AYNI ANDA IKI SENSOR: alarm
    a <= '1'; b <= '1'; wait for 3*T;
    assert err = '1' report "TEST6: ayni anda sensor alarm vermedi" severity error;
    a <= '0'; b <= '0'; wait for 2*T;
    rst <= '1'; wait for 2*T;
    rst <= '0'; wait for 2*T;

    -- 7) SENSOR TAKILMASI: timeout -> alarm
    a <= '1'; wait for 400*T;
    assert err = '1' report "TEST7: timeout alarmi uretilmedi" severity error;
    a <= '0'; wait for 2*T;

    report "TB_FLOOR_FSM TAMAMLANDI (hatalar yukarida varsa FAIL'dir)" severity note;
    sim_done <= '1';
    wait;
  end process;

end architecture sim;
