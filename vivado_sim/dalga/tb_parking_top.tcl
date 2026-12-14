# tb_parking_top: uctan uca sistem testi (3 kat x 10 arac)
# Yardimci: bir sinyal bulunamazsa uyari yaz ama devam et
proc w {args} { if {[catch {add_wave {*}$args} e]} { puts "UYARI: $e" } }
proc d {t} { catch {add_wave_divider $t} }
d "GENEL"
w {/tb_parking_top/clk} {/tb_parking_top/rst} {/tb_parking_top/emergency} {/tb_parking_top/alarm_clr}
d "GIRIS KAPISI"
w {/tb_parking_top/entry_a_raw} {/tb_parking_top/entry_b_raw} {/tb_parking_top/uut/u_entry_fsm/state} {/tb_parking_top/entry_barrier} {/tb_parking_top/entry_reject}
d "CIKIS KAPISI"
w {/tb_parking_top/exit_a_raw} {/tb_parking_top/exit_b_raw} {/tb_parking_top/uut/u_exit_fsm/state} {/tb_parking_top/exit_barrier}
d "RAMPALAR (0 = Rampa 1)"
w -radix bin {/tb_parking_top/ramp_a_raw} {/tb_parking_top/ramp_b_raw}
d "SAYIM VE DOLULUK"
w -radix unsigned {/tb_parking_top/total_count} {/tb_parking_top/floor_counts} {/tb_parking_top/occupancy_pct}
w -radix bin {/tb_parking_top/occupancy_level} {/tb_parking_top/level_leds}
w {/tb_parking_top/full}
w -radix unsigned {/tb_parking_top/assigned_floor}
d "ALARMLAR"
w {/tb_parking_top/sensor_alarm} {/tb_parking_top/yon_alarm}
run all
