# Çok Katlı Otopark Kontrol Sistemi (VHDL / Vivado)

Tek giriş kapısı, tek çıkış kapısı ve parametrik kat/kapasite yapısına sahip kapalı otopark için sentezlenebilir VHDL-2008 kontrol sistemi ve doğrulama ortamı.

## Klasör Yapısı

```text
vhdl/
├── src/                        # Sentezlenebilir VHDL-2008 tasarım kaynakları
│   ├── parking_pkg.vhd         # Ortak sabitler, tipler (floor_cnt_array), yardımcı fonksiyonlar
│   ├── sensor_debounce.vhd     # 2-FF senkronizasyon + sıçrama (debounce) filtresi
│   ├── entry_fsm.vhd           # Giriş kapısı FSM (yön algılama, bariyer, dolu reddi, alarm, acil durum)
│   ├── exit_fsm.vhd            # Çıkış kapısı FSM (yön algılama, bariyer, alarm, acil durum)
│   ├── floor_fsm.vhd           # Kat rampa geçiş FSM (iki yönlü tamamlanmış geçiş sayımı, alarm)
│   ├── occupancy.vhd           # Toplam/kat bazlı araç sayımı, % doluluk ve 4 seviye hesabı
│   ├── floor_alloc.vhd         # En boş kat seçici (eşitlikte numarası küçük kat)
│   └── parking_top.vhd         # Üst modül (tüm alt modüller + transit kat rezervasyon yönetimi)
├── tb/                         # Kendi kendini kontrol eden (self-checking) testbench'ler
│   ├── tb_sensor_debounce.vhd  # Sıçrama filtreleme ve asenkron reset testleri
│   ├── tb_entry_fsm.vhd        # Giriş FSM tüm durum ve hata/zaman aşımı senaryoları
│   ├── tb_exit_fsm.vhd         # Çıkış FSM tüm durum ve hata/zaman aşımı senaryoları
│   ├── tb_floor_fsm.vhd        # Kat geçiş FSM iki yönlü overlap/gap/geri çekilme/alarm senaryoları
│   ├── tb_occupancy.vhd        # Doluluk yüzdesi, 4 seviye sınırları ve kat atama testleri
│   └── tb_parking_top.vhd      # 3 kat x 10 araç sistem seviyesi uçtan uca doğrulama
└── build/                      # Vivado xvhdl / xelab / xsim derleme ve simülasyon çıktıları
```

## Tasarım Parametreleri ve Varsayımlar

| Öğe | Değer / Varsayım |
|---|---|
| Hedef Dil | VHDL-2008 |
| Sistem Saati (`clk`) | `100 MHz` ($T_{clk} = 10\text{ ns}$) |
| Reset (`rst`) | Asenkron, aktif-HIGH (`'1'` = sıfırlama) |
| Sensörler (`*_raw`) | Aktif-HIGH (`'1'` = araç algılandı, `'0'` = boş) |
| Bariyer Çıkışları | `'1'` = bariyer açık, `'0'` = bariyer kapalı |
| Varsayılan Boyut | `NUM_FLOORS = 3`, `CAPACITY_PER_FLOOR = 10` (Toplam `30` araç) |
| Sıçrama Filtresi | `DEBOUNCE_CYCLES = 1000` (`100 MHz`'de $10\ \mu\text{s}$) + `2` FF senkronizasyon |
| Hata Zaman Aşımı | `ERROR_TIMEOUT = 500_000_000` (`100 MHz`'de $5\text{ s}$) |
| Boşluk Zaman Aşımı | `GAP_TIMEOUT = 200_000_000` (`100 MHz`'de $2\text{ s}$) |
| Sayaç Genişliği | `8` bit (`0..255`, `parking_pkg.CNT_W`) |

> Fiziksel donanımda aktif-LOW sensör kullanılması durumunda üst katman girişinde tek bir `not` kapısı eklenmesi yeterlidir; iç modüller değişmez.

## Vivado GUI ile Proje Oluşturma

1. **Vivado → Create Project** menüsünden proje adını `parking_ctrl` seçin (**RTL Project**).
2. **Add Design Sources** adımında `vhdl/src/` altındaki 8 `.vhd` dosyasının tamamını ekleyin.
3. **Settings → General → Target language = VHDL** yapın ve tüm kaynak dosyaların türünü **VHDL 2008** olarak işaretleyin.
4. Design Sources altında üst modül (**Top**) olarak `parking_top` birimini seçin.
5. **Add Simulation Sources** adımında `vhdl/tb/` altındaki 6 testbench dosyasını ekleyin; simüle etmek istediğiniz testbench'i **Set as Top** yaparak **Run Behavioral Simulation** çalıştırın.

## Komut Satırından Derleme ve Simülasyon (Vivado `xvhdl` / `xelab` / `xsim`)

```powershell
cd vhdl/build
$vivado = "C:/Xilinx/Vivado/2022.2/bin"

# 1) Tüm kaynak ve testbench dosyalarını VHDL-2008 ile analiz et
& "$vivado/xvhdl.bat" --2008 ../src/parking_pkg.vhd ../src/sensor_debounce.vhd `
  ../src/entry_fsm.vhd ../src/exit_fsm.vhd ../src/floor_fsm.vhd `
  ../src/occupancy.vhd ../src/floor_alloc.vhd ../src/parking_top.vhd `
  ../tb/tb_sensor_debounce.vhd ../tb/tb_entry_fsm.vhd ../tb/tb_exit_fsm.vhd `
  ../tb/tb_floor_fsm.vhd ../tb/tb_occupancy.vhd ../tb/tb_parking_top.vhd

# 2) Üst modül testbench'ini detaylandır ve koştur
& "$vivado/xelab.bat" tb_parking_top -s sim_tb_parking_top
& "$vivado/xsim.bat" sim_tb_parking_top -R
```
