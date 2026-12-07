# Çok Katlı Otopark Kontrol Sistemi (VHDL-2008)

Tek giriş kapısı, tek çıkış kapısı ve parametrik kat/kapasite yapısına (`NUM_FLOORS = 3`, `CAPACITY_PER_FLOOR = 10`, toplam `30` araç) sahip kapalı otopark için sentezlenebilir **VHDL-2008** kontrol sistemi, kendi kendini doğrulayan testbench ortamı ve proje raporu.

## İçerik

* [`vhdl/src/`](./vhdl/src/) — Sentezlenebilir VHDL-2008 kaynak modülleri (`parking_pkg`, `sensor_debounce`, `entry_fsm`, `exit_fsm`, `floor_fsm`, `occupancy`, `floor_alloc`, `parking_top`)
* [`vhdl/tb/`](./vhdl/tb/) — Kendi kendini doğrulayan (self-checking) 6 adet testbench (`tb_sensor_debounce`, `tb_entry_fsm`, `tb_exit_fsm`, `tb_floor_fsm`, `tb_occupancy`, `tb_parking_top`)
* [`vhdl/README.md`](./vhdl/README.md) — Vivado proje kurulumu, tasarım varsayımları ve komut satırı (`xvhdl` / `xelab` / `xsim`) simülasyon rehberi
* [`Rapor.pdf`](./Rapor.pdf) — Sistem mimarisi, FSM durum diyagramları, zamanlama analizi ve Vivado `xsim` dalga şekli (waveform) sonuçlarını içeren proje raporu
