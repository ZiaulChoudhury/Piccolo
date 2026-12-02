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
endinterface

(*synthesize*)
module mkBarrelR(BARRELR);

Reg#(DataType) s[SHIFT+1][REPLPADD];
Reg#(Bit#(SHIFT))  m <- mkReg(0);
FIFOF#(Bit#(1)) p[SHIFT+1];

for(int j=0; j<SHIFT+1; j=j+1) begin
for(int i =0; i<REPLPADD; i = i + 1)
		s[j][i] <- mkReg(0);
		p[j] <- mkPipelineFIFOF;
end

        for(int j=0;j<SHIFT; j = j + 1 ) begin	
	rule _Q_shift (m[j] == 1);
	     for(int i = 1; i <= (1<<j) && i < REPLPADD; i = i + 1)
			s[j+1][REPLPADD-i] <= 0;
	     for(int i=0; i < REPLPADD-(1<<j); i = i + 1) 
			s[j+1][i] <= s[j][i+(1<<j)];
	endrule
	
	rule _Q_no_shift (m[j] == 0);
		for(int i=0; i < REPLPADD; i = i + 1) 
			s[j+1][i] <= s[j][i];
	endrule
	
	rule act;
		p[j].deq;
		p[j+1].enq(1);
	endrule
	
	end
	
	method Action put(Bit#(MEMOUT) datas);
		Vector#(REPLPADD,DataType) x = unpack(datas);
		for(int i=0; i<REPLPADD; i = i + 1)
			s[0][i] <= x[i];
		p[0].enq(1);
	endmethod	
        
	method ActionValue#(Bit#(MEMOUT)) get;
		p[SHIFT].deq;
		Vector#(REPLPADD,DataType) x = newVector;
		for(int i=0; i<REPLPADD; i = i + 1)
			x[i] = s[SHIFT][i];
		return pack(x);
	endmethod
	method Action configure(Bit#(SHIFT) mx);
		m <= mx;
	endmethod

	method Action clean;
		for(int i=0; i<SHIFT+1; i = i + 1)
			p[i].clear;
	endmethod 
endmodule
endpackage
