import re
p='/tmp/thr/window_poc/TbLineMerge.bsv'; s=open(p).read()
a='rule rl_drive (rg_cfg && (rg_nin < fromInteger (NIN)) && px.put_ready);'
assert s.count(a)==1
s=s.replace(a,'Reg #(UInt #(8)) rg_gap <- mkReg (0);\n   rule rl_gap; rg_gap <= (rg_gap == FEED - 1) ? 0 : rg_gap + 1; endrule\n   rule rl_drive (rg_cfg && (rg_nin < fromInteger (NIN)) && px.put_ready && rg_gap == 0);')
s=s.replace('fromInteger (NIN * 16 + 4096)','fromInteger (NIN * 64 + 4096)')
open(p,'w').write(s)
