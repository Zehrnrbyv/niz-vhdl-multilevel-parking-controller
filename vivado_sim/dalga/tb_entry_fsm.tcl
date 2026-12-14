# tb_entry_fsm: giris kapisi FSM birim testi
# Yardimci: bir sinyal bulunamazsa uyari yaz ama devam et
proc w {args} { if {[catch {add_wave {*}$args} e]} { puts "UYARI: $e" } }
proc d {t} { catch {add_wave_divider $t} }
w {/tb_entry_fsm/clk} {/tb_entry_fsm/rst}
d "GIRISLER"
w {/tb_entry_fsm/a} {/tb_entry_fsm/b} {/tb_entry_fsm/full_i} {/tb_entry_fsm/emerg} {/tb_entry_fsm/clr}
d "FSM"
w {/tb_entry_fsm/uut/state}
w -radix unsigned {/tb_entry_fsm/uut/tmr} {/tb_entry_fsm/uut/hold}
d "CIKISLAR"
w {/tb_entry_fsm/barrier} {/tb_entry_fsm/done} {/tb_entry_fsm/rev} {/tb_entry_fsm/rej} {/tb_entry_fsm/serr} {/tb_entry_fsm/derr}
run all
