--------------------------------------------------------------------------------
-- entry_fsm.vhd
-- GİRİŞ KAPISI FSM'i
--
-- Sensör yerleşimi (giriş kapısı):
--   A : bariyer ÖNÜndeki (dışarıdaki) sensör  -> aktif-HIGH
--   B : bariyer ARKasındaki (içerideki) sensör -> aktif-HIGH
--   İki sensörün arası "bariyer altı" kabul edilir.
--
-- Yön algılama (sensör sırası):
--   A -> B : normal giriş  -> entry_done (toplam +1)
--   B -> A : ters yön (giriş kapısından dışarı çıkış)
--            * normal durumda: bariyer AÇILMAZ, sayılmaz, dir_err (yon_alarm)
--            * acil durumda  : alarm YOK, tamamlanırsa rev_done (toplam -1)
--
-- Bariyer güvenliği (Karar 1):
--   "Araç bariyer altında" kararı sensöre değil FSM DURUMUNA göre verilir.
--   FSM IDLE değilse araç altta sayılır ve bariyer kapanmaz. İstisnalar:
--   E_REJECT (araç bariyerin ÖNÜnde bekliyor) ve normal durumdaki ters yön
--   durumları (Karar 6: ters yöne bariyer açılmaz).
--   Bariyer kapanma sayacı (CLOSE_DELAY) yalnızca E_IDLE'da sayar.
--
-- Zaman aşımı (Karar 1): FSM bir ara durumda ERROR_TIMEOUT (sensör dolu
--   durumlar) veya GAP_TIMEOUT (sensörler arası boşluk) süresinden uzun
--   kalırsa sensor_err darbesi üretilir; yarım geçiş SAYILMAZ ve FSM
--   sensörler boşalınca E_IDLE'a döner (Karar 3). Alarmın kendisi üst
--   modülde tutulur ve alarm_clr ile temizlenir.
--   İSTİSNA - boşluk (gap) zaman aşımı (A1 kararı (b)): iki sensör de boşken
--   araç bariyer altında olabilir ve FSM bunu göremez. Bu yüzden sensor_err
--   verilir ama FSM boşluk durumunda KALIR ve bariyer açık kalır. B gelirse
--   geçiş normal sayılır; A gelirse E_A_SEEN'e dönülür; operatör alanı
--   kontrol edip alarm_clr verirse FSM E_IDLE'a döner.
--   İki sensörle ilerleyen ve geri giden araç ayırt edilemez; güvenlik için
--   belirsiz durumda bariyer açık kalır ve alarm verilir.
--
-- Acil durum (Karar 2): yalnızca bariyeri açık tutar; FSM yön algılamaya ve
--   sayıma devam eder. Acilde otopark doluluğu girişi engellemez.
--
-- Arka arkaya yakın iki araç: B_SEEN sırasında A önce boşalır (E_B_ONLY),
--   sonra tekrar dolarsa (E_B_NEXT) bu ikinci araçtır; 1. araç B'yi
--   bırakınca sayılır, 2. araç E_IDLE'dan normal şekilde işlenir.
--   SINIR: İki araç tampon tampona girer ve A hiç boşalmazsa iki sensörle
--   iki araç ayırt edilemez (fiziksel sınır).
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity entry_fsm is
  generic (
    ERROR_TIMEOUT  : integer := 500_000_000;  -- 100 MHz'de 5 s (sensör dolu ara durum)
    GAP_TIMEOUT    : integer := 200_000_000;  -- 100 MHz'de 2 s (sensörler arası boşluk)
    CLOSE_DELAY    : integer := 100_000_000;  -- 100 MHz'de 1 s (bariyer kapanma gecikmesi)
    STARTUP_CYCLES : integer := 1_004         -- reset sonrası sensör filtrelerinin oturma süresi
  );
  port (
    clk          : in  std_logic;
    rst          : in  std_logic;            -- asenkron, aktif-HIGH
    sen_a        : in  std_logic;            -- dış sensör (filtrelenmiş)
    sen_b        : in  std_logic;            -- iç sensör (filtrelenmiş)
    parking_full : in  std_logic;            -- otopark dolu (toplam kapasite)
    emergency    : in  std_logic;            -- acil durum (senkronize)
    alarm_clr    : in  std_logic;            -- operatör onayı (filtrelenmiş): boşlukta bekleyen FSM'i bırakır
    barrier_open : out std_logic;            -- '1' = bariyer açık
    entry_done  : out std_logic;            -- 1 çevrim: normal giriş tamamlandı (+1)
    rev_done     : out std_logic;            -- 1 çevrim: acilde ters yön çıkış (-1)
    reject_req   : out std_logic;            -- giriş reddedildi (dolu)
    sensor_err   : out std_logic;            -- 1 çevrim: sensör/zaman aşımı hatası
    dir_err      : out std_logic             -- 1 çevrim: ters yön (sürücü hatası)
  );
end entity entry_fsm;

architecture rtl of entry_fsm is

  type state_t is (E_INIT, E_IDLE,
                   E_A_SEEN, E_GAP_A, E_B_SEEN, E_B_ONLY, E_B_NEXT, E_BACKOUT,
                   E_REJECT,
                   E_REV_B, E_REV_GAP, E_REV_A, E_REV_BACKOUT,
                   E_WAIT_CLEAR, E_REV_WAIT);

  function max3(a, b, c : integer) return integer is
    variable m : integer := a;
  begin
    if b > m then m := b; end if;
    if c > m then m := c; end if;
    return m;
  end function;

  constant TMR_MAX : integer := max3(ERROR_TIMEOUT, GAP_TIMEOUT, STARTUP_CYCLES);

  signal state      : state_t := E_INIT;
  signal next_state : state_t := E_INIT;

  signal tmr      : integer range 0 to TMR_MAX := 0;        -- durumda kalma süresi
  signal hold     : integer range 0 to CLOSE_DELAY := CLOSE_DELAY;  -- kapanma sayacı
  signal em_seen  : std_logic := '0';   -- bu geçiş sırasında acil durum görüldü
  signal em_now   : std_logic;          -- emergency or em_seen
  signal st_open  : std_logic;          -- duruma göre bariyer açık

  -- Olay darbeleri (kombinasyonel hesap, register'lı çıkış)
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
      state   <= E_INIT;
      tmr     <= 0;
      hold    <= CLOSE_DELAY;               -- reset sonrası bariyer kapalı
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

      -- Her durum değişiminde süre sıfırlanır (zaman aşımı durum başınadır)
      if next_state /= state then
        tmr <= 0;
      elsif tmr < TMR_MAX then
        tmr <= tmr + 1;
      end if;

      -- Bariyer kapanma sayacı: yalnızca araç altta DEĞİLKEN (E_IDLE) sayar
      if (emergency = '1') or (st_open = '1') then
        hold <= 0;
      elsif state = E_IDLE then
        if hold < CLOSE_DELAY then
          hold <= hold + 1;
        end if;
      else
        hold <= CLOSE_DELAY;                -- E_REJECT / ters yön: hemen kapalı
      end if;

      -- Geçiş boyunca acil durum görüldü mü? (IDLE'da yeniden örneklenir)
      if (state = E_IDLE) or (state = E_INIT) then
        em_seen <= emergency;
      elsif emergency = '1' then
        em_seen <= '1';
      end if;
    end if;
  end process;

  ------------------------------------------------------------------------------
  -- Sonraki durum ve olay mantığı
  ------------------------------------------------------------------------------
  process (state, sen_a, sen_b, parking_full, emergency, em_now, tmr, alarm_clr)
  begin
    next_state <= state;
    done_c     <= '0';
    rev_c      <= '0';
    serr_c     <= '0';
    derr_c     <= '0';

    case state is

      -- Reset sonrası: filtrelerin oturmasını bekle; sensör doluysa (araç
      -- geçiş ortasında reset) alarmsız ve sayımsız boşalmasını bekle.
      when E_INIT =>
        if tmr >= STARTUP_CYCLES-1 then
          if (sen_a = '0') and (sen_b = '0') then
            next_state <= E_IDLE;
          else
            next_state <= E_WAIT_CLEAR;
          end if;
        end if;

      when E_IDLE =>
        if (sen_a = '1') and (sen_b = '1') then
          serr_c     <= '1';                -- iki sensör aynı anda: arıza
          next_state <= E_WAIT_CLEAR;
        elsif sen_a = '1' then
          if (parking_full = '1') and (emergency = '0') then
            next_state <= E_REJECT;         -- dolu: giriş reddi
          else
            next_state <= E_A_SEEN;         -- bariyer açılır
          end if;
        elsif sen_b = '1' then
          next_state <= E_REV_B;            -- B önce: ters yön
          if emergency = '0' then
            derr_c <= '1';                  -- acilde ters yön alarmı yok
          end if;
        end if;

      --------------------------------------------------------- normal yön
      when E_A_SEEN =>
        if sen_b = '1' then
          if sen_a = '1' then
            next_state <= E_B_SEEN;
          else
            next_state <= E_B_ONLY;
          end if;
        elsif sen_a = '0' then
          next_state <= E_GAP_A;            -- A düştü, B bekleniyor
        elsif tmr = ERROR_TIMEOUT-1 then
          serr_c     <= '1';
          next_state <= E_WAIT_CLEAR;
        end if;

      when E_GAP_A =>
        if sen_b = '1' then
          if sen_a = '1' then
            next_state <= E_B_SEEN;
          else
            next_state <= E_B_ONLY;
          end if;
        elsif sen_a = '1' then
          next_state <= E_A_SEEN;
        elsif tmr >= GAP_TIMEOUT-1 then
          -- Zaman aşımı: alarm BİR KEZ verilir, FSM boşlukta kalır (bariyer
          -- açık). Yalnızca alarm_clr (operatör onayı) FSM'i IDLE'a döndürür.
          if tmr = GAP_TIMEOUT-1 then
            serr_c <= '1';
          end if;
          if alarm_clr = '1' then
            next_state <= E_IDLE;
          end if;
        end if;

      -- Araç iki sensörü birlikte kapatıyor (A henüz hiç boşalmadı)
      when E_B_SEEN =>
        if sen_b = '0' then
          if sen_a = '0' then
            done_c     <= '1';              -- geçiş TAMAMLANDI
            next_state <= E_IDLE;
          else
            next_state <= E_BACKOUT;        -- araç geri geliyor: sayılmaz
          end if;
        elsif sen_a = '0' then
          next_state <= E_B_ONLY;           -- araç A'yı tamamen geçti
        elsif tmr = ERROR_TIMEOUT-1 then
          serr_c     <= '1';
          next_state <= E_WAIT_CLEAR;
        end if;

      -- Araç yalnızca B üzerinde
      when E_B_ONLY =>
        if sen_b = '0' then
          done_c     <= '1';                -- geçiş TAMAMLANDI
          next_state <= E_IDLE;             -- A doluysa sonraki araç IDLE'dan işlenir
        elsif sen_a = '1' then
          next_state <= E_B_NEXT;           -- arkadan ikinci araç geldi
        elsif tmr = ERROR_TIMEOUT-1 then
          serr_c     <= '1';
          next_state <= E_WAIT_CLEAR;
        end if;

      -- 1. araç B'de, 2. araç A'da
      when E_B_NEXT =>
        if sen_b = '0' then
          done_c     <= '1';                -- 1. araç sayılır
          next_state <= E_IDLE;             -- 2. araç IDLE'dan (dolu kontrolüyle)
        elsif sen_a = '0' then
          next_state <= E_B_ONLY;           -- 2. araç geri çekildi
        elsif tmr = ERROR_TIMEOUT-1 then
          serr_c     <= '1';
          next_state <= E_WAIT_CLEAR;
        end if;

      when E_BACKOUT =>
        if sen_b = '1' then
          if sen_a = '1' then
            next_state <= E_B_SEEN;         -- araç tekrar ilerledi
          else
            next_state <= E_B_ONLY;
          end if;
        elsif sen_a = '0' then
          next_state <= E_IDLE;             -- geri çekilme bitti: sayılmaz
        elsif tmr = ERROR_TIMEOUT-1 then
          serr_c     <= '1';
          next_state <= E_WAIT_CLEAR;
        end if;

      -- Otopark dolu, araç bariyerin önünde bekliyor (bariyer kapalı)
      when E_REJECT =>
        if emergency = '1' then
          next_state <= E_A_SEEN;           -- acil: doluluk girişi engellemez
        elsif sen_b = '1' then
          serr_c     <= '1';                -- kapalı bariyere rağmen B: arıza
          next_state <= E_WAIT_CLEAR;
        elsif sen_a = '0' then
          next_state <= E_IDLE;             -- araç kuyruktan ayrıldı
        elsif parking_full = '0' then
          next_state <= E_A_SEEN;           -- yer açıldı: bekleyen araca bariyer
        end if;

      --------------------------------------------------------- ters yön
      when E_REV_B =>
        if sen_a = '1' then
          next_state <= E_REV_A;            -- araç A'ya ulaştı
        elsif sen_b = '0' then
          if em_now = '1' then
            next_state <= E_REV_GAP;        -- acil: bariyer altından geçiyor olabilir
          else
            next_state <= E_IDLE;           -- normal: bariyer kapalı, araç geri gitti
          end if;
        elsif tmr = ERROR_TIMEOUT-1 then
          serr_c     <= '1';
          next_state <= E_REV_WAIT;
        end if;

      when E_REV_GAP =>
        if sen_a = '1' then
          next_state <= E_REV_A;
        elsif sen_b = '1' then
          next_state <= E_REV_B;
        elsif tmr >= GAP_TIMEOUT-1 then
          -- E_GAP_A ile aynı kural: alarm bir kez, durumda kal, alarm_clr bırakır
          if tmr = GAP_TIMEOUT-1 then
            serr_c <= '1';
          end if;
          if alarm_clr = '1' then
            next_state <= E_IDLE;
          end if;
        end if;

      when E_REV_A =>
        if sen_a = '0' then
          if sen_b = '0' then
            rev_c      <= em_now;           -- yalnızca acilde sayılır (-1)
            next_state <= E_IDLE;
          else
            next_state <= E_REV_BACKOUT;
          end if;
        elsif tmr = ERROR_TIMEOUT-1 then
          serr_c     <= '1';
          next_state <= E_REV_WAIT;
        end if;

      when E_REV_BACKOUT =>
        if sen_a = '1' then
          next_state <= E_REV_A;
        elsif sen_b = '0' then
          next_state <= E_IDLE;             -- araç içeri geri döndü: sayılmaz
        elsif tmr = ERROR_TIMEOUT-1 then
          serr_c     <= '1';
          next_state <= E_REV_WAIT;
        end if;

      --------------------------------------------------------- hata sonrası
      -- Yarım geçiş iptal; sensörler boşalınca IDLE (bariyer açık: araç altta olabilir)
      when E_WAIT_CLEAR =>
        if (sen_a = '0') and (sen_b = '0') then
          next_state <= E_IDLE;
        end if;

      -- Ters yön geçişinde hata: bariyer normalde kapalı kalır
      when E_REV_WAIT =>
        if (sen_a = '0') and (sen_b = '0') then
          next_state <= E_IDLE;
        end if;

    end case;
  end process;

  ------------------------------------------------------------------------------
  -- Çıkışlar
  ------------------------------------------------------------------------------
  with state select st_open <=
    '1'    when E_A_SEEN | E_GAP_A | E_B_SEEN | E_B_ONLY | E_B_NEXT |
                E_BACKOUT | E_WAIT_CLEAR,
    em_now when E_REV_B | E_REV_GAP | E_REV_A | E_REV_BACKOUT | E_REV_WAIT,
    '0'    when others;                     -- E_INIT, E_IDLE, E_REJECT

  barrier_open <= '1' when (emergency = '1') or (st_open = '1') or
                           ((state = E_IDLE) and (hold < CLOSE_DELAY))
                  else '0';

  entry_done <= done_r;
  rev_done   <= rev_r;
  sensor_err <= serr_r;
  dir_err    <= derr_r;
  reject_req <= '1' when state = E_REJECT else '0';

end architecture rtl;
