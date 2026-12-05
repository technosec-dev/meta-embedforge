# Put the FIT signing key where a Raspberry Pi's U-Boot looks for it.
#
# U-Boot checks a FIT's signature against the keys in its control device tree,
# and the U-Boot classes record the key in U-Boot's own device tree. On a
# Raspberry Pi that copy is never used: board_fdt_blob_setup() in
# board/raspberrypi/rpi/rpi.c takes the device tree the firmware passes, which
# is the board's .dtb from the boot partition. With no key there, U-Boot finds
# no required key, checks only the image hashes, and boots any FIT whose
# hashes match, signed or not.
#
# So when a build signs, the public key goes into every board device tree the
# kernel deploys, marked required for configurations, which is what the
# firmware hands U-Boot. Only the certificate is needed; the private key never
# reaches this build.
#
# Someone who can write the card can take the key out again, exactly as they
# can replace U-Boot: the Pi's boot ROM verifies nothing, so the chain of trust
# starts at the card either way.

DEPENDS:append = "${@' u-boot-tools-native' if d.getVar('UBOOT_SIGN_ENABLE') == '1' else ''}"

python () {
    if d.getVar('UBOOT_SIGN_ENABLE') != '1':
        return
    import os
    crt = os.path.join(d.getVar('UBOOT_SIGN_KEYDIR') or '', (d.getVar('UBOOT_SIGN_KEYNAME') or '') + '.crt')
    # A different key must give a different device tree, not one restored
    # from the shared state cache with the previous key in it.
    d.appendVarFlag('do_deploy', 'file-checksums', ' %s:%s' % (crt, os.path.exists(crt)))
}

do_deploy:append() {
	if [ "${UBOOT_SIGN_ENABLE}" != "1" ]; then
		return
	fi
	crt="${UBOOT_SIGN_KEYDIR}/${UBOOT_SIGN_KEYNAME}.crt"
	if [ ! -r "$crt" ]; then
		bbfatal "FIT signing is enabled but $crt is missing, so U-Boot on this board could not verify the FIT"
	fi
	if ! command -v fdt_add_pubkey >/dev/null 2>&1; then
		bbfatal "FIT signing on a Raspberry Pi needs fdt_add_pubkey (U-Boot 2023.01 or newer) to put the key where U-Boot reads it; this release's u-boot-tools-native has none"
	fi
	added=0
	for dtbf in ${KERNEL_DEVICETREE}; do
		case "$dtbf" in
		*.dtb) ;;
		*) continue ;;
		esac
		target="${DEPLOYDIR}/$(basename "$dtbf")"
		if [ ! -e "$target" ]; then
			bbfatal "device tree $target was not deployed, so its FIT signing key cannot be added"
		fi
		target=$(readlink -f "$target")
		fdt_add_pubkey -a "${FIT_HASH_ALG},${FIT_SIGN_ALG}" -k "${UBOOT_SIGN_KEYDIR}" \
			-n "${UBOOT_SIGN_KEYNAME}" -r conf "$target"
		added=$(expr $added + 1)
	done
	bbnote "FIT signing key ${UBOOT_SIGN_KEYNAME} added to $added device tree(s)"
}
