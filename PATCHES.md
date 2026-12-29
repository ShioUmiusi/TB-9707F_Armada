# SPI touchscreen orientation on TB-9707F

## Gamescope patch for upstream review

Apply [0035](packages/gamescope/patches/0035-wlserver-associate-spi-touchscreens-with-internal-display.patch) after the Armada series through 0034. The patch adds SPI to the existing I²C heuristic for internal touchscreens. USB retains its external connector path. An SPI digitizer on another panel would require a more specific association.

Tested source chain

- Armada OS ffdb10c8b05e431308c841e72c89ed41295cd445
- Terra packages 96445611095dc1ac9aadf5eb520eb0bcbf7fec5c, anda/games/terra-gamescope
- OpenGamingCollective/gamescope 3.17.0-ogc1, commit 4246b87f49d6116d5f863131dcc401fc52840644
- Patched src/wlserver.cpp SHA-256 346196acbddab4c7d2ac181f7431f612223891b1a19df579810a9279fd94439b

Add the patch to the pinned Armada gamescope package before building. Keep the normal package dependencies and build options. With this change, touch down and motion use the existing internal connector orientation transform.

## Board defaults

The separate overlay assumes device-env already maps the DT model to lenovo-tb9707f. Install the files relative to the root filesystem, merging any existing local Steam session file. The factory USB controller requires left landscape. gamescope-session-plus reads ORIENTATION while the board supplies ARMADA_PANEL_ORIENTATION. The Steam snippet bridges these values for this board, preserving explicit session and user overrides.

## On-device result

On Fedora 44 aarch64 with Linux 7.3.0 the NVT device ancestry includes spi and spi_master. Before the change, raw and XWayland normalized coordinates matched without the display rotation. After reboot, gamescope logged “associating connector DSI-1 (FRG Gamescope) with touch input device NVTCapacitiveTouchScreen”. The command line included --force-orientation left and --force-composition-rotation. The operator confirmed correct orientation and touch. Both changes were tested together. No post-change coordinate trace or game compatibility result is claimed.

The test session selected a separate binary via GAMESCOPE_BIN. That local override is omitted from the overlay so a packaged build uses its normal path. The test build disabled OpenVR, unit tests, benchmarks and the WSI layer build, and lacked libei/XTEST. The installed WSI layer remained in place. Only the source change is proposed upstream.
