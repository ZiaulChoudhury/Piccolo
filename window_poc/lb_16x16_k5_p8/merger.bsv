package merger;
import FixedPoint::*;
import FIFO::*;
import FIFOF::*;
import datatypes::*;
import SpecialFIFOs::*;
import Real::*;
import Vector::*;
import BRAMFIFO::*;
import barrelr::*;
#include "params.bsvh"

interface Merge;
method Action put(Bit#(MEMOUT) datas);
method ActionValue#(Vector#(REPL, Bit#(OutBits))) get_beat;
method Action configure(UInt#(6) a, UInt#(4) i, Bit#(8) m, Bit#(4) bx, Bit#(SHIFT) br, UInt#(16) wx);
method Bit#(32) busy_cycles;
method Bit#(32) idle_cycles;
method Bit#(32) put_count;
method Bit#(32) win_count;
method Action   clear_perf;
method Action   freeze_perf;
method Action   clear_state;
method Bool     drained;     // no column or beat in flight
endinterface

(*synthesize*)
module mkMerge(Merge);
Reg#(UInt#(6))   kernel   <- mkReg(0);
Reg#(Bit#(8))    mx       <- mkReg(0);
Reg#(UInt#(4))   iter     <- mkReg(0);
Reg#(UInt#(16))  cx       <- mkReg(0);
Reg#(UInt#(16))  width    <- mkReg(32);
Reg#(UInt#(16))  count    <- mkReg(0);

Reg#(Bool)       rg_configured <- mkReg(False);
Reg#(Bool)       rg_perf_enable <- mkReg(True);
Reg#(Bit#(32))   rg_busy       <- mkReg(0);
Reg#(Bit#(32))   rg_idle       <- mkReg(0);
Reg#(Bit#(32))   rg_puts       <- mkReg(0);
Reg#(Bit#(32))   rg_wins       <- mkReg(0);
// One wire per pipeline rule: a shared PulseWire serializes the stages.
PulseWire pw_active[5];
for (Integer i = 0; i < 5; i = i + 1)
    pw_active[i] <- mkPulseWire;
Bool any_active = pw_active[0] || pw_active[1] || pw_active[2] || pw_active[3] || pw_active[4];

BARRELR barrel_shift <- mkBarrelR;

Reg#(Bit#(OutBits)) coax[REPL];
for(int i=0; i<REPL; i = i + 1)
    coax[i] <- mkReg(0);

// Small streaming FIFO: DRAIN_AFTER is not in the suite, so a full frame
// of merge beats never has to sit here. Depth 16 backpressures through
// mkLine to win.start; never exceed 32.
FIFOF#(Vector#(REPL, Bit#(OutBits))) winQ <- mkSizedFIFOF(16);

// Pipeline stages carry their data with the valid bit (stall-safe).
FIFOF#(Bit#(MEMOUT))                       q0 <- mkPipelineFIFOF;
FIFOF#(Vector#(REPLPADD, DataType))        q1 <- mkPipelineFIFOF;
FIFOF#(Vector#(REPL, Bit#(BWIDTH4))) qK <- mkPipelineFIFOF;

rule _activate2;
    let l1 = q1.first; q1.deq;
    Vector#(REPL, Bit#(BWIDTH4)) lk = newVector;
    for(int i=0;i< REPL; i = i + 1) begin
        Vector#(5, Bit#(B)) x = newVector;
        x[0] = l1[i+0];
        x[1] = l1[i+1];
        x[2] = l1[i+2];
        x[3] = l1[i+3];
        x[4] = l1[i+4];
        lk[i] = pack(x);
    end
    qK.enq(lk);
    pw_active[0].send;
endrule

// Split fill vs emit so -aggressive-conditions cannot update coax/count
// while dropping winQ.enq (128x128 P=8 scalar column slip at first fill).
rule _activate11_fill (count < extend(iter) && winQ.notFull);
    let lk = qK.first; qK.deq;
    if (cx == width-1) begin
        cx <= 0;
        count <= 0;
    end
    else begin
        cx <= cx + 1;
        count <= count + 1;
    end
    for(int i=0; i<REPL; i = i + 1) begin
        Bit#(OutBits) z = (coax[i] << (5 * B));
        Bit#(OutBits) y = z | zeroExtend(lk[i]);
        coax[i] <= y;
    end
    pw_active[1].send;
endrule

rule _activate11_emit (count >= extend(iter));
    let lk = qK.first; qK.deq;
    if (cx == width-1) begin
        cx <= 0;
        count <= 0;
    end
    else begin
        cx <= cx + 1;
        count <= count + 1;
    end
    Vector#(REPL, Bit#(OutBits)) beat = newVector;
    for(int i=0; i<REPL; i = i + 1) begin
        Bit#(OutBits) z = (coax[i] << (5 * B));
        Bit#(OutBits) y = z | zeroExtend(lk[i]);
        coax[i] <= y;
        beat[i] = y;
    end
    winQ.enq(beat);
    pw_active[2].send;
endrule

rule _Load2;
    let d = q0.first; q0.deq;
    q1.enq(unpack(d));
    pw_active[3].send;
endrule

rule _Load;
    let d <- barrel_shift.get;
    q0.enq(d);
    pw_active[4].send;
endrule

rule rl_perf_count (rg_configured && rg_perf_enable);
    if (any_active)
        rg_busy <= rg_busy + 1;
    else
        rg_idle <= rg_idle + 1;
endrule

method Action put(Bit#(MEMOUT) datas);
    barrel_shift.put((datas));
    rg_puts <= rg_puts + 1;
endmethod

method Action configure(UInt#(6) a, UInt#(4) i, Bit#(8) m, Bit#(4) bx, Bit#(SHIFT) br, UInt#(16) wx);
    kernel  <= a;
    iter    <= i;
    mx      <= m;
    width   <= wx;
    barrel_shift.configure(br);
    rg_configured <= True;
endmethod

method ActionValue#(Vector#(REPL, Bit#(OutBits))) get_beat;
    let v = winQ.first;
    winQ.deq;
    rg_wins <= rg_wins + 1;
    return v;
endmethod

method Bit#(32) busy_cycles = rg_busy;
method Bit#(32) idle_cycles = rg_idle;
method Bit#(32) put_count = rg_puts;
method Bit#(32) win_count = rg_wins;
method Action clear_perf;
    rg_busy <= 0; rg_idle <= 0; rg_puts <= 0; rg_wins <= 0;
    rg_perf_enable <= True;
endmethod
method Action freeze_perf;
    rg_perf_enable <= False;
endmethod

method Action clear_state;
    count <= 0;
    cx    <= 0;
    for (int i = 0; i < REPL; i = i + 1)
        coax[i] <= 0;
    q0.clear; q1.clear; qK.clear;
    winQ.clear;
    barrel_shift.clean;
    rg_configured <= False;
endmethod

method Bool drained = barrel_shift.empty && !q0.notEmpty && !q1.notEmpty &&
                      !qK.notEmpty && !winQ.notEmpty;

endmodule
endpackage
