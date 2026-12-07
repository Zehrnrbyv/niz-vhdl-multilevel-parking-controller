--------------------------------------------------------------------------------
-- tb_parking_top.vhd
-- Çok Katlı Otopark Kontrol Sistemi (parking_top) uçtan uca sistem testbench'i.
--
-- Doğrulanan gereksinimler (3 kat x 10 araç = 30 kapasite):
--   1) Ham sensör sıçrama (glitch/bounce) filtreleme
--   2) Sensör sırasından yön algılama ve yalnızca tamamlanmış geçişleri sayma
--   3) En boş kat ataması, eşitlikte küçük numaralı kat ve arka arkaya girişte
--      rezervasyon mekanizması
--   4) Bariyer altında araç varken bariyerin açık kalması ve geri çekilmede
--      sayım yapılmaması
--   5) Sürücünün atanan kattan farklı bir kata girmesi durumunda rezervasyon
--      sapma koruması
--   6) %0-49, %50-79, %80-99, %100 doluluk seviyeleri, tam kapasite giriş reddi
--      ve bekleyen araca yer açıldığında otomatik bariyer açılması
--   7) Acil durumda her iki bariyerin açık tutulması
--   8) Hatalı sensör / ters yön davranışında alarm üretimi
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
  constant DB_CYC     : integer := 4;       -- hızlı simülasyon için 4 çevrim
  constant ERR_TO     : integer := 250;
  constant GAP_TO     : integer := 50;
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

  signal entry_barrier   : std_logic;
  signal exit_barrier    : std_logic;
  signal entry_reject    : std_logic;
  signal assigned_floor  : std_logic_vector(FLOOR_IDX_W-1 downto 0);
  signal total_count     : unsigned(CNT_W-1 downto 0);
  signal floor_counts    : floor_cnt_array;
  signal occupancy_pct   : std_logic_vector(6 downto 0);
  signal occupancy_level : std_logic_vector(1 downto 0);
  signal full            : std_logic;
  signal alarm           : std_logic;

  signal sim_done        : std_logic := '0';

  -- Giriş kapısından normal tam geçiş (A -> A+B -> B -> boş)
  procedure pass_entry_gate (
    signal sa : out std_logic;
    signal sb : out std_logic
  ) is
  begin
    sa <= '1'; wait for PULSE_HOLD;
    sb <= '1'; wait for PULSE_HOLD;
    sa <= '0'; wait for PULSE_HOLD;
    sb <= '0'; wait for PULSE_HOLD;
  end procedure;

  -- Çıkış kapısından normal tam geçiş (A -> A+B -> B -> boş)
  procedure pass_exit_gate (
    signal sa : out std_logic;
    signal sb : out std_logic
  ) is
  begin
    sa <= '1'; wait for PULSE_HOLD;
    sb <= '1'; wait for PULSE_HOLD;
    sa <= '0'; wait for PULSE_HOLD;
    sb <= '0'; wait for PULSE_HOLD;
  end procedure;

  -- Kat rampasından kata giriş (A -> A+B -> B -> boş)
  procedure enter_floor_ramp (
    signal ra  : out std_logic_vector(NF-1 downto 0);
    signal rb  : out std_logic_vector(NF-1 downto 0);
    constant f : in  integer
  ) is
  begin
    ra(f) <= '1'; wait for PULSE_HOLD;
    rb(f) <= '1'; wait for PULSE_HOLD;
    ra(f) <= '0'; wait for PULSE_HOLD;
    rb(f) <= '0'; wait for PULSE_HOLD;
  end procedure;

  -- Kat rampasından kattan çıkış (B -> B+A -> A -> boş)
  procedure leave_floor_ramp (
    signal ra  : out std_logic_vector(NF-1 downto 0);
    signal rb  : out std_logic_vector(NF-1 downto 0);
    constant f : in  integer
  ) is
  begin
    rb(f) <= '1'; wait for PULSE_HOLD;
    ra(f) <= '1'; wait for PULSE_HOLD;
    rb(f) <= '0'; wait for PULSE_HOLD;
    ra(f) <= '0'; wait for PULSE_HOLD;
  end procedure;

begin

  clk <= not clk after T/2 when sim_done = '0' else '0';

  uut : entity work.parking_top
    generic map (
      NUM_FLOORS         => NF,
      CAPACITY_PER_FLOOR => CAP,
      DEBOUNCE_CYCLES    => DB_CYC,
      ERROR_TIMEOUT      => ERR_TO,
      GAP_TIMEOUT        => GAP_TO
    )
    port map (
      clk             => clk,
      rst             => rst,
      entry_a_raw     => entry_a_raw,
      entry_b_raw     => entry_b_raw,
      exit_a_raw      => exit_a_raw,
      exit_b_raw      => exit_b_raw,
      ramp_a_raw      => ramp_a_raw,
      ramp_b_raw      => ramp_b_raw,
      emergency       => emergency,
      entry_barrier   => entry_barrier,
      exit_barrier    => exit_barrier,
      entry_reject    => entry_reject,
      assigned_floor  => assigned_floor,
      total_count     => total_count,
      floor_counts    => floor_counts,
      occupancy_pct   => occupancy_pct,
      occupancy_level => occupancy_level,
      full            => full,
      alarm           => alarm
    );

  stim : process
    variable target_f : integer;
  begin
    -- Başlangıç reset
    rst <= '1';
    wait for 4*T;
    rst <= '0';
    wait for 4*T;

    ----------------------------------------------------------------------------
    -- SENARYO 1: Sensör sıçraması (glitch < DB_CYC) -> yok sayılmalı
    ----------------------------------------------------------------------------
    entry_a_raw <= '1'; wait for 2*T;
    entry_a_raw <= '0'; wait for 6*T;
    assert entry_barrier = '0' report "S1: sicrama bariyeri acti" severity error;
    assert to_integer(total_count) = 0 report "S1: sicrama arac saydi" severity error;

    ----------------------------------------------------------------------------
    -- SENARYO 2: Arka arkaya 3 araç girişi -> rezervasyon ile Kat 0, 1, 2 ataması
    ----------------------------------------------------------------------------
    -- Araç 1 giriş kapısına gelir: tüm katlar boş (eşitlik) -> Kat 0
    entry_a_raw <= '1'; wait for PULSE_HOLD;
    assert entry_barrier = '1' report "S2: Arac 1 icin bariyer acilmadi" severity error;
    assert to_integer(unsigned(assigned_floor)) = 0
      report "S2: Arac 1 icin Kat 0 atanmaliydi" severity error;
    entry_b_raw <= '1'; wait for PULSE_HOLD;
    entry_a_raw <= '0'; wait for PULSE_HOLD;
    entry_b_raw <= '0'; wait for PULSE_HOLD;
    assert to_integer(total_count) = 1 report "S2: Arac 1 sayilmadi" severity error;

    -- Araç 1 henüz kata ulaşmadan Araç 2 girer -> Kat 0 rezerve olduğundan Kat 1
    pass_entry_gate(entry_a_raw, entry_b_raw);
    assert to_integer(unsigned(assigned_floor)) = 1
      report "S2: Arac 2 icin Kat 1 atanmaliydi (rezervasyon)" severity error;

    -- Araç 3 girer -> Kat 0 ve 1 rezerve olduğundan Kat 2
    pass_entry_gate(entry_a_raw, entry_b_raw);
    assert to_integer(unsigned(assigned_floor)) = 2
      report "S2: Arac 3 icin Kat 2 atanmaliydi (rezervasyon)" severity error;
    assert to_integer(total_count) = 3 report "S2: Toplam 3 olmaliydi" severity error;

    -- 3 araç sırasıyla Kat 0, Kat 1, Kat 2 rampalarından geçer -> [1, 1, 1]
    enter_floor_ramp(ramp_a_raw, ramp_b_raw, 0);
    enter_floor_ramp(ramp_a_raw, ramp_b_raw, 1);
    enter_floor_ramp(ramp_a_raw, ramp_b_raw, 2);
    assert to_integer(floor_counts(0)) = 1 and
           to_integer(floor_counts(1)) = 1 and
           to_integer(floor_counts(2)) = 1
      report "S2: Kat sayilari [1,1,1] olmaliydi" severity error;

    ----------------------------------------------------------------------------
    -- SENARYO 3: Bariyer altı güvenlik ve yarım kalan giriş (geri çekilme)
    ----------------------------------------------------------------------------
    entry_a_raw <= '1'; wait for PULSE_HOLD;
    entry_b_raw <= '1'; wait for PULSE_HOLD;
    assert entry_barrier = '1' report "S3: Arac altindayken bariyer kapali" severity error;
    -- Araç ileri gitmek yerine geri çekilir: B=0 (A hala 1) -> A=0
    entry_b_raw <= '0'; wait for PULSE_HOLD;
    assert entry_barrier = '1' report "S3: Arac A uzerindeyken bariyer kapandi!" severity error;
    entry_a_raw <= '0'; wait for PULSE_HOLD;
    assert entry_barrier = '0' report "S3: Arac ciktiktan sonra bariyer kapanmadi" severity error;
    assert to_integer(total_count) = 3 report "S3: Geri cekilen arac sayildi!" severity error;

    ----------------------------------------------------------------------------
    -- SENARYO 4: Farklı kata sapma durumunda rezervasyon temizliği
    ----------------------------------------------------------------------------
    -- Katlar [1,1,1] eşit -> Araç 4'e Kat 0 atanır ama sürücü Kat 2'ye girer!
    pass_entry_gate(entry_a_raw, entry_b_raw);
    assert to_integer(unsigned(assigned_floor)) = 0
      report "S4: Esitlikte kucuk kat (0) atanmaliydi" severity error;
    enter_floor_ramp(ramp_a_raw, ramp_b_raw, 2);  -- Kat 2 oldu: [1, 1, 2]
    assert to_integer(floor_counts(2)) = 2 report "S4: Kat 2 sayisi 2 olmaliydi" severity error;

    -- Şimdi [1, 1, 2] -> Kat 0 rezervasyonu takılı kalmadığı için Araç 5'e yine Kat 0 atanmalı!
    pass_entry_gate(entry_a_raw, entry_b_raw);
    assert to_integer(unsigned(assigned_floor)) = 0
      report "S4: Sapma sonrasi Kat 0 rezervasyonu takili kaldi!" severity error;
    enter_floor_ramp(ramp_a_raw, ramp_b_raw, 0);  -- [2, 1, 2], toplam = 5

    ----------------------------------------------------------------------------
    -- SENARYO 5: Doluluk seviyeleri (%0-49, %50-79, %80-99, %100) ve dolu reddi
    ----------------------------------------------------------------------------
    -- Şu an toplam = 5 ([2,1,2]). 30 araca kadar her aracı atanan kata park ederek dolduralım.
    for c in 6 to 30 loop
      pass_entry_gate(entry_a_raw, entry_b_raw);
      target_f := to_integer(unsigned(assigned_floor));
      enter_floor_ramp(ramp_a_raw, ramp_b_raw, target_f);

      if c = 14 then
        -- 14/30 = %46 -> OCC_0_49 ("00")
        assert to_integer(unsigned(occupancy_pct)) = 46 report "S5: 14 arac %46 olmali" severity error;
        assert occupancy_level = OCC_0_49 report "S5: 14 arac seviye 00 olmali" severity error;
      elsif c = 15 then
        -- 15/30 = %50 -> OCC_50_79 ("01")
        assert to_integer(unsigned(occupancy_pct)) = 50 report "S5: 15 arac %50 olmali" severity error;
        assert occupancy_level = OCC_50_79 report "S5: 15 arac seviye 01 olmali" severity error;
      elsif c = 23 then
        -- 23/30 = %76 -> OCC_50_79 ("01")
        assert occupancy_level = OCC_50_79 report "S5: 23 arac seviye 01 olmali" severity error;
      elsif c = 24 then
        -- 24/30 = %80 -> OCC_80_99 ("10")
        assert to_integer(unsigned(occupancy_pct)) = 80 report "S5: 24 arac %80 olmali" severity error;
        assert occupancy_level = OCC_80_99 report "S5: 24 arac seviye 10 olmali" severity error;
      elsif c = 29 then
        -- 29/30 = %96 -> OCC_80_99 ("10")
        assert occupancy_level = OCC_80_99 report "S5: 29 arac seviye 10 olmali" severity error;
        assert full = '0' report "S5: 29 aracta full=0 olmali" severity error;
      elsif c = 30 then
        -- 30/30 = %100 -> OCC_FULL ("11")
        assert to_integer(unsigned(occupancy_pct)) = 100 report "S5: 30 arac %100 olmali" severity error;
        assert occupancy_level = OCC_FULL report "S5: 30 arac seviye 11 olmali" severity error;
        assert full = '1' report "S5: 30 aracta full=1 olmali" severity error;
      end if;
    end loop;

    assert to_integer(floor_counts(0)) = 10 and
           to_integer(floor_counts(1)) = 10 and
           to_integer(floor_counts(2)) = 10
      report "S5: Tum katlar [10,10,10] olmaliydi" severity error;

    -- 31. araç gelir -> otopark DOLU, giriş reddedilmeli ve bariyer açılmamalı
    entry_a_raw <= '1'; wait for PULSE_HOLD;
    assert entry_reject = '1' report "S5: Dolu otoparkta entry_reject=1 uretilmedi" severity error;
    assert entry_barrier = '0' report "S5: Dolu otoparkta giris bariyeri acildi!" severity error;

    -- 31. araç kapıda beklerken Kat 1'den 1 araç çıkış yapar
    leave_floor_ramp(ramp_a_raw, ramp_b_raw, 1);
    pass_exit_gate(exit_a_raw, exit_b_raw);
    assert to_integer(total_count) = 29 report "S5: Cikis sonrasi toplam 29 olmali" severity error;
    assert full = '0' report "S5: Cikis sonrasi full=0 olmali" severity error;

    -- Yer açıldığı anda bekleyen 31. araca red kalkmalı, bariyer açılmalı ve Kat 1 atanmalı!
    wait for 3*T;
    assert entry_reject = '0' report "S5: Yer acilinca entry_reject kalkmadi" severity error;
    assert entry_barrier = '1' report "S5: Bekleyen araca bariyer acilmadi" severity error;
    assert to_integer(unsigned(assigned_floor)) = 1
      report "S5: Tek bos yeri olan Kat 1 atanmaliydi" severity error;

    -- Bekleyen 31. araç içeri girer ve Kat 1'e park eder
    entry_b_raw <= '1'; wait for PULSE_HOLD;
    entry_a_raw <= '0'; wait for PULSE_HOLD;
    entry_b_raw <= '0'; wait for PULSE_HOLD;
    enter_floor_ramp(ramp_a_raw, ramp_b_raw, 1);
    assert to_integer(total_count) = 30 report "S5: Bekleyen arac girisi sonrasi toplam 30 olmali" severity error;

    ----------------------------------------------------------------------------
    -- SENARYO 6: Acil durum -> her iki bariyer koşulsuz açık tutulmalı
    ----------------------------------------------------------------------------
    emergency <= '1'; wait for 4*T;
    assert entry_barrier = '1' and exit_barrier = '1'
      report "S6: Acil durumda bariyerler acik degil!" severity error;
    emergency <= '0'; wait for 4*T;
    assert entry_barrier = '0' and exit_barrier = '0'
      report "S6: Acil durum bitince bos kapilarda bariyer kapanmadi" severity error;
    assert alarm = '0' report "S6: Normal senaryolarda alarm=0 olmaliydi" severity error;

    ----------------------------------------------------------------------------
    -- SENARYO 7: Hatalı sensör davranışı (çıkış kapısında ters yön: B önce) -> ALARM
    ----------------------------------------------------------------------------
    exit_b_raw <= '1'; wait for PULSE_HOLD;
    assert alarm = '1' report "S7: Hatali sensor / ters yon alarm uretmedi!" severity error;
    assert exit_barrier = '1' report "S7: Hata aninda arac varken bariyer acik kalmali" severity error;
    exit_b_raw <= '0'; wait for PULSE_HOLD;
    assert alarm = '1' report "S7: Alarm kalici (latched) olmali" severity error;

    report "TB_PARKING_TOP TAMAMLANDI (hatalar yukarida varsa FAIL'dir)" severity note;
    sim_done <= '1';
    wait;
  end process;

end architecture sim;
