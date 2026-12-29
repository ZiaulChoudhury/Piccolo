package barrelr;
import FIFO::*;
import FIFOF::*;
import datatypes::*;
import SpecialFIFOs:: * ;
import Real::*;
import Vector::*;
#include "params.bsvh"

interface BARRELR;
        method Action put(Bit#(MEMOUT) datas);
        method ActionValue#(Bit#(MEMOUT)) get;
	method Action configure(Bit#(SHIFT) mx);
	method Action clean;
	method Bool   empty;   // no strip in flight 
endinterface

// Stage j shifts right by 2^j lanes when sh, zero-filling the top lanes.
function Vector#(REPLPADD, DataType) fn_shr (Vector#(REPLPADD, DataType) x, Integer j, Bool sh);
	Vector#(REPLPADD, DataType) y = x;
	if (sh)
		for (Integer i = 0; i < valueOf(REPLPADD); i = i + 1)
			y[i] = (i + (2 ** j) < valueOf(REPLPADD)) ? x[i + (2 ** j)] : 0;
	return y;
endfunction

(*synthesize*)
module mkBarrelR(BARRELR);

Reg#(Bit#(SHIFT))  m <- mkReg(0);
// Data rides with its valid bit so a stalled consumer cannot desync the pipe.
FIFOF#(Vector#(REPLPADD, DataType)) q[SHIFT+1];

for(Integer j=0; j<SHIFT+1; j=j+1)
	q[j] <- mkPipelineFIFOF;

for(Integer j=0; j<SHIFT; j=j+1) begin
	rule stage;
		let x = q[j].first; q[j].deq;
		q[j+1].enq(fn_shr(x, j, m[j] == 1));
	endrule
end
	
	method Action put(Bit#(MEMOUT) datas);
		q[0].enq(unpack(datas));
	endmethod	
        
	method ActionValue#(Bit#(MEMOUT)) get;
		q[SHIFT].deq;
		return pack(q[SHIFT].first);
	endmethod
	method Action configure(Bit#(SHIFT) mx);
		m <= mx;
	endmethod

	method Action clean;
		for(Integer i=0; i<SHIFT+1; i = i + 1)
			q[i].clear;
	endmethod 
	method Bool empty;
		Bool e = True;
		for(Integer i=0; i<SHIFT+1; i = i + 1)
			e = e && !q[i].notEmpty;
		return e;
	endmethod
endmodule
endpackage
