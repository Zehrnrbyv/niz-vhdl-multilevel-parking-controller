--------------------------------------------------------------------------------
-- occupancy.vhd
-- Sayma, doluluk oranı ve seviye hesabı
--
-- TOPLAM sayaç 4 kaynaktan beslenir (Karar 6):
--   entry_in  : giriş kapısından normal giriş          (+1)
--   exit_in   : acilde çıkış kapısından içeri (ters)   (+1)
--   entry_out : acilde giriş kapısından dışarı (ters)  (-1)
--   exit_out  : çıkış kapısından normal çıkış          (-1)
--
-- KAT sayaçları SERİ rampa düzenine göre güncellenir (Karar 5):
--   Rampa k (indeks i = k-1) yukarı : Kat k-1 -1 , Kat k +1 (Rampa1: yalnızca Kat1 +1)
--   Rampa k aşağı                   : Kat k -1 , Kat k-1 +1 (Rampa1: yalnızca Kat1 -1)
--   Kat j (indeks j) için net değişim:
--     d(j) = up(j) - down(j) - up(j+1) + down(j+1)
--
-- TOPLAMA YÖNTEMİ: Aynı clock'ta bir sayaca gelen TÜM değişiklikler önce
-- tamsayı olarak toplanır (+1-1 = 0), sınır kontrolü toplam üzerinden yapılır
-- ve sonuç TEK SEFERDE yazılır. Böylece hiçbir değişiklik kaybolmaz.
--
-- Sınırlar (Karar 2):
--   * Sayaçlar 0'ın altına inmez: sonuç < 0 ise 0'da kalır ve count_err.
--   * Toplam kapasite acilde aşılabilir; sayaçlar yalnızca CNT_MAX (255)
--     sınırında doygunluğa girer ve count_err üretilir.
--
-- Doluluk (Karar 4): çalışma anında BÖLÜCÜ YOKTUR.
--   * Seviye: toplam*100 ile eşik*TOTAL_CAPACITY karşılaştırılır.
--   * Yüzde : elaboration anında hesaplanan sabit tablodan (ROM) okunur;
--             kapasite aşılsa da %100 gösterilir.
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

use work.parking_pkg.all;

entity occupancy is
  generic (
    NUM_FLOORS         : integer := 3;
    CAPACITY_PER_FLOOR : integer := 10
  );
  port (
    clk             : in  std_logic;
    rst             : in  std_logic;            -- asenkron, aktif-HIGH
    entry_in        : in  std_logic;            -- +1
    exit_in         : in  std_logic;            -- +1 (acilde ters yön)
    entry_out       : in  std_logic;            -- -1 (acilde ters yön)
    exit_out        : in  std_logic;            -- -1
    ramp_up         : in  std_logic_vector(NUM_FLOORS-1 downto 0);
    ramp_down       : in  std_logic_vector(NUM_FLOORS-1 downto 0);
    total_count     : out unsigned(CNT_W-1 downto 0);
    floor_counts    : out floor_cnt_array;      -- yalnızca 0..NUM_FLOORS-1 geçerli
    occupancy_pct   : out std_logic_vector(6 downto 0);   -- 0..100
    occupancy_level : out std_logic_vector(1 downto 0);
    level_leds      : out std_logic_vector(3 downto 0);   -- seviye çubuğu
    full            : out std_logic;            -- toplam >= kapasite
    count_err       : out std_logic             -- 1 çevrim: alt/üst sınır ihlali
  );
end entity occupancy;

architecture rtl of occupancy is

  constant TOTAL_CAPACITY : integer := NUM_FLOORS * CAPACITY_PER_FLOOR;

  -- Elaboration anında bir kez hesaplanan yüzde tablosu (bölme yalnızca burada)
  constant PCT_TABLE : pct_table_t := make_pct_table(TOTAL_CAPACITY);

  signal total_r : unsigned(CNT_W-1 downto 0) := (others => '0');
  signal fc      : floor_cnt_array := (others => (others => '0'));
  signal err_r   : std_logic := '0';
  signal lvl_s   : std_logic_vector(1 downto 0);

  function b2i(b : std_logic) return integer is
  begin
    if b = '1' then return 1; else return 0; end if;
  end function;

begin

  ------------------------------------------------------------------------------
  -- Toplam ve kat bazlı sayaçlar (topla -> sınırla -> tek seferde yaz)
  ------------------------------------------------------------------------------
  process (clk, rst)
    variable d     : integer;
    variable n     : integer;
    variable err_v : std_logic;
  begin
    if rst = '1' then
      total_r <= (others => '0');
      fc      <= (others => (others => '0'));
      err_r   <= '0';

    elsif rising_edge(clk) then
      err_v := '0';

      -- Kat sayaçları
      for j in 0 to NUM_FLOORS-1 loop
        d := b2i(ramp_up(j)) - b2i(ramp_down(j));          -- alttaki rampa
        if j + 1 < NUM_FLOORS then
          d := d - b2i(ramp_up(j+1)) + b2i(ramp_down(j+1));  -- üstteki rampa
        end if;
        n := to_integer(fc(j)) + d;
        if n < 0 then
          n := 0;  err_v := '1';                            -- underflow
        elsif n > CNT_MAX then
          n := CNT_MAX;  err_v := '1';                      -- sayaç sınırı
        end if;
        fc(j) <= to_unsigned(n, CNT_W);
      end loop;

      -- Toplam sayaç (4 kaynak)
      d := b2i(entry_in) + b2i(exit_in) - b2i(entry_out) - b2i(exit_out);
      n := to_integer(total_r) + d;
      if n < 0 then
        n := 0;  err_v := '1';
      elsif n > CNT_MAX then
        n := CNT_MAX;  err_v := '1';
      end if;
      total_r <= to_unsigned(n, CNT_W);

      err_r <= err_v;
    end if;
  end process;

  ------------------------------------------------------------------------------
  -- Doluluk seviyesi: bölme yok, karşılaştırma var
  --   toplam*100 >= 100*KAP -> 11 ; >= 80*KAP -> 10 ; >= 50*KAP -> 01 ; aksi 00
  ------------------------------------------------------------------------------
  process (total_r)
    variable t100 : integer;
  begin
    t100 := to_integer(total_r) * 100;
    if t100 >= 100 * TOTAL_CAPACITY then
      lvl_s <= OCC_FULL;
    elsif t100 >= 80 * TOTAL_CAPACITY then
      lvl_s <= OCC_80_99;
    elsif t100 >= 50 * TOTAL_CAPACITY then
      lvl_s <= OCC_50_79;
    else
      lvl_s <= OCC_0_49;
    end if;
  end process;

  ------------------------------------------------------------------------------
  -- Çıkışlar
  ------------------------------------------------------------------------------
  occupancy_pct   <= std_logic_vector(to_unsigned(PCT_TABLE(to_integer(total_r)), 7));
  occupancy_level <= lvl_s;
  level_leds      <= level_to_leds(lvl_s);
  total_count     <= total_r;
  floor_counts    <= fc;
  full            <= '1' when to_integer(total_r) >= TOTAL_CAPACITY else '0';
  count_err       <= err_r;

end architecture rtl;
