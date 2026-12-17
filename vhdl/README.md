# Çok Katlı Otopark Kontrol Sistemi (VHDL / Vivado)

Tek giriş kapısı, tek çıkış kapısı, seri rampa düzeni ve parametrik kat/kapasite yapısına sahip kapalı otopark için sentezlenebilir VHDL-2008 kontrol sistemi ve doğrulama ortamı.

## Klasör Yapısı

```text
vhdl/
├── src/                        # Sentezlenebilir VHDL-2008 tasarım kaynakları
│   ├── parking_pkg.vhd         # Ortak sabitler, tipler, % tablosu ve LED fonksiyonları
│   ├── sensor_debounce.vhd     # 2-FF senkronizasyon + sıçrama (debounce) filtresi
│   ├── entry_fsm.vhd           # Giriş kapısı FSM (yön, bariyer + kapanma gecikmesi, dolu reddi, ters yön, acil durum)
│   ├── exit_fsm.vhd            # Çıkış kapısı FSM (yön, bariyer + kapanma gecikmesi, ters yön, acil durum)
│   ├── floor_fsm.vhd           # Rampa geçiş FSM (yalnızca yukarı/aşağı bilgisi üretir)
│   ├── occupancy.vhd           # Toplam (4 kaynak) ve seri düzen kat sayımı, %, seviye, LED
│   ├── floor_alloc.vhd         # En boş kat önerisi (eşitlikte numarası küçük kat)
│   └── parking_top.vhd         # Üst modül (bağlantılar + sensor_alarm / yon_alarm register'ları)
└── tb/                         # Kendi kendini kontrol eden (self-checking) testbench'ler
    ├── tb_sensor_debounce.vhd  # Sıçrama filtreleme ve asenkron reset
    ├── tb_entry_fsm.vhd        # Giriş FSM birim testleri (12 birim testi, 8b dahil)
    ├── tb_exit_fsm.vhd         # Çıkış FSM birim testleri (9 birim testi)
    ├── tb_floor_fsm.vhd        # Rampa FSM birim testleri (10 birim testi)
    ├── tb_occupancy.vhd        # Sayım, toplama, sınırlar, %, seviye, LED, kat önerisi
    ├── tb_parking_top.vhd      # 3 kat x 10 araç uçtan uca doldurma / red / acil durum
    └── tb_senaryolar.vhd       # 17 uç durum senaryosu (S01..S17)
```

## Tasarım Parametreleri ve Varsayımlar

| Öğe | Değer / Varsayım |
|---|---|
| Hedef Dil | VHDL-2008 |
| Sistem Saati (`clk`) | `100 MHz` ($T_{clk} = 10\text{ ns}$) |
| Reset (`rst`) | Asenkron, aktif-HIGH. Sayaçları ve alarmları sıfırlar. |
| Sensörler (`*_raw`) | Aktif-HIGH (`'1'` = araç algılandı) |
| Bariyer Çıkışları | `'1'` = bariyer açık, `'0'` = bariyer kapalı |
| Varsayılan Boyut | `NUM_FLOORS = 3`, `CAPACITY_PER_FLOOR = 10` (Toplam `30` araç) |
| Sıçrama Filtresi | `DEBOUNCE_CYCLES = 1000` (`100 MHz`'de $10\ \mu\text{s}$) + `2` FF senkronizasyon (`alarm_clr` butonu da filtrelenir) |
| Hata Zaman Aşımı | `ERROR_TIMEOUT = 500_000_000` ($5\text{ s}$): sensör dolu bir ara durumda kalma sınırı |
| Boşluk Zaman Aşımı | `GAP_TIMEOUT = 200_000_000` ($2\text{ s}$): sensörler arası boşlukta kalma sınırı |
| Kapanma Gecikmesi | `CLOSE_DELAY = 100_000_000` ($1\text{ s}$): yalnızca FSM boştayken sayar |
| Sayaç Genişliği | `8` bit (`0..255`, `CNT_MAX`); acilde kapasite aşılabilir, `255`'te doygunluk + `sensor_alarm` |
| Rampa Düzeni | Seri: Giriş → Rampa1 → Kat1 → Rampa2 → Kat2 → Rampa3 → Kat3. `ramp_a` alt, `ramp_b` üst sensör. |

> Fiziksel donanımda aktif-LOW sensör kullanılması durumunda üst katman girişinde tek bir `not` kapısı eklenmesi yeterlidir; iç modüller değişmez.

## Davranış Özeti

* **Bariyer altı:** Ayrı sensör yoktur. FSM bekleme durumunda değilse araç bariyer altında kabul edilir ve bariyer kapanmaz. İstisnalar: `E_REJECT` (araç bariyerin önünde) ve normal durumdaki ters yön durumları.
* **Zaman aşımı:** Sensörlü bir ara durumda süre aşılırsa `sensor_alarm`; yarım geçiş sayılmaz, FSM sensörler boşalınca beklemeye döner.
* **Boşlukta (bariyer altında) zaman aşımı:** `sensor_alarm` verilir ama FSM boşluk durumunda kalır ve bariyer açık kalır. Araç B'ye ilerlerse geçiş normal sayılır; FSM'i beklemeye yalnızca `alarm_clr` döndürür. İki sensörle ilerleyen ve geri giden araç ayırt edilemez; güvenlik için belirsiz durumda bariyer açık kalır ve alarm verilir.
* **Acil durum:** 2 flip-flop ile senkronlanır (debounce yok). Yalnızca bariyerleri açık tutar; FSM'ler sayıma devam eder; dolu otoparka giriş engellenmez.
* **Ters yön:** Normalde bariyer açılmaz, sayılmaz, `yon_alarm`. Acilde alarm yok; çıkış kapısından giren `+1`, giriş kapısından çıkan `-1`.
* **Alarmlar:** `sensor_alarm` (arıza: zaman aşımı, iki sensör aynı anda, sayaç alt/üst sınır) ve `yon_alarm` (sürücü hatası). İkisi de `alarm_clr` ile temizlenir; sayaçlar korunur.
* **Sayım:** Aynı clock'ta bir sayaca gelen tüm değişiklikler toplanır (`+1-1 = 0`) ve tek seferde yazılır. Sayaçlar `0`'ın altına inmez (`sensor_alarm`).
* **Doluluk:** Seviye `toplam*100` ile `eşik*kapasite` karşılaştırılarak bulunur (`00`: %0-49, `01`: %50-79, `10`: %80-99, `11`: %100). Yüzde, derleme anında hesaplanan sabit tablodan okunur. `level_leds`: `1000`, `1100`, `1110`, `1111`.
* **Kat ataması:** Rezervasyon yoktur; `assigned_floor` o anki sayılara göre en boş katı önerir (eşitlikte küçük numara, `0` = Kat 1).
* **Arka arkaya araçlar:** 1. araç B'deyken A önce boşalıp yeniden dolarsa ikinci araç kabul edilir ve iki araç ayrı sayılır. **Sınır:** Araçlar tampon tampona geçip A hiç boşalmazsa iki sensörle ayırt edilemez.

## FSM Durum İsimleri

| FSM | Durumlar |
|---|---|
| `entry_fsm` (15) | `E_INIT`, `E_IDLE`, `E_A_SEEN`, `E_GAP_A`, `E_B_SEEN`, `E_B_ONLY`, `E_B_NEXT`, `E_BACKOUT`, `E_REJECT`, `E_REV_B`, `E_REV_GAP`, `E_REV_A`, `E_REV_BACKOUT`, `E_WAIT_CLEAR`, `E_REV_WAIT` |
| `exit_fsm` (14) | `X_INIT`, `X_IDLE`, `X_A_SEEN`, `X_GAP_A`, `X_B_SEEN`, `X_B_ONLY`, `X_B_NEXT`, `X_BACKOUT`, `X_REV_B`, `X_REV_GAP`, `X_REV_A`, `X_REV_BACKOUT`, `X_WAIT_CLEAR`, `X_REV_WAIT` |
| `floor_fsm` (15) | `F_INIT`, `F_IDLE`, `F_UP_A`, `F_UP_GAP`, `F_UP_B`, `F_UP_B_ONLY`, `F_UP_B_NEXT`, `F_UP_BACKOUT`, `F_DN_B`, `F_DN_GAP`, `F_DN_A`, `F_DN_A_ONLY`, `F_DN_A_NEXT`, `F_DN_BACKOUT`, `F_WAIT_CLEAR` |

## Vivado GUI ile Proje Oluşturma

1. **Vivado → Create Project** menüsünden proje adını `parking_ctrl` seçin (**RTL Project**).
2. **Add Design Sources** adımında `vhdl/src/` altındaki 8 `.vhd` dosyasının tamamını ekleyin.
3. **Settings → General → Target language = VHDL** yapın ve tüm kaynak dosyaların türünü **VHDL 2008** olarak işaretleyin.
4. Design Sources altında üst modül (**Top**) olarak `parking_top` birimini seçin.
5. **Add Simulation Sources** adımında `vhdl/tb/` altındaki 7 testbench dosyasını ekleyin; simüle etmek istediğiniz testbench'i **Set as Top** yaparak **Run Behavioral Simulation** çalıştırın.

## Komut Satırından Derleme ve Simülasyon

### Vivado (`xvhdl` / `xelab` / `xsim`)

```powershell
mkdir vhdl/build -Force; cd vhdl/build      # build klasörü depoda yoktur, oluşturulur
$vivado = "C:/Xilinx/Vivado/2022.2/bin"

& "$vivado/xvhdl.bat" --2008 ../src/parking_pkg.vhd ../src/sensor_debounce.vhd `
  ../src/entry_fsm.vhd ../src/exit_fsm.vhd ../src/floor_fsm.vhd `
  ../src/occupancy.vhd ../src/floor_alloc.vhd ../src/parking_top.vhd `
  ../tb/tb_sensor_debounce.vhd ../tb/tb_entry_fsm.vhd ../tb/tb_exit_fsm.vhd `
  ../tb/tb_floor_fsm.vhd ../tb/tb_occupancy.vhd ../tb/tb_parking_top.vhd `
  ../tb/tb_senaryolar.vhd

& "$vivado/xelab.bat" tb_senaryolar -s sim_tb_senaryolar
& "$vivado/xsim.bat" sim_tb_senaryolar -R
```

### GHDL (açık kaynak)

```bash
mkdir -p vhdl/build && cd vhdl/build
for f in parking_pkg sensor_debounce entry_fsm exit_fsm floor_fsm occupancy floor_alloc parking_top; do
  ghdl -a --std=08 ../src/$f.vhd; done
for t in tb_sensor_debounce tb_entry_fsm tb_exit_fsm tb_floor_fsm tb_occupancy tb_parking_top tb_senaryolar; do
  ghdl -a --std=08 ../tb/$t.vhd && ghdl --elab-run --std=08 $t --vcd=$t.vcd; done
```

Her testbench sonunda `... TAMAMLANDI` notu basılır; öncesinde `assertion error` satırı yoksa test başarılıdır.
