package testLine;
import FixedPoint::*;
import SpecialFIFOs::*;
import Vector::*;
import FIFO::*;
import FIFOF::*;
import datatypes::*;
import linebuffer::*;
import merger::*;
#include "params.bsvh"

import "BDPI" function Action fill_image();
import "BDPI" function Int#(32) initial_load(Int#(32) r_c, Int#(32) c_c);
import "BDPI" function Int#(32) lateral_load(Int#(32) r_c, Int#(32) c_c);

(*synthesize*)
module mkTestLine();
	Line px <- mkLine;
	Merge mx <- mkMerge;
	Reg#(Bool) init <- mkReg(False);
	Reg#(Bool) inL <- mkReg(True);
	Reg#(int) value <- mkReg(-1);
	Reg#(UInt#(16)) value2 <- mkReg(1);
	Reg#(int) count <- mkReg(0);
	Reg#(int) clk <- mkReg(0);
	Reg#(int) r_c <- mkReg(0);
	Reg#(int) c_c <- mkReg(0);
	Reg#(int) offset <- mkReg(0);
	Reg#(Int#(16)) wx <- mkReg(32);
	Reg#(int) cx0 <- mkReg(0);

	rule _CLK;
		clk <= clk + 1;
	endrule
	rule configure(init == False);
		// P=2 < K=3: loop_over=1 so fill uses P_less_K path, then steady
		px.configure(IMG,1,1,REPLPADD-KERNL+1,REPLPADD-KERNL+1,KERNL-1);
		mx.configure(KERNL, KERNL-1, 3, 0, 0, IMG);
		fill_image();
		init <= True;
	endrule

	rule cpuLoad (init == True);
		Vector#(REPLPADD,DataType) d = replicate(0);
		for(Int#(32) i=0 ;i< RX;i=i+1) begin
			Int#(32) v0 = lateral_load(r_c+i,c_c);
			DataType v1 = truncate(pack(v0));
			d[i] = v1;
		end
		if(c_c == IMG-1) begin
			c_c    <= 0;
			r_c    <= offset + RX;
			offset <= offset + RX;
			value <= value + 1;
		end
		else
			c_c <= c_c + 1;
		px.put(pack(d));
	endrule

	rule receive;
		let d <- px.get;
		mx.put(pack(d));
	endrule

	rule receive_initial (cx0 < IMG - KERNL + 1);
	Vector#(RX,Bit#(OutBits)) m = newVector;
	
	
	for(int i=0; i<0; i = i + 1) begin
    Vector#(MAX_WINDOW,DataType) m0 = unpack(zeroExtend(pack(m[i])));
    for(int j = 0; j<WIN; j = j + 1)
        $write("%d ",m0[j]);
    $display();
end
		cx0 <= cx0 + 1;
	endrule


	rule receive_lateral (cx0 == IMG - KERNL + 1);
	Vector#(RX,Bit#(OutBits)) m = newVector;
	let d0 <- mx.get_0;
	let d1 <- mx.get_1;
	m[0] = d0;
	m[1] = d1;
	for(int i=0; i<2; i = i + 1) begin
    Vector#(MAX_WINDOW,DataType) m0 = unpack(zeroExtend(pack(m[i])));
    for(int j = 0; j<WIN; j = j + 1)
        $write("%d ",m0[j]);
    $display();
end
    	if(count == TOUT)
        $finish(0);
    else
        count <= count + 1;
	endrule
endmodule
endpackage
