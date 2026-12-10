--------------------------------------------------------------------------------
-- parking_top.vhd
-- ÜST MODÜL: tüm alt sistemleri birbirine bağlar.
--
--   Ham sensörler -> sensor_debounce -> {entry_fsm, exit_fsm, floor_fsm x N}
--   Kapı FSM'leri (4 yön kaynağı) + rampa FSM'leri (yukarı/aşağı)
--       -> occupancy (toplam + kat sayıları, %, seviye, LED, full)
--   occupancy -> floor_alloc -> assigned_floor (en boş kat ÖNERİSİ)
--   Hata darbeleri -> alarm register'ları (sensor_alarm, yon_alarm)
--
-- Alarmlar (Karar 3, 6):
--   sensor_alarm : cihaz arızası (zaman aşımı, iki sensör aynı anda,
--                  sayaç alt/üst sınır ihlali)
--   yon_alarm    : sürücü hatası (normal durumda ters yön)
--   İkisi de kalıcıdır (latched) ve YALNIZCA alarm_clr ile temizlenir;
--   reset kullanılmaz çünkü reset sayaçları da sıfırlar. Aynı çevrimde hem
--   yeni hata hem alarm_clr gelirse yeni hata kazanır (kaybolmaz).
--
-- Kat ataması (Karar 7b): rezervasyon YOKTUR; assigned_floor yalnızca o anki
--   kat sayılarına göre en boş katı öneren kombinasyonel bir çıkıştır.
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

use work.parking_pkg.all;

entity parking_top is
  generic (
    NUM_FLOORS         : integer := 3;
    CAPACITY_PER_FLOOR : integer := 10;
    DEBOUNCE_CYCLES    : integer := 1000;          -- 100 MHz'de 10 us
    ERROR_TIMEOUT      : integer := 500_000_000;   -- 100 MHz'de 5 s
    GAP_TIMEOUT        : integer := 200_000_000;   -- 100 MHz'de 2 s
    CLOSE_DELAY        : integer := 100_000_000    -- 100 MHz'de 1 s
  );
  port (
    clk            : in  std_logic;
    rst            : in  std_logic;                -- asenkron, aktif-HIGH

    -- Ham sensör girişleri (aktif-HIGH; filtreleme içeride yapılır)
    entry_a_raw    : in  std_logic;
    entry_b_raw    : in  std_logic;
    exit_a_raw     : in  std_logic;
    exit_b_raw     : in  std_logic;
    ramp_a_raw     : in  std_logic_vector(NUM_FLOORS-1 downto 0);  -- rampa alt sensörü
    ramp_b_raw     : in  std_logic_vector(NUM_FLOORS-1 downto 0);  -- rampa üst sensörü

    emergency      : in  std_logic;                -- acil durum
    alarm_clr      : in  std_logic;                -- alarm temizleme butonu

    -- Bariyer / reddetme
    entry_barrier  : out std_logic;                -- '1' = açık
    exit_barrier   : out std_logic;
    entry_reject   : out std_logic;                -- dolu -> giriş reddi

    -- Sayım / doluluk / atama
    assigned_floor  : out std_logic_vector(FLOOR_IDX_W-1 downto 0);  -- 0 = Kat 1
    total_count     : out unsigned(CNT_W-1 downto 0);
    floor_counts    : out floor_cnt_array;         -- 0..NUM_FLOORS-1 geçerli
    occupancy_pct   : out std_logic_vector(6 downto 0);
    occupancy_level : out std_logic_vector(1 downto 0);
    level_leds      : out std_logic_vector(3 downto 0);
    full            : out std_logic;

    -- Alarmlar
    sensor_alarm   : out std_logic;                -- cihaz arızası
    yon_alarm      : out std_logic                 -- ters yön (sürücü hatası)
  );
end entity parking_top;

architecture rtl of parking_top is

  -- Reset sonrası FSM'lerin beklediği süre: senkronizör (2) + debounce + pay
  constant STARTUP_CYCLES : integer := DEBOUNCE_CYCLES + 4;

  -- Filtrelenmiş sensörler
  signal entry_a, entry_b : std_logic;
  signal exit_a,  exit_b  : std_logic;
  signal ramp_a,  ramp_b  : std_logic_vector(NUM_FLOORS-1 downto 0);
  signal alarm_clr_s      : std_logic;

  -- emergency için 2-FF senkronizatör (debounce yok: acil durum gecikmesiz olmalı)
  signal emerg_ff         : std_logic_vector(1 downto 0) := (others => '0');
  signal emergency_s      : std_logic;

  -- Kapı FSM çıkışları
  signal entry_barrier_s           : std_logic;
  signal entry_done, entry_rev     : std_logic;
  signal exit_done,  exit_rev      : std_logic;
  signal entry_serr, entry_derr    : std_logic;
  signal exit_serr,  exit_derr     : std_logic;

  -- Rampa FSM çıkışları
  signal ramp_up, ramp_down, ramp_serr : std_logic_vector(NUM_FLOORS-1 downto 0);

  -- Doluluk modülü çıkışları
  signal total_s   : unsigned(CNT_W-1 downto 0);
  signal fc_s      : floor_cnt_array;
  signal full_s    : std_logic;
  signal count_err : std_logic;

  -- Kat atama
  signal best_floor_s : std_logic_vector(FLOOR_IDX_W-1 downto 0);

  -- Alarmlar
  signal any_serr       : std_logic;
  signal any_derr       : std_logic;
  signal sensor_alarm_r : std_logic := '0';
  signal yon_alarm_r    : std_logic := '0';

begin

  assert (NUM_FLOORS >= 1) and (NUM_FLOORS <= MAX_FLOORS)
    report "NUM_FLOORS 1..MAX_FLOORS araliginda olmalidir"
    severity failure;

  assert (CAPACITY_PER_FLOOR >= 1) and (NUM_FLOORS * CAPACITY_PER_FLOOR <= CNT_MAX)
    report "Toplam kapasite CNT_W sayac sinirini asiyor"
    severity failure;

  ------------------------------------------------------------------------------
  -- Giriş / çıkış kapısı sensör filtreleri + alarm_clr buton filtresi
  ------------------------------------------------------------------------------
  u_db_entry_a : entity work.sensor_debounce
    generic map (DEBOUNCE_CYCLES => DEBOUNCE_CYCLES)
    port map (clk => clk, rst => rst, raw => entry_a_raw, clean => entry_a);

  u_db_entry_b : entity work.sensor_debounce
    generic map (DEBOUNCE_CYCLES => DEBOUNCE_CYCLES)
    port map (clk => clk, rst => rst, raw => entry_b_raw, clean => entry_b);

  u_db_exit_a : entity work.sensor_debounce
    generic map (DEBOUNCE_CYCLES => DEBOUNCE_CYCLES)
    port map (clk => clk, rst => rst, raw => exit_a_raw, clean => exit_a);

  u_db_exit_b : entity work.sensor_debounce
    generic map (DEBOUNCE_CYCLES => DEBOUNCE_CYCLES)
    port map (clk => clk, rst => rst, raw => exit_b_raw, clean => exit_b);

  u_db_alarm_clr : entity work.sensor_debounce
    generic map (DEBOUNCE_CYCLES => DEBOUNCE_CYCLES)
    port map (clk => clk, rst => rst, raw => alarm_clr, clean => alarm_clr_s);

  ------------------------------------------------------------------------------
  -- emergency senkronizasyonu: asenkron dış girişin metastabilite riskini
  -- azaltır ve tüm FSM'lerin AYNI çevrimde AYNI değeri görmesini sağlar.
  -- (Sensör girişleri ve alarm_clr zaten sensor_debounce içindeki 2-FF
  -- zincirinden geçer.) Gecikme: 2 çevrim (100 MHz'de 20 ns).
  ------------------------------------------------------------------------------
  process (clk, rst)
  begin
    if rst = '1' then
      emerg_ff <= (others => '0');
    elsif rising_edge(clk) then
      emerg_ff <= emerg_ff(0) & emergency;
    end if;
  end process;

  emergency_s <= emerg_ff(1);

  ------------------------------------------------------------------------------
  -- Rampa başına: sensör filtreleri + kat geçiş FSM'i (seri düzen)
  ------------------------------------------------------------------------------
  gen_ramps : for i in 0 to NUM_FLOORS-1 generate

    u_db_ramp_a : entity work.sensor_debounce
      generic map (DEBOUNCE_CYCLES => DEBOUNCE_CYCLES)
      port map (clk => clk, rst => rst, raw => ramp_a_raw(i), clean => ramp_a(i));

    u_db_ramp_b : entity work.sensor_debounce
      generic map (DEBOUNCE_CYCLES => DEBOUNCE_CYCLES)
      port map (clk => clk, rst => rst, raw => ramp_b_raw(i), clean => ramp_b(i));

    u_floor_fsm : entity work.floor_fsm
      generic map (
        ERROR_TIMEOUT  => ERROR_TIMEOUT,
        GAP_TIMEOUT    => GAP_TIMEOUT,
        STARTUP_CYCLES => STARTUP_CYCLES
      )
      port map (
        clk        => clk,
        rst        => rst,
        sen_a      => ramp_a(i),
        sen_b      => ramp_b(i),
        alarm_clr  => alarm_clr_s,
        up_pulse   => ramp_up(i),
        down_pulse => ramp_down(i),
        sensor_err => ramp_serr(i)
      );

  end generate gen_ramps;

  ------------------------------------------------------------------------------
  -- Giriş / çıkış kapısı FSM'leri
  ------------------------------------------------------------------------------
  u_entry_fsm : entity work.entry_fsm
    generic map (
      ERROR_TIMEOUT  => ERROR_TIMEOUT,
      GAP_TIMEOUT    => GAP_TIMEOUT,
      CLOSE_DELAY    => CLOSE_DELAY,
      STARTUP_CYCLES => STARTUP_CYCLES
    )
    port map (
      clk          => clk,
      rst          => rst,
      sen_a        => entry_a,
      sen_b        => entry_b,
      parking_full => full_s,
      emergency    => emergency_s,
      alarm_clr    => alarm_clr_s,
      barrier_open => entry_barrier_s,
      entry_done   => entry_done,
      rev_done     => entry_rev,
      reject_req   => entry_reject,
      sensor_err   => entry_serr,
      dir_err      => entry_derr
    );

  u_exit_fsm : entity work.exit_fsm
    generic map (
      ERROR_TIMEOUT  => ERROR_TIMEOUT,
      GAP_TIMEOUT    => GAP_TIMEOUT,
      CLOSE_DELAY    => CLOSE_DELAY,
      STARTUP_CYCLES => STARTUP_CYCLES
    )
    port map (
      clk          => clk,
      rst          => rst,
      sen_a        => exit_a,
      sen_b        => exit_b,
      emergency    => emergency_s,
      alarm_clr    => alarm_clr_s,
      barrier_open => exit_barrier,
      exit_done    => exit_done,
      rev_done     => exit_rev,
      sensor_err   => exit_serr,
      dir_err      => exit_derr
    );

  ------------------------------------------------------------------------------
  -- Sayım / doluluk
  ------------------------------------------------------------------------------
  u_occupancy : entity work.occupancy
    generic map (
      NUM_FLOORS         => NUM_FLOORS,
      CAPACITY_PER_FLOOR => CAPACITY_PER_FLOOR
    )
    port map (
      clk             => clk,
      rst             => rst,
      entry_in        => entry_done,
      exit_in         => exit_rev,
      entry_out       => entry_rev,
      exit_out        => exit_done,
      ramp_up         => ramp_up,
      ramp_down       => ramp_down,
      total_count     => total_s,
      floor_counts    => fc_s,
      occupancy_pct   => occupancy_pct,
      occupancy_level => occupancy_level,
      level_leds      => level_leds,
      full            => full_s,
      count_err       => count_err
    );

  ------------------------------------------------------------------------------
  -- En boş kat önerisi (rezervasyonsuz)
  ------------------------------------------------------------------------------
  u_floor_alloc : entity work.floor_alloc
    generic map (
      NUM_FLOORS         => NUM_FLOORS,
      CAPACITY_PER_FLOOR => CAPACITY_PER_FLOOR
    )
    port map (
      floor_counts => fc_s,
      best_floor   => best_floor_s,
      found        => open             -- tüm katlar doluysa entry_reject zaten 1
    );

  ------------------------------------------------------------------------------
  -- Alarm register'ları: hata darbesi KURAR, alarm_clr TEMİZLER
  ------------------------------------------------------------------------------
  process (entry_serr, exit_serr, ramp_serr, count_err)
    variable a : std_logic;
  begin
    a := entry_serr or exit_serr or count_err;
    for i in 0 to NUM_FLOORS-1 loop
      a := a or ramp_serr(i);
    end loop;
    any_serr <= a;
  end process;

  any_derr <= entry_derr or exit_derr;

  process (clk, rst)
  begin
    if rst = '1' then
      sensor_alarm_r <= '0';
      yon_alarm_r    <= '0';
    elsif rising_edge(clk) then
      if any_serr = '1' then
        sensor_alarm_r <= '1';               -- yeni hata temizlemeye üstün
      elsif alarm_clr_s = '1' then
        sensor_alarm_r <= '0';
      end if;

      if any_derr = '1' then
        yon_alarm_r <= '1';
      elsif alarm_clr_s = '1' then
        yon_alarm_r <= '0';
      end if;
    end if;
  end process;

  ------------------------------------------------------------------------------
  -- Çıkış bağlantıları
  ------------------------------------------------------------------------------
  entry_barrier  <= entry_barrier_s;
  assigned_floor <= best_floor_s;            -- found='0' (her kat dolu) ise 0
  total_count    <= total_s;
  floor_counts   <= fc_s;
  full           <= full_s;
  sensor_alarm   <= sensor_alarm_r;
  yon_alarm      <= yon_alarm_r;

end architecture rtl;
