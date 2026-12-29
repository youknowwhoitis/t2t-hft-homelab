# GPS time server on a Raspberry Pi

A Raspberry Pi 3B+ with an Uputronics GPS/RTC board (u-blox M8) and an active antenna, serving time to the lab as a stratum-1 NTP server. gpsd reads the receiver, and chrony disciplines the clock from its pulse-per-second (PPS) signal.

## Mounting the board

The board sits over the Pi with its supercapacitors facing up and its USB-C socket at the same end as the Pi's USB ports. I got this wrong twice. Upside down, the board is powered backwards: it gets hot, the Pi reports undervoltage and nothing shows on I2C. Mine survived, but check before powering on.

When it is right:

```
vcgencmd get_throttled     # throttled=0x0
i2cdetect -y 1             # 42 (the GPS) and 52 (the RTC)
```

## Serial, gpsd and chrony

- The receiver talks on `/dev/serial0` at **115200 baud**, in binary UBX rather than NMEA text. The serial console has to be off, and the PPS line needs the `pps-gpio` overlay in `/boot/firmware/config.txt`.
- gpsd: in `/etc/default/gpsd`, `DEVICES` lists the serial port and the PPS device, and `GPSD_OPTIONS="-n -s 115200"`.
- chrony: [`gps.conf`](gps.conf) goes in `/etc/chrony/conf.d/`.

Working looks like this:

```
chronyc sources       # a line starting "#* PPS"
chronyc tracking      # Stratum 1
```

## Where the antenna goes

Spread of the PPS offset (`chronyc sourcestats`, standard deviation) by antenna position:

| Antenna position | PPS spread |
| --- | --- |
| Inside, on the window sill | 527–572 ns |
| Outside | 180–279 ns |
| Outside, on aluminium foil | 185–194 ns |

Outside made the biggest difference. The foil steadied it a little but gave no real gain.

## Not done yet

- The RTC overlay, so the Pi keeps time through a power cut before GPS locks.
- Pointing the lab machine's chrony at the Pi, and from there the network cards' clocks (Part 2).
