--------------------------------------------------------------------------------
-- floor_fsm.vhd
-- KAT GEÇİŞ FSM'i (her rampa için bir adet, bariyersiz sensör çifti)
--
-- SERİ rampa düzeni (Karar 5):
--   Giriş -> Rampa1 -> Kat1 -> Rampa2 -> Kat2 -> Rampa3 -> Kat3
--   Rampa k, Kat k-1 (alt) ile Kat k (üst) arasındadır (Rampa1: giriş katı - Kat1).
--
-- Sensör yerleşimi (rampa k):
--   A : alt taraftaki sensör (Kat k-1 / giriş tarafı)
--   B : üst taraftaki sensör (Kat k tarafı)
--
-- Yön algılama:
--   A -> B : YUKARI geçiş -> up_pulse   (1 çevrim)
--   B -> A : AŞAĞI geçiş  -> down_pulse (1 çevrim)
-- Bu FSM YALNIZCA yön bilgisini üretir; hangi kat sayacının değişeceğine
-- occupancy modülü karar verir.
--
-- Acil durum bu FSM'i ETKİLEMEZ (bariyer yok; sayım devam eder, Karar 2).
-- Zaman aşımı / iki sensör aynı anda -> sensor_err darbesi, yarım geçiş
-- sayılmaz, sensörler boşalınca F_IDLE (Karar 1, 3).
-- Boşluk (gap) zaman aşımında ise sensor_err verilir ama FSM boşluk
-- durumunda KALIR: araç devam ederse geçiş normal sayılır; alarm_clr
-- (operatör onayı) FSM'i F_IDLE'a döndürür (A1 kararı (b)).
-- Arka arkaya iki araç: kapı FSM'leriyle aynı yöntem (F_*_ONLY / F_*_NEXT).
-- SINIR: tampon tampona iki araç iki sensörle ayırt edilemez.
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity floor_fsm is
  generic (
    ERROR_TIMEOUT  : integer := 500_000_000;   -- 100 MHz'de 5 s
    GAP_TIMEOUT    : integer := 200_000_000;   -- 100 MHz'de 2 s
    STARTUP_CYCLES : integer := 1_004
  );
  port (
    clk        : in  std_logic;
    rst        : in  std_logic;            -- asenkron, aktif-HIGH
    sen_a      : in  std_logic;            -- alt sensör (filtrelenmiş)
    sen_b      : in  std_logic;            -- üst sensör (filtrelenmiş)
    alarm_clr  : in  std_logic;            -- operatör onayı: boşlukta bekleyen FSM'i bırakır
    up_pulse   : out std_logic;            -- 1 çevrim: yukarı geçti
    down_pulse : out std_logic;            -- 1 çevrim: aşağı geçti
    sensor_err : out std_logic             -- 1 çevrim: sensör/zaman aşımı hatası
  );
end entity floor_fsm;

architecture rtl of floor_fsm is

  type state_t is (F_INIT, F_IDLE,
                   F_UP_A, F_UP_GAP, F_UP_B, F_UP_B_ONLY, F_UP_B_NEXT, F_UP_BACKOUT,
                   F_DN_B, F_DN_GAP, F_DN_A, F_DN_A_ONLY, F_DN_A_NEXT, F_DN_BACKOUT,
                   F_WAIT_CLEAR);

  function max3(a, b, c : integer) return integer is
    variable m : integer := a;
  begin
    if b > m then m := b; end if;
    if c > m then m := c; end if;
    return m;
  end function;

  constant TMR_MAX : integer := max3(ERROR_TIMEOUT, GAP_TIMEOUT, STARTUP_CYCLES);

  signal state      : state_t := F_INIT;
  signal next_state : state_t := F_INIT;
  signal tmr        : integer range 0 to TMR_MAX := 0;

  signal up_c, dn_c, serr_c : std_logic;
  signal up_r, dn_r, serr_r : std_logic := '0';

begin

  ------------------------------------------------------------------------------
  -- Durum kaydedicisi, zamanlayıcı, olay darbeleri
  ------------------------------------------------------------------------------
  process (clk, rst)
  begin
    if rst = '1' then
      state  <= F_INIT;
      tmr    <= 0;
      up_r   <= '0';
      dn_r   <= '0';
      serr_r <= '0';
    elsif rising_edge(clk) then
      state  <= next_state;
      up_r   <= up_c;
      dn_r   <= dn_c;
      serr_r <= serr_c;
      if next_state /= state then
        tmr <= 0;
      elsif tmr < TMR_MAX then
        tmr <= tmr + 1;
      end if;
    end if;
  end process;

  ------------------------------------------------------------------------------
  -- Sonraki durum ve olay mantığı
  ------------------------------------------------------------------------------
  process (state, sen_a, sen_b, tmr, alarm_clr)
  begin
    next_state <= state;
    up_c       <= '0';
    dn_c       <= '0';
    serr_c     <= '0';

    case state is

      when F_INIT =>
        if tmr >= STARTUP_CYCLES-1 then
          if (sen_a = '0') and (sen_b = '0') then
            next_state <= F_IDLE;
          else
            next_state <= F_WAIT_CLEAR;     -- reset geçiş ortasında: alarmsız bekle
          end if;
        end if;

      when F_IDLE =>
        if (sen_a = '1') and (sen_b = '1') then
          serr_c     <= '1';                -- aynı anda iki sensör: arıza
          next_state <= F_WAIT_CLEAR;
        elsif sen_a = '1' then
          next_state <= F_UP_A;             -- yukarı geçiş başladı
        elsif sen_b = '1' then
          next_state <= F_DN_B;             -- aşağı geçiş başladı
        end if;

      --------------------------------------------------------- yukarı (A -> B)
      when F_UP_A =>
        if sen_b = '1' then
          if sen_a = '1' then
            next_state <= F_UP_B;
          else
            next_state <= F_UP_B_ONLY;
          end if;
        elsif sen_a = '0' then
          next_state <= F_UP_GAP;
        elsif tmr = ERROR_TIMEOUT-1 then
          serr_c     <= '1';
          next_state <= F_WAIT_CLEAR;
        end if;

      when F_UP_GAP =>
        if sen_b = '1' then
          if sen_a = '1' then
            next_state <= F_UP_B;
          else
            next_state <= F_UP_B_ONLY;
          end if;
        elsif sen_a = '1' then
          next_state <= F_UP_A;
        elsif tmr >= GAP_TIMEOUT-1 then
          -- Zaman aşımı: alarm BİR KEZ, durumda kal; yalnızca alarm_clr bırakır
          if tmr = GAP_TIMEOUT-1 then
            serr_c <= '1';
          end if;
          if alarm_clr = '1' then
            next_state <= F_IDLE;
          end if;
        end if;

      when F_UP_B =>                         -- A ve B birlikte dolu
        if sen_b = '0' then
          if sen_a = '0' then
            up_c       <= '1';              -- YUKARI geçiş tamamlandı
            next_state <= F_IDLE;
          else
            next_state <= F_UP_BACKOUT;
          end if;
        elsif sen_a = '0' then
          next_state <= F_UP_B_ONLY;
        elsif tmr = ERROR_TIMEOUT-1 then
          serr_c     <= '1';
          next_state <= F_WAIT_CLEAR;
        end if;

      when F_UP_B_ONLY =>                    -- yalnızca B dolu
        if sen_b = '0' then
          up_c       <= '1';
          next_state <= F_IDLE;
        elsif sen_a = '1' then
          next_state <= F_UP_B_NEXT;        -- arkadan ikinci araç
        elsif tmr = ERROR_TIMEOUT-1 then
          serr_c     <= '1';
          next_state <= F_WAIT_CLEAR;
        end if;

      when F_UP_B_NEXT =>
        if sen_b = '0' then
          up_c       <= '1';                -- 1. araç sayılır, 2. araç IDLE'dan
          next_state <= F_IDLE;
        elsif sen_a = '0' then
          next_state <= F_UP_B_ONLY;
        elsif tmr = ERROR_TIMEOUT-1 then
          serr_c     <= '1';
          next_state <= F_WAIT_CLEAR;
        end if;

      when F_UP_BACKOUT =>
        if sen_b = '1' then
          if sen_a = '1' then
            next_state <= F_UP_B;
          else
            next_state <= F_UP_B_ONLY;
          end if;
        elsif sen_a = '0' then
          next_state <= F_IDLE;             -- vazgeçti: sayılmaz
        elsif tmr = ERROR_TIMEOUT-1 then
          serr_c     <= '1';
          next_state <= F_WAIT_CLEAR;
        end if;

      --------------------------------------------------------- aşağı (B -> A)
      when F_DN_B =>
        if sen_a = '1' then
          if sen_b = '1' then
            next_state <= F_DN_A;
          else
            next_state <= F_DN_A_ONLY;
          end if;
        elsif sen_b = '0' then
          next_state <= F_DN_GAP;
        elsif tmr = ERROR_TIMEOUT-1 then
          serr_c     <= '1';
          next_state <= F_WAIT_CLEAR;
        end if;

      when F_DN_GAP =>
        if sen_a = '1' then
          if sen_b = '1' then
            next_state <= F_DN_A;
          else
            next_state <= F_DN_A_ONLY;
          end if;
        elsif sen_b = '1' then
          next_state <= F_DN_B;
        elsif tmr >= GAP_TIMEOUT-1 then
          -- Zaman aşımı: alarm BİR KEZ, durumda kal; yalnızca alarm_clr bırakır
          if tmr = GAP_TIMEOUT-1 then
            serr_c <= '1';
          end if;
          if alarm_clr = '1' then
            next_state <= F_IDLE;
          end if;
        end if;

      when F_DN_A =>                         -- B ve A birlikte dolu
        if sen_a = '0' then
          if sen_b = '0' then
            dn_c       <= '1';              -- AŞAĞI geçiş tamamlandı
            next_state <= F_IDLE;
          else
            next_state <= F_DN_BACKOUT;
          end if;
        elsif sen_b = '0' then
          next_state <= F_DN_A_ONLY;
        elsif tmr = ERROR_TIMEOUT-1 then
          serr_c     <= '1';
          next_state <= F_WAIT_CLEAR;
        end if;

      when F_DN_A_ONLY =>
        if sen_a = '0' then
          dn_c       <= '1';
          next_state <= F_IDLE;
        elsif sen_b = '1' then
          next_state <= F_DN_A_NEXT;
        elsif tmr = ERROR_TIMEOUT-1 then
          serr_c     <= '1';
          next_state <= F_WAIT_CLEAR;
        end if;

      when F_DN_A_NEXT =>
        if sen_a = '0' then
          dn_c       <= '1';
          next_state <= F_IDLE;
        elsif sen_b = '0' then
          next_state <= F_DN_A_ONLY;
        elsif tmr = ERROR_TIMEOUT-1 then
          serr_c     <= '1';
          next_state <= F_WAIT_CLEAR;
        end if;

      when F_DN_BACKOUT =>
        if sen_a = '1' then
          if sen_b = '1' then
            next_state <= F_DN_A;
          else
            next_state <= F_DN_A_ONLY;
          end if;
        elsif sen_b = '0' then
          next_state <= F_IDLE;
        elsif tmr = ERROR_TIMEOUT-1 then
          serr_c     <= '1';
          next_state <= F_WAIT_CLEAR;
        end if;

      --------------------------------------------------------- hata sonrası
      when F_WAIT_CLEAR =>
        if (sen_a = '0') and (sen_b = '0') then
          next_state <= F_IDLE;
        end if;

    end case;
  end process;

  up_pulse   <= up_r;
  down_pulse <= dn_r;
  sensor_err <= serr_r;

end architecture rtl;
