# Çok Katlı Otopark Kontrol Sistemi (VHDL-2008)

Tek giriş kapısı, tek çıkış kapısı, **seri rampa** düzeni ve parametrik kat/kapasite yapısına (`NUM_FLOORS = 3`, `CAPACITY_PER_FLOOR = 10`, toplam `30` araç) sahip kapalı otopark için sentezlenebilir **VHDL-2008** kontrol sistemi, kendi kendini doğrulayan testbench ortamı ve proje raporu.

## İçerik

* [`vhdl/src/`](./vhdl/src/) — Sentezlenebilir VHDL-2008 kaynak modülleri (`parking_pkg`, `sensor_debounce`, `entry_fsm`, `exit_fsm`, `floor_fsm`, `occupancy`, `floor_alloc`, `parking_top`)
* [`vhdl/tb/`](./vhdl/tb/) — Kendi kendini doğrulayan (self-checking) 7 adet testbench (`tb_sensor_debounce`, `tb_entry_fsm`, `tb_exit_fsm`, `tb_floor_fsm`, `tb_occupancy`, `tb_parking_top`, `tb_senaryolar`)
* [`vhdl/README.md`](./vhdl/README.md) — Tasarım kararları, arayüz, Vivado proje kurulumu ve komut satırı (Vivado `xsim` / GHDL) simülasyon rehberi
* [`Rapor.pdf`](./Rapor.pdf) — Proje raporu. **Not:** Rapordaki FSM diyagramları ve dalga şekilleri tasarımın önceki sürümüne aittir; güncel durum isimleri `vhdl/README.md` içindedir.
* [`Proje_Inceleme_Raporu.docx`](./Proje_Inceleme_Raporu.docx) — Projenin ayrıntılı inceleme ve savunma hazırlık belgesi

## Öne Çıkan Davranışlar

* Bariyer, araç bariyer altındayken (FSM bekleme durumunda değilken) kapanmaz; kapanma gecikmesi yalnızca boşta sayar.
* Bariyer altındaki boşlukta zaman aşımı olursa alarm verilir, bariyer açık kalır; FSM'i beklemeye `alarm_clr` döndürür.
* Acil durum (2-FF ile senkronlanır) yalnızca bariyerleri açık tutar; yön algılama ve sayım devam eder (kapasite aşılabilir, seviye %100'de kalır).
* Ters yön normal durumda engellenir ve `yon_alarm` üretir; acil durumda alarmsız olarak yönüne göre sayılır.
* `sensor_alarm` ve `yon_alarm` ayrı çıkışlardır ve sayaçları bozmadan `alarm_clr` ile temizlenir.
* Doluluk seviyesi bölücü kullanmadan karşılaştırmayla, yüzde ise derleme anında hesaplanan sabit tablodan üretilir; seviye ayrıca 4 LED'lik çubuk olarak verilir.
