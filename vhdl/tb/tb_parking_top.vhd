--------------------------------------------------------------------------------
-- tb_parking_top.vhd
-- Çok Katlı Otopark Kontrol Sistemi (parking_top) uçtan uca sistem testbench'i.
-- (3 kat x 10 araç = 30 kapasite, SERİ rampa düzeni)
--
-- Doğrulanan temel gereksinimler:
--   S1) Ham sensör sıçraması (glitch) filtrelenir
--   S2) Otoparkın en boş kat önerisiyle doldurulması (seri rampalar),
--       eşitlikte küçük numaralı kat, % ve 4 seviye + LED çubuğu
--   S3) Dolu otoparkta giriş reddi; yer açılınca bekleyen araca bariyer
--   S4) Acil durumda iki bariyerin de açık tutulması ve kapanma gecikmesi
--   S5) Normal senaryolarda hiçbir alarm üretilmemesi
-- Ayrıntılı uç durumlar tb_senaryolar.vhd içindedir.
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

use work.parking_pkg.all;

entity tb_parking_top is
end entity tb_parking_top;

architecture sim of tb_parking_top is

  constant T          : time    := 10 ns;   -- 100 MHz
  constant NF         : integer := 3;
  constant CAP        : integer := 10;
  constant DB_CYC     : integer := 4;
  constant ERR_TO     : integer := 250;
  constant GAP_TO     : integer := 50;
  constant CLOSE      : integer := 20;
  constant PULSE_HOLD : time    := 8 * T;   -- > SYNC(2) + DB_CYC(4)

  signal clk             : std_logic := '0';
  signal rst             : std_logic := '1';
  signal entry_a_raw     : std_logic := '0';
  signal entry_b_raw     : std_logic := '0';
  signal exit_a_raw      : std_logic := '0';
  signal exit_b_raw      : std_logic := '0';
  signal ramp_a_raw      : std_logic_vector(NF-1 downto 0) := (others => '0');
  signal ramp_b_raw      : std_logic_vector(NF-1 downto 0) := (others => '0');
  signal emergency       : std_logic := '0';
  signal alarm_clr       : std_logic := '0';

  signal entry_barrier   : std_logic;
  signal exit_barrier    : std_logic;
  signal entry_reject    : std_logic;
  signal assigned_floor  : std_logic_vector(FLOOR_IDX_W-1 downto 0);
  signal total_count     : unsigned(CNT_W-1 downto 0);
  signal floor_counts    : floor_cnt_array;
  signal occupancy_pct   : std_logic_vector(6 downto 0);
  signal occupancy_level : std_logic_vector(1 downto 0);
  signal level_leds      : std_logic_vector(3 downto 0);
  signal full            : std_logic;
  signal sensor_alarm    : std_logic;
  signal yon_alarm       : std_logic;

  signal sim_done        : std_logic := '0';

begin

  clk <= not clk after T/2 when sim_done = '0' else '0';

  uut : entity work.parking_top
    generic map (
      NUM_FLOORS         => NF,
      CAPACITY_PER_FLOOR => CAP,
      DEBOUNCE_CYCLES    => DB_CYC,
      ERROR_TIMEOUT      => ERR_TO,
      GAP_TIMEOUT        => GAP_TO,
      CLOSE_DELAY        => CLOSE
    )
    port map (
      clk => clk, rst => rst,
      entry_a_raw => entry_a_raw, entry_b_raw => entry_b_raw,
      exit_a_raw  => exit_a_raw,  exit_b_raw  => exit_b_raw,
      ramp_a_raw  => ramp_a_raw,  ramp_b_raw  => ramp_b_raw,
      emergency => emergency, alarm_clr => alarm_clr,
      entry_barrier => entry_barrier, exit_barrier => exit_barrier,
      entry_reject => entry_reject, assigned_floor => assigned_floor,
      total_count => total_count, floor_counts => floor_counts,
      occupancy_pct => occupancy_pct, occupancy_level => occupancy_level,
      level_leds => level_leds, full => full,
      sensor_alarm => sensor_alarm, yon_alarm => yon_alarm
    );

  stim : process
    variable target_f : integer;

    -- Kapıdan normal geçiş (A -> A+B -> B -> boş)
    procedure pass_gate (signal sa, sb : out std_logic) is
    begin
      sa <= '1'; wait for PULSE_HOLD;
      sb <= '1'; wait for PULSE_HOLD;
      sa <= '0'; wait for PULSE_HOLD;
      sb <= '0'; wait for PULSE_HOLD;
    end procedure;

    -- Rampa r'den yukarı (A -> B) / aşağı (B -> A)
    procedure ramp_up (r : integer) is
    begin
      ramp_a_raw(r) <= '1'; wait for PULSE_HOLD;
      ramp_b_raw(r) <= '1'; wait for PULSE_HOLD;
      ramp_a_raw(r) <= '0'; wait for PULSE_HOLD;
      ramp_b_raw(r) <= '0'; wait for PULSE_HOLD;
    end procedure;

    procedure ramp_down (r : integer) is
    begin
      ramp_b_raw(r) <= '1'; wait for PULSE_HOLD;
      ramp_a_raw(r) <= '1'; wait for PULSE_HOLD;
      ramp_b_raw(r) <= '0'; wait for PULSE_HOLD;
      ramp_a_raw(r) <= '0'; wait for PULSE_HOLD;
    end procedure;

    -- Seri düzende kat f'ye (0 = Kat 1) çıkış: Rampa 1..f+1 yukarı
    procedure park_at (f : integer) is
    begin
      for r in 0 to f loop
        ramp_up(r);
      end loop;
    end procedure;

    -- Kat f'den giriş katına iniş
    procedure leave_from (f : integer) is
    begin
      for r in f downto 0 loop
        ramp_down(r);
      end loop;
    end procedure;

  begin
    rst <= '1'; wait for 4*T;
    rst <= '0'; wait for 16*T;               -- STARTUP

    ----------------------------------------------------------------------------
    -- S1: Sensör sıçraması (glitch < DB_CYC) -> yok sayılmalı
    ----------------------------------------------------------------------------
    entry_a_raw <= '1'; wait for 2*T;
    entry_a_raw <= '0'; wait for 6*T;
    assert entry_barrier = '0' report "S1: sicrama bariyeri acti" severity error;
    assert to_integer(total_count) = 0 report "S1: sicrama arac saydi" severity error;

    ----------------------------------------------------------------------------
    -- S2: 30 aracı en boş kat önerisine göre park ederek doldur
    ----------------------------------------------------------------------------
    assert to_integer(unsigned(assigned_floor)) = 0
      report "S2: bos otoparkta esitlik -> Kat 1 (0) onerilmeli" severity error;
    assert occupancy_level = OCC_0_49 and level_leds = "1000"
      report "S2: bos otopark seviye 00 / LED 1000" severity error;

    for c in 1 to 30 loop
      target_f := to_integer(unsigned(assigned_floor));
      assert target_f = (c-1) mod NF
        report "S2: en bos kat / esitlikte kucuk kat onerisi hatali (arac " &
               integer'image(c) & ")" severity error;
      pass_gate(entry_a_raw, entry_b_raw);
      park_at(target_f);

      if c = 14 then
        assert to_integer(unsigned(occupancy_pct)) = 46 and occupancy_level = OCC_0_49
          report "S2: 14 arac %46 / 00" severity error;
      elsif c = 15 then
        assert to_integer(unsigned(occupancy_pct)) = 50 and occupancy_level = OCC_50_79
               and level_leds = "1100"
          report "S2: 15 arac %50 / 01 / 1100" severity error;
      elsif c = 23 then
        assert occupancy_level = OCC_50_79 report "S2: 23 arac seviye 01" severity error;
      elsif c = 24 then
        assert to_integer(unsigned(occupancy_pct)) = 80 and occupancy_level = OCC_80_99
               and level_leds = "1110"
          report "S2: 24 arac %80 / 10 / 1110" severity error;
      elsif c = 29 then
        assert occupancy_level = OCC_80_99 and full = '0'
          report "S2: 29 arac seviye 10, full=0" severity error;
      elsif c = 30 then
        assert to_integer(unsigned(occupancy_pct)) = 100 and occupancy_level = OCC_FULL
               and level_leds = "1111" and full = '1'
          report "S2: 30 arac %100 / 11 / 1111 / full" severity error;
      end if;
    end loop;

    assert to_integer(floor_counts(0)) = 10 and
           to_integer(floor_counts(1)) = 10 and
           to_integer(floor_counts(2)) = 10
      report "S2: Tum katlar [10,10,10] olmaliydi" severity error;
    wait for (CLOSE+4)*T;

    ----------------------------------------------------------------------------
    -- S3: Dolu otopark -> red; yer açılınca bekleyen araca bariyer
    ----------------------------------------------------------------------------
    entry_a_raw <= '1'; wait for PULSE_HOLD;
    assert entry_reject = '1' report "S3: dolu otoparkta red yok" severity error;
    assert entry_barrier = '0' report "S3: dolu otoparkta bariyer acildi" severity error;

    leave_from(1);                            -- Kat 2'den bir araç iner
    pass_gate(exit_a_raw, exit_b_raw);        -- ve çıkar
    assert to_integer(total_count) = 29 and full = '0'
      report "S3: cikis sonrasi 29 / full=0" severity error;
    wait for 3*T;
    assert entry_reject = '0' and entry_barrier = '1'
      report "S3: yer acilinca bekleyen araca bariyer acilmadi" severity error;
    assert to_integer(unsigned(assigned_floor)) = 1
      report "S3: tek bos yeri olan Kat 2 (1) onerilmeli" severity error;
    entry_b_raw <= '1'; wait for PULSE_HOLD;
    entry_a_raw <= '0'; wait for PULSE_HOLD;
    entry_b_raw <= '0'; wait for PULSE_HOLD;
    park_at(1);
    assert to_integer(total_count) = 30 and to_integer(floor_counts(1)) = 10
      report "S3: bekleyen arac girisi sonrasi 30" severity error;
    wait for (CLOSE+4)*T;

    ----------------------------------------------------------------------------
    -- S4: Acil durum -> iki bariyer açık; bitince kapanma gecikmesiyle kapanır
    ----------------------------------------------------------------------------
    emergency <= '1'; wait for 4*T;
    assert entry_barrier = '1' and exit_barrier = '1'
      report "S4: acilde bariyerler acik degil" severity error;
    emergency <= '0'; wait for 4*T;
    assert entry_barrier = '1' and exit_barrier = '1'
      report "S4: kapanma gecikmesi uygulanmadi" severity error;
    wait for (CLOSE+2)*T;
    assert entry_barrier = '0' and exit_barrier = '0'
      report "S4: acil bitince bariyerler kapanmadi" severity error;

    ----------------------------------------------------------------------------
    -- S5: Normal senaryolarda alarm yok
    ----------------------------------------------------------------------------
    assert sensor_alarm = '0' and yon_alarm = '0'
      report "S5: normal senaryolarda alarm olmamali" severity error;

    report "TB_PARKING_TOP TAMAMLANDI (hatalar yukarida varsa FAIL'dir)" severity note;
    sim_done <= '1';
    wait;
  end process;

end architecture sim;
