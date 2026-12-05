# Teach U-Boot to boot the signed FIT that secure boot produces.
#
# EmbedForge sets KERNEL_IMAGETYPE to fitImage and KERNEL_BOOTCMD to bootm when
# a template asks for U-Boot FIT signing. That describes the image; nothing in
# it makes the board's bootloader able to read one, and CONFIG_FIT is off by
# default in U-Boot. The result was a build that succeeded, an image that
# looked complete, and a board that stopped at the U-Boot prompt.
#
# Applied only when the build signs. A template that does not ask for secure
# boot gets the board's U-Boot configuration untouched, because turning on
# FIT_SIGNATURE also turns off LEGACY_IMAGE_FORMAT, and that is a change no
# unsigned build asked for.
FILESEXTRAPATHS:prepend := "${THISDIR}/files:"

#
# The fragment goes last in SRC_URI, after every append, because U-Boot merges
# fragments in SRC_URI order and the last value of an option wins. A BSP's
# own fragment otherwise undoes what signing needs: meta-raspberrypi adds
# maxsize.cfg for the Pi 4 with SYS_BOOTM_LEN at 16MB, so U-Boot verified the
# signed FIT and then refused its 28MB kernel ("Image too large: increase
# CONFIG_SYS_BOOTM_LEN").
python () {
    if d.getVar('UBOOT_SIGN_ENABLE') != '1':
        return
    # Unexpanded, with every append and override already applied: setting it
    # back keeps them, in place and unchanged, ahead of the fragment.
    d.setVar('SRC_URI', (d.getVar('SRC_URI', False) or '') + ' file://embedforge-fit-verified-boot.cfg')
}
