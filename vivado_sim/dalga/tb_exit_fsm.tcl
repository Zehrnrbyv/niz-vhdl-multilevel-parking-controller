# tb_exit_fsm: cikis kapisi FSM birim testi
# Yardimci: bir sinyal bulunamazsa uyari yaz ama devam et
proc w {args} { if {[catch {add_wave {*}$args} e]} { puts "UYARI: $e" } }
proc d {t} { catch {add_wave_divider $t} }
w {/tb_exit_fsm/clk} {/tb_exit_fsm/rst}
d "GIRISLER"
w {/tb_exit_fsm/a} {/tb_exit_fsm/b} {/tb_exit_fsm/emerg} {/tb_exit_fsm/clr}
d "FSM"
w {/tb_exit_fsm/uut/state}
w -radix unsigned {/tb_exit_fsm/uut/tmr} {/tb_exit_fsm/uut/hold}
d "CIKISLAR"
w {/tb_exit_fsm/barrier} {/tb_exit_fsm/done} {/tb_exit_fsm/rev} {/tb_exit_fsm/serr} {/tb_exit_fsm/derr}
run all
