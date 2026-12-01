# Usage: vivado -mode batch -source build_project.tcl -tclargs <sdt_out_dir> <board_repo_path> <digilent_ip_repo_path>

if { $argc < 3 } {
    puts "ERROR: Expected 3 arguments: <sdt_out_dir> <board_repo_path> <digilent_ip_repo_path>"
    exit 1
}

set sdt_out_dir      [file normalize [lindex $argv 0]]
set board_repo_src   [file normalize [lindex $argv 1]]
set digilent_ip_src  [file normalize [lindex $argv 2]]

set script_dir [file dirname [file normalize [info script]]]
set hw_dir     [file normalize "${script_dir}/.."]

# Stage board files & IP repo onto native C:/Temp so Vivado's XML/IP parsers avoid //wsl.localhost UNC issues
set proj_name      "aup_zu3_audio_dsp"
set work_root      "C:/Temp/${proj_name}_ws"
set proj_dir       "${work_root}/${proj_name}"
set local_boards   "${work_root}/board_files"
set local_ip_repo  "${work_root}/vivado-library"

file delete -force $work_root
file mkdir $work_root
cd $work_root

file copy -force $board_repo_src $local_boards
file copy -force $digilent_ip_src $local_ip_repo

# Register Real Digital board files BEFORE creating the project
set_param board.repoPaths [list $local_boards]

set part_name  "xczu3eg-sfvc784-2-e"
set board_part "realdigital.org:aup-zu3-8gb:part0:1.0"

create_project $proj_name $proj_dir -part $part_name -force
set_property board_part $board_part [current_project]

# Point IP catalog to native-staged Digilent vivado-library
set_property ip_repo_paths [list $local_ip_repo] [current_project]
update_ip_catalog

# Import RTL modules and XDC constraints
set rtl_files [glob -nocomplain "${hw_dir}/rtl/*.vhd" "${hw_dir}/rtl/*.sv" "${hw_dir}/rtl/*.v"]
if { [llength $rtl_files] > 0 } {
    add_files -norecurse $rtl_files
}

set xdc_files [glob -nocomplain "${hw_dir}/constraints/*.xdc"]
if { [llength $xdc_files] > 0 } {
    add_files -fileset constrs_1 -norecurse $xdc_files
}

# Source block design procedures (build_bd.tcl) and instantiate root design
source "${script_dir}/build_bd.tcl"
create_root_design ""

# Generate top-level HDL wrapper
set bd_file [get_files *.bd]
make_wrapper -files $bd_file -top
set wrapper_files [glob "${proj_dir}/${proj_name}.gen/sources_1/bd/*/hdl/*_wrapper.v" "${proj_dir}/${proj_name}.gen/sources_1/bd/*/hdl/*_wrapper.vhd"]
set wrapper_file [lindex $wrapper_files 0]
add_files -norecurse $wrapper_file
set_property top [file rootname [file tail $wrapper_file]] [current_fileset]
update_compile_order -fileset sources_1

# Run Synthesis, Implementation, and Bitstream Generation
set num_jobs 8
launch_runs synth_1 -jobs $num_jobs
wait_on_run synth_1
if { [get_property PROGRESS [get_runs synth_1]] != "100%" } {
    puts "ERROR: Synthesis failed."
    exit 1
}

launch_runs impl_1 -to_step write_bitstream -jobs $num_jobs
wait_on_run impl_1
if { [get_property PROGRESS [get_runs impl_1]] != "100%" } {
    puts "ERROR: Implementation or bitstream generation failed."
    exit 1
}

# Export intermediate .xsa with bitstream, then generate System Device Tree (SDT) via Vitis sdtgen
set xsa_scratch "${work_root}/${proj_name}.xsa"
set sdt_scratch "${work_root}/sdt"
set sdt_tcl     "${work_root}/run_sdt.tcl"
write_hw_platform -fixed -include_bit -force -file $xsa_scratch

file delete -force $sdt_scratch
set fp [open $sdt_tcl w]
puts $fp "sdtgen set_dt_param -dir ${sdt_scratch} -xsa ${xsa_scratch}"
puts $fp "sdtgen generate_sdt"
close $fp

exec sdtgen.bat $sdt_tcl

# Copy generated SDT back to WSL hw/sdt
file delete -force $sdt_out_dir
file copy -force $sdt_scratch $sdt_out_dir

puts "Successfully generated System Device Tree (SDT) at: ${sdt_out_dir}"
close_project
