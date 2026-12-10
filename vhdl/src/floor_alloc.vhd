--------------------------------------------------------------------------------
-- floor_alloc.vhd
-- En boş katı seçen kombinasyonel devre
--
-- Kural: araç sayısı EN AZ olan, doluluk kapasitesine henüz ulaşmamış kat
--        seçilir. Eşitlikte NUMARASI KÜÇÜK olan kat tercih edilir.
--        (Döngü küçükten büyüye gider ve sadece "kesin küçük" durumda günceller.)
--
-- Çıkış found='0' ise uygun (boş yeri olan) kat yoktur.
--
-- Bu modül yalnızca ÖNERİ üretir: araç önerilen kata gitmek zorunda değildir;
-- rezervasyon tutulmaz (Karar 7b). Acil durumda bir kat sayısı kapasiteyi
-- aşabilir; böyle bir kat "<" karşılaştırmasıyla doğal olarak aday dışıdır.
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

use work.parking_pkg.all;

entity floor_alloc is
  generic (
    NUM_FLOORS         : integer := 3;
    CAPACITY_PER_FLOOR : integer := 10
  );
  port (
    floor_counts : in  floor_cnt_array;                       -- kat bazlı araç sayıları
    best_floor   : out std_logic_vector(FLOOR_IDX_W-1 downto 0);
    found        : out std_logic                              -- uygun kat bulundu
  );
end entity floor_alloc;

architecture comb of floor_alloc is
begin

  process (floor_counts)
    variable best     : integer range 0 to MAX_FLOORS-1 := 0;
    variable best_cnt : integer := 0;
    variable found_v  : boolean := false;
  begin
    best     := 0;
    best_cnt := 0;
    found_v  := false;

    for i in 0 to NUM_FLOORS-1 loop
      -- yalnızca boş yeri olan katlar aday
      if floor_counts(i) < CAPACITY_PER_FLOOR then
        if not found_v then
          best      := i;
          best_cnt  := to_integer(floor_counts(i));
          found_v   := true;
        elsif to_integer(floor_counts(i)) < best_cnt then
          -- daha boş kat bulundu; eşitlikte mevcut (küçük numaralı) kat kalır
          best      := i;
          best_cnt  := to_integer(floor_counts(i));
        end if;
      end if;
    end loop;

    if found_v then
      best_floor <= std_logic_vector(to_unsigned(best, FLOOR_IDX_W));
      found      <= '1';
    else
      best_floor <= (others => '0');
      found      <= '0';
    end if;
  end process;

end architecture comb;
