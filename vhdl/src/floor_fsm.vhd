--------------------------------------------------------------------------------
-- floor_fsm.vhd
-- KAT GEÇİŞ FSM'i (her kat için bir adet, bariyersiz sensör çifti)
--
-- Sensör yerleşimi (kat rampası):
--   A : rampa tarafındaki sensör
--   B : kat tarafındaki sensör
--
-- Yön algılama:
--   A -> B : kata GİRİŞ  -> inc_pulse (1 çevrim)
--   B -> A : kattan ÇIKIŞ -> dec_pulse (1 çevrim)
-- Burada her iki yön de geçerlidir; yalnızca aynı anda A=B=1 hatalıdır.
--
-- F_IN_GAP / F_OUT_GAP: sensörler arasında ölü bölge varsa yön bilgisi
--   GAP_TIMEOUT boyunca korunur. Süre dolarsa araç vazgeçmiş sayılır.
--
-- Sayım yalnızca TAMAMLANMIŞ geçişte yapılır:
--   giriş : B=1 -> B=0 ve A=0  -> inc_pulse
--   çıkış : A=1 -> A=0 ve B=0  -> dec_pulse
--
-- Acil durumda FSM ve sayaçlar DONAR (sayım yapılmaz).
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity floor_fsm is
  generic (
    ERROR_TIMEOUT : integer := 500_000_000;   -- 100 MHz'de 5 s
    GAP_TIMEOUT   : integer := 200_000_000    -- 100 MHz'de 2 s
  );
  port (
    clk        : in  std_logic;
    rst        : in  std_logic;            -- asenkron, aktif-HIGH
    emergency  : in  std_logic;            -- acil durum: sayımı dondurur
    sen_a      : in  std_logic;            -- rampa sensörü (filtrelenmiş)
    sen_b      : in  std_logic;            -- kat sensörü (filtrelenmiş)
    inc_pulse  : out std_logic;            -- 1 çevrimlik "kata giriş"
    dec_pulse  : out std_logic;            -- 1 çevrimlik "kattan çıkış"
    error      : out std_logic             -- alarm
  );
end entity floor_fsm;

architecture rtl of floor_fsm is

  -- Durum isimleri rapor diyagramlarıyla BİREBİR aynıdır.
  type state_t is (F_IDLE,
                   F_IN_A,  F_IN_GAP,  F_IN_B,  F_IN_BACKOUT,
                   F_OUT_A, F_OUT_GAP, F_OUT_B, F_OUT_BACKOUT,
                   F_ERROR);

  signal state      : state_t := F_IDLE;
  signal next_state : state_t := F_IDLE;

  signal cnt     : integer range 0 to ERROR_TIMEOUT-1 := 0;
  signal gap_cnt : integer range 0 to GAP_TIMEOUT-1 := 0;
  signal inc_r   : std_logic := '0';
  signal dec_r   : std_logic := '0';

begin

  ------------------------------------------------------------------------------
  -- Durum kaydedicisi, sayaçlar, tamamlanma darbeleri
  ------------------------------------------------------------------------------
  process (clk, rst)
  begin
    if rst = '1' then
      state   <= F_IDLE;
      cnt     <= 0;
      gap_cnt <= 0;
      inc_r   <= '0';
      dec_r   <= '0';

    elsif rising_edge(clk) then
      inc_r <= '0';
      dec_r <= '0';

      if emergency = '0' then
        state <= next_state;

        -- Tamamlanmış kata giriş
        if (state = F_IN_B) and (sen_b = '0') and (sen_a = '0') then
          inc_r <= '1';
        end if;

        -- Tamamlanmış kattan çıkış
        if (state = F_OUT_B) and (sen_a = '0') and (sen_b = '0') then
          dec_r <= '1';
        end if;

        -- Zaman aşımı sayacı (yön belirlenmiş geçişlerde)
        if (state = F_IN_A) or (state = F_IN_B) or (state = F_IN_BACKOUT) or
           (state = F_OUT_A) or (state = F_OUT_B) or (state = F_OUT_BACKOUT) then
          if cnt < ERROR_TIMEOUT-1 then
            cnt <= cnt + 1;
          end if;
        else
          cnt <= 0;
        end if;

        -- Boşluk (gap) sayacı
        if (state = F_IN_GAP) or (state = F_OUT_GAP) then
          if gap_cnt < GAP_TIMEOUT-1 then
            gap_cnt <= gap_cnt + 1;
          end if;
        else
          gap_cnt <= 0;
        end if;
      end if;
      -- emergency='1' iken durum ve sayaçlar donar
    end if;
  end process;

  ------------------------------------------------------------------------------
  -- Sonraki durum mantığı
  ------------------------------------------------------------------------------
  process (state, sen_a, sen_b, cnt, gap_cnt)
  begin
    next_state <= state;

    case state is

      when F_IDLE =>
        if (sen_a = '1') and (sen_b = '1') then
          next_state <= F_ERROR;          -- aynı anda iki sensör: hatalı
        elsif sen_a = '1' then
          next_state <= F_IN_A;           -- kata giriş başladı
        elsif sen_b = '1' then
          next_state <= F_OUT_A;          -- kattan çıkış başladı
        end if;

      when F_IN_A =>
        if sen_b = '1' then
          next_state <= F_IN_B;
        elsif sen_a = '0' then
          next_state <= F_IN_GAP;         -- A düştü, B bekleniyor
        elsif cnt = ERROR_TIMEOUT-1 then
          next_state <= F_ERROR;
        end if;

      when F_IN_GAP =>
        if sen_b = '1' then
          next_state <= F_IN_B;           -- B geldi: giriş yönü
        elsif sen_a = '1' then
          next_state <= F_IN_A;
        elsif gap_cnt = GAP_TIMEOUT-1 then
          next_state <= F_IDLE;           -- vazgeçti: sayılmaz
        end if;

      when F_IN_B =>
        if sen_b = '0' then
          if sen_a = '0' then
            next_state <= F_IDLE;         -- giriş TAMAMLANDI (inc_pulse)
          else
            next_state <= F_IN_BACKOUT;   -- geri geliyor
          end if;
        elsif cnt = ERROR_TIMEOUT-1 then
          next_state <= F_ERROR;
        end if;

      when F_IN_BACKOUT =>
        if sen_b = '1' then
          next_state <= F_IN_B;
        elsif (sen_a = '0') and (sen_b = '0') then
          next_state <= F_IDLE;           -- vazgeçti: sayılmaz
        elsif cnt = ERROR_TIMEOUT-1 then
          next_state <= F_ERROR;
        end if;

      when F_OUT_A =>
        if sen_a = '1' then
          next_state <= F_OUT_B;
        elsif sen_b = '0' then
          next_state <= F_OUT_GAP;        -- B düştü, A bekleniyor
        elsif cnt = ERROR_TIMEOUT-1 then
          next_state <= F_ERROR;
        end if;

      when F_OUT_GAP =>
        if sen_a = '1' then
          next_state <= F_OUT_B;          -- A geldi: çıkış yönü
        elsif sen_b = '1' then
          next_state <= F_OUT_A;
        elsif gap_cnt = GAP_TIMEOUT-1 then
          next_state <= F_IDLE;           -- vazgeçti: sayılmaz
        end if;

      when F_OUT_B =>
        if sen_a = '0' then
          if sen_b = '0' then
            next_state <= F_IDLE;         -- çıkış TAMAMLANDI (dec_pulse)
          else
            next_state <= F_OUT_BACKOUT;  -- geri geliyor
          end if;
        elsif cnt = ERROR_TIMEOUT-1 then
          next_state <= F_ERROR;
        end if;

      when F_OUT_BACKOUT =>
        if sen_a = '1' then
          next_state <= F_OUT_B;
        elsif (sen_a = '0') and (sen_b = '0') then
          next_state <= F_IDLE;           -- vazgeçti: sayılmaz
        elsif cnt = ERROR_TIMEOUT-1 then
          next_state <= F_ERROR;
        end if;

      when F_ERROR =>
        next_state <= F_ERROR;            -- reset gelene kadar alarm

    end case;
  end process;

  ------------------------------------------------------------------------------
  -- Çıkışlar
  ------------------------------------------------------------------------------
  inc_pulse <= inc_r;
  dec_pulse <= dec_r;
  error     <= '1' when state = F_ERROR else '0';

end architecture rtl;
