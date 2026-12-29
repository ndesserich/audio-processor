set build_bitstream 0

set script_folder [file dirname [file normalize [info script]]]
set hw_dir        [file normalize "$script_folder/.."]
set repo_root     [file normalize "$hw_dir/.."]
set build_dir     "$repo_root/build/hw"

file mkdir $build_dir

# 1. Create Vivado project in build/hw/ (-force avoids "Project already exists")
create_project -force hw $build_dir -part xczu3eg-sfvc784-2-e

# 2. Register custom IP repository (if non-empty)
if {[file isdirectory "$hw_dir/ip_repo"]} {
    set_property ip_repo_paths "$hw_dir/ip_repo" [current_project]
    update_ip_catalog
}

# 3. Add pure HDL sources from hw/rtl/ (if any exist)
set rtl_files [glob -nocomplain "$hw_dir/rtl/*.v" "$hw_dir/rtl/*.sv" "$hw_dir/rtl/*.vhd"]
if {[llength $rtl_files] > 0} {
    add_files -norecurse $rtl_files
}

# 4. Source Block Design Tcl script
source "$hw_dir/bd/bd.tcl"

# 5. Add constraints from hw/constraints/
if {[string equal [get_filesets -quiet constrs_1] ""]} {
    create_fileset -constrset constrs_1
}
set xdc_files [glob -nocomplain "$hw_dir/constraints/*.xdc"]
if {[llength $xdc_files] > 0} {
    add_files -fileset constrs_1 -norecurse $xdc_files
}

# 6. Generate BD output products and top-level wrapper
set bd_file [get_files "$build_dir/hw.srcs/sources_1/bd/hw/hw.bd"]
set_property synth_checkpoint_mode None $bd_file
generate_target all $bd_file
make_wrapper -files $bd_file -top
add_files -norecurse "$build_dir/hw.gen/sources_1/bd/hw/hdl/hw_wrapper.v"
set_property top hw_wrapper [current_fileset]
update_compile_order -fileset sources_1

# 7. Export XSA (PS-only) or build full bitstream + XSA
if {$build_bitstream} {
    launch_runs synth_1 -jobs 8
    wait_on_run synth_1

    launch_runs impl_1 -to_step write_bitstream -jobs 8
    wait_on_run impl_1

    write_hw_platform -fixed -include_bit -force -file "$build_dir/aup_zu3.xsa"
} else {
    write_hw_platform -fixed -force -file "$build_dir/aup_zu3.xsa"
}
