# Integrated FRA V2.0 - PicoZed 7020 / FMC Carrier V2
# DAC pins preserved from supplied generation XDC. ADC pins from supplied ADC XDC.
# Confirm ADC wiring and I/O bank voltage before programming.
# Board-level pin constraints only; no standalone clock definitions.

# DAC
set_property PACKAGE_PIN Y14 [get_ports {spi_sck}]
set_property IOSTANDARD LVCMOS33 [get_ports {spi_sck}]
set_property PACKAGE_PIN W14 [get_ports {spi_mosi}]
set_property IOSTANDARD LVCMOS33 [get_ports {spi_mosi}]
set_property PACKAGE_PIN R14 [get_ports {spi_miso}]
set_property IOSTANDARD LVCMOS33 [get_ports {spi_miso}]
set_property PACKAGE_PIN N18 [get_ports {spi_cs_n}]
set_property IOSTANDARD LVCMOS33 [get_ports {spi_cs_n}]
set_property PACKAGE_PIN U18 [get_ports {dac_ldac_n}]
set_property IOSTANDARD LVCMOS33 [get_ports {dac_ldac_n}]
set_property PACKAGE_PIN W15 [get_ports {dac_clr_n}]
set_property IOSTANDARD LVCMOS33 [get_ports {dac_clr_n}]

# ADC
set_property PACKAGE_PIN U14 [get_ports {adc_cs_n}]
set_property IOSTANDARD LVCMOS33 [get_ports {adc_cs_n}]
set_property PACKAGE_PIN U15 [get_ports {adc2_cs_n}]
set_property IOSTANDARD LVCMOS33 [get_ports {adc2_cs_n}]
set_property PACKAGE_PIN T14 [get_ports {adc_spi_ss_n}]
set_property IOSTANDARD LVCMOS33 [get_ports {adc_spi_ss_n}]
set_property PACKAGE_PIN T15 [get_ports {adc_miso}]
set_property IOSTANDARD LVCMOS33 [get_ports {adc_miso}]
set_property PACKAGE_PIN Y16 [get_ports {adc_mosi}]
set_property IOSTANDARD LVCMOS33 [get_ports {adc_mosi}]
set_property PACKAGE_PIN Y17 [get_ports {adc_sck}]
set_property IOSTANDARD LVCMOS33 [get_ports {adc_sck}]
