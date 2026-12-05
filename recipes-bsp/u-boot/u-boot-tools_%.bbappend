# Install fdt_add_pubkey beside mkimage when a build signs a FIT.
#
# A Raspberry Pi's U-Boot checks a FIT against the key in the device tree the
# firmware hands it, so a signing build puts the key into the board device
# trees with fdt_add_pubkey (dynamic-layers/raspberrypi). U-Boot builds that
# tool with the others (2023.01 and newer, same condition as fit_check_sign),
# but u-boot-tools installs only mkimage, mkenvimage, dumpimage and
# fit_check_sign, in every OpenEmbedded release so far.
#
# Added as a post-step only when the build signs, so a build that does not
# keeps the same task signature and shared state as before. An older U-Boot
# without the tool installs nothing here, and the step that needs it says why.

python () {
    if d.getVar('UBOOT_SIGN_ENABLE') == '1':
        d.appendVarFlag('do_install', 'postfuncs', ' embedforge_install_fdt_add_pubkey')
}

embedforge_install_fdt_add_pubkey() {
	if [ -x "${B}/tools/fdt_add_pubkey" ]; then
		install -m 0755 "${B}/tools/fdt_add_pubkey" "${D}${bindir}/uboot-fdt_add_pubkey"
		ln -sf uboot-fdt_add_pubkey "${D}${bindir}/fdt_add_pubkey"
	else
		bbnote "this U-Boot built no fdt_add_pubkey (it needs 2023.01 or newer)"
	fi
}

FILES:${PN}-mkimage += "${bindir}/uboot-fdt_add_pubkey ${bindir}/fdt_add_pubkey"
