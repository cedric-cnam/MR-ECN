# SPDX-License-Identifier: BSD-2-Clause-Views
# Copyright (c) 2020-2023 The Regents of the University of California

TOPLEVEL_LANG = verilog

SIM ?= icarus
WAVES ?= 1

COCOTB_HDL_TIMEUNIT = 1ns
COCOTB_HDL_TIMEPRECISION = 1ps

DUT      = wrapper_sim_only
TOPLEVEL = $(DUT)
MODULE   = test_$(DUT)

VERILOG_SOURCES += $(DUT).v
#VERILOG_SOURCES += ../../rtl/sched_switch_app/mqnic_app_block_scheduler.v
VERILOG_SOURCES += ../../rtl/sched_switch_app/mqnic_app_block_sched.v
VERILOG_SOURCES += ../../rtl/sched_switch_app/app_top.v
VERILOG_SOURCES += ../../rtl/sched_switch_app/top_scheduler.v

VERILOG_SOURCES += ../../rtl/sched_switch_app/packet_processing/top_packet_dispatcher.v
VERILOG_SOURCES += ../../rtl/sched_switch_app/packet_processing/parser_logic.v
VERILOG_SOURCES += ../../rtl/sched_switch_app/packet_processing/dispatcher_fsm.v

VERILOG_SOURCES += ../../rtl/sched_switch_app/packet_scheduling/top_traffic_manager.v
VERILOG_SOURCES += ../../rtl/sched_switch_app/packet_scheduling/parameter_store.v
VERILOG_SOURCES += ../../rtl/sched_switch_app/packet_scheduling/mrecn_marker_pkt_loss.v
VERILOG_SOURCES += ../../rtl/sched_switch_app/packet_scheduling/mrecn_marker_host.v
VERILOG_SOURCES += ../../rtl/sched_switch_app/packet_scheduling/shared_mem_fifo.v

VERILOG_SOURCES += ../../rtl/sched_switch_app/packet_scheduling/pieo_sched.v
VERILOG_SOURCES += ../../rtl/sched_switch_app/packet_scheduling/drr_sched.v
VERILOG_SOURCES += ../../rtl/sched_switch_app/packet_scheduling/prio_sched.v

VERILOG_SOURCES += ../../rtl/sched_switch_app/packet_scheduling/fifo_enqueue_tracker.v
VERILOG_SOURCES += ../../rtl/sched_switch_app/packet_scheduling/find_next_valid.v
VERILOG_SOURCES += ../../rtl/sched_switch_app/packet_scheduling/sched_fifo_buffer.v
VERILOG_SOURCES += ../../rtl/sched_switch_app/packet_scheduling/pre_enqueue/*.v
VERILOG_SOURCES += ../../rtl/sched_switch_app/packet_scheduling/post_dequeue/*.v
VERILOG_SOURCES += ../../rtl/sched_switch_app/packet_scheduling/pieo/pieo.v

VERILOG_SOURCES += ../../rtl/sched_switch_app/packet_processing/tcam/tcam.v
VERILOG_SOURCES += ../../rtl/sched_switch_app/packet_processing/tcam/tcam_line_array.v
VERILOG_SOURCES += ../../rtl/sched_switch_app/packet_processing/tcam/tcam_priority_encoder.v
VERILOG_SOURCES += ../../rtl/sched_switch_app/packet_processing/tcam/tcam_line_encoder.v
VERILOG_SOURCES += ../../rtl/sched_switch_app/packet_processing/tcam/tcam_sdpram.v

VERILOG_SOURCES += ../../rtl/sched_switch_app/packet_processing/tcam_management.v

VERILOG_SOURCES += ../../rtl/common/my_common/priority_encoder_tree.v
VERILOG_SOURCES += ../../rtl/common/my_common/wall_clock.v
VERILOG_SOURCES += ../../rtl/common/my_common/positive_edge_filter.v
VERILOG_SOURCES += ../../rtl/common/my_common/sticky_en_register.v
VERILOG_SOURCES += ../../rtl/common/my_common/dual_port_bram_readfirst.v
VERILOG_SOURCES += ../../rtl/common/my_common/simple_fifo.v
VERILOG_SOURCES += ../../rtl/common/my_common/counter.v
VERILOG_SOURCES += ../../rtl/common/my_common/rate_divider.v
VERILOG_SOURCES += ../../rtl/common/my_common/rate_limiter.v

VERILOG_SOURCES += ../../lib/axis/rtl/axis_register.v
VERILOG_SOURCES += ../../lib/axis/rtl/arbiter.v
VERILOG_SOURCES += ../../lib/axis/rtl/priority_encoder.v
VERILOG_SOURCES += ../../lib/axis/rtl/axis_demux.v
VERILOG_SOURCES += ../../lib/axis/rtl/axis_mux.v
VERILOG_SOURCES += ../../rtl/common/axis_fifo.v
VERILOG_SOURCES += ../../lib/axis/rtl/axis_switch.v
VERILOG_SOURCES += ../../lib/axis/rtl/axis_pipeline_register.v

VERILOG_SOURCES += ../../lib/axi/rtl/axil_reg_if.v
VERILOG_SOURCES += ../../lib/axi/rtl/axil_reg_if_rd.v
VERILOG_SOURCES += ../../lib/axi/rtl/axil_reg_if_wr.v 

ifeq ($(SIM), icarus)
	PLUSARGS += -fst

	COMPILE_ARGS += $(foreach v,$(filter PARAM_%,$(.VARIABLES)),-P $(TOPLEVEL).$(subst PARAM_,,$(v))=$($(v)))

	ifeq ($(WAVES), 1)
		VERILOG_SOURCES += iverilog_dump.v
		COMPILE_ARGS += -s iverilog_dump
	endif
else ifeq ($(SIM), verilator)
	COMPILE_ARGS += -Wno-SELRANGE -Wno-WIDTH

	COMPILE_ARGS += $(foreach v,$(filter PARAM_%,$(.VARIABLES)),-G$(subst PARAM_,,$(v))=$($(v)))

	ifeq ($(WAVES), 1)
		COMPILE_ARGS += --trace-fst
	endif
endif

include $(shell cocotb-config --makefiles)/Makefile.sim

iverilog_dump.v:
	echo 'module iverilog_dump();' > $@
	echo 'initial begin' >> $@
	echo '    $$dumpfile("$(TOPLEVEL).fst");' >> $@
	echo '    $$dumpvars(0, $(TOPLEVEL));' >> $@
	echo 'end' >> $@
	echo 'endmodule' >> $@

clean::
	@rm -rf iverilog_dump.v
	@rm -rf dump.fst $(TOPLEVEL).fst
	@rm -f default_rule.mem
