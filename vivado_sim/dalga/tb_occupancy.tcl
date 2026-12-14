# tb_occupancy: sayim, doluluk ve en bos kat onerisi
# Yardimci: bir sinyal bulunamazsa uyari yaz ama devam et
proc w {args} { if {[catch {add_wave {*}$args} e]} { puts "UYARI: $e" } }
proc d {t} { catch {add_wave_divider $t} }
w {/tb_occupancy/clk} {/tb_occupancy/rst}
d "SAYIM KAYNAKLARI"
w {/tb_occupancy/e_in} {/tb_occupancy/x_in} {/tb_occupancy/e_out} {/tb_occupancy/x_out}
w -radix bin {/tb_occupancy/r_up} {/tb_occupancy/r_dn}
d "SONUCLAR"
w -radix unsigned {/tb_occupancy/total} {/tb_occupancy/fcounts} {/tb_occupancy/pct}
w -radix bin {/tb_occupancy/lvl} {/tb_occupancy/leds}
w {/tb_occupancy/full} {/tb_occupancy/cerr}
w -radix unsigned {/tb_occupancy/best}
w {/tb_occupancy/found}
run all
