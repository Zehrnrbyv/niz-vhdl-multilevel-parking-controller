# tb_sensor_debounce: senkronizasyon ve sicrama filtresi
# Yardimci: bir sinyal bulunamazsa uyari yaz ama devam et
proc w {args} { if {[catch {add_wave {*}$args} e]} { puts "UYARI: $e" } }
proc d {t} { catch {add_wave_divider $t} }
w {/tb_sensor_debounce/clk} {/tb_sensor_debounce/rst} {/tb_sensor_debounce/raw}
w {/tb_sensor_debounce/uut}
w {/tb_sensor_debounce/clean}
run all
