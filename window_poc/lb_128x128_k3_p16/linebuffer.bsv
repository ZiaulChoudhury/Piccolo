package linebuffer;
import FIFO::*;
import FIFOF::*;
import datatypes::*;
import SpecialFIFOs:: * ;
import Real::*;
import Vector::*;
import BRAMFIFO::*;
import barrelr::*;
import barrell::*;
#include "params.bsvh"


interface Line;
        method Action put(Bit#(MEMIN) datas);
        method ActionValue#(Bit#(MEMOUT)) get;
	method Action clean_line;
	method Action configure(UInt#(10) ix, UInt#(2) tx, Bit#(SHIFT) _s1, Bit#(SHIFT) _s2,  Bit#(SHIFT) _s3, Bit#(SHIFT) _s4);
	// Accel-side performance counters (Part II / Piccolo feed study)
	method Bool     put_ready;
	method Bool     get_ready;
	method Bool     has_input;
	method Bool     drained;   // nothing in flight (overlap mem may hold rows)
	method Bit#(32) busy_cycles;
	method Bit#(32) idle_cycles;
	method Bit#(32) put_count;
	method Bit#(32) get_count;
	method Bit#(32) full_stall_cycles; // cycles with inQ full (host would back-pressure)
	method Action   clear_perf;
	method Action   freeze_perf;
endinterface

(*synthesize*)
module mkLine(Line);
FIFOF#(Bit#(WORDSIZE)) mem 		<- mkSizedBRAMFIFOF(4096);
FIFOF#(Bit#(MEMOUT))   shorOut0 	<- mkSizedBypassFIFOF(64);
// Keep overlap occupancy at one row (image_width). Extra words under
// backpressure stretch the delay line and corrupt later columns.
Reg#(UInt#(12))        rg_memn      <- mkReg(0);
PulseWire              pw_mem_enq   <- mkPulseWire;
PulseWire              pw_mem_deq   <- mkPulseWire;
// Bypass FIFOF: enq+deq same cycle (mkSizedFIFOF conflicts → ~0.5 strip/cy).
FIFOF#(Bit#(MEMIN))    inQ		<- mkSizedBypassFIFOF(32);
BARRELL		       shift_left 	<- mkBarrelL;
BARRELR		       shift_right 	<- mkBarrelR;
BARRELR		       shift_right2 	<- mkBarrelR;
Reg#(UInt#(10))	       cx0		<- mkReg(0);
Reg#(UInt#(10))	       cx1		<- mkReg(0);
Reg#(UInt#(10))	       cx2		<- mkReg(0);
Reg#(UInt#(2))	       th		<- mkReg(0);
Reg#(UInt#(2))	       loop_over	<- mkReg(0);
Reg#(UInt#(10))	       image_width	<- mkReg(0);
Reg#(Bit#(SHIFT))      s1		<- mkReg(0);
Reg#(Bit#(4))	       tag		<- mkReg(0);

Reg#(Bool)             rg_configured <- mkReg(False);
Reg#(Bool)             rg_perf_enable <- mkReg(True);
Reg#(Bit#(32))         rg_busy       <- mkReg(0);
Reg#(Bit#(32))         rg_idle       <- mkReg(0);
Reg#(Bit#(32))         rg_puts       <- mkReg(0);
Reg#(Bit#(32))         rg_gets       <- mkReg(0);
Reg#(Bit#(32))         rg_full_stall <- mkReg(0);
PulseWire              pw_active     <- mkPulseWire;

// In/out counts per internal path; drained compares them. Plain registers so
// reading drained never constrains the load rules (FIFO notEmpty would).
Reg#(Bit#(16))         fl_in         <- mkReg(0);   // inQ enq
Reg#(Bit#(16))         fl_take       <- mkReg(0);   // inQ deq
Reg#(Bit#(16))         fl_sl_in      <- mkReg(0);   // shift_left
Reg#(Bit#(16))         fl_sl_out     <- mkReg(0);
Reg#(Bit#(16))         fl_sr_in      <- mkReg(0);   // shift_right
Reg#(Bit#(16))         fl_sr_out     <- mkReg(0);
Reg#(Bit#(16))         fl_sr2_in     <- mkReg(0);   // shift_right2
Reg#(Bit#(16))         fl_sr2_out    <- mkReg(0);
Reg#(Bit#(16))         fl_so_in      <- mkReg(0);   // shorOut0
Reg#(Bit#(16))         fl_so_out     <- mkReg(0);

	/*
		This rule works togther with the steady state rule. 
		The overlap elements are retreived and written back to the memory. 
        */
	rule rl_mem_occ;
			UInt#(12) n = rg_memn;
			if (pw_mem_enq) n = n + 1;
			if (pw_mem_deq) n = n - 1;
			rg_memn <= n;
	endrule

	rule load_steady_state_overlap_enq (tag == 1 && cx0 >= image_width
					    && rg_memn < zeroExtend(image_width));
                        let d <- shift_right2.get;
			mem.enq(unpack(truncate(d)));
			pw_mem_enq.send;
			pw_active.send;
			fl_sr2_out <= fl_sr2_out + 1;
	endrule	

        /*
		This rule is active in the lateral streaming phase which is the steady state. 
		The memory is serially read. 
		The input vector is left shifted. 
		Both these values are OR-ed and then sent to the SHOR tree for column generation. 
		The resultant vector is also rigth shifter so as to remoev the un-necessary elements from the vector and only keep the overlap elements. 
        */
        rule load_steady_state (tag == 1 );
			let d1 <- shift_left.get;
			let d2 = mem.first; mem.deq;
			pw_mem_deq.send;
                        Bit#(MEMOUT) d3 = d1 | zeroExtend(d2);
			shorOut0.enq(d3);
			shift_right2.put(d3);
			pw_active.send;
			fl_sl_out <= fl_sl_out + 1; fl_sr2_in <= fl_sr2_in + 1; fl_so_in <= fl_so_in + 1;
	endrule
	
	/*
		In this rule the input is received and left-shifted.
		This rule is trigerred when loop_over == 1. 
		For example if P = 2 and K = 5 and loop_over = 1. 
		Then we need to loop_over once to get 4 values but this is still not enough to produce windows. 
		We will need one more P=2 but now this needs to be left shifted by 4 to get Ored with the existing 4 in memory from looping over. 
		The resultant vector of size 6 is then sent away to the SHOR unit for column construction. 
	*/	
        rule load_when_P_less_K_loop_over_is_1 (tag == 1);
			let d = inQ.first; inQ.deq;
			shift_left.put(unpack(zeroExtend(d)));
			pw_active.send;
        		fl_take <= fl_take + 1; fl_sl_in <= fl_sl_in + 1;
	endrule

	
	/*
		This rule runs for one row length. 
		This words together with the below rule. 
		The shift_right part is used to shift out the unnecessary values from the vector and only store the overlapping section.
                When P=8 and K=5, in this case it will be 4 since we will need the lower 4 values only.
	*/
	rule load_when_P_more_K_store_overlap ((tag == 0 || cx0 < image_width) && loop_over == 0);
			let d1 <- shift_right.get;
			mem.enq(unpack(truncate(d1)));
			pw_mem_enq.send;
                        cx0 <= cx0 + 1;
			pw_active.send;
			fl_sr_out <= fl_sr_out + 1;
	endrule
	
	
        /*
                This rule runs for one span of the image width only. 
		This rule is needed when we have the following scenarion.
		The parallelism factor P is more than the kernel size. For example P=8 and K=5.
		In this case we will have the REPL1 sceneraio. We will try to extract 8-5+1=4 5x5 windows. 
		The shorOut0.enq ensures that the 8 sized vector is immediately forwared to the SHOR tree for column generation. 
		The shift_right part is used to shift out the unnecessary values from the vector and only store the overlapping section. 
		In this case it will be 4 since we will need the lower 4 values only.  
		The computation around cx2 is used to do it for the initial streaming phase, i.e for the width of the image. 
        */	
        rule load_when_P_more_K (tag == 0 && loop_over == 0);
                        let d = inQ.first; inQ.deq;
			shorOut0.enq(unpack(zeroExtend(d)));
			shift_right.put(unpack(zeroExtend(d)));
			
                        if(cx2 == image_width - 1) begin
                                cx2 <= 0;
                                tag <= tag + 1;
                        end
                        else
                                cx2 <= cx2 + 1;
			pw_active.send;
        		fl_take <= fl_take + 1; fl_sr_in <= fl_sr_in + 1; fl_so_in <= fl_so_in + 1;
	endrule


       /*
		This rule is active when loop over is more than 1. 
		For example P=2 and K=8 we will have to loop over 4 times. 
		With d0 whatever was stored in the first iteration in rule load_when_P_less_K is first read. 
		_d2 has the new incoming P=2 vector. 
		Here the extra shift parameter s1 is used. 
		This parameter keeps on shifting the input over the memory until we get the required vector size. 
		The shift value also increases by s1++ to make this concatenation happen.
		Finally when the loop_over count is achieved this rule end and tag is set to 1.
	*/
       rule load_when_P_less_K_loop_over_more_1 (tag == 4 && loop_over > 0);
                        let d0 = mem.first; mem.deq;
			pw_mem_deq.send;
                        let _d2 = inQ.first; inQ.deq;
                        UInt#(MEMIN) shift = zeroExtend(unpack(s1));
                        _d2 = _d2 << (shift * B);
                        Bit#(WORDSIZE) d1 = truncate(_d2);
                        Bit#(WORDSIZE) d2 = d0 | d1;
                        mem.enq(d2);
			pw_mem_enq.send;

                        if(cx1 == image_width-1) begin
                                th <= th + 1;
                                s1 <= s1 + s1;
                                if( th + 1 == loop_over)
                                        tag <= 1;
                                cx1 <= 0;
                        end
                        else
                                cx1 <= cx1 + 1;
			pw_active.send;
        		fl_take <= fl_take + 1;
	endrule

	/*
		This rule is used when P is less then K. For example P=2 and K=5. 
		The line buffer has to loop for more than once to get the minimum vector length needed to get the first set of windows.
		This rule runs for only one span of image width.
		There are two rules linked to this rule. 
			1. if loop_over = 1.
			2. if loop_over > 1.
		In the first case we go to loop load_when_P_less_K_loop_over_is_1. 
		In the second case we go to load_when_P_less_K_loop_over_more_1.  
		
	*/
        rule load_when_P_less_K (tag == 0 && loop_over > 0);
                        
                        let d = inQ.first; inQ.deq;
                        mem.enq(truncate(d));
			pw_mem_enq.send;
                        
                        if(cx0 == image_width - 1) 
			begin
                                if( th + 1 == loop_over)
                                        tag <= 1;
				else
                                	tag <= 4;
                        end
                        	cx0 <= cx0 + 1;
			pw_active.send;
        		fl_take <= fl_take + 1;
	endrule

	// Count busy vs idle once configured. (No fire_when_enabled: can
	// CF with inQ.deq in the same cycle when also sampling notFull.)
	rule rl_perf_count (rg_configured && rg_perf_enable);
		if (pw_active)
			rg_busy <= rg_busy + 1;
		else
			rg_idle <= rg_idle + 1;
	endrule

	// Back-pressure cycles: input FIFO cannot accept a put.
	rule rl_full_stall (rg_configured && rg_perf_enable && (! inQ.notFull));
		rg_full_stall <= rg_full_stall + 1;
	endrule
 
	method Action put(Bit#(MEMIN) datas);
		inQ.enq(datas);
		fl_in <= fl_in + 1;
		rg_puts <= rg_puts + 1;
	endmethod
        
	method ActionValue#(Bit#(MEMOUT)) get;
		shorOut0.deq;
		fl_so_out <= fl_so_out + 1;
		rg_gets <= rg_gets + 1;
		return shorOut0.first;
	endmethod
	method Action configure(UInt#(10) ix, UInt#(2) tx, Bit#(SHIFT) _s1, Bit#(SHIFT) _s2,  Bit#(SHIFT) _s3, Bit#(SHIFT) _s4);
			image_width <= ix;
			loop_over <= tx;
			s1  <= _s1;
			shift_right. configure(_s2);
			shift_right2. configure(_s3);
			shift_left.configure(_s4);
			rg_configured <= True;
	endmethod
	method Action clean_line;
                        tag <= 0;
                        th  <= 0;
                        s1  <= 0;
                        cx0 <= 0;
                        cx1 <= 0;
                        cx2 <= 0;
                        mem.clear;
			rg_memn <= 0;
                        shift_left.clean;
                        shift_right.clean;
                        shift_right2.clean;
                        shorOut0.clear;
			inQ.clear;
			fl_in <= 0; fl_take <= 0; fl_sl_in <= 0; fl_sl_out <= 0;
			fl_sr_in <= 0; fl_sr_out <= 0; fl_sr2_in <= 0; fl_sr2_out <= 0;
			fl_so_in <= 0; fl_so_out <= 0;
			rg_configured <= False;
        endmethod

	method Bool put_ready = inQ.notFull;
	method Bool get_ready = shorOut0.notEmpty;
	method Bool has_input = inQ.notEmpty;
	method Bool drained = (fl_in == fl_take) && (fl_sl_in == fl_sl_out) &&
	                      (fl_sr_in == fl_sr_out) && (fl_sr2_in == fl_sr2_out) &&
	                      (fl_so_in == fl_so_out);
	method Bit#(32) busy_cycles = rg_busy;
	method Bit#(32) idle_cycles = rg_idle;
	method Bit#(32) put_count = rg_puts;
	method Bit#(32) get_count = rg_gets;
	method Bit#(32) full_stall_cycles = rg_full_stall;
	method Action clear_perf;
		rg_busy <= 0;
		rg_idle <= 0;
		rg_puts <= 0;
		rg_gets <= 0;
		rg_full_stall <= 0;
		rg_perf_enable <= True;
	endmethod
	method Action freeze_perf;
		rg_perf_enable <= False;
	endmethod
endmodule
endpackage
