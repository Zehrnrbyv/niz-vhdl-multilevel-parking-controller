--------------------------------------------------------------------------------
-- tb_sensor_debounce.vhd
-- Sensör senkronizasyon ve sıçrama (debounce) filtresi için testbench.
--
-- Senaryolar:
--   1) DEBOUNCE_CYCLES altındaki kısa HIGH gürültü darbelerinin filtrelenmesi
--   2) Kararlı HIGH girişin senkronize edilip çıkışa aktarılması
--   3) Kararlı HIGH sırasında oluşan kısa LOW sıçramalarının yok sayılması
--   4) Kararlı LOW geçişi ve asenkron reset davranışı
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;

entity tb_sensor_debounce is
end entity tb_sensor_debounce;

architecture sim of tb_sensor_debounce is

  constant T        : time    := 10 ns;
  constant DB_CYC   : integer := 8;
  constant SYNC_STG : integer := 2;

  signal clk      : std_logic := '0';
  signal rst      : std_logic := '1';
  signal raw      : std_logic := '0';
  signal clean    : std_logic;
  signal sim_done : std_logic := '0';

begin

  clk <= not clk after T/2 when sim_done = '0' else '0';

  uut : entity work.sensor_debounce
    generic map (
      DEBOUNCE_CYCLES => DB_CYC,
      SYNC_STAGES     => SYNC_STG
    )
    port map (
      clk   => clk,
      rst   => rst,
      raw   => raw,
      clean => clean
    );

  stim : process
  begin
    rst <= '1';
    raw <= '0';
    wait for 3*T;
    rst <= '0';
    wait for 2*T;
    assert clean = '0' report "TEST0: reset sonrasi clean=0 olmali" severity error;

    -- 1) KISA GURULTU DARBELERI (< DB_CYC): filtre cikisi degismemeli
    raw <= '1'; wait for 3*T;
    raw <= '0'; wait for 2*T;
    raw <= '1'; wait for 5*T;
    raw <= '0'; wait for 4*T;
    assert clean = '0' report "TEST1: kisa sicrama cikisa sizdi" severity error;

    -- 2) KARARLI HIGH GIRIS (>= SYNC_STG + DB_CYC cevrim)
    raw <= '1';
    wait for (SYNC_STG + DB_CYC + 2)*T;
    assert clean = '1' report "TEST2: kararli HIGH cikisa yansimadi" severity error;

    -- 3) HIGH SIRASINDA KISA LOW SICRAMASI: yok sayilmali
    raw <= '0'; wait for 4*T;
    raw <= '1'; wait for 5*T;
    assert clean = '1' report "TEST3: kisa LOW sicramasi clean'i dusurdu" severity error;

    -- 4) KARARLI LOW GIRIS
    raw <= '0';
    wait for (SYNC_STG + DB_CYC + 2)*T;
    assert clean = '0' report "TEST4: kararli LOW cikisa yansimadi" severity error;

    -- 5) ASENKRON RESET
    raw <= '1';
    wait for (SYNC_STG + DB_CYC + 2)*T;
    assert clean = '1' report "TEST5: on kosul clean=1 saglanamadi" severity error;
    rst <= '1'; wait for T;
    assert clean = '0' report "TEST5: asenkron reset clean'i sifirlamadi" severity error;
    raw <= '0'; rst <= '0'; wait for 2*T;

    report "TB_SENSOR_DEBOUNCE TAMAMLANDI (hatalar yukarida varsa FAIL'dir)" severity note;
    sim_done <= '1';
    wait;
  end process;

end architecture sim;
