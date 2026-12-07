--------------------------------------------------------------------------------
-- sensor_debounce.vhd
-- Sensör girişi için senkronizasyon + sıçrama (debounce) filtresi
--
-- raw    : fiziksel sensör girişi (asenkron, aktif-HIGH: '1' = araç var)
-- clean  : filtrelenmiş, senkron sinyal
--
-- Çalışma: raw değeri DEBOUNCE_CYCLES çevrim boyunca kararlı kalırsa
--          çıkış o değere güncellenir; bu süreden kısa sıçramalar yok sayılır.
--
-- Varsayım: clk = 100 MHz.
--   DEBOUNCE_CYCLES = 1000  -> 10 us
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity sensor_debounce is
  generic (
    DEBOUNCE_CYCLES : integer := 1000;  -- kararlılık süresi (çevrim), >= 1
    SYNC_STAGES     : integer := 2      -- senkronizasyon FF sayısı, >= 2
  );
  port (
    clk   : in  std_logic;
    rst   : in  std_logic;              -- asenkron, aktif-HIGH
    raw   : in  std_logic;              -- ham sensör girişi (aktif-HIGH)
    clean : out std_logic               -- filtrelenmiş sensör
  );
end entity sensor_debounce;

architecture rtl of sensor_debounce is

  signal sync : std_logic_vector(SYNC_STAGES-1 downto 0) := (others => '0');
  signal q    : std_logic := '0';
  signal cnt  : integer range 0 to DEBOUNCE_CYCLES-1 := 0;

begin

  ------------------------------------------------------------------------------
  -- Senkronizasyon + debounce
  ------------------------------------------------------------------------------
  process (clk, rst)
    variable raw_s : std_logic;
  begin
    if rst = '1' then
      sync <= (others => '0');
      q    <= '0';
      cnt  <= 0;

    elsif rising_edge(clk) then
      -- 2 (veya daha fazla) FF ile asenkron girişi senkronize et
      sync  <= sync(SYNC_STAGES-2 downto 0) & raw;
      raw_s := sync(SYNC_STAGES-1);

      if raw_s = q then
        -- giriş ile çıkış aynı: sayaç sıfırlanır
        cnt <= 0;
      elsif cnt = DEBOUNCE_CYCLES-1 then
        -- giriş DEBOUNCE_CYCLES boyunca kararlı: çıkışı güncelle
        q   <= raw_s;
        cnt <= 0;
      else
        cnt <= cnt + 1;
      end if;
    end if;
  end process;

  clean <= q;

end architecture rtl;
