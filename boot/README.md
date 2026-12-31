# Boot and rollback

Ubuntu and Armada without an active OSTree deployment start from the original ext4 root. Keep that root intact for fallback.

A trial starts the deployment once. Persistent mode keeps selecting it across reboots. A failure after handoff does not automatically roll it back.

Both roots share the home directory. Returning to the original root keeps changes to games, saves and settings. Back up those files separately.
