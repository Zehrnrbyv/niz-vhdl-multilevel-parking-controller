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

  -- Sayaç genişliği: 8 bit -> 0..255 (30 araç için fazlasıyla yeterli)
  constant CNT_W      : integer := 8;

  -- Kat indeksi genişliği: 0..MAX_FLOORS-1 (8 kat -> 3 bit)
  constant FLOOR_IDX_W : integer := 3;

  -- Kat bazlı araç sayıları dizisi
  type floor_cnt_array is array (0 to MAX_FLOORS-1) of unsigned(CNT_W-1 downto 0);

  -- Doluluk seviyeleri (2 bit)
  constant OCC_0_49  : std_logic_vector(1 downto 0) := "00";  -- %0-49
  constant OCC_50_79 : std_logic_vector(1 downto 0) := "01";  -- %50-79
  constant OCC_80_99 : std_logic_vector(1 downto 0) := "10";  -- %80-99
  constant OCC_FULL  : std_logic_vector(1 downto 0) := "11";  -- %100

  -- n değerini temsil etmek için gereken bit sayısı (ceil(log2(n)))
  function clog2(n : positive) return natural;

  -- Kat indeksi genişliği: en az 1 bit garanti eder
  function idx_width(n : positive) return natural;

end package parking_pkg;

package body parking_pkg is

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
