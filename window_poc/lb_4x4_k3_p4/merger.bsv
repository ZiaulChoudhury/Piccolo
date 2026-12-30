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
// Accel-side performance counters (Part II / Piccolo feed study)
method Bit#(32) busy_cycles;
method Bit#(32) idle_cycles;
method Bit#(32) put_count;
method Bit#(32) win_count;   // get_0 consumptions (window groups)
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

Reg#(Bit#(MEMOUT))  _L0  <- mkReg(0);
Reg#(Bit#(MEMOUT))  out  <- mkReg(0);

Reg#(Bool)       rg_configured <- mkReg(False);
Reg#(Bool)       rg_perf_enable <- mkReg(True);
Reg#(Bit#(32))   rg_busy       <- mkReg(0);
Reg#(Bit#(32))   rg_idle       <- mkReg(0);
Reg#(Bit#(32))   rg_puts       <- mkReg(0);
Reg#(Bit#(32))   rg_wins       <- mkReg(0);
// One wire per pipeline rule: a shared PulseWire serializes the stages.
PulseWire pw_active[4];
for (Integer i = 0; i < 4; i = i + 1)
    pw_active[i] <- mkPulseWire;
Bool any_active = pw_active[0] || pw_active[1] || pw_active[2] || pw_active[3];

Reg#(int) _clk <- mkReg(0);
BARRELR barrel_shift <- mkBarrelR;

rule inCLK;
    _clk <= _clk + 1;
endrule

Reg#(Bit#(BWIDTH0))  _L1[REPLPADD];
Reg#(Bit#(BWIDTH1))  _L2[REPLPADD];
Reg#(Bit#(BWIDTH2))  _L3[REPLPADD];

Reg#(Bit#(OutBits)) coax[REPL];
Reg#(Bit#(4))   b <- mkReg(0);
for(int i=0; i<REPL; i = i + 1) begin
    coax[i] <- mkReg(0);
end

Reg#(UInt#(16)) row_counter <- mkReg(2);
Reg#(UInt#(16)) col_counter <- mkReg(0);
for(int i=0;i<REPLPADD;i=i+1) begin
    _L1[i] <- mkReg(0);
    _L2[i] <- mkReg(0);
    _L3[i] <- mkReg(0);
end

FIFOF#(Bit#(1)) p0 <- mkPipelineFIFOF;
FIFOF#(Bit#(1)) p1 <- mkPipelineFIFOF;
FIFOF#(Bit#(1)) p2 <- mkPipelineFIFOF;
FIFOF#(Bit#(1)) p3 <- mkPipelineFIFOF;
FIFOF#(Bit#(1)) p4 <- mkPipelineFIFOF;
FIFOF#(Bit#(1)) p5 <- mkPipelineFIFOF;
FIFOF#(Bit#(1)) p6 <- mkPipelineFIFOF;
FIFOF#(Bit#(1)) p7 <- mkPipelineFIFOF;
FIFOF#(Bit#(1)) p8 <- mkPipelineFIFOF;
FIFOF#(Bit#(1)) p9 <- mkPipelineFIFOF;
FIFOF#(Bit#(1)) pxx[REPL];
for(int i = 0; i < REPL; i = i + 1)
    pxx[i] <- mkPipelineFIFOF;

rule _Q1;
    for(int i=0;i< REPL; i = i + 1) begin
        Vector#(3, Bit#(B)) x = newVector;
        x[0] = _L1[i+0];
        x[1] = _L1[i+1];
        x[2] = _L1[i+2];
        _L3[i] <= unpack(pack(x));
    end
endrule
rule _activate2;
    p1.deq;
    p3.enq(1);
    pw_active[0].send;
endrule

rule _activate11;
    p3.deq;
    if (cx == width-1) begin
        cx <= 0;
        count <= 0;
    end
    else begin
        cx <= cx + 1;
        count <= count + 1;
    end
    if(count >= extend(iter)) begin
        pxx[0].enq(1);
        pxx[1].enq(1);
    end

    for(int i=0; i<REPL; i = i + 1) begin
        UInt#(256) a = zeroExtend(kernel);
        Bit#(OutBits) z = (coax[i] << (3 * B));
        Bit#(OutBits) y = z | zeroExtend(_L3[i]);
        coax[i] <= y;
    end
    pw_active[1].send;
endrule

rule _Load2;
    p0.deq;
    p1.enq(1);
    Vector#(REPLPADD, DataType) x = unpack(_L0);
    for(int i=0; i<REPLPADD; i=i+1)
        _L1[i] <= x[i];
    pw_active[2].send;
endrule

rule _Load;
    let d <- barrel_shift.get;
    _L0 <= (d);
    p0.enq(1);
    pw_active[3].send;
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
    pxx[0].deq;
    pxx[1].deq;
    rg_wins <= rg_wins + 1;
    Vector#(REPL, Bit#(OutBits)) v = newVector;
    for (int i = 0; i < REPL; i = i + 1)
	v[i] = coax[i];
    return v;
endmethod

method Bit#(32) busy_cycles = rg_busy;
method Bit#(32) idle_cycles = rg_idle;
method Bit#(32) put_count = rg_puts;
method Bit#(32) win_count = rg_wins;
method Action clear_perf;
    rg_busy <= 0;
    rg_idle <= 0;
    rg_puts <= 0;
    rg_wins <= 0;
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
    p0.clear; p1.clear; p2.clear; p3.clear; p4.clear;
    p5.clear; p6.clear; p7.clear; p8.clear; p9.clear;
    for (int i = 0; i < REPL; i = i + 1)
	pxx[i].clear;
    barrel_shift.clean;
    rg_configured <= False;
endmethod

method Bool drained = barrel_shift.empty && !p0.notEmpty && !p1.notEmpty &&
                      !p3.notEmpty && !pxx[0].notEmpty;

endmodule
endpackage
