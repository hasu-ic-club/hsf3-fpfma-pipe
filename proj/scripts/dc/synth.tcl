#+FHDR--------------------------------------------------------------------
# Copyright 2025-2026 Hasunosora IC Design Club
# SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
#
# Licensed under the Solderpad Hardware License v 2.1 (the "License");
# you may not use this file except in compliance with the License, or,
# at your option, the Apache License version 2.0.
# You may obtain a copy of the License at
# https://solderpad.org/licenses/SHL-2.1/
#-------------------------------------------------------------------------
# FILE NAME: synth.tcl
# AUTHOR:    Onodera Tsusaki
#-------------------------------------------------------------------------
# PURPOSE: Generic Synopsys Design Compiler synthesis script for FuseSoC
#          (Edalize design_compiler backend)
#-------------------------------------------------------------------------

# -------------------------------------------------------------------------
# 1. Host & environment setup
# -------------------------------------------------------------------------
if {[info exists ::env(DC_MAX_CORES)] && $::env(DC_MAX_CORES) ne ""} {
    set max_cores $::env(DC_MAX_CORES)
} else {
    set max_cores 8
}
set_host_options -max_cores $max_cores

# Library configuration (CLI tool options take precedence; env vars as fallback)
if {![info exists target_library] || $target_library eq ""} {
    if {[info exists ::env(DC_TARGET_LIB)] && $::env(DC_TARGET_LIB) ne ""} {
        set target_library [list $::env(DC_TARGET_LIB)]
    } else {
        puts "ERROR: target_library is not set. Pass --target_library=... or set DC_TARGET_LIB."
        exit 1
    }
}

set synthetic_library [list dw_foundation.sldb]

# DC initializes link_library to "* your_library.db" by default; override unless user supplied --libs
if {![info exists link_library] || $link_library eq "" || [lsearch -exact $link_library "your_library.db"] >= 0} {
    if {[info exists ::env(DC_LINK_LIBS)] && $::env(DC_LINK_LIBS) ne ""} {
        set link_library [concat "*" $::env(DC_LINK_LIBS) $synthetic_library]
    } else {
        set link_library [concat "*" $target_library $synthetic_library]
    }
} else {
    if {[lsearch -exact $link_library "dw_foundation.sldb"] < 0} {
        lappend link_library "dw_foundation.sldb"
    }
}

puts "INFO: target_library    = $target_library"
puts "INFO: link_library      = $link_library"
puts "INFO: synthetic_library = $synthetic_library"

# Keep Verilog naming clean and preserve useful hierarchy diagnostics
set hdlin_auto_save_templates false
set verilogout_no_tri         true
set verilogout_show_unconnected_pins true
set_app_var compile_ultra_ungroup_dw false

# Optional retiming mode (cmul: retime cmul input slice only [default]; full: retime all datapath; off: disabled)
if {[info exists ::env(DC_RETIME_MODE)] && $::env(DC_RETIME_MODE) ne ""} {
    set dc_retime_mode [string tolower $::env(DC_RETIME_MODE)]
} else {
    set dc_retime_mode "cmul"
}

# Optional clock gating for global pipe_en DFFs (0: off [default], 1: enable -gate_clock)
if {[info exists ::env(DC_GATE_CLOCK)] && $::env(DC_GATE_CLOCK) ne ""} {
    set dc_gate_clock $::env(DC_GATE_CLOCK)
} else {
    set dc_gate_clock 0
}
puts "INFO: DC_RETIME_MODE    = $dc_retime_mode"
puts "INFO: DC_GATE_CLOCK     = $dc_gate_clock"

# -------------------------------------------------------------------------
# 2. Extract vlogparam overrides from FuseSoC *.eda.yml
# -------------------------------------------------------------------------
proc extract_fusesoc_vlogparams {eda_yml_path} {
    if {![file exists $eda_yml_path]} {
        return ""
    }
    set fp [open $eda_yml_path r]
    set lines [split [read $fp] "\n"]
    close $fp

    set in_params 0
    set cur_name ""
    set cur_type ""
    set cur_val  ""
    set pairs [list]

    foreach line $lines {
        if {[regexp {^parameters:\s*$} $line]} {
            set in_params 1
            continue
        }
        if {$in_params && [regexp {^[A-Za-z0-9_]+:} $line]} {
            # Reached next top-level YAML key
            if {$cur_name ne "" && $cur_type eq "vlogparam" && $cur_val ne ""} {
                lappend pairs "${cur_name}=${cur_val}"
            }
            set in_params 0
            break
        }
        if {!$in_params} {
            continue
        }
        if {[regexp {^  ([A-Za-z0-9_]+):\s*$} $line -> pname]} {
            if {$cur_name ne "" && $cur_type eq "vlogparam" && $cur_val ne ""} {
                lappend pairs "${cur_name}=${cur_val}"
            }
            set cur_name $pname
            set cur_type ""
            set cur_val  ""
        } elseif {[regexp {^    paramtype:\s*(\S+)} $line -> ptype]} {
            set cur_type $ptype
        } elseif {[regexp {^    default:\s*(\S+)} $line -> pval]} {
            set cur_val $pval
        }
    }
    if {$in_params && $cur_name ne "" && $cur_type eq "vlogparam" && $cur_val ne ""} {
        lappend pairs "${cur_name}=${cur_val}"
    }
    return [join $pairs ","]
}

# Derive *.eda.yml path from READ_SOURCES (<name>-read-sources)
regsub -- {-read-sources$} $READ_SOURCES "" core_build_name
set eda_yml_file "${core_build_name}.eda.yml"
set elab_params [extract_fusesoc_vlogparams $eda_yml_file]
if {[info exists ::env(DC_ELAB_PARAMS)] && $::env(DC_ELAB_PARAMS) ne ""} {
    set elab_params $::env(DC_ELAB_PARAMS)
}
puts "INFO: TOP_MODULE   = $TOP_MODULE"
puts "INFO: ELAB_PARAMS  = $elab_params"
puts "INFO: REPORT_DIR   = $REPORT_DIR"

# -------------------------------------------------------------------------
# 3. Analyze & Elaborate RTL
# -------------------------------------------------------------------------
file mkdir work
define_design_lib work -path ./work

source -echo -verbose ${READ_SOURCES}.tcl

if {$elab_params ne ""} {
    if {![elaborate $TOP_MODULE -architecture verilog -library work -parameters $elab_params]} {
        puts "ERROR: elaborate failed for $TOP_MODULE with parameters: $elab_params"
        exit 1
    }
} else {
    if {![elaborate $TOP_MODULE -architecture verilog -library work]} {
        puts "ERROR: elaborate failed for $TOP_MODULE"
        exit 1
    }
}

current_design $TOP_MODULE
if {![link]} {
    puts "ERROR: link failed for $TOP_MODULE"
    exit 1
}
uniquify

# -------------------------------------------------------------------------
# 4. Apply Timing Constraints
# -------------------------------------------------------------------------
if {[info exists ::env(DC_SDC_FILE)] && $::env(DC_SDC_FILE) ne ""} {
    set sdc_file $::env(DC_SDC_FILE)
} else {
    set sdc_file "eval_timing_constraint_16nm.sdc"
}

if {[file exists $sdc_file]} {
    puts "INFO: Sourcing SDC file: $sdc_file"
    source -echo -verbose $sdc_file
} else {
    puts "ERROR: SDC file not found: $sdc_file"
    exit 1
}

check_design > ${REPORT_DIR}/check_design_pre.rpt
check_timing > ${REPORT_DIR}/check_timing_pre.rpt

# -------------------------------------------------------------------------
# 5. Synthesis (compile_ultra + optional retiming / clock gating)
# -------------------------------------------------------------------------
# Detect active intra-stage slices before compile (retiming may rename cells)
set has_preproc_slice  [expr {[sizeof_collection [get_cells -quiet -hier *preproc_s1_s2_pipe_inst*]] > 0}]
set has_malu_slice     [expr {[sizeof_collection [get_cells -quiet -hier *malu_s1_s2_pipe_inst*]] > 0}]
set has_aalu_slice     [expr {[sizeof_collection [get_cells -quiet -hier *aalu_s1_s2_pipe_inst*]] > 0}]
set has_renorm_slice   [expr {[sizeof_collection [get_cells -quiet -hier *renorm_s1_s2_pipe_inst*]] > 0}]
set has_rnd_pack_slice [expr {[sizeof_collection [get_cells -quiet -hier *rnd_pack_s1_s2_pipe_inst*]] > 0}]
puts "INFO: Active slices: preproc=$has_preproc_slice malu=$has_malu_slice aalu=$has_aalu_slice renorm=$has_renorm_slice rnd_pack=$has_rnd_pack_slice"

set enable_retime 0
set all_regs [all_registers]
if {$dc_retime_mode eq "cmul" && $has_malu_slice} {
    set enable_retime 1
    # Allow retiming registers that are endpoints of SDC path groups / reset false paths (RTDC-34)
    set_app_var compile_retime_exception_registers true
    # Allow DW multiplier ungrouping so DC can push mant_a/mant_b registers into cmul
    set_app_var compile_ultra_ungroup_dw true
    set malu_hier_cells [get_cells -quiet -hier {*malu_inst* *cmul_inst* *malu_s1_s2_pipe_inst*}]
    if {[sizeof_collection $malu_hier_cells] > 0} {
        set_ungroup $malu_hier_cells true
    }

    # Lock all leaf registers except cmul's input pipeline slice (mant_a / mant_b)
    set_dont_retime $all_regs true
    set malu_cmul_regs [filter_collection $all_regs "full_name =~ *malu_s1_s2_pipe_inst*mant_a* || full_name =~ *malu_s1_s2_pipe_inst*mant_b*"]
    if {[sizeof_collection $malu_cmul_regs] == 0} {
        # Fallback if packed struct fields were flattened to numeric bit indices
        set malu_cmul_regs [filter_collection $all_regs "full_name =~ *malu_s1_s2_pipe_inst*"]
    }
    puts "INFO: Enabling local cmul retiming on [sizeof_collection $malu_cmul_regs] register(s)"
    if {[sizeof_collection $malu_cmul_regs] > 0} {
        set_dont_retime $malu_cmul_regs false
    }
} elseif {$dc_retime_mode eq "full"} {
    set enable_retime 1
    set_app_var compile_retime_exception_registers true
    set_app_var compile_ultra_ungroup_dw true

    # Keep valid shift-register chain and final skid buffer fixed; retime datapath freely
    set ctrl_fixed_regs [filter_collection $all_regs "full_name =~ *in_valid_sfr_inst* || full_name =~ *rnd_pack_out_pipe_inst*"]
    if {[sizeof_collection $ctrl_fixed_regs] > 0} {
        set_dont_retime $ctrl_fixed_regs true
    }
    puts "INFO: Enabling full datapath retiming (locked [sizeof_collection $ctrl_fixed_regs] control/output register(s))"
} elseif {$dc_retime_mode ne "off" && $dc_retime_mode ne "cmul"} {
    puts "WARNING: Unknown DC_RETIME_MODE '$dc_retime_mode', running without retiming."
}

set compile_cmd [list compile_ultra]
if {$enable_retime} {
    lappend compile_cmd -retime
}
if {$dc_gate_clock == 1} {
    lappend compile_cmd -gate_clock
}
puts "INFO: Running: $compile_cmd"
eval $compile_cmd

# -------------------------------------------------------------------------
# 6. Post-synthesis Checks, Reports & Outputs
# -------------------------------------------------------------------------
change_names -rules verilog -hierarchy

check_design > ${REPORT_DIR}/check_design.rpt
check_timing > ${REPORT_DIR}/check_timing.rpt

report_qor                                                                                  > ${REPORT_DIR}/qor.rpt
report_timing -path full -delay max -nworst 1 -max_paths 20 -significant_digits 4 -nets -input_pins -transition_time -capacitance > ${REPORT_DIR}/timing_max.rpt
report_timing -path full -delay max -group REG2REG -nworst 1 -max_paths 15 -significant_digits 4 -nets -input_pins                 > ${REPORT_DIR}/timing_reg2reg.rpt
report_timing -path full -delay min -nworst 1 -max_paths 10 -significant_digits 4                                                   > ${REPORT_DIR}/timing_min.rpt

# Per-pipeline-stage timing breakdown (adapts dynamically to 5..10 stages)
redirect ${REPORT_DIR}/timing_stages.rpt {
    puts "INFO: DC_RETIME_MODE=$dc_retime_mode, active slices: preproc=$has_preproc_slice malu=$has_malu_slice aalu=$has_aalu_slice renorm=$has_renorm_slice rnd_pack=$has_rnd_pack_slice"

    # Stage 1: PREPROC
    set p_s1_d  [get_pins -quiet -hier *preproc_s1_s2_pipe_inst*/D]
    set p_s1_cp [get_pins -quiet -hier *preproc_s1_s2_pipe_inst*/CP]
    set p_out_d [get_pins -quiet -hier *preproc_malu_pipe_inst*/D]
    set p_out_cp [get_pins -quiet -hier *preproc_malu_pipe_inst*/CP]
    if {$has_preproc_slice && [sizeof_collection $p_s1_d] > 0} {
        puts "=== Stage 1a: Input -> preproc_s1_s2_pipe_inst (PREPROC S1) ==="
        report_timing -delay max -to $p_s1_d -max_paths 3 -significant_digits 4
        puts "=== Stage 1b: preproc_s1_s2_pipe_inst -> preproc_malu_pipe_inst (PREPROC S2) ==="
        report_timing -delay max -from $p_s1_cp -to $p_out_d -max_paths 3 -significant_digits 4
    } else {
        puts "=== Stage 1: Input -> preproc_malu_pipe_inst (PREPROC) ==="
        report_timing -delay max -to $p_out_d -max_paths 3 -significant_digits 4
    }

    # Stage 2: MALU
    set m_s1_d   [get_pins -quiet -hier *malu_s1_s2_pipe_inst*/D]
    set m_s1_cp  [get_pins -quiet -hier *malu_s1_s2_pipe_inst*/CP]
    set m_out_d  [get_pins -quiet -hier *malu_aalu_pipe_inst*/D]
    set m_out_cp [get_pins -quiet -hier *malu_aalu_pipe_inst*/CP]
    if {$has_malu_slice} {
        if {[sizeof_collection $m_s1_d] > 0} {
            puts "=== Stage 2a (sideband): preproc_malu_pipe_inst -> malu_s1_s2_pipe_inst (MALU S1) ==="
            report_timing -delay max -from $p_out_cp -to $m_s1_d -max_paths 3 -significant_digits 4
            puts "=== Stage 2b (sideband): malu_s1_s2_pipe_inst -> malu_aalu_pipe_inst (MALU S2) ==="
            report_timing -delay max -from $m_s1_cp -to $m_out_d -max_paths 3 -significant_digits 4
        }
        puts "=== Stage 2a (all/retimed): preproc_malu_pipe_inst -> * (MALU S1 incl. retimed cmul) ==="
        report_timing -delay max -from $p_out_cp -max_paths 3 -significant_digits 4
        puts "=== Stage 2b (all/retimed): * -> malu_aalu_pipe_inst (MALU S2 incl. retimed cmul) ==="
        report_timing -delay max -to $m_out_d -max_paths 3 -significant_digits 4
    } else {
        puts "=== Stage 2: preproc_malu_pipe_inst -> malu_aalu_pipe_inst (MALU) ==="
        report_timing -delay max -from $p_out_cp -to $m_out_d -max_paths 3 -significant_digits 4
    }

    # Stage 3: AALU
    set a_s1_d   [get_pins -quiet -hier *aalu_s1_s2_pipe_inst*/D]
    set a_s1_cp  [get_pins -quiet -hier *aalu_s1_s2_pipe_inst*/CP]
    set a_out_d  [get_pins -quiet -hier *aalu_renorm_pipe_inst*/D]
    set a_out_cp [get_pins -quiet -hier *aalu_renorm_pipe_inst*/CP]
    if {$has_aalu_slice && [sizeof_collection $a_s1_d] > 0} {
        puts "=== Stage 3a: malu_aalu_pipe_inst -> aalu_s1_s2_pipe_inst (AALU S1) ==="
        report_timing -delay max -from $m_out_cp -to $a_s1_d -max_paths 3 -significant_digits 4
        puts "=== Stage 3b: aalu_s1_s2_pipe_inst -> aalu_renorm_pipe_inst (AALU S2) ==="
        report_timing -delay max -from $a_s1_cp -to $a_out_d -max_paths 3 -significant_digits 4
    } else {
        puts "=== Stage 3: malu_aalu_pipe_inst -> aalu_renorm_pipe_inst (AALU) ==="
        report_timing -delay max -from $m_out_cp -to $a_out_d -max_paths 3 -significant_digits 4
    }

    # Stage 4: RENORM
    set r_s1_d   [get_pins -quiet -hier *renorm_s1_s2_pipe_inst*/D]
    set r_s1_cp  [get_pins -quiet -hier *renorm_s1_s2_pipe_inst*/CP]
    set r_out_d  [get_pins -quiet -hier *renorm_rnd_pack_pipe_inst*/D]
    set r_out_cp [get_pins -quiet -hier *renorm_rnd_pack_pipe_inst*/CP]
    if {$has_renorm_slice && [sizeof_collection $r_s1_d] > 0} {
        puts "=== Stage 4a: aalu_renorm_pipe_inst -> renorm_s1_s2_pipe_inst (RENORM S1) ==="
        report_timing -delay max -from $a_out_cp -to $r_s1_d -max_paths 3 -significant_digits 4
        puts "=== Stage 4b: renorm_s1_s2_pipe_inst -> renorm_rnd_pack_pipe_inst (RENORM S2) ==="
        report_timing -delay max -from $r_s1_cp -to $r_out_d -max_paths 3 -significant_digits 4
    } else {
        puts "=== Stage 4: aalu_renorm_pipe_inst -> renorm_rnd_pack_pipe_inst (RENORM) ==="
        report_timing -delay max -from $a_out_cp -to $r_out_d -max_paths 3 -significant_digits 4
    }

    # Stage 5: RND_PACK
    set rp_s1_d   [get_pins -quiet -hier *rnd_pack_s1_s2_pipe_inst*/D]
    set rp_s1_cp  [get_pins -quiet -hier *rnd_pack_s1_s2_pipe_inst*/CP]
    set rp_out_d  [get_pins -quiet -hier *rnd_pack_out_pipe_inst*/D]
    set rp_out_cp [get_pins -quiet -hier *rnd_pack_out_pipe_inst*/CP]
    if {$has_rnd_pack_slice && [sizeof_collection $rp_s1_d] > 0} {
        puts "=== Stage 5a: renorm_rnd_pack_pipe_inst -> rnd_pack_s1_s2_pipe_inst (RND_PACK S1) ==="
        report_timing -delay max -from $r_out_cp -to $rp_s1_d -max_paths 3 -significant_digits 4
        puts "=== Stage 5b: rnd_pack_s1_s2_pipe_inst -> rnd_pack_out_pipe_inst (RND_PACK S2) ==="
        report_timing -delay max -from $rp_s1_cp -to $rp_out_d -max_paths 3 -significant_digits 4
    } else {
        puts "=== Stage 5: renorm_rnd_pack_pipe_inst -> rnd_pack_out_pipe_inst (RND_PACK) ==="
        report_timing -delay max -from $r_out_cp -to $rp_out_d -max_paths 3 -significant_digits 4
    }

    puts "=== Output: rnd_pack_out_pipe_inst -> Outputs ==="
    report_timing -delay max -from $rp_out_cp -max_paths 3 -significant_digits 4
}

report_area                                     > ${REPORT_DIR}/area.rpt
report_area -hierarchy -nosplit                 > ${REPORT_DIR}/area_hier.rpt
report_power -analysis_effort high              > ${REPORT_DIR}/power.rpt
report_resources -hierarchy                     > ${REPORT_DIR}/resources.rpt
report_reference -hierarchy                     > ${REPORT_DIR}/reference.rpt
report_constraint -all_violators -verbose       > ${REPORT_DIR}/constraints.rpt

write -format verilog -hierarchy -output ${REPORT_DIR}/${TOP_MODULE}.mapped.v
write -format ddc     -hierarchy -output ${REPORT_DIR}/${TOP_MODULE}.ddc

exit
