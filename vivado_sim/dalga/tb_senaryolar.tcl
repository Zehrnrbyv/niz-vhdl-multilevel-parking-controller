# tb_senaryolar: 17 uc durum senaryosu (3 kat x 10 arac)
# Yardimci: bir sinyal bulunamazsa uyari yaz ama devam et
proc w {args} { if {[catch {add_wave {*}$args} e]} { puts "UYARI: $e" } }
proc d {t} { catch {add_wave_divider $t} }
d "GENEL"
w {/tb_senaryolar/clk} {/tb_senaryolar/rst} {/tb_senaryolar/emerg} {/tb_senaryolar/clr}
d "GIRIS KAPISI"
w {/tb_senaryolar/en_a} {/tb_senaryolar/en_b} {/tb_senaryolar/uut/u_entry_fsm/state} {/tb_senaryolar/en_bar} {/tb_senaryolar/rej}
d "CIKIS KAPISI"
w {/tb_senaryolar/ex_a} {/tb_senaryolar/ex_b} {/tb_senaryolar/uut/u_exit_fsm/state} {/tb_senaryolar/ex_bar}
d "RAMPALAR (0 = Rampa 1)"
w -radix bin {/tb_senaryolar/rp_a} {/tb_senaryolar/rp_b}
w [get_objects -r -filter {NAME =~ */u_floor_fsm/state}]
d "SAYIM VE DOLULUK"
w -radix unsigned {/tb_senaryolar/total} {/tb_senaryolar/uut/floor_counts} {/tb_senaryolar/pct}
w -radix bin {/tb_senaryolar/lvl} {/tb_senaryolar/leds}
w {/tb_senaryolar/full_o}
w -radix unsigned {/tb_senaryolar/asg}
d "ALARMLAR"
w {/tb_senaryolar/sens_al} {/tb_senaryolar/yon_al}
d "S14: 1 kat x 100 kapasite"
w -radix unsigned {/tb_senaryolar/o_total} {/tb_senaryolar/o_pct}
w -radix bin {/tb_senaryolar/o_lvl} {/tb_senaryolar/o_leds}
run all
