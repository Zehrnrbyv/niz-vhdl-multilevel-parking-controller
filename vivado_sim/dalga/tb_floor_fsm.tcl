# tb_floor_fsm: rampa (kat gecis) FSM birim testi
# Yardimci: bir sinyal bulunamazsa uyari yaz ama devam et
proc w {args} { if {[catch {add_wave {*}$args} e]} { puts "UYARI: $e" } }
proc d {t} { catch {add_wave_divider $t} }
w {/tb_floor_fsm/clk} {/tb_floor_fsm/rst}
d "GIRISLER (a = alt sensor, b = ust sensor)"
w {/tb_floor_fsm/a} {/tb_floor_fsm/b} {/tb_floor_fsm/clr}
d "FSM"
w {/tb_floor_fsm/uut/state}
w -radix unsigned {/tb_floor_fsm/uut/tmr}
d "CIKISLAR"
w {/tb_floor_fsm/up} {/tb_floor_fsm/dn} {/tb_floor_fsm/serr}
run all
