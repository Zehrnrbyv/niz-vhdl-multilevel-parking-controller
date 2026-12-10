--------------------------------------------------------------------------------
-- exit_fsm.vhd
-- ÇIKIŞ KAPISI FSM'i
--
-- Sensör yerleşimi (çıkış kapısı):
--   A : bariyer ÖNÜndeki (içerideki) sensör  -> aktif-HIGH
--   B : bariyer ARKasındaki (dışarıdaki) sensör -> aktif-HIGH
--   İki sensörün arası "bariyer altı" kabul edilir.
--
-- Yön algılama (sensör sırası):
--   A -> B : normal çıkış  -> exit_done (toplam -1)
--   B -> A : ters yön (çıkış kapısından içeri giriş)
--            * normal durumda: bariyer AÇILMAZ, sayılmaz, dir_err (yon_alarm)
--            * acil durumda  : alarm YOK, tamamlanırsa rev_done (toplam +1)
--
-- Bariyer güvenliği, zaman aşımı, alarm sonrası davranış, acil durum ve
-- arka arkaya iki araç kuralları entry_fsm ile AYNIDIR (bkz. entry_fsm.vhd).
-- Çıkışta doluluk kontrolü olmadığı için X_REJECT durumu yoktur.
-- SINIR: İki araç tampon tampona geçer ve A hiç boşalmazsa iki sensörle
-- iki araç ayırt edilemez (fiziksel sınır).
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity exit_fsm is
  generic (
    ERROR_TIMEOUT  : integer := 500_000_000;
    GAP_TIMEOUT    : integer := 200_000_000;
    CLOSE_DELAY    : integer := 100_000_000;
    STARTUP_CYCLES : integer := 1_004
  );
  port (
    clk          : in  std_logic;
    rst          : in  std_logic;            -- asenkron, aktif-HIGH
    sen_a        : in  std_logic;            -- iç sensör (filtrelenmiş)
    sen_b        : in  std_logic;            -- dış sensör (filtrelenmiş)
    emergency    : in  std_logic;            -- acil durum
    alarm_clr    : in  std_logic;            -- operatör onayı: boşlukta bekleyen FSM'i bırakır
    barrier_open : out std_logic;            -- '1' = bariyer açık
    exit_done    : out std_logic;            -- 1 çevrim: normal çıkış tamamlandı (-1)
    rev_done     : out std_logic;            -- 1 çevrim: acilde ters yön giriş (+1)
    sensor_err   : out std_logic;            -- 1 çevrim: sensör/zaman aşımı hatası
    dir_err      : out std_logic             -- 1 çevrim: ters yön (sürücü hatası)
  );
end entity exit_fsm;

architecture rtl of exit_fsm is

  type state_t is (X_INIT, X_IDLE,
                   X_A_SEEN, X_GAP_A, X_B_SEEN, X_B_ONLY, X_B_NEXT, X_BACKOUT,
                   X_REV_B, X_REV_GAP, X_REV_A, X_REV_BACKOUT,
                   X_WAIT_CLEAR, X_REV_WAIT);

  function max3(a, b, c : integer) return integer is
    variable m : integer := a;
  begin
    if b > m then m := b; end if;
    if c > m then m := c; end if;
    return m;
  end function;

  constant TMR_MAX : integer := max3(ERROR_TIMEOUT, GAP_TIMEOUT, STARTUP_CYCLES);

  signal state      : state_t := X_INIT;
  signal next_state : state_t := X_INIT;

  signal tmr      : integer range 0 to TMR_MAX := 0;
  signal hold     : integer range 0 to CLOSE_DELAY := CLOSE_DELAY;
  signal em_seen  : std_logic := '0';
  signal em_now   : std_logic;
  signal st_open  : std_logic;

  signal done_c, rev_c, serr_c, derr_c : std_logic;
  signal done_r, rev_r, serr_r, derr_r : std_logic := '0';

begin

  em_now <= emergency or em_seen;

  ------------------------------------------------------------------------------
  -- Durum kaydedicisi, zamanlayıcılar, olay darbeleri
  ------------------------------------------------------------------------------
  process (clk, rst)
  begin
    if rst = '1' then
      state   <= X_INIT;
      tmr     <= 0;
      hold    <= CLOSE_DELAY;
      em_seen <= '0';
      done_r  <= '0';
      rev_r   <= '0';
      serr_r  <= '0';
      derr_r  <= '0';

    elsif rising_edge(clk) then
      state  <= next_state;
      done_r <= done_c;
      rev_r  <= rev_c;
      serr_r <= serr_c;
      derr_r <= derr_c;

      if next_state /= state then
        tmr <= 0;
      elsif tmr < TMR_MAX then
        tmr <= tmr + 1;
      end if;

      if (emergency = '1') or (st_open = '1') then
        hold <= 0;
      elsif state = X_IDLE then
        if hold < CLOSE_DELAY then
          hold <= hold + 1;
        end if;
      else
        hold <= CLOSE_DELAY;
      end if;

      if (state = X_IDLE) or (state = X_INIT) then
        em_seen <= emergency;
      elsif emergency = '1' then
        em_seen <= '1';
      end if;
    end if;
  end process;

  ------------------------------------------------------------------------------
  -- Sonraki durum ve olay mantığı
  ------------------------------------------------------------------------------
  process (state, sen_a, sen_b, emergency, em_now, tmr, alarm_clr)
  begin
    next_state <= state;
    done_c     <= '0';
    rev_c      <= '0';
    serr_c     <= '0';
    derr_c     <= '0';

    case state is

      when X_INIT =>
        if tmr >= STARTUP_CYCLES-1 then
          if (sen_a = '0') and (sen_b = '0') then
            next_state <= X_IDLE;
          else
            next_state <= X_WAIT_CLEAR;
          end if;
        end if;

      when X_IDLE =>
        if (sen_a = '1') and (sen_b = '1') then
          serr_c     <= '1';
          next_state <= X_WAIT_CLEAR;
        elsif sen_a = '1' then
          next_state <= X_A_SEEN;           -- bariyer açılır
        elsif sen_b = '1' then
          next_state <= X_REV_B;            -- B önce: çıkıştan içeri (ters yön)
          if emergency = '0' then
            derr_c <= '1';
          end if;
        end if;

      --------------------------------------------------------- normal yön
      when X_A_SEEN =>
        if sen_b = '1' then
          if sen_a = '1' then
            next_state <= X_B_SEEN;
          else
            next_state <= X_B_ONLY;
          end if;
        elsif sen_a = '0' then
          next_state <= X_GAP_A;
        elsif tmr = ERROR_TIMEOUT-1 then
          serr_c     <= '1';
          next_state <= X_WAIT_CLEAR;
        end if;

      when X_GAP_A =>
        if sen_b = '1' then
          if sen_a = '1' then
            next_state <= X_B_SEEN;
          else
            next_state <= X_B_ONLY;
          end if;
        elsif sen_a = '1' then
          next_state <= X_A_SEEN;
        elsif tmr >= GAP_TIMEOUT-1 then
          -- Zaman aşımı: alarm BİR KEZ, durumda kal; yalnızca alarm_clr bırakır
          if tmr = GAP_TIMEOUT-1 then
            serr_c <= '1';
          end if;
          if alarm_clr = '1' then
            next_state <= X_IDLE;
          end if;
        end if;

      when X_B_SEEN =>
        if sen_b = '0' then
          if sen_a = '0' then
            done_c     <= '1';
            next_state <= X_IDLE;
          else
            next_state <= X_BACKOUT;
          end if;
        elsif sen_a = '0' then
          next_state <= X_B_ONLY;
        elsif tmr = ERROR_TIMEOUT-1 then
          serr_c     <= '1';
          next_state <= X_WAIT_CLEAR;
        end if;

      when X_B_ONLY =>
        if sen_b = '0' then
          done_c     <= '1';
          next_state <= X_IDLE;
        elsif sen_a = '1' then
          next_state <= X_B_NEXT;
        elsif tmr = ERROR_TIMEOUT-1 then
          serr_c     <= '1';
          next_state <= X_WAIT_CLEAR;
        end if;

      when X_B_NEXT =>
        if sen_b = '0' then
          done_c     <= '1';
          next_state <= X_IDLE;
        elsif sen_a = '0' then
          next_state <= X_B_ONLY;
        elsif tmr = ERROR_TIMEOUT-1 then
          serr_c     <= '1';
          next_state <= X_WAIT_CLEAR;
        end if;

      when X_BACKOUT =>
        if sen_b = '1' then
          if sen_a = '1' then
            next_state <= X_B_SEEN;
          else
            next_state <= X_B_ONLY;
          end if;
        elsif sen_a = '0' then
          next_state <= X_IDLE;
        elsif tmr = ERROR_TIMEOUT-1 then
          serr_c     <= '1';
          next_state <= X_WAIT_CLEAR;
        end if;

      --------------------------------------------------------- ters yön
      when X_REV_B =>
        if sen_a = '1' then
          next_state <= X_REV_A;
        elsif sen_b = '0' then
          if em_now = '1' then
            next_state <= X_REV_GAP;
          else
            next_state <= X_IDLE;
          end if;
        elsif tmr = ERROR_TIMEOUT-1 then
          serr_c     <= '1';
          next_state <= X_REV_WAIT;
        end if;

      when X_REV_GAP =>
        if sen_a = '1' then
          next_state <= X_REV_A;
        elsif sen_b = '1' then
          next_state <= X_REV_B;
        elsif tmr >= GAP_TIMEOUT-1 then
          -- Zaman aşımı: alarm BİR KEZ, durumda kal; yalnızca alarm_clr bırakır
          if tmr = GAP_TIMEOUT-1 then
            serr_c <= '1';
          end if;
          if alarm_clr = '1' then
            next_state <= X_IDLE;
          end if;
        end if;

      when X_REV_A =>
        if sen_a = '0' then
          if sen_b = '0' then
            rev_c      <= em_now;           -- yalnızca acilde sayılır (+1)
            next_state <= X_IDLE;
          else
            next_state <= X_REV_BACKOUT;
          end if;
        elsif tmr = ERROR_TIMEOUT-1 then
          serr_c     <= '1';
          next_state <= X_REV_WAIT;
        end if;

      when X_REV_BACKOUT =>
        if sen_a = '1' then
          next_state <= X_REV_A;
        elsif sen_b = '0' then
          next_state <= X_IDLE;
        elsif tmr = ERROR_TIMEOUT-1 then
          serr_c     <= '1';
          next_state <= X_REV_WAIT;
        end if;

      --------------------------------------------------------- hata sonrası
      when X_WAIT_CLEAR =>
        if (sen_a = '0') and (sen_b = '0') then
          next_state <= X_IDLE;
        end if;

      when X_REV_WAIT =>
        if (sen_a = '0') and (sen_b = '0') then
          next_state <= X_IDLE;
        end if;

    end case;
  end process;

  ------------------------------------------------------------------------------
  -- Çıkışlar
  ------------------------------------------------------------------------------
  with state select st_open <=
    '1'    when X_A_SEEN | X_GAP_A | X_B_SEEN | X_B_ONLY | X_B_NEXT |
                X_BACKOUT | X_WAIT_CLEAR,
    em_now when X_REV_B | X_REV_GAP | X_REV_A | X_REV_BACKOUT | X_REV_WAIT,
    '0'    when others;                     -- X_INIT, X_IDLE

  barrier_open <= '1' when (emergency = '1') or (st_open = '1') or
                           ((state = X_IDLE) and (hold < CLOSE_DELAY))
                  else '0';

  exit_done  <= done_r;
  rev_done   <= rev_r;
  sensor_err <= serr_r;
  dir_err    <= derr_r;

end architecture rtl;
