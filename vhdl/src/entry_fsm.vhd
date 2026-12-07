--------------------------------------------------------------------------------
-- entry_fsm.vhd
-- GİRİŞ KAPISI FSM'i
--
-- Sensör yerleşimi (giriş kapısı):
--   A : bariyer ÖNÜndeki (dışarıdaki) sensör  -> aktif-HIGH
--   B : bariyer ARKasındaki (içerideki) sensör -> aktif-HIGH
--
-- Geçiş yönü sensör sırasından bulunur:
--   A -> B  : normal giriş
--   B önce  : ters yön / hatalı sensör -> ERROR
--
-- E_GAP_A: Araç A'yı geçip B'ye henüz ulaşmadığında (sensörler arasında ölü
--          bölge varsa) yön bilgisi korunur. GAP_TIMEOUT içinde B gelirse
--          normal giriş olarak devam eder; gelmezse araç vazgeçmiş sayılır.
--
-- Sayım yalnızca TAMAMLANMIŞ geçişte yapılır:
--   B=1 -> B=0 ve bu sırada A=0  ise giriş tamamlanmıştır (entry_done darbesi).
--
-- Bariyer güvenliği: araç bariyer altındayken (geçiş/gap durumlarında) açık.
-- Acil durum: emergency='1' iken bariyer her durumda açık, sayım yapılmaz.
--------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity entry_fsm is
  generic (
    ERROR_TIMEOUT : integer := 500_000_000;   -- 100 MHz'de 5 s (sensör takılması)
    GAP_TIMEOUT   : integer := 200_000_000    -- 100 MHz'de 2 s (sensörler arası boşluk)
  );
  port (
    clk          : in  std_logic;
    rst          : in  std_logic;            -- asenkron, aktif-HIGH
    sen_a        : in  std_logic;            -- dış sensör (filtrelenmiş)
    sen_b        : in  std_logic;            -- iç sensör (filtrelenmiş)
    parking_full : in  std_logic;            -- otopark dolu (toplam kapasite)
    emergency    : in  std_logic;            -- acil durum
    barrier_open : out std_logic;            -- '1' = bariyer açık
    entry_done   : out std_logic;            -- 1 çevrimlik "giriş tamamlandı"
    reject_req   : out std_logic;            -- giriş reddedildi (dolu)
    error        : out std_logic             -- alarm
  );
end entity entry_fsm;

architecture rtl of entry_fsm is

  -- Durum isimleri rapor diyagramlarıyla BİREBİR aynıdır.
  type state_t is (E_IDLE, E_A_SEEN, E_GAP_A, E_B_SEEN, E_BACKOUT,
                   E_REJECT, E_ERROR, E_EMERGENCY);

  signal state      : state_t := E_IDLE;
  signal next_state : state_t := E_IDLE;

  signal cnt          : integer range 0 to ERROR_TIMEOUT-1 := 0;
  signal gap_cnt      : integer range 0 to GAP_TIMEOUT-1 := 0;
  signal entry_done_r : std_logic := '0';

begin

  ------------------------------------------------------------------------------
  -- Durum kaydedicisi, zaman aşımı sayaçları, tamamlanma darbesi
  ------------------------------------------------------------------------------
  process (clk, rst)
  begin
    if rst = '1' then
      state        <= E_IDLE;
      cnt          <= 0;
      gap_cnt      <= 0;
      entry_done_r <= '0';

    elsif rising_edge(clk) then
      state        <= next_state;
      entry_done_r <= '0';

      -- Tamamlanmış geçiş: araç B'yi bıraktı ve A da boş
      if (state = E_B_SEEN) and (sen_b = '0') and (sen_a = '0') then
        entry_done_r <= '1';
      end if;

      -- Geçiş sırasında sensörde takılma / aşırı bekleme sayacı
      if (state = E_A_SEEN) or (state = E_B_SEEN) or (state = E_BACKOUT) then
        if cnt < ERROR_TIMEOUT-1 then
          cnt <= cnt + 1;
        end if;
      else
        cnt <= 0;
      end if;

      -- Sensörler arası boşluk (gap) sayacı
      if state = E_GAP_A then
        if gap_cnt < GAP_TIMEOUT-1 then
          gap_cnt <= gap_cnt + 1;
        end if;
      else
        gap_cnt <= 0;
      end if;
    end if;
  end process;

  ------------------------------------------------------------------------------
  -- Sonraki durum mantığı (durum geçiş tablosu)
  ------------------------------------------------------------------------------
  process (state, sen_a, sen_b, parking_full, emergency, cnt, gap_cnt)
  begin
    next_state <= state;  -- varsayılan: mevcut durumda kal

    case state is

      when E_IDLE =>
        if emergency = '1' then
          next_state <= E_EMERGENCY;
        elsif sen_b = '1' then
          next_state <= E_ERROR;          -- B önce: ters yön / hatalı sensör
        elsif sen_a = '1' then
          if parking_full = '1' then
            next_state <= E_REJECT;       -- otopark dolu -> giriş reddedilir
          else
            next_state <= E_A_SEEN;       -- bariyer açılır
          end if;
        end if;

      when E_A_SEEN =>
        if emergency = '1' then
          next_state <= E_EMERGENCY;
        elsif sen_b = '1' then
          next_state <= E_B_SEEN;         -- araç B'ye ulaştı
        elsif sen_a = '0' then
          next_state <= E_GAP_A;          -- A düştü, B bekleniyor (yön korunur)
        elsif cnt = ERROR_TIMEOUT-1 then
          next_state <= E_ERROR;
        end if;

      when E_GAP_A =>
        if emergency = '1' then
          next_state <= E_EMERGENCY;
        elsif sen_b = '1' then
          next_state <= E_B_SEEN;         -- B geldi: normal giriş
        elsif sen_a = '1' then
          next_state <= E_A_SEEN;         -- A tekrar tetiklendi
        elsif gap_cnt = GAP_TIMEOUT-1 then
          next_state <= E_IDLE;           -- araç vazgeçti: sayılmaz
        end if;

      when E_B_SEEN =>
        if emergency = '1' then
          next_state <= E_EMERGENCY;
        elsif sen_b = '0' then
          if sen_a = '0' then
            next_state <= E_IDLE;         -- geçiş TAMAMLANDI (entry_done)
          else
            next_state <= E_BACKOUT;      -- araç geri geliyor: sayılmaz
          end if;
        elsif cnt = ERROR_TIMEOUT-1 then
          next_state <= E_ERROR;
        end if;

      when E_BACKOUT =>
        if emergency = '1' then
          next_state <= E_EMERGENCY;
        elsif sen_b = '1' then
          next_state <= E_B_SEEN;         -- araç tekrar ilerledi
        elsif (sen_a = '0') and (sen_b = '0') then
          next_state <= E_IDLE;           -- geri çekilme bitti: sayılmaz
        elsif cnt = ERROR_TIMEOUT-1 then
          next_state <= E_ERROR;
        end if;

      when E_REJECT =>
        if emergency = '1' then
          next_state <= E_EMERGENCY;
        elsif sen_b = '1' then
          next_state <= E_ERROR;          -- bekleyen araç bariyeri geçmiş
        elsif sen_a = '0' then
          next_state <= E_IDLE;           -- araç kuyruktan ayrıldı
        elsif parking_full = '0' then
          next_state <= E_A_SEEN;         -- yer açıldı: bekleyen araca bariyer açılır
        end if;

      when E_ERROR =>
        next_state <= E_ERROR;            -- reset gelene kadar alarm (kalıcı)

      when E_EMERGENCY =>
        if emergency = '0' then
          if (sen_a = '0') and (sen_b = '0') then
            next_state <= E_IDLE;
          end if;
        end if;

    end case;
  end process;

  ------------------------------------------------------------------------------
  -- Çıkışlar
  ------------------------------------------------------------------------------
  entry_done <= entry_done_r;
  reject_req <= '1' when state = E_REJECT else '0';
  error      <= '1' when state = E_ERROR  else '0';

  -- Bariyer açık: geçiş/gap sırasında, acil durumda ve alarm anında araç altındayken
  barrier_open <= '1' when (emergency = '1') or
                           (state = E_A_SEEN) or
                           (state = E_GAP_A) or
                           (state = E_B_SEEN) or
                           (state = E_BACKOUT) or
                           (state = E_EMERGENCY) or
                           ((state = E_ERROR) and ((sen_a = '1') or (sen_b = '1')))
                  else '0';

end architecture rtl;
