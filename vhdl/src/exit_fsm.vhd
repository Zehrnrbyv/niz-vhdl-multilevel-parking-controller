--------------------------------------------------------------------------------
-- exit_fsm.vhd
-- ÇIKIŞ KAPISI FSM'i
--
-- Sensör yerleşimi (çıkış kapısı):
--   A : bariyer ÖNÜndeki (otopark içindeki) sensör  -> aktif-HIGH
--   B : bariyer ARKasındaki (dışarıdaki) sensör     -> aktif-HIGH
--
-- Geçiş yönü sensör sırasından bulunur:
--   A -> B  : normal çıkış
--   B önce  : ters yön (çıkıştan içeri giriş) / hatalı sensör -> ERROR
--
-- X_GAP_A: Araç A'yı geçip B'ye henüz ulaşmadığında yön bilgisi korunur;
--          GAP_TIMEOUT içinde B gelirse normal çıkış olarak devam eder.
--
-- Sayım yalnızca TAMAMLANMIŞ geçişte yapılır:
--   B=1 -> B=0 ve bu sırada A=0  ise çıkış tamamlanmıştır (exit_done darbesi).
--
-- Çıkışta "dolu" kavramı yoktur; geçerli yöndeki geçiş her zaman izinlidir.
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity exit_fsm is
  generic (
    ERROR_TIMEOUT : integer := 500_000_000;
    GAP_TIMEOUT   : integer := 200_000_000
  );
  port (
    clk          : in  std_logic;
    rst          : in  std_logic;            -- asenkron, aktif-HIGH
    sen_a        : in  std_logic;            -- iç sensör (filtrelenmiş)
    sen_b        : in  std_logic;            -- dış sensör (filtrelenmiş)
    emergency    : in  std_logic;            -- acil durum
    barrier_open : out std_logic;            -- '1' = bariyer açık
    exit_done    : out std_logic;            -- 1 çevrimlik "çıkış tamamlandı"
    error        : out std_logic             -- alarm
  );
end entity exit_fsm;

architecture rtl of exit_fsm is

  -- Durum isimleri rapor diyagramlarıyla BİREBİR aynıdır.
  type state_t is (X_IDLE, X_A_SEEN, X_GAP_A, X_B_SEEN, X_BACKOUT,
                   X_ERROR, X_EMERGENCY);

  signal state      : state_t := X_IDLE;
  signal next_state : state_t := X_IDLE;

  signal cnt         : integer range 0 to ERROR_TIMEOUT-1 := 0;
  signal gap_cnt     : integer range 0 to GAP_TIMEOUT-1 := 0;
  signal exit_done_r : std_logic := '0';

begin

  ------------------------------------------------------------------------------
  -- Durum kaydedicisi, zaman aşımı sayaçları, tamamlanma darbesi
  ------------------------------------------------------------------------------
  process (clk, rst)
  begin
    if rst = '1' then
      state       <= X_IDLE;
      cnt         <= 0;
      gap_cnt     <= 0;
      exit_done_r <= '0';

    elsif rising_edge(clk) then
      state       <= next_state;
      exit_done_r <= '0';

      -- Tamamlanmış geçiş: araç B'yi bıraktı ve A da boş
      if (state = X_B_SEEN) and (sen_b = '0') and (sen_a = '0') then
        exit_done_r <= '1';
      end if;

      if (state = X_A_SEEN) or (state = X_B_SEEN) or (state = X_BACKOUT) then
        if cnt < ERROR_TIMEOUT-1 then
          cnt <= cnt + 1;
        end if;
      else
        cnt <= 0;
      end if;

      if state = X_GAP_A then
        if gap_cnt < GAP_TIMEOUT-1 then
          gap_cnt <= gap_cnt + 1;
        end if;
      else
        gap_cnt <= 0;
      end if;
    end if;
  end process;

  ------------------------------------------------------------------------------
  -- Sonraki durum mantığı
  ------------------------------------------------------------------------------
  process (state, sen_a, sen_b, emergency, cnt, gap_cnt)
  begin
    next_state <= state;

    case state is

      when X_IDLE =>
        if emergency = '1' then
          next_state <= X_EMERGENCY;
        elsif sen_b = '1' then
          next_state <= X_ERROR;          -- B önce: çıkıştan içeri giriş / hatalı sensör
        elsif sen_a = '1' then
          next_state <= X_A_SEEN;         -- bariyer açılır
        end if;

      when X_A_SEEN =>
        if emergency = '1' then
          next_state <= X_EMERGENCY;
        elsif sen_b = '1' then
          next_state <= X_B_SEEN;
        elsif sen_a = '0' then
          next_state <= X_GAP_A;          -- A düştü, B bekleniyor
        elsif cnt = ERROR_TIMEOUT-1 then
          next_state <= X_ERROR;
        end if;

      when X_GAP_A =>
        if emergency = '1' then
          next_state <= X_EMERGENCY;
        elsif sen_b = '1' then
          next_state <= X_B_SEEN;
        elsif sen_a = '1' then
          next_state <= X_A_SEEN;
        elsif gap_cnt = GAP_TIMEOUT-1 then
          next_state <= X_IDLE;           -- araç geri döndü: sayılmaz
        end if;

      when X_B_SEEN =>
        if emergency = '1' then
          next_state <= X_EMERGENCY;
        elsif sen_b = '0' then
          if sen_a = '0' then
            next_state <= X_IDLE;         -- geçiş TAMAMLANDI (exit_done)
          else
            next_state <= X_BACKOUT;      -- araç geri geliyor: sayılmaz
          end if;
        elsif cnt = ERROR_TIMEOUT-1 then
          next_state <= X_ERROR;
        end if;

      when X_BACKOUT =>
        if emergency = '1' then
          next_state <= X_EMERGENCY;
        elsif sen_b = '1' then
          next_state <= X_B_SEEN;
        elsif (sen_a = '0') and (sen_b = '0') then
          next_state <= X_IDLE;
        elsif cnt = ERROR_TIMEOUT-1 then
          next_state <= X_ERROR;
        end if;

      when X_ERROR =>
        next_state <= X_ERROR;            -- reset gelene kadar alarm (kalıcı)

      when X_EMERGENCY =>
        if emergency = '0' then
          if (sen_a = '0') and (sen_b = '0') then
            next_state <= X_IDLE;
          end if;
        end if;

    end case;
  end process;

  ------------------------------------------------------------------------------
  -- Çıkışlar
  ------------------------------------------------------------------------------
  exit_done <= exit_done_r;
  error     <= '1' when state = X_ERROR else '0';

  barrier_open <= '1' when (emergency = '1') or
                           (state = X_A_SEEN) or
                           (state = X_GAP_A) or
                           (state = X_B_SEEN) or
                           (state = X_BACKOUT) or
                           (state = X_EMERGENCY) or
                           ((state = X_ERROR) and ((sen_a = '1') or (sen_b = '1')))
                  else '0';

end architecture rtl;
