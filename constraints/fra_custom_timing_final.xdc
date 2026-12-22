# Custom FRA constraints extracted from routed design; apply at top level after IP clocks.
# Revalidate all matches and exception coverage after synthesis.
# Includes ADC reset synchronizer and guarded BUFGMUX_CTRL select exceptions.

create_generated_clock -name dac_clk64 -source [get_pins -of_objects [get_cells -of_objects [get_pins -hier -filter {NAME =~ */u_clock_reset/u_clk_mux_2/O}]] -filter {REF_PIN_NAME == I0}] -divide_by 1 -add -master_clock clk_64mhz [get_pins -hier -filter {NAME =~ */u_clock_reset/u_clk_mux_2/O}]
create_generated_clock -name dac_clk48 -source [get_pins -of_objects [get_cells -of_objects [get_pins -hier -filter {NAME =~ */u_clock_reset/u_clk_mux_2/O}]] -filter {REF_PIN_NAME == I0}] -divide_by 1 -add -master_clock clk_48mhz [get_pins -hier -filter {NAME =~ */u_clock_reset/u_clk_mux_2/O}]
create_generated_clock -name dac_clk40 -source [get_pins -of_objects [get_cells -of_objects [get_pins -hier -filter {NAME =~ */u_clock_reset/u_clk_mux_2/O}]] -filter {REF_PIN_NAME == I1}] -divide_by 1 -add -master_clock clk_40mhz [get_pins -hier -filter {NAME =~ */u_clock_reset/u_clk_mux_2/O}]
create_generated_clock -name adc_clk64 -source [get_pins -of_objects [get_cells -of_objects [get_pins -hier -filter {NAME =~ */u_acq/adc_mux_2/O}]] -filter {REF_PIN_NAME == I0}] -divide_by 1 -add -master_clock clk_64mhz [get_pins -hier -filter {NAME =~ */u_acq/adc_mux_2/O}]
create_generated_clock -name adc_clk48 -source [get_pins -of_objects [get_cells -of_objects [get_pins -hier -filter {NAME =~ */u_acq/adc_mux_2/O}]] -filter {REF_PIN_NAME == I0}] -divide_by 1 -add -master_clock clk_48mhz [get_pins -hier -filter {NAME =~ */u_acq/adc_mux_2/O}]
create_generated_clock -name adc_clk40 -source [get_pins -of_objects [get_cells -of_objects [get_pins -hier -filter {NAME =~ */u_acq/adc_mux_2/O}]] -filter {REF_PIN_NAME == I1}] -divide_by 1 -add -master_clock clk_40mhz [get_pins -hier -filter {NAME =~ */u_acq/adc_mux_2/O}]
set_clock_groups -name DAC_SPI_MUX_EXCLUSIVE -logically_exclusive -group [get_clocks dac_clk64] -group [get_clocks dac_clk48] -group [get_clocks dac_clk40]
set_clock_groups -name ADC_SPI_MUX_EXCLUSIVE -logically_exclusive -group [get_clocks adc_clk64] -group [get_clocks adc_clk48] -group [get_clocks adc_clk40]
set_max_delay -datapath_only -from [get_cells -quiet -hier -regexp {.*u_dac/u_read_cdc/req_toggle_reg$}] -to [get_cells -quiet -hier -regexp {.*u_dac/u_read_cdc/req_sync_reg\[0\]$}] 10.000
set_max_delay -datapath_only -from [get_cells -quiet -hier -regexp {.*u_dac/u_read_cdc/ack_toggle_reg$}] -to [get_cells -quiet -hier -regexp {.*u_dac/u_read_cdc/ack_sync_reg\[0\]$}] 10.000
set_max_delay -datapath_only -from [get_cells -quiet -hier -regexp {.*u_dac/u_manual_cdc/req_toggle_reg$}] -to [get_cells -quiet -hier -regexp {.*u_dac/u_manual_cdc/req_sync_reg\[0\]$}] 10.000
set_max_delay -datapath_only -from [get_cells -quiet -hier -regexp {.*u_dac/u_manual_cdc/ack_toggle_reg$}] -to [get_cells -quiet -hier -regexp {.*u_dac/u_manual_cdc/ack_sync_reg\[0\]$}] 10.000
set_max_delay -datapath_only -from [get_cells -quiet -hier -regexp {.*u_dac/u_config_cdc/req_toggle_reg$}] -to [get_cells -quiet -hier -regexp {.*u_dac/u_config_cdc/req_sync_reg\[0\]$}] 10.000
set_max_delay -datapath_only -from [get_cells -quiet -hier -regexp {.*u_dac/u_config_cdc/ack_toggle_reg$}] -to [get_cells -quiet -hier -regexp {.*u_dac/u_config_cdc/ack_sync_reg\[0\]$}] 10.000
set_max_delay -datapath_only -from [get_cells -quiet -hier -regexp {.*u_read_cdc/cmd_hold_reg\[[0-9]+\]$}] -to [get_cells -quiet -hier -regexp {.*u_read_cdc/spi_read_cmd_reg\[[0-9]+\]$}] 10.000
set_bus_skew -from [get_cells -quiet -hier -regexp {.*u_read_cdc/cmd_hold_reg\[[0-9]+\]$}] -to [get_cells -quiet -hier -regexp {.*u_read_cdc/spi_read_cmd_reg\[[0-9]+\]$}] 10.000
set_max_delay -datapath_only -from [get_cells -quiet -hier -regexp {.*u_read_cdc/data_hold_reg\[[0-9]+\]$}] -to [get_cells -quiet -hier -regexp {.*u_read_cdc/gen_read_data_reg\[[0-9]+\]$}] 10.000
set_bus_skew -from [get_cells -quiet -hier -regexp {.*u_read_cdc/data_hold_reg\[[0-9]+\]$}] -to [get_cells -quiet -hier -regexp {.*u_read_cdc/gen_read_data_reg\[[0-9]+\]$}] 10.000
set_max_delay -datapath_only -from [get_cells -quiet -hier -regexp {.*u_read_cdc/error_hold_reg$}] -to [get_cells -quiet -hier -regexp {.*u_read_cdc/gen_read_error_reg$}] 10.000
set_max_delay -datapath_only -from [get_cells -quiet -hier -regexp {.*u_manual_cdc/addr_hold_reg\[[0-9]+\]$}] -to [get_cells -quiet -hier -regexp {.*u_manual_cdc/spi_write_addr_reg\[[0-9]+\]$}] 10.000
set_bus_skew -from [get_cells -quiet -hier -regexp {.*u_manual_cdc/addr_hold_reg\[[0-9]+\]$}] -to [get_cells -quiet -hier -regexp {.*u_manual_cdc/spi_write_addr_reg\[[0-9]+\]$}] 10.000
set_max_delay -datapath_only -from [get_cells -quiet -hier -regexp {.*u_manual_cdc/data_hold_reg\[[0-9]+\]$}] -to [get_cells -quiet -hier -regexp {.*u_manual_cdc/spi_write_data_reg\[[0-9]+\]$}] 10.000
set_bus_skew -from [get_cells -quiet -hier -regexp {.*u_manual_cdc/data_hold_reg\[[0-9]+\]$}] -to [get_cells -quiet -hier -regexp {.*u_manual_cdc/spi_write_data_reg\[[0-9]+\]$}] 10.000
set_max_delay -datapath_only -from [get_cells -quiet -hier -regexp {.*u_manual_cdc/error_hold_reg$}] -to [get_cells -quiet -hier -regexp {.*u_manual_cdc/gen_write_error_reg$}] 10.000
set_max_delay -datapath_only -from [get_cells -quiet -hier -regexp {.*u_config_cdc/range_hold_reg\[[0-9]+\]$}] -to [get_cells -quiet -hier -regexp {.*u_config_cdc/spi_range_sel_reg\[[0-9]+\]$}] 10.000
set_bus_skew -from [get_cells -quiet -hier -regexp {.*u_config_cdc/range_hold_reg\[[0-9]+\]$}] -to [get_cells -quiet -hier -regexp {.*u_config_cdc/spi_range_sel_reg\[[0-9]+\]$}] 10.000
set_max_delay -datapath_only -from [get_cells -quiet -hier -regexp {.*u_config_cdc/active_range_hold_reg\[[0-9]+\]$}] -to [get_cells -quiet -hier -regexp {.*u_config_cdc/gen_active_range_reg\[[0-9]+\]$}] 10.000
set_bus_skew -from [get_cells -quiet -hier -regexp {.*u_config_cdc/active_range_hold_reg\[[0-9]+\]$}] -to [get_cells -quiet -hier -regexp {.*u_config_cdc/gen_active_range_reg\[[0-9]+\]$}] 10.000
set_max_delay -datapath_only -from [get_cells -quiet -hier -regexp {.*u_config_cdc/error_hold_reg$}] -to [get_cells -quiet -hier -regexp {.*u_config_cdc/gen_config_error_reg$}] 10.000
set_max_delay -datapath_only -from [get_cells -quiet -hier -regexp {.*u_config_cdc/error_hold_reg$}] -to [get_cells -quiet -hier -regexp {.*u_config_cdc/gen_active_range_reg\[[0-9]+\]$}] 10.000
set_max_delay -datapath_only -from [get_cells -quiet -hier -regexp {.*u_acq/core/adc/spi/req_reg$}] -to [get_cells -quiet -hier -regexp {.*u_acq/core/adc/spi/req1_reg$}] 10.000
set_max_delay -datapath_only -from [get_cells -quiet -hier -regexp {.*u_acq/core/adc/spi/ack_reg$}] -to [get_cells -quiet -hier -regexp {.*u_acq/core/adc/spi/ack1_reg$}] 10.000
set_max_delay -datapath_only -from [get_cells -quiet -hier -regexp {.*u_acq/core/adc/spi/tx_hold_reg\[[0-9]+\]$}] -to [get_cells -quiet -hier -regexp {.*u_acq/core/adc/spi/sh_reg\[[0-9]+\]$}] 10.000
set_bus_skew -from [get_cells -quiet -hier -regexp {.*u_acq/core/adc/spi/tx_hold_reg\[[0-9]+\]$}] -to [get_cells -quiet -hier -regexp {.*u_acq/core/adc/spi/sh_reg\[[0-9]+\]$}] 10.000
set_max_delay -datapath_only -from [get_cells -quiet -hier -regexp {.*u_acq/core/adc/spi/bits_hold_reg\[[0-9]+\]$}] -to [get_cells -quiet -hier -regexp {.*u_acq/core/adc/spi/left_reg\[[0-9]+\]$}] 10.000
set_bus_skew -from [get_cells -quiet -hier -regexp {.*u_acq/core/adc/spi/bits_hold_reg\[[0-9]+\]$}] -to [get_cells -quiet -hier -regexp {.*u_acq/core/adc/spi/left_reg\[[0-9]+\]$}] 10.000
set_max_delay -datapath_only -from [get_cells -quiet -hier -regexp {.*u_acq/core/adc/spi/rx_hold_reg\[[0-9]+\]$}] -to [get_cells -quiet -hier -regexp {.*u_acq/core/adc/spi/rx_reg\[[0-9]+\]$}] 10.000
set_bus_skew -from [get_cells -quiet -hier -regexp {.*u_acq/core/adc/spi/rx_hold_reg\[[0-9]+\]$}] -to [get_cells -quiet -hier -regexp {.*u_acq/core/adc/spi/rx_reg\[[0-9]+\]$}] 10.000
set_max_delay -datapath_only -from [get_cells -quiet -hier -regexp {.*u_gen/u_core/ldac_toggle_reg$}] -to [get_cells -quiet -hier -regexp {.*u_gen/u_core/ldac_sync_reg\[0\]$}] 10.000
set_max_delay -datapath_only -from [get_cells -quiet -hier -regexp {.*u_dac/init_done_src_reg$}] -to [get_cells -quiet -hier -regexp {.*u_dac/init_done_sync_reg\[0\]$}] 10.000
set_max_delay -datapath_only -from [get_cells -quiet -hier -regexp {.*u_dac/spi_idle_src_reg$}] -to [get_cells -quiet -hier -regexp {.*u_dac/idle_sync_reg\[0\]$}] 10.000
set_max_delay -datapath_only -from [get_cells -quiet -hier -regexp {.*u_freq_config/active_freq_sel_reg\[[0-9]+\]$}] -to [get_cells -quiet -hier -regexp {.*u_dac/freq_sel_sync1_reg\[[0-9]+\]$}] 10.000
set_bus_skew -from [get_cells -quiet -hier -regexp {.*u_freq_config/active_freq_sel_reg\[[0-9]+\]$}] -to [get_cells -quiet -hier -regexp {.*u_dac/freq_sel_sync1_reg\[[0-9]+\]$}] 10.000
set_max_delay -datapath_only -from [get_cells -quiet -hier -regexp {.*u_acq/adc_spi_sel_reg\[[0-9]+\]$}] -to [get_cells -quiet -hier -regexp {.*u_acq/core/adc/spi/sel1_reg\[[0-9]+\]$}] 10.000
set_bus_skew -from [get_cells -quiet -hier -regexp {.*u_acq/adc_spi_sel_reg\[[0-9]+\]$}] -to [get_cells -quiet -hier -regexp {.*u_acq/core/adc/spi/sel1_reg\[[0-9]+\]$}] 10.000
set_false_path -from [get_cells -hier -regexp {.*u_clock_reset/subsystem_rst_n_reg$}] -to [get_pins -hier -regexp {.*u_gen/u_core/(ldac_spi_reset_reg|u_dac/spi_reset_sync_reg)\[[0-2]\]/CLR$}]

# ADC reset: only asynchronous clear inputs of the new three-stage synchronizer.
# Keep timing from the final synchronizer stage to all functional registers.
set_false_path -from [get_clocks clk_fpga_0] -to [get_pins -hier -regexp {.*u_acq/core/adc/spi/spi_reset_sync_reg\[[0-2]\]/CLR$}]

# Clock selection is intentionally asynchronous to BUFGMUX_CTRL input clocks.
# RTL permits changes only while idle and guards subsequent transactions.
# Do not cut timing to the SPI divider selection synchronizers.
set_false_path -from [get_cells -hier -regexp {.*u_freq_config/active_freq_sel_reg\[[0-9]+\]$}] -to [get_pins -hier -regexp {.*u_clock_reset/u_clk_mux_[12]/S[01]$}]
set_false_path -from [get_cells -hier -regexp {.*u_acq/adc_spi_sel_reg\[[0-9]+\]$}] -to [get_pins -hier -regexp {.*u_acq/adc_mux_[12]/S[01]$}]
