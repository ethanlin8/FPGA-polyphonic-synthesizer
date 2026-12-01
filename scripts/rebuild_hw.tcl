# 1. Safety check: Find the .xpr inside ./build/<project_name>/*.xpr
set xpr_list [glob -nocomplain ./build/*/*.xpr]
if {[llength $xpr_list] == 0} {
    error "ERROR: No .xpr found in ./build/*/. Run from the repo root (or run build_hw.tcl first)."
}

# Open the existing project inside build/ (does NOT delete anything)
set xpr_file [lindex $xpr_list 0]
open_project $xpr_file

# 2. Refresh packaged source checksums.
set controller_component [file normalize "./ip_repo/hdmi_text_controller_1_1/component.xml"]
set controller_core [ipx::open_core $controller_component]
ipx::update_checksums $controller_core
ipx::save_core $controller_core

# Refresh custom IP repo and upgrade any locked/out-of-date IPs.
update_ip_catalog -rebuild -quiet
set locked_ips [get_ips -quiet -filter {IS_LOCKED == 1}]
if {[llength $locked_ips] > 0} {
    puts "Upgrading locked/out-of-date IPs: $locked_ips"
    upgrade_ip -quiet $locked_ips
}

# 3. Regenerate the Block Design and nested IP output products from current sources.
set bd_files [get_files -quiet *.bd]
if {[llength $bd_files] > 0} {
    open_bd_design [lindex $bd_files 0]
    set controller_cell [get_bd_cells -quiet hdmi_text_controller_0]
    if {[llength $controller_cell] > 0} {
        upgrade_bd_cells $controller_cell
        set board_outputs [list \
            [list hex_segA 7 0] \
            [list hex_gridA 3 0] \
            [list hex_segB 7 0] \
            [list hex_gridB 3 0] \
            [list rgb0 2 0] \
            [list rgb1 2 0]]
        foreach output_spec $board_outputs {
            set port_name [lindex $output_spec 0]
            set port_left [lindex $output_spec 1]
            set port_right [lindex $output_spec 2]
            set port [get_bd_ports -quiet $port_name]
            if {[llength $port] == 0} {
                set port [create_bd_port -dir O -from $port_left \
                              -to $port_right $port_name]
            }
            set pin [get_bd_pins -quiet hdmi_text_controller_0/$port_name]
            if {[llength $pin] == 0} {
                error "Missing upgraded HDMI output pin: $port_name"
            }
            if {[llength [get_bd_nets -quiet -of_objects $pin]] == 0} {
                connect_bd_net -net hdmi_text_controller_0_$port_name \
                    $port $pin
            }
        }
        validate_bd_design
        save_bd_design
    }
    close_bd_design [current_bd_design]
    reset_target all $bd_files
    generate_target all $bd_files
    export_ip_user_files -of_objects $bd_files -no_script -sync -force -quiet
}

# 4. Re-run Synthesis & Implementation
reset_run synth_1
launch_runs synth_1 -jobs 4
wait_on_run synth_1

if {[get_property PROGRESS [get_runs synth_1]] != "100%"} {
    error "ERROR: Synthesis failed! Check logs in build/."
}

launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1

if {[get_property PROGRESS [get_runs impl_1]] != "100%"} {
    error "ERROR: Implementation or Bitstream generation failed!"
}

# 5. Check Setup (WNS) and Hold (WHS) timing slack
set wns [get_property STATS.WNS [get_runs impl_1]]
set whs [get_property STATS.WHS [get_runs impl_1]]
puts "=================================================="
puts "Timing Summary -> WNS (Setup): ${wns} ns | WHS (Hold): ${whs} ns"
puts "=================================================="

if {$wns < 0.0 || $whs < 0.0} {
    puts "WARNING: Timing constraints were NOT met! (WNS=${wns} ns, WHS=${whs} ns)"
}

# 6. Export updated local .xsa hardware handoff (including bitstream) to ./export/
file mkdir ./export
set top_name [get_property top [current_fileset]]
write_hw_platform -fixed -include_bit -force -file ./export/${top_name}.xsa

puts "SUCCESS: Bitstream generated and exported to ./export/${top_name}.xsa"