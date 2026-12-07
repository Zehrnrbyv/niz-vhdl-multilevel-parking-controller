--------------------------------------------------------------------------------
-- parking_top.vhd
-- ÜST MODÜL: tüm alt sistemleri birbirine bağlar.
--
--   Ham sensörler -> sensor_debounce -> {entry_fsm, exit_fsm, floor_fsm x N}
--   Kapı FSM'leri -> occupancy (toplam + kat sayıları, %, seviye, full)
--   occupancy + rezervasyonlar -> floor_alloc -> assigned_floor
--   Tüm FSM hataları -> alarm
--
-- Rezervasyon mantığı:
--   Giriş tamamlandığında seçilen kat "rezerve" edilir; araç atandığı katın
--   rampasından geçtiğinde (floor_inc) rezervasyon serbest bırakılır.
--   Böylece arka arkaya giren araçlar aynı boş kata yığılmaz.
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
    GAP_TIMEOUT        : integer := 200_000_000    -- 100 MHz'de 2 s
  );
  port (
    clk            : in  std_logic;
    rst            : in  std_logic;                -- asenkron, aktif-HIGH

    -- Ham sensör girişleri (aktif-HIGH; filtreleme içeride yapılır)
    entry_a_raw    : in  std_logic;
    entry_b_raw    : in  std_logic;
    exit_a_raw     : in  std_logic;
    exit_b_raw     : in  std_logic;
    ramp_a_raw     : in  std_logic_vector(NUM_FLOORS-1 downto 0);
    ramp_b_raw     : in  std_logic_vector(NUM_FLOORS-1 downto 0);

    emergency      : in  std_logic;                -- acil durum

    -- Bariyer / reddetme
    entry_barrier  : out std_logic;                -- '1' = açık
    exit_barrier   : out std_logic;
    entry_reject   : out std_logic;                -- dolu -> giriş reddi

    -- Sayım / doluluk / atama
    assigned_floor  : out std_logic_vector(FLOOR_IDX_W-1 downto 0);
    total_count     : out unsigned(CNT_W-1 downto 0);
    floor_counts    : out floor_cnt_array;         -- 0..NUM_FLOORS-1 geçerli
    occupancy_pct   : out std_logic_vector(6 downto 0);
    occupancy_level : out std_logic_vector(1 downto 0);
    full            : out std_logic;

    alarm          : out std_logic                 -- herhangi bir FSM hatası
  );
end entity parking_top;

architecture rtl of parking_top is

  -- Filtrelenmiş sensörler
  signal entry_a, entry_b : std_logic;
  signal exit_a,  exit_b  : std_logic;
  signal ramp_a,  ramp_b  : std_logic_vector(NUM_FLOORS-1 downto 0);

  -- Kapı FSM çıkışları
  signal entry_barrier_s       : std_logic;
  signal entry_done, exit_done : std_logic;
  signal entry_rej_s           : std_logic;
  signal entry_err, exit_err   : std_logic;

  -- Kat FSM çıkışları
  signal floor_inc, floor_dec, floor_err : std_logic_vector(NUM_FLOORS-1 downto 0);

  -- Doluluk modülü çıkışları
  signal total_s : unsigned(CNT_W-1 downto 0);
  signal fc_s    : floor_cnt_array;
  signal pct_s   : std_logic_vector(6 downto 0);
  signal lvl_s   : std_logic_vector(1 downto 0);
  signal full_s  : std_logic;

  -- Kat atama / rezervasyon
  signal eff_counts   : floor_cnt_array;   -- kat sayısı + rezerve araçlar
  signal best_floor_s : std_logic_vector(FLOOR_IDX_W-1 downto 0);
  signal alloc_found  : std_logic;
  signal assigned_r   : std_logic_vector(FLOOR_IDX_W-1 downto 0) := (others => '0');
  signal reserved     : floor_cnt_array := (others => (others => '0'));

begin

  assert (NUM_FLOORS >= 1) and (NUM_FLOORS <= MAX_FLOORS)
    report "NUM_FLOORS 1..MAX_FLOORS araliginda olmalidir"
    severity failure;

  assert (CAPACITY_PER_FLOOR >= 1) and (NUM_FLOORS * CAPACITY_PER_FLOOR <= 2**CNT_W - 1)
    report "Toplam kapasite CNT_W sayac sinirini asiyor"
    severity failure;

  ------------------------------------------------------------------------------
  -- Giriş / çıkış kapısı sensör filtreleri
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

  ------------------------------------------------------------------------------
  -- Kat başına: sensör filtreleri + kat geçiş FSM'i
  ------------------------------------------------------------------------------
  gen_floors : for i in 0 to NUM_FLOORS-1 generate

    u_db_ramp_a : entity work.sensor_debounce
      generic map (DEBOUNCE_CYCLES => DEBOUNCE_CYCLES)
      port map (clk => clk, rst => rst, raw => ramp_a_raw(i), clean => ramp_a(i));

    u_db_ramp_b : entity work.sensor_debounce
      generic map (DEBOUNCE_CYCLES => DEBOUNCE_CYCLES)
      port map (clk => clk, rst => rst, raw => ramp_b_raw(i), clean => ramp_b(i));

    u_floor_fsm : entity work.floor_fsm
      generic map (
        ERROR_TIMEOUT => ERROR_TIMEOUT,
        GAP_TIMEOUT   => GAP_TIMEOUT
      )
      port map (
        clk       => clk,
        rst       => rst,
        emergency => emergency,
        sen_a     => ramp_a(i),
        sen_b     => ramp_b(i),
        inc_pulse => floor_inc(i),
        dec_pulse => floor_dec(i),
        error     => floor_err(i)
      );

  end generate gen_floors;

  ------------------------------------------------------------------------------
  -- Giriş / çıkış kapısı FSM'leri
  ------------------------------------------------------------------------------
  u_entry_fsm : entity work.entry_fsm
    generic map (
      ERROR_TIMEOUT => ERROR_TIMEOUT,
      GAP_TIMEOUT   => GAP_TIMEOUT
    )
    port map (
      clk          => clk,
      rst          => rst,
      sen_a        => entry_a,
      sen_b        => entry_b,
      parking_full => full_s,
      emergency    => emergency,
      barrier_open => entry_barrier_s,
      entry_done   => entry_done,
      reject_req   => entry_rej_s,
      error        => entry_err
    );

  u_exit_fsm : entity work.exit_fsm
    generic map (
      ERROR_TIMEOUT => ERROR_TIMEOUT,
      GAP_TIMEOUT   => GAP_TIMEOUT
    )
    port map (
      clk          => clk,
      rst          => rst,
      sen_a        => exit_a,
      sen_b        => exit_b,
      emergency    => emergency,
      barrier_open => exit_barrier,
      exit_done    => exit_done,
      error        => exit_err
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
      entry_done      => entry_done,
      exit_done       => exit_done,
      floor_inc       => floor_inc,
      floor_dec       => floor_dec,
      total_count     => total_s,
      floor_counts    => fc_s,
      occupancy_pct   => pct_s,
      occupancy_level => lvl_s,
      full            => full_s
    );

  ------------------------------------------------------------------------------
  -- Etkin doluluk: kat sayısı + henüz kata ulaşmamış (rezerve) araçlar
  ------------------------------------------------------------------------------
  process (fc_s, reserved)
  begin
    for i in 0 to MAX_FLOORS-1 loop
      eff_counts(i) <= fc_s(i) + reserved(i);
    end loop;
  end process;

  u_floor_alloc : entity work.floor_alloc
    generic map (
      NUM_FLOORS         => NUM_FLOORS,
      CAPACITY_PER_FLOOR => CAPACITY_PER_FLOOR
    )
    port map (
      floor_counts => eff_counts,
      best_floor   => best_floor_s,
      found        => alloc_found
    );

  ------------------------------------------------------------------------------
  -- Rezervasyonlar ve atanan kat register'ı
  ------------------------------------------------------------------------------
  process (clk, rst)
    variable res_v        : floor_cnt_array;
    variable idx_v        : integer range 0 to MAX_FLOORS-1;
    variable released_v   : boolean;
    variable parked_after : integer;
    variable res_sum      : integer;
    variable tot_after    : integer;
  begin
    if rst = '1' then
      reserved   <= (others => (others => '0'));
      assigned_r <= (others => '0');

    elsif rising_edge(clk) then
      res_v := reserved;

      -- Araç bir katın rampasından geçti: öncelikle o katın, yoksa başka bir
      -- transit rezervasyonu serbest bırak (farklı kata sapma koruması)
      for i in 0 to NUM_FLOORS-1 loop
        if floor_inc(i) = '1' then
          if res_v(i) > 0 then
            res_v(i) := res_v(i) - 1;
          else
            released_v := false;
            for k in 0 to NUM_FLOORS-1 loop
              if (not released_v) and (res_v(k) > 0) then
                res_v(k)   := res_v(k) - 1;
                released_v := true;
              end if;
            end loop;
          end if;
        end if;
      end loop;

      -- Yeni giren araç: katı kilitle ve rezerve et
      if entry_done = '1' then
        assigned_r <= best_floor_s;
        if alloc_found = '1' then
          idx_v := to_integer(unsigned(best_floor_s));
          if idx_v < NUM_FLOORS then
            res_v(idx_v) := res_v(idx_v) + 1;
          end if;
        end if;
      end if;

      -- Hiçbir kata girmeden çıkış kapısından ayrılan transit araç koruması:
      -- sum(kat_sayıları) + sum(rezerve) <= toplam_araç değişmezini koru
      parked_after := 0;
      res_sum      := 0;
      for i in 0 to NUM_FLOORS-1 loop
        parked_after := parked_after + to_integer(fc_s(i));
        if (floor_inc(i) = '1') and (fc_s(i) < CAPACITY_PER_FLOOR) then
          parked_after := parked_after + 1;
        end if;
        if (floor_dec(i) = '1') and (fc_s(i) > 0) then
          parked_after := parked_after - 1;
        end if;
        res_sum := res_sum + to_integer(res_v(i));
      end loop;

      tot_after := to_integer(total_s);
      if (entry_done = '1') and (exit_done = '0') and (tot_after < NUM_FLOORS * CAPACITY_PER_FLOOR) then
        tot_after := tot_after + 1;
      elsif (exit_done = '1') and (entry_done = '0') and (tot_after > 0) then
        tot_after := tot_after - 1;
      end if;

      if (parked_after + res_sum > tot_after) and (res_sum > 0) then
        released_v := false;
        for k in 0 to NUM_FLOORS-1 loop
          if (not released_v) and (res_v(k) > 0) then
            res_v(k)   := res_v(k) - 1;
            released_v := true;
          end if;
        end loop;
      end if;

      reserved <= res_v;
    end if;
  end process;

  ------------------------------------------------------------------------------
  -- Alarm: giriş / çıkış / herhangi bir kat FSM hatasının OR'u
  ------------------------------------------------------------------------------
  process (entry_err, exit_err, floor_err)
    variable a : std_logic;
  begin
    a := entry_err or exit_err;
    for i in 0 to NUM_FLOORS-1 loop
      a := a or floor_err(i);
    end loop;
    alarm <= a;
  end process;

  ------------------------------------------------------------------------------
  -- Çıkış bağlantıları
  ------------------------------------------------------------------------------
  entry_barrier   <= entry_barrier_s;
  entry_reject    <= entry_rej_s;
  -- Giriş bariyeri normal geçiş için açıldığında sürücüye atanacak katı anında
  -- göster; araç bariyeri geçtikten sonra da kilitlenen değeri koru.
  assigned_floor  <= best_floor_s when ((entry_barrier_s = '1') or (entry_done = '1')) and
                                       (emergency = '0') and
                                       (entry_err = '0') and
                                       (alloc_found = '1')
                     else assigned_r;
  total_count     <= total_s;
  floor_counts    <= fc_s;
  occupancy_pct   <= pct_s;
  occupancy_level <= lvl_s;
  full            <= full_s;

end architecture rtl;
