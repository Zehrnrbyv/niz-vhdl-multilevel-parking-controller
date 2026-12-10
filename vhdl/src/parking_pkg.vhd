--------------------------------------------------------------------------------
-- parking_pkg.vhd
-- Çok Katlı Otopark Kontrol Sistemi - Ortak paket
--
-- Tüm modüllerin paylaştığı sabitler, tipler ve yardımcı fonksiyonlar.
-- NOT: Kat sayısı / kat kapasitesi üst modülde generic olarak verilir.
--      Buradaki MAX_FLOORS yalnızca dizi tipinin üst sınırıdır.
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package parking_pkg is

  -- Dizi tipinin üst sınırı (generic NUM_FLOORS bu değerden küçük/eşit olmalı)
  constant MAX_FLOORS : integer := 8;

  -- Sayaç genişliği: 8 bit -> 0..255. Acil durumda toplam kapasite aşılabildiği
  -- için sayaçlar kapasitede değil, bu sınırda (CNT_MAX) doygunluğa girer.
  constant CNT_W      : integer := 8;
  constant CNT_MAX    : integer := 2**CNT_W - 1;

  -- Kat indeksi genişliği: 0..MAX_FLOORS-1 (8 kat -> 3 bit)
  constant FLOOR_IDX_W : integer := 3;

  -- Kat bazlı araç sayıları dizisi (indeks 0 = Kat 1)
  type floor_cnt_array is array (0 to MAX_FLOORS-1) of unsigned(CNT_W-1 downto 0);

  -- Doluluk seviyeleri (2 bit)
  constant OCC_0_49  : std_logic_vector(1 downto 0) := "00";  -- %0-49
  constant OCC_50_79 : std_logic_vector(1 downto 0) := "01";  -- %50-79
  constant OCC_80_99 : std_logic_vector(1 downto 0) := "10";  -- %80-99
  constant OCC_FULL  : std_logic_vector(1 downto 0) := "11";  -- %100

  -- Yüzde tablosu: araç sayısı (0..CNT_MAX) -> doluluk yüzdesi (0..100).
  -- Tablo, generic'lerden ELABORATION anında (derleme/sentez sırasında) bir
  -- kez hesaplanır; donanımda bölücü yoktur, yalnızca bir ROM (sabit tablo)
  -- vardır.
  type pct_table_t is array (0 to CNT_MAX) of integer range 0 to 100;
  function make_pct_table(total_capacity : positive) return pct_table_t;

  -- 2-bit seviye kodu -> 4 LED (seviye çubuğu). Bit 3 = 1. LED.
  --   "00" -> "1000", "01" -> "1100", "10" -> "1110", "11" -> "1111"
  function level_to_leds(lvl : std_logic_vector(1 downto 0)) return std_logic_vector;

  -- n değerini temsil etmek için gereken bit sayısı (ceil(log2(n)))
  function clog2(n : positive) return natural;

  -- Kat indeksi genişliği: en az 1 bit garanti eder
  function idx_width(n : positive) return natural;

end package parking_pkg;

package body parking_pkg is

  function make_pct_table(total_capacity : positive) return pct_table_t is
    variable t : pct_table_t;
  begin
    for n in 0 to CNT_MAX loop
      if n >= total_capacity then
        t(n) := 100;                              -- kapasite ve üstü: %100
      else
        t(n) := (n * 100) / total_capacity;       -- yalnızca elaboration'da
      end if;
    end loop;
    return t;
  end function make_pct_table;

  function level_to_leds(lvl : std_logic_vector(1 downto 0)) return std_logic_vector is
    variable leds : std_logic_vector(3 downto 0);
  begin
    case lvl is
      when "00"   => leds := "1000";
      when "01"   => leds := "1100";
      when "10"   => leds := "1110";
      when others => leds := "1111";
    end case;
    return leds;
  end function level_to_leds;

  function clog2(n : positive) return natural is
    variable r : natural := 0;
    variable v : natural := 1;
  begin
    while v < n loop
      v := v * 2;
      r := r + 1;
    end loop;
    return r;
  end function clog2;

  function idx_width(n : positive) return natural is
  begin
    if n <= 1 then
      return 1;
    else
      return clog2(n);
    end if;
  end function idx_width;

end package body parking_pkg;
