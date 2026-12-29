# Setting up the lab

The order I set the machine up in, on Debian 13 (kernel 6.12). Everything here runs as root.

## 1. Packages

```
apt install -y linux-headers-$(uname -r) build-essential git ethtool pciutils mstflint \
  alien unzip libcap-dev libmnl-dev gawk g++ perl kmod msr-tools python3
```

## 2. Cards and slots

| Card | Slot | Link it should train at |
| --- | --- | --- |
| Solarflare SFN8522-PLUS | Slot 1, the x16 slot wired to the CPU | 8 GT/s x8 |
| Mellanox ConnectX-4 Lx | Slot 3, x16 in size but x4 through the chipset | 8 GT/s x4 (enough for 2 x 10G) |

The trading-side card goes in the CPU's slot, because every hop through the chipset adds latency. Check with `lspci -vv | grep LnkSta`.

For Part 1 the direct-attach cable runs from Solarflare port 0 to port 1.

## 3. Solarflare firmware and licence

- AMD ships the Solarflare utilities (`sfupdate`, `sfboot`, `sfkey`) as an RPM. On Debian, convert it with `alien` and install it with `dpkg -i`.
- `sfupdate` updated the firmware from 8.5.0.1002 to 8.6.2.1000. `ethtool -i` showing `rx1 tx1` in the firmware version means the ultra-low-latency variant.
- `sfboot boot-type=disabled` turns off the network-boot ROM, which only slows down booting.
- `sfkey`, run with Onload's driver loaded, should list `Plus`.

## 4. Mellanox

The Dell card runs Dell firmware 14.23.1020 and I left it alone: no cross-flashing. `mstflint -d 02:00.0 query` shows it.

The card's FlexBoot network-boot screen appears at power-on. It is harmless, and `mstconfig` can turn it off.

## 5. Keep NetworkManager off the lab ports

```
cp networkmanager/99-lab-unmanaged.conf /etc/NetworkManager/conf.d/
systemctl restart NetworkManager
```

## 6. Onload and the test tools

- Onload 9.2.2.115 from AMD's tarball: `scripts/onload_install`, then `onload_tool reload`. A warning about Python setuptools only means the optional Python helpers were skipped.
- Onload brings its own `sfc` driver, which names the ports `ens1f0` and `ens1f1` (Debian's driver calls them `ens1f0np0` and `ens1f1np1`).
- `eflatency` is built with Onload, under `build/gnu_x86_64/tests/ef_vi/`.
- [cns-sfnettest](https://github.com/Xilinx-CNS/cns-sfnettest) for `sfnt-pingpong`: clone it into root's home and run `make` in `src`.

## 7. The lab boot entry

```
setup/grub/make-lab-entry.sh
```

This adds a second GRUB entry with cores 2 and 3 isolated. The script lists what each kernel option does. Your normal entry stays the default.

## Every lab session

```
grub-reboot 'Debian lab (cores 2-3 isolated)' && reboot
# after logging back in, as root:
setup/lab-up.sh
make -C bench          # once, builds the stall test
bench/run-ladder.sh -l tuned
```

`lab-up.sh` rebuilds everything a reboot throws away:

- **Network namespaces.** Port 1 lives in its own namespace (`sf2`). Otherwise the kernel sees two local addresses and short-cuts the traffic internally, without it ever touching the cable.
- **Addresses** on the lab ports.
- **Interrupts.** The lab cards' interrupts move to CPU 0.
- **CPU settings.** The governor goes to `performance` and Turbo Boost is switched off.
- **Huge pages.** It reserves 256 of them for Onload's packet buffers.

The next ordinary reboot goes back to the normal desktop entry, with nothing isolated.
